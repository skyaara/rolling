import AppKit
import ScreenCaptureKit

/// One app's window in a recording: what steps act in.
final class Member {
  /// What a step's `in` calls it.
  let name: String
  let app: NSRunningApplication
  let window: SCWindow
  /// Where its window is now; for a recording of one window, the same
  /// tracker input is measured against.
  let tracker: WindowTracker

  init(name: String, app: NSRunningApplication, window: SCWindow, tracker: WindowTracker) {
    self.name = name
    self.app = app
    self.window = window
    self.tracker = tracker
  }

  /// Whether a step's `in` means this one: its name, its app's name or
  /// bundle id.
  func answers(to name: String) -> Bool {
    let lower = name.lowercased()
    return [self.name, app.localizedName, app.bundleIdentifier].contains { $0?.lowercased() == lower }
  }
}

/// A window being recorded, several apps' windows together, or a whole
/// display: the master file, the input log beside it, and the region they
/// are measured against.
final class Capture {
  /// Every app recorded, in the order given; one unless recording several,
  /// and none for a display recorded with no app named.
  let members: [Member]
  /// The display's name, when all of it is recorded.
  let display: String?
  let dir: URL
  /// What the master shows, in global points: input is logged relative to
  /// it. Follows the window when recording one window; else fixed.
  let tracker: WindowTracker
  /// The window's title bar, in points; see `Session.titleBar`.
  var titleBar: Double?
  /// See `Session.buttons`.
  var buttons: Bool?
  /// The window's trip to a hidden 2x display, undone when recording ends.
  var onHiDPI: OnHiDPI?
  /// Where each app's window was in the master, when recording several.
  var layout: [SessionWindow]?
  /// Each window's frame whenever it changed while recording: host time
  /// and global points, by member.
  private var moves: [[(t: Double, frame: CGRect)]] = []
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
    return lock.withLock { reason }
  }

  struct Options {
    var app: String
    var title: String?
    var size: CGSize?
    var origin: CGPoint?
    /// Several apps, recorded together in one region; `app`, `title` and
    /// `origin` are then unused, and `size` is the whole row or column.
    var apps: [AppSpec]?
    var layout = Layout.row
    var gap = 32.0
    var fps = 60
    var codec = Recorder.Codec.hevc
    var mode = Recorder.Mode.window
    /// Which display `.display` records: `main`, its number in `rolling
    /// displays`, or part of its name. Unset: the one the app's window is
    /// on, or the main one.
    var display: String?
    /// Record the window on a hidden 2x display, so it draws at twice the pixels.
    var hidpi = false
    /// Record the app's sound too.
    var sound = false
    /// Record these apps' sound instead (names or bundle ids); implies `sound`.
    var soundFrom: [String]?
    /// Listen for input the recorder didn't make.
    var listen = false
    var limits = Limits.saved
    /// The render options the recording keeps, also kept while it runs so
    /// a recording that is cut off renders the same way.
    var render: RenderOptions?
  }

  /// The apps recorded, for messages: "Terminal + Safari"; a display's
  /// name when none was named.
  var name: String { members.isEmpty ? display ?? "Display" : members.map { $0.app.localizedName ?? $0.name }.joined(separator: " + ") }
  /// The one window's title; none for several apps or a display.
  private var title: String { members.count == 1 && display == nil ? members[0].window.title ?? "" : "" }

  private init(
    members: [Member], display: String? = nil, dir: URL, tracker: WindowTracker, log: Log, recorder: Recorder, sampler: Sampler, fps: Int,
    limits: Limits
  ) {
    self.log = log
    self.members = members
    self.display = display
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
      tell("rolling: only \(Disk.size(free)) free; recording anyway (--ignore-space), stopping if it falls to \(Disk.size(Disk.emergency))\n")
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
    if o.mode == .display, o.hidpi { throw RollingError("--hidpi records one app's window; record a display without it") }
    if let apps = o.apps, apps.count > 1 { return try await beginMany(o, apps: apps, in: dir) }
    if o.mode == .display, o.app.isEmpty {
      return try await whole(o, in: dir, members: [], displays: try await SCShareableContent.current.displays, around: nil)
    }
    let app = try await Apps.open(o.app)
    pause(0.3)
    var (window, content) = try await Apps.window(of: app, title: o.title)
    if o.size != nil || o.origin != nil {
      Apps.place(window, pid: app.processIdentifier, size: o.size, origin: o.origin)
      pause(0.4)
      (window, content) = try await Apps.window(of: app, title: o.title ?? window.title)
    }
    // On a hidden 2x display the window draws at twice the pixels; it goes
    // back where it was when the recording ends, or if starting fails.
    let onHiDPI = o.hidpi ? try OnHiDPI(window: window, pid: app.processIdentifier) : nil
    do {
      if let onHiDPI {
        pause(0.4)
        (window, content) = try await Apps.window(of: app, title: o.title ?? window.title)
        guard onHiDPI.holds(window) else { throw RollingError("the window wouldn't move onto the 2x display") }
      }
      let capture = try await begin(o, in: dir, app: app, window: window, content: content, scale: onHiDPI.map { _ in 2 })
      capture.onHiDPI = onHiDPI
      return capture
    } catch {
      onHiDPI?.undo()
      throw error
    }
  }

  /// One app's window, where it is now, at `scale` pixels a point when that's known.
  private static func begin(
    _ o: Options, in dir: URL, app: NSRunningApplication, window: SCWindow, content: SCShareableContent, scale: Double?
  ) async throws -> Capture {
    let ax = AX.window(app.processIdentifier, near: window.frame)
    if let ax { AX.raise(ax, pid: app.processIdentifier) }
    app.activate(options: [.activateAllWindows])
    pause(0.25)

    let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
    let tracker = WindowTracker(id: window.windowID, frame: window.frame)
    if o.mode == .display {
      let member = Member(name: o.apps?.first?.name ?? o.app, app: app, window: window, tracker: tracker)
      return try await whole(o, in: dir, members: [member], displays: content.displays, around: center)
    }
    let display = content.displays.first { $0.frame.contains(center) } ?? content.displays.first
    let recorder = try Recorder(
      window: window, display: display, apps: window.owningApplication.map { [$0] } ?? [], mode: o.mode == .apps ? .app : o.mode,
      url: dir.appendingPathComponent("master.mov"), fps: o.fps, codec: o.codec, sound: o.sound || o.soundFrom != nil,
      soundFrom: try await Sound.apps(named: o.soundFrom), pixelScale: scale)
    let log = Log()
    let sampler = Sampler(log: log, window: tracker, pids: [app.processIdentifier], listen: o.listen, followWindow: o.mode == .window)
    let member = Member(name: o.apps?.first?.name ?? o.app, app: app, window: window, tracker: tracker)
    let started = Capture(members: [member], dir: dir, tracker: tracker, log: log, recorder: recorder, sampler: sampler, fps: o.fps, limits: o.limits)
    // Measured before recording: while it records, macOS draws its pill
    // over the buttons this goes by.
    started.titleBar = ax.flatMap(AX.titleBar)
    started.buttons = ax.map(AX.hasButtons)
    let capture = try await started.roll(render: o.render)
    await capture.outline(display, mode: o.mode)
    return capture
  }

  /// All of one display, with `members` the apps steps act in (none when
  /// someone just records their screen): the one `o.display` names, else
  /// the one under `point`, else the main one.
  private static func whole(_ o: Options, in dir: URL, members: [Member], displays: [SCDisplay], around point: CGPoint?) async throws -> Capture {
    let display = try Displays.pick(o.display, from: displays, around: point)
    // The border around the screen is Rolling's own window, and a display
    // is recorded with everything on it: so it goes up first, and Rolling's
    // windows are then left out by name. If macOS won't list Rolling, there
    // is no border. Nor when Rolling itself is what's being shown.
    var me: SCRunningApplication?
    if !members.contains(where: { $0.app.processIdentifier == getpid() }) {
      await MainActor.run { Outline.show(display: display.displayID) }
      for _ in 0..<10 where me == nil {
        me = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true).applications.first { $0.processID == getpid() }
        if me == nil { try? await Task.sleep(nanoseconds: 50_000_000) }
      }
      if me == nil { await MainActor.run { Outline.hide() } }
    }
    do {
      let tracker = WindowTracker(id: kCGNullWindowID, frame: display.frame)
      let recorder = try Recorder(
        window: nil, display: display, apps: me.map { [$0] } ?? [], mode: .display,
        url: dir.appendingPathComponent("master.mov"), fps: o.fps, codec: o.codec, sound: o.sound || o.soundFrom != nil,
        soundFrom: try await Sound.apps(named: o.soundFrom))
      let log = Log()
      // Keys typed into any app count: the whole screen is the subject.
      let sampler = Sampler(log: log, window: tracker, pids: [], listen: o.listen, followWindow: false)
      let started = Capture(
        members: members, display: Displays.name(display.displayID), dir: dir, tracker: tracker, log: log, recorder: recorder,
        sampler: sampler, fps: o.fps, limits: o.limits)
      // No title bar to trim, and no window's buttons for macOS to put its
      // sharing pill over.
      started.titleBar = 0
      started.buttons = false
      return try await started.roll(render: o.render)
    } catch {
      await MainActor.run { Outline.hide() }
      throw error
    }
  }

  /// Several apps at once: opens each, places their windows (in a row, a
  /// column, or where they are), and records the region of the screen that
  /// holds them all, so what one does shows in the others live.
  private static func beginMany(_ o: Options, apps specs: [AppSpec], in dir: URL) async throws -> Capture {
    if o.hidpi { throw RollingError("--hidpi records one app's window; record several apps without it") }
    var opened: [NSRunningApplication] = []
    for spec in specs { opened.append(try await Apps.open(spec.app)) }
    pause(0.3)
    var windows: [SCWindow] = []
    for (spec, app) in zip(specs, opened) {
      do {
        windows.append(try await Apps.window(of: app, title: spec.window).0)
      } catch {
        // Only the Space in front is drawn, so all of them have to be on it.
        throw RollingError("\(error); every app's window has to be on the Space in front, so move it to this one (or open one here)")
      }
    }
    for i in windows.indices {
      if let j = windows.indices.first(where: { $0 < i && windows[$0].windowID == windows[i].windowID }) {
        throw RollingError("\(specs[j].app) and \(specs[i].app) are the same window; give each a window title to tell them apart")
      }
    }

    // Place them, then look again for where they ended up: an app can keep
    // its own size (Calculator does).
    let targets = Apps.arrange(windows.map(\.frame), specs: specs, layout: o.layout, stage: o.size, gap: o.gap)
    for (i, target) in targets.enumerated() {
      guard let target else { continue }
      Apps.place(windows[i], pid: opened[i].processIdentifier, size: target.size, origin: target.origin)
    }
    /// Looks again for where the windows ended up, once they've had a moment.
    func settled(after seconds: Double) async throws -> SCShareableContent {
      pause(seconds)
      let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
      windows = windows.map { w in content.windows.first { $0.windowID == w.windowID } ?? w }
      return content
    }
    var content = try await settled(after: 0.4)
    // An app can keep its own size: Calculator stays small, Activity Monitor
    // won't go narrow. Lay them out again as they came out, first making
    // room in a line too wide for the screen by narrowing the windows in it
    // that do give way.
    let flow = specs.indices.filter { specs[$0].origin == nil }
    if o.layout != .free, flow.count > 1, let visible = Apps.visibleFrame(around: CGPoint(x: windows[0].frame.midX, y: windows[0].frame.midY)) {
      var narrowed = false
      for line in Apps.lines(flow.count, layout: o.layout) where line.count > 1 {
        let members = line.map { flow[$0] }
        let width = members.reduce(0) { $0 + windows[$1].frame.width } + o.gap * Double(members.count - 1)
        let excess = width - visible.width
        // The ones that took the size they were given can give way.
        let giving = members.filter { i in targets[i].map { abs($0.width - windows[i].frame.width) < 2 } ?? false }
        let room = giving.reduce(0) { $0 + windows[$1].frame.width }
        guard excess > 0, room > 0 else { continue }
        for i in giving {
          let f = windows[i].frame
          // Not past a usable width: a line still too wide overlaps instead.
          let size = CGSize(width: max(320, (f.width - excess * f.width / room).rounded(.down)), height: f.height)
          Apps.place(windows[i], pid: opened[i].processIdentifier, size: size, origin: f.origin)
          narrowed = true
        }
      }
      if narrowed { content = try await settled(after: 0.3) }
      let packed = Apps.pack(flow.map { windows[$0].frame.size }, layout: o.layout, gap: o.gap, in: visible)
      var moved = false
      for (k, i) in flow.enumerated() where abs(packed[k].minX - windows[i].frame.minX) + abs(packed[k].minY - windows[i].frame.minY) > 1 {
        Apps.place(windows[i], pid: opened[i].processIdentifier, size: nil, origin: packed[k].origin)
        moved = true
      }
      if moved { content = try await settled(after: 0.3) }
    }
    // The first app ends up in front, where typing goes until a step says.
    for (window, app) in zip(windows, opened).reversed() {
      if let ax = AX.window(app.processIdentifier, near: window.frame) { AX.raise(ax, pid: app.processIdentifier) }
      app.activate(options: [])
      pause(0.15)
    }
    pause(0.25)

    var region = windows.dropFirst().reduce(windows[0].frame) { $0.union($1.frame) }.integral
    let center = CGPoint(x: region.midX, y: region.midY)
    let members = specs.indices.map { i in
      Member(name: specs[i].name ?? specs[i].app, app: opened[i], window: windows[i], tracker: WindowTracker(id: windows[i].windowID, frame: windows[i].frame))
    }
    if o.mode == .display { return try await whole(o, in: dir, members: members, displays: content.displays, around: center) }
    guard let display = content.displays.first(where: { $0.frame.contains(center) }) ?? content.displays.first else {
      throw RollingError("no display to record on")
    }
    region = region.intersection(display.frame)
    if region.width < 80 || region.height < 60 { throw RollingError("the windows aren't on one display; move them onto the same one") }
    var seen = Set<pid_t>()
    let owners = windows.compactMap(\.owningApplication).filter { seen.insert($0.processID).inserted }

    // Only the windows chosen, of those apps: their other windows open now
    // stay out, though menus, popovers and sheets they open later show.
    // Finder's desktop icons are its windows too, below every other.
    let chosen = Set(windows.map(\.windowID))
    let everything = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    let others = everything.windows.filter { w in
      w.windowLayer <= 0 && !chosen.contains(w.windowID) && owners.contains { $0.processID == w.owningApplication?.processID }
    }
    let tracker = WindowTracker(id: windows[0].windowID, frame: region)
    let recorder = try Recorder(
      window: windows[0], display: display, apps: owners, region: region, except: others, mode: .apps,
      url: dir.appendingPathComponent("master.mov"), fps: o.fps, codec: o.codec, sound: o.sound || o.soundFrom != nil,
      soundFrom: try await Sound.apps(named: o.soundFrom))
    let log = Log()
    let sampler = Sampler(log: log, window: tracker, pids: Set(opened.map(\.processIdentifier)), listen: o.listen, followWindow: false)
    let started = Capture(members: members, dir: dir, tracker: tracker, log: log, recorder: recorder, sampler: sampler, fps: o.fps, limits: o.limits)
    // Title bars in different places: nothing to trim.
    started.titleBar = 0
    started.layout = members.map { m in
      SessionWindow(
        app: m.app.localizedName ?? m.name, title: m.window.title ?? "",
        x: m.window.frame.minX - region.minX, y: m.window.frame.minY - region.minY, width: m.window.frame.width, height: m.window.frame.height)
    }
    do {
      let capture = try await started.roll(render: o.render)
      capture.followWindows()
      await capture.outline(display, mode: .apps)
      return capture
    } catch let error as RollingError where error.description.hasPrefix("no frame arrived") {
      throw RollingError("no frame arrived from the windows in 5 seconds; they have to stay on the Space in front while recording (another Space or a full-screen app in front shows none of them)")
    }
  }

  /// Borders the screen being recorded so it's plain it's taken: hands off
  /// while a script plays. Not when Rolling records itself as an app, whose
  /// windows that recording would include.
  private func outline(_ display: SCDisplay?, mode: Recorder.Mode) async {
    guard let display else { return }
    if mode != .window, members.contains(where: { $0.app.processIdentifier == getpid() }) { return }
    await MainActor.run { Outline.show(display: display.displayID) }
  }

  /// Notes each window's frame 20 times a second while recording several,
  /// so the render can follow a window that moves or changes size (its
  /// pill cover goes with it).
  private func followWindows() {
    moves = members.map { _ in [] }
    let thread = Thread { [self] in
      var last = members.map(\.window.frame)
      while true {
        let done = lock.withLock { stopped }
        if done { return }
        let now = hostNow()
        for (i, m) in members.enumerated() {
          m.tracker.refresh()
          let f = m.tracker.frame
          guard abs(f.minX - last[i].minX) + abs(f.minY - last[i].minY) + abs(f.width - last[i].width) + abs(f.height - last[i].height) > 0.5 else { continue }
          last[i] = f
          lock.withLock { moves[i].append((now, f)) }
        }
        pause(0.05)
      }
    }
    thread.qualityOfService = .utility
    thread.start()
  }

  /// Takes the clean still, starts recording and listening, and writes what
  /// a recording cut off needs to be put back together.
  private func roll(render: RenderOptions?) async throws -> Capture {
    let started = self
    if let still = await recorder.still() { savePNG(still, to: dir.appendingPathComponent("clean.png")) }
    started.start = try await recorder.start()
    sampler.start()
    let pending = Pending(
      pid: getpid(), start: started.start, startedAt: Date(), app: name, title: title,
      width: Double(recorder.pixelWidth) / recorder.scale, height: Double(recorder.pixelHeight) / recorder.scale,
      scale: recorder.scale, fps: fps, alpha: recorder.alpha, limits: limits, render: render, titleBar: started.titleBar,
      buttons: started.buttons)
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
      var missing = [Int](repeating: 0, count: members.count)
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
        let done = lock.withLock { stopped }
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
          tell("rolling: the recording stops in 1 min, at its \(Limits.minutes(limits.maxSeconds)) limit\n")
        }
        // A closed window is either kept hidden by its app (off screen and
        // fully transparent; it can still send the odd frame) or gone. The
        // window list alone has dropped a window that was still open, so a
        // gone window also has to have stopped sending frames and be gone
        // from ScreenCaptureKit's list. Either way it takes three seconds
        // running before the recording stops for it.
        let frames = recorder.frames
        // A display goes on being recorded whatever opens, closes or quits on it.
        for (i, member) in members.enumerated() where display == nil {
          let app = member.app
          let id = member.window.windowID
          let which = members.count == 1 ? "the" : "\(app.localizedName ?? member.name)'s"
          let closed: Bool
          switch WindowTracker.state(id) {
          case .open: closed = false
          case .hidden: closed = true
          case .missing: closed = frames == lastFrames && Self.listed(id) == false
          }
          if app.isTerminated || (kill(app.processIdentifier, 0) != 0 && errno == ESRCH) {
            fire(members.count == 1 ? "the app quit" : "\(app.localizedName ?? member.name) quit")
          } else if closed {
            missing[i] += 1
            if missing[i] >= 3 { fire("\(which) window closed") }
          } else {
            missing[i] = 0
          }
        }
        lastFrames = frames
        if Screen.isLocked {
          lockedSince = lockedSince ?? now
          if let since = lockedSince, let wait = limits.lockedSeconds, now - since >= wait { fire("the screen was locked") }
        } else {
          lockedSince = nil
        }
        // Sound being heard counts as something happening.
        if let idle = limits.idleSeconds, now - max(log.lastActivity, recorder.heardAt) >= idle {
          fire("nothing happened \(display == nil ? "in the window" : "on the screen") for \(Limits.minutes(idle)) (--idle-stop sets another)")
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
    lock.withLock { stopped = true }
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
    defer { onHiDPI?.undo() }
    markStopped()
    await MainActor.run { Outline.hide() }
    sampler.stop()
    let duration = try await recorder.stop()
    mergeMarks()
    let (cursor, events) = log.relative(to: start, duration: duration)
    var session = Session(
      app: name, title: title,
      width: Double(recorder.pixelWidth) / recorder.scale, height: Double(recorder.pixelHeight) / recorder.scale,
      scale: recorder.scale, fps: fps, duration: duration, alpha: recorder.alpha, titleBar: titleBar,
      cursor: cursor, events: events, render: render)
    let extras = log.extraCursors(from: start).filter { !$0.isEmpty }
    if !extras.isEmpty { session.cursors = extras }
    session.audible = Sound.audible(in: dir.appendingPathComponent("master.mov"))
    session.buttons = buttons
    let moved = lock.withLock { moves }
    let region = tracker.frame
    session.windows = layout.map { windows in
      windows.enumerated().map { i, w in
        var w = w
        let list = i < moved.count ? moved[i] : []
        if !list.isEmpty {
          w.moves = list.map { m in
            [max(0, m.t - start), m.frame.minX - region.minX, m.frame.minY - region.minY, m.frame.width, m.frame.height]
          }
        }
        return w
      }
    }
    try session.save(dir)
    try? journal?.close()
    try? FileManager.default.removeItem(at: dir.appendingPathComponent(Pending.file))
    try? FileManager.default.removeItem(at: dir.appendingPathComponent(Pending.journal))
    let dropped = recorder.framesDropped > 0 ? ", \(recorder.framesDropped) dropped" : ""
    if recorder.soundDropped > 0 {
      tell("rolling: \(recorder.soundDropped) moments of sound were dropped; the render has silence there\n")
    }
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
  /// The app steps act in now: the first, until a step's `in` says.
  private var current = 0
  private var member: Member { capture.members[current] }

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
        throw RollingError("\(script.place(i)): \(error)")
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
      if let why = capture.stopReason { throw RollingError("stopped at \(script.place(i)): \(why)") }
      do {
        try perform(step, index: i)
      } catch {
        throw RollingError("\(script.place(i)): \(error)")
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
    if let tracks = step.together {
      if let name = step.in { current = try memberIndex(name) }
      try together(tracks)
      return
    }
    if let name = step.in { try use(name) }
    if let seconds = step.pause { pause(seconds) }
    let curve = try Curve.named(step.curve)
    if let target = step.move { driver.move(to: try point(target), duration: step.duration, curve: curve ?? .natural) }
    if let target = step.click { try click(target, button: .left, count: 1, duration: step.duration, curve: curve) }
    if let target = step.doubleClick { try click(target, button: .left, count: 2, duration: step.duration, curve: curve) }
    if let target = step.rightClick { try click(target, button: .right, count: 1, duration: step.duration, curve: curve) }
    if step.type != nil || step.key != nil { focus() }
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
      if let at = scroll.at { driver.move(to: try point(at), duration: nil, curve: curve ?? .natural) }
      let p = capture.tracker.local(driver.position)
      log.add(Event(t: hostNow(), kind: .scroll, x: p.x, y: p.y))
      driver.scroll(dx: scroll.dx ?? 0, dy: scroll.dy ?? 0, duration: step.duration ?? 0.7, curve: curve ?? .easeOut)
    }
    if let drag = step.drag {
      driver.move(to: try point(drag.from), duration: nil, curve: curve ?? .natural)
      let p = capture.tracker.local(driver.position)
      log.add(Event(t: hostNow(), kind: .click, x: p.x, y: p.y))
      driver.drag(to: try point(drag.to), duration: step.duration, curve: curve ?? .natural)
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
        track: zoom.track == true && zoom.at != nil ? true : nil, box: zoom.box, time: zoom.time,
        curve: try Curve.named(zoom.curve)?.rawValue)
      if zoom.duration == nil { openZoom = event } else { log.add(event) }
    }
    if step.zoomOut == true, var open = openZoom {
      open.duration = hostNow() - open.t
      log.add(open)
      openZoom = nil
    }
    try wait(step)
    if let name = step.marker { log.add(Event(t: hostNow(), kind: .marker, text: name)) }
    if let text = step.say, let said = speech[index] {
      // One voice at a time: a line waits for the one before it to end.
      pause(speakingUntil - hostNow())
      let t = hostNow()
      log.add(Event(
        t: t, kind: .say, text: text, duration: said.duration, clip: Self.clip(index),
        voice: step.voice ?? script.voice ?? Voice.standard, pace: step.pace.flatMap { $0 == 1 ? nil : $0 }, words: said.words,
        caption: step.caption))
      // A breath after it, before the next line or step.
      let tail = max(0, script.narrationTail ?? Voice.tail)
      speakingUntil = t + said.duration + tail
      if step.overlap != true { pause(said.duration + tail) }
    }
  }

  /// Makes the app called `name` the one steps act in, and brings it to
  /// the front.
  private func use(_ name: String) throws {
    current = try memberIndex(name)
    focus()
  }

  private func memberIndex(_ name: String) throws -> Int {
    guard let i = capture.members.firstIndex(where: { $0.answers(to: name) }) else {
      let names = capture.members.map { "\"\($0.name)\"" }.joined(separator: ", ")
      throw RollingError("no app called \"\(name)\" is recorded; in takes one of \(names)")
    }
    return i
  }

  // MARK: Steps run together

  /// Where a drawn cursor is, in global points; read by the thread that
  /// logs it while its track moves it.
  private final class DrawnCursor: @unchecked Sendable {
    private let lock = NSLock()
    private var p: CGPoint
    private var over = false
    init(_ p: CGPoint) { self.p = p }
    var point: CGPoint {
      get { lock.withLock { p } }
      set { lock.withLock { p = newValue } }
    }
    /// Its track has run all its steps: an extra cursor then fades out.
    var done: Bool {
      get { lock.withLock { over } }
      set { lock.withLock { over = newValue } }
    }
  }

  /// Runs each list of steps at once, on its own thread with its own drawn
  /// cursor. Glides only move the drawn cursor; a click takes the real mouse
  /// there for a moment, in turn with the others; typing and keys go
  /// straight to each track's app, in front or not. The first track's
  /// cursor is the recording's cursor; the others are extra cursors.
  private func together(_ tracks: [[Step]]) throws {
    guard !tracks.isEmpty else { return }
    let log = capture.log
    let start = driver.position
    let cursors = tracks.map { _ in DrawnCursor(start) }
    let running = Box(true)
    let lock = NSLock()
    log.drawCursor(true)
    // Every cursor where it is, 120 times a second.
    let logger = Thread { [capture] in
      while lock.withLock({ running.value }) {
        let t = hostNow()
        for (i, c) in cursors.enumerated() where i == 0 || !c.done {
          let p = capture.tracker.local(c.point)
          if i == 0 { log.cursor(at: t, p) } else { log.extra(i, at: t, p) }
        }
        pause(1.0 / 120)
      }
    }
    logger.qualityOfService = .userInteractive
    logger.start()

    let group = DispatchGroup()
    var failures: [Int: Error] = [:]
    var ended: [Int: Int] = [:]
    for (n, steps) in tracks.enumerated() {
      group.enter()
      let thread = Thread { [self] in
        defer { group.leave() }
        // Each track its own rhythm, the same every run.
        let hand = Driver(seed: (script.seed ?? 1) &+ UInt64(n + 1) &* 7919, speed: script.speed ?? 1)
        var app = current
        do {
          for (k, step) in steps.enumerated() {
            if let why = capture.stopReason { throw RollingError("stopped: \(why)") }
            do {
              if let name = step.in { app = try memberIndex(name) }
              try perform(step, track: hand, cursor: cursors[n], in: capture.members[app])
            } catch {
              throw RollingError("step \(k + 1): \(error)")
            }
          }
        } catch {
          lock.withLock { failures[n] = error }
        }
        lock.withLock { ended[n] = app }
        cursors[n].done = true
      }
      thread.qualityOfService = .userInteractive
      thread.start()
    }
    group.wait()
    lock.withLock { running.value = false }
    // The real mouse goes where the first track's cursor ended, and is the
    // recording's cursor again from there.
    let end = cursors[0].point
    Self.input.lock()
    driver.move(to: end, duration: 0.01)
    Self.input.unlock()
    pause(1.0 / 60)
    log.drawCursor(false)
    current = ended[0] ?? current
    if let (n, error) = failures.sorted(by: { $0.key < $1.key }).first {
      throw RollingError("together list \(n + 1) \(error)")
    }
  }

  private static var input: NSLock { Driver.input }

  /// One step of a track run together: `hand` paces it, `cursor` is its
  /// drawn cursor, and it acts in `app`.
  private func perform(_ step: Step, track hand: Driver, cursor: DrawnCursor, in app: Member) throws {
    let log = capture.log
    let pid = app.app.processIdentifier
    if let seconds = step.pause { pause(seconds) }
    func glide(to target: Target) throws -> CGPoint {
      let p = try point(target, in: app, cursor: cursor.point)
      hand.glide(from: cursor.point, to: p, duration: step.duration, curve: try Curve.named(step.curve) ?? .natural) { cursor.point = $0 }
      return p
    }
    if let target = step.move { _ = try glide(to: target) }
    for (target, button, count) in [(step.click, CGMouseButton.left, 1), (step.doubleClick, .left, 2), (step.rightClick, .right, 1)] {
      guard let target else { continue }
      let p = try glide(to: target)
      pause(0.08)
      let local = capture.tracker.local(p)
      log.add(Event(t: hostNow(), kind: button == .right ? .rightClick : .click, x: local.x, y: local.y))
      hand.jumpClick(at: p, button: button, count: count)
    }
    if let text = step.type {
      log.add(Event(t: hostNow(), kind: .type, text: nil))
      hand.type(text, cps: step.cps ?? 14, to: pid)
    }
    if let chord = step.key {
      let t = hostNow()
      let label = try hand.key(chord, to: pid)
      log.add(Event(t: t, kind: .key, text: label))
    }
    try wait(step, in: app, cursor: cursor.point)
    if let name = step.marker { log.add(Event(t: hostNow(), kind: .marker, text: name)) }
  }

  /// Brings the app steps act in to the front, so typing and keys go to it.
  /// A click needs no help: it brings forward whatever it lands on.
  private func focus() {
    guard capture.members.count > 1 || capture.display != nil else { return }
    let app = member.app
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier else { return }
    member.tracker.refresh()
    if let ax = AX.window(app.processIdentifier, near: member.tracker.frame) { AX.raise(ax, pid: app.processIdentifier) }
    app.activate(options: [])
    let deadline = hostNow() + 1
    while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier, hostNow() < deadline { pause(0.03) }
    pause(0.1)
  }

  private func click(_ target: Target, button: CGMouseButton, count: Int, duration: Double?, curve: Curve?) throws {
    let p = try point(target)
    driver.move(to: p, duration: duration, curve: curve ?? .natural)
    pause(0.08)
    let local = capture.tracker.local(p)
    capture.log.add(Event(t: hostNow(), kind: button == .right ? .rightClick : .click, x: local.x, y: local.y))
    driver.click(at: p, button: button, count: count)
  }

  /// Where `target` is on screen, in global points, waiting up to `timeout`
  /// for an element to appear.
  /// In `app` (the one steps act in by default); `cursor` is where a drawn
  /// cursor is, for steps run together.
  private func point(_ target: Target, timeout: Double = 3, in app: Member? = nil, cursor: CGPoint? = nil) throws -> CGPoint {
    let member = app ?? self.member
    if target.cursor == true { return cursor ?? driver.position }
    let offset = CGPoint(x: target.dx ?? 0, y: target.dy ?? 0)
    // With several apps, x and y are points in the window steps act in, and
    // the region recorded stays put while that window may not.
    let tracker = member.tracker
    if tracker !== capture.tracker { tracker.refresh() }
    if target.text == nil, target.role == nil, target.id == nil {
      guard let x = target.x, let y = target.y else { throw RollingError("a target needs a label, role, id or x and y") }
      return tracker.global(CGPoint(x: x + offset.x, y: y + offset.y))
    }
    let deadline = hostNow() + timeout
    repeat {
      if let found = element(target, in: member), let frame = AX.frame(found) {
        return CGPoint(x: frame.midX + offset.x, y: frame.midY + offset.y)
      }
      pause(0.15)
    } while hostNow() < deadline
    throw RollingError("nothing matching \(Self.query(target).label) is on screen\(capture.members.count > 1 ? " in \(member.name)" : "")")
  }

  private static func query(_ target: Target) -> AX.Query {
    AX.Query(text: target.text, role: target.role, id: target.id, index: target.index ?? 0)
  }

  /// What `target` names in `member`: in its window first, then anywhere in
  /// the app, for menus, sheets and popovers.
  private func element(_ target: Target, in member: Member) -> AXUIElement? {
    let query = Self.query(target)
    let pid = member.app.processIdentifier
    let tracker = member.tracker
    let window = AX.window(pid, near: tracker.frame)
    return window.flatMap { AX.find(query, in: $0, within: tracker.frame) } ?? AX.find(query, in: AX.app(pid), within: nil)
  }

  /// A `wait` step: until what it names is on screen, or with `gone` until
  /// it isn't, or with `value` until that element's value (or title) says so.
  private func wait(_ step: Step, in app: Member? = nil, cursor: CGPoint? = nil) throws {
    guard let target = step.wait else { return }
    let timeout = step.timeout ?? 10
    guard step.gone == true || step.value != nil else {
      _ = try point(target, timeout: timeout, in: app, cursor: cursor)
      return
    }
    let member = app ?? self.member
    if member.tracker !== capture.tracker { member.tracker.refresh() }
    let want = step.value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    var seen: String?
    var found = false
    let deadline = hostNow() + timeout
    repeat {
      let element = element(target, in: member)
      if step.gone == true {
        if element == nil { return }
      } else if let element {
        found = true
        let node = AX.node(element)
        seen = node.value ?? node.title
        if let seen, seen.lowercased().contains(want) { return }
      }
      pause(0.15)
    } while hostNow() < deadline
    let label = Self.query(target).label
    let seconds = String(format: "%g", timeout)
    if step.gone == true { throw RollingError("\(label) is still on screen after \(seconds) s") }
    if !found { throw RollingError("nothing matching \(label) is on screen") }
    throw RollingError("\(label) says \(seen.map { "\"\($0)\"" } ?? "nothing"), not \"\(step.value ?? "")\", after \(seconds) s")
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
