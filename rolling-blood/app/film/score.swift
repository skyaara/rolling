// score: an original 120 BPM piece in D minor for Rolling's sample video, composed and rendered in code.
//
//   swiftc -Ounchecked score.swift -o score
//   ./score OUT.wav [--intro 0 --app 3 --plucks 12 --full 22 --break 32 --back 38 --end 46 --length 50
//                    --accents 3.0,14.5] [--lufs -18] [--no-m4a] [--notes] [--solo pad,kick] [--stems]
//
// Everything is synthesised at 96 kHz, mixed, and brought down to 48 kHz / 24-bit. The same arguments give the
// same bytes. OUT.m4a (AAC, 160 kbit/s) is written beside the WAV with afconvert.

import Foundation

// MARK: - Arguments

let SR = 96_000.0            // inside
let OUT_SR = 48_000.0        // in the file
let BEAT = 0.5               // seconds: 120 a minute
let BAR = 4.0                // beats

func fail(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(2) }

enum Kind: Int, CaseIterable { case intro, app, plucks, full, brk, back, end }
let kindNames: [Kind: String] = [.intro: "intro", .app: "app", .plucks: "plucks", .full: "full",
                                 .brk: "break", .back: "back", .end: "end"]
var startOf: [Kind: Double] = [.intro: 0, .app: 3, .plucks: 12, .full: 22, .brk: 32, .back: 38, .end: 46]
var length = 50.0, target = -18.0
var accents: [Double] = []
var outPath = "", solo: Set<String> = [], wantNotes = false, wantStems = false, wantM4A = true

do {
    var a = Array(CommandLine.arguments.dropFirst())
    func value(_ n: String) -> String { guard !a.isEmpty else { fail("\(n) needs a value") }; return a.removeFirst() }
    func number(_ n: String) -> Double {
        guard let v = Double(value(n)), v.isFinite else { fail("\(n) needs a number") }; return v
    }
    while !a.isEmpty {
        let x = a.removeFirst()
        if x.hasPrefix("--") {
            let n = String(x.dropFirst(2))
            if let k = Kind.allCases.first(where: { kindNames[$0] == n }) { startOf[k] = number(x) }
            else if n == "length" { length = number(x) }
            else if n == "lufs" { target = number(x) }
            else if n == "accents" {
                accents = value(x).split(separator: ",").map {
                    guard let v = Double($0.trimmingCharacters(in: .whitespaces)) else { fail("--accents: \($0) is no number") }
                    return v
                }
            }
            else if n == "solo" { solo = Set(value(x).split(separator: ",").map(String.init)) }
            else if n == "notes" { wantNotes = true }
            else if n == "stems" { wantStems = true }
            else if n == "no-m4a" { wantM4A = false }
            else { fail("unknown argument \(x)") }
        } else if outPath.isEmpty { outPath = x } else { fail("one output file, please") }
    }
    if outPath.isEmpty && !wantNotes { fail("usage: score OUT.wav [--intro 0 --app 3 --plucks 12 --full 22 --break 32 --back 38 --end 46 --length 50 --accents 3.0,14.5]") }
    var last = -1.0
    for k in Kind.allCases {
        let s = startOf[k]!
        if s < last || s < 0 { fail("--\(kindNames[k]!) comes before the section ahead of it") }
        if abs(s / BEAT - (s / BEAT).rounded()) > 1e-6 { fail("--\(kindNames[k]!) \(s) is off the beat (beats are every 0.5 s)") }
        last = s
    }
    if length <= last || length > 600 { fail("--length must be after --end, and at most 600") }
}

let N = Int((length * SR).rounded())
func beatOf(_ k: Kind) -> Double { (startOf[k]! / BEAT).rounded() }
let endBeat = (length / BEAT).rounded(.down)
func kindAt(_ beat: Double) -> Kind {
    var r = Kind.intro
    for k in Kind.allCases where beatOf(k) <= beat + 1e-9 { r = k }
    return r
}
func stopOf(_ k: Kind) -> Double { k == .end ? endBeat : beatOf(Kind(rawValue: k.rawValue + 1)!) }
/// The sample a beat starts on: whole for every sixteenth.
func at(_ beat: Double) -> Int { Int((beat * BEAT * SR).rounded()) }

// MARK: - Harmony

struct Chord {
    let name: String, root: Int, pad: [Int], pluck: [Int]
    var over = 7                 // the bass's second note above its root
}
// Voiced so that no two notes that sound together are a semitone apart (E and F always meet as a major seventh).
let Dm9   = Chord(name: "Dm9",        root: 38, pad: [53, 57, 60, 64], pluck: [62, 64, 69, 72, 76, 81])
let Bblyd = Chord(name: "Bbmaj7#11",  root: 34, pad: [53, 57, 62, 64], pluck: [62, 64, 69, 74, 76, 81])
let Gm9   = Chord(name: "Gm9",        root: 31, pad: [53, 58, 62, 69], pluck: [62, 67, 69, 74, 77, 81])
let Asus  = Chord(name: "A7sus4",     root: 33, pad: [55, 57, 62, 64], pluck: [64, 67, 69, 74, 76, 81])
let C69   = Chord(name: "C6/9",       root: 36, pad: [55, 60, 64, 69], pluck: [64, 67, 72, 74, 76, 79])
let FoverA = Chord(name: "Fmaj9/A",   root: 33, pad: [53, 60, 64, 67], pluck: [60, 64, 69, 72, 76, 79], over: 3)
let Open  = Chord(name: "D5add9",     root: 38, pad: [50, 57, 64],     pluck: [62, 64, 69, 74, 76, 81])
let Last  = Chord(name: "Dm(add9)",   root: 38, pad: [50, 53, 57, 64, 69], pluck: [62, 69, 74, 76, 81, 88])

struct Span { let chord: Chord, from: Double, to: Double, kind: Kind }
/// Each section walks its own progression on the bar grid; what falls before the first bar line belongs to the
/// first chord, and the last bar turns towards the next section.
func layChords() -> [Span] {
    let plan: [Kind: (walk: [(Chord, Double)], turn: Chord?)] = [
        .intro: ([(Open, 2)], nil),
        .app: ([(Dm9, 2), (Bblyd, 2)], nil),
        .plucks: ([(Dm9, 2), (Gm9, 2)], Asus),
        .full: ([(Bblyd, 1), (C69, 1), (Dm9, 1), (FoverA, 1)], Gm9),
        .brk: ([(Dm9, 1), (Bblyd, 1)], Asus),
        .back: ([(Dm9, 1), (Bblyd, 1), (FoverA, 1)], C69),
        .end: ([(Last, 1000)], nil),
    ]
    var out: [Span] = []
    for k in Kind.allCases {
        let a = beatOf(k), z = stopOf(k)
        if z <= a { continue }
        let (walk, turn) = plan[k]!
        let lastBar = turn != nil && z - a >= 3 * BAR ? (z / BAR).rounded(.up) * BAR - BAR : z
        var t = a, i = 0
        while t < lastBar - 1e-9 {
            let (c, bars) = walk[i % walk.count]
            let grid = (t / BAR).rounded(.up) * BAR
            let to = min(lastBar, grid + bars * BAR)
            out.append(Span(chord: c, from: t, to: to, kind: k)); t = to; i += 1
        }
        if t < z { out.append(Span(chord: turn!, from: t, to: z, kind: k)) }
    }
    return out
}
let spans = layChords()
func chordAt(_ beat: Double) -> Chord { spans.last(where: { $0.from <= beat + 1e-9 })?.chord ?? Open }

// MARK: - The notes

struct Note { let beat: Double, dur: Double, midi: Int, vel: Double, tag: Int }   // dur in beats

/// Every sixteenth that belongs to a section, with its bar number and step within the bar.
func steps(_ k: Kind, _ f: (_ beat: Double, _ bar: Int, _ step: Int) -> Void) {
    var b = beatOf(k)
    while b < stopOf(k) - 1e-9 {
        let bar = Int((b / BAR).rounded(.down)), step = Int(((b - Double(bar) * BAR) * 4).rounded())
        f(b, bar, step); b += 0.25
    }
}
/// The bar of the phrase, counted from the first whole bar of the section.
func phraseBar(_ k: Kind, _ bar: Int) -> Int { bar - Int((beatOf(k) / BAR).rounded(.up)) }

// The motif: three, three, four, four, two. (step, which chord tone, how hard)
let motif: [[(Int, Int, Double)]] = [
    [(0, 2, 1.0), (3, 4, 0.82), (6, 3, 0.70), (10, 1, 0.62), (14, 2, 0.50)],
    [(0, 5, 0.86), (3, 4, 0.62), (6, 2, 0.58), (12, 0, 0.55)],
    [(0, 2, 1.0), (3, 4, 0.82), (6, 5, 0.78), (10, 3, 0.62), (14, 1, 0.50)],
    [(0, 4, 0.86), (6, 3, 0.62), (10, 2, 0.55)],
]
let breakLine: [[(Int, Int, Double)]] = [
    [(0, 5, 0.95), (6, 4, 0.75), (12, 3, 0.65)],
    [(0, 2, 0.80), (6, 4, 0.75), (10, 5, 0.85)],
    [(0, 3, 0.80), (6, 2, 0.70), (10, 1, 0.60), (12, 3, 0.70), (14, 4, 0.80)],
]

var kicks: [Note] = [], subs: [Note] = [], pulses: [Note] = [], plucks: [Note] = [], arps: [Note] = []
var ticks: [Note] = [], hats: [Note] = [], hits: [Note] = [], swells: [Note] = [], melts: [Note] = []

func compose() {
    func hasBar(_ k: Kind) -> Bool { stopOf(k) > beatOf(k) }
    // Intro: a deep hit one beat in, then two glass notes that ask the question the motif answers later.
    if hasBar(.intro) {
        let i = beatOf(.intro)
        swells.append(Note(beat: i, dur: 1, midi: 38, vel: 0.55, tag: 0))
        hits.append(Note(beat: i + 1, dur: 8, midi: 38, vel: 0.85, tag: 0))
        if stopOf(.intro) - i >= 4 { melts.append(Note(beat: i + 1, dur: min(4, stopOf(.intro) - i - 2), midi: 38, vel: 1, tag: 0)) }
        for (d, m, v) in [(3.0, 69, 0.42), (4.5, 76, 0.36)] where i + d < stopOf(.intro) {
            plucks.append(Note(beat: i + d, dur: 4, midi: m, vel: v, tag: 0))
        }
    }
    // App: a heartbeat and a muted pulse, the bass breathing under them.
    steps(.app) { b, bar, s in
        let c = chordAt(b), first = b == beatOf(.app)
        if s % 8 == 0 { kicks.append(Note(beat: b, dur: 1, midi: 33, vel: s == 0 ? 0.50 : 0.40, tag: 1)) }
        if s % 2 == 0 && [0, 6, 12].contains(s) || s == 10 && phraseBar(.app, bar) % 2 == 1 {
            pulses.append(Note(beat: b, dur: 0.5, midi: c.root + 12, vel: s == 0 ? 0.9 : 0.62, tag: 0))
        }
        if s == 4 || s == 12 { ticks.append(Note(beat: b, dur: 0.2, midi: 0, vel: 0.62, tag: s / 4)) }
        if s == 15 && phraseBar(.app, bar) % 2 == 1 { ticks.append(Note(beat: b, dur: 0.2, midi: 1, vel: 0.36, tag: 5)) }
        if first && s % 8 != 0 { kicks.append(Note(beat: b, dur: 1, midi: 33, vel: 0.55, tag: 1)) }
    }
    for sp in spans where sp.kind == .app {
        subs.append(Note(beat: sp.from, dur: sp.to - sp.from - 0.25, midi: sp.chord.root, vel: 0.42, tag: 1))
    }
    // Plucks: the motif, two bars asking and two answering.
    steps(.plucks) { b, bar, s in
        let c = chordAt(b), p = phraseBar(.plucks, bar)
        if p >= 0 { for (st, i, v) in motif[p % 4] where st == s { plucks.append(Note(beat: b, dur: 3, midi: c.pluck[i], vel: v * 0.86, tag: 0)) } }
        if s % 8 == 0 { kicks.append(Note(beat: b, dur: 1, midi: 33, vel: s == 0 ? 0.62 : 0.52, tag: 1)) }
        if [0, 3, 6, 10, 12].contains(s) { pulses.append(Note(beat: b, dur: 0.5, midi: c.root + 12, vel: s == 0 ? 0.9 : 0.6, tag: 0)) }
        if s == 0 { subs.append(Note(beat: b, dur: 2.0, midi: c.root, vel: 0.58, tag: 0)) }
        if s == 10 { subs.append(Note(beat: b, dur: 1.25, midi: c.root, vel: 0.50, tag: 0)) }
        if s == 4 || s == 12 { ticks.append(Note(beat: b, dur: 0.2, midi: 0, vel: 0.72, tag: s / 4)) }
        if s == 7 || (s == 15 && p % 2 == 1) { ticks.append(Note(beat: b, dur: 0.2, midi: 1, vel: 0.4, tag: s)) }
    }
    // Full, and back again richer.
    for k in [Kind.full, .back] {
        let rich = k == .back
        steps(k) { b, bar, s in
            let c = chordAt(b), p = phraseBar(k, bar)
            if s % 4 == 0 { kicks.append(Note(beat: b, dur: 1, midi: 33, vel: [1.0, 0.84, 0.94, 0.84][s / 4], tag: 0)) }
            if p >= 0 { for (st, i, v) in motif[p % 4] where st == s {
                plucks.append(Note(beat: b, dur: 3, midi: c.pluck[i], vel: v * (rich ? 1.0 : 0.92), tag: 0))
                if rich && (st == 0 || st == 6) {                       // a second voice, a chord tone or two below
                    plucks.append(Note(beat: b, dur: 3, midi: c.pluck[max(0, i - 2)], vel: v * 0.5, tag: 1))
                }
            } }
            for (st, len, up, v) in [(0, 0.7, 0, 0.9), (3, 0.6, 0, 0.7), (6, 0.9, 0, 0.85), (11, 0.6, 0, 0.7), (14, 0.45, c.over, 0.6)] where st == s {
                subs.append(Note(beat: b, dur: len, midi: c.root + up, vel: v, tag: 0))
            }
            pulses.append(Note(beat: b, dur: 0.25, midi: c.root + 12 + (s % 8 == 6 ? c.over : 0),
                               vel: [0.95, 0.35, 0.5, 0.8, 0.35, 0.5, 0.8, 0.35][s % 8] * 0.85, tag: 0))
            let walk = [0, 2, 3, 1, 4, 2, 3, 5]
            if rich || s % 4 != 0 {
                arps.append(Note(beat: b, dur: 0.6, midi: c.pluck[walk[(s + p * 3 + 16) % 8]],
                                 vel: (s % 3 == 0 ? 0.8 : 0.5) * (rich ? 1.0 : 0.75), tag: s))
            }
            if s % 4 == 2 { hats.append(Note(beat: b, dur: 0.1, midi: 0, vel: 0.8, tag: s)) }
            if s % 4 == 3 && rich || s == 9 { hats.append(Note(beat: b, dur: 0.1, midi: 0, vel: 0.36, tag: s)) }
            if s == 4 || s == 12 { ticks.append(Note(beat: b, dur: 0.2, midi: 0, vel: 0.85, tag: s / 4)) }
            if s == 7 || s == 13 || (s == 15 && p % 2 == 1) { ticks.append(Note(beat: b, dur: 0.2, midi: 1, vel: 0.42, tag: s)) }
        }
    }
    // Break: air, and one line.
    steps(.brk) { b, bar, s in
        let c = chordAt(b), p = phraseBar(.brk, bar)
        let turning = b >= stopOf(.brk) - BAR
        if p >= 0 { for (st, i, v) in (turning ? breakLine[2] : breakLine[p % 2]) where st == s {
            plucks.append(Note(beat: b, dur: 5, midi: c.pluck[i], vel: v * 0.88, tag: 2))
        } }
        if s == 12 { ticks.append(Note(beat: b, dur: 0.2, midi: 0, vel: 0.5, tag: 3)) }
    }
    if stopOf(.brk) - beatOf(.brk) >= 8 && hasBar(.back) { melts.append(Note(beat: beatOf(.back) - 6, dur: 6, midi: 38, vel: 0.9, tag: 1)) }
    for sp in spans where sp.kind == .brk {
        subs.append(Note(beat: sp.from, dur: sp.to - sp.from - 0.5, midi: sp.chord.root, vel: 0.24, tag: 1))
    }
    // The end: one low hit and a chord rolled upwards.
    let e = beatOf(.end)
    hits.append(Note(beat: e, dur: 8, midi: 38, vel: 0.70, tag: 2))
    kicks.append(Note(beat: e, dur: 1, midi: 33, vel: 0.8, tag: 1))
    subs.append(Note(beat: e, dur: 3, midi: 38, vel: 0.55, tag: 2))
    for (i, m) in Last.pluck.enumerated() {
        plucks.append(Note(beat: e + Double(i) * 0.25, dur: 6, midi: m, vel: [0.8, 0.7, 0.62, 0.6, 0.55, 0.3][i], tag: 2))
    }
    // What leads into each section.
    func lead(_ k: Kind, _ beats: Double, _ v: Double, tag: Int) {
        let t = beatOf(k); if stopOf(k) <= t { return }
        let d = min(beats, t); if d >= 1 { swells.append(Note(beat: t - d, dur: d, midi: chordAt(t).root, vel: v, tag: tag)) }
    }
    lead(.app, 2, 0.45, tag: 1); lead(.plucks, 4, 0.5, tag: 1); lead(.full, 4, 0.8, tag: 1)
    lead(.brk, 2, 0.35, tag: 1); lead(.back, 8, 1.0, tag: 1); lead(.end, 4, 0.7, tag: 1)
    if hasBar(.full) { hits.append(Note(beat: beatOf(.full), dur: 6, midi: chordAt(beatOf(.full)).root, vel: 0.5, tag: 1)) }
    if hasBar(.brk) { hits.append(Note(beat: beatOf(.brk), dur: 6, midi: 38, vel: 0.42, tag: 1)) }
    if hasBar(.back) { hits.append(Note(beat: beatOf(.back), dur: 6, midi: 38, vel: 0.72, tag: 1)) }
}
compose()

// MARK: - Notes as text, and a search for clashes

let pitchNames = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "G#", "A", "Bb", "B"]
func nameOf(_ m: Int) -> String { pitchNames[m % 12] + String(m / 12 - 1) }

func printNotes() {
    var clashes = 0
    var b = 0.0
    while b < endBeat {
        let z = b + BAR
        let here = spans.filter { $0.from < z && $0.to > b }
        let chords = here.map { "\($0.chord.name)" }.joined(separator: " | ")
        let pads = here.map { $0.chord.pad.map(nameOf).joined(separator: " ") }.joined(separator: " | ")
        let bass = Array(Set(subs.filter { $0.beat < z && $0.beat + $0.dur > b }.map(\.midi))).sorted().map(nameOf).joined(separator: " ")
        let line = plucks.filter { $0.beat >= b && $0.beat < z }.sorted { ($0.beat, $0.midi) < ($1.beat, $1.midi) }
            .map { "\(Int(($0.beat - b) * 4)):\(nameOf($0.midi))" }.joined(separator: " ")
        print(String(format: "bar %2d  %4.1fs  %-7@ %@", Int(b / BAR) + 1, b * BEAT, kindNames[kindAt(b)]! as NSString, chords))
        print("         pad \(pads)   bass \(bass.isEmpty ? "-" : bass)   line \(line.isEmpty ? "-" : line)")
        b = z
    }
    // Everything pitched with when it really rings (the glass for three beats after its start, the pads until the next chord).
    var all: [(String, Double, Double, Int)] = []
    for s in spans { for m in s.chord.pad { all.append(("pad", s.from, s.to, m)) } }
    for n in subs { all.append(("bass", n.beat, n.beat + n.dur, n.midi)) }
    for n in pulses { all.append(("pulse", n.beat, n.beat + min(0.5, n.dur), n.midi)) }
    for n in arps { all.append(("arp", n.beat, n.beat + 1, n.midi)) }
    for n in plucks { all.append(("pluck", n.beat, n.beat + 3, n.midi)) }
    let scale: Set<Int> = [2, 4, 5, 7, 9, 10, 0]
    var seen: [String: Int] = [:]
    for i in 0..<all.count {
        if !scale.contains(all[i].3 % 12) { print("out of the scale: \(all[i])"); clashes += 1 }
        for j in (i + 1)..<max(i + 1, all.count) {
            let x = all[i], y = all[j], over = min(x.2, y.2) - max(x.1, y.1), d = abs(x.3 - y.3)
            if over > 0.01 && (d == 1 || d == 13) {
                let k = [x, y].sorted { $0.3 < $1.3 }.map { "\($0.0) \(nameOf($0.3))" }.joined(separator: " with ")
                    + (d == 1 ? " (semitone)" : " (minor ninth)") + String(format: " at %.2fs for up to %.1f beats", max(x.1, y.1) * BEAT, over)
                seen[k, default: 0] += 1; clashes += 1
            }
        }
    }
    print(seen.isEmpty ? "no semitones, no minor ninths, all in D minor" : "clashes: \(clashes)")
    for (k, _) in seen.sorted(by: { $0.key < $1.key }) { print("  \(k)") }
}
if wantNotes { printNotes(); if outPath.isEmpty { exit(0) } }

// MARK: - Tools for sound

struct Rand {                                                   // SplitMix64
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func bits() -> UInt64 {
        s = s &+ 0x9E37_79B9_7F4A_7C15; var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(bits() >> 11) * (1.0 / 9007199254740992.0) }
    mutating func noise() -> Double { unit() * 2 - 1 }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
}

final class Bus {
    let l: UnsafeMutablePointer<Float>, r: UnsafeMutablePointer<Float>, n: Int
    init(_ n: Int) {
        self.n = n
        l = .allocate(capacity: n); r = .allocate(capacity: n)
        l.initialize(repeating: 0, count: n); r.initialize(repeating: 0, count: n)
    }
    deinit { l.deallocate(); r.deallocate() }
    @inline(__always) func add(_ i: Int, _ a: Double, _ b: Double) { l[i] += Float(a); r[i] += Float(b) }
}

let sineTable: UnsafeMutablePointer<Double> = {
    let p = UnsafeMutablePointer<Double>.allocate(capacity: 16385)
    for i in 0...16384 { p[i] = sin(2 * .pi * Double(i) / 16384) }
    return p
}()
/// Sine of a phase counted in turns, zero or more.
@inline(__always) func sine(_ turns: Double) -> Double {
    let x = (turns - turns.rounded(.down)) * 16384, i = Int(x), f = x - Double(i)
    return sineTable[i] + (sineTable[i + 1] - sineTable[i]) * f
}
@inline(__always) func hz(_ midi: Double) -> Double { 440 * pow(2, (midi - 69) / 12) }
@inline(__always) func db(_ x: Double) -> Double { pow(10, x / 20) }
@inline(__always) func smooth(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

/// A saw without aliases worth hearing: polyBLEP at 96 kHz.
struct Saw {
    var p: Double
    @inline(__always) mutating func next(_ dt: Double) -> Double {
        p += dt; if p >= 1 { p -= 1 }
        var y = 2 * p - 1
        if p < dt { let t = p / dt; y -= t + t - t * t - 1 }
        else if p > 1 - dt { let t = (p - 1) / dt; y -= t * t + t + t + 1 }
        return y
    }
}
/// State-variable filter (trapezoidal), safe to sweep.
struct SVF {
    var a = 0.0, b = 0.0, g = 0.0, k = 1.0, a1 = 0.0, a2 = 0.0, a3 = 0.0
    @inline(__always) mutating func set(_ f: Double, _ q: Double) {
        g = tan(.pi * min(f, SR * 0.45) / SR); k = 1 / q
        a1 = 1 / (1 + g * (g + k)); a2 = g * a1; a3 = g * a2
    }
    @inline(__always) mutating func run(_ x: Double) -> (low: Double, band: Double, high: Double) {
        let v3 = x - b, v1 = a1 * a + a2 * v3, v2 = b + a2 * a + a3 * v3
        a = 2 * v1 - a; b = 2 * v2 - b
        return (v2, v1, x - k * v1 - v2)
    }
}
struct Biquad {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0, z1 = 0.0, z2 = 0.0
    @inline(__always) mutating func run(_ x: Double) -> Double {
        let y = b0 * x + z1; z1 = b1 * x - a1 * y + z2; z2 = b2 * x - a2 * y; return y
    }
    enum Shape { case low, high, bell, lowShelf, highShelf }
    init() {}
    init(_ s: Shape, _ f: Double, _ q: Double, _ gain: Double = 0, sr: Double = SR) {
        let w = 2 * .pi * f / sr, c = cos(w), al = sin(w) / (2 * q), A = pow(10, gain / 40), r = 2 * A.squareRoot() * al
        var a0 = 1.0
        switch s {
        case .low: b0 = (1 - c) / 2; b1 = 1 - c; b2 = b0; a0 = 1 + al; a1 = -2 * c; a2 = 1 - al
        case .high: b0 = (1 + c) / 2; b1 = -(1 + c); b2 = b0; a0 = 1 + al; a1 = -2 * c; a2 = 1 - al
        case .bell: b0 = 1 + al * A; b1 = -2 * c; b2 = 1 - al * A; a0 = 1 + al / A; a1 = -2 * c; a2 = 1 - al / A
        case .lowShelf:
            b0 = A * ((A + 1) - (A - 1) * c + r); b1 = 2 * A * ((A - 1) - (A + 1) * c); b2 = A * ((A + 1) - (A - 1) * c - r)
            a0 = (A + 1) + (A - 1) * c + r; a1 = -2 * ((A - 1) + (A + 1) * c); a2 = (A + 1) + (A - 1) * c - r
        case .highShelf:
            b0 = A * ((A + 1) + (A - 1) * c + r); b1 = -2 * A * ((A - 1) + (A + 1) * c); b2 = A * ((A + 1) + (A - 1) * c - r)
            a0 = (A + 1) - (A - 1) * c + r; a1 = 2 * ((A - 1) - (A + 1) * c); a2 = (A + 1) - (A - 1) * c - r
        }
        b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0
    }
}
func equalise(_ bus: Bus, _ filters: [Biquad]) {
    for p in [bus.l, bus.r] { for f0 in filters { var f = f0; for i in 0..<bus.n { p[i] = Float(f.run(Double(p[i]))) } } }
}
/// A value for each section, gliding from one to the next over `glide` seconds that end just after the change.
func scene(_ v: [Kind: Double], glide: Double) -> (Int) -> Double {
    let points = Kind.allCases.filter { stopOf($0) > beatOf($0) }.map { (beatOf($0) * BEAT, v[$0] ?? 0) }
    return { i in
        let t = Double(i) / SR
        var y = points[0].1
        for (s, x) in points.dropFirst() where t > s - glide * 0.6 { y += (x - y) * smooth((t - s + glide * 0.6) / glide) }
        return y
    }
}

// MARK: - The instruments

/// Soft and tactile: a sine that falls to A1, rounded, with a small felt knock. It starts at zero on the beat's own sample.
func playKick(_ bus: Bus) {
    var rng = Rand(11)
    for n in kicks {
        let s = at(n.beat), soft = n.tag == 1, len = Int(0.55 * SR)
        var ph = 0.0, lp = SVF(); lp.set(soft ? 900 : 2400, 0.7)
        for j in 0..<len where s + j < N {
            let t = Double(j) / SR
            let f = 52 + (soft ? 60 : 115) * exp(-t / 0.020) + 26 * exp(-t / 0.07)
            ph += f / SR
            let body = tanh(1.7 * sine(ph) * exp(-t / (soft ? 0.12 : 0.15))) / 0.935
            let knock = lp.run(rng.noise()).low * exp(-t / 0.0035) * (soft ? 0.10 : 0.30) * min(1, t / 0.0004)
                + sine(410 * t) * exp(-t / 0.009) * (soft ? 0.05 : 0.14)
            let y = (body + knock) * n.vel * (1 - smooth((t - 0.38) / 0.16))
            bus.add(s + j, y, y)
        }
    }
}

/// Warm sub: one voice, gliding, with enough second and third harmonic to be heard on a laptop.
func playSub(_ bus: Bus) {
    let list = subs.sorted { $0.beat < $1.beat }
    var idx = -1, f = hz(38), amp = 0.0, ph = 0.0, lp = SVF()
    lp.set(420, 0.6)
    for i in 0..<N {
        while idx + 1 < list.count && at(list[idx + 1].beat) <= i { idx += 1 }
        var goal = 0.0, rate = 0.07
        if idx >= 0 {
            let n = list[idx], t = Double(i - at(n.beat)) / SR, d = n.dur * BEAT
            f += (hz(Double(n.midi)) - f) * (1 - exp(-1 / (0.018 * SR)))
            if t < d {
                goal = n.vel; rate = n.tag == 1 ? 0.35 : n.tag == 2 ? 0.03 : 0.010
                if n.tag == 1 { goal *= 0.72 + 0.28 * sine(t / 4 + 0.75) }
                if n.tag == 0 { goal *= 0.62 + 0.38 * exp(-t / 0.22) }
            } else { rate = n.tag == 2 ? 0.45 : n.tag == 1 ? 0.16 : 0.045 }
        }
        amp += (goal - amp) * (1 - exp(-1 / (rate * SR)))
        ph += f / SR; if ph > 1 { ph -= 1 }
        let x = sine(ph) * 1.5 + 0.22
        let y = lp.run(tanh(x) - tanh(0.22)).low * amp
        bus.add(i, y, y)
    }
}

/// The pulse: two detuned saws a side through a filter that closes at once.
func playPulse(_ bus: Bus) {
    var rng = Rand(23)
    let open = scene([.intro: 600, .app: 900, .plucks: 1200, .full: 1900, .brk: 600, .back: 2500, .end: 600], glide: 3)
    for n in pulses {
        let s = at(n.beat), len = Int(0.42 * SR), f = hz(Double(n.midi))
        var o = (0..<4).map { _ in Saw(p: rng.unit()) }
        let d = [0.9968, 1.0021, 0.9981, 1.0034].map { f * $0 / SR }
        var a = SVF(), b = SVF(), a2 = SVF(), b2 = SVF(), sub = 0.0
        let top = open(s) * (0.5 + 0.7 * n.vel)
        for j in 0..<len where s + j < N {
            let t = Double(j) / SR
            if j % 8 == 0 { let c = 150 + top * exp(-t / 0.055); a.set(c, 0.9); b.set(c, 0.9); a2.set(c * 1.5, 0.6); b2.set(c * 1.5, 0.6) }
            sub += f / SR
            let e = min(1, t / 0.002) * exp(-t / 0.10) * (1 - smooth((t - 0.32) / 0.1)) * n.vel
            let c = 0.35 * sine(sub)
            let x = a2.run(a.run((o[0].next(d[0]) + o[1].next(d[1])) * 0.5 + c).low).low
            let y = b2.run(b.run((o[2].next(d[2]) + o[3].next(d[3])) * 0.5 + c).low).low
            bus.add(s + j, x * e, y * e)
        }
    }
}

/// Pads: eight drifting saws for each note, four a side, behind a slow filter; each chord breathes in and out.
func playPad(_ bus: Bus) {
    var rng = Rand(37)
    let cut = scene([.intro: 600, .app: 800, .plucks: 1000, .full: 1500, .brk: 1300, .back: 2100, .end: 1500], glide: 4)
    let vol = scene([.intro: 0.70, .app: 0.72, .plucks: 0.74, .full: 0.95, .brk: 1.05, .back: 1.12, .end: 0.95], glide: 1.5)
    for sp in spans {
        let isEnd = sp.kind == .end, first = sp.from == 0
        let s = at(sp.from), hold = isEnd ? 0.9 : (sp.to - sp.from) * BEAT
        let rel = isEnd ? 0.85 : 0.32, attack = first ? 1.6 : isEnd ? 0.10 : 0.34
        let total = Int((hold + rel * 6) * SR)
        let notes = sp.chord.pad, per = 4
        var osc: [Saw] = [], inc: [Double] = [], drift: [Double] = [], gain: [Double] = []
        for (k, m) in notes.enumerated() { for side in 0..<2 { for v in 0..<per {
            osc.append(Saw(p: rng.unit()))
            let cents = [-8.5, -2.6, 3.1, 8.0][v] * (side == 0 ? 1 : -0.93) + rng.range(-1, 1)
            inc.append(hz(Double(m)) * pow(2, cents / 1200) / SR); drift.append(rng.unit())
            gain.append((k == 0 ? 0.85 : k == notes.count - 1 ? 0.8 : 1.0) / Double(per) / Double(notes.count).squareRoot())
        } } }
        var f = [SVF(), SVF(), SVF(), SVF()]
        let lfo = rng.unit(), count = osc.count
        osc.withUnsafeMutableBufferPointer { o in inc.withUnsafeBufferPointer { inc in gain.withUnsafeBufferPointer { gain in
            var level = 0.0, wob = [Double](repeating: 1, count: count)
            for j in 0..<total where s + j < N {
                let t = Double(j) / SR
                if j % 32 == 0 {
                    let up = smooth(t / attack), down = t > hold ? exp(-(t - hold) / rel) : 1
                    level = up * down
                    let slow = 1 + 0.32 * sine(t * 0.11 + lfo) + 0.12 * sine(t * 0.27 + lfo * 3)
                    let c = max(120, cut(s + j) * slow * (0.55 + 0.45 * up) * (0.6 + 0.4 * down))
                    f[0].set(c, 0.62); f[1].set(c * 1.04, 0.62); f[2].set(c * 1.5, 0.9); f[3].set(c * 1.56, 0.9)
                    for q in 0..<count { wob[q] = 1 + 0.0011 * sine(t * (0.13 + 0.05 * drift[q]) + drift[q]) }
                    level *= vol(s + j) * (1 - smooth((t - hold - rel * 5) / rel))
                }
                var a = 0.0, b = 0.0
                for q in 0..<count {
                    let y = o[q].next(inc[q] * wob[q]) * gain[q]
                    if (q / per) & 1 == 0 { a += y } else { b += y }
                }
                bus.add(s + j, f[2].run(f[0].run(a).low).low * level, f[3].run(f[1].run(b).low).low * level)
            }
        } } }
    }
}

/// Breath: noise blown through narrow filters tuned to the chord, an octave or two up.
func playBreath(_ bus: Bus) {
    var rng = Rand(53)
    let vol = scene([.intro: 0.9, .app: 0.6, .plucks: 0.6, .full: 0.6, .brk: 0.9, .back: 0.8, .end: 0.8], glide: 1.5)
    for sp in spans {
        let isEnd = sp.kind == .end
        let s = at(sp.from), hold = isEnd ? 1.6 : (sp.to - sp.from) * BEAT, rel = isEnd ? 0.9 : 0.45
        let total = Int((hold + rel * 6) * SR)
        var bank: [(SVF, SVF, Double, Double)] = []
        for m in sp.chord.pad.dropFirst() { for up in [12.0, 24.0] {
            var x = SVF(), y = SVF(); let f = hz(Double(m) + up)
            x.set(f * 0.9985, 34); y.set(f * 1.0015, 34)
            bank.append((x, y, up == 12 ? 1.0 : 0.22, rng.unit()))
        } }
        var hiL = SVF(), hiR = SVF(), topL = SVF(), topR = SVF(), air = 0.0
        hiL.set(5600, 0.6); hiR.set(5900, 0.6); topL.set(12000, 0.6); topR.set(12500, 0.6)
        var pl = 0.0, pr = 0.0, lev = [Double](repeating: 0, count: bank.count)
        bank.withUnsafeMutableBufferPointer { bank in
            for j in 0..<total where s + j < N {
                let t = Double(j) / SR
                if j % 32 == 0 {
                    let e = smooth(t / (isEnd ? 0.25 : 0.7)) * (t > hold ? exp(-(t - hold) / rel) : 1) * vol(s + j) * (1 - smooth((t - hold - rel * 5) / rel))
                    air = e * 0.040 * (0.7 + 0.3 * sine(t * 0.125 + 0.75))
                    for q in 0..<bank.count { lev[q] = e * bank[q].2 * (0.65 + 0.35 * sine(t * (0.19 + 0.07 * bank[q].3) + bank[q].3)) }
                }
                let wl = rng.noise(), wr = rng.noise()
                pl += (wl - pl) * 0.35; pr += (wr - pr) * 0.35
                var a = topL.run(hiL.run(wl).high).low * air, b = topR.run(hiR.run(wr).high).low * air
                for q in 0..<bank.count { a += bank[q].0.run(pl).band * lev[q]; b += bank[q].1.run(pr).band * lev[q] }
                bus.add(s + j, a * 0.32, b * 0.32)
            }
        }
    }
}

/// Glass: partials of a struck bowl, a drop of FM at the front, and a pitch that settles and then wavers like liquid.
let glassRatio = [1.0, 2.0012, 3.0110, 4.1680, 5.4300, 7.0900]
let glassLevel = [1.0, 0.34, 0.21, 0.16, 0.115, 0.065]
let glassDecay = [0.78, 0.36, 0.24, 0.150, 0.095, 0.055]
func strike(_ bus: Bus, _ s: Int, midi: Int, vel: Double, pan: Double, ring: Double, bright: Double, rng: inout Rand) {
    let f = hz(Double(midi)), scale = pow(440 / f, 0.35) * ring
    let gl = (0.5 * (1 - pan)).squareRoot() * 1.414, gr = (0.5 * (1 + pan)).squareRoot() * 1.414
    var phL = [Double](repeating: 0, count: 6), phR = phL
    for k in 1..<6 { phL[k] = rng.unit(); phR[k] = rng.unit() }
    let w = rng.unit(), wr = rng.range(3.6, 4.8)
    var fm = 0.0, amp = glassLevel.enumerated().map { $1 * vel * ($0 == 0 ? 1 : pow(bright * (0.5 + 0.5 * vel), Double($0) * 0.5)) }
    let fall = glassDecay.map { exp(-1 / ($0 * scale * SR)) }
    var touch = SVF(), touch2 = SVF(); touch.set(5200, 0.7); touch2.set(11000, 0.6)
    let len = min(N - s, Int(glassDecay[0] * scale * 6.6 * SR))
    if len <= 0 { return }
    for j in 0..<len {
        let t = Double(j) / SR
        let bend = 1 + 0.010 * exp(-t / 0.018) + 0.0016 * sine(t * wr + w) * (1 - exp(-t / 0.45))
        let inc = f * bend / SR
        fm += inc * 2
        let mod = 0.13 * bright * vel * exp(-t / 0.055) * sine(fm)
        let on = min(1, t / 0.0011), off = 1 - smooth((Double(j) / Double(len) - 0.85) / 0.15)
        var a = 0.0, b = 0.0
        for k in 0..<6 where amp[k] > 1e-5 {
            let apart = k == 0 ? 0 : 0.0005                   // the fundamental is one and the same on both sides, for mono
            phL[k] += inc * glassRatio[k] * (1 - apart); phR[k] += inc * glassRatio[k] * (1 + apart)
            let m = k == 0 ? mod + 1 : 1
            a += amp[k] * sine(phL[k] + m); b += amp[k] * sine(phR[k] + m)
            amp[k] *= fall[k]
        }
        let e = on * off
        if t < 0.03 {                                         // the fingertip on the glass
            let c = touch2.run(touch.run(rng.noise()).high).low * vel * bright * 0.16 * exp(-t / 0.0032)
            a += c; b += c
        }
        bus.add(s + j, a * e * gl, b * e * gr)
    }
}
/// Echoes a dotted eighth apart, crossing sides, each one darker.
func echo(_ bus: Bus, beats: Double, feedback: Double, level: Double) {
    let d = at(beats), size = d + 1024
    var a = [Double](repeating: 0, count: size), b = a, w = 0
    var hl = Biquad(.high, 280, 0.7), hr = hl, ll = Biquad(.low, 2600, 0.6), lr = ll
    for i in 0..<N {
        let m = 60 + 40 * sine(Double(i) / SR * 0.31), mi = Int(m), fr = m - Double(mi)
        func tap(_ x: [Double]) -> Double {
            let p = (w - d + 100 - mi + 2 * size) % size, q = (p + size - 1) % size
            return x[p] + (x[q] - x[p]) * fr
        }
        let ea = tap(a), eb = tap(b)
        let x = Double(bus.l[i]), y = Double(bus.r[i])
        a[w] = ll.run(hl.run((x + y) * 0.42 + eb * feedback)); b[w] = lr.run(hr.run(ea * 0.86))
        w += 1; if w == size { w = 0 }
        bus.add(i, ea * level, eb * level)
    }
}
func playPlucks(_ bus: Bus) {
    var rng = Rand(71), side = 1.0
    for n in plucks {
        side = -side
        let pan = n.tag == 1 ? -side * 0.55 : side * rng.range(0.12, 0.34)
        strike(bus, at(n.beat), midi: n.midi, vel: n.vel, pan: pan, ring: n.tag == 2 ? 1.7 : 1.0, bright: n.tag == 1 ? 0.6 : 1.0, rng: &rng)
    }
    echo(bus, beats: 0.75, feedback: 0.46, level: 0.44)
}
func playArp(_ bus: Bus) {
    var rng = Rand(89)
    for n in arps {
        let pan = 0.62 * sine(n.beat / 6)
        strike(bus, at(n.beat), midi: n.midi, vel: n.vel * 0.7, pan: pan, ring: 0.22, bright: 0.42, rng: &rng)
    }
    echo(bus, beats: 0.5, feedback: 0.3, level: 0.25)
}

/// Ticks: tiny struck metal, above the voice. Hats: a breath of noise higher still.
func playTicks(_ bus: Bus) {
    var rng = Rand(97)
    for n in ticks {
        let s = at(n.beat), base = [4990.0, 6270, 4450, 7040][n.tag % 4] * rng.range(0.99, 1.01)
        let pan = [0.35, -0.45, 0.6, -0.25][(n.tag + n.midi) % 4]
        let p = (0..<4).map { _ in rng.unit() }
        for j in 0..<Int(0.22 * SR) where s + j < N {
            let t = Double(j) / SR
            var y = 0.0
            y += sine(base * t + p[0]) * exp(-t / 0.026)
            y += 0.7 * sine(base * 1.347 * t + p[1]) * exp(-t / 0.017)
            y += 0.4 * sine(base * 1.709 * t + p[2]) * exp(-t / 0.010)
            y += 0.55 * sine(1174.7 * t) * exp(-t / 0.007)           // the wood under the metal
            y *= n.vel * min(1, t / 0.0005) * (1 - smooth((t - 0.16) / 0.06)) * 0.23
            bus.add(s + j, y * (1 - pan * 0.7), y * (1 + pan * 0.7))
        }
    }
    for n in hats {
        let s = at(n.beat)
        var a = SVF(), b = SVF(), c = SVF(), d = SVF()
        a.set(7600, 0.8); b.set(7900, 0.8); c.set(12500, 0.6); d.set(12500, 0.6)
        let dec = n.vel > 0.5 ? 0.030 : 0.014
        for j in 0..<Int(0.2 * SR) where s + j < N {
            let t = Double(j) / SR, m = rng.noise() * 0.5
            let e = n.vel * min(1, t / 0.0015) * exp(-t / dec) * (1 - smooth((t - 0.14) / 0.06)) * 0.42
            bus.add(s + j, c.run(a.run(rng.noise() + m).high).low * e, d.run(b.run(rng.noise() + m).high).low * e)
        }
    }
}

/// Hits: a deep drop with a low bowl of metal ringing in the key above it.
func playHits(_ bus: Bus) {
    var rng = Rand(113)
    // D, A, D, A, E, A, D', E' over the root, each a pair that beats slowly
    let ratio = [2.0, 2.997, 4.003, 5.993, 8.980, 11.99], level = [0.55, 0.42, 0.34, 0.20, 0.13, 0.05], decay = [1.9, 1.7, 1.35, 1.0, 0.75, 0.45]
    for n in hits {
        let s = at(n.beat), f = n.midi >= 36 ? hz(Double(n.midi) - 12) : hz(Double(n.midi)), long = n.tag != 1
        let f0 = n.midi == 38 ? f : hz(38 - 12)
        var ph = 0.0, thud = SVF(), pl = (0..<12).map { _ in rng.unit() }, pr = pl
        for k in 0..<12 { pr[k] = pl[k] + rng.range(-0.08, 0.08) }
        thud.set(260, 0.8)
        var sl = SVF(), sr = SVF()
        for j in 0..<Int((long ? 7.0 : 5.0) * SR) where s + j < N {
            let t = Double(j) / SR
            // Falls to D1, an octave under the bass; the D2 above it is what small speakers play.
            ph += (f0 + 70 * exp(-t / 0.045) + 14 * exp(-t / 0.25)) / SR
            let drop = tanh(1.5 * sine(ph) * exp(-t / (long ? 0.62 : 0.34)) * min(1, t / 0.002)) * 0.95
            let boom = thud.run(rng.noise()).low * exp(-t / 0.05) * 0.5 * min(1, t / 0.001)
            var a = 0.0, b = 0.0
            for k in 0..<6 {
                let slide = 1 + 0.006 * exp(-t / 0.35)
                let e = level[k] * exp(-t / (decay[k] * (long ? 1 : 0.7))), g = f0 * ratio[k] * slide / SR
                pl[k] += g * 0.9992; pl[k + 6] += g * 1.0011; pr[k] += g * 1.0008; pr[k + 6] += g * 0.9988
                a += e * (sine(pl[k]) + sine(pl[k + 6])) * 0.5; b += e * (sine(pr[k]) + sine(pr[k + 6])) * 0.5
            }
            if j % 16 == 0 { let c = 260 + 1500 * exp(-t / 0.5) * (1 + 0.35 * sine(t * 0.9)); sl.set(c, 1.1); sr.set(c * 1.07, 1.1) }
            let bloom = min(1, t / 0.012), out = 1 - smooth((t - (long ? 5.8 : 4.0)) / 1.0)
            let x = drop + boom
            bus.add(s + j, (x + sl.run(a).low * bloom * 0.75) * n.vel * out, (x + sr.run(b).low * bloom * 0.75) * n.vel * out)
        }
    }
}

/// Swells: dark air opening, and glass played backwards, both stopping on the beat they lead to.
func playSwells(_ bus: Bus) {
    var rng = Rand(131)
    for n in swells {
        let s = at(n.beat), stop = at(n.beat + n.dur), len = stop - s, T = Double(len) / SR
        var a = SVF(), b = SVF(), a2 = SVF(), b2 = SVF()
        var o = (0..<4).map { _ in Saw(p: rng.unit()) }
        let f = hz(Double(n.midi)), top = 500 + 900 * n.vel
        for j in 0..<len where s + j < N {
            let x = Double(j) / Double(len), left = Double(len - j) / SR
            if j % 16 == 0 {
                let c = 110 * pow(top / 110, x * x)
                a.set(c, 1.2); b.set(c * 1.05, 1.2); a2.set(c * 1.4, 0.7); b2.set(c * 1.47, 0.7)
            }
            let e = pow(x, 2.6) * smooth(left / 0.018) * n.vel
            let l = rng.noise() * 0.9 + (o[0].next(f * 0.997 / SR) + o[1].next(f * 1.504 / SR)) * 0.30
            let r = rng.noise() * 0.9 + (o[2].next(f * 1.003 / SR) + o[3].next(f * 1.497 / SR)) * 0.30
            bus.add(s + j, a2.run(a.run(l).low).low * e, b2.run(b.run(r).low).low * e)
        }
        if n.tag == 1 {
            let c = chordAt(n.beat + n.dur)
            for (i, m) in [c.pluck[2], c.pluck[4]].enumerated() {
                let g = hz(Double(m)); var p = 0.0, q = rng.unit()
                for j in 0..<len where s + j < N {
                    let left = Double(len - j) / SR, t = Double(j) / SR
                    let e = exp(-left / (0.16 * T.squareRoot() + 0.08)) * smooth(left / 0.012) * smooth(t / 0.2) * n.vel * 0.13
                    p += g * 0.9993 / SR; q += g * 1.0007 / SR
                    let up = 0.25 * exp(-left / 0.06)
                    let x = sine(p) + up * sine(p * 2) + up * 0.5 * sine(p * 3.01), y = sine(q) + up * sine(q * 2) + up * 0.5 * sine(q * 3.01)
                    bus.add(s + j, x * e * (i == 0 ? 1.2 : 0.7), y * e * (i == 0 ? 0.7 : 1.2))
                }
            }
        }
    }
}

/// Melt: a dozen metal voices that start scattered and run together into the chord, the way the title does.
func playMelt(_ bus: Bus) {
    var rng = Rand(173)
    for n in melts {
        let s = at(n.beat), T = n.dur * BEAT, arrive = n.tag == 1, c = chordAt(n.beat + n.dur)
        let fallS = arrive ? 0.7 : 1.1, len = Int((T + fallS * 6) * SR)
        var goals = [c.root + 24, c.root + 31]
        if c.over != 7 { goals[1] = c.root + 24 + c.over }
        goals += c.pad.dropFirst(); goals += c.pluck.suffix(4); goals += [c.pluck[2] + 12]
        for (i, m) in goals.enumerated() {
            let away = (i % 2 == 0 ? 1.0 : -1.0) * rng.range(2.5, 7), late = rng.range(0.75, 1), w = rng.range(0.17, 0.33), w0 = rng.unit()
            let pan = 0.8 * (Double(i) / Double(goals.count - 1) * 2 - 1) * (i % 2 == 0 ? 1 : -1), g = pow(0.86, Double(max(0, m - 60)) / 4)
            var p = rng.unit(), q = rng.unit(), pm = rng.unit(), f = 0.0, lev = 0.0, ix = 0.0
            for j in 0..<len where s + j < N {
                let t = Double(j) / SR
                if j % 16 == 0 {
                    let x = min(1, t / (T * late)), run = 1 - x * x * (3 - 2 * x)
                    f = hz(Double(m) + away * run * run + 0.05 * sine(t * w * 4 + w0)) / SR
                    let up = arrive ? pow(min(1, t / T), 2.2) : smooth(t / 0.5), down = t > T ? exp(-(t - T) / fallS) : 1
                    lev = up * down * n.vel * g * (0.7 + 0.3 * sine(t * w * 2 + w0)) * (1 - smooth((t - T - fallS * 5) / fallS))
                    ix = 0.05 + 0.10 * run + 0.05 * sine(t * w + w0)
                }
                p += f * 0.9994; q += f * 1.0006; pm += f * 3.007
                let mod = ix * sine(pm) + 1
                bus.add(s + j, sine(p + mod) * lev * (1 - pan) * 0.5, sine(q + mod) * lev * (1 + pan) * 0.5)
            }
        }
    }
}

/// Accents for cuts: a drop that falls into liquid metal. A bubble's pitch rises as it closes; the ring is tuned to the chord.
func playAccents(_ bus: Bus) {
    var rng = Rand(151)
    for (i, when) in accents.sorted().enumerated() where when >= 0 && when < length {
        let s = Int((when * SR).rounded()), c = chordAt(when / BEAT)
        let f = hz(Double(c.pluck[2])), pan = i % 2 == 0 ? 0.3 : -0.3
        var ph = 0.0, p = (0..<8).map { _ in rng.unit() }
        let ratio = [2.0, 2.997, 5.43, 8.21], lev = [0.30, 0.20, 0.10, 0.05], dec = [0.42, 0.30, 0.12, 0.05]
        for j in 0..<Int(2.2 * SR) where s + j < N {
            let t = Double(j) / SR
            ph += f * (0.62 + 0.38 * (1 - exp(-t / 0.028))) / SR
            let drop = sine(ph) * exp(-t / 0.075) * min(1, t / 0.0015)
            var a = 0.0, b = 0.0
            for k in 0..<4 {
                let e = lev[k] * exp(-t / dec[k]); p[k] += f * ratio[k] * 0.9994 / SR; p[k + 4] += f * ratio[k] * 1.0006 / SR
                a += e * sine(p[k]); b += e * sine(p[k + 4])
            }
            let e = min(1, t / 0.004) * (1 - smooth((t - 1.7) / 0.5))
            bus.add(s + j, (drop + a * e) * (1 - pan), (drop + b * e) * (1 + pan))
        }
    }
}

// MARK: - The room: sixteen delay lines feeding each other, each one drifting

func reverb(_ input: Bus, into out: Bus, rt: Double, damp: Double, predelay: Double) {
    let ms = [31.7, 34.9, 38.3, 41.9, 45.1, 49.3, 53.9, 57.7, 61.3, 65.9, 70.1, 74.9, 79.3, 84.1, 88.7, 94.3]
    let size = 16384, mask = size - 1
    let mem = UnsafeMutablePointer<Float>.allocate(capacity: 16 * size); mem.initialize(repeating: 0, count: 16 * size)
    defer { mem.deallocate() }
    let base = ms.map { $0 * SR / 1000 }
    let decay = ms.map { pow(10, -3 * ($0 / 1000) / rt) }
    let dk = 1 - exp(-2 * .pi * damp / SR), lowk = 1 - exp(-2 * .pi * 130 / SR)
    func row(_ x: [Double]) -> UnsafeMutablePointer<Double> { let p = UnsafeMutablePointer<Double>.allocate(capacity: 16); p.initialize(from: x, count: 16); return p }
    let zero = [Double](repeating: 0, count: 16), lp = row(zero), lo = row(zero), v = row(zero), read = row(base), step = row(zero), g = row(decay)
    defer { for p in [lp, lo, v, read, step, g] { p.deallocate() } }
    // Diffusers ahead of the lines
    let ap = [4.77, 3.59, 12.73, 9.31].map { Int($0 * SR / 1000) }, ap2 = [4.95, 3.41, 12.21, 9.77].map { Int($0 * SR / 1000) }
    typealias Ring = (mem: UnsafeMutablePointer<Float>, n: Int, i: Int)
    func ring(_ n: Int) -> Ring { let p = UnsafeMutablePointer<Float>.allocate(capacity: n); p.initialize(repeating: 0, count: n); return (p, n, 0) }
    let al = UnsafeMutablePointer<Ring>.allocate(capacity: 4), ar = UnsafeMutablePointer<Ring>.allocate(capacity: 4)
    al.initialize(from: ap.map(ring), count: 4); ar.initialize(from: ap2.map(ring), count: 4)
    defer { for k in 0..<4 { al[k].mem.deallocate(); ar[k].mem.deallocate() }; al.deallocate(); ar.deallocate() }
    let pre = Int(predelay * SR), pre2 = pre + Int(0.0037 * SR)
    var hl = Biquad(.high, 170, 0.6), hr = hl, tl = Biquad(.low, 7500, 0.6), tr = tl
    @inline(__always) func diffuse(_ x: Double, _ b: UnsafeMutablePointer<Ring>) -> Double {
        var x = x
        for k in 0..<4 {
            let gk = k < 2 ? 0.72 : 0.62, d = Double(b[k].mem[b[k].i]), y = d - gk * x
            b[k].mem[b[k].i] = Float(x + gk * y); b[k].i += 1; if b[k].i == b[k].n { b[k].i = 0 }
            x = y
        }
        return x
    }
    for n in 0..<N {
        if n % 64 == 0 {                                      // drift, a straight line between one point and the next
            let t = Double(n + 64) / SR
            for k in 0..<16 {
                let to = base[k] + 11 * sine(t * (0.21 + 0.043 * Double(k)) + Double(k) * 0.37)
                step[k] = (to - read[k]) / 64
            }
        }
        let x = n >= pre ? tl.run(hl.run(Double(input.l[n - pre]))) : 0, y = n >= pre2 ? tr.run(hr.run(Double(input.r[n - pre2]))) : 0
        let a = diffuse(x, al), b = diffuse(y, ar)
        var L = 0.0, R = 0.0
        for k in 0..<16 {
            read[k] += step[k]
            let d = Int(read[k]), f = Double(read[k]) - Double(d), m = mem + k * size
            let p0 = Double(m[(n - d + size) & mask]), p1 = Double(m[(n - d - 1 + size) & mask])
            let s = p0 + (p1 - p0) * f
            lp[k] += (s - lp[k]) * dk
            lo[k] += (lp[k] - lo[k]) * lowk
            let z = (lp[k] - 0.18 * lo[k]) * g[k]             // treble dies first, then the bass, so the tail never booms
            v[k] = z
            let sign = (k >> 1) & 1 == 0 ? 1.0 : -1.0
            if k & 1 == 0 { L += z * sign } else { R += z * sign }
        }
        var h = 8
        while h > 0 {                                         // Hadamard
            var i = 0
            while i < 16 { for j in i..<(i + h) { let p = v[j], q = v[j + h]; v[j] = p + q; v[j + h] = p - q }; i += 2 * h }
            h >>= 1
        }
        for k in 0..<16 {
            let inj = (k & 1 == 0 ? a : b) * ((k >> 2) & 1 == 0 ? 0.5 : -0.5)
            (mem + k * size)[n & mask] = Float(v[k] * 0.25 + inj)
        }
        out.l[n] = Float(L * 0.5); out.r[n] = Float(R * 0.5)
    }
}

// MARK: - Loudness (BS.1770) and true peak

func loudness(_ l: [Float], _ r: [Float], sr: Double = OUT_SR, from: Int = 0, to: Int? = nil) -> Double {
    var s1 = Biquad(), h1 = Biquad()
    s1.b0 = 1.53512485958697; s1.b1 = -2.69169618940638; s1.b2 = 1.19839281085285; s1.a1 = -1.69065929318241; s1.a2 = 0.73248077421585
    h1.b0 = 1; h1.b1 = -2; h1.b2 = 1; h1.a1 = -1.99004745483398; h1.a2 = 0.99007225036621
    var s2 = s1, h2 = h1
    let hop = Int(sr / 10), end = to ?? l.count
    var parts: [Double] = [], acc = 0.0, c = 0
    for i in from..<end {
        let a = h1.run(s1.run(Double(l[i]))), b = h2.run(s2.run(Double(r[i])))
        acc += a * a + b * b; c += 1
        if c == hop { parts.append(acc / Double(hop)); acc = 0; c = 0 }
    }
    if parts.count < 4 { return -70 }
    let blocks = (0..<(parts.count - 3)).map { (parts[$0] + parts[$0 + 1] + parts[$0 + 2] + parts[$0 + 3]) / 4 }
    let lu = { (x: Double) in -0.691 + 10 * log10(max(x, 1e-12)) }
    let one = blocks.filter { lu($0) > -70 }; if one.isEmpty { return -70 }
    let gate = lu(one.reduce(0, +) / Double(one.count)) - 10
    let two = one.filter { lu($0) > gate }
    return lu(two.reduce(0, +) / Double(two.count))
}
/// Four times oversampled, 48 taps a phase.
let peakTaps: [[Double]] = (0..<4).map { p in
    var h = (0..<48).map { i -> Double in
        let x = Double(i) - 23 - Double(p) / 4
        let w = 0.5 + 0.5 * cos(.pi * x / 24.5)
        return (abs(x) < 1e-9 ? 1 : sin(.pi * x) / (.pi * x)) * w
    }
    let s = h.reduce(0, +); h = h.map { $0 / s }; return h
}
func truePeaks(_ x: [Float]) -> [Float] {
    var out = [Float](repeating: 0, count: x.count)
    for i in 0..<x.count {
        var m = abs(Double(x[i]))
        if m > 0.35 { for p in 1..<4 {
            var y = 0.0
            for k in 0..<48 { let j = i - 23 + k; if j >= 0 && j < x.count { y += Double(x[j]) * peakTaps[p][k] } }
            m = max(m, abs(y))
        } }
        out[i] = Float(m)
    }
    return out
}
/// Looks 3 ms ahead, so the gain is already down when the peak arrives; the curve is smooth on both sides.
func limit(_ l: inout [Float], _ r: inout [Float], ceiling: Double) -> Double {
    let pl = truePeaks(l), pr = truePeaks(r), n = l.count, w = 144
    var need = [Double](repeating: 1, count: n), lowest = 1.0
    for i in 0..<n { let p = Double(max(pl[i], pr[i])); if p > ceiling { need[i] = ceiling / p; lowest = min(lowest, need[i]) } }
    if lowest >= 1 { return 0 }
    var held = need
    for i in 0..<n where need[i] < 1 { for j in max(0, i - w)...min(n - 1, i + w) { held[j] = min(held[j], need[i]) } }
    var g = 1.0; let back = 1 - exp(-1 / (0.09 * OUT_SR))      // release
    for i in 0..<n { g = held[i] < g ? held[i] : g + (held[i] - g) * back; held[i] = g }
    for _ in 0..<2 {                                          // two boxes inside the hold window: no corners
        var pre = [0.0]; pre.reserveCapacity(n + 1); for v in held { pre.append(pre.last! + v) }
        let h = w / 2 - 1
        for i in 0..<n { let a = max(0, i - h), b = min(n - 1, i + h); held[i] = (pre[b + 1] - pre[a]) / Double(b - a + 1) }
    }
    for i in 0..<n { l[i] *= Float(held[i]); r[i] *= Float(held[i]) }
    return 20 * log10(lowest)
}

// MARK: - The mix

struct Track {
    let name: String, play: (Bus) -> Void
    let gain: Double, send: Double, duck: Double              // dB, amount to the room, how far the kick pushes it down
    let eq: [Biquad]
}
let tracks: [Track] = [
    Track(name: "kick", play: playKick, gain: -9.5, send: 0.02, duck: 0, eq: []),
    Track(name: "sub", play: playSub, gain: -12.5, send: 0, duck: 0.7, eq: []),
    Track(name: "pulse", play: playPulse, gain: -6.0, send: 0.10, duck: 0.35, eq: [Biquad(.high, 95, 0.7)]),
    Track(name: "pad", play: playPad, gain: -9.5, send: 0.32, duck: 0.45, eq: [Biquad(.high, 140, 0.7), Biquad(.bell, 300, 0.9, -2.5)]),
    Track(name: "breath", play: playBreath, gain: -13.5, send: 0.6, duck: 0.35, eq: [Biquad(.high, 300, 0.7), Biquad(.bell, 2300, 0.7, -4)]),
    Track(name: "plucks", play: playPlucks, gain: -16.5, send: 0.36, duck: 0.12, eq: [Biquad(.high, 180, 0.7), Biquad(.bell, 620, 0.7, -2), Biquad(.bell, 2200, 0.8, -2.5), Biquad(.highShelf, 4200, 0.7, 4)]),
    Track(name: "arp", play: playArp, gain: -19.5, send: 0.35, duck: 0.2, eq: [Biquad(.high, 250, 0.7), Biquad(.bell, 2400, 0.8, -3)]),
    Track(name: "ticks", play: playTicks, gain: -15.0, send: 0.22, duck: 0, eq: [Biquad(.high, 700, 0.7)]),
    Track(name: "hits", play: playHits, gain: -10.5, send: 0.40, duck: 0, eq: []),
    Track(name: "swells", play: playSwells, gain: -12.0, send: 0.30, duck: 0, eq: [Biquad(.high, 45, 0.7)]),
    Track(name: "melt", play: playMelt, gain: -19.0, send: 0.6, duck: 0.15, eq: [Biquad(.high, 200, 0.7), Biquad(.bell, 2300, 0.7, -3)]),
    Track(name: "accents", play: playAccents, gain: -22.0, send: 0.75, duck: 0, eq: [Biquad(.high, 250, 0.7)]),
]
for s in solo where !tracks.contains(where: { $0.name == s }) { fail("no track \(s): \(tracks.map(\.name).joined(separator: ", "))") }

let clock = Date()
func cpu() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
func log(_ s: String) { print(String(format: "%5.1fs  %@", Date().timeIntervalSince(clock), s as NSString)) }

/// How far down the kick holds everything else, 0 to 1.
let duck: UnsafeMutablePointer<Float> = {
    let d = UnsafeMutablePointer<Float>.allocate(capacity: N); d.initialize(repeating: 0, count: N)
    for k in kicks { let s = at(k.beat), v = min(1, k.vel) * (k.tag == 1 ? 0.6 : 1)
        for j in 0..<Int(0.34 * SR) where s + j < N {
            let t = Double(j) / SR, e = v * smooth(t / 0.007) * (1 - smooth((t - 0.03) / 0.30))
            d[s + j] = max(d[s + j], Float(e))
        } }
    return d
}()

func halve(_ x: UnsafeMutablePointer<Float>) -> [Float] {      // 96 to 48 kHz, linear phase, no delay
    let half = 95, fc = 21_800 / SR
    let h = (-half...half).map { i -> Double in
        let x = Double(i), w = 0.42 + 0.5 * cos(.pi * x / Double(half + 1)) + 0.08 * cos(2 * .pi * x / Double(half + 1))
        return (i == 0 ? 2 * fc : sin(2 * .pi * fc * x) / (.pi * x)) * w
    }
    let sum = h.reduce(0, +)
    return (0..<(N / 2)).map { i in
        var y = 0.0
        for k in 0...(2 * half) { let j = 2 * i - half + k; if j >= 0 && j < N { y += Double(x[j]) * h[k] } }
        return Float(y / sum)
    }
}

let mix = Bus(N), room = Bus(N), lock = NSLock()
let queue = OperationQueue(); queue.maxConcurrentOperationCount = 3; queue.qualityOfService = .userInitiated
let playing = tracks.indices.filter { solo.isEmpty || solo.contains(tracks[$0].name) }
var finished: [Int: Bus] = [:], folded = 0, stemNotes: [String] = []
for i in playing {
    queue.addOperation {
        let t = tracks[i], b = Bus(N), t0 = cpu()
        t.play(b); equalise(b, t.eq)
        let spent = cpu() - t0, g = db(t.gain)
        for j in 0..<N { let d = Float(g * (1 - t.duck * Double(duck[j]))); b.l[j] *= d; b.r[j] *= d }
        let note = wantStems ? String(format: "%-8@ %6.1f LUFS dry, %.1f s of work", t.name as NSString, loudness(halve(b.l), halve(b.r)), spent) : ""
        lock.lock(); defer { lock.unlock() }
        stemNotes.append(note); finished[i] = b
        // Added in the list's own order whatever order they finish in (sums of floats depend on it), and let go at once.
        while folded < playing.count, let b = finished.removeValue(forKey: playing[folded]) {
            let s = Float(tracks[playing[folded]].send); folded += 1
            for j in 0..<N { mix.l[j] += b.l[j]; mix.r[j] += b.r[j]; room.l[j] += b.l[j] * s; room.r[j] += b.r[j] * s }
        }
    }
}
queue.waitUntilAllOperationsAreFinished()
if wantStems { for s in stemNotes.sorted() { print("  " + s) } }
log("played")

do {
    let wet = Bus(N)
    reverb(room, into: wet, rt: 4.2, damp: 5600, predelay: 0.028)
    equalise(wet, [Biquad(.high, 150, 0.7), Biquad(.bell, 320, 0.9, -3), Biquad(.bell, 2600, 0.7, -2)])
    if wantStems { print(String(format: "  room     %6.1f LUFS", loudness(halve(wet.l), halve(wet.r)))) }
    for j in 0..<N { let d = Float(1 - 0.22 * Double(duck[j])); mix.l[j] += wet.l[j] * d; mix.r[j] += wet.r[j] * d }
    log("room"); if wantStems { print(cpu()) }
}

// The master: bass in the middle, a broad pocket for the voice, a slow hand on the level, a little warmth.
equalise(mix, [Biquad(.high, 26, 0.7), Biquad(.bell, 290, 0.8, -1.0), Biquad(.bell, 2500, 0.6, -1.5), Biquad(.highShelf, 3800, 0.6, 4.5)])
do {
    // The fader: quieter while there is most to explain, fullest when it all comes back.
    let ride = scene([.intro: -0.5, .app: -0.5, .plucks: -0.5, .full: 0, .brk: -0.5, .back: 0.8, .end: -0.5], glide: 0.8)
    var side = Biquad(.high, 130, 0.6), key = Biquad(.high, 90, 0.7), env = 0.0
    let up = 1 - exp(-1 / (0.025 * SR)), down = 1 - exp(-1 / (0.28 * SR))
    for j in 0..<N {
        let m = 0.5 * Double(mix.l[j] + mix.r[j]), s = side.run(0.5 * Double(mix.l[j] - mix.r[j]))
        let k = key.run(m), p = k * k
        env += (p - env) * (p > env ? up : down)
        let level = 10 * log10(env + 1e-9), over = max(0, level + 20)
        let g = db(-over * 0.2 + ride(j))
        func warm(_ x: Double) -> Double { let y = x * 1.25; return (tanh(y + 0.06) - tanh(0.06)) / 1.245 }
        mix.l[j] = Float(warm((m + s) * g)); mix.r[j] = Float(warm((m - s) * g))
    }
}
var L = halve(mix.l), R = halve(mix.r)
log("mastered")

do {                                                          // out: a smooth fade at the very end, the level, the ceiling
    let n = L.count, fade = Int(min(1.6, (length - startOf[.end]!) * 0.5) * OUT_SR)
    var hl = Biquad(.high, 12, 0.7, sr: OUT_SR), hr = hl
    for i in 0..<n {
        let g = i >= n - fade ? pow(cos(.pi / 2 * Double(i - (n - fade)) / Double(fade - 1)), 2) : 1
        L[i] = Float(hl.run(Double(L[i])) * g); R[i] = Float(hr.run(Double(R[i])) * g)
    }
    var cut = 0.0
    let sl = L, sr = R
    var gain = solo.isEmpty ? target - loudness(L, R) : 0
    for _ in 0..<3 {
        let g = Float(db(gain)); L = sl.map { $0 * g }; R = sr.map { $0 * g }
        cut = limit(&L, &R, ceiling: db(-1.6))
        let now = loudness(L, R); if !solo.isEmpty || abs(now - target) < 0.03 { break }
        gain += target - now
    }
    log(String(format: "%.1f s of work on the main thread; %.2f LUFS, gain %+.1f dB, the limiter took at most %.1f dB, peak %.2f dBTP", cpu(), loudness(L, R), gain, -cut,
               20 * log10(Double(max(truePeaks(L).max()!, truePeaks(R).max()!)) + 1e-9)))
}

// MARK: - The files

func writeWAV(_ path: String) {
    var d = Data(); let n = L.count, bytes = n * 6
    func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
    func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
    d.append("RIFF".data(using: .ascii)!); u32(36 + bytes); d.append("WAVEfmt ".data(using: .ascii)!)
    u32(16); u16(1); u16(2); u32(48000); u32(48000 * 6); u16(6); u16(24); d.append("data".data(using: .ascii)!); u32(bytes)
    var body = [UInt8](repeating: 0, count: bytes), rng = Rand(7)
    for i in 0..<n { for c in 0..<2 {
        let x = Double(c == 0 ? L[i] : R[i]) * 8388607 + (rng.unit() - rng.unit())       // triangular dither
        let v = Int32(max(-8388608, min(8388607, x.rounded()))), o = i * 6 + c * 3
        body[o] = UInt8(truncatingIfNeeded: v); body[o + 1] = UInt8(truncatingIfNeeded: v >> 8); body[o + 2] = UInt8(truncatingIfNeeded: v >> 16)
    } }
    d.append(contentsOf: body)
    do { try d.write(to: URL(fileURLWithPath: path)) } catch { fail("can't write \(path): \(error.localizedDescription)") }
}
writeWAV(outPath)
if wantM4A {
    let m = (outPath as NSString).deletingPathExtension + ".m4a", p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
    p.arguments = ["-f", "m4af", "-d", "aac", "-b", "160000", "-q", "127", "-s", "0", outPath, m]
    do { try p.run(); p.waitUntilExit() } catch { fail("afconvert: \(error.localizedDescription)") }
    if p.terminationStatus != 0 { fail("afconvert couldn't write \(m)") }
}
log("wrote \(outPath)")
