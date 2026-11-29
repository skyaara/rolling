// Draws demorec's app icon, 1024 pixels square, to the path given.
// swift scripts/icon.swift out.png
//
// The mark: an agent's four-point spark in the studio's brass yellow, with
// the record light on at its centre, over two crossed panes of yellow glass
// (squircles, one turned 45°), on the studio's zinc.
import AppKit

let size = 1024.0
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "icon.png")
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
  CGColor(srgbRed: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
  CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
}

// The macOS icon grid: an 824-point rounded square, centred, with room for its shadow.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.5))
ctx.addPath(tilePath)
ctx.setFillColor(color(0x09090b))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
ctx.drawLinearGradient(gradient([color(0x202024), color(0x09090b)]), start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])

let center = CGPoint(x: 512, y: 512)

/// A squircle (superellipse, |x|^5 + |y|^5 = 1), `side` across, turned by `angle`.
func squircle(side: Double, angle: Double) -> CGPath {
  let p = CGMutablePath()
  let steps = 360
  for i in 0..<steps {
    let t = Double(i) / Double(steps) * 2 * .pi
    let x = pow(abs(cos(t)), 0.4) * (cos(t) < 0 ? -1 : 1) * side / 2
    let y = pow(abs(sin(t)), 0.4) * (sin(t) < 0 ? -1 : 1) * side / 2
    let point = CGPoint(x: center.x + x * cos(angle) - y * sin(angle), y: center.y + x * sin(angle) + y * cos(angle))
    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
  }
  p.closeSubpath()
  return p
}

// Two panes of tinted glass, one square-on and one turned 45°: screened
// over each other, so where they overlap is brighter. Each has a pale rim.
for angle in [0.0, Double.pi / 4] {
  let pane = squircle(side: 480, angle: angle)
  ctx.saveGState()
  ctx.setBlendMode(.screen)
  ctx.addPath(pane)
  ctx.clip()
  ctx.drawLinearGradient(gradient([color(0xd9ad3c, 0.30), color(0xd9ad3c, 0.14)]), start: CGPoint(x: 272, y: 752), end: CGPoint(x: 752, y: 272), options: [])
  ctx.restoreGState()
  ctx.addPath(pane)
  ctx.setStrokeColor(color(0xfff4d6, 0.32))
  ctx.setLineWidth(3)
  ctx.strokePath()
}

// The spark (an agent), solid, lit from the top left.
let radius = 240.0
let spark = CGMutablePath()
for i in 0..<4 {
  let a = Double(i) * .pi / 2
  let tip = CGPoint(x: center.x + cos(a) * radius, y: center.y + sin(a) * radius)
  let next = CGPoint(x: center.x + cos(a + .pi / 2) * radius, y: center.y + sin(a + .pi / 2) * radius)
  if i == 0 { spark.move(to: tip) }
  let waist = radius * 0.15
  spark.addQuadCurve(to: next, control: CGPoint(x: center.x + cos(a + .pi / 4) * waist, y: center.y + sin(a + .pi / 4) * waist))
}
spark.closeSubpath()
// Its middle is cut out for the record light.
spark.addEllipse(in: CGRect(x: center.x - 50, y: center.y - 50, width: 100, height: 100))
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: color(0x000000, 0.45))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
ctx.addPath(spark)
ctx.clip(using: .evenOdd)
ctx.drawLinearGradient(gradient([color(0xf0cc6a), color(0xc4952a)]), start: CGPoint(x: 272, y: 752), end: CGPoint(x: 752, y: 272), options: [])
ctx.endTransparencyLayer()
ctx.restoreGState()

// The record light, on.
ctx.drawRadialGradient(gradient([color(0xef4444, 0.45), color(0xef4444, 0)]), startCenter: center, startRadius: 22, endCenter: center, endRadius: 54, options: [])
ctx.setFillColor(color(0xef4444))
ctx.fillEllipse(in: CGRect(x: center.x - 32, y: center.y - 32, width: 64, height: 64))
ctx.restoreGState()

// A hairline edge, as macOS icons have.
ctx.addPath(tilePath)
ctx.setStrokeColor(color(0xffffff, 0.10))
ctx.setLineWidth(2)
ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
