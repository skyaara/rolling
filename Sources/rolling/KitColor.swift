import AppKit
import SwiftUI

/// A colour as `#rrggbb`, picked in the app: a swatch that opens a picker
/// with a saturation and brightness square, a hue strip, the hex, a palette,
/// the colours picked lately, and a dropper for any colour on screen.
struct KitColorWell: View {
  @Binding var hex: String
  /// Said by VoiceOver and the tooltip: "Word being said".
  let label: String
  @State private var open = false
  @State private var hovered = false

  var body: some View {
    Button { open.toggle() } label: {
      HStack(spacing: Kit.Space.m) {
        Text(KitHex.normal(hex).uppercased())
          .font(Kit.Font.value)
          .foregroundStyle(hovered || open ? Kit.Palette.foreground : Kit.Palette.mutedForeground)
        Rectangle()
          .fill(KitHex.color(hex))
          .frame(width: 22, height: 16)
          .overlay(Rectangle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
      }
      .padding(.leading, Kit.Space.m)
      .padding(.trailing, Kit.Space.xs + 1)
      .frame(height: Kit.Size.control - 4)
      .background(open ? Kit.Palette.accent : Kit.Palette.background)
      .overlay(Rectangle().strokeBorder(open ? Kit.Palette.ring : hovered ? Kit.Palette.borderStrong : Kit.Palette.border, lineWidth: 1))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .help("Choose the colour for \(label.lowercased())")
    .accessibilityLabel(label)
    .accessibilityValue(KitHex.normal(hex))
    .popover(isPresented: $open, arrowEdge: .leading) {
      KitColorPicker(hex: $hex)
    }
  }
}

/// The picker inside `KitColorWell`'s popover.
struct KitColorPicker: View {
  @Binding var hex: String
  /// Hue, saturation and brightness, 0 to 1, kept here so a grey keeps the
  /// hue it had while it is dragged through.
  @State private var h = 0.0
  @State private var s = 0.0
  @State private var v = 0.0
  @State private var typed = ""
  @AppStorage("colors.recent") private var recentList = ""
  @FocusState private var typing: Bool

  private static let width: CGFloat = 232

  /// A palette to start from: neutrals, then the colour wheel.
  static let palette = [
    "#ffffff", "#d4d4d8", "#a1a1aa", "#71717a", "#3f3f46", "#27272a", "#121217", "#000000",
    "#ef4444", "#f97316", "#f59e0b", "#ffd64a", "#a3e635", "#22c55e", "#14b8a6", "#06b6d4",
    "#0ea5e9", "#3b82f6", "#6366f1", "#8b5cf6", "#a855f7", "#d946ef", "#ec4899", "#f43f5e",
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      field
      hue
      HStack(spacing: Kit.Space.s) {
        Rectangle()
          .fill(KitHex.color(hex))
          .frame(width: Kit.Size.control, height: Kit.Size.control)
          .overlay(Rectangle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        TextField("", text: $typed)
          .textFieldStyle(.plain)
          .font(Kit.Font.value)
          .foregroundStyle(KitHex.parse(typed) == nil && typing ? Kit.Palette.danger : Kit.Palette.foreground)
          .focused($typing)
          .onSubmit { commitTyped() }
          .onChange(of: typing) { _, now in if !now { commitTyped() } }
          .padding(.horizontal, Kit.Space.m)
          .frame(maxWidth: .infinity, minHeight: Kit.Size.control)
          .background(Kit.Palette.background)
          .overlay(Rectangle().strokeBorder(typing ? Kit.Palette.ring : Kit.Palette.border, lineWidth: 1))
          .accessibilityLabel("Hex colour")
        KitIconButton(systemName: "eyedropper", help: "Pick a colour from anywhere on screen", bordered: true) { sample() }
      }
      swatches(Self.palette, title: nil)
      let recent = recentList.split(separator: ",").map(String.init)
      if !recent.isEmpty { swatches(recent, title: "Recent") }
    }
    .padding(Kit.Space.l)
    .frame(width: Self.width + Kit.Space.l * 2)
    .background(Kit.Palette.popover)
    .preferredColorScheme(.dark)
    .onAppear { load(hex) }
    .onChange(of: hex) { _, now in
      // A change from outside (a swatch, the dropper, a preset): follow it.
      if KitHex.normal(now) != KitHex.from(h: h, s: s, v: v) { load(now) }
    }
    .onDisappear { remember(hex) }
  }

  // MARK: Parts

  /// Saturation across, brightness up.
  private var field: some View {
    GeometryReader { geo in
      let size = geo.size
      ZStack(alignment: .topLeading) {
        Rectangle().fill(Color(hue: h, saturation: 1, brightness: 1))
        Rectangle().fill(LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing))
        Rectangle().fill(LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom))
        Circle()
          .strokeBorder(.white, lineWidth: 2)
          .background(Circle().fill(KitHex.color(hex)))
          .shadow(color: .black.opacity(0.5), radius: 2)
          .frame(width: 14, height: 14)
          .offset(x: s * size.width - 7, y: (1 - v) * size.height - 7)
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { drag in
          s = min(1, max(0, drag.location.x / size.width))
          v = min(1, max(0, 1 - drag.location.y / size.height))
          set()
        }
      )
    }
    .frame(width: Self.width, height: 150)
    .overlay(Rectangle().strokeBorder(Kit.Palette.border, lineWidth: 1))
    .accessibilityLabel("Saturation and brightness")
  }

  private var hue: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Rectangle().fill(
          LinearGradient(colors: stride(from: 0.0, through: 1, by: 1 / 6).map { Color(hue: $0, saturation: 1, brightness: 1) }, startPoint: .leading, endPoint: .trailing))
        Rectangle()
          .strokeBorder(.white, lineWidth: 2)
          .background(Rectangle().fill(Color(hue: h, saturation: 1, brightness: 1)))
          .shadow(color: .black.opacity(0.5), radius: 2)
          .frame(width: 8, height: 18)
          .offset(x: h * geo.size.width - 4)
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { drag in
          h = min(1, max(0, drag.location.x / geo.size.width))
          set()
        }
      )
    }
    .frame(width: Self.width, height: 14)
    .accessibilityLabel("Hue")
  }

  private func swatches(_ colours: [String], title: String?) -> some View {
    VStack(alignment: .leading, spacing: Kit.Space.xs) {
      if let title { Text(title).font(Kit.Font.caption).foregroundStyle(Kit.Palette.subtle) }
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(24), spacing: 4), count: 8), spacing: 4) {
        ForEach(colours, id: \.self) { colour in
          KitColorChip(hex: colour, chosen: KitHex.normal(colour) == KitHex.normal(hex)) { hex = KitHex.normal(colour) }
        }
      }
    }
  }

  // MARK: Changes

  private func load(_ value: String) {
    guard let rgb = KitHex.parse(value) else { return }
    let ns = NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, a: CGFloat = 0
    ns.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
    // A grey has no hue of its own: keep the one there was.
    if sat > 0.001, bri > 0.001 { h = hue }
    s = sat
    v = bri
    if !typing { typed = KitHex.normal(value).uppercased() }
  }

  private func set() {
    hex = KitHex.from(h: h, s: s, v: v)
    if !typing { typed = hex.uppercased() }
  }

  private func commitTyped() {
    guard let rgb = KitHex.parse(typed) else {
      typed = KitHex.normal(hex).uppercased()
      return
    }
    hex = KitHex.string(rgb)
    load(hex)
  }

  /// Picks a colour off the screen with macOS's own magnifier.
  private func sample() {
    NSColorSampler().show { picked in
      guard let picked = picked?.usingColorSpace(.sRGB) else { return }
      DispatchQueue.main.async {
        hex = KitHex.string((Double(picked.redComponent), Double(picked.greenComponent), Double(picked.blueComponent)))
      }
    }
  }

  private func remember(_ value: String) {
    let colour = KitHex.normal(value)
    guard KitHex.parse(colour) != nil else { return }
    var list = recentList.split(separator: ",").map(String.init).filter { $0 != colour }
    list.insert(colour, at: 0)
    recentList = list.prefix(8).joined(separator: ",")
  }
}

/// One colour to click in the picker's palette.
struct KitColorChip: View {
  let hex: String
  let chosen: Bool
  let pick: () -> Void
  @State private var hovered = false

  var body: some View {
    Button(action: pick) {
      Rectangle()
        .fill(KitHex.color(hex))
        .frame(width: 24, height: 24)
        .overlay(Rectangle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .overlay(Rectangle().strokeBorder(chosen ? Kit.Palette.ring : hovered ? Kit.Palette.borderStrong : .clear, lineWidth: 2).padding(-3))
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .help(hex.uppercased())
    .accessibilityLabel(hex.uppercased())
  }
}

/// `#rrggbb` colours: reading, writing and showing them.
enum KitHex {
  /// Red, green and blue from 0 to 1, from `#rgb` or `#rrggbb` (the `#`
  /// optional); nil for anything else.
  static func parse(_ text: String) -> (r: Double, g: Double, b: Double)? {
    var s = text.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("#") { s.removeFirst() }
    if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
    return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255)
  }

  static func string(_ rgb: (r: Double, g: Double, b: Double)) -> String {
    func byte(_ x: Double) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
    return String(format: "#%02x%02x%02x", byte(rgb.r), byte(rgb.g), byte(rgb.b))
  }

  /// The same colour written the one way: `#rrggbb`, lower case.
  static func normal(_ text: String) -> String { parse(text).map(string) ?? text }

  static func from(h: Double, s: Double, v: Double) -> String {
    let ns = NSColor(colorSpace: .sRGB, hue: h, saturation: s, brightness: v, alpha: 1)
    return string((Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent)))
  }

  static func color(_ text: String) -> Color {
    guard let rgb = parse(text) else { return Kit.Palette.background }
    return Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
  }
}
