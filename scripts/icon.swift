// Draws demorec's app icon, 1024 pixels square, to the path given.
// swift scripts/icon.swift out.png
//
// The mark: three frames stacked, as panes of the studio's brass-yellow
// glass, on the studio's zinc.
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

/// A squircle (superellipse, |x|^5 + |y|^5 = 1), `side` across.
func squircle(center: CGPoint, side: Double) -> CGPath {
  let p = CGMutablePath()
  let steps = 360
  for i in 0..<steps {
    let t = Double(i) / Double(steps) * 2 * .pi
    let x = pow(abs(cos(t)), 0.4) * (cos(t) < 0 ? -1 : 1) * side / 2
    let y = pow(abs(sin(t)), 0.4) * (sin(t) < 0 ? -1 : 1) * side / 2
    let point = CGPoint(x: center.x + x, y: center.y + y)
    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
  }
  p.closeSubpath()
  return p
}

// Three frames stacked, back (top left, faint) to front (bottom right,
// brightest), as panes of yellow glass screened over each other, so each
// overlap is brighter. Each pane has a pale rim.
let side = 452.0
let step = 52.0
for (i, alpha) in [0.16, 0.30, 0.52].enumerated() {
  let offset = (Double(i) - 1) * step
  let pane = squircle(center: CGPoint(x: 512 + offset, y: 512 - offset), side: side)
  let box = pane.boundingBox
  ctx.saveGState()
  ctx.setBlendMode(.screen)
  ctx.addPath(pane)
  ctx.clip()
  ctx.drawLinearGradient(gradient([color(0xe8c15a, alpha * 1.2), color(0xd9ad3c, alpha * 0.75)]), start: CGPoint(x: box.minX, y: box.maxY), end: CGPoint(x: box.maxX, y: box.minY), options: [])
  ctx.restoreGState()
  ctx.addPath(pane)
  ctx.setStrokeColor(color(0xfff4d6, 0.22 + Double(i) * 0.1))
  ctx.setLineWidth(3)
  ctx.strokePath()
}
ctx.restoreGState()

// A hairline edge, as macOS icons have.
ctx.addPath(tilePath)
ctx.setStrokeColor(color(0xffffff, 0.10))
ctx.setLineWidth(2)
ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
