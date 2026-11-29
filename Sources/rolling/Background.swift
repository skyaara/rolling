import AppKit
import CoreImage

/// What sits behind the window: a preset, colours, a picture, the desktop
/// wallpaper, drawn once at the output size, or a shader, drawn every frame.
enum Backgrounds {
  /// How a preset spreads its colours.
  enum Look: Equatable {
    /// Corner to corner along the angle.
    case linear
    /// The first colour underneath, the rest as large soft lights placed
    /// around it, turned by the angle.
    case mesh
    /// The first colour underneath, one soft light coming in from the angle.
    case glow
  }

  struct Preset: Equatable {
    let name: String
    let look: Look
    let colors: [String]
  }

  /// The named looks, in the order the studio shows them. Names from older
  /// versions (dark, light, ink, brass, …) still mean the same kind of look.
  static let presets: [Preset] = [
    Preset(name: "dark", look: .glow, colors: ["#09090b", "#3f3f46"]),
    Preset(name: "light", look: .glow, colors: ["#e4e4e7", "#ffffff"]),
    Preset(name: "slate", look: .linear, colors: ["#475569", "#1e293b", "#0f172a"]),
    Preset(name: "sand", look: .mesh, colors: ["#d6c4a5", "#f5ead6", "#c9a97a", "#efe2c8"]),
    Preset(name: "ink", look: .glow, colors: ["#0c0a09", "#57534e"]),
    Preset(name: "midnight", look: .glow, colors: ["#020617", "#1d4ed8"]),
    Preset(name: "ember", look: .glow, colors: ["#0c0605", "#c2410c"]),
    Preset(name: "brass", look: .mesh, colors: ["#3b2a12", "#e0b871", "#a8792f", "#f3dca2"]),
    Preset(name: "sunset", look: .mesh, colors: ["#4a1d3a", "#ff9a5a", "#e8527a", "#7c3aed"]),
    Preset(name: "rose", look: .mesh, colors: ["#4c1d2e", "#fb7185", "#fda4af", "#be185d"]),
    Preset(name: "grape", look: .mesh, colors: ["#1e0b3d", "#8b5cf6", "#c084fc", "#4338ca"]),
    Preset(name: "aurora", look: .mesh, colors: ["#04131f", "#2dd4bf", "#6366f1", "#a855f7"]),
    Preset(name: "ocean", look: .mesh, colors: ["#071833", "#3b82f6", "#22d3ee", "#1e3a8a"]),
    Preset(name: "cobalt", look: .mesh, colors: ["#060f4a", "#2563eb", "#60a5fa", "#1e40af"]),
    Preset(name: "mint", look: .mesh, colors: ["#0b3a33", "#5eead4", "#a7f3d0", "#0d9488"]),
    Preset(name: "forest", look: .mesh, colors: ["#08190f", "#4ade80", "#166534", "#a3e635"]),
  ]

  enum Kind: Equatable {
    case none
    case preset(Preset)
    case colors([String])
    case image(URL)
    case wallpaper
    /// A shader's name or a `.metal` file's path (see `Shaders`).
    case shader(String)

    /// Drawn again for every frame.
    var moves: Bool { if case .shader = self { return true } else { return false } }
  }

  /// Reads the `background` option: a preset name, `#rrggbb`, a list of
  /// colours `#a,#b,#c`, `wallpaper`, `shader:NAME`, a picture's path, or
  /// `none`.
  static func kind(_ value: String?) -> Kind {
    let v = (value ?? "dark").trimmingCharacters(in: .whitespaces)
    if v == "none" { return .none }
    if v.hasPrefix("shader:") { return .shader(String(v.dropFirst(7)).trimmingCharacters(in: .whitespaces)) }
    if v == "wallpaper" { return .wallpaper }
    if let preset = presets.first(where: { $0.name == v.lowercased() }) { return .preset(preset) }
    if v.hasPrefix("#") { return .colors(v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }) }
    let path = v.hasPrefix("image:") ? String(v.dropFirst(6)) : v
    return .image(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
  }

  static func cgColor(_ hex: String) -> CGColor {
    var s = hex.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("#") { s.removeFirst() }
    if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
    let v = UInt32(s, radix: 16) ?? 0x111111
    return CGColor(srgbRed: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255, alpha: 1)
  }

  /// The background at `size` pixels. `angle` is in degrees like CSS: 0
  /// runs up, 90 right, 135 (the default) towards the bottom-right. `blur`
  /// and `dim` soften a picture so the window stands out. `time` is where a
  /// shader is, in seconds into the video.
  static func image(
    _ kind: Kind, size: CGSize, angle: Double, blur: Double, dim: Double, context: CIContext, grain withGrain: Bool = true,
    time: Double = 0
  ) -> CIImage? {
    let rect = CGRect(origin: .zero, size: size)
    var image: CIImage
    switch kind {
    case .none:
      return nil
    case .preset(let preset):
      image = draw(preset, size: size, angle: angle)
    case .colors(let hexes):
      image = gradient(hexes.isEmpty ? ["#111111"] : hexes, size: size, angle: angle)
    case .image(let url):
      guard let picture = CIImage(contentsOf: url) else {
        FileHandle.standardError.write(Data("rolling: can't open background \(url.path); using dark\n".utf8))
        return Self.image(.preset(presets[0]), size: size, angle: angle, blur: 0, dim: 0, context: context)
      }
      image = fill(picture, size: size)
    case .wallpaper:
      guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen), let picture = CIImage(contentsOf: url) else {
        FileHandle.standardError.write(Data("rolling: can't read the desktop wallpaper; using dark\n".utf8))
        return Self.image(.preset(presets[0]), size: size, angle: angle, blur: 0, dim: 0, context: context)
      }
      image = fill(picture, size: size)
    case .shader(let name):
      do {
        image = try Shaders.image(try Shaders.find(name), size: size, time: time)
      } catch {
        Shaders.warnOnce(name, "\(error)")
        return Self.image(.preset(presets[0]), size: size, angle: angle, blur: 0, dim: dim, context: context)
      }
    }
    if blur > 0 {
      image = image.clampedToExtent().applyingGaussianBlur(sigma: blur * min(size.width, size.height)).cropped(to: rect)
    }
    if withGrain, kind != .wallpaper, !kind.moves {
      if case .image = kind {} else { image = grain(image, size: size) }
    }
    if dim > 0 {
      image = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: min(0.95, dim))).cropped(to: rect).composited(over: image)
    }
    // A shader is drawn as part of each frame.
    if kind.moves { return image }
    // Render it once; at 4K even a gradient isn't free every frame.
    guard let cg = context.createCGImage(image, from: rect) else { return image }
    return CIImage(cgImage: cg)
  }

  /// A linear gradient through any number of colours, drawn with Core
  /// Graphics so it has more than two stops.
  private static func gradient(_ hexes: [String], size: CGSize, angle: Double) -> CIImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let width = Int(size.width)
    let height = Int(size.height)
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let colors = (hexes.count == 1 ? [hexes[0], hexes[0]] : hexes).map(cgColor)
    let locations = (0..<colors.count).map { CGFloat($0) / CGFloat(colors.count - 1) }
    let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
    // Run the gradient corner to corner along the angle, as CSS does.
    let theta = angle * .pi / 180
    let direction = CGPoint(x: sin(theta), y: cos(theta))
    let half = (abs(direction.x) * size.width + abs(direction.y) * size.height) / 2
    let center = CGPoint(x: size.width / 2, y: size.height / 2)
    let start = CGPoint(x: center.x - direction.x * half, y: center.y - direction.y * half)
    let end = CGPoint(x: center.x + direction.x * half, y: center.y + direction.y * half)
    ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    return CIImage(cgImage: ctx.makeImage()!)
  }

  /// A preset at `size`. The angle turns where its lights sit.
  private static func draw(_ preset: Preset, size: CGSize, angle: Double) -> CIImage {
    if preset.look == .linear { return gradient(preset.colors, size: size, angle: angle) }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(cgColor(preset.colors[0]))
    ctx.fill(CGRect(origin: .zero, size: size))
    let reach = max(size.width, size.height)
    // Turn the lights about the centre; 135° (the default) is as drawn.
    let turn = (angle - 135) * .pi / 180
    func place(_ x: Double, _ y: Double) -> CGPoint {
      let dx = x - 0.5
      let dy = y - 0.5
      let rx = dx * cos(turn) - dy * sin(turn)
      let ry = dx * sin(turn) + dy * cos(turn)
      return CGPoint(x: (0.5 + rx) * size.width, y: (0.5 + ry) * size.height)
    }
    func light(_ hex: String, at point: CGPoint, radius: Double, strength: Double) {
      let c = cgColor(hex)
      let gradient = CGGradient(
        colorsSpace: space,
        colors: [c.copy(alpha: strength)!, c.copy(alpha: strength * 0.45)!, c.copy(alpha: 0)!] as CFArray,
        locations: [0, 0.45, 1])!
      ctx.drawRadialGradient(gradient, startCenter: point, startRadius: 0, endCenter: point, endRadius: radius, options: [])
    }
    switch preset.look {
    case .glow:
      // From the top, a little left of centre, reaching most of the way down.
      light(preset.colors[1], at: place(0.38, 1.08), radius: reach * 0.95, strength: 0.9)
    case .mesh:
      let spots: [(Double, Double, Double)] = [(0.12, 0.92, 0.85), (0.92, 0.78, 0.75), (0.62, 0.05, 0.8), (0.05, 0.12, 0.6)]
      for (i, hex) in preset.colors.dropFirst().enumerated() {
        let spot = spots[i % spots.count]
        light(hex, at: place(spot.0, spot.1), radius: reach * spot.2, strength: 0.95)
      }
    case .linear:
      break
    }
    return CIImage(cgImage: ctx.makeImage()!)
  }

  /// Fine monochrome noise over a gradient, so the video encoder doesn't
  /// turn smooth light into bands.
  private static func grain(_ image: CIImage, size: CGSize) -> CIImage {
    guard let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
    // The generator's alpha is random too; make it opaque first, or the
    // matrix divides by it and the specks blow out.
    let mono = noise.settingAlphaOne(in: CGRect(origin: .zero, size: size)).applyingFilter("CIColorMatrix", parameters: [
      "inputRVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
      "inputBVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
      "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0.025),
    ]).cropped(to: CGRect(origin: .zero, size: size))
    return mono.composited(over: image).cropped(to: CGRect(origin: .zero, size: size))
  }

  /// Small renders of every preset for the studio's tiles.
  private static var thumbnails: [String: CGImage] = [:]
  private static let thumbnailContext = CIContext()

  static func thumbnail(_ preset: Preset) -> CGImage? {
    if let hit = thumbnails[preset.name] { return hit }
    let size = CGSize(width: 192, height: 108)
    guard let image = Self.image(.preset(preset), size: size, angle: 135, blur: 0, dim: 0, context: thumbnailContext, grain: false),
      let cg = thumbnailContext.createCGImage(image, from: CGRect(origin: .zero, size: size))
    else { return nil }
    thumbnails[preset.name] = cg
    return cg
  }

  /// `picture` scaled to cover `size`, centred and cropped.
  private static func fill(_ picture: CIImage, size: CGSize) -> CIImage {
    let e = picture.extent
    let scale = max(size.width / e.width, size.height / e.height)
    let moved = picture.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY).concatenating(CGAffineTransform(scaleX: scale, y: scale)))
    let x = (moved.extent.width - size.width) / 2
    let y = (moved.extent.height - size.height) / 2
    return moved.transformed(by: CGAffineTransform(translationX: -x, y: -y)).cropped(to: CGRect(origin: .zero, size: size))
  }
}

/// Render options saved as everyone's starting point, under the script's,
/// the session's and the command line's.
enum Defaults {
  static let url = rollingHome.appendingPathComponent("settings.json")
  /// Where they were saved while Rolling was called demorec. Read when
  /// there's nothing at `url` yet; the next save writes the new place.
  static let formerURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".demorec/settings.json")

  static func load() -> RenderOptions? {
    guard let data = (try? Data(contentsOf: url)) ?? (try? Data(contentsOf: formerURL)) else { return nil }
    return try? JSONDecoder().decode(RenderOptions.self, from: data)
  }

  static func save(_ options: RenderOptions) throws {
    var options = options
    // A file name or path belongs to one render, not to every one.
    options.output = nil
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(options).write(to: url)
  }
}
