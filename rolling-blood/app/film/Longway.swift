import AppKit
import Metal
import QuartzCore
import simd

// Longway: runs, rides and walks on a map. A small app made to be filmed. It takes nothing from outside and keeps nothing.
//
// The town is invented and drawn here: a coast, a river and hills by hand, streets grown along them, houses along the
// streets, and routes found on the streets. Everything on screen is shapes on the graphics card, so it is sharp at any size.
//
//   swiftc -O -swift-version 5 -module-name Longway Longway.swift -o Longway
//
//   Z=2       draws the window and everything in it that many times larger
//             It opens on the screen with the finest pixels, so that what is filmed is as sharp as it can be.
//   BACK=1    opens it behind every other window
//   STATS=1   prints what a frame costs, every two seconds
//
//   SHOT=a.png draws the window into a file and never opens it. AT=1.5 says when, and AT=1,1.5,2 with a % in the name
//             makes several. PX is pixels to a point. DO="1 pick 3;2 night;3 pos 0.6;4 share" is what is done and when:
//             pick 0-4, filter 0-2, night, day, pos 0-1, let (go of the handle), share, close, zoom 1 or -1, edit, name TEXT

let env = ProcessInfo.processInfo.environment
func setting(_ name: String, _ usual: Double) -> Double { Double(env[name] ?? "") ?? usual }
let Z = CGFloat(setting("Z", 1))
let WIDE = 1120.0, HIGH = 720.0, SIDE = 320.0

// MARK: Lines and places. One unit is a metre, east is right and south is down.

typealias P = SIMD2<Double>
typealias F2 = SIMD2<Float>
typealias F4 = SIMD4<Float>
extension SIMD2 where Scalar == Double {
    var long: Double { (x * x + y * y).squareRoot() }
    var unit: P { let l = long; return l > 1e-9 ? self / l : P(1, 0) }
    var left: P { P(-y, x) }
    var f: F2 { F2(Float(x), Float(y)) }
    func dot(_ b: P) -> Double { x * b.x + y * b.y }
    func cross(_ b: P) -> Double { x * b.y - y * b.x }
}
func ease(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
func ramp(_ a: Double, _ b: Double, _ x: Double) -> Double { ease((x - a) / (b - a)) }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// The same numbers every time, so that the town is always the same town.
struct Dice {
    var s: UInt64
    init(_ seed: UInt64) { s = seed }
    mutating func roll() -> Double { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return Double((z ^ (z >> 31)) >> 11) / 9007199254740992 }
    mutating func roll(_ a: Double, _ b: Double) -> Double { a + (b - a) * roll() }
}

func even(_ p: [P], _ step: Double) -> [P] {
    guard p.count > 1 else { return p }
    var out = [p[0]], need = step
    for i in 1..<p.count {
        let a = p[i - 1], l = (p[i] - a).long; var at = need
        while at < l { out.append(a + (p[i] - a) * (at / l)); at += step }
        need = at - l
    }
    if (out.last! - p.last!).long > step * 0.3 { out.append(p.last!) } else { out[out.count - 1] = p.last! }
    return out
}
/// A smooth line through the places given.
func curve(_ q: [(Double, Double)], closed: Bool = false, step: Double = 16) -> [P] {
    let p = q.map { P($0.0, $0.1) }, n = p.count
    func at(_ i: Int) -> P { closed ? p[(i + n) % n] : p[min(max(i, 0), n - 1)] }
    var out: [P] = []
    for i in 0..<(closed ? n : n - 1) {
        let a = at(i - 1), b = at(i), c = at(i + 1), d = at(i + 2)
        for k in 0..<24 {
            let t = Double(k) / 24, t2 = t * t, t3 = t2 * t
            let u = (c - a) * t + (a * 2 - b * 5 + c * 4 - d) * t2
            out.append((b * 2 + u + (b * 3 - a - c * 3 + d) * t3) * 0.5)
        }
    }
    out.append(closed ? out[0] : p[n - 1])
    return even(out, step)
}
/// The line beside a line, `by` to its left as you go. Where a bend is too tight for it, it cuts the corner.
func beside(_ l: [P], _ by: (Int) -> Double) -> [P] {
    var out: [P] = []
    for i in l.indices {
        let t = (l[min(i + 1, l.count - 1)] - l[max(i - 1, 0)]).unit, d = by(i), q = l[i] + t.left * d
        if (max(0, i - 14)...min(l.count - 1, i + 14)).contains(where: { (l[$0] - q).long < abs(d) * 0.97 }) { continue }
        out.append(q)
    }
    for _ in 0..<3 { for i in 1..<max(out.count - 1, 1) where out.count > 2 { out[i] = (out[i - 1] + out[i] * 2 + out[i + 1]) / 4 } }
    return even(out, 14)
}
func near(_ l: [P], _ p: P) -> (far: Double, way: P, at: Int) {
    var best = Double.infinity, way = P(1, 0), k = 0
    for i in 1..<l.count {
        let a = l[i - 1], d = l[i] - a, t = min(max((p - a).dot(d) / max(d.dot(d), 1e-9), 0), 1), e = a + d * t - p, s = e.dot(e)
        if s < best { best = s; way = d; k = i }
    }
    return (best.squareRoot(), way.unit, k)
}
/// A line that knows how long it is.
struct Track {
    let pts: [P], at: [Double]
    var long: Double { at.last ?? 0 }
    init(_ p: [P]) { pts = p; var a = [0.0]; for i in 1..<max(p.count, 1) where p.count > 1 { a.append(a[i - 1] + (p[i] - p[i - 1]).long) }; at = a }
    func index(_ d: Double) -> Int { var a = 0, b = at.count - 1; while b - a > 1 { let m = (a + b) / 2; if at[m] <= d { a = m } else { b = m } }; return a }
    func point(_ d: Double) -> P {
        let e = min(max(d, 0), long), i = index(e), l = at[i + 1] - at[i]
        return pts[i] + (pts[i + 1] - pts[i]) * (l > 0 ? (e - at[i]) / l : 0)
    }
}
/// The same line with as few points as it needs.
func spare(_ p: [P], _ off: Double = 0.35) -> [P] {
    guard p.count > 2 else { return p }
    var keep = [Bool](repeating: false, count: p.count), todo = [(0, p.count - 1)]; keep[0] = true; keep[p.count - 1] = true
    while let (a, b) = todo.popLast() {
        var most = off, k = -1; let d = p[b] - p[a], l = max(d.dot(d), 1e-9); if b - a < 2 { continue }
        for i in (a + 1)..<b { let t = min(max((p[i] - p[a]).dot(d) / l, 0), 1), e = (p[a] + d * t - p[i]).long; if e > most { most = e; k = i } }
        if k > 0 { keep[k] = true; todo += [(a, k), (k, b)] }
    }
    return p.indices.filter { keep[$0] }.map { p[$0] }
}
/// Things by where they are, to find what is close quickly.
final class Bins<T> {
    let size: Double, nx: Int, ny: Int; var cells: [[T]]
    static var low: P { P(-1600, -1600) }
    init(_ s: Double) { size = s; nx = Int(14200 / s) + 1; ny = Int(13200 / s) + 1; cells = Array(repeating: [], count: nx * ny) }
    private func col(_ x: Double) -> Int { min(max(Int((x + 1600) / size), 0), nx - 1) }
    private func row(_ y: Double) -> Int { min(max(Int((y + 1600) / size), 0), ny - 1) }
    func add(_ t: T, _ a: P, _ b: P) { for y in row(min(a.y, b.y))...row(max(a.y, b.y)) { for x in col(min(a.x, b.x))...col(max(a.x, b.x)) { cells[y * nx + x].append(t) } } }
    func any(_ a: P, _ b: P, _ test: (T) -> Bool) -> Bool {
        for y in row(min(a.y, b.y))...row(max(a.y, b.y)) { for x in col(min(a.x, b.x))...col(max(a.x, b.x)) { for t in cells[y * nx + x] where test(t) { return true } } }
        return false
    }
}
/// Yes or no for every ten metres.
final class Mask {
    static let w = 1300, h = 1100
    private var bytes = [UInt8](repeating: 0, count: Mask.w * Mask.h)
    init(_ body: (CGContext) -> Void) {
        bytes.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: Mask.w, height: Mask.h, bitsPerComponent: 8, bytesPerRow: Mask.w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            c.translateBy(x: 0, y: CGFloat(Mask.h)); c.scaleBy(x: 0.1, y: -0.1); c.translateBy(x: 1000, y: 1000); c.setLineJoin(.round); c.setLineCap(.round); body(c)
        }
    }
    subscript(_ p: P) -> Bool { let x = Int((p.x + 1000) / 10), y = Int((p.y + 1000) / 10); return x >= 0 && y >= 0 && x < Mask.w && y < Mask.h && bytes[y * Mask.w + x] > 127 }
}
extension CGContext {
    func tone(_ on: Bool) { setFillColor(gray: on ? 1 : 0, alpha: 1); setStrokeColor(gray: on ? 1 : 0, alpha: 1) }
    func area(_ p: [P]) { beginPath(); addLines(between: p.map { CGPoint(x: $0.x, y: $0.y) }); closePath(); fillPath() }
    func rope(_ p: [P], _ w: Double) { beginPath(); addLines(between: p.map { CGPoint(x: $0.x, y: $0.y) }); setLineWidth(w); strokePath() }
}
/// Cuts a shape into triangles.
func cut(_ shape: [P]) -> [P] {
    var p = shape; if p.count > 2, (p[0] - p.last!).long < 0.01 { p.removeLast() }
    guard p.count > 2 else { return [] }
    var sum = 0.0; for i in p.indices { sum += p[i].cross(p[(i + 1) % p.count]) }
    if sum < 0 { p.reverse() }
    var left = Array(p.indices), out: [P] = [], i = 0, tries = 0
    while left.count > 3, tries < left.count {
        let n = left.count, a = p[left[(i + n - 1) % n]], b = p[left[i % n]], c = p[left[(i + 1) % n]]
        var ear = (b - a).cross(c - b) > 0
        if ear {
            let lo = simd_min(a, simd_min(b, c)), hi = simd_max(a, simd_max(b, c))
            for k in left { let q = p[k]; if q.x < lo.x || q.y < lo.y || q.x > hi.x || q.y > hi.y || q == a || q == b || q == c { continue }
                if (b - a).cross(q - a) >= 0, (c - b).cross(q - b) >= 0, (a - c).cross(q - c) >= 0 { ear = false; break } }
        }
        if ear { out += [a, b, c]; left.remove(at: i % n); tries = 0; i = i % n } else { i = (i + 1) % n; tries += 1 }
    }
    if left.count >= 3 { for k in 1..<(left.count - 1) { out += [p[left[0]], p[left[k]], p[left[k + 1]]] } }
    return out
}

// MARK: The town

enum Kind: Int { case arterial, main, minor, path }
struct Street { var kind: Kind, pts: [P], name = "" }
struct House { let at: P, half: P, way: P, tone: Float }
struct Tree { let at: P, r: Double, tone: Float }
struct Pin { let name: String, icon: String, at: P, day: Int, night: Int, first: Double }

final class Town {
    // By hand: the shore, the river, the railway and the big roads.
    let coast = curve([(-1500, 3350), (-800, 3350), (0, 3300), (700, 3150), (1300, 2950), (1750, 2560), (1960, 2080), (2230, 1700), (2620, 1560), (2960, 1760), (3080, 2180), (3270, 2560), (3700, 2860), (4350, 3050), (5000, 3080), (5600, 3010), (6050, 2890), (6260, 2960), (6330, 3120), (6500, 3230), (6720, 3230), (6880, 3110), (7060, 2980), (7300, 2790), (7700, 2640), (8200, 2700), (8700, 2900), (9250, 2960), (9800, 2760), (10400, 2700), (11000, 2850), (11800, 2800), (12500, 2800)])
    let river = curve([(6600, 3216), (6608, 3300), (6560, 3560), (6380, 3900), (6080, 4150), (5700, 4270), (5300, 4330), (4900, 4480), (4500, 4780), (4050, 4980), (3500, 4950), (3000, 4720), (2500, 4650), (2000, 4850), (1500, 5200), (900, 5350), (200, 5250), (-800, 5400), (-1500, 5500)])
    func breadth(_ i: Int) -> Double { let far = Double(i) * 16; return mix(66, 40, ramp(0, 5200, far)) + 70 * (1 - ramp(0, 380, far)) + 7 * sin(far / 260) }
    let rail = curve([(12500, 4750), (11800, 4700), (10000, 4600), (8700, 4520), (7700, 4430), (7000, 4230), (6450, 3990), (5950, 3860), (5450, 3830), (4900, 3850), (4300, 3950), (3600, 4060), (2800, 3950), (1900, 3920), (1000, 4150), (-800, 4300), (-1500, 4330)])
    let big: [(String, [P])] = [
        ("Shore Road", curve([(-1500, 3800), (-800, 3750), (600, 3650), (1500, 3450), (2400, 3200), (3150, 3140), (3800, 3290), (4500, 3420), (5200, 3430), (5800, 3350), (6250, 3390), (6600, 3470), (7000, 3410), (7500, 3180), (8200, 3170), (8900, 3340), (9700, 3250), (10600, 3250), (11800, 3300), (12500, 3300)])),
        ("Mill Road", curve([(-1500, 5900), (-800, 5880), (700, 5800), (1700, 5600), (2700, 5260), (3600, 5340), (4500, 5210), (5200, 4830), (5900, 4640), (6600, 4530), (7100, 4000), (7650, 3860), (8300, 3940), (9200, 4100), (10200, 4050), (11800, 4200), (12500, 4200)])),
        ("Station Avenue", curve([(5480, 3410), (5470, 3800), (5425, 4320), (5380, 4780), (5500, 5400), (5880, 6200), (6080, 7200), (6040, 8200), (6000, 9800), (6000, 10600)])),
        ("Westgate", curve([(3200, 3140), (3340, 3700), (3440, 4250), (3420, 4950), (3370, 5320), (2900, 5800), (2250, 6700), (1900, 7700), (1750, 9000), (1700, 10600)])),
        ("Priory Road", curve([(7500, 3180), (7600, 3560), (7660, 3860), (7760, 4440), (7950, 5000), (8350, 5700), (8500, 6800), (8350, 8400), (8300, 10600)])),
        ("Southfield Way", curve([(-1500, 7900), (400, 7600), (1900, 7700), (3000, 7850), (4300, 7900), (5400, 7700), (6080, 7200), (7000, 6900), (8500, 6500), (9800, 6400), (11800, 6700), (12500, 6700)]))]
    // The green ways: from the cliffs down to the river, from the park to the beach, and the long trail over the hills.
    let green = [curve([(8180, 2770), (8290, 2860), (8220, 2970), (7960, 3010), (7700, 2985), (7500, 3030), (7360, 3180), (7230, 3370), (7040, 3530), (6870, 3640), (6730, 3760), (6590, 3880), (6480, 3965), (6400, 4025)]),
                 curve([(4760, 4050), (4800, 3930), (4800, 3830), (4740, 3700), (4760, 3560), (4850, 3430), (4870, 3300), (4930, 3150)])]
    let trail = curve([(5490, 5400), (5330, 5450), (5160, 5560), (4980, 5560), (4800, 5640), (4640, 5760), (4470, 5790), (4350, 5890), (4390, 6030), (4310, 6160), (4150, 6200), (4040, 6300), (4100, 6440), (4010, 6570), (3830, 6540), (3700, 6400), (3530, 6370), (3380, 6260), (3250, 6060), (3040, 6090), (2930, 6250), (2990, 6440), (2880, 6620), (2760, 6800), (2850, 7010), (3060, 7080), (3260, 7010), (3400, 7120), (3600, 7270), (3830, 7220), (3960, 7060), (4130, 7010), (4330, 7110), (4540, 7180), (4720, 7060), (4730, 6860), (4640, 6680), (4740, 6510), (4930, 6500), (5080, 6640), (5260, 6620), (5330, 6440), (5240, 6260), (5290, 6080), (5400, 5920), (5380, 5750), (5450, 5620), (5570, 5570)])
    var parks: [[P]] = [], woods: [[P]] = [], ponds: [[P]] = [], sand: [P] = [], built: [[P]] = [], greens: [[P]] = [], yards: [[P]] = []
    var moles: [[P]] = [], jetties: [[P]] = [], boats: [(P, P)] = []
    var streets: [Street] = [], houses: [House] = [], trees: [Tree] = [], rings: [(P, P)] = []
    var routes: [[P]] = []
    let pins: [Pin] = [
        Pin(name: "Elling station", icon: "tram.fill", at: P(5530, 3790), day: 0x4A6FA5, night: 0x7FA3D6, first: 9),
        Pin(name: "Point Lighthouse", icon: "light.beacon.max.fill", at: P(2620, 1425), day: 0x2B8C86, night: 0x55B5AD, first: 11),
        Pin(name: "Tide & Crumb", icon: "cup.and.saucer.fill", at: P(5110, 3330), day: 0xC76A1D, night: 0xE79B57, first: 6),
        Pin(name: "Gull Rock viewpoint", icon: "binoculars.fill", at: P(7800, 2790), day: 0x2F8F57, night: 0x5DBB82, first: 8),
        Pin(name: "Harbour market", icon: "basket.fill", at: P(6170, 3240), day: 0xC76A1D, night: 0xE79B57, first: 7),
        Pin(name: "Fern Hall museum", icon: "building.columns.fill", at: P(5790, 3600), day: 0x7A62A8, night: 0xAE98DA, first: 7),
        Pin(name: "Hollin Hill viewpoint", icon: "binoculars.fill", at: P(4180, 6400), day: 0x2F8F57, night: 0x5DBB82, first: 9),
        Pin(name: "The boathouse", icon: "sailboat.fill", at: P(4760, 4640), day: 0x2B8C86, night: 0x55B5AD, first: 7),
        Pin(name: "Kiln Bakery", icon: "birthday.cake.fill", at: P(5200, 3650), day: 0xC76A1D, night: 0xE79B57, first: 3.2),
        Pin(name: "Lakeside cafe", icon: "cup.and.saucer.fill", at: P(4760, 5700), day: 0xC76A1D, night: 0xE79B57, first: 6.5),
        Pin(name: "Hollin campsite", icon: "tent.fill", at: P(3480, 6910), day: 0x2F8F57, night: 0x5DBB82, first: 7),
        Pin(name: "Standing stones", icon: "mountain.2.fill", at: P(3480, 6060), day: 0x7A62A8, night: 0xAE98DA, first: 6.5),
        Pin(name: "Ferry to Gannet", icon: "ferry.fill", at: P(6370, 3370), day: 0x4A6FA5, night: 0x7FA3D6, first: 7),
        Pin(name: "Elling Hospital", icon: "cross.case.fill", at: P(5130, 5020), day: 0xC0455A, night: 0xEF8798, first: 7),
        Pin(name: "Strand Hotel", icon: "bed.double.fill", at: P(5450, 3230), day: 0xA8578B, night: 0xD991C0, first: 7),
        Pin(name: "Tide Mill inn", icon: "fork.knife", at: P(6960, 4330), day: 0xC76A1D, night: 0xE79B57, first: 7),
        Pin(name: "Cliff Gardens", icon: "leaf.fill", at: P(7950, 3170), day: 0x2F8F57, night: 0x5DBB82, first: 7),
        Pin(name: "Low Weir", icon: "water.waves", at: P(2210, 4830), day: 0x2B8C86, night: 0x55B5AD, first: 8)]

    /// How high the land is.
    func height(_ p: P) -> Double {
        func hill(_ x: Double, _ y: Double, _ h: Double, _ r: Double) -> Double { let d = (p - P(x, y)); return h * exp(-d.dot(d) / (2 * r * r)) }
        var h = 9 + hill(4100, 6480, 150, 620) + hill(3150, 6900, 95, 480) + hill(5050, 6050, 70, 430) + hill(2560, 2120, 44, 420) + hill(7850, 3000, 40, 430) + hill(5150, 3600, 9, 420) + hill(7700, 6200, 60, 900)
        h += hill(900, 6800, 70, 900) + hill(9800, 5400, 45, 900) + hill(1500, 4500, 22, 500)
        h += 3.2 * sin(p.x / 210 + sin(p.y / 340)) * sin(p.y / 190) * ramp(8, 40, h)
        return h * ramp(-60, 330, river.count > 1 ? riverFar(p) : 999) * 0.92 + 4
    }
    private lazy var riverThin = stride(from: 0, to: river.count, by: 5).map { river[$0] }
    private lazy var coastThin = stride(from: 0, to: coast.count, by: 3).map { coast[$0] }
    private func riverFar(_ p: P) -> Double { near(riverThin, p).far }


    init() {
        let land = coast + [P(12500, 11500), P(-1500, 11500)]
        let far = beside(river) { -breadth($0) / 2 - 24 }.filter { $0.y > 3300 }, town = beside(river) { breadth($0) / 2 + 24 }.filter { $0.y > 3300 }
        let point = Array(coast[near(coast, P(1650, 2650)).at...near(coast, P(3300, 2580)).at]), cliff = Array(coast[near(coast, P(7250, 2820)).at...near(coast, P(8720, 2900)).at])
        let orchard = curve([(4420, 4010), (4800, 3935), (5180, 3915), (5310, 4000), (5300, 4180), (5230, 4270), (4960, 4370), (4700, 4530), (4500, 4650), (4380, 4500), (4370, 4200)], closed: true)
        let hollin = curve([(2780, 6060), (3250, 5640), (3700, 5470), (4300, 5380), (5000, 5150), (5260, 5400), (5500, 6000), (5700, 6800), (5250, 7420), (4300, 7640), (3200, 7600), (2480, 7280), (2420, 6800)], closed: true)
        let meadow = curve([(3720, 5110), (4120, 5120), (4600, 4900), (4980, 4600), (5230, 4480), (5250, 4640), (4900, 4850), (4450, 5090), (4000, 5210), (3720, 5210)], closed: true)
        parks = [point + curve([(3300, 2580), (3080, 2850), (2600, 2960), (2050, 2860), (1650, 2650)]), cliff + curve([(8720, 2900), (8450, 3040), (7950, 3040), (7560, 3040), (7250, 2820)]), orchard, hollin, meadow,
                 curve([(9150, 3010), (9600, 2900), (10050, 2790), (10250, 2960), (9900, 3130), (9350, 3170)], closed: true), curve([(6650, 5150), (7050, 5050), (7350, 5250), (7300, 5600), (6900, 5720), (6600, 5500)], closed: true)]
        for g in green { parks.append(beside(g) { _ in 24 } + beside(g) { _ in -24 }.reversed()) }
        woods = [curve([(3560, 5930), (3760, 5800), (3960, 5830), (4130, 5790), (4260, 5930), (4240, 6120), (4400, 6300), (4540, 6430), (4430, 6620), (4520, 6830), (4360, 7010), (4150, 6920), (3940, 7010), (3740, 7130), (3560, 7010), (3420, 6830), (3440, 6640), (3290, 6500), (3400, 6260), (3350, 6080)], closed: true), curve([(4800, 5600), (5080, 5520), (5250, 5900), (5120, 6200), (4880, 6050)], closed: true),
                 curve([(300, 6500), (900, 6250), (1500, 6500), (1450, 7100), (800, 7300), (250, 7000)], closed: true), curve([(9300, 5100), (9900, 4900), (10500, 5200), (10350, 5800), (9600, 5900), (9200, 5600)], closed: true), curve([(2700, 2750), (2900, 2560), (3050, 2650), (2980, 2790), (2800, 2860)], closed: true)]
        ponds = [curve([(4640, 4180), (4760, 4120), (4880, 4150), (4930, 4210), (4850, 4270), (4740, 4260), (4680, 4290), (4610, 4250)], closed: true, step: 8), curve([(6900, 5280), (7060, 5250), (7130, 5350), (7030, 5450), (6880, 5420)], closed: true, step: 8),
                 curve([(4490, 5880), (4620, 5840), (4770, 5760), (4900, 5760), (4930, 5880), (4830, 5990), (4720, 6090), (4570, 6110), (4480, 6010)], closed: true, step: 8), curve([(3080, 6640), (3190, 6590), (3280, 6660), (3250, 6780), (3130, 6810), (3050, 6740)], closed: true, step: 8)]
        let strip = coast.filter { $0.x > 3420 && $0.x < 6010 }; sand = strip + beside(strip) { i in 20 + 44 * sin(Double(i) / Double(strip.count - 1) * .pi).squareRoot() }.reversed()
        moles = [curve([(6090, 2900), (6120, 2720), (6240, 2570), (6430, 2500), (6600, 2510)]), curve([(7180, 2880), (7170, 2720), (7070, 2590), (6900, 2520), (6810, 2520)]), curve([(2585, 1440), (2610, 1425), (2645, 1430), (2660, 1450)])]
        jetties = [[P(5010, 3090), P(4990, 2800)], [P(2625, 1572), P(2620, 1440)], [P(6300, 3080), P(6480, 3010)], [P(6280, 2990), P(6460, 2920)], [P(6250, 2925), P(6420, 2850)]]
        var dice = Dice(7)
        for j in jetties.dropFirst(2) { let d = (j[1] - j[0]).unit; for k in 1..<9 where dice.roll() > 0.2 { for s in [-1.0, 1.0] where dice.roll() > 0.25 { boats.append((j[0] + d * (Double(k) * 19) + d.left * (s * 13), d.left)) } } }
        for (x, y, a) in [(6640.0, 2830.0, 0.7), (6720, 2960, 1.1), (5600, 2550, 0.2), (4300, 2500, -0.3), (8050, 2250, 0.4), (3700, 2150, 0.9), (6900, 2900, 2.0)] { boats.append((P(x, y), P(cos(a), sin(a)))) }
        built = [curve([(3050, 2980), (3700, 3000), (5000, 3180), (5900, 3090), (6200, 3190), (6450, 3340), (6800, 3340), (7050, 3170), (7300, 3040), (8300, 3000), (9100, 3150), (9250, 3700), (9150, 4400), (8700, 5000), (8100, 5700), (7500, 6250), (6500, 6450), (5800, 6300), (5300, 5250), (4500, 5380), (3400, 5480), (2820, 5250), (2700, 4400), (2720, 3500)], closed: true),
                 curve([(750, 5000), (1300, 4950), (1850, 5250), (1950, 5750), (1500, 6150), (850, 6100), (500, 5600)], closed: true), curve([(100, 3350), (800, 3230), (1350, 3150), (1500, 3500), (1200, 3950), (450, 4000), (50, 3750)], closed: true),
                 curve([(9950, 2900), (10700, 2850), (11300, 3050), (11300, 3800), (10700, 4150), (10000, 4000), (9750, 3450)], closed: true), curve([(5450, 6900), (6100, 6700), (6800, 6850), (6900, 7500), (6300, 7950), (5600, 7800)], closed: true)]

        // Where a street may go.
        func water(_ c: CGContext, _ by: Double) {
            c.tone(false); c.area(coast + [P(12500, -2000), P(-1500, -2000)]); c.rope(coast, by * 2)
            for i in river.indices { let r = breadth(i) / 2 + by; c.fillEllipse(in: CGRect(x: river[i].x - r, y: river[i].y - r, width: r * 2, height: r * 2)) }; for p in ponds { c.area(p) }
        }
        let open = parks
        let some = Mask { c in c.tone(true); built.forEach(c.area); c.tone(false); open.forEach(c.area); water(c, 40); c.tone(false); c.rope(rail, 44) }
        let most = Mask { c in c.tone(true); built.forEach(c.area); c.tone(false); open.forEach(c.area); water(c, 48) }
        let country = Mask { c in c.tone(true); c.area(land); c.tone(false); built.forEach(c.area); (parks + woods).forEach(c.area); water(c, 90) }
        let dry = Mask { c in c.tone(true); c.area(land); water(c, 6) }
        let trodden = Mask { c in c.tone(true); c.area(land); water(c, 3) }

        // Which way streets like to run: with the shore, the river, the railway and the big roads, and square to them.
        let guides: [([P], Double, Double)] = [(coastThin, 1.2, 520), (riverThin, 0.9, 260), (stride(from: 0, to: rail.count, by: 5).map { rail[$0] }, 0.7, 200)] + big.map { r in (stride(from: 0, to: r.1.count, by: 5).map { r.1[$0] }, 1.1, 260) }
        let quarters: [(P, Double, Double, Double)] = [(P(3700, 4400), 0.12, 700, 0.5), (P(6100, 5400), -0.32, 800, 0.6), (P(8300, 4700), 0.2, 700, 0.5), (P(5900, 3600), 0.1, 400, 0.4), (P(1200, 5500), -0.3, 600, 0.5), (P(6200, 7300), 0.25, 600, 0.5)]
        let gx = 264, gy = 250, cell = 50.0; var turn4 = [P](repeating: P(1, 0), count: gx * gy), turn2 = turn4
        turn4.withUnsafeMutableBufferPointer { t4 in turn2.withUnsafeMutableBufferPointer { t2 in
            let a = t4, b = t2
            DispatchQueue.concurrentPerform(iterations: gy) { y in for x in 0..<gx {
                let p = P(Double(x) * cell - 1200, Double(y) * cell - 1200); var c4 = P(0.05, 0), c2 = P(0.05, 0)
                for (l, w, reach) in guides { let n = near(l, p), k = w * exp(-n.far / reach), q = atan2(n.way.y, n.way.x); c4 += P(cos(4 * q), sin(4 * q)) * k; c2 += P(cos(2 * q), sin(2 * q)) * k }
                for (o, q, r, w) in quarters { let e = p - o, k = w * exp(-e.dot(e) / (2 * r * r)); c4 += P(cos(4 * q), sin(4 * q)) * k; c2 += P(cos(2 * q), sin(2 * q)) * k }
                a[y * gx + x] = c4; b[y * gx + x] = c2
            } }
        } }
        func look(_ f: [P], _ p: P) -> P {
            let u = min(max((p.x + 1200) / cell, 0), Double(gx) - 1.001), v = min(max((p.y + 1200) / cell, 0), Double(gy) - 1.001), x = Int(u), y = Int(v), a = u - Double(x), b = v - Double(y), i = y * gx + x
            return (f[i] * (1 - a) + f[i + 1] * a) * (1 - b) + (f[i + gx] * (1 - a) + f[i + gx + 1] * a) * b
        }
        func bend(_ p: P, _ d: P) -> P? {
            let t = look(turn4, p), q = atan2(t.y, t.x) / 4, a = P(cos(q), sin(q)); var best = a
            for o in [a.left, -a, -a.left] where o.dot(d) > best.dot(d) { best = o }
            return best.dot(d) > 0.8 ? best : nil
        }
        struct Dot { let p: P, d: P }
        let dots = Bins<Dot>(70)
        func free(_ p: P, _ d: P, _ r: Double) -> Bool { !dots.any(p - P(r, r), p + P(r, r)) { let e = $0.p - p; return abs($0.d.dot(d)) > 0.75 && e.dot(e) < r * r } }
        func keep(_ s: Street) { streets.append(s); for i in 1..<s.pts.count { dots.add(Dot(p: s.pts[i], d: (s.pts[i] - s.pts[i - 1]).unit), s.pts[i], s.pts[i]) } }
        func grow(_ seed: P, _ way: P, _ gap: (P, P) -> Double, _ longest: Double, _ ok: (P) -> Bool) -> [P]? {
            guard ok(seed), let first = bend(seed, way), free(seed, first, gap(seed, first) * 0.93) else { return nil }
            func walk(_ h: P) -> [P] {
                var p = seed, d = h, out: [P] = [], far = 0.0
                while far < longest {
                    guard let a = bend(p, d), let b = bend(p + a * 6, a) else { break }
                    let q = p + b * 12; guard ok(q), free(q, b, gap(q, b) * 0.62) else { break }
                    if out.count > 24, (q - seed).long < 60 { break }
                    out.append(q); p = q; d = b; far += 12
                }
                return out
            }
            let l = walk(-first).reversed() + [seed] + walk(first)
            return l.count > 5 ? l : nil
        }
        for (name, l) in big { keep(Street(kind: .arterial, pts: even(l, 14), name: name)) }
        keep(Street(kind: .main, pts: curve([(2560, 3185), (2500, 2850), (2600, 2500), (2520, 2200), (2640, 1900), (2650, 1720)]), name: "Lighthouse Road"))
        keep(Street(kind: .main, pts: curve([(1960, 4745), (1965, 4850), (1985, 4960)]), name: "Weir Bridge")); for g in green { keep(Street(kind: .path, pts: g)) }

        let centre = P(5750, 3560)
        func long(_ p: P, _ d: P) -> Double { let t = look(turn2, p), q = atan2(t.y, t.x) / 2; return abs(P(cos(q), sin(q)).dot(d)) }
        func lay(_ kind: Kind, _ gap: @escaping (P, P) -> Double, _ longest: (inout Dice) -> Double, _ ok: (P) -> Bool, _ step: Double) {
            var queue: [(P, P)] = [], head = 0
            func seeds(_ l: [P]) {
                for i in stride(from: 3, to: l.count - 1, by: max(Int(step / 13), 1)) { let d = (l[i + 1] - l[i - 1]).unit, g = gap(l[i], d), h = gap(l[i], d.left); queue += [(l[i] + d.left * g, d), (l[i] - d.left * g, d), (l[i] + d * (h * 0.5), d.left)] }
            }
            streets.forEach { seeds($0.pts) }
            while head < queue.count { let (p, d) = queue[head]; head += 1; if let l = grow(p, d, gap, longest(&dice), ok) { keep(Street(kind: kind, pts: l)); seeds(l) } }
        }
        lay(.main, { _, _ in 430 }, { $0.roll(500, 2600) }, { most[$0] }, 120)
        lay(.minor, { p, d in let c = ramp(1300, 500, (p - centre).long), l = long(p, d); return mix(82, 62, c) + mix(66, 26, c) * ramp(0.75, 0.6, l) + 20 * ramp(1700, 3000, (p - centre).long) }, { $0.roll(150, 900) }, { some[$0] }, 40)
        lay(.minor, { _, _ in 900 }, { $0.roll(700, 2500) }, { country[$0] }, 300)

        // Paths: along the shore, both banks, over the hills and in the park.
        let strand = beside(coast.filter { $0.x > 1000 && $0.x < 6040 }) { _ in 62 } + curve([(6085, 2968), (6170, 3010), (6225, 3110), (6300, 3215), (6415, 3320), (6470, 3395), (6535, 3450)]).dropFirst()
        let cliffs = curve([(6640, 3476), (6720, 3400), (6860, 3280), (6990, 3130), (7110, 3010), (7215, 2915)]).dropLast() + beside(coast.filter { $0.x > 7290 && $0.x < 9200 }) { _ in 46 }
        let paths = [strand, cliffs, far, town, trail,
                  curve([(4150, 6200), (3980, 6050), (3780, 5900), (3560, 5650), (3370, 5320)]), curve([(4420, 5230), (4460, 5500), (4500, 5650), (4470, 5790)]), curve([(3830, 6540), (3800, 6800), (3870, 7010), (3960, 7060)]), curve([(3060, 7080), (3180, 7400), (3200, 7640), (3150, 7870)]), curve([(4540, 7180), (4570, 7500), (4600, 7880)]), curve([(4930, 6500), (4960, 6280), (5080, 6120), (5290, 6080)]), curve([(5330, 6440), (5560, 6330), (5880, 6200)]), curve([(2930, 6250), (2780, 6110), (2650, 6120)]),
                  curve([(4400, 4120), (4560, 4080), (4760, 4050), (4950, 4090), (5060, 4200), (4960, 4320), (4760, 4350), (4600, 4380)]), curve([(4600, 4380), (4510, 4280), (4530, 4160), (4620, 4085), (4760, 4050)]), curve([(4600, 4380), (4640, 4530), (4680, 4640)]), curve([(4950, 4090), (5100, 4010), (5260, 3960), (5460, 3950)]), curve([(5060, 4200), (5200, 4190), (5290, 4230), (5430, 4240)]), curve([(4500, 4270), (4380, 4330), (4260, 4350)]),
                  curve([(6700, 5130), (6820, 5250), (6860, 5480), (7020, 5520), (7180, 5420), (7180, 5240), (7040, 5180), (6860, 5200), (6820, 5250)]), curve([(7180, 5420), (7300, 5580), (7380, 5700)]), curve([(2600, 2500), (2350, 2400), (2130, 2200), (2060, 2140)]), curve([(2600, 2500), (2830, 2420), (2960, 2300), (3010, 2160)]), curve([(2060, 2560), (2300, 2700), (2600, 2820), (2900, 2960), (3150, 3140)])].map { Array($0) }
        for l in paths where l.count > 3 { let ok = l.map { trodden[$0] }; var run: [P] = []; for i in l.indices { if ok[i] { run.append(l[i]) }; if !ok[i] || i == l.count - 1 { if run.count > 8 { streets.append(Street(kind: .path, pts: run)) }; run = [] } } }
        join(dry)
        furnish(some, dry, centre)
        plant(orchard: orchard, land: Mask { c in c.tone(true); c.area(land); water(c, 12) }, some)
        contours()
        findRoutes(town.filter { $0.x > 1990 }, far.filter { $0.x > 2010 }.reversed())
    }

    // MARK: Crossings

    private struct Seg { let s: Int, i: Int, a: P, b: P }
    struct Edge { let a: Int, b: Int, pts: [P], long: Double, kind: Kind }
    private(set) var nodes: [P] = [], edges: [Edge] = [], out: [[Int]] = []

    /// Takes loose ends to the next street or cuts them back to the last, and finds every crossing.
    private func join(_ dry: Mask) {
        let bins = Bins<Seg>(60)
        for (s, l) in streets.enumerated() { for i in 1..<l.pts.count { bins.add(Seg(s: s, i: i, a: l.pts[i - 1], b: l.pts[i]), l.pts[i - 1], l.pts[i]) } }
        func hit(_ p: P, _ d: P, _ reach: Double, _ own: Int) -> Double? {
            var best: Double?; let q = p + d * reach
            _ = bins.any(p, q) { g in
                if g.s == own { return false }
                let e = g.b - g.a, k = d.cross(e); if abs(k) < 1e-6 { return false }
                let w = g.a - p, t = w.cross(e) / k, u = w.cross(d) / k
                if t > -2, t < reach, u >= -0.01, u <= 1.01, t < best ?? .infinity { best = max(t, 0) }
                return false }
            return best
        }
        for s in streets.indices where streets[s].kind != .arterial {
            let reach: Double = [0, 480, 170, 90][streets[s].kind.rawValue]
            for tail in [false, true] {
                var l = streets[s].pts; if !tail { l.reverse() }
                let p = l[l.count - 1], d = (p - l[max(l.count - 3, 0)]).unit
                if let t = hit(p, d, reach, s), stride(from: 0.0, through: t, by: 10).allSatisfy({ dry[p + d * $0] }) {
                    let q = p + d * (t + 0.6); l.append(q); bins.add(Seg(s: s, i: l.count - 1, a: p, b: q), p, q)
                }
                if !tail { l.reverse() }; streets[s].pts = l
            }
        }
        let all = Bins<Seg>(60); var cuts = [[(at: Double, p: P)]](repeating: [], count: streets.count)
        for (s, l) in streets.enumerated() { for i in 1..<l.pts.count {
            let g = Seg(s: s, i: i, a: l.pts[i - 1], b: l.pts[i]), d = g.b - g.a; var seen = Set<Int>()
            _ = all.any(g.a, g.b) { h in
                if h.s == s || !seen.insert(h.s << 20 | h.i).inserted { return false }
                let e = h.b - h.a, k = d.cross(e); if abs(k) < 1e-9 { return false }
                let w = h.a - g.a, t = w.cross(e) / k, u = w.cross(d) / k
                if t >= 0, t <= 1, u >= 0, u <= 1 { let p = g.a + d * t; cuts[s].append((Double(i - 1) + t, p)); cuts[h.s].append((Double(h.i - 1) + u, p)) }
                return false }
            all.add(g, g.a, g.b) } }
        let known = Bins<Int>(20)
        func node(_ p: P) -> Int {
            var found = -1; _ = known.any(p - P(5, 5), p + P(5, 5)) { if (nodes[$0] - p).long < 5 { found = $0; return true }; return false }
            if found < 0 { found = nodes.count; nodes.append(p); known.add(found, p, p) }
            return found
        }
        var kept: [Street] = []
        for (s, l) in streets.enumerated() {
            var c = cuts[s].sorted { $0.at < $1.at }; let t = Track(l.pts); guard t.long > 1 else { continue }
            func far(_ at: Double) -> Double { let i = min(Int(at), t.at.count - 1), f = at - Double(i); return t.at[i] + (i + 1 < t.at.count ? (t.at[i + 1] - t.at[i]) * f : 0) }
            let stub: Double = [0, 200, 70, 40][l.kind.rawValue]
            if c.isEmpty { if l.kind == .arterial { kept.append(l) }; continue }
            if far(c[0].at) > stub || l.kind == .arterial { c.insert((0, l.pts[0]), at: 0) }
            if t.long - far(c.last!.at) > stub || l.kind == .arterial { c.append((Double(l.pts.count - 1), l.pts.last!)) }
            guard c.count > 1, far(c.last!.at) - far(c[0].at) > 24 else { continue }
            if l.kind == .path || l.kind == .arterial { let a = c[0].at, b = c.last!.at; for i in stride(from: 4, to: l.pts.count, by: 5) where Double(i) > a && Double(i) < b { c.append((Double(i), l.pts[i])) }; c.sort { $0.at < $1.at } }
            func piece(_ a: (at: Double, p: P), _ b: (at: Double, p: P)) -> [P] { var o = [a.p]; var i = Int(a.at) + 1; while Double(i) < b.at { if (l.pts[i] - o.last!).long > 1.5, (l.pts[i] - b.p).long > 1.5 { o.append(l.pts[i]) }; i += 1 }; o.append(b.p); return o }
            var line = l; line.pts = piece(c[0], c.last!); kept.append(line)
            var from = c[0]
            for to in c.dropFirst() { let a = node(from.p), b = node(to.p); if a != b { let p = piece(from, to); edges.append(Edge(a: a, b: b, pts: p, long: Track(p).long, kind: l.kind)) }; from = to }
        }
        streets = kept
        out = Array(repeating: [], count: nodes.count); for (i, e) in edges.enumerated() { out[e.a].append(i); out[e.b].append(i) }
        // The biggest part that hangs together, to find ways on.
        var part = [Int](repeating: -1, count: nodes.count), sizes: [Int] = []
        for n in nodes.indices where part[n] < 0 { var stack = [n], size = 0; part[n] = sizes.count; while let k = stack.popLast() { size += 1; for e in out[k] { let m = edges[e].a == k ? edges[e].b : edges[e].a; if part[m] < 0 { part[m] = sizes.count; stack.append(m) } } }; sizes.append(size) }
        let most = sizes.indices.max { sizes[$0] < sizes[$1] } ?? 0; joined = part.map { $0 == most }
        title()
    }
    private var joined: [Bool] = []

    private func title() {
        let first = ["Anchor", "Cable", "Lantern", "Fennel", "Orchard", "Quay", "Tern", "Marram", "Copper", "Weaver", "Juniper", "Saddler", "Pebble", "Cooper", "Linden", "Heron", "Barley", "Ropewalk", "Chandler", "Plover", "Hazel", "Vicar", "Kestrel", "Bramble", "Curlew", "Thatcher", "Sorrel", "Beacon", "Tanner", "Willow", "Merchant", "Rowan", "Bellmaker", "Clover", "Sandpiper", "Mariner", "Alder", "Candle", "Fisher", "Primrose"]
        let last = ["Street", "Lane", "Road", "Street", "Row", "Walk", "Hill", "Street", "Close"]
        let main = ["Harbour Street", "Bridge Street", "Market Street", "Garden Road", "Abbey Road", "Elling High Street", "Foundry Road", "Seaview Road", "School Road", "Hollin Road", "Church Road", "Tidewater Road", "Cannery Road", "Upper Quay", "Park Road", "Wend Road", "Castle Road", "Long Acre", "Poplar Road", "Dune Road"]
        var a = 0, b = 0
        for i in streets.indices.sorted(by: { Track(streets[$0].pts).long > Track(streets[$1].pts).long }) where streets[i].name.isEmpty {
            if streets[i].kind == .main { streets[i].name = main[a % main.count]; a += 1 }
            else if streets[i].kind == .minor, Track(streets[i].pts).long > 190 { streets[i].name = first[b % first.count] + " " + last[(b * 4 + b / first.count) % last.count]; b += 1 }
        }
    }

    // MARK: Houses, squares and trees

    private func furnish(_ some: Mask, _ dry: Mask, _ centre: P) {
        var dice = Dice(41)
        // Blocks: some of them are squares and schools.
        var order: [[(Int, Double)]] = Array(repeating: [], count: nodes.count)
        for (i, e) in edges.enumerated() { let u = e.pts[1] - e.pts[0], v = e.pts[e.pts.count - 2] - e.pts.last!; order[e.a].append((i * 2, atan2(u.y, u.x))); order[e.b].append((i * 2 + 1, atan2(v.y, v.x))) }
        for n in order.indices { order[n].sort { $0.1 < $1.1 } }
        var place = [Int](repeating: 0, count: edges.count * 2); for l in order { for (k, h) in l.enumerated() { place[h.0] = k } }
        var done = [Bool](repeating: false, count: edges.count * 2)
        for h0 in done.indices where !done[h0] {
            var h = h0, shape: [P] = [], seen = Set<Int>(), plain = true, n = 0
            repeat {
                done[h] = true; let e = edges[h / 2], from = h % 2 == 0 ? e.a : e.b, to = h % 2 == 0 ? e.b : e.a
                if !seen.insert(from).inserted { plain = false }
                shape += h % 2 == 0 ? e.pts.dropLast() : e.pts.reversed().dropLast()
                let back = h ^ 1, l = order[to]; h = l[(place[back] + l.count - 1) % l.count].0; n += 1
            } while h != h0 && n < 400
            guard plain, n < 40, h == h0 else { continue }
            var area = 0.0, mid = P(0, 0); for i in shape.indices { area += shape[i].cross(shape[(i + 1) % shape.count]) / 2; mid += shape[i] / Double(shape.count) }
            guard abs(area) > 5000, abs(area) < 42000, area > 0, some[mid] else { continue }
            let r = dice.roll(), l = (mid - centre).long
            if r < (l < 900 ? 0.055 : 0.045) { greens.append(shape) } else if r < 0.11, abs(area) > 11000 { yards.append(shape) }
        }
        let taken = Mask { c in c.tone(true); greens.forEach(c.area) }, sparse = Mask { c in c.tone(true); yards.forEach(c.area) }
        let segs = Bins<(P, P, Double, Int)>(40), wide: [Double] = [13, 10, 7.5, 3]
        for (s, l) in streets.enumerated() { for i in 1..<l.pts.count { segs.add((l.pts[i - 1], l.pts[i], wide[l.kind.rawValue], s), l.pts[i - 1], l.pts[i]) } }
        let spots = Bins<Int>(40)
        func clear(_ h: House, _ own: Int) -> Bool {
            let a = h.way * h.half.x, b = h.way.left * h.half.y, r = P(h.half.long, h.half.long)
            let round = [h.at, h.at + a + b, h.at + a - b, h.at - a + b, h.at - a - b, h.at + a, h.at - a, h.at + b, h.at - b]
            for q in round where !some[q] || taken[q] { return false }
            for q in round { if segs.any(q - P(16, 16), q + P(16, 16), { s in let d = s.1 - s.0, t = min(max((q - s.0).dot(d) / max(d.dot(d), 1e-9), 0), 1); return (s.0 + d * t - q).long < s.2 + 1.5 }) { return false } }
            return !spots.any(h.at - r, h.at + r) { k in
                let o = houses[k], e = o.at - h.at
                for ax in [h.way, h.way.left, o.way, o.way.left] {
                    let x = abs(h.way.dot(ax)) * h.half.x + abs(h.way.left.dot(ax)) * h.half.y + abs(o.way.dot(ax)) * o.half.x + abs(o.way.left.dot(ax)) * o.half.y
                    if abs(e.dot(ax)) > x + 0.4 { return false } }
                return true }
        }
        for (s, l) in streets.enumerated() where l.kind != .path {
            let t = Track(l.pts)
            for side in [-1.0, 1.0] {
                var at = 12.0
                while at < t.long - 10 {
                    let p = t.point(at), c = ramp(950, 420, (p - centre).long), works = ramp(700, 350, (p - P(7050, 3700)).long)
                    guard some[p + (t.point(at + 3) - p).unit.left * (side * 24)] else { at += 20; continue }
                    var w = mix(dice.roll(10, 17), dice.roll(9, 21), c), deep = mix(dice.roll(9, 12), dice.roll(12, 17), c), gap = dice.roll() < c ? dice.roll(0.4, 1.4) : dice.roll(4, 9), set = mix(dice.roll(5, 7.5), 2.2, c)
                    if sparse[p] { w *= 2.2; deep *= 1.3 }
                    if dice.roll() < works * 0.7 { w = dice.roll(30, 58); deep = dice.roll(20, 34); gap = dice.roll(8, 16); set = 5 } else if dice.roll() < 0.05 { w = dice.roll(22, 34); deep = dice.roll(14, 20) }
                    let a = t.point(at), b = t.point(at + w), way = (b - a).unit, mid = (a + b) / 2 + way.left * (side * (wide[l.kind.rawValue] + set + deep / 2))
                    let h = House(at: mid, half: P(w / 2, deep / 2), way: way, tone: Float(dice.roll()))
                    if clear(h, s) {
                        let r = P(h.half.long, h.half.long); houses.append(h); spots.add(houses.count - 1, mid - r, mid + r)
                        if dice.roll() < 0.3 { // A wing at the back.
                            let x = dice.roll(-0.25, 0.25) * w, y = side * (deep / 2 + 3.4), g = House(at: mid + way * x + way.left * y, half: P(w * 0.24, 3.2), way: way, tone: h.tone)
                            if some[g.at], !segs.any(g.at - P(20, 20), g.at + P(20, 20), { s in near([s.0, s.1], g.at).far < s.2 + 7 }) { houses.append(g) }
                        }
                        at += w + gap
                    } else { at += 5 }
                }
            }
        }
    }

    private func plant(orchard: [P], land: Mask, _ some: Mask) {
        var dice = Dice(99)
        let green = Mask { c in c.tone(true); parks.forEach(c.area); woods.forEach(c.area); greens.forEach(c.area) }, thick = Mask { c in c.tone(true); woods.forEach(c.area) }, grove = Mask { c in c.tone(true); c.area(orchard) }, tidy = Mask { c in c.tone(true); greens.forEach(c.area) }
        let roads = Mask { c in c.tone(true); for s in streets { c.rope(s.pts, [44, 36, 28, 13][s.kind.rawValue]) } }
        func noise(_ p: P) -> Double { sin(p.x / 97 + 1.3 * sin(p.y / 143)) + sin(p.y / 83 + 1.7 * sin(p.x / 121)) }
        for y in stride(from: 1500.0, to: 8000, by: 15) { for x in stride(from: 0.0, to: 10700, by: 15) {
            let p = P(x + dice.roll(-7, 7), y + dice.roll(-7, 7)), r = dice.roll(), n = noise(p); guard green[p], land[p], !roads[p] else { continue }
            let chance = thick[p] ? 0.93 : grove[p] ? 0.2 + 0.3 * ramp(0.2, 1, n) : tidy[p] ? 0.3 : ramp(0.55, 1.3, n) * 0.75
            if r < chance { trees.append(Tree(at: p, r: dice.roll(4.2, 7.6), tone: Float(dice.roll()))) }
        } }
        // And a row of them along the big roads in town.
        for s in streets where s.kind == .arterial || s.name == "Garden Road" || s.name == "Park Road" { let t = Track(s.pts); for d in stride(from: 10.0, to: t.long, by: 21) { let p = t.point(d), v = (t.point(d + 2) - p).unit.left; for k in [-1.0, 1.0] { let q = p + v * (k * 13.5); if some[q], dice.roll() < 0.6 { trees.append(Tree(at: q, r: dice.roll(2.6, 3.6), tone: Float(dice.roll()))) } } } }
    }

    /// Lines of one height, over the hills.
    private func contours() {
        let s = 34.0, nx = 306, ny = 230; var h = [Double](repeating: 0, count: nx * ny)
        h.withUnsafeMutableBufferPointer { b in let b = b; DispatchQueue.concurrentPerform(iterations: ny) { y in for x in 0..<nx { b[y * nx + x] = height(P(Double(x) * s, Double(y) * s + 900)) } } }
        let land = Mask { c in c.tone(true); parks.forEach(c.area); woods.forEach(c.area); c.tone(false); c.area(coast + [P(12500, -2000), P(-1500, -2000)]) }
        for y in 0..<(ny - 1) { for x in 0..<(nx - 1) {
            let o = P(Double(x) * s, Double(y) * s + 900); guard land[o + P(s / 2, s / 2)] else { continue }
            let v = [h[y * nx + x], h[y * nx + x + 1], h[(y + 1) * nx + x + 1], h[(y + 1) * nx + x]], c = [o, o + P(s, 0), o + P(s, s), o + P(0, s)]
            var level = (v.min()! / 15).rounded(.up) * 15
            while level < v.max()! {
                if level >= 25 { var q: [P] = []; for i in 0..<4 { let a = v[i], b = v[(i + 1) % 4]; if (a < level) != (b < level) { q.append(c[i] + (c[(i + 1) % 4] - c[i]) * ((level - a) / (b - a))) } }; if q.count >= 2 { rings.append((q[0], q[1])) } }
                level += 15 }
        } }
    }

    // MARK: Ways through the town

    /// The best way through some places, on the streets and paths. `walk` is how much a path is liked: less than one is more.
    private func way(_ stops: [P], walk: Double, road: Double = 1.4) -> [P] {
        var used = Set<Int>(), line: [P] = [], going: [(edge: Int, from: Int)] = []
        let liked = nodes.indices.map { n in out[n].contains { edges[$0].kind == .path || edges[$0].kind == .arterial } }
        func far(_ n: Int, _ s: P) -> Double { (nodes[n] - s).long + (liked[n] ? 0 : 90) }
        let at = stops.map { s in nodes.indices.filter { joined[$0] }.min { far($0, s) < far($1, s) }! }
        for k in 1..<at.count {
            var cost = [Double](repeating: .infinity, count: nodes.count), by = [Int](repeating: -1, count: nodes.count), heap: [(Double, Int)] = [(0, at[k - 1])]; cost[at[k - 1]] = 0
            func push(_ x: (Double, Int)) { heap.append(x); var i = heap.count - 1; while i > 0, heap[(i - 1) / 2].0 > heap[i].0 { heap.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 } }
            func pop() -> (Double, Int) { let t = heap[0], l = heap.removeLast(); if !heap.isEmpty { heap[0] = l; var i = 0; while true { var m = i; for c in [2 * i + 1, 2 * i + 2] where c < heap.count && heap[c].0 < heap[m].0 { m = c }; if m == i { break }; heap.swapAt(i, m); i = m } }; return t }
            while !heap.isEmpty {
                let (c, n) = pop(); if n == at[k] { break }; if c > cost[n] { continue }
                for e in out[n] { let g = edges[e], m = g.a == n ? g.b : g.a, w = c + g.long * [road, 1.15, 1, walk][g.kind.rawValue] * (used.contains(e) ? 5 : 1) + 4; if w < cost[m] { cost[m] = w; by[m] = e; push((w, m)) } }
            }
            var n = at[k], back: [(edge: Int, from: Int)] = []
            while n != at[k - 1], by[n] >= 0 { let e = by[n], g = edges[e]; used.insert(e); n = g.b == n ? g.a : g.b; back.append((e, n)) }
            // Never out and back the same way: a turn on the spot takes both away.
            for b in back.reversed() { if going.last?.edge == b.edge { going.removeLast() } else { going.append(b) } }
        }
        for g in going { let e = edges[g.edge]; for q in e.a == g.from ? e.pts : e.pts.reversed() where line.isEmpty || (q - line.last!).long > 1.2 { line.append(q) } }
        return line
    }
    private func findRoutes(_ up: [P], _ down: [P]) {
        func some(_ l: [P]) -> [P] { stride(from: 6, to: l.count - 6, by: 9).map { l[$0] } }
        routes = [
            way([P(5030, 3140), P(5500, 3110), P(5950, 3000), P(6225, 3110), P(6420, 3305), P(6600, 3470), P(6860, 3280), P(7110, 3010), P(7700, 2690), P(8180, 2770), P(8220, 2970), P(7700, 2985), P(7360, 3180), P(7040, 3530), P(6730, 3760), P(6300, 4090), P(5800, 4330), P(5410, 4390), P(5430, 4240), P(5200, 4190), P(5060, 4200), P(4950, 4090), P(4760, 4050), P(4740, 3700), P(4870, 3300), P(4930, 3160)], walk: 0.45),
            way([P(5030, 3140), P(4500, 3120), P(3750, 2950), P(3150, 2520), P(2990, 2000), P(2640, 1700), P(2110, 1990), P(1900, 2480), P(2300, 2700), P(2900, 2960), P(3160, 3140), P(3800, 3290), P(4500, 3420), P(4850, 3430), P(4870, 3300), P(4930, 3160)], walk: 0.5, road: 0.9),
            way(stride(from: 0, to: trail.count, by: 9).map { trail[$0] } + [trail.last!], walk: 0.3),
            way([P(6545, 3452)] + some(up) + [P(1965, 4850)] + some(down) + [P(6630, 3480)], walk: 0.3),
            way([P(5060, 3420), P(4850, 3430), P(4740, 3700), P(4760, 4050), P(4530, 4150), P(4500, 4270), P(4600, 4380), P(4680, 4640), P(4960, 4430), P(5290, 4290), P(5290, 4230), P(5060, 4200), P(4950, 4090), P(5100, 4010), P(5300, 3950)], walk: 0.45)]
    }
}

// MARK: What the graphics card does

let shaders = """
#include <metal_stdlib>
using namespace metal;
struct Uni { float2 view, cam, mid; float scale, px, night, fine; };
struct Out { float4 pos [[position]]; float2 p; float2 q; float4 a [[flat]]; float4 b [[flat]]; };
static float4 put(float2 s, constant Uni& u) { return float4(s.x / u.view.x * 2 - 1, 1 - s.y / u.view.y * 2, 0, 1); }
static float2 onto(float2 w, constant Uni& u) { return (w - u.cam) / u.scale + u.mid; }
static float grain(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453) - 0.5; }
constexpr sampler soft(filter::linear, address::clamp_to_edge);

// The sea, deeper further out.
vertex Out seaV(uint i [[vertex_id]], constant Uni& u [[buffer(1)]]) {
    Out o; float2 s = float2(i & 1, i >> 1) * u.view; o.pos = put(s, u); o.p = (s - u.mid) * u.scale + u.cam; return o; }
fragment float4 seaF(Out o [[stage_in]], constant Uni& u [[buffer(1)]], constant float4* pal [[buffer(2)]], texture2d<float> f [[texture(0)]]) {
    float d = f.sample(soft, (o.p + 1600) / float2(14200, 13200)).r * 2000;
    float mouth = 1 - smoothstep(60.0, 260.0, length((o.p - float2(6602, 3215)) * float2(1, 0.8)));
    float3 c = mix(pal[5].rgb, pal[6].rgb, pow(smoothstep(0.0, 1500.0, d), 0.8));
    c = mix(pal[7].rgb, c, max(0.45 + 0.55 * smoothstep(8.0, 95.0, d), mouth));
    return float4(c + grain(o.pos.xy) / 300, 1); }

// Flat land of one colour, a little lighter and darker with the slope of the hills.
struct Mesh { packed_float2 p; float tone; };
vertex Out landV(uint i [[vertex_id]], device const Mesh* m [[buffer(0)]], constant Uni& u [[buffer(1)]]) {
    Out o; float2 w = m[i].p; o.pos = put(onto(w, u), u); o.p = w; o.a = float4(m[i].tone); return o; }
fragment float4 landF(Out o [[stage_in]], constant Uni& u [[buffer(1)]], constant float4* pal [[buffer(2)]], texture2d<float> f [[texture(0)]]) {
    float s = f.sample(soft, (o.p + 1600) / float2(14200, 13200)).g; float4 c = pal[int(o.a.x)];
    if (o.a.x != 5) c.rgb *= 1 + s * mix(0.5, 0.75, u.night);
    c.rgb += grain(o.pos.xy) / 300; return c; }

// Streets: a line of steady width with round ends.
struct Seg { packed_float2 a, b; float from; };
struct Pen { float half_, dash, gap, x; float4 color; };
vertex Out segV(uint i [[vertex_id]], uint n [[instance_id]], device const Seg* s [[buffer(0)]], constant Uni& u [[buffer(1)]], constant Pen& k [[buffer(3)]]) {
    float2 a = onto(s[n].a, u), b = onto(s[n].b, u), d = b - a; float l = max(length(d), 1e-4); d /= l; float r = k.half_ + 1 / u.px;
    float2 c = float2(i & 1, i >> 1), at = a + d * mix(-r, l + r, c.x) + float2(-d.y, d.x) * mix(-r, r, c.y);
    Out o; o.pos = put(at, u); o.q = float2(mix(-r, l + r, c.x), mix(-r, r, c.y)); o.a = float4(l, s[n].from, u.scale, u.px); return o; }
fragment float4 segF(Out o [[stage_in]], constant Pen& k [[buffer(3)]]) {
    float x = o.q.x - clamp(o.q.x, 0.0, o.a.x), d = length(float2(x, o.q.y)) - k.half_, c = saturate(0.5 - d * o.a.w);
    if (k.dash > 0) { float m = fmod(o.a.y + o.q.x * o.a.z, k.dash + k.gap), w = o.a.w / o.a.z; c *= saturate(0.5 + min(m, k.dash - m) * w) * (o.q.x < 0 || o.q.x > o.a.x ? 0 : 1); }
    c *= k.color.a; return float4(k.color.rgb * c, c); }

// Houses.
struct House { packed_float2 at, half_, way; float tone, x; };
struct Wall { float4 fill, edge; float grow, show, drop, x; };
vertex Out houseV(uint i [[vertex_id]], uint n [[instance_id]], device const House* h [[buffer(0)]], constant Uni& u [[buffer(1)]], constant Wall& w [[buffer(3)]]) {
    float2 c = float2(i & 1, i >> 1) * 2 - 1, g = float2(h[n].half_) / u.scale + w.grow, r = g + 1 / u.px, d = h[n].way, q = c * r, s = onto(h[n].at, u) + d * q.x + float2(-d.y, d.x) * q.y + w.drop;
    Out o; o.pos = put(s, u); o.q = q; o.a = float4(g, h[n].tone, u.px); return o; }
fragment float4 houseF(Out o [[stage_in]], constant Wall& w [[buffer(3)]]) {
    float2 e = abs(o.q) - o.a.xy; float c = saturate(0.5 - max(e.x, e.y) * o.a.w) * w.show;
    float3 f = mix(w.fill.rgb, w.edge.rgb, o.a.z * 0.22); return float4(f * c, c); }

// Trees: a round crown, lit from the upper left.
struct Tree { packed_float2 at; float r, tone; };
struct Leaf { float4 dark, light; float show, x, y, z; };
vertex Out treeV(uint i [[vertex_id]], uint n [[instance_id]], device const Tree* t [[buffer(0)]], constant Uni& u [[buffer(1)]]) {
    float2 c = float2(i & 1, i >> 1) * 2 - 1; float r = t[n].r / u.scale, g = r + 1 / u.px; Out o; o.pos = put(onto(t[n].at, u) + c * g, u); o.q = c * g; o.a = float4(r, t[n].tone, u.px, 0); return o; }
fragment float4 treeF(Out o [[stage_in]], constant Leaf& l [[buffer(3)]]) {
    float r = o.a.x, c = saturate(0.5 + (r - length(o.q)) * o.a.z) * l.show, k = smoothstep(r * 0.95, r * 0.25, length(o.q + r * 0.28));
    float3 f = mix(l.dark.rgb, l.light.rgb, k * 0.75 + o.a.y * 0.25); return float4(f * c, c); }

// Everything else, in the order it is given: boxes, shadows, letters, lines, pictures.
struct Item { float4 box, uv, color, how; };
vertex Out itemV(uint i [[vertex_id]], uint n [[instance_id]], device const Item* t [[buffer(0)]], constant Uni& u [[buffer(1)]]) {
    Item m = t[n]; int kind = int(m.how.w); float2 c = float2(i & 1, i >> 1), s; Out o; o.a = m.color; o.b = m.how; o.p = 0; float one = 1 / u.px;
    if (kind == 3) { float2 a = m.box.xy, b = m.box.zw, d = b - a; float l = max(length(d), 1e-4); d /= l; float r = m.how.x + m.how.y + one; o.q = float2(mix(-r, l + r, c.x), mix(-r, r, c.y)); s = a + d * o.q.x + float2(-d.y, d.x) * o.q.y; o.p = float2(l, u.px); }
    else if (kind == 4) { s = float2(mix(m.box.x, m.box.y, c.x), c.y > 0 ? m.box.z : mix(m.uv.x, m.uv.y, c.x)); o.q = 0; o.p = float2(0, u.px); }
    else if (kind == 2) { float2 q = (c * 2 - 1) * m.box.zw; float k = cos(m.how.z), z = sin(m.how.z); s = m.box.xy + float2(q.x * k - q.y * z, q.x * z + q.y * k); o.q = mix(m.uv.xy, m.uv.zw, c); }
    else { float r = kind == 1 ? m.how.y * 1.6 : one; o.q = (c * 2 - 1) * (m.box.zw + r); s = m.box.xy + o.q; o.p = m.box.zw; o.b.z = u.px; if (kind >= 6) { o.p = m.box.zw; } }
    o.pos = put(s, u); return o; }
static float boxed(float2 q, float2 h, float r) { r = min(r, min(h.x, h.y)); float2 e = abs(q) - h + r; return length(max(e, 0)) + min(max(e.x, e.y), 0.0) - r; }
fragment float4 itemF(Out o [[stage_in]], texture2d<float> ink [[texture(0)]], texture2d_array<float> small [[texture(1)]], texture2d<float> large [[texture(2)]]) {
    int kind = int(o.b.w); float4 c = o.a; float k = 1;
    if (kind == 2) k = ink.sample(soft, o.q / float2(ink.get_width(), ink.get_height())).r;
    else if (kind == 3) { float x = o.q.x - clamp(o.q.x, 0.0, o.p.x), d = length(float2(x, o.q.y)) - o.b.x; if (o.b.y > 0) { k = saturate(1 - d / o.b.y); k *= k; } else k = saturate(0.5 - d * o.p.y); }
    else if (kind == 4) k = 1;
    else { float d = boxed(o.q, o.p, o.b.x);
        if (kind == 0) k = saturate(0.5 - d * o.b.z);
        else if (kind == 1) { float t = saturate(0.5 - d / (2 * o.b.y * 1.5)); k = t * t * (3 - 2 * t); }
        else if (kind == 5) k = saturate(0.5 - (abs(d + o.b.y / 2) - o.b.y / 2) * o.b.z);
        else { k = saturate(0.5 - d * o.b.z); float2 v = o.q / o.p * 0.5 + 0.5;
            if (kind == 6) { int n = int(o.b.y); c.rgb = mix(small.sample(soft, v, n).rgb, small.sample(soft, v, n + 5).rgb, c.r); } else c.rgb = large.sample(soft, v).rgb; } }
    k *= c.a; return float4(c.rgb * k, k); }
"""

struct Uni { var view: F2, cam: F2, mid: F2, scale: Float, px: Float, night: Float, fine: Float }
struct Pen { var half: Float, dash: Float = 0, gap: Float = 0, x: Float = 0, color: F4 }
struct Wall { var fill: F4, edge: F4, grow: Float, show: Float, drop: Float, x: Float = 0 }
struct Leaf { var dark: F4, light: F4, show: Float, x: Float = 0, y: Float = 0, z: Float = 0 }
struct Item { var box: F4, uv = F4(), color: F4, how: F4 }

/// Where the map is looked at from: the place, metres to a point, and where on screen that place is.
struct Look {
    var cam: P, scale: Double, mid: P, size: P
    func at(_ w: P) -> P { (w - cam) / scale + mid }
    func world(_ s: P) -> P { (s - mid) * scale + cam }
}

// MARK: Colours, by day and by night

func rgb(_ c: Int) -> F4 { F4(Float(c >> 16 & 255) / 255, Float(c >> 8 & 255) / 255, Float(c & 255) / 255, 1) }
enum Tone: Int, CaseIterable { case land, town, park, wood, sand, water, deep, foam, green, yard, streetEdge, street, mainEdge, main, bigEdge, big, path, pathEdge, rail, railGap, house, houseEdge, houseDrop, tree, treeTop, ring, mole, bank, boat }
let DAY: [Int] = [0xE9EFDC, 0xF4F2ED, 0xC9E7B7, 0xB4DBA2, 0xF8ECC6, 0xA9D9EF, 0x7FC0E2, 0xC9EAF6, 0xCFEABF, 0xF2E9D8, 0xDEDAD1, 0xFFFFFF, 0xD6D1C6, 0xFFFFFF, 0xE7BE62, 0xFDE29A, 0xFFFFFF, 0x9CC587, 0xA7ABB3, 0xFFFFFF, 0xE6E1D8, 0xCFC8BB, 0xD9D3C7, 0x8FC57B, 0xAAD896, 0xA5CB90, 0xE4E0D8, 0x8CC6E3, 0xFFFFFF]
let NIGHT: [Int] = [0x1E2A2E, 0x232B38, 0x1D3B35, 0x1A352E, 0x4A4438, 0x16304A, 0x0C1C30, 0x1F4262, 0x20403A, 0x2B3040, 0x1B222D, 0x3A4659, 0x1B222D, 0x455268, 0x2A2620, 0x7D6A45, 0x4C6B62, 0x1B302C, 0x59627A, 0x232B38, 0x2D3747, 0x3D495C, 0x1A212C, 0x24493F, 0x2F5C4E, 0x2C5248, 0x3A4252, 0x234766, 0x8FA3BD]

// MARK: Letters

struct Face: Hashable {
    var size: Double, weight = NSFont.Weight.regular, even = false, slant = false
    func hash(into h: inout Hasher) { h.combine(size); h.combine(weight.rawValue); h.combine(even); h.combine(slant) }
    var font: NSFont {
        let f = even ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        return slant ? NSFont(descriptor: f.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? f : f
    }
}
struct Glyph { var uv: F4, half: F2, mid: F2 }        // where in the sheet, half its size, and its middle from the pen
struct Words { var list: [(font: Int, glyph: CGGlyph, x: Double, wide: Double)], wide: Double, stops: [Double] }

/// Every letter and sign that is used, drawn once at the size it is shown.
final class Sheet {
    static let side = 4096
    let texture: MTLTexture, px: Double
    private var x = 2, y = 2, tall = 0, known: [Int: Glyph] = [:], fonts: [CTFont] = [], lines: [String: [Face: Words]] = [:], signs: [String: Glyph] = [:]
    init(_ d: MTLDevice, _ px: Double) {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Sheet.side, height: Sheet.side, mipmapped: false); t.usage = .shaderRead; texture = d.makeTexture(descriptor: t)!; self.px = px
    }
    private func ink(_ w: Int, _ h: Int, colour: Bool = false, _ draw: (CGContext) -> Void) -> F4 {
        if x + w + 2 > Sheet.side { x = 2; y += tall + 2; tall = 0 }
        guard y + h + 2 < Sheet.side else { return F4() }
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        c.setShouldSmoothFonts(false); c.setFillColor(gray: 1, alpha: 1); c.setStrokeColor(gray: 1, alpha: 1)
        if colour { // A sign comes as a picture: what counts is how much of each point it covers.
            let k = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; draw(k)
            let from = k.data!.assumingMemoryBound(to: UInt8.self), to = c.data!.assumingMemoryBound(to: UInt8.self); for i in 0..<(w * h) { to[i] = from[i * 4 + 3] }
        } else { draw(c) }
        texture.replace(region: MTLRegionMake2D(x, y, w, h), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: w)
        let r = F4(Float(x), Float(y), Float(x + w), Float(y + h)); x += w + 2; tall = max(tall, h); return r
    }
    func words(_ s: String, _ f: Face) -> Words {
        if let w = lines[s]?[f] { return w }
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f.font])); var list: [(font: Int, glyph: CGGlyph, x: Double, wide: Double)] = []
        for r in CTLineGetGlyphRuns(l) as! [CTRun] {
            let n = CTRunGetGlyphCount(r), font = (CTRunGetAttributes(r) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n), a = [CGSize](repeating: .zero, count: n)
            CTRunGetGlyphs(r, CFRange(), &g); CTRunGetPositions(r, CFRange(), &p); CTRunGetAdvances(r, CFRange(), &a)
            let k = fonts.firstIndex { CFEqual($0, font) } ?? { fonts.append(font); return fonts.count - 1 }()
            for i in 0..<n { list.append((k, g[i], p[i].x, a[i].width)) }
        }
        var stops: [Double] = []; for i in 0...s.count { stops.append(CTLineGetOffsetForStringIndex(l, (String(s.prefix(i)) as NSString).length, nil)) }
        let w = Words(list: list, wide: CTLineGetTypographicBounds(l, nil, nil, nil), stops: stops)
        if lines.count > 4000 { lines.removeAll() }
        lines[s, default: [:]][f] = w; return w
    }
    /// `halo` is how far around the letter it reaches, for the light edge of a name on the map.
    func glyph(_ font: Int, _ g: CGGlyph, halo: Double = 0) -> Glyph {
        let key = Int(g) | font << 20 | Int(halo * 10) << 40; if let k = known[key] { return k }
        var id = g; let r = CTFontGetBoundingRectsForGlyphs(fonts[font], .default, &id, nil, 1), pad = halo + 1.5 / px
        guard r.width > 0 else { let e = Glyph(uv: F4(), half: F2(), mid: F2()); known[key] = e; return e }
        // On whole pixels, so that what is drawn upright is as sharp as the screen.
        let x0 = ((r.minX - pad) * px).rounded(.down), y0 = ((r.minY - pad) * px).rounded(.down), w = ((r.maxX + pad) * px).rounded(.up) - x0, h = ((r.maxY + pad) * px).rounded(.up) - y0
        let uv = ink(Int(w), Int(h)) { c in
            c.translateBy(x: -x0, y: -y0); c.scaleBy(x: px, y: px)
            if halo > 0, let path = CTFontCreatePathForGlyph(fonts[font], g, nil) { c.addPath(path); c.setLineWidth(halo * 2); c.setLineJoin(.round); c.drawPath(using: .fillStroke) } else { var o = CGPoint.zero; CTFontDrawGlyphs(fonts[font], &id, &o, 1, c) }
        }
        let k = Glyph(uv: uv, half: F2(Float(w / px / 2), Float(h / px / 2)), mid: F2(Float((x0 + w / 2) / px), Float(-(y0 + h / 2) / px))); known[key] = k; return k
    }
    func sign(_ name: String, _ size: Double, _ weight: NSFont.Weight) -> Glyph {
        let key = "\(name) \(size) \(weight.rawValue)"; if let k = signs[key] { return k }
        guard let i = (NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage(systemSymbolName: "circle", accessibilityDescription: nil))?.withSymbolConfiguration(.init(pointSize: size, weight: weight)) else { return Glyph(uv: F4(), half: F2(), mid: F2()) }
        let w = (i.size.width * px).rounded(.up) + 4, h = (i.size.height * px).rounded(.up) + 4
        let uv = ink(Int(w), Int(h), colour: true) { c in NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); i.draw(in: NSRect(x: 2, y: 2, width: i.size.width * px, height: i.size.height * px)); NSGraphicsContext.restoreGraphicsState() }
        let k = Glyph(uv: uv, half: F2(Float(w / px / 2), Float(h / px / 2)), mid: F2()); signs[key] = k; return k
    }
}

/// Collects what is to be drawn over the map, in points.
final class Desk {
    let sheet: Sheet
    var items: [Item] = [], glow: [Item] = [], fade: Float = 1, shift = P(0, 0)
    init(_ s: Sheet) { sheet = s }
    private func add(_ box: F4, _ uv: F4, _ c: F4, _ x: Float, _ y: Float, _ z: Float, _ kind: Float) { var c = c; c.w *= fade; guard c.w > 0.002 else { return }; items.append(Item(box: box, uv: uv, color: c, how: F4(x, y, z, kind))) }
    private func mid(_ r: CGRect) -> F4 { F4(Float(r.midX + shift.x), Float(r.midY + shift.y), Float(r.width / 2), Float(r.height / 2)) }
    func box(_ r: CGRect, _ radius: Double, _ c: F4) { add(mid(r), F4(), c, Float(radius), 0, 0, 0) }
    func shade(_ r: CGRect, _ radius: Double, _ soft: Double, _ c: F4, down: Double = 0) { add(mid(r.offsetBy(dx: 0, dy: down)), F4(), c, Float(radius + soft * 0.4), Float(soft), 0, 1) }
    func edge(_ r: CGRect, _ radius: Double, _ w: Double, _ c: F4) { add(mid(r), F4(), c, Float(radius), Float(w), 0, 5) }
    func disc(_ p: P, _ r: Double, _ c: F4) { box(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2), r, c) }
    func line(_ a: P, _ b: P, _ w: Double, _ c: F4) { let s = shift; add(F4(Float(a.x + s.x), Float(a.y + s.y), Float(b.x + s.x), Float(b.y + s.y)), F4(), c, Float(w / 2), 0, 0, 3) }
    func light(_ a: P, _ b: P, _ w: Double, _ soft: Double, _ c: F4) { let s = shift; glow.append(Item(box: F4(Float(a.x + s.x), Float(a.y + s.y), Float(b.x + s.x), Float(b.y + s.y)), color: c, how: F4(Float(w / 2), Float(soft), 0, 3))) }
    func slice(_ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double, _ foot: Double, _ c: F4) { let s = shift; add(F4(Float(x0 + s.x), Float(x1 + s.x), Float(foot + s.y), 0), F4(Float(y0 + s.y), Float(y1 + s.y), 0, 0), c, 0, 0, 0, 4) }
    func picture(_ r: CGRect, _ radius: Double, small n: Int?, _ night: Float) { add(mid(r), F4(), F4(night, 0, 0, 1), Float(radius), Float(n ?? 0), 0, n == nil ? 7 : 6) }
    func wide(_ s: String, _ f: Face) -> Double { sheet.words(s, f).wide }
    /// `side` is 0 to start at x, 1 to end there and 0.5 to stand in the middle of it.
    @discardableResult func text(_ s: String, _ f: Face, _ x: Double, _ y: Double, _ c: F4, side: Double = 0, halo: F4? = nil, reach: Double = 2) -> Double {
        let w = sheet.words(s, f), px = sheet.px, x0 = x + shift.x - w.wide * side, y0 = ((y + shift.y) * px).rounded() / px
        for pass in 0..<2 { if pass == 0, halo == nil { continue }
            for l in w.list { let g = sheet.glyph(l.font, l.glyph, halo: pass == 0 ? reach : 0); if g.half.x == 0 { continue }
                let at = halo == nil ? ((x0 + l.x) * px).rounded() / px : x0 + l.x; add(F4(Float(at) + g.mid.x, Float(y0) + g.mid.y, g.half.x, g.half.y), g.uv, pass == 0 ? halo! : c, 0, 0, 0, 2) } }
        return w.wide
    }
    func sign(_ n: String, _ size: Double, _ p: P, _ c: F4, _ weight: NSFont.Weight = .semibold) {
        let g = sheet.sign(n, size, weight), px = Float(sheet.px); func snap(_ v: Double, _ h: Float) -> Float { ((Float(v) - h) * px).rounded() / px + h }
        add(F4(snap(p.x + shift.x, g.half.x), snap(p.y + shift.y, g.half.y), g.half.x, g.half.y), g.uv, c, 0, 0, 0, 2) }
    func letter(_ g: Glyph, _ p: P, _ turn: Double, _ c: F4) {
        let k = Float(cos(turn)), z = Float(sin(turn)); add(F4(Float(p.x + shift.x) + g.mid.x * k - g.mid.y * z, Float(p.y + shift.y) + g.mid.x * z + g.mid.y * k, g.half.x, g.half.y), g.uv, c, 0, 0, Float(turn), 2) }
}

// MARK: The map

/// The town as shapes on the graphics card, made once. Drawing it from any place at any scale is then only a new place and scale.
final class Atlas {
    struct Run { let from: Int, count: Int }
    let device: MTLDevice, town: Town; private var field: MTLTexture!
    /// Many of one thing, by the square kilometre, so that only those in view are drawn.
    struct Lot { let buffer: MTLBuffer, count: Int; var parts: [(low: F2, high: F2, from: Int, count: Int)] = [] }
    private var pipes: [String: MTLRenderPipelineState] = [:], buffers: [String: Lot] = [:]
    init(_ d: MTLDevice, _ t: Town) {
        device = d; town = t
        let lib = try! d.makeLibrary(source: shaders, options: nil)
        func pipe(_ name: String, _ v: String, _ f: String, _ blend: MTLBlendOperation? = .add) {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: f); p.rasterSampleCount = 4
            let a = p.colorAttachments[0]!; a.pixelFormat = .bgra8Unorm
            if let b = blend { a.isBlendingEnabled = true; a.rgbBlendOperation = b; a.alphaBlendOperation = b; a.sourceRGBBlendFactor = .one; a.sourceAlphaBlendFactor = .one; a.destinationRGBBlendFactor = b == .add ? .oneMinusSourceAlpha : .one; a.destinationAlphaBlendFactor = b == .add ? .oneMinusSourceAlpha : .one }
            pipes[name] = try! d.makeRenderPipelineState(descriptor: p)
        }
        pipe("sea", "seaV", "seaF", nil); pipe("land", "landV", "landF", nil); pipe("seg", "segV", "segF"); pipe("house", "houseV", "houseF"); pipe("tree", "treeV", "treeF"); pipe("item", "itemV", "itemF"); pipe("glow", "itemV", "itemF", .max)

        // How far out to sea, and how the light falls on the hills, every forty metres.
        let w = 355, h = 330; var f = [Float16](repeating: 0, count: w * h * 2); let shore = stride(from: 0, to: t.coast.count, by: 2).map { t.coast[$0] }
        f.withUnsafeMutableBufferPointer { b in let b = b; DispatchQueue.concurrentPerform(iterations: h) { y in for x in 0..<w {
            let p = P((Double(x) + 0.5) * 40 - 1600, (Double(y) + 0.5) * 40 - 1600), n = near(shore, p), sea = n.way.cross(p - shore[max(n.at - 1, 0)]) < 0
            b[(y * w + x) * 2] = Float16(sea ? min(n.far / 2000, 1) : 0)
            let gx = t.height(p + P(30, 0)) - t.height(p - P(30, 0)), gy = t.height(p + P(0, 30)) - t.height(p - P(0, 30))
            b[(y * w + x) * 2 + 1] = Float16(max(min((gx + gy) / 60 * 0.55, 0.24), -0.24))
        } } }
        let k = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: w, height: h, mipmapped: false); field = d.makeTexture(descriptor: k)!
        field.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: f, bytesPerRow: w * 4)

        func keep(_ name: String, _ a: [Float], _ n: Int) { guard !a.isEmpty else { return }; buffers[name] = Lot(buffer: d.makeBuffer(bytes: a, length: a.count * 4, options: .storageModeShared)!, count: n) }
        /// `each` floats to a thing, the first two its place, and with `ends` the next two its other end.
        func lots(_ name: String, _ a: [Float], _ each: Int, ends: Bool = false) {
            var by: [Int: [Int]] = [:]; for i in 0..<(a.count / each) { by[Int((a[i * each] + 3000) / 1000) * 100 + Int((a[i * each + 1] + 3000) / 1000), default: []].append(i) }
            var out: [Float] = [], parts: [(low: F2, high: F2, from: Int, count: Int)] = []
            for k in by.keys.sorted() { var lo = F2(1e9, 1e9), hi = F2(-1e9, -1e9); let from = out.count / each
                for i in by[k]! { let v = a[(i * each)..<((i + 1) * each)], s = v.startIndex; out += v; let q = F2(v[s], v[s + 1]); lo = simd_min(lo, q); hi = simd_max(hi, q); if ends { let r = F2(v[s + 2], v[s + 3]); lo = simd_min(lo, r); hi = simd_max(hi, r) } }
                parts.append((lo - F2(60, 60), hi + F2(60, 60), from, by[k]!.count)) }
            keep(name, out, out.count / each); buffers[name]?.parts = parts
        }
        func mesh(_ name: String, _ list: [(Tone, [P])]) { var v: [Float] = []; for (c, tri) in list { for p in tri { v += [Float(p.x), Float(p.y), Float(c.rawValue)] } }; keep(name, v, v.count / 3) }
        let out = [P(12500, 11500), P(-1500, 11500)]
        mesh("land", [(.land, cut(t.coast + out))] + t.built.map { (.town, cut($0)) })
        mesh("green", t.greens.map { (.green, cut($0)) } + t.yards.map { (.yard, cut($0)) } + t.parks.map { (.park, cut($0)) } + t.woods.map { (.wood, cut($0)) } + [(.sand, cut(t.sand))])
        var flow: [P] = []; for i in 1..<t.river.count { let a = t.river[i - 1], b = t.river[i], u = (t.river[i] - t.river[max(i - 2, 0)]).unit.left * (t.breadth(i - 1) / 2), v = (t.river[min(i + 1, t.river.count - 1)] - a).unit.left * (t.breadth(i) / 2); flow += [a + u, a - u, b + v, b + v, a - u, b - v] }
        mesh("water", [(.water, flow)] + t.ponds.map { (.water, cut($0)) })
        func segs(_ name: String, _ lines: [[P]]) { var v: [Float] = []; for l in lines.map({ spare($0) }) where l.count > 1 { var far = 0.0; for i in 1..<l.count { v += [Float(l[i - 1].x), Float(l[i - 1].y), Float(l[i].x), Float(l[i].y), Float(far)]; far += (l[i] - l[i - 1]).long } }; lots(name, v, 5, ends: true) }
        for (n, k) in [("big", Kind.arterial), ("main", .main), ("street", .minor), ("path", .path)] { segs(n, t.streets.filter { $0.kind == k }.map { $0.pts }) }
        // Banks only where there is land beside them, and a bridge wherever a street is over the water.
        let inland = t.river.indices.filter { t.river[$0].y > 3255 }; let side = [1.0, -1.0].map { s in inland.map { i in t.river[i] + (t.river[min(i + 1, t.river.count - 1)] - t.river[max(i - 1, 0)]).unit.left * (s * t.breadth(i) / 2) } }
        segs("bank", side + t.ponds); let sea = near(t.coast, P(6602, 3215)).at; segs("coast", [Array(t.coast[..<(sea - 3)]), Array(t.coast[(sea + 4)...])]); segs("rail", [t.rail]); segs("ring", t.rings.map { [$0.0, $0.1] }); segs("mole", t.moles); segs("jetty", t.jetties); segs("boat", t.boats.map { [$0.0 - $0.1 * 5, $0.0 + $0.1 * 5] })
        var over: [[P]] = []; for s in t.streets where s.kind != .path { var run: [P] = []; for p in even(s.pts, 6) { let n = near(t.river, p); if n.far < t.breadth(n.at) / 2 + 9 { run.append(p) } else { if run.count > 3 { over.append(run) }; run = [] } } }
        segs("bridge", over)
        lots("house", t.houses.flatMap { h in [Float(h.at.x), Float(h.at.y), Float(h.half.x), Float(h.half.y), Float(h.way.x), Float(h.way.y), h.tone, 0] }, 8)
        lots("tree", t.trees.flatMap { r in [Float(r.at.x), Float(r.at.y), Float(r.r), r.tone] }, 4)
    }
    static func palette(_ night: Double) -> [F4] { zip(DAY, NIGHT).map { rgb($0) + (rgb($1) - rgb($0)) * Float(night) } }

    func draw(_ e: MTLRenderCommandEncoder, _ look: Look, _ px: Double, _ night: Double, plain: Bool = false) {
        var u = Uni(view: look.size.f, cam: look.cam.f, mid: look.mid.f, scale: Float(look.scale), px: Float(px), night: Float(night), fine: 0); let pal = Atlas.palette(night), s = look.scale
        func c(_ t: Tone) -> F4 { pal[t.rawValue] }
        e.setVertexBytes(&u, length: MemoryLayout<Uni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<Uni>.stride, index: 1); e.setFragmentBytes(pal, length: pal.count * 16, index: 2); e.setFragmentTexture(field, index: 0)
        e.setRenderPipelineState(pipes["sea"]!); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        func mesh(_ n: String) { guard let b = buffers[n] else { return }; e.setRenderPipelineState(pipes["land"]!); e.setVertexBuffer(b.buffer, offset: 0, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: b.count) }
        let low = look.world(P(0, 0)).f, high = look.world(look.size).f
        func each(_ b: Lot) { for p in b.parts where p.low.x < high.x && p.low.y < high.y && p.high.x > low.x && p.high.y > low.y { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: p.count, baseInstance: p.from) } }
        func line(_ n: String, _ wide: Double, _ t: Tone, _ alpha: Double = 1, dash: Double = 0, gap: Double = 0) {
            guard let b = buffers[n], alpha > 0.01 else { return }; var k = Pen(half: Float(wide / 2), dash: Float(dash), gap: Float(gap), color: c(t)); k.color.w = Float(alpha)
            e.setRenderPipelineState(pipes["seg"]!); e.setVertexBuffer(b.buffer, offset: 0, index: 0); e.setVertexBytes(&k, length: MemoryLayout<Pen>.stride, index: 3); e.setFragmentBytes(&k, length: MemoryLayout<Pen>.stride, index: 3); each(b)
        }
        // How wide things are, in points: their true width, and a little more the further away it is seen from.
        func wide(_ metres: Double, _ more: Double) -> Double { metres / s + more }
        if !plain { line("coast", 9 + 30 / s, .foam, 0.30); line("coast", 3 + 14 / s, .foam, 0.45) }
        mesh("land"); mesh("green")
        if plain { mesh("water"); line("main", 0.7, .street, 0.55); line("big", 1.5, .big); return }
        line("coast", 1, .bank, 0.55)
        line("ring", 0.55, .ring, ramp(11, 6, s) * 0.8)
        let close = ramp(7.6, 4.2, s)
        if let b = buffers["tree"] { var l = Leaf(dark: c(.tree), light: c(.treeTop), show: Float(0.5 + 0.5 * ramp(8, 3, s))); e.setRenderPipelineState(pipes["tree"]!); e.setVertexBuffer(b.buffer, offset: 0, index: 0); e.setFragmentBytes(&l, length: MemoryLayout<Leaf>.stride, index: 3); each(b) }
        mesh("water"); line("bank", 1, .bank, 0.8)
        for (n, w) in [("mole", 20.0), ("jetty", 7.0)] { line(n, wide(w, 1.6), .bank, 0.9); line(n, wide(w, 0.5), .mole) }
        line("boat", max(4.4 / s, 0.9), .boat, ramp(9, 5, s))
        if let b = buffers["house"], close > 0 {
            e.setRenderPipelineState(pipes["house"]!); e.setVertexBuffer(b.buffer, offset: 0, index: 0); let land = c(.town)
            func put(_ f: F4, _ g: F4, _ grow: Double, _ drop: Double) { let k = Float(close); var w = Wall(fill: land + (f - land) * k, edge: land + (g - land) * k, grow: Float(grow), show: 1, drop: Float(drop)); w.fill.w = 1
                e.setVertexBytes(&w, length: MemoryLayout<Wall>.stride, index: 3); e.setFragmentBytes(&w, length: MemoryLayout<Wall>.stride, index: 3); each(b) }
            if s < 2.6 { put(c(.houseDrop), c(.houseDrop), 0.3, 1.5 / max(s, 0.8)) }
            if s < 5 { put(c(.houseEdge), c(.houseEdge), 0.45 * ramp(5, 3.4, s), 0) }
            put(c(.house), c(.houseEdge), 0, 0)
        }
        let path = wide(3.2, 0.8), small = wide(8.5, 0.75), mid = wide(12.5, 1.3), big = wide(17, 2.1), rim = 1.1 + 0.4 * ramp(4, 1.5, s)
        line("path", path + 1.3, .pathEdge, 0.65 * ramp(12, 6, s)); line("path", path, .path, ramp(14, 8, s))
        line("rail", wide(5, 1.5), .rail); line("rail", wide(5, 1.5) - 1.1, .railGap, 1, dash: 34, gap: 34)
        line("bridge", big + 5, .bank, 0.8); line("bridge", big + 3.4, .mole)
        line("street", small + rim, .streetEdge, 0.9 * ramp(11, 5, s)); line("main", mid + rim, .mainEdge)
        line("street", small, .street, 0.55 + 0.45 * ramp(11, 6, s)); line("big", big + rim + 0.2, .bigEdge); line("main", mid, .main); line("big", big, .big)
    }
    func draw(_ e: MTLRenderCommandEncoder, _ list: [Item], _ look: P, _ px: Double, glow: Bool = false, _ buffer: MTLBuffer, _ at: Int, _ pictures: [MTLTexture?]) {
        guard !list.isEmpty else { return }
        var u = Uni(view: look.f, cam: F2(), mid: F2(), scale: 1, px: Float(px), night: 0, fine: 0); e.setVertexBytes(&u, length: MemoryLayout<Uni>.stride, index: 1)
        list.withUnsafeBytes { buffer.contents().advanced(by: at).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        e.setRenderPipelineState(pipes[glow ? "glow" : "item"]!); e.setVertexBuffer(buffer, offset: at, index: 0); for (i, t) in pictures.enumerated() { e.setFragmentTexture(t, index: i) }
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: list.count)
    }
}

// MARK: Names on the map

/// A name keeps its size while the map grows and shrinks under it. For each one it is worked out beforehand from how far
/// out it can be seen without touching a more important one, so names never overlap and none ever jumps.
final class Name {
    enum Look { case town, quarter, park, water, street, big }
    let text: String, look: Look, face: Face, at: P, path: Track?, along: Double, pin: Pin?
    var first = 0.0, shown = 0.0, near = 0.0     // seen from this many metres to a point and closer, and not closer than `near`
    init(_ t: String, _ l: Look, _ f: Face, _ p: P, path: Track? = nil, along: Double = 0, pin: Pin? = nil) { text = t; look = l; face = f; at = p; self.path = path; self.along = along; self.pin = pin }
}
final class Names {
    static let buttons = Place.sky.union(Place.share).insetBy(dx: -8, dy: -8), zoom = Place.more.union(Place.less).insetBy(dx: -8, dy: -8)
    var list: [Name] = []; let desk: Desk
    private var middles: [ObjectIdentifier: [Double]] = [:]
    init(_ t: Town, _ d: Desk) {
        desk = d
        var ask: [(Name, Double, Double)] = []      // and the furthest and nearest it is wanted from
        ask.append((Name("Port Elling", .town, Face(size: 21, weight: .semibold), P(5560, 3560)), 14, 6.9))
        for p in t.pins { ask.append((Name(p.name, .street, Face(size: 11.5, weight: .semibold), p.at, pin: p), p.first, 0)) }
        for (n, x, y) in [("Elling Bay", 5620.0, 2570.0), ("Gannet Sound", 9300, 2150), ("West Reach", 900, 2300)] { ask.append((Name(n, .water, Face(size: 17, weight: .medium, slant: true), P(x, y)), 14, 0)) }
        ask.append((Name("Town Beach", .water, Face(size: 12, weight: .medium, slant: true), P(4300, 2960)), 5.5, 0))
        for (n, x, y) in [("Old Harbour", 5960.0, 3480.0), ("Strandside", 4350, 3240), ("Westgate", 3080, 4350), ("Eastcliff", 8020, 3420), ("Southbank", 5850, 5000), ("Kiln Green", 6350, 7420), ("Millbrook", 1250, 5480), ("Saltings", 700, 3500), ("Fairhaven", 10450, 3480), ("Priory", 7950, 4760), ("Tidemills", 7060, 4720), ("Weirfield", 3900, 4560)] { ask.append((Name(n, .quarter, Face(size: 14, weight: .semibold), P(x, y)), 11, 2.2)) }
        for (n, x, y, s) in [("Hollin Hill", 4340.0, 6720.0, 12.0), ("Orchard Park", 4640, 4430, 7.5), ("Lighthouse Point", 2650, 2290, 10), ("East Cliff", 8230, 2960, 7), ("Long Meadow", 4300, 5120, 7), ("Priory Fields", 7040, 5600, 7), ("Saltmarsh reserve", 9750, 3010, 9), ("Orchard pond", 4770, 4210, 2.6), ("Hollin Water", 4700, 5940, 7)] { ask.append((Name(n, n == "Orchard pond" || n == "Hollin Water" ? .water : .park, Face(size: 12.5, weight: .medium, slant: n == "Orchard pond" || n == "Hollin Water"), P(x, y)), s, 0)) }
        let river = Track(t.river.reversed()); for d in stride(from: 1500.0, to: river.long - 700, by: 1300) { ask.append((Name("River Wend", .water, Face(size: 13, weight: .medium, slant: true), river.point(d), path: river, along: d), 9, 0)) }
        for (k, far, gap) in [(Kind.arterial, 9.5, 420.0), (.main, 6.4, 330), (.minor, 3.1, 260)] {
            for s in t.streets where s.kind == k && !s.name.isEmpty { let p = Track(s.pts), n = max(Int(p.long / gap), 1); for i in 0..<n { let d = p.long * (Double(i) + 0.5) / Double(n); ask.append((Name(s.name, k == .arterial ? .big : .street, Face(size: k == .arterial ? 11.5 : 10.5, weight: .medium), p.point(d), path: p, along: d), far, 0)) } }
        }
        let ladder = (0..<28).map { pow(1.1, Double($0)) }        // metres to a point, from close to far
        // At every scale a name is set down, if there is room, in the order of how much it matters.
        var taken = ladder.map { _ in Bins<(CGRect, String)>(300) }; _ = taken.count
        for (n, far, near) in ask {
            var first = 0.0
            for (i, s) in ladder.enumerated() where s <= far && s * 1.1 > near {
                guard let boxes = boxes(n, s) else { break }
                let clash = boxes.contains { b in taken[i].any(P(b.minX, b.minY) * s, P(b.maxX, b.maxY) * s) { $0.0.intersects(b) } }
                let twin = n.path != nil && taken[i].any(n.at - P(430, 430) * s, n.at + P(430, 430) * s) { $0.1 == n.text && hypot($0.0.midX * s - n.at.x, $0.0.midY * s - n.at.y) < 430 * s }
                if clash || twin { break }
                first = s
            }
            guard first > 0 else { continue }
            n.first = min(first * 1.08, far); n.near = near; list.append(n)
            for (i, s) in ladder.enumerated() where s <= first * 1.001 && s * 1.1 > near { for b in boxes(n, s) ?? [] { taken[i].add((b, n.text), P(b.minX, b.minY) * s, P(b.maxX, b.maxY) * s) } }
        }
        taken = []
    }
    /// The room a name takes at a scale, in points from the corner of the world, or nothing if it doesn't fit there.
    private func boxes(_ n: Name, _ s: Double) -> [CGRect]? {
        let w = desk.wide(n.text, n.face), h = n.face.size * 1.25, o = n.at / s
        if let p = n.pin { _ = p; return [CGRect(x: o.x - 13, y: o.y - 13, width: 26, height: 26), CGRect(x: o.x + 10, y: o.y - h / 2 - 2, width: w + 12, height: h + 4)] }
        guard let t = n.path else { return [CGRect(x: o.x - w / 2 - 5, y: o.y - h / 2 - 2, width: w + 10, height: h + 4)] }
        let a = n.along - w * s / 2, b = n.along + w * s / 2; guard a > 4 * s, b < t.long - 4 * s else { return nil }
        let whole = (t.point(b) - t.point(a)).unit; var out: [CGRect] = []; let k = max(Int(w / 14), 2)
        for i in 0...k { let d = mix(a, b, Double(i) / Double(k)), p = t.point(d) / s, v = (t.point(d + 7 * s) - t.point(d - 7 * s)).unit; if abs(v.cross(whole)) > 0.38 || v.dot(whole) < 0 { return nil }; out.append(CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)) }
        return out
    }
    /// `busy` says whether something more important lies on a place on screen.
    func draw(_ look: Look, _ night: Double, _ dt: Double, _ busy: (CGRect) -> Bool) {
        let s = look.scale, k = Float(night); func c(_ a: Int, _ b: Int) -> F4 { rgb(a) + (rgb(b) - rgb(a)) * k }
        var halo = c(0xFFFFFF, 0x1B2330), wet = c(0xBFE5F5, 0x16304A); halo.w = 0.86; wet.w = 0.45
        let low = look.world(P(SIDE - 160, -60)), high = look.world(P(WIDE + 160, HIGH + 60)), origin = look.at(P(0, 0))
        for n in list {
            guard n.at.x > low.x, n.at.y > low.y, n.at.x < high.x, n.at.y < high.y else { n.shown = dt > 0 ? 0 : n.shown; continue }
            var want = n.first >= s * 0.999 && s > n.near ? 1.0 : 0
            if want > 0, let b = boxes(n, s) { let r = b.map { $0.offsetBy(dx: origin.x, dy: origin.y) }, room = CGRect(x: SIDE + 6, y: 6, width: WIDE - SIDE - 12, height: Place.panel.minY - 10)
                // A name is there whole or not at all: not cut by the window, the panel or the buttons.
                if r.contains(where: { !room.contains($0) || $0.intersects(Names.buttons) || $0.intersects(Names.zoom) }) || (n.pin == nil ? r : [r[1]]).contains(where: busy) { want = 0 } } else { want = 0 }
            if n.shown == 0, want == 0 { continue }
            n.shown += (want - n.shown) * (1 - exp(-dt * 11)); if want == 0, n.shown < 0.01 { n.shown = 0; continue }; if want == 1, n.shown > 0.99 { n.shown = 1 }
            desk.fade = Float(n.shown); let p = look.at(n.at), size = n.face.size
            let tone: F4
            switch n.look { case .town: tone = c(0x2B2F36, 0xE8ECF3); case .quarter: tone = c(0x5A6070, 0xAAB5C7); case .park: tone = c(0x3C7A45, 0x7DB38E); case .water: tone = c(0x3D7FA8, 0x6E9FCB); case .big: tone = c(0x6B5A2C, 0xD8C9A4); case .street: tone = c(0x666B75, 0xA3AEC0) }
            if let q = n.pin {
                let own = c(q.day, q.night)
                desk.disc(p + P(0, 1), 11.5, F4(0, 0, 0, 0.16)); desk.disc(p, 11, c(0xFFFFFF, 0x1B2330)); desk.disc(p, 9.6, own); desk.sign(q.icon, 9.5, p, c(0xFFFFFF, 0x1B2330))
                desk.text(n.text, n.face, p.x + 15, p.y + size * 0.36, c(q.day, q.night) * F4(0.86 + 0.14 * k, 0.86 + 0.14 * k, 0.86 + 0.14 * k, 1), halo: halo)
            } else if let t = n.path {
                let w = desk.sheet.words(n.text, n.face), turn = (t.point(n.along + 20) - t.point(n.along - 20)).x < 0 ? -1.0 : 1.0
                for pass in 0..<2 { for l in w.list {
                    let d = n.along + turn * (l.x + l.wide / 2 - w.wide / 2) * s, v = (t.point(d + 9 * s) - t.point(d - 9 * s)).unit * turn, q = look.at((t.point(d + 3 * s) + t.point(d - 3 * s)) / 2) + v.left * (size * 0.35) - v * (l.wide / 2)
                    let g = desk.sheet.glyph(l.font, l.glyph, halo: pass == 0 ? 1.8 : 0); if g.half.x > 0 { desk.letter(g, q, atan2(v.y, v.x), pass == 0 ? (n.look == .water ? wet : halo) : tone) } } }
            } else { desk.text(n.text, n.face, p.x, p.y + size * 0.35, tone, side: 0.5, halo: n.look == .water ? wet : halo, reach: n.look == .town ? 2.6 : 2) }
        }
        desk.fade = 1
    }
}

// MARK: The activities

struct Activity {
    let label: String, when: String, sport: String, icon: String, ride: Bool, seconds: Double, track: Track
    var name: String
    let heights: [Double], paces: [Double], climb: Double       // both at even steps along the way
    static let steps = 240
    var km: Double { track.long / 1000 }
    var speed: Double { ride ? track.long / seconds * 3.6 : seconds / km }
    init(_ n: String, _ w: String, _ s: String, _ i: String, ride: Bool = false, pace: Double, _ line: [P], _ town: Town) {
        label = n; name = n; when = w; sport = s; icon = i; self.ride = ride; track = Track(line); let t = track, m = Activity.steps
        var h = (0...m).map { town.height(t.point(t.long * Double($0) / Double(m))) }; for _ in 0..<4 { let o = h; for i in 1..<m { h[i] = (o[i - 1] + o[i] * 2 + o[i + 1]) / 4 } }; heights = h
        let step = t.long / Double(m); paces = (0...m).map { i in let g = (h[min(i + 3, m)] - h[max(i - 3, 0)]) / (6 * step), u = Double(i) / Double(m); return pace * (1 + min(max(g * (g > 0 ? 3.4 : 1.6), -0.16), 0.5) + 0.025 * sin(u * 31) + 0.02 * sin(u * 13 + 1)) }
        seconds = (paces.reduce(0, +) / Double(m + 1) * t.long / 1000).rounded()
        var c = 0.0; for i in 1...m { c += max(h[i] - h[i - 1], 0) }; climb = c
    }
    static func at(_ a: [Double], _ u: Double) -> Double { let x = min(max(u, 0), 1) * Double(a.count - 1), i = min(Int(x), a.count - 2); return mix(a[i], a[i + 1], x - Double(i)) }
}
func clock(_ s: Double, hours: Bool = true) -> String { let n = Int(s.rounded()); return n >= 3600 && hours ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60) }

/// Goes to where it is told as fast as it can without going past.
struct Glide {
    var now: Double, to: Double, quick: Double, speed = 0.0
    init(_ v: Double, _ q: Double) { now = v; to = v; quick = q }
    // Worked out exactly, so that it is steady however quick it is.
    mutating func step(_ dt: Double) { let e = now - to, c = (speed + quick * e) * dt, d = exp(-quick * dt); now = to + (e + c) * d; speed = (speed - quick * c) * d; if abs(to - now) < 1e-5, abs(speed) < 1e-4 { now = to; speed = 0 } }
    var still: Bool { now == to && speed == 0 }
}
/// The same, and slow to start as well.
struct Sail {
    var lead: Glide, now: Glide
    init(_ v: Double, _ q: Double) { lead = Glide(v, q); now = Glide(v, q) }
    var to: Double { get { lead.to } set { lead.to = newValue } }
    mutating func step(_ dt: Double) { lead.step(dt); now.to = lead.now; now.step(dt) }
    mutating func jump(_ v: Double) { lead = Glide(v, lead.quick); now = Glide(v, now.quick) }
    var still: Bool { lead.still && now.still }
}

enum Place {
    static let segment = CGRect(x: 16, y: 88, width: 288, height: 32), row = 92.0, rows = 134.0
    static func part(_ i: Int) -> CGRect { CGRect(x: 18 + Double(i) * 94.667, y: 90, width: 94.667, height: 28) }
    static let panel = CGRect(x: 336, y: 464, width: 768, height: 240), field = CGRect(x: 350, y: 477, width: 400, height: 36), chart = CGRect(x: 360, y: 592, width: 684, height: 82)
    static let share = CGRect(x: 1012, y: 16, width: 92, height: 36), sky = CGRect(x: 856, y: 16, width: 144, height: 36), more = CGRect(x: 1066, y: 64, width: 38, height: 38), less = CGRect(x: 1066, y: 102, width: 38, height: 38)
    static func mode(_ i: Int) -> CGRect { CGRect(x: 858 + Double(i) * 70, y: 18, width: 70, height: 32) }
    static let card = CGRect(x: 534, y: 128, width: 372, height: 410), window = CGRect(x: 546, y: 140, width: 348, height: 212)
    static let open = CGRect(x: 366, y: 64, width: 684, height: 372)        // the part of the map nothing lies over
}
enum Thing: Equatable { case row(Int), part(Int), field, chart, map, night, more, less, share, ground, card, bar, side }

final class Longway {
    let device: MTLDevice, queue: MTLCommandQueue, town: Town, atlas: Atlas, desk: Desk, names: Names, px: Double
    var list: [Activity], chosen = 0, filter = 0, now = 0.0
    private var smooth: MTLTexture?, thumbs: MTLTexture!, picture: MTLTexture!, stacks: [MTLBuffer] = [], turn = 0
    // Where the map is, and everything else that moves.
    private var east = Sail(5000, 6.4), south = Sail(3600, 6.4), scale = Sail(log(6), 6.4)
    private var began = -9.0, before: (Int, Double)?, dim = 0.0, dark = 0.0, wasStill = false
    var isNight = false, shared = false
    var pos = Glide(0, 80), scrub = Glide(0, 9), side = P(0, 0), bubble = [Glide(0, 9), Glide(-1, 9)]
    private var segment = Glide(0, 16), mode = Glide(0, 16), card = Glide(0, 8.5), tick = -9.0, rows: [Glide], seen: [Glide], pick: [Glide]
    private var figures: [Double] = [0, 0, 0, 0], from: [Double] = [0, 0, 0, 0], profile: [Double], old: [Double]
    var hover: Thing?, held: Thing?, glow: [String: Double] = [:]
    var typing = false, caret = 0, anchor = 0, typed = 0.0
    var changed = true

    init(_ px: Double) {
        self.px = px; device = MTLCreateSystemDefaultDevice()!; queue = device.makeCommandQueue()!; town = Town(); atlas = Atlas(device, town); desk = Desk(Sheet(device, px)); names = Names(town, desk); let t = town
        list = [Activity("Harbour loop", "Yesterday, 7:12", "Run", "figure.run", pace: 322, t.routes[0], t), Activity("Lighthouse and back", "Tuesday, 18:05", "Run", "figure.run", pace: 336, t.routes[1], t), Activity("Sunday hills", "Sunday, 9:05", "Ride", "figure.outdoor.cycle", ride: true, pace: 212, t.routes[2], t),
                Activity("River ride", "Saturday, 10:20", "Ride", "figure.outdoor.cycle", ride: true, pace: 158, t.routes[3], t), Activity("Evening walk", "Friday, 19:40", "Walk", "figure.walk", pace: 684, t.routes[4], t)]
        rows = (0..<5).map { Glide(Double($0), 13) }; seen = (0..<5).map { _ in Glide(1, 13) }; pick = (0..<5).map { Glide($0 == 0 ? 1 : 0, 18) }; profile = []; old = []
        profile = shape(0); old = profile; figures = numbers(0); from = figures
        for _ in 0..<3 { stacks.append(device.makeBuffer(length: 3 << 20, options: .storageModeShared)!) }
        let l = fit(0); east.jump(l.cam.x); south.jump(l.cam.y); scale.jump(log(l.scale)); makePictures()
    }

    // MARK: What it can do

    var active: Activity { list[chosen] }
    func shows(_ i: Int) -> Bool { filter == 0 || (filter == 1 ? list[i].sport == "Run" : list[i].ride) }
    private func numbers(_ i: Int) -> [Double] { [list[i].km, list[i].seconds, list[i].speed, list[i].climb] }
    private func shape(_ i: Int) -> [Double] { let h = list[i].heights, a = h.min()!, b = max(h.max()!, a + 28); return h.map { ($0 - a) / (b - a) } }
    private static var middle: P { P(Place.open.midX, Place.open.midY) }
    /// The whole route, in the open part of the map.
    private func fit(_ i: Int) -> Look { look(i, Place.open.insetBy(dx: 14, dy: 12), P(WIDE, HIGH)) }
    private func look(_ i: Int, _ r: CGRect, _ size: P) -> Look {
        let p = list[i].track.pts, x = p.map { $0.x }, y = p.map { $0.y }, a = P(x.min()!, y.min()!), b = P(x.max()!, y.max()!)
        return Look(cam: (a + b) / 2, scale: max((b.x - a.x) / r.width, (b.y - a.y) / r.height), mid: P(r.midX, r.midY), size: size)
    }
    var view: Look { Look(cam: P(east.now.now, south.now.now), scale: exp(scale.now.now), mid: Longway.middle, size: P(WIDE, HIGH)) }
    private func go(_ c: P, _ s: Double) {
        let k = min(max(s, 1), 11), a = P((SIDE - Longway.middle.x) * k, -Longway.middle.y * k), b = P((WIDE - Longway.middle.x) * k, (HIGH - Longway.middle.y) * k)
        east.to = min(max(c.x, -1100 - a.x), 12100 - b.x); south.to = min(max(c.y, -1200 - a.y), 10400 - b.y); scale.to = log(k); changed = true
    }
    func choose(_ i: Int) {
        close(); changed = true; guard i != chosen else { let l = fit(i); go(l.cam, l.scale); return }
        before = (chosen, now); pick[chosen].to = 0; chosen = i; pick[i].to = 1; typing = false; began = now; from = figures; old = profile; pos.to = 0; scrub.to = 0
        if list[i].ride != list[before!.0].ride { from[2] = list[i].speed * 0.6 }
        let l = fit(i); go(l.cam, l.scale)
    }
    func sift(_ f: Int) {
        filter = f; segment.to = Double(f); changed = true; var n = 0.0
        for i in list.indices { if shows(i) { if seen[i].to == 0, seen[i].now < 0.05 { rows[i] = Glide(n, 13) }; rows[i].to = n; n += 1; seen[i].to = 1 } else { seen[i].to = 0 } }
        if !shows(chosen), let i = list.indices.first(where: shows) { choose(i) }
    }
    func paint(night: Bool) { isNight = night; mode.to = night ? 1 : 0; changed = true }
    func share() { typing = false; guard card.to == 0 else { return }; shared = true; card.to = 1; tick = now; changed = true; drawPicture() }
    func close() { if shared { shared = false; card.to = 0; changed = true } }
    func zoom(_ by: Double) { let s = exp(scale.to) / pow(1.65, by); go(scrub.to > 0 ? active.track.point(pos.to * active.track.long) : P(east.to, south.to), s) }
    func pan(_ d: P) { go(P(east.to, south.to) - d * exp(scale.to), exp(scale.to)) }
    func pinch(_ by: Double, _ at: P) { let s = exp(scale.to), k = min(max(s / by, 1), 11), w = P(east.to, south.to) + (at - Longway.middle) * s; go(w - (at - Longway.middle) * k, k) }
    func slide(_ u: Double) { pos.to = min(max(u, 0), 1); if scrub.to == 0 { scrub.to = 1; aim(true) }; changed = true }
    func rename(_ s: String) { list[chosen].name = s; typed = now; changed = true }
    func edit() { typing = true; anchor = 0; caret = active.name.count; typed = now; changed = true }
    /// On which side of the dot its bubble stands: above and to the right, unless it would leave the map there.
    private func aim(_ first: Bool = false) {
        let d = view.at(active.track.point(pos.now * active.track.long)), x: Double = d.x > 900 ? -1 : d.x < 760 ? 1 : bubble[0].to == 0 ? 1 : bubble[0].to, y: Double = d.y < 150 ? 1 : d.y > 190 ? -1 : bubble[1].to
        if first, scrub.now < 0.05 { bubble = [Glide(x, 9), Glide(y, 9)] } else { bubble[0].to = x; bubble[1].to = y }
    }

    // MARK: Time

    /// One sixtieth of a second. `false` when nothing moved, and the picture is still the last one.
    func step() -> Bool {
        let dt = 1.0 / 60; now += dt; var moving = changed; changed = false
        func run(_ g: inout Glide) { if !g.still { g.step(dt); moving = true } }
        if !(east.still && south.still && scale.still) { east.step(dt); south.step(dt); scale.step(dt); moving = true }
        run(&pos); run(&scrub); run(&bubble[0]); run(&bubble[1]); run(&segment); run(&mode); run(&card); for i in 0..<5 { run(&rows[i]); run(&seen[i]); run(&pick[i]) }
        let want = isNight ? 1.0 : 0; if dim != want { dim = want > dim ? min(dim + dt / 0.7, 1) : max(dim - dt / 0.7, 0); dark = ease(dim); moving = true; if card.now > 0.01 { drawPicture() } }
        let t = now - began, k = ease((t - 0.1) / 1.25), goal = numbers(chosen); if t < 2.6 { moving = true; for i in 0..<4 { figures[i] = mix(from[i], goal[i], 1 - pow(1 - min(max((t - 0.1) / 1.3, 0), 1), 3)) }; let s = shape(chosen); for i in s.indices { profile[i] = mix(old[i], s[i], k) } }
        if now - tick < 1.4 || typing { moving = true }
        var over: [(String, Bool)] = [("more", hover == .more), ("less", hover == .less), ("share", hover == .share), ("chart", hover == .chart || held == .chart), ("map", hover == .map), ("night", hover == .night), ("field", hover == .field && !typing)]; for i in 0..<5 { over.append(("row\(i)", hover == .row(i))) }
        for (n, on) in over { let w = on ? 1.0 : 0, g = glow[n] ?? 0; if g != w { glow[n] = abs(w - g) < 0.01 ? w : g + (w - g) * 0.22; moving = true } }
        // The map goes along when the dot comes near its edge.
        if scrub.to > 0, !pos.still || held == .chart {
            let s = exp(scale.to), d = (active.track.point(pos.now * active.track.long) - P(east.to, south.to)) / s + Longway.middle, r = Place.open.insetBy(dx: 60, dy: 46); var by = P(0, 0)
            if d.x < r.minX { by.x = d.x - r.minX } else if d.x > r.maxX { by.x = d.x - r.maxX }; if d.y < r.minY { by.y = d.y - r.minY } else if d.y > r.maxY { by.y = d.y - r.maxY }
            if by.long > 0.5 { go(P(east.to, south.to) + by * s, s) }; aim()
        }
        if moving { wasStill = false } else if !wasStill { wasStill = true; moving = true }
        return moving || names.list.contains { $0.shown > 0 && $0.shown < 1 }
    }

    // MARK: Drawing

    private func hue(_ day: Int, _ night: Int, _ a: Double = 1) -> F4 { var c = rgb(day) + (rgb(night) - rgb(day)) * Float(dark); c.w = Float(a); return c }
    private var red: F4 { hue(0xE0283C, 0xFF4659) }
    private var ink: F4 { hue(0x1B1D21, 0xF2F4F7) }
    private var soft: F4 { hue(0x6C717A, 0x9BA3B0) }
    private var paper: F4 { hue(0xFFFFFF, 0x1C2028) }
    private var well: F4 { hue(0xEFEFEE, 0x2A2F39) }
    private var hair: F4 { hue(0xE6E6E4, 0x2F3540) }

    /// A route: its white edge, the red line, and what of it is covered brighter than the rest.
    private func route(_ i: Int, _ l: Look, wide: Double, upTo: Double = 1, covered: Double? = nil, pale: Double = 0, marks: Double = 0, size: Double = 1, close: Double = 1, rim: Double = 2) {
        let t = list[i].track, end = t.long * min(upTo, 1); guard end > 1, close > 0.02 else { return }
        var dots: [P] = [l.at(t.pts[0])], at: [Double] = [0]; for k in 1..<t.pts.count { if t.at[k] >= end { break }; let q = l.at(t.pts[k]); if (q - dots.last!).long > 0.8 { dots.append(q); at.append(t.at[k]) } }; dots.append(l.at(t.point(end))); at.append(end)
        // The corners a little rounder than the streets have them, as a person goes.
        if dots.count > 4 { let o = dots; for k in 1..<(dots.count - 1) where at[k] > 6 && at[k] < end - 6 { let m = (o[k - 1] + o[k] * 2 + o[k + 1]) / 4; dots[k] = m } }
        let w = wide * close, a = red; var rest = hue(0xF3A3AB, 0x9A4350); rest = a + (rest - a) * Float(pale); rest.w = 1
        if dark > 0.01, size == 1 { for k in 1..<dots.count { desk.light(dots[k - 1], dots[k], w, 13, F4(0.62, 0.10, 0.17, Float(dark) * 0.8 * Float(close))) } }
        for k in 1..<dots.count { desk.line(dots[k - 1], dots[k], w + rim * 2 * close, hue(0xFFFFFF, 0x161B25)) }
        for k in 1..<dots.count { desk.line(dots[k - 1], dots[k], w, rest) }
        if pale > 0.01, let c = covered { let e = t.long * c; for k in 1..<dots.count where at[k - 1] < e { desk.line(dots[k - 1], at[k] <= e ? dots[k] : l.at(t.point(e)), w, a) } }
        guard marks > 0 else { return }
        // Each kilometre, or every other one when there is no room.
        let gap = 1000 / l.scale, by = gap < 34 ? 5 : gap < 60 ? 2 : 1; var n = by
        while Double(n) * 1000 < t.long - 250 { let d = Double(n) * 1000, k = ease((end - d) / 320) * marks; if k > 0.02 { let p = l.at(t.point(d)), r = 8.6 * k * (0.6 + 0.4 * size); desk.disc(p + P(0, 0.8), r + 0.9, F4(0, 0, 0, 0.14)); desk.disc(p, r, hue(0xFFFFFF, 0x1C2028)); desk.edge(CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r), r, 1.4, a); if k > 0.5 { let f = desk.fade; desk.fade = f * Float((k - 0.5) * 2); desk.text("\(n)", Face(size: 9.5, weight: .bold, even: true), p.x, p.y + 3.4, ink, side: 0.5); desk.fade = f } }; n += by }
        ends(l.at(t.pts[0]), l.at(t.pts.last!), ease(end / 200) * marks, ease((upTo - 0.985) / 0.015) * marks)
    }
    private func ends(_ a: P, _ b: P, _ start: Double, _ finish: Double) {
        let w = hue(0xFFFFFF, 0xFFFFFF)
        if finish > 0.02 { let r = 11 * finish; desk.disc(b + P(0, 1), r + 0.8, F4(0, 0, 0, 0.18)); desk.disc(b, r, w); desk.disc(b, r - 2, hue(0x1B1D21, 0x1B1D21)); if finish > 0.6 { desk.sign("flag.checkered", 9, b, w, .bold) } }
        if start > 0.02 { let r = 8.5 * start; desk.disc(a + P(0, 1), r + 0.8, F4(0, 0, 0, 0.18)); desk.disc(a, r, w); desk.disc(a, r - 2.2, hue(0x23924D, 0x2FB162)) }
    }
    private func surface(_ w: Int, _ h: Int, _ layers: Int? = nil) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); if let n = layers { d.textureType = .type2DArray; d.arrayLength = n }; d.usage = [.renderTarget, .shaderRead]; return device.makeTexture(descriptor: d)! }
    private func rough(_ w: Int, _ h: Int) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); d.textureType = .type2DMultisample; d.sampleCount = 4; d.usage = .renderTarget; d.storageMode = .private; return device.makeTexture(descriptor: d)! }
    private func pass(_ c: MTLCommandBuffer, _ many: MTLTexture, _ to: MTLTexture, _ slice: Int = 0, _ body: (MTLRenderCommandEncoder) -> Void) {
        let p = MTLRenderPassDescriptor(), a = p.colorAttachments[0]!; a.texture = many; a.resolveTexture = to; a.resolveSlice = slice; a.loadAction = .dontCare; a.storeAction = .multisampleResolve; let e = c.makeRenderCommandEncoder(descriptor: p)!; body(e); e.endEncoding()
    }
    /// The little maps in the list, by day and by night.
    private func makePictures() {
        let n = Int(64 * px), many = rough(n, n), c = queue.makeCommandBuffer()!, b = device.makeBuffer(length: 4 << 20, options: .storageModeShared)!; var used = 0; thumbs = surface(n, n, 10); let was = dark
        for i in 0..<10 { dark = i < 5 ? 0 : 1; let l = look(i % 5, CGRect(x: 10, y: 10, width: 44, height: 44), P(64, 64)); desk.items = []; desk.glow = []; route(i % 5, l, wide: 2.6, size: 0.5, rim: 1.1)
            pass(c, many, thumbs, i) { e in atlas.draw(e, l, px, dark, plain: true); atlas.draw(e, desk.items, P(64, 64), px, b, used, []) }; used += desk.items.count * 64; used = (used + 255) / 256 * 256 }
        dark = was; desk.items = []; desk.glow = []; c.commit(); picture = surface(Int(Place.window.width * px), Int(Place.window.height * px)); drawPicture()
    }
    /// The route on its own piece of the map, for sharing.
    private func drawPicture() {
        let r = Place.window, s = P(r.width, r.height), l = look(chosen, CGRect(x: 30, y: 24, width: r.width - 60, height: r.height - 48), s), items = desk.items, glow = desk.glow; desk.items = []; desk.glow = []
        route(chosen, l, wide: 4.4, marks: 0, size: 0.8, rim: 1.8); let t = list[chosen].track; ends(l.at(t.pts[0]), l.at(t.pts.last!), 0.85, 0.85)
        let c = queue.makeCommandBuffer()!, b = device.makeBuffer(length: max(desk.items.count, 1) * 64, options: .storageModeShared)!; let ink = desk.sheet.texture
        pass(c, rough(picture.width, picture.height), picture) { e in atlas.draw(e, l, px, dark); atlas.draw(e, desk.items, s, px, b, 0, [ink]) }; c.commit(); desk.items = items; desk.glow = glow
    }

    func draw(_ c: MTLCommandBuffer, _ target: MTLTexture) {
        if smooth == nil || smooth!.width != target.width || smooth!.height != target.height { smooth = rough(target.width, target.height) }
        let v = view; desk.items.removeAll(keepingCapacity: true); desk.glow.removeAll(keepingCapacity: true); desk.fade = 1; desk.shift = P(0, 0)
        map(v); controls(); panel(); if card.now > 0.004 { sharing() }; sidebar()
        turn = (turn + 1) % 3; let b = stacks[turn], split = (desk.glow.count * 64 + 255) / 256 * 256, room = (b.length - split) / 64; if desk.items.count > room { desk.items.removeLast(desk.items.count - room) }
        pass(c, smooth!, target) { e in atlas.draw(e, v, px, dark); let p = [desk.sheet.texture, thumbs, picture]; atlas.draw(e, desk.glow, P(WIDE, HIGH), px, glow: true, b, 0, p); atlas.draw(e, desk.items, P(WIDE, HIGH), px, b, split, p) }
    }

    private var last = 0.0, cells = [Bool](repeating: false, count: 142 * 92)
    private func map(_ v: Look) {
        let t = active.track, u = ease((now - began - 0.35) / 1.4), dot = v.at(t.point(pos.now * t.long)), on = scrub.now
        // Where the route runs on screen, so that no name lies under it.
        for i in cells.indices { cells[i] = false }
        func mark(_ p: P, _ r: Double) { for y in Int((p.y - r) / 8)...Int((p.y + r) / 8) { for x in Int((p.x - r) / 8)...Int((p.x + r) / 8) where x >= 0 && y >= 0 && x < 142 && y < 92 { cells[y * 142 + x] = true } } }
        var d = 0.0; while d < t.long { let p = v.at(t.point(d)); if p.x > 0, p.y > 0, p.x < WIDE + 20, p.y < HIGH + 20 { mark(p, 3) }; d += 7 * v.scale }
        let dt = last == 0 ? 9 : now - last; last = now; let gap = 1000 / v.scale, by = gap < 34 ? 5.0 : gap < 60 ? 2 : 1; var n = by; while n * 1000 < t.long - 250 { let p = v.at(t.point(n * 1000)); if p.x > 0, p.y > 0, p.x < WIDE, p.y < HIGH { mark(p, 9) }; n += by }
        for p in [v.at(t.pts[0]), v.at(t.pts.last!)] where p.x > 0 && p.y > 0 && p.x < WIDE && p.y < HIGH { mark(p, 10) }
        names.draw(v, dark, dt) { r in
            let x0 = max(Int(r.minX / 8), 0), x1 = min(Int(r.maxX / 8), 141), y0 = max(Int(r.minY / 8), 0), y1 = min(Int(r.maxY / 8), 91); guard x0 <= x1, y0 <= y1 else { return false }
            for y in y0...y1 { for x in x0...x1 where self.cells[y * 142 + x] { return true } }
            return false }
        if let b = before { let k = 1 - ease((now - b.1) / 0.32); if k > 0.01 { route(b.0, v, wide: 5, upTo: 1, close: k) } else { before = nil } }
        route(chosen, v, wide: 5, upTo: u, covered: pos.now, pale: on, marks: 1)
        if u > 0, u < 1 { let p = v.at(t.point(u * t.long)), k = min(ease(u * 14), ease((1 - u) * 14)); desk.disc(p, 7.5 * k, hue(0xFFFFFF, 0xFFFFFF)); desk.disc(p, 5 * k, red) }
        guard on > 0.01 else { return }
        // The runner, and what it was like there.
        let glow = red; var ring = glow; ring.w = 0.2 * Float(on); desk.disc(dot, 15 * on, ring); desk.disc(dot + P(0, 1), 9.6 * on, F4(0, 0, 0, 0.2)); desk.disc(dot, 9 * on, hue(0xFFFFFF, 0xFFFFFF)); desk.disc(dot, 6 * on, red)
        let w = 132.0, h = 72.0, o = dot + P(bubble[0].now * (w / 2 + 20), bubble[1].now * (h / 2 + 14)), x = min(max(o.x - w / 2, SIDE + 10), WIDE - w - 10), y = min(max(o.y - h / 2, 10), Place.panel.minY - h - 8), r = CGRect(x: x, y: y, width: w, height: h), a = active
        desk.fade = Float(ease(on * 1.3 - 0.3)); desk.shade(r, 11, 12, F4(0, 0, 0, 0.24), down: 4); desk.box(r.insetBy(dx: -0.5, dy: -0.5), 11.5, F4(0, 0, 0, Float(0.08 + 0.2 * dark))); desk.box(r, 11, hue(0xFFFFFF, 0x232833))
        let km = pos.now * a.km, pace = Activity.at(a.paces, pos.now); desk.text(String(format: "%.2f km", km), Face(size: 16, weight: .bold, even: true), x + 12, y + 22, ink)
        for (i, l) in [("Height", String(format: "%.0f m", Activity.at(a.heights, pos.now))), (a.ride ? "Speed" : "Pace", a.ride ? String(format: "%.1f km/h", 3600 / pace) : clock(pace) + " /km")].enumerated() { let q = y + 41 + Double(i) * 18; desk.text(l.0, Face(size: 12), x + 12, q, soft); desk.text(l.1, Face(size: 12, weight: .semibold, even: true), x + w - 12, q, ink, side: 1) }
        desk.fade = 1
    }

    /// A white plate that lies on the map.
    private func plate(_ r: CGRect, _ k: Double, _ c: F4? = nil) { desk.shade(r, k, 9, F4(0, 0, 0, Float(0.17 + 0.2 * dark)), down: 2.5); desk.box(r.insetBy(dx: -0.5, dy: -0.5), k + 0.5, F4(0, 0, 0, Float(0.07 + 0.2 * dark))); desk.box(r, k, c ?? paper) }
    private func controls() {
        plate(Place.sky, 10); let m = Place.mode(0).offsetBy(dx: mode.now * 70, dy: 0); desk.box(m, 8, hue(0xF9E1E4, 0x4A2730))
        for (i, n) in ["Map", "Night"].enumerated() { let r = Place.mode(i), k = Float(max(1 - abs(mode.now - Double(i)), 0)), c = ink + (hue(0xC41E31, 0xFF8290) - ink) * k; desk.text(n, Face(size: 13, weight: .semibold), r.midX, r.midY + 4.6, c, side: 0.5) }
        let both = Place.more.union(Place.less); plate(both, 10); for (r, n, k) in [(Place.more, "plus", "more"), (Place.less, "minus", "less")] { if let g = glow[k], g > 0 { var c = well; c.w = Float(g); desk.box(r.insetBy(dx: 3, dy: 3), 7, c) }; desk.sign(n, 14, P(r.midX, r.midY), ink, .semibold) }
        desk.box(CGRect(x: both.minX + 9, y: both.midY - 0.5, width: both.width - 18, height: 1), 0, hair)
        let g = Float(glow["share"] ?? 0), base = hue(0xE0283C, 0xE8374B), low = hue(0xC71F32, 0xF2495C); let s = Place.share; plate(s, 10, base + (low - base) * g); let white = rgb(0xFFFFFF)
        desk.sign("square.and.arrow.up", 13, P(s.minX + 23, s.midY - 1), white, .semibold); desk.text("Share", Face(size: 13.5, weight: .semibold), s.minX + 36, s.midY + 4.8, white)
    }

    static let title = Face(size: 22, weight: .bold)
    private func panel() {
        let r = Place.panel, a = active, c = Place.chart; desk.shade(r, 16, 18, F4(0, 0, 0, Float(0.17 + 0.2 * dark)), down: 5); desk.box(r.insetBy(dx: -0.5, dy: -0.5), 16.5, F4(0, 0, 0, Float(0.06 + 0.2 * dark))); desk.box(r, 16, paper)
        // The name, which can be changed where it stands.
        let f = Place.field, w = desk.sheet.words(a.name, Longway.title), x = f.minX + 10, base = f.minY + 25.5
        if typing { desk.box(f, 9, hue(0xFFFFFF, 0x161A21)); desk.edge(f, 9, 1.6, red); if anchor != caret { let p = w.stops[min(anchor, caret)], q = w.stops[max(anchor, caret)]; desk.box(CGRect(x: x + p - 1.5, y: f.minY + 5, width: q - p + 3, height: 26), 4, hue(0xF8CDD2, 0x6B2B37)) } }
        else if let g = glow["field"], g > 0 { var k = well; k.w = Float(g); desk.box(f, 9, k) }
        desk.text(a.name, Longway.title, x, base, ink)
        if typing, anchor == caret, (now - typed).truncatingRemainder(dividingBy: 1.06) < 0.62 { desk.box(CGRect(x: x + w.stops[caret] - 0.2, y: f.minY + 6.5, width: 1.8, height: 23), 0.9, red) }
        let k = ease((now - began) / 0.35); func swap(_ y: Double, _ body: (Activity) -> Void) { if k < 1, let b = before { desk.fade = Float(1 - k); body(list[b.0]) }; desk.fade = Float(k); body(a); desk.fade = 1 }
        swap(0) { a in let s = "\(a.sport), " + a.when.prefix(1).lowercased() + a.when.dropFirst(); let day = a.when.hasPrefix("Yesterday") ? s : "\(a.sport), \(a.when)"; let w = desk.text(day, Face(size: 13, even: true), r.maxX - 24, base - 2, soft, side: 1); desk.sign(a.icon, 14, P(r.maxX - 24 - w - 14, base - 6.8), red, .medium) }
        // Four figures.
        let big = Face(size: 29, weight: .semibold, even: true), unit = Face(size: 15, weight: .medium), small = Face(size: 12.5), v = figures
        for (i, s) in [(String(format: "%.1f", v[0]), "km", "Distance"), (clock(v[1]), "", "Time"), (a.ride ? String(format: "%.1f", v[2]) : clock(v[2]), a.ride ? "km/h" : "/km", a.ride ? "Speed" : "Pace"), (String(format: "%.0f", v[3]), "m", "Climb")].enumerated() {
            let x = r.minX + 24 + Double(i) * 180, n = desk.text(s.0, big, x, r.minY + 88, ink); desk.text(s.1, unit, x + n + 4, r.minY + 88, soft); desk.text(s.2, small, x, r.minY + 107, soft)
        }
        // How the land rose and fell.
        let m = profile.count - 1, top = c.minY + 12, tall = c.height - 22, on = scrub.now; func y(_ i: Int) -> Double { top + tall * (1 - profile[i]) }; func at(_ i: Int) -> Double { c.minX + c.width * Double(i) / Double(m) }
        let p = pos.now, hx = c.minX + c.width * p, hy = top + tall * (1 - Activity.at(profile, p)); let wash = hue(0xFBE3E6, 0x3A2229), deep = hue(0xF5B9C0, 0x6A2C38); let quiet = wash + (hue(0xFBECEE, 0x2B2128) - wash) * Float(on)
        for i in 0..<m { let a = at(i), b = at(i + 1); if on > 0.01, a < hx { let e = min(b, hx), z = mix(y(i), y(i + 1), (e - a) / (b - a)); let t = wash + (deep - wash) * Float(on) * 0.72; desk.slice(a, e, y(i), z, c.maxY, t); if e < b { desk.slice(e, b, z, y(i + 1), c.maxY, quiet) } } else { desk.slice(a, b, y(i), y(i + 1), c.maxY, on > 0.01 ? quiet : wash) } }
        let line = red, rest = line + (hue(0xF0A6AE, 0x8A4450) - line) * Float(on)
        for i in 0..<m { desk.line(P(at(i), y(i)), P(at(i + 1), y(i + 1)), 2.2, rest) }; if on > 0.01 { for i in 0..<m where at(i) < hx { let e = min(at(i + 1), hx), z = mix(y(i), y(i + 1), (e - at(i)) / (at(i + 1) - at(i))); desk.line(P(at(i), y(i)), P(e, z), 2.2, line) } }
        desk.box(CGRect(x: c.minX, y: c.maxY - 0.5, width: c.width, height: 1), 0, hue(0xE3D9DA, 0x3B404B))
        swap(0) { a in
            let tiny = Face(size: 11, even: true), km = a.km, by = km > 9 ? 2.0 : 1; var d = 0.0; while d < km - by * 0.35 { let x = c.minX + c.width * d / km; desk.box(CGRect(x: x - 0.5, y: c.maxY, width: 1, height: 4), 0, hue(0xD5D3D0, 0x454B57)); desk.text(d == 0 ? "0 km" : String(format: "%.0f", d), tiny, d == 0 ? x : x, c.maxY + 16, soft, side: d == 0 ? 0 : 0.5); d += by }
            let h = a.heights, lo = h.min()!, hi = h.max()!, span = max(hi, lo + 28) - lo; desk.text(String(format: "%.0f m", hi), tiny, c.maxX + 10, top + min(tall * (1 - (hi - lo) / span), tall - 14) + 4, soft); desk.text(String(format: "%.0f m", lo), tiny, c.maxX + 10, top + tall + 4, soft) }
        let g = glow["chart"] ?? 0; desk.box(CGRect(x: hx - 0.75, y: hy, width: 1.5, height: c.maxY - hy), 0, red); desk.disc(P(hx, hy + 1.5), 10 + g, F4(0, 0, 0, 0.10)); desk.disc(P(hx, hy + 0.6), 9.4 + g, F4(0, 0, 0, 0.12)); desk.disc(P(hx, hy), 9 + g, red); desk.disc(P(hx, hy), 6 + g * 0.6, rgb(0xFFFFFF))
    }

    private func sharing() {
        let k = card.now, r = Place.card, w = Place.window, a = active, f = Float(ease(k * 1.4)); desk.box(CGRect(x: SIDE, y: 0, width: WIDE - SIDE, height: HIGH), 0, F4(0.05, 0.06, 0.08, Float(0.34 + 0.28 * dark) * Float(min(max(k, 0), 1))))
        desk.shift = P(0, (1 - k) * 90); desk.fade = f; desk.shade(r, 18, 34, F4(0, 0, 0, 0.36), down: 14); desk.box(r, 18, hue(0xFFFFFF, 0x2B313D)); desk.edge(r, 18, 1, F4(1, 1, 1, Float(0.14 * dark))); desk.picture(w, 10, small: nil, 0); desk.edge(w, 10, 0.75, F4(0, 0, 0, 0.10))
        let x = r.minX + 24; desk.text(a.name, Longway.title, x, w.maxY + 36, ink); desk.text(a.when, Face(size: 13, even: true), x, w.maxY + 56, soft)
        for (i, s) in [(String(format: "%.1f", a.km), "km", "Distance"), (clock(a.seconds), "", "Time"), (a.ride ? String(format: "%.1f", a.speed) : clock(a.speed), a.ride ? "km/h" : "/km", a.ride ? "Speed" : "Pace")].enumerated() { let q = x + Double(i) * 112, n = desk.text(s.0, Face(size: 22, weight: .semibold, even: true), q, w.maxY + 92, ink); desk.text(s.1, Face(size: 13, weight: .medium), q + n + 3, w.maxY + 92, soft); desk.text(s.2, Face(size: 12.5), q, w.maxY + 110, soft) }
        desk.box(CGRect(x: x, y: w.maxY + 126, width: r.width - 48, height: 1), 0, hair)
        let t = now - tick, d = ease((t - 0.35) / 0.3), y = w.maxY + 157, o = P(x + 10, y - 4.6), green = hue(0x23924D, 0x2FB162); desk.disc(o, 10 * (0.6 + 0.4 * d), { var c = green; c.w = Float(d); return c }())
        let e = ease((t - 0.5) / 0.28), p = [o + P(-4.4, 0.3), o + P(-1.3, 3.4), o + P(4.6, -3)]; if e > 0.01 { let one = min(e / 0.35, 1), two = max((e - 0.35) / 0.65, 0); desk.line(p[0], p[0] + (p[1] - p[0]) * one, 2.1, rgb(0xFFFFFF)); if two > 0 { desk.line(p[1], p[1] + (p[2] - p[1]) * two, 2.1, rgb(0xFFFFFF)) } }
        desk.fade = f * Float(ease((t - 0.3) / 0.35)); desk.text("Shared with your club", Face(size: 14, weight: .semibold), x + 29, y, ink); desk.fade = 1; desk.shift = P(0, 0)
    }

    func row(_ i: Int) -> CGRect { CGRect(x: 10, y: Place.rows + rows[i].to * Place.row, width: SIDE - 20, height: 86) }
    private func sidebar() {
        desk.box(CGRect(x: 0, y: 0, width: SIDE, height: HIGH), 0, paper); desk.box(CGRect(x: SIDE - 1, y: 0, width: 1, height: HIGH), 0, hue(0xDCDCDA, 0x11141A))
        for i in 0..<3 { let r = CGRect(x: 14 + Double(i) * 20, y: 14, width: 12, height: 12); desk.box(r, 6, hue(0xDAD9D7, 0x434954)); desk.edge(r, 6, 0.5, hue(0xC6C5C2, 0x525966)) }
        desk.text("Longway", Face(size: 27, weight: .bold), 20, 71, ink)
        desk.box(Place.segment, 9, well); let s = Place.part(0).offsetBy(dx: segment.now * 94.667, dy: 0); desk.shade(s, 7, 3, F4(0, 0, 0, 0.16), down: 1); desk.box(s, 7, hue(0xFFFFFF, 0x474E5B))
        for (i, n) in ["All", "Runs", "Rides"].enumerated() { let r = Place.part(i), k = Float(max(1 - abs(segment.now - Double(i)), 0)); desk.text(n, Face(size: 13, weight: .semibold), r.midX, r.midY + 4.6, soft + (ink - soft) * k, side: 0.5) }
        for i in list.indices where seen[i].now > 0.01 {
            let a = list[i], y = Place.rows + rows[i].now * Place.row, r = CGRect(x: 10, y: y, width: SIDE - 20, height: 86), on = pick[i].now; desk.fade = Float(ease(seen[i].now))
            if let g = glow["row\(i)"], g > 0 { var c = hue(0xF4F4F3, 0x252A34); c.w = Float(g); desk.box(r, 13, c) }
            if on > 0.01 { var c = hue(0xFCE6E9, 0x44242D); c.w = Float(on); desk.box(r, 13, c) }
            let t = CGRect(x: 21, y: y + 11, width: 64, height: 64); desk.picture(t, 10, small: i, Float(dark)); desk.edge(t, 10, 0.75, F4(0, 0, 0, 0.12))
            var name = a.name; let f = Face(size: 15, weight: .semibold); if desk.wide(name, f) > 196 { while desk.wide(name + "…", f) > 196, !name.isEmpty { name.removeLast() }; name += "…" }
            desk.text(name, f, 98, y + 30, ink); desk.text(a.when, Face(size: 13, even: true), 98, y + 49, soft); desk.sign(a.icon, 12, P(105, y + 63.6), red, .medium); desk.text(String(format: "%.1f km", a.km), Face(size: 13, weight: .semibold, even: true), 118, y + 68, ink); desk.fade = 1
        }
        // The last seven days.
        desk.box(CGRect(x: 20, y: 606, width: SIDE - 40, height: 1), 0, hair); let total = list.reduce(0) { $0 + ($1.km * 10).rounded() / 10 }
        desk.text("Last 7 days", Face(size: 13), 20, 636, soft); let n = desk.text(String(format: "%.1f", total), Face(size: 24, weight: .semibold, even: true), 20, 666, ink); desk.text("km", Face(size: 14, weight: .medium), 24 + n, 666, soft)
        let days: [(String, Int?)] = [("F", 4), ("S", 3), ("S", 2), ("M", nil), ("T", 1), ("W", 0), ("T", nil)], most = list.map { $0.km }.max()!
        for (i, d) in days.enumerated() { let x = 156 + Double(i) * 21, h = d.1.map { max(46 * list[$0].km / most, 5) } ?? 3, on = d.1.map { pick[$0].now } ?? 0, c = d.1 == nil ? well : hue(0xF2B4BB, 0x6E3642); desk.box(CGRect(x: x, y: 674 - h, width: 12, height: h), min(3.5, h / 2), c + (red - c) * Float(min(max(on, 0), 1))); desk.text(d.0, Face(size: 11, weight: .medium), x + 6, 690, soft, side: 0.5) }
    }
    var handle: P { let c = Place.chart, p = shape(chosen); return P(c.minX + c.width * pos.to, c.minY + 12 + (c.height - 22) * (1 - Activity.at(p, pos.to))) }
}

// MARK: Pictures without a window

func save(_ t: MTLTexture, _ path: String) {
    let row = t.width * 4; var bytes = [UInt8](repeating: 0, count: row * t.height); t.getBytes(&bytes, bytesPerRow: row, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
    let g = CGContext(data: &bytes, width: t.width, height: t.height, bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(d, g.makeImage()!, nil); CGImageDestinationFinalize(d)
}
func shoot(_ path: String) {
    let px = Double(Z) * setting("PX", 1), a = Longway(px)
    var todo: [(at: Double, what: String, with: String)] = []
    for l in (env["DO"] ?? "").split(separator: ";") { let w = l.split(separator: " ").map(String.init); if w.count > 1, let t = Double(w[0]) { todo.append((t, w[1], w.dropFirst(2).joined(separator: " "))) } }; todo.sort { $0.0 < $1.0 }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(WIDE * px), height: Int(HIGH * px), mipmapped: false); d.usage = [.renderTarget, .shaderRead]; let target = a.device.makeTexture(descriptor: d)!; var frame = 0
    func paint() -> Double { let c = a.queue.makeCommandBuffer()!; a.draw(c, target); c.commit(); c.waitUntilCompleted(); return (c.gpuEndTime - c.gpuStartTime) * 1000 }
    for (n, t) in (env["AT"] ?? "1").split(separator: ",").compactMap({ Double($0) }).enumerated() {
        while Double(frame) / 60 <= t + 1e-6 {
            while let d = todo.first, d.0 <= Double(frame) / 60 {
                todo.removeFirst()
                switch d.1 {
                case "pick": a.choose(Int(d.2)!); case "filter": a.sift(Int(d.2)!); case "night": a.paint(night: true); case "day": a.paint(night: false); case "pos": a.slide(Double(d.2)!); case "share": a.share(); case "close": a.close()
                case "zoom": a.zoom(Double(d.2)!); case "edit": a.edit(); case "name": a.rename(d.2); a.typing = true; a.caret = d.2.count; a.anchor = a.caret; case "pan": let p = d.2.split(separator: ",").map { Double($0)! }; a.pan(P(p[0], p[1]))
                default: print("no such thing: \(d.1)") }
            }
            _ = a.step(); frame += 1
            if Double(frame) / 60 > t - 0.5 { _ = paint() }
        }
        _ = paint(); save(target, path.replacingOccurrences(of: "%", with: String(format: "%02d", n)))
        if env["STATS"] != nil { var g: [Double] = [], w: [Double] = []; for _ in 0..<60 { let t0 = CACurrentMediaTime(); g.append(paint()); w.append((CACurrentMediaTime() - t0) * 1000 - g.last!) }; g.sort(); w.sort(); print(String(format: "%.2f s, %d x %d: graphics %.2f ms, processor %.2f ms, %d shapes", t, target.width, target.height, g[30], w[30], a.desk.items.count)) }
    }
}
if env["TELL"] != nil { let t = Town(), n = Names(t, Desk(Sheet(MTLCreateSystemDefaultDevice()!, 2))); for m in n.list where m.text == env["TELL"] { print(m.text, m.at, m.first) }; for r in t.routes { print(Track(r).long, r.map { $0.x }.min()!, r.map { $0.x }.max()!, r.map { $0.y }.min()!, r.map { $0.y }.max()!) }; exit(0) }
if let path = env["SHOT"] { shoot(path); exit(0) }

// MARK: The window

final class Pane: NSWindow {
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
/// A part of the window as something that can be found by its name.
final class Part: NSAccessibilityElement {
    let name: String, kind: NSAccessibility.Role, place: () -> CGRect, says: () -> Any?
    weak var view: Stage?; var does: (() -> Void)?, takes: ((Any?) -> Void)?, turns: ((Double) -> Void)?, parts: [Part] = [], chosen: () -> Bool = { false }
    init(_ v: Stage, _ n: String, _ k: NSAccessibility.Role, _ p: @escaping () -> CGRect, _ s: @escaping () -> Any? = { nil }) { view = v; name = n; kind = k; place = p; says = s; super.init() }
    override func accessibilityLabel() -> String? { name }
    override func accessibilityRole() -> NSAccessibility.Role? { kind }
    override func accessibilityFrame() -> NSRect { view?.onScreen(place()) ?? .zero }
    override func accessibilityParent() -> Any? { view }
    override func accessibilityWindow() -> Any? { view?.window }
    override func accessibilityTopLevelUIElement() -> Any? { view?.window }
    override func accessibilityChildren() -> [Any]? { parts }
    override func isAccessibilityElement() -> Bool { true }
    override func isAccessibilityEnabled() -> Bool { true }
    override func accessibilityValue() -> Any? { says() }
    override func accessibilityMinValue() -> Any? { turns == nil ? nil : 0 }
    override func accessibilityMaxValue() -> Any? { turns == nil ? nil : 100 }
    override func setAccessibilityValue(_ v: Any?) { takes?(v) }
    override func isAccessibilitySelected() -> Bool { chosen() }
    override func isAccessibilityFocused() -> Bool { kind == .textField && view?.app.typing == true }
    override func setAccessibilityFocused(_ on: Bool) { if on, kind == .textField { does?() } }
    override func accessibilityPerformPress() -> Bool { does?(); return does != nil }
    override func accessibilityPerformIncrement() -> Bool { turns?(0.05); return turns != nil }
    override func accessibilityPerformDecrement() -> Bool { turns?(-0.05); return turns != nil }
}

/// The whole window. It takes the mouse and the keys itself, as they come to the app, so that it doesn't matter
/// whether the window is in front or the app is the one being used.
final class Stage: NSView {
    let app: Longway, metal = CAMetalLayer(); private var parts: [Part] = [], done: Part!, grab = P(0, 0), from = P(0, 0), moved = false
    init(_ a: Longway) {
        app = a; super.init(frame: NSRect(x: 0, y: 0, width: WIDE * Z, height: HIGH * Z))
        metal.device = a.device; metal.pixelFormat = .bgra8Unorm; metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB); metal.framebufferOnly = true; metal.maximumDrawableCount = 3; metal.isOpaque = true; metal.contentsGravity = .resizeAspect
        metal.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]; metal.contentsScale = a.px / Z; metal.drawableSize = CGSize(width: WIDE * a.px, height: HIGH * a.px); layer = metal; wantsLayer = true; name()
    }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { true }
    func onScreen(_ r: CGRect) -> NSRect { let k = bounds.width / WIDE; return window?.convertToScreen(convert(NSRect(x: r.minX * k, y: bounds.height - r.maxY * k, width: r.width * k, height: r.height * k), to: nil)) ?? .zero }
    private func at(_ e: NSEvent) -> P { let p = convert(e.locationInWindow, from: nil), k = bounds.width / WIDE; return P(p.x / k, (bounds.height - p.y) / k) }
    private func what(_ p: P) -> Thing? {
        let q = CGPoint(x: p.x, y: p.y); guard q.x >= 0, q.y >= 0, q.x <= WIDE, q.y <= HIGH else { return nil }
        if q.x < SIDE { for i in 0..<3 where Place.part(i).insetBy(dx: 0, dy: -2).contains(q) { return .part(i) }; for i in app.list.indices where app.shows(i) && app.row(i).contains(q) { return .row(i) }; return q.y < 40 ? .bar : .side }
        if Place.share.contains(q) { return .share }; if Place.mode(0).insetBy(dx: 0, dy: -2).contains(q) { return .map }; if Place.mode(1).insetBy(dx: 0, dy: -2).contains(q) { return .night }; if Place.more.contains(q) { return .more }; if Place.less.contains(q) { return .less }
        if app.shared { return Place.card.contains(q) ? .card : .ground }
        if Place.field.contains(q) { return .field }; if Place.chart.insetBy(dx: -12, dy: -4).contains(q) || hypot(q.x - app.handle.x, q.y - app.handle.y) < 14 { return .chart }
        return Place.panel.contains(q) ? .side : .ground
    }
    private func slide(_ x: Double) { app.slide((x - Place.chart.minX) / Place.chart.width) }

    /// `true` when it was for this window and is dealt with.
    func take(_ e: NSEvent) -> Bool {
        switch e.type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved: guard e.window === window else { return false }; return mouse(e, at(e))
        case .scrollWheel: guard e.window === window, what(at(e)) == .ground, !app.shared else { return false }; app.pinch(exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.006 : 0.09)), at(e)); return true
        case .magnify: guard e.window === window, what(at(e)) == .ground, !app.shared else { return false }; app.pinch(1 + e.magnification, at(e)); return true
        case .keyDown: return key(e)
        default: return false }
    }
    private func mouse(_ e: NSEvent, _ p: P) -> Bool {
        switch e.type {
        case .leftMouseDown:
            // Only a hand brings it forward. What a script sends is dealt with where it stands.
            if e.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == 0, !(window?.isKeyWindow ?? false) { NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil) }
            let t = what(p); if t == .bar { return false }; app.held = t; app.hover = t; grab = P(0, 0); from = p; moved = false; app.changed = true
            if t == .field { if app.typing { app.caret = spot(p.x); app.anchor = app.caret; app.typed = app.now } else { app.edit() } } else { app.typing = false }
            if t == .chart { let h = app.handle; if (p - h).long < 14 { grab.x = p.x - h.x; app.slide(app.pos.to) } else { slide(p.x) } }
        case .leftMouseDragged:
            switch app.held {
            case .chart: slide(p.x - grab.x)
            case .field: if (p - from).long > 5 { app.caret = spot(p.x); app.changed = true }
            case .ground where !app.shared: if moved || (p - from).long > 3 { app.pan(p - from); from = p; moved = true }
            default: app.hover = what(p) == app.held ? app.held : nil }
        case .leftMouseUp:
            let t = app.held; app.held = nil; app.hover = what(p); app.changed = true; guard t == what(p) else { return true }
            switch t { case .row(let i): app.choose(i); case .part(let i): app.sift(i); case .map: app.paint(night: false); case .night: app.paint(night: true); case .more: app.zoom(1); case .less: app.zoom(-1); case .share: app.share(); case .ground: app.close(); default: break }
        default: app.hover = what(p) }
        return true
    }
    private func spot(_ x: Double) -> Int { let s = app.desk.sheet.words(app.active.name, Longway.title).stops, d = x - Place.field.minX - 10; return s.indices.min { abs(s[$0] - d) < abs(s[$1] - d) } ?? 0 }
    private func key(_ e: NSEvent) -> Bool {
        let a = app, shift = e.modifierFlags.contains(.shift), typed = e.charactersIgnoringModifiers?.lowercased()
        if e.modifierFlags.contains(.command) { switch typed { case "e": a.share(); case "q": NSApp.terminate(nil); case "a" where a.typing: a.edit(); default: return false }; return true }
        guard a.typing else { if e.keyCode == 53, a.shared { a.close(); return true }; return false }
        func put(_ new: String) {
            let i = min(a.caret, a.anchor), j = max(a.caret, a.anchor); var all = Array(a.active.name), fits = Array(new)
            while !fits.isEmpty { var t = all; t.replaceSubrange(i..<j, with: fits); if app.desk.wide(String(t), Longway.title) < Place.field.width - 22 { break }; fits.removeLast() }
            all.replaceSubrange(i..<j, with: fits); a.caret = i + fits.count; a.anchor = a.caret; a.rename(String(all))
        }
        func go(_ to: Int) { a.caret = min(max(to, 0), a.active.name.count); if !shift { a.anchor = a.caret }; a.typed = a.now; a.changed = true }
        switch e.keyCode {
        case 36, 76, 53, 48: a.typing = false; a.anchor = a.caret; if a.active.name.trimmingCharacters(in: .whitespaces).isEmpty { a.rename(a.active.label) }; a.changed = true
        case 51: if a.anchor == a.caret, a.caret > 0 { a.anchor = a.caret - 1 }; put("")
        case 117: if a.anchor == a.caret, a.caret < a.active.name.count { a.anchor = a.caret + 1 }; put("")
        case 123: go(a.anchor != a.caret && !shift ? min(a.anchor, a.caret) : a.caret - 1)
        case 124: go(a.anchor != a.caret && !shift ? max(a.anchor, a.caret) : a.caret + 1)
        case 126, 115: go(0)
        case 125, 119: go(a.active.name.count)
        default: let new = (e.characters ?? "").filter { c in c.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value != 127 && !(0xF700...0xF8FF).contains($0.value) } }; if !new.isEmpty { put(new) } }
        return true
    }

    private func name() {
        let a = app; for i in a.list.indices { let r = Part(self, a.list[i].label, .button, { a.row(i) }); r.does = { a.choose(i) }; r.chosen = { a.chosen == i }; parts.append(r) }
        for (i, n) in ["All", "Runs", "Rides"].enumerated() { let r = Part(self, n, .button, { Place.part(i) }); r.does = { a.sift(i) }; r.chosen = { a.filter == i }; parts.append(r) }
        let f = Part(self, "Name", .textField, { Place.field }, { a.active.name }); f.does = { a.edit() }; f.takes = { v in if let v = v as? String { a.rename(v); a.caret = v.count; a.anchor = a.caret } }; parts.append(f)
        let percent = { Int((a.pos.to * 100).rounded()) }, s = Part(self, "Profile", .slider, { Place.chart }, { percent() }); s.turns = { a.slide(a.pos.to + $0) }; s.takes = { v in if let v = v as? NSNumber { a.slide(v.doubleValue / 100) } }
        s.parts = [Part(self, "Position", .valueIndicator, { let h = a.handle; return CGRect(x: h.x - 10, y: h.y - 10, width: 20, height: 20) }, { percent() })]; parts.append(s)
        for (n, r, on, go) in [("Map", Place.mode(0), { !a.isNight }, { a.paint(night: false) }), ("Night", Place.mode(1), { a.isNight }, { a.paint(night: true) }), ("Zoom in", Place.more, { false }, { a.zoom(1) }), ("Zoom out", Place.less, { false }, { a.zoom(-1) }), ("Share", Place.share, { false }, { a.share() })] as [(String, CGRect, () -> Bool, () -> Void)] { let b = Part(self, n, .button, { r }); b.does = go; b.chosen = on; parts.append(b) }
        done = Part(self, "Shared", .staticText, { CGRect(x: Place.card.minX + 24, y: Place.window.maxY + 142, width: 190, height: 22) }, { "Shared with your club" })
    }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { parts.enumerated().filter { $0.offset >= app.list.count || app.shows($0.offset) }.map { $0.element } + (app.shared ? [done] : []) }
    override func accessibilityHitTest(_ p: NSPoint) -> Any? { (accessibilityChildren() as? [Part])?.last { $0.accessibilityFrame().contains(p) } ?? self }

    // A steady sixty a second from a clock of its own, whatever covers the window.
    private var timer: DispatchSourceTimer?, began = 0.0, last = -1, cost: [Double] = [], work: [Double] = [], gaps: [Double] = [], before = 0.0, missed = 0, drawn = 0; private let room = DispatchSemaphore(value: 3)
    func start() {
        began = CACurrentMediaTime(); let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now() + .microseconds(2000), repeating: .nanoseconds(16_666_667), leeway: .nanoseconds(0)); t.setEventHandler { [weak self] in self?.frame() }; t.resume(); timer = t
    }
    private func frame() {
        let t0 = CACurrentMediaTime(), n = Int((t0 - began) * 60); guard n > last else { return }; var moving = false; let late = last < 0 ? 1 : n - last; for _ in 0..<min(late, 6) { moving = app.step() || moving }; last = n
        if env["STATS"] != nil, n % 120 < late {
            func say(_ a: [Double]) -> String { let s = a.sorted(); return s.isEmpty ? "-" : String(format: "%.2f (95%% %.2f, most %.2f)", s[s.count / 2] * 1000, s[s.count * 95 / 100] * 1000, s.last! * 1000) }
            print("ms: graphics \(say(cost)), processor \(say(work)), between frames \(say(gaps)), drawn \(drawn), missed \(missed), covered \(!(window?.occlusionState.contains(.visible) ?? true)), key \(window?.isKeyWindow ?? false), active \(NSApp.isActive)"); fflush(stdout); cost = []; work = []; gaps = []; missed = 0; drawn = 0
        }
        guard moving else { before = 0; return }
        if before > 0 { gaps.append(t0 - before); missed += late - 1 }; before = t0
        guard room.wait(timeout: .now()) == .success else { missed += 1; app.changed = true; return }
        let t1 = CACurrentMediaTime(); guard let d = metal.nextDrawable(), let c = app.queue.makeCommandBuffer() else { room.signal(); missed += 1; app.changed = true; return }
        let t2 = CACurrentMediaTime(); app.draw(c, d.texture); c.present(d); c.addCompletedHandler { [weak self] c in self?.room.signal(); let g = c.gpuEndTime - c.gpuStartTime; DispatchQueue.main.async { self?.cost.append(g) } }
        c.commit(); drawn += 1; work.append(CACurrentMediaTime() - t0 - (t2 - t1))
    }
}

final class App: NSApplication {
    var stage: Stage?
    override func sendEvent(_ e: NSEvent) { if stage?.take(e) != true { super.sendEvent(e) } }
}
final class Delegate: NSObject, NSApplicationDelegate {
    var window: Pane!, busy: NSObjectProtocol?
    @objc func share() { (NSApp as? App)?.stage?.app.share() }
    func applicationDidFinishLaunching(_ n: Notification) {
        busy = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Drawing")
        let screen = NSScreen.screens.max { $0.backingScaleFactor < $1.backingScaleFactor }, area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080), size = NSSize(width: WIDE * Z, height: HIGH * Z), a = Longway(Double(Z) * min(setting("PX", Double(screen?.backingScaleFactor ?? 2)), 2))
        window = Pane(contentRect: NSRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(), width: size.width, height: size.height), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Longway"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: .aqua)
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(b)?.isHidden = true }
        window.backgroundColor = .white; window.acceptsMouseMovedEvents = true; let v = Stage(a); window.contentView = v; (NSApp as? App)?.stage = v
        let m = NSMenu(), own = NSMenuItem(), o = NSMenu(), file = NSMenuItem(), f = NSMenu(title: "File"); o.addItem(withTitle: "Quit Longway", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); own.submenu = o; m.addItem(own)
        f.addItem(withTitle: "Share", action: #selector(share), keyEquivalent: "e").target = self; file.submenu = f; m.addItem(file); NSApp.mainMenu = m
        if env["BACK"] != nil { window.orderBack(nil) } else { window.orderFrontRegardless() }; v.start()
    }
}
let app = App.shared; app.setActivationPolicy(.accessory); let delegate = Delegate(); app.delegate = delegate; app.run()
