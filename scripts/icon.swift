// Draws demorec's app icon, 1024 pixels square, to the path given.
// swift scripts/icon.swift out.png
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
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.45))
ctx.addPath(tilePath)
ctx.setFillColor(color(0x101218))
ctx.fillPath()
ctx.restoreGState()

// Backdrop: a deep indigo to violet sweep, the look of a rendered demo.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
ctx.drawLinearGradient(gradient([color(0x5b6cff), color(0x7a3cf0), color(0x2a0f5e)]), start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
ctx.drawRadialGradient(gradient([color(0xffffff, 0.22), color(0xffffff, 0)]), startCenter: CGPoint(x: 330, y: 800), startRadius: 0, endCenter: CGPoint(x: 330, y: 800), endRadius: 520, options: [])

// A window floating on it, with its shadow and three buttons.
let window = CGRect(x: 205, y: 285, width: 614, height: 450)
let windowPath = CGPath(roundedRect: window, cornerWidth: 46, cornerHeight: 46, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 48, color: color(0x000000, 0.5))
ctx.addPath(windowPath)
ctx.setFillColor(color(0x1c1f27))
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(windowPath)
ctx.clip()
ctx.setFillColor(color(0x252935))
ctx.fill(CGRect(x: window.minX, y: window.maxY - 78, width: window.width, height: 78))
ctx.setFillColor(color(0x20232c))
ctx.fill(CGRect(x: window.minX, y: window.minY, width: 150, height: window.height - 78))
// Lines of content.
for (i, w) in [300.0, 380, 250, 340].enumerated() {
  let y = window.maxY - 140 - Double(i) * 62
  ctx.addPath(CGPath(roundedRect: CGRect(x: window.minX + 190, y: y, width: w, height: 22), cornerWidth: 11, cornerHeight: 11, transform: nil))
  ctx.setFillColor(color(0xffffff, i == 0 ? 0.55 : 0.22))
  ctx.fillPath()
}
for i in 0..<4 {
  let y = window.maxY - 140 - Double(i) * 62
  ctx.addPath(CGPath(roundedRect: CGRect(x: window.minX + 34, y: y, width: 84, height: 18), cornerWidth: 9, cornerHeight: 9, transform: nil))
  ctx.setFillColor(color(0xffffff, 0.16))
  ctx.fillPath()
}
ctx.restoreGState()
ctx.addPath(windowPath)
ctx.setStrokeColor(color(0xffffff, 0.16))
ctx.setLineWidth(3)
ctx.strokePath()
for (i, hex) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() {
  ctx.setFillColor(color(UInt32(hex)))
  ctx.fillEllipse(in: CGRect(x: window.minX + 32 + Double(i) * 40, y: window.maxY - 52, width: 26, height: 26))
}

// The record dot, glowing.
let dot = CGPoint(x: 742, y: 262)
ctx.drawRadialGradient(gradient([color(0xff3b30, 0.55), color(0xff3b30, 0)]), startCenter: dot, startRadius: 40, endCenter: dot, endRadius: 170, options: [])
ctx.setFillColor(color(0xffffff))
ctx.fillEllipse(in: CGRect(x: dot.x - 92, y: dot.y - 92, width: 184, height: 184))
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: dot.x - 76, y: dot.y - 76, width: 152, height: 152))
ctx.clip()
ctx.drawRadialGradient(gradient([color(0xff6a5f), color(0xd81e14)]), startCenter: CGPoint(x: dot.x - 22, y: dot.y + 26), startRadius: 0, endCenter: dot, endRadius: 80, options: [.drawsAfterEndLocation])
ctx.restoreGState()

// A cursor reaching into the window.
let unit = 15.0
let tip = CGPoint(x: 470, y: 520)
let arrow: [(Double, Double)] = [(0, 0), (0, 17.2), (4.3, 13.3), (7.1, 19.6), (9.7, 18.5), (7.0, 12.4), (12.5, 12.4)]
let cursor = CGMutablePath()
cursor.addLines(between: arrow.map { CGPoint(x: tip.x + $0.0 * unit, y: tip.y - $0.1 * unit) })
cursor.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: color(0x000000, 0.45))
ctx.addPath(cursor)
ctx.setStrokeColor(color(0xffffff))
ctx.setLineWidth(unit * 1.6)
ctx.setLineJoin(.round)
ctx.strokePath()
ctx.restoreGState()
ctx.addPath(cursor)
ctx.setFillColor(color(0x0b0c10))
ctx.fillPath()
ctx.restoreGState()

// A hairline edge, as macOS icons have.
ctx.addPath(tilePath)
ctx.setStrokeColor(color(0xffffff, 0.12))
ctx.setLineWidth(2)
ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
