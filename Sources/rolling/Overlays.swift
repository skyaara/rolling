import AppKit
import CoreImage

/// The pictures drawn over a recording: the cursor, the ring a click leaves,
/// and the pill a key chord shows in. Each is drawn once, large, and scaled.
enum Overlays {
  private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

  private static func context(_ width: Int, _ height: Int) -> CGContext {
    CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  }

  struct Cursor {
    let image: CIImage
    /// The tip, in image pixels from the bottom-left.
    let hotspot: CGPoint
    /// Image pixels per cursor unit; the arrow is 19.6 units tall.
    let unit: Double
  }

  /// A macOS-style arrow: black, white edge, soft shadow.
  static func cursor() -> Cursor {
    let unit = 10.0
    let margin = 24.0
    let points: [(Double, Double)] = [(0, 0), (0, 17.2), (4.3, 13.3), (7.1, 19.6), (9.7, 18.5), (7.0, 12.4), (12.5, 12.4)]
    let width = Int(12.5 * unit + margin * 2)
    let height = Int(19.6 * unit + margin * 2)
    let ctx = context(width, height)
    // Draw in top-left coordinates, as the shape is written.
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    let path = CGMutablePath()
    path.addLines(between: points.map { CGPoint(x: margin + $0.0 * unit, y: margin + $0.1 * unit) })
    path.closeSubpath()
    ctx.setLineJoin(.round)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -unit * 0.45), blur: unit * 1.3, color: CGColor(gray: 0, alpha: 0.38))
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
    ctx.setLineWidth(unit * 1.7)
    ctx.strokePath()
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setFillColor(CGColor(gray: 0.02, alpha: 1))
    ctx.fillPath()
    let image = CIImage(cgImage: ctx.makeImage()!)
    return Cursor(image: image, hotspot: CGPoint(x: margin, y: Double(height) - margin), unit: unit)
  }

  /// A ring 256 pixels across, centred on the image.
  static func ring() -> CIImage {
    let size = 256
    let ctx = context(size, size)
    let r = CGRect(x: 16, y: 16, width: size - 32, height: size - 32)
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.22))
    ctx.fillEllipse(in: r)
    ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.18))
    ctx.setLineWidth(12)
    ctx.strokeEllipse(in: r.insetBy(dx: 2, dy: 2))
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
    ctx.setLineWidth(7)
    ctx.strokeEllipse(in: r.insetBy(dx: 2, dy: 2))
    return CIImage(cgImage: ctx.makeImage()!)
  }

  /// `label` in a dark rounded pill, `fontSize` pixels high text.
  static func pill(_ label: String, fontSize: Double) -> CIImage {
    let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
      .kern: fontSize * 0.04,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attributes))
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0
    let textWidth = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
    let padX = fontSize * 0.85
    let height = fontSize * 2.1
    let width = max(height * 1.3, textWidth + padX * 2)
    let margin = fontSize * 0.6
    let ctx = context(Int((width + margin * 2).rounded(.up)), Int((height + margin * 2).rounded(.up)))
    let rect = CGRect(x: margin, y: margin, width: width, height: height)
    let shape = CGPath(roundedRect: rect, cornerWidth: height * 0.3, cornerHeight: height * 0.3, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -fontSize * 0.12), blur: fontSize * 0.5, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(shape)
    ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.07, blue: 0.09, alpha: 0.86))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(shape)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.14))
    ctx.setLineWidth(max(1, fontSize * 0.05))
    ctx.strokePath()
    ctx.textPosition = CGPoint(x: rect.midX - textWidth / 2, y: rect.midY - (ascent - descent) / 2)
    CTLineDraw(line, ctx)
    return CIImage(cgImage: ctx.makeImage()!)
  }

  /// A caption line on a dark rounded plate: the words said so far white,
  /// the one being said lit, the rest dimmed.
  static func caption(_ words: [String], current: Int, fontSize: Double, maxWidth: Double) -> CIImage {
    let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
    let text = NSMutableAttributedString()
    for (i, word) in words.enumerated() {
      let colour: CGColor =
        i == current ? CGColor(srgbRed: 1, green: 0.84, blue: 0.29, alpha: 1)
        : i < current ? CGColor(gray: 1, alpha: 1) : CGColor(gray: 1, alpha: 0.62)
      text.append(NSAttributedString(string: (i > 0 ? " " : "") + word, attributes: [
        .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour,
      ]))
    }
    let padX = fontSize * 0.75, padY = fontSize * 0.42
    let setter = CTFramesetterCreateWithAttributedString(text)
    let fit = CTFramesetterSuggestFrameSizeWithConstraints(
      setter, CFRange(location: 0, length: 0), nil, CGSize(width: maxWidth - padX * 2, height: .greatestFiniteMagnitude), nil)
    let width = fit.width.rounded(.up) + padX * 2
    let height = fit.height.rounded(.up) + padY * 2
    let margin = fontSize * 0.6
    let ctx = context(Int((width + margin * 2).rounded(.up)), Int((height + margin * 2).rounded(.up)))
    let rect = CGRect(x: margin, y: margin, width: width, height: height)
    let shape = CGPath(roundedRect: rect, cornerWidth: fontSize * 0.45, cornerHeight: fontSize * 0.45, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -fontSize * 0.1), blur: fontSize * 0.5, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(shape)
    ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.07, blue: 0.09, alpha: 0.82))
    ctx.fillPath()
    ctx.restoreGState()
    let frame = CTFramesetterCreateFrame(
      setter, CFRange(location: 0, length: 0),
      CGPath(rect: CGRect(x: rect.minX + padX, y: rect.minY + padY, width: fit.width.rounded(.up) + 1, height: fit.height.rounded(.up)), transform: nil),
      [kCTFrameProgressionAttributeName: CTFrameProgression.topToBottom.rawValue] as CFDictionary)
    CTFrameDraw(frame, ctx)
    return CIImage(cgImage: ctx.makeImage()!)
  }
}
