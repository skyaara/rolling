import AVFoundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// `demorec studio`: a window for choosing how a recording looks, with a
/// live preview, then rendering it.
enum Studio {
  private static var delegate: AppDelegate?

  final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  }

  @MainActor static func open(_ dir: URL?) {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = AppDelegate()
    Self.delegate = delegate
    app.delegate = delegate
    app.mainMenu = menu()

    let model = StudioModel(start: dir)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1360, height: 840),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    window.title = "demorec studio"
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = NSColor(Kit.Palette.sidebar)
    window.contentViewController = NSHostingController(rootView: StudioView(model: model))
    window.setContentSize(NSSize(width: 1360, height: 840))
    window.contentMinSize = NSSize(width: 1000, height: 620)
    KitWindowChrome.install(on: window)
    window.center()
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    app.run()
  }

  private static func menu() -> NSMenu {
    let main = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "Quit demorec", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    let editItem = NSMenuItem()
    main.addItem(editItem)
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit
    let windowItem = NSMenuItem()
    main.addItem(windowItem)
    let window = NSMenu(title: "Window")
    window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
    let fullScreen = window.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
    fullScreen.keyEquivalentModifierMask = [.command, .control]
    windowItem.submenu = window
    NSApplication.shared.windowsMenu = window
    return main
  }
}

// MARK: Model

/// A recording in the list, read once when the folder is scanned.
struct RecordingInfo: Identifiable, Equatable {
  let url: URL
  let app: String
  let duration: Double
  var id: URL { url }
  var name: String { url.lastPathComponent }
}

/// Where playback is. Only the transport watches it, so playing doesn't
/// redraw the rest of the window.
@MainActor
final class Playhead: ObservableObject {
  @Published var time = 0.0
  @Published var duration = 0.0
  @Published var playing = false
}

@MainActor
final class StudioModel: ObservableObject {
  @Published var root: URL
  @Published private(set) var recordings: [RecordingInfo] = []
  @Published var selected: URL? { didSet { if selected != oldValue { load() } } }
  @Published var options = RenderOptions() { didSet { if options != oldValue { rebuild() } } }
  /// The size the video renders at.
  @Published private(set) var canvas = CGSize(width: 1920, height: 1080)
  @Published private(set) var progress: Double?
  @Published private(set) var output: URL?
  @Published private(set) var ready = false
  /// The options the video on disk was rendered with.
  @Published private(set) var renderedWith: RenderOptions?
  @Published var message: String?

  let playhead = Playhead()
  let live = LivePlayer()

  private var session: Session?
  private var cache: RenderCache?
  private let work = DispatchQueue(label: "demorec.studio", qos: .userInteractive)
  /// One renderer is built at a time; changes made meanwhile are folded into
  /// one more build when it finishes.
  private var building = false
  private var again = false
  private var liveTimeline: [Span] = []
  private var resumeAfterScrub = false

  init(start: URL?) {
    let fm = FileManager.default
    let isRecording = start.map { fm.fileExists(atPath: $0.appendingPathComponent("session.json").path) } ?? false
    root = isRecording ? start!.deletingLastPathComponent() : (start ?? Self.defaultRoot())
    live.onTime = { [weak self] t in
      guard let self else { return }
      self.playhead.time = min(t, self.playhead.duration)
    }
    live.onEnd = { [weak self] in self?.playhead.playing = false }
    // Look at the folder once the window is up: reading it can wait on a
    // macOS permission prompt, and the window shouldn't.
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.scan()
      self.selected = isRecording ? start!.standardizedFileURL : self.recordings.first?.url
    }
  }

  /// Where to look for recordings: the folder opened last, else
  /// `recordings` beside the working directory, else ~/Movies.
  private static func defaultRoot() -> URL {
    let fm = FileManager.default
    if let saved = UserDefaults.standard.string(forKey: "root"), fm.fileExists(atPath: saved) {
      return URL(fileURLWithPath: saved)
    }
    let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
    let recordings = cwd.appendingPathComponent("recordings")
    if cwd.path != "/", fm.fileExists(atPath: recordings.path) { return recordings }
    return fm.urls(for: .moviesDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory())
  }

  /// Folders under the root that hold a recording, newest first.
  func scan() {
    UserDefaults.standard.set(root.path, forKey: "root")
    let fm = FileManager.default
    let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
    recordings = items
      .filter { fm.fileExists(atPath: $0.appendingPathComponent("session.json").path) }
      .map(\.standardizedFileURL)
      .sorted { date($0) > date($1) }
      .compactMap { url in
        guard let session = try? Session.load(url) else { return nil }
        return RecordingInfo(url: url, app: session.app, duration: session.duration)
      }
  }

  func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Open"
    panel.message = "Choose a recording, or a folder of recordings"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    if FileManager.default.fileExists(atPath: url.appendingPathComponent("session.json").path) {
      root = url.deletingLastPathComponent()
      scan()
      selected = url.standardizedFileURL
    } else {
      root = url
      scan()
      selected = recordings.first?.url
    }
  }

  var current: RecordingInfo? { recordings.first { $0.url == selected } }

  private func load() {
    output = nil
    renderedWith = nil
    playhead.playing = false
    live.close()
    ready = false
    liveTimeline = []
    guard let dir = selected, let session = try? Session.load(dir) else {
      session = nil
      cache = nil
      return
    }
    self.session = session
    cache = RenderCache()
    let existing = dir.appendingPathComponent("demo.mp4")
    output = FileManager.default.fileExists(atPath: existing.path) ? existing : nil
    var start = (session.render ?? RenderOptions()).over(Defaults.load())
    start.output = nil
    playhead.time = min(playhead.time, session.duration)
    if start == options { rebuild() } else { options = start }
    // A video already there is taken to match the settings it opens with.
    if output != nil { renderedWith = options }
  }

  /// Builds a renderer for the current settings off the main thread and
  /// hands it to the stage, which draws with it from its next frame.
  private func rebuild() {
    guard let dir = selected, let session, let cache else { return }
    if building {
      again = true
      return
    }
    building = true
    let options = self.options
    let export = options.canvasSize(master: CGSize(width: session.width * session.scale, height: session.height * session.scale))
    canvas = export
    let live = Self.playback(options, canvas: export)
    let knownTimeline = liveTimeline
    work.async { [weak self] in
      let built = Result { () -> (Renderer, AVAsset?) in
        let renderer = try Renderer(session: session, dir: dir, options: live, cache: cache)
        try renderer.prepareLive()
        return (renderer, renderer.timeline == knownTimeline ? nil : try renderer.liveAsset())
      }
      DispatchQueue.main.async {
        guard let self else { return }
        self.building = false
        if self.selected == dir {
          switch built {
          case .success(let (renderer, asset)): self.show(renderer, asset: asset)
          case .failure(let error): self.message = error.localizedDescription
          }
        }
        if self.again {
          self.again = false
          self.rebuild()
        }
      }
    }
  }

  private func show(_ renderer: Renderer, asset: AVAsset?) {
    playhead.duration = renderer.duration
    if let asset {
      // A new timeline (pauses cut differently): a new item, same moment.
      liveTimeline = renderer.timeline
      playhead.time = min(playhead.time, renderer.duration)
      live.open(asset, renderer: renderer, at: playhead.time, playing: playhead.playing)
    } else {
      live.use(renderer)
    }
    ready = true
  }

  /// Playback draws at most 1920 pixels on the long side; the export keeps
  /// its own size.
  private static func playback(_ options: RenderOptions, canvas: CGSize) -> RenderOptions {
    var live = options
    let scale = min(1, 1920 / max(canvas.width, canvas.height))
    if scale < 1, Backgrounds.kind(options.background) != .none {
      live.width = Int((canvas.width * scale).rounded())
      live.height = Int((canvas.height * scale).rounded())
    }
    live.fps = min(options.fps ?? 60, 60)
    return live
  }

  func render() {
    guard let dir = selected, let session, progress == nil else { return }
    var options = self.options
    options.output = nil
    progress = 0
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      do {
        let renderer = try Renderer(session: session, dir: dir, options: options)
        let url = try renderer.run { value in
          DispatchQueue.main.async { self?.progress = value }
        }
        DispatchQueue.main.async {
          self?.progress = nil
          self?.renderedWith = options
          self?.output = url
          self?.message = nil
        }
      } catch {
        DispatchQueue.main.async {
          self?.progress = nil
          self?.message = "\(error)"
        }
      }
    }
  }

  // MARK: Playback

  /// Space, or a click on the stage.
  func togglePlay() {
    guard ready else { return }
    if playhead.playing {
      live.player.pause()
      playhead.playing = false
      return
    }
    if playhead.time >= playhead.duration - 0.05 { playhead.time = 0 }
    live.seek(to: playhead.time)
    playhead.playing = true
    live.player.play()
  }

  func seek(to time: Double) {
    playhead.time = time
    live.seek(to: time)
  }

  /// The timeline is being dragged: hold the video still until it's let go.
  func scrubbing(_ active: Bool) {
    if active {
      resumeAfterScrub = playhead.playing
      if playhead.playing {
        live.player.pause()
        playhead.playing = false
      }
    } else if resumeAfterScrub {
      resumeAfterScrub = false
      togglePlay()
    }
  }

  // MARK: Saving

  func saveDefaults() {
    do {
      try Defaults.save(options)
      message = "Saved as the default for every render"
    } catch {
      message = "\(error)"
    }
  }

  func saveToRecording() {
    guard let dir = selected, var session else { return }
    var options = self.options
    options.output = nil
    session.render = options
    do {
      try session.save(dir)
      self.session = session
      message = "Saved to this recording"
    } catch {
      message = "\(error)"
    }
  }

  func choosePicture() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.message = "Choose a background picture"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    options.background = url.path
  }

  // MARK: Bindings

  func value<T>(_ path: WritableKeyPath<RenderOptions, T?>, _ fallback: T) -> Binding<T> {
    Binding(get: { self.options[keyPath: path] ?? fallback }, set: { self.options[keyPath: path] = $0 })
  }

  enum Style: String, CaseIterable, Identifiable {
    case preset = "Preset", colors = "Custom gradient", picture = "Picture", wallpaper = "Desktop wallpaper", none = "None"
    var id: String { rawValue }
  }

  var style: Binding<Style> {
    Binding(
      get: {
        switch Backgrounds.kind(self.options.background) {
        case .none: return .none
        case .wallpaper: return .wallpaper
        case .image: return .picture
        case .preset: return .preset
        case .colors: return .colors
        }
      },
      set: { style in
        switch style {
        case .preset: self.options.background = "dark"
        case .colors: self.options.background = Array(self.colors.prefix(3)).joined(separator: ",")
        case .picture: self.choosePicture()
        case .wallpaper: self.options.background = "wallpaper"
        case .none: self.options.background = "none"
        }
      })
  }

  /// The gradient's colours, whichever way the background names them.
  var colors: [String] {
    switch Backgrounds.kind(options.background) {
    case .colors(let hexes): return hexes
    case .preset(let preset): return preset.look == .glow ? [preset.colors[1], preset.colors[0]] : preset.colors
    default: return ["#3f3f46", "#09090b"]
    }
  }

  func color(_ index: Int) -> Binding<Color> {
    Binding(
      get: {
        let hexes = self.colors
        return Color(cgColor: Backgrounds.cgColor(index < hexes.count ? hexes[index] : hexes.last ?? "#111111"))
      },
      set: { color in
        var hexes = self.colors
        while hexes.count <= index { hexes.append(hexes.last ?? "#111111") }
        hexes[index] = Self.hex(color)
        self.options.background = hexes.joined(separator: ",")
      })
  }

  var threeColors: Binding<Bool> {
    Binding(
      get: { self.colors.count >= 3 },
      set: { on in
        var hexes = self.colors
        if on, hexes.count < 3 { hexes.insert(hexes.first ?? "#444444", at: 1) }
        if !on, hexes.count >= 3 { hexes = [hexes.first!, hexes.last!] }
        self.options.background = hexes.joined(separator: ",")
      })
  }

  static func hex(_ color: Color) -> String {
    let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
    return String(format: "#%02x%02x%02x", Int((ns.redComponent * 255).rounded()), Int((ns.greenComponent * 255).rounded()), Int((ns.blueComponent * 255).rounded()))
  }

  /// Output resolution, by the short side; 0 lets demorec pick from the window.
  var resolution: Binding<Int> {
    Binding(
      get: { self.options.width == nil && self.options.height == nil ? 0 : Int(min(self.canvas.width, self.canvas.height)) },
      set: { short in
        if short == 0 {
          self.options.width = nil
          self.options.height = nil
          return
        }
        let parts = (self.options.aspect ?? "16:9").split(separator: ":").compactMap { Double($0) }
        let portrait = parts.count == 2 && parts[0] < parts[1]
        self.options.width = portrait ? short : nil
        self.options.height = portrait ? nil : short
      })
  }

  var customCorners: Binding<Bool> {
    Binding(get: { self.options.radius != nil }, set: { self.options.radius = $0 ? 14 : nil })
  }

  var status: (String, KitStatus.Tone) {
    if let message { return (message, .quiet) }
    if output == nil { return ("Not rendered yet", .quiet) }
    return renderedWith == options ? ("Rendered", .good) : ("Changed since the last render", .warning)
  }
}

// MARK: Views

struct StudioView: View {
  @ObservedObject var model: StudioModel

  var body: some View {
    HStack(spacing: 0) {
      Sidebar(model: model)
      KitRule(vertical: true)
      VStack(spacing: 0) {
        StageHeader(model: model)
        KitRule()
        ZStack {
          StageView(live: model.live)
          // Clicks land on SwiftUI, above the Metal view.
          Color.clear.contentShape(Rectangle()).onTapGesture { model.togglePlay() }
          if !model.ready {
            Text(model.selected == nil ? "Open a recording to start" : "Drawing…")
              .font(Kit.Font.value).foregroundStyle(Kit.Palette.subtle)
          }
        }
        KitRule()
        Transport(model: model, playhead: model.playhead)
      }
      .background(Kit.Palette.background)
      KitRule(vertical: true)
      InspectorPanel(model: model)
    }
    .background(Kit.Palette.sidebar)
    .ignoresSafeArea()
    .preferredColorScheme(.dark)
    .tint(Kit.Palette.primary)
    .frame(minWidth: 1000, minHeight: 620)
  }
}

struct Sidebar: View {
  @ObservedObject var model: StudioModel

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      KitBar {
        Spacer()
        HStack(spacing: 0) {
          KitIconButton(systemName: "arrow.clockwise", help: "Look again", size: 26, symbol: 11) { model.scan() }
          KitIconButton(systemName: "folder", help: "Open a folder", size: 26, symbol: 11) { model.chooseFolder() }
        }
      }
      .padding(.trailing, Kit.Space.s)
      .background(Kit.Palette.sidebar)
      KitRule()
      HStack {
        Text("RECORDINGS").font(Kit.Font.section).tracking(0.8).foregroundStyle(Kit.Palette.subtle)
        Spacer()
        Text("\(model.recordings.count)").font(Kit.Font.section).foregroundStyle(Kit.Palette.subtle)
      }
      .padding(.horizontal, Kit.Space.l)
      .frame(height: 32)
      KitRule()
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(model.recordings) { info in
            KitListRow(
              title: info.name, detail: String(format: "%@ · %.0fs", info.app, info.duration),
              selected: info.url == model.selected
            ) { model.selected = info.url }
            KitRule()
          }
        }
      }
      KitRule()
      KitFooter(spacing: Kit.Space.s) {
        Image(systemName: "folder").font(.system(size: 11)).foregroundStyle(Kit.Palette.subtle)
        Text(model.root.path)
          .font(Kit.Font.mono(10.5)).foregroundStyle(Kit.Palette.subtle)
          .lineLimit(1).truncationMode(.head)
          .frame(maxWidth: .infinity, alignment: .leading)
          .help(model.root.path)
      }
      .padding(.horizontal, Kit.Space.l)
      .background(Kit.Palette.sidebar)
    }
    .frame(width: Kit.Size.sidebar)
    .background(Kit.Palette.sidebar)
  }
}

struct StageHeader: View {
  @ObservedObject var model: StudioModel

  var body: some View {
    KitBar(fill: Kit.Palette.background) {
      HStack(alignment: .firstTextBaseline, spacing: Kit.Space.m) {
        Text(model.current?.name ?? "No recording").font(Kit.Font.title).foregroundStyle(Kit.Palette.foreground)
          .lineLimit(1).truncationMode(.middle)
        Text("\(Int(model.canvas.width))×\(Int(model.canvas.height))").font(Kit.Font.value).foregroundStyle(Kit.Palette.subtle)
          .fixedSize()
      }
      .layoutPriority(1)
      Spacer(minLength: Kit.Space.s)
      let status = model.status
      // Dropped before anything else when the stage is narrow.
      ViewThatFits(in: .horizontal) {
        KitStatus(text: status.0, tone: status.1).fixedSize()
        Color.clear.frame(width: 0, height: 0)
      }
      actions.fixedSize()
    }
    .padding(.leading, Kit.Space.xl)
    .padding(.trailing, Kit.Space.l)
    .background(Kit.Palette.background)
  }

  @ViewBuilder private var actions: some View {
    HStack(spacing: Kit.Space.l) {
      if let output = model.output {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
          .buttonStyle(KitButtonStyle(kind: .outline))
      }
      if let progress = model.progress {
        HStack(spacing: Kit.Space.m) {
          KitProgress(value: progress).frame(width: 120)
          Text("\(Int(progress * 100))%").font(Kit.Font.value).foregroundStyle(Kit.Palette.mutedForeground).frame(width: 34, alignment: .trailing)
        }
        .frame(minHeight: Kit.Size.control)
      } else {
        Button(model.output == nil ? "Render video" : "Render again") { model.render() }
          .buttonStyle(KitButtonStyle(kind: .primary))
          .keyboardShortcut("r")
          .disabled(model.selected == nil)
      }
    }
  }
}

/// Play, the timeline and the time. It watches only the playhead.
struct Transport: View {
  let model: StudioModel
  @ObservedObject var playhead: Playhead

  var body: some View {
    KitFooter(fill: Kit.Palette.background) {
      KitIconButton(
        systemName: playhead.playing ? "pause.fill" : "play.fill", help: "Play or pause (space)", size: 28, symbol: 11,
        bordered: true, shortcut: KeyboardShortcut(.space, modifiers: [])
      ) { model.togglePlay() }
      Text(clock(playhead.time)).font(Kit.Font.value).foregroundStyle(Kit.Palette.foreground).frame(width: 52, alignment: .leading)
      KitSlider(
        value: Binding(get: { playhead.time }, set: { model.seek(to: $0) }),
        range: 0...max(0.1, playhead.duration), onEditing: model.scrubbing)
      Text(clock(playhead.duration)).font(Kit.Font.value).foregroundStyle(Kit.Palette.subtle).frame(width: 52, alignment: .trailing)
    }
    .padding(.horizontal, Kit.Space.l)
    .background(Kit.Palette.background)
  }

  private func clock(_ seconds: Double) -> String {
    let s = max(0, seconds)
    return String(format: "%d:%04.1f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60))
  }
}

struct InspectorPanel: View {
  @ObservedObject var model: StudioModel

  var body: some View {
    VStack(spacing: 0) {
      KitBar {
        Text("LOOK").font(Kit.Font.section).tracking(0.8).foregroundStyle(Kit.Palette.subtle)
        Spacer()
      }
      .padding(.horizontal, Kit.Space.xl)
      .background(Kit.Palette.sidebar)
      KitRule()
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          background
          layout
          input
          camera
          outputSection
        }
      }
      KitRule()
      KitFooter(spacing: 0) {
        Button("Save as default") { model.saveDefaults() }
          .buttonStyle(KitButtonStyle(kind: .ghost, wide: true))
          .help("Every render starts from these settings")
        KitRule(vertical: true).frame(height: Kit.Size.control)
        Button("Save to recording") { model.saveToRecording() }
          .buttonStyle(KitButtonStyle(kind: .ghost, wide: true))
          .disabled(model.selected == nil)
          .help("Keep these settings with this recording only")
      }
      .padding(.horizontal, Kit.Space.s)
      .background(Kit.Palette.sidebar)
    }
    .frame(width: Kit.Size.panel)
    .background(Kit.Palette.sidebar)
  }

  private var background: some View {
    KitSection(title: "Background") {
      KitDropdown(selection: model.style, options: StudioModel.Style.allCases.map { ($0, $0.rawValue) }, wide: true)
      switch model.style.wrappedValue {
      case .preset:
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Kit.Space.s), count: 4), spacing: Kit.Space.m) {
          ForEach(Backgrounds.presets, id: \.name) { preset in
            KitSwatch(
              name: preset.name,
              image: Backgrounds.thumbnail(preset).map { NSImage(cgImage: $0, size: NSSize(width: 96, height: 54)) },
              selected: (model.options.background ?? "dark") == preset.name
            ) { model.options.background = preset.name }
          }
        }
        angle
      case .colors:
        KitField(label: "Colours") {
          HStack(spacing: Kit.Space.s) {
            ColorPicker("", selection: model.color(0)).labelsHidden()
            if model.colors.count >= 3 { ColorPicker("", selection: model.color(1)).labelsHidden() }
            ColorPicker("", selection: model.color(max(1, model.colors.count - 1))).labelsHidden()
          }
        }
        KitToggle(label: "Three colours", isOn: model.threeColors)
        angle
      case .picture:
        KitField(label: URL(fileURLWithPath: model.options.background ?? "").lastPathComponent) {
          Button("Choose…") { model.choosePicture() }.buttonStyle(KitButtonStyle(kind: .outline))
        }
        KitValueSlider(label: "Blur", value: model.value(\.backgroundBlur, 0), range: 0...0.06, format: "%.3f", reset: 0)
      case .wallpaper:
        KitValueSlider(label: "Blur", value: model.value(\.backgroundBlur, 0), range: 0...0.06, format: "%.3f", reset: 0)
      case .none:
        KitNote(text: "Just the window, at its own size.")
      }
      if model.style.wrappedValue != .none {
        KitValueSlider(label: "Dim", value: model.value(\.backgroundDim, 0), range: 0...0.8, format: "%.2f", reset: 0)
      }
    }
  }

  private var angle: some View {
    KitValueSlider(label: "Angle", value: model.value(\.backgroundAngle, 135), range: 0...360, format: "%.0f°", reset: 135)
  }

  private var layout: some View {
    KitSection(title: "Frame") {
      KitSegmented(selection: model.value(\.aspect, "16:9"), options: [
        ("16:9", "16:9"), ("4:3", "4:3"), ("1:1", "1:1"), ("9:16", "9:16"), ("21:9", "21:9"), ("window", "Fit"),
      ])
      KitField(label: "Size") {
        KitDropdown(selection: model.resolution, options: [(0, "Auto"), (1080, "1080p"), (1440, "1440p"), (2160, "4K")])
      }
      KitValueSlider(label: "Padding", value: model.value(\.padding, 0.075), range: 0...0.25, format: "%.3f", reset: 0.075)
      KitToggle(label: "Custom corners", isOn: model.customCorners)
      if model.options.radius != nil {
        KitValueSlider(label: "Corner radius", value: model.value(\.radius, 14), range: 0...40, format: "%.0f pt", reset: 14)
      }
      KitToggle(label: "Shadow", isOn: model.value(\.shadow, true))
      if model.options.shadow ?? true {
        KitValueSlider(label: "Shadow strength", value: model.value(\.shadowOpacity, 0.62), range: 0...1, format: "%.2f", reset: 0.62)
        KitValueSlider(label: "Shadow softness", value: model.value(\.shadowSize, 0.022), range: 0.002...0.08, format: "%.3f", reset: 0.022)
      }
    }
  }

  private var input: some View {
    KitSection(title: "Cursor and input") {
      KitToggle(label: "Cursor", isOn: model.value(\.cursor, true))
      if model.options.cursor ?? true {
        KitValueSlider(label: "Cursor size", value: model.value(\.cursorScale, 1.25), range: 0.6...2.5, format: "%.2f×", reset: 1.25)
        KitToggle(label: "Glide instead of jumping", isOn: model.value(\.smoothCursor, true))
      }
      KitToggle(label: "Click rings", isOn: model.value(\.clicks, true))
      KitToggle(label: "Key chords", isOn: model.value(\.keys, true))
      KitToggle(label: "Hide the recording pill", isOn: model.value(\.hideIndicator, true))
    }
  }

  private var camera: some View {
    KitSection(title: "Camera") {
      KitToggle(label: "Zoom in on clicks", isOn: model.value(\.autoZoom, false))
      KitValueSlider(label: "Zoom", value: model.value(\.zoomScale, 1.8), range: 1.2...3, format: "%.1f×", reset: 1.8)
      KitValueSlider(
        label: "Cut pauses longer than", value: model.value(\.cutIdle, 0), range: 0...5, format: "%.1fs", reset: 0,
        note: "0 keeps every pause")
    }
  }

  private var outputSection: some View {
    KitSection(title: "Export") {
      KitField(label: "Frame rate") {
        KitSegmented(selection: model.value(\.fps, 60), options: [(30, "30"), (60, "60")]).frame(width: 120)
      }
      KitField(label: "Codec") {
        KitSegmented(selection: model.value(\.codec, "hevc"), options: [("hevc", "HEVC"), ("h264", "H.264")]).frame(width: 140)
      }
    }
  }
}
