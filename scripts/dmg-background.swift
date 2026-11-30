// Draws the DMG window's background, kept minimal: warm paper and one swoosh
// of colour in motion, soft ribbons streaming from Rolling.app toward
// Applications, faint at the tail and bright at the head, with a few speed
// lines. The paper under the icons' labels stays clear, so Finder's dark
// labels read on it.
//   swift scripts/dmg-background.swift OUT_DIR
// Writes OUT_DIR/background.png (660×400) and background@2x.png; dmgbuild
// joins them. The icon positions are the ones scripts/dmg-settings.py uses.
import AppKit
import CoreImage

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

let size = CGSize(width: 660, height: 400)
let app = CGPoint(x: 150, y: 190), applications = CGPoint(x: 510, y: 190)
let paper = NSColor(srgbRed: 0.957, green: 0.949, blue: 0.925, alpha: 1)

/// One ribbon: a wave along the swoosh, its colour, thickness and phase.
struct Ribbon { var color: NSColor; var amplitude: CGFloat; var frequency: CGFloat; var phase: CGFloat; var offset: CGFloat; var width: CGFloat }
let ribbons = [
  Ribbon(color: NSColor(srgbRed: 0.56, green: 0.42, blue: 0.93, alpha: 1), amplitude: 16, frequency: 0.011, phase: 0.4, offset: -18, width: 22),
  Ribbon(color: NSColor(srgbRed: 0.93, green: 0.4, blue: 0.45, alpha: 1), amplitude: 20, frequency: 0.009, phase: 1.9, offset: -4, width: 26),
  Ribbon(color: NSColor(srgbRed: 0.97, green: 0.58, blue: 0.27, alpha: 1), amplitude: 14, frequency: 0.013, phase: 3.1, offset: 10, width: 22),
  Ribbon(color: NSColor(srgbRed: 0.85, green: 0.68, blue: 0.24, alpha: 1), amplitude: 18, frequency: 0.010, phase: 4.6, offset: 2, width: 18),
]

/// Where a ribbon is at `x`: a wave that settles flat as it nears the head.
func wave(_ r: Ribbon, _ x: CGFloat) -> CGFloat {
  let settle = 1 - 0.6 * (x - 40) / 580
  return app.y + r.offset * settle + r.amplitude * settle * sin(x * r.frequency * .pi * 2 / 6 + r.phase)
}

func flipped(_ ctx: CGContext) {
  ctx.translateBy(x: 0, y: size.height)
  ctx.scaleBy(x: 1, y: -1)
}

func draw(scale: CGFloat) -> Data {
  let w = Int(size.width * scale), h = Int(size.height * scale)
  let space = CGColorSpace(name: CGColorSpace.sRGB)!

  // The ribbons, drawn sharp on their own layer and then blurred soft.
  let layer = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  layer.scaleBy(x: scale, y: scale)
  flipped(layer)
  layer.setLineCap(.round)
  for r in ribbons {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 40, y: wave(r, 40)))
    var x: CGFloat = 40
    while x <= 620 { path.addLine(to: CGPoint(x: x, y: wave(r, x))); x += 4 }
    layer.saveGState()
    layer.addPath(path.copy(strokingWithWidth: r.width, lineCap: .round, lineJoin: .round, miterLimit: 1))
    layer.clip()
    let fade = CGGradient(
      colorsSpace: space,
      colors: [r.color.withAlphaComponent(0).cgColor, r.color.withAlphaComponent(0.35).cgColor,
               r.color.withAlphaComponent(0.85).cgColor, r.color.withAlphaComponent(0).cgColor] as CFArray,
      locations: [0, 0.35, 0.82, 1])!
    layer.drawLinearGradient(fade, start: CGPoint(x: 40, y: 0), end: CGPoint(x: 620, y: 0), options: [])
    layer.restoreGState()
  }
  let sharp = CIImage(cgImage: layer.makeImage()!)
  let soft = sharp.clampedToExtent().applyingGaussianBlur(sigma: 13 * scale).cropped(to: sharp.extent)
  let blurred = CIContext().createCGImage(soft, from: sharp.extent)!

  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  NSGraphicsContext.saveGraphicsState()
  let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
  ctx.setFillColor(paper.cgColor)
  ctx.fill(CGRect(origin: .zero, size: size))
  ctx.draw(blurred, in: CGRect(origin: .zero, size: size))

  // A few crisp speed lines through the swoosh.
  flipped(ctx)
  ctx.setLineCap(.round)
  for (i, line) in [(0.12, 172.0, 70.0), (0.3, 206.0, 90.0), (0.5, 184.0, 60.0), (0.62, 214.0, 46.0)].enumerated() {
    let start = CGPoint(x: 250 + line.0 * 200, y: line.1), length = CGFloat(line.2)
    let streak = CGGradient(
      colorsSpace: space,
      colors: [NSColor.white.withAlphaComponent(0).cgColor, NSColor.white.withAlphaComponent(0.85).cgColor] as CFArray,
      locations: [0, 1])!
    ctx.saveGState()
    let path = CGMutablePath()
    path.move(to: start)
    path.addLine(to: CGPoint(x: start.x + length, y: start.y))
    ctx.addPath(path.copy(strokingWithWidth: i % 2 == 0 ? 2 : 1.4, lineCap: .round, lineJoin: .round, miterLimit: 1))
    ctx.clip()
    ctx.drawLinearGradient(streak, start: start, end: CGPoint(x: start.x + length, y: start.y), options: [])
    ctx.restoreGState()
  }

  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
try draw(scale: 1).write(to: out.appendingPathComponent("background.png"))
try draw(scale: 2).write(to: out.appendingPathComponent("background@2x.png"))
