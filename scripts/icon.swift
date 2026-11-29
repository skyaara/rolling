// Draws demorec's app icon, 1024 pixels square, to the path given.
// swift scripts/icon.swift out.png
//
// The mark: a square (the frame) and a circle (the record light) overlapping,
// the overlap cut out, in the studio's brass yellow on its zinc.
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

// Square bottom left, circle top right, one side apart less their overlap;
// together they sit centred on the tile.
let side = 360.0
let square = CGRect(x: 240, y: 280, width: side, height: side)
let circle = CGRect(x: 424, y: 384, width: side, height: side)
let mark = CGMutablePath()
mark.addRect(square)
mark.addEllipse(in: circle)
ctx.addPath(mark)
ctx.clip(using: .evenOdd)
// Lit from the top left, as the tile is.
ctx.drawLinearGradient(gradient([color(0xe8c15a), color(0xc99a2c)]), start: CGPoint(x: 240, y: 744), end: CGPoint(x: 784, y: 280), options: [])
ctx.restoreGState()

// A hairline edge, as macOS icons have.
ctx.addPath(tilePath)
ctx.setStrokeColor(color(0xffffff, 0.10))
ctx.setLineWidth(2)
ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
