import AVFoundation
import AppKit
import CoreGraphics
import Darwin
import Foundation
import ScreenCaptureKit

/// Free space, and the floors Rolling keeps so a recording or a render never
/// fills the disk.
enum Disk {
  /// A gigabyte as Finder and Rolling's messages count it, so "keep 5 GB
  /// free" in Settings reads back as 5 GB.
  static let gb: Int64 = 1_000_000_000
  /// Space a recording needs free before it starts.
  static let toStart: Int64 = 2 * gb
  /// Space always left free. A recording stops, and a render gives up,
  /// before the disk gets this full.
  static let reserve: Int64 = 1 * gb
  /// A busy Retina window's master grows about 460 MB a minute; a final
  /// render is about 0.6 of its master. A recording stops while there is
  /// still room to render it.
  static let renderShare = 0.7
  /// `--ignore-space`: record and render without the space checks, down to
  /// `emergency`, where they stop anyway so the Mac stays usable.
  nonisolated(unsafe) static var ignoring = false
  static let emergency: Int64 = 250_000_000

  /// Bytes free on the volume holding `url` (or its nearest existing
  /// folder), counting space macOS frees on demand.
  static func free(_ url: URL) -> Int64? {
    var probe = url.standardizedFileURL
    while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 {
      probe.deleteLastPathComponent()
    }
    let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
    if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
    return values?.volumeAvailableCapacity.map(Int64.init)
  }

  static func size(_ bytes: Int64) -> String { Library.size(bytes) }

  /// Keeps an eye on the space free where `url` is, from a thread of its
  /// own, for a loop that can't spare the time to ask.
  final class Watch: @unchecked Sendable {
    private let lock = NSLock()
    private var found: Int64?
    private var running = true

    init(_ url: URL, floor: Int64, every seconds: Double = 1) {
      Thread.detachNewThread { [self] in
        while lock.withLock({ running }) {
          if let free = Disk.free(url), free < floor { lock.withLock { found = free } }
          Thread.sleep(forTimeInterval: seconds)
        }
      }
    }

    /// The space free, once it fell below the floor.
    var low: Int64? { lock.withLock { found } }

    func stop() { lock.withLock { running = false } }
  }
}

enum Screen {
  /// Whether the screen is locked. Nothing is drawn while it is, so a
  /// capture gets no frames.
  static var isLocked: Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    let value = session["CGSSessionScreenIsLocked"]
    return (value as? Bool) == true || (value as? Int) == 1
  }
}

/// The displays a recording can take whole (`--capture display`).
enum Displays {
  /// The screen with this display id.
  static func screen(_ id: CGDirectDisplayID) -> NSScreen? {
    NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
  }

  /// What macOS calls the display: "Built-in Retina Display".
  static func name(_ id: CGDirectDisplayID) -> String { screen(id)?.localizedName ?? "Display" }

  /// The main display (the one with the menu bar) first, then left to
  /// right: the order `rolling displays` numbers them in.
  static func ordered(_ displays: [SCDisplay]) -> [SCDisplay] {
    let main = CGMainDisplayID()
    return displays.sorted { a, b in
      if (a.displayID == main) != (b.displayID == main) { return a.displayID == main }
      return (a.frame.minX, a.frame.minY) < (b.frame.minX, b.frame.minY)
    }
  }

  /// The display `name` means: `main`, its number in `rolling displays`, or
  /// part of its name. With none given, the one under `point`, else the
  /// main one.
  static func pick(_ name: String?, from displays: [SCDisplay], around point: CGPoint? = nil) throws -> SCDisplay {
    let all = ordered(displays)
    guard let main = all.first else { throw RollingError("no display to record") }
    guard let name = name?.trimmingCharacters(in: .whitespaces).lowercased(), !name.isEmpty else {
      return point.flatMap { p in all.first { $0.frame.contains(p) } } ?? main
    }
    if name == "main" { return main }
    if let n = Int(name) {
      guard all.indices.contains(n - 1) else {
        throw RollingError("there is no display \(n); `rolling displays` lists \(all.count == 1 ? "the one there is" : "all \(all.count)")")
      }
      return all[n - 1]
    }
    guard let match = all.first(where: { Self.name($0.displayID).lowercased().contains(name) }) else {
      throw RollingError("no display called \(name); `rolling displays` lists them")
    }
    return match
  }
}

/// When a recording stops by itself, so one that is started and forgotten
/// can't run on and fill the disk.
struct Limits: Codable {
  /// The longest a recording runs.
  var maxSeconds = 1800.0
  /// Stops after this long with nothing happening (the cursor still, no
  /// clicks, scrolls or keys); nil never stops for that.
  var idleSeconds: Double? = 600
  /// Stops once the screen has been locked this long; nil never.
  var lockedSeconds: Double? = 30
  /// Space left free on the disk; nil for `Disk.reserve`.
  var keepFreeBytes: Int64?

  var keepFree: Int64 { keepFreeBytes ?? Disk.reserve }
  /// Space a recording needs free to start: room for a few minutes over
  /// what it keeps free.
  var toStart: Int64 { max(Disk.toStart, keepFree + Disk.gb) }

  /// The limits the saved settings set.
  static var saved: Limits { RecordingSettings.load().limits }

  static func minutes(_ seconds: Double) -> String {
    seconds < 90 ? String(format: "%.0f s", seconds) : String(format: "%.0f min", seconds / 60)
  }
}

/// The first reason to stop wins: Ctrl-C, `rolling stop`, `--for`, or a
/// limit the watchdog hit.
final class StopSignal: @unchecked Sendable {
  private let lock = NSLock()
  private var reason: String?
  private var continuation: CheckedContinuation<String, Never>?

  func fire(_ why: String) {
    lock.lock()
    guard reason == nil else {
      lock.unlock()
      return
    }
    reason = why
    let waiting = continuation
    continuation = nil
    lock.unlock()
    waiting?.resume(returning: why)
  }

  func wait() async -> String {
    await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in
      lock.lock()
      if let reason {
        lock.unlock()
        c.resume(returning: reason)
        return
      }
      continuation = c
      lock.unlock()
    }
  }
}

/// What a recording in progress keeps beside its master (`recording.json`),
/// with its input written out every second to `input.jsonl`, so a recording
/// cut off by a crash, a kill or a power cut can be put back together.
/// Both go when the recording finishes and writes `session.json`.
struct Pending: Codable {
  var pid: Int32
  /// Host-clock seconds of the master's first frame.
  var start: Double
  var startedAt: Date
  var app: String
  var title: String
  var width: Double
  var height: Double
  var scale: Double
  var fps: Int
  var alpha: Bool
  var limits: Limits
  var render: RenderOptions?
  var titleBar: Double?
  /// See `Session.buttons`.
  var buttons: Bool? = nil

  static let file = "recording.json"
  static let journal = "input.jsonl"

  static func load(_ dir: URL) -> Pending? {
    guard let data = try? Data(contentsOf: dir.appendingPathComponent(file)) else { return nil }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try? decoder.decode(Pending.self, from: data)
  }

  func save(_ dir: URL) throws {
    try prettyJSON(self).write(to: dir.appendingPathComponent(Self.file), options: .atomic)
  }

  /// Whether the process that wrote this is still running.
  var alive: Bool { isRolling(pid) }
}

/// Whether `pid` is a running Rolling process. A process id is used again
/// after a restart, so the one a stale file names may now be anything else.
func isRolling(_ pid: pid_t) -> Bool {
  guard pid > 0, kill(pid, 0) == 0 || errno == EPERM else { return false }
  var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
  guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
  let path = String(cString: buffer)
  return (path as NSString).lastPathComponent == (CommandLine.arguments[0] as NSString).lastPathComponent
    || (path as NSString).lastPathComponent == "rolling"
}

/// One second of input in `input.jsonl`. Cursor samples are `[t, x, y]`.
struct JournalLine: Codable {
  var cursor: [[Double]]
  var events: [Event]
}

enum Recovery {
  /// Recordings in `folder` whose recorder stopped without finishing them.
  static func interrupted(in folder: URL) -> [URL] {
    let dirs = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    return dirs.map(\.standardizedFileURL).filter { dir in
      !Library.isRecording(dir) && Pending.load(dir).map { !$0.alive } == true
        && FileManager.default.fileExists(atPath: dir.appendingPathComponent("master.mov").path)
    }
  }

  /// Rebuilds `session.json` from what an interrupted recording left: the
  /// master up to its last fragment, and the input written out each second.
  /// Nothing it reads is changed or deleted until the session is saved.
  @discardableResult
  static func recover(_ dir: URL) async throws -> Session {
    guard let pending = Pending.load(dir) else {
      if Library.isRecording(dir) { throw RollingError("\(dir.lastPathComponent) wasn't cut off; there's nothing to recover") }
      throw RollingError("\(dir.path) has no \(Pending.file) to recover from")
    }
    guard !pending.alive else { throw RollingError("\(dir.lastPathComponent) is still recording; `rolling stop` it instead") }
    let master = dir.appendingPathComponent("master.mov")
    let asset = AVURLAsset(url: master)
    let duration = (try? await asset.load(.duration).seconds) ?? 0
    guard duration.isFinite, duration > 0.1 else {
      throw RollingError("\(dir.lastPathComponent)'s master has nothing readable in it; it was cut off before its first fragment")
    }
    let log = Log()
    if let text = try? String(contentsOf: dir.appendingPathComponent(Pending.journal), encoding: .utf8) {
      for line in text.split(separator: "\n") {
        // A line cut off mid-write is skipped; the rest still count.
        guard let entry = try? JSONDecoder().decode(JournalLine.self, from: Data(line.utf8)) else { continue }
        for c in entry.cursor where c.count == 3 { log.cursor(at: c[0], CGPoint(x: c[1], y: c[2])) }
        for e in entry.events { log.add(e) }
      }
    }
    if let marks = try? String(contentsOf: dir.appendingPathComponent("marks.jsonl"), encoding: .utf8) {
      for line in marks.split(separator: "\n") {
        if let mark = try? JSONDecoder().decode(Event.self, from: Data(line.utf8)) { log.add(mark) }
      }
    }
    let (cursor, events) = log.relative(to: pending.start, duration: duration)
    var session = Session(
      app: pending.app, title: pending.title, width: pending.width, height: pending.height, scale: pending.scale,
      fps: pending.fps, duration: duration, alpha: pending.alpha, titleBar: pending.titleBar, cursor: cursor, events: events,
      render: pending.render)
    session.audible = Sound.audible(in: master)
    session.buttons = pending.buttons
    try session.save(dir)
    try? FileManager.default.removeItem(at: dir.appendingPathComponent(Pending.file))
    try? FileManager.default.removeItem(at: dir.appendingPathComponent(Pending.journal))
    return session
  }

  /// Recovers every interrupted recording in `folder`, saying what it did.
  static func recoverAll(in folder: URL) async {
    for dir in interrupted(in: folder) {
      do {
        let session = try await recover(dir)
        tell("rolling: recovered \(dir.lastPathComponent), cut off after \(String(format: "%.0f", session.duration)) s\n")
      } catch {
        tell("rolling: can't recover \(dir.lastPathComponent): \(error)\n")
      }
    }
  }
}
