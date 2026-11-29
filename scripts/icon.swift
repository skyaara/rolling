// Draws demorec's app icon, 1024 pixels square, to the path given.
// swift scripts/icon.swift out.png
//
// The mark: an agent's four-point spark in the studio's brass yellow, with
// the record light on at its centre, on the studio's zinc.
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

// The spark (an agent), lit from the top left, as the tile is.
let center = CGPoint(x: 512, y: 512)
let radius = 290.0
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
spark.addEllipse(in: CGRect(x: center.x - 66, y: center.y - 66, width: 132, height: 132))
ctx.saveGState()
ctx.addPath(spark)
ctx.clip(using: .evenOdd)
ctx.drawLinearGradient(gradient([color(0xecc660), color(0xc4952a)]), start: CGPoint(x: 222, y: 802), end: CGPoint(x: 802, y: 222), options: [])
ctx.restoreGState()

// The record light, on.
ctx.drawRadialGradient(gradient([color(0xef4444, 0.45), color(0xef4444, 0)]), startCenter: center, startRadius: 30, endCenter: center, endRadius: 70, options: [])
ctx.setFillColor(color(0xef4444))
ctx.fillEllipse(in: CGRect(x: center.x - 42, y: center.y - 42, width: 84, height: 84))
ctx.restoreGState()

// A hairline edge, as macOS icons have.
ctx.addPath(tilePath)
ctx.setStrokeColor(color(0xffffff, 0.10))
ctx.setLineWidth(2)
ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
