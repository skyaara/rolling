import AVFoundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// `rolling studio`: a window for choosing how a recording looks, with a
/// live preview, then rendering it.
enum Studio {
  private static var delegate: AppDelegate?

  final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: StudioModel?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    /// A recording or folder handed over by `rolling studio PATH` (or dropped
    /// on the Dock icon): the running studio shows it, rather than a second
    /// studio opening.
    func application(_ application: NSApplication, open urls: [URL]) {
      guard let url = urls.first else { return }
      MainActor.assumeIsolated { model?.show(url) }
      application.activate(ignoringOtherApps: true)
    }
  }

  @MainActor static func open(_ dir: URL?) {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = AppDelegate()
    Self.delegate = delegate
    app.delegate = delegate
    let model = StudioModel(start: dir)
    delegate.model = model
    Updates.shared.start()
    app.mainMenu = menu(model)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1360, height: 840),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    window.title = "Rolling"
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = NSColor(Kit.Palette.sidebar)
    window.contentViewController = NSHostingController(rootView: StudioView(model: model).font(Kit.Font.body))
    window.setContentSize(NSSize(width: 1360, height: 840))
    window.contentMinSize = NSSize(width: 1000, height: 620)
    KitWindowChrome.install(on: window)
    window.center()
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    app.run()
  }

  /// Opens the studio in Rolling.app at `app` (the one running, or launched),
  /// showing `start` if given, and returns: the command that asked is done.
  static func handOff(_ start: URL?, app: URL) async throws {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    if let start {
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: start.path, isDirectory: &isDirectory) else {
        throw RollingError("no recording or folder at \(start.path)")
      }
      // A file in a recording opens its recording, so only folders, which
      // Info.plist declares, are ever handed over.
      let folder = isDirectory.boolValue ? start : start.deletingLastPathComponent()
      guard isDirectory.boolValue || Library.isRecording(folder) else {
        throw RollingError("\(start.path) isn't a recording or a folder")
      }
      _ = try await NSWorkspace.shared.open([folder.standardizedFileURL], withApplicationAt: app, configuration: configuration)
    } else {
      _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
    }
  }

  /// Menu items that call back into the studio.
  @MainActor
  private final class Actions: NSObject, NSMenuItemValidation {
    var handlers: [Int: @MainActor () -> Void] = [:]
    var enabled: [Int: @MainActor () -> Bool] = [:]

    func item(_ title: String, key: String = "", modifiers: NSEvent.ModifierFlags = .command,
              enabled: (@MainActor () -> Bool)? = nil, _ run: @escaping @MainActor () -> Void) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: #selector(fire(_:)), keyEquivalent: key)
      item.keyEquivalentModifierMask = modifiers
      item.target = self
      item.tag = handlers.count
      handlers[item.tag] = run
      if let enabled { self.enabled[item.tag] = enabled }
      return item
    }

    @objc func fire(_ sender: NSMenuItem) { handlers[sender.tag]?() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool { enabled[item.tag]?() ?? true }
  }

  @MainActor private static let actions = Actions()

  @MainActor private static func menu(_ model: StudioModel) -> NSMenu {
    let main = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)
    let appMenu = NSMenu()
    if Updates.shared.available {
      appMenu.addItem(actions.item("Check for Updates…", enabled: { Updates.shared.actionable }) { Updates.shared.check() })
      appMenu.addItem(.separator())
    }
    appMenu.addItem(actions.item("Settings…", key: ",") { model.showingSettings.toggle() })
    appMenu.addItem(actions.item("Welcome…") { withAnimation(.smooth(duration: 0.45)) { model.onboarding = true } })
    appMenu.addItem(actions.item("Choose Save Folder…", key: "o", modifiers: [.command, .shift]) { model.chooseFolder() })
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "Quit Rolling", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    let editItem = NSMenuItem()
    main.addItem(editItem)
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit
    let recordingItem = NSMenuItem()
    main.addItem(recordingItem)
    let recording = NSMenu(title: "Recording")
    let chosen = { model.selected != nil }
    recording.addItem(actions.item("Render Video", key: "r", enabled: chosen) { model.render() })
    recording.addItem(actions.item("Show in Finder", key: "r", modifiers: [.command, .shift], enabled: chosen) {
      if let url = model.selected { model.reveal(url) }
    })
    recording.addItem(actions.item("Rename…", enabled: chosen) { if let url = model.selected { model.rename(url) } })
    recording.addItem(.separator())
    // Off while typing, so ⌘⌫ still deletes text in a field.
    let notTyping = { chosen() && !(NSApp.keyWindow?.firstResponder is NSText) }
    recording.addItem(actions.item("Move to Trash", key: "\u{8}", enabled: notTyping) { if let url = model.selected { model.trash(url) } })
    recording.addItem(.separator())
    recording.addItem(actions.item("Show Save Folder") { model.revealFolder() })
    recordingItem.submenu = recording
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
  @Published var options = RenderOptions() {
    didSet {
      guard options != oldValue else { return }
      if options.preset != oldValue.preset { presetBase = Self.base(of: options.preset) }
      rebuild()
    }
  }
  /// Every shader background, starters first.
  @Published private(set) var shaders: [Shaders.Entry] = Shaders.all()
  private var shaderWatcher: DispatchSourceFileSystemObject?
  /// Every preset to pick from, built-ins first.
  @Published private(set) var presets: [Presets.Entry] = Presets.all()
  /// The look the chosen preset gives on its own (over the saved defaults),
  /// to tell whether these settings have moved off it.
  @Published private(set) var presetBase: RenderOptions?
  /// The size the video renders at.
  @Published private(set) var canvas = CGSize(width: 1920, height: 1080)
  @Published private(set) var progress: Double?
  @Published private(set) var output: URL?
  @Published private(set) var ready = false
  /// A problem, shown until the next one or a successful render.
  @Published var message: String?
  /// The question Rolling is asking, in its own dialog over the window.
  @Published var dialog: KitDialog.Request?
  /// A passing word ("Saved …"), gone after a few seconds.
  @Published private(set) var notice: String?
  private var noticeToken = 0

  let playhead = Playhead()
  let live = LivePlayer()

  /// The panel beside the stage shows the studio's settings rather than the
  /// recording's look.
  @Published var showingSettings = false
  private(set) lazy var settings = SettingsModel(studio: self)

  /// The voice and pace narration is said in: the recording's own until
  /// changed here.
  @Published var voice = Voice.standard
  @Published var pace = 1.0
  /// What the voice is doing now ("Saying 3 lines…"), while it works.
  @Published private(set) var voicing: String?
  /// How far the voice models' download is, 0 to 1, while it runs.
  @Published private(set) var voiceDownload: Double?
  /// Whether the voice models are here.
  @Published private(set) var voicesReady = Voice.downloaded
  private var sample: AVAudioPlayer?

  private var session: Session?
  private var cache: RenderCache?
  private let work = DispatchQueue(label: "rolling.studio", qos: .userInteractive)
  /// One renderer is built at a time; changes made meanwhile are folded into
  /// one more build when it finishes.
  private var building = false
  private var again = false
  private var liveTimeline: [Span] = []
  /// Whether the player item carries the narration's audio, and the app's sound.
  private var liveAudio = [true, false]
  /// Whether the selected recording holds the app's sound.
  @Published private(set) var recordedSound = false
  private var resumeAfterScrub = false

  /// The first-run welcome is showing.
  @Published var onboarding: Bool
  /// Where recordings were looked for before the save folder (demorec's or
  /// an earlier Rolling's last folder), offered in the welcome.
  let formerFolder: URL?
  private var watcher: DispatchSourceFileSystemObject?

  init(start: URL?) {
    let isRecording = start.map(Library.isRecording) ?? false
    let config = Library.config()
    onboarding = config.onboarded != true
    formerFolder = Self.former(excluding: Library.folder)
    root = isRecording ? start!.deletingLastPathComponent() : (start ?? Library.folder)
    live.onTime = { [weak self] t in
      guard let self else { return }
      self.playhead.time = min(t, self.playhead.duration)
    }
    live.onEnd = { [weak self] in self?.playhead.playing = false }
    watchShaders()
    // Look at the folder once the window is up: reading it can wait on a
    // macOS permission prompt, and the window shouldn't. On a first run the
    // welcome picks the folder first.
    guard !onboarding || start != nil else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      // A recording or folder handed over at launch (`rolling studio PATH`,
      // through application(_:open:)) can arrive first: keep what it showed.
      guard self.selected == nil else { return }
      self.scan()
      self.selected = isRecording ? start!.standardizedFileURL : self.recordings.first?.url
    }
  }

  /// The folder the studio showed last before there was a save folder, if
  /// it still has recordings.
  private static func former(excluding current: URL) -> URL? {
    // Rolling was com.skyaara.rolling, and demorec before that.
    let saved = ["com.skyaara.rolling", "com.skyaara.demorec"].lazy
      .compactMap { UserDefaults(suiteName: $0)?.string(forKey: "root") }.first
      ?? UserDefaults.standard.string(forKey: "root")
    guard let saved else { return nil }
    let url = URL(fileURLWithPath: saved).standardizedFileURL
    guard url != current.standardizedFileURL, !Library.list(url).isEmpty else { return nil }
    return url
  }

  /// Shows `url`: a recording (or a file in one), selected in its folder, or
  /// a folder. Anything else is left alone.
  func show(_ url: URL) {
    var url = url.standardizedFileURL
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
    if !isDirectory.boolValue {
      url = url.deletingLastPathComponent()
      guard Library.isRecording(url) else { return }
    }
    guard Library.isRecording(url) else {
      root = url
      scan()
      selected = recordings.first?.url
      return
    }
    root = url.deletingLastPathComponent()
    // Selected before the scan, so the scan keeps it rather than loading the
    // first recording on the way.
    selected = url
    scan()
    if let match = recordings.first(where: { $0.url.path == url.path }) { selected = match.url }
  }

  /// Folders under the root that hold a recording, newest first. Watches
  /// the root, so recordings an agent adds, renames or deletes show up.
  func scan() {
    recordings = Library.list(root).map { RecordingInfo(url: URL(fileURLWithPath: $0.path), app: $0.app, duration: $0.duration) }
    if let selected, !recordings.contains(where: { $0.url == selected }) { self.selected = recordings.first?.url }
    watch()
  }

  private func watch() {
    if watcher != nil, watchedRoot == root { return }
    watcher?.cancel()
    watcher = nil
    watchedRoot = root
    let fd = open(root.path, O_EVTONLY)
    guard fd >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
    source.setEventHandler { [weak self] in
      // A recording being written changes the folder many times; look once it settles.
      self?.rescanSoon()
    }
    source.setCancelHandler { close(fd) }
    source.resume()
    watcher = source
  }

  private var watchedRoot: URL?
  private var rescanToken = 0

  /// Watches the shaders folder, so a shader saved in an editor (or by an
  /// agent) shows on the stage straight away.
  func watchShaders() {
    guard shaderWatcher == nil else { return }
    try? FileManager.default.createDirectory(at: Shaders.folder, withIntermediateDirectories: true)
    let fd = open(Shaders.folder.path, O_EVTONLY)
    guard fd >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend, .attrib], queue: .main)
    source.setEventHandler { [weak self] in self?.reloadShadersSoon() }
    source.setCancelHandler { close(fd) }
    source.resume()
    shaderWatcher = source
    // Editors save by replacing the file, which the folder sees; one that
    // writes in place only changes the file, so look now and then too.
    Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.reloadShadersIfChanged() }
    }
  }

  private var shaderToken = 0

  private func reloadShadersSoon() {
    shaderToken += 1
    let token = shaderToken
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
      guard let self, self.shaderToken == token else { return }
      self.reloadShadersIfChanged()
    }
  }

  private func reloadShadersIfChanged() {
    let fresh = Shaders.all()
    guard fresh != shaders else { return }
    shaders = fresh
    if Backgrounds.kind(options.background).moves { rebuild() }
  }

  /// Shows the shaders folder in Finder, making it if there isn't one yet.
  func revealShaders() {
    try? FileManager.default.createDirectory(at: Shaders.folder, withIntermediateDirectories: true)
    NSWorkspace.shared.activateFileViewerSelecting([Shaders.folder])
  }

  /// Writes a new shader from the one showing, to edit, and opens it.
  func newShader() {
    let current: String? = { if case .shader(let name) = Backgrounds.kind(options.background) { return name } else { return nil } }()
    var name = "my-shader"
    var n = 2
    while FileManager.default.fileExists(atPath: Shaders.folder.appendingPathComponent(name + ".metal").path) {
      name = "my-shader-\(n)"
      n += 1
    }
    do {
      let url = try Shaders.create(name, from: current)
      shaders = Shaders.all()
      options.background = "shader:" + name
      NSWorkspace.shared.open(url)
    } catch {
      message = "\(error)"
    }
  }

  private func rescanSoon() {
    rescanToken += 1
    let token = rescanToken
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
      guard let self, self.rescanToken == token else { return }
      self.scan()
    }
  }

  /// Choose the save folder (or, picking a recording, open just that one).
  func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.directoryURL = root
    panel.prompt = "Use this folder"
    panel.message = "Choose where recordings are saved, or open one recording"
    guard panel.runModal() == .OK, let url = panel.url?.standardizedFileURL else { return }
    if Library.isRecording(url) {
      root = url.deletingLastPathComponent()
      scan()
      selected = url
      return
    }
    useFolder(url)
  }

  /// Makes `url` the save folder and shows it.
  func useFolder(_ url: URL) {
    do {
      try Library.setFolder(url)
    } catch {
      message = "\(error)"
      return
    }
    root = Library.folder
    scan()
    selected = recordings.first?.url
    say("Recordings save to \((root.path as NSString).abbreviatingWithTildeInPath)")
  }

  /// The welcome is done: save to `folder` from now on.
  func finishOnboarding(folder: URL) {
    do {
      try Library.setFolder(folder)
      try Library.markOnboarded()
    } catch {
      message = "\(error)"
    }
    withAnimation(.smooth(duration: 0.45)) { onboarding = false }
    root = Library.folder
    scan()
    selected = recordings.first?.url
  }

  // MARK: Managing recordings

  func reveal(_ url: URL) {
    NSWorkspace.shared.activateFileViewerSelecting([url])
  }

  func revealFolder() {
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    NSWorkspace.shared.open(root)
  }

  /// Asks for a new name and renames the recording's folder.
  func rename(_ url: URL) {
    dialog = KitDialog.Request(
      title: "Rename recording",
      message: "Renames its folder.",
      field: url.lastPathComponent, confirm: "Rename"
    ) { [weak self] name in self?.rename(url, to: name) }
  }

  private func rename(_ url: URL, to name: String) {
    let wasSelected = selected == url
    if wasSelected { selected = nil }
    do {
      let moved = try Library.rename(url, to: name)
      scan()
      if wasSelected { selected = moved.standardizedFileURL }
    } catch {
      if wasSelected { selected = url }
      message = "\(error)"
    }
  }

  /// Moves the recording to the Trash, after asking.
  func trash(_ url: URL) {
    dialog = KitDialog.Request(
      title: "Move “\(url.lastPathComponent)” to the Trash?",
      message: "You can restore it from the Trash.",
      confirm: "Move to Trash", destructive: true
    ) { [weak self] _ in self?.moveToTrash(url) }
  }

  private func moveToTrash(_ url: URL) {
    let index = recordings.firstIndex { $0.url == url }
    if selected == url { selected = nil }
    do {
      try Library.trash(url)
      scan()
      if selected == nil, !recordings.isEmpty {
        selected = recordings[min(index ?? 0, recordings.count - 1)].url
      }
      say("Moved \(url.lastPathComponent) to the Trash")
    } catch {
      message = "\(error)"
    }
  }

  var current: RecordingInfo? { recordings.first { $0.url == selected } }

  private func load() {
    output = nil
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
    if let said = session.events.first(where: { $0.kind == .say }) {
      voice = said.voice ?? Voice.standard
      pace = said.pace ?? 1
    }
    let existing = dir.appendingPathComponent("demo.mp4")
    output = FileManager.default.fileExists(atPath: existing.path) ? existing : nil
    message = nil
    var start = RenderOptions.layered([session.render, Defaults.load()])
    start.output = nil
    presets = Presets.all()
    playhead.time = min(playhead.time, session.duration)
    if start == options { rebuild() } else { options = start }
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
    let export = options.canvasSize(master: session.shown(options))
    canvas = export
    let live = Self.playback(options, canvas: export)
    let knownTimeline = liveTimeline
    let knownAudio = liveAudio
    let wantsSound = options.sound ?? true
    work.async { [weak self] in
      let built = Result { () -> (Renderer, AVAsset?) in
        let renderer = try Renderer(session: session, dir: dir, options: live, cache: cache)
        try renderer.prepareLive()
        // A new item when the cuts change, or the narration or sound goes in or out.
        let same = renderer.timeline == knownTimeline && [renderer.narrated, renderer.recordedSound && wantsSound] == knownAudio
        return (renderer, same ? nil : try renderer.liveAsset())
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
    recordedSound = renderer.recordedSound
    if let asset {
      // A new timeline (pauses cut differently): a new item, same moment.
      liveTimeline = renderer.timeline
      liveAudio = [renderer.narrated, renderer.sounded]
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

  /// Keeps these settings with this recording. With a preset chosen, the
  /// recording names it and keeps only its own changes over it.
  func saveToRecording() {
    guard let dir = selected, var session else { return }
    var options = self.options
    options.output = nil
    if let name = options.preset, let base = presetBase {
      options = options.changes(from: base)
      options.preset = name
    }
    session.render = options
    do {
      try session.save(dir)
      self.session = session
      say("Saved to this recording")
    } catch {
      message = "\(error)"
    }
  }

  // MARK: Presets

  /// The look `name` gives over the saved defaults, as a recording that
  /// named it would start.
  private static func base(of name: String?) -> RenderOptions? {
    guard let name, Presets.exists(name) else { return nil }
    var base = RenderOptions.layered([RenderOptions(preset: name), Defaults.load()])
    base.output = nil
    return base
  }

  /// These settings differ from the chosen preset's.
  var presetChanged: Bool {
    guard let base = presetBase else { return false }
    var mine = options
    mine.output = nil
    return mine != base
  }

  /// A saved preset with a built-in's name: deleting it brings the built-in back.
  var presetOverridesBuiltIn: Bool {
    guard let name = options.preset else { return false }
    return Presets.builtIns.contains { $0.0 == name } && presets.contains { $0.name == name && !$0.builtIn }
  }

  /// The chosen preset is a file on disk (a saved one, or a built-in's replacement).
  var presetSaved: Bool {
    guard let name = options.preset else { return false }
    return presets.contains { $0.name == name && !$0.builtIn }
  }

  /// Switches to preset `name`'s look, or, for nil, keeps the look and
  /// stops following any preset.
  func choosePreset(_ name: String?) {
    guard let name else {
      options.preset = nil
      return
    }
    var next = RenderOptions.layered([RenderOptions(preset: name), Defaults.load()])
    next.output = nil
    options = next
  }

  /// Writes these settings into the chosen preset.
  func savePreset() {
    guard let name = options.preset else { return }
    storePreset(name)
  }

  /// Saves these settings as a new preset (or over one of that name) and
  /// chooses it.
  func savePreset(as raw: String) {
    let name = Presets.slug(raw)
    guard !name.isEmpty else {
      message = "A preset needs a name made of letters or digits"
      return
    }
    storePreset(name)
  }

  private func storePreset(_ name: String) {
    do {
      let key = try Presets.save(name, options)
      presets = Presets.all()
      options.preset = key
      presetBase = Self.base(of: key)
      message = nil
      say("Saved preset \(key)")
    } catch {
      message = "\(error)"
    }
  }

  /// Deletes the chosen saved preset, after asking. A built-in's
  /// replacement goes and the built-in's look comes back; otherwise the look
  /// stays, following no preset.
  func deletePreset() {
    guard let name = options.preset, presetSaved else { return }
    let reset = presetOverridesBuiltIn
    dialog = KitDialog.Request(
      title: reset ? "Put back the built-in \(name)?" : "Delete the preset \(name)?",
      message: reset
        ? "Your saved version of \(name) is deleted. Recordings that use \(name) get the built-in look."
        : "Recordings and defaults that name \(name) keep only their own changes.",
      confirm: reset ? "Put back" : "Delete", destructive: !reset
    ) { [weak self] _ in self?.removePreset(name, reset: reset) }
  }

  private func removePreset(_ name: String, reset: Bool) {
    do {
      try Presets.delete(name)
      presets = Presets.all()
      if reset {
        choosePreset(name)
        presetBase = Self.base(of: name)
      } else {
        options.preset = nil
      }
      say(reset ? "Put back the built-in \(name)" : "Deleted preset \(name)")
    } catch {
      message = "\(error)"
    }
  }

  // MARK: Narration

  /// The recording's narration lines.
  var narrationLines: [Event] { session?.events.filter { $0.kind == .say } ?? [] }

  /// Downloads the voice models, showing how far along, then does `then`.
  func getVoices(then: (() -> Void)? = nil) {
    guard voiceDownload == nil else { return }
    if Voice.downloaded {
      voicesReady = true
      then?()
      return
    }
    voiceDownload = 0
    Task { @MainActor in
      do {
        try await Voice.download(fraction: { f in
          Task { @MainActor [weak self] in
            if let self, self.voiceDownload != nil { self.voiceDownload = max(self.voiceDownload ?? 0, f) }
          }
        })
        voiceDownload = nil
        voicesReady = Voice.downloaded
        then?()
      } catch {
        voiceDownload = nil
        message = "\(error)"
      }
    }
  }

  /// Runs `action` once the voice models are here, asking before the
  /// download when they aren't.
  private func withVoices(_ action: @escaping () -> Void) {
    if Voice.downloaded {
      voicesReady = true
      action()
      return
    }
    guard voiceDownload == nil else { return }
    dialog = KitDialog.Request(
      title: "Download voices?", message: "About \(Voice.downloadSize), once. Speech is made on this Mac.",
      field: nil, confirm: "Download"
    ) { [weak self] _ in self?.getVoices(then: action) }
  }

  /// Says a sample in the chosen voice and pace.
  func hear() {
    guard voicing == nil else { return }
    guard Voice.downloaded else { return withVoices { [weak self] in self?.hear() } }
    let voice = self.voice, pace = self.pace
    voicing = "Loading the voice…"
    Task { @MainActor in
      defer { voicing = nil }
      do {
        let speech = try await Voice.say("Hi, I'm \(Voice.label(voice).split(separator: ",")[0]). This is how your narration will sound.", voice: voice, speed: pace)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rolling-voice-sample.m4a")
        try speech.write(to: url)
        sample?.stop()
        sample = try AVAudioPlayer(contentsOf: url)
        sample?.play()
      } catch {
        message = "\(error)"
      }
    }
  }

  /// Says the recording's narration again in the chosen voice and pace.
  func revoice() {
    guard let dir = selected, voicing == nil, progress == nil else { return }
    let count = narrationLines.count
    guard count > 0 else { return }
    guard Voice.downloaded else { return withVoices { [weak self] in self?.revoice() } }
    let voice = self.voice, pace = self.pace
    voicing = "Saying \(count) line\(count == 1 ? "" : "s") again…"
    Task { @MainActor in
      defer { voicing = nil }
      do {
        let (lines, moved) = try await Voice.revoice(dir, voice: voice, pace: pace)
        guard selected == dir, let session = try? Session.load(dir) else { return }
        self.session = session
        // A new player item: the clips changed under the same timeline.
        liveTimeline = []
        rebuild()
        say("Said \(lines) line\(lines == 1 ? "" : "s") again" + (moved > 0 ? "; \(moved) moved later to fit" : ""))
      } catch {
        message = "\(error)"
      }
    }
  }

  func resetCaptionStyle() {
    options.captionFont = nil
    options.captionWeight = nil
    options.captionSize = nil
    options.captionPosition = nil
    options.captionColor = nil
    options.captionHighlight = nil
    options.captionUpcoming = nil
    options.captionPlate = nil
    options.captionPlateOpacity = nil
  }

  /// A colour option as `#rrggbb`, its default when unset.
  func hexValue(_ path: WritableKeyPath<RenderOptions, String?>, _ fallback: String) -> Binding<String> {
    Binding(
      get: { KitHex.normal(self.options[keyPath: path] ?? fallback) },
      set: { self.options[keyPath: path] = $0 })
  }

  /// The typefaces to offer, keeping one a preset or flag chose.
  var captionFonts: [(String, String)] {
    let chosen = options.captionFont ?? "system"
    return CaptionStyle.fonts.contains { $0.value == chosen } ? CaptionStyle.fonts.map { ($0.value, $0.label) }
      : CaptionStyle.fonts.map { ($0.value, $0.label) } + [(chosen, chosen)]
  }

  /// Where captions sit; the default, below the window, is left unset.
  var captionPosition: Binding<String> {
    Binding(get: { self.options.captionPosition ?? "below" }, set: { self.options.captionPosition = $0 == "below" ? nil : $0 })
  }

  /// The places captions can sit, and a custom one a script or agent set.
  var captionPositions: [(String, String)] {
    let named = [("below", "Below the window"), ("above", "Above the window"), ("bottom", "Frame bottom"), ("top", "Frame top")]
    let chosen = options.captionPosition ?? "below"
    return named.contains { $0.0 == chosen } ? named : named + [(chosen, "At \(chosen)")]
  }

  var presetChoice: Binding<String> {
    Binding(get: { self.options.preset ?? "" }, set: { self.choosePreset($0.isEmpty ? nil : $0) })
  }

  var presetOptions: [(String, String)] {
    var list = [("", "None")] + presets.map { ($0.name, $0.name) }
    if let name = options.preset, !presets.contains(where: { $0.name == name }) { list.append((name, "\(name) (missing)")) }
    return list
  }

  /// Shows `text` quietly for a few seconds.
  private func say(_ text: String) {
    noticeToken += 1
    let token = noticeToken
    notice = text
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      if self?.noticeToken == token { self?.notice = nil }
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
    case preset = "Built-in", colors = "Custom gradient", shader = "Shader", picture = "Picture", wallpaper = "Desktop wallpaper"
    case none = "None"
    var id: String { rawValue }
  }

  var style: Binding<Style> {
    Binding(
      get: {
        switch Backgrounds.kind(self.options.background) {
        case .none: return .none
        case .wallpaper: return .wallpaper
        case .image: return .picture
        case .shader: return .shader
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
        case .shader: self.options.background = "shader:" + (self.shaders.first?.name ?? "drift")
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

  /// One of the gradient's colours, as `#rrggbb`.
  func gradient(_ index: Int) -> Binding<String> {
    Binding(
      get: {
        let hexes = self.colors
        return KitHex.normal(index < hexes.count ? hexes[index] : hexes.last ?? "#111111")
      },
      set: { hex in
        var hexes = self.colors
        while hexes.count <= index { hexes.append(hexes.last ?? "#111111") }
        hexes[index] = hex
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

  /// Output resolution, by the short side; 0 lets rolling pick from the window.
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

}

// MARK: Views

struct StudioView: View {
  @ObservedObject var model: StudioModel
  @ObservedObject private var updates = Updates.shared
  /// The side columns' widths, as last dragged.
  @AppStorage("studio.sidebarWidth") private var sidebarWidth = Double(Kit.Size.sidebar)
  @AppStorage("studio.panelWidth") private var panelWidth = Double(Kit.Size.panel)
  /// Appearance's colours: a change redraws the columns in the new accent
  /// and the stage on its new backdrop.
  @AppStorage(Appearance.accentKey) private var accent = Appearance.standardAccent
  @AppStorage(Appearance.stageKey) private var stageColour = Appearance.standardStage

  /// The least the stage keeps between the side columns.
  private static let stageMin = 360.0

  var body: some View {
    GeometryReader { geo in
      columns(geo.size.width)
    }
    .background(Kit.Palette.sidebar)
    .overlay {
      if model.onboarding { Onboarding(model: model).transition(.opacity) }
    }
    .overlay {
      if let request = model.dialog {
        KitDialog(request: request) { model.dialog = nil }
      }
    }
    .overlay {
      if updates.panel, !model.onboarding { UpdatePanel().transition(.opacity) }
    }
    .animation(.smooth(duration: 0.22), value: model.dialog?.id)
    .animation(.smooth(duration: 0.22), value: updates.panel)
    .ignoresSafeArea()
    .preferredColorScheme(.dark)
    .tint(Kit.Palette.primary)
    .frame(minWidth: 1000, minHeight: 620)
    .onChange(of: stageColour) { model.live.restage() }
  }

  /// The three columns. Each side column is as wide as it was dragged,
  /// within its range and leaving the stage its room.
  private func columns(_ total: Double) -> some View {
    let room = total - Self.stageMin - 2
    let side = Kit.Size.sidebarRange, panel = Kit.Size.panelRange
    let sidebarRange = side.lowerBound...max(side.lowerBound, min(side.upperBound, room - panel.lowerBound))
    let sidebar = min(sidebarRange.upperBound, max(side.lowerBound, sidebarWidth))
    let panelRange = panel.lowerBound...max(panel.lowerBound, min(panel.upperBound, room - sidebar))
    let inspector = min(panelRange.upperBound, max(panel.lowerBound, panelWidth))
    return HStack(spacing: 0) {
      Sidebar(model: model)
        .frame(width: sidebar)
        .id(accent)
      KitResizeRule(width: $sidebarWidth, shown: sidebar, range: sidebarRange, standard: Double(Kit.Size.sidebar), grows: 1)
      VStack(spacing: 0) {
        StageHeader(model: model).id(accent)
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
        Transport(model: model, playhead: model.playhead).id(accent)
      }
      .background(Kit.Palette.background)
      KitResizeRule(width: $panelWidth, shown: inspector, range: panelRange, standard: Double(Kit.Size.panel), grows: -1)
      InspectorPanel(model: model)
        .frame(width: inspector)
        .id(accent)
    }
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
          KitIconButton(systemName: "folder", help: "Choose where recordings are saved", size: 26, symbol: 11) { model.chooseFolder() }
        }
      }
      .padding(.trailing, Kit.Space.s)
      .background(Kit.Palette.sidebar)
      KitRule()
      HStack {
        Text("Recordings").font(Kit.Font.section).foregroundStyle(Kit.Palette.foreground)
        Spacer()
        Text("\(model.recordings.count)").font(Kit.Font.caption).foregroundStyle(Kit.Palette.subtle)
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
            .contextMenu {
              Button("Show in Finder") { model.reveal(info.url) }
              Button("Rename…") { model.rename(info.url) }
              Divider()
              Button("Move to Trash") { model.trash(info.url) }
            }
            KitRule()
          }
        }
        if model.recordings.isEmpty, !model.onboarding {
          VStack(alignment: .leading, spacing: Kit.Space.s) {
            Text("No recordings yet").font(Kit.Font.strong).foregroundStyle(Kit.Palette.mutedForeground)
            Text("Run `rolling record --app NAME`.")
              .font(Kit.Font.caption).foregroundStyle(Kit.Palette.subtle)
              .fixedSize(horizontal: false, vertical: true)
          }
          .padding(Kit.Space.l)
        }
      }
      KitRule()
      KitFooter(spacing: Kit.Space.s) {
        Button { model.revealFolder() } label: {
          HStack(spacing: Kit.Space.s) {
            Image(systemName: "folder").font(.system(size: 11)).foregroundStyle(Kit.Palette.subtle)
            Text((model.root.path as NSString).abbreviatingWithTildeInPath)
              .font(Kit.Font.mono(10.5)).foregroundStyle(Kit.Palette.subtle)
              .lineLimit(1).truncationMode(.head)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show \(model.root.path) in Finder")
      }
      .padding(.horizontal, Kit.Space.l)
      .background(Kit.Palette.sidebar)
    }
    .frame(maxWidth: .infinity)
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
      // A problem, or a passing word; dropped first when the stage is narrow.
      if let line = model.message ?? model.notice {
        ViewThatFits(in: .horizontal) {
          KitStatus(text: line, tone: model.message == nil ? .quiet : .warning).fixedSize()
          Color.clear.frame(width: 0, height: 0)
        }
      }
      UpdatePill().fixedSize()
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
  /// The name typed for "Save as…", while it's being typed.
  @State private var naming: String?

  var body: some View {
    VStack(spacing: 0) {
      KitBar {
        if model.showingSettings {
          KitIconButton(systemName: "chevron.left", help: "Back (⌘,)") { model.showingSettings = false }
            .accessibilityLabel("Back")
          Text("Settings").font(Kit.Font.section).foregroundStyle(Kit.Palette.foreground)
        }
        Spacer()
        KitIconButton(systemName: model.showingSettings ? "gearshape.fill" : "gearshape", help: model.showingSettings ? "Back (⌘,)" : "Settings (⌘,)") {
          model.showingSettings.toggle()
        }
        .accessibilityLabel("Settings")
        .accessibilityValue(model.showingSettings ? "open" : "closed")
      }
      .padding(.leading, model.showingSettings ? Kit.Space.s : Kit.Space.xl)
      .padding(.trailing, Kit.Space.s)
      .background(Kit.Palette.sidebar)
      KitRule()
      if model.showingSettings {
        ScrollView {
          SettingsView(model: model.settings)
        }
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            preset
            background
            layout
            window
            input
            camera
            narrationSection
            captionsSection
            outputSection
          }
        }
        KitRule()
        KitFooter(spacing: 0) {
          Button("Save to recording") { model.saveToRecording() }
            .buttonStyle(KitButtonStyle(kind: .ghost, wide: true))
            .disabled(model.selected == nil)
            .help("Keep these settings with this recording only")
        }
        .padding(.horizontal, Kit.Space.s)
        .background(Kit.Palette.sidebar)
      }
    }
    .frame(maxWidth: .infinity)
    .background(Kit.Palette.sidebar)
  }

  /// Pick a named look, see whether it's been changed, save or delete it.
  private var preset: some View {
    KitSection(title: "Preset") {
      KitDropdown(selection: model.presetChoice, options: model.presetOptions, wide: true)
      if let name = model.options.preset, model.presetChanged {
        KitNote(text: "\(name), changed")
      }
      if let typed = naming {
        HStack(spacing: Kit.Space.s) {
          KitTextField(placeholder: "Preset name", text: Binding(get: { typed }, set: { naming = $0 })) {
            commitName()
          } cancel: {
            naming = nil
          }
          Button("Save") { commitName() }
            .buttonStyle(KitButtonStyle(kind: .primary))
            .disabled(Presets.slug(typed).isEmpty)
          KitIconButton(systemName: "xmark", help: "Cancel (esc)", bordered: true) { naming = nil }
        }
      } else {
        HStack(spacing: Kit.Space.s) {
          Button("Save") { model.savePreset() }
            .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
            .disabled(model.options.preset == nil || !model.presetChanged)
            .help("Write these settings into the chosen preset")
          Button("Save as…") { naming = "" }
            .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
            .help("Save these settings as a new preset")
          Button(model.presetOverridesBuiltIn ? "Reset" : "Delete") { model.deletePreset() }
            .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
            .disabled(!model.presetSaved)
            .help(model.presetOverridesBuiltIn ? "Put back the built-in preset" : "Delete this saved preset")
        }
      }
    }
  }

  private func commitName() {
    guard let typed = naming, !Presets.slug(typed).isEmpty else { return }
    naming = nil
    model.savePreset(as: typed)
  }

  private var background: some View {
    KitSection(title: "Background") {
      KitDropdown(selection: model.style, options: StudioModel.Style.allCases.map { ($0, $0.rawValue) }, wide: true)
      switch model.style.wrappedValue {
      case .preset:
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Kit.Space.s), count: 4), spacing: Kit.Space.s) {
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
        KitField(label: "From") { KitColorWell(hex: model.gradient(0), label: "Gradient start") }
        if model.colors.count >= 3 {
          KitField(label: "Through") { KitColorWell(hex: model.gradient(1), label: "Gradient middle") }
        }
        KitField(label: "To") { KitColorWell(hex: model.gradient(max(1, model.colors.count - 1)), label: "Gradient end") }
        KitToggle(label: "Three colours", isOn: model.threeColors)
        angle
      case .shader:
        shaderPicker
      case .picture:
        KitField(label: URL(fileURLWithPath: model.options.background ?? "").lastPathComponent) {
          Button("Choose…") { model.choosePicture() }.buttonStyle(KitButtonStyle(kind: .outline))
        }
        KitValueSlider(label: "Blur", value: model.value(\.backgroundBlur, 0), range: 0...0.06, format: "%.3f", reset: 0)
      case .wallpaper:
        KitValueSlider(label: "Blur", value: model.value(\.backgroundBlur, 0), range: 0...0.06, format: "%.3f", reset: 0)
      case .none:
        EmptyView()
      }
      if model.style.wrappedValue != .none {
        KitValueSlider(label: "Dim", value: model.value(\.backgroundDim, 0), range: 0...0.8, format: "%.2f", reset: 0)
      }
    }
  }

  /// The shaders as moving-background tiles, what's wrong with the chosen
  /// one if it doesn't compile, and where to write more.
  @ViewBuilder private var shaderPicker: some View {
    let chosen: String? = { if case .shader(let name) = Backgrounds.kind(model.options.background) { return name } else { return nil } }()
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Kit.Space.s), count: 4), spacing: Kit.Space.s) {
      ForEach(model.shaders, id: \.name) { entry in
        KitSwatch(
          name: entry.summary.isEmpty ? entry.name : "\(entry.name): \(entry.summary)",
          image: Shaders.thumbnail(entry).map { NSImage(cgImage: $0, size: NSSize(width: 96, height: 54)) },
          selected: chosen == entry.name
        ) { model.options.background = "shader:" + entry.name }
      }
    }
    if let chosen {
      let entry = try? Shaders.find(chosen)
      if let problem = entry.flatMap(Shaders.problem) ?? (entry == nil ? "no shader named \(chosen)" : nil) {
        Text(problem + "\nShowing dark.")
          .font(Kit.Font.mono(11)).foregroundStyle(Kit.Palette.danger).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else if let entry, !entry.summary.isEmpty {
        KitNote(text: entry.summary)
      }
    }
    HStack(spacing: Kit.Space.s) {
      Button("New shader…") { model.newShader() }
        .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
        .help("Copies this shader into the shaders folder and opens it to edit")
      Button("Show folder") { model.revealShaders() }
        .buttonStyle(KitButtonStyle(kind: .ghost, wide: true))
        .help((Shaders.folder.path as NSString).abbreviatingWithTildeInPath)
    }
  }

  private var angle: some View {
    KitValueSlider(label: "Angle", value: model.value(\.backgroundAngle, 135), range: 0...360, format: "%.0f°", reset: 135)
  }

  /// The video's shape, and how much room the window leaves around it.
  private var layout: some View {
    KitSection(title: "Layout") {
      KitSegmented(selection: model.value(\.aspect, "16:9"), options: [
        ("16:9", "16:9"), ("4:3", "4:3"), ("1:1", "1:1"), ("9:16", "9:16"), ("21:9", "21:9"), ("window", "Fit"),
      ])
      KitValueSlider(label: "Padding", value: model.value(\.padding, 0.075), range: 0...0.25, format: "%.3f", reset: 0.075)
    }
  }

  /// How the recorded window itself is drawn.
  private var window: some View {
    KitSection(title: "Window") {
      KitToggle(label: "Title bar", isOn: model.value(\.titleBar, true))
      KitToggle(label: "Custom corners", isOn: model.customCorners)
      if model.options.radius != nil {
        KitSub {
          KitValueSlider(label: "Corner radius", value: model.value(\.radius, 14), range: 0...40, format: "%.0f pt", reset: 14)
        }
      }
      KitToggle(label: "Shadow", isOn: model.value(\.shadow, true))
      if model.options.shadow ?? true {
        KitSub {
          KitValueSlider(label: "Strength", value: model.value(\.shadowOpacity, 0.62), range: 0...1, format: "%.2f", reset: 0.62)
          KitValueSlider(label: "Softness", value: model.value(\.shadowSize, 0.022), range: 0.002...0.08, format: "%.3f", reset: 0.022)
        }
      }
      KitToggle(label: "Hide sharing pill", isOn: model.value(\.hideIndicator, true))
    }
  }

  private var input: some View {
    KitSection(title: "Cursor and keys") {
      KitToggle(label: "Cursor", isOn: model.value(\.cursor, true))
      if model.options.cursor ?? true {
        KitSub {
          KitValueSlider(label: "Size", value: model.value(\.cursorScale, 1.25), range: 0.6...2.5, format: "%.2f×", reset: 1.25)
          KitToggle(label: "Smooth", isOn: model.value(\.smoothCursor, true))
        }
      }
      KitToggle(label: "Click rings", isOn: model.value(\.clicks, false))
      KitToggle(label: "Key chords", isOn: model.value(\.keys, true))
    }
  }

  private var narrationSection: some View {
    KitSection(title: "Sound and narration") {
      let lines = model.narrationLines
      KitToggle(label: "In the video", isOn: model.value(\.narration, true))
      if model.recordedSound { KitToggle(label: "App sound", isOn: model.value(\.sound, true)) }
      KitField(label: "Voice") {
        KitDropdown(selection: $model.voice, options: Voice.names.map { ($0, Voice.label($0)) })
      }
      KitValueSlider(label: "Pace", value: $model.pace, range: 0.5...2, format: "%.2f×", reset: 1)
      HStack(spacing: Kit.Space.s) {
        Button("Hear it") { model.hear() }
          .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
          .disabled(model.voicing != nil || model.voiceDownload != nil)
          .help("Play a sample")
        Button("Re-voice") { model.revoice() }
          .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
          .disabled(lines.isEmpty || model.voicing != nil || model.voiceDownload != nil || model.progress != nil)
          .help("Re-voice every line")
      }
      if let fraction = model.voiceDownload {
        KitStatus(text: String(format: "Downloading voices, %.0f%%", fraction * 100), tone: .quiet)
        KitProgress(value: fraction)
      } else if let voicing = model.voicing {
        KitStatus(text: voicing, tone: .quiet)
      } else if !model.voicesReady {
        KitNote(text: "Voices download on first use (\(Voice.downloadSize)).")
      } else if lines.isEmpty {
        KitNote(text: "No narration yet.")
      } else {
        let voices = Set(lines.map { $0.voice ?? Voice.standard })
        KitNote(text: "\(lines.count) line\(lines.count == 1 ? "" : "s") · " + (voices.count == 1 ? Voice.label(voices.first!) : "\(voices.count) voices"))
      }
    }
  }

  private var captionsSection: some View {
    KitSection(title: "Captions") {
      KitToggle(label: "Burned in", isOn: model.value(\.captions, true))
      if model.options.captions ?? true {
        KitField(label: "Font") {
          KitDropdown(selection: model.value(\.captionFont, "system"), options: model.captionFonts)
        }
        KitField(label: "Weight") {
          KitDropdown(selection: model.value(\.captionWeight, "semibold"), options: CaptionStyle.weights.map { ($0.name, $0.name.capitalized) })
        }
        KitValueSlider(label: "Size", value: model.value(\.captionSize, 1), range: 0.5...2, format: "%.2f×", reset: 1)
        KitField(label: "Position") {
          KitDropdown(selection: model.captionPosition, options: model.captionPositions)
        }
        KitField(label: "Words") {
          KitColorWell(hex: model.hexValue(\.captionColor, CaptionStyle.standardColor), label: "Words")
        }
        KitField(label: "Current word") {
          KitColorWell(hex: model.hexValue(\.captionHighlight, CaptionStyle.standardHighlight), label: "Current word")
        }
        KitValueSlider(label: "Upcoming words", value: model.value(\.captionUpcoming, 0.62), range: 0...1, format: "%.2f", reset: 0.62)
        KitField(label: "Plate") {
          KitColorWell(hex: model.hexValue(\.captionPlate, CaptionStyle.standardPlate), label: "Plate")
        }
        KitValueSlider(
          label: "Plate opacity", value: model.value(\.captionPlateOpacity, 0.9), range: 0...1, format: "%.2f", reset: 0.9,
          note: "0 outlines the words")
        if model.options.captionFont != nil || model.options.captionWeight != nil || model.options.captionSize != nil
          || model.options.captionPosition != nil || model.options.captionColor != nil || model.options.captionHighlight != nil
          || model.options.captionUpcoming != nil || model.options.captionPlate != nil || model.options.captionPlateOpacity != nil
        {
          Button("Reset caption style") { model.resetCaptionStyle() }
            .buttonStyle(KitButtonStyle(kind: .ghost, wide: true))
        }
      } else {
        KitNote(text: ".srt and .vtt still saved")
      }
    }
  }

  private var camera: some View {
    KitSection(title: "Camera") {
      KitToggle(label: "Zoom in on clicks", isOn: model.value(\.autoZoom, false))
      KitValueSlider(label: "Zoom", value: model.value(\.zoomScale, 1.8), range: 1.2...3, format: "%.1f×", reset: 1.8)
      if model.options.autoZoom ?? false {
        KitSub {
          KitValueSlider(
            label: "Stay in", value: model.value(\.zoomHold, 2.2), range: 0.5...5, format: "%.1fs", reset: 2.2,
            note: "after the last click")
        }
      }
      KitValueSlider(label: "Move time", value: model.value(\.zoomTime, 0.35), range: 0.1...1.5, format: "%.2fs", reset: 0.35)
      KitField(label: "Curve") {
        KitDropdown(
          selection: model.value(\.zoomCurve, "snap"),
          options: Curve.allCases.map { ($0.rawValue, $0.rawValue.prefix(1).uppercased() + $0.rawValue.dropFirst()) })
      }
    }
  }

  /// The file itself: its size, frame rate and codec, and pauses cut from it.
  private var outputSection: some View {
    KitSection(title: "Export") {
      KitField(label: "Size") {
        KitDropdown(selection: model.resolution, options: [(0, "Auto"), (1080, "1080p"), (1440, "1440p"), (2160, "4K")])
      }
      KitField(label: "Frame rate") {
        KitSegmented(selection: model.value(\.fps, 60), options: [(30, "30"), (60, "60")]).frame(width: 120)
      }
      KitField(label: "Codec") {
        KitSegmented(selection: model.value(\.codec, "hevc"), options: [("hevc", "HEVC"), ("h264", "H.264")]).frame(width: 140)
      }
      KitValueSlider(
        label: "Cut pauses over", value: model.value(\.cutIdle, 0), range: 0...5, format: "%.1fs", reset: 0,
        note: "0 keeps every pause")
    }
  }
}
