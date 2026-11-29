import AVFoundation
import CoreImage
import Metal

/// Plays a recording as it will render, each frame composed from the master
/// by whichever renderer, and so whichever settings, is current. Swapping the
/// renderer changes the picture from the next frame on.
final class LiveFrames: @unchecked Sendable {
  private let lock = NSLock()
  private var renderer: Renderer
  private let context: CIContext

  init(_ renderer: Renderer) {
    self.renderer = renderer
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    if let device = MTLCreateSystemDefaultDevice() {
      context = CIContext(mtlDevice: device, options: [.cacheIntermediates: false, .outputColorSpace: space])
    } else {
      context = CIContext(options: [.outputColorSpace: space])
    }
  }

  func use(_ renderer: Renderer) {
    lock.lock()
    self.renderer = renderer
    lock.unlock()
  }

  /// A composition that asks for every frame at `fps`, drawn at `size`.
  func composition(for asset: AVAsset, size: CGSize, fps: Int) -> AVVideoComposition {
    let composition = AVMutableVideoComposition(asset: asset) { [self] request in
      lock.lock()
      let frame = renderer.liveFrame(request.sourceImage, at: request.compositionTime.seconds)
      lock.unlock()
      request.finish(with: frame, context: context)
    }
    composition.renderSize = size
    composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
    return composition
  }
}
