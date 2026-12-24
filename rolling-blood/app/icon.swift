// Draws the icon: a record button poured from blood-red metal, its drop still hanging from the ring.
// It is lit the way the app's own liquid metal is (ROOM in shade.blood).
//
//   swift app/icon.swift SIZE OUT.png
//
// Every size is drawn afresh rather than shrunk. The smallest leave out the thread, which would only
// be a smudge there.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
typealias V = SIMD2<Double>
typealias C3 = SIMD3<Double>
let size = Int(CommandLine.arguments[1])!, out = URL(fileURLWithPath: CommandLine.arguments[2])
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t) }
func len(_ v: V) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }

// A stroke of metal: discs along a smooth line through points (x, y, radius), y up, middle at 0.
struct Stroke { var at: [SIMD3<Double>] = []
  init(_ p: [(Double, Double, Double)], closed: Bool = false) {
    let k = p.map { SIMD3($0.0, $0.1, $0.2) }, n = k.count
    func g(_ i: Int) -> SIMD3<Double> { closed ? k[(i + n) % n] : k[min(n - 1, max(0, i))] }
    for i in 0..<(closed ? n : max(1, n - 1)) { for s in 0..<40 { let t = Double(s) / 40, a = g(i - 1), b = g(i), c = g(i + 1), d = g(i + 2)
      let u = 2 * b + (c - a) * t, v = (2 * a - 5 * b + 4 * c - d) * (t * t), w = (3 * b - a - 3 * c + d) * (t * t * t)
      at.append((u + v + w) * 0.5) } }
    if !closed { at.append(k[n - 1]) } }
  func far(_ p: V) -> Double { var best = 1e9
    for i in 0..<at.count { let a = at[i]; if i + 1 < at.count { let b = at[i + 1], ab = V(b.x - a.x, b.y - a.y), l = max(1e-9, ab.x * ab.x + ab.y * ab.y)
      let t = clamp(((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / l); best = min(best, len(V(p.x - a.x - ab.x * t, p.y - a.y - ab.y * t)) - mix(a.z, b.z, t)) } else { best = min(best, len(V(p.x - a.x, p.y - a.y)) - a.z) } }
    return best } }

// The ring, thicker where it has run together. Lengths are shares of the picture's side.
let tiny = size <= 40
var ring: [(Double, Double, Double)] = []
for i in 0..<18 {
  let a = Double(i) / 18 * 2 * .pi
  let reach = 0.268 + 0.012 * sin(a * 2 + 0.7) + 0.006 * sin(a * 3 + 2.2)
  let thick = (tiny ? 0.058 : 0.048) + 0.026 * pow(0.5 + 0.5 * cos(a - 4.1), 2) + 0.008 * sin(a * 2 - 1)
  ring.append((reach * cos(a), reach * sin(a), thick))
}
let drop = Stroke(tiny
  ? [(0.0, 0.02, 0.05), (0.0, -0.02, 0.10), (0.0, -0.03, 0.105)]
  : [(0.040, 0.235, 0.050), (0.028, 0.175, 0.031), (0.012, 0.110, 0.0215), (-0.002, 0.045, 0.045), (-0.006, -0.032, 0.100), (-0.004, -0.050, 0.103)])
let parts = [Stroke(ring, closed: true), drop]
// How near two strokes come before they run into one.
let run = 0.075

/// How far a point is outside the metal; less than nothing is inside.
func field(_ p: V) -> Double { var d = 1e9; for s in parts { let e = s.far(p), h = max(run - abs(d - e), 0) / run; d = min(d, e) - h * h * h * run / 6 }; return d }
func lane(_ x: Double, _ a: Double, _ b: Double, _ s: Double, _ one: Double) -> Double { let e = max(s, one); return smooth(a - e, a + e, x) * (1 - smooth(b - e, b + e, x)) }
/// The colour `s` of the way in from the edge (0 to 1), where `o` points out and up.
func metal(_ s: Double, _ o: V, _ sure: Double, _ far: Double, _ least: Double, _ one: Double) -> C3 {
  let ink = C3(0.86, 0.075, 0.17), low = sure * pow(0.5 - 0.5 * o.y, 2.2), a = Double.pi * pow(1 - s, 1.7), blur = 5.3 * pow(1 - s, 0.7) * one
  let turn = 0.5 + 0.5 * sure * sin(atan2(o.y, o.x + 0.00001) * 2 + 0.9), lamp = 0.5 + 0.5 * sin(far * 1.9)
  var v = mix(least, 1.0, lamp * lamp * (3 - 2 * lamp)); let side = smooth(-0.1, 0.3, cos(far * 1.9))
  v = mix(v, least, side * (1 - smooth(0.42, 0.50, sin(far * 1.9))) * 0.75); v += 0.42 * side * lane(sin(far * 1.9), 0.52, 0.60, 0.030, 0)
  v = mix(v, 0.035, lane(a, 0.62, 9, 0.24, blur)); v += (0.12 + 0.30 * turn + 1.75 * low) * lane(a, 0.94 - 0.05 * low, 1.03 + 0.30 * low, 0.034, blur)
  v += (0.10 + 0.34 * low) * lane(a, 1.22, 1.50, 0.12, blur); v += (0.95 * (1 - low) * turn + 0.18) * lane(a, 1.60, 1.70, 0.030, blur)
  v += (0.16 + 0.22 * turn) * lane(a, 1.98, 2.46, 0.20, blur); v += (0.30 + 0.50 * turn * turn) * lane(a, 2.62, 2.72, 0.030, blur)
  let skin = ink * min(v, 1.06), t = clamp((v - 1.02) * 0.95); return skin + (C3(1, 0.90, 0.87) - skin) * t }
let many = size >= 512 ? 2 : size >= 128 ? 4 : 8, n = size * many
var px = [UInt8](repeating: 0, count: size * size * 4)
let rim = tiny ? 0.03 : 0.052
/// How far a point is outside the tile, the 824 point square macOS icons sit on.
func tile(_ p: V) -> Double { let h = 0.4023, r = 0.182, q = V(abs(p.x) - h + r, abs(p.y) - h + r); return len(V(max(q.x, 0), max(q.y, 0))) + min(max(q.x, q.y), 0) - r }
px.withUnsafeMutableBufferPointer { b in let q = UnsafeMutablePointer(b.baseAddress!)
DispatchQueue.concurrentPerform(iterations: size) { y in for x in 0..<size { var c = C3(0, 0, 0), cover = 0.0
  for j in 0..<many { for i in 0..<many {
    let p = V((Double(x * many + i) + 0.5) / Double(n) - 0.5, 0.5 - (Double(y * many + j) + 0.5) / Double(n))
    if tile(p) > 0 { continue }
    cover += 1
    let d = field(p); var k = C3(0.036, 0.028, 0.032)
    if d < 0 { let e = 0.0015, g = V(field(p + V(e, 0)) - field(p - V(e, 0)), field(p + V(0, e)) - field(p - V(0, e))) / (2 * e), l = len(g)
      let o = l > 1e-6 ? g / l : V(0, 1), s = 1 - pow(1 - clamp(-d / rim), 1.4)
      k = metal(s, o, clamp(l), p.x * 2.6 - p.y * 4.2 + 0.4 * sin(p.x * 7 + 1) + 1.05, 0.55, 1 / Double(size) / rim) }
    else { let z = exp(-d * 16) * 0.10 * clamp(0.6 - p.y); k += C3(0.86, 0.075, 0.17) * z }
    c += k } }
  let t = Double(many * many), o = (y * size + x) * 4; for m in 0..<3 { q[o + m] = UInt8(clamp(c[m] / t) * 255 + 0.5) }; q[o + 3] = UInt8(cover / t * 255 + 0.5) } } }
let ctx = CGContext(data: &px, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let to = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(to, ctx.makeImage()!, nil); guard CGImageDestinationFinalize(to) else { FileHandle.standardError.write(Data("Couldn't write \(out.path)\n".utf8)); exit(1) }
