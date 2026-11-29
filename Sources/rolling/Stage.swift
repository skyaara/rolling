import AVFoundation
import CoreImage
import MetalKit
import SwiftUI

/// The studio's stage. The player decodes the recording, cut to the finished
/// timeline; each frame it hands over is composed by the current renderer
/// and drawn straight into a Metal layer. A settings change swaps the
/// renderer and draws the frame on screen again: no seek, no rebuild.
@MainActor
final class LivePlayer: NSObject, MTKViewDelegate {
  let player = AVPlayer()
  /// Called with the time on screen while playing, and when playback ends.
  var onTime: ((Double) -> Void)?
  var onEnd: (() -> Void)?

  private(set) var renderer: Renderer?
  private var output: AVPlayerItemVideoOutput?
  private var source: CIImage?
  private var stills: AVAssetImageGenerator?
  private var stillRequest = 0
  private var sourceTime = 0.0
  private var dirty = true
  private var lastReported = -1.0
  /// One seek at a time; a newer target waits for it, older ones are dropped.
  private var seeking = false
  private var nextSeek: Double?
  private var readiness: NSKeyValueObservation?

  private let device = MTLCreateSystemDefaultDevice()
  private lazy var queue = device?.makeCommandQueue()
  private lazy var context: CIContext? = device.map {
    CIContext(mtlDevice: $0, options: [.cacheIntermediates: false, .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
  }
  /// shadcn's `--background`, zinc-950.
  private var stage = Appearance.stageColor

  /// Takes up a new backdrop colour from Appearance.
  func restage() {
    stage = Appearance.stageColor
    dirty = true
  }

  override init() {
    super.init()
    player.actionAtItemEnd = .pause
    NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
      MainActor.assumeIsolated {
        guard let self, (note.object as? AVPlayerItem) === self.player.currentItem else { return }
        self.onEnd?()
      }
    }
  }

  var hasItem: Bool { player.currentItem != nil }

  /// A new timeline: a new item, opened at `time`.
  func open(_ asset: AVAsset, renderer: Renderer, at time: Double, playing: Bool) {
    let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferMetalCompatibilityKey as String: true,
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
    ])
    let item = AVPlayerItem(asset: asset)
    item.add(output)
    let stills = AVAssetImageGenerator(asset: asset)
    stills.requestedTimeToleranceBefore = .zero
    stills.requestedTimeToleranceAfter = .zero
    stills.appliesPreferredTrackTransform = true
    self.stills = stills
    self.output = output
    self.renderer = renderer
    player.replaceCurrentItem(with: item)
    // A paused item hands its output nothing until it seeks once ready.
    readiness = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      guard item.status == .readyToPlay else { return }
      DispatchQueue.main.async {
        guard let self, self.player.currentItem === item else { return }
        self.readiness = nil
        self.seek(to: self.pendingTime ?? time)
        self.pendingTime = nil
      }
    }
    pendingTime = time
    if playing { player.play() }
    dirty = true
  }

  /// Where to open an item once it's ready.
  private var pendingTime: Double?

  /// The same timeline, new settings: redrawn from the next frame.
  func use(_ renderer: Renderer) {
    self.renderer = renderer
    dirty = true
  }

  func close() {
    readiness = nil
    stills = nil
    stillRequest += 1
    pendingTime = nil
    player.pause()
    player.replaceCurrentItem(with: nil)
    output = nil
    renderer = nil
    source = nil
    dirty = true
  }

  func seek(to time: Double) {
    if readiness != nil { pendingTime = time; return }
    if seeking { nextSeek = time; return }
    seeking = true
    player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self else { return }
        self.seeking = false
        if self.player.rate == 0, self.nextSeek == nil { self.still(at: time) }
        if let next = self.nextSeek {
          self.nextSeek = nil
          self.seek(to: next)
        }
      }
    }
  }

  /// A paused player hands its video output nothing, so a paused frame is
  /// decoded from the file. Only the newest request lands.
  private func still(at time: Double) {
    guard let stills else { return }
    stillRequest += 1
    let mine = stillRequest
    stills.generateCGImageAsynchronously(for: CMTime(seconds: time, preferredTimescale: 600)) { [weak self] image, actual, _ in
      guard let image else { return }
      let shown = actual.seconds.isFinite ? actual.seconds : time
      DispatchQueue.main.async {
        guard let self, self.stillRequest == mine, self.player.rate == 0 else { return }
        self.source = CIImage(cgImage: image)
        self.sourceTime = shown
        self.dirty = true
      }
    }
  }

  // MARK: Drawing

  nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    MainActor.assumeIsolated { dirty = true }
  }

  nonisolated func draw(in view: MTKView) {
    MainActor.assumeIsolated { draw(view) }
  }

  private func draw(_ view: MTKView) {
    if let output {
      let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
      if output.hasNewPixelBuffer(forItemTime: itemTime) {
        var shown = CMTime.invalid
        if let buffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: &shown) {
          source = CIImage(cvPixelBuffer: buffer)
          sourceTime = shown.isValid ? shown.seconds : itemTime.seconds
          dirty = true
        }
      }
      if player.rate != 0 {
        let now = itemTime.seconds
        if now.isFinite, abs(now - lastReported) > 1 / 30 {
          lastReported = now
          onTime?(now)
        }
      }
    }
    guard dirty, let context, let queue else { return }
    let size = view.drawableSize
    guard size.width > 0, size.height > 0, let drawable = view.currentDrawable, let commands = queue.makeCommandBuffer() else { return }
    dirty = false
    let bounds = CGRect(origin: .zero, size: size)
    var image = CIImage(color: stage).cropped(to: bounds)
    if let renderer, let source {
      let frame = renderer.liveFrame(source, at: sourceTime)
      let canvas = renderer.canvas.size
      let inset = 24 * (view.window?.backingScaleFactor ?? 2)
      let scale = min((size.width - inset * 2) / canvas.width, (size.height - inset * 2) / canvas.height)
      let w = canvas.width * scale
      let h = canvas.height * scale
      let placed = frame
        .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        .transformed(by: CGAffineTransform(translationX: ((size.width - w) / 2).rounded(), y: ((size.height - h) / 2).rounded()))
      image = placed.composited(over: image)
    }
    let destination = CIRenderDestination(width: Int(size.width), height: Int(size.height), pixelFormat: view.colorPixelFormat, commandBuffer: commands) {
      drawable.texture
    }
    // Metal textures run top-down; Core Image's y runs up.
    destination.isFlipped = true
    _ = try? context.startTask(toRender: image, to: destination)
    commands.present(drawable)
    commands.commit()
  }
}

/// The Metal view the stage draws into. It ticks with the display and only
/// draws when there's a new frame or new settings.
struct StageView: NSViewRepresentable {
  let live: LivePlayer

  func makeNSView(context: Context) -> MTKView {
    let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
    view.colorPixelFormat = .bgra8Unorm
    view.framebufferOnly = false
    view.preferredFramesPerSecond = 60
    view.enableSetNeedsDisplay = false
    view.isPaused = false
    view.autoResizeDrawable = true
    (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    view.layer?.isOpaque = true
    view.delegate = live
    return view
  }

  func updateNSView(_ view: MTKView, context: Context) {}
}
