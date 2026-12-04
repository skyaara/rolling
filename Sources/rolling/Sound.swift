import AVFoundation
import CoreMedia
import ScreenCaptureKit

/// The app's own sound: how it is recorded, found, and told apart from
/// silence. `Soundtrack` mixes it into a finished video.
enum Sound {
  /// The sample rate sound is recorded and mixed at.
  static let rate = 48000.0
  /// Quieter than this (-50 dBFS, as RMS) is silence.
  static let floor = Float(pow(10, -50.0 / 20))

  /// Whether the master at `url` holds sound: it was recorded with `--sound`.
  static func recorded(in url: URL) -> Bool {
    AVURLAsset(url: url).tracks(withMediaType: .audio).contains { $0.timeRange.duration > .zero }
  }

  /// How loud `buffer` is, as RMS of its float samples (what ScreenCaptureKit
  /// hands over); 0 for one it can't read.
  static func level(of buffer: CMSampleBuffer) -> Float {
    guard let block = CMSampleBufferGetDataBuffer(buffer) else { return 0 }
    let count = CMBlockBufferGetDataLength(block) / 4
    guard count > 0 else { return 0 }
    var samples = [Float](repeating: 0, count: count)
    samples.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 4, destination: $0.baseAddress!) }
    return (samples.reduce(0) { $0 + $1 * $1 } / Float(count)).squareRoot()
  }

  /// The running apps named in `names` (names or bundle ids), whose sound is
  /// recorded; nil for none named. Hidden, minimized, or on another Space,
  /// an app still plays, so every app counts, not only those on screen.
  static func apps(named names: [String]?) async throws -> [SCRunningApplication]? {
    guard let names else { return nil }
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    return try names.map { name in
      let lower = name.lowercased()
      guard let app = content.applications.first(where: { $0.applicationName.lowercased() == lower || $0.bundleIdentifier.lowercased() == lower })
      else { throw RollingError("\(name) isn't running; open it to record its sound") }
      return app
    }
  }

  /// When the sound in the master at `url` can be heard, in seconds from its
  /// first frame: stretches above -50 dBFS, with gaps under a quarter of a
  /// second closed. Nil when it holds no sound.
  static func audible(in url: URL) -> [[Double]]? {
    let asset = AVURLAsset(url: url)
    guard let audio = asset.tracks(withMediaType: .audio).first, let video = asset.tracks(withMediaType: .video).first,
      let reader = try? AVAssetReader(asset: asset)
    else { return nil }
    let rate = 8000.0
    let output = AVAssetReaderTrackOutput(track: audio, outputSettings: [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
    ])
    reader.add(output)
    guard reader.startReading() else { return nil }
    let window = Int(rate * 0.02)
    var ranges: [[Double]] = []
    var energy: Float = 0
    var filled = 0
    var at = 0.0
    while let buffer = output.copyNextSampleBuffer() {
      guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
      let start = CMTimeSubtract(CMSampleBufferGetPresentationTimeStamp(buffer), video.timeRange.start).seconds
      let count = CMBlockBufferGetDataLength(block) / 4
      var samples = [Float](repeating: 0, count: count)
      samples.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 4, destination: $0.baseAddress!) }
      for (i, x) in samples.enumerated() {
        if filled == 0 { at = start + Double(i) / rate }
        energy += x * x
        filled += 1
        guard filled == window else { continue }
        if (energy / Float(window)).squareRoot() > Self.floor {
          let end = at + Double(window) / rate
          if let last = ranges.last, at - last[1] < 0.25 {
            ranges[ranges.count - 1][1] = end
          } else {
            ranges.append([max(0, at), end])
          }
        }
        energy = 0
        filled = 0
      }
    }
    return ranges.map { $0.map { ($0 * 1000).rounded() / 1000 } }
  }
}

/// A finished video's one audio track: the app's sound, cut as the frames
/// are, with the narration mixed over it.
struct Soundtrack {
  let session: Session
  let dir: URL
  /// The pieces of the master the video keeps.
  let spans: [Span]
  /// Whether the narration goes in.
  let narration: Bool
  /// Whether the app's sound goes in.
  let sound: Bool

  private var duration: Double { Span.length(spans) }

  /// A narration event's audio file, when it is inside the recording folder.
  static func clip(_ said: Event, in dir: URL) -> URL? {
    guard let clip = said.clip, !clip.hasPrefix("/"), !clip.split(separator: "/").contains("..") else { return nil }
    let url = dir.appendingPathComponent(clip)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  /// Mixes the app's sound and every narration clip onto the finished
  /// timeline and puts them in `url` as one AAC track, the video copied as
  /// it is: stereo with the app's sound, mono with narration alone.
  func add(to url: URL) throws {
    let rate = Sound.rate
    let channels = sound ? 2 : 1
    let frames = Int(duration * rate) + 1
    var mix = [Float](repeating: 0, count: frames * channels)
    if sound { try addSound(into: &mix, rate: rate) }
    for said in session.events where narration && said.kind == .say {
      guard let clipURL = Self.clip(said, in: dir) else {
        FileHandle.standardError.write(Data("rolling: narration “\(said.text ?? "")” has no audio file; left out\n".utf8))
        continue
      }
      let file = try AVAudioFile(forReading: clipURL, commonFormat: .pcmFormatFloat32, interleaved: false)
      guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
        let converter = AVAudioConverter(from: file.processingFormat, to: format),
        let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
      else { continue }
      try file.read(into: source)
      let capacity = AVAudioFrameCount(Double(source.frameLength) * rate / file.processingFormat.sampleRate) + 1024
      guard let resampled = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { continue }
      var fed = false
      var problem: NSError?
      converter.convert(to: resampled, error: &problem) { _, status in
        if fed { status.pointee = .endOfStream; return nil }
        fed = true
        status.pointee = .haveData
        return source
      }
      if let problem { throw RollingError("can't read narration \(clipURL.lastPathComponent): \(problem.localizedDescription)") }
      // Begun before the first frame: its start is left out.
      let start = said.t < 0 ? Int((said.t * rate).rounded()) : Int((Span.output(spans, at: said.t) * rate).rounded())
      let samples = resampled.floatChannelData![0]
      let count = Int(resampled.frameLength)
      for i in max(0, -start)..<count where start + i < frames {
        for c in 0..<channels { mix[(start + i) * channels + c] += samples[i] }
      }
      // Cut off by the end of the video: a short fade, not a click.
      if start + count > frames {
        let fade = min(frames, Int(rate * 0.03))
        for k in 0..<fade {
          for c in 0..<channels { mix[(frames - 1 - k) * channels + c] *= Float(k) / Float(fade) }
        }
      }
    }
    for i in mix.indices { mix[i] = max(-1, min(1, mix[i])) }

    try Self.mux(video: url, audio: mix, rate: rate, channels: channels)
  }

  /// Lays the master's sound into `mix` (stereo at `rate`) as the frames
  /// are laid out: each span kept where it lands in the finished video,
  /// faded over a few milliseconds either side of a cut so it doesn't click.
  private func addSound(into mix: inout [Float], rate: Double) throws {
    let asset = AVURLAsset(url: dir.appendingPathComponent(session.video))
    guard let audio = asset.tracks(withMediaType: .audio).first, let video = asset.tracks(withMediaType: .video).first else { return }
    let zero = video.timeRange.start
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: audio, outputSettings: [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
      AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
    ])
    reader.add(output)
    guard reader.startReading() else { throw RollingError("can't read the sound in \(session.video): \(reader.error?.localizedDescription ?? "")") }
    // Each span in master samples, and the sample it starts at in the mix.
    var cuts: [(from: Int, to: Int, at: Int)] = []
    var placed = 0.0
    for span in spans {
      cuts.append((Int((span.start * rate).rounded()), Int((span.end * rate).rounded()), Int((placed * rate).rounded())))
      placed += span.end - span.start
    }
    let frames = mix.count / 2
    var j = 0
    while let buffer = output.copyNextSampleBuffer() {
      guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
      let first = Int((CMTimeSubtract(CMSampleBufferGetPresentationTimeStamp(buffer), zero).seconds * rate).rounded())
      let bytes = CMBlockBufferGetDataLength(block)
      let count = bytes / 8
      var samples = [Float](repeating: 0, count: count * 2)
      samples.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 8, destination: $0.baseAddress!) }
      // Spans are in order, as the buffers are.
      while j < cuts.count, cuts[j].to <= first { j += 1 }
      var k = j
      while k < cuts.count, cuts[k].from < first + count {
        let cut = cuts[k]
        let lo = max(first, cut.from), hi = min(first + count, cut.to)
        if lo < hi {
          for m in lo..<hi {
            let o = cut.at + m - cut.from
            guard o >= 0, o < frames else { continue }
            mix[2 * o] = samples[2 * (m - first)]
            mix[2 * o + 1] = samples[2 * (m - first) + 1]
          }
        }
        k += 1
      }
    }
    if reader.status == .failed { throw RollingError("can't read the sound in \(session.video): \(reader.error?.localizedDescription ?? "")") }
    let fade = Int(rate * 0.005)
    for cut in cuts.dropFirst() {
      for i in 0..<fade {
        let gain = Float(i) / Float(fade)
        for o in [cut.at - 1 - i, cut.at + i] where o >= 0 && o < frames {
          mix[2 * o] *= gain
          mix[2 * o + 1] *= gain
        }
      }
    }
  }

  /// Rewrites `video` with `audio` (`channels` interleaved at `rate`) as its
  /// AAC track: the video's samples are copied as they are, the audio
  /// encoded here.
  ///
  /// An AAC encoder starts with 2112 samples of priming. AVAssetWriter
  /// records them in the track's edit list, so every player (QuickTime,
  /// browsers, ffmpeg) skips them; copying an encoded track through an
  /// export session lost that, and players that go by the file heard the
  /// narration 44 ms late.
  static func mux(video url: URL, audio mix: [Float], rate: Double, channels: Int = 1) throws {
    let frames = mix.count / channels
    let frameBytes = 4 * channels
    let stem = url.deletingPathExtension().lastPathComponent
    let muxed = url.deletingLastPathComponent().appendingPathComponent(".\(stem).audio.\(url.pathExtension)")
    try? FileManager.default.removeItem(at: muxed)
    defer { try? FileManager.default.removeItem(at: muxed) }

    let video = AVURLAsset(url: url)
    guard let videoTrack = video.tracks(withMediaType: .video).first,
      let hint = videoTrack.formatDescriptions.first.map({ $0 as! CMFormatDescription })
    else { throw RollingError("can't add the audio to \(url.lastPathComponent)") }
    let reader = try AVAssetReader(asset: video)
    let videoOut = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
    videoOut.alwaysCopiesSampleData = false
    reader.add(videoOut)
    let writer = try AVAssetWriter(outputURL: muxed, fileType: url.pathExtension == "mov" ? .mov : .mp4)
    let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: hint)
    videoIn.transform = videoTrack.preferredTransform
    videoIn.expectsMediaDataInRealTime = false
    let audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
      AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels, AVEncoderBitRateKey: 128_000 * channels,
    ])
    audioIn.expectsMediaDataInRealTime = false
    writer.add(videoIn)
    writer.add(audioIn)
    guard reader.startReading(), writer.startWriting() else {
      throw RollingError("can't add the audio to \(url.lastPathComponent): \((reader.error ?? writer.error)?.localizedDescription ?? "")")
    }
    writer.startSession(atSourceTime: .zero)

    var asbd = AudioStreamBasicDescription(
      mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
      mBytesPerPacket: UInt32(frameBytes), mFramesPerPacket: 1, mBytesPerFrame: UInt32(frameBytes), mChannelsPerFrame: UInt32(channels),
      mBitsPerChannel: 32, mReserved: 0)
    var format: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(
      allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
      formatDescriptionOut: &format)
    guard let format else { throw RollingError("can't describe the audio") }
    /// `count` frames from `at`, as a sample buffer stamped with their time.
    func chunk(_ at: Int, _ count: Int) -> CMSampleBuffer? {
      var block: CMBlockBuffer?
      let bytes = count * frameBytes
      guard CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
        dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block
      else { return nil }
      mix.withUnsafeBytes { raw in
        _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress! + at * frameBytes, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
      }
      var buffer: CMSampleBuffer?
      CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: count,
        presentationTimeStamp: CMTime(value: CMTimeValue(at), timescale: CMTimeScale(rate)), packetDescriptions: nil, sampleBufferOut: &buffer)
      return buffer
    }

    // Each input is fed on its own queue as the writer wants it, so neither
    // waits on the other.
    let group = DispatchGroup()
    let lock = NSLock()
    var failure: String?
    func fail(_ why: String) {
      lock.lock()
      if failure == nil { failure = why }
      lock.unlock()
    }
    group.enter()
    videoIn.requestMediaDataWhenReady(on: DispatchQueue(label: "rolling.mux.video")) {
      while videoIn.isReadyForMoreMediaData {
        guard let sample = videoOut.copyNextSampleBuffer() else {
          videoIn.markAsFinished()
          group.leave()
          return
        }
        if !videoIn.append(sample) {
          fail("copying the video failed: \(writer.error?.localizedDescription ?? "")")
          videoIn.markAsFinished()
          group.leave()
          return
        }
      }
    }
    group.enter()
    var next = 0
    audioIn.requestMediaDataWhenReady(on: DispatchQueue(label: "rolling.mux.audio")) {
      while audioIn.isReadyForMoreMediaData {
        guard next < frames else {
          audioIn.markAsFinished()
          group.leave()
          return
        }
        let count = min(4096, frames - next)
        guard let sample = chunk(next, count), audioIn.append(sample) else {
          fail("encoding the audio failed: \(writer.error?.localizedDescription ?? "")")
          audioIn.markAsFinished()
          group.leave()
          return
        }
        next += count
      }
    }
    group.wait()
    if let failure {
      writer.cancelWriting()
      throw RollingError(failure)
    }
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    reader.cancelReading()
    guard writer.status == .completed else {
      throw RollingError("adding the audio to \(url.lastPathComponent) failed: \(writer.error?.localizedDescription ?? "")")
    }
    _ = try FileManager.default.replaceItemAt(url, withItemAt: muxed)
  }
}
