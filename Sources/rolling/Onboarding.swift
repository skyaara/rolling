import AppKit
import SwiftUI

/// The first-run welcome, filling the window: a moving picture on the left
/// for each step, the step itself on the right. What Rolling is and the
/// three ways to use it, the two permissions it records with, where
/// recordings are saved (and why macOS asks about Documents), the `rolling`
/// command and agent skill (offered), and the voices narration needs
/// (offered, never required). Any step can be skipped; Rolling › Welcome…
/// shows it again.
struct Onboarding: View {
  @ObservedObject var model: StudioModel
  @State private var step = 0
  @State private var folder = Library.folder
  /// Why the chosen folder couldn't be made, if it couldn't.
  @State private var folderProblem: String?
  @State private var screen = CGPreflightScreenCaptureAccess()
  @State private var accessibility = AX.isTrusted(prompt: false)
  @ObservedObject private var setup = AgentSetup.shared
  private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

  /// The steps, in order; the art on the left follows the same numbers.
  enum Step: Int, CaseIterable { case welcome, permissions, folder, agents, voice }
  private var steps: Int { Step.allCases.count }
  private var current: Step { Step(rawValue: step) ?? .welcome }

  var body: some View {
    HStack(spacing: 0) {
      ZStack {
        OnboardingArt(
          step: step, folderName: folder.lastPathComponent, screen: screen, accessibility: accessibility,
          voices: model.voicesReady, voiceDownload: model.voiceDownload, cli: setup.cliReady, skill: setup.skill)
          .id(step)
          .transition(.opacity)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .clipped()
      KitRule(vertical: true)
      panel.frame(width: 470)
    }
    .background(Kit.Palette.background)
    .overlay(alignment: .top) { KitDragArea().frame(height: Kit.Size.bar) }
    .onReceive(poll) { _ in
      guard current == .permissions else { return }
      screen = CGPreflightScreenCaptureAccess()
      accessibility = AX.isTrusted(prompt: false)
    }
  }

  private func go(_ next: Int) {
    withAnimation(.smooth(duration: 0.5)) { step = next }
  }

  /// Onward. Leaving the folder step makes the folder, so that if macOS asks
  /// about it, it asks now, right after the step said it would.
  private func forward() {
    if current == .folder {
      do {
        try Library.setFolder(folder)
        folderProblem = nil
      } catch {
        withAnimation(.smooth) {
          folderProblem = "Rolling can’t save there yet. Allow it in System Settings › Privacy & Security › Files & Folders, or choose another folder."
        }
        return
      }
    }
    go(step + 1)
  }

  // MARK: Panel

  private var panel: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: Kit.Space.m) {
        Text("Step \(step + 1) of \(steps)").font(Kit.Font.caption).foregroundStyle(Kit.Palette.mutedForeground)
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
          switch current {
          case .welcome: welcome
          case .permissions: permissions
          case .folder: saveFolder
          case .agents: agents
          case .voice: voices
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
          Button(step == 0 ? "Get started" : "Continue") { forward() }
            .buttonStyle(KitButtonStyle(kind: .primary))
            .keyboardShortcut(.defaultAction)
        } else {
          Button("Start using Rolling") { model.finishOnboarding(folder: folder) }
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
      title("Make demo videos of any Mac app")
      paragraph(
        "Rolling records an app’s real window, a few apps side by side, or your whole screen, and turns it into a finished video: zooms on clicks, a smooth cursor, narration and captions.")
      card {
        way("record.circle", "Record it yourself", "Press record, use the app, then stop.")
        KitRule()
        way("doc.text", "Play a script", "A short list of clicks and typing plays itself.")
        KitRule()
        way("terminal", "Hand it to an agent", "Claude Code or any agent runs `rolling` for you.")
      }
    }
  }

  private var permissions: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      title("Turn on two permissions")
      paragraph("macOS asks before any app records the screen or clicks in other apps. Rolling needs both to make a video.")
      card {
        permission(
          "Screen Recording", detail: "To record windows and screens.", on: screen, pane: "Privacy_ScreenCapture"
        ) { CGRequestScreenCaptureAccess() }
        KitRule()
        permission(
          "Accessibility", detail: "To click and type in apps, and show your shortcuts.", on: accessibility,
          pane: "Privacy_Accessibility"
        ) { _ = AX.isTrusted(prompt: true) }
      }
      note("After you turn on Screen Recording, macOS may ask you to quit and reopen Rolling. That’s expected.")
      note("Running `rolling` from Terminal or an agent? macOS asks for that app too, the first time.")
    }
  }

  private var saveFolder: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      title("Choose where videos go")
      paragraph("Each recording gets its own folder: the finished video, the raw recording, and what Rolling needs to render it again with a new look.")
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
          Button("Use ~/Documents/Rolling") {
            withAnimation(.smooth) { folder = Library.defaultFolder; folderProblem = nil }
          }
          .buttonStyle(KitButtonStyle(kind: .outline))
        }
        if let former = model.formerFolder, former != folder.standardizedFileURL {
          Button("Keep \((former.path as NSString).abbreviatingWithTildeInPath)") {
            withAnimation(.smooth) { folder = former; folderProblem = nil }
          }
          .buttonStyle(KitButtonStyle(kind: .outline))
          .help("Where your earlier recordings are")
        }
      }
      if let folderProblem {
        callout("exclamationmark.triangle", folderProblem)
      } else if let place = Self.guardedPlace(folder) {
        callout(
          "lock",
          "When you continue, macOS asks once whether Rolling can use your \(place) folder. Choose Allow, so Rolling can save your videos and list them.")
      }
      note("You can change it later with the folder button in the studio.")
    }
  }

  private var agents: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      title("Let agents make videos")
      paragraph("Install the `rolling` command and its skill, and Claude Code or any other agent can record, script and edit demos for you.")
      card {
        install("The rolling command", detail: setup.cliDetail, done: setup.cliReady) { setup.installCLI() }
        KitRule()
        install("Agent skill", detail: "Teaches agents how to use Rolling.", done: setup.skill) { setup.installSkill() }
      }
      if let message = setup.message {
        note(message)
      } else {
        note("Optional. Later: Settings, or run `rolling install-cli` and `rolling skill install`.")
      }
    }
    .onAppear { setup.refresh() }
  }

  private var voices: some View {
    VStack(alignment: .leading, spacing: Kit.Space.l) {
      title("Add a narrator")
      paragraph("Rolling can read lines from your script aloud and caption each word as it’s said. The voices run on this Mac.")
      HStack(spacing: Kit.Space.l) {
        VStack(alignment: .leading, spacing: 3) {
          Text("Voices").font(Kit.Font.strong).foregroundStyle(Kit.Palette.foreground)
          Text("\(Voice.downloadSize), downloaded once").font(Kit.Font.caption).foregroundStyle(Kit.Palette.mutedForeground)
        }
        Spacer(minLength: Kit.Space.m)
        if model.voicesReady {
          HStack(spacing: Kit.Space.xs) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
            Text("Ready").font(Kit.Font.value)
          }
          .foregroundStyle(Kit.Palette.primary)
          .transition(.scale.combined(with: .opacity))
        } else if let fraction = model.voiceDownload {
          VStack(alignment: .trailing, spacing: Kit.Space.xs) {
            Text(String(format: "%.0f%%", fraction * 100)).font(Kit.Font.value).foregroundStyle(Kit.Palette.mutedForeground)
            KitProgress(value: fraction).frame(width: 96)
          }
        } else {
          Button("Download") { model.getVoices() }.buttonStyle(KitButtonStyle(kind: .outline))
        }
      }
      .padding(.horizontal, Kit.Space.l)
      .frame(minHeight: 60)
      .background(Kit.Palette.background, ignoresSafeAreaEdges: [])
      .overlay(Rectangle().strokeBorder(Kit.Palette.border, lineWidth: 1))
      .animation(.smooth, value: model.voicesReady)
      note("Optional. You can skip this; Rolling offers it again the first time a video needs a voice.")
    }
  }

  // MARK: Pieces

  private func title(_ text: String) -> some View {
    Text(text).font(Kit.Font.sans(26, .semibold)).foregroundStyle(Kit.Palette.foreground)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.bottom, Kit.Space.xs)
  }

  private func paragraph(_ text: String) -> some View {
    Text(.init(text)).font(Kit.Font.sans(15)).foregroundStyle(Kit.Palette.foreground.opacity(0.78))
      .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
  }

  private func note(_ text: String) -> some View {
    Text(.init(text)).font(Kit.Font.sans(12.5)).foregroundStyle(Kit.Palette.mutedForeground)
      .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
  }

  /// A note worth stopping for, with an icon: what macOS is about to ask, or what went wrong.
  private func callout(_ symbol: String, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Kit.Space.s) {
      Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Kit.Palette.primary)
      Text(.init(text)).font(Kit.Font.sans(13)).foregroundStyle(Kit.Palette.foreground.opacity(0.85))
        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }
    .padding(Kit.Space.m)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Kit.Palette.background, ignoresSafeAreaEdges: [])
    .overlay(Rectangle().strokeBorder(Kit.Palette.border, lineWidth: 1))
  }

  /// Rows in a bordered box.
  private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(spacing: 0, content: content)
      .background(Kit.Palette.background, ignoresSafeAreaEdges: [])
      .overlay(Rectangle().strokeBorder(Kit.Palette.border, lineWidth: 1))
  }

  /// One way to use Rolling, in the welcome.
  private func way(_ symbol: String, _ name: String, _ detail: String) -> some View {
    HStack(spacing: Kit.Space.l) {
      Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(Kit.Palette.primary).frame(width: 20)
      VStack(alignment: .leading, spacing: 3) {
        Text(name).font(Kit.Font.strong).foregroundStyle(Kit.Palette.foreground)
        Text(.init(detail)).font(Kit.Font.caption).foregroundStyle(Kit.Palette.mutedForeground)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, Kit.Space.l)
    .padding(.vertical, Kit.Space.m)
  }

  /// The folder macOS guards that `url` is in (Documents, Desktop or
  /// Downloads), which it asks about before an app may use it.
  static func guardedPlace(_ url: URL) -> String? {
    let path = url.standardizedFileURL.path
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    for place in ["Documents", "Desktop", "Downloads"] where path == "\(home)/\(place)" || path.hasPrefix("\(home)/\(place)/") {
      return place
    }
    return nil
  }

  private func permission(_ name: String, detail: String, on: Bool, pane: String, ask: @escaping () -> Void) -> some View {
    HStack(spacing: Kit.Space.l) {
      VStack(alignment: .leading, spacing: 3) {
        Text(name).font(Kit.Font.strong).foregroundStyle(Kit.Palette.foreground)
        Text(detail).font(Kit.Font.caption).foregroundStyle(Kit.Palette.mutedForeground)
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
    .frame(minHeight: 60)
    .animation(.smooth, value: on)
  }

  private func install(_ name: String, detail: String, done: Bool, action: @escaping () -> Void) -> some View {
    HStack(spacing: Kit.Space.l) {
      VStack(alignment: .leading, spacing: 3) {
        Text(name).font(Kit.Font.strong).foregroundStyle(Kit.Palette.foreground)
        Text(.init(detail)).font(Kit.Font.caption).foregroundStyle(Kit.Palette.mutedForeground)
      }
      Spacer(minLength: Kit.Space.m)
      if done {
        HStack(spacing: Kit.Space.xs) {
          Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
          Text("Installed").font(Kit.Font.value)
        }
        .foregroundStyle(Kit.Palette.primary)
        .transition(.scale.combined(with: .opacity))
      } else {
        Button("Install", action: action).buttonStyle(KitButtonStyle(kind: .outline))
      }
    }
    .padding(.horizontal, Kit.Space.l)
    .frame(minHeight: 60)
    .animation(.smooth, value: done)
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = "Use this folder"
    panel.message = "Choose where Rolling saves recordings"
    guard panel.runModal() == .OK, let url = panel.url?.standardizedFileURL else { return }
    withAnimation(.smooth) {
      folder = Library.isRecording(url) ? url.deletingLastPathComponent() : url
      folderProblem = nil
    }
  }
}

// MARK: Art

/// The welcome's moving pictures: isometric line diagrams of how Rolling
/// works, redrawn each frame on a floor of faint grid lines. What it does
/// (your app, captured, rendered into a demo video with narration and
/// captions), how an agent drives it and the two permissions it needs
/// (their links turn solid once they're on), where the voice comes from
/// (its models' link turns solid once they're downloaded), and where
/// recordings go and what looks after them. The scene leans a little toward
/// the mouse. Under each, a `rolling` command types itself out.
private struct OnboardingArt: View {
  let step: Int
  let folderName: String
  let screen: Bool
  let accessibility: Bool
  let voices: Bool
  let voiceDownload: Double?
  let cli: Bool
  let skill: Bool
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
          let unit = min(size.width / 800, size.height / 640)
          let center = CGPoint(
            x: size.width * 0.5 + m.x * 16 * unit, y: size.height * 0.5 + m.y * 10 * unit + sin(t * 0.6) * 3 * unit)
          let iso = Iso(origin: center, unit: unit)
          // The stage runs on the wall clock, so it flows on unbroken from step to step.
          Art.backdrop(&ctx, size, timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600), m)
          Art.grid(&ctx, iso, t)
          Art.motes(&ctx, iso, t)
          switch Onboarding.Step(rawValue: step) ?? .welcome {
          case .welcome: Art.pipeline(&ctx, iso, t)
          case .permissions: Art.connections(&ctx, iso, t, screen: screen, accessibility: accessibility)
          case .folder: Art.library(&ctx, iso, t, name: folderName)
          case .agents: Art.anywhere(&ctx, iso, t, cli: cli, skill: skill)
          case .voice: Art.voices(&ctx, iso, t, ready: voices, download: voiceDownload)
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
    let lines = ["rolling record --app Safari", "rolling check", "rolling list", "rolling skill install", "rolling voice get"]
    let line = lines[min(step, lines.count - 1)]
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

  /// The stage shader (Resources/Shaders/Stage.metal), when the app was
  /// built with it.
  static let stageShader: ShaderFunction? = {
    guard let url = Bundle.main.url(forResource: "Stage", withExtension: "metallib") else { return nil }
    return ShaderFunction(library: ShaderLibrary(url: url), name: "rollingStage")
  }()

  /// The dark stage: a halftone cloud drifting under a light that leans
  /// with the mouse, or, without the shader, the light alone.
  static func backdrop(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double, _ m: CGPoint) {
    if let stageShader {
      let shader = Shader(
        function: stageShader,
        arguments: [.float2(size), .float(t), .float2(m), .color(stage), .color(ink)])
      ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .shader(shader))
      return
    }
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
    for i in 0..<16 {
      let x = (hash(i, 1) - 0.5) * 440
      let y = (hash(i, 2) - 0.5) * 440
      let speed = 8 + hash(i, 3) * 12
      let z = (t * speed + hash(i, 4) * height).truncatingRemainder(dividingBy: height)
      let sway = sin(t * 0.7 + Double(i)) * 6
      let alpha = sin(.pi * z / height) * (0.12 + 0.25 * hash(i, 5))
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

  // MARK: Diagram pieces

  /// How far along a piece has drawn in, `delay` seconds into the step.
  static func reveal(_ t: Double, _ delay: Double, _ length: Double = 0.9) -> Double { smooth((t - delay) / length) }

  static func label(_ ctx: inout GraphicsContext, _ text: String, at p: CGPoint, alpha: Double, size: Double = 11, anchor: UnitPoint = .center) {
    ctx.draw(Text(text).font(Kit.Font.mono(size)).foregroundColor(ink.opacity(alpha)), at: p, anchor: anchor)
  }

  /// A block's name, under it.
  static func name(_ ctx: inout GraphicsContext, _ text: String, at p: CGPoint, alpha: Double) {
    ctx.draw(Text(text).font(Kit.Font.sans(13, .medium)).foregroundColor(ink.opacity(alpha)), at: p)
  }

  /// A block: a slab at `center` on the floor with `icon` drawn on its top
  /// face, and its name under it. Returns the face's plane rectangle.
  @discardableResult
  static func block(
    _ ctx: inout GraphicsContext, _ iso: Iso, _ name: String, at center: CGPoint, size: CGSize, depth: Double = 12,
    lift: Double = 0, draw: Double, icon: (inout GraphicsContext, CGRect) -> Void
  ) -> CGRect {
    let rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    guard draw > 0 else { return rect }
    let shape = outline(rect, radius: 10)
    if lift > 0 { footprint(&ctx, iso, shape, alpha: 0.2 * draw) }
    slab(&ctx, iso, shape, z: lift, depth: depth, draw: draw, alpha: 0.85)
    var face = ctx
    face.concatenate(iso.plane(lift + depth))
    face.opacity = draw
    icon(&face, rect)
    let low = iso.p(rect.maxX, rect.maxY, lift)
    let mid = iso.p(rect.midX, rect.midY, 0)
    Art.name(&ctx, name, at: CGPoint(x: mid.x, y: low.y + 20), alpha: 0.8 * draw)
    return rect
  }

  /// A labelled link along the floor through `points` (plane), drawn in up
  /// to `draw`, an arrow at its end, packets flowing along it when `live`.
  static func link(
    _ ctx: inout GraphicsContext, _ iso: Iso, _ points: [CGPoint], label text: String, t: Double, draw: Double,
    live: Bool = true, side: Double = -1, speed: Double = 0.55, mark: Bool? = nil, pass: Pass = .line, at place: Double = 0.5
  ) {
    guard draw > 0, points.count >= 2 else { return }
    let z = 1.0
    var lengths: [Double] = []
    for i in 1..<points.count { lengths.append(hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)) }
    if pass == .label {
      linkLabel(&ctx, iso, points, lengths, text: text, z: z, draw: draw, live: live, side: side, mark: mark, at: place)
      return
    }
    var path = Path()
    path.addLines(points.map { iso.p($0.x, $0.y, z) })
    let alpha = live ? 0.75 : 0.28
    ctx.stroke(path.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(alpha)), style: StrokeStyle(lineWidth: 1.2, dash: live ? [] : [4, 4]))
    // Arrowhead, once the line reaches the end.
    if draw > 0.98 {
      let a = iso.p(points[points.count - 2].x, points[points.count - 2].y, z)
      let b = iso.p(points[points.count - 1].x, points[points.count - 1].y, z)
      let angle = atan2(b.y - a.y, b.x - a.x)
      var head = Path()
      for turn in [Double.pi * 0.85, -Double.pi * 0.85] {
        head.move(to: b)
        head.addLine(to: CGPoint(x: b.x + cos(angle + turn) * 9, y: b.y + sin(angle + turn) * 9))
      }
      ctx.stroke(head, with: .color(ink.opacity(alpha)), lineWidth: 1.4)
    }
    // Packets: small squares running along, in the plane.
    let total = lengths.reduce(0, +)
    func at(_ f: Double) -> CGPoint {
      var d = f * total
      for (i, l) in lengths.enumerated() {
        if d <= l || i == lengths.count - 1 {
          let k = l > 0 ? min(1, d / l) : 0
          return CGPoint(x: points[i].x + (points[i + 1].x - points[i].x) * k, y: points[i].y + (points[i + 1].y - points[i].y) * k)
        }
        d -= l
      }
      return points.last!
    }
    if live, draw > 0.98 {
      for n in 0..<3 {
        let f = (t * speed + Double(n) / 3).truncatingRemainder(dividingBy: 1)
        let p = at(f)
        let s = 5.0
        let fade = sin(.pi * f)
        ctx.fill(Path(CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)).applying(iso.plane(z)), with: .color(ink.opacity(0.9 * fade)))
      }
    }
  }

  /// Which part of a link to draw: its line first, under the blocks; its
  /// label last, over everything, so walls never hide it.
  enum Pass { case line, label }

  /// A link's label, lying on the floor along its longest run, a little to one side.
  static func linkLabel(
    _ ctx: inout GraphicsContext, _ iso: Iso, _ points: [CGPoint], _ lengths: [Double], text: String, z: Double, draw: Double,
    live: Bool, side: Double, mark: Bool?, at place: Double
  ) {
    let i = lengths.indices.max { lengths[$0] < lengths[$1] } ?? 0
    let a = points[i], b = points[i + 1]
    let mid = CGPoint(x: a.x + (b.x - a.x) * place, y: a.y + (b.y - a.y) * place)
    let angle = atan2(b.y - a.y, b.x - a.x)
    let readable = cos(angle) < -0.1 || sin(angle) > 0.1 ? angle + .pi : angle
    var floorText = ctx
    floorText.concatenate(iso.plane(z))
    floorText.translateBy(x: mid.x + cos(readable - .pi / 2) * 14 * -side, y: mid.y + sin(readable - .pi / 2) * 14 * -side)
    floorText.rotate(by: .radians(readable))
    var shown = text
    if let mark { shown = (mark ? "✓ " : "○ ") + text }
    floorText.draw(Text(shown).font(Kit.Font.mono(11)).foregroundColor(ink.opacity((live ? 0.7 : 0.45) * draw)), at: .zero)
  }

  // MARK: Icons, drawn on a block's top face in its plane

  static func windowIcon(_ ctx: inout GraphicsContext, _ r: CGRect, t: Double, cursor: Bool = true) {
    let line = ink.opacity(0.5)
    for i in 0..<3 {
      ctx.stroke(Path(ellipseIn: CGRect(x: r.minX + 10 + Double(i) * 10, y: r.minY + 9, width: 5, height: 5)), with: .color(line), lineWidth: 1)
    }
    var p = Path()
    p.move(to: CGPoint(x: r.minX, y: r.minY + 22))
    p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 22))
    p.move(to: CGPoint(x: r.minX + r.width * 0.3, y: r.minY + 22))
    p.addLine(to: CGPoint(x: r.minX + r.width * 0.3, y: r.maxY))
    ctx.stroke(p, with: .color(ink.opacity(0.35)), lineWidth: 1)
    var text = Path()
    for k in 0..<3 {
      let y = r.minY + 36 + Double(k) * 14
      text.move(to: CGPoint(x: r.minX + r.width * 0.38, y: y))
      text.addLine(to: CGPoint(x: r.minX + r.width * (0.38 + [0.5, 0.34, 0.44][k]), y: y))
    }
    ctx.stroke(text, with: .color(ink.opacity(0.3)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    // A key that gets clicked now and then.
    let key = CGRect(x: r.minX + r.width * 0.38, y: r.maxY - 26, width: r.width * 0.3, height: 16)
    let beat = (t / 1.6).truncatingRemainder(dividingBy: 1)
    let lit = beat > 0.5 ? sin(clamp((beat - 0.5) / 0.4) * .pi) : 0
    ctx.stroke(Path(roundedRect: key, cornerRadius: 3), with: .color(ink.opacity(0.5 + 0.4 * lit)), lineWidth: 1)
    if lit > 0 {
      let rr = 4 + 20 * clamp((beat - 0.5) / 0.5)
      ctx.stroke(
        Path(ellipseIn: CGRect(x: key.midX - rr, y: key.midY - rr, width: rr * 2, height: rr * 2)),
        with: .color(ink.opacity(0.6 * (1 - clamp((beat - 0.5) / 0.5)))), lineWidth: 1)
    }
  }

  static func terminalIcon(_ ctx: inout GraphicsContext, _ r: CGRect, t: Double) {
    var prompt = Path()
    prompt.move(to: CGPoint(x: r.minX + 12, y: r.minY + 14))
    prompt.addLine(to: CGPoint(x: r.minX + 20, y: r.minY + 20))
    prompt.addLine(to: CGPoint(x: r.minX + 12, y: r.minY + 26))
    ctx.stroke(prompt, with: .color(ink.opacity(0.8)), lineWidth: 1.4)
    // A command typing out, then two lines of output, over and over.
    let cycle = (t / 3.2).truncatingRemainder(dividingBy: 1)
    var lines = Path()
    let typed = clamp(cycle / 0.45)
    lines.move(to: CGPoint(x: r.minX + 26, y: r.minY + 20))
    lines.addLine(to: CGPoint(x: r.minX + 26 + (r.width - 44) * typed, y: r.minY + 20))
    for k in 0..<2 where cycle > 0.55 + Double(k) * 0.12 {
      let y = r.minY + 36 + Double(k) * 13
      lines.move(to: CGPoint(x: r.minX + 12, y: y))
      lines.addLine(to: CGPoint(x: r.minX + 12 + (r.width - 30) * [0.8, 0.55][k], y: y))
    }
    ctx.stroke(lines, with: .color(ink.opacity(0.4)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    if Int(t * 2.5) % 2 == 0 {
      let x = r.minX + 28 + (r.width - 44) * typed
      ctx.fill(Path(CGRect(x: x, y: r.minY + 15, width: 5, height: 10)), with: .color(ink.opacity(0.6)))
    }
  }

  static func videoIcon(_ ctx: inout GraphicsContext, _ r: CGRect, t: Double) {
    let inner = r.insetBy(dx: r.width * 0.17, dy: r.height * 0.2)
    ctx.stroke(Path(roundedRect: inner, cornerRadius: 4), with: .color(ink.opacity(0.55)), lineWidth: 1)
    var play = Path()
    let c = CGPoint(x: inner.midX, y: inner.midY)
    play.move(to: CGPoint(x: c.x - 6, y: c.y - 8))
    play.addLine(to: CGPoint(x: c.x + 9, y: c.y))
    play.addLine(to: CGPoint(x: c.x - 6, y: c.y + 8))
    play.closeSubpath()
    ctx.stroke(play, with: .color(ink.opacity(0.85)), lineWidth: 1.3)
    // A playhead moving along the bottom.
    let f = (t / 4).truncatingRemainder(dividingBy: 1)
    var bar = Path()
    bar.move(to: CGPoint(x: r.minX + 12, y: r.maxY - 10))
    bar.addLine(to: CGPoint(x: r.maxX - 12, y: r.maxY - 10))
    ctx.stroke(bar, with: .color(ink.opacity(0.25)), lineWidth: 1)
    let x = r.minX + 12 + (r.width - 24) * f
    var done = Path()
    done.move(to: CGPoint(x: r.minX + 12, y: r.maxY - 10))
    done.addLine(to: CGPoint(x: x, y: r.maxY - 10))
    ctx.stroke(done, with: .color(ink.opacity(0.8)), lineWidth: 1.4)
  }

  static func studioIcon(_ ctx: inout GraphicsContext, _ r: CGRect, t: Double) {
    let split = r.minX + r.width * 0.6
    var p = Path()
    p.move(to: CGPoint(x: split, y: r.minY + 6))
    p.addLine(to: CGPoint(x: split, y: r.maxY - 6))
    ctx.stroke(p, with: .color(ink.opacity(0.35)), lineWidth: 1)
    ctx.stroke(Path(roundedRect: CGRect(x: r.minX + 10, y: r.minY + 14, width: split - r.minX - 20, height: r.height - 28), cornerRadius: 3), with: .color(ink.opacity(0.5)), lineWidth: 1)
    // Sliders whose knobs drift, as if being tuned.
    for k in 0..<3 {
      let y = r.minY + 18 + Double(k) * (r.height - 30) / 2
      let x0 = split + 8, x1 = r.maxX - 8
      var track = Path()
      track.move(to: CGPoint(x: x0, y: y))
      track.addLine(to: CGPoint(x: x1, y: y))
      ctx.stroke(track, with: .color(ink.opacity(0.3)), lineWidth: 1)
      let f = 0.5 + 0.38 * sin(t * (0.9 + Double(k) * 0.35) + Double(k) * 2)
      let kx = x0 + (x1 - x0) * f
      ctx.fill(Path(CGRect(x: kx - 3, y: y - 3, width: 6, height: 6)), with: .color(stage))
      ctx.stroke(Path(CGRect(x: kx - 3, y: y - 3, width: 6, height: 6)), with: .color(ink.opacity(0.85)), lineWidth: 1)
    }
  }

  /// Rolling itself: the logo's three slabs, small, floating over a base.
  static func engine(_ ctx: inout GraphicsContext, _ iso: Iso, at c: CGPoint, t: Double, draw: Double) {
    guard draw > 0 else { return }
    let side = 70.0
    let base = outline(CGRect(x: c.x - 52, y: c.y - 52, width: 104, height: 104), radius: 12)
    footprint(&ctx, iso, base, alpha: 0.25 * draw)
    for i in 0..<3 {
      let k = Double(i)
      let z = 14 + k * 20 + sin(t * 1.3 - k * 0.8) * 4
      let angle = sin(t * 0.5 - k * 0.4) * 10 * .pi / 180
      let rect = CGRect(x: c.x - side / 2, y: c.y - side / 2, width: side, height: side)
      slab(&ctx, iso, outline(rect, radius: side * 0.3, angle: angle), z: z, depth: 6, draw: draw, alpha: 0.6 + 0.15 * k, hatch: i == 2 ? 0.18 : 0.06)
    }
    let low = iso.p(c.x + 52, c.y + 52, 0)
    let mid = iso.p(c.x, c.y, 0)
    Art.name(&ctx, "Rolling", at: CGPoint(x: mid.x, y: low.y + 20), alpha: 0.9 * draw)
  }

  // MARK: Diagrams

  /// What Rolling does: your app's window is captured, Rolling renders it,
  /// out comes a demo video, narrated and captioned.
  static func pipeline(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double) {
    let app = CGPoint(x: -230, y: 0), video = CGPoint(x: 230, y: 0)
    func links(_ pass: Pass) {
      link(&ctx, iso, [CGPoint(x: -150, y: 0), CGPoint(x: -62, y: 0)], label: "capture", t: t, draw: reveal(t, 0.7, 0.6), pass: pass)
      link(&ctx, iso, [CGPoint(x: 62, y: 0), CGPoint(x: 150, y: 0)], label: "render", t: t, draw: reveal(t, 1.2, 0.6), pass: pass)
    }
    links(.line)
    block(&ctx, iso, "App or screen", at: app, size: CGSize(width: 150, height: 110), draw: reveal(t, 0)) { face, r in
      windowIcon(&face, r, t: t)
    }
    engine(&ctx, iso, at: .zero, t: t, draw: reveal(t, 0.35))
    block(&ctx, iso, "demo.mp4", at: video, size: CGSize(width: 150, height: 100), lift: 10 + sin(t * 1.1) * 4, draw: reveal(t, 0.95)) { face, r in
      videoIcon(&face, r, t: t)
    }
    links(.label)
    // What the render adds, as notes above the video.
    let notes = ["background", "zoom on clicks", "smooth cursor", "key chords", "narration", "captions"]
    let top = iso.p(video.x - 75, video.y - 50, 26)
    for (i, note) in notes.enumerated() {
      let d = reveal(t, 1.6 + Double(i) * 0.15, 0.5)
      let p = CGPoint(x: iso.p(video.x, video.y).x, y: top.y - 26 - Double(notes.count - 1 - i) * 16)
      label(&ctx, "+ " + note, at: p, alpha: 0.5 * d, size: 10.5)
    }
  }

  /// How it connects: an agent runs the `rolling` command; Rolling presses
  /// and types in your app (Accessibility) and records its frames (Screen
  /// Recording). Each link turns solid once its permission is on.
  static func connections(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double, screen: Bool, accessibility: Bool) {
    let agent = CGPoint(x: -250, y: 0), app = CGPoint(x: 290, y: 0)
    func links(_ pass: Pass) {
      link(&ctx, iso, [CGPoint(x: -182, y: 0), CGPoint(x: -62, y: 0)], label: "rolling run", t: t, draw: reveal(t, 0.6, 0.6), pass: pass)
      link(
        &ctx, iso, [CGPoint(x: 62, y: -24), CGPoint(x: 214, y: -24)], label: "accessibility", t: t, draw: reveal(t, 1.0, 0.6),
        live: accessibility, side: -1, mark: accessibility, pass: pass)
      link(
        &ctx, iso, [CGPoint(x: 214, y: 24), CGPoint(x: 62, y: 24)], label: "screen recording", t: t, draw: reveal(t, 1.3, 0.6),
        live: screen, side: 1, mark: screen, pass: pass)
    }
    links(.line)
    block(&ctx, iso, "Agent", at: agent, size: CGSize(width: 130, height: 90), draw: reveal(t, 0)) { face, r in
      terminalIcon(&face, r, t: t)
    }
    engine(&ctx, iso, at: .zero, t: t, draw: reveal(t, 0.3))
    block(&ctx, iso, "Your app", at: app, size: CGSize(width: 140, height: 110), draw: reveal(t, 0.8)) { face, r in
      windowIcon(&face, r, t: t)
    }
    links(.label)
    let under = iso.p(agent.x + 65, agent.y + 45, 0)
    label(&ctx, "or you, in the studio", at: CGPoint(x: iso.p(agent.x, agent.y).x, y: under.y + 38), alpha: 0.45 * reveal(t, 1.8), size: 10.5)
  }

  /// Where the voice comes from: a script's or agent's `say` lines go into
  /// Rolling, which speaks them with models kept on this Mac, and the video
  /// comes out narrated with its words lit as they're said. The models' link
  /// is dashed (○) until they're downloaded, filling in while they come, and
  /// solid (✓) once they're here.
  static func voices(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double, ready: Bool, download: Double?) {
    let script = CGPoint(x: -250, y: 0), video = CGPoint(x: 310, y: 0), models = CGPoint(x: 0, y: -250)
    let modelsLabel = download.map { String(format: "voice models · %.0f%%", $0 * 100) } ?? "voice models · \(Voice.downloadSize)"
    func links(_ pass: Pass) {
      link(&ctx, iso, [CGPoint(x: -182, y: 0), CGPoint(x: -62, y: 0)], label: "say", t: t, draw: reveal(t, 0.6, 0.6), pass: pass)
      link(
        &ctx, iso, [CGPoint(x: 62, y: 0), CGPoint(x: 228, y: 0)], label: "narration · captions", t: t, draw: reveal(t, 1.1, 0.6),
        live: ready, pass: pass)
      link(
        &ctx, iso, [CGPoint(x: 0, y: -192), CGPoint(x: 0, y: -62)], label: modelsLabel, t: t, draw: reveal(t, 1.4, 0.6),
        live: ready || download != nil, side: 1, speed: download != nil ? 1.2 : 0.55, mark: ready, pass: pass)
    }
    links(.line)
    block(&ctx, iso, "Script", at: script, size: CGSize(width: 130, height: 90), draw: reveal(t, 0)) { face, r in
      terminalIcon(&face, r, t: t)
    }
    engine(&ctx, iso, at: .zero, t: t, draw: reveal(t, 0.3))
    block(&ctx, iso, "On this Mac", at: models, size: CGSize(width: 116, height: 84), draw: reveal(t, 0.9)) { face, r in
      modelsIcon(&face, r, t: t, ready: ready)
    }
    block(&ctx, iso, "demo.mp4", at: video, size: CGSize(width: 150, height: 100), lift: 10 + sin(t * 1.1) * 4, draw: reveal(t, 0.8)) { face, r in
      speechIcon(&face, r, t: t, live: ready)
    }
    links(.label)
  }

  /// Where the command and skill fit: the skill tells an agent how to use
  /// Rolling, the agent types `rolling` in any terminal, and out comes the
  /// demo. Each link turns solid (✓) once its piece is installed.
  static func anywhere(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double, cli: Bool, skill: Bool) {
    let agent = CGPoint(x: -250, y: 0), video = CGPoint(x: 290, y: 0), guide = CGPoint(x: -250, y: -260)
    func links(_ pass: Pass) {
      link(
        &ctx, iso, [CGPoint(x: -250, y: -205), CGPoint(x: -250, y: -52)], label: "how to use it", t: t, draw: reveal(t, 1.2, 0.6),
        live: skill, side: 1, mark: skill, pass: pass, at: 0.3)
      link(
        &ctx, iso, [CGPoint(x: -182, y: 0), CGPoint(x: -62, y: 0)], label: "rolling", t: t, draw: reveal(t, 0.6, 0.6), live: cli,
        mark: cli, pass: pass)
      link(&ctx, iso, [CGPoint(x: 62, y: 0), CGPoint(x: 214, y: 0)], label: "render", t: t, draw: reveal(t, 1.0, 0.6), pass: pass)
    }
    links(.line)
    block(&ctx, iso, "SKILL.md", at: guide, size: CGSize(width: 110, height: 80), draw: reveal(t, 0.9)) { face, r in
      skillIcon(&face, r, t: t, ready: skill)
    }
    block(&ctx, iso, "Any terminal", at: agent, size: CGSize(width: 130, height: 90), draw: reveal(t, 0)) { face, r in
      terminalIcon(&face, r, t: t)
    }
    engine(&ctx, iso, at: .zero, t: t, draw: reveal(t, 0.3))
    block(&ctx, iso, "demo.mp4", at: video, size: CGSize(width: 150, height: 100), lift: 10 + sin(t * 1.1) * 4, draw: reveal(t, 0.8)) { face, r in
      videoIcon(&face, r, t: t)
    }
    links(.label)
  }

  /// A page of numbered steps, written out line by line.
  static func skillIcon(_ ctx: inout GraphicsContext, _ r: CGRect, t: Double, ready: Bool) {
    let page = r.insetBy(dx: r.width * 0.2, dy: r.height * 0.14)
    ctx.stroke(Path(roundedRect: page, cornerRadius: 3), with: .color(ink.opacity(0.5)), lineWidth: 1)
    let widths = [0.7, 0.5, 0.62, 0.42]
    for (i, w) in widths.enumerated() {
      let y = page.minY + 10 + Double(i) * 10
      let grow = clamp((t - 1.2 - Double(i) * 0.25) * 2)
      var line = Path()
      line.move(to: CGPoint(x: page.minX + 8, y: y))
      line.addLine(to: CGPoint(x: page.minX + 8 + (page.width - 16) * w * grow, y: y))
      ctx.stroke(line, with: .color(ink.opacity(ready ? 0.65 : 0.35)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }
  }

  /// The voice models: three stacked layers, the top one breathing.
  static func modelsIcon(_ ctx: inout GraphicsContext, _ r: CGRect, t: Double, ready: Bool) {
    for k in 0..<3 {
      let inset = 14.0 + Double(k) * 7
      let y = r.minY + 14 + Double(k) * 18
      let rect = CGRect(x: r.minX + inset, y: y, width: r.width - inset * 2, height: 12)
      let pulse = k == 0 && ready ? 0.25 * (0.5 + 0.5 * sin(t * 2)) : 0
      ctx.stroke(Path(roundedRect: rect, cornerRadius: 3), with: .color(ink.opacity((ready ? 0.6 : 0.35) + pulse)), lineWidth: 1)
    }
  }

  /// A video whose sound shows as a waveform, with a caption under it, its
  /// words lighting one after another.
  static func speechIcon(_ ctx: inout GraphicsContext, _ r: CGRect, t: Double, live: Bool) {
    let inner = r.insetBy(dx: r.width * 0.12, dy: r.height * 0.16)
    ctx.stroke(Path(roundedRect: inner, cornerRadius: 4), with: .color(ink.opacity(0.5)), lineWidth: 1)
    // The waveform.
    let bars = 13
    var wave = Path()
    for i in 0..<bars {
      let x = inner.minX + 10 + (inner.width - 20) * Double(i) / Double(bars - 1)
      let level = live ? 0.25 + 0.75 * abs(sin(t * 3.1 + Double(i) * 0.9) * sin(t * 1.3 + Double(i) * 0.4)) : 0.15
      let h = (inner.height * 0.42) * level
      wave.move(to: CGPoint(x: x, y: inner.minY + inner.height * 0.36 - h / 2))
      wave.addLine(to: CGPoint(x: x, y: inner.minY + inner.height * 0.36 + h / 2))
    }
    ctx.stroke(wave, with: .color(ink.opacity(0.75)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    // The caption: four words, the one being said lit.
    let widths = [0.18, 0.26, 0.14, 0.22]
    let said = Int(t * 1.6) % widths.count
    var x = inner.minX + (inner.width - widths.reduce(0, +) * inner.width - 18) / 2
    let y = inner.maxY - 12
    for (i, w) in widths.enumerated() {
      var word = Path()
      word.move(to: CGPoint(x: x, y: y))
      word.addLine(to: CGPoint(x: x + w * inner.width, y: y))
      let lit = live && i == said
      ctx.stroke(word, with: .color(lit ? Kit.Palette.primary : ink.opacity(0.35)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
      x += w * inner.width + 6
    }
  }

  /// Where it goes and what drives it: Rolling records into the save
  /// folder; the studio and agents both reach in to look, render, list,
  /// rename and delete.
  static func library(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double, name: String) {
    let folder = CGPoint(x: 40, y: 0)
    func links(_ pass: Pass) {
      link(
        &ctx, iso, [CGPoint(x: -190, y: 0), CGPoint(x: -48, y: 0)], label: "records into", t: t, draw: reveal(t, 0.6, 0.6), speed: 0.42,
        pass: pass)
      link(
        &ctx, iso, [CGPoint(x: 40, y: -220), CGPoint(x: 40, y: -72)], label: "look · render", t: t, draw: reveal(t, 1.1, 0.5), side: 1,
        pass: pass, at: 0.4)
      link(
        &ctx, iso, [CGPoint(x: 40, y: 222), CGPoint(x: 40, y: 72)], label: "list · rename · delete", t: t, draw: reveal(t, 1.4, 0.5),
        side: -1, pass: pass)
    }
    links(.line)
    block(&ctx, iso, "Studio", at: CGPoint(x: 40, y: -270), size: CGSize(width: 130, height: 86), draw: reveal(t, 0.8)) { face, r in
      studioIcon(&face, r, t: t)
    }
    engine(&ctx, iso, at: CGPoint(x: -250, y: 0), t: t, draw: reveal(t, 0))
    box(&ctx, iso, t, at: folder, name: name, draw: reveal(t, 0.3))
    block(&ctx, iso, "Agent", at: CGPoint(x: 40, y: 270), size: CGSize(width: 130, height: 86), draw: reveal(t, 1.0)) { face, r in
      terminalIcon(&face, r, t: t)
    }
    links(.label)
  }

  /// An open box, labelled with the save folder's name, that recordings
  /// drop into one by one, stack up, and settle down into.
  static func box(_ ctx: inout GraphicsContext, _ iso: Iso, _ t: Double, at c: CGPoint, name: String, draw: Double) {
    guard draw > 0 else { return }
    let bw = 150.0, bd = 120.0, wall = 46.0
    let r = CGRect(x: c.x - bw / 2, y: c.y - bd / 2, width: bw, height: bd)
    func quad(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ cc: (Double, Double, Double), _ d: (Double, Double, Double)) -> Path {
      polygon([iso.p(a.0, a.1, a.2), iso.p(b.0, b.1, b.2), iso.p(cc.0, cc.1, cc.2), iso.p(d.0, d.1, d.2)])
    }
    let floorPath = quad((r.minX, r.minY, 0), (r.maxX, r.minY, 0), (r.maxX, r.maxY, 0), (r.minX, r.maxY, 0))
    ctx.fill(floorPath, with: .color(stage))
    ctx.stroke(floorPath.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(0.4)), lineWidth: 1)
    for path in [
      quad((r.minX, r.minY, 0), (r.maxX, r.minY, 0), (r.maxX, r.minY, wall), (r.minX, r.minY, wall)),
      quad((r.minX, r.minY, 0), (r.minX, r.maxY, 0), (r.minX, r.maxY, wall), (r.minX, r.minY, wall)),
    ] {
      ctx.fill(path, with: .color(stage))
      ctx.stroke(path.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(0.45)), lineWidth: 1)
    }
    // Cards land in time with the packets on the link into the box.
    let period = 2.38 * 3
    let round = max(0, t - 1.2).truncatingRemainder(dividingBy: period)
    let cw = 110.0, ch = 66.0
    let settle = smooth((round - period + 1.1) / 1.0)
    var above: [(Int, Double, Double, Double)] = []
    var inside: [(Int, Double, Double, Double)] = []
    for i in 0..<3 {
      let k = Double(i)
      let land = 0.3 + k * 2.0
      guard round > land - 0.05, t > 1.2 else { continue }
      let fall = spring((round - land) / 0.8)
      let z = 6 + k * 8 - settle * 34 + (1 - fall) * 200
      let alpha = clamp((round - land + 0.05) / 0.25) * (1 - settle)
      let spin = (1 - fall) * (i % 2 == 0 ? 16.0 : -16.0)
      if z > wall - 4 { above.append((i, z, alpha, spin)) } else { inside.append((i, z, alpha, spin)) }
    }
    func card(_ ctx: inout GraphicsContext, _ i: Int, _ z: Double, _ alpha: Double, _ spin: Double) {
      let rect = CGRect(x: c.x - cw / 2 + Double(i % 2) * 4, y: c.y - ch / 2 - Double(i) * 2, width: cw, height: ch)
      ctx.drawLayer { layer in
        layer.opacity = alpha
        slab(&layer, iso, outline(rect, radius: 6, angle: spin * .pi / 180), z: z, depth: 4, alpha: 0.85, hatch: 0.06)
        let inner = outline(rect.insetBy(dx: cw * 0.17, dy: ch * 0.2), radius: 3, angle: spin * .pi / 180)
        layer.stroke(polygon(inner.map { iso.p($0.x, $0.y, z + 4) }), with: .color(ink.opacity(0.5)), lineWidth: 1)
      }
    }
    for (i, z, a, s) in inside { card(&ctx, i, z, a, s) }
    let rightWall = quad((r.maxX, r.minY, 0), (r.maxX, r.maxY, 0), (r.maxX, r.maxY, wall), (r.maxX, r.minY, wall))
    let frontWall = quad((r.minX, r.maxY, 0), (r.maxX, r.maxY, 0), (r.maxX, r.maxY, wall), (r.minX, r.maxY, wall))
    for path in [rightWall, frontWall] {
      ctx.fill(path, with: .color(stage))
      ctx.stroke(path.trimmedPath(from: 0, to: draw), with: .color(ink.opacity(0.85)), lineWidth: 1.2)
    }
    var shade = ctx
    shade.clip(to: rightWall)
    var hatch = Path()
    var u = r.minY - wall
    while u < r.maxY {
      hatch.move(to: iso.p(r.maxX, u, 0))
      hatch.addLine(to: iso.p(r.maxX, u + wall, wall))
      u += 8
    }
    shade.stroke(hatch, with: .color(ink.opacity(0.12 * draw)), lineWidth: 0.8)
    var front = ctx
    front.concatenate(iso.wallX(r.maxY))
    front.draw(Text(name).font(Kit.Font.mono(12)).foregroundColor(ink.opacity(0.75 * draw)), at: CGPoint(x: c.x, y: -wall / 2))
    for (i, z, a, s) in above { card(&ctx, i, z, a, s) }
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
  }
}
