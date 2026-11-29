import AppKit
import SwiftUI

/// The studio's Settings window (⌘,): when live recordings stop by
/// themselves, the recording happening now, and the save folder. The limits
/// are the same ones `rolling settings` shows and every recording reads.
@MainActor
enum SettingsWindow {
  private static var window: NSWindow?

  static func show(studio: StudioModel) {
    if let window {
      window.makeKeyAndOrderFront(nil)
      return
    }
    let model = SettingsModel(studio: studio)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 460, height: 700),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.title = "Settings"
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = NSColor(Kit.Palette.sidebar)
    window.isReleasedWhenClosed = false
    window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
    window.setContentSize(NSSize(width: 460, height: 700))
    window.contentMinSize = NSSize(width: 420, height: 480)
    KitWindowChrome.install(on: window)
    window.center()
    window.makeKeyAndOrderFront(nil)
    Self.window = window
  }
}

@MainActor
final class SettingsModel: ObservableObject {
  /// The saved limits; a change is saved at once.
  @Published var settings = RecordingSettings.load() {
    didSet {
      guard settings != oldValue, !reloading else { return }
      do {
        try settings.save()
        error = nil
      } catch {
        self.error = "\(error)"
      }
    }
  }
  @Published private(set) var live: LiveStatus?
  @Published private(set) var free: Int64?
  @Published private(set) var error: String?
  let studio: StudioModel
  private var timer: Timer?
  private var reloading = false

  init(studio: StudioModel) {
    self.studio = studio
    refresh()
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
  }

  /// Reads the live recording, the space free and, when `rolling settings`
  /// changed them, the limits.
  func refresh() {
    live = LiveStatus.now()
    free = Disk.free(Library.folder)
    let saved = RecordingSettings.load()
    if saved != settings {
      reloading = true
      settings = saved
      reloading = false
    }
  }

  /// Stops the live recording as `rolling stop` does; it keeps what it
  /// recorded and renders it.
  func stop() {
    guard let live, live.running, live.current.phase.stoppable else { return }
    kill(live.current.pid, SIGINT)
  }

  func binding<T>(_ path: WritableKeyPath<RecordingSettings, T?>, _ fallback: T) -> Binding<T> {
    Binding(get: { self.settings[keyPath: path] ?? fallback }, set: { self.settings[keyPath: path] = $0 })
  }
}

struct SettingsView: View {
  @ObservedObject var model: SettingsModel
  @AppStorage(Appearance.accentKey) private var accent = Appearance.standardAccent
  @AppStorage(Appearance.stageKey) private var stage = Appearance.standardStage

  var body: some View {
    VStack(spacing: 0) {
      KitBar {
        Spacer()
        Text("Settings").font(Kit.Font.title).foregroundStyle(Kit.Palette.foreground)
        Spacer()
      }
      .background(Kit.Palette.sidebar)
      KitRule()
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          now
          limits
          appearance
          folder
        }
        .id(accent)
      }
    }
    .background(Kit.Palette.sidebar)
    .ignoresSafeArea()
    .preferredColorScheme(.dark)
    .tint(Kit.Palette.primary)
  }

  // MARK: Now

  private var now: some View {
    KitSection(title: "Now") {
      if let live = model.live {
        HStack(alignment: .firstTextBaseline, spacing: Kit.Space.m) {
          Rectangle().fill(dot(live)).frame(width: 6, height: 6)
          Text(live.line).font(Kit.Font.body).foregroundStyle(Kit.Palette.foreground)
            .fixedSize(horizontal: false, vertical: true)
        }
        if live.running, live.current.phase == .rendering {
          KitProgress(value: live.current.progress ?? 0)
        }
        if live.running, live.current.phase.stoppable {
          Button("Stop recording") { model.stop() }
            .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
            .help("Stops it as `rolling stop` does: it keeps what it recorded and renders it")
        }
      } else {
        Text("Not recording").font(Kit.Font.body).foregroundStyle(Kit.Palette.mutedForeground)
      }
      if let free = model.free {
        let needed = model.settings.limits.toStart
        KitStatus(
          text: "\(Disk.size(free)) free for recordings" + (free < needed ? ", too little to start one (\(Disk.size(needed)))" : ""),
          tone: free < needed ? .warning : .quiet)
      }
    }
  }

  private func dot(_ live: LiveStatus) -> Color {
    guard live.running else { return live.current.phase.safe ? Kit.Palette.subtle : Kit.Palette.warning }
    switch live.current.phase {
    case .recording: return Kit.Palette.danger
    case .failed: return Kit.Palette.warning
    case .done: return Kit.Palette.success
    default: return Kit.Palette.primary
    }
  }

  // MARK: Limits

  private var limits: some View {
    KitSection(title: "Safety guards") {
      KitNote(text: "Every recording stops by itself, and keeps what it recorded, when one of these is reached:")
        .fixedSize(horizontal: false, vertical: true)
      KitField(label: "Longest recording") {
        KitDropdown(selection: model.binding(\.maxMinutes, 30), options: Self.choices([5, 10, 15, 20, 30, 45, 60, 90, 120, 240, 480], keeping: model.settings.max, label: Self.minutes))
      }
      KitField(label: "With nothing happening for") {
        KitDropdown(selection: model.binding(\.idleMinutes, 10), options: Self.choices([0, 1, 2, 5, 10, 15, 30, 60], keeping: model.settings.idle) { $0 == 0 ? "Never" : Self.minutes($0) })
      }
      KitToggle(label: "When the screen stays locked", isOn: model.binding(\.stopWhenLocked, true))
      KitField(label: "Keep free on the disk") {
        KitDropdown(selection: model.binding(\.keepFreeGB, 1), options: Self.choices([0.5, 1, 2, 5, 10, 20, 50], keeping: model.settings.keepFree) { String(format: "%g GB", $0) })
      }
      KitNote(text: "Also when the Mac sleeps, the window closes, or the app quits. A recording that stops keeps what it recorded and renders it.")
        .fixedSize(horizontal: false, vertical: true)
      KitNote(text: "These apply to every recording, from the command line, scripts and agents alike. One recording can change them with its own flags:")
        .fixedSize(horizontal: false, vertical: true)
      Text("rolling record --max SECONDS --idle-stop SECONDS")
        .font(Kit.Font.mono(11)).foregroundStyle(Kit.Palette.mutedForeground)
        .lineLimit(1).minimumScaleFactor(0.8)
      if let error = model.error {
        KitStatus(text: error, tone: .warning)
      }
      Button("Reset to defaults") { model.settings = RecordingSettings() }
        .buttonStyle(KitButtonStyle(kind: .ghost, wide: true))
        .disabled(model.settings == RecordingSettings())
    }
  }

  // MARK: Appearance

  private var appearance: some View {
    KitSection(title: "Appearance") {
      KitField(label: "Accent") {
        KitColorWell(hex: $accent, label: "Accent")
      }
      HStack(spacing: Kit.Space.s) {
        ForEach(Appearance.accents, id: \.self) { colour in
          KitColorChip(hex: colour, chosen: KitHex.normal(accent) == colour) { accent = colour }
        }
      }
      KitField(label: "Behind the video") {
        KitColorWell(hex: $stage, label: "Behind the video")
      }
      Button("Reset appearance") {
        accent = Appearance.standardAccent
        stage = Appearance.standardStage
      }
      .buttonStyle(KitButtonStyle(kind: .ghost, wide: true))
      .disabled(KitHex.normal(accent) == Appearance.standardAccent && KitHex.normal(stage) == Appearance.standardStage)
    }
  }

  // MARK: Folder

  private var folder: some View {
    KitSection(title: "Save folder") {
      Text((model.studio.root.path as NSString).abbreviatingWithTildeInPath)
        .font(Kit.Font.value).foregroundStyle(Kit.Palette.mutedForeground)
        .lineLimit(1).truncationMode(.head)
      HStack(spacing: Kit.Space.s) {
        Button("Choose…") { model.studio.chooseFolder() }
          .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
        Button("Show in Finder") { model.studio.revealFolder() }
          .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
      }
    }
  }

  // MARK: Choices

  static func minutes(_ m: Double) -> String {
    m >= 60 && m.truncatingRemainder(dividingBy: 60) == 0 ? "\(Int(m / 60)) h" : String(format: "%g min", m)
  }

  /// The usual choices, plus the saved value when `rolling settings` set one
  /// that isn't among them.
  static func choices(_ values: [Double], keeping current: Double, label: (Double) -> String) -> [(Double, String)] {
    let all = values.contains(current) ? values : (values + [current]).sorted()
    return all.map { ($0, label($0)) }
  }
}
