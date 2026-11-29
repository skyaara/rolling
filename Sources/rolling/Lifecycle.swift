import Foundation

/// Where a live recording is in its life. It only moves forward, along
/// `Phase.next`; `Lifecycle` refuses any other move.
///
///     starting ──► recording ──► stopping ──► saved ──► rendering ──► done
///        │                          │           │
///        └──────► failed ◄──────────┘           └──────────────────► done
///
/// - `starting`: the checks passed and the app and window are opening.
/// - `recording`: frames are being captured and the watchdog is watching.
/// - `stopping`: something asked it to stop (`reason` says what); the
///   master is being finished.
/// - `saved`: `session.json` is written, so the recording is safe whatever
///   happens next.
/// - `rendering`: making the video (`progress` from 0 to 1).
/// - `done`: finished. `error` is set when the render failed; the
///   recording itself is still safe.
/// - `failed`: nothing usable was recorded; `error` says why.
///
/// A recorder that dies in `starting`, `recording` or `stopping` leaves its
/// recording cut off, for `rolling recover`; one that dies in `saved` or
/// `rendering` leaves it safe and only the render undone.
enum Phase: String, Codable, CaseIterable {
  case starting, recording, stopping, saved, rendering, done, failed

  /// The phases each one may move to.
  var next: Set<Phase> {
    switch self {
    case .starting: return [.recording, .failed]
    case .recording: return [.stopping]
    case .stopping: return [.saved, .failed]
    case .saved: return [.rendering, .done]
    case .rendering: return [.done]
    case .done, .failed: return []
    }
  }

  var finished: Bool { next.isEmpty }
  /// Whether the recording is safe on disk.
  var safe: Bool { self == .saved || self == .rendering || self == .done }
  /// Whether stopping it still means something.
  var stoppable: Bool { self == .starting || self == .recording }
}

/// The live recording, in `~/.rolling/current.json`, rewritten at every
/// move, so `rolling status`, `rolling stop` and the studio see where it is.
struct Current: Codable {
  var dir: String
  var pid: Int32
  /// The app being recorded, once its window is found.
  var app: String?
  var phase: Phase = .starting
  var since: Date = Date()
  var reason: String?
  var error: String?
  var progress: Double?

  static var url: URL { rollingHome.appendingPathComponent("current.json") }

  /// The recording now, if its recorder is still running.
  static func load() throws -> Current {
    guard let current = read(), isRolling(current.pid) else { throw RollingError("nothing is recording") }
    return current
  }

  /// What the file says, whether or not its recorder is still running.
  static func read() -> Current? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try? decoder.decode(Current.self, from: data)
  }

  func save() throws {
    try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(self).write(to: Self.url, options: .atomic)
  }

  static func clear() { try? FileManager.default.removeItem(at: url) }
}

/// One live recording from start to end: holds the recording lock, so only
/// one runs at a time, and moves `Current` through its phases.
final class Lifecycle: @unchecked Sendable {
  private let lock = NSLock()
  private var current: Current
  private let lockFile: Int32
  private var lastProgress = Date.distantPast

  /// Takes the recording lock. The kernel lets go of it when the process
  /// ends however it ends, so a crash never leaves it held.
  init(dir: URL) throws {
    try FileManager.default.createDirectory(at: rollingHome, withIntermediateDirectories: true)
    let path = rollingHome.appendingPathComponent("recording.lock").path
    let fd = open(path, O_RDWR | O_CREAT, 0o644)
    guard fd >= 0 else { throw RollingError("can't open \(path): \(String(cString: strerror(errno)))") }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
      close(fd)
      let other = Current.read()
      throw RollingError("already recording\(other.map { " into \($0.dir) (\($0.phase.rawValue))" } ?? ""); `rolling stop` it first")
    }
    lockFile = fd
    current = Current(dir: dir.path, pid: getpid())
    try current.save()
  }

  deinit { close(lockFile) }

  var phase: Phase {
    lock.lock()
    defer { lock.unlock() }
    return current.phase
  }

  /// Moves to `phase`, or throws if that isn't a move `Phase.next` allows.
  func move(to phase: Phase, app: String? = nil, reason: String? = nil, error: String? = nil) throws {
    lock.lock()
    defer { lock.unlock() }
    guard current.phase.next.contains(phase) else {
      throw RollingError("a recording can't go from \(current.phase.rawValue) to \(phase.rawValue)")
    }
    current.phase = phase
    current.since = Date()
    if let app { current.app = app }
    if let reason { current.reason = reason }
    if let error { current.error = error }
    current.progress = phase == .rendering ? 0 : nil
    try current.save()
  }

  /// The render's progress, written at most four times a second.
  func progress(_ value: Double) {
    lock.lock()
    defer { lock.unlock() }
    guard current.phase == .rendering, Date().timeIntervalSince(lastProgress) >= 0.25 || value >= 1 else { return }
    lastProgress = Date()
    current.progress = value
    try? current.save()
  }

  /// Fails from wherever it can, keeping the first error.
  func fail(_ error: Error) {
    let message = "\(error)"
    switch phase {
    case .starting, .stopping: try? move(to: .failed, error: message)
    case .recording:
      try? move(to: .stopping, reason: "an error")
      try? move(to: .failed, error: message)
    case .saved, .rendering: try? move(to: .done, error: message)
    case .done, .failed: break
    }
  }

  /// The recording is over: nothing is live any more.
  func end() { Current.clear() }
}

/// How live recordings stop by themselves, in `~/.rolling/config.json`, so
/// the studio, `rolling settings` and agents' recordings agree. `--max` and
/// `--idle-stop` override them for one recording.
struct RecordingSettings: Codable, Equatable {
  /// The longest a recording runs, in minutes.
  var maxMinutes: Double?
  /// Stop after this many minutes with nothing happening; 0 never.
  var idleMinutes: Double?
  /// Stop once the screen has been locked for 30 seconds.
  var stopWhenLocked: Bool?
  /// Space always left free on the disk, in GB.
  var keepFreeGB: Double?

  static let maxRange = 1.0...480
  static let idleRange = 0.0...240
  static let keepFreeRange = 0.5...100

  var max: Double { maxMinutes ?? 30 }
  var idle: Double { idleMinutes ?? 10 }
  var locked: Bool { stopWhenLocked ?? true }
  var keepFree: Double { keepFreeGB ?? 1 }

  /// Throws when a value is out of its range.
  func validate() throws {
    if let v = maxMinutes, !Self.maxRange.contains(v) { throw RollingError("the longest recording has to be 1 to 480 minutes") }
    if let v = idleMinutes, !Self.idleRange.contains(v) { throw RollingError("stopping when nothing happens takes 0 (never) to 240 minutes") }
    if let v = keepFreeGB, !Self.keepFreeRange.contains(v) { throw RollingError("space kept free has to be 0.5 to 100 GB") }
  }

  static func load() -> RecordingSettings { Library.config().recording ?? RecordingSettings() }

  /// The same settings with each default left unset, so a later change of
  /// default reaches everyone who never chose otherwise.
  var normalized: RecordingSettings {
    RecordingSettings(
      maxMinutes: max == 30 ? nil : max, idleMinutes: idle == 10 ? nil : idle,
      stopWhenLocked: locked ? nil : false, keepFreeGB: keepFree == 1 ? nil : keepFree)
  }

  func save() throws {
    try validate()
    let saved = normalized
    var config = Library.config()
    config.recording = saved == RecordingSettings() ? nil : saved
    try Library.save(config)
  }

  /// The limits a recording starts with.
  var limits: Limits {
    Limits(
      maxSeconds: max * 60, idleSeconds: idle > 0 ? idle * 60 : nil, lockedSeconds: locked ? 30 : nil,
      keepFreeBytes: Int64(keepFree * Double(Disk.gb)))
  }
}

/// What `rolling status` and the studio show about the live recording.
struct LiveStatus {
  var current: Current
  var running: Bool
  var app: String?
  var seconds: Double?
  var bytes: Int64
  var limits: Limits?

  static func now() -> LiveStatus? {
    guard let current = Current.read() else { return nil }
    let dir = URL(fileURLWithPath: current.dir)
    let pending = Pending.load(dir)
    let master = dir.appendingPathComponent("master.mov").path
    let bytes = ((try? FileManager.default.attributesOfItem(atPath: master)[.size]) as? NSNumber)?.int64Value ?? 0
    let seconds = pending.map { hostNow() - $0.start }
    return LiveStatus(
      current: current, running: isRolling(current.pid), app: current.app ?? pending?.app, seconds: current.phase == .recording ? seconds : nil,
      bytes: bytes, limits: pending?.limits)
  }

  /// One line: what it's doing and, while recording, when it stops.
  var line: String {
    let name = app ?? URL(fileURLWithPath: current.dir).lastPathComponent
    guard running else {
      return current.phase.safe
        ? "\(name): the recorder stopped while \(current.phase.rawValue); the recording is safe"
        : "\(name): the recorder stopped while \(current.phase.rawValue); `rolling recover` puts it back"
    }
    switch current.phase {
    case .starting: return "starting to record \(name)"
    case .recording:
      let s = seconds ?? 0
      let left = limits.map { ", stops by itself in \(Limits.minutes(Swift.max(0, $0.maxSeconds - s)))" } ?? ""
      return "recording \(name) for \(Limits.minutes(s)), \(Disk.size(bytes))\(left)"
    case .stopping: return "stopping \(name)\(current.reason.map { ": \($0)" } ?? "")"
    case .saved: return "saved \(name)"
    case .rendering: return String(format: "rendering \(name), %.0f%%", (current.progress ?? 0) * 100)
    case .done: return current.error.map { "\(name) is saved; its render failed: \($0)" } ?? "\(name) is done"
    case .failed: return "\(name) failed: \(current.error ?? "unknown error")"
    }
  }
}
