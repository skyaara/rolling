import AppKit

/// Where recordings are saved, and looking after them: listing, renaming and
/// deleting Rolling's own recordings and nothing else.
///
/// The save folder is `~/Documents/Rolling` until someone picks another, in
/// the studio or with `rolling folder set`; it lives in
/// `~/.rolling/config.json` so the app, the command line and agents agree.
/// A recording can also go anywhere with `--out PATH`.
enum Library {
  struct Config: Codable {
    /// The save folder; unset means `~/Documents/Rolling`.
    var folder: String?
    /// The first-run welcome has been through.
    var onboarded: Bool?
    /// When live recordings stop by themselves; unset is the defaults.
    var recording: RecordingSettings?
  }

  static let url = rollingHome.appendingPathComponent("config.json")

  static var defaultFolder: URL {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
    return documents.appendingPathComponent("Rolling")
  }

  static func config() -> Config {
    guard let data = try? Data(contentsOf: url), let config = try? JSONDecoder().decode(Config.self, from: data) else {
      return Config()
    }
    return config
  }

  static func save(_ config: Config) throws {
    try FileManager.default.createDirectory(at: rollingHome, withIntermediateDirectories: true)
    try prettyJSON(config).write(to: url, options: .atomic)
  }

  /// The save folder.
  static var folder: URL {
    config().folder.map { URL(tilde: $0) } ?? defaultFolder
  }

  /// Makes `dir` the save folder, creating it.
  static func setFolder(_ dir: URL) throws {
    let dir = dir.standardizedFileURL
    if isRecording(dir) { throw RollingError("\(dir.path) is a recording; the save folder holds recordings") }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var config = config()
    config.folder = dir.path
    try save(config)
  }

  static func markOnboarded() throws {
    var config = config()
    config.onboarded = true
    try save(config)
  }

  // MARK: Recordings

  struct Item: Codable {
    let name: String
    let path: String
    let app: String
    let title: String
    let duration: Double
    /// The rendered video, when there is one.
    let video: String?
    let created: Date
    let bytes: Int64
  }

  private struct Summary: Decodable {
    let app: String
    let title: String
    let duration: Double
  }

  /// A folder Rolling recorded: it holds a `session.json`.
  static func isRecording(_ dir: URL) -> Bool {
    FileManager.default.fileExists(atPath: dir.appendingPathComponent("session.json").path)
  }

  static func item(_ dir: URL) -> Item? {
    guard let data = try? Data(contentsOf: dir.appendingPathComponent("session.json")),
      let summary = try? JSONDecoder().decode(Summary.self, from: data)
    else { return nil }
    let fm = FileManager.default
    let video = dir.appendingPathComponent("demo.mp4")
    let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
    let bytes = files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    let created = (try? dir.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    return Item(
      name: dir.lastPathComponent, path: dir.path, app: summary.app, title: summary.title, duration: summary.duration,
      video: fm.fileExists(atPath: video.path) ? video.path : nil, created: created, bytes: bytes)
  }

  /// The recordings directly inside `folder`, newest first.
  static func list(_ folder: URL = folder) -> [Item] {
    let dirs = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
      .map(\.standardizedFileURL).filter(isRecording)
    // Each one's session.json is read whole (a long recording's is a
    // megabyte of cursor samples), so they're read side by side.
    var items = [Item?](repeating: nil, count: dirs.count)
    items.withUnsafeMutableBufferPointer { slots in
      DispatchQueue.concurrentPerform(iterations: dirs.count) { i in slots[i] = item(dirs[i]) }
    }
    return items.compactMap { $0 }.sorted { $0.created > $1.created }
  }

  /// A recording by its name in the save folder, or by its path.
  static func find(_ nameOrPath: String, in folder: URL = folder) throws -> URL {
    let byName = folder.appendingPathComponent(nameOrPath).standardizedFileURL
    if !nameOrPath.contains("/"), isRecording(byName) { return byName }
    let byPath = URL(tilde: nameOrPath).standardizedFileURL
    if isRecording(byPath) { return byPath }
    for candidate in [byName, byPath] where FileManager.default.fileExists(atPath: candidate.path) {
      throw RollingError("\(candidate.path) isn't a Rolling recording (it has no session.json), so Rolling leaves it alone")
    }
    throw RollingError("no recording named \(nameOrPath) in \(folder.path); `rolling list` shows them")
  }

  /// A name that works as a folder name: no slashes, no leading dot.
  static func cleanName(_ name: String) -> String {
    var s = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ":", with: "-")
    while s.hasPrefix(".") { s.removeFirst() }
    return s
  }

  /// Renames a recording's folder, in place.
  @discardableResult
  static func rename(_ dir: URL, to name: String) throws -> URL {
    guard isRecording(dir) else { throw RollingError("\(dir.path) isn't a Rolling recording") }
    let clean = cleanName(name)
    guard !clean.isEmpty else { throw RollingError("a recording needs a name") }
    let target = dir.deletingLastPathComponent().appendingPathComponent(clean)
    if target.standardizedFileURL == dir.standardizedFileURL { return dir }
    try refuseIfRecording(dir)
    guard !FileManager.default.fileExists(atPath: target.path) else { throw RollingError("\(clean) already exists there") }
    try FileManager.default.moveItem(at: dir, to: target)
    return target
  }

  /// Moves a recording to the Trash, from where it can be put back. Only a
  /// Rolling recording, and never the one recording now.
  @discardableResult
  static func trash(_ dir: URL) throws -> URL? {
    guard isRecording(dir) else { throw RollingError("\(dir.path) isn't a Rolling recording, so Rolling won't delete it") }
    try refuseIfRecording(dir)
    var landed: NSURL?
    try FileManager.default.trashItem(at: dir, resultingItemURL: &landed)
    return landed as URL?
  }

  private static func refuseIfRecording(_ dir: URL) throws {
    if let current = try? Current.load(), URL(fileURLWithPath: current.dir).standardizedFileURL == dir.standardizedFileURL {
      throw RollingError("\(dir.lastPathComponent) is recording now; `rolling stop` first")
    }
  }

  static func size(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
  }
}
