import Foundation

/// Where Rolling keeps its saved defaults, presets and the running
/// recording's note: `~/.rolling`, or `$ROLLING_HOME` when set (for tests,
/// or an agent keeping its own looks apart).
let rollingHome: URL = {
  if let custom = ProcessInfo.processInfo.environment["ROLLING_HOME"], !custom.isEmpty {
    return URL(fileURLWithPath: custom)
  }
  return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".rolling")
}()

/// Named looks: render options saved under a name, for a person in the
/// studio or an agent on the command line to pick for a recording, a script
/// or an export.
///
/// Each saved preset is one file, `~/.rolling/presets/<name>.json`, holding
/// the render options it sets (the same keys as a script's `render`), so an
/// agent can also write one by hand. A few are built in; a saved preset with
/// a built-in's name replaces it, and deleting that file brings it back.
///
/// Where a preset sits: just under the layer that names it. The layers are
/// the command line, then a recording's or script's own options, then the
/// saved defaults; the first to name a preset brings it in under itself. So
/// `--preset launch` takes over a recording's own look, and a recording that
/// names a preset keeps only its own changes over it: editing the preset
/// later changes every recording that uses it.
enum Presets {
  static let dir = rollingHome.appendingPathComponent("presets")

  struct Entry {
    let name: String
    let options: RenderOptions
    /// Comes with Rolling (and isn't overridden by a saved one).
    let builtIn: Bool
  }

  static let builtIns: [(String, RenderOptions)] = [
    ("studio", RenderOptions(background: "dark", padding: 0.075, shadow: true, shadowOpacity: 0.62)),
    ("launch", RenderOptions(background: "sunset", padding: 0.09, radius: 14, autoZoom: true, zoomScale: 1.8)),
    ("minimal", RenderOptions(background: "light", padding: 0.06, shadowOpacity: 0.35)),
    ("square", RenderOptions(aspect: "1:1", background: "ink", padding: 0.06)),
    ("vertical", RenderOptions(aspect: "9:16", background: "midnight", padding: 0.05, autoZoom: true)),
    ("raw", RenderOptions(background: "none", cursor: true)),
  ]

  /// Lowercase letters, digits and dashes, so a name works unquoted on the
  /// command line and as a file name.
  static func slug(_ name: String) -> String {
    let lowered = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    var out = ""
    for c in lowered {
      if c.isLetter || c.isNumber {
        out.append(c)
      } else if !out.isEmpty, out.last != "-" {
        out.append("-")
      }
    }
    while out.hasSuffix("-") { out.removeLast() }
    return out
  }

  static func url(_ name: String) -> URL { dir.appendingPathComponent("\(slug(name)).json") }

  /// Every preset, built-ins first in their order, then saved ones by name.
  static func all() -> [Entry] {
    let fm = FileManager.default
    let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    var saved: [String: RenderOptions] = [:]
    for file in files where file.pathExtension == "json" {
      if let options = read(file) { saved[file.deletingPathExtension().lastPathComponent] = options }
    }
    var entries = builtIns.map { name, options in
      Entry(name: name, options: saved[name] ?? options, builtIn: saved[name] == nil)
    }
    let builtInNames = Set(builtIns.map(\.0))
    entries += saved.keys.filter { !builtInNames.contains($0) }.sorted().map { Entry(name: $0, options: saved[$0]!, builtIn: false) }
    return entries
  }

  static func load(_ name: String) -> RenderOptions? {
    let key = slug(name)
    if let saved = read(url(key)) { return saved }
    return builtIns.first { $0.0 == key }?.1
  }

  static func exists(_ name: String) -> Bool { load(name) != nil }

  /// Saves `options` as preset `name`, replacing what was there. Returns
  /// the name it was saved under.
  @discardableResult
  static func save(_ name: String, _ options: RenderOptions) throws -> String {
    let key = slug(name)
    guard !key.isEmpty else { throw RollingError("a preset needs a name made of letters or digits") }
    var options = options
    // A preset is a look, not one render's file or another preset.
    options.output = nil
    options.preset = nil
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(options).write(to: url(key), options: .atomic)
    return key
  }

  /// Deletes a saved preset. A built-in's saved replacement goes, and the
  /// built-in comes back; a built-in itself can't be deleted.
  static func delete(_ name: String) throws {
    let key = slug(name)
    let file = url(key)
    guard FileManager.default.fileExists(atPath: file.path) else {
      throw RollingError(builtIns.contains { $0.0 == key } ? "\(key) is built in and can't be deleted" : "no saved preset named \(key)")
    }
    try FileManager.default.removeItem(at: file)
  }

  private static func read(_ url: URL) -> RenderOptions? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(RenderOptions.self, from: data)
  }
}

extension RenderOptions {
  /// `layers` from the top down (the command line's, a recording's or
  /// script's, the saved defaults), each filling what those above leave
  /// unset, with the first preset any of them names right under that layer.
  /// The result keeps the preset's name.
  static func layered(_ layers: [RenderOptions?]) -> RenderOptions {
    var r = RenderOptions()
    var name: String?
    for layer in layers.compactMap({ $0 }) {
      r = r.over(layer)
      if name == nil, let p = layer.preset {
        name = Presets.slug(p)
        r = r.over(Presets.load(p))
      }
    }
    r.preset = name
    return r
  }

  /// These options less every value `base` already has: what a recording
  /// that names a preset needs to keep of its own.
  func changes(from base: RenderOptions) -> RenderOptions {
    keeping(against: base) { key, value, theirs in
      guard let other = theirs[key] else { return true }
      return !(value as AnyObject).isEqual(other)
    }
  }

  /// These options less every one `other` sets at all.
  func dropping(_ other: RenderOptions) -> RenderOptions {
    keeping(against: other) { key, _, theirs in theirs[key] == nil }
  }

  private func keeping(against base: RenderOptions, _ keep: (String, Any, [String: Any]) -> Bool) -> RenderOptions {
    let encoder = JSONEncoder()
    guard let mine = try? JSONSerialization.jsonObject(with: encoder.encode(self)) as? [String: Any],
      let theirs = try? JSONSerialization.jsonObject(with: encoder.encode(base)) as? [String: Any]
    else { return self }
    let kept = mine.filter { keep($0.key, $0.value, theirs) }
    guard let data = try? JSONSerialization.data(withJSONObject: kept),
      let options = try? JSONDecoder().decode(RenderOptions.self, from: data)
    else { return self }
    return options
  }
}
