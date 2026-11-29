import CoreImage
import Foundation

/// How the studio looks, in Settings › Appearance: its accent colour and
/// the backdrop around the video on the stage. Preferences: an unreadable
/// value falls back to the default.
enum Appearance {
  static let accentKey = "appearance.accent"
  static let stageKey = "appearance.stage"
  static let standardAccent = "#d9ad3c"
  static let standardStage = "#09090b"

  static var accent: String { saved(accentKey) ?? standardAccent }
  static var stage: String { saved(stageKey) ?? standardStage }

  /// Whether dark text reads better than white on the accent.
  static var accentIsLight: Bool {
    guard let c = KitHex.parse(accent) else { return true }
    return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b > 0.45
  }

  static var stageColor: CIColor {
    let c = KitHex.parse(stage) ?? (9 / 255, 9 / 255, 11 / 255)
    return CIColor(red: c.r, green: c.g, blue: c.b)
  }

  /// The accents offered first.
  static let accents = ["#d9ad3c", "#f97316", "#ef4444", "#ec4899", "#8b5cf6", "#3b82f6", "#06b6d4", "#22c55e", "#e4e4e7"]

  private static func saved(_ key: String) -> String? {
    guard let value = UserDefaults.standard.string(forKey: key), KitHex.parse(value) != nil else { return nil }
    return KitHex.normal(value)
  }
}
