import AppKit
import ScreenCaptureKit

/// A window being recorded: the master file, the input log beside it, and
/// the window they are measured against.
final class Capture {
  let app: NSRunningApplication
  let window: SCWindow
  let dir: URL
  let tracker: WindowTracker
  let log: Log
  private let recorder: Recorder
  private let sampler: Sampler
  private(set) var start = 0.0
  let fps: Int

  struct Options {
    var app: String
    var title: String?
    var size: CGSize?
    var origin: CGPoint?
    var fps = 60
    var codec = Recorder.Codec.hevc
    var mode = Recorder.Mode.window
    /// Listen for input the recorder didn't make.
    var listen = false
  }

  private init(app: NSRunningApplication, window: SCWindow, dir: URL, tracker: WindowTracker, log: Log, recorder: Recorder, sampler: Sampler, fps: Int) {
    self.log = log
    self.app = app
    self.window = window
    self.dir = dir
    self.tracker = tracker
    self.recorder = recorder
    self.sampler = sampler
    self.fps = fps
  }

  static func begin(_ o: Options, into dir: URL) async throws -> Capture {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let app = try await Apps.open(o.app)
    pause(0.3)
    var (window, content) = try await Apps.window(of: app, title: o.title)
    if o.size != nil || o.origin != nil {
      Apps.place(window, pid: app.processIdentifier, size: o.size, origin: o.origin)
      pause(0.4)
      (window, content) = try await Apps.window(of: app, title: o.title ?? window.title)
    }
    if let ax = AX.window(app.processIdentifier, near: window.frame) { AX.raise(ax, pid: app.processIdentifier) }
    app.activate(options: [.activateAllWindows])
    pause(0.25)

    let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
    let display = content.displays.first { $0.frame.contains(center) } ?? content.displays.first
    let tracker = WindowTracker(id: window.windowID, frame: window.frame)
    let recorder = try Recorder(
      window: window, display: display, app: window.owningApplication, mode: o.mode,
      url: dir.appendingPathComponent("master.mov"), fps: o.fps, codec: o.codec)
    let log = Log()
    let sampler = Sampler(log: log, window: tracker, pid: app.processIdentifier, listen: o.listen, followWindow: o.mode == .window)
    let started = Capture(app: app, window: window, dir: dir, tracker: tracker, log: log, recorder: recorder, sampler: sampler, fps: o.fps)
    if let still = await recorder.still() { savePNG(still, to: dir.appendingPathComponent("clean.png")) }
    started.start = try await recorder.start()
    sampler.start()
    return started
  }

  /// Stops recording and writes `session.json` beside the master.
  func finish(render: RenderOptions?) async throws -> Session {
    sampler.stop()
    let duration = try await recorder.stop()
    mergeMarks()
    let (cursor, events) = log.relative(to: start, duration: duration)
    let session = Session(
      app: app.localizedName ?? "", title: window.title ?? "",
      width: Double(recorder.pixelWidth) / recorder.scale, height: Double(recorder.pixelHeight) / recorder.scale,
      scale: recorder.scale, fps: fps, duration: duration, alpha: recorder.alpha,
      cursor: cursor, events: events, render: render)
    try session.save(dir)
    let dropped = recorder.framesDropped > 0 ? ", \(recorder.framesDropped) dropped" : ""
    print(String(format: "recorded %.1fs, %d frames%@, %dx%d", duration, recorder.framesWritten, dropped, recorder.pixelWidth, recorder.pixelHeight))
    return session
  }

  /// Zooms and markers `rolling mark` added while recording.
  private func mergeMarks() {
    let url = dir.appendingPathComponent("marks.jsonl")
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
    for line in text.split(separator: "\n") {
      guard let mark = try? JSONDecoder().decode(Event.self, from: Data(line.utf8)) else { continue }
      log.add(mark)
    }
  }
}

/// Plays a script against the real app while it is recorded.
final class Runner {
  private let script: Script
  private let capture: Capture
  private let driver: Driver
  private var openZoom: Event?

  init(script: Script, capture: Capture) {
    self.script = script
    self.capture = capture
    driver = Driver(seed: script.seed ?? 1, speed: script.speed ?? 1)
  }

  func play() throws {
    pause(script.preroll ?? 0.8)
    for (i, step) in script.steps.enumerated() {
      do {
        try perform(step)
      } catch {
        throw RollingError("step \(i + 1): \(error)")
      }
    }
    if var zoom = openZoom {
      zoom.duration = hostNow() - zoom.t
      capture.log.add(zoom)
    }
    pause(script.postroll ?? 1.2)
  }

  private func perform(_ step: Step) throws {
    let log = capture.log
    if let seconds = step.pause { pause(seconds) }
    if let target = step.move { driver.move(to: try point(target), duration: step.duration) }
    if let target = step.click { try click(target, button: .left, count: 1, duration: step.duration) }
    if let target = step.doubleClick { try click(target, button: .left, count: 2, duration: step.duration) }
    if let target = step.rightClick { try click(target, button: .right, count: 1, duration: step.duration) }
    if let text = step.type {
      log.add(Event(t: hostNow(), kind: .type, text: nil))
      driver.type(text, cps: step.cps ?? 14)
    }
    if let chord = step.key {
      let t = hostNow()
      let label = try driver.key(chord)
      log.add(Event(t: t, kind: .key, text: label))
    }
    if let scroll = step.scroll {
      if let at = scroll.at { driver.move(to: try point(at), duration: nil) }
      let p = capture.tracker.local(driver.position)
      log.add(Event(t: hostNow(), kind: .scroll, x: p.x, y: p.y))
      driver.scroll(dx: scroll.dx ?? 0, dy: scroll.dy ?? 0, duration: step.duration ?? 0.7)
    }
    if let drag = step.drag {
      driver.move(to: try point(drag.from), duration: nil)
      let p = capture.tracker.local(driver.position)
      log.add(Event(t: hostNow(), kind: .click, x: p.x, y: p.y))
      driver.drag(to: try point(drag.to), duration: step.duration)
    }
    if let zoom = step.zoom {
      if var open = openZoom {
        open.duration = hostNow() - open.t
        log.add(open)
        openZoom = nil
      }
      let at = capture.tracker.local(try point(zoom.at ?? Target.cursorTarget))
      let event = Event(
        t: hostNow(), kind: .zoom, x: zoom.at == nil ? nil : at.x, y: zoom.at == nil ? nil : at.y,
        scale: zoom.scale ?? 1.8, duration: zoom.duration, follow: zoom.follow ?? (zoom.at == nil))
      if zoom.duration == nil { openZoom = event } else { log.add(event) }
    }
    if step.zoomOut == true, var open = openZoom {
      open.duration = hostNow() - open.t
      log.add(open)
      openZoom = nil
    }
    if let target = step.wait { _ = try point(target, timeout: step.timeout ?? 10) }
    if let name = step.marker { log.add(Event(t: hostNow(), kind: .marker, text: name)) }
  }

  private func click(_ target: Target, button: CGMouseButton, count: Int, duration: Double?) throws {
    let p = try point(target)
    driver.move(to: p, duration: duration)
    pause(0.08)
    let local = capture.tracker.local(p)
    capture.log.add(Event(t: hostNow(), kind: button == .right ? .rightClick : .click, x: local.x, y: local.y))
    driver.click(at: p, button: button, count: count)
  }

  /// Where `target` is on screen, in global points, waiting up to `timeout`
  /// for an element to appear.
  private func point(_ target: Target, timeout: Double = 3) throws -> CGPoint {
    if target.cursor == true { return driver.position }
    let offset = CGPoint(x: target.dx ?? 0, y: target.dy ?? 0)
    if target.text == nil, target.role == nil, target.id == nil {
      guard let x = target.x, let y = target.y else { throw RollingError("a target needs a label, role, id or x and y") }
      return capture.tracker.global(CGPoint(x: x + offset.x, y: y + offset.y))
    }
    let query = AX.Query(text: target.text, role: target.role, id: target.id, index: target.index ?? 0)
    let pid = capture.app.processIdentifier
    let deadline = hostNow() + timeout
    repeat {
      let window = AX.window(pid, near: capture.tracker.frame)
      // The window first; then the whole app, for menus, sheets and popovers.
      let found = window.flatMap { AX.find(query, in: $0, within: capture.tracker.frame) } ?? AX.find(query, in: AX.app(pid), within: nil)
      if let found, let frame = AX.frame(found) {
        return CGPoint(x: frame.midX + offset.x, y: frame.midY + offset.y)
      }
      pause(0.15)
    } while hostNow() < deadline
    throw RollingError("nothing matching \(query.label) is on screen")
  }
}

extension Target {
  static var cursorTarget: Target {
    // swiftlint:disable:next force_try
    try! JSONDecoder().decode(Target.self, from: Data("\"cursor\"".utf8))
  }
}

import ImageIO
import UniformTypeIdentifiers

func savePNG(_ image: CGImage, to url: URL) {
  guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
  CGImageDestinationAddImage(dest, image, nil)
  CGImageDestinationFinalize(dest)
}
