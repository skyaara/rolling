import AppKit

/// How burned-in captions look, from the render options: typeface, weight,
/// size, the colours of words said, being said and still to come, the
/// plate behind them, and where they sit.
struct CaptionStyle {
  var family: String
  var weight: NSFont.Weight
  /// Times the default size.
  var size: Double
  var color: CGColor
  var highlight: CGColor
  var upcoming: Double
  var plate: CGColor
  var plateOpacity: Double
  /// Where lines sit unless one says otherwise.
  var place: CaptionPlace
  /// Letter spacing, in ems: open a touch for light words on dark, none
  /// for a monospaced face.
  var tracking: Double

  static let standardColor = "#ffffff"
  static let standardHighlight = "#ffd64a"
  static let standardPlate = "#121217"

  init(_ o: RenderOptions) {
    family = o.captionFont ?? "system"
    weight = Self.weights.first { $0.name == o.captionWeight }?.weight ?? .semibold
    size = min(2, max(0.5, o.captionSize ?? 1))
    color = Backgrounds.cgColor(o.captionColor ?? Self.standardColor)
    highlight = Backgrounds.cgColor(o.captionHighlight ?? Self.standardHighlight)
    upcoming = min(1, max(0, o.captionUpcoming ?? 0.62))
    plate = Backgrounds.cgColor(o.captionPlate ?? Self.standardPlate)
    plateOpacity = min(1, max(0, o.captionPlateOpacity ?? 0.9))
    place = (try? o.captionPosition.map(CaptionPlace.parse)) ?? .below
    tracking = family == "mono" ? 0 : ["serif", "Georgia", "Baskerville"].contains(family) ? 0.004 : 0.008
  }

  /// The typefaces offered by name: the system's four designs, then a few
  /// that come with every Mac. Any installed family works too.
  static let fonts: [(value: String, label: String)] = [
    ("system", "System"), ("rounded", "Rounded"), ("serif", "Serif"), ("mono", "Mono"),
    ("Avenir Next", "Avenir Next"), ("Helvetica Neue", "Helvetica Neue"), ("Futura", "Futura"), ("Gill Sans", "Gill Sans"),
    ("Optima", "Optima"), ("Georgia", "Georgia"), ("Baskerville", "Baskerville"), ("American Typewriter", "American Typewriter"),
    ("Marker Felt", "Marker Felt"), ("Chalkboard SE", "Chalkboard"),
  ]

  static let weights: [(name: String, weight: NSFont.Weight)] = [
    ("regular", .regular), ("medium", .medium), ("semibold", .semibold), ("bold", .bold), ("heavy", .heavy),
  ]

  /// The typeface at `points`, its weight as near as the family has.
  func font(_ points: Double) -> NSFont {
    let system = NSFont.systemFont(ofSize: points, weight: weight)
    let design: NSFontDescriptor.SystemDesign? = ["rounded": .rounded, "serif": .serif, "mono": .monospaced][family]
    if family == "system" { return system }
    if let design, let described = system.fontDescriptor.withDesign(design) {
      return NSFont(descriptor: described, size: points) ?? system
    }
    let described = NSFontDescriptor(fontAttributes: [.family: family, .traits: [NSFontDescriptor.TraitKey.weight: weight]])
    guard let found = NSFont(descriptor: described, size: points), found.familyName == family else { return system }
    return found
  }

  static func installed(_ family: String) -> Bool {
    fonts.contains { $0.value == family } || NSFontManager.shared.availableFontFamilies.contains(family)
  }

  /// Throws on a caption option that can't be drawn as asked.
  static func check(_ o: RenderOptions) throws {
    func hex(_ value: String?, _ flag: String) throws {
      guard let value else { return }
      guard KitHex.parse(value) != nil else { throw RollingError("--\(flag) takes a colour like #ffd64a") }
    }
    func unit(_ value: Double?, _ flag: String) throws {
      if let value, !(0...1).contains(value) { throw RollingError("--\(flag) takes 0 to 1") }
    }
    try hex(o.captionColor, "caption-color")
    try hex(o.captionHighlight, "caption-highlight")
    try hex(o.captionPlate, "caption-plate")
    try unit(o.captionUpcoming, "caption-upcoming")
    try unit(o.captionPlateOpacity, "caption-plate-opacity")
    if let size = o.captionSize, !(0.5...2).contains(size) { throw RollingError("--caption-size takes 0.5 to 2 (1 is the default size)") }
    if let weight = o.captionWeight, !weights.contains(where: { $0.name == weight }) {
      throw RollingError("--caption-weight takes " + weights.map(\.name).joined(separator: ", "))
    }
    if let position = o.captionPosition, (try? CaptionPlace.parse(position)) == nil {
      throw RollingError("--caption-position takes " + CaptionPlace.usage)
    }
    if let font = o.captionFont, !installed(font) {
      throw RollingError("no font family named \(font); try system, rounded, serif, mono, or one Font Book lists")
    }
  }
}
