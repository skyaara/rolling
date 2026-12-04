import CoreImage
import Metal
import MetalPerformanceShaders

/// Scales and places a window in one pass with a Lanczos filter, the way
/// the finished frame needs it: Core Image's own transform samples
/// bilinearly, which softens text when it enlarges and skips detail (so
/// text shimmers) when it shrinks. Metal Performance Shaders' Lanczos
/// widens its filter as it shrinks, so every source pixel counts.
enum Resample {
  /// `image` scaled by `scale` about the origin, then moved by `translate`,
  /// as `CGAffineTransform(a: scale, d: scale, tx:, ty:)` would place it.
  static func lanczos(_ image: CIImage, scale: Double, translate: CGPoint) -> CIImage {
    let source = image.extent
    guard scale > 0, !source.isEmpty, !source.isInfinite else { return image }
    let move = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: translate.x, ty: translate.y)
    // Whole pixels at their own size: nothing to resample.
    if abs(scale - 1) < 1e-9, translate.x == translate.x.rounded(), translate.y == translate.y.rounded() {
      return heldToAlpha(image.transformed(by: move))
    }
    let extent = source.applying(move).integral
    do {
      let out = try LanczosKernel.apply(
        withExtent: extent, inputs: [image], arguments: ["scale": scale, "tx": Double(translate.x), "ty": Double(translate.y)])
      // Lanczos rings past hard edges: white text on a dark ground gets a
      // darker outline, dark text a light one. Each pixel is held between
      // the darkest and lightest of the source pixels around it (as video
      // players' anti-ringing does), which keeps the sharpness and loses the ring.
      let low = image.applyingFilter("CIMorphologyMinimum", parameters: [kCIInputRadiusKey: 1]).cropped(to: source)
        .transformed(by: move)
      let high = image.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 1]).cropped(to: source)
        .transformed(by: move)
      let held = out.applyingFilter("CIMinimumCompositing", parameters: [kCIInputBackgroundImageKey: high])
        .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: low])
        .cropped(to: extent)
      return heldToAlpha(held)
    } catch {
      return heldToAlpha(image.transformed(by: move))
    }
  }

  /// Alpha within 0...1 and no colour past it. The encoder leaves a window's
  /// soft edge brighter than its alpha allows, and Lanczos overshoots; either
  /// shows as coloured specks or a halo over the background.
  private static func heldToAlpha(_ image: CIImage) -> CIImage {
    image.applyingFilter("CIColorClamp").unpremultiplyingAlpha().applyingFilter("CIColorClamp").premultiplyingAlpha()
  }
}

/// `MPSImageLanczosScale` as a Core Image step.
final class LanczosKernel: CIImageProcessorKernel {
  override class var outputFormat: CIFormat { .RGBAh }
  override class func formatForInput(at input: Int32) -> CIFormat { .RGBAh }

  override class func roi(forInput input: Int32, arguments: [String: Any]?, outputRect: CGRect) -> CGRect {
    guard let s = arguments?["scale"] as? Double, let tx = arguments?["tx"] as? Double, let ty = arguments?["ty"] as? Double, s > 0
    else { return outputRect }
    let under = CGRect(x: (outputRect.minX - tx) / s, y: (outputRect.minY - ty) / s, width: outputRect.width / s, height: outputRect.height / s)
    // Lanczos-3 reaches three source pixels, more as it shrinks.
    let reach = 3 * max(1, 1 / s) + 2
    return under.insetBy(dx: -reach, dy: -reach).integral
  }

  override class func process(with inputs: [CIImageProcessorInput]?, arguments: [String: Any]?, output: CIImageProcessorOutput) throws {
    guard let input = inputs?.first, let source = input.metalTexture, let destination = output.metalTexture,
      let buffer = output.metalCommandBuffer,
      let s = arguments?["scale"] as? Double, let tx = arguments?["tx"] as? Double, let ty = arguments?["ty"] as? Double
    else {
      let have = "input \(inputs?.first?.metalTexture != nil), output \(output.metalTexture != nil), buffer \(output.metalCommandBuffer != nil)"
      throw RollingError("the Lanczos scaler has no Metal textures to work on (\(have))")
    }
    let from = input.region, to = output.region
    // Textures run top-down from their region's top edge; Core Image's
    // space runs up from the bottom.
    var transform = MPSScaleTransform(
      scaleX: s, scaleY: s,
      translateX: s * from.minX + tx - to.minX,
      translateY: to.maxY - s * from.maxY - ty)
    // One per frame: frames are drawn on several threads at once, and the
    // transform is set on the scaler.
    let scaler = MPSImageLanczosScale(device: buffer.device)
    withUnsafePointer(to: &transform) { pointer in
      scaler.scaleTransform = pointer
      scaler.encode(commandBuffer: buffer, sourceTexture: source, destinationTexture: destination)
    }
  }
}
