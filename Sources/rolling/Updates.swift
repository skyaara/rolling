import Sparkle
import SwiftUI

/// In-app updates with Sparkle, from the appcast on the site
/// (`SUFeedURL`), each update checked against Rolling's EdDSA key
/// (`SUPublicEDKey`) and its Developer ID before it's installed.
///
/// Sparkle finds, downloads, checks and installs; everything the person
/// sees is Rolling's own: a pill in the studio's header when an update is
/// waiting, a panel over the window with its notes and progress, and a line
/// in Settings. No Sparkle window or system dialog appears (`InAppDriver`).
/// Only the studio starts it; a build without a feed (`swift build`) has no
/// updater.
@MainActor
final class Updates: ObservableObject {
  static let shared = Updates()

  /// An update as the appcast describes it.
  struct Release: Equatable {
    let version: String
    let notes: [String]
    let bytes: UInt64
    let date: Date?
  }

  enum Phase {
    case idle
    /// Asked for by the person; `cancel` stops it.
    case checking(cancel: () -> Void)
    /// Found and waiting on the person; `reply` takes their choice.
    case available(Release, reply: (SPUUserUpdateChoice) -> Void)
    case downloading(Release, fraction: Double?, cancel: () -> Void)
    case extracting(Release, fraction: Double)
    case installing(Release)
    /// The newest is already here (only after a check the person asked for).
    case current
    case failed(String)
  }

  @Published private(set) var phase = Phase.idle
  /// Whether the update panel is over the window.
  @Published var panel = false
  /// Read from Sparkle each time, so a menu or button is never left on a
  /// stale answer; `tick` redraws views when Sparkle says it changed.
  var canCheck: Bool { updater?.canCheckForUpdates ?? false }
  @Published private var tick = 0
  @Published private(set) var lastChecked: Date?

  private var updater: SPUUpdater?
  private var driver: InAppDriver?
  private var watch: NSKeyValueObservation?
  /// The release being shown, kept from finding it through installing it.
  private var release: Release?
  private var expected: UInt64 = 0
  private var received: UInt64 = 0

  var available: Bool { updater != nil }

  /// Whether "Check for updates" can do something now: check, or show the update already found.
  var actionable: Bool { canCheck || waiting != nil }

  /// Called once when the studio opens: starts Sparkle, which then checks
  /// on its own schedule.
  func start() {
    let info = Bundle.main.infoDictionary
    guard updater == nil, Bundle.main.bundleURL.pathExtension == "app", info?["SUFeedURL"] != nil,
      info?["SUPublicEDKey"] != nil
    else { return }
    let driver = InAppDriver(owner: self)
    let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
    self.driver = driver
    self.updater = updater
    watch = updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in self?.tick += 1 }
    }
    do {
      try updater.start()
    } catch {
      phase = .failed("Updates couldn't start: \(error.localizedDescription)")
    }
    lastChecked = updater.lastUpdateCheckDate
  }

  /// Checks now, showing the panel. With an update already found, shows it.
  func check() {
    if case .available = phase { panel = true; return }
    guard let updater, updater.canCheckForUpdates else { panel = true; return }
    updater.checkForUpdates()
  }

  var automatic: Bool {
    get { updater?.automaticallyChecksForUpdates ?? false }
    set {
      objectWillChange.send()
      updater?.automaticallyChecksForUpdates = newValue
    }
  }

  /// The version waiting, for the header's pill: found, downloading or installing.
  var waiting: Release? {
    switch phase {
    case .available(let r, _), .downloading(let r, _, _), .extracting(let r, _), .installing(let r): return r
    default: return nil
    }
  }

  // MARK: The person's choices

  func install() {
    guard case .available(_, let reply) = phase else { return }
    reply(.install)
  }

  /// Keeps the update for later: the pill stays until it's installed or skipped.
  func later() {
    panel = false
    switch phase {
    case .current, .failed: phase = .idle
    default: break
    }
  }

  func skip() {
    guard case .available(_, let reply) = phase else { return }
    reply(.skip)
    phase = .idle
    panel = false
  }

  func cancel() {
    switch phase {
    case .checking(let cancel), .downloading(_, _, let cancel): cancel()
    default: break
    }
    phase = .idle
    panel = false
  }

  // MARK: From Sparkle, through InAppDriver

  fileprivate func checking(cancel: @escaping () -> Void) {
    phase = .checking(cancel: cancel)
    panel = true
  }

  fileprivate func found(_ item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
    let found = Release(
      version: item.displayVersionString, notes: Self.notes(item.itemDescription),
      bytes: item.contentLength, date: item.date)
    release = found
    lastChecked = updater?.lastUpdateCheckDate ?? Date()
    phase = .available(found, reply: reply)
    // One the person asked for opens the panel; one found on schedule waits
    // in the header until they look.
    if state.userInitiated { panel = true }
  }

  fileprivate func notFound() {
    lastChecked = updater?.lastUpdateCheckDate ?? Date()
    phase = .current
  }

  fileprivate func failed(_ error: Error) {
    lastChecked = updater?.lastUpdateCheckDate ?? lastChecked
    phase = .failed(error.localizedDescription)
  }

  fileprivate func downloading(cancel: @escaping () -> Void) {
    expected = 0
    received = 0
    phase = .downloading(release ?? Release(version: "", notes: [], bytes: 0, date: nil), fraction: nil, cancel: cancel)
  }

  fileprivate func expect(_ length: UInt64) {
    expected = length
    progress()
  }

  fileprivate func receive(_ length: UInt64) {
    received += length
    progress()
  }

  private func progress() {
    guard case .downloading(let r, _, let cancel) = phase else { return }
    let total = expected > 0 ? expected : r.bytes
    phase = .downloading(r, fraction: total > 0 ? min(1, Double(received) / Double(total)) : nil, cancel: cancel)
  }

  fileprivate func extracting(_ fraction: Double) {
    phase = .extracting(release ?? Release(version: "", notes: [], bytes: 0, date: nil), fraction: fraction)
  }

  fileprivate func installing() {
    phase = .installing(release ?? Release(version: "", notes: [], bytes: 0, date: nil))
    panel = true
  }

  fileprivate func dismissed() {
    switch phase {
    case .current, .failed: break
    default: phase = .idle
    }
  }

  fileprivate func focus() { panel = true }

  /// The appcast's notes, one line each: its list items, or its paragraphs.
  static func notes(_ html: String?) -> [String] {
    guard let html, !html.isEmpty else { return [] }
    let unescape: (String) -> String = {
      $0.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
        .replacingOccurrences(of: "&amp;", with: "&")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var items: [String] = []
    if let regex = try? NSRegularExpression(pattern: "<(li|p)[^>]*>([\\s\\S]*?)</\\1>", options: [.caseInsensitive]) {
      let ns = html as NSString
      for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
        items.append(unescape(ns.substring(with: match.range(at: 2))))
      }
    }
    if items.isEmpty { items = unescape(html).split(separator: "\n").map { String($0) } }
    return items.filter { !$0.isEmpty }
  }
}

/// Sparkle's side of the conversation, passed on to `Updates`. Every call
/// arrives on the main thread. Nothing here opens a window.
@MainActor
private final class InAppDriver: NSObject, SPUUserDriver {
  weak var owner: Updates?

  init(owner: Updates) { self.owner = owner }

  func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
    // Settings has the switch; checking is on until it's turned off.
    reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
  }

  func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
    owner?.checking(cancel: cancellation)
  }

  func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
    owner?.found(appcastItem, state: state, reply: reply)
  }

  func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}

  func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

  func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
    owner?.notFound()
    acknowledgement()
  }

  func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
    owner?.failed(error)
    acknowledgement()
  }

  func showDownloadInitiated(cancellation: @escaping () -> Void) {
    owner?.downloading(cancel: cancellation)
  }

  func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
    owner?.expect(expectedContentLength)
  }

  func showDownloadDidReceiveData(ofLength length: UInt64) {
    owner?.receive(length)
  }

  func showDownloadDidStartExtractingUpdate() {
    owner?.extracting(0)
  }

  func showExtractionReceivedProgress(_ progress: Double) {
    owner?.extracting(progress)
  }

  func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
    // The person already chose to install it; it relaunches straight away.
    owner?.installing()
    reply(.install)
  }

  func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
    owner?.installing()
  }

  func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
    acknowledgement()
  }

  func showUpdateInFocus() {
    owner?.focus()
  }

  func dismissUpdateInstallation() {
    owner?.dismissed()
  }
}

// MARK: Views

/// The header's pill while an update waits: its version, or how far its
/// download has come. It opens the panel.
struct UpdatePill: View {
  @ObservedObject var updates = Updates.shared
  @State private var hovering = false

  var body: some View {
    if let release = updates.waiting {
      Button { updates.panel = true } label: {
        HStack(spacing: Kit.Space.xs) {
          Image(systemName: "arrow.down.circle.fill").font(.system(size: 11, weight: .semibold))
          Text(label(release)).font(Kit.Font.value)
        }
        .foregroundStyle(Kit.Palette.primary)
        .padding(.horizontal, Kit.Space.m)
        .frame(height: Kit.Size.control)
        .overlay(Rectangle().strokeBorder(Kit.Palette.primary.opacity(hovering ? 0.8 : 0.45), lineWidth: 1))
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { hovering = $0 }
      .help("Rolling \(release.version) is ready to install")
      .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
  }

  private func label(_ release: Release) -> String {
    switch updates.phase {
    case .downloading(_, let fraction, _): return fraction.map { "Updating \(Int($0 * 100))%" } ?? "Updating…"
    case .extracting, .installing: return "Installing…"
    default: return "Update to \(release.version)"
    }
  }

  typealias Release = Updates.Release
}

/// The update panel, over the window like Rolling's other dialogs: what's
/// new and Install, the download's progress, or how a check came out.
struct UpdatePanel: View {
  @ObservedObject var updates = Updates.shared
  @State private var shown = false

  var body: some View {
    ZStack {
      Color.black.opacity(shown ? 0.55 : 0)
        .contentShape(Rectangle())
        .onTapGesture { if closable { updates.later() } }
      VStack(alignment: .leading, spacing: Kit.Space.l) {
        content
      }
      .padding(Kit.Space.xxl)
      .frame(width: 440)
      .background(Kit.Palette.popover, ignoresSafeAreaEdges: [])
      .overlay(Rectangle().strokeBorder(Kit.Palette.borderStrong, lineWidth: 1))
      .shadow(color: .black.opacity(0.55), radius: 40, y: 18)
      .scaleEffect(shown ? 1 : 0.96)
      .offset(y: shown ? 0 : 10)
      .opacity(shown ? 1 : 0)
    }
    .onAppear { withAnimation(.smooth(duration: 0.22)) { shown = true } }
  }

  private var closable: Bool {
    switch updates.phase {
    case .extracting, .installing: return false
    default: return true
    }
  }

  @ViewBuilder private var content: some View {
    switch updates.phase {
    case .idle:
      heading("Updates", detail: "Rolling \(Help.shortVersion)")
      buttons { Button("Close") { updates.later() }.buttonStyle(KitButtonStyle(kind: .outline)).keyboardShortcut(.cancelAction) }
    case .checking:
      heading("Checking for updates…", detail: "Rolling \(Help.shortVersion)")
      KitProgress(value: nil)
      buttons { Button("Cancel") { updates.cancel() }.buttonStyle(KitButtonStyle(kind: .outline)).keyboardShortcut(.cancelAction) }
    case .current:
      heading("Rolling is up to date", detail: "\(Help.shortVersion) is the newest version.")
      buttons { Button("OK") { updates.later() }.buttonStyle(KitButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction) }
    case .failed(let message):
      heading("Couldn't check for updates", detail: message)
      buttons {
        Button("Close") { updates.later() }.buttonStyle(KitButtonStyle(kind: .outline)).keyboardShortcut(.cancelAction)
        Button("Try again") { updates.check() }.buttonStyle(KitButtonStyle(kind: .primary)).disabled(!updates.canCheck)
      }
    case .available(let release, _):
      heading("Rolling \(release.version) is here", detail: detail(release))
      notes(release)
      HStack(spacing: Kit.Space.m) {
        Button("Skip this version") { updates.skip() }.buttonStyle(KitButtonStyle(kind: .ghost))
        Spacer(minLength: Kit.Space.m)
        Button("Later") { updates.later() }.buttonStyle(KitButtonStyle(kind: .outline)).keyboardShortcut(.cancelAction)
        Button("Install and reopen") { updates.install() }.buttonStyle(KitButtonStyle(kind: .primary))
          .keyboardShortcut(.defaultAction)
      }
      .padding(.top, Kit.Space.s)
    case .downloading(let release, let fraction, _):
      heading("Downloading Rolling \(release.version)", detail: fraction.map { "\(Int($0 * 100))% of \(size(release.bytes))" } ?? size(release.bytes))
      KitProgress(value: fraction)
      buttons {
        Button("Cancel") { updates.cancel() }.buttonStyle(KitButtonStyle(kind: .outline))
        Button("Hide") { updates.later() }.buttonStyle(KitButtonStyle(kind: .ghost)).keyboardShortcut(.cancelAction)
      }
    case .extracting(let release, let fraction):
      heading("Getting Rolling \(release.version) ready", detail: "Checking its signature, then unpacking it.")
      KitProgress(value: fraction)
    case .installing(let release):
      heading("Installing Rolling \(release.version)", detail: "Rolling closes and opens again on its own in a moment.")
      KitProgress(value: nil)
    }
  }

  private func heading(_ title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: Kit.Space.s) {
      Text(title).font(Kit.Font.sans(16, .semibold)).foregroundStyle(Kit.Palette.foreground)
        .fixedSize(horizontal: false, vertical: true)
      Text(detail).font(Kit.Font.body).foregroundStyle(Kit.Palette.mutedForeground)
        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private func notes(_ release: Updates.Release) -> some View {
    if !release.notes.isEmpty {
      VStack(alignment: .leading, spacing: Kit.Space.s) {
        Text("What's new").font(Kit.Font.label).foregroundStyle(Kit.Palette.subtle)
        ScrollView {
          VStack(alignment: .leading, spacing: Kit.Space.s) {
            ForEach(Array(release.notes.enumerated()), id: \.offset) { _, note in
              HStack(alignment: .firstTextBaseline, spacing: Kit.Space.s) {
                Rectangle().fill(Kit.Palette.primary).frame(width: 4, height: 4).offset(y: -3)
                Text(note).font(Kit.Font.body).foregroundStyle(Kit.Palette.foreground)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(Kit.Space.l)
        }
        .frame(maxHeight: 220)
        .fixedSize(horizontal: false, vertical: true)
        .background(Kit.Palette.background, ignoresSafeAreaEdges: [])
        .overlay(Rectangle().strokeBorder(Kit.Palette.border, lineWidth: 1))
      }
    }
  }

  private func buttons<B: View>(@ViewBuilder _ content: () -> B) -> some View {
    HStack(spacing: Kit.Space.m) {
      Spacer(minLength: 0)
      content()
    }
    .padding(.top, Kit.Space.s)
  }

  private func detail(_ release: Updates.Release) -> String {
    var parts = ["You have \(Help.shortVersion)."]
    if release.bytes > 0 { parts.append("\(size(release.bytes)) download.") }
    return parts.joined(separator: " ")
  }

  private func size(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
  }
}
