import AppKit
import SwiftUI

/// demorec's design kit: shadcn/ui's default dark theme (zinc, new-york)
/// in SwiftUI. The tokens carry shadcn's names and values, and each control
/// copies its shadcn namesake: Button, Slider, Switch, Tabs, Select, Badge,
/// Progress and the sidebar menu. Sizes are shadcn's small variants, which
/// suit a desktop panel.
enum Kit {
  // MARK: Tokens

  /// shadcn's dark `:root` variables, zinc base.
  enum Palette {
    static let background = hex(0x09090b)  // zinc-950
    static let foreground = hex(0xfafafa)  // zinc-50
    static let card = hex(0x09090b)
    static let primary = hex(0xfafafa)
    static let primaryForeground = hex(0x18181b)  // zinc-900
    static let secondary = hex(0x27272a)  // zinc-800
    static let muted = hex(0x27272a)
    static let mutedForeground = hex(0xa1a1aa)  // zinc-400
    static let accent = hex(0x27272a)
    static let border = hex(0x27272a)
    static let input = hex(0x27272a)
    static let ring = hex(0xd4d4d8)  // zinc-300
    /// The sidebar's own variables.
    static let sidebar = hex(0x18181b)
    static let sidebarAccent = hex(0x27272a)
    static let sidebarBorder = hex(0x27272a)
    /// Quieter than muted-foreground: hints and secondary numbers.
    static let subtle = hex(0x71717a)  // zinc-500
    static let success = hex(0x22c55e)  // green-500
    static let warning = hex(0xf59e0b)  // amber-500

    static func hex(_ v: UInt32) -> Color {
      Color(.sRGB, red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
  }

  /// Tailwind's spacing scale, in points (1 = 4 pt).
  enum Space {
    static let xxs: CGFloat = 2  // 0.5
    static let xs: CGFloat = 4  // 1
    static let s: CGFloat = 6  // 1.5
    static let m: CGFloat = 8  // 2
    static let l: CGFloat = 12  // 3
    static let xl: CGFloat = 16  // 4
    static let xxl: CGFloat = 24  // 6
  }

  /// `--radius: 0.5rem` and the sizes shadcn derives from it.
  enum Radius {
    static let sm: CGFloat = 4
    static let md: CGFloat = 6
    static let lg: CGFloat = 8
    static let xl: CGFloat = 12
  }

  enum Size {
    /// `h-8`, shadcn's small control.
    static let control: CGFloat = 32
    static let row: CGFloat = 32
    static let panel: CGFloat = 300
    static let sidebar: CGFloat = 232
  }

  /// `text-sm` / `text-xs`, set a point smaller as macOS text reads larger.
  enum Font {
    static let title = SwiftUI.Font.system(size: 14, weight: .semibold)
    static let body = SwiftUI.Font.system(size: 13)
    static let label = SwiftUI.Font.system(size: 13, weight: .medium)
    static let value = SwiftUI.Font.system(size: 12).monospacedDigit()
    static let caption = SwiftUI.Font.system(size: 12)
    static let section = SwiftUI.Font.system(size: 12, weight: .medium)
  }
}

// MARK: Layout

/// A group of settings under a small muted label, like shadcn's sidebar
/// group label. No rule under it.
struct KitSection<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      Text(title).font(Kit.Font.section).foregroundStyle(Kit.Palette.mutedForeground)
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// A label on the left and a control on the right.
struct KitField<Control: View>: View {
  let label: String
  @ViewBuilder let control: Control

  var body: some View {
    HStack(spacing: Kit.Space.m) {
      Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.foreground).lineLimit(1)
      Spacer(minLength: Kit.Space.m)
      control
    }
    .frame(minHeight: Kit.Size.row)
  }
}

/// `text-muted-foreground text-xs` under a control.
struct KitNote: View {
  let text: String
  var body: some View {
    Text(text).font(Kit.Font.caption).foregroundStyle(Kit.Palette.subtle)
  }
}

// MARK: Slider

/// shadcn's Slider: a `h-1.5` track in primary at 20%, the range in
/// primary, and a 16 pt thumb with a ring on hover. A double-click puts it
/// back to `reset`.
struct KitSlider: View {
  @Binding var value: Double
  let range: ClosedRange<Double>
  var reset: Double?
  var track: CGFloat = 6
  var knob: CGFloat = 16
  var onEditing: ((Bool) -> Void)?

  @State private var dragging = false
  @State private var hovering = false

  var body: some View {
    GeometryReader { geo in
      let width = max(1, geo.size.width - knob)
      let span = range.upperBound - range.lowerBound
      let fraction = span > 0 ? min(1, max(0, (value - range.lowerBound) / span)) : 0
      let x = CGFloat(fraction) * width
      ZStack(alignment: .leading) {
        Capsule().fill(Kit.Palette.primary.opacity(0.2)).frame(height: track)
        Capsule().fill(Kit.Palette.primary).frame(width: x + knob / 2, height: track)
        Circle()
          .fill(Kit.Palette.background)
          .overlay(Circle().strokeBorder(Kit.Palette.primary.opacity(0.5), lineWidth: 1))
          .frame(width: knob, height: knob)
          .background(Circle().fill(Kit.Palette.ring.opacity(hovering || dragging ? 0.3 : 0)).frame(width: knob + 8, height: knob + 8))
          .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
          .offset(x: x)
      }
      .frame(height: geo.size.height)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { g in
            if !dragging {
              dragging = true
              onEditing?(true)
            }
            let f = Double(min(1, max(0, (g.location.x - knob / 2) / width)))
            let next = range.lowerBound + f * span
            if next != value { value = next }
          }
          .onEnded { _ in
            dragging = false
            onEditing?(false)
          }
      )
      .simultaneousGesture(TapGesture(count: 2).onEnded { if let reset { value = reset } })
      .onHover { hovering = $0 }
      .animation(.easeOut(duration: 0.15), value: hovering || dragging)
    }
    .frame(height: knob + 4)
  }
}

/// A Label and the value above a Slider, as in shadcn's settings forms.
struct KitValueSlider: View {
  let label: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  let format: String
  var reset: Double?
  var note: String?

  var body: some View {
    VStack(alignment: .leading, spacing: Kit.Space.s) {
      HStack {
        Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.foreground)
        Spacer()
        Text(String(format: format, value)).font(Kit.Font.value).foregroundStyle(Kit.Palette.mutedForeground)
      }
      KitSlider(value: $value, range: range, reset: reset)
      if let note { KitNote(text: note) }
    }
  }
}

// MARK: Switch

/// A Label and a Switch in one row; the whole row toggles.
struct KitToggle: View {
  let label: String
  @Binding var isOn: Bool

  var body: some View {
    Button { isOn.toggle() } label: {
      HStack {
        Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.foreground)
        Spacer()
        KitSwitch(isOn: isOn)
      }
      .frame(minHeight: Kit.Size.row)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// shadcn's Switch, dark: primary track and a primary-foreground thumb when
/// on; an input track and a foreground thumb when off.
struct KitSwitch: View {
  let isOn: Bool
  var body: some View {
    Capsule()
      .fill(isOn ? Kit.Palette.primary : Kit.Palette.input)
      .frame(width: 32, height: 18)
      .overlay(alignment: isOn ? .trailing : .leading) {
        Circle()
          .fill(isOn ? Kit.Palette.primaryForeground : Kit.Palette.foreground)
          .frame(width: 14, height: 14)
          .padding(2)
      }
      .animation(.easeOut(duration: 0.15), value: isOn)
  }
}

// MARK: Choices

/// shadcn's Tabs list: a muted rail, the active tab raised on background.
struct KitSegmented<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [(Value, String)]

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(options.enumerated()), id: \.offset) { _, option in
        let chosen = option.0 == selection
        Button { selection = option.0 } label: {
          Text(option.1)
            .font(Kit.Font.label)
            .foregroundStyle(chosen ? Kit.Palette.foreground : Kit.Palette.mutedForeground)
            .frame(maxWidth: .infinity, minHeight: Kit.Size.control - 6)
            .background(
              RoundedRectangle(cornerRadius: Kit.Radius.md)
                .fill(chosen ? Kit.Palette.background : .clear)
                .shadow(color: .black.opacity(chosen ? 0.25 : 0), radius: 1, y: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .padding(3)
    .background(RoundedRectangle(cornerRadius: Kit.Radius.lg).fill(Kit.Palette.muted))
  }
}

/// shadcn's Select trigger: an outlined `h-8` box with a chevron, opening
/// the system menu.
struct KitMenu<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [(Value, String)]
  var wide = false

  var body: some View {
    Menu {
      ForEach(Array(options.enumerated()), id: \.offset) { _, option in
        Button {
          selection = option.0
        } label: {
          if option.0 == selection { Label(option.1, systemImage: "checkmark") } else { Text(option.1) }
        }
      }
    } label: {
      HStack(spacing: Kit.Space.m) {
        Text(options.first { $0.0 == selection }?.1 ?? "—").font(Kit.Font.body).foregroundStyle(Kit.Palette.foreground)
        if wide { Spacer(minLength: 0) }
        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.Palette.foreground.opacity(0.5))
      }
      .padding(.horizontal, Kit.Space.l)
      .frame(maxWidth: wide ? .infinity : nil, minHeight: Kit.Size.control)
      .background(RoundedRectangle(cornerRadius: Kit.Radius.md).fill(Kit.Palette.input.opacity(0.3)))
      .overlay(RoundedRectangle(cornerRadius: Kit.Radius.md).strokeBorder(Kit.Palette.input, lineWidth: 1))
      .contentShape(Rectangle())
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize(horizontal: !wide, vertical: true)
  }
}

/// A gradient tile; chosen shows shadcn's focus ring, offset from the tile.
struct KitSwatch: View {
  let name: String
  let colors: [Color]
  let selected: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(spacing: Kit.Space.s) {
        RoundedRectangle(cornerRadius: Kit.Radius.md)
          .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
          .frame(height: 30)
          .overlay(RoundedRectangle(cornerRadius: Kit.Radius.md).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
          .padding(2)
          .overlay(
            RoundedRectangle(cornerRadius: Kit.Radius.md + 2)
              .strokeBorder(selected ? Kit.Palette.ring : (hovering ? Kit.Palette.border : .clear), lineWidth: 2)
          )
        Text(name).font(Kit.Font.caption).foregroundStyle(selected ? Kit.Palette.foreground : Kit.Palette.mutedForeground)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}

// MARK: Buttons

/// shadcn's Button at `size="sm"`: default (primary), secondary, outline
/// and ghost.
struct KitButtonStyle: ButtonStyle {
  enum Kind { case primary, secondary, outline, ghost }
  var kind: Kind = .secondary
  var wide = false

  func makeBody(configuration: Configuration) -> some View {
    ButtonBody(configuration: configuration, kind: kind, wide: wide)
  }

  private struct ButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: Kind
    let wide: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
      configuration.label
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(kind == .primary ? Kit.Palette.primaryForeground : Kit.Palette.foreground)
        .padding(.horizontal, Kit.Space.l)
        .frame(maxWidth: wide ? .infinity : nil, minHeight: Kit.Size.control)
        .background(RoundedRectangle(cornerRadius: Kit.Radius.md).fill(fill))
        .overlay(
          RoundedRectangle(cornerRadius: Kit.Radius.md)
            .strokeBorder(kind == .outline ? Kit.Palette.input : .clear, lineWidth: 1)
        )
        .shadow(color: .black.opacity(kind == .primary || kind == .outline ? 0.2 : 0), radius: 1, y: 1)
        .opacity(enabled ? 1 : 0.5)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var fill: Color {
      let active = hovering || configuration.isPressed
      switch kind {
      case .primary: return Kit.Palette.primary.opacity(active ? 0.9 : 1)
      case .secondary: return Kit.Palette.secondary.opacity(active ? 0.8 : 1)
      case .outline: return active ? Kit.Palette.accent : Kit.Palette.input.opacity(0.3)
      case .ghost: return active ? Kit.Palette.accent.opacity(0.5) : .clear
      }
    }
  }
}

/// A ghost icon Button, `size="icon"`.
struct KitIconButton: View {
  let systemName: String
  let help: String
  var size: CGFloat = Kit.Size.control
  var symbol: CGFloat = 13
  var shortcut: KeyboardShortcut?
  let action: () -> Void
  @State private var hovering = false
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: symbol, weight: .medium))
        .foregroundStyle(Kit.Palette.foreground)
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: Kit.Radius.md).fill(hovering ? Kit.Palette.accent.opacity(0.5) : .clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .keyboardShortcut(shortcut)
    .opacity(enabled ? 1 : 0.5)
    .help(help)
    .onHover { hovering = $0 }
  }
}

// MARK: Lists and status

/// shadcn's SidebarMenuButton with a second line: sidebar-accent behind the
/// active item and under the pointer.
struct KitListRow: View {
  let title: String
  let detail: String
  let selected: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 1) {
        Text(title)
          .font(.system(size: 13, weight: selected ? .medium : .regular))
          .foregroundStyle(Kit.Palette.foreground)
          .lineLimit(1)
        Text(detail).font(Kit.Font.caption).foregroundStyle(Kit.Palette.mutedForeground).lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, Kit.Space.m)
      .padding(.vertical, Kit.Space.s)
      .background(
        RoundedRectangle(cornerRadius: Kit.Radius.md)
          .fill(selected || hovering ? Kit.Palette.sidebarAccent : .clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}

/// shadcn's outline Badge with a status dot.
struct KitStatus: View {
  enum Tone { case quiet, good, warning }
  let text: String
  var tone: Tone = .quiet

  var body: some View {
    HStack(spacing: Kit.Space.s) {
      Circle().fill(color).frame(width: 6, height: 6)
      Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Kit.Palette.foreground).lineLimit(1)
    }
    .padding(.horizontal, Kit.Space.m)
    .padding(.vertical, 3)
    .overlay(RoundedRectangle(cornerRadius: Kit.Radius.md).strokeBorder(Kit.Palette.border, lineWidth: 1))
  }

  private var color: Color {
    switch tone {
    case .quiet: return Kit.Palette.subtle
    case .good: return Kit.Palette.success
    case .warning: return Kit.Palette.warning
    }
  }
}

/// shadcn's Progress: primary at 20% with a primary bar.
struct KitProgress: View {
  let value: Double
  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Kit.Palette.primary.opacity(0.2))
        Capsule().fill(Kit.Palette.primary).frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, value)))))
      }
    }
    .frame(height: 6)
  }
}
