import Sparkle
import SwiftUI

/// In-app updates with Sparkle, from the appcast on the site
/// (`SUFeedURL`), each update checked against Rolling's EdDSA key
/// (`SUPublicEDKey`) and its Developer ID before it's installed. Only the
/// studio starts it; a build without a feed (`swift build`) has no updater.
@MainActor
final class Updates: ObservableObject {
  static let shared = Updates()

  private let controller: SPUStandardUpdaterController?
  @Published private(set) var canCheck = false
  private var watch: NSKeyValueObservation?

  private init() {
    let info = Bundle.main.infoDictionary
    guard Bundle.main.bundleURL.pathExtension == "app", info?["SUFeedURL"] != nil, info?["SUPublicEDKey"] != nil else {
      controller = nil
      return
    }
    controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    watch = controller?.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
      let can = updater.canCheckForUpdates
      Task { @MainActor in self?.canCheck = can }
    }
  }

  var available: Bool { controller != nil }

  /// Called once when the studio opens, so automatic checks run.
  func start() {}

  func check() { controller?.checkForUpdates(nil) }

  var automatic: Bool {
    get { controller?.updater.automaticallyChecksForUpdates ?? false }
    set {
      objectWillChange.send()
      controller?.updater.automaticallyChecksForUpdates = newValue
    }
  }

  var lastChecked: Date? { controller?.updater.lastUpdateCheckDate }
}
