import AppKit
import CoreText
import SwiftUI

/// rolling's design kit: shadcn/ui's dark zinc colours, drawn square. No
/// corner radius anywhere: edges are 1 pt borders, choices are filled or
/// outlined. Text is Helvetica Neue, numbers and commands Geist Mono (OFL,
/// in `Resources/Fonts`), all at their regular weight: no bold anywhere.
enum Kit {
  // MARK: Tokens

  /// shadcn's dark variables, zinc base.
  enum Palette {
    static let background = hex(0x09090b)  // zinc-950
    static let foreground = hex(0xfafafa)  // zinc-50
    static let popover = hex(0x0c0c0e)
    /// The one accent: a darkish yellow unless Appearance changed it, with
    /// near-black or white text on it, whichever reads.
    static var primary: Color { KitHex.color(Appearance.accent) }
    static var primaryForeground: Color { Appearance.accentIsLight ? hex(0x1c1606) : hex(0xfafafa) }
    static let secondary = hex(0x18181b)  // zinc-900
    static let mutedForeground = hex(0xa1a1aa)  // zinc-400
    static let accent = hex(0x27272a)  // zinc-800
    static let border = hex(0x27272a)
    static let borderStrong = hex(0x3f3f46)  // zinc-700
    static let input = hex(0x27272a)
    static let ring = hex(0xd4d4d8)  // zinc-300
    static let sidebar = hex(0x0c0c0e)
    static let subtle = hex(0x71717a)  // zinc-500
    static let success = hex(0x22c55e)
    static let warning = hex(0xf59e0b)
    static let danger = hex(0xef4444)

    static func hex(_ v: UInt32) -> Color {
      Color(.sRGB, red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
  }

  /// Tailwind's spacing scale, in points.
  enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 10
    static let l: CGFloat = 14
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 28
  }

  enum Size {
    static let control: CGFloat = 28
    static let row: CGFloat = 28
    static let panel: CGFloat = 328
    static let sidebar: CGFloat = 248
    /// How far the side columns can be dragged.
    static let panelRange: ClosedRange<Double> = 280...580
    static let sidebarRange: ClosedRange<Double> = 180...420
    /// The bars along the window's top edge, in the title bar.
    static let bar: CGFloat = 44
    /// The bars along its bottom edge: one line across all three columns.
    static let footer: CGFloat = 52
  }

  enum Font {
    static let title = sans(13)
    static let body = sans(12)
    static let label = sans(12)
    static let strong = sans(12)
    static let caption = sans(11)
    static let value = mono(11)
    /// Section headings.
    static let section = sans(12)

    /// Helvetica Neue, which every Mac has, at its regular weight.
    static func sans(_ size: CGFloat) -> SwiftUI.Font {
      .custom("Helvetica Neue", size: size)
    }

    static func mono(_ size: CGFloat) -> SwiftUI.Font {
      Fonts.ready ? .custom("Geist Mono", size: size) : .system(size: size).monospaced()
    }
  }
}

/// Registers the bundled fonts once, from the app's Resources or, run from
/// the source tree, from `Resources/Fonts` beside `Sources`.
enum Fonts {
  static let ready: Bool = {
    let candidates = [
      Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
      URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Fonts"),
    ].compactMap { $0 }
    guard let dir = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
      let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
    else { return false }
    var any = false
    for url in files where url.pathExtension == "ttf" {
      if CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) { any = true }
    }
    return any
  }()
}

// MARK: Layout

/// A block of settings: a heading, its controls, and a rule below that
/// runs the panel's full width. Clicking the heading folds the block away;
/// it stays folded, by its title, until it is opened again.
struct KitSection<Content: View>: View {
  let title: String
  let content: Content
  @AppStorage private var folded: Bool
  @State private var hovered = false

  init(title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
    _folded = AppStorage(wrappedValue: false, "section.folded." + title)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Kit.Space.m) {
      Button {
        withAnimation(.easeOut(duration: 0.16)) { folded.toggle() }
      } label: {
        HStack(spacing: Kit.Space.s) {
          Text(title).font(Kit.Font.section).foregroundStyle(Kit.Palette.foreground)
          Spacer(minLength: Kit.Space.s)
          Image(systemName: "chevron.down")
            .font(.system(size: 10))
            .foregroundStyle(hovered ? Kit.Palette.foreground : Kit.Palette.mutedForeground)
            .rotationEffect(.degrees(folded ? -90 : 0))
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { hovered = $0 }
      .help(folded ? "Show \(title)" : "Hide \(title)")
      .accessibilityLabel(title)
      .accessibilityValue(folded ? "folded" : "open")
      if !folded {
        content
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, Kit.Space.l + Kit.Space.xxs)
    .padding(.vertical, Kit.Space.l)
    .overlay(alignment: .bottom) { KitRule() }
    .clipped()
  }
}

/// Settings that belong to the one above them (a shadow's strength under
/// Shadow), set in a little with a line down their left.
struct KitSub<Content: View>: View {
  let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Kit.Space.m, content: { content })
      .padding(.leading, Kit.Space.m)
      .overlay(alignment: .leading) { KitRule(vertical: true) }
  }
}

/// A 1 pt line in the border colour.
struct KitRule: View {
  var vertical = false
  var body: some View {
    Rectangle().fill(Kit.Palette.border).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
  }
}

/// The rule between two columns, which drags to resize one of them;
/// a double-click puts its width back. `grows` is 1 when the column is to
/// the rule's left (dragging right widens it), -1 when to its right.
struct KitResizeRule: View {
  @Binding var width: Double
  /// The width it has on screen, which a small window can hold under `width`.
  let shown: Double
  let range: ClosedRange<Double>
  let standard: Double
  let grows: Double
  @State private var start: Double?

  var body: some View {
    KitRule(vertical: true)
      .overlay {
        Color.clear
          .frame(width: 9)
          .contentShape(Rectangle())
          .pointerStyle(.columnResize)
          .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
              .onChanged { drag in
                let from = start ?? shown
                start = from
                width = min(range.upperBound, max(range.lowerBound, (from + grows * drag.translation.width).rounded()))
              }
              .onEnded { _ in start = nil }
          )
          .onTapGesture(count: 2) { width = standard }
          .help("Drag to resize")
      }
      .zIndex(1)
  }
}

/// A label on the left and a control on the right.
struct KitField<Control: View>: View {
  let label: String
  @ViewBuilder let control: Control

  var body: some View {
    HStack(spacing: Kit.Space.m) {
      Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.mutedForeground).lineLimit(1)
      Spacer(minLength: Kit.Space.m)
      control
    }
    .frame(minHeight: Kit.Size.row)
  }
}

// MARK: Dialog

/// Rolling's own dialog, over the window it asks in: a title, a line of
/// explanation, maybe a field, and Cancel beside the action. Return
/// confirms, Escape or a click outside cancels.
struct KitDialog: View {
  struct Request: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    /// A text field's starting text; nil for no field.
    var field: String?
    var confirm: String
    var destructive = false
    var action: (String) -> Void
  }

  let request: Request
  let dismiss: () -> Void
  @State private var text = ""
  @State private var shown = false

  var body: some View {
    ZStack {
      Color.black.opacity(shown ? 0.55 : 0)
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
      VStack(alignment: .leading, spacing: Kit.Space.l) {
        Text(request.title).font(Kit.Font.sans(14)).foregroundStyle(Kit.Palette.foreground)
          .fixedSize(horizontal: false, vertical: true)
        Text(request.message).font(Kit.Font.body).foregroundStyle(Kit.Palette.mutedForeground)
          .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        if request.field != nil {
          KitTextField(placeholder: "Name", text: $text, commit: confirm, cancel: close)
        }
        HStack(spacing: Kit.Space.m) {
          Spacer()
          Button("Cancel", action: close)
            .buttonStyle(KitButtonStyle(kind: .outline))
            .keyboardShortcut(.cancelAction)
          Button(request.confirm, action: confirm)
            .buttonStyle(KitButtonStyle(kind: request.destructive ? .destructive : .primary))
            .keyboardShortcut(.defaultAction)
            .disabled(request.field != nil && text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.top, Kit.Space.s)
      }
      .padding(Kit.Space.xxl)
      .frame(width: 420)
      .background(Kit.Palette.popover, ignoresSafeAreaEdges: [])
      .overlay(Rectangle().strokeBorder(Kit.Palette.borderStrong, lineWidth: 1))
      .shadow(color: .black.opacity(0.55), radius: 40, y: 18)
      .scaleEffect(shown ? 1 : 0.96)
      .offset(y: shown ? 0 : 10)
      .opacity(shown ? 1 : 0)
    }
    .onAppear {
      text = request.field ?? ""
      withAnimation(.smooth(duration: 0.22)) { shown = true }
    }
  }

  private func confirm() {
    if request.field != nil, text.trimmingCharacters(in: .whitespaces).isEmpty { return }
    let value = text
    let action = request.action
    close()
    action(value)
  }

  private func close() {
    withAnimation(.smooth(duration: 0.16)) { shown = false }
    dismiss()
  }
}

/// A one-line text field, square and bordered like the other controls.
/// Return commits, Escape cancels; it takes focus when it appears.
struct KitTextField: View {
  let placeholder: String
  @Binding var text: String
  var commit: () -> Void = {}
  var cancel: () -> Void = {}
  @FocusState private var focused: Bool

  var body: some View {
    TextField("", text: $text, prompt: Text(placeholder).foregroundColor(Kit.Palette.subtle))
      .textFieldStyle(.plain)
      .font(Kit.Font.body)
      .foregroundStyle(Kit.Palette.foreground)
      .focused($focused)
      .onSubmit(commit)
      .onExitCommand(perform: cancel)
      .padding(.horizontal, Kit.Space.m + 2)
      .frame(maxWidth: .infinity, minHeight: Kit.Size.control)
      .background(Kit.Palette.background, ignoresSafeAreaEdges: [])
      .overlay(Rectangle().strokeBorder(focused ? Kit.Palette.ring : Kit.Palette.border, lineWidth: 1))
      .onAppear { focused = true }
  }
}

struct KitNote: View {
  let text: String
  var body: some View {
    Text(text).font(Kit.Font.caption).foregroundStyle(Kit.Palette.subtle)
  }
}

// MARK: Slider

/// A 2 pt track, a white range, and a square thumb. A double-click puts it
/// back to `reset`.
struct KitSlider: View {
  @Binding var value: Double
  let range: ClosedRange<Double>
  var reset: Double?
  var track: CGFloat = 2
  var knob: CGFloat = 12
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
        Rectangle().fill(Kit.Palette.borderStrong).frame(height: track)
        Rectangle().fill(Kit.Palette.primary).frame(width: x + knob / 2, height: track)
        Rectangle()
          .fill(Kit.Palette.primary)
          .frame(width: knob, height: knob)
          .overlay(Rectangle().strokeBorder(Kit.Palette.background, lineWidth: 2))
          .background(Rectangle().strokeBorder(Kit.Palette.ring.opacity(hovering || dragging ? 0.45 : 0), lineWidth: 1).padding(-3))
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
    }
    .frame(height: knob + 8)
  }
}

/// A label and its value above a slider.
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
        Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.mutedForeground)
        Spacer()
        Text(String(format: format, value)).font(Kit.Font.value).foregroundStyle(Kit.Palette.foreground)
      }
      KitSlider(value: $value, range: range, reset: reset)
      if let note { KitNote(text: note) }
    }
  }
}

// MARK: Switch

/// A row that switches a setting; the whole row toggles.
struct KitToggle: View {
  let label: String
  @Binding var isOn: Bool

  var body: some View {
    Button { isOn.toggle() } label: {
      HStack {
        Text(label).font(Kit.Font.label).foregroundStyle(Kit.Palette.mutedForeground)
        Spacer()
        KitSwitch(isOn: isOn)
      }
      .frame(minHeight: Kit.Size.row)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// A square switch: white with a dark block when on, an outline when off.
struct KitSwitch: View {
  let isOn: Bool
  var body: some View {
    Rectangle()
      .fill(isOn ? Kit.Palette.primary : Kit.Palette.background)
      .overlay(Rectangle().strokeBorder(isOn ? Kit.Palette.primary : Kit.Palette.borderStrong, lineWidth: 1))
      .frame(width: 30, height: 16)
      .overlay(alignment: isOn ? .trailing : .leading) {
        Rectangle()
          .fill(isOn ? Kit.Palette.primaryForeground : Kit.Palette.subtle)
          .frame(width: 10, height: 10)
          .padding(3)
      }
      .animation(.easeOut(duration: 0.12), value: isOn)
  }
}

// MARK: Choices

/// Choices side by side in one bordered strip; the chosen one is filled.
struct KitSegmented<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [(Value, String)]

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(options.enumerated()), id: \.offset) { index, option in
        let chosen = option.0 == selection
        Button { selection = option.0 } label: {
          Text(option.1)
            .font(Kit.Font.value)
            .foregroundStyle(chosen ? Kit.Palette.primaryForeground : Kit.Palette.mutedForeground)
            .frame(maxWidth: .infinity, minHeight: Kit.Size.control - 2)
            .background(chosen ? Kit.Palette.primary : Color.clear, ignoresSafeAreaEdges: [])
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if index < options.count - 1 { KitRule(vertical: true) }
      }
    }
    .overlay(Rectangle().strokeBorder(Kit.Palette.border, lineWidth: 1))
  }
}

/// A dropdown: a bordered trigger that opens a square list under it, in a
/// panel of its own so it floats over everything.
struct KitDropdown<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [(Value, String)]
  var wide = false

  @State private var anchor = Anchor()
  @State private var hovering = false

  final class Anchor {
    weak var view: NSView?
  }

  var body: some View {
    Button(action: open) {
      HStack(spacing: Kit.Space.m) {
        Text(options.first { $0.0 == selection }?.1 ?? "—").font(Kit.Font.body).foregroundStyle(Kit.Palette.foreground)
        Spacer(minLength: Kit.Space.l)
        Image(systemName: "chevron.down").font(.system(size: 9)).foregroundStyle(Kit.Palette.subtle)
      }
      .padding(.horizontal, Kit.Space.m + 2)
      .frame(maxWidth: wide ? .infinity : nil, minHeight: Kit.Size.control)
      .background(hovering ? Kit.Palette.secondary : Kit.Palette.background, ignoresSafeAreaEdges: [])
      .overlay(Rectangle().strokeBorder(hovering ? Kit.Palette.borderStrong : Kit.Palette.border, lineWidth: 1))
      .contentShape(Rectangle())
      .background(AnchorView(anchor: anchor))
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .fixedSize(horizontal: !wide, vertical: true)
  }

  private func open() {
    guard let view = anchor.view else { return }
    let list = DropdownList(options: options.map { ($0.1, $0.0 == selection) }) { index in
      selection = options[index].0
      KitPopup.close()
    }
    KitPopup.show(below: view, content: list)
  }

  private struct AnchorView: NSViewRepresentable {
    let anchor: Anchor
    func makeNSView(context: Context) -> NSView {
      let view = NSView()
      anchor.view = view
      return view
    }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
  }
}

/// The list a dropdown opens.
private struct DropdownList: View {
  let options: [(String, Bool)]
  let pick: (Int) -> Void

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(options.enumerated()), id: \.offset) { index, option in
        DropdownRow(title: option.0, chosen: option.1) { pick(index) }
      }
    }
    .padding(Kit.Space.xs)
    .background(Kit.Palette.popover)
    .overlay(Rectangle().strokeBorder(Kit.Palette.borderStrong, lineWidth: 1))
  }
}

private struct DropdownRow: View {
  let title: String
  let chosen: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: Kit.Space.m) {
        Rectangle().fill(chosen ? Kit.Palette.primary : .clear).frame(width: 5, height: 5)
        Text(title).font(Kit.Font.body).foregroundStyle(chosen || hovering ? Kit.Palette.foreground : Kit.Palette.mutedForeground)
        Spacer(minLength: Kit.Space.xl)
      }
      .padding(.horizontal, Kit.Space.m)
      .frame(minHeight: 28)
      .background(hovering ? Kit.Palette.accent : .clear, ignoresSafeAreaEdges: [])
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}

/// One floating panel at a time, under the control that opened it. A click
/// elsewhere, Escape, a scroll or the window losing focus closes it.
@MainActor
enum KitPopup {
  private final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
  }

  private static var panel: NSPanel?
  private static var monitor: Any?
  private static var resign: NSObjectProtocol?

  static func show<Content: View>(below view: NSView, content: Content) {
    close()
    guard let window = view.window else { return }
    let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
    let host = NSHostingView(rootView: content.font(Kit.Font.body).frame(minWidth: anchor.width, alignment: .leading).fixedSize())
    let size = host.fittingSize
    let panel = Panel(
      contentRect: NSRect(x: anchor.minX, y: anchor.minY - size.height - 2, width: size.width, height: size.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.acceptsMouseMovedEvents = true
    panel.level = .popUpMenu
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.contentView = host
    window.addChildWindow(panel, ordered: .above)
    panel.makeKeyAndOrderFront(nil)
    self.panel = panel
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]) { event in
      if event.type == .keyDown {
        if event.keyCode == 53 {
          close()
          return nil
        }
        return event
      }
      if event.window !== panel { close() }
      return event
    }
    resign = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { _ in
      MainActor.assumeIsolated { close() }
    }
  }

  static func close() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    if let resign { NotificationCenter.default.removeObserver(resign) }
    resign = nil
    guard let panel else { return }
    self.panel = nil
    panel.parent?.removeChildWindow(panel)
    panel.orderOut(nil)
  }
}

/// A background preset's tile: its real look, rendered small, with its name.
struct KitSwatch: View {
  let name: String
  let image: NSImage?
  let selected: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: Kit.Space.xs) {
        ZStack {
          if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
          } else {
            Kit.Palette.secondary
          }
        }
        .frame(height: 38)
        .frame(maxWidth: .infinity)
        .clipped()
        .overlay(Rectangle().strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        .padding(2)
        .overlay(
          Rectangle().strokeBorder(selected ? Kit.Palette.primary : (hovering ? Kit.Palette.borderStrong : .clear), lineWidth: 1)
        )
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .help(name)
    .accessibilityLabel(name)
  }
}

// MARK: Buttons

/// Square buttons: primary (white), secondary (filled), outline and ghost.
struct KitButtonStyle: ButtonStyle {
  enum Kind { case primary, secondary, outline, ghost, destructive }
  var kind: Kind = .outline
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
        .font(Kit.Font.strong)
        // One line: a label too long for a narrow button shrinks a little.
        .lineLimit(1).minimumScaleFactor(0.8)
        .foregroundStyle(kind == .primary ? Kit.Palette.primaryForeground : Kit.Palette.foreground)
        .padding(.horizontal, Kit.Space.l)
        .frame(maxWidth: wide ? .infinity : nil, minHeight: Kit.Size.control)
        .background(fill, ignoresSafeAreaEdges: [])
        .overlay(Rectangle().strokeBorder(stroke, lineWidth: 1))
        .opacity(enabled ? 1 : 0.4)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var active: Bool { hovering || configuration.isPressed }

    private var fill: Color {
      switch kind {
      case .primary: return Kit.Palette.primary.opacity(configuration.isPressed ? 0.8 : (hovering ? 0.9 : 1))
      case .secondary: return active ? Kit.Palette.accent : Kit.Palette.secondary
      case .outline: return active ? Kit.Palette.secondary : .clear
      case .ghost: return active ? Kit.Palette.secondary : .clear
      case .destructive: return Kit.Palette.danger.opacity(configuration.isPressed ? 0.75 : (hovering ? 0.88 : 1))
      }
    }

    private var stroke: Color {
      switch kind {
      case .outline: return active ? Kit.Palette.borderStrong : Kit.Palette.border
      default: return .clear
      }
    }
  }
}

/// A square icon button.
struct KitIconButton: View {
  let systemName: String
  let help: String
  var size: CGFloat = Kit.Size.control
  var symbol: CGFloat = 12
  var bordered = false
  var shortcut: KeyboardShortcut?
  let action: () -> Void
  @State private var hovering = false
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: symbol))
        .foregroundStyle(hovering ? Kit.Palette.foreground : Kit.Palette.mutedForeground)
        .frame(width: size, height: size)
        .background(hovering ? Kit.Palette.secondary : .clear, ignoresSafeAreaEdges: [])
        .overlay(Rectangle().strokeBorder(bordered ? Kit.Palette.border : .clear, lineWidth: 1))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .keyboardShortcut(shortcut)
    .opacity(enabled ? 1 : 0.4)
    .help(help)
    .onHover { hovering = $0 }
  }
}

// MARK: Lists and status

/// A row in a side list: filled when chosen, with a white bar on its edge.
struct KitListRow: View {
  let title: String
  let detail: String
  let selected: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(Kit.Font.strong).foregroundStyle(selected ? Kit.Palette.foreground : Kit.Palette.mutedForeground).lineLimit(1)
        Text(detail).font(Kit.Font.mono(11)).foregroundStyle(Kit.Palette.subtle).lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, Kit.Space.l)
      .padding(.vertical, Kit.Space.m + Kit.Space.xxs)
      .background(selected ? Kit.Palette.secondary : (hovering ? Kit.Palette.secondary.opacity(0.6) : .clear), ignoresSafeAreaEdges: [])
      .overlay(alignment: .leading) {
        Rectangle().fill(selected ? Kit.Palette.primary : .clear).frame(width: 2)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}

/// A square dot and a short line of state.
struct KitStatus: View {
  enum Tone { case quiet, good, warning }
  let text: String
  var tone: Tone = .quiet

  var body: some View {
    Text(text).font(Kit.Font.mono(11.5)).foregroundStyle(color).lineLimit(1)
  }

  private var color: Color {
    switch tone {
    case .quiet, .good: return Kit.Palette.mutedForeground
    case .warning: return Kit.Palette.warning
    }
  }
}

/// A flat bar.
struct KitProgress: View {
  /// How far, 0 to 1; nil for "working, no telling how long": a short
  /// segment that slides across.
  let value: Double?
  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Rectangle().fill(Kit.Palette.borderStrong)
        if let value {
          Rectangle().fill(Kit.Palette.primary).frame(width: max(2, geo.size.width * CGFloat(min(1, max(0, value)))))
        } else {
          TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
            let width = geo.size.width * 0.28
            Rectangle().fill(Kit.Palette.primary).frame(width: width)
              .offset(x: (geo.size.width + width) * t - width)
          }
          .clipped()
        }
      }
    }
    .frame(height: 2)
  }
}

// MARK: Window

/// Puts the window's bars in the title bar: the content runs to the top
/// edge, the title bar grows to `barHeight`, and the traffic lights sit
/// centred in it. AppKit lays the buttons out again on resize and focus
/// changes, so this does it after each.
@MainActor
final class KitWindowChrome {
  static let barHeight: CGFloat = Kit.Size.bar
  private static var installed: [KitWindowChrome] = []

  private weak var window: NSWindow?
  private var observers: [NSObjectProtocol] = []

  static func install(on window: NSWindow) {
    window.styleMask.insert(.fullSizeContentView)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    installed.append(KitWindowChrome(window))
  }

  private init(_ window: NSWindow) {
    self.window = window
    let names: [Notification.Name] = [
      NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didBecomeKeyNotification,
      NSWindow.didResignKeyNotification, NSWindow.didExitFullScreenNotification, NSWindow.didBecomeMainNotification,
    ]
    for name in names {
      observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.layout() }
      })
    }
    layout()
    DispatchQueue.main.async { [weak self] in self?.layout() }
  }

  private func layout() {
    guard let window, !window.styleMask.contains(.fullScreen),
      let close = window.standardWindowButton(.closeButton),
      let titlebar = close.superview, let container = titlebar.superview
    else { return }
    let h = Self.barHeight
    container.frame = NSRect(x: 0, y: window.frame.height - h, width: window.frame.width, height: h)
    titlebar.frame = container.bounds
    var x: CGFloat = 16
    for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let button = window.standardWindowButton(kind) else { continue }
      button.setFrameOrigin(NSPoint(x: x, y: ((h - button.frame.height) / 2).rounded()))
      x += 20
    }
  }
}

/// Empty bar space that moves the window, and zooms it on a double-click,
/// as a title bar does.
struct KitDragArea: NSViewRepresentable {
  final class DragView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
      if event.clickCount == 2 {
        window?.performZoom(nil)
      } else {
        window?.performDrag(with: event)
      }
    }
  }

  func makeNSView(context: Context) -> DragView { DragView() }
  func updateNSView(_ view: DragView, context: Context) {}
}

/// A bar along the top of a column: the title bar's height, draggable where
/// nothing else is, with a rule under it.
struct KitBar<Content: View>: View {
  var fill: Color = Kit.Palette.sidebar
  @ViewBuilder let content: Content

  var body: some View {
    HStack(spacing: Kit.Space.l) { content }
      .frame(maxWidth: .infinity, minHeight: KitWindowChrome.barHeight, maxHeight: KitWindowChrome.barHeight)
      .background(ZStack { fill; KitDragArea() })
  }
}

/// A bar along the bottom of a column. Every column's footer has the same
/// height, so their top rules make one line across the window.
struct KitFooter<Content: View>: View {
  var fill: Color = Kit.Palette.sidebar
  var spacing: CGFloat = Kit.Space.l
  @ViewBuilder let content: Content

  var body: some View {
    HStack(spacing: spacing) { content }
      .frame(maxWidth: .infinity, minHeight: Kit.Size.footer, maxHeight: Kit.Size.footer)
      .background(fill)
  }
}
