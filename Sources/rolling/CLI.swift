import AppKit
import ScreenCaptureKit

let usage = """
  rolling: record real app windows as polished demo videos, driven by a script or an agent.

  USAGE
    rolling run <script.json|script.roll|-> [--out DIR | --name NAME] [--hidpi] [--sound] [--sound-from APP] [--no-render] [--check]
        Plays a script against the app while recording, then renders demo.mp4.
        - (or nothing, with a script piped in) reads it from stdin; --check
        only reads it and prints it as JSON, recording nothing.
    rolling record --app NAME [--window TITLE] [--size WxH] [--for SECONDS] [--out DIR | --name NAME]
                   [--fps N] [--codec hevc|prores] [--capture window|app|display] [--hidpi] [--sound] [--sound-from APP] [--no-render]
                   [--max SECONDS] [--idle-stop SECONDS]
    rolling record --capture display [--display main|N|NAME] [--app NAME] [...]
        The whole screen: every window on it, the menu bar, the Dock and the
        desktop, whichever Space is in front. --display picks one (`rolling
        displays` numbers them; the main one, or the one --app is on, by
        default). Turn on a Focus first: notifications show too. Pauses are
        kept: what plays on the screen with no one touching it stays in.
    rolling record --apps A,B[,C...] [--layout row|column|grid|free] [--gap POINTS] [--size WxH] [...]
        Records several apps together, live: their windows placed side by
        side (row, for two or three), one above the other (column), in rows
        and columns (grid, for four or more) or where they are (free),
        and the region of the screen holding them all recorded at once. They
        must all be on the Space in front. --size is the whole row, column or grid.
        Records while you or another agent drive the app. Stops after --for,
        on Ctrl-C, on `rolling stop`, or by itself (see `rolling settings`;
        --max SECONDS and --idle-stop SECONDS override it once): at its
        limit, with nothing happening, when the screen stays locked, the Mac
        sleeps, the window closes, or the disk nears full. What it recorded
        is kept and rendered.
        --sound (also on run, or "sound": true in a script) records what the
        app plays, never other apps or Rolling, into the video under any
        narration; idle cuts keep the stretches where it's heard.
        --sound-from APP[,APP] ("soundFrom" in a script) records what those
        apps play instead, though their windows aren't filmed: music from
        Spotify under a lyrics window.
        --hidpi (also on run, or "hidpi": true in a script) records the window
        on a hidden 2x display, so text and lines are drawn at twice the
        pixels on a Mac whose screen is 1x. The window is out of sight while it
        records and goes back after: for scripts, and apps that play by themselves.
        --ignore-space (also on run and render) skips the free-space checks;
        it still stops at 256 MB free so the Mac stays usable.
        A recording goes in the save folder as NAME (or the app's name and the
        time), or exactly at --out DIR, anywhere.
    rolling stop
        Stops the running recording and waits for its render.
    rolling status [--json]
        Whether something is recording, for how long, its size and when it
        stops by itself; and the space free for recordings.
    rolling settings [--json]
    rolling settings set max-length MINUTES | idle-stop MINUTES | lock-stop on|off | keep-free GB
    rolling settings reset
        When live recordings stop by themselves, for the studio, the command
        line and agents alike: at max-length (30), after idle-stop minutes
        with nothing happening (10; 0 never), when the screen stays locked
        (on), and before the disk is down to keep-free GB (1).
    rolling recover [NAME]
        Puts back recordings cut off by a crash, a kill or a power cut, up to
        their last few seconds (all of them in the save folder, or NAME).
    rolling mark zoom [--scale 2] [--for SECONDS] [--time 0.35] [--curve snap] [--x X --y Y [--track [--box POINTS]]]
    rolling mark marker NAME
        Marks the running recording: a zoom on the cursor (or X,Y) now, or a named marker.
        --track follows whatever is at X,Y as it moves.
    rolling track NAME --at SECONDS --x X --y Y [--for 6] [--scale 2.2] [--box 80] [--time 0.35]
    rolling track NAME --clear
        Adds a zoom to a recording that follows what is at X,Y (window points)
        at that moment as it moves (found in the video frame by frame), or
        removes them. Render again to see it.
    rolling render [DIR] [render options]
        Renders a recorded session again, with new options. The master is untouched.
    rolling windows
        Lists the windows that can be recorded.
    rolling displays
        Lists the displays, numbered as --display takes them.
    rolling elements --app NAME [--window TITLE]
        Lists the labelled elements in a window, with their positions, for writing scripts.
    rolling check
        Checks, and asks for, the Screen Recording and Accessibility permissions.
    rolling studio [DIR]
        Opens the studio window: pick a background and layout, preview, render.
    rolling help [TOPIC]
        A short overview, or one topic: scripts, commands, render, narration,
        recordings, presets, shaders, agents, all.
    rolling --version

    rolling render [DIR] --frame SECONDS [--output FILE.png] [render options]
        Renders one frame to a PNG, to check a look quickly.
    rolling render --save-defaults [render options]
        Saves render options as the defaults every render starts from
        (`--save-defaults --preset NAME` makes a preset everyone's start).

  NARRATION (Kokoro text to speech on the Neural Engine; captions with word timing)
    rolling voice list | get
        The voices (af_heart is the default; a/b American/British, f/m), and
        downloads the speech models once (about 240 MB).
    rolling voice say TEXT [--voice NAME] [--pace X] [--out FILE.m4a]
        Says it, printing how fast and when each word is said.
    rolling say NAME --at SECONDS TEXT [--voice NAME] [--pace X] [--caption P]
        Narrates a recording after the fact; --clear takes its narration out.
        --caption puts this line's caption somewhere of its own, as
        --caption-position does for all of them.
    rolling say NAME --revoice [--voice NAME] [--pace X]
        Says all its narration again in another voice or pace; a line the one
        before now runs into waits for it.
    rolling mark say TEXT [--voice NAME] [--caption P]
        Narrates the live recording from now, after any line still being said.
    rolling sync NAME [render options] [--preview [--stills DIR]]
        Finds each line in the render's audio (and ffmpeg's decode) and checks
        it against the timeline, with the .srt and .vtt; --preview checks the
        studio's player instead, each caption word lit as it is heard, and
        --stills saves its frame in the middle of each caption.
    A script step {"say": "...", "voice": "bm_george", "pace": 1.1} narrates
    there (made before recording starts); the next step waits until it has
    been said, plus "narrationTail" (0.35 s), unless "overlap": true. One
    voice at a time: a line that would talk over another is refused or
    queued. Renders mix the speech in and burn in captions, the word being
    said lit, and write .srt and .vtt beside them.

  RECORDINGS (only folders Rolling recorded; NAME is one in the save folder, or a path)
    rolling list [--json] [--folder DIR]
        The recordings in the save folder, newest first.
    rolling rename NAME NEW_NAME
    rolling delete NAME...
        Moves recordings to the Trash (never one recording now).
    rolling folder [set DIR | reset | open]
        Prints the save folder (~/Documents/Rolling until changed), sets it,
        puts it back to ~/Documents/Rolling, or shows it in Finder.

  PRESETS (named looks; every render, run and record takes --preset NAME)
    rolling preset list [--json]
        Every preset, built in and saved, with what it sets.
    rolling preset show NAME
        The preset's options as JSON (the keys a script's "render" takes).
    rolling preset save NAME [render options] [--from DIR] [--base PRESET]
        Saves a preset, replacing one of that name: the options given, over
        a recording's look (--from) or another preset (--base).
    rolling preset set NAME [render options]
        Changes only the options given in a preset, keeping the rest.
    rolling preset delete NAME
        Deletes a saved preset (a built-in comes back as it was).
    rolling preset apply NAME DIR...
        Makes recordings use a preset from now on: the preset replaces what
        each recording set itself for the same options.

  SHADERS (moving backgrounds: --background shader:NAME)
    rolling shader list [--json]
        Every shader, the built-in starters and those in ~/.rolling/shaders.
    rolling shader show NAME
        Prints a shader's source, to read or start from.
    rolling shader new NAME [--from SHADER]
        Writes ~/.rolling/shaders/NAME.metal to edit: a short template, or a
        copy of another shader. It holds one Metal function,
          float4 background(float2 uv, float2 size, float time)
        uv runs (0,0) top left to (1,1) bottom right, size is the video's
        size in pixels, time is seconds into the video; it returns the
        pixel's (r, g, b, 1). rolling::hash, rolling::noise and rolling::fbm
        take a float2.
    rolling shader check NAME|FILE.metal [--png FILE] [--time SECONDS] [--size WxH]
        Compiles it and draws a frame, printing any errors with their line,
        and with --png saves that frame to look at.
    rolling shader folder [open]
        Prints (or shows in Finder) where shaders are saved.

  AGENTS (a `rolling` command on the PATH, and a skill that teaches agents to use it)
    rolling install-cli [--dir DIR] [--force]
        Puts a `rolling` command in ~/.local/bin (or DIR): a two-line script
        that runs this app's binary. Run it again after moving the app.
    rolling uninstall-cli [--dir DIR]
        Takes that command away again.
    rolling skill install [--claude] [--agents] [--dir DIR] [--force]
        Installs the Rolling skill: into ~/.claude/skills/rolling (Claude Code)
        and ~/.agents/skills/rolling (other agents), only the one named, or
        into DIR/rolling.
    rolling skill show
        Prints the skill.
    list, status, settings, preset list and shader list take --json. Errors
    go to stderr and exit 1; a command or option it doesn't know exits 64.
    Only one recording runs at a time: check `rolling status --json` first.

  RENDER OPTIONS
    --background PRESET|#rrggbb|#a,#b,#c|shader:NAME|wallpaper|/path/to/picture|none
                            presets: dark light ink brass sunset ocean mint grape rose forest slate aurora
    --background-angle DEG  gradient direction, like CSS (135)
    --background-blur F     blur a picture, fraction of the short side (0)
    --background-dim F      darken the background, 0 to 1 (0)
    --aspect 16:9|4:3|1:1|9:16|21:9|window
    --size WxH              output size (short side 2160 for Retina, else 1080)
    --padding F             space around the window, fraction of the short side (0.075)
    --radius POINTS         window corner radius (the window's own by default)
    --shadow-opacity F  --shadow-size F
    --auto-zoom / --no-auto-zoom   zoom in on bursts of clicks
    --zoom-scale S          how far auto zoom goes in (1.8)
    --zoom-time SECONDS     how long the camera takes to move (0.35)
    --zoom-curve C          how it eases: snap (default), smooth, ease-in,
                            ease-out, linear, natural, spring, cut
    --zoom-hold SECONDS     how long auto zoom stays in after a click (2.2)
    --cut-idle SECONDS      shorten pauses longer than this (0 keeps them)
    --cursor-scale S        cursor size (1.25)
    --clicks                a ring where each click lands (off by default)
    --no-cursor  --no-keys  --no-shadow  --no-smooth-cursor  --no-hide-indicator  --no-title-bar
    --no-captions           leave the narration's captions out (.srt and .vtt are still written)
    --no-narration          leave the narration's audio out
    --no-sound              leave the app's sound out (recorded with --sound)
    --caption-font NAME     system, rounded, serif, mono, or an installed family
    --caption-weight W      regular, medium, semibold (default), bold, heavy
    --caption-size X        times the default size, 0.5 to 2
    --caption-color HEX     words said (#ffffff); --caption-highlight HEX the
                            word being said (#ffd64a); --caption-upcoming X
                            how much words to come show, 0 to 1 (0.62)
    --caption-plate HEX     the plate behind them (#121217);
                            --caption-plate-opacity X, 0 outlines the words
    --caption-position P    below (default): under the window, room made for
                            it; above; bottom or top of the frame, over the
                            window; or X,Y, its centre as fractions of the
                            frame from the top-left, like 0.5,0.2
    --fps N  --codec hevc|h264  --quality BITS_PER_PIXEL  --output FILE
    --preset NAME           a named look; the options above override it
  """

struct Args {
  var positional: [String] = []
  var flags: [String: String] = [:]
  var switches: Set<String> = []

  init(_ raw: [String]) {
    let valued: Set<String> = [
      "out", "app", "apps", "layout", "gap", "window", "size", "for", "fps", "codec", "capture", "display", "scale", "x", "y", "background",
      "padding", "zoom-scale", "zoom-time", "zoom-curve", "zoom-hold", "curve", "cut-idle", "cursor-scale", "quality", "output", "dir", "aspect",
      "background-angle", "background-blur", "background-dim", "radius", "shadow-opacity", "shadow-size", "frame",
      "preset", "from", "base", "name", "folder", "time", "png", "max", "idle-stop", "at", "box", "voice", "speed", "pace", "stills",
      "caption-font", "caption-weight", "caption-size", "caption-color", "caption-highlight", "caption-upcoming", "caption-plate",
      "caption-plate-opacity", "caption-position", "sound-from", "caption",
    ]
    var i = 0
    while i < raw.count {
      let a = raw[i]
      if a.hasPrefix("--") {
        let name = String(a.dropFirst(2))
        if let eq = name.firstIndex(of: "=") {
          flags[String(name[..<eq])] = String(name[name.index(after: eq)...])
        } else if valued.contains(name), i + 1 < raw.count {
          flags[name] = raw[i + 1]
          i += 1
        } else {
          switches.insert(name)
        }
      } else {
        positional.append(a)
      }
      i += 1
    }
  }

  func double(_ name: String) throws -> Double? {
    guard let v = flags[name] else { return nil }
    guard let d = Double(v) else { throw RollingError("--\(name) needs a number, not \(v)") }
    return d
  }

  func size(_ name: String) throws -> CGSize? {
    guard let v = flags[name] else { return nil }
    let parts = v.lowercased().split(separator: "x").compactMap { Double($0) }
    guard parts.count == 2 else { throw RollingError("--\(name) needs WIDTHxHEIGHT, not \(v)") }
    return CGSize(width: parts[0], height: parts[1])
  }

  /// `--sound-from A,B`: the apps whose sound is recorded instead.
  var soundFrom: [String]? {
    let names = (flags["sound-from"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    return names.isEmpty ? nil : names
  }

  func toggle(_ name: String) -> Bool? {
    if switches.contains(name) { return true }
    if switches.contains("no-" + name) { return false }
    return nil
  }

  func renderOptions() throws -> RenderOptions {
    var o = RenderOptions()
    if let size = try size("size") {
      o.width = Int(size.width)
      o.height = Int(size.height)
    }
    o.aspect = flags["aspect"]
    o.background = flags["background"]
    o.backgroundAngle = try double("background-angle")
    o.backgroundBlur = try double("background-blur")
    o.backgroundDim = try double("background-dim")
    o.padding = try double("padding")
    o.radius = try double("radius")
    o.shadow = toggle("shadow")
    o.shadowOpacity = try double("shadow-opacity")
    o.shadowSize = try double("shadow-size")
    o.cursor = toggle("cursor")
    o.cursorScale = try double("cursor-scale")
    o.clicks = toggle("clicks")
    o.keys = toggle("keys")
    o.autoZoom = toggle("auto-zoom")
    o.zoomScale = try double("zoom-scale")
    o.zoomTime = try double("zoom-time")
    o.zoomCurve = try Curve.named(flags["zoom-curve"])?.rawValue
    o.zoomHold = try double("zoom-hold")
    o.cutIdle = try double("cut-idle")
    o.smoothCursor = toggle("smooth-cursor")
    o.hideIndicator = toggle("hide-indicator")
    o.titleBar = toggle("title-bar")
    o.captions = toggle("captions")
    o.narration = toggle("narration")
    o.sound = toggle("sound")
    o.captionFont = flags["caption-font"]
    o.captionWeight = flags["caption-weight"]
    o.captionSize = try double("caption-size")
    o.captionColor = flags["caption-color"]
    o.captionHighlight = flags["caption-highlight"]
    o.captionUpcoming = try double("caption-upcoming")
    o.captionPlate = flags["caption-plate"]
    o.captionPlateOpacity = try double("caption-plate-opacity")
    o.captionPosition = flags["caption-position"]
    try CaptionStyle.check(o)
    o.fps = try double("fps").map { Int($0) }
    o.codec = flags["codec"]
    o.quality = try double("quality")
    o.output = flags["output"]
    if let preset = flags["preset"] {
      guard Presets.exists(preset) else { throw RollingError("no preset named \(preset); `rolling preset list` shows them") }
      o.preset = Presets.slug(preset)
    }
    return o
  }
}

private var signalSources: [DispatchSourceSignal] = []

/// Ctrl-C, `rolling stop` and a closed terminal (hang-up) all stop the
/// recording and keep it, rather than killing it mid-file.
func stopOnSignals(_ fire: @escaping @Sendable (String) -> Void) {
  for sig in [SIGINT, SIGTERM, SIGHUP] {
    Darwin.signal(sig, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .global())
    source.setEventHandler { fire("stopped") }
    source.resume()
    signalSources.append(source)
  }
}

/// The limits `record` runs under: the saved settings, with `--max` (or
/// `--for` when that is longer) and `--idle-stop` (0 turns it off) over them.
func limits(_ args: Args) throws -> Limits {
  var limits = Limits.saved
  if let seconds = try args.double("for") {
    guard seconds > 0 else { throw RollingError("--for needs a positive number of seconds") }
    limits.maxSeconds = max(limits.maxSeconds, seconds)
  }
  if let max = try args.double("max") {
    guard max > 0 else { throw RollingError("--max needs a positive number of seconds; a recording always has a limit") }
    limits.maxSeconds = max
  }
  if let idle = try args.double("idle-stop") {
    guard idle >= 0 else { throw RollingError("--idle-stop needs seconds, or 0 to never stop for that") }
    limits.idleSeconds = idle == 0 ? nil : idle
  }
  return limits
}

/// `--out DIR` exactly, else `--name NAME` in the save folder, else the
/// app's (or script's) name and the time there. Refuses to record over a
/// recording.
func outputDir(_ args: Args, name: String) throws -> URL {
  let dir: URL
  if let out = args.flags["out"] {
    dir = URL(tilde: out)
  } else if let given = args.flags["name"] {
    let clean = Library.cleanName(given)
    guard !clean.isEmpty else { throw RollingError("--name needs a name") }
    dir = Library.folder.appendingPathComponent(clean)
  } else {
    let stamp = DateFormatter()
    stamp.dateFormat = "yyyyMMdd-HHmmss"
    let safe = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
    dir = Library.folder.appendingPathComponent("\(String(safe))-\(stamp.string(from: Date()))")
  }
  if Library.isRecording(dir) { throw RollingError("\(dir.path) already holds a recording; pick another --out or --name") }
  if Pending.load(dir) != nil {
    throw RollingError("\(dir.path) holds a recording that was cut off; `rolling recover \(dir.path)` puts it back, or pick another --out or --name")
  }
  return dir.standardizedFileURL
}

// MARK: Recordings

func listRecordings(_ args: Args) throws {
  let folder = args.flags["folder"].map { URL(tilde: $0) } ?? Library.folder
  let items = Library.list(folder)
  if args.switches.contains("json") {
    print(String(decoding: try prettyJSON(items), as: UTF8.self))
    return
  }
  print("\(folder.path)  (\(items.count) recording\(items.count == 1 ? "" : "s"))")
  let date = DateFormatter()
  date.dateFormat = "yyyy-MM-dd HH:mm"
  for item in items {
    let video = item.video == nil ? "not rendered" : "demo.mp4"
    print("  \(item.name)  \(item.app) · \(String(format: "%.0f", item.duration))s · \(Library.size(item.bytes)) · \(video) · \(date.string(from: item.created))")
  }
}

func renameRecording(_ args: Args) throws {
  let rest = Array(args.positional.dropFirst())
  guard rest.count == 2 else { throw RollingError("rename takes NAME NEW_NAME") }
  let moved = try Library.rename(try Library.find(rest[0]), to: rest[1])
  print(moved.path)
}

func deleteRecordings(_ args: Args) throws {
  let names = Array(args.positional.dropFirst())
  guard !names.isEmpty else { throw RollingError("delete takes one or more recording names or paths") }
  // Find them all first, so a typo deletes nothing.
  let dirs = try names.map { try Library.find($0) }
  for dir in dirs {
    let landed = try Library.trash(dir)
    print("moved \(dir.lastPathComponent) to the Trash\(landed.map { " (\($0.path))" } ?? "")")
  }
}

func folder(_ args: Args) throws {
  switch args.positional.dropFirst().first {
  case nil:
    print(Library.folder.path)
  case "set":
    guard let path = args.positional.dropFirst(2).first else { throw RollingError("folder set takes a folder") }
    try Library.setFolder(URL(tilde: path))
    print(Library.folder.path)
  case "reset":
    var config = Library.config()
    config.folder = nil
    try Library.save(config)
    print(Library.folder.path)
  case "open":
    try FileManager.default.createDirectory(at: Library.folder, withIntermediateDirectories: true)
    NSWorkspace.shared.open(Library.folder)
  case let other?:
    throw RollingError("folder takes set, reset or open, not \(other)")
  }
}

func requirePermissions(input: Bool) throws {
  if !CGPreflightScreenCaptureAccess() {
    CGRequestScreenCaptureAccess()
    throw RollingError("Screen Recording is off for the app running rolling; turn it on in System Settings › Privacy & Security, then run again")
  }
  if input, !AX.isTrusted(prompt: true) {
    throw RollingError("Accessibility is off for the app running rolling; turn it on in System Settings › Privacy & Security, then run again")
  }
}

/// The options a render of `dir` uses: the command line's over the
/// session's over the saved defaults, with a named preset under the layer
/// that names it.
func layered(_ options: RenderOptions, session: Session) -> RenderOptions {
  RenderOptions.layered([options, session.render, Defaults.load()])
}

/// `rolling preset …`: lists, shows, saves, changes, deletes and applies
/// named looks.
func preset(_ args: Args) throws {
  let words = Array(args.positional.dropFirst())
  let action = words.first ?? "list"
  let name = words.dropFirst().first
  func needName() throws -> String {
    guard let name else { throw RollingError("preset \(action) needs a name") }
    return name
  }
  func json(_ options: RenderOptions) throws -> String {
    return String(decoding: try prettyJSON(options), as: UTF8.self)
  }
  func given() throws -> RenderOptions {
    var o = try args.renderOptions()
    o.preset = nil
    return o
  }
  switch action {
  case "list":
    let all = Presets.all()
    if args.switches.contains("json") {
      let list: [[String: Any]] = try all.map { entry in
        let options = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry.options))
        return ["name": entry.name, "builtIn": entry.builtIn, "options": options]
      }
      try printJSON(list)
    } else {
      for entry in all {
        let summary = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry.options)) as? [String: Any] ?? [:]
        let text = summary.keys.sorted().map { "\($0)=\(summary[$0]!)" }.joined(separator: " ")
        print("\(entry.name.padding(toLength: 12, withPad: " ", startingAt: 0)) \(entry.builtIn ? "built in" : "saved   ")  \(text)")
      }
    }
  case "show":
    let name = try needName()
    guard let options = Presets.load(name) else { throw RollingError("no preset named \(name)") }
    print(try json(options))
  case "save":
    let name = try needName()
    var base = RenderOptions()
    if let from = args.flags["from"] {
      let dir = try Library.find(from)
      base = layered(RenderOptions(), session: try Session.load(dir))
    } else if let other = args.flags["base"] {
      guard let options = Presets.load(other) else { throw RollingError("no preset named \(other)") }
      base = options
    }
    let saved = try Presets.save(name, try given().over(base))
    print("saved preset \(saved) to \(Presets.url(saved).path)")
  case "set":
    let name = try needName()
    let saved = try Presets.save(name, try given().over(Presets.load(name)))
    print("saved preset \(saved) to \(Presets.url(saved).path)")
  case "delete":
    let name = try needName()
    try Presets.delete(name)
    print(Presets.exists(name) ? "deleted the saved \(Presets.slug(name)); the built-in one is back" : "deleted preset \(Presets.slug(name))")
  case "apply":
    let name = try needName()
    guard let look = Presets.load(name) else { throw RollingError("no preset named \(name)") }
    let dirs = words.dropFirst(2)
    guard !dirs.isEmpty else { throw RollingError("preset apply needs a recording folder") }
    for dir in try dirs.map({ try Library.find($0) }) {
      var session = try Session.load(dir)
      // The preset takes over what it sets; the recording keeps the rest.
      var own = (session.render ?? RenderOptions()).dropping(look)
      own.preset = Presets.slug(name)
      session.render = own
      try session.save(dir)
      print("\(dir.lastPathComponent) now uses \(Presets.slug(name))")
    }
  default:
    throw RollingError("preset takes list, show, save, set, delete or apply, not \(action)")
  }
}

func shader(_ args: Args) throws {
  let words = Array(args.positional.dropFirst())
  let action = words.first ?? "list"
  let name = words.dropFirst().first
  func needName() throws -> String {
    guard let name else { throw RollingError("shader \(action) needs a name") }
    return name
  }
  switch action {
  case "list":
    let all = Shaders.all()
    if args.switches.contains("json") {
      let list: [[String: Any]] = all.map {
        ["name": $0.name, "builtIn": $0.builtIn, "path": $0.url?.path ?? NSNull(), "summary": $0.summary, "background": "shader:\($0.name)"]
      }
      try printJSON(list)
    } else {
      for entry in all {
        print("\(entry.name.padding(toLength: 12, withPad: " ", startingAt: 0)) \(entry.builtIn ? "built in" : "saved   ")  \(entry.summary)")
      }
      print("\nsaved in \((Shaders.folder.path as NSString).abbreviatingWithTildeInPath); use one with --background shader:NAME")
    }
  case "show":
    print(try Shaders.find(try needName()).source, terminator: "")
  case "new":
    let url = try Shaders.create(try needName(), from: args.flags["from"])
    print("wrote \(url.path)\ncheck it with `rolling shader check \(url.deletingPathExtension().lastPathComponent)`")
  case "check":
    let entry = try Shaders.find(try needName())
    let size = try args.size("size") ?? CGSize(width: 1920, height: 1080)
    let took = try Shaders.check(entry, size: size)
    print(String(format: "%@ compiles and draws a %d×%d frame in %.1f ms", entry.name, Int(size.width), Int(size.height), took * 1000))
    if let png = args.flags["png"] {
      let image = try Shaders.still(entry, size: size, time: try args.double("time") ?? 2)
      let url = URL(tilde: png)
      savePNG(image, to: url)
      print("saved a frame to \(url.path)")
    }
  case "folder":
    try FileManager.default.createDirectory(at: Shaders.folder, withIntermediateDirectories: true)
    if name == "open" { NSWorkspace.shared.activateFileViewerSelecting([Shaders.folder]) }
    print(Shaders.folder.path)
  default:
    throw RollingError("shader takes list, show, new, check or folder, not \(action)")
  }
}

func render(_ dir: URL, options: RenderOptions) throws {
  let session = try Session.load(dir)
  _ = try Renderer(session: session, dir: dir, options: layered(options, session: session)).run()
}

/// Renders the one frame at `--frame` seconds to a PNG.
func renderFrame(_ dir: URL, args: Args) throws {
  let session = try Session.load(dir)
  var options = try args.renderOptions()
  let out = options.output.map { URL(fileURLWithPath: $0) } ?? dir.appendingPathComponent("frame.png")
  options.output = nil
  let renderer = try Renderer(session: session, dir: dir, options: layered(options, session: session))
  let image = try renderer.preview(at: try args.double("frame") ?? 0)
  savePNG(image, to: out)
  print(out.path)
}

func runScript(_ args: Args) async throws {
  // `rolling run -`, or a script piped in with no file named, reads stdin.
  let path = args.positional.dropFirst().first
  let script: Script
  let name: String
  if path == nil || path == "-" {
    guard path == "-" || isatty(STDIN_FILENO) == 0 else {
      throw RollingError("run needs a script: rolling run demo.json, or pipe one in, printf 'app Calculator\\nclick \"All Clear\"\\n' | rolling run -")
    }
    script = try Script.parse(FileHandle.standardInput.readDataToEndOfFile(), name: "stdin")
    name = script.members.map { $0.name ?? $0.app }.joined(separator: " + ")
  } else {
    let url = URL(fileURLWithPath: path!)
    script = try Script.load(url)
    name = url.deletingPathExtension().lastPathComponent
  }
  // --check reads the script and prints it as JSON, without recording.
  if args.switches.contains("check") {
    print(String(decoding: try prettyJSON(script), as: UTF8.self))
    return
  }
  try requirePermissions(input: true)
  await Recovery.recoverAll(in: Library.folder)
  let dir = try outputDir(args, name: name)
  var saved = script.render ?? RenderOptions()
  // A preset given here stays with the recording, for later renders.
  if let preset = try args.renderOptions().preset { saved.preset = preset }
  // A script ends itself, so only the time limit, the disk and the screen
  // stop it early.
  var limits = Limits.saved
  limits.idleSeconds = nil
  if let max = try args.double("max") {
    guard max > 0 else { throw RollingError("--max needs a positive number of seconds") }
    limits.maxSeconds = max
  }
  let first = script.members[0]
  let options = Capture.Options(
    app: first.app, title: first.window,
    size: script.size.flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil } ?? first.cgSize,
    origin: first.origin, apps: script.members,
    layout: script.layout.flatMap(Layout.init) ?? .standard(for: script.members.count), gap: script.gap ?? 32,
    fps: script.fps ?? 60, codec: Recorder.Codec(rawValue: script.codec ?? "hevc") ?? .hevc,
    mode: try captureMode(script.capture, display: script.display), display: script.display,
    hidpi: script.hidpi ?? args.switches.contains("hidpi"),
    sound: script.sound ?? args.switches.contains("sound"),
    soundFrom: script.soundFrom ?? args.soundFrom, listen: false, limits: limits, render: saved)
  // Speech is made first, so the recording never waits on it.
  let speech = try await Runner.narrate(script)
  let life = try Lifecycle(dir: dir)
  defer { life.end() }
  let signal = StopSignal()
  stopOnSignals { signal.fire($0) }
  let capture = try await begin(options, dir: dir, life: life)
  // Ctrl-C, `rolling stop` or a limit stop the script before its next step.
  Task.detached { capture.requestStop(await signal.wait()) }
  capture.watch { why in tell("rolling: stopping: \(why)\n") }
  print("recording \(describe(capture)) into \(dir.path)")
  var failure: Error?
  do {
    try Runner(script: script, capture: capture, speech: speech).play()
  } catch {
    failure = error
  }
  try life.move(to: .stopping, reason: capture.stopReason ?? failure.map { "\($0)" } ?? "the script ended")
  try await save(capture, render: saved, life: life)
  if let failure {
    try life.move(to: .done, error: "\(failure)")
    throw failure
  }
  try finish(dir, args: args, life: life)
}

func record(_ args: Args) async throws {
  // --apps "Terminal,Safari" records several together.
  let apps = (args.flags["apps"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  // A whole display needs no app: it's whatever is on the screen.
  let mode = try captureMode(args.flags["capture"], display: args.flags["display"])
  guard let app = args.flags["app"] ?? apps.first ?? (mode == .display ? "" : nil) else {
    throw RollingError("record needs --app, or --apps A,B, or --capture display for the whole screen")
  }
  if args.flags["app"] != nil, !apps.isEmpty { throw RollingError("record takes --app or --apps, not both; list them all in --apps") }
  guard let layout = args.flags["layout"].map(Layout.init) ?? .standard(for: apps.count) else { throw RollingError("--layout is row, column, grid or free") }
  try requirePermissions(input: false)
  let limits = try limits(args)
  await Recovery.recoverAll(in: Library.folder)
  let dir = try outputDir(args, name: apps.count > 1 ? apps.joined(separator: " + ") : app.isEmpty ? "screen" : app)
  // Someone else drove it, so cut their pauses and zoom on what they did.
  // Not on a whole screen: something there may be playing with no one
  // touching it, a video or a build, and that is the point of recording it.
  // A preset given here stays with the recording, for later renders.
  let defaults = RenderOptions(autoZoom: true, cutIdle: mode == .display ? nil : 1.5, preset: try args.renderOptions().preset)
  let options = Capture.Options(
    app: app, title: args.flags["window"], size: try args.size("size"), origin: nil,
    apps: apps.count > 1 ? apps.map { AppSpec(app: $0) } : nil, layout: layout, gap: try args.double("gap") ?? 32,
    fps: Int(try args.double("fps") ?? 60), codec: Recorder.Codec(rawValue: args.flags["codec"] ?? "hevc") ?? .hevc,
    mode: mode, display: args.flags["display"], hidpi: args.switches.contains("hidpi"), sound: args.switches.contains("sound"),
    soundFrom: args.soundFrom,
    listen: true, limits: limits, render: defaults)
  let life = try Lifecycle(dir: dir)
  defer { life.end() }
  // Taken before starting, so a stop asked for while the app opens counts.
  let signal = StopSignal()
  stopOnSignals { signal.fire($0) }
  let capture = try await begin(options, dir: dir, life: life)
  capture.watch { why in signal.fire(why) }
  if let seconds = try args.double("for") {
    DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { signal.fire("stopped") }
  }
  if options.hidpi {
    tell("rolling: the window is on a hidden 2x display while it records, out of sight; it comes back when recording stops\n")
  }
  let idle = limits.idleSeconds.map { ", or after \(Limits.minutes($0)) with nothing happening" } ?? ""
  print("recording \(describe(capture)) into \(dir.path); stop with `rolling stop` or Ctrl-C (it stops by itself at \(Limits.minutes(limits.maxSeconds))\(idle))")
  let why = await signal.wait()
  if why != "stopped" { tell("rolling: stopping: \(why)\n") }
  try life.move(to: .stopping, reason: why)
  try await save(capture, render: defaults, life: life)
  try finish(dir, args: args, life: life)
}

/// `window` (default), `app` or `display`; several apps record a shared
/// region unless it's `display`. Naming a display means `display`.
private func captureMode(_ name: String?, display: String?) throws -> Recorder.Mode {
  guard let name else { return display == nil ? .window : .display }
  guard let mode = Recorder.Mode(rawValue: name), mode != .apps else { throw RollingError("capture is window, app or display, not \(name)") }
  if display != nil, mode != .display { throw RollingError("--display goes with --capture display, not \(name)") }
  return mode
}

/// What a recording is of, for messages: an app and its window's title,
/// several apps, or a display.
private func describe(_ capture: Capture) -> String {
  if let display = capture.display { return "all of \(display)" + (capture.members.isEmpty ? "" : " (\(capture.name))") }
  if capture.members.count > 1 { return capture.name + " together" }
  return "\(capture.name) “\(capture.members[0].window.title ?? "")”"
}

/// `starting` to `recording`, or to `failed` when the capture can't start.
private func begin(_ options: Capture.Options, dir: URL, life: Lifecycle) async throws -> Capture {
  do {
    let capture = try await Capture.begin(options, into: dir)
    try life.move(to: .recording, app: capture.name)
    return capture
  } catch {
    life.fail(error)
    throw error
  }
}

/// `stopping` to `saved`, or to `failed` when nothing could be kept.
private func save(_ capture: Capture, render: RenderOptions?, life: Lifecycle) async throws {
  do {
    _ = try await capture.finish(render: render)
    try life.move(to: .saved)
  } catch {
    life.fail(error)
    throw error
  }
  // The recording is safe; Ctrl-C now stops only the render.
  for sig in [SIGINT, SIGTERM, SIGHUP] { Darwin.signal(sig, SIG_DFL) }
}

/// `saved` to `done`, through `rendering` unless `--no-render`.
private func finish(_ dir: URL, args: Args, life: Lifecycle) throws {
  guard !args.switches.contains("no-render") else {
    try life.move(to: .done)
    return
  }
  try life.move(to: .rendering)
  do {
    let session = try Session.load(dir)
    _ = try Renderer(session: session, dir: dir, options: layered(try args.renderOptions(), session: session)).run { done in
      life.progress(done)
      tell(String(format: "\rrendering %3.0f%%", done * 100))
    }
    tell("\r")
    try life.move(to: .done)
  } catch {
    life.fail(error)
    throw error
  }
}

func stop() throws {
  var last = try Current.load()
  if last.phase.stoppable {
    kill(last.pid, SIGINT)
  } else {
    tell("rolling: already \(last.phase.rawValue); waiting for it to finish\n")
  }
  // Saving is quick; the render after it runs about as long as the video.
  let deadline = Date().addingTimeInterval(4 * 3600)
  while isRolling(last.pid), Date() < deadline {
    if let now = Current.read(), now.pid == last.pid { last = now }
    pause(0.1)
  }
  if last.phase == .failed { throw RollingError(last.error ?? "the recording failed") }
  if let error = last.error { tell("rolling: the recording is saved, but its render failed: \(error)\n") }
  let video = URL(fileURLWithPath: last.dir).appendingPathComponent("demo.mp4")
  print(FileManager.default.fileExists(atPath: video.path) ? video.path : last.dir)
}

/// `rolling status`: what is recording and where it is in its life, when it
/// stops by itself, and the space left.
func status(_ args: Args) throws {
  var out: [String: Any] = ["recording": false]
  let live = LiveStatus.now()
  if let live {
    out["recording"] = live.running
    out["phase"] = live.current.phase.rawValue
    out["dir"] = live.current.dir
    out["pid"] = live.current.pid
    out["since"] = ISO8601DateFormatter().string(from: live.current.since)
    out["bytes"] = live.bytes
    out["app"] = live.app ?? NSNull()
    out["seconds"] = live.seconds ?? NSNull()
    out["maxSeconds"] = live.limits?.maxSeconds ?? NSNull()
    out["idleStopSeconds"] = live.limits?.idleSeconds ?? NSNull()
    out["reason"] = live.current.reason ?? NSNull()
    out["error"] = live.current.error ?? NSNull()
    out["progress"] = live.current.progress ?? NSNull()
  }
  let folder = Library.folder
  let free = Disk.free(folder)
  let limits = Limits.saved
  out["folder"] = folder.path
  out["freeBytes"] = free ?? NSNull()
  out["neededToStartBytes"] = limits.toStart
  let items = Library.list(folder)
  out["recordings"] = items.count
  out["recordingsBytes"] = items.reduce(Int64(0)) { $0 + $1.bytes }
  let interrupted = Recovery.interrupted(in: folder).map(\.lastPathComponent)
  out["interrupted"] = interrupted
  if args.switches.contains("json") {
    try printJSON(out)
    return
  }
  print(live?.line ?? "not recording")
  print("\(folder.path): \(items.count) recording\(items.count == 1 ? "" : "s"), \(Disk.size(out["recordingsBytes"] as? Int64 ?? 0)); \(free.map(Disk.size) ?? "unknown") free")
  if let free, free < limits.toStart { print("too little space to start a recording (\(Disk.size(limits.toStart)) needed)") }
  if !interrupted.isEmpty { print("cut off, not yet recovered: \(interrupted.joined(separator: ", ")); `rolling recover` puts them back") }
}

/// `rolling settings`: shows or changes when live recordings stop by
/// themselves (the same settings as the studio's Settings window).
func settings(_ args: Args) throws {
  let words = Array(args.positional.dropFirst())
  var settings = RecordingSettings.load()
  switch words.first {
  case nil:
    break
  case "set":
    guard words.count == 3 else { throw RollingError("settings set takes a name and a value: max-length MINUTES, idle-stop MINUTES, lock-stop on|off, keep-free GB") }
    let value = words[2]
    func number() throws -> Double {
      guard let n = Double(value.replacingOccurrences(of: "min", with: "").replacingOccurrences(of: "gb", with: "", options: .caseInsensitive)) else {
        throw RollingError("\(words[1]) needs a number, not \(value)")
      }
      return n
    }
    switch words[1] {
    case "max-length": settings.maxMinutes = try number()
    case "idle-stop": settings.idleMinutes = try number()
    case "lock-stop":
      guard ["on", "off"].contains(value) else { throw RollingError("lock-stop takes on or off") }
      settings.stopWhenLocked = value == "on"
    case "keep-free": settings.keepFreeGB = try number()
    default: throw RollingError("no setting named \(words[1]); they are max-length, idle-stop, lock-stop and keep-free")
    }
    try settings.save()
  case "reset":
    settings = RecordingSettings()
    try settings.save()
  case let other?:
    throw RollingError("settings takes set or reset, not \(other)")
  }
  if args.switches.contains("json") {
    let out: [String: Any] = [
      "maxLengthMinutes": settings.max, "idleStopMinutes": settings.idle, "lockStop": settings.locked, "keepFreeGB": settings.keepFree,
    ]
    try printJSON(out)
    return
  }
  print("max-length  \(Limits.minutes(settings.max * 60))   the longest a recording runs")
  print("idle-stop   \(settings.idle > 0 ? Limits.minutes(settings.idle * 60) : "never")   stop when nothing happens this long")
  print("lock-stop   \(settings.locked ? "on" : "off")   stop when the screen stays locked 30 s")
  print("keep-free   \(String(format: "%g", settings.keepFree)) GB   always left free on the disk")
}

func recover(_ args: Args) async throws {
  if let name = args.positional.dropFirst().first {
    let byName = Library.folder.appendingPathComponent(name)
    let dir = FileManager.default.fileExists(atPath: byName.path) ? byName : URL(tilde: name)
    let session = try await Recovery.recover(dir.standardizedFileURL)
    print(String(format: "recovered %@: %.1f s", dir.lastPathComponent, session.duration))
    return
  }
  let dirs = Recovery.interrupted(in: Library.folder)
  if dirs.isEmpty { print("nothing to recover in \(Library.folder.path)") }
  await Recovery.recoverAll(in: Library.folder)
}

func mark(_ args: Args) async throws {
  let dir: String
  if let given = args.flags["dir"] {
    dir = given
  } else {
    let current = try Current.load()
    guard current.phase == .recording else { throw RollingError("the recording is \(current.phase.rawValue); marks only count while it records") }
    dir = current.dir
  }
  // One mark at a time, the marks file held while one is made: a narration
  // line reads the lines before it to queue after them, and two sent at
  // once would both find none.
  let url = URL(fileURLWithPath: dir).appendingPathComponent("marks.jsonl")
  let fd = open(url.path, O_RDWR | O_CREAT | O_APPEND, 0o644)
  guard fd >= 0 else { throw RollingError("can't open \(url.path): \(String(cString: strerror(errno)))") }
  defer { close(fd) }
  flock(fd, LOCK_EX)
  let kind = args.positional.dropFirst().first ?? "zoom"
  var event: Event
  switch kind {
  case "zoom":
    let x = try args.double("x")
    let y = try args.double("y")
    let track = args.switches.contains("track")
    if track, x == nil || y == nil { throw RollingError("mark zoom --track needs --x and --y: the point on what to follow") }
    event = Event(
      t: hostNow(), kind: .zoom, x: x, y: y, scale: try args.double("scale") ?? 1.8, duration: try args.double("for") ?? 2.5,
      follow: !track && x == nil, track: track ? true : nil, box: try args.double("box"), time: try args.double("time"),
      curve: try Curve.named(args.flags["curve"])?.rawValue)
  case "marker":
    event = Event(t: hostNow(), kind: .marker, text: args.positional.dropFirst(2).first ?? "mark")
  case "say":
    // Said from when this ran (making the speech takes a moment), or a
    // breath after the line marked before it ends: one voice at a time.
    let asked = hostNow()
    let text = args.positional.dropFirst(2).joined(separator: " ")
    guard !text.isEmpty else { throw RollingError("mark say needs the text to say") }
    let marks = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    let speaking = marks.split(separator: "\n").compactMap { try? JSONDecoder().decode(Event.self, from: Data($0.utf8)) }
      .filter { $0.kind == .say }.map { $0.t + ($0.duration ?? 0) + Voice.tail }.max() ?? 0
    event = try await narration(text, at: max(asked, speaking), args: args, into: URL(fileURLWithPath: dir))
  default:
    throw RollingError("mark takes zoom, marker or say, not \(kind)")
  }
  var line = try JSONEncoder().encode(event)
  line.append(0x0A)
  let wrote = line.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
  guard wrote == line.count else { throw RollingError("can't write \(url.path): \(String(cString: strerror(errno)))") }
}

/// `rolling track NAME --at T --x X --y Y`: adds a zoom to a recording that
/// follows whatever is at X,Y (window points) at T seconds as it moves.
func trackZoom(_ args: Args) throws {
  guard let name = args.positional.dropFirst().first else { throw RollingError("track needs a recording") }
  let dir = try Library.find(name)
  var session = try Session.load(dir)
  if args.switches.contains("clear") {
    let before = session.events.count
    session.events.removeAll { $0.kind == .zoom && $0.track == true }
    try session.save(dir)
    print("removed \(before - session.events.count) tracking zoom\(before - session.events.count == 1 ? "" : "s") from \(dir.lastPathComponent)")
    return
  }
  guard let at = try args.double("at"), let x = try args.double("x"), let y = try args.double("y") else {
    throw RollingError("track needs --at SECONDS --x X --y Y (window points), or --clear")
  }
  guard at >= 0, at < session.duration else { throw RollingError(String(format: "--at has to be within the recording, 0 to %.1f s", session.duration)) }
  guard x >= 0, y >= 0, x <= session.width, y <= session.height else {
    throw RollingError("--x and --y have to be inside the window, 0,0 to \(Int(session.width)),\(Int(session.height))")
  }
  let length = min(try args.double("for") ?? 6, session.duration - at)
  let zoom = Event(
    t: at, kind: .zoom, x: x, y: y, scale: try args.double("scale") ?? 2.2, duration: length, follow: false, track: true,
    box: try args.double("box"), time: try args.double("time"), curve: try Curve.named(args.flags["curve"])?.rawValue)
  session.events.append(zoom)
  session.events.sort { $0.t < $1.t }
  try session.save(dir)
  print(String(format: "%@ follows what's at %.0f,%.0f from %.1f s for %.1f s; render it to see", dir.lastPathComponent, x, y, at, length))
}

func listWindows() async throws {
  try requirePermissions(input: false)
  let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
  for w in content.windows where w.windowLayer == 0 && w.frame.width >= 80 && w.frame.height >= 60 {
    let app = w.owningApplication?.applicationName ?? "?"
    print("\(app) — “\(w.title ?? "")”  \(Int(w.frame.width))x\(Int(w.frame.height))  [\(w.owningApplication?.bundleIdentifier ?? "")]")
  }
}

/// `rolling displays`: the displays `--display` takes, numbered.
func listDisplays() async throws {
  try requirePermissions(input: false)
  for (i, d) in Displays.ordered(try await SCShareableContent.current.displays).enumerated() {
    let scale = Displays.screen(d.displayID)?.backingScaleFactor ?? 1
    print("\(i + 1)  \(Displays.name(d.displayID))  \(d.width)x\(d.height) points at \(String(format: "%g", scale))x\(i == 0 ? "  (main)" : "")")
  }
}

func listElements(_ args: Args) async throws {
  guard let name = args.flags["app"] ?? args.positional.dropFirst().first else { throw RollingError("elements needs --app") }
  // Reading the tree needs Accessibility only, not Screen Recording.
  guard AX.isTrusted(prompt: true) else {
    throw RollingError("Accessibility is off for the app running rolling; turn it on in System Settings › Privacy & Security, then run again")
  }
  guard let app = Apps.running(name) else { throw RollingError("\(name) isn't running") }
  let title = args.flags["window"]
  guard let window = await AX.window(app, title: title), let frame = AX.frame(window) else {
    throw RollingError("no window of \(app.localizedName ?? name)\(title.map { " titled \"\($0)\"" } ?? "") is on screen")
  }
  for line in AX.describe(window, origin: frame.origin) { print(line) }
}

func check() {
  let screen = CGPreflightScreenCaptureAccess()
  let ax = AX.isTrusted(prompt: false)
  print("Screen Recording: \(screen ? "on" : "off")")
  print("Accessibility:    \(ax ? "on" : "off")")
  if !screen { CGRequestScreenCaptureAccess() }
  if !ax { _ = AX.isTrusted(prompt: true) }
  if !screen || !ax { print("Turn them on for the app running rolling (your terminal or agent host) in System Settings › Privacy & Security.") }
}

/// Run through a symlink (Homebrew's `binary`, or one made by hand), the
/// binary wouldn't find the app around it: no version, no skill, no fonts.
/// So it starts again from where the link points, with the same arguments.
func reexecIfLinked() {
  guard let path = Bundle.main.executablePath else { return }
  let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
  guard real != path, real.contains(".app/Contents/MacOS/") else { return }
  var argv: [UnsafeMutablePointer<CChar>?] = CommandLine.arguments.map { strdup($0) }
  argv.append(nil)
  execv(real, argv)
}

@main
struct Main {
  static func main() async {
    reexecIfLinked()
    // Finder may pass a process serial number; nothing else comes from a Dock launch.
    let raw = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-psn_") }
    // Opened from Finder, the Dock or `open` (launchd starts it), it's the
    // studio; typed in a terminal with nothing after it, it's the overview.
    if raw.isEmpty, Bundle.main.bundleURL.pathExtension == "app", getppid() == 1 {
      // Not before the welcome: the save folder is in Documents by default,
      // and opening it there makes macOS ask, which the welcome explains first.
      if Library.config().onboarded == true { await Recovery.recoverAll(in: Library.folder) }
      await Studio.open(nil)
      exit(0)
    }
    let args = Args(Array(raw))
    // AppKit's connection to the window server is most of a launch's time
    // (a few hundred milliseconds), so only the commands that put something
    // on screen, or look at what's there, make it. `status`, `list`, `mark`
    // and the rest answer at once. (The studio and the 2x display's helper
    // make their own.)
    let onScreen: Set<String> = ["run", "record", "windows", "displays", "elements", "check"]
    if let command = args.positional.first, onScreen.contains(command), !args.switches.contains("check") {
      // Run from inside Rolling.app, AppKit would show the command as a second
      // Rolling in the Dock and the menu bar for as long as it ran. It has no
      // window of its own, so it runs in the background, as a helper does.
      NSApplication.shared.setActivationPolicy(.accessory)
    }
    Disk.ignoring = args.switches.contains("ignore-space")
    if args.switches.contains("help") {
      print(args.positional.first.flatMap { Help.topic($0) } ?? Help.overview)
      exit(0)
    }
    do {
      switch args.positional.first {
      case "run": try await runScript(args)
      // The helper that keeps a hidden 2x display for `--hidpi`.
      case "_display": HiDPIDisplay.serve(args.positional.dropFirst().first)
      case "record": try await record(args)
      case "stop": try stop()
      case "status": try status(args)
      case "settings": try settings(args)
      case "track": try trackZoom(args)
      case "recover": try await recover(args)
      case "mark": try await mark(args)
      case "say": try await sayCommand(args)
      case "sync": try syncCommand(args)
      case "render" where args.switches.contains("save-defaults"):
        try Defaults.save(try args.renderOptions().over(Defaults.load()))
        print("saved defaults to \(Defaults.url.path)")
      case "render":
        let given = args.positional.dropFirst().first
        let dir = try given.map { try Library.find($0) } ?? URL(fileURLWithPath: try Current.load().dir)
        if args.flags["frame"] != nil {
          try renderFrame(dir, args: args)
        } else {
          try render(dir, options: try args.renderOptions())
        }
      case "preset", "presets": try preset(args)
      case "shader", "shaders": try shader(args)
      case "list", "ls":
        await Recovery.recoverAll(in: args.flags["folder"].map { URL(tilde: $0) } ?? Library.folder)
        try listRecordings(args)
      case "rename", "mv": try renameRecording(args)
      case "delete", "rm": try deleteRecordings(args)
      case "folder": try folder(args)
      case "studio":
        let start = args.positional.dropFirst().first.map { URL(fileURLWithPath: $0) }
        // From a terminal, the studio is Rolling.app's: hand over to it, the
        // running one if it's open, so there is one studio and it outlives
        // the terminal. A build outside an app bundle opens its own, as does
        // the app itself when macOS launched it with these arguments (handing
        // over to itself would only quit).
        if Bundle.main.bundleURL.pathExtension == "app", getppid() != 1 {
          try await Studio.handOff(start, app: Bundle.main.bundleURL)
        } else {
          Studio.open(start)
        }
      case "windows": try await listWindows()
      case "displays": try await listDisplays()
      case "elements": try await listElements(args)
      case "check": check()
      case "voice", "voices": try await voiceCommand(args)
      case "help": Help.command(args)
      case "version": print(Help.version)
      case "install-cli": try Install.installCLICommand(args)
      case "uninstall-cli": try Install.uninstallCLICommand(args)
      case "skill", "skills": try Install.skillCommand(args)
      case nil where args.switches.contains("version"): print(Help.version)
      case nil:
        print(Help.overview)
      default:
        tell("rolling: no command \(args.positional[0]); `rolling help` lists them\n")
        exit(64)
      }
    } catch let error as UsageError {
      tell("\(error)\n")
      exit(64)
    } catch {
      tell("rolling: \(error)\n")
      exit(1)
    }
    exit(0)
  }
}
