import AVFoundation
import CryptoKit
import KokoroTTS

/// Narration: Kokoro text to speech running on the Mac's Neural Engine and
/// GPU through Core ML, with each word's timing for captions.
///
/// The models (about 240 MB) download once, pinned to one Hugging Face
/// revision and checked by SHA-256, into `~/Library/Application Support/
/// Rolling/kokoro` (`ROLLING_KOKORO` moves it). Loading takes a moment the
/// first time, while Core ML compiles them for this Mac; after that a
/// sentence takes a fraction of the time it takes to say.
enum Voice {
  /// The voice used when none is named.
  static let standard = "af_heart"

  static var folder: URL {
    if let custom = ProcessInfo.processInfo.environment["ROLLING_KOKORO"], !custom.isEmpty {
      return URL(tilde: custom)
    }
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    return support.appendingPathComponent("Rolling/kokoro")
  }

  /// Every voice: `a` American, `b` British; `f` female, `m` male.
  static var names: [String] {
    ([standard] + extras.compactMap { path, _, _ in
      path.hasPrefix("voices/") ? String(path.dropFirst(7).dropLast(4)) : nil
    }).sorted()
  }

  /// A voice's name for people: `bm_george` is "George, British man".
  static func label(_ name: String) -> String {
    let parts = name.split(separator: "_", maxSplits: 1)
    guard parts.count == 2, parts[0].count == 2 else { return name }
    let accent = ["a": "American", "b": "British"][String(parts[0].prefix(1))] ?? ""
    let who = parts[0].hasSuffix("f") ? "woman" : parts[0].hasSuffix("m") ? "man" : ""
    return "\(parts[1].capitalized), \([accent, who].filter { !$0.isEmpty }.joined(separator: " "))"
  }

  /// The pause after a line before the next may start, as scripts keep.
  static let tail = 0.35

  /// Says every narration line of the recording in `dir` again in `voice`
  /// at `pace`. Each keeps the start it was given unless the line before
  /// now runs into it; then it waits for that one, keeping the gap it had
  /// up to `tail`, and remembers where it belongs for a later revoice.
  /// The new clips replace the old only once all are made.
  static func revoice(_ dir: URL, voice: String, pace: Double) async throws -> (lines: Int, moved: Int) {
    guard names.contains(voice) else { throw RollingError("no voice named \(voice); `rolling voice list` shows them") }
    guard (0.5...2).contains(pace) else { throw RollingError("the pace has to be 0.5 to 2") }
    var session = try Session.load(dir)
    let said = session.events.indices.filter { session.events[$0].kind == .say }.sorted { session.events[$0].t < session.events[$1].t }
    guard !said.isEmpty else { return (0, 0) }
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("narration"), withIntermediateDirectories: true)
    var made: [String] = []
    var lines: [(index: Int, event: Event)] = []
    var moved = 0
    var oldEnd: Double?, newEnd: Double?
    do {
      for index in said {
        let old = session.events[index]
        let speech = try await say(old.text ?? "", voice: voice, speed: pace)
        let clip = "narration/\(UUID().uuidString.prefix(8).lowercased()).m4a"
        try speech.write(to: dir.appendingPathComponent(clip))
        made.append(clip)
        // Where it was meant to start, before any earlier revoice moved it.
        let want = old.asked ?? old.t
        var t = want
        if let oldEnd, let newEnd {
          // The breath it had after the line before, up to `tail`; one an
          // earlier revoice ran into gets the whole tail.
          let gap = want >= oldEnd ? min(tail, want - oldEnd) : tail
          t = max(want, newEnd + gap)
        }
        if t > want + 0.0005 { moved += 1 }
        oldEnd = old.t + (old.duration ?? 0)
        newEnd = t + speech.duration
        var line = old
        line.t = t
        line.asked = t > want + 0.0005 ? want : nil
        line.duration = speech.duration
        line.clip = clip
        line.voice = voice
        line.pace = pace == 1 ? nil : pace
        line.words = speech.words
        lines.append((index, line))
      }
    } catch {
      for clip in made { try? FileManager.default.removeItem(at: dir.appendingPathComponent(clip)) }
      throw error
    }
    let replaced = said.compactMap { session.events[$0].clip }
    for (index, line) in lines { session.events[index] = line }
    session.events.sort { $0.t < $1.t }
    try session.save(dir)
    for clip in replaced where clip.hasPrefix("narration/") && !clip.contains("..") {
      try? FileManager.default.removeItem(at: dir.appendingPathComponent(clip))
    }
    return (lines.count, moved)
  }

  /// Whether everything is downloaded.
  static var downloaded: Bool {
    let fm = FileManager.default
    return fm.fileExists(atPath: folder.appendingPathComponent(readyFile).path)
      && extras.allSatisfy { path, bytes, _ in
        (try? fm.attributesOfItem(atPath: folder.appendingPathComponent(path).path)[.size] as? NSNumber)?.intValue == bytes
      }
  }

  /// About how much the download is, to say before asking for it.
  static let downloadSize = "240 MB"

  /// Downloads whatever is missing, checking every file. `fraction` hears
  /// how far along it is, 0 to 1.
  static func download(progress: ((String) -> Void)? = nil, fraction: (@Sendable (Double) -> Void)? = nil) async throws {
    let root = folder
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    if !Disk.ignoring, let free = Disk.free(root), free < 400_000_000 {
      throw RollingError("the speech models need about 400 MB free; \(Disk.size(free)) is (--ignore-space downloads anyway)")
    }
    progress?("checking the speech models")
    _ = try await KokoroResourceProvider.huggingFace(cacheDirectory: root) { update in
      if update.phase == .downloading {
        progress?(String(format: "downloading the speech models, %.0f%%", update.fraction * 100))
        fraction?(update.fraction * 0.9)
      }
    }
    for (index, (path, bytes, sha)) in extras.enumerated() {
      fraction?(0.9 + 0.1 * Double(index) / Double(extras.count))
      let target = root.appendingPathComponent(path)
      if (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.intValue == bytes,
        let data = try? Data(contentsOf: target), hex(SHA256.hash(data: data)) == sha
      {
        continue
      }
      progress?("downloading \(path)")
      let url = URL(string: "https://huggingface.co/\(KokoroHostedModels.repoID)/resolve/\(KokoroHostedModels.revision)/\(path)")!
      let (data, response) = try await URLSession.shared.data(from: url)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw RollingError("couldn't download \(path)") }
      guard data.count == bytes, hex(SHA256.hash(data: data)) == sha else {
        throw RollingError("\(path) downloaded but isn't the file Rolling expects; not using it")
      }
      try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: target, options: .atomic)
    }
    try Data(KokoroHostedModels.revision.utf8).write(to: root.appendingPathComponent(readyFile), options: .atomic)
    fraction?(1)
  }

  /// Gets the models when they're missing, asking first: in a terminal it
  /// asks there; anywhere else (an agent, a script) it stops and says how
  /// to get them, so nothing this size downloads unasked.
  static func ensureDownloaded() async throws {
    guard !downloaded else { return }
    let refusal = RollingError("narration needs the voice models (about \(downloadSize), once): run `rolling voice get`")
    guard isatty(STDIN_FILENO) != 0, isatty(STDERR_FILENO) != 0 else { throw refusal }
    tell("rolling: narration needs the voice models (about \(downloadSize), once). Download them now? [Y/n] ")
    let answer = (readLine() ?? "n").trimmingCharacters(in: .whitespaces).lowercased()
    guard answer.isEmpty || answer == "y" || answer == "yes" else { throw refusal }
    try await download { tell("rolling: \($0)\n") }
  }

  /// The engine, loaded once per process and warmed on first use.
  static func engine() async throws -> KokoroTTS { try await Engine.shared.get() }

  /// Says `text`: the audio and when each word is said.
  static func say(_ text: String, voice: String = standard, speed: Double = 1) async throws -> Speech {
    guard names.contains(voice) else {
      throw RollingError("there's no voice \(voice); `rolling voice list` lists them")
    }
    guard (0.5...2).contains(speed) else { throw RollingError("speech speed has to be 0.5 to 2") }
    let tts = try await engine()
    let timed = try await tts.synthesizeTimed(
      text, voice: KokoroVoiceID(voice), options: KokoroSynthesisOptions(speed: Float(speed)))
    let speech = Speech(
      samples: timed.audio.samples, rate: timed.audio.sampleRate,
      words: timed.words.map { Speech.Word(text: $0.text, start: $0.start, end: $0.end) })
    return speech.checked()
  }

  private actor Engine {
    static let shared = Engine()
    private var loading: Task<KokoroTTS, Error>?

    func get() async throws -> KokoroTTS {
      if let loading { return try await loading.value }
      let task = Task<KokoroTTS, Error> {
        try await Voice.ensureDownloaded()
        let root = Voice.folder
        // ROLLING_VOICE_LOG=1 prints how long each part of loading takes.
        let log = ProcessInfo.processInfo.environment["ROLLING_VOICE_LOG"] != nil
        let began = Date()
        @Sendable func note(_ what: String) {
          if log { tell(String(format: "voice: %6.2f s  %@\n", Date().timeIntervalSince(began), what)) }
        }
        let tts = try await KokoroTTS.load(
          resources: .downloadedDirectory(root: root, compiledModelsDirectory: root.appendingPathComponent("compiled-v2")),
          g2pDirectory: root.appendingPathComponent("g2p"))
        note("models loaded")
        try await tts.prewarm { note("prewarm \($0)") }
        note("warm")
        return tts
      }
      loading = task
      do {
        return try await task.value
      } catch {
        loading = nil
        throw error
      }
    }
  }

  private static let readyFile = "rolling-ready"

  private static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

  /// What Rolling downloads beyond the starter bundle (which brings the
  /// models and af_heart): the English front end and the other voices, at
  /// `KokoroHostedModels.revision`. Path, bytes, SHA-256.
  static let extras: [(String, Int, String)] = [
    ("g2p/G2PDecoder.mlmodelc/analytics/coremldata.bin", 243, "dbf1767747fdc188222d467a45b04608b396c76c71db3abb18a5fb3680ef9827"),
    ("g2p/G2PDecoder.mlmodelc/coremldata.bin", 545, "607e960f19b4d9a30317a5a11869fcce84b300a909fcab2cc756c0d98e2dacd9"),
    ("g2p/G2PDecoder.mlmodelc/metadata.json", 3064, "e54e98484fd60d26f22fd3c4e7fe87b0d92a5d2de1f958cc3c4bb36d4ae06a44"),
    ("g2p/G2PDecoder.mlmodelc/model.mil", 19737, "fe647c598e0d9454d360b8ee49a59ae57ca147fc5330863ba84ccb90dce482ad"),
    ("g2p/G2PDecoder.mlmodelc/weights/weight.bin", 828030, "cbaeb4e743359f607ab161af0c6d8a817462fdaec622ee788ef8ef952c5f8214"),
    ("g2p/G2PEncoder.mlmodelc/analytics/coremldata.bin", 243, "cf7fbd7e7a65529b2d2bf3941e458a0ab6dff7a298bf48e205a1727c81c26a99"),
    ("g2p/G2PEncoder.mlmodelc/coremldata.bin", 398, "0f14d46ca9fd06c68b4717294575b2b99449e67d40b7a2c56f926bf05cd90b11"),
    ("g2p/G2PEncoder.mlmodelc/metadata.json", 2034, "c8e0cfd7f494ac1b3662ff8f1914b2b45f79ffb2791724cdc0576981996732e1"),
    ("g2p/G2PEncoder.mlmodelc/model.mil", 20392, "8c617e569f37286b056dad800d862dc145be9a95fa9ed43857bb646ba199d7da"),
    ("g2p/G2PEncoder.mlmodelc/weights/weight.bin", 694592, "6926bcd2827d21fec82839487b987e06f85fd8a6a5bb896bc4f6062461d014ec"),
    ("g2p/g2p_vocab.json", 1665, "295ed64b86c2820cd665b0602ae50c6947c0e82ac643082873e0be87dca282ce"),
    ("g2p/us_lexicon_cache.json", 10444631, "6b36ba313202227d6914ad32cd684a0304bd2757e9ec4158ea7bc36ec40e224e"),
    ("voices/af_alloy.bin", 522240, "c4a6b876047fd7fb472edf4ebd63cfac7c3b958a7cae7c106e8f038ca6308c45"),
    ("voices/af_aoede.bin", 522240, "4a004c33430762e2461eedb2013fad808ef4ab3121f5300f554476caf58d8361"),
    ("voices/af_bella.bin", 522240, "f69d836209b78eb8c66e75e3cda491e26ea838a3674257e9d4e5703cbaf55c8b"),
    ("voices/af_jessica.bin", 522240, "a240a5e3c15b43563d6e923bdca8ef5613a23471d9b77653694012435df23bd8"),
    ("voices/af_kore.bin", 522240, "9be5221b6a941c04b561959b8ff0b06e809444dcc4ab7e75a7b23606f691819e"),
    ("voices/af_nicole.bin", 522240, "cd2191ab31b914ed7b318416b0e4440fdf392ddad9106a060819aa600a64f59a"),
    ("voices/af_nova.bin", 522240, "18778272caa0d0eebaea251c35fd635f038434f9eee5e691d02a174bd328414f"),
    ("voices/af_river.bin", 522240, "00a2bcf82b1d86e8f19902ede58c65ccf6c0e43b44b7d74fad54e5d8933c9c30"),
    ("voices/af_sarah.bin", 522240, "4409fbc125afabacc615d94db5398d847006a737b0247d6892b7a9a0007a2f0a"),
    ("voices/af_sky.bin", 522240, "4435255c9744f3f31659e0d714ab7689bf65d9e77ec1cce060f083912614f0b9"),
    ("voices/am_adam.bin", 522240, "162b035ed91cfc48b6046982184c645f72edcdd1b82843347f605d7bf7b15716"),
    ("voices/am_echo.bin", 522240, "3968b92c3c4cd1c4416dbded36c13eaa388a90d5788d02a13e4d781f5f8cf3c3"),
    ("voices/am_eric.bin", 522240, "e8b5be17edd1e3636901ce7598baafe2dc8dd8ff707a0c23bf9e461add7e2832"),
    ("voices/am_fenrir.bin", 522240, "c27989f741f7ee34d273a39d8a595cc0837d35f5ced9a29b7cc162614616df43"),
    ("voices/am_liam.bin", 522240, "52403be32fd047c6a44517cb0bcd6b134f2a18baa73e70ef41651e0eab921ade"),
    ("voices/am_michael.bin", 522240, "1d1f21dd8da39c30705cd4c75d039d265e9bc4a2a93ed09bc9e1b1225eb95ba1"),
    ("voices/am_onyx.bin", 522240, "da5d135b424164916d75a68ffb4c2abce3d7d5ccc82dd1ee6cf447ce286145e6"),
    ("voices/am_puck.bin", 522240, "fcf73c989033e9233e0b98713eca600c8c74dcc1614b37009d5450ff4a2274a0"),
    ("voices/am_santa.bin", 522240, "61150cf726ab6c5ed7a99f90a304f91f5a72c00c592e89ec94e5df11c319227a"),
    ("voices/bf_alice.bin", 522240, "08afa6ba24da61ea5e8efa139e5aadc938d83f0a6da5a900adaf763ac1da5573"),
    ("voices/bf_emma.bin", 522240, "669fe0647f9dd04fcab92f1439a40eeb4c8b4ab1f82e4996fe3d918ce4a63b73"),
    ("voices/bf_isabella.bin", 522240, "3754352c4aaa46d17f27654ab7518d65b62ad6163a0f55a5f4330c2da2c4e94f"),
    ("voices/bf_lily.bin", 522240, "5e0ee32ebe64a467124976b14e69590746f1c4ce41a12b587a50c862edfea335"),
    ("voices/bm_daniel.bin", 522240, "6b3194bbceffb746733cbc22c8f593dd44e401a71d53895a2dca891bc595a1e8"),
    ("voices/bm_fable.bin", 522240, "f889083196807b4adb15e9204252165f503b8d33d3982e681c52443c49d798f1"),
    ("voices/bm_george.bin", 522240, "c4b235a4c1f2cd3b939fed08b899ce9385638b763f7b73a59616c4fc9bd6c9bc"),
    ("voices/bm_lewis.bin", 522240, "b8f671cef828c30e66fdf0b0756a76bba58f6bb3398cbbf27058642acbcedb97"),
  ]
}

/// Speech audio, mono, and when each word is said in it.
struct Speech {
  struct Word: Codable, Equatable {
    var text: String
    var start: Double
    var end: Double
  }

  var samples: [Float]
  var rate: Int
  var words: [Word]

  var duration: Double { Double(samples.count) / Double(rate) }

  /// The words in order, inside the audio, none overlapping the next and
  /// each lasting a moment, their edges on the sound itself: what captions
  /// rely on.
  ///
  /// The duration model hands a pause's silent frames to a word beside it
  /// ("1,200" ran on through the pause after it, and "U.K." started 0.1 s
  /// after its sound did). So each word sheds silence at its ends, and a
  /// word whose sound starts just before its frames do starts there.
  func checked() -> Speech {
    var out = self
    var floor = 0.0
    out.words = words.filter { !$0.text.isEmpty }.map { w in
      let start = min(max(w.start, floor), duration)
      let end = min(max(w.end, start + 0.01), duration)
      floor = end
      return Word(text: w.text, start: start, end: max(start, end))
    }
    // Loudness in 10 ms frames; sound is within 40 dB of the loudest frame.
    let step = max(1, rate / 100)
    let frames = samples.count / step
    guard frames > 0, !out.words.isEmpty else { return out }
    var energy = [Float](repeating: 0, count: frames)
    for k in 0..<frames {
      var sum: Float = 0
      for i in (k * step)..<((k + 1) * step) { sum += samples[i] * samples[i] }
      energy[k] = sum / Float(step)
    }
    let peak = energy.max() ?? 0
    guard peak > 0 else { return out }
    let threshold = max(peak * 1e-4, 1e-7)
    func loud(_ k: Int) -> Bool { k >= 0 && k < frames && energy[k] > threshold }
    let frame = Double(step) / Double(rate)
    var previousEnd = 0
    for i in out.words.indices {
      var a = Int(out.words[i].start / frame), b = max(a + 1, Int((out.words[i].end / frame).rounded(.up)))
      b = min(b, frames)
      while a < b - 1, !loud(a) { a += 1 }
      while b - 1 > a, !loud(b - 1) { b -= 1 }
      // Its sound began a little earlier, after a silence: start there.
      var k = a
      while k - 1 >= previousEnd, a - (k - 1) <= 15, loud(k - 1) { k -= 1 }
      if k < a, !loud(k - 1), k - 1 >= previousEnd { a = k }
      if loud(a) {
        out.words[i].start = Double(a) * frame
        out.words[i].end = max(out.words[i].start + 0.01, Double(b) * frame)
      }
      previousEnd = Int((out.words[i].end / frame).rounded(.up))
    }
    return out
  }

  /// Why `url` can't be written, or nil if its extension is one `write(to:)` takes.
  static func unwritable(_ url: URL) -> RollingError? {
    ["m4a", "wav", "caf"].contains(url.pathExtension.lowercased())
      ? nil : RollingError("can't write .\(url.pathExtension) audio: name it .m4a, .wav or .caf")
  }

  /// Writes the audio as AAC in an `.m4a`, or as 16-bit PCM in a `.wav` or `.caf`.
  func write(to url: URL, bitRate: Int = 64_000) throws {
    guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1),
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
    else { throw RollingError("can't make an audio buffer") }
    buffer.frameLength = AVAudioFrameCount(samples.count)
    samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
    // AAC for .m4a (narration clips), 16-bit PCM for .wav and .caf; Core
    // Audio's own error for anything else is a bare four-letter code.
    let settings: [String: Any]
    switch url.pathExtension.lowercased() {
    case "m4a":
      settings = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: bitRate]
    case "wav", "caf":
      settings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                  AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
    default:
      throw Self.unwritable(url)!
    }
    try? FileManager.default.removeItem(at: url)
    let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    try file.write(from: buffer)
  }
}

/// `rolling voice list | get | say TEXT [--voice NAME] [--speed X] [--out FILE.m4a|.wav|.caf]`.
func voiceCommand(_ args: Args) async throws {
  let rest = Array(args.positional.dropFirst(2))
  switch args.positional.dropFirst().first {
  case "list", nil:
    for name in Voice.names { print(name == Voice.standard ? "\(name)  (default)" : name) }
    print(Voice.downloaded ? "downloaded in \(Voice.folder.path)" : "not downloaded yet: `rolling voice get` (about 240 MB)")
  case "get":
    try await Voice.download { print($0) }
    print("ready in \(Voice.folder.path)")
  case "say":
    guard !rest.isEmpty else { throw RollingError("usage: rolling voice say TEXT [--voice NAME] [--speed X] [--out FILE.m4a|.wav|.caf]") }
    let text = rest.joined(separator: " ")
    let voice = args.flags["voice"] ?? Voice.standard
    let speed = try args.flags["speed"].map { v -> Double in
      guard let n = Double(v) else { throw RollingError("--speed takes a number") }
      return n
    } ?? 1
    if let out = args.flags["out"], let error = Speech.unwritable(URL(tilde: out)) { throw error }
    var clock = Date()
    _ = try await Voice.engine()
    let loaded = Date().timeIntervalSince(clock)
    clock = Date()
    let speech = try await Voice.say(text, voice: voice, speed: speed)
    let took = Date().timeIntervalSince(clock)
    print(String(format: "loaded in %.2f s; said %.2f s of speech in %.3f s (%.0f× real time)", loaded, speech.duration, took, speech.duration / took))
    for w in speech.words { print(String(format: "  %6.2f  %6.2f  %@", w.start, w.end, w.text)) }
    if let out = args.flags["out"] {
      let url = URL(tilde: out)
      try speech.write(to: url)
      print("wrote \(url.path)")
    }
  default:
    throw RollingError("usage: rolling voice list | get | say TEXT")
  }
}

/// Speaks `text` with the voice and pace `args` ask for, saves the clip in
/// `dir`'s narration folder, and returns its event at `t`.
func narration(_ text: String, at t: Double, args: Args, into dir: URL) async throws -> Event {
  let voice = args.flags["voice"] ?? Voice.standard
  let pace = try args.double("pace") ?? 1
  let caption = args.flags["caption"]
  if let caption { _ = try CaptionPlace.parse(caption) }
  let speech = try await Voice.say(text, voice: voice, speed: pace)
  let name = "narration/\(UUID().uuidString.prefix(8).lowercased()).m4a"
  try FileManager.default.createDirectory(at: dir.appendingPathComponent("narration"), withIntermediateDirectories: true)
  try speech.write(to: dir.appendingPathComponent(name))
  return Event(t: t, kind: .say, text: text, duration: speech.duration, clip: name, voice: voice, pace: pace == 1 ? nil : pace, words: speech.words, caption: caption)
}

/// `rolling say NAME --at SECONDS TEXT [--voice NAME] [--pace X] [--caption PLACE]`: narrates a
/// recording after the fact; `--clear` takes all its narration out, and
/// `--revoice [--voice NAME] [--pace X]` says it all again in another voice.
func sayCommand(_ args: Args) async throws {
  guard let name = args.positional.dropFirst().first else { throw RollingError("say needs a recording") }
  let dir = try Library.find(name)
  var session = try Session.load(dir)
  if args.switches.contains("clear") {
    let said = session.events.filter { $0.kind == .say }
    session.events.removeAll { $0.kind == .say }
    try session.save(dir)
    for clip in said.compactMap(\.clip) where clip.hasPrefix("narration/") && !clip.contains("..") {
      try? FileManager.default.removeItem(at: dir.appendingPathComponent(clip))
    }
    print("removed \(said.count) narration line\(said.count == 1 ? "" : "s") from \(dir.lastPathComponent)")
    return
  }
  if args.switches.contains("revoice") {
    let voice = args.flags["voice"] ?? Voice.standard
    let (lines, moved) = try await Voice.revoice(dir, voice: voice, pace: try args.double("pace") ?? 1)
    print(lines == 0 ? "\(dir.lastPathComponent) has no narration" :
      "said \(lines) line\(lines == 1 ? "" : "s") again as \(Voice.label(voice))" + (moved > 0 ? "; \(moved) moved later so none talks over another" : ""))
    return
  }
  let text = args.positional.dropFirst(2).joined(separator: " ")
  guard !text.isEmpty, let at = try args.double("at") else {
    throw RollingError("say needs --at SECONDS and the text to say, or --clear")
  }
  guard at >= 0, at < session.duration else {
    throw RollingError(String(format: "--at has to be within the recording, 0 to %.1f s", session.duration))
  }
  let event = try await narration(text, at: at, args: args, into: dir)
  // One voice at a time: a line that would talk over another is refused.
  let end = at + (event.duration ?? 0)
  let said = session.events.filter { $0.kind == .say }.map { (start: $0.t, end: $0.t + ($0.duration ?? 0), text: $0.text ?? "") }
  func clear(_ from: Double) -> Bool { !said.contains { $0.start < from + (end - at) && from < $0.end } }
  if let other = said.first(where: { $0.start < end && at < $0.end }) {
    if let clip = event.clip { try? FileManager.default.removeItem(at: dir.appendingPathComponent(clip)) }
    // The free start nearest the one asked for: right after a line, or
    // ending just as one begins.
    let length = end - at
    let free = ([0] + said.map(\.end) + said.map { $0.start - length })
      .filter { $0 >= 0 && $0 < session.duration && clear($0) }
      .min { abs($0 - at) < abs($1 - at) }
    throw RollingError(String(
      format: "that would talk over “%@” (%.1f to %.1f s); it lasts %.1f s%@", other.text, other.start, other.end, length,
      free.map { String(format: ", and the nearest free start is %.1f s", ($0 * 10).rounded(.up) / 10) } ?? ""))
  }
  session.events.append(event)
  session.events.sort { $0.t < $1.t }
  try session.save(dir)
  print(String(format: "%@ says “%@” from %.1f to %.1f s%@", dir.lastPathComponent, text, at, end,
    end > session.duration ? " (past the end of the recording: the render cuts it off there)" : ""))
}

/// One caption line: the words of narration shown together, in master time.
struct Caption {
  var words: [Speech.Word]
  /// When the line is on screen.
  var shown: ClosedRange<Double>
  /// Where it sits, when its `say` said.
  var place: CaptionPlace? = nil

  /// Breaks narration into lines of up to `chars` characters and 16 words,
  /// a line for two rows of type: each sentence starts a line, and clauses
  /// join the line before while they fit. Each is shown from just before
  /// its first word until just after its last or the next line.
  static func lines(_ events: [Event], chars: Int = 80) -> [Caption] {
    let most = 16
    var lines: [(words: [Speech.Word], place: CaptionPlace?)] = []
    for said in events.filter({ $0.kind == .say }).sorted(by: { $0.t < $1.t }) {
      var words = (said.words ?? []).map { Speech.Word(text: $0.text, start: said.t + $0.start, end: said.t + $0.end) }
      if words.isEmpty, let text = said.text, let d = said.duration, d > 0 {
        // No timings: spread the words over the clip.
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        words = parts.enumerated().map { i, w in
          Speech.Word(text: w, start: said.t + d * Double(i) / Double(parts.count), end: said.t + d * Double(i + 1) / Double(parts.count))
        }
      }
      let place = said.caption.flatMap { try? CaptionPlace.parse($0) }
      func length(_ w: [Speech.Word]) -> Int { w.map(\.text.count).reduce(0, +) + max(0, w.count - 1) }
      // Clauses end at punctuation. One too long for a line splits into
      // even lines, so no word is left alone on one.
      var line: [Speech.Word] = []
      var clause: [Speech.Word] = []
      func flush() {
        if !line.isEmpty { lines.append((line, place)) }
        line = []
      }
      func close(sentence: Bool) {
        guard !clause.isEmpty else { return }
        if !line.isEmpty, length(line) + 1 + length(clause) <= chars, line.count + clause.count <= most {
          line += clause
        } else {
          flush()
          let pieces = max(1, Int(ceil(max(Double(clause.count) / Double(most), Double(length(clause)) / Double(chars)))))
          let per = Int(ceil(Double(clause.count) / Double(pieces)))
          let split = stride(from: 0, to: clause.count, by: per).map { Array(clause[$0..<min(clause.count, $0 + per)]) }
          for piece in split.dropLast() { lines.append((piece, place)) }
          line = split.last ?? []
        }
        clause = []
        if sentence { flush() }
      }
      for word in words {
        clause.append(word)
        if let last = word.text.last, ".,!?;:".contains(last) { close(sentence: ".!?".contains(last)) }
      }
      close(sentence: true)
      flush()
    }
    // Each line from just before its first word to just after its last,
    // handing over to the next line at once: lines never overlap, and one
    // shows at least until its last word is said.
    var out: [Caption] = []
    var previousEnd = -Double.infinity
    for (i, (words, place)) in lines.enumerated() {
      let start = max(words.first!.start - 0.1, previousEnd)
      var end = words.last!.end + 0.4
      if i + 1 < lines.count { end = min(end, max(words.last!.end, lines[i + 1].words.first!.start - 0.1)) }
      end = max(end, start + 0.05)
      out.append(Caption(words: words, shown: start...end, place: place))
      previousEnd = end
    }
    return out
  }
}
