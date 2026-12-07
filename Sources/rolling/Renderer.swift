import AVFoundation
import VideoToolbox
import CoreImage
import Metal

/// How a session is turned into the finished video. Every field is optional,
/// so the saved defaults, a script's or session's choices, and the command
/// line layer, each filling what the one above leaves unset.
struct RenderOptions: Codable, Equatable {
  /// Output size in pixels. When unset, the short side is 2160 for a Retina
  /// master (else 1080) and `aspect` sets the long one.
  var width: Int?
  var height: Int?
  /// `16:9` (default), `4:3`, `1:1`, `9:16`, `21:9`, or `window` to follow
  /// the window's own shape.
  var aspect: String?
  /// A preset (`dark`, `ink`, `ocean`…), `#rrggbb`, colours `#a,#b,#c`,
  /// `wallpaper`, a picture's path, or `none` for just the window.
  var background: String?
  /// Gradient direction in degrees, like CSS; 135 runs to the bottom-right.
  var backgroundAngle: Double?
  /// Blur for a picture or wallpaper, as a fraction of the short side.
  var backgroundBlur: Double?
  /// Darkens the background, 0 to 1.
  var backgroundDim: Double?
  /// Space around the window, as a fraction of the short side.
  var padding: Double?
  /// Window corner radius in points; unset keeps the window's own corners.
  var radius: Double?
  var shadow: Bool?
  /// 0 to 1.
  var shadowOpacity: Double?
  /// Shadow softness, as a fraction of the short side.
  var shadowSize: Double?
  var cursor: Bool?
  /// 1 is the size of the system cursor.
  var cursorScale: Double?
  var clicks: Bool?
  /// Shows key chords like ⌘K as they are pressed.
  var keys: Bool?
  /// Zooms in on every burst of clicks.
  var autoZoom: Bool?
  var zoomScale: Double?
  /// How long the camera takes to move to a zoom and back, in seconds (0.35).
  var zoomTime: Double?
  /// How the camera's moves ease: `snap` (default), `smooth`, `ease-in`,
  /// `ease-out`, `linear`, `natural`, `spring` or `cut`.
  var zoomCurve: String?
  /// How long a zoom on clicks stays in after the last click (2.2 s).
  var zoomHold: Double?
  /// Shortens any stretch longer than this many seconds with no input to a
  /// beat; 0 keeps every pause.
  var cutIdle: Double?
  /// Turns cursor jumps into glides that land as the click happens.
  var smoothCursor: Bool?
  /// Covers the pill macOS draws over a shared window's buttons with how
  /// they looked just before recording.
  var hideIndicator: Bool?
  /// false trims the window's title bar off, pill and all.
  var titleBar: Bool?
  /// Burns in captions of the narration, the word being said lit up.
  var captions: Bool?
  /// Puts the narration's audio in the video.
  var narration: Bool?
  /// Puts the app's sound in the video, when it was recorded with `--sound`.
  var sound: Bool?
  /// The captions' typeface: `system` (default), `rounded`, `serif`,
  /// `mono`, or an installed family such as `Avenir Next`.
  var captionFont: String?
  /// `regular`, `medium`, `semibold` (default), `bold` or `heavy`.
  var captionWeight: String?
  /// 1 is the default size, 3.6% of the video's short side; 0.5 to 2.
  var captionSize: Double?
  /// Words already said, `#rrggbb` (white).
  var captionColor: String?
  /// The word being said (`#ffd64a`).
  var captionHighlight: String?
  /// How strongly words still to come show, 0 to 1 (0.62).
  var captionUpcoming: Double?
  /// The plate behind the words (`#121217`).
  var captionPlate: String?
  /// 0 leaves the plate out and outlines the words instead (0.9).
  var captionPlateOpacity: Double?
  /// `bottom` (default) or `top`.
  var captionPosition: String?
  var fps: Int?
  /// `hevc` or `h264`.
  var codec: String?
  /// Bits per pixel per frame; 0.08 by default.
  var quality: Double?
  /// File name in the session folder, or a path.
  var output: String?
  /// A named look (`Presets`) that fills in what these leave unset, ahead
  /// of the saved defaults.
  var preset: String?

  /// These options, with `base` filling what they leave unset.
  func over(_ base: RenderOptions?) -> RenderOptions {
    guard let b = base else { return self }
    var r = self
    func fill<T>(_ path: WritableKeyPath<RenderOptions, T?>) {
      if r[keyPath: path] == nil { r[keyPath: path] = b[keyPath: path] }
    }
    fill(\.width); fill(\.height); fill(\.aspect); fill(\.background); fill(\.backgroundAngle)
    fill(\.backgroundBlur); fill(\.backgroundDim); fill(\.padding); fill(\.radius); fill(\.shadow)
    fill(\.shadowOpacity); fill(\.shadowSize); fill(\.cursor); fill(\.cursorScale); fill(\.clicks)
    fill(\.keys); fill(\.autoZoom); fill(\.zoomScale); fill(\.zoomTime); fill(\.zoomCurve); fill(\.zoomHold); fill(\.cutIdle); fill(\.smoothCursor)
    fill(\.hideIndicator); fill(\.titleBar); fill(\.captions); fill(\.narration); fill(\.sound)
    fill(\.captionFont); fill(\.captionWeight); fill(\.captionSize); fill(\.captionColor); fill(\.captionHighlight)
    fill(\.captionUpcoming); fill(\.captionPlate); fill(\.captionPlateOpacity); fill(\.captionPosition); fill(\.fps); fill(\.codec); fill(\.quality); fill(\.output); fill(\.preset)
    return r
  }

  /// The output size for a master of `master` pixels.
  func canvasSize(master: CGSize) -> CGSize {
    func even(_ v: Double) -> Double { Double(max(2, Int(v.rounded()) & ~1)) }
    if Backgrounds.kind(background) == .none {
      return CGSize(width: even(master.width), height: even(master.height))
    }
    if let width, let height { return CGSize(width: even(Double(width)), height: even(Double(height))) }
    let big = master.width >= 2400 || master.height >= 1600
    var short = Double(big ? 2160 : 1080)
    if aspect == "window" {
      // The window's own shape, with the padding around it.
      let pad = (padding ?? 0.075) * short
      if master.width >= master.height {
        return CGSize(width: even(master.width / master.height * (short - pad * 2) + pad * 2), height: short)
      }
      return CGSize(width: short, height: even(master.height / master.width * (short - pad * 2) + pad * 2))
    }
    let parts = (aspect ?? "16:9").split(separator: ":").compactMap { Double($0) }
    let (a, b) = parts.count == 2 && parts[0] > 0 && parts[1] > 0 ? (parts[0], parts[1]) : (16.0, 9.0)
    // One side given: the other follows the aspect.
    if let width { return CGSize(width: even(Double(width)), height: even(Double(width) * b / a)) }
    if let height { return CGSize(width: even(Double(height) * a / b), height: even(Double(height))) }
    if a < b { short = Double(big ? 2160 : 1080) }
    return a >= b ? CGSize(width: even(short * a / b), height: short) : CGSize(width: short, height: even(short * b / a))
  }
}

/// Composes the master into the finished video: background, shadow, the
/// window under a spring-driven camera, a drawn cursor, click rings and key
/// pills, re-timed so idle stretches are cut, encoded at a constant rate.
/// What one recording's renderers share, so a settings change only redoes
/// what it changed: the opened master, the sharing-pill patch, the clean
/// still, and backgrounds and shadows by what they were drawn from.
final class RenderCache: @unchecked Sendable {
  private let lock = NSLock()
  private var master: (AVURLAsset, AVAssetTrack)?
  private var patchFound: Pill??
  private var cleanStill: CIImage??
  private var pictures: [String: CIImage] = [:]
  private var order: [String] = []

  func master(_ open: () throws -> (AVURLAsset, AVAssetTrack)) rethrows -> (AVURLAsset, AVAssetTrack) {
    lock.lock(); defer { lock.unlock() }
    if let master { return master }
    let opened = try open()
    master = opened
    return opened
  }

  func patch(_ find: () -> Pill?) -> Pill? {
    lock.lock(); defer { lock.unlock() }
    if let patchFound { return patchFound }
    let found = find()
    patchFound = .some(found)
    return found
  }

  func clean(_ load: () -> CIImage?) -> CIImage? {
    lock.lock(); defer { lock.unlock() }
    if let cleanStill { return cleanStill }
    let loaded = load()
    cleanStill = .some(loaded)
    return loaded
  }

  /// A drawn picture by key, keeping the last few.
  func picture(_ key: String, _ draw: () -> CIImage?) -> CIImage? {
    lock.lock()
    if let hit = pictures[key] { lock.unlock(); return hit }
    lock.unlock()
    guard let drawn = draw() else { return nil }
    lock.lock(); defer { lock.unlock() }
    pictures[key] = drawn
    order.append(key)
    if order.count > 12 { pictures[order.removeFirst()] = nil }
    return drawn
  }
}

final class Renderer {
  /// One Core Image context for every renderer: making one is slow, and a
  /// fresh one starts with cold caches.
  private static let sharedContext: CIContext? = {
    guard let device = MTLCreateSystemDefaultDevice() else { return nil }
    return CIContext(mtlDevice: device, options: [
      .cacheIntermediates: false, .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
      .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
    ])
  }()

  private let session: Session
  private let dir: URL
  private let o: RenderOptions
  private let ctx: CIContext
  private let cache: RenderCache?
  private let space = CGColorSpace(name: CGColorSpace.sRGB)!

  private let fps: Int
  let canvas: CGRect
  private let none: Bool
  /// The background is a shader, drawn for each frame.
  private let moving: Bool
  /// The canvas's short side, which padding, shadow and pills are sized by.
  private let short: Double
  /// Window pixels to canvas pixels, before the camera.
  private var k = 1.0
  private var base = CGPoint.zero
  private var masterSize = CGSize.zero
  /// Master pixels trimmed off the top: the title bar, when it's left out.
  private var trim = 0.0
  /// The part of the master that's shown, in master pixels.
  private var shown: CGSize { CGSize(width: masterSize.width, height: masterSize.height - trim) }
  /// The window's own corner radius, in master pixels, when its title bar is
  /// trimmed: the cut edge is rounded to match its other corners.
  private var corner: Double?

  private let cursorPath: CursorPath
  /// The extra cursors of steps run together, each with when it shows.
  private let extraCursors: [(path: CursorPath, shown: [ClosedRange<Double>])]
  private let zooms: [Segment]
  /// How the camera moves, unless a zoom says otherwise.
  private let motion: Motion
  private let spans: [Span]
  private let clicks: [Event]
  private let keyEvents: [Event]
  /// The narration, as caption lines in master time.
  private let lines: [Caption]
  /// Whether the master holds the app's sound: it was recorded with `--sound`.
  let recordedSound: Bool
  /// The caption pictures drawn for the line on screen, by what they show:
  /// its words, and its plate apart, which changes far less often.
  private var captionArt: [String: (image: CIImage, margin: Double)] = [:]
  private var plateArt: [String: (image: CIImage, margin: Double)] = [:]
  private var captionArtLine = -1
  private lazy var captionStyle = CaptionStyle(o)
  /// Each caption line set in type, made as it's first needed.
  private var captionLayouts: [Int: CaptionLayout] = [:]
  /// The captions' type size, in pixels.
  private var captionPoints: Double { short * 0.036 * captionStyle.size }
  /// How wide a row of caption type runs: about 44 characters, inside the frame.
  private var captionMeasure: Double { min(canvas.width * 0.84, captionPoints * 22) }

  private let cursorArt = Overlays.cursor()
  /// Each extra cursor's arrow, in its own colour.
  private let extraArt = Overlays.extraColors.map { Overlays.cursor(fill: $0) }
  private let ring = Overlays.ring()
  private var pills: [String: CIImage] = [:]
  private var background: CIImage??
  private var shadow: CIImage??
  private var patch: Pill??
  /// The pills found so far, by window, while `patch` is still being looked for.
  private var pillsSeen: [Int: Pill] = [:]
  /// The clean still, decoded once: every frame of the first two seconds
  /// is held against it, and decoding it takes longer than drawing a frame.
  private lazy var clean: CIImage? = cache.map { $0.clean(loadClean) } ?? loadClean()
  /// The corner of the clean still each window's pill is looked for in, as
  /// pixels, by window.
  private var cleanCorners: [Int: [UInt8]] = [:]
  /// The zooms, planned as views once the window's place is known.
  private var shots: [Shot] = []
  /// The camera at each output frame, for frames played in any order.
  private var cameras: [Camera] = []

  /// The finished video's length, after idle cuts.
  var duration: Double { Span.length(spans) }

  init(session: Session, dir: URL, options: RenderOptions, cache: RenderCache? = nil) throws {
    self.session = session
    self.dir = dir
    o = options
    self.cache = cache
    guard let shared = Self.sharedContext else { throw RollingError("no Metal device") }
    ctx = shared
    fps = options.fps ?? session.fps
    none = Backgrounds.kind(options.background) == .none
    moving = Backgrounds.kind(options.background).moves
    let size = options.canvasSize(master: session.shown(options))
    canvas = CGRect(origin: .zero, size: size)
    short = min(size.width, size.height)

    cursorPath = CursorPath(session.cursor, events: session.events, smooth: options.smoothCursor ?? true)
    extraCursors = (session.cursors ?? []).map { samples in
      // Shown while it has samples: a gap of more than a moment is a pause
      // between steps run together.
      var shown: [ClosedRange<Double>] = []
      for sample in samples.sorted(by: { $0.t < $1.t }) {
        if let last = shown.last, sample.t - last.upperBound <= 0.25 {
          shown[shown.count - 1] = last.lowerBound...sample.t
        } else {
          shown.append(sample.t...sample.t)
        }
      }
      return (CursorPath(samples, events: [], smooth: false), shown)
    }
    clicks = session.events.filter { $0.kind == .click || $0.kind == .rightClick }
    keyEvents = session.events.filter { $0.kind == .key && $0.text != nil }
    do {
      // A line holds two rows of type at most.
      let style = CaptionStyle(options)
      let points = min(size.width, size.height) * 0.036 * style.size
      let measure = min(size.width * 0.84, points * 22)
      let perRow = measure / (points * 0.5)
      lines = Caption.lines(session.events, chars: max(24, min(84, Int(perRow * 1.84))))
    }
    recordedSound = Sound.recorded(in: dir.appendingPathComponent(session.video))
    motion = try Motion.of(options)
    zooms = Segment.build(
      session: session, autoZoom: options.autoZoom ?? false, scale: options.zoomScale ?? 1.8,
      motion: motion, hold: max(0, options.zoomHold ?? 2.2))
    spans = Span.build(
      session: session, cursor: cursorPath, zooms: zooms, cutIdle: options.cutIdle ?? 0, sound: options.sound ?? true)
  }

  private func openMaster() throws -> (AVURLAsset, AVAssetTrack) {
    let open = { [session, dir] () throws -> (AVURLAsset, AVAssetTrack) in
      let asset = AVURLAsset(url: dir.appendingPathComponent(session.video))
      guard let track = asset.tracks(withMediaType: .video).first else { throw RollingError("\(session.video) has no video") }
      return (asset, track)
    }
    let (asset, track) = try cache?.master(open) ?? open()
    masterSize = track.naturalSize
    trim = 0
    if o.titleBar == false {
      // Measured while recording; for older recordings, from where the pill
      // sits, as macOS centres it in the title bar.
      let find = { self.findPill(asset, track) }
      let bar = session.buttons == false ? 0 : session.titleBar ?? (cache.map { $0.patch(find) } ?? find()).map { ($0.top + $0.bottom) / session.scale }
      // A point more takes the hairline along the title bar's bottom.
      trim = bar.map { $0 > 0 ? min(($0 + 1) * session.scale, masterSize.height / 2).rounded() : 0 } ?? 0
      if trim > 0, session.alpha { corner = ownCorner() }
    }
    // Fit the window inside the padding, centred.
    if none {
      k = canvas.width / shown.width
    } else {
      let pad = (o.padding ?? 0.075) * short
      // Captions below or above the window get a band of their own, the
      // window moved and made smaller as it needs to be.
      let (under, over) = captionBands()
      let bottom = max(pad, under), top = max(pad, over)
      k = min((canvas.width - pad * 2) / shown.width, (canvas.height - bottom - top) / shown.height)
      var y = (canvas.height - shown.height * k) / 2
      if y < under || canvas.height - y - shown.height * k < over { y = bottom + (canvas.height - bottom - top - shown.height * k) / 2 }
      base = CGPoint(x: ((canvas.width - shown.width * k) / 2).rounded(), y: y.rounded())
    }
    shots = planShots()
    return (asset, track)
  }

  /// One finished frame: `window` as captured at master time `s`, seen
  /// through `camera`.
  private func compose(_ captured: CIImage, at s: Double, time t: Double, camera: Camera) -> CIImage {
    // Its soft edge, which the encoder leaves brighter than its alpha allows,
    // is held to its alpha as `Resample` places it.
    var window = captured
    var cover: Pill?
    if patch == nil {
      // The pill can fade in after the first frame, and each window's in
      // its own time, growing as it comes: look for the first two seconds,
      // keeping each window's biggest cover.
      if !coversPill {
        patch = .some(nil)
      } else {
        pillsSeen.merge(indicatorPatches(window)) { Pill.bigger($0, $1) }
        let found = Self.combine(pillsSeen)
        if s > 2 { patch = .some(found) } else { cover = found }
      }
    }
    if let p = patch ?? cover { window = covered(window, with: p, at: s) }
    if trim > 0 { window = window.cropped(to: CGRect(origin: .zero, size: shown)) }
    // A window's own rounded corners went with its title bar: round the cut
    // edge to match.
    if !none, o.radius != nil || !session.alpha || trim > 0 { window = rounded(window) }
    let placed = window.transformed(by: CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: base.x, ty: base.y))
    let draw = { [o, canvas, ctx] (time: Double) in
      Backgrounds.image(
        Backgrounds.kind(o.background), size: canvas.size, angle: o.backgroundAngle ?? 135,
        blur: o.backgroundBlur ?? 0, dim: o.backgroundDim ?? 0, context: ctx, time: time)
    }
    if moving {
      // A shader: drawn again at this moment of the finished video.
      background = .some(draw(t))
    } else if background == nil {
      let key = "bg|\(o.background ?? "")|\(canvas.size)|\(o.backgroundAngle ?? 135)|\(o.backgroundBlur ?? 0)|\(o.backgroundDim ?? 0)"
      background = .some(cache.map { $0.picture(key, { resident(draw(0)) }) } ?? resident(draw(0)))
    }
    if shadow == nil {
      if none || !(o.shadow ?? true) {
        shadow = .some(nil)
      } else {
        let key = "shadow|\(canvas.size)|\(placed.extent)|\(o.radius ?? -1)|\(o.shadowOpacity ?? 0.62)|\(o.shadowSize ?? 0.022)"
        shadow = .some(cache.map { $0.picture(key) { resident(makeShadow(placed)) } } ?? resident(makeShadow(placed)))
      }
    }

    var scene = (background ?? nil) ?? CIImage(color: .clear).cropped(to: canvas)
    if let shadow = shadow ?? nil { scene = shadow.composited(over: scene) }
    let offset = camera.offset(canvas: canvas)
    let zoom = CGAffineTransform(a: camera.zoom, b: 0, c: 0, d: camera.zoom, tx: offset.x, ty: offset.y)
    var frame = scene.transformed(by: zoom).cropped(to: canvas)
    // The window goes from the master to the frame in one Lanczos pass, fit
    // and camera together, rather than resampled twice and bilinearly.
    let shown = Resample.lanczos(
      window, scale: k * camera.zoom, translate: CGPoint(x: base.x * camera.zoom + offset.x, y: base.y * camera.zoom + offset.y))
    frame = shown.cropped(to: canvas).composited(over: frame)
    frame = overlays(at: s).transformed(by: zoom).cropped(to: canvas).composited(over: frame)
    var lift = 0.0
    let pill = o.keys ?? true ? keyPill(at: s) : nil
    if o.captions ?? true, let caption = caption(at: s) {
      frame = caption.image.composited(over: frame)
      // A key chord shows above a caption at the foot of the frame, when
      // the two would meet.
      if let pill, caption.plate.midY < canvas.height / 2, caption.plate.minY < short * 0.2,
        caption.plate.minX < pill.extent.maxX, pill.extent.minX < caption.plate.maxX
      {
        lift = max(0, caption.plate.maxY - short * 0.04)
      }
    }
    if let pill {
      frame = pill.transformed(by: CGAffineTransform(translationX: 0, y: lift.rounded())).composited(over: frame)
    }
    if none { frame = frame.composited(over: CIImage(color: .black).cropped(to: canvas)) }
    return frame
  }

  /// One finished frame at `t` seconds into the finished video, as a picture
  /// at most `width` pixels wide.
  func preview(at t: Double, width: Int? = nil) throws -> CGImage {
    let (asset, track) = try openMaster()
    var timeline = Span.Cursor(spans)
    let dt = 1 / Double(fps)
    var camera = Camera(canvas: canvas)
    // The camera is springs: play them up to `t` to know where it is.
    let steps = Int((min(t, duration) / dt).rounded())
    var s = timeline.source(at: 0)
    for n in 0...max(0, steps) {
      s = timeline.source(at: Double(n) * dt)
      camera.step(toward: view(at: s), dt: dt)
    }
    let generator = AVAssetImageGenerator(asset: asset)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 600)
    let time = CMTimeAdd(track.timeRange.start, CMTime(seconds: s, preferredTimescale: 600))
    let still = try generator.copyCGImage(at: time, actualTime: nil)
    let frame = compose(CIImage(cgImage: still), at: s, time: t, camera: camera)
    let scale = width.map { min(1, Double($0) / canvas.width) } ?? 1
    let scaled = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let rect = CGRect(x: 0, y: 0, width: (canvas.width * scale).rounded(), height: (canvas.height * scale).rounded())
    guard let image = ctx.createCGImage(scaled, from: rect, format: .RGBA8, colorSpace: space) else {
      throw RollingError("couldn't draw the preview")
    }
    return image
  }

  // MARK: Live playback

  /// The pieces of the master the finished video keeps.
  var timeline: [Span] { spans }
  /// Whether frames cover macOS's sharing pill: asked for, and the window
  /// had buttons for it to sit over.
  private var coversPill: Bool { (o.hideIndicator ?? true) && session.buttons != false }

  /// Whether `liveAsset` carries the narration's audio.
  var narrated: Bool { o.narration ?? true }
  /// Whether the video carries the app's sound.
  var sounded: Bool { recordedSound && (o.sound ?? true) }

  /// Where each narration line starts in the finished video, in seconds:
  /// negative for one begun before the first frame.
  var narrationStarts: [(event: Event, start: Double)] {
    session.events.filter { $0.kind == .say }.map { ($0, $0.t < 0 ? $0.t : Span.output(spans, at: $0.t)) }
  }

  /// The caption cues in finished-video time, as the `.srt` and `.vtt` say them.
  var captionCues: [(start: Double, end: Double, text: String)] {
    lines.compactMap { line in
      let a = Span.output(spans, at: max(0, line.shown.lowerBound))
      let b = min(duration, Span.output(spans, at: line.shown.upperBound))
      return b > a ? (a, b, line.words.map(\.text).joined(separator: " ")) : nil
    }
  }

  /// The caption on screen at finished-video time `t` and the word lit in
  /// it, found as a frame finds it: through master time.
  func shownCaption(at t: Double) -> (text: String, lit: Int)? {
    guard captioned else { return nil }
    let s = Span.source(spans, at: t)
    guard let i = lines.lastIndex(where: { $0.shown.lowerBound <= s }), lines[i].shown.contains(s) else { return nil }
    let line = lines[i]
    return (line.words.map(\.text).joined(separator: " "), line.words.lastIndex(where: { $0.start <= s }) ?? -1)
  }

  /// Whether frames burn captions in.
  var captioned: Bool { o.captions ?? true }

  /// Each caption word's start in finished-video time, line by line.
  var captionWords: [(line: String, index: Int, start: Double)] {
    lines.flatMap { line in
      let text = line.words.map(\.text).joined(separator: " ")
      return line.words.enumerated().map { (text, $0.offset, Span.output(spans, at: $0.element.start)) }
    }
  }

  /// The finished video's path.
  var output: URL { outputURL() }

  /// Gets ready to draw any frame on request: the master's geometry, the
  /// camera's whole path, the sharing-pill patch, and the background and
  /// shadow.
  func prepareLive() throws {
    let (asset, track) = try openMaster()
    var timeline = Span.Cursor(spans)
    let dt = 1 / Double(fps)
    var camera = Camera(canvas: canvas)
    let count = max(1, Int((duration * Double(fps)).rounded()))
    cameras.reserveCapacity(count + 1)
    for n in 0...count {
      let s = timeline.source(at: Double(n) * dt)
      camera.step(toward: view(at: s), dt: dt)
      cameras.append(camera)
    }
    if !coversPill {
      patch = .some(nil)
    } else {
      let find = { self.findPill(asset, track) }
      patch = .some(cache.map { $0.patch(find) } ?? find())
    }
    if let clean { _ = compose(clean, at: 0, time: 0, camera: Camera(canvas: canvas)) }
  }

  /// The finished frame at `t` seconds, from `captured`, the master's frame
  /// for that moment.
  func liveFrame(_ captured: CIImage, at t: Double) -> CIImage {
    let camera = cameras.isEmpty ? Camera(canvas: canvas) : cameras[min(cameras.count - 1, max(0, Int((t * Double(fps)).rounded())))]
    let window = captured.transformed(by: CGAffineTransform(translationX: -captured.extent.minX, y: -captured.extent.minY))
    return compose(window, at: Span.source(spans, at: t), time: t, camera: camera)
  }

  /// The master cut down to the finished timeline, for a player.
  func liveAsset() throws -> AVAsset {
    let (asset, track) = try openMaster()
    // A track holds its asset weakly: keep the asset alive while cutting.
    defer { withExtendedLifetime(asset) {} }
    let composition = AVMutableComposition()
    guard let out = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
      throw RollingError("can't make a player for \(session.video)")
    }
    var at = CMTime.zero
    for span in spans {
      let range = CMTimeRange(
        start: CMTimeAdd(track.timeRange.start, CMTime(seconds: span.start, preferredTimescale: 6000)),
        duration: CMTime(seconds: span.end - span.start, preferredTimescale: 6000)
      ).intersection(track.timeRange)
      guard range.duration > .zero else { continue }
      try out.insertTimeRange(range, of: track, at: at)
      at = CMTimeAdd(at, range.duration)
    }
    // The app's sound, cut as the frames are.
    if sounded, let audio = asset.tracks(withMediaType: .audio).first,
      let sound = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
    {
      var placed = 0.0
      for span in spans {
        let wanted = CMTimeRange(
          start: CMTimeAdd(track.timeRange.start, CMTime(seconds: span.start, preferredTimescale: 48000)),
          duration: CMTime(seconds: span.end - span.start, preferredTimescale: 48000))
        let range = wanted.intersection(audio.timeRange)
        if range.duration > .zero {
          let lead = CMTimeSubtract(range.start, wanted.start)
          try? sound.insertTimeRange(range, of: audio, at: CMTimeAdd(CMTime(seconds: placed, preferredTimescale: 48000), lead))
        }
        placed += span.end - span.start
      }
    }
    // The narration, one track per clip: the player mixes them.
    if o.narration ?? true {
      for said in session.events where said.kind == .say {
        guard let url = Soundtrack.clip(said, in: dir) else { continue }
        let clip = AVURLAsset(url: url)
        guard let audio = clip.tracks(withMediaType: .audio).first,
          let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { continue }
        // Begun before the first frame: its start is left out.
        let begin = said.t < 0 ? 0 : Span.output(spans, at: said.t)
        let skip = CMTime(seconds: max(0, -said.t), preferredTimescale: 48000)
        let start = CMTime(seconds: begin, preferredTimescale: 48000)
        let room = CMTimeSubtract(at, start)
        let left = CMTimeSubtract(audio.timeRange.duration, skip)
        guard room > .zero, left > .zero else { continue }
        let range = CMTimeRange(start: CMTimeAdd(audio.timeRange.start, skip), duration: CMTimeMinimum(left, room))
        try? track.insertTimeRange(range, of: audio, at: start)
      }
    }
    return composition
  }

  private func findPill(_ asset: AVAsset, _ track: AVAssetTrack) -> Pill? {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 600)
    // The pill can fade in after the first frame, and each window's in its
    // own time. It grows as it comes in, so each window keeps the biggest
    // cover found: one taken mid-way leaves a sliver of the pill showing.
    var found: [Int: Pill] = [:]
    for s in stride(from: 0.0, through: 2.0, by: 0.25) {
      let time = CMTimeAdd(track.timeRange.start, CMTime(seconds: s, preferredTimescale: 600))
      guard let cg = try? generator.copyCGImage(at: time, actualTime: nil) else { continue }
      found.merge(indicatorPatches(CIImage(cgImage: cg))) { Pill.bigger($0, $1) }
    }
    return Self.combine(found)
  }

  /// Pills found in several windows as one patch; its top and bottom are
  /// the first window's.
  private static func combine(_ pills: [Int: Pill]) -> Pill? {
    let sorted = pills.sorted { $0.key < $1.key }.map(\.value)
    guard let first = sorted.first else { return nil }
    let patch = sorted.dropFirst().reduce(first.patch) { $1.patch.composited(over: $0) }
    var pill = Pill(patch: patch, top: first.top, bottom: first.bottom)
    if pills.count > 1 || pills.keys.first != 0 { pill.parts = pills.mapValues(\.patch) }
    return pill
  }

  /// `window` with `pill` over macOS's pill. With several windows, each
  /// window's cover goes where that window's top-left corner is at `s`, as
  /// the pill goes with it when it moves or changes size.
  private func covered(_ window: CIImage, with pill: Pill, at s: Double) -> CIImage {
    guard let parts = pill.parts, let windows = session.windows else { return pill.patch.composited(over: window) }
    var out = window
    for (i, part) in parts where i < windows.count {
      let w = windows[i]
      let f = w.frame(at: s)
      // Core Image counts up from the bottom.
      let moved = part.transformed(by: CGAffineTransform(translationX: (f.minX - w.x) * session.scale, y: -(f.minY - w.y) * session.scale))
      out = moved.cropped(to: window.extent).composited(over: out)
    }
    return out
  }

  private func loadClean() -> CIImage? {
    guard let source = CGImageSourceCreateWithURL(dir.appendingPathComponent("clean.png") as CFURL, nil),
      let cg = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return CIImage(cgImage: cg)
  }

  /// ROLLING_CAMERA_LOG=FILE writes the camera's zoom and offset for every
  /// frame, to measure how it moves.
  private let cameraLog: FileHandle? = ProcessInfo.processInfo.environment["ROLLING_CAMERA_LOG"].flatMap {
    FileManager.default.createFile(atPath: $0, contents: nil)
    return FileHandle(forWritingAtPath: $0)
  }

  /// Renders and returns the finished file, reporting progress from 0 to 1.
  func run(progress: ((Double) -> Void)? = nil) throws -> URL {
    let (asset, track) = try openMaster()
    let reader = try AVAssetReader(asset: asset)
    // Frames stay in GPU memory from the decoder to the encoder: IOSurface
    // buffers Metal can read and write in place, never copied through the CPU.
    // A master with no see-through corners (an app's region, a display) is
    // read in the decoder's own format, and Core Image turns it to colours
    // as it draws; asked for BGRA, the decoder converts every frame first.
    // One with corners needs its alpha, which only BGRA carries here.
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
      kCVPixelBufferPixelFormatTypeKey as String: session.alpha ? kCVPixelFormatType_32BGRA : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    guard reader.startReading() else { throw RollingError("can't read \(session.video): \(reader.error?.localizedDescription ?? "")") }

    let url = outputURL()
    let expected = Int64(bitrate / 8 * duration)
    let keepFree = Limits.saved.keepFree
    if !Disk.ignoring, let free = Disk.free(url), free < expected + keepFree {
      throw RollingError("not enough space to render \(url.lastPathComponent): it needs about \(Disk.size(expected)) with \(Disk.size(keepFree)) kept free, and \(Disk.size(free)) is free")
    }
    // Rendered beside the output and moved over it once finished, so a
    // render that fails or is stopped leaves the last video as it was.
    let partial = url.deletingLastPathComponent()
      .appendingPathComponent(".\(url.deletingPathExtension().lastPathComponent).rendering.\(url.pathExtension)")
    try? FileManager.default.removeItem(at: partial)
    let writer = try AVAssetWriter(outputURL: partial, fileType: url.pathExtension == "mov" ? .mov : .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings())
    input.expectsMediaDataInRealTime = false
    // Frames are drawn straight into the encoder's own format (4:2:0 video
    // range). Handed BGRA, the encoder converts every frame itself, on the
    // thread that hands it over: a third of a 4K render's time.
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
      kCVPixelBufferWidthKey as String: Int(canvas.width), kCVPixelBufferHeightKey as String: Int(canvas.height),
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ])
    writer.add(input)
    guard writer.startWriting() else { throw RollingError("can't write \(url.lastPathComponent): \(writer.error?.localizedDescription ?? "")") }
    writer.startSession(atSourceTime: .zero)

    // Asked for once: asking each frame waits on a lock the encoder holds.
    guard let pool = adaptor.pixelBufferPool else { throw RollingError("the writer has no buffers: \(writer.error?.localizedDescription ?? "")") }
    // Asking macOS how much space is free takes a good part of a frame's
    // time, so it's asked off to the side, about once a second.
    let room = Disk.Watch(partial, floor: Disk.ignoring ? Disk.emergency : keepFree / 2)
    defer { room.stop() }
    var frames = FrameSource(output: output)
    var camera = Camera(canvas: canvas)
    let total = duration
    let count = max(1, Int((total * Double(fps)).rounded()))
    let dt = 1 / Double(fps)
    var timeline = Span.Cursor(spans)
    let began = Date()
    var lastReport = Date()
    // A frame goes through three stages, each on its own thread, so none
    // waits on another: this thread decodes it and builds its recipe; Core
    // Image draws it, up to `depth` at once (handing one over takes a few
    // milliseconds, half of them waiting for the GPU to take it); and the
    // writer hands the drawn frames to the encoder, in order.
    let depth = 6
    let slots = DispatchSemaphore(value: depth)
    let workers = DispatchQueue(label: "rolling.render", qos: .userInitiated, attributes: .concurrent)
    let writing = DispatchQueue(label: "rolling.write", qos: .userInitiated)
    let failure = Failure()
    do {
      for n in 0..<count {
        if let error = failure.first { throw error }
        if let free = room.low {
          throw RollingError("stopped rendering: the disk is nearly full (\(Disk.size(free)) free)")
        }
        let s = timeline.source(at: Double(n) * dt)
        guard let pixels = frames.frame(at: s) else { continue }
        camera.step(toward: view(at: s), dt: dt)
        if let log = cameraLog {
          let off = camera.offset(canvas: canvas)
          log.write(Data(String(format: "%d %.5f %.2f %.2f\n", n, camera.zoom, off.x, off.y).utf8))
        }
        let frame = compose(CIImage(cvPixelBuffer: pixels), at: s, time: Double(n) * dt, camera: camera)

        // No more than `depth` frames drawn and not yet written.
        slots.wait()
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        guard let out else {
          slots.signal()
          throw RollingError("out of frame buffers")
        }
        // How Core Image turns its colours into the buffer's: as the file says.
        CVBufferSetAttachment(out, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(out, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(out, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        let drawn = DispatchSemaphore(value: 0)
        workers.async { [ctx, canvas, space] in
          let destination = CIRenderDestination(pixelBuffer: out)
          destination.colorSpace = space
          do {
            _ = try ctx.startTask(toRender: frame, from: canvas, to: destination, at: .zero).waitUntilCompleted()
          } catch {
            failure.note(error)
          }
          drawn.signal()
        }
        writing.async { [fps] in
          defer { slots.signal() }
          drawn.wait()
          guard failure.first == nil else { return }
          while !input.isReadyForMoreMediaData { pause(0.001) }
          if !adaptor.append(out, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))) {
            failure.note(RollingError("writing frame \(n) failed: \(writer.error?.localizedDescription ?? "")"))
          }
        }
        if Date().timeIntervalSince(lastReport) > 0.25 {
          lastReport = Date()
          let done = Double(n) / Double(count)
          if let progress { progress(done) } else { tell(String(format: "\rrendering %3.0f%%", done * 100)) }
        }
      }
      writing.sync {}
      if let error = failure.first { throw error }
      input.markAsFinished()
      let done = DispatchSemaphore(value: 0)
      writer.finishWriting { done.signal() }
      done.wait()
      reader.cancelReading()
      guard writer.status == .completed else { throw RollingError("finishing \(url.lastPathComponent) failed: \(writer.error?.localizedDescription ?? "")") }
      if FileManager.default.fileExists(atPath: url.path) {
        _ = try FileManager.default.replaceItemAt(url, withItemAt: partial)
      } else {
        try FileManager.default.moveItem(at: partial, to: url)
      }
    } catch {
      // Frames still on their way are let finish before the file goes.
      failure.note(error)
      writing.sync {}
      if writer.status == .writing { writer.cancelWriting() }
      reader.cancelReading()
      try? FileManager.default.removeItem(at: partial)
      if progress == nil { tell("\n") }
      throw error
    }
    if sounded || (!lines.isEmpty && narrated) {
      try Soundtrack(session: session, dir: dir, spans: spans, narration: narrated, sound: sounded).add(to: url)
    }
    if !lines.isEmpty {
      try writeCaptionFiles(beside: url)
    } else if url.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL {
      // No narration now: captions left from an earlier render would no
      // longer match. Only in the recording's own folder, where they're Rolling's.
      for ext in ["srt", "vtt"] { try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension(ext)) }
    }
    progress?(1)
    let took = Date().timeIntervalSince(began)
    if progress == nil { tell("\r") }
    print(String(format: "rendered %@: %.1fs at %dx%d %dfps (cut %.1fs of idle) in %.1fs", url.path, total, Int(canvas.width), Int(canvas.height), fps, session.duration - total, took))
    return url
  }

  /// Writes the captions as `.srt` and `.vtt` beside `url`, in finished-video time.
  private func writeCaptionFiles(beside url: URL) throws {
    func stamp(_ t: Double, _ comma: Bool) -> String {
      let ms = Int((max(0, t) * 1000).rounded())
      return String(format: "%02d:%02d:%02d%@%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, comma ? "," : ".", ms % 1000)
    }
    var srt = "", vtt = "WEBVTT\n\n"
    for (n, cue) in captionCues.enumerated() {
      srt += "\(n + 1)\n\(stamp(cue.start, true)) --> \(stamp(cue.end, true))\n\(cue.text)\n\n"
      vtt += "\(stamp(cue.start, false)) --> \(stamp(cue.end, false))\n\(cue.text)\n\n"
    }
    let stem = url.deletingPathExtension()
    try srt.write(to: stem.appendingPathExtension("srt"), atomically: true, encoding: .utf8)
    try vtt.write(to: stem.appendingPathExtension("vtt"), atomically: true, encoding: .utf8)
  }

  private func outputURL() -> URL {
    let name = o.output ?? "demo.mp4"
    return name.hasPrefix("/") ? URL(fileURLWithPath: name) : dir.appendingPathComponent(name)
  }

  /// The final's average bits per second.
  private var bitrate: Double { canvas.width * canvas.height * Double(fps) * (o.quality ?? 0.08) }

  private func outputSettings() -> [String: Any] {
    let h264 = o.codec == "h264"
    var compression: [String: Any] = [
      AVVideoAverageBitRateKey: bitrate,
      AVVideoExpectedSourceFrameRateKey: fps,
      AVVideoMaxKeyFrameIntervalKey: fps * 2,
      // The hardware encoder is the export's limit (the GPU draws 4K frames
      // at about 470 a second; the encoder takes 60). Speed first encodes
      // 4K60 in 0.6 of real time instead of 1.05, at the same bitrate and
      // within 47 dB PSNR of the slower setting: no visible difference.
      kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality as String: true,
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

  private func rounded(_ image: CIImage) -> CIImage {
    let r = o.radius.map { $0 * session.scale } ?? corner ?? 12 * session.scale
    guard r > 0 else { return image }
    let mask = CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
      "inputExtent": CIVector(cgRect: image.extent), "inputRadius": r, "inputColor": CIColor.white,
    ])!.outputImage!
    return image.applyingFilter("CIBlendWithMask", parameters: [
      kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: image.extent), kCIInputMaskImageKey: mask,
    ])
  }

  /// The window's corner radius in master pixels, from its bottom-left
  /// corner in the clean still: the run of see-through pixels along the
  /// diagonal is the radius times (√2 − 1).
  private func ownCorner() -> Double? {
    guard let image = clean else { return nil }
    let n = Int(min(80 * session.scale, image.extent.width, image.extent.height))
    var data = [UInt8](repeating: 0, count: n * n * 4)
    ctx.render(image, toBitmap: &data, rowBytes: n * 4, bounds: CGRect(x: 0, y: 0, width: n, height: n), format: .RGBA8, colorSpace: space)
    // Bitmap rows run top-down: the corner is the last row's first pixel.
    var run = 0
    while run < n, data[((n - 1 - run) * n + run) * 4 + 3] < 128 { run += 1 }
    guard run > 0, run < n else { return nil }
    return Double(run) * 2.squareRoot() / (2.squareRoot() - 1)
  }

  /// `image` drawn once into GPU memory, for a layer that is the same every
  /// frame. A picture made on the CPU is otherwise copied up to the GPU
  /// again for every frame it's in: at 4K, tens of megabytes a frame.
  private func resident(_ image: CIImage?) -> CIImage? {
    guard let image else { return nil }
    let area = image.extent.intersection(canvas).integral
    guard !area.isEmpty, !area.isInfinite else { return image }
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, Int(area.width), Int(area.height), kCVPixelFormatType_32BGRA, [
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ] as CFDictionary, &buffer)
    guard let buffer else { return image }
    let destination = CIRenderDestination(pixelBuffer: buffer)
    destination.colorSpace = space
    // Premultiplied, as Core Image works, so soft edges stay soft.
    destination.alphaMode = .premultiplied
    let moved = image.transformed(by: CGAffineTransform(translationX: -area.minX, y: -area.minY))
    guard (try? ctx.startTask(toRender: moved, from: CGRect(origin: .zero, size: area.size), to: destination, at: .zero).waitUntilCompleted()) != nil
    else { return image }
    return CIImage(cvPixelBuffer: buffer, options: [.colorSpace: space])
      .transformed(by: CGAffineTransform(translationX: area.minX, y: area.minY))
  }

  private func makeShadow(_ placed: CIImage) -> CIImage? {
    let blur = short * (o.shadowSize ?? 0.022)
    let opacity = min(1, max(0, o.shadowOpacity ?? 0.62))
    guard opacity > 0 else { return nil }
    let dark = placed.applyingFilter("CIColorMatrix", parameters: [
      "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
      "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: opacity),
    ])
    // Pad with clear rather than clamping: clamping smears the window's edge
    // outwards and the shadow turns into a box.
    let room = placed.extent.insetBy(dx: -blur * 3, dy: -blur * 3)
    let padded = dark.composited(over: CIImage(color: .clear).cropped(to: room))
    let soft = padded.applyingGaussianBlur(sigma: max(0.5, blur)).cropped(to: room)
      .transformed(by: CGAffineTransform(translationX: 0, y: -blur * 0.7))
    let area = soft.extent.intersection(canvas)
    guard let cg = ctx.createCGImage(soft, from: area) else { return nil }
    return CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: area.minX, y: area.minY))
  }

  /// The pill macOS draws over a shared window's buttons, found in `frame`;
  /// over each window's when several apps were recorded together, by its
  /// place in `session.windows` (0 for the one window).
  private func indicatorPatches(_ frame: CIImage) -> [Int: Pill] {
    guard let clean, clean.extent.size == frame.extent.size else { return [:] }
    guard let windows = session.windows else {
      return indicatorPatch(firstFrame: frame, clean: clean, window: 0, corner: .zero, size: frame.extent.size).map { [0: $0] } ?? [:]
    }
    var out: [Int: Pill] = [:]
    for (i, w) in windows.enumerated() {
      out[i] = indicatorPatch(
        firstFrame: frame, clean: clean, window: i, corner: CGPoint(x: w.x * session.scale, y: w.y * session.scale),
        size: CGSize(width: w.width * session.scale, height: w.height * session.scale))
    }
    return out
  }

  /// The pill in the window whose top-left corner is at `corner` (master
  /// pixels from the top-left), found by where a frame differs from the
  /// clean still in that corner: the first band of rows that differ, from
  /// the top. The window's content below the title bar may change too (an
  /// animation, a video); a row that matches between them ends the band, so
  /// that never counts as the pill.
  private func indicatorPatch(firstFrame: CIImage, clean: CIImage, window: Int, corner: CGPoint, size: CGSize) -> Pill? {
    // The pill sits over the traffic lights. With several windows, only
    // that far: a toolbar beside it (Finder's glass one) changes too, and
    // would make what changed too big to be the pill.
    let reach = session.windows == nil ? 220.0 : 120
    let w = Int(min(size.width, firstFrame.extent.width - corner.x, reach * session.scale))
    let h = Int(min(size.height, firstFrame.extent.height - corner.y, 64 * session.scale))
    guard w > 0, h > 0 else { return nil }
    // Core Image counts up from the bottom.
    let edge = firstFrame.extent.height - corner.y
    let region = CGRect(x: corner.x, y: edge - Double(h), width: Double(w), height: Double(h))
    func pixels(_ image: CIImage) -> [UInt8] {
      var data = [UInt8](repeating: 0, count: w * h * 4)
      ctx.render(image, toBitmap: &data, rowBytes: w * 4, bounds: region, format: .RGBA8, colorSpace: space)
      return data
    }
    let a = pixels(firstFrame)
    // The still never changes: its corner is read once, not for every frame.
    let b = cleanCorners[window] ?? pixels(clean)
    cleanCorners[window] = b
    // Bitmap rows run top-down.
    var minX = w, maxX = -1, top = -1, bottom = -1
    // With several windows, from a little below the window's top edge: what
    // shows past its rounded corners there can change, and the pill never
    // reaches the edge.
    let skip = session.windows == nil ? 0 : min(h, Int(3 * session.scale))
    // With several windows, a row counts once a few pixels in it changed: a
    // stray one at a window's edge isn't the pill, whose rows change by dozens.
    let enough = session.windows == nil ? 1 : 4
    for y in skip..<h {
      var count = 0, lo = w, hi = -1
      for x in 0..<w {
        let i = (y * w + x) * 4
        // Past a window's rounded corner: whatever shows there isn't the pill.
        if a[i + 3] < 200 || b[i + 3] < 200 { continue }
        let d = max(abs(Int(a[i]) - Int(b[i])), abs(Int(a[i + 1]) - Int(b[i + 1])), abs(Int(a[i + 2]) - Int(b[i + 2])))
        if d > 14 {
          count += 1
          lo = min(lo, x)
          hi = max(hi, x)
        }
      }
      if count >= enough {
        if top < 0 { top = y }
        bottom = y
        minX = min(minX, lo)
        maxX = max(maxX, hi)
      } else if top >= 0 {
        // With several windows, a band that starts well clear of the window's
        // left edge is a toolbar button that changed, not the pill over the
        // traffic lights: look on below it.
        guard session.windows != nil, Double(minX) > 40 * session.scale else { break }
        minX = w
        maxX = -1
        top = -1
        bottom = -1
      }
    }
    guard top >= 0 else { return nil }
    // The pill's soft edge fades below any threshold; take a little extra.
    let margin = 7 * session.scale
    let box = CGRect(
      x: corner.x + Double(minX) - margin, y: edge - Double(bottom + 1) - margin,
      width: Double(maxX - minX + 1) + margin * 2, height: Double(bottom - top + 1) + margin * 2
    ).intersection(firstFrame.extent)
      // Only over this window: past its edge is another's, or the background.
      .intersection(CGRect(x: corner.x, y: edge - size.height, width: size.width, height: size.height))
    // Too large to be the pill: something else changed; leave the frame be.
    guard box.width < 160 * session.scale, box.height < 48 * session.scale else { return nil }
    return Pill(patch: clean.cropped(to: box), top: Double(top), bottom: Double(bottom + 1))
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
    // Click rings are off unless asked for: the cursor pressing in shows a
    // click well enough.
    if o.clicks ?? false {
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
    if o.cursor ?? true {
      // Extra cursors fade in where they start and out where they end.
      for (i, extra) in extraCursors.enumerated() {
        guard let span = extra.shown.first(where: { s >= $0.lowerBound - 0.01 && s <= $0.upperBound + 0.3 }),
          let p = extra.path.position(at: min(s, span.upperBound))
        else { continue }
        let alpha = min(1, (s - span.lowerBound) / 0.2, (span.upperBound + 0.3 - s) / 0.3)
        let art = extraArt[i % extraArt.count]
        layer = cursor(at: p, s: s, alpha: max(0, alpha), only: true, art: art).composited(over: layer)
      }
      if let p = cursorPath.position(at: s) {
        layer = cursor(at: p, s: s, alpha: 1, only: !extraCursors.isEmpty).composited(over: layer)
      }
    }
    return layer
  }

  /// The cursor drawn at `p` (window points) at master time `s`, pressing
  /// in as it clicks; `only` its own clicks, those near it, when there are
  /// several cursors.
  private func cursor(at p: CGPoint, s: Double, alpha: Double, only near: Bool, art: Overlays.Cursor? = nil) -> CIImage {
    let cursorArt = art ?? self.cursorArt
    let empty = CIImage(color: .clear).cropped(to: canvas)
    guard p.x >= -2, p.y >= -2, p.x <= session.width + 2, p.y <= session.height + 2, alpha > 0 else { return empty }
    let pointPixels = session.scale * k
    var press = 0.0
    for click in clicks where s > click.t - 0.03 && s < click.t + 0.2 {
      if near, let x = click.x, let y = click.y, hypot(x - p.x, y - p.y) > 40 { continue }
      press = max(press, sin(.pi * (s - click.t + 0.03) / 0.23))
    }
    // The arrow is 19.6 units; the system cursor about 21 points tall.
    let size = (o.cursorScale ?? 1.25) * 21 / 19.6 * pointPixels / cursorArt.unit * (1 - 0.14 * press)
    let c = canvasPoint(p.x, p.y)
    let image = cursorArt.image.transformed(by: CGAffineTransform(translationX: -cursorArt.hotspot.x, y: -cursorArt.hotspot.y)
      .concatenating(CGAffineTransform(scaleX: size, y: size))
      .concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
    return image.faded(alpha)
  }

  private func keyPill(at s: Double) -> CIImage? {
    guard let key = keyEvents.last(where: { $0.t <= s && s < $0.t + 1.4 }), let label = key.text else { return nil }
    let age = s - key.t
    let fadeIn = min(1, age / 0.12)
    let fadeOut = min(1, (1.4 - age) / 0.3)
    let alpha = min(fadeIn, fadeOut)
    let pill = pills[label] ?? Overlays.pill(label, fontSize: short * 0.04)
    pills[label] = pill
    let rise = (1 - (1 - pow(1 - fadeIn, 3))) * short * 0.012
    let x = (canvas.width - pill.extent.width) / 2
    let y = short * 0.055 - rise
    return pill
      .faded(alpha)
      .transformed(by: CGAffineTransform(translationX: x.rounded(), y: y.rounded()))
  }

  /// Where caption line `i` sits.
  private func captionPlace(_ i: Int) -> CaptionPlace { lines[i].place ?? captionStyle.place }

  private func captionLayout(_ i: Int) -> CaptionLayout {
    if let made = captionLayouts[i] { return made }
    let made = CaptionLayout(lines[i].words.map(\.text), style: captionStyle, fontSize: captionPoints, measure: captionMeasure)
    captionLayouts[i] = made
    return made
  }

  /// The room captions below and above the window need, in pixels: the
  /// tallest plate there with a margin each side. None without captions
  /// or a background to make room in.
  private func captionBands() -> (below: Double, above: Double) {
    guard !none, o.captions ?? true, !lines.isEmpty else { return (0, 0) }
    var below = 0.0, above = 0.0
    for i in lines.indices {
      switch captionPlace(i) {
      case .below: below = max(below, captionLayout(i).size.height)
      case .above: above = max(above, captionLayout(i).size.height)
      default: break
      }
    }
    let margin = short * 0.028
    return (below > 0 ? below + margin * 2 : 0, above > 0 ? above + margin * 2 : 0)
  }

  /// Where a caption plate `size` big sits, in the frame: under or over the
  /// window when there's room, else at the frame's edge.
  private func captionRect(_ size: CGSize, _ place: CaptionPlace) -> CGRect {
    let edge = short * 0.04
    let x = (canvas.width - size.width) / 2
    let windowBottom = base.y, windowTop = base.y + shown.height * k
    // In a gap, centred, but never further than `edge` from the window.
    let fit = size.height + short * 0.016
    switch place {
    case .below where !none && windowBottom >= fit:
      let gap = min((windowBottom - size.height) / 2, edge)
      return CGRect(x: x, y: windowBottom - gap - size.height, width: size.width, height: size.height)
    case .above where !none && canvas.height - windowTop >= fit:
      let gap = min((canvas.height - windowTop - size.height) / 2, edge)
      return CGRect(x: x, y: windowTop + gap, width: size.width, height: size.height)
    case .top, .above:
      return CGRect(x: x, y: canvas.height - edge - size.height, width: size.width, height: size.height)
    case .point(let fx, let fy):
      // Kept inside the frame; one wider or taller than it is centred.
      let inset = short * 0.02
      func keep(_ v: Double, _ half: Double, _ span: Double) -> Double {
        half * 2 + inset * 2 >= span ? span / 2 : min(max(v, inset + half), span - inset - half)
      }
      let cx = keep(fx * canvas.width, size.width / 2, canvas.width)
      let cy = keep((1 - fy) * canvas.height, size.height / 2, canvas.height)
      return CGRect(x: cx - size.width / 2, y: cy - size.height / 2, width: size.width, height: size.height)
    default:
      return CGRect(x: x, y: edge, width: size.width, height: size.height)
    }
  }

  /// The caption line being said at master time `s`, the word being said
  /// lit, and where its plate is. A line rises a little and fades in, and
  /// out as it goes; one that follows another at once keeps the plate,
  /// which grows or shrinks to the new words as they rise in.
  private func caption(at s: Double) -> (image: CIImage, plate: CGRect)? {
    guard let i = lines.lastIndex(where: { $0.shown.lowerBound <= s }), lines[i].shown.contains(s) else { return nil }
    let line = lines[i]
    let place = captionPlace(i)
    let layout = captionLayout(i)
    let em = layout.fontSize
    func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
    func easeOut(_ v: Double) -> Double { 1 - pow(1 - clamp(v), 3) }
    func easeInOut(_ v: Double) -> Double { let v = clamp(v); return v < 0.5 ? 4 * v * v * v : 1 - pow(-2 * v + 2, 3) / 2 }
    func quantum(_ v: Double, _ steps: Double = 24) -> Double { (v * steps).rounded() / steps }
    let joinedBefore = i > 0 && line.shown.lowerBound - lines[i - 1].shown.upperBound < 0.03 && captionPlace(i - 1) == place
    let joinedAfter = i + 1 < lines.count && lines[i + 1].shown.lowerBound - line.shown.upperBound < 0.03 && captionPlace(i + 1) == place
    let age = s - line.shown.lowerBound
    // Seen in full by its first word, and gone only after its last is said:
    // a line that runs straight into the next swaps its words at once.
    let lead = max(0.05, min(0.2, line.words[0].start - line.shown.lowerBound))
    let fadeFrom = max(line.words[line.words.count - 1].end, line.shown.upperBound - 0.2)
    let rising = quantum(easeOut(age / 0.32)), appearing = quantum(clamp(age / lead))
    let going = line.shown.upperBound - fadeFrom > 0.001
      ? quantum(easeInOut((s - fadeFrom) / (line.shown.upperBound - fadeFrom))) : 0
    var rect = captionRect(layout.size, place)
    var groupAlpha = 1.0, groupRise = 0.0, textAlpha = 1.0, textRise = 0.0
    if joinedBefore {
      // The plate stays, easing to the new line's size; the words rise in.
      let from = captionRect(captionLayout(i - 1).size, place)
      func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * rising }
      rect = CGRect(x: lerp(from.minX, rect.minX), y: lerp(from.minY, rect.minY), width: lerp(from.width, rect.width), height: lerp(from.height, rect.height))
      textAlpha = appearing
      textRise = -(1 - rising) * em * 0.3
    } else {
      groupAlpha = appearing
      groupRise = -(1 - rising) * em * 0.35
    }
    if going > 0 {
      if joinedAfter {
        textAlpha *= 1 - going
        textRise += going * em * 0.22
      } else {
        groupAlpha *= 1 - going
        groupRise += going * em * 0.22
      }
    }
    // The word being said warms to the highlight as it starts, and the one
    // before cools back to the words said.
    let current = line.words.lastIndex(where: { $0.start <= s }) ?? -1
    var heat: [Int: Double] = [:]
    if current >= 0 {
      let since = s - line.words[current].start
      heat[current] = quantum(easeOut(since / 0.12), 16)
      if current > 0, since < 0.12 { heat[current - 1] = quantum(1 - easeOut(since / 0.12), 16) }
    }
    let origin = CGPoint(x: rect.minX, y: rect.minY + groupRise)
    let size = CGSize(width: rect.width.rounded(), height: rect.height.rounded())
    let offset = CGPoint(x: quantum(origin.x - origin.x.rounded(.down), 4), y: quantum(origin.y - origin.y.rounded(.down), 4))
    if captionArtLine != i {
      captionArt = [:]
      captionArtLine = i
    }
    if plateArt.count > 64 { plateArt = [:] }
    let plateKey = "\(size.width)|\(size.height)|\(offset.x)|\(offset.y)"
    let plate = plateArt[plateKey] ?? Overlays.captionPlate(size, style: captionStyle, em: em, offset: offset)
    plateArt[plateKey] = plate
    let key = plateKey + "|\(current)|\(heat.sorted { $0.key < $1.key })|\(quantum(textAlpha))|\(quantum(textRise, 4))"
    let art = captionArt[key] ?? Overlays.captionText(
      layout, style: captionStyle, plate: size, offset: offset, said: current, heat: heat, textAlpha: textAlpha, textRise: textRise)
    captionArt[key] = art
    let image = art.image.composited(over: plate.image)
      .faded(groupAlpha)
      .transformed(by: CGAffineTransform(translationX: origin.x.rounded(.down) - art.margin, y: origin.y.rounded(.down) - art.margin))
    return (image, CGRect(origin: origin, size: size))
  }

  // MARK: Camera

  /// Where the camera should be at master time `s`, and how it gets there:
  /// inside a shot, its view with its motion; otherwise the whole canvas,
  /// pulling out the way the last shot asked.
  private func view(at s: Double) -> Camera.Aim {
    guard let shot = shots.last(where: { $0.start <= s && s < $0.end }) else {
      return Camera.Aim(view: canvas, motion: shots.last(where: { $0.end <= s })?.motion ?? motion)
    }
    // The whole path is known, so aim where the thing will be by the time
    // the camera's springs catch up, rather than trailing behind it.
    // It stays inside the window where it can: following a thing to the
    // window's edge shouldn't fill the view with what's around the window.
    if let path = shot.path, let p = Tracker.position(path, at: s + Camera.lag(shot.motion)) {
      return Camera.Aim(view: frame([p], scale: shot.scale, within: windowRect), motion: shot.motion, moving: true)
    }
    return Camera.Aim(view: shot.view, motion: shot.motion)
  }

  /// Plans the zooms as shots. The whole recording is known before the
  /// first frame, so instead of chasing the cursor the camera frames what
  /// each zoom is about: the clicks in it (or, for a zoom on the cursor
  /// with no clicks, where the cursor goes), as close as the zoom asks and
  /// loose enough to show them all: one steady view rather than many small
  /// moves. Only clicks too far apart to share a view that's still zoomed
  /// in become shots one after another, the camera moving on just before
  /// the next click lands.
  private func planShots() -> [Shot] {
    var shots: [Shot] = []
    for segment in zooms {
      if segment.track, let x = segment.x, let y = segment.y {
        let path = Tracker.path(
          master: dir.appendingPathComponent(session.video), scale: session.scale, start: segment.start, end: segment.end,
          at: CGPoint(x: x, y: y), box: segment.box
        ).map { Tracker.Sample(t: $0.t, p: canvasPoint($0.p.x, $0.p.y)) }
        if path.count < 2 { tell("rolling: couldn't follow anything at \(Int(x)),\(Int(y)) at \(String(format: "%.1f", segment.start)) s; zooming there instead\n") }
        let first = path.first?.p ?? canvasPoint(x, y)
        shots.append(Shot(start: segment.start, end: segment.end, view: frame([first], scale: segment.scale), path: path.count > 1 ? path : nil, scale: segment.scale, motion: segment.motion))
        continue
      }
      var points: [(t: Double, p: CGPoint)] = []
      if !segment.follow, let x = segment.x, let y = segment.y {
        points = [(segment.start, canvasPoint(x, y))]
      } else {
        for click in clicks where click.t >= segment.start && click.t < segment.end {
          if let x = click.x, let y = click.y { points.append((click.t, canvasPoint(x, y))) }
        }
        if points.isEmpty {
          for t in stride(from: segment.start, to: segment.end, by: 0.2) {
            if let p = cursorPath.position(at: t) { points.append((t, canvasPoint(p.x, p.y))) }
          }
        }
      }
      guard !points.isEmpty else { continue }
      var group: [CGPoint] = []
      var start = segment.start
      for point in points {
        if !group.isEmpty, fitZoom(group + [point.p]) < min(segment.scale, max(1.3, segment.scale * 0.6)) {
          let cut = max(start + 0.4, point.t - Segment.ahead(segment.motion))
          shots.append(Shot(start: start, end: cut, view: frame(group, scale: segment.scale), motion: segment.motion))
          group = []
          start = cut
        }
        group.append(point.p)
      }
      shots.append(Shot(start: start, end: segment.end, view: frame(group, scale: segment.scale), motion: segment.motion))
    }
    return shots
  }

  /// How far in a view can go and still show `points` with room round them.
  private func fitZoom(_ points: [CGPoint]) -> Double {
    let xs = points.map(\.x), ys = points.map(\.y)
    let w = (xs.max()! - xs.min()!) / 0.6
    let h = (ys.max()! - ys.min()!) / 0.6
    return min(w > 0 ? canvas.width / w : .infinity, h > 0 ? canvas.height / h : .infinity)
  }

  /// The view framing `points`, at most `scale` in, inside the canvas, and
  /// inside `within` too where it fits.
  private func frame(_ points: [CGPoint], scale: Double, within: CGRect? = nil) -> CGRect {
    let z = max(1, min(scale, fitZoom(points)))
    let w = canvas.width / z, h = canvas.height / z
    let xs = points.map(\.x), ys = points.map(\.y)
    var cx = (xs.min()! + xs.max()!) / 2, cy = (ys.min()! + ys.max()!) / 2
    if let r = within {
      if w <= r.width { cx = min(max(cx, r.minX + w / 2), r.maxX - w / 2) }
      if h <= r.height { cy = min(max(cy, r.minY + h / 2), r.maxY - h / 2) }
    }
    cx = min(max(cx, w / 2), canvas.width - w / 2)
    cy = min(max(cy, h / 2), canvas.height - h / 2)
    return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
  }

  /// The window, on the canvas.
  private var windowRect: CGRect {
    CGRect(x: base.x, y: base.y, width: shown.width * k, height: shown.height * k)
  }
}

/// The view: the part of the canvas on screen, as its centre and width
/// (its height keeps the canvas's shape). Each move to a new planned view
/// takes the motion's time along its curve, from wherever the camera is;
/// a new view mid-move starts a fresh move from there. A `spring` motion,
/// and a view that keeps moving (a tracking zoom), go through two
/// critically damped springs in a row instead, which retarget smoothly and
/// settle without overshoot. Either way the camera only blends views it was
/// given, so a view that fits inside the canvas stays inside on the way: no
/// clamping, no kinks.
struct Camera {
  /// Where to point, and how to get there.
  struct Aim {
    var view: CGRect
    var motion: Motion
    /// The view moves on its own, so follow it rather than tween to it.
    var moving = false
  }

  private let size: CGSize
  private var view: SIMD3<Double>
  private var velocity = SIMD3<Double>(0, 0, 0)
  // The first spring, when following.
  private var lead: SIMD3<Double>
  private var leadVelocity = SIMD3<Double>(0, 0, 0)
  // The move under way, when tweening.
  private var from: SIMD3<Double>
  private var to: SIMD3<Double>
  private var move = Motion.standard
  private var elapsed = Double.infinity

  init(canvas: CGRect) {
    size = canvas.size
    view = SIMD3(Double(canvas.midX), Double(canvas.midY), Double(canvas.width))
    lead = view
    from = view
    to = view
  }

  /// How far in: 1 shows the whole canvas.
  var zoom: Double { size.width / view.z }

  /// How quickly each spring answers so that two in a row take about the
  /// motion's time to arrive.
  static func omega(_ m: Motion) -> Double { 6 / max(0.05, m.seconds) }

  /// How far the springs trail a thing moving steadily: each critically
  /// damped spring lags a steady move by 2/ω, and there are two in a row.
  static func lag(_ m: Motion) -> Double { 4 / omega(m) }

  mutating func step(toward aim: Aim, dt: Double) {
    let goal = SIMD3(Double(aim.view.midX), Double(aim.view.midY), Double(aim.view.width))
    if aim.moving || aim.motion.curve == .spring {
      let omega = Self.omega(aim.motion)
      (lead, leadVelocity) = Self.spring(lead, leadVelocity, goal, omega: omega, dt: dt)
      (view, velocity) = Self.spring(view, velocity, lead, omega: omega, dt: dt)
      from = view
      to = view
      elapsed = .infinity
      return
    }
    let gap = goal - to
    if max(abs(gap.x), abs(gap.y), abs(gap.z)) > 0.5 {
      from = view
      to = goal
      move = aim.motion
      elapsed = 0
    }
    elapsed += dt
    let length = move.length
    let next = from + (to - from) * move.curve(length > 0 ? elapsed / length : 1)
    velocity = dt > 0 ? (next - view) / dt : .zero
    view = next
    // Ready to hand over to the springs without a jolt.
    lead = view
    leadVelocity = velocity
  }

  /// The translation that brings the view's corner to the canvas's.
  func offset(canvas: CGRect) -> CGPoint {
    let z = max(1, zoom)
    let w = canvas.width / z
    let h = canvas.height / z
    // Inside already; this only guards against rounding.
    let x0 = min(max(0, view.x - w / 2), canvas.width - w)
    let y0 = min(max(0, view.y - h / 2), canvas.height - h)
    return CGPoint(x: -x0 * z, y: -y0 * z)
  }

  private static func spring(_ x: SIMD3<Double>, _ v: SIMD3<Double>, _ target: SIMD3<Double>, omega: Double, dt: Double) -> (SIMD3<Double>, SIMD3<Double>) {
    let y = x - target
    let e = exp(-omega * dt)
    let c = v + omega * y
    return (target + (y + c * dt) * e, (v - omega * c * dt) * e)
  }
}

/// The pill macOS draws over a shared window's buttons: the clean still's
/// patch that covers it, and the rows it spans, in master pixels from the
/// window's top.
struct Pill {
  var patch: CIImage
  /// Each window's cover, by its place in `Session.windows`, when several
  /// apps were recorded together: `patch` is them all where they started.
  var parts: [Int: CIImage]? = nil
  var top: Double
  var bottom: Double

  /// Of two covers for the same window, the one over more of it: a pill
  /// caught as it grows in is smaller than the one that stays.
  static func bigger(_ a: Pill, _ b: Pill) -> Pill {
    b.patch.extent.width * b.patch.extent.height > a.patch.extent.width * a.patch.extent.height ? b : a
  }
}

/// A planned view, held from `start` to `end` in master time; or, for a
/// tracking zoom, a view that moves along `path` (canvas points).
struct Shot {
  var start: Double
  var end: Double
  var view: CGRect
  var path: [Tracker.Sample]? = nil
  var scale = 1.0
  var motion = Motion.standard
}

/// A stretch of the camera pushed in.
struct Segment {
  var start: Double
  var end: Double
  var scale: Double
  var x: Double?
  var y: Double?
  var follow: Bool
  /// Follows what is under `x`, `y` at the start as it moves.
  var track = false
  var box = 80.0
  /// How the camera moves in, between its shots, and back out.
  var motion = Motion.standard

  /// How long before a click the camera sets off, to be in as it lands.
  static func ahead(_ m: Motion) -> Double { m.length + 0.15 }

  static func build(session: Session, autoZoom: Bool, scale: Double, motion: Motion = .standard, hold: Double = 2.2) -> [Segment] {
    var segments = session.events.filter { $0.kind == .zoom }.map { e in
      let track = e.track == true && e.x != nil && e.y != nil
      // An unknown curve was refused when the zoom was written down.
      let m = Motion(seconds: e.time ?? motion.seconds, curve: Curve(rawValue: e.curve ?? "") ?? motion.curve)
      return Segment(
        start: e.t, end: e.t + (e.duration ?? 2.5), scale: max(1, e.scale ?? scale), x: e.x, y: e.y,
        follow: !track && (e.follow ?? (e.x == nil)), track: track, box: e.box ?? 80, motion: m)
    }
    if autoZoom {
      var bursts: [Segment] = []
      for click in session.events where click.kind == .click || click.kind == .rightClick || click.kind == .scroll {
        // Set off early enough to be in as the click lands; let it sit
        // long enough to read. Clicks close together share one zoom
        // rather than pumping out and back in between them.
        let s = Segment(
          start: click.t - ahead(motion), end: click.t + hold, scale: scale, x: click.x, y: click.y, follow: true, motion: motion)
        if let last = bursts.last, s.start <= last.end + 1.8 {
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
struct Span: Equatable {
  var start: Double
  var end: Double

  /// What's kept after a narration line ends, so it isn't cut off mid-breath.
  static let tail = 0.5

  static func length(_ spans: [Span]) -> Double { spans.reduce(0) { $0 + $1.end - $1.start } }

  /// Everything, or with idle stretches longer than `cutIdle` cut to a beat.
  /// With `sound`, a stretch where the app's sound is heard isn't idle.
  static func build(session: Session, cursor: CursorPath, zooms: [Segment], cutIdle: Double, sound: Bool = true) -> [Span] {
    let duration = session.duration
    guard cutIdle > 0 else { return [Span(start: 0, end: duration)] }
    // Points closer together than any cut, so nothing between them goes.
    func whole(_ a: Double, _ b: Double) -> [Double] {
      stride(from: a, to: b, by: max(0.05, cutIdle * 0.5)).map { $0 } + [b]
    }
    var active: [Double] = [0]
    for e in session.events where e.kind != .marker {
      // What an action does takes a moment to show.
      active += [e.t, e.t + 0.9]
      // Narration is kept whole, and a beat after it.
      if e.kind == .say, let d = e.duration { active += whole(e.t, e.t + d + Self.tail) }
    }
    for z in zooms {
      active += [z.start, z.start + 0.8, z.end, z.end + 0.8]
      // A tracking zoom is about motion, often with no input at all: keep it whole.
      if z.track { active += whole(z.start, z.end) }
    }
    active += cursor.movingTimes()
    if sound {
      for heard in session.audible ?? [] where heard.count == 2 { active += whole(heard[0], heard[1]) }
    }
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

  /// Finished-video time to master time, for a time asked for in any order.
  static func source(_ spans: [Span], at t: Double) -> Double {
    var before = 0.0
    for span in spans {
      let length = span.end - span.start
      if t < before + length { return span.start + max(0, t - before) }
      before += length
    }
    return spans.last?.end ?? t
  }

  /// Master time to finished-video time: a time inside a cut lands where
  /// the cut is.
  static func output(_ spans: [Span], at s: Double) -> Double {
    var before = 0.0
    for span in spans {
      if s < span.start { return before }
      if s <= span.end { return before + s - span.start }
      before += span.end - span.start
    }
    return before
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

extension CIImage {
  /// The image at `alpha` of its strength; colours go with it, as Core
  /// Image keeps them premultiplied.
  func faded(_ alpha: Double) -> CIImage {
    guard alpha < 1 else { return self }
    return applyingFilter("CIColorMatrix", parameters: [
      "inputRVector": CIVector(x: alpha, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: alpha, z: 0, w: 0),
      "inputBVector": CIVector(x: 0, y: 0, z: alpha, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha),
    ])
  }
}

/// The first thing to go wrong on any of a render's threads.
final class Failure: @unchecked Sendable {
  private let lock = NSLock()
  private var error: Error?

  var first: Error? { lock.withLock { error } }

  func note(_ error: Error) {
    lock.withLock { if self.error == nil { self.error = error } }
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
