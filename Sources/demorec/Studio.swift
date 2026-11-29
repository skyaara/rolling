import AVKit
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
    window.contentViewController = NSHostingController(rootView: StudioView(model: model))
    window.setContentSize(NSSize(width: 1360, height: 840))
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
    return main
  }
}

// MARK: Model

@MainActor
final class StudioModel: ObservableObject {
  @Published var root: URL
  @Published var recordings: [URL] = []
  @Published var selected: URL? { didSet { if selected != oldValue { load() } } }
  @Published var options = RenderOptions() { didSet { if options != oldValue { refresh() } } }
  @Published var time = 0.0 { didSet { if time != oldValue { refresh() } } }
  @Published private(set) var duration = 0.0
  @Published private(set) var canvas = CGSize(width: 1920, height: 1080)
  @Published private(set) var preview: NSImage?
  @Published private(set) var progress: Double?
  @Published private(set) var output: URL? { didSet { if output != oldValue { loadPlayer() } } }
  @Published var mode = Mode.preview { didSet { if mode != oldValue { switched(from: oldValue) } } }
  @Published private(set) var player: AVPlayer?
  /// The options the last render here used, to tell when the video is behind.
  @Published private(set) var renderedWith: RenderOptions?

  enum Mode: String, CaseIterable, Identifiable {
    case preview = "Preview", video = "Video"
    var id: String { rawValue }
  }

  /// Whether the settings changed since the video was rendered here.
  var videoIsBehind: Bool { renderedWith.map { $0 != options } ?? false }
  @Published var message: String?

  private var session: Session?
  private let work = DispatchQueue(label: "demorec.studio", qos: .userInitiated)
  private var generation = 0

  init(start: URL?) {
    let fm = FileManager.default
    let isRecording = start.map { fm.fileExists(atPath: $0.appendingPathComponent("session.json").path) } ?? false
    root = isRecording ? start!.deletingLastPathComponent() : (start ?? Self.defaultRoot())
    // Look at the folder once the window is up: reading it can wait on a
    // macOS permission prompt, and the window shouldn't.
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.scan()
      self.selected = isRecording ? start!.standardizedFileURL : self.recordings.first
      self.load()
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
    recordings = items
      .filter { fm.fileExists(atPath: $0.appendingPathComponent("session.json").path) }
      .map(\.standardizedFileURL)
      .sorted { a, b in
        let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return da > db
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
      selected = recordings.first
    }
  }

  private func load() {
    output = nil
    renderedWith = nil
    mode = .preview
    guard let dir = selected, let session = try? Session.load(dir) else {
      session = nil
      preview = nil
      return
    }
    self.session = session
    let existing = dir.appendingPathComponent("demo.mp4")
    output = FileManager.default.fileExists(atPath: existing.path) ? existing : nil
    var start = (session.render ?? RenderOptions()).over(Defaults.load())
    start.output = nil
    time = min(time, session.duration)
    if start == options { refresh() } else { options = start }
  }

  /// Redraws the preview a beat after the last change.
  private func refresh() {
    guard let dir = selected, let session else { return }
    generation += 1
    let mine = generation
    let options = self.options
    let time = self.time
    work.asyncAfter(deadline: .now() + 0.08) { [weak self] in
      guard let self else { return }
      let current = DispatchQueue.main.sync { self.generation }
      guard current == mine else { return }
      do {
        let renderer = try Renderer(session: session, dir: dir, options: options)
        let image = try renderer.preview(at: min(time, renderer.duration), width: 1600)
        let duration = renderer.duration
        let canvas = renderer.canvas.size
        DispatchQueue.main.async {
          guard self.generation == mine else { return }
          self.preview = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
          self.duration = duration
          self.canvas = canvas
          self.message = nil
        }
      } catch {
        DispatchQueue.main.async { self.message = "\(error)" }
      }
    }
  }

  func render() {
    guard let dir = selected, let session, progress == nil else { return }
    var options = self.options
    options.output = nil
    progress = 0
    // Let go of the old file before the render writes over it.
    output = nil
    mode = .preview
    work.async { [weak self] in
      do {
        let renderer = try Renderer(session: session, dir: dir, options: options)
        let url = try renderer.run { value in
          DispatchQueue.main.async { self?.progress = value }
        }
        DispatchQueue.main.async {
          self?.progress = nil
          self?.renderedWith = options
          self?.output = url
          self?.message = "Rendered \(url.lastPathComponent)"
          self?.mode = .video
          self?.player?.play()
        }
      } catch {
        DispatchQueue.main.async {
          self?.progress = nil
          self?.message = "\(error)"
        }
      }
    }
  }

  private func loadPlayer() {
    player?.pause()
    player = output.map { AVPlayer(playerItem: AVPlayerItem(asset: AVURLAsset(url: $0))) }
  }

  /// Leaving the video opens the same moment in the preview; leaving the
  /// preview starts the video where the preview was.
  private func switched(from old: Mode) {
    guard let player else { return }
    if old == .video {
      player.pause()
      let seconds = player.currentTime().seconds
      if seconds.isFinite { time = min(seconds, duration) }
    } else {
      player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
  }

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
    case preset = "Preset", colors = "Colours", picture = "Picture", wallpaper = "Wallpaper", none = "None"
    var id: String { rawValue }
  }

  var style: Binding<Style> {
    Binding(
      get: {
        switch Backgrounds.kind(self.options.background) {
        case .none: return .none
        case .wallpaper: return .wallpaper
        case .image: return .picture
        case .colors:
          let v = self.options.background ?? "dark"
          return v.hasPrefix("#") ? .colors : .preset
        }
      },
      set: { style in
        switch style {
        case .preset: self.options.background = "dark"
        case .colors: self.options.background = self.colors.joined(separator: ",")
        case .picture: self.choosePicture()
        case .wallpaper: self.options.background = "wallpaper"
        case .none: self.options.background = "none"
        }
      })
  }

  /// The gradient's colours, whichever way the background names them.
  var colors: [String] {
    if case .colors(let hexes) = Backgrounds.kind(options.background) { return hexes }
    return Backgrounds.presets[0].colors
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
}

// MARK: Views

struct StudioView: View {
  @ObservedObject var model: StudioModel

  var body: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      stage
      Divider()
      ScrollView { Inspector(model: model).padding(16) }
        .frame(width: 320)
    }
    .frame(minWidth: 1100, minHeight: 680)
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Recordings").font(.headline)
        Spacer()
        Button { model.scan() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).help("Look again")
        Button { model.chooseFolder() } label: { Image(systemName: "folder") }.buttonStyle(.borderless).help("Open a folder")
      }
      .padding(12)
      List(model.recordings, id: \.self, selection: $model.selected) { url in
        VStack(alignment: .leading, spacing: 2) {
          Text(url.lastPathComponent).lineLimit(1)
          if let session = try? Session.load(url) {
            Text(String(format: "%@ · %.0fs", session.app, session.duration)).font(.caption).foregroundStyle(.secondary)
          }
        }
        .tag(url)
      }
      .listStyle(.sidebar)
      Text(model.root.path).font(.caption2).foregroundStyle(.tertiary).lineLimit(2).truncationMode(.head).padding(12)
    }
    .frame(width: 230)
  }

  private var stage: some View {
    VStack(spacing: 12) {
      HStack {
        Picker("", selection: $model.mode) {
          ForEach(StudioModel.Mode.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 200)
        .disabled(model.output == nil && model.mode == .preview)
        if model.mode == .video, model.videoIsBehind {
          Label("Settings changed since this render", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
        }
        Spacer()
      }
      ZStack {
        RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .underPageBackgroundColor))
        switch model.mode {
        case .preview:
          if let preview = model.preview {
            Image(nsImage: preview).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(12)
          } else {
            Text(model.selected == nil ? "Open a recording to start" : "Drawing…").foregroundStyle(.secondary)
          }
        case .video:
          if let player = model.player {
            PlayerView(player: player).clipShape(RoundedRectangle(cornerRadius: 8))
          } else {
            Text("Render the video to play it here").foregroundStyle(.secondary)
          }
        }
      }
      if model.mode == .preview {
        HStack(spacing: 10) {
          Slider(value: $model.time, in: 0...max(0.1, model.duration))
          Text(String(format: "%.1f / %.1fs", model.time, model.duration)).monospacedDigit().font(.caption).frame(width: 90, alignment: .trailing)
        }
      }
      HStack(spacing: 10) {
        Text("\(Int(model.canvas.width))×\(Int(model.canvas.height))").font(.caption).foregroundStyle(.secondary)
        if let message = model.message { Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        Spacer()
        if let output = model.output {
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
          if model.mode == .preview { Button("Play") { model.mode = .video; model.player?.play() } }
        }
        if let progress = model.progress {
          ProgressView(value: progress).frame(width: 160)
          Text("\(Int(progress * 100))%").monospacedDigit().font(.caption)
        } else {
          Button("Render video") { model.render() }.keyboardShortcut("r").buttonStyle(.borderedProminent).disabled(model.selected == nil)
        }
      }
    }
    .padding(16)
  }
}

/// The system player: scrubbing, full screen, picture in picture, and space
/// to play and pause.
struct PlayerView: NSViewRepresentable {
  let player: AVPlayer

  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.controlsStyle = .floating
    view.videoGravity = .resizeAspect
    view.showsFullScreenToggleButton = true
    view.allowsPictureInPicturePlayback = true
    view.player = player
    return view
  }

  func updateNSView(_ view: AVPlayerView, context: Context) {
    if view.player !== player { view.player = player }
  }
}

struct Inspector: View {
  @ObservedObject var model: StudioModel

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      section("Background") {
        Picker("Style", selection: model.style) {
          ForEach(StudioModel.Style.allCases) { Text($0.rawValue).tag($0) }
        }
        switch model.style.wrappedValue {
        case .preset:
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(Backgrounds.presets, id: \.name) { preset in
              Swatch(name: preset.name, colors: preset.colors, selected: (model.options.background ?? "dark") == preset.name) {
                model.options.background = preset.name
              }
            }
          }
          angle
        case .colors:
          HStack {
            ColorPicker("Start", selection: model.color(0))
            if model.colors.count >= 3 { ColorPicker("Middle", selection: model.color(1)) }
            ColorPicker("End", selection: model.color(max(1, model.colors.count - 1)))
          }
          Toggle("Three colours", isOn: model.threeColors)
          angle
        case .picture:
          HStack {
            Text(URL(fileURLWithPath: model.options.background ?? "").lastPathComponent).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button("Choose…") { model.choosePicture() }
          }
          slider("Blur", model.value(\.backgroundBlur, 0), 0...0.06, format: "%.3f")
        case .wallpaper:
          slider("Blur", model.value(\.backgroundBlur, 0), 0...0.06, format: "%.3f")
        case .none:
          Text("Just the window, at its own size.").font(.caption).foregroundStyle(.secondary)
        }
        if model.style.wrappedValue != .none {
          slider("Dim", model.value(\.backgroundDim, 0), 0...0.8, format: "%.2f")
        }
      }

      section("Layout") {
        Picker("Shape", selection: model.value(\.aspect, "16:9")) {
          Text("16:9").tag("16:9"); Text("4:3").tag("4:3"); Text("1:1").tag("1:1")
          Text("9:16").tag("9:16"); Text("21:9").tag("21:9"); Text("Window").tag("window")
        }
        Picker("Size", selection: model.resolution) {
          Text("Auto").tag(0); Text("1080p").tag(1080); Text("1440p").tag(1440); Text("4K").tag(2160)
        }
        slider("Padding", model.value(\.padding, 0.075), 0...0.25, format: "%.3f")
        Toggle("Custom corners", isOn: model.customCorners)
        if model.options.radius != nil {
          slider("Corner radius", model.value(\.radius, 14), 0...40, format: "%.0f pt")
        }
        Toggle("Shadow", isOn: model.value(\.shadow, true))
        if model.options.shadow ?? true {
          slider("Shadow strength", model.value(\.shadowOpacity, 0.62), 0...1, format: "%.2f")
          slider("Shadow softness", model.value(\.shadowSize, 0.022), 0.002...0.08, format: "%.3f")
        }
      }

      section("Cursor and input") {
        Toggle("Cursor", isOn: model.value(\.cursor, true))
        if model.options.cursor ?? true {
          slider("Cursor size", model.value(\.cursorScale, 1.25), 0.6...2.5, format: "%.2f×")
          Toggle("Glide instead of jumping", isOn: model.value(\.smoothCursor, true))
        }
        Toggle("Click rings", isOn: model.value(\.clicks, true))
        Toggle("Key chords", isOn: model.value(\.keys, true))
        Toggle("Hide the recording pill", isOn: model.value(\.hideIndicator, true))
      }

      section("Camera") {
        Toggle("Zoom in on clicks", isOn: model.value(\.autoZoom, false))
        slider("Zoom", model.value(\.zoomScale, 1.8), 1.2...3, format: "%.1f×")
        slider("Cut pauses longer than", model.value(\.cutIdle, 0), 0...5, format: "%.1fs", note: "0 keeps every pause")
      }

      section("Output") {
        Picker("Frame rate", selection: model.value(\.fps, 60)) { Text("30").tag(30); Text("60").tag(60) }
        Picker("Codec", selection: model.value(\.codec, "hevc")) { Text("HEVC").tag("hevc"); Text("H.264").tag("h264") }
      }

      VStack(alignment: .leading, spacing: 8) {
        Button("Save as default for every render") { model.saveDefaults() }
        Button("Save to this recording") { model.saveToRecording() }.disabled(model.selected == nil)
      }
    }
  }

  private var angle: some View {
    slider("Angle", model.value(\.backgroundAngle, 135), 0...360, format: "%.0f°")
  }

  private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.headline)
      content()
    }
  }

  private func slider(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, format: String, note: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(label)
        Spacer()
        Text(String(format: format, value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
      }
      .font(.callout)
      Slider(value: value, in: range)
      if let note { Text(note).font(.caption2).foregroundStyle(.tertiary) }
    }
  }
}

struct Swatch: View {
  let name: String
  let colors: [String]
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: 3) {
        RoundedRectangle(cornerRadius: 6)
          .fill(LinearGradient(colors: colors.map { Color(cgColor: Backgrounds.cgColor($0)) }, startPoint: .topLeading, endPoint: .bottomTrailing))
          .frame(height: 34)
          .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 1))
        Text(name).font(.caption2).foregroundStyle(selected ? .primary : .secondary)
      }
    }
    .buttonStyle(.plain)
  }
}
