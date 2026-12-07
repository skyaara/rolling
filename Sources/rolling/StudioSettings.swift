import AppKit
import SwiftUI

/// The studio's settings, shown in the panel beside the stage (the gear,
/// or ⌘,): the recording happening now, where recordings are saved and the
/// space left there, when live recordings stop by themselves, the studio's
/// appearance, the command and skill for agents, and updates. The stops are
/// the same ones `rolling settings` shows and every recording reads.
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
  }

  /// Follows the live recording and the disk once a second while shown.
  func watch() {
    refresh()
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
  }

  func unwatch() {
    timer?.invalidate()
    timer = nil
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

/// The settings, block by block, for the panel's scroll view.
struct SettingsView: View {
  @ObservedObject var model: SettingsModel
  @AppStorage(Appearance.accentKey) private var accent = Appearance.standardAccent
  @AppStorage(Appearance.stageKey) private var stage = Appearance.standardStage

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      now
      folder
      limits
      appearance
      commandLine
      updates
    }
    .onAppear { model.watch() }
    .onDisappear { model.unwatch() }
  }

  // MARK: Now

  private var now: some View {
    KitSection(title: "Recording") {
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
            .help("Stops and saves it")
        }
      } else {
        Text("Not recording").font(Kit.Font.body).foregroundStyle(Kit.Palette.mutedForeground)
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
    KitSection(title: "Stop recording") {
      KitNote(text: "A live recording stops and saves after:")
      KitField(label: "Longest") {
        KitDropdown(selection: model.binding(\.maxMinutes, 30), options: Self.choices([5, 10, 15, 20, 30, 45, 60, 90, 120, 240, 480], keeping: model.settings.max, label: Self.minutes))
      }
      KitField(label: "Idle for") {
        KitDropdown(selection: model.binding(\.idleMinutes, 10), options: Self.choices([0, 1, 2, 5, 10, 15, 30, 60], keeping: model.settings.idle) { $0 == 0 ? "Never" : Self.minutes($0) })
      }
      KitToggle(label: "Screen locked", isOn: model.binding(\.stopWhenLocked, true))
      KitField(label: "Disk space left") {
        KitDropdown(selection: model.binding(\.keepFreeGB, 1), options: Self.choices([0.5, 1, 2, 5, 10, 20, 50], keeping: model.settings.keepFree) { String(format: "%g GB", $0) })
      }
      KitNote(text: "And always on sleep, quit or a closed window.")
        .fixedSize(horizontal: false, vertical: true)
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
      if let free = model.free {
        let needed = model.settings.limits.toStart
        KitStatus(
          text: "\(Disk.size(free)) free" + (free < needed ? "; \(Disk.size(needed)) needed to record" : ""),
          tone: free < needed ? .warning : .quiet)
      }
      HStack(spacing: Kit.Space.s) {
        Button("Choose…") { model.studio.chooseFolder() }
          .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
        Button("Show in Finder") { model.studio.revealFolder() }
          .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
      }
    }
  }

  // MARK: Command line

  @ObservedObject private var setup = AgentSetup.shared

  private var commandLine: some View {
    KitSection(title: "Agents") {
      KitField(label: "rolling command") {
        installed(setup.cliReady) { setup.installCLI() }
      }
      KitField(label: "Agent skill") {
        installed(setup.skill) { setup.installSkill() }
      }
      if let message = setup.message {
        KitNote(text: message).fixedSize(horizontal: false, vertical: true)
      }
    }
    .onAppear { setup.refresh() }
  }

  private func installed(_ done: Bool, install: @escaping () -> Void) -> some View {
    Group {
      if done {
        Text("Installed").font(Kit.Font.value).foregroundStyle(Kit.Palette.primary)
      } else {
        Button("Install", action: install).buttonStyle(KitButtonStyle(kind: .outline))
      }
    }
  }

  // MARK: Updates

  @ObservedObject private var updater = Updates.shared

  private var updates: some View {
    KitSection(title: "Updates") {
      KitField(label: "Version") {
        Text(Help.version).font(Kit.Font.value).foregroundStyle(Kit.Palette.mutedForeground)
      }
      if updater.available {
        KitToggle(label: "Check automatically", isOn: Binding(get: { updater.automatic }, set: { updater.automatic = $0 }))
        if let release = updater.waiting {
          KitStatus(text: "Rolling \(release.version) is ready to install", tone: .quiet)
          Button("Show update") { updater.panel = true }
            .buttonStyle(KitButtonStyle(kind: .primary, wide: true))
        } else {
          if let checked = updater.lastChecked {
            KitNote(text: "Last checked \(checked.formatted(.relative(presentation: .named)))")
          }
          Button("Check for updates") { updater.check() }
            .buttonStyle(KitButtonStyle(kind: .outline, wide: true))
            .disabled(!updater.canCheck)
        }
      } else {
        KitNote(text: "This build doesn't update itself.")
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
