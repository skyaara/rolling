import Foundation

/// A demo as an agent writes it: which window, then what to do in it.
struct Script: Codable {
  /// The app recorded; or `apps`, for several at once.
  var app: String?
  /// Several apps recorded together, side by side in one shared region of
  /// the screen: names, or `{"app", "window", "size", "position", "name"}`.
  /// Steps say which one they act in with `in`.
  var apps: [AppSpec]?
  /// How `apps` are placed: `row` (the default for two or three), `column`,
  /// `grid` (the default for four or more), or `free` (where they are, or at
  /// each one's `position`).
  var layout: String?
  /// Points between windows placed in a row or column (32).
  var gap: Double?
  /// Part of the window's title, when the app has several.
  var window: String?
  /// Window size in points, `[width, height]`; it is centred on its screen.
  /// With `apps`, the size of the whole row or column, shared between them.
  var size: [Double]?
  /// Window origin in points, `[x, y]` from the top-left of the main display.
  var position: [Double]?
  var fps: Int?
  /// `hevc` (default) or `prores`.
  var codec: String?
  /// `window` (default), `app`, which also shows menus and popovers, or
  /// `display`: the whole screen the app is on.
  var capture: String?
  /// Which display `capture: display` records: `main`, its number in
  /// `rolling displays`, or part of its name. Unset: the one the app is on.
  var display: String?
  /// Records the window on a hidden 2x display (false): text and lines drawn
  /// at twice the pixels, though this Mac's screen is 1x.
  var hidpi: Bool?
  /// Records what the app plays (false): its sound goes in the video under
  /// any narration.
  var sound: Bool?
  /// Records what these apps play instead, names or bundle ids: music
  /// playing in one app under another app's window.
  var soundFrom: [String]?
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
  /// The line each step came from in a text script, for messages; nil for JSON.
  var lines: [Int]?

  enum CodingKeys: String, CodingKey {
    case app, apps, layout, gap, window, size, position, fps, codec, capture, display, hidpi, sound, soundFrom, preroll, postroll, seed, speed, render, voice, narrationTail, steps
  }

  /// Where step `i` is, for messages: its line in a text script, else its number.
  func place(_ i: Int) -> String { lines.flatMap { i < $0.count ? "line \($0[i])" : nil } ?? "step \(i + 1)" }

  static func load(_ url: URL) throws -> Script {
    try parse(try Data(contentsOf: url), name: url.lastPathComponent, json: url.pathExtension.lowercased() == "json" ? true : nil)
  }

  /// A script from JSON or from its plain-text form (`ScriptText`), checked
  /// before anything is recorded. `json` says which; nil looks: a script
  /// whose first line opens a JSON object is JSON.
  static func parse(_ data: Data, name: String, json: Bool? = nil) throws -> Script {
    var lines: [Int]?
    var body = data
    if !(json ?? looksLikeJSON(data)) {
      let parsed: ScriptText.Parsed
      do {
        parsed = try ScriptText.parse(String(decoding: data, as: UTF8.self))
      } catch {
        throw RollingError("\(name): \(error)")
      }
      body = try JSONSerialization.data(withJSONObject: parsed.json)
      lines = parsed.stepLines
    }
    /// Where a step is, for messages: its line in a text script.
    func step(_ i: Int) -> String { lines.flatMap { i < $0.count ? "line \($0[i])" : nil } ?? "step \(i + 1)" }
    var script: Script
    do {
      script = try JSONDecoder().decode(Script.self, from: body)
      script.lines = lines
    } catch let error as DecodingError {
      throw RollingError("\(name): \(describe(error, step: lines == nil ? nil : step))")
    }
    if script.app == nil, (script.apps ?? []).isEmpty { throw RollingError("\(name): needs an app, or apps") }
    if script.app != nil, script.apps != nil { throw RollingError("\(name): has both app and apps; list them all in apps") }
    if let layout = script.layout, Layout(rawValue: layout) == nil { throw RollingError("\(name): layout is row, column, grid or free, not \(layout)") }
    _ = try Curve.named(script.render?.zoomCurve)
    // Steps run together are checked now, before anything is recorded.
    for (i, s) in script.steps.enumerated() {
      do {
        try s.checkTogether()
        for s in [s] + (s.together ?? []).flatMap({ $0 }) {
          guard let place = s.caption else { continue }
          guard s.say != nil else { throw RollingError("caption goes on a say step: it places that line's caption") }
          _ = try CaptionPlace.parse(place)
        }
        for s in [s] + (s.together ?? []).flatMap({ $0 }) { try s.checkWait() }
        for s in [s] + (s.together ?? []).flatMap({ $0 }) {
          _ = try Curve.named(s.curve)
          _ = try Curve.named(s.zoom?.curve)
        }
      } catch {
        throw RollingError("\(name): \(step(i)): \(error)")
      }
    }
    return script
  }

  /// Whether the script starts with a JSON object that's the whole of it,
  /// rather than a text script whose first step is written in braces.
  private static func looksLikeJSON(_ data: Data) -> Bool {
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.hasPrefix("{") else { return false }
    if (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil { return true }
    // Broken JSON is JSON, so its error says so; a text script's first line
    // in braces is a whole object on its own.
    let first = text.prefix { $0 != "\n" }
    return (try? JSONSerialization.jsonObject(with: Data(first.utf8))) == nil
  }

  /// The apps recorded, one or several.
  var members: [AppSpec] {
    if let apps, !apps.isEmpty { return apps }
    return [AppSpec(app: app ?? "", window: window, size: size, position: position)]
  }

  private static func describe(_ error: DecodingError, step: ((Int) -> String)? = nil) -> String {
    func path(_ c: [CodingKey]) -> String {
      // In a text script, .steps[3].click is line 7: .click
      if let step, c.count >= 2, c[0].stringValue == "steps", let i = c[1].intValue {
        let rest = c.dropFirst(2).map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
        return step(i) + (rest.isEmpty ? "" : ": " + rest)
      }
      return c.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
    }
    switch error {
    case .keyNotFound(let key, let ctx): return "missing \(path(ctx.codingPath + [key]))"
    case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx), .dataCorrupted(let ctx):
      return "\(path(ctx.codingPath)): \(ctx.debugDescription)"
    @unknown default: return "\(error)"
    }
  }
}

/// One of several apps recorded together. A bare string is the app's name.
struct AppSpec: Codable {
  /// Name or bundle id.
  var app: String
  /// Part of the window's title, when the app has several.
  var window: String?
  /// Window size in points; else its share of the script's `size`.
  var size: [Double]?
  /// Window origin in points from the top-left of the main display; it then
  /// stays out of the layout.
  var position: [Double]?
  /// What steps call it in `in`, when the same app is listed twice; the
  /// app's name otherwise.
  var name: String?

  init(app: String, window: String? = nil, size: [Double]? = nil, position: [Double]? = nil, name: String? = nil) {
    self.app = app
    self.window = window
    self.size = size
    self.position = position
    self.name = name
  }

  enum CodingKeys: String, CodingKey { case app, window, size, position, name }

  init(from decoder: Decoder) throws {
    if let s = try? decoder.singleValueContainer().decode(String.self) {
      app = s
      return
    }
    let c = try decoder.container(keyedBy: CodingKeys.self)
    app = try c.decode(String.self, forKey: .app)
    window = try c.decodeIfPresent(String.self, forKey: .window)
    size = try c.decodeIfPresent([Double].self, forKey: .size)
    position = try c.decodeIfPresent([Double].self, forKey: .position)
    name = try c.decodeIfPresent(String.self, forKey: .name)
  }

  func encode(to encoder: Encoder) throws {
    if window == nil, size == nil, position == nil, name == nil {
      var c = encoder.singleValueContainer()
      try c.encode(app)
      return
    }
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(app, forKey: .app)
    try c.encodeIfPresent(window, forKey: .window)
    try c.encodeIfPresent(size, forKey: .size)
    try c.encodeIfPresent(position, forKey: .position)
    try c.encodeIfPresent(name, forKey: .name)
  }

  var cgSize: CGSize? { size.flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil } }
  var origin: CGPoint? { position.flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } }
}

/// How several apps' windows are placed for a recording.
enum Layout: String {
  /// Side by side, left to right, centred on the screen.
  case row
  /// One above the other, top to bottom.
  case column
  /// In rows and columns, as square as they go: 4 in two rows of two, 5 or
  /// 6 in two rows of three. Each gets a cell of `size` (or the screen).
  case grid
  /// Where they are, or at each one's `position`.
  case free

  /// `row` for two or three apps, `grid` for more.
  static func standard(for count: Int) -> Layout { count >= 4 ? .grid : .row }
}

extension Step {
  /// Whether `gone` and `value` go with a wait for an element.
  func checkWait() throws {
    guard gone != nil || value != nil else { return }
    guard let target = wait else { throw RollingError("gone and value go with wait: {\"wait\": \"Loading\", \"gone\": true}") }
    if gone == true, value != nil { throw RollingError("a wait is for gone or for a value, not both") }
    if target.text == nil, target.role == nil, target.id == nil {
      throw RollingError("a wait with gone or value needs an element, by label, role or id, not a point")
    }
  }

  /// Whether `together` holds what can run alongside other steps.
  func checkTogether() throws {
    guard let tracks = together else { return }
    guard tracks.count >= 2 else { throw RollingError("together needs two lists of steps or more, [[...], [...]]") }
    for (n, steps) in tracks.enumerated() {
      guard !steps.isEmpty else { throw RollingError("together list \(n + 1) is empty") }
      for (k, step) in steps.enumerated() {
        let unsupported: [(Bool, String)] = [
          (step.scroll != nil, "scroll"), (step.drag != nil, "drag"), (step.zoom != nil, "zoom"), (step.zoomOut != nil, "zoomOut"),
          (step.say != nil, "say"), (step.together != nil, "together"),
        ]
        if let bad = unsupported.first(where: { $0.0 }) {
          throw RollingError("together list \(n + 1) step \(k + 1): \(bad.1) can't run alongside other steps; inside together, steps can pause, move, click, type, press a key, wait or mark")
        }
      }
    }
  }
}

/// One thing to do. Exactly one of its actions is set.
struct Step: Codable {
  /// Which of the script's `apps` this step and the ones after it act in:
  /// its `name`, else its app's name. The first app until a step says.
  var `in`: String?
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
  /// With `wait`: waits until nothing matches instead, like a spinner or a
  /// "Loading" label going away.
  var gone: Bool?
  /// With `wait`: waits until that element's value (or title) contains this
  /// text, like a status field saying "Done".
  var value: String?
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
  /// Where this line's caption sits: below, above, bottom, top, or X,Y
  /// fractions of the frame (`CaptionPlace`).
  var caption: String?
  /// How long a move, drag or scroll takes, in seconds.
  var duration: Double?
  /// How the cursor eases on its way for a move, click or drag, or a scroll
  /// spreads out (`Curve`): `natural` for the cursor, `ease-out` for a
  /// scroll by default.
  var curve: String?
  /// Runs these lists of steps at the same time, each with a cursor of its
  /// own: one in Terminal typing while another clicks in Safari. Each list
  /// acts in the app its steps' `in` names (the current one until then).
  /// Steps inside can pause, move, click, type, press a key, wait or mark.
  var together: [[Step]]?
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

  /// A label alone, or the cursor, is written as a bare string.
  func encode(to encoder: Encoder) throws {
    let rest: [Any?] = [role, id, index, x, y, dx, dy]
    if rest.allSatisfy({ $0 == nil }) {
      if let text, cursor == nil { var c = encoder.singleValueContainer(); try c.encode(text); return }
      if text == nil, cursor == true { var c = encoder.singleValueContainer(); try c.encode("cursor"); return }
    }
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encodeIfPresent(text, forKey: .text)
    try c.encodeIfPresent(role, forKey: .role)
    try c.encodeIfPresent(id, forKey: .id)
    try c.encodeIfPresent(index, forKey: .index)
    try c.encodeIfPresent(x, forKey: .x)
    try c.encodeIfPresent(y, forKey: .y)
    try c.encodeIfPresent(dx, forKey: .dx)
    try c.encodeIfPresent(dy, forKey: .dy)
    try c.encodeIfPresent(cursor, forKey: .cursor)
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
  /// Seconds the camera takes to move in, between views and back out; the
  /// render's `zoomTime` (0.35) by default.
  var time: Double?
  /// How those moves ease (`Curve`); the render's `zoomCurve` (`snap`) by
  /// default.
  var curve: String?
}
