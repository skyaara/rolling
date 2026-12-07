import CoreGraphics
import CoreMedia
import Foundation

/// Seconds on the host clock, the clock ScreenCaptureKit stamps frames with,
/// so input logged here lines up with the video to the frame.
func hostNow() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

func pause(_ seconds: Double) {
  if seconds > 0 { Thread.sleep(forTimeInterval: seconds) }
}

/// Says `text` on stderr, where warnings and progress go, so stdout stays
/// what was asked for.
func tell(_ text: String) { FileHandle.standardError.write(Data(text.utf8)) }

/// JSON as Rolling writes it everywhere: indented, keys in order, dates as
/// ISO 8601.
func prettyJSON<T: Encodable>(_ value: T) throws -> Data {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
  encoder.dateEncodingStrategy = .iso8601
  return try encoder.encode(value)
}

/// Prints what `--json` asked for.
func printJSON(_ object: Any) throws {
  print(String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self))
}

extension URL {
  /// A path as someone types it: `~` is their home folder.
  init(tilde path: String) { self.init(fileURLWithPath: (path as NSString).expandingTildeInPath) }
}

/// Everything a render needs besides the master video: what was recorded,
/// where the cursor was, and what happened when. Times are seconds from the
/// master's first frame; positions are window points from its top-left.
struct Session: Codable {
  var version = 1
  var video = "master.mov"
  var app: String
  var title: String
  var width: Double
  var height: Double
  /// Master pixels per window point.
  var scale: Double
  var fps: Int
  var duration: Double
  /// Whether the master carries the window's own transparent corners.
  var alpha: Bool
  /// The window's title bar, in points from its top; 0 when it had none
  /// showing (full screen). Missing in older recordings.
  var titleBar: Double?
  /// false when the window had no buttons for macOS to put its sharing pill
  /// over (a borderless panel): renders cover nothing. Missing in older
  /// recordings and for several apps.
  var buttons: Bool?
  var cursor: [CursorSample]
  /// More cursors, from steps run `together`: each its own path, shown only
  /// while it has samples (gaps of more than a moment hide it). The first
  /// together track uses `cursor`.
  var cursors: [[CursorSample]]?
  var events: [Event]
  var render: RenderOptions?
  /// Where each app's window was, when several were recorded together.
  var windows: [SessionWindow]?
  /// When the app's sound was heard, as `[start, end]` in seconds, for a
  /// recording made with `--sound`: idle cuts keep these.
  var audible: [[Double]]?

  /// The master pixels a render shows: all of it, less the title bar when
  /// `options` leave it out and its height is known.
  func shown(_ options: RenderOptions) -> CGSize {
    let bar = options.titleBar == false ? titleBar ?? 0 : 0
    return CGSize(width: width * scale, height: (height - bar) * scale)
  }

  static func load(_ dir: URL) throws -> Session {
    let data = try Data(contentsOf: dir.appendingPathComponent("session.json"))
    return try JSONDecoder().decode(Session.self, from: data)
  }

  func save(_ dir: URL) throws {
    try prettyJSON(self).write(to: dir.appendingPathComponent("session.json"))
  }
}

/// One app's window in a recording of several, in master points from its
/// top-left, where it was when recording started.
struct SessionWindow: Codable {
  var app: String
  var title: String
  var x: Double
  var y: Double
  var width: Double
  var height: Double
  /// Where it went when it moved or changed size while recording:
  /// `[t, x, y, width, height]`, seconds and master points.
  var moves: [[Double]]?

  /// Its frame at master time `t`, in master points from the top-left.
  func frame(at t: Double) -> CGRect {
    var f = [x, y, width, height]
    for m in moves ?? [] where m.count == 5 {
      if m[0] > t { break }
      f = Array(m[1...])
    }
    return CGRect(x: f[0], y: f[1], width: f[2], height: f[3])
  }
}

struct CursorSample: Codable {
  var t: Double
  var x: Double
  var y: Double
}

struct Event: Codable {
  enum Kind: String, Codable { case click, rightClick, key, type, scroll, zoom, marker, say }
  var t: Double
  var kind: Kind
  var x: Double? = nil
  var y: Double? = nil
  var text: String? = nil
  var scale: Double? = nil
  var duration: Double? = nil
  var follow: Bool? = nil
  /// A zoom that follows whatever is under `x`, `y` at its start as it
  /// moves, found in the video frame by frame.
  var track: Bool? = nil
  /// About the size of what a tracking zoom follows, in points (80).
  var box: Double? = nil
  /// How long a zoom's camera moves take, and their curve (`Curve`); the
  /// render's settings when unset.
  var time: Double? = nil
  var curve: String? = nil
  /// Narration (`say`): its audio, a file in the recording folder, which
  /// lasts `duration`; the voice; and when each word of `text` is said,
  /// in seconds from `t`.
  var clip: String? = nil
  var voice: String? = nil
  /// How fast it was said, 1 normal (unset: 1).
  var pace: Double? = nil
  /// Where a line that was moved later to fit was meant to start, so it
  /// goes back there when it fits again.
  var asked: Double? = nil
  var words: [Speech.Word]? = nil
  /// Where this line's caption sits (`CaptionPlace`), over the render's
  /// own place for captions.
  var caption: String? = nil
}

/// Input and cursor positions as they happen, stamped on the host clock.
/// What's new since the last `drain` can be written out as it goes, so a
/// recording that is cut off can be pieced back together.
final class Log: @unchecked Sendable {
  private let lock = NSLock()
  private var cursor: [CursorSample] = []
  /// The extra cursors of steps run together, by track (1 and up).
  private var extras: [Int: [CursorSample]] = [:]
  /// Set while steps run together: the cursor is then where the first
  /// track's is, not where the real mouse is (it jumps between them).
  private var drawn = false
  private var events: [Event] = []
  private var drainedCursor = 0
  private var drainedEvents = 0
  private var activity = hostNow()

  /// When the cursor last moved or input last happened, on the host clock.
  var lastActivity: Double {
    return lock.withLock { activity }
  }

  func cursor(at t: Double, _ p: CGPoint) {
    lock.lock()
    if let last = cursor.last, abs(last.x - p.x) > 0.5 || abs(last.y - p.y) > 0.5 { activity = t }
    cursor.append(CursorSample(t: t, x: p.x, y: p.y))
    lock.unlock()
  }

  /// Where the real mouse is, unless the cursor is being drawn for steps
  /// run together.
  func sampled(at t: Double, _ p: CGPoint) {
    let skip = lock.withLock { drawn }
    if !skip { cursor(at: t, p) }
  }

  /// Whether the cursor is drawn by steps run together rather than sampled.
  func drawCursor(_ on: Bool) {
    lock.withLock { drawn = on }
  }

  /// Where extra cursor `track` (1 and up) is.
  func extra(_ track: Int, at t: Double, _ p: CGPoint) {
    lock.lock()
    extras[track, default: []].append(CursorSample(t: t, x: p.x, y: p.y))
    activity = t
    lock.unlock()
  }

  /// The extra cursors, in order, timed from `start`.
  func extraCursors(from start: Double) -> [[CursorSample]] {
    return lock.withLock { extras.keys.sorted().map { k in extras[k]!.map { CursorSample(t: max(0, $0.t - start), x: $0.x, y: $0.y) } } }
  }

  func add(_ event: Event) {
    lock.lock()
    events.append(event)
    activity = max(activity, event.t)
    lock.unlock()
  }

  /// Samples and events added since the last call.
  func drain() -> ([CursorSample], [Event]) {
    lock.lock()
    defer { lock.unlock() }
    let c = Array(cursor[drainedCursor...])
    let e = Array(events[drainedEvents...])
    drainedCursor = cursor.count
    drainedEvents = events.count
    return (c, e)
  }

  /// The log with times made relative to `start` and kept within the video.
  func relative(to start: Double, duration: Double) -> ([CursorSample], [Event]) {
    lock.lock()
    defer { lock.unlock() }
    let samples = cursor.compactMap { s -> CursorSample? in
      let t = s.t - start
      return t >= -0.1 && t <= duration + 0.1 ? CursorSample(t: max(0, t), x: s.x, y: s.y) : nil
    }
    let kept = events.compactMap { e -> Event? in
      var e = e
      e.t -= start
      // Narration keeps its own time, even begun just before the first
      // frame: moving it would put its words out of step with the video.
      if e.kind == .say {
        guard e.t + (e.duration ?? 0) > 0, e.t <= duration + 0.1 else { return nil }
        return e
      }
      guard e.t >= -0.5 && e.t <= duration + 0.1 else { return nil }
      e.t = max(0, e.t)
      return e
    }.sorted { $0.t < $1.t }
    return (samples, kept)
  }
}

/// Where the recorded window is now, in global points (top-left origin).
final class WindowTracker: @unchecked Sendable {
  let id: CGWindowID
  private let lock = NSLock()
  private var current: CGRect

  init(id: CGWindowID, frame: CGRect) {
    self.id = id
    current = frame
  }

  var frame: CGRect {
    return lock.withLock { current }
  }

  func refresh() {
    guard let r = Self.bounds(id) else { return }
    lock.withLock { current = r }
  }

  /// The window server's description of the window, on screen or not.
  /// (Listing with `.optionIncludingWindow` leaves out a window that is off
  /// screen: minimized, on another Space, or hidden by its app.)
  static func info(_ id: CGWindowID) -> [String: Any]? {
    // The window server wants the ids themselves as the array's values.
    var value = UnsafeRawPointer(bitPattern: UInt(id))
    guard let ids = CFArrayCreate(nil, &value, 1, nil) else { return nil }
    return (CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]])?.first
  }

  static func bounds(_ id: CGWindowID) -> CGRect? {
    guard
      let info = info(id),
      let dict = info[kCGWindowBounds as String] as? NSDictionary,
      let rect = CGRect(dictionaryRepresentation: dict as CFDictionary)
    else { return nil }
    return rect
  }

  enum State { case open, hidden, missing }

  /// Whether the window is open, closed but kept by its app (off screen and
  /// fully transparent, as AppKit leaves a window it closes and holds on
  /// to), or gone from the window list. A minimized window, or one on
  /// another Space, is off screen but opaque, so it counts as open.
  static func state(_ id: CGWindowID) -> State {
    guard let info = info(id) else { return .missing }
    let onScreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
    let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1
    return !onScreen && alpha == 0 ? .hidden : .open
  }

  func local(_ global: CGPoint) -> CGPoint {
    let f = frame
    return CGPoint(x: global.x - f.minX, y: global.y - f.minY)
  }

  func global(_ local: CGPoint) -> CGPoint {
    let f = frame
    return CGPoint(x: local.x + f.minX, y: local.y + f.minY)
  }
}

/// A small seeded generator, so a script moves the same way every run.
struct Rng {
  private var state: UInt64
  init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
  mutating func next() -> Double {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(state >> 11) / Double(UInt64(1) << 53)
  }
}

struct RollingError: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}
