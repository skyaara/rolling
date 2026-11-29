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

/// The welcome's moving pictures, isometric line drawings redrawn each
/// frame on a floor of faint grid lines with small outlines rising off it: the logo's three
/// slabs floating and turning, a window being captured and clicked, and
/// recordings dropping into their folder. The scene leans a little toward
/// the mouse. Under each, a `rolling` command types itself out.
private struct OnboardingArt: View {
  let step: Int
  let folderName: String
  @State private var start = Date()
  @State private var lean = Lean()

  /// Where the mouse is over the art, eased so the scene follows it smoothly.
  final class Lean {
    var target = CGPoint.zero
    var current = CGPoint.zero
    var last: Date?

    func advance(to now: Date) -> CGPoint {
      let dt = last.map { min(0.05, now.timeIntervalSince($0)) } ?? 0
      last = now
      let k = 1 - exp(-dt * 3.5)
      current.x += (target.x - current.x) * k
      current.y += (target.y - current.y) * k
      return current
    }
  }

  var body: some View {
    GeometryReader { geo in
      scene
        .onContinuousHover { phase in
          switch phase {
          case .active(let p):
            lean.target = CGPoint(x: p.x / max(1, geo.size.width) * 2 - 1, y: p.y / max(1, geo.size.height) * 2 - 1)
          case .ended:
            lean.target = .zero
          }
        }
    }
  }

  private var scene: some View {
    TimelineView(.animation) { timeline in
      let t = timeline.date.timeIntervalSince(start)
      ZStack(alignment: .bottomLeading) {
        Canvas { ctx, size in
          let m = lean.advance(to: timeline.date)
          let unit = min(size.width, size.height) / 640
          let center = CGPoint(
            x: size.width * 0.5 + m.x * 16 * unit, y: size.height * 0.56 + m.y * 10 * unit + sin(t * 0.6) * 3 * unit)
          let iso = Iso(origin: center, unit: unit)
          Art.backdrop(&ctx, size, t, m)
          Art.grid(&ctx, iso, t)
          Art.motes(&ctx, iso, t)
          switch step {
          case 0: Art.stack(&ctx, iso, t)
          case 1: Art.capture(&ctx, iso, t)
          default: Art.box(&ctx, iso, t, name: folderName)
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
    let shown = max(0, min(line.count, Int((t - 0.6) * 20)))
    let caret = Int(t * 2) % 2 == 0 || shown < line.count
    return HStack(spacing: 0) {
      Text("$ ").foregroundStyle(Kit.Palette.subtle)
      Text(String(line.prefix(shown))).foregroundStyle(Kit.Palette.mutedForeground)
      Rectangle().fill(Kit.Palette.mutedForeground.opacity(caret ? 0.9 : 0)).frame(width: 7, height: 14).padding(.leading, 1)
    }
    .font(Kit.Font.mono(13))
  }
}

/// Isometric projection: x runs down to the right, y down to the left,
/// z up, at 30°.
private struct Iso {
  var origin: CGPoint
  var unit: Double
  static let c = cos(Double.pi / 6)
  static let s = sin(Double.pi / 6)

  func p(_ x: Double, _ y: Double, _ z: Double = 0) -> CGPoint {
    CGPoint(x: origin.x + (x - y) * Self.c * unit, y: origin.y + (x + y) * Self.s * unit - z * unit)
  }

  /// The floor plane lifted to `z`, as a transform from plane coordinates.
  func plane(_ z: Double) -> CGAffineTransform {
    CGAffineTransform(a: Self.c * unit, b: Self.s * unit, c: -Self.c * unit, d: Self.s * unit, tx: origin.x, ty: origin.y - z * unit)
  }

  /// The upright wall at y = `y0`, from (along x, down from z = 0).
  func wallX(_ y0: Double) -> CGAffineTransform {
    CGAffineTransform(a: Self.c * unit, b: Self.s * unit, c: 0, d: unit, tx: origin.x - y0 * Self.c * unit, ty: origin.y + y0 * Self.s * unit)
  }

  /// The upright wall at x = `x0`, from (along y, down from z = 0).
  func wallY(_ x0: Double) -> CGAffineTransform {
    CGAffineTransform(a: -Self.c * unit, b: Self.s * unit, c: 0, d: unit, tx: origin.x + x0 * Self.c * unit, ty: origin.y + x0 * Self.s * unit)
  }
}

/// Line drawings: white strokes on the dark stage, surfaces filled with the
/// stage's own colour so what's behind stays hidden, light hatching for
/// shade. Lines draw themselves in when a step appears.
private enum Art {
  static let stage = Color(hex: 0x09090b)
  static let ink = Color.white

  // MARK: Easing

  static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
  static func smooth(_ x: Double) -> Double { let c = clamp(x); return c * c * c * (c * (6 * c - 15) + 10) }
  /// Overshoots a little and settles, like a soft spring.
  static func spring(_ x: Double) -> Double {
    let c = clamp(x)
    return 1 - exp(-6 * c) * cos(9 * c) * (1 - c * 0.2)
  }
  /// A deterministic 0–1 value per index, for scattering.
  static func hash(_ i: Int, _ salt: Double) -> Double {
    let v = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
    return v - floor(v)
  }

  // MARK: Stage

  /// The dark stage, a faint light that leans with the mouse.
  static func backdrop(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double, _ m: CGPoint) {
    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(stage))
    let c = CGPoint(x: size.width * (0.5 + 0.03 * sin(t * 0.2)) - m.x * 30, y: size.height * 0.42 - m.y * 20)
    let r = max(size.width, size.height) * 0.6
    ctx.fill(
      Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
      with: .radialGradient(Gradient(colors: [ink.opacity(0.05), ink.opacity(0)]), center: c, startRadius: 0, endRadius: r))
  }

  /// An isometric grid on the floor, fading out from the middle.
  static func grid(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double) {
    let gap = 40.0, n = 9
    let reveal = smooth(t / 1.4)
    ctx.drawLayer { layer in
      var lines = Path()
      for k in -n...n {
        let v = Double(k) * gap
        let reach = Double(n) * gap * reveal
        lines.move(to: iso.p(v, -reach))
        lines.addLine(to: iso.p(v, reach))
        lines.move(to: iso.p(-reach, v))
        lines.addLine(to: iso.p(reach, v))
      }
      layer.stroke(lines, with: .color(ink.opacity(0.07)), lineWidth: 1)
      let c = iso.p(0, 0)
      let r = Double(n) * gap * iso.unit * 1.05
      layer.blendMode = .destinationIn
      layer.fill(
        Path(CGRect(x: c.x - r * 2, y: c.y - r * 2, width: r * 4, height: r * 4)),
        with: .radialGradient(Gradient(colors: [.white, .white.opacity(0)]), center: c, startRadius: r * 0.15, endRadius: r))
    }
  }

  /// Small outlined diamonds drifting up off the floor.
  static func motes(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double) {
    let height = 320.0
    for i in 0..<30 {
      let x = (hash(i, 1) - 0.5) * 440
      let y = (hash(i, 2) - 0.5) * 440
      let speed = 8 + hash(i, 3) * 12
      let z = (t * speed + hash(i, 4) * height).truncatingRemainder(dividingBy: height)
      let sway = sin(t * 0.7 + Double(i)) * 6
      let alpha = sin(.pi * z / height) * (0.2 + 0.4 * hash(i, 5))
      let side = 3 + hash(i, 6) * 3
      let rect = CGRect(x: x + sway - side / 2, y: y - side / 2, width: side, height: side)
      ctx.stroke(Path(rect).applying(iso.plane(z)), with: .color(ink.opacity(alpha)), lineWidth: 0.8)
    }
  }

  // MARK: Pieces

  /// A rounded rectangle in the plane as points, turned by `angle` about its
  /// middle.
  static func outline(_ rect: CGRect, radius: Double, angle: Double = 0) -> [CGPoint] {
    let r = min(radius, rect.width / 2, rect.height / 2)
    let corners = [
      (CGPoint(x: rect.maxX - r, y: rect.minY + r), -Double.pi / 2),
      (CGPoint(x: rect.maxX - r, y: rect.maxY - r), 0),
      (CGPoint(x: rect.minX + r, y: rect.maxY - r), Double.pi / 2),
      (CGPoint(x: rect.minX + r, y: rect.minY + r), Double.pi),
    ]
    var pts: [CGPoint] = []
    for (c, a0) in corners {
      for k in 0...6 {
        let a = a0 + Double(k) / 6 * .pi / 2
        pts.append(CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
      }
    }
    guard angle != 0 else { return pts }
    let (s, co) = (sin(angle), cos(angle))
    return pts.map { p in
      let dx = p.x - rect.midX, dy = p.y - rect.midY
      return CGPoint(x: rect.midX + dx * co - dy * s, y: rect.midY + dx * s + dy * co)
    }
  }

  static func polygon(_ pts: [CGPoint]) -> Path {
    var path = Path()
    path.addLines(pts)
    path.closeSubpath()
    return path
  }

  /// The convex hull of `pts` (monotone chain).
  static func hull(_ pts: [CGPoint]) -> [CGPoint] {
    let sorted = pts.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
    var lower: [CGPoint] = [], upper: [CGPoint] = []
    for p in sorted {
      while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
      lower.append(p)
    }
    for p in sorted.reversed() {
      while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
      upper.append(p)
    }
    return Array(lower.dropLast() + upper.dropLast())
  }

  /// A slab drawn in line: `shape` (plane points) from `z` up by `depth`.
  /// The body hides what's behind it; its silhouette and top are stroked,
  /// drawn in up to `draw` (0–1); `hatch` shades the top.
  static func slab(
    _ ctx: inout GraphicsContext, _ iso: Iso, _ shape: [CGPoint], z: Double, depth: Double, draw: Double = 1,
    alpha: Double = 0.9, hatch: Double = 0, fill: Color = stage
  ) {
    let bottom = shape.map { iso.p($0.x, $0.y, z) }
    let top = shape.map { iso.p($0.x, $0.y, z + depth) }
    let body = polygon(hull(bottom + top))
    let face = polygon(top)
    ctx.fill(body, with: .color(stage))
    ctx.stroke(body.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(alpha)), lineWidth: 1.2)
    ctx.fill(face, with: .color(fill))
    if hatch > 0 {
      var shade = ctx
      shade.clip(to: face)
      shade.concatenate(iso.plane(z + depth))
      let box = polygon(shape).boundingRect
      var lines = Path()
      var u = box.minX - box.height
      while u < box.maxX {
        lines.move(to: CGPoint(x: u, y: box.maxY))
        lines.addLine(to: CGPoint(x: u + box.height, y: box.minY))
        u += 9
      }
      shade.stroke(lines, with: .color(ink.opacity(hatch * draw)), lineWidth: 0.8)
    }
    ctx.stroke(face.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(alpha)), lineWidth: 1.2)
  }

  /// A dashed outline on the floor, under something lifted off it.
  static func footprint(_ ctx: inout GraphicsContext, _ iso: Iso, _ shape: [CGPoint], alpha: Double) {
    ctx.stroke(
      polygon(shape.map { iso.p($0.x, $0.y, 0) }), with: .color(ink.opacity(alpha)),
      style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
  }

  // MARK: Scenes

  /// The logo as three slabs, drawn in, falling into a stack with a spring,
  /// then floating and turning, each a beat behind the one below. Dashed
  /// drop lines tie them to their footprint on the floor.
  static func stack(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double) {
    let side = 190.0
    let rect = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
    var slabs: [([CGPoint], Double, Double)] = []
    for i in 0..<3 {
      let k = Double(i)
      let land = spring((t - 0.2 - k * 0.25) / 1.2)
      let bob = sin(t * 1.2 - k * 0.8) * 9
      let z = 22 + k * 52 + bob + (1 - land) * 220
      let angle = (sin(t * 0.4 - k * 0.4) * 12 + (1 - land) * 30) * .pi / 180
      let shift = sin(t * 0.8 + k) * 5
      slabs.append((outline(rect.offsetBy(dx: shift, dy: -shift), radius: side * 0.3, angle: angle), z, smooth((t - k * 0.3) / 1.3)))
    }
    let base = slabs[0].0
    footprint(&ctx, iso, base, alpha: 0.22 * slabs[0].2)
    // Drop lines from the lowest slab's near corners to the floor.
    if let near = base.max(by: { $0.x + $0.y < $1.x + $1.y }) {
      for p in [near, base.max(by: { $0.x - $0.y < $1.x - $1.y })!, base.min(by: { $0.x - $0.y < $1.x - $1.y })!] {
        var drop = Path()
        drop.move(to: iso.p(p.x, p.y, 0))
        drop.addLine(to: iso.p(p.x, p.y, slabs[0].1))
        ctx.stroke(drop, with: .color(ink.opacity(0.18 * slabs[0].2)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
      }
    }
    for (i, (shape, z, draw)) in slabs.enumerated() {
      slab(&ctx, iso, shape, z: z, depth: 12, draw: draw, alpha: 0.55 + 0.17 * Double(i), hatch: i == 2 ? 0.16 : 0.07)
    }
  }

  /// A window lying on the floor, a capture frame round it and a dashed line
  /// sweeping across; the cursor hovers over, dips to click each of three
  /// keys in turn, which sink and ring.
  static func capture(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double) {
    let draw = smooth(t / 1.3)
    let w = 330.0, h = 230.0
    let win = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
    let topZ = 14.0
    let shape = outline(win, radius: 14)
    slab(&ctx, iso, shape, z: 0, depth: topZ, draw: draw, alpha: 0.85)

    var face = ctx
    face.concatenate(iso.plane(topZ))
    let detail = ink.opacity(0.45 * draw)
    for i in 0..<3 {
      face.stroke(Path(ellipseIn: CGRect(x: win.minX + 16 + Double(i) * 15, y: win.minY + 14, width: 8, height: 8)), with: .color(detail), lineWidth: 1)
    }
    var bar = Path()
    bar.move(to: CGPoint(x: win.minX, y: win.minY + 34))
    bar.addLine(to: CGPoint(x: win.maxX, y: win.minY + 34))
    let sidebar = CGRect(x: win.minX, y: win.minY + 34, width: w * 0.28, height: h - 34)
    bar.move(to: CGPoint(x: sidebar.maxX, y: sidebar.minY))
    bar.addLine(to: CGPoint(x: sidebar.maxX, y: sidebar.maxY))
    face.stroke(bar.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(0.35)), lineWidth: 1)
    var text = Path()
    for i in 0..<5 {
      let y = sidebar.minY + 20 + Double(i) * 22
      text.move(to: CGPoint(x: sidebar.minX + 14, y: y))
      text.addLine(to: CGPoint(x: sidebar.minX + 14 + sidebar.width * (i % 2 == 0 ? 0.6 : 0.42) * draw, y: y))
    }
    let body = CGRect(x: sidebar.maxX + 18, y: sidebar.minY + 18, width: win.maxX - sidebar.maxX - 36, height: h - 66)
    for i in 0..<3 {
      let y = body.minY + Double(i) * 16
      text.move(to: CGPoint(x: body.minX, y: y))
      text.addLine(to: CGPoint(x: body.minX + body.width * [0.9, 0.62, 0.78][i] * draw, y: y))
    }
    face.stroke(text, with: .color(ink.opacity(0.3)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

    let keys = (0..<3).map { i in
      CGRect(x: body.minX + Double(i) * (body.width / 3), y: body.maxY - 44, width: body.width / 3 - 10, height: 30)
    }
    // The cursor's round: glide (arcing up), dip, click, rise.
    let period = 1.9
    let phase = max(0, t - 0.8) / period
    let index = Int(phase) % 3
    let local = phase - floor(phase)
    let glide = smooth(local / 0.5)
    let from = keys[(index + 2) % 3], to = keys[index]
    let px = from.midX + (to.midX - from.midX) * glide
    let py = from.midY + (to.midY - from.midY) * glide
    let press = local < 0.5 ? 0 : sin(clamp((local - 0.5) / 0.3) * .pi)
    let hover = 36 + sin(glide * .pi) * 28 - press * 32

    for (i, key) in keys.enumerated() {
      let pressed = i == index ? press : 0
      let lit = i == index && local > 0.55 ? clamp((local - 0.55) / 0.1) * (1 - clamp((local - 0.9) / 0.1)) : 0
      slab(
        &ctx, iso, outline(key, radius: 5), z: topZ, depth: 5 - pressed * 4.5, draw: draw, alpha: 0.6 + 0.35 * lit,
        hatch: 0.08 + 0.35 * lit)
    }
    if local > 0.55 {
      let r = smooth((local - 0.55) / 0.45)
      let radius = 6 + 42 * r
      face.stroke(
        Path(ellipseIn: CGRect(x: to.midX - radius, y: to.midY - radius, width: radius * 2, height: radius * 2)),
        with: .color(ink.opacity(0.8 * (1 - r))), lineWidth: 1.2)
    }
    // A dashed line sweeping across, as if being recorded.
    let sweep = smooth((t / 3.4).truncatingRemainder(dividingBy: 1))
    let sx = win.minX + 8 + (w - 16) * sweep
    var scan = Path()
    scan.move(to: CGPoint(x: sx, y: win.minY + 6))
    scan.addLine(to: CGPoint(x: sx, y: win.maxY - 6))
    face.stroke(scan, with: .color(ink.opacity(0.35 * draw)), style: StrokeStyle(lineWidth: 1, dash: [4, 4], dashPhase: t * 20))

    // Capture frame round it, on the floor, breathing.
    var floorCtx = ctx
    floorCtx.concatenate(iso.plane(0))
    let pad = 20 + 5 * sin(t * 2)
    let frame = win.insetBy(dx: -pad, dy: -pad)
    let arm = 26.0 * draw
    var corners = Path()
    for (x, y, dx, dy) in [(frame.minX, frame.minY, 1.0, 1.0), (frame.maxX, frame.minY, -1, 1), (frame.minX, frame.maxY, 1, -1), (frame.maxX, frame.maxY, -1, -1)] {
      corners.move(to: CGPoint(x: x + dx * arm, y: y))
      corners.addLine(to: CGPoint(x: x, y: y))
      corners.addLine(to: CGPoint(x: x, y: y + dy * arm))
    }
    floorCtx.stroke(corners, with: .color(ink.opacity(0.9)), style: StrokeStyle(lineWidth: 1.6, lineCap: .square))

    // The cursor's dashed drop line to the window, then the cursor itself.
    var drop = Path()
    drop.move(to: iso.p(px, py, topZ))
    drop.addLine(to: iso.p(px, py, topZ + hover))
    ctx.stroke(drop, with: .color(ink.opacity(0.25 * draw)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
    let mark = 4.0
    face.stroke(Path(ellipseIn: CGRect(x: px - mark, y: py - mark, width: mark * 2, height: mark * 2)), with: .color(ink.opacity(0.4 * draw)), lineWidth: 1)
    pointer(&ctx, at: iso.p(px, py, topZ + hover), scale: iso.unit * 1.25, alpha: draw)

    // A running clock above the back corner.
    let tag = iso.p(frame.minX, frame.minY, 40)
    let clock = String(format: "REC  00:%04.1f", t.truncatingRemainder(dividingBy: 60))
    let dot = CGRect(x: tag.x - 15, y: tag.y - 4, width: 8, height: 8)
    ctx.stroke(Path(ellipseIn: dot), with: .color(ink.opacity(0.8 * draw)), lineWidth: 1)
    if Int(t * 2) % 2 == 0 { ctx.fill(Path(ellipseIn: dot.insetBy(dx: 2, dy: 2)), with: .color(ink.opacity(0.8 * draw))) }
    ctx.draw(Text(clock).font(Kit.Font.mono(11)).foregroundColor(ink.opacity(0.6 * draw)), at: tag, anchor: .leading)
  }

  /// The arrow pointer in line: the stage's colour inside, a white edge.
  static func pointer(_ ctx: inout GraphicsContext, at p: CGPoint, scale: Double, alpha: Double) {
    let pts: [(Double, Double)] = [(0, 0), (0, 17), (4.2, 13), (7.2, 19.5), (10, 18.3), (7.1, 12), (12.5, 12)]
    var arrow = Path()
    arrow.move(to: p)
    for q in pts.dropFirst() { arrow.addLine(to: CGPoint(x: p.x + q.0 * scale, y: p.y + q.1 * scale)) }
    arrow.closeSubpath()
    ctx.fill(arrow, with: .color(stage))
    ctx.stroke(arrow, with: .color(ink.opacity(alpha)), lineWidth: 1.3)
  }

  /// An open box on the floor, labelled with the save folder's name.
  /// Recordings, as thin slabs, drop in one by one with a bounce and stack
  /// up, then the stack settles down into the box and the next round starts.
  static func box(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double, name: String) {
    let draw = smooth(t / 1.3)
    let bw = 270.0, bd = 190.0, wall = 74.0
    let r = CGRect(x: -bw / 2, y: -bd / 2, width: bw, height: bd)
    let line = ink.opacity(0.85)

    func quad(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ c: (Double, Double, Double), _ d: (Double, Double, Double)) -> Path {
      polygon([iso.p(a.0, a.1, a.2), iso.p(b.0, b.1, b.2), iso.p(c.0, c.1, c.2), iso.p(d.0, d.1, d.2)])
    }
    // Floor and the back walls (far from us).
    let floorPath = quad((r.minX, r.minY, 0), (r.maxX, r.minY, 0), (r.maxX, r.maxY, 0), (r.minX, r.maxY, 0))
    ctx.fill(floorPath, with: .color(stage))
    ctx.stroke(floorPath.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(0.4)), lineWidth: 1)
    let backWall = quad((r.minX, r.minY, 0), (r.maxX, r.minY, 0), (r.maxX, r.minY, wall), (r.minX, r.minY, wall))
    let leftWall = quad((r.minX, r.minY, 0), (r.minX, r.maxY, 0), (r.minX, r.maxY, wall), (r.minX, r.minY, wall))
    for path in [backWall, leftWall] {
      ctx.fill(path, with: .color(stage))
      ctx.stroke(path.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(0.45)), lineWidth: 1)
    }

    // The round of cards.
    let period = 7.4
    let round = max(0, t - 0.6).truncatingRemainder(dividingBy: period)
    let cw = 200.0, ch = 118.0
    let settle = smooth((round - 6.0) / 1.2)
    var above: [(Int, Double, Double, Double)] = []
    var inside: [(Int, Double, Double, Double)] = []
    for i in 0..<4 {
      let k = Double(i)
      let land = 0.35 + k * 1.25
      guard round > land - 0.05 else { continue }
      let fall = spring((round - land) / 0.9)
      let z = 8 + k * 10 - settle * 50 + (1 - fall) * 300
      let alpha = clamp((round - land + 0.05) / 0.25) * (1 - settle)
      let spin = (1 - fall) * (i % 2 == 0 ? 18.0 : -18.0)
      if z > wall - 4 { above.append((i, z, alpha, spin)) } else { inside.append((i, z, alpha, spin)) }
    }
    func card(_ ctx: inout GraphicsContext, _ i: Int, _ z: Double, _ alpha: Double, _ spin: Double) {
      let rect = CGRect(x: -cw / 2 + Double(i % 2) * 6, y: -ch / 2 - Double(i) * 3, width: cw, height: ch)
      ctx.drawLayer { layer in
        layer.opacity = alpha
        slab(&layer, iso, outline(rect, radius: 8, angle: spin * .pi / 180), z: z, depth: 5, alpha: 0.85, hatch: 0.06)
        let inner = outline(rect.insetBy(dx: cw * 0.16, dy: ch * 0.18), radius: 4, angle: spin * .pi / 180)
        layer.stroke(polygon(inner.map { iso.p($0.x, $0.y, z + 5) }), with: .color(ink.opacity(0.5)), lineWidth: 1)
      }
    }
    for (i, z, a, s) in inside { card(&ctx, i, z, a, s) }

    // Front walls (near us), over what's inside.
    let rightWall = quad((r.maxX, r.minY, 0), (r.maxX, r.maxY, 0), (r.maxX, r.maxY, wall), (r.maxX, r.minY, wall))
    let frontWall = quad((r.minX, r.maxY, 0), (r.maxX, r.maxY, 0), (r.maxX, r.maxY, wall), (r.minX, r.maxY, wall))
    for path in [rightWall, frontWall] {
      ctx.fill(path, with: .color(stage))
      ctx.stroke(path.trimmedPath(from: 0, to: draw), with: .color(line), lineWidth: 1.2)
    }
    // Hatching on the side wall, for shade.
    var shade = ctx
    shade.clip(to: rightWall)
    var hatch = Path()
    var u = r.minY - wall
    while u < r.maxY {
      hatch.move(to: iso.p(r.maxX, u, 0))
      hatch.addLine(to: iso.p(r.maxX, u + wall, wall))
      u += 9
    }
    shade.stroke(hatch, with: .color(ink.opacity(0.12 * draw)), lineWidth: 0.8)
    var front = ctx
    front.concatenate(iso.wallX(r.maxY))
    front.draw(Text(name).font(Kit.Font.mono(15)).foregroundColor(ink.opacity(0.7 * draw)), at: CGPoint(x: 0, y: -wall / 2))

    for (i, z, a, s) in above { card(&ctx, i, z, a, s) }
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
  }
}
