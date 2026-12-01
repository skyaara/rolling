import Foundation

/// How a timed move eases from where it starts to where it ends: the
/// camera's zooms and pans, and the cursor's glides. Each takes the share
/// of the move's time gone, 0 to 1, to the share of the way gone.
enum Curve: String, CaseIterable, Codable {
  /// Off at once and eases in to land: direct, without a lazy start. The
  /// camera's default.
  case snap
  /// Eases out of the start and into the end, evenly.
  case smooth
  /// Starts slow, ends at speed.
  case easeIn = "ease-in"
  /// Starts at speed, slows to the end.
  case easeOut = "ease-out"
  case linear
  /// A person's reach: no sudden start or stop, fastest halfway. The
  /// cursor's default.
  case natural
  /// For the camera, two springs in a row that settle without overshoot,
  /// and retarget smoothly mid-move; for the cursor, `natural`.
  case spring
  /// No move: there at once.
  case cut

  static var names: String { allCases.map(\.rawValue).joined(separator: ", ") }

  /// The curve called `name`, nil for none; an unknown name is an error.
  static func named(_ name: String?) throws -> Curve? {
    guard let name else { return nil }
    guard let curve = Curve(rawValue: name.lowercased()) else {
      throw RollingError("no curve called \"\(name)\"; try \(names)")
    }
    return curve
  }

  func callAsFunction(_ u: Double) -> Double {
    let u = min(1, max(0, u))
    switch self {
    case .snap: return 1 - pow(1 - u, 4)
    case .smooth: return u < 0.5 ? 4 * u * u * u : 1 - pow(2 - 2 * u, 3) / 2
    case .easeIn: return u * u * u
    case .easeOut: return 1 - pow(1 - u, 3)
    case .linear: return u
    case .natural, .spring: return u * u * u * (10 - 15 * u + 6 * u * u)
    case .cut: return 1
    }
  }
}

/// How long a camera move takes, and its curve.
struct Motion: Equatable {
  var seconds: Double
  var curve: Curve

  /// The camera's default: quick and direct.
  static let standard = Motion(seconds: 0.35, curve: .snap)

  /// How long the move really takes: none for a cut.
  var length: Double { curve == .cut ? 0 : max(0.01, seconds) }

  /// The render options' motion: `zoomTime` and `zoomCurve` over the default.
  static func of(_ o: RenderOptions) throws -> Motion {
    Motion(seconds: o.zoomTime ?? standard.seconds, curve: try Curve.named(o.zoomCurve) ?? standard.curve)
  }
}
