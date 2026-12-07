import Foundation

/// A script as plain text, one step a line: easy to write by hand, to print
/// from a shell loop or another program, and to pipe into `rolling run -`.
/// It becomes the same JSON a `.json` script holds, so both check and play
/// the same way.
///
///     app Calculator
///     size 460x820
///     render background=grape
///
///     click "All Clear"
///     click "1" role=button
///     zoom 1.7 duration=3
///     type "34"
///     key return
///     pause 1.5
enum ScriptText {
  struct Parsed {
    /// The script as JSON a `Script` decodes.
    var json: [String: Any]
    /// The line each top-level step came from, by step index.
    var stepLines: [Int]
  }

  static func parse(_ text: String) throws -> Parsed {
    var settings: [String: Any] = [:]
    var render: [String: Any] = [:]
    var apps: [(name: String, options: [String: Any], line: Int)] = []
    var appsLine: Int?
    // The steps being added to: the script's, then each open `together`.
    var top = Block()
    var open: [(line: Int, tracks: [Block])] = []

    func add(_ step: [String: Any], line: Int) {
      if open.isEmpty { top.add(step, line: line) } else { open[open.count - 1].tracks[open[open.count - 1].tracks.count - 1].add(step, line: line) }
    }
    func setIn(_ name: String, line: Int) {
      if open.isEmpty { top.pendingIn = (name, line) } else { open[open.count - 1].tracks[open[open.count - 1].tracks.count - 1].pendingIn = (name, line) }
    }

    for (n, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
      let number = n + 1
      let trimmed = raw.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("//") { continue }
      // A step written as JSON, for anything the short form doesn't say.
      if trimmed.hasPrefix("{") {
        guard let object = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [String: Any] else {
          throw RollingError("line \(number): a step in braces must be one JSON object on one line")
        }
        add(object, line: number)
        continue
      }
      var line = try Line(raw, number: number)
      let command = Self.squash(line.command)
      let inTogether = !open.isEmpty
      if settingNames[command] != nil || command == "app" || command == "apps" || command == "render", inTogether {
        throw line.fail("\(line.command) sets up the whole script; put it before together")
      }
      switch command {
      case "together":
        try line.finish()
        guard open.isEmpty else { throw line.fail("together can't hold another together") }
        open.append((number, [Block()]))
      case "and", "also":
        try line.finish()
        guard !open.isEmpty else { throw line.fail("\(line.command) goes between the lists of a together") }
        open[open.count - 1].tracks.append(Block())
      case "end":
        try line.finish()
        guard let group = open.popLast() else { throw line.fail("end closes a together, and none is open") }
        let tracks = group.tracks.map { $0.finished() }
        add(["together": tracks.map(\.steps)], line: group.line)
      case "in":
        guard let name = line.text() else { throw line.fail("in needs the app steps act in, like in Safari") }
        try line.finish()
        setIn(name, line: number)
      case "app":
        guard let name = line.text() else { throw line.fail("app needs a name or bundle id") }
        var options: [String: Any] = [:]
        if let t = line.take("window") { options["window"] = t.value }
        if let t = line.take("name") { options["name"] = t.value }
        if let t = line.take("size") { options["size"] = try line.pair(t, "size") }
        if let t = line.take("position") { options["position"] = try line.pair(t, "position") }
        try line.finish()
        apps.append((name, options, number))
      case "apps":
        let names = line.positional.flatMap { $0.quoted ? [$0.value] : $0.value.split(separator: ",").map(String.init) }
          .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        line.positional = []
        guard !names.isEmpty else { throw line.fail("apps needs the apps' names, like apps Terminal Safari") }
        try line.finish()
        appsLine = number
        apps += names.map { ($0, [:], number) }
      case "render":
        // render background=grape cutIdle=2.5 autoZoom
        for t in line.positional where !t.quoted { line.named[t.value.lowercased()] = Token(key: t.value, value: "true", quoted: false) }
        line.positional = line.positional.filter(\.quoted)
        if let stray = line.positional.first { throw line.fail("render takes name=value, like render background=grape, not \"\(stray.value)\"") }
        for (key, token) in line.named {
          guard let (name, kind) = renderNames[Self.squash(key)] else {
            throw line.fail("render has no option \(token.key ?? key) (rolling help render lists them)")
          }
          render[name] = try line.value(token, kind, name)
        }
        line.named = [:]
      case let name where settingNames[name] != nil:
        let (key, kind) = settingNames[name]!
        if kind == .bool, line.positional.isEmpty {
          settings[key] = true
        } else if kind == .pair {
          // size 460x820, size 460,820 or size 460 820
          guard !line.positional.isEmpty else { throw line.fail("\(line.command) needs two numbers, like 1280x800") }
          settings[key] = try line.pair(Token(key: nil, value: line.positional.map(\.value).joined(separator: ","), quoted: false), key)
          line.positional = []
        } else if kind == .list {
          // soundFrom Music Spotify, or "Music, Spotify"
          settings[key] = line.positional.flatMap { $0.value.split(separator: ",") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
          line.positional = []
        } else {
          guard line.positional.count == 1 else { throw line.fail("\(line.command) takes one value") }
          settings[key] = try line.value(line.positional.removeFirst(), kind, key)
        }
        try line.finish()
      default:
        add(try step(command, &line), line: number)
      }
    }
    if let group = open.last { throw RollingError("line \(group.line): together isn't closed; end it with end") }

    var json = settings
    if !render.isEmpty { json["render"] = render }
    if apps.count == 1, appsLine == nil {
      let only = apps[0]
      json["app"] = only.name
      for key in ["window", "position"] { if let v = only.options[key] { json[key] = v } }
      if let size = only.options["size"], json["size"] == nil { json["size"] = size }
      if only.options["name"] != nil { throw RollingError("line \(only.line): name tells several apps apart; with one app it isn't needed") }
    } else if !apps.isEmpty {
      json["apps"] = apps.map { $0.options.isEmpty ? $0.name as Any : $0.options.merging(["app": $0.name]) { a, _ in a } as Any }
    }
    let steps = top.finished()
    json["steps"] = steps.steps
    return Parsed(json: json, stepLines: steps.lines)
  }

  // MARK: Steps

  private static func step(_ command: String, _ line: inout Line) throws -> [String: Any] {
    var step: [String: Any] = [:]
    if let t = line.take("in") { step["in"] = t.value }
    switch command {
    case "pause", "sleep", "wait" where line.positional.count == 1 && Double(line.positional[0].value) != nil && !line.positional[0].quoted:
      guard line.positional.count == 1 else { throw line.fail("pause takes the seconds to wait, like pause 1.5") }
      step["pause"] = try line.value(line.positional.removeFirst(), .number, "pause")
    case "move", "click", "doubleclick", "rightclick", "wait":
      if command == "wait" {
        // wait gone "Loading", wait "Status" value=Done
        if let b = try line.flag("gone", bare: true) { step["gone"] = b }
        if let t = line.take("value") { step["value"] = t.value }
      }
      let key = ["move": "move", "click": "click", "doubleclick": "doubleClick", "rightclick": "rightClick", "wait": "wait"][command]!
      step[key] = try target(&line, required: true)
      if let t = line.take("duration") { step["duration"] = try line.value(t, .number, "duration") }
      if let t = line.take("curve") { step["curve"] = t.value }
      if command == "wait", let t = line.take("timeout") { step["timeout"] = try line.value(t, .number, "timeout") }
    case "type":
      guard let text = line.text() else { throw line.fail("type needs the text to type, like type \"hello\\n\"") }
      step["type"] = text
      if let t = line.take("cps") { step["cps"] = try line.value(t, .number, "cps") }
    case "key", "press":
      guard line.positional.count == 1 else { throw line.fail("key takes one chord, like key cmd+shift+k") }
      step["key"] = line.positional.removeFirst().value
    case "scroll":
      var scroll: [String: Any] = [:]
      if let t = line.positional.first, !t.quoted, Double(t.value) != nil { scroll["dy"] = try line.value(line.positional.removeFirst(), .number, "dy") }
      if let t = line.take("dy") { scroll["dy"] = try line.value(t, .number, "dy") }
      if let t = line.take("dx") { scroll["dx"] = try line.value(t, .number, "dx") }
      if let t = line.take("at") { scroll["at"] = targetValue(t) }
      guard scroll["dy"] != nil || scroll["dx"] != nil else { throw line.fail("scroll needs how far, like scroll 400 or scroll dx=200") }
      step["scroll"] = scroll
      if let t = line.take("duration") { step["duration"] = try line.value(t, .number, "duration") }
      if let t = line.take("curve") { step["curve"] = t.value }
    case "drag":
      var from = line.take("from").map(targetValue)
      var to = line.take("to").map(targetValue)
      if from == nil, !line.positional.isEmpty { from = targetValue(line.positional.removeFirst()) }
      if to == nil, !line.positional.isEmpty { to = targetValue(line.positional.removeFirst()) }
      guard let from, let to else { throw line.fail("drag needs where from and to, like drag \"File\" \"Trash\" or drag 40,60 300,60") }
      step["drag"] = ["from": from, "to": to]
      if let t = line.take("duration") { step["duration"] = try line.value(t, .number, "duration") }
      if let t = line.take("curve") { step["curve"] = t.value }
    case "zoom" where line.positional.first.map { !$0.quoted && $0.value.lowercased() == "out" } == true:
      line.positional.removeFirst()
      step["zoomOut"] = true
    case "zoomout", "unzoom":
      step["zoomOut"] = true
    case "zoom":
      var zoom: [String: Any] = [:]
      if let t = line.positional.first, !t.quoted, Double(t.value.replacingOccurrences(of: "x", with: "")) != nil {
        line.positional.removeFirst()
        zoom["scale"] = try line.value(Token(key: nil, value: t.value.replacingOccurrences(of: "x", with: ""), quoted: false), .number, "scale")
      }
      if let t = line.take("scale") { zoom["scale"] = try line.value(t, .number, "scale") }
      if let t = line.take("at") { zoom["at"] = targetValue(t) }
      for key in ["duration", "box", "time"] {
        if let t = line.take(key) { zoom[key] = try line.value(t, .number, key) }
      }
      if let t = line.take("curve") { zoom["curve"] = t.value }
      for key in ["follow", "track"] {
        if let b = try line.flag(key, bare: true) { zoom[key] = b }
      }
      step["zoom"] = zoom
    case "marker", "mark", "chapter":
      guard let text = line.text() else { throw line.fail("marker needs a name") }
      step["marker"] = text
    case "say":
      let bare = line.positional.contains(where: \.quoted)
      if let b = try line.flag("overlap", bare: bare) { step["overlap"] = b }
      guard let text = line.text() else { throw line.fail("say needs what to say, like say \"Watch this.\"") }
      step["say"] = text
      if let t = line.take("voice") { step["voice"] = t.value }
      if let t = line.take("pace") { step["pace"] = try line.value(t, .number, "pace") }
      if let t = line.take("caption") { step["caption"] = t.value }
    default:
      throw line.fail("no step called \(line.command); steps are pause, move, click, doubleclick, rightclick, type, key, scroll, drag, zoom, zoom out, wait, marker, say, in and together")
    }
    try line.finish()
    return step
  }

  /// The element or point a step acts on, from what's left on the line.
  private static func target(_ line: inout Line, required: Bool) throws -> Any {
    var target: [String: Any] = [:]
    let positional = line.positional
    line.positional = []
    if positional.count == 2, !positional[0].quoted, !positional[1].quoted, let x = Double(positional[0].value), let y = Double(positional[1].value) {
      target["x"] = x
      target["y"] = y
    } else if positional.count == 1 {
      switch targetValue(positional[0]) {
      case let s as String: if s == "cursor" { target["cursor"] = true } else { target["text"] = s }
      case let d as [String: Any]: target.merge(d) { a, _ in a }
      default: break
      }
    } else if positional.count > 1 {
      // A label of several words written without quotes.
      target["text"] = positional.map(\.value).joined(separator: " ")
    }
    for key in ["text", "role", "id"] { if let t = line.take(key) { target[key] = t.value } }
    if let t = line.take("index") { target["index"] = try line.value(t, .int, "index") }
    for key in ["x", "y", "dx", "dy"] { if let t = line.take(key) { target[key] = try line.value(t, .number, key) } }
    if let b = try line.flag("cursor", bare: false) { target["cursor"] = b }
    if target.isEmpty, required { throw line.fail("\(line.command) needs what to act on: a label like \"Save\", x y in window points, or cursor") }
    if target.count == 1, let text = target["text"] { return text }
    if target.count == 1, target["cursor"] as? Bool == true { return "cursor" }
    return target
  }

  /// A target written as one value: `"Save"` (a label), `120,48` (a point),
  /// or `cursor`.
  private static func targetValue(_ t: Token) -> Any {
    if !t.quoted {
      let parts = t.value.split(separator: ",")
      if parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) { return ["x": x, "y": y] }
    }
    return t.value
  }

  // MARK: Names

  enum Kind { case string, number, int, bool, pair, list }

  /// Settings for the whole script, by their squashed name.
  private static let settingNames: [String: (String, Kind)] = {
    let all: [(String, Kind)] = [
      ("window", .string), ("size", .pair), ("position", .pair), ("layout", .string), ("gap", .number), ("fps", .int),
      ("codec", .string), ("capture", .string), ("display", .string), ("hidpi", .bool), ("sound", .bool), ("soundFrom", .list), ("preroll", .number),
      ("postroll", .number), ("seed", .int), ("speed", .number), ("voice", .string), ("narrationTail", .number),
    ]
    return Dictionary(uniqueKeysWithValues: all.map { (squash($0.0), $0) })
  }()

  /// Render options (`RenderOptions`), by their squashed name.
  private static let renderNames: [String: (String, Kind)] = {
    let strings = ["aspect", "background", "zoomCurve", "captionFont", "captionWeight", "captionColor", "captionHighlight", "captionPlate", "captionPosition", "codec", "output", "preset"]
    let bools = ["shadow", "cursor", "clicks", "keys", "autoZoom", "smoothCursor", "hideIndicator", "titleBar", "captions", "narration", "sound"]
    let ints = ["width", "height", "fps"]
    let numbers = [
      "backgroundAngle", "backgroundBlur", "backgroundDim", "padding", "radius", "shadowOpacity", "shadowSize", "cursorScale", "zoomScale",
      "zoomTime", "zoomHold", "cutIdle", "captionSize", "captionUpcoming", "captionPlateOpacity", "quality",
    ]
    let all = strings.map { ($0, Kind.string) } + bools.map { ($0, Kind.bool) } + ints.map { ($0, Kind.int) } + numbers.map { ($0, Kind.number) }
    return Dictionary(uniqueKeysWithValues: all.map { (squash($0.0), $0) })
  }()

  /// A name with case, dashes and underscores taken out: `cut-idle`,
  /// `cutIdle` and `CUT_IDLE` are the same.
  static func squash(_ s: String) -> String {
    s.lowercased().filter { $0 != "-" && $0 != "_" }
  }

  // MARK: Lines

  /// A list of steps, and an `in` waiting for the next one.
  private struct Block {
    var steps: [[String: Any]] = []
    var lines: [Int] = []
    var pendingIn: (String, Int)?

    mutating func add(_ step: [String: Any], line: Int) {
      var step = step
      if let (name, _) = pendingIn, step["in"] == nil { step["in"] = name }
      pendingIn = nil
      steps.append(step)
      lines.append(line)
    }

    /// The steps, with a last `in` that no step followed kept as its own.
    func finished() -> (steps: [[String: Any]], lines: [Int]) {
      guard let (name, line) = pendingIn else { return (steps, lines) }
      return (steps + [["in": name]], lines + [line])
    }
  }

  struct Token {
    /// What's before `=`, as written.
    var key: String?
    var value: String
    /// Whether any of the value was in quotes, so is only ever text.
    var quoted: Bool
  }

  /// One line, split into its command, its values and its `name=value`s.
  private struct Line {
    let number: Int
    let command: String
    var positional: [Token]
    /// By squashed name.
    var named: [String: Token]

    init(_ raw: Substring, number: Int) throws {
      self.number = number
      var tokens = try Self.tokenize(raw, number: number)
      guard !tokens.isEmpty else { throw RollingError("line \(number): nothing to do") }
      let first = tokens.removeFirst()
      command = first.value
      positional = []
      named = [:]
      for t in tokens {
        if let key = t.key {
          let name = ScriptText.squash(key)
          if named[name] != nil { throw RollingError("line \(number): \(key) is given twice") }
          named[name] = t
        } else {
          positional.append(t)
        }
      }
    }

    func fail(_ message: String) -> RollingError { RollingError("line \(number): \(message)") }

    mutating func take(_ key: String) -> Token? { named.removeValue(forKey: ScriptText.squash(key)) }

    /// `name=true`, or a bare `name` when `bare` allows it.
    mutating func flag(_ key: String, bare: Bool) throws -> Bool? {
      if let t = take(key) { return try value(t, .bool, key) as? Bool }
      if bare, let i = positional.firstIndex(where: { !$0.quoted && $0.value.lowercased() == key.lowercased() }) {
        positional.remove(at: i)
        return true
      }
      return nil
    }

    /// The rest of the line's values as one text: `type "hi"`, or
    /// `say Hello there` without quotes.
    mutating func text() -> String? {
      guard !positional.isEmpty else { return nil }
      defer { positional = [] }
      return positional.map(\.value).joined(separator: " ")
    }

    func finish() throws {
      if let t = positional.first { throw fail("\(command) doesn't know what \"\(t.value)\" is for") }
      if let (_, t) = named.sorted(by: { $0.key < $1.key }).first { throw fail("\(command) doesn't take \(t.key ?? "")=") }
    }

    func value(_ t: Token, _ kind: Kind, _ name: String) throws -> Any {
      switch kind {
      case .string: return t.value
      case .number:
        guard !t.quoted, let d = Double(t.value) else { throw fail("\(name) needs a number, not \(t.value)") }
        return d
      case .int:
        guard !t.quoted, let i = Int64(t.value) else { throw fail("\(name) needs a whole number, not \(t.value)") }
        return i
      case .bool:
        switch t.value.lowercased() {
        case "true", "yes", "on", "1": return true
        case "false", "no", "off", "0": return false
        default: throw fail("\(name) is true or false, not \(t.value)")
        }
      case .pair: return try pair(t, name)
      case .list: return t.value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
      }
    }

    /// `460x820`, `460,820`: two numbers.
    func pair(_ t: Token, _ name: String) throws -> [Double] {
      let parts = t.value.split(whereSeparator: { $0 == "x" || $0 == "," || $0 == " " }).compactMap { Double($0) }
      guard parts.count == 2 else { throw fail("\(name) needs two numbers, like 1280x800, not \(t.value)") }
      return parts
    }

    /// Words split at spaces; `"..."` holds spaces and `\n`-style escapes,
    /// `'...'` holds anything as written; ` # ` starts a comment.
    static func tokenize(_ line: Substring, number: Int) throws -> [Token] {
      var tokens: [Token] = []
      let chars = Array(line)
      var i = 0
      while i < chars.count {
        if chars[i].isWhitespace { i += 1; continue }
        if chars[i] == "#", i + 1 == chars.count || chars[i + 1].isWhitespace { break }
        var key: String?
        var value = ""
        var quoted = false
        while i < chars.count, !chars[i].isWhitespace {
          let c = chars[i]
          if c == "\"" || c == "'" {
            quoted = true
            i += 1
            var closed = false
            while i < chars.count {
              let d = chars[i]
              if d == c { closed = true; i += 1; break }
              if d == "\\", c == "\"", i + 1 < chars.count {
                value.append(escape(chars[i + 1]))
                i += 2
                continue
              }
              value.append(d)
              i += 1
            }
            if !closed { throw RollingError("line \(number): a \(c) that isn't closed") }
            continue
          }
          if c == "=", key == nil, !quoted, !value.isEmpty, value.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }), !tokens.isEmpty {
            key = value
            value = ""
            i += 1
            continue
          }
          if c == "\\", i + 1 < chars.count {
            value.append(escape(chars[i + 1]))
            i += 2
            continue
          }
          value.append(c)
          i += 1
        }
        tokens.append(Token(key: key, value: value, quoted: quoted))
      }
      return tokens
    }

    static func escape(_ c: Character) -> String {
      switch c {
      case "n": return "\n"
      case "t": return "\t"
      case "r": return "\r"
      default: return String(c)
      }
    }
  }
}
