import AppKit
import ScreenCaptureKit

/// A window being recorded: the master file, the input log beside it, and
/// the window they are measured against.
final class Capture {
  let app: NSRunningApplication
  let window: SCWindow
  let dir: URL
  let tracker: WindowTracker
  /// The window's title bar, in points; see `Session.titleBar`.
  var titleBar: Double?
  let log: Log
  private let recorder: Recorder
  private let sampler: Sampler
  private(set) var start = 0.0
  let fps: Int
  let limits: Limits
  private let lock = NSLock()
  private var stopped = false
  private var reason: String?
  private var journal: FileHandle?

  /// Why the watchdog stopped the recording, if it did.
  var stopReason: String? {
    lock.lock()
    defer { lock.unlock() }
    return reason
  }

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
    var limits = Limits.saved
    /// The render options the recording keeps, also kept while it runs so
    /// a recording that is cut off renders the same way.
    var render: RenderOptions?
  }

  private init(app: NSRunningApplication, window: SCWindow, dir: URL, tracker: WindowTracker, log: Log, recorder: Recorder, sampler: Sampler, fps: Int, limits: Limits) {
    self.log = log
    self.app = app
    self.window = window
    self.dir = dir
    self.tracker = tracker
    self.recorder = recorder
    self.sampler = sampler
    self.fps = fps
    self.limits = limits
  }

  static func begin(_ o: Options, into dir: URL) async throws -> Capture {
    if Screen.isLocked { throw RollingError("the screen is locked, so nothing can be recorded; unlock it and run again") }
    if Disk.ignoring, let free = Disk.free(dir), free < o.limits.toStart {
      FileHandle.standardError.write(Data("rolling: only \(Disk.size(free)) free; recording anyway (--ignore-space), stopping if it falls to \(Disk.size(Disk.emergency))\n".utf8))
    } else if let free = Disk.free(dir), free < o.limits.toStart {
      throw RollingError("only \(Disk.size(free)) is free on the disk for \(dir.path); a recording needs \(Disk.size(o.limits.toStart)) to start. Free some space, record elsewhere with --out, or keep less free in Settings")
    }
    let existed = FileManager.default.fileExists(atPath: dir.path)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    do {
      return try await begin(o, in: dir)
    } catch {
      // Leave nothing behind from a start that failed: the folder if this
      // made it, else only the files this put in it.
      if existed {
        for name in ["master.mov", "clean.png", Pending.file, Pending.journal] {
          try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
      } else {
        try? FileManager.default.removeItem(at: dir)
      }
      throw error
    }
  }

  private static func begin(_ o: Options, in dir: URL) async throws -> Capture {
    let app = try await Apps.open(o.app)
    pause(0.3)
    var (window, content) = try await Apps.window(of: app, title: o.title)
    if o.size != nil || o.origin != nil {
      Apps.place(window, pid: app.processIdentifier, size: o.size, origin: o.origin)
      pause(0.4)
      (window, content) = try await Apps.window(of: app, title: o.title ?? window.title)
    }
    let ax = AX.window(app.processIdentifier, near: window.frame)
    if let ax { AX.raise(ax, pid: app.processIdentifier) }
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
    let started = Capture(app: app, window: window, dir: dir, tracker: tracker, log: log, recorder: recorder, sampler: sampler, fps: o.fps, limits: o.limits)
    // Measured before recording: while it records, macOS draws its pill
    // over the buttons this goes by.
    started.titleBar = ax.flatMap(AX.titleBar)
    if let still = await recorder.still() { savePNG(still, to: dir.appendingPathComponent("clean.png")) }
    started.start = try await recorder.start()
    sampler.start()
    let pending = Pending(
      pid: getpid(), start: started.start, startedAt: Date(), app: app.localizedName ?? "", title: window.title ?? "",
      width: Double(recorder.pixelWidth) / recorder.scale, height: Double(recorder.pixelHeight) / recorder.scale,
      scale: recorder.scale, fps: o.fps, alpha: recorder.alpha, limits: o.limits, render: o.render, titleBar: started.titleBar)
    try pending.save(dir)
    let journal = dir.appendingPathComponent(Pending.journal)
    FileManager.default.createFile(atPath: journal.path, contents: nil)
    started.journal = try FileHandle(forWritingTo: journal)
    return started
  }

  /// Checks once a second whether the recording should stop by itself, and
  /// writes the second's input out. `stop` gets the reason, once.
  func watch(_ stop: @escaping @Sendable (String) -> Void) {
    let thread = Thread { [self] in
      var warned = false
      var lockedSince: Double?
      var missing = 0
      var lastFrames = -1
      // The continuous clock runs on while the Mac sleeps; the host clock
      // (the capture's) stands still. Neither jumps when the time is set.
      var continuous = clock_gettime_nsec_np(CLOCK_MONOTONIC)
      var host = hostNow()
      func fire(_ why: String) {
        if requestStop(why) { stop(why) }
      }
      while true {
        pause(1)
        lock.lock()
        let done = stopped
        lock.unlock()
        if done { return }
        writeJournal()
        let now = hostNow()
        let elapsed = now - start
        let nowContinuous = clock_gettime_nsec_np(CLOCK_MONOTONIC)
        let slept = Double(nowContinuous - continuous) / 1e9 - (now - host) > 5
        continuous = nowContinuous
        host = now
        if slept { fire("the Mac went to sleep") }
        if let failure = recorder.failure { fire(failure) }
        if elapsed >= limits.maxSeconds {
          fire("it reached the \(Limits.minutes(limits.maxSeconds)) limit (--max sets another)")
        } else if !warned, limits.maxSeconds >= 120, elapsed >= limits.maxSeconds - 60 {
          warned = true
          FileHandle.standardError.write(Data("rolling: the recording stops in 1 min, at its \(Limits.minutes(limits.maxSeconds)) limit\n".utf8))
        }
        // A closed window is either kept hidden by its app (off screen and
        // fully transparent; it can still send the odd frame) or gone. The
        // window list alone has dropped a window that was still open, so a
        // gone window also has to have stopped sending frames and be gone
        // from ScreenCaptureKit's list. Either way it takes three seconds
        // running before the recording stops for it.
        let frames = recorder.frames
        let closed: Bool
        switch WindowTracker.state(tracker.id) {
        case .open: closed = false
        case .hidden: closed = true
        case .missing: closed = frames == lastFrames && Self.listed(tracker.id) == false
        }
        if app.isTerminated || (kill(app.processIdentifier, 0) != 0 && errno == ESRCH) {
          fire("the app quit")
        } else if closed {
          missing += 1
          if missing >= 3 { fire("the window closed") }
        } else {
          missing = 0
        }
        lastFrames = frames
        if Screen.isLocked {
          lockedSince = lockedSince ?? now
          if let since = lockedSince, let wait = limits.lockedSeconds, now - since >= wait { fire("the screen was locked") }
        } else {
          lockedSince = nil
        }
        if let idle = limits.idleSeconds, now - log.lastActivity >= idle {
          fire("nothing happened in the window for \(Limits.minutes(idle)) (--idle-stop sets another)")
        }
        if let free = Disk.free(dir) {
          if Disk.ignoring {
            if free < Disk.emergency { fire("the disk is full (\(Disk.size(free)) free)") }
          } else if free < limits.keepFree + Int64(Double(recorder.bytes) * Disk.renderShare) {
            fire("the disk is nearly full (\(Disk.size(free)) free), keeping room to render")
          }
        }
      }
    }
    thread.qualityOfService = .utility
    thread.start()
  }

  /// Whether ScreenCaptureKit, which does the capturing, still lists the
  /// window, on screen or not; nil when it doesn't answer within 2 s.
  private static func listed(_ id: CGWindowID) -> Bool? {
    let done = DispatchSemaphore(value: 0)
    let found = Box<Bool?>(nil)
    SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { content, _ in
      found.value = content.map { $0.windows.contains { $0.windowID == id } }
      done.signal()
    }
    return done.wait(timeout: .now() + 2) == .timedOut ? nil : found.value
  }

  /// Asks the recording to stop, for `why`. Only the first reason counts;
  /// returns whether this was it. A script stops before its next step.
  @discardableResult
  func requestStop(_ why: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard reason == nil else { return false }
    reason = why
    return true
  }

  private func markStopped() {
    lock.lock()
    stopped = true
    lock.unlock()
  }

  private func writeJournal() {
    let (cursor, events) = log.drain()
    guard !cursor.isEmpty || !events.isEmpty, let journal else { return }
    let line = JournalLine(cursor: cursor.map { [$0.t, $0.x, $0.y] }, events: events)
    guard var data = try? JSONEncoder().encode(line) else { return }
    data.append(0x0A)
    try? journal.write(contentsOf: data)
  }

  /// Stops recording and writes `session.json` beside the master.
  func finish(render: RenderOptions?) async throws -> Session {
    markStopped()
    sampler.stop()
    let duration = try await recorder.stop()
    mergeMarks()
    let (cursor, events) = log.relative(to: start, duration: duration)
    let session = Session(
      app: app.localizedName ?? "", title: window.title ?? "",
      width: Double(recorder.pixelWidth) / recorder.scale, height: Double(recorder.pixelHeight) / recorder.scale,
      scale: recorder.scale, fps: fps, duration: duration, alpha: recorder.alpha, titleBar: titleBar,
      cursor: cursor, events: events, render: render)
    try session.save(dir)
    try? journal?.close()
    try? FileManager.default.removeItem(at: dir.appendingPathComponent(Pending.file))
    try? FileManager.default.removeItem(at: dir.appendingPathComponent(Pending.journal))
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
  /// Each `say` step's speech, made before recording, by step index.
  private let speech: [Int: Speech]
  /// When the narration now being said ends, on the host clock.
  private var speakingUntil = 0.0

  init(script: Script, capture: Capture, speech: [Int: Speech] = [:]) {
    self.script = script
    self.capture = capture
    self.speech = speech
    driver = Driver(seed: script.seed ?? 1, speed: script.speed ?? 1)
  }

  /// Makes every `say` step's speech, before recording starts, so speaking
  /// never holds a step up.
  static func narrate(_ script: Script) async throws -> [Int: Speech] {
    var out: [Int: Speech] = [:]
    let lines = script.steps.enumerated().filter { $0.element.say != nil }
    guard !lines.isEmpty else { return out }
    let began = Date()
    for (i, step) in lines {
      do {
        out[i] = try await Voice.say(step.say!, voice: step.voice ?? script.voice ?? Voice.standard, speed: step.pace ?? 1)
      } catch {
        throw RollingError("step \(i + 1): \(error)")
      }
    }
    let said = out.values.reduce(0) { $0 + $1.duration }
    print(String(format: "narrated %d line%@, %.1f s of speech, in %.1f s", lines.count, lines.count == 1 ? "" : "s", said, Date().timeIntervalSince(began)))
    return out
  }

  /// Where step `i`'s narration is saved, in the recording folder.
  static func clip(_ i: Int) -> String { String(format: "narration/%03d.m4a", i + 1) }

  func play() throws {
    if !speech.isEmpty {
      try FileManager.default.createDirectory(at: capture.dir.appendingPathComponent("narration"), withIntermediateDirectories: true)
      for (i, s) in speech { try s.write(to: capture.dir.appendingPathComponent(Self.clip(i))) }
    }
    pause(script.preroll ?? 0.8)
    for (i, step) in script.steps.enumerated() {
      if let why = capture.stopReason { throw RollingError("stopped at step \(i + 1): \(why)") }
      do {
        try perform(step, index: i)
      } catch {
        throw RollingError("step \(i + 1): \(error)")
      }
    }
    // Narration still being said (an overlapping last line) is let finish.
    pause(speakingUntil - hostNow())
    if var zoom = openZoom {
      zoom.duration = hostNow() - zoom.t
      capture.log.add(zoom)
    }
    pause(script.postroll ?? 1.2)
  }

  private func perform(_ step: Step, index: Int) throws {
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
        scale: zoom.scale ?? 1.8, duration: zoom.duration, follow: zoom.follow ?? (zoom.at == nil),
        track: zoom.track == true && zoom.at != nil ? true : nil, box: zoom.box)
      if zoom.duration == nil { openZoom = event } else { log.add(event) }
    }
    if step.zoomOut == true, var open = openZoom {
      open.duration = hostNow() - open.t
      log.add(open)
      openZoom = nil
    }
    if let target = step.wait { _ = try point(target, timeout: step.timeout ?? 10) }
    if let name = step.marker { log.add(Event(t: hostNow(), kind: .marker, text: name)) }
    if let text = step.say, let said = speech[index] {
      // One voice at a time: a line waits for the one before it to end.
      pause(speakingUntil - hostNow())
      let t = hostNow()
      log.add(Event(
        t: t, kind: .say, text: text, duration: said.duration, clip: Self.clip(index),
        voice: step.voice ?? script.voice ?? Voice.standard, pace: step.pace.flatMap { $0 == 1 ? nil : $0 }, words: said.words))
      // A breath after it, before the next line or step.
      let tail = max(0, script.narrationTail ?? Voice.tail)
      speakingUntil = t + said.duration + tail
      if step.overlap != true { pause(said.duration + tail) }
    }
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

/// A value a callback on another thread fills in.
final class Box<T>: @unchecked Sendable {
  var value: T
  init(_ value: T) { self.value = value }
}
