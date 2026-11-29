import AVFoundation
import CoreImage
import Metal

/// How a session is turned into the finished video. Every field is optional,
/// so a script's choices, a session's and the command line's layer.
struct RenderOptions: Codable {
  /// Output size in pixels; 3840x2160 for a Retina master, else 1920x1080.
  var width: Int?
  var height: Int?
  /// `dark`, `light`, `sunset`, `ocean`, `mint`, `grape`, `#rrggbb`,
  /// `#top,#bottom`, or `none` for just the window at its own size.
  var background: String?
  /// Space around the window, as a fraction of the output height.
  var padding: Double?
  /// Corner radius in points for a master without its own transparent corners.
  var radius: Double?
  var shadow: Bool?
  var cursor: Bool?
  /// 1 is the size of the system cursor.
  var cursorScale: Double?
  var clicks: Bool?
  /// Shows key chords like ⌘K as they are pressed.
  var keys: Bool?
  /// Zooms in on every burst of clicks.
  var autoZoom: Bool?
  var zoomScale: Double?
  /// Shortens any stretch longer than this many seconds with no input to a
  /// beat; 0 keeps every pause.
  var cutIdle: Double?
  /// Turns cursor jumps into glides that land as the click happens.
  var smoothCursor: Bool?
  /// Covers the pill macOS draws over a shared window's buttons with how
  /// they looked just before recording.
  var hideIndicator: Bool?
  var fps: Int?
  /// `hevc` or `h264`.
  var codec: String?
  /// Bits per pixel per frame; 0.08 by default.
  var quality: Double?
  /// File name in the session folder, or a path.
  var output: String?

  /// These options, with `base` filling what they leave unset.
  func over(_ base: RenderOptions?) -> RenderOptions {
    guard let b = base else { return self }
    return RenderOptions(
      width: width ?? b.width, height: height ?? b.height, background: background ?? b.background,
      padding: padding ?? b.padding, radius: radius ?? b.radius, shadow: shadow ?? b.shadow,
      cursor: cursor ?? b.cursor, cursorScale: cursorScale ?? b.cursorScale, clicks: clicks ?? b.clicks,
      keys: keys ?? b.keys, autoZoom: autoZoom ?? b.autoZoom, zoomScale: zoomScale ?? b.zoomScale,
      cutIdle: cutIdle ?? b.cutIdle, smoothCursor: smoothCursor ?? b.smoothCursor, hideIndicator: hideIndicator ?? b.hideIndicator, fps: fps ?? b.fps,
      codec: codec ?? b.codec, quality: quality ?? b.quality, output: output ?? b.output)
  }
}

/// Composes the master into the finished video: background, shadow, the
/// window under a spring-driven camera, a drawn cursor, click rings and key
/// pills, re-timed so idle stretches are cut, encoded at a constant rate.
final class Renderer {
  private let session: Session
  private let dir: URL
  private let o: RenderOptions
  private let ctx: CIContext
  private let space = CGColorSpace(name: CGColorSpace.sRGB)!

  private let fps: Int
  private let canvas: CGRect
  private let none: Bool
  /// Window pixels to canvas pixels, before the camera.
  private var k = 1.0
  private var base = CGPoint.zero
  private var masterSize = CGSize.zero

  private let cursorPath: CursorPath
  private let zooms: [Segment]
  private let spans: [Span]
  private let clicks: [Event]
  private let keyEvents: [Event]

  private let cursorArt = Overlays.cursor()
  private let ring = Overlays.ring()
  private var pills: [String: CIImage] = [:]

  init(session: Session, dir: URL, options: RenderOptions) throws {
    self.session = session
    self.dir = dir
    o = options
    guard let device = MTLCreateSystemDefaultDevice() else { throw DemorecError("no Metal device") }
    ctx = CIContext(mtlDevice: device, options: [.cacheIntermediates: false, .outputColorSpace: space, .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!])
    fps = options.fps ?? session.fps
    none = options.background == "none"

    let masterW = session.width * session.scale
    let masterH = session.height * session.scale
    if none {
      canvas = CGRect(x: 0, y: 0, width: Double(Int(masterW) & ~1), height: Double(Int(masterH) & ~1))
    } else {
      let big = masterW >= 2400
      canvas = CGRect(x: 0, y: 0, width: Double(options.width ?? (big ? 3840 : 1920)), height: Double(options.height ?? (big ? 2160 : 1080)))
    }

    cursorPath = CursorPath(session.cursor, events: session.events, smooth: options.smoothCursor ?? true)
    clicks = session.events.filter { $0.kind == .click || $0.kind == .rightClick }
    keyEvents = session.events.filter { $0.kind == .key && $0.text != nil }
    zooms = Segment.build(session: session, autoZoom: options.autoZoom ?? false, scale: options.zoomScale ?? 1.8)
    spans = Span.build(session: session, cursor: cursorPath, zooms: zooms, cutIdle: options.cutIdle ?? 0)
  }

  /// Renders and returns the finished file.
  func run() throws -> URL {
    let asset = AVURLAsset(url: dir.appendingPathComponent(session.video))
    guard let track = asset.tracks(withMediaType: .video).first else { throw DemorecError("\(session.video) has no video") }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
    ])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    guard reader.startReading() else { throw DemorecError("can't read \(session.video): \(reader.error?.localizedDescription ?? "")") }
    masterSize = track.naturalSize

    // Fit the window inside the padding, centred.
    if none {
      k = canvas.width / masterSize.width
    } else {
      let pad = (o.padding ?? 0.075) * canvas.height
      k = min((canvas.width - pad * 2) / masterSize.width, (canvas.height - pad * 2) / masterSize.height)
      base = CGPoint(x: ((canvas.width - masterSize.width * k) / 2).rounded(), y: ((canvas.height - masterSize.height * k) / 2).rounded())
    }

    let url = outputURL()
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mov" ? .mov : .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings())
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: Int(canvas.width), kCVPixelBufferHeightKey as String: Int(canvas.height),
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
    ])
    writer.add(input)
    guard writer.startWriting() else { throw DemorecError("can't write \(url.lastPathComponent): \(writer.error?.localizedDescription ?? "")") }
    writer.startSession(atSourceTime: .zero)

    var frames = FrameSource(output: output)
    var camera = Camera()
    let background = backgroundImage()
    var shadow: CIImage?
    var patch: CIImage??
    let total = Span.length(spans)
    let count = max(1, Int((total * Double(fps)).rounded()))
    let dt = 1 / Double(fps)
    var timeline = Span.Cursor(spans)
    let began = Date()
    var lastReport = Date()

    for n in 0..<count {
      let s = timeline.source(at: Double(n) * dt)
      guard let pixels = frames.frame(at: s) else { continue }
      var window = CIImage(cvPixelBuffer: pixels)
      if patch == nil {
        // The pill can fade in after the first frame; look until it shows.
        if !(o.hideIndicator ?? true) {
          patch = .some(nil)
        } else if let found = indicatorPatch(firstFrame: window) {
          patch = .some(found)
        } else if s > 2 {
          patch = .some(nil)
        }
      }
      if let p = patch ?? nil { window = p.composited(over: window) }
      if !session.alpha && !none { window = rounded(window) }
      let placed = window.transformed(by: CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: base.x, ty: base.y))
      if shadow == nil, !none, o.shadow ?? true { shadow = makeShadow(placed) }

      camera.step(target: zoomTarget(at: s, camera: camera), dt: dt)
      var scene = background ?? CIImage(color: .clear).cropped(to: canvas)
      if let shadow { scene = shadow.composited(over: scene) }
      scene = placed.composited(over: scene)
      scene = overlays(at: s).composited(over: scene)
      let view = CGAffineTransform(a: camera.zoom, b: 0, c: 0, d: camera.zoom, tx: camera.offset(canvas: canvas).x, ty: camera.offset(canvas: canvas).y)
      var frame = scene.transformed(by: view).cropped(to: canvas)
      if o.keys ?? true, let pill = keyPill(at: s) { frame = pill.composited(over: frame) }
      if none { frame = frame.composited(over: CIImage(color: .black).cropped(to: canvas)) }

      while !input.isReadyForMoreMediaData { pause(0.001) }
      guard let pool = adaptor.pixelBufferPool else { throw DemorecError("the writer has no buffers: \(writer.error?.localizedDescription ?? "")") }
      var out: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
      guard let out else { throw DemorecError("out of frame buffers") }
      ctx.render(frame, to: out, bounds: canvas, colorSpace: space)
      if !adaptor.append(out, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))) {
        throw DemorecError("writing frame \(n) failed: \(writer.error?.localizedDescription ?? "")")
      }
      if Date().timeIntervalSince(lastReport) > 1 {
        lastReport = Date()
        FileHandle.standardError.write(Data(String(format: "\rrendering %3.0f%%", Double(n) / Double(count) * 100).utf8))
      }
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    reader.cancelReading()
    guard writer.status == .completed else { throw DemorecError("finishing \(url.lastPathComponent) failed: \(writer.error?.localizedDescription ?? "")") }
    let took = Date().timeIntervalSince(began)
    FileHandle.standardError.write(Data("\r".utf8))
    print(String(format: "rendered %@: %.1fs at %dx%d %dfps (cut %.1fs of idle) in %.1fs", url.path, total, Int(canvas.width), Int(canvas.height), fps, session.duration - total, took))
    return url
  }

  private func outputURL() -> URL {
    let name = o.output ?? "demo.mp4"
    return name.hasPrefix("/") ? URL(fileURLWithPath: name) : dir.appendingPathComponent(name)
  }

  private func outputSettings() -> [String: Any] {
    let h264 = o.codec == "h264"
    let bitrate = canvas.width * canvas.height * Double(fps) * (o.quality ?? 0.08)
    var compression: [String: Any] = [
      AVVideoAverageBitRateKey: bitrate,
      AVVideoExpectedSourceFrameRateKey: fps,
      AVVideoMaxKeyFrameIntervalKey: fps * 2,
    ]
    if h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
    return [
      AVVideoCodecKey: h264 ? AVVideoCodecType.h264 : AVVideoCodecType.hevc,
      AVVideoWidthKey: Int(canvas.width), AVVideoHeightKey: Int(canvas.height),
      AVVideoCompressionPropertiesKey: compression,
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
    ]
  }

  // MARK: Pictures

  private func backgroundImage() -> CIImage? {
    if none { return nil }
    let presets: [String: (String, String)] = [
      "dark": ("#262a33", "#0b0c0f"), "light": ("#f6f7f9", "#d9dee7"), "sunset": ("#ffb36b", "#c2457d"),
      "ocean": ("#5fb8ff", "#1e3c72"), "mint": ("#b4f0e6", "#2f9e8f"), "grape": ("#9b7bff", "#3b1d8f"),
    ]
    let name = o.background ?? "dark"
    let pair: (CIColor, CIColor)
    if let p = presets[name] {
      pair = (color(p.0), color(p.1))
    } else {
      let parts = name.split(separator: ",").map(String.init)
      pair = (color(parts[0]), color(parts.count > 1 ? parts[1] : parts[0]))
    }
    let gradient = CIFilter(name: "CILinearGradient", parameters: [
      "inputPoint0": CIVector(x: canvas.width * 0.2, y: canvas.height),
      "inputPoint1": CIVector(x: canvas.width * 0.8, y: 0),
      "inputColor0": pair.0, "inputColor1": pair.1,
    ])!.outputImage!.cropped(to: canvas)
    // Render it once; a gradient is cheap but not free at 4K, every frame.
    guard let cg = ctx.createCGImage(gradient, from: canvas) else { return gradient }
    return CIImage(cgImage: cg)
  }

  private func color(_ hex: String) -> CIColor {
    var s = hex.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("#") { s.removeFirst() }
    let v = UInt32(s, radix: 16) ?? 0x111111
    return CIColor(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255, colorSpace: space)!
  }

  private func rounded(_ image: CIImage) -> CIImage {
    let r = (o.radius ?? 12) * session.scale
    let mask = CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
      "inputExtent": CIVector(cgRect: image.extent), "inputRadius": r, "inputColor": CIColor.white,
    ])!.outputImage!
    return image.applyingFilter("CIBlendWithMask", parameters: [
      kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: image.extent), kCIInputMaskImageKey: mask,
    ])
  }

  private func makeShadow(_ placed: CIImage) -> CIImage? {
    let blur = canvas.height * 0.022
    let dark = placed.applyingFilter("CIColorMatrix", parameters: [
      "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
      "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.62),
    ])
    // Pad with clear rather than clamping: clamping smears the window's edge
    // outwards and the shadow turns into a box.
    let room = placed.extent.insetBy(dx: -blur * 3, dy: -blur * 3)
    let padded = dark.composited(over: CIImage(color: .clear).cropped(to: room))
    let soft = padded.applyingGaussianBlur(sigma: blur).cropped(to: room)
      .transformed(by: CGAffineTransform(translationX: 0, y: -canvas.height * 0.016))
    let area = soft.extent.intersection(canvas)
    guard let cg = ctx.createCGImage(soft, from: area) else { return nil }
    return CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: area.minX, y: area.minY))
  }

  /// The part of the clean still where the first frame differs from it, in
  /// the window's top-left corner: the sharing pill, wherever this window
  /// keeps its buttons.
  private func indicatorPatch(firstFrame: CIImage) -> CIImage? {
    guard let source = CGImageSourceCreateWithURL(dir.appendingPathComponent("clean.png") as CFURL, nil),
      let cg = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    let clean = CIImage(cgImage: cg)
    guard clean.extent.size == firstFrame.extent.size else { return nil }
    let w = Int(min(firstFrame.extent.width, 220 * session.scale))
    let h = Int(min(firstFrame.extent.height, 64 * session.scale))
    let region = CGRect(x: 0, y: firstFrame.extent.height - Double(h), width: Double(w), height: Double(h))
    func pixels(_ image: CIImage) -> [UInt8] {
      var data = [UInt8](repeating: 0, count: w * h * 4)
      ctx.render(image, toBitmap: &data, rowBytes: w * 4, bounds: region, format: .RGBA8, colorSpace: space)
      return data
    }
    let a = pixels(firstFrame)
    let b = pixels(clean)
    var minX = w, minY = h, maxX = -1, maxY = -1
    for y in 0..<h {
      for x in 0..<w {
        let i = (y * w + x) * 4
        let d = max(abs(Int(a[i]) - Int(b[i])), abs(Int(a[i + 1]) - Int(b[i + 1])), abs(Int(a[i + 2]) - Int(b[i + 2])))
        if d > 14 {
          minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }
      }
    }
    guard maxX >= 0 else { return nil }
    // Bitmap rows run top-down; the image's y runs bottom-up.
    // The pill's soft edge fades below any threshold; take a little extra.
    let margin = 7 * session.scale
    let box = CGRect(
      x: Double(minX) - margin, y: firstFrame.extent.height - Double(maxY + 1) - margin,
      width: Double(maxX - minX + 1) + margin * 2, height: Double(maxY - minY + 1) + margin * 2
    ).intersection(firstFrame.extent)
    // Too large to be the pill: something else changed; leave the frame be.
    guard box.width < 160 * session.scale, box.height < 48 * session.scale else { return nil }
    return clean.cropped(to: box)
  }

  /// Window points (top-left origin) to canvas pixels (bottom-left origin).
  private func canvasPoint(_ x: Double, _ y: Double) -> CGPoint {
    let px = x * session.scale
    let py = masterSize.height - y * session.scale
    return CGPoint(x: base.x + px * k, y: base.y + py * k)
  }

  private func overlays(at s: Double) -> CIImage {
    var layer = CIImage(color: .clear).cropped(to: canvas)
    let pointPixels = session.scale * k
    if o.clicks ?? true {
      for click in clicks where s >= click.t && s < click.t + 0.55 {
        guard let x = click.x, let y = click.y else { continue }
        let u = (s - click.t) / 0.55
        let radius = (9 + 24 * (1 - pow(1 - u, 3))) * pointPixels
        let alpha = 0.85 * pow(1 - u, 1.6)
        let scale = radius * 2 / ring.extent.width
        let c = canvasPoint(x, y)
        let image = ring
          .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)])
          .transformed(by: CGAffineTransform(translationX: -ring.extent.midX, y: -ring.extent.midY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
        layer = image.composited(over: layer)
      }
    }
    if o.cursor ?? true, let p = cursorPath.position(at: s), p.x >= -2, p.y >= -2, p.x <= session.width + 2, p.y <= session.height + 2 {
      var press = 0.0
      for click in clicks where s > click.t - 0.03 && s < click.t + 0.2 {
        press = max(press, sin(.pi * (s - click.t + 0.03) / 0.23))
      }
      // The arrow is 19.6 units; the system cursor about 21 points tall.
      let size = (o.cursorScale ?? 1.25) * 21 / 19.6 * pointPixels / cursorArt.unit * (1 - 0.14 * press)
      let c = canvasPoint(p.x, p.y)
      let image = cursorArt.image.transformed(by: CGAffineTransform(translationX: -cursorArt.hotspot.x, y: -cursorArt.hotspot.y)
        .concatenating(CGAffineTransform(scaleX: size, y: size))
        .concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
      layer = image.composited(over: layer)
    }
    return layer
  }

  private func keyPill(at s: Double) -> CIImage? {
    guard let key = keyEvents.last(where: { $0.t <= s && s < $0.t + 1.4 }), let label = key.text else { return nil }
    let age = s - key.t
    let fadeIn = min(1, age / 0.12)
    let fadeOut = min(1, (1.4 - age) / 0.3)
    let alpha = min(fadeIn, fadeOut)
    let pill = pills[label] ?? Overlays.pill(label, fontSize: canvas.height * 0.04)
    pills[label] = pill
    let rise = (1 - (1 - pow(1 - fadeIn, 3))) * canvas.height * 0.012
    let x = (canvas.width - pill.extent.width) / 2
    let y = canvas.height * 0.055 - rise
    return pill
      .applyingFilter("CIColorMatrix", parameters: [
        "inputRVector": CIVector(x: alpha, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: alpha, z: 0, w: 0),
        "inputBVector": CIVector(x: 0, y: 0, z: alpha, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha),
      ])
      .transformed(by: CGAffineTransform(translationX: x.rounded(), y: y.rounded()))
  }

  // MARK: Camera

  private func zoomTarget(at s: Double, camera: Camera) -> Camera.Target {
    guard let segment = zooms.last(where: { $0.start <= s && s < $0.end }) else {
      return Camera.Target(zoom: 1, focus: camera.focus, snap: false)
    }
    var focus: CGPoint
    if segment.follow, let p = cursorPath.position(at: s) {
      let c = canvasPoint(p.x, p.y)
      // Hold still while the cursor stays well inside the view; only
      // chase it near the edges, so the picture doesn't swim.
      let half = CGSize(width: canvas.width / segment.scale * 0.32, height: canvas.height / segment.scale * 0.32)
      focus = camera.goal ?? c
      if abs(c.x - focus.x) > half.width || abs(c.y - focus.y) > half.height || camera.zoom < 1.05 { focus = c }
    } else if let x = segment.x, let y = segment.y {
      focus = canvasPoint(x, y)
    } else {
      focus = camera.focus
    }
    return Camera.Target(zoom: segment.scale, focus: focus, snap: camera.zoom < 1.03)
  }
}

/// The view: how far in, and where it looks, each eased by a critically
/// damped spring so moves start soft and settle without overshoot.
struct Camera {
  var zoom = 1.0
  private var zoomVelocity = 0.0
  var focus = CGPoint.zero
  private var focusVelocity = CGPoint.zero
  /// Where the focus is heading.
  private(set) var goal: CGPoint?

  struct Target {
    var zoom: Double
    var focus: CGPoint
    /// Jump straight to the focus: nothing is zoomed yet, so no one sees it.
    var snap: Bool
  }

  mutating func step(target: Target, dt: Double) {
    goal = target.zoom > 1 ? target.focus : nil
    if target.snap {
      focus = target.focus
      focusVelocity = .zero
    }
    (zoom, zoomVelocity) = Self.spring(zoom, zoomVelocity, target.zoom, omega: 6.5, dt: dt)
    let (x, vx) = Self.spring(focus.x, focusVelocity.x, target.focus.x, omega: 5.5, dt: dt)
    let (y, vy) = Self.spring(focus.y, focusVelocity.y, target.focus.y, omega: 5.5, dt: dt)
    focus = CGPoint(x: x, y: y)
    focusVelocity = CGPoint(x: vx, y: vy)
  }

  /// The translation that puts the focus in the middle, kept so the view
  /// never leaves the canvas.
  func offset(canvas: CGRect) -> CGPoint {
    let z = max(1, zoom)
    let ox = min(0, max(canvas.width - canvas.width * z, canvas.midX - focus.x * z))
    let oy = min(0, max(canvas.height - canvas.height * z, canvas.midY - focus.y * z))
    return CGPoint(x: ox, y: oy)
  }

  private static func spring(_ x: Double, _ v: Double, _ target: Double, omega: Double, dt: Double) -> (Double, Double) {
    let y = x - target
    let e = exp(-omega * dt)
    let c = v + omega * y
    return (target + (y + c * dt) * e, (v - omega * c * dt) * e)
  }
}

/// A stretch of the camera pushed in.
struct Segment {
  var start: Double
  var end: Double
  var scale: Double
  var x: Double?
  var y: Double?
  var follow: Bool

  static func build(session: Session, autoZoom: Bool, scale: Double) -> [Segment] {
    var segments = session.events.filter { $0.kind == .zoom }.map { e in
      Segment(start: e.t, end: e.t + (e.duration ?? 2.5), scale: max(1, e.scale ?? scale), x: e.x, y: e.y, follow: e.follow ?? (e.x == nil))
    }
    if autoZoom {
      var bursts: [Segment] = []
      for click in session.events where click.kind == .click || click.kind == .rightClick || click.kind == .scroll {
        // Arrive as the click lands; let it sit long enough to read.
        let s = Segment(start: click.t - 0.45, end: click.t + 2.2, scale: scale, x: click.x, y: click.y, follow: true)
        if let last = bursts.last, s.start <= last.end + 0.9 {
          bursts[bursts.count - 1].end = s.end
        } else {
          bursts.append(s)
        }
      }
      let explicit = segments
      segments += bursts.filter { b in !explicit.contains { $0.start < b.end && b.start < $0.end } }
    }
    return segments.sorted { $0.start < $1.start }
  }
}

/// A piece of the master kept in the finished video.
struct Span {
  var start: Double
  var end: Double

  static func length(_ spans: [Span]) -> Double { spans.reduce(0) { $0 + $1.end - $1.start } }

  /// Everything, or with idle stretches longer than `cutIdle` cut to a beat.
  static func build(session: Session, cursor: CursorPath, zooms: [Segment], cutIdle: Double) -> [Span] {
    let duration = session.duration
    guard cutIdle > 0 else { return [Span(start: 0, end: duration)] }
    var active: [Double] = [0]
    for e in session.events where e.kind != .marker {
      // What an action does takes a moment to show.
      active += [e.t, e.t + 0.9]
    }
    for z in zooms { active += [z.start, z.start + 0.8, z.end, z.end + 0.8] }
    active += cursor.movingTimes()
    active = active.filter { $0 <= duration }.sorted()
    let beat = min(0.35, cutIdle / 2)
    var spans: [Span] = []
    var start = 0.0
    var previous = 0.0
    for t in active + [duration] {
      if t - previous > cutIdle {
        spans.append(Span(start: start, end: previous + beat))
        start = t - beat
      }
      previous = t
    }
    spans.append(Span(start: start, end: duration))
    return spans.filter { $0.end - $0.start > 0.001 }
  }

  /// Maps finished-video time to master time, for times that only grow.
  struct Cursor {
    private let spans: [Span]
    private var index = 0
    private var before = 0.0

    init(_ spans: [Span]) { self.spans = spans }

    mutating func source(at t: Double) -> Double {
      while index < spans.count - 1, t >= before + spans[index].end - spans[index].start {
        before += spans[index].end - spans[index].start
        index += 1
      }
      return min(spans[index].end, spans[index].start + t - before)
    }
  }
}

/// The cursor over time, with teleports (a script or agent that jumps the
/// mouse) turned into glides that arrive just as the jump did.
struct CursorPath {
  private let samples: [CursorSample]
  private var glides: [(start: Double, end: Double, from: CGPoint, to: CGPoint, bend: Double)] = []

  init(_ samples: [CursorSample], events: [Event], smooth: Bool) {
    self.samples = samples.sorted { $0.t < $1.t }
    guard smooth, self.samples.count > 2 else { return }
    var lastEnd = 0.0
    var steadySince = self.samples[0].t
    for i in 1..<self.samples.count {
      let a = self.samples[i - 1]
      let b = self.samples[i]
      let distance = hypot(b.x - a.x, b.y - a.y)
      if distance > 24 && b.t - a.t < 0.05 {
        let length = min(0.7, max(0.25, 0.22 + distance / 1800))
        let start = max(b.t - length, lastEnd, steadySince)
        if b.t - start > 0.08 {
          glides.append((start, b.t, CGPoint(x: a.x, y: a.y), CGPoint(x: b.x, y: b.y), (i % 2 == 0 ? 1 : -1) * 0.08))
          lastEnd = b.t
        }
      }
      if distance > 0.5 { steadySince = b.t }
    }
  }

  func position(at t: Double) -> CGPoint? {
    guard let first = samples.first else { return nil }
    if let g = glides.first(where: { $0.start <= t && t < $0.end }) {
      let u = (t - g.start) / (g.end - g.start)
      let e = u * u * u * (10 - 15 * u + 6 * u * u)
      let dx = g.to.x - g.from.x
      let dy = g.to.y - g.from.y
      let arc = sin(.pi * e) * g.bend
      return CGPoint(x: g.from.x + dx * e - dy * arc, y: g.from.y + dy * e + dx * arc)
    }
    if t <= first.t { return CGPoint(x: first.x, y: first.y) }
    var lo = 0
    var hi = samples.count - 1
    if t >= samples[hi].t { return CGPoint(x: samples[hi].x, y: samples[hi].y) }
    while hi - lo > 1 {
      let mid = (lo + hi) / 2
      if samples[mid].t <= t { lo = mid } else { hi = mid }
    }
    let a = samples[lo]
    let b = samples[hi]
    // A jump that isn't glided stays a jump, not a smear.
    if hypot(b.x - a.x, b.y - a.y) > 24 { return CGPoint(x: a.x, y: a.y) }
    let u = (t - a.t) / max(1e-6, b.t - a.t)
    return CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
  }

  /// When the cursor was moving, for keeping those moments uncut.
  func movingTimes() -> [Double] {
    var times: [Double] = []
    for i in 1..<max(1, samples.count) where hypot(samples[i].x - samples[i - 1].x, samples[i].y - samples[i - 1].y) > 0.6 {
      times.append(samples[i].t)
    }
    for g in glides { times += stride(from: g.start, through: g.end, by: 0.1).map { $0 } }
    return times
  }
}

/// The master's frames, read in order, holding the last one between them.
struct FrameSource {
  private let output: AVAssetReaderTrackOutput
  private var pending: CMSampleBuffer?
  private var current: CVPixelBuffer?
  private var origin: Double?

  init(output: AVAssetReaderTrackOutput) {
    self.output = output
    pending = output.copyNextSampleBuffer()
    if let p = pending { origin = CMSampleBufferGetPresentationTimeStamp(p).seconds }
  }

  mutating func frame(at s: Double) -> CVPixelBuffer? {
    guard let origin else { return current }
    while let p = pending, CMSampleBufferGetPresentationTimeStamp(p).seconds - origin <= s + 0.0005 || current == nil {
      current = CMSampleBufferGetImageBuffer(p)
      pending = output.copyNextSampleBuffer()
    }
    return current
  }
}
