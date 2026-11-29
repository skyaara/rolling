import AppKit
import SwiftUI

/// demorec's design kit: the tokens every view takes its colours, spacing,
/// corners and type from, and the controls built on them. Views use these
/// rather than system controls, so the studio reads as one dark, quiet tool
/// with a single accent.
enum Kit {
  // MARK: Tokens

  enum Palette {
    /// The window behind everything, and the stage.
    static let canvas = Color(red: 0.075, green: 0.078, blue: 0.09)
    /// Side panels.
    static let panel = Color(red: 0.102, green: 0.106, blue: 0.122)
    /// Cards and resting controls on a panel.
    static let raised = Color(red: 0.137, green: 0.141, blue: 0.161)
    /// A control under the pointer, or a selected row.
    static let hover = Color(red: 0.173, green: 0.178, blue: 0.2)
    static let stroke = Color.white.opacity(0.07)
    static let strokeStrong = Color.white.opacity(0.14)
    static let text = Color.white.opacity(0.92)
    static let secondary = Color.white.opacity(0.58)
    static let tertiary = Color.white.opacity(0.36)
    static let accent = Color(red: 0.49, green: 0.44, blue: 1.0)
    static let accentSoft = Color(red: 0.49, green: 0.44, blue: 1.0).opacity(0.18)
    static let onAccent = Color.white
    static let warning = Color(red: 0.96, green: 0.65, blue: 0.14)
    static let success = Color(red: 0.24, green: 0.84, blue: 0.55)
  }

  enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 6
    static let m: CGFloat = 8
    static let l: CGFloat = 12
    static let xl: CGFloat = 16
    static let xxl: CGFloat = 24
  }

  enum Radius {
    static let control: CGFloat = 6
    static let card: CGFloat = 10
  }

  enum Size {
    /// A control's height: buttons, menus, segmented controls.
    static let control: CGFloat = 26
    static let row: CGFloat = 28
    static let panel: CGFloat = 296
    static let sidebar: CGFloat = 224
  }

  enum Font {
    static let title = SwiftUI.Font.system(size: 13, weight: .semibold)
    static let body = SwiftUI.Font.system(size: 12)
    static let label = SwiftUI.Font.system(size: 12)
    static let value = SwiftUI.Font.system(size: 11.5).monospacedDigit()
    static let caption = SwiftUI.Font.system(size: 11)
    static let section = SwiftUI.Font.system(size: 11, weight: .semibold)
  }
}

// MARK: Layout

/// A titled group of settings on a panel. No rule under the title: spacing
/// separates sections.
struct KitSection<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      Text(title.uppercased())
        .font(Kit.Font.section)
        .tracking(0.6)
        .foregroundStyle(Kit.Palette.tertiary)
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// A label on the left and a control on the right, one row high.
struct KitField<Control: View>: View {
  let label: String
  @ViewBuilder let control: Control

  var body: some View {
    HStack(spacing: Kit.Space.m) {
      Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.secondary)
      Spacer(minLength: Kit.Space.m)
      control
    }
    .frame(minHeight: Kit.Size.row)
  }
}

/// A short line under a control.
struct KitNote: View {
  let text: String
  var body: some View {
    Text(text).font(Kit.Font.caption).foregroundStyle(Kit.Palette.tertiary)
  }
}

// MARK: Slider

/// A thin track with an accent fill and a round knob. Drags anywhere on it;
/// a double-click puts it back to `reset`.
struct KitSlider: View {
  @Binding var value: Double
  let range: ClosedRange<Double>
  var reset: Double?
  var track: CGFloat = 4
  var knob: CGFloat = 12
  var onEditing: ((Bool) -> Void)?

  @State private var dragging = false
  @State private var hovering = false

  var body: some View {
    GeometryReader { geo in
      let width = max(1, geo.size.width - knob)
      let fraction = range.upperBound > range.lowerBound ? (value - range.lowerBound) / (range.upperBound - range.lowerBound) : 0
      let x = CGFloat(min(1, max(0, fraction))) * width
      ZStack(alignment: .leading) {
        Capsule().fill(Kit.Palette.hover).frame(height: track)
          .padding(.horizontal, knob / 2)
        Capsule().fill(Kit.Palette.accent).frame(width: x + track, height: track)
          .padding(.leading, knob / 2 - track / 2)
        Circle()
          .fill(Color.white)
          .frame(width: knob, height: knob)
          .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
          .scaleEffect(dragging ? 1.15 : (hovering ? 1.07 : 1))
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
            let next = range.lowerBound + f * (range.upperBound - range.lowerBound)
            if next != value { value = next }
          }
          .onEnded { _ in
            dragging = false
            onEditing?(false)
          }
      )
      .simultaneousGesture(TapGesture(count: 2).onEnded { if let reset { value = reset } })
      .onHover { hovering = $0 }
      .animation(.easeOut(duration: 0.12), value: dragging)
      .animation(.easeOut(duration: 0.12), value: hovering)
    }
    .frame(height: max(knob, 18))
  }
}

/// A setting with a slider: its label and value above, the slider below.
struct KitValueSlider: View {
  let label: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  let format: String
  var reset: Double?
  var note: String?

  var body: some View {
    VStack(alignment: .leading, spacing: Kit.Space.xs) {
      HStack {
        Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.secondary)
        Spacer()
        Text(String(format: format, value)).font(Kit.Font.value).foregroundStyle(Kit.Palette.text)
      }
      KitSlider(value: $value, range: range, reset: reset)
      if let note { KitNote(text: note) }
    }
  }
}

// MARK: Switch

/// A row that switches a setting on and off; the whole row is the target.
struct KitToggle: View {
  let label: String
  @Binding var isOn: Bool

  var body: some View {
    Button { isOn.toggle() } label: {
      HStack {
        Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.secondary)
        Spacer()
        KitSwitch(isOn: isOn)
      }
      .frame(minHeight: Kit.Size.row)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

struct KitSwitch: View {
  let isOn: Bool
  var body: some View {
    Capsule()
      .fill(isOn ? Kit.Palette.accent : Kit.Palette.hover)
      .frame(width: 28, height: 16)
      .overlay(alignment: isOn ? .trailing : .leading) {
        Circle().fill(Color.white).frame(width: 12, height: 12).padding(2)
          .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
      }
      .animation(.spring(response: 0.22, dampingFraction: 0.85), value: isOn)
  }
}

// MARK: Choices

/// Two to six choices side by side; the chosen one is raised.
struct KitSegmented<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [(Value, String)]

  var body: some View {
    HStack(spacing: Kit.Space.xxs) {
      ForEach(Array(options.enumerated()), id: \.offset) { _, option in
        let chosen = option.0 == selection
        Button { selection = option.0 } label: {
          Text(option.1)
            .font(Kit.Font.label)
            .foregroundStyle(chosen ? Kit.Palette.text : Kit.Palette.secondary)
            .frame(maxWidth: .infinity, minHeight: Kit.Size.control - 4)
            .background(RoundedRectangle(cornerRadius: Kit.Radius.control - 2).fill(chosen ? Kit.Palette.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .padding(Kit.Space.xxs)
    .background(RoundedRectangle(cornerRadius: Kit.Radius.control).fill(Kit.Palette.raised))
    .animation(.easeOut(duration: 0.12), value: selection)
  }
}

/// A pop-up menu that looks like the kit's other controls.
struct KitMenu<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [(Value, String)]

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
      HStack(spacing: Kit.Space.s) {
        Text(options.first { $0.0 == selection }?.1 ?? "—").font(Kit.Font.label).foregroundStyle(Kit.Palette.text)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Kit.Palette.tertiary)
      }
      .padding(.horizontal, Kit.Space.m)
      .frame(height: Kit.Size.control - 2)
      .background(RoundedRectangle(cornerRadius: Kit.Radius.control).fill(Kit.Palette.raised))
      .contentShape(Rectangle())
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
  }
}

/// A gradient tile for a background preset.
struct KitSwatch: View {
  let name: String
  let colors: [Color]
  let selected: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(spacing: Kit.Space.xs) {
        RoundedRectangle(cornerRadius: Kit.Radius.control)
          .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
          .frame(height: 30)
          .overlay(
            RoundedRectangle(cornerRadius: Kit.Radius.control)
              .strokeBorder(Color.white.opacity(hovering ? 0.25 : 0.08), lineWidth: 1)
          )
          .padding(2)
          .overlay(
            RoundedRectangle(cornerRadius: Kit.Radius.control + 2)
              .strokeBorder(selected ? Kit.Palette.accent : .clear, lineWidth: 2)
          )
        Text(name).font(Kit.Font.caption).foregroundStyle(selected ? Kit.Palette.text : Kit.Palette.tertiary)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}

// MARK: Buttons

struct KitButtonStyle: ButtonStyle {
  enum Kind { case primary, secondary, ghost }
  var kind: Kind = .secondary
  var wide = false

  func makeBody(configuration: Configuration) -> some View {
    KitButtonBody(configuration: configuration, kind: kind, wide: wide)
  }

  private struct KitButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: Kind
    let wide: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
      configuration.label
        .font(.system(size: 12, weight: kind == .primary ? .semibold : .medium))
        .foregroundStyle(foreground)
        .padding(.horizontal, Kit.Space.l)
        .frame(maxWidth: wide ? .infinity : nil, minHeight: Kit.Size.control)
        .background(RoundedRectangle(cornerRadius: Kit.Radius.control).fill(fill))
        .overlay(
          RoundedRectangle(cornerRadius: Kit.Radius.control)
            .strokeBorder(kind == .secondary ? Kit.Palette.stroke : .clear, lineWidth: 1)
        )
        .opacity(enabled ? 1 : 0.4)
        .scaleEffect(configuration.isPressed ? 0.98 : 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }

    private var foreground: Color {
      kind == .primary ? Kit.Palette.onAccent : Kit.Palette.text
    }

    private var fill: Color {
      switch kind {
      case .primary: return Kit.Palette.accent.opacity(configuration.isPressed ? 0.8 : (hovering ? 0.92 : 1))
      case .secondary: return hovering || configuration.isPressed ? Kit.Palette.hover : Kit.Palette.raised
      case .ghost: return hovering || configuration.isPressed ? Kit.Palette.raised : .clear
      }
    }
  }
}

/// A square icon button for toolbars and the transport.
struct KitIconButton: View {
  let systemName: String
  let help: String
  var size: CGFloat = Kit.Size.control
  var symbol: CGFloat = 12
  var shortcut: KeyboardShortcut?
  let action: () -> Void
  @State private var hovering = false
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: symbol, weight: .semibold))
        .foregroundStyle(hovering ? Kit.Palette.text : Kit.Palette.secondary)
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: Kit.Radius.control).fill(hovering ? Kit.Palette.raised : .clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .keyboardShortcut(shortcut)
    .opacity(enabled ? 1 : 0.35)
    .help(help)
    .onHover { hovering = $0 }
  }
}

// MARK: Lists and status

/// A row in a side list: a title, a detail line, and a raised fill when chosen.
struct KitListRow: View {
  let title: String
  let detail: String
  let selected: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: Kit.Space.xxs) {
        Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Kit.Palette.text).lineLimit(1)
        Text(detail).font(Kit.Font.caption).foregroundStyle(Kit.Palette.tertiary).lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, Kit.Space.m + 2)
      .padding(.vertical, Kit.Space.s + 1)
      .background(
        RoundedRectangle(cornerRadius: Kit.Radius.control + 1)
          .fill(selected ? Kit.Palette.accentSoft : (hovering ? Kit.Palette.raised : .clear))
      )
      .overlay(alignment: .leading) {
        if selected {
          Capsule().fill(Kit.Palette.accent).frame(width: 3, height: 16).offset(x: 1)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}

/// A coloured dot and a short line of state.
struct KitStatus: View {
  enum Tone { case quiet, good, warning }
  let text: String
  var tone: Tone = .quiet

  var body: some View {
    HStack(spacing: Kit.Space.s) {
      Circle().fill(color).frame(width: 6, height: 6)
      Text(text).font(Kit.Font.caption).foregroundStyle(Kit.Palette.secondary).lineLimit(1)
    }
  }

  private var color: Color {
    switch tone {
    case .quiet: return Kit.Palette.tertiary
    case .good: return Kit.Palette.success
    case .warning: return Kit.Palette.warning
    }
  }
}

/// A thin determinate bar.
struct KitProgress: View {
  let value: Double
  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Kit.Palette.hover)
        Capsule().fill(Kit.Palette.accent).frame(width: max(4, geo.size.width * CGFloat(min(1, max(0, value)))))
      }
    }
    .frame(height: 4)
  }
}
