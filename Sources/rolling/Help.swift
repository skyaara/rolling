import Foundation

/// `rolling`, `rolling help [topic]` and `rolling --version`: a short
/// overview first, then one topic at a time, so an agent reads only what it
/// needs. The topics are the sections of `usage`, plus the script format,
/// which lives here.
enum Help {
  /// This build's version: the app's, or "dev" for a `swift build` binary.
  static var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String
    let build = info?["CFBundleVersion"] as? String
    guard let short else { return "dev" }
    return build.map { $0 == short ? short : "\(short) (\($0))" } ?? short
  }

  /// Just the version people see, like 0.2.0.
  static var shortVersion: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
  }

  static var overview: String {
    """
    rolling \(version): record any Mac app's real window as a polished demo video,
    driven by a script, by you, or by an agent.

      rolling check                   the two permissions it records with
      rolling elements --app NAME     what can be clicked in the app, by label
      rolling run demo.json           play a script, record it, render demo.mp4
      rolling record --app NAME       record while you or an agent drive it; rolling stop
      rolling render NAME [options]   render a recording again with a new look
      rolling list                    recordings, newest first (--json)
      rolling studio                  open the studio window

    HELP: rolling help <topic>
      scripts      the script format: steps, targets, narration (start here)
      commands     run, record, stop, status, settings and the rest
      render       every render option: background, shape, camera, captions
      narration    voices, say lines, captions, sync checks
      recordings   list, rename, delete, the save folder
      presets      named looks
      shaders      moving backgrounds
      agents       the PATH command, the agent skill, JSON output
      all          everything
    """
  }

  static let scripts = """
    SCRIPTS (rolling run script.json)
      A script names the app, then the steps to do in it. Rolling plays them with
      eased mouse paths and human typing while it records, then renders demo.mp4.

      {
        "app": "Calculator",
        "size": [460, 820],
        "render": { "background": "grape", "autoZoom": true },
        "steps": [
          { "say": "Watch this calculator.", "overlap": true },
          { "click": "All Clear" },
          { "click": { "text": "1", "role": "button" } },
          { "click": "Multiply" },
          { "type": "34" },
          { "key": "return" },
          { "pause": 1.5 }
        ]
      }

    TOP LEVEL
      app             name or bundle id (required)
      window          part of the window's title, when the app has several
      size [w, h]     window size in points, centred on screen; position [x, y]
      capture         window (default) or app, which also shows menus and popovers
      preroll 0.8     seconds recorded before the first step; postroll 1.2 after the last
      voice           the narration voice for say steps (rolling voice list)
      render          render options as JSON keys (rolling preset show NAME prints them)
      seed, speed     the same seed records the same way twice; speed 2 is twice as fast
      fps 60, codec   hevc (default) or prores; narrationTail 0.35 s after each line

    STEPS (each does one thing)
      {"pause": 1.5}                                 waits
      {"move": T}                                    glides the mouse to T
      {"click": T}  doubleClick  rightClick          glides there and clicks
      {"type": "hello\\n", "cps": 14}                 types; \\n is Return
      {"key": "cmd+shift+k"}                         presses a chord, shown as a pill
      {"scroll": {"dy": 400, "at": T}}               scrolls smoothly; positive is down
      {"drag": {"from": T, "to": T}}                 drags
      {"zoom": {"scale": 2, "at": T, "duration": 3}} pushes the camera in; steps keep running
      {"zoom": {"at": T, "track": true, "duration": 6}}  follows what's at T as it moves
      {"zoomOut": true}                              ends a zoom that has no duration
      {"wait": T, "timeout": 10}                     waits for an element to appear
      {"marker": "chapter 2"}                        names a moment
      {"say": "Text", "voice": "af_heart", "pace": 1, "overlap": false}
                                                     narrates with captions; waits until said
                                                     unless overlap is true
      "duration" on a move, click, drag or scroll sets how long it takes.

    TARGETS (T)
      "Save"                                  an element by its label
      {"text": "Save", "role": "button", "index": 0}   or by role, and which match
      {"id": "saveButton"}                    or by its accessibility identifier
      {"x": 120, "y": 48}                     a point in window points from the top-left
      "cursor"                                wherever the mouse is
      dx/dy nudge from an element's centre. rolling elements --app NAME lists the
      labels and positions. Apps without accessibility (games, canvases) need x/y.

    TIPS
      Pause after anything that animates or loads. Use say steps with overlap to
      talk while things happen. Look at a frame of the result
      (rolling render NAME --frame 3 --output f.png), fix the script, run again.
    """

  /// The `usage` sections, by the first word of their heading.
  private static func sections() -> [(name: String, text: String)] {
    var out: [(String, String)] = []
    var name = ""
    var lines: [String] = []
    func flush() { if !lines.isEmpty { out.append((name, lines.joined(separator: "\n"))) } }
    for line in usage.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      let indent = line.prefix { $0 == " " }.count
      if indent <= 2, let first = trimmed.split(separator: " ").first, first.count > 2, first == first.uppercased(),
        first.allSatisfy(\.isLetter)
      {
        flush()
        name = String(first)
        lines = [line]
      } else if !name.isEmpty {
        lines.append(line)
      }
    }
    flush()
    return out
  }

  static let topics = ["scripts", "commands", "render", "narration", "recordings", "presets", "shaders", "agents", "all"]

  /// The text for a topic, or nil when there's no such topic.
  static func topic(_ name: String) -> String? {
    let parts = Dictionary(sections().map { ($0.name, $0.text) }, uniquingKeysWith: { a, _ in a })
    switch name.lowercased() {
    case "scripts", "script": return scripts
    case "commands", "command", "record", "run": return parts["USAGE"]
    case "render", "options", "looks": return parts["RENDER"]
    case "narration", "voice", "voices", "captions": return parts["NARRATION"]
    case "recordings", "folder": return parts["RECORDINGS"]
    case "presets", "preset": return parts["PRESETS"]
    case "shaders", "shader": return parts["SHADERS"]
    case "agents", "agent", "skill", "install-cli", "path": return parts["AGENTS"]
    case "all": return [usage, scripts].joined(separator: "\n\n")
    default: return nil
    }
  }

  static func command(_ args: Args) {
    guard let name = args.positional.dropFirst().first else {
      print(overview)
      return
    }
    guard let text = topic(name) else {
      FileHandle.standardError.write(Data("rolling: no help topic \(name); try \(topics.joined(separator: ", "))\n".utf8))
      exit(64)
    }
    print(text)
  }
}
