import SwiftUI

/// The `rolling` command and the agent skill, as the studio offers them: in
/// the welcome's "Let agents make videos" step and in Settings. Both install
/// exactly what `rolling install-cli` and `rolling skill install` do.
@MainActor
final class AgentSetup: ObservableObject {
  static let shared = AgentSetup()

  @Published private(set) var cli = Install.CLIState.missing
  /// Whether a new terminal finds ~/.local/bin; nil until the login shell has said.
  @Published private(set) var onPath: Bool?
  @Published private(set) var skill = false
  /// A folder on a new terminal's PATH whose `rolling` already runs this
  /// app, Homebrew's among them; nil if there's none.
  @Published private(set) var linked: String?
  @Published private(set) var message: String?

  /// Whether the command is there and runs this app.
  var cliReady: Bool { (cli == .current && onPath != false) || linked != nil }

  func refresh() {
    cli = Install.cliState()
    skill = Install.skillTargets.allSatisfy { Install.skillState(in: $0.dir) == .current }
    let bin = Install.defaultBin
    Task.detached(priority: .utility) {
      let path = Install.shellPath()
      let found = path.isEmpty ? nil : Install.onPath(bin, path: path)
      let linked = Install.linkedCommand(path: path)
      await MainActor.run {
        self.onPath = found
        self.linked = linked
      }
    }
  }

  func installCLI() {
    do {
      try Install.installCLI()
      if onPath == false, let rc = try Install.addToShellPath(Install.defaultBin) {
        message = "Added ~/.local/bin to the PATH in \((rc.path as NSString).abbreviatingWithTildeInPath). Open a new terminal to use it."
      } else {
        message = nil
      }
    } catch {
      message = "\(error)"
    }
    refresh()
  }

  func installSkill() {
    do {
      for target in Install.skillTargets { try Install.installSkill(in: target.dir) }
      message = nil
    } catch {
      message = "\(error)"
    }
    refresh()
  }
}
