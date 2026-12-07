import AVFoundation
import CoreMedia
import ScreenCaptureKit
import VideoToolbox

/// Records one window with ScreenCaptureKit straight into a hardware-encoded
/// master file. Frames are written with the timestamps ScreenCaptureKit gives
/// them, so the master has every frame the window drew, and only those: a
/// window that is still costs nothing and the renderer holds its last frame.
final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
  enum Codec: String {
    /// HEVC with the window's transparent corners kept. Small, fast to write.
    case hevc
    /// ProRes 4444: the largest files and the least loss.
    case prores
  }

  enum Mode: String {
    /// Only the window, followed wherever it moves, even under other windows.
    case window
    /// Every window of the app inside the window's frame, so menus, popovers
    /// and sheets show; a fixed region of the display.
    case app
    /// Every window of several apps inside a fixed region of the display
    /// that holds all of theirs, live together. Whatever else is on the
    /// screen there is left see-through, so each window keeps its own
    /// corners and gets its own shadow when rendered.
    case apps
    /// All of one display: every window on it, the menu bar, the Dock and
    /// the desktop, as whoever sits at it sees it. Whichever Space is in
    /// front shows, a full-screen app's too.
    case display
  }

  let pixelWidth: Int
  let pixelHeight: Int
  /// Pixels per point.
  let scale: Double
  let fps: Int
  let alpha: Bool

  private let queue = DispatchQueue(label: "rolling.capture", qos: .userInteractive)
  private var stream: SCStream!
  /// Sound from a stream of its own, for several apps or apps not filmed.
  private var soundStream: SCStream?
  private let filter: SCContentFilter
  private let config: SCStreamConfiguration
  private let writer: AVAssetWriter
  private let input: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  /// The app's sound, when it is recorded: 48 kHz stereo PCM beside the frames.
  private let audioInput: AVAssetWriterInput?
  private var firstTime: CMTime = .invalid
  private var lastTime: CMTime = .invalid
  private(set) var framesWritten = 0
  private(set) var framesDropped = 0
  private(set) var soundDropped = 0
  /// Host time of the last sound loud enough to hear.
  private var lastHeard = -Double.infinity
  private var stopError: Error?
  private var warnedSize = false

  /// Records `window`; in `.app` and `.apps` modes, every window of `apps`
  /// inside `region` (global points, the window's frame by default) of
  /// `display`; in `.display` mode, all of `display` but `apps`' windows
  /// (Rolling's own).
  /// `except` leaves out windows of `apps` all the same: other windows of
  /// an app whose one window is recorded. `sound` records what the app plays
  /// too (what the apps play in `.app` and `.apps` modes, what the Mac plays
  /// in `.display` mode), never Rolling's own; `soundFrom` records what those
  /// apps play instead. `pixelScale`, pixels per point, overrides what
  /// ScreenCaptureKit reports.
  init(
    window: SCWindow?, display: SCDisplay?, apps: [SCRunningApplication], region: CGRect? = nil, except: [SCWindow] = [], mode: Mode,
    url: URL, fps: Int, codec: Codec, sound: Bool = false, soundFrom: [SCRunningApplication]? = nil, pixelScale: Double? = nil
  ) throws {
    // Sound from a stream of its own: for several apps, as a filter that
    // leaves windows out gives no sound at all, and for apps not filmed.
    let separateSound = sound && (mode == .apps || soundFrom != nil)
    let filter: SCContentFilter
    let config = SCStreamConfiguration()
    let size: CGSize
    switch mode {
    case .window:
      guard let window else { throw RollingError("window capture needs a window") }
      filter = SCContentFilter(desktopIndependentWindow: window)
      if #available(macOS 14.2, *) { config.includeChildWindows = true }
      config.ignoreShadowsSingleWindow = true
      size = filter.contentRect.size
    case .app, .apps:
      guard let display, !apps.isEmpty, let area = region ?? window?.frame else {
        throw RollingError("app capture needs the window's display and app")
      }
      filter = SCContentFilter(display: display, including: apps, exceptingWindows: except)
      config.sourceRect = CGRect(x: area.minX - display.frame.minX, y: area.minY - display.frame.minY, width: area.width, height: area.height)
      // The renderer draws its own shadow under each window.
      if mode == .apps { config.ignoreShadowsDisplay = true }
      size = area.size
    case .display:
      guard let display else { throw RollingError("display capture needs a display") }
      filter = SCContentFilter(display: display, excludingApplications: apps, exceptingWindows: [])
      size = display.frame.size
    }
    // A display made while this runs may still look 1x from here; whoever
    // made it knows better.
    let pointScale = pixelScale ?? Double(filter.pointPixelScale)
    scale = pointScale
    pixelWidth = Self.even(Double(size.width) * pointScale)
    pixelHeight = Self.even(Double(size.height) * pointScale)
    self.fps = fps
    // A window keeps its own corners; a rectangle of the screen has none.
    let wantAlpha = mode == .window || mode == .apps

    config.width = pixelWidth
    config.height = pixelHeight
    // Up to twice the video's rate: capped at it exactly, a frame that comes
    // a hair early is dropped and the next is a display refresh late, so the
    // video repeats frames. With more, every video frame has a fresh one.
    config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps * 2))
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.showsCursor = false
    config.queueDepth = 8
    config.scalesToFit = false
    config.captureResolution = .best
    config.capturesAudio = sound && !separateSound
    if config.capturesAudio {
      config.sampleRate = Int(Sound.rate)
      config.channelCount = 2
      config.excludesCurrentProcessAudio = true
    }
    try? FileManager.default.removeItem(at: url)
    writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    // Written in fragments, so a recording cut off by a crash, a kill or a
    // power cut keeps everything up to the last few seconds.
    writer.movieFragmentInterval = CMTime(value: 5, timescale: 1)
    let settings = try Self.videoSettings(codec: codec, alpha: wantAlpha, width: pixelWidth, height: pixelHeight, fps: fps, writer: writer)
    let chosen = settings[AVVideoCodecKey] as? AVVideoCodecType
    alpha = wantAlpha && (chosen == .hevcWithAlpha || chosen == .proRes4444)
    config.shouldBeOpaque = !alpha
    input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = true
    // Frame times kept to 1/60000 s, not QuickTime's 1/600: a frame rounded
    // past a frame boundary would show a frame late in the render.
    input.mediaTimeScale = 60000
    writer.movieTimeScale = 60000
    adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    guard writer.canAdd(input) else { throw RollingError("the writer refused the video settings") }
    writer.add(input)
    if sound {
      // Kept as PCM, so it is cut and mixed later to the sample, with no
      // encoder priming to allow for.
      let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Sound.rate, AVNumberOfChannelsKey: 2,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
      ])
      audio.expectsMediaDataInRealTime = true
      guard writer.canAdd(audio) else { throw RollingError("the writer refused the sound settings") }
      writer.add(audio)
      audioInput = audio
    } else {
      audioInput = nil
    }
    self.filter = filter
    self.config = config
    super.init()
    stream = SCStream(filter: filter, configuration: config, delegate: self)
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    if separateSound {
      guard let display else { throw RollingError("recording another app's sound needs the window's display") }
      let audio = SCStreamConfiguration()
      audio.capturesAudio = true
      audio.sampleRate = Int(Sound.rate)
      audio.channelCount = 2
      audio.excludesCurrentProcessAudio = true
      // Its frames go unused: as few and as small as can be.
      audio.width = 2
      audio.height = 2
      audio.minimumFrameInterval = CMTime(value: 1, timescale: 1)
      let heard = soundFrom ?? apps
      let separate = SCStream(filter: SCContentFilter(display: display, including: heard, exceptingWindows: []), configuration: audio, delegate: self)
      try separate.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
      soundStream = separate
    } else if sound {
      try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
    }
  }

  private static func even(_ value: Double) -> Int {
    let n = Int(value.rounded())
    return n + (n & 1)
  }

  private static func videoSettings(codec: Codec, alpha: Bool, width: Int, height: Int, fps: Int, writer: AVAssetWriter) throws -> [String: Any] {
    let color: [String: Any] = [
      AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
      AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
      AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]
    var base: [String: Any] = [AVVideoWidthKey: width, AVVideoHeightKey: height, AVVideoColorPropertiesKey: color]
    switch codec {
    case .prores:
      base[AVVideoCodecKey] = alpha ? AVVideoCodecType.proRes4444 : AVVideoCodecType.proRes422HQ
      return base
    case .hevc:
      // A master is re-encoded later, so it gets far more bits than a final:
      // 0.25 bits a pixel a second at the video's rate, so 0.125 a frame when
      // frames come at the capture's cap of twice that, still well above a
      // final's 0.08, without doubling the master's size.
      let bitrate = Double(width * height * fps) * 0.25
      var compression: [String: Any] = [
        AVVideoAverageBitRateKey: bitrate,
        AVVideoExpectedSourceFrameRateKey: fps * 2,
        AVVideoMaxKeyFrameIntervalKey: fps * 2,
        // No B-frames: each frame goes out as soon as it is encoded.
        AVVideoAllowFrameReorderingKey: false,
      ]
      if alpha {
        compression[kVTCompressionPropertyKey_TargetQualityForAlpha as String] = 0.95
        var settings = base
        settings[AVVideoCodecKey] = AVVideoCodecType.hevcWithAlpha
        settings[AVVideoCompressionPropertiesKey] = compression
        if writer.canApply(outputSettings: settings, forMediaType: .video) { return settings }
        compression.removeValue(forKey: kVTCompressionPropertyKey_TargetQualityForAlpha as String)
      }
      var settings = base
      settings[AVVideoCodecKey] = AVVideoCodecType.hevc
      settings[AVVideoCompressionPropertiesKey] = compression
      guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
        throw RollingError("this Mac can't encode HEVC at \(width)x\(height); try --codec prores")
      }
      return settings
    }
  }

  /// Starts capturing and returns the host time of the first frame.
  /// A still of the window taken before capture starts, while macOS hasn't
  /// yet put its "being shared" pill over the window's buttons.
  func still() async -> CGImage? {
    try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
  }

  func start() async throws -> Double {
    try await stream.startCapture()
    try await soundStream?.startCapture()
    let deadline = hostNow() + 5
    while hostNow() < deadline {
      if let t = queue.sync(execute: { firstTime.isValid ? firstTime.seconds : nil }) { return t }
      try await Task.sleep(nanoseconds: 5_000_000)
    }
    throw RollingError("no frame arrived from the window in 5 seconds; is it on screen and not minimized?")
  }

  /// Why recording can't go on, when it can't: the window closed, the
  /// capture stopped, or the file can't be written.
  var failure: String? {
    queue.sync {
      if let stopError { return "the capture stopped: \(stopError.localizedDescription)" }
      if writer.status == .failed { return "writing the master failed: \(writer.error?.localizedDescription ?? "unknown error")" }
      return nil
    }
  }

  /// Frames written so far.
  var frames: Int { queue.sync { framesWritten } }

  /// Bytes written to the master so far.
  var bytes: Int64 {
    // Read fresh each time: a URL caches the size it first saw.
    ((try? FileManager.default.attributesOfItem(atPath: writer.outputURL.path)[.size]) as? NSNumber)?.int64Value ?? 0
  }

  /// Stops capturing, holds the last frame until now, and finishes the file.
  /// Returns the master's duration in seconds. A capture that stopped by
  /// itself (the window closed) still keeps what it recorded.
  func stop() async throws -> Double {
    let end = CMClockGetTime(CMClockGetHostTimeClock())
    try? await stream.stopCapture()
    try? await soundStream?.stopCapture()
    let (writer, input, first, last) = queue.sync { (self.writer, self.input, self.firstTime, self.lastTime) }
    guard first.isValid else { throw RollingError("nothing was recorded") }
    queue.sync {
      input.markAsFinished()
      audioInput?.markAsFinished()
      writer.endSession(atSourceTime: CMTimeMaximum(end, last))
    }
    await writer.finishWriting()
    if writer.status != .completed {
      throw RollingError("writing the master failed: \(writer.error?.localizedDescription ?? "unknown error")")
    }
    if let stopError {
      tell("rolling: the capture stopped early (\(stopError.localizedDescription)); keeping what was recorded\n")
    }
    return CMTimeMaximum(end, last).seconds - first.seconds
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
    if type == .audio {
      writeSound(buffer)
      return
    }
    guard type == .screen, buffer.isValid,
      let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
      let raw = attachments.first?[.status] as? Int,
      SCFrameStatus(rawValue: raw) == .complete,
      let pixels = CMSampleBufferGetImageBuffer(buffer)
    else { return }
    let time = CMSampleBufferGetPresentationTimeStamp(buffer)
    if writer.status == .unknown {
      guard writer.startWriting() else { return }
      writer.startSession(atSourceTime: time)
      firstTime = time
    }
    guard writer.status == .writing else { return }
    if lastTime.isValid && time <= lastTime { return }
    guard CVPixelBufferGetWidth(pixels) == pixelWidth, CVPixelBufferGetHeight(pixels) == pixelHeight else {
      framesDropped += 1
      if !warnedSize {
        warnedSize = true
        tell("rolling: the window changed size; frames of the new size are skipped until it goes back to \(pixelWidth)x\(pixelHeight) pixels\n")
      }
      return
    }
    if input.isReadyForMoreMediaData, adaptor.append(pixels, withPresentationTime: time) {
      lastTime = time
      framesWritten += 1
    } else {
      framesDropped += 1
    }
  }

  /// Sound goes in once the first frame has started the file; what came
  /// before it is left out, as the frames before it are.
  private func writeSound(_ buffer: CMSampleBuffer) {
    guard let audioInput, buffer.isValid, writer.status == .writing, firstTime.isValid else { return }
    let end = CMTimeAdd(CMSampleBufferGetPresentationTimeStamp(buffer), CMSampleBufferGetDuration(buffer))
    guard end > firstTime else { return }
    if Sound.level(of: buffer) > Sound.floor { lastHeard = CMSampleBufferGetPresentationTimeStamp(buffer).seconds }
    if !(audioInput.isReadyForMoreMediaData && audioInput.append(buffer)) { soundDropped += 1 }
  }

  /// When sound was last heard, on the host clock; minus infinity before any.
  var heardAt: Double { queue.sync { lastHeard } }

  func stream(_ stream: SCStream, didStopWithError error: Error) {
    // Sound from another app can stop (it quit) while the window records on.
    if stream === soundStream {
      tell("rolling: the sound stopped recording (\(error.localizedDescription)); the rest is silent\n")
      return
    }
    queue.async { self.stopError = error }
  }
}
