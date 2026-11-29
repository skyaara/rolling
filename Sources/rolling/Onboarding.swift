import AppKit
import SwiftUI

/// The first-run welcome, filling the window: a moving picture on the left
/// for each step, the step itself on the right. What Rolling is, the two
/// permissions it records with, and where recordings are saved. Any step
/// can be skipped; Rolling › Welcome… shows it again.
struct Onboarding: View {
  @ObservedObject var model: StudioModel
  @State private var step = 0
  @State private var folder = Library.folder
  @State private var screen = CGPreflightScreenCaptureAccess()
  @State private var accessibility = AX.isTrusted(prompt: false)
  private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
  private let steps = 3

  var body: some View {
    HStack(spacing: 0) {
      ZStack {
        OnboardingArt(step: step, folderName: folder.lastPathComponent)
          .id(step)
          .transition(.opacity)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .clipped()
      KitRule(vertical: true)
      panel.frame(width: 440)
    }
    .background(Kit.Palette.background)
    .overlay(alignment: .top) { KitDragArea().frame(height: Kit.Size.bar) }
    .onReceive(poll) { _ in
      guard step == 1 else { return }
      screen = CGPreflightScreenCaptureAccess()
      accessibility = AX.isTrusted(prompt: false)
    }
  }

  private func go(_ next: Int) {
    withAnimation(.smooth(duration: 0.5)) { step = next }
  }

  // MARK: Panel

  private var panel: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: Kit.Space.m) {
        Text("ROLLING").font(Kit.Font.section).tracking(1.2).foregroundStyle(Kit.Palette.subtle)
        Spacer()
        if step < steps - 1 {
          Button("Skip") { model.finishOnboarding(folder: folder) }
            .buttonStyle(KitButtonStyle(kind: .ghost))
            .help("Save to \((folder.path as NSString).abbreviatingWithTildeInPath) and start")
        }
      }
      .frame(height: Kit.Size.bar)
      .padding(.top, Kit.Space.l)
      Spacer(minLength: Kit.Space.xl)
      ZStack(alignment: .topLeading) {
        Group {
          switch step {
          case 0: welcome
          case 1: permissions
          default: saveFolder
          }
        }
        .id(step)
        .transition(.asymmetric(
          insertion: .opacity.combined(with: .offset(x: 28)),
          removal: .opacity.combined(with: .offset(x: -28))))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Spacer(minLength: Kit.Space.xl)
      HStack(spacing: Kit.Space.xs) {
        ForEach(0..<steps, id: \.self) { i in
          Rectangle().fill(i <= step ? Kit.Palette.primary : Kit.Palette.borderStrong)
            .frame(width: i == step ? 28 : 14, height: 2)
        }
      }
      .padding(.bottom, Kit.Space.xl)
      HStack(spacing: Kit.Space.m) {
        if step > 0 {
          Button("Back") { go(step - 1) }.buttonStyle(KitButtonStyle(kind: .outline))
        }
        Spacer()
        if step < steps - 1 {
          Button(step == 0 ? "Get started" : "Continue") { go(step + 1) }
            .buttonStyle(KitButtonStyle(kind: .primary))
            .keyboardShortcut(.defaultAction)
        } else {
          Button("Done") { model.finishOnboarding(folder: folder) }
            .buttonStyle(KitButtonStyle(kind: .primary))
            .keyboardShortcut(.defaultAction)
        }
      }
      .padding(.bottom, Kit.Space.xxl + Kit.Space.s)
    }
    .padding(.horizontal, Kit.Space.xxl + Kit.Space.m)
    .frame(maxHeight: .infinity)
    .background(Kit.Palette.sidebar)
  }

  // MARK: Steps

  private var welcome: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      title("Demos that roll themselves")
      paragraph("Rolling records an app's real window and turns it into a polished video: a soft background, a cursor that glides, zooms where you click.")
      paragraph("Drive the app yourself, or hand it to an agent with the `rolling` command. Every look is a preset you can change and render again.")
    }
  }

  private var permissions: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      title("Let it see and press")
      paragraph("Recording needs two permissions. The studio works without them, and Rolling asks again when it records.")
      VStack(spacing: 0) {
        permission(
          "Screen Recording", detail: "To capture the window.", on: screen, pane: "Privacy_ScreenCapture"
        ) { CGRequestScreenCaptureAccess() }
        KitRule()
        permission(
          "Accessibility", detail: "To press buttons and show keys.", on: accessibility, pane: "Privacy_Accessibility"
        ) { _ = AX.isTrusted(prompt: true) }
      }
      .background(Kit.Palette.background, ignoresSafeAreaEdges: [])
      .overlay(Rectangle().strokeBorder(Kit.Palette.border, lineWidth: 1))
      note("macOS may ask to reopen Rolling after Screen Recording. Agents running `rolling` in a terminal need both turned on for that terminal too.")
    }
  }

  private var saveFolder: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      title("Where recordings go")
      paragraph("Each recording is a folder: the captured window, its settings and the rendered demo.mp4.")
      HStack(spacing: Kit.Space.m) {
        Image(systemName: "folder.fill").font(.system(size: 13)).foregroundStyle(Kit.Palette.primary)
        Text((folder.path as NSString).abbreviatingWithTildeInPath)
          .font(Kit.Font.value).foregroundStyle(Kit.Palette.foreground)
          .lineLimit(1).truncationMode(.head)
          .frame(maxWidth: .infinity, alignment: .leading)
        Button("Choose…") { choose() }.buttonStyle(KitButtonStyle(kind: .outline))
      }
      .padding(.leading, Kit.Space.l)
      .padding(.trailing, Kit.Space.s)
      .frame(minHeight: 46)
      .background(Kit.Palette.background, ignoresSafeAreaEdges: [])
      .overlay(Rectangle().strokeBorder(Kit.Palette.border, lineWidth: 1))
      VStack(alignment: .leading, spacing: Kit.Space.s) {
        if folder.standardizedFileURL != Library.defaultFolder.standardizedFileURL {
          Button("Use ~/Documents/Rolling") { withAnimation(.smooth) { folder = Library.defaultFolder } }
            .buttonStyle(KitButtonStyle(kind: .outline))
        }
        if let former = model.formerFolder, former != folder.standardizedFileURL {
          Button("Keep \((former.path as NSString).abbreviatingWithTildeInPath)") { withAnimation(.smooth) { folder = former } }
            .buttonStyle(KitButtonStyle(kind: .outline))
            .help("Where your earlier recordings are")
        }
      }
      note("Agents save here too, or anywhere with `--out PATH`. Change it later with the folder button or `rolling folder set PATH`.")
    }
  }

  // MARK: Pieces

  private func title(_ text: String) -> some View {
    Text(text).font(Kit.Font.sans(26, .semibold)).foregroundStyle(Kit.Palette.foreground)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.bottom, Kit.Space.xs)
  }

  private func paragraph(_ text: String) -> some View {
    Text(.init(text)).font(Kit.Font.sans(14)).foregroundStyle(Kit.Palette.mutedForeground)
      .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
  }

  private func note(_ text: String) -> some View {
    Text(.init(text)).font(Kit.Font.caption).foregroundStyle(Kit.Palette.subtle)
      .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
  }

  private func permission(_ name: String, detail: String, on: Bool, pane: String, ask: @escaping () -> Void) -> some View {
    HStack(spacing: Kit.Space.l) {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(Kit.Font.strong).foregroundStyle(Kit.Palette.foreground)
        Text(detail).font(Kit.Font.caption).foregroundStyle(Kit.Palette.subtle)
      }
      Spacer(minLength: Kit.Space.m)
      if on {
        HStack(spacing: Kit.Space.xs) {
          Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
          Text("On").font(Kit.Font.value)
        }
        .foregroundStyle(Kit.Palette.primary)
        .transition(.scale.combined(with: .opacity))
      } else {
        Button("Turn on") {
          ask()
          if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
          }
        }
        .buttonStyle(KitButtonStyle(kind: .outline))
      }
    }
    .padding(.horizontal, Kit.Space.l)
    .frame(minHeight: 58)
    .animation(.smooth, value: on)
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = "Use this folder"
    panel.message = "Choose where Rolling saves recordings"
    guard panel.runModal() == .OK, let url = panel.url?.standardizedFileURL else { return }
    withAnimation(.smooth) { folder = Library.isRecording(url) ? url.deletingLastPathComponent() : url }
  }
}

// MARK: Art

/// The welcome's moving pictures, drawn each frame: the logo's three
/// squircles breathing into a stack, a window being captured and clicked,
/// recordings dropping into their folder. Under each, a `rolling` command
/// types itself out.
private struct OnboardingArt: View {
  let step: Int
  let folderName: String
  @State private var start = Date()

  private static let yellow = Color(hex: 0xd9ad3c)
  private static let rim = Color(hex: 0xf0d48a)

  var body: some View {
    TimelineView(.animation) { timeline in
      let t = timeline.date.timeIntervalSince(start)
      ZStack(alignment: .bottomLeading) {
        Canvas { ctx, size in
          Self.backdrop(&ctx, size, t)
          let intro = Self.ease(min(1, t / 0.9))
          switch step {
          case 0: Self.squircles(&ctx, size, t, intro)
          case 1: Self.capture(&ctx, size, t, intro)
          default: Self.folder(&ctx, size, t, intro, name: folderName)
          }
        }
        command(t)
          .padding(.leading, Kit.Space.xxl + Kit.Space.s)
          .padding(.bottom, Kit.Space.xxl + Kit.Space.s)
      }
    }
  }

  /// The step's command, typed out, with a blinking caret.
  private func command(_ t: Double) -> some View {
    let line = ["rolling run demo.json", "rolling check", "rolling list"][min(step, 2)]
    let shown = max(0, min(line.count, Int((t - 0.5) * 22)))
    let caret = Int(t * 2) % 2 == 0 || shown < line.count
    return HStack(spacing: 0) {
      Text("$ ").foregroundStyle(Kit.Palette.subtle)
      Text(String(line.prefix(shown))).foregroundStyle(Kit.Palette.mutedForeground)
      Rectangle().fill(Self.yellow.opacity(caret ? 0.9 : 0)).frame(width: 7, height: 14).padding(.leading, 1)
    }
    .font(Kit.Font.mono(13))
  }

  // MARK: Drawing

  private static func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
  private static func smooth(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }

  /// A dark stage, two slow glows and a faint dot grid.
  private static func backdrop(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
    let rect = CGRect(origin: .zero, size: size)
    ctx.fill(Path(rect), with: .color(Color(hex: 0x09090b)))
    let w = size.width, h = size.height
    let glows: [(Color, CGPoint, Double)] = [
      (yellow.opacity(0.16), CGPoint(x: w * (0.38 + 0.08 * sin(t * 0.21)), y: h * (0.42 + 0.07 * cos(t * 0.17))), 0.62),
      (Color(hex: 0x7c3aed).opacity(0.13), CGPoint(x: w * (0.72 + 0.07 * cos(t * 0.19)), y: h * (0.70 + 0.08 * sin(t * 0.23))), 0.55),
    ]
    for (color, center, r) in glows {
      let radius = max(w, h) * r
      ctx.fill(
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
        with: .radialGradient(Gradient(colors: [color, color.opacity(0)]), center: center, startRadius: 0, endRadius: radius))
    }
    let gap = 26.0
    var dots = Path()
    var y = gap / 2
    while y < h {
      var x = gap / 2
      while x < w {
        dots.addRect(CGRect(x: x, y: y, width: 1.2, height: 1.2))
        x += gap
      }
      y += gap
    }
    ctx.fill(dots, with: .color(.white.opacity(0.05)))
  }

  private static func squircle(_ rect: CGRect) -> Path {
    RoundedRectangle(cornerRadius: rect.width * 0.3, style: .continuous).path(in: rect)
  }

  /// Three translucent squircles, back ones up and to the left, drawing
  /// apart and together as if breathing, with a halo behind.
  private static func squircles(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double, _ intro: Double) {
    let c = CGPoint(x: size.width / 2, y: size.height * 0.46)
    let s = min(size.width, size.height) * 0.34
    let halo = s * 1.4
    ctx.fill(
      Path(ellipseIn: CGRect(x: c.x - halo, y: c.y - halo, width: halo * 2, height: halo * 2)),
      with: .radialGradient(Gradient(colors: [yellow.opacity(0.22 * intro), .clear]), center: c, startRadius: 0, endRadius: halo))
    let breath = 0.5 + 0.5 * sin(t * 1.1)
    let spread = s * (0.10 + 0.08 * breath) * intro + s * 0.6 * (1 - intro)
    let alphas = [0.16, 0.30, 0.52]
    ctx.blendMode = .screen
    for i in 0..<3 {
      let k = Double(i - 1)
      let lift = sin(t * 0.8 + Double(i) * 0.9) * s * 0.015
      let center = CGPoint(x: c.x + k * spread, y: c.y + k * spread + lift)
      var layer = ctx
      layer.opacity = intro
      layer.translateBy(x: center.x, y: center.y)
      layer.rotate(by: .degrees(k * 3 * sin(t * 0.5)))
      let rect = CGRect(x: -s / 2, y: -s / 2, width: s, height: s)
      let path = squircle(rect)
      layer.fill(
        path,
        with: .linearGradient(
          Gradient(colors: [yellow.opacity(alphas[i] * 1.25), yellow.opacity(alphas[i] * 0.75)]),
          startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
      layer.stroke(path, with: .color(rim.opacity(0.35 + 0.15 * Double(i))), lineWidth: 1.5)
    }
    ctx.blendMode = .normal
  }

  /// A small app window inside a capture frame; the cursor glides between
  /// three buttons and clicks each with a ring.
  private static func capture(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double, _ intro: Double) {
    let w = min(size.width * 0.64, size.height * 0.9)
    let h = w * 0.62
    let win = CGRect(x: (size.width - w) / 2, y: size.height * 0.44 - h / 2 + (1 - intro) * 30, width: w, height: h)
    ctx.opacity = intro

    // Capture frame: yellow corners, breathing outward.
    let pad = 14 + 4 * sin(t * 2)
    let frame = win.insetBy(dx: -pad, dy: -pad)
    let arm = 22.0
    var corners = Path()
    for (x, y, dx, dy) in [(frame.minX, frame.minY, 1.0, 1.0), (frame.maxX, frame.minY, -1, 1), (frame.minX, frame.maxY, 1, -1), (frame.maxX, frame.maxY, -1, -1)] {
      corners.move(to: CGPoint(x: x + dx * arm, y: y))
      corners.addLine(to: CGPoint(x: x, y: y))
      corners.addLine(to: CGPoint(x: x, y: y + dy * arm))
    }
    ctx.stroke(corners, with: .color(yellow), style: StrokeStyle(lineWidth: 2, lineCap: .square))
    let clock = String(format: "00:%04.1f", t.truncatingRemainder(dividingBy: 60))
    ctx.draw(
      Text(clock).font(Kit.Font.mono(11)).foregroundColor(yellow.opacity(0.9)),
      at: CGPoint(x: frame.minX, y: frame.minY - 12), anchor: .leading)

    // The window.
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous).path(in: win)
    var shadow = ctx
    shadow.addFilter(.shadow(color: .black.opacity(0.6), radius: 30, y: 14))
    shadow.fill(shape, with: .color(Color(hex: 0x18181b)))
    ctx.stroke(shape, with: .color(Color(hex: 0x3f3f46)), lineWidth: 1)
    for i in 0..<3 {
      let dot = CGRect(x: win.minX + 14 + Double(i) * 16, y: win.minY + 12, width: 9, height: 9)
      ctx.fill(Path(ellipseIn: dot), with: .color(Color(hex: 0x3f3f46)))
    }
    let side = CGRect(x: win.minX, y: win.minY + 32, width: w * 0.26, height: h - 32)
    ctx.fill(Path(side), with: .color(Color(hex: 0x141416)))
    for i in 0..<5 {
      ctx.fill(
        Path(roundedRect: CGRect(x: side.minX + 14, y: side.minY + 16 + Double(i) * 22, width: side.width * (i % 2 == 0 ? 0.62 : 0.48), height: 7), cornerRadius: 3),
        with: .color(Color(hex: 0x27272a)))
    }
    let body = CGRect(x: side.maxX + 20, y: side.minY + 18, width: win.maxX - side.maxX - 40, height: h - 70)
    for i in 0..<3 {
      ctx.fill(
        Path(roundedRect: CGRect(x: body.minX, y: body.minY + Double(i) * 18, width: body.width * [0.9, 0.7, 0.8][i], height: 8), cornerRadius: 3),
        with: .color(Color(hex: 0x27272a)))
    }

    // Three buttons the cursor visits in turn.
    let buttons = (0..<3).map { i in
      CGRect(x: body.minX + Double(i) * (body.width / 3), y: body.maxY - 46, width: body.width / 3 - 10, height: 30)
    }
    let period = 1.6
    let phase = t / period
    let index = Int(phase) % 3
    let local = phase - floor(phase)
    let move = smooth(local / 0.55)
    let from = buttons[(index + 2) % 3], to = buttons[index]
    let a = CGPoint(x: from.midX, y: from.midY), b = CGPoint(x: to.midX, y: to.midY)
    let lift = sin(move * .pi) * 40
    let cursor = CGPoint(x: a.x + (b.x - a.x) * move, y: a.y + (b.y - a.y) * move - lift)
    for (i, rect) in buttons.enumerated() {
      let pressed = i == index && local > 0.55
      let path = Path(roundedRect: rect, cornerRadius: 5)
      ctx.fill(path, with: .color(pressed ? yellow.opacity(0.9) : Color(hex: 0x27272a)))
      ctx.fill(
        Path(roundedRect: rect.insetBy(dx: rect.width * 0.28, dy: 12), cornerRadius: 2),
        with: .color(pressed ? Color(hex: 0x1c1606).opacity(0.7) : Color(hex: 0x52525b)))
    }
    if local > 0.55 {
      let r = smooth((local - 0.55) / 0.45)
      let radius = 8 + 26 * r
      ctx.stroke(
        Path(ellipseIn: CGRect(x: b.x - radius, y: b.y - radius, width: radius * 2, height: radius * 2)),
        with: .color(yellow.opacity(0.9 * (1 - r))), lineWidth: 2)
    }
    pointer(&ctx, at: cursor)
    ctx.opacity = 1
  }

  /// The arrow pointer, white with a dark edge.
  private static func pointer(_ ctx: inout GraphicsContext, at p: CGPoint) {
    var arrow = Path()
    let pts: [(Double, Double)] = [(0, 0), (0, 17), (4.2, 13), (7.2, 19.5), (10, 18.3), (7.1, 12), (12.5, 12)]
    arrow.move(to: CGPoint(x: p.x + pts[0].0, y: p.y + pts[0].1))
    for q in pts.dropFirst() { arrow.addLine(to: CGPoint(x: p.x + q.0 * 1.15, y: p.y + q.1 * 1.15)) }
    arrow.closeSubpath()
    var shadow = ctx
    shadow.addFilter(.shadow(color: .black.opacity(0.5), radius: 4, y: 2))
    shadow.fill(arrow, with: .color(.white))
    ctx.stroke(arrow, with: .color(.black), lineWidth: 1.1)
  }

  /// Recordings, as small framed thumbnails, dropping one after another
  /// into a folder named after the save folder.
  private static func folder(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double, _ intro: Double, name: String) {
    let fw = min(size.width * 0.5, 380.0)
    let fh = fw * 0.62
    let base = CGPoint(x: size.width / 2, y: size.height * 0.62 + (1 - intro) * 30)
    let back = CGRect(x: base.x - fw / 2, y: base.y - fh / 2, width: fw, height: fh)
    ctx.opacity = intro

    // Folder back, with its tab.
    var backPath = Path(roundedRect: back, cornerRadius: 12, style: .continuous)
    backPath.addPath(Path(roundedRect: CGRect(x: back.minX, y: back.minY - 18, width: fw * 0.36, height: 30), cornerRadius: 8, style: .continuous))
    ctx.fill(backPath, with: .color(Color(hex: 0x27272a)))

    // Cards: each falls from above into the folder, then the next.
    let looks: [[UInt32]] = [[0xff9a5a, 0x7c3aed], [0x3b82f6, 0x22d3ee], [0x8b5cf6, 0xc084fc], [0x5eead4, 0x0d9488]]
    let period = 5.6
    let cw = fw * 0.66, ch = cw * 9 / 16
    for i in 0..<4 {
      let p = ((t - Double(i) * period / 4) / period).truncatingRemainder(dividingBy: 1)
      guard p >= 0 else { continue }
      let fall = smooth(p / 0.42)
      let top = -ch - 20
      let rest = back.minY + 8
      let y = top + (rest - top) * fall + max(0, p - 0.42) * 120
      let fade = p < 0.42 ? 1 : max(0, 1 - (p - 0.42) / 0.3)
      let tilt = (Double(i % 2 == 0 ? 1 : -1)) * 6 * (1 - fall)
      var card = ctx
      card.opacity = intro * fade
      card.translateBy(x: base.x, y: y + ch / 2)
      card.rotate(by: .degrees(tilt))
      let rect = CGRect(x: -cw / 2, y: -ch / 2, width: cw, height: ch)
      let shape = Path(roundedRect: rect, cornerRadius: 8, style: .continuous)
      card.fill(
        shape,
        with: .linearGradient(
          Gradient(colors: looks[i].map { Color(hex: $0) }), startPoint: CGPoint(x: rect.minX, y: rect.minY),
          endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
      let inner = rect.insetBy(dx: cw * 0.16, dy: ch * 0.17)
      card.fill(Path(roundedRect: inner, cornerRadius: 5, style: .continuous), with: .color(Color(hex: 0x18181b).opacity(0.92)))
      card.stroke(shape, with: .color(.white.opacity(0.15)), lineWidth: 1)
    }

    // Folder front, over the cards' lower half.
    let front = CGRect(x: back.minX, y: back.minY + fh * 0.32, width: fw, height: fh * 0.68)
    let frontPath = Path(roundedRect: front, cornerRadius: 12, style: .continuous)
    var lifted = ctx
    lifted.addFilter(.shadow(color: .black.opacity(0.45), radius: 18, y: -4))
    lifted.fill(
      frontPath,
      with: .linearGradient(
        Gradient(colors: [Color(hex: 0x3f3f46), Color(hex: 0x27272a)]), startPoint: CGPoint(x: 0, y: front.minY),
        endPoint: CGPoint(x: 0, y: front.maxY)))
    ctx.stroke(
      Path { p in
        p.move(to: CGPoint(x: front.minX + 14, y: front.minY + 0.5))
        p.addLine(to: CGPoint(x: front.maxX - 14, y: front.minY + 0.5))
      }, with: .color(yellow.opacity(0.7)), lineWidth: 1.5)
    ctx.draw(
      Text(name).font(Kit.Font.mono(13)).foregroundColor(Kit.Palette.mutedForeground),
      at: CGPoint(x: front.midX, y: front.midY + 6))
    ctx.opacity = 1
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
  }
}
