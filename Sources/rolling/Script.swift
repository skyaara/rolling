import Foundation

/// A demo as an agent writes it: which window, then what to do in it.
struct Script: Codable {
  var app: String
  /// Part of the window's title, when the app has several.
  var window: String?
  /// Window size in points, `[width, height]`; it is centred on its screen.
  var size: [Double]?
  /// Window origin in points, `[x, y]` from the top-left of the main display.
  var position: [Double]?
  var fps: Int?
  /// `hevc` (default) or `prores`.
  var codec: String?
  /// `window` (default) or `app`, which also shows menus and popovers.
  var capture: String?
  /// Seconds recorded before the first step and after the last.
  var preroll: Double?
  var postroll: Double?
  /// Seeds the mouse paths and typing rhythm, so a script records the same way twice.
  var seed: UInt64?
  /// Above 1 moves and types faster.
  var speed: Double?
  var render: RenderOptions?
  /// The narration voice for `say` steps that don't name one (af_heart).
  var voice: String?
  /// Seconds after a narration line before the next step or line (0.35).
  var narrationTail: Double?
  var steps: [Step]

  static func load(_ url: URL) throws -> Script {
    do {
      return try JSONDecoder().decode(Script.self, from: Data(contentsOf: url))
    } catch let error as DecodingError {
      throw RollingError("\(url.lastPathComponent): \(describe(error))")
    }
  }

  private static func describe(_ error: DecodingError) -> String {
    func path(_ c: [CodingKey]) -> String {
      c.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
    }
    switch error {
    case .keyNotFound(let key, let ctx): return "missing \(path(ctx.codingPath + [key]))"
    case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx), .dataCorrupted(let ctx):
      return "\(path(ctx.codingPath)): \(ctx.debugDescription)"
    @unknown default: return "\(error)"
    }
  }
}

/// One thing to do. Exactly one of its actions is set.
struct Step: Codable {
  /// Waits this many seconds.
  var pause: Double?
  var move: Target?
  var click: Target?
  var doubleClick: Target?
  var rightClick: Target?
  /// Types this text; `\n` presses Return.
  var type: String?
  /// Characters a second for `type`; 14 by default.
  var cps: Double?
  /// Presses a chord, like `cmd+k` or `return`.
  var key: String?
  var scroll: Scroll?
  var drag: Drag?
  var zoom: Zoom?
  /// Ends a zoom that has no duration.
  var zoomOut: Bool?
  /// Waits until this element appears.
  var wait: Target?
  /// Seconds `wait` gives up after; 10 by default.
  var timeout: Double?
  /// Puts a named mark in the session, for chapters.
  var marker: String?
  /// Narrates this text, with captions in the render. The next step waits
  /// until it has been said, unless `overlap` is true.
  var say: String?
  /// The narration voice (`rolling voice list`).
  var voice: String?
  /// How fast it speaks: 1 is normal, 0.5 to 2.
  var pace: Double?
  /// Lets the next steps run while it speaks.
  var overlap: Bool?
  /// How long a move, drag or scroll takes, in seconds.
  var duration: Double?
}

/// A point in the window: an element found by its label, role or
/// identifier, or `x`/`y` in window points from its top-left. `"cursor"`
/// is wherever the mouse is. A bare string is a label.
struct Target: Codable {
  var text: String?
  var role: String?
  var id: String?
  /// Which match, when several elements fit; 0 is the first.
  var index: Int?
  var x: Double?
  var y: Double?
  /// Offset from the element's centre, in points.
  var dx: Double?
  var dy: Double?
  var cursor: Bool?

  enum CodingKeys: String, CodingKey { case text, role, id, index, x, y, dx, dy, cursor }

  init(from decoder: Decoder) throws {
    if let s = try? decoder.singleValueContainer().decode(String.self) {
      if s == "cursor" { cursor = true } else { text = s }
      return
    }
    let c = try decoder.container(keyedBy: CodingKeys.self)
    text = try c.decodeIfPresent(String.self, forKey: .text)
    role = try c.decodeIfPresent(String.self, forKey: .role)
    id = try c.decodeIfPresent(String.self, forKey: .id)
    index = try c.decodeIfPresent(Int.self, forKey: .index)
    x = try c.decodeIfPresent(Double.self, forKey: .x)
    y = try c.decodeIfPresent(Double.self, forKey: .y)
    dx = try c.decodeIfPresent(Double.self, forKey: .dx)
    dy = try c.decodeIfPresent(Double.self, forKey: .dy)
    cursor = try c.decodeIfPresent(Bool.self, forKey: .cursor)
  }
}

struct Scroll: Codable {
  /// Points; positive scrolls down.
  var dy: Double?
  /// Points; positive scrolls right.
  var dx: Double?
  /// Where to scroll; the cursor stays put when it's missing.
  var at: Target?
}

struct Drag: Codable {
  var from: Target
  var to: Target
}

/// Pushes the camera in. Later steps keep running while it holds.
struct Zoom: Codable {
  /// 2 shows half the width. 1.8 by default.
  var scale: Double?
  /// What to centre on; the cursor by default.
  var at: Target?
  /// Seconds to hold before easing back out; held until `zoomOut` when missing.
  var duration: Double?
  /// Keeps the cursor in view as it moves.
  var follow: Bool?
  /// Follows what is under `at` as it moves, found in the video.
  var track: Bool?
  /// About the size of what `track` follows, in points (80).
  var box: Double?
}
