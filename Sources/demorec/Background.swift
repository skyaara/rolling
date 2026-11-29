import AppKit
import CoreImage

/// What sits behind the window: a preset, colours, a picture, or the desktop
/// wallpaper, drawn once at the output size.
enum Backgrounds {
  /// The named looks, in the order the settings window shows them.
  static let presets: [(name: String, colors: [String])] = [
    ("dark", ["#262a33", "#0b0c0f"]),
    ("light", ["#f6f7f9", "#d9dee7"]),
    ("ink", ["#2a251f", "#0e0c0a"]),
    ("brass", ["#e0b871", "#7a5726"]),
    ("sunset", ["#ffb36b", "#c2457d"]),
    ("ocean", ["#5fb8ff", "#1e3c72"]),
    ("mint", ["#b4f0e6", "#2f9e8f"]),
    ("grape", ["#9b7bff", "#3b1d8f"]),
    ("rose", ["#ffd1dc", "#c2577a"]),
    ("forest", ["#6fbf8e", "#1d3b2a"]),
    ("slate", ["#8a97a8", "#2b333d"]),
    ("aurora", ["#7cf2c9", "#4a7cf0", "#9b4ff0"]),
  ]

  enum Kind: Equatable {
    case none
    case colors([String])
    case image(URL)
    case wallpaper
  }

  /// Reads the `background` option: a preset name, `#rrggbb`, a list of
  /// colours `#a,#b,#c`, `wallpaper`, a picture's path, or `none`.
  static func kind(_ value: String?) -> Kind {
    let v = (value ?? "dark").trimmingCharacters(in: .whitespaces)
    if v == "none" { return .none }
    if v == "wallpaper" { return .wallpaper }
    if let preset = presets.first(where: { $0.name == v.lowercased() }) { return .colors(preset.colors) }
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
  /// and `dim` soften a picture so the window stands out.
  static func image(_ kind: Kind, size: CGSize, angle: Double, blur: Double, dim: Double, context: CIContext) -> CIImage? {
    let rect = CGRect(origin: .zero, size: size)
    var image: CIImage
    switch kind {
    case .none:
      return nil
    case .colors(let hexes):
      image = gradient(hexes.isEmpty ? ["#111111"] : hexes, size: size, angle: angle)
    case .image(let url):
      guard let picture = CIImage(contentsOf: url) else {
        FileHandle.standardError.write(Data("demorec: can't open background \(url.path); using dark\n".utf8))
        return Self.image(.colors(presets[0].colors), size: size, angle: angle, blur: 0, dim: 0, context: context)
      }
      image = fill(picture, size: size)
    case .wallpaper:
      guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen), let picture = CIImage(contentsOf: url) else {
        FileHandle.standardError.write(Data("demorec: can't read the desktop wallpaper; using dark\n".utf8))
        return Self.image(.colors(presets[0].colors), size: size, angle: angle, blur: 0, dim: 0, context: context)
      }
      image = fill(picture, size: size)
    }
    if blur > 0 {
      image = image.clampedToExtent().applyingGaussianBlur(sigma: blur * min(size.width, size.height)).cropped(to: rect)
    }
    if dim > 0 {
      image = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: min(0.95, dim))).cropped(to: rect).composited(over: image)
    }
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
  static let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".demorec/settings.json")

  static func load() -> RenderOptions? {
    guard let data = try? Data(contentsOf: url) else { return nil }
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
