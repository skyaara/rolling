import AppKit
import CoreImage

/// Where a caption sits in the frame.
enum CaptionPlace: Equatable {
  /// In the padding under the window, room made for it (the default).
  case below
  /// In the padding over the window, room made for it.
  case above
  /// Over the frame's bottom edge, wherever the window is.
  case bottom
  /// Over the frame's top edge.
  case top
  /// Its centre at these fractions of the frame, from the top-left.
  case point(Double, Double)

  static let usage = "below (default), above, bottom, top, or X,Y: the caption's centre as fractions of the frame from its top-left, like 0.5,0.2"

  /// The place `text` names; throws on one that isn't a place.
  static func parse(_ text: String) throws -> CaptionPlace {
    switch text.lowercased() {
    case "below", "auto", "under": return .below
    case "above", "over": return .above
    case "bottom": return .bottom
    case "top": return .top
    default:
      let parts = text.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
      guard parts.count == 2, let x = parts[0], let y = parts[1], (0...1).contains(x), (0...1).contains(y) else {
        throw RollingError("a caption position is \(usage)")
      }
      return .point(x, y)
    }
  }
}

/// One caption line set in type: its words broken into balanced rows, and
/// the plate that holds them.
struct CaptionLayout {
  struct Word {
    let index: Int
    let line: CTLine
    /// From the row's left edge.
    let x: Double
    let width: Double
  }
  let rows: [[Word]]
  let rowWidths: [Double]
  let fontSize: Double
  /// Baseline to baseline.
  let leading: Double
  let capHeight: Double
  let padX: Double
  let padY: Double
  /// The plate, or the words' box when there is none.
  let size: CGSize

  /// Lays `words` out in rows no wider than `measure`, as even as they can
  /// be, preferring breaks after punctuation and never leaving a word alone.
  /// A word too wide for a row on its own, like a long address, sets the
  /// whole line smaller until it fits.
  init(_ words: [String], style: CaptionStyle, fontSize: Double, measure: Double) {
    var (font, set, space) = Self.set(words, style: style, fontSize: fontSize)
    var fontSize = fontSize
    if let widest = set.map(\.1).max(), widest > measure {
      fontSize *= measure / widest * 0.98
      (font, set, space) = Self.set(words, style: style, fontSize: fontSize)
    }
    self.fontSize = fontSize
    let widths = set.map(\.1)
    let breaks = Self.breaks(widths, space: space, measure: measure, punctuated: words.map { $0.last.map { ".,!?;:—".contains($0) } ?? false })
    var rows: [[Word]] = []
    var rowWidths: [Double] = []
    var start = 0
    for end in breaks + [words.count] {
      var x = 0.0
      var row: [Word] = []
      for i in start..<end {
        row.append(Word(index: i, line: set[i].0, x: x, width: widths[i]))
        x += widths[i] + space
      }
      rows.append(row)
      rowWidths.append(max(0, x - space))
      start = end
    }
    self.rows = rows
    self.rowWidths = rowWidths
    leading = (fontSize * 1.26).rounded()
    capHeight = font.capHeight
    padX = fontSize * 0.82
    padY = fontSize * 0.6
    let textHeight = capHeight + leading * Double(rows.count - 1)
    let height = (textHeight + padY * 2).rounded()
    size = CGSize(width: max(height * 1.6, (rowWidths.max() ?? 0) + padX * 2).rounded(), height: height)
  }

  /// Each word set as a line in `style` at `fontSize`, with its width, and
  /// the width of a space.
  private static func set(_ words: [String], style: CaptionStyle, fontSize: Double) -> (NSFont, [(CTLine, Double)], Double) {
    let font = style.font(fontSize)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font, .kern: fontSize * style.tracking,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
    ]
    func line(_ text: String) -> (CTLine, Double) {
      let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
      return (line, CTLineGetTypographicBounds(line, nil, nil, nil))
    }
    return (font, words.map { line(typographic($0)) }, line(" ").1)
  }

  /// Curly apostrophes and quotes, as type is set.
  static func typographic(_ word: String) -> String {
    var out = ""
    // A leading apostrophe opens a quote only when the word closes one too
    // ('quoted'); otherwise it stands for letters left out ('90s, 'cause).
    let closes = word.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:")).hasSuffix("'")
    for (i, c) in word.enumerated() {
      switch c {
      case "'": out.append(i == 0 && closes ? "\u{2018}" : "\u{2019}")
      case "\"": out.append(i == 0 ? "\u{201C}" : "\u{201D}")
      default: out.append(c)
      }
    }
    return out
  }

  /// Where rows start, after the first: the fewest rows that fit `measure`,
  /// split so the longest is as short as it can be.
  static func breaks(_ widths: [Double], space: Double, measure: Double, punctuated: [Bool]) -> [Int] {
    let n = widths.count
    guard n > 1 else { return [] }
    func width(_ a: Int, _ b: Int) -> Double { widths[a..<b].reduce(0, +) + space * Double(b - a - 1) }
    if width(0, n) <= measure { return [] }
    for rows in 2...n {
      var best: (cost: Double, breaks: [Int], fits: Bool)?
      func search(_ from: Int, _ left: Int, _ chosen: [Int]) {
        if left == 1 {
          let cuts = chosen + [n]
          var a = 0, longest = 0.0, cost = 0.0
          for b in cuts {
            longest = max(longest, width(a, b))
            // One word alone on a row reads as an accident.
            if b - a == 1, n > rows { cost += measure * 0.3 }
            // A break that follows a comma or a full stop reads naturally.
            if b < n, punctuated[b - 1] { cost -= measure * 0.07 }
            a = b
          }
          cost += longest
          let fits = longest <= measure
          if best == nil || (fits && !best!.fits) || (fits == best!.fits && cost < best!.cost) { best = (cost, chosen, fits) }
          return
        }
        guard from < n else { return }
        for b in (from + 1)..<n where n - b >= left - 1 { search(b, left - 1, chosen + [b]) }
      }
      search(0, rows, [])
      if let best, best.fits || rows == n { return best.breaks }
    }
    return []
  }
}

extension Overlays {
  private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

  private static func components(_ c: CGColor) -> [Double] {
    let s = c.converted(to: srgb, intent: .defaultIntent, options: nil)?.components ?? [1, 1, 1, 1]
    return s.count >= 4 ? s.map(Double.init) : [Double(s[0]), Double(s[0]), Double(s[0]), Double(s.last ?? 1)]
  }

  private static func mix(_ a: CGColor, _ b: CGColor, _ t: Double) -> CGColor {
    let x = components(a), y = components(b)
    let m = (0..<4).map { x[$0] + (y[$0] - x[$0]) * t }
    return CGColor(srgbRed: m[0], green: m[1], blue: m[2], alpha: m[3])
  }

  /// A picture to draw a caption in: the plate `plate` big, its corner at
  /// `offset` past the picture's own by `margin`, room around it for shadows.
  private static func captionCanvas(_ plate: CGSize, em: Double, offset: CGPoint) -> (CGContext, CGRect, Double) {
    let margin = (em * 1.3).rounded(.up)
    let ctx = CGContext(
      data: nil, width: Int((plate.width + margin * 2 + 1).rounded(.up)), height: Int((plate.height + margin * 2 + 1).rounded(.up)),
      bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return (ctx, CGRect(x: margin + offset.x, y: margin + offset.y, width: plate.width, height: plate.height), margin)
  }

  /// A caption's plate in `style`, `plate` big, for type `em` pixels high:
  /// softly shadowed, lit a little from above, with a hairline edge. Drawn
  /// apart from the words, so it is drawn again only when it changes size.
  static func captionPlate(_ plate: CGSize, style: CaptionStyle, em: Double, offset: CGPoint) -> (image: CIImage, margin: Double) {
    let (ctx, rect, margin) = captionCanvas(plate, em: em, offset: offset)
    let o = style.plateOpacity
    guard o > 0 else { return (CIImage(cgImage: ctx.makeImage()!), margin) }
    let radius = min(plate.height / 2, em * 0.72)
    let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    // Two shadows, drawn only outside the plate so its own translucency
    // isn't doubled: a wide soft one that lifts it, a close one that seats it.
    ctx.saveGState()
    let outside = CGMutablePath()
    outside.addRect(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
    outside.addPath(shape)
    ctx.addPath(outside)
    ctx.clip(using: .evenOdd)
    for (lift, blur, alpha) in [(0.28, 1.1, 0.32), (0.04, 0.18, 0.2)] {
      ctx.saveGState()
      ctx.setShadow(offset: CGSize(width: 0, height: -em * lift), blur: em * blur, color: CGColor(gray: 0, alpha: alpha * o))
      ctx.addPath(shape)
      ctx.setFillColor(CGColor(gray: 0, alpha: 1))
      ctx.fillPath()
      ctx.restoreGState()
    }
    ctx.restoreGState()
    // The plate, lit a little from above.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let base = components(style.plate)
    let lit = base.prefix(3).map { $0 + (1 - $0) * 0.07 }
    let gradient = CGGradient(
      colorSpace: srgb,
      colorComponents: (lit + [o] + Array(base.prefix(3)) + [o]).map { CGFloat($0) }, locations: [0, 1], count: 2)!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
    ctx.restoreGState()
    // A hairline edge, brighter along the top.
    let line = max(1, em * 0.028)
    let edge = CGPath(
      roundedRect: rect.insetBy(dx: line / 2, dy: line / 2), cornerWidth: radius - line / 2, cornerHeight: radius - line / 2, transform: nil)
    ctx.saveGState()
    ctx.addPath(edge)
    ctx.setLineWidth(line)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rim = CGGradient(
      colorSpace: srgb,
      colorComponents: [1, 1, 1, CGFloat(0.2 * o), 1, 1, 1, CGFloat(0.07 * o)], locations: [0, 1], count: 2)!
    ctx.drawLinearGradient(rim, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
    ctx.restoreGState()
    return (CIImage(cgImage: ctx.makeImage()!), margin)
  }

  /// A caption line's words in `style`, centred in a plate `plate` big (the
  /// same picture as `captionPlate` draws, to lay over it): the words said
  /// so far in its colour, the rest dimmed, and each word lit by its `heat`
  /// (0 to 1) in the highlight, a touch larger. They are `textAlpha` seen
  /// and `textRise` pixels up. Without a plate, a dark edge and shadow keep
  /// them readable over anything.
  static func captionText(
    _ layout: CaptionLayout, style: CaptionStyle, plate: CGSize, offset: CGPoint, said: Int, heat: [Int: Double],
    textAlpha: Double, textRise: Double
  ) -> (image: CIImage, margin: Double) {
    let em = layout.fontSize
    let (ctx, rect, margin) = captionCanvas(plate, em: em, offset: offset)
    guard textAlpha > 0 else { return (CIImage(cgImage: ctx.makeImage()!), margin) }
    // The block is centred on its capitals and baselines, not its descenders.
    let textHeight = layout.capHeight + layout.leading * Double(layout.rows.count - 1)
    let top = rect.midY + textHeight / 2 + textRise
    let upcoming = style.color.copy(alpha: style.upcoming) ?? style.color
    ctx.setAlpha(textAlpha)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    func draw(outline: Bool) {
      for (r, row) in layout.rows.enumerated() {
        let baseline = top - layout.capHeight - layout.leading * Double(r)
        let left = rect.midX - layout.rowWidths[r] / 2
        for word in row {
          let h = heat[word.index] ?? 0
          let base = word.index < said ? style.color : upcoming
          let colour = h > 0 ? mix(base, style.highlight, h) : base
          ctx.saveGState()
          let scale = 1 + 0.04 * h
          ctx.translateBy(x: left + word.x + word.width / 2, y: baseline + layout.capHeight * 0.35)
          ctx.scaleBy(x: scale, y: scale)
          ctx.translateBy(x: -word.width / 2, y: -layout.capHeight * 0.35)
          ctx.textPosition = .zero
          if outline {
            ctx.setTextDrawingMode(.stroke)
            ctx.setLineWidth(em * 0.16)
            ctx.setLineJoin(.round)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.8))
          } else {
            ctx.setTextDrawingMode(.fill)
          }
          // The run's own colour is white: draw it in `colour`.
          for run in (CTLineGetGlyphRuns(word.line) as! [CTRun]) {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let font = attributes[kCTFontAttributeName] as! CTFont
            if !outline { ctx.setFillColor(colour) }
            CTFontDrawGlyphs(font, glyphs, positions, count, ctx)
          }
          ctx.restoreGState()
        }
      }
    }
    if style.plateOpacity <= 0 {
      ctx.saveGState()
      ctx.setShadow(offset: CGSize(width: 0, height: -em * 0.05), blur: em * 0.4, color: CGColor(gray: 0, alpha: 0.8))
      draw(outline: true)
      ctx.restoreGState()
    }
    draw(outline: false)
    ctx.endTransparencyLayer()
    return (CIImage(cgImage: ctx.makeImage()!), margin)
  }
}
