import AVFoundation
import Accelerate
import CoreImage

/// `rolling sync NAME [--output FILE]`: checks a render's narration against
/// its timeline. Each line's speech is found in the video's audio, as a
/// player decodes it, by matching the line's own clip near where the
/// timeline puts it; the caption files are checked against the cues the
/// timeline gives. Prints each line's drift and fails past `tolerance`.
func syncCommand(_ args: Args) throws {
  guard let name = args.positional.dropFirst().first else { throw RollingError("sync needs a recording") }
  let dir = try Library.find(name)
  let session = try Session.load(dir)
  let renderer = try Renderer(session: session, dir: dir, options: layered(try args.renderOptions(), session: session))
  let preview = args.switches.contains("preview")
  let video = renderer.output
  if !preview, !FileManager.default.fileExists(atPath: video.path) { throw RollingError("\(video.lastPathComponent) isn't rendered yet") }
  let placed = renderer.narrationStarts
  guard !placed.isEmpty else {
    print("\(dir.lastPathComponent) has no narration")
    return
  }
  let rate = 48000.0
  // --preview checks what the studio plays instead: the master cut to the
  // timeline, with the narration clips laid on it.
  let asset: AVAsset = preview ? try renderer.liveAsset() : AVURLAsset(url: video)
  let videoTrack = asset.tracks(withMediaType: .video).first
  let length = asset.duration.seconds
  let label = preview ? "the studio's preview" : video.lastPathComponent
  var problems: [String] = []
  if let videoTrack, abs(videoTrack.timeRange.duration.seconds - renderer.duration) > 0.05 {
    problems.append(String(format: "the video lasts %.3f s; the timeline %.3f s", videoTrack.timeRange.duration.seconds, renderer.duration))
  }
  guard let heard = try Sync.decode(asset, rate: rate) else {
    if renderer.narrated || renderer.sounded { throw RollingError("\(label) has no audio: render it again") }
    print("\(label) has no audio (narration and sound are off)")
    return
  }
  if !renderer.narrated && !renderer.sounded { problems.append("\(label) has audio though narration and sound are off") }
  // ffmpeg, where it's installed, decodes as browsers and most players do:
  // by the file's own edit list, where AVFoundation may assume one.
  let other = preview ? nil : Sync.ffmpeg(video, rate: rate)
  print(String(format: "%@: %.3f s of video, %.3f s of audio, %d narration line%@", label, length,
    Double(heard.count) / rate, placed.count, placed.count == 1 ? "" : "s"))
  for (event, start) in placed {
    guard let clip = event.clip, let said = try Sync.decode(AVURLAsset(url: dir.appendingPathComponent(clip)), rate: rate) else {
      problems.append("“\(event.text ?? "")” has no audio file")
      continue
    }
    let measured = Sync.locate(said, in: heard, near: start, rate: rate)
    let label = String((event.text ?? "").prefix(36))
    guard let measured else {
      let cut = start + Double(said.count) / rate > renderer.duration
      print(String(format: "  %7.3f s  not found%@  “%@”", start, cut ? " (cut off by the end)" : "", label))
      if !cut || start < renderer.duration - 0.5 { problems.append("“\(label)” isn't in the audio near \(String(format: "%.3f", start)) s") }
      continue
    }
    let drift = (measured.start - start) * 1000
    var line = String(format: "  %7.3f s  heard at %7.3f s  drift %+6.1f ms  match %.2f", start, measured.start, drift, measured.score)
    if let other, let found = Sync.locate(said, in: other, near: start, rate: rate) {
      let off = (found.start - start) * 1000
      line += String(format: "  ffmpeg %+6.1f ms", off)
      if abs(off) > Sync.tolerance * 1000 { problems.append(String(format: "ffmpeg hears “%@” %+.0f ms off", label, off)) }
    }
    print(line + "  “\(label)”")
    if abs(drift) > Sync.tolerance * 1000 { problems.append(String(format: "“%@” is %+.0f ms off", label, drift)) }
  }
  // The caption files say what the timeline says, to the millisecond.
  let cues = renderer.captionCues
  if preview {
    // A frame shows each caption while it is said, its word lit as it is
    // heard: the frame reaches master time by Span.source, the audio was
    // laid by Span.output, so the two must agree word by word.
    var words = 0
    for word in renderer.captionWords where renderer.captioned && word.start >= 0 && word.start < renderer.duration - 0.02 {
      let t = word.start + 0.01
      words += 1
      guard let shown = renderer.shownCaption(at: t) else {
        problems.append(String(format: "no caption on screen at %.3f s, where “%@” is said", t, word.line))
        continue
      }
      if shown.text != word.line || shown.lit != word.index {
        problems.append(String(format: "at %.3f s the screen lights word %d of “%@”; the audio says word %d of “%@”", t, shown.lit, shown.text, word.index, word.line))
      }
    }
    print(renderer.captioned ? "  captions: \(words) words lit as they are heard" : "  captions are off")
    if let folder = args.flags["stills"] {
      try Sync.stills(renderer, asset: asset, cues: cues, into: URL(fileURLWithPath: folder))
    }
    if !problems.isEmpty { throw RollingError("out of sync:\n  " + problems.joined(separator: "\n  ")) }
    print(String(format: "in sync: every line within %.0f ms", Sync.tolerance * 1000))
    return
  }
  let stem = video.deletingPathExtension()
  for (ext, comma) in [("srt", true), ("vtt", false)] {
    guard let text = try? String(contentsOf: stem.appendingPathExtension(ext), encoding: .utf8) else {
      problems.append("no \(stem.lastPathComponent).\(ext)")
      continue
    }
    let found = Sync.cues(text, comma: comma)
    if found.count != cues.count {
      problems.append("\(ext): \(found.count) cues, the timeline has \(cues.count)")
      continue
    }
    for (a, b) in zip(found, cues) where abs(a.start - b.start) > 0.0015 || abs(a.end - b.end) > 0.0015 || a.text != b.text {
      problems.append(String(format: "\(ext): “%@” at %.3f–%.3f, the timeline says %.3f–%.3f", a.text, a.start, a.end, b.start, b.end))
    }
    for (a, b) in zip(cues, cues.dropFirst()) where b.start < a.end - 0.0005 {
      problems.append(String(format: "\(ext): cues overlap at %.3f s", b.start))
    }
    if let last = cues.last, last.end > renderer.duration + 0.0005 { problems.append("\(ext): the last cue runs past the video") }
  }
  print("  captions: \(cues.count) cues in the .srt and .vtt" + (problems.contains { $0.hasPrefix("srt") || $0.hasPrefix("vtt") } ? "" : ", matching the timeline"))
  if !problems.isEmpty { throw RollingError("out of sync:\n  " + problems.joined(separator: "\n  ")) }
  print(String(format: "in sync: every line within %.0f ms", Sync.tolerance * 1000))
}

enum Sync {
  /// How far a line may be from where the timeline puts it: under a frame at 60 fps.
  static let tolerance = 0.012

  /// The asset's audio as mono samples at `rate`, as a player hears it.
  static func decode(_ asset: AVAsset, rate: Double) throws -> [Float]? {
    // Every audio track mixed, as a player plays them: the studio's preview
    // has one per narration line.
    let tracks = asset.tracks(withMediaType: .audio)
    guard !tracks.isEmpty else { return nil }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
    ])
    reader.add(output)
    guard reader.startReading() else { throw RollingError("can't read audio: \(reader.error?.localizedDescription ?? "")") }
    var samples: [Float] = []
    // Where the first sample sits: an audio track can start after zero.
    var first: Double?
    while let buffer = output.copyNextSampleBuffer() {
      if first == nil { first = CMSampleBufferGetPresentationTimeStamp(buffer).seconds }
      guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
      let bytes = CMBlockBufferGetDataLength(block)
      var chunk = [Float](repeating: 0, count: bytes / 4)
      chunk.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!) }
      samples += chunk
    }
    if let first, first > 0 { samples = [Float](repeating: 0, count: Int(first * rate)) + samples }
    return samples
  }

  /// Where `clip` best matches `heard` within 0.4 s of `near`: coarse at
  /// 6 kHz, then to the sample at full rate. Nil when nothing matches well.
  static func locate(_ clip: [Float], in heard: [Float], near: Double, rate: Double) -> (start: Double, score: Double)? {
    let span = Int(0.4 * rate)
    let centre = Int((near * rate).rounded())
    let probe = Array(clip.prefix(Int(2.0 * rate)))
    guard !probe.isEmpty else { return nil }
    func score(_ at: Int, step: Int) -> Double {
      var dot = 0.0, a = 0.0, b = 0.0
      var i = 0
      while i < probe.count {
        let j = at + i
        if j >= 0, j < heard.count {
          let x = Double(probe[i]), y = Double(heard[j])
          dot += x * y
          a += x * x
          b += y * y
        }
        i += step
      }
      return a > 0 && b > 0 ? dot / (a * b).squareRoot() : 0
    }
    var best = (at: centre, s: -1.0)
    for at in stride(from: centre - span, through: centre + span, by: 8) {
      let s = score(at, step: 8)
      if s > best.s { best = (at, s) }
    }
    let coarse = best.at
    best = (coarse, -1)
    for at in (coarse - 16)...(coarse + 16) {
      let s = score(at, step: 1)
      if s > best.s { best = (at, s) }
    }
    return best.s >= 0.6 ? (Double(best.at) / rate, best.s) : nil
  }

  /// The video's audio as ffmpeg decodes it, mono at `rate`; nil without ffmpeg.
  static func ffmpeg(_ url: URL, rate: Double) -> [Float]? {
    let paths = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
    guard let tool = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return nil }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = ["-v", "error", "-i", url.path, "-vn", "-ac", "1", "-ar", "\(Int(rate))", "-f", "f32le", "-"]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0, !data.isEmpty else { return nil }
    return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
  }

  /// The cues in an `.srt` or `.vtt`.
  static func cues(_ text: String, comma: Bool) -> [(start: Double, end: Double, text: String)] {
    func seconds(_ s: Substring) -> Double? {
      let parts = s.replacingOccurrences(of: ",", with: ".").split(separator: ":")
      guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let x = Double(parts[2]) else { return nil }
      return h * 3600 + m * 60 + x
    }
    var out: [(Double, Double, String)] = []
    let lines = text.components(separatedBy: "\n")
    for (i, line) in lines.enumerated() where line.contains(" --> ") {
      let ends = line.components(separatedBy: " --> ")
      guard ends.count == 2, let a = seconds(Substring(ends[0])), let b = seconds(Substring(ends[1])), i + 1 < lines.count else { continue }
      out.append((a, b, lines[i + 1]))
    }
    return out
  }
}

extension Sync {
  /// `--stills DIR`: the studio's preview frame in the middle of each
  /// caption, drawn as the stage draws it (the player's frame through
  /// `liveFrame`), so the preview can be looked at without the studio.
  static func stills(_ renderer: Renderer, asset: AVAsset, cues: [(start: Double, end: Double, text: String)], into folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let context = CIContext()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    for (n, cue) in cues.enumerated() {
      let t = (cue.start + cue.end) / 2
      var actual = CMTime.zero
      let cg = try generator.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: &actual)
      let frame = renderer.liveFrame(CIImage(cgImage: cg), at: actual.seconds)
      let url = folder.appendingPathComponent(String(format: "%02d-%07.3f.png", n + 1, actual.seconds))
      try context.writePNGRepresentation(of: frame, to: url, format: .RGBA8, colorSpace: space)
    }
    print("  \(cues.count) preview stills in \(folder.path)")
  }
}
