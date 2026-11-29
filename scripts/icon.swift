// Draws demorec's app icon, 1024 pixels square, to the path given.
// swift scripts/icon.swift out.png
//
// The mark: a camera's viewfinder, square-cornered and brass yellow (the
// studio's accent), framing a cursor, with the record light on. Zinc tile,
// as the studio is.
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

let yellow: UInt32 = 0xd9ad3c

// The macOS icon grid: an 824-point rounded square, centred, with room for its shadow.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.5))
ctx.addPath(tilePath)
ctx.setFillColor(color(0x0c0c0e))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
// Zinc, lit from above.
ctx.drawLinearGradient(gradient([color(0x232327), color(0x09090b)]), start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
// Warm light from the frame.
let mid = CGPoint(x: 512, y: 500)
ctx.drawRadialGradient(gradient([color(yellow, 0.16), color(yellow, 0)]), startCenter: mid, startRadius: 0, endCenter: mid, endRadius: 430, options: [])
ctx.restoreGState()

// The viewfinder: four square corners.
let frame = CGRect(x: 252, y: 252, width: 520, height: 520)
let arm = 150.0
let line = 46.0
let inset = frame.insetBy(dx: line / 2, dy: line / 2)
let corners = CGMutablePath()
for (corner, dx, dy) in [
  (CGPoint(x: inset.minX, y: inset.maxY), 1.0, -1.0), (CGPoint(x: inset.maxX, y: inset.maxY), -1.0, -1.0),
  (CGPoint(x: inset.minX, y: inset.minY), 1.0, 1.0), (CGPoint(x: inset.maxX, y: inset.minY), -1.0, 1.0),
] {
  corners.move(to: CGPoint(x: corner.x, y: corner.y + dy * (arm - line / 2)))
  corners.addLine(to: corner)
  corners.addLine(to: CGPoint(x: corner.x + dx * (arm - line / 2), y: corner.y))
}
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 22, color: color(0x000000, 0.55))
ctx.addPath(corners)
ctx.setLineWidth(line)
ctx.setLineCap(.butt)
ctx.setLineJoin(.miter)
ctx.setStrokeColor(color(yellow))
ctx.strokePath()
ctx.restoreGState()

// The record light, top right inside the frame.
let dot = CGPoint(x: 648, y: 648)
ctx.drawRadialGradient(gradient([color(0xef4444, 0.5), color(0xef4444, 0)]), startCenter: dot, startRadius: 16, endCenter: dot, endRadius: 78, options: [])
ctx.setFillColor(color(0xef4444))
ctx.fillEllipse(in: CGRect(x: dot.x - 32, y: dot.y - 32, width: 64, height: 64))

// A cursor in the middle of the shot.
let unit = 14.0
let tip = CGPoint(x: 438, y: 650)
let arrow: [(Double, Double)] = [(0, 0), (0, 17.2), (4.3, 13.3), (7.1, 19.6), (9.7, 18.5), (7.0, 12.4), (12.5, 12.4)]
let cursor = CGMutablePath()
cursor.addLines(between: arrow.map { CGPoint(x: tip.x + $0.0 * unit, y: tip.y - $0.1 * unit) })
cursor.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.6))
ctx.addPath(cursor)
ctx.setStrokeColor(color(0x09090b))
ctx.setLineWidth(unit * 1.5)
ctx.setLineJoin(.round)
ctx.strokePath()
ctx.restoreGState()
ctx.addPath(cursor)
ctx.setFillColor(color(0xfafafa))
ctx.fillPath()

// A hairline edge, as macOS icons have.
ctx.addPath(tilePath)
ctx.setStrokeColor(color(0xffffff, 0.10))
ctx.setLineWidth(2)
ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
