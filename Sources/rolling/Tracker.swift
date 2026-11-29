import AVFoundation
import Accelerate

/// Follows a thing on screen through the master, frame by frame, from the
/// point it starts at: a ball, a card being dragged, a dialog sliding in.
/// Rolling smooths its path and the camera follows it. Positions are window points from the top-left.
enum Tracker {
  struct Sample {
    var t: Double
    var p: CGPoint
  }

  private static let lock = NSLock()
  private static var cache: [String: [Sample]] = [:]

  /// Where the thing under `point` at `start` goes until `end`. `box` is
  /// about the thing's size, in points. The path ends early if the tracker
  /// loses it; the camera then holds where it was last seen.
  static func path(master: URL, scale: Double, start: Double, end: Double, at point: CGPoint, box: Double) -> [Sample] {
    let stamp = (try? master.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
    let key = "\(master.path)|\(stamp)|\(start)|\(end)|\(point.x)|\(point.y)|\(box)"
    lock.lock()
    if let hit = cache[key] {
      lock.unlock()
      return hit
    }
    lock.unlock()
    let found = smooth(follow(master: master, scale: scale, start: start, end: end, at: point, box: box))
    lock.lock()
    cache[key] = found
    lock.unlock()
    return found
  }

  /// Follows the thing frame by frame on a small copy of each frame: it
  /// looks for the patch that best matches the thing's colours, near where
  /// its speed and heading say it should be now. Being near counts, so
  /// where two similar things cross it keeps the one it was following.
  /// When nothing there matches well (something passed over it) it carries
  /// on along its heading until it shows again, and gives up after
  /// `Self.patience` seconds. The colours it looks for drift with matches it
  /// is sure of, so a background or tint changing under it doesn't lose it.
  private static func follow(master: URL, scale: Double, start: Double, end: Double, at point: CGPoint, box: Double) -> [Sample] {
    let asset = AVURLAsset(url: master)
    guard let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else { return [] }
    reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, start), preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    guard reader.startReading() else { return [] }
    defer { reader.cancelReading() }

    // Work small: the thing about 24 pixels across.
    let size = track.naturalSize
    let shrink = max(1, box * scale / 24)
    let w = max(8, Int(size.width / shrink)), h = max(8, Int(size.height / shrink))
    let side = max(6, Int((box * scale / shrink).rounded()))
    let half = side / 2
    // Only the middle of the box counts: the circle inside it, where the
    // thing is, rather than the corners, where what's behind it shows.
    var mask: [(dx: Int, dy: Int)] = []
    let r = Double(side) / 2
    for y in 0..<side {
      for x in 0..<side where hypot(Double(x) + 0.5 - r, Double(y) + 0.5 - r) <= r * 0.9 {
        mask.append((x - half, y - half))
      }
    }
    var small = [UInt8](repeating: 0, count: w * h * 4)
    var template: [Double] = []
    var pos = CGPoint(x: point.x * scale / shrink, y: point.y * scale / shrink)  // centre, small pixels
    var velocity = CGPoint.zero
    var lastT = start, seenAt = start
    var samples: [Sample] = []
    var seen: [Sample] = []  // small pixels

    func inside(_ cx: Int, _ cy: Int) -> Bool { cx - half >= 0 && cy - half >= 0 && cx - half + side <= w && cy - half + side <= h }

    while let buffer = output.copyNextSampleBuffer() {
      guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { continue }
      let t = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
      guard shrinkFrame(pixels, into: &small, width: w, height: h) else { continue }
      if template.isEmpty {
        let cx = Int(pos.x), cy = Int(pos.y)
        guard inside(cx, cy) else { return [] }
        for m in mask {
          let p = ((cy + m.dy) * w + cx + m.dx) * 4
          template += [Double(small[p]), Double(small[p + 1]), Double(small[p + 2])]
        }
        samples.append(Sample(t: t, p: point))
        lastT = t
        seenAt = t
        continue
      }
      let dt = max(1e-3, t - lastT)
      lastT = t
      let guess = CGPoint(x: pos.x + velocity.x * dt, y: pos.y + velocity.y * dt)
      // How far from the guess it can be: a little while seen, more the
      // longer it's been hidden, as the guess gets worse. A match further
      // than that is something else.
      let hidden = t - seenAt - dt
      let speed = hypot(velocity.x, velocity.y)
      let near = 2 + Double(side) * 0.15
      let h = max(0, hidden)
      let gate = near + h * speed * 0.3 + h * h * Double(side) * 2
      let reach = Int(gate.rounded(.up))
      // How much being near the guess counts: less the longer it's been
      // hidden.
      let pull = 3 * pow(near / gate, 2)
      var best = (score: Double.infinity, colour: 0.0, x: 0, y: 0)
      let gx = Int(guess.x.rounded()), gy = Int(guess.y.rounded())
      for cy in (gy - reach)...(gy + reach) {
        for cx in (gx - reach)...(gx + reach) where inside(cx, cy) {
          var sum = 0.0
          for (k, m) in mask.enumerated() {
            let p = ((cy + m.dy) * w + cx + m.dx) * 4, q = k * 3
            let db = Double(small[p]) - template[q], dg = Double(small[p + 1]) - template[q + 1], dr = Double(small[p + 2]) - template[q + 2]
            sum += min(db * db + dg * dg + dr * dr, Self.cap)
          }
          let dx = Double(cx) - guess.x, dy = Double(cy) - guess.y
          guard dx * dx + dy * dy <= gate * gate else { continue }
          // Colours first; being where it should be breaks ties.
          let colour = sum / Double(mask.count * 3)
          let score = colour + pull * (dx * dx + dy * dy)
          if score < best.score { best = (score, colour, cx, cy) }
        }
      }
      // Most of it is covered: carry on along its heading. Once hidden, more
      // of it has to show to count as found again.
      if best.colour > Self.cap / 3 * (hidden > 0 ? 0.35 : 0.55) {
        if t - seenAt > Self.patience { break }
        pos = guess
        samples.append(Sample(t: t, p: CGPoint(x: (pos.x + 0.5) * shrink / scale, y: (pos.y + 0.5) * shrink / scale)))
        log(t, samples.last!.p, best.colour, hidden: true)
        continue
      }
      // A poor match moves it only part of the way from the guess: a thing
      // passing over it in another direction tugs at the match, and
      // shouldn't drag the path off with it.
      let trust = 1 / (1 + best.colour / 200)
      let found = CGPoint(x: guess.x + (Double(best.x) - guess.x) * trust, y: guess.y + (Double(best.y) - guess.y) * trust)
      pos = found
      seenAt = t
      // Its speed and heading over the last 0.4 seconds it was seen: one
      // frame's step is too coarse at this size to steer by.
      seen.append(Sample(t: t, p: found))
      seen.removeAll { $0.t < t - 0.4 }
      if let first = seen.first, t - first.t > 0.05 {
        velocity = CGPoint(x: (found.x - first.p.x) / (t - first.t), y: (found.y - first.p.y) / (t - first.t))
      }
      // Let the colours drift towards what it looks like now, where it shows.
      for (k, m) in mask.enumerated() {
        let p = ((best.y + m.dy) * w + best.x + m.dx) * 4, q = k * 3
        let db = Double(small[p]) - template[q], dg = Double(small[p + 1]) - template[q + 1], dr = Double(small[p + 2]) - template[q + 2]
        guard db * db + dg * dg + dr * dr < Self.cap else { continue }
        template[q] += db * 0.05
        template[q + 1] += dg * 0.05
        template[q + 2] += dr * 0.05
      }
      let p = CGPoint(x: (found.x + 0.5) * shrink / scale, y: (found.y + 0.5) * shrink / scale)
      samples.append(Sample(t: t, p: p))
      log(t, p, best.colour, hidden: false)
    }
    // A path that ends hidden ends where it was last seen.
    while let last = samples.last, last.t > seenAt { samples.removeLast() }
    return samples
  }

  /// A pixel this far off the thing's colours (squared, over the three
  /// channels) is something else in front of it, and counts no more than
  /// that: so a thing half covered still matches on the half that shows.
  static let cap = 3.0 * 40 * 40

  /// How long the tracker carries on with the thing hidden before it gives up.
  static let patience = 1.5

  /// `ROLLING_TRACK_LOG=FILE` writes each step: time, x, y, match score and
  /// whether it was hidden.
  private static func log(_ t: Double, _ p: CGPoint, _ score: Double, hidden: Bool) {
    guard let file = ProcessInfo.processInfo.environment["ROLLING_TRACK_LOG"] else { return }
    let line = String(format: "%.3f %.1f %.1f %.0f %d\n", t, p.x, p.y, score, hidden ? 1 : 0)
    if let h = FileHandle(forWritingAtPath: file) {
      h.seekToEndOfFile()
      h.write(Data(line.utf8))
      try? h.close()
    } else {
      try? line.write(toFile: file, atomically: false, encoding: .utf8)
    }
  }

  /// Scales a BGRA frame down into `out` (`width` by `height`, BGRA).
  private static func shrinkFrame(_ pixels: CVPixelBuffer, into out: inout [UInt8], width: Int, height: Int) -> Bool {
    CVPixelBufferLockBaseAddress(pixels, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(pixels) else { return false }
    var src = vImage_Buffer(
      data: base, height: vImagePixelCount(CVPixelBufferGetHeight(pixels)), width: vImagePixelCount(CVPixelBufferGetWidth(pixels)),
      rowBytes: CVPixelBufferGetBytesPerRow(pixels))
    return out.withUnsafeMutableBytes { raw in
      var dst = vImage_Buffer(data: raw.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
      return vImageScale_ARGB8888(&src, &dst, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError
    }
  }

  /// Takes the tracker's jitter out: each point becomes the mean of those
  /// within a tenth of a second of it.
  private static func smooth(_ samples: [Sample]) -> [Sample] {
    guard samples.count > 2 else { return samples }
    var out: [Sample] = []
    var lo = 0, hi = 0
    var sum = CGPoint.zero
    for s in samples {
      while hi < samples.count, samples[hi].t <= s.t + 0.1 {
        sum.x += samples[hi].p.x
        sum.y += samples[hi].p.y
        hi += 1
      }
      while samples[lo].t < s.t - 0.1 {
        sum.x -= samples[lo].p.x
        sum.y -= samples[lo].p.y
        lo += 1
      }
      let n = CGFloat(hi - lo)
      out.append(Sample(t: s.t, p: CGPoint(x: sum.x / n, y: sum.y / n)))
    }
    return out
  }

  /// The point on `path` at `t`, between samples; the ends hold.
  static func position(_ path: [Sample], at t: Double) -> CGPoint? {
    guard let first = path.first, let last = path.last else { return nil }
    if t <= first.t { return first.p }
    if t >= last.t { return last.p }
    var lo = 0, hi = path.count - 1
    while hi - lo > 1 {
      let mid = (lo + hi) / 2
      if path[mid].t <= t { lo = mid } else { hi = mid }
    }
    let a = path[lo], b = path[hi]
    let f = (t - a.t) / max(1e-6, b.t - a.t)
    return CGPoint(x: a.p.x + (b.p.x - a.p.x) * f, y: a.p.y + (b.p.y - a.p.y) * f)
  }
}
