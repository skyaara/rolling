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
    rolling \(version): record any Mac app's real window, or the whole screen, as a
    polished demo video, driven by a script, by you, or by an agent.

      rolling check                   the two permissions it records with
      rolling elements --app NAME     what can be clicked in the app, by label
      rolling run demo.json           play a script, record it, render demo.mp4
      ... | rolling run -             the same, a text script piped in (rolling help text)
      rolling record --app NAME       record while you or an agent drive it; rolling stop
      rolling record --capture display  the whole screen instead of one window
      rolling render NAME [options]   render a recording again with a new look
      rolling list                    recordings, newest first (--json)
      rolling studio                  open the studio window

    HELP: rolling help <topic>
      scripts      the script format: steps, targets, narration (start here)
      text         the same scripts as plain text, one step a line, to pipe in
      apps         several apps in one video, and steps at the same time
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
      app             name or bundle id; apps for several at once (rolling help apps)
      window          part of the window's title, when the app has several
      size [w, h]     window size in points, centred on screen; position [x, y]
      capture         window (default); app, which also shows menus and popovers;
                      or display, the whole screen the app is on (display 2 picks
                      another: rolling displays numbers them)
      sound           true records what the app plays, into the video (off)
      soundFrom       ["Spotify"] records those apps' sound instead
      hidpi           true records the window on a hidden 2x display: sharp on a 1x screen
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
      {"wait": T, "gone": true}                      waits until it's gone (a spinner, "Loading")
      {"wait": T, "value": "Done"}                   waits until its value or title says Done
      {"marker": "chapter 2"}                        names a moment
      {"say": "Text", "voice": "af_heart", "pace": 1, "overlap": false}
                                                     narrates with captions; waits until said
                                                     unless overlap is true
      {"say": "Text", "caption": "top"}              puts this line's caption at the top:
                                                     below, above, bottom, top, or X,Y
      "duration" on a move, click, drag or scroll sets how long it takes, and
      "curve" how it eases. A zoom takes "time" (0.35 s) and "curve" for the
      camera's moves in, across and out.
      Curves: snap (the camera's default: off at once, eased in to land),
      smooth, ease-in, ease-out, linear, natural (the cursor's default, a
      person's reach), spring, cut (no move).

    TARGETS (T)
      "Save"                                  an element by its label
      {"text": "Save", "role": "button", "index": 0}   or by role, and which match
      {"id": "saveButton"}                    or by its accessibility identifier
      {"x": 120, "y": 48}                     a point in window points from the top-left
      "cursor"                                wherever the mouse is
      dx/dy nudge from an element's centre. rolling elements --app NAME lists the
      labels and positions. Apps without accessibility (games, canvases) need x/y.

    TIPS
      Pause after anything that animates; wait for anything that loads (for it
      to appear, be gone, or show a value) rather than guess. Use say steps with overlap to
      talk while things happen. Look at a frame of the result
      (rolling render NAME --frame 3 --output f.png), fix the script, run again.
    """

  static let text = """
    TEXT SCRIPTS (rolling run demo.roll, or ... | rolling run -)
      The same script as plain text, one step a line, so it's easy to write by
      hand, print from a shell loop or another program, and pipe in. It becomes
      the JSON a .json script holds: rolling run demo.roll --check prints it.

      app Calculator
      size 460x820
      render background=grape autoZoom

      say "Watch this calculator." overlap
      click "All Clear"
      click 1 role=button
      zoom 1.7 duration=3
      type "34\\n"
      pause 1.5

      { echo "app Calculator"; for n in 1 2 3; do echo "click $n role=button"; done; } | rolling run -

    WORDS
      A line is a command, then its values and name=value options. "..." holds
      spaces and \\n, \\t escapes; '...' holds anything as written. Without quotes
      the rest of the line is one text (say Hello there), and \\n still works.
      # starts a comment (alone, or after a space). Names ignore case and
      dashes: cut-idle, cutIdle. A line in braces is a step written as JSON.

    SETUP (any of the top-level keys in rolling help scripts)
      app Calculator                       one app; again for several:
      app Zed window=style.css size=660x780   (name=, position= too)
      apps Terminal Safari                 several, by name
      size 1280x800   position 0,0   layout row   gap 28   voice af_heart
      hidpi   sound   soundFrom Music, Spotify   preroll 0.8   seed 7   ...
      capture display   display 2          the whole screen the app is on (or another)
      render background=grape cut-idle=2.5 autoZoom   (rolling help render)

    STEPS
      pause 1.5                            (wait 1.5 too)
      move T   click T   doubleclick T   rightclick T   wait T timeout=10
      wait gone "Loading"                  until nothing matches it
      wait "Status" value=Done             until its value or title says Done
      type "hello\\n" cps=14                key cmd+shift+k
      scroll 400 at=T   scroll dx=200      drag T T   (or from=T to=T)
      zoom 2 at=T duration=3 follow track box=80 time=0.35 curve=snap
      zoom out                             marker "chapter 2"
      say "Text" overlap voice=af_heart pace=1.1   (overlap needs the text quoted)
      say "Text" caption=top               this line's caption at the top (or 0.5,0.2)
      in Safari                            this step and the ones after act in Safari
      duration= and curve= on a move, click, drag or scroll; in=APP on any step.

    TARGETS (T)
      Save  or  "Save as"                  a label
      "1" role=button index=0 id=saveButton dx=4 dy=-2   by role, which match, id
      240 300  or  240,300  or  x=240 y=300    a point in window points
      cursor                               wherever the mouse is
      at=, from= and to= take "Label", 240,300 or cursor.

    STEPS AT THE SAME TIME
      together
        in Terminal
        type "npm run dev\\n"
      and
        in Safari
        click Reload
      end
    """

  static let apps = """
    SEVERAL APPS AT ONCE
      "apps": ["Terminal", "Safari"] in place of "app" records them together, live:
      a command in one and what it does in the other, in the same frame. Their
      windows are placed side by side, and the region of the screen holding them
      all is recorded; each window keeps its own corners and shadow.
      apps            names, or {"app", "window", "size", "position", "name"}
      layout          row (default for 2-3), column, grid (default for 4+: rows and
                      columns, as square as they go), or free (where they are, or at
                      position). Windows that keep their own size (Calculator, a wide
                      Activity Monitor) are laid out again as they came out.
      gap 32          points between them; size [w, h] is the whole row, column or grid
      {"in": "Safari"} on a step: it and the steps after it act there (the first
                      app until one says). Labels are looked up in that app, x/y
                      are its window's points, and type and key bring it to the front.
      All the windows must be on the Space in front: only that one is drawn.

    STEPS AT THE SAME TIME
      {"together": [[steps], [steps], ...]} runs the lists at once, each with a
      cursor of its own drawn in the video: Terminal typing while another cursor
      clicks in Calculator. Each list acts in the app its steps' "in" names (the
      current one until then). Inside, steps can pause, move, click, type, press a
      key, wait or mark (no scroll, drag, zoom or say). Typing and keys go straight
      to each list's app; clicks take turns with the real mouse, a moment each,
      and bring their app forward. Some apps (Terminal) only take keys in front,
      so give the typing to one list and clicks to the others. Each extra
      cursor is drawn in its own colour; the first list's carries on as the
      video's cursor afterwards.

      {"together": [
        [{"in": "Grapher", "type": "y=sin(3x)cos(x)\n"}],
        [{"in": "Calculator", "click": "7"}, {"click": "Multiply"}, {"click": {"text": "6", "role": "button"}}]
      ]}

      {"apps": ["Terminal", "Safari"], "size": [1600, 900],
       "steps": [{"in": "Terminal", "type": "npm run dev\n"}, {"pause": 2},
                 {"in": "Safari", "key": "cmd+r"}, {"pause": 1.5}]}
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

  static let topics = ["scripts", "text", "apps", "commands", "render", "narration", "recordings", "presets", "shaders", "agents", "all"]

  /// The text for a topic, or nil when there's no such topic.
  static func topic(_ name: String) -> String? {
    let parts = Dictionary(sections().map { ($0.name, $0.text) }, uniquingKeysWith: { a, _ in a })
    switch name.lowercased() {
    case "scripts", "script": return scripts
    case "text", "roll", "pipe", "stdin": return text
    case "apps", "multi", "together", "layout": return apps
    case "commands", "command", "record", "run": return parts["USAGE"]
    case "render", "options", "looks": return parts["RENDER"]
    case "narration", "voice", "voices", "captions": return parts["NARRATION"]
    case "recordings", "folder": return parts["RECORDINGS"]
    case "presets", "preset": return parts["PRESETS"]
    case "shaders", "shader": return parts["SHADERS"]
    case "agents", "agent", "skill", "install-cli", "path": return parts["AGENTS"]
    case "all": return [usage, scripts, text, apps].joined(separator: "\n\n")
    default: return nil
    }
  }

  static func command(_ args: Args) {
    guard let name = args.positional.dropFirst().first else {
      print(overview)
      return
    }
    guard let text = topic(name) else {
      tell("rolling: no help topic \(name); try \(topics.joined(separator: ", "))\n")
      exit(64)
    }
    print(text)
  }
}
