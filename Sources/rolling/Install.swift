import Foundation

/// The `rolling` command on the PATH, and the agent skill, for the command
/// line and the studio alike.
enum Install {
  /// Marks a file in a bin folder as Rolling's own, so installing again (or
  /// uninstalling) never touches a `rolling` that something else put there.
  static let marker = "# The Rolling command line, installed by Rolling.app (rolling install-cli)."

  static let home = FileManager.default.homeDirectoryForCurrentUser
  static var defaultBin: URL { home.appendingPathComponent(".local/bin", isDirectory: true) }

  /// This binary, symlinks resolved: the app's own when running from Rolling.app.
  static var binary: URL {
    (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
  }

  // MARK: The command

  enum CLIState: Equatable {
    case missing
    /// Installed, pointing at this app.
    case current
    /// Installed by Rolling, pointing at another copy (moved or replaced).
    case elsewhere(String)
    /// Something else is called `rolling` there.
    case foreign
  }

  static func cliState(in dir: URL = defaultBin) -> CLIState {
    let url = dir.appendingPathComponent("rolling")
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
      return FileManager.default.fileExists(atPath: url.path) ? .foreign : .missing
    }
    guard text.contains(marker) else { return .foreign }
    let target = text.split(separator: "\n").first { $0.hasPrefix("exec ") }
      .map { line -> String in
        var s = String(line.dropFirst(5))
        if let end = s.range(of: "\" \"$@\"") { s = String(s[..<end.lowerBound]) }
        return s.hasPrefix("\"") ? String(s.dropFirst()).replacingOccurrences(of: "\\", with: "") : s
      }
    return target == binary.path ? .current : .elsewhere(target ?? "")
  }

  /// Writes the shim and returns where. Refuses to replace a `rolling` that
  /// isn't Rolling's unless `force`.
  @discardableResult
  static func installCLI(in dir: URL = defaultBin, force: Bool = false) throws -> URL {
    let url = dir.appendingPathComponent("rolling")
    if cliState(in: dir) == .foreign, !force {
      throw RollingError("\(url.path) is not Rolling's; --force replaces it")
    }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let quoted = binary.path.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "$", with: "\\$")
      .replacingOccurrences(of: "`", with: "\\`")
    let script = "#!/bin/sh\n\(marker)\nexec \"\(quoted)\" \"$@\"\n"
    let temp = dir.appendingPathComponent(".rolling.\(UUID().uuidString)")
    try Data(script.utf8).write(to: temp)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: temp.path)
    // rename(2) swaps it in at once, over the one before.
    guard rename(temp.path, url.path) == 0 else {
      let reason = String(cString: strerror(errno))
      try? FileManager.default.removeItem(at: temp)
      throw RollingError("couldn't write \(url.path): \(reason)")
    }
    return url
  }

  static func uninstallCLI(in dir: URL = defaultBin) throws -> Bool {
    switch cliState(in: dir) {
    case .missing: return false
    case .foreign: throw RollingError("\(dir.appendingPathComponent("rolling").path) is not Rolling's; leaving it")
    case .current, .elsewhere:
      try FileManager.default.removeItem(at: dir.appendingPathComponent("rolling"))
      return true
    }
  }

  /// The PATH a new Terminal window gets: the login shell's, read once with
  /// a time limit (an app opened from the Dock only has launchd's).
  static func shellPath(timeout: TimeInterval = 4) -> [String] {
    let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: shell)
    p.arguments = ["-ilc", "printf '\\n@@rolling-path@@%s\\n' \"$PATH\""]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return [] }
    let deadline = Date().addingTimeInterval(timeout)
    while p.isRunning, Date() < deadline { usleep(20_000) }
    if p.isRunning { p.terminate(); return [] }
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    guard let line = text.split(separator: "\n").last(where: { $0.hasPrefix("@@rolling-path@@") }) else { return [] }
    return line.dropFirst("@@rolling-path@@".count).split(separator: ":").map(String.init)
  }

  /// The first folder on `path` whose `rolling` runs this app: a link to
  /// its binary, as Homebrew makes, or a shim Rolling wrote for it.
  static func linkedCommand(path: [String]) -> String? {
    path.first { dir in
      let url = URL(tilde: dir).appendingPathComponent("rolling")
      guard FileManager.default.isExecutableFile(atPath: url.path) else { return false }
      return url.resolvingSymlinksInPath().path == binary.path || cliState(in: URL(tilde: dir)) == .current
    }
  }

  static func onPath(_ dir: URL, path: [String]) -> Bool {
    path.contains { URL(tilde: $0).standardizedFileURL.path == dir.standardizedFileURL.path }
  }

  /// Adds ~/.local/bin to the shell's startup file when no PATH has it, and
  /// returns the file it changed.
  static func addToShellPath(_ dir: URL) throws -> URL? {
    guard dir.standardizedFileURL.path == defaultBin.standardizedFileURL.path else { return nil }
    let shell = (ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh") as NSString
    let rc: URL
    switch shell.lastPathComponent {
    case "zsh": rc = home.appendingPathComponent(".zshrc")
    case "bash": rc = home.appendingPathComponent(".bash_profile")
    default: return nil
    }
    let line = "export PATH=\"$HOME/.local/bin:$PATH\"  # added by Rolling (rolling install-cli)\n"
    let existing = (try? String(contentsOf: rc, encoding: .utf8)) ?? ""
    if existing.contains("added by Rolling") { return nil }
    let text = (existing.isEmpty || existing.hasSuffix("\n") ? existing : existing + "\n") + line
    try Data(text.utf8).write(to: rc, options: .atomic)
    return rc
  }

  // MARK: The skill

  /// The skill this build carries: in the app's resources, or the
  /// repository's for a `swift build` binary.
  static var bundledSkill: URL? {
    if let url = Bundle.main.resourceURL?.appendingPathComponent("skill/SKILL.md"),
      FileManager.default.fileExists(atPath: url.path)
    {
      return url
    }
    var dir = binary.deletingLastPathComponent()
    for _ in 0..<6 {
      let url = dir.appendingPathComponent("skills/rolling/SKILL.md")
      if FileManager.default.fileExists(atPath: url.path) { return url }
      dir = dir.deletingLastPathComponent()
    }
    return nil
  }

  static func skill() throws -> String {
    guard let url = bundledSkill else { throw RollingError("this build carries no skill") }
    return try String(contentsOf: url, encoding: .utf8)
  }

  struct SkillTarget {
    let name: String
    let dir: URL
  }

  static let skillTargets = [
    SkillTarget(name: "Claude Code", dir: home.appendingPathComponent(".claude/skills/rolling", isDirectory: true)),
    SkillTarget(name: "other agents", dir: home.appendingPathComponent(".agents/skills/rolling", isDirectory: true)),
  ]

  enum SkillState: Equatable { case missing, current, older, foreign }

  static func skillState(in dir: URL) -> SkillState {
    let url = dir.appendingPathComponent("SKILL.md")
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
      return FileManager.default.fileExists(atPath: dir.path) ? .foreign : .missing
    }
    guard isRollingSkill(text) else { return .foreign }
    return text == (try? skill()) ? .current : .older
  }

  private static func isRollingSkill(_ text: String) -> Bool {
    guard text.hasPrefix("---") else { return false }
    let front = text.dropFirst(3).components(separatedBy: "\n---").first ?? ""
    return front.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "name: rolling" }
  }

  /// Writes SKILL.md into `dir`, replacing only an earlier Rolling skill
  /// unless `force`.
  static func installSkill(in dir: URL, force: Bool = false) throws {
    let text = try skill()
    if skillState(in: dir) == .foreign, !force {
      throw RollingError("\(dir.path) holds a skill that isn't Rolling's; --force replaces it")
    }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: dir.appendingPathComponent("SKILL.md"), options: .atomic)
  }

  // MARK: Commands

  static func installCLICommand(_ args: Args) throws {
    let dir = args.flags["dir"].map { URL(tilde: $0) } ?? defaultBin
    let url = try installCLI(in: dir, force: args.switches.contains("force"))
    print("installed \(url.path) -> \(binary.path)")
    let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
    if onPath(dir, path: path) || onPath(dir, path: shellPath()) { return }
    if let rc = try addToShellPath(dir) {
      print("added \(dir.path) to the PATH in \(rc.path); open a new terminal to use `rolling`")
    } else {
      print("\(dir.path) is not on your PATH; add it to use `rolling` from anywhere")
    }
  }

  static func uninstallCLICommand(_ args: Args) throws {
    let dir = args.flags["dir"].map { URL(tilde: $0) } ?? defaultBin
    print(try uninstallCLI(in: dir) ? "removed \(dir.appendingPathComponent("rolling").path)" : "nothing to remove in \(dir.path)")
  }

  static func skillCommand(_ args: Args) throws {
    switch args.positional.dropFirst().first {
    case "show", nil:
      print(try skill(), terminator: "")
    case "install":
      let force = args.switches.contains("force")
      var dirs: [URL] = []
      if let dir = args.flags["dir"] {
        dirs = [URL(tilde: dir).appendingPathComponent("rolling")]
      } else {
        let claude = args.switches.contains("claude"), agents = args.switches.contains("agents")
        if claude || !agents { dirs.append(skillTargets[0].dir) }
        if agents || !claude { dirs.append(skillTargets[1].dir) }
      }
      for dir in dirs {
        try installSkill(in: dir, force: force)
        print("installed \(dir.appendingPathComponent("SKILL.md").path)")
      }
    case "path":
      guard let url = bundledSkill else { throw RollingError("this build carries no skill") }
      print(url.path)
    case let other?:
      throw UsageError("rolling skill: no command \(other); try show, install or path")
    }
  }
}

/// A command used wrongly: printed like any error, exit 64.
struct UsageError: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}
