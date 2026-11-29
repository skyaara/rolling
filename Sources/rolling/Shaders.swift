import AppKit
import CoreImage
import Metal

/// Shader backgrounds: a Metal function, written by someone or an agent, run
/// for every pixel of every frame at that frame's time in the video, so the
/// background moves and a render made again comes out the same.
///
/// A shader is one file, `~/.rolling/shaders/NAME.metal`, holding
///
///     float4 background(float2 uv, float2 size, float time)
///
/// where `uv` runs from (0, 0) at the top left to (1, 1) at the bottom
/// right, `size` is the video's size in pixels and `time` is seconds into
/// the video. Rolling wraps it in a compute kernel and compiles it while it
/// runs, with the Metal compiler macOS ships, so it needs no Xcode. A few
/// starters are built in; a saved shader of the same name replaces one.
/// The background option names one as `shader:NAME` or `shader:/path.metal`.
enum Shaders {
  struct Entry: Equatable {
    let name: String
    /// Where it was read from; nil for a built-in starter.
    let url: URL?
    let source: String
    var builtIn: Bool { url == nil }
    /// The file's first comment line.
    var summary: String {
      let first = source.split(separator: "\n").first.map(String.init) ?? ""
      return first.hasPrefix("//") ? first.dropFirst(2).trimmingCharacters(in: .whitespaces) : ""
    }
  }

  static var folder: URL { rollingHome.appendingPathComponent("shaders") }

  static func slug(_ name: String) -> String {
    let lowered = name.lowercased().replacingOccurrences(of: " ", with: "-")
    return String(lowered.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
  }

  /// Every shader: the starters (or the saved ones replacing them), then
  /// the saved ones, by name.
  static func all() -> [Entry] {
    let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
      .filter { $0.pathExtension == "metal" }
    var saved: [String: Entry] = [:]
    for url in files {
      if let source = try? String(contentsOf: url, encoding: .utf8) {
        let name = url.deletingPathExtension().lastPathComponent
        saved[name] = Entry(name: name, url: url, source: source)
      }
    }
    let starters = Self.starters.map { saved.removeValue(forKey: $0.name) ?? Entry(name: $0.name, url: nil, source: $0.source) }
    return starters + saved.values.sorted { $0.name < $1.name }
  }

  /// A shader by name (saved, else a starter) or by a `.metal` file's path.
  static func find(_ nameOrPath: String) throws -> Entry {
    if nameOrPath.contains("/") || nameOrPath.hasSuffix(".metal") {
      let url = URL(fileURLWithPath: (nameOrPath as NSString).expandingTildeInPath).standardizedFileURL
      guard let source = read(url) else { throw RollingError("can't read the shader \(url.path)") }
      return Entry(name: url.deletingPathExtension().lastPathComponent, url: url, source: source)
    }
    let name = slug(nameOrPath)
    let url = folder.appendingPathComponent(name + ".metal")
    if let source = read(url) { return Entry(name: name, url: url, source: source) }
    if let starter = starters.first(where: { $0.name == name }) { return Entry(name: name, url: nil, source: starter.source) }
    throw RollingError("no shader named \(nameOrPath); `rolling shader list` shows them")
  }

  private static var reads: [String: (Date, String)] = [:]

  /// A file's text, read again only when it changes: a render asks every frame.
  private static func read(_ url: URL) -> String? {
    guard let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return nil }
    lock.lock()
    if let (at, text) = reads[url.path], at == modified { lock.unlock(); return text }
    lock.unlock()
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    lock.lock(); reads[url.path] = (modified, text); lock.unlock()
    return text
  }

  /// Writes a new shader to edit: a starter's source, or a short template.
  static func create(_ name: String, from starter: String?) throws -> URL {
    let name = slug(name)
    guard !name.isEmpty else { throw RollingError("a shader needs a name") }
    let url = folder.appendingPathComponent(name + ".metal")
    guard !FileManager.default.fileExists(atPath: url.path) else { throw RollingError("\(url.path) already exists") }
    let source = try starter.map { try find($0).source } ?? template(name)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try source.write(to: url, atomically: true, encoding: .utf8)
    return url
  }

  static func template(_ name: String) -> String {
    """
    // \(name): a background for Rolling, run for every pixel of every frame.
    //   uv    where the pixel is: (0, 0) top left, (1, 1) bottom right
    //   size  the video's size in pixels
    //   time  seconds into the video
    // Return the pixel's colour as (red, green, blue, 1), each 0 to 1.
    // rolling::hash(p), rolling::noise(p) and rolling::fbm(p) are there to use.
    float4 background(float2 uv, float2 size, float time) {
      float3 top = float3(0.07, 0.08, 0.14);
      float3 bottom = float3(0.02, 0.02, 0.04);
      float3 col = mix(top, bottom, uv.y);
      col += 0.03 * sin(time * 0.5 + uv.x * 3.0);
      return float4(col, 1.0);
    }

    """
  }

  // MARK: Compiling

  private static let lock = NSLock()
  private static var pipelines: [String: MTLComputePipelineState] = [:]
  private static var failures: [String: String] = [:]
  private static var warned: Set<String> = []

  /// The kernel wrapped round a shader: Rolling's helpers before it, the
  /// entry point after, and `#line` so errors point into the shader's file.
  private static func program(_ entry: Entry) -> String {
    """
    #include <metal_stdlib>
    using namespace metal;
    namespace rolling {
      inline float hash(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
      }
      inline float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i), hash(i + float2(1, 0)), u.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), u.x), u.y);
      }
      inline float fbm(float2 p) {
        float v = 0.0, a = 0.5;
        for (int k = 0; k < 4; k++) { v += a * noise(p); p = p * 2.03 + 17.1; a *= 0.5; }
        return v;
      }
    }
    #line 1 "\(entry.name).metal"
    \(entry.source)
    #line 1 "rolling"
    struct RollingFrame { float2 origin; float2 region; float2 size; float time; float flip; };
    kernel void rolling_background(
      texture2d<float, access::write> out [[texture(0)]], constant RollingFrame &f [[buffer(0)]],
      uint2 gid [[thread_position_in_grid]]) {
      if (gid.x >= out.get_width() || gid.y >= out.get_height()) return;
      // The pixel's centre on the canvas, y down from the top.
      float up = f.flip > 0.5 ? f.origin.y + f.region.y - float(gid.y) - 0.5 : f.origin.y + float(gid.y) + 0.5;
      float2 px = float2(f.origin.x + float(gid.x) + 0.5, f.size.y - up);
      float4 c = background(px / f.size, f.size, f.time);
      // A little noise, less than one step of 8 bits, so smooth light doesn't band.
      float n = fract(sin(dot(px, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
      out.write(float4(saturate(c.rgb + n / 255.0), 1.0), gid);
    }
    """
  }

  private static func key(_ entry: Entry) -> String { "\(entry.name)|\(entry.source.hashValue)" }

  /// The compiled kernel for `entry` on `device`, compiled once per source.
  static func pipeline(_ entry: Entry, device: MTLDevice) throws -> MTLComputePipelineState {
    let id = key(entry) + "|\(device.registryID)"
    lock.lock()
    if let hit = pipelines[id] { lock.unlock(); return hit }
    if let failed = failures[id] { lock.unlock(); throw RollingError(failed) }
    lock.unlock()
    do {
      let library = try device.makeLibrary(source: program(entry), options: nil)
      guard let function = library.makeFunction(name: "rolling_background") else { throw RollingError("no kernel") }
      let state = try device.makeComputePipelineState(function: function)
      lock.lock(); pipelines[id] = state; lock.unlock()
      return state
    } catch {
      let message = describe(error, entry)
      lock.lock(); failures[id] = message; lock.unlock()
      throw RollingError(message)
    }
  }

  /// The compiler's errors, only the lines about the shader's own file.
  private static func describe(_ error: Error, _ entry: Entry) -> String {
    let text = (error as NSError).localizedDescription
    if text.contains("undeclared identifier 'background'") {
      return "\(entry.name) needs a function float4 background(float2 uv, float2 size, float time)"
    }
    let lines = text.split(separator: "\n").map(String.init).filter { $0.contains("\(entry.name).metal:") && $0.contains("error") }
    let body = lines.isEmpty ? text : lines.joined(separator: "\n")
    return "\(entry.name) doesn't compile:\n\(body)"
  }

  /// Why `entry` can't be used, or nil when it compiles.
  static func problem(_ entry: Entry) -> String? {
    guard let device = MTLCreateSystemDefaultDevice() else { return "no Metal device" }
    do {
      _ = try pipeline(entry, device: device)
      return nil
    } catch {
      return "\(error)"
    }
  }

  // MARK: Drawing

  /// The shader's frame at `time`, `size` pixels, as a Core Image picture
  /// drawn on the GPU when it's rendered.
  static func image(_ entry: Entry, size: CGSize, time: Double) throws -> CIImage {
    guard let device = MTLCreateSystemDefaultDevice() else { throw RollingError("no Metal device") }
    // Compile now, so a broken shader is caught before it's drawn.
    _ = try pipeline(entry, device: device)
    let rect = CGRect(origin: .zero, size: size)
    // Drawn a little past the frame and cropped back: a crop exactly the
    // kernel's own size is dropped as doing nothing, and Core Image then
    // stretches the kernel's edge pixels over everything around the frame.
    let drawn = try ShaderKernel.apply(withExtent: rect.insetBy(dx: -4, dy: -4), inputs: nil, arguments: [
      "entry": EntryBox(entry), "size": size, "time": time,
    ])
    // The shader writes sRGB colours; let Core Image bring them into its working space.
    return (drawn.matchedToWorkingSpace(from: CGColorSpace(name: CGColorSpace.sRGB)!) ?? drawn).cropped(to: rect)
  }

  /// Says once per shader that it couldn't be used.
  static func warnOnce(_ name: String, _ message: String) {
    lock.lock()
    let first = warned.insert(name).inserted
    lock.unlock()
    if first { FileHandle.standardError.write(Data("rolling: \(message); using dark\n".utf8)) }
  }

  private static let context: CIContext? = MTLCreateSystemDefaultDevice().map {
    CIContext(mtlDevice: $0, options: [.cacheIntermediates: false, .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
  }

  /// One frame as a picture, for a still or the studio's tile.
  static func still(_ entry: Entry, size: CGSize, time: Double) throws -> CGImage {
    guard let context else { throw RollingError("no Metal device") }
    let image = try self.image(entry, size: size, time: time)
    guard let cg = context.createCGImage(image, from: CGRect(origin: .zero, size: size), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else {
      throw RollingError("couldn't draw \(entry.name)")
    }
    return cg
  }

  private static var thumbnails: [String: CGImage] = [:]

  /// The studio's tile for a shader, a moment into it.
  static func thumbnail(_ entry: Entry) -> CGImage? {
    let id = key(entry)
    lock.lock()
    if let hit = thumbnails[id] { lock.unlock(); return hit }
    lock.unlock()
    guard let cg = try? still(entry, size: CGSize(width: 192, height: 108), time: 4) else { return nil }
    lock.lock(); thumbnails[id] = cg; lock.unlock()
    return cg
  }

  /// Compiles `entry` and draws a frame on its own, timing it. A shader
  /// that keeps the GPU past `limit` seconds is reported as too slow (macOS
  /// stops it shortly after).
  static func check(_ entry: Entry, size: CGSize = CGSize(width: 1920, height: 1080), limit: Double = 3) throws -> Double {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw RollingError("no Metal device") }
    let state = try pipeline(entry, device: device)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Int(size.width), height: Int(size.height), mipmapped: false)
    descriptor.usage = [.shaderWrite]
    descriptor.storageMode = .private
    guard let texture = device.makeTexture(descriptor: descriptor), let commands = queue.makeCommandBuffer(),
      let encoder = commands.makeComputeCommandEncoder()
    else { throw RollingError("couldn't set up the GPU") }
    ShaderKernel.encode(encoder, state, texture, frame: .init(region: CGRect(origin: .zero, size: size), size: size, time: 1, flip: false))
    encoder.endEncoding()
    let done = DispatchSemaphore(value: 0)
    commands.addCompletedHandler { _ in done.signal() }
    let began = Date()
    commands.commit()
    guard done.wait(timeout: .now() + limit) == .success else {
      throw RollingError("\(entry.name) took more than \(Int(limit)) s to draw one frame; is there a loop that never ends?")
    }
    if let error = commands.error { throw RollingError("\(entry.name) failed on the GPU: \(error.localizedDescription)") }
    return Date().timeIntervalSince(began)
  }

  // MARK: Starters

  static let starters: [(name: String, source: String)] = [
    (
      "drift",
      """
      // Soft coloured lights drifting slowly over a deep blue base.
      float4 background(float2 uv, float2 size, float time) {
        float aspect = size.x / size.y;
        float2 p = float2(uv.x * aspect, uv.y);
        float3 col = float3(0.015, 0.02, 0.06);
        float3 tints[4] = {
          float3(0.16, 0.32, 0.95), float3(0.52, 0.22, 0.92), float3(0.08, 0.68, 0.78), float3(0.92, 0.32, 0.55)
        };
        for (int i = 0; i < 4; i++) {
          float k = float(i);
          float2 c = float2(aspect * (0.5 + 0.42 * sin(time * 0.11 + k * 1.7)), 0.5 + 0.42 * cos(time * 0.09 + k * 2.3));
          float d = length(p - c);
          col += tints[i] * exp(-d * d * 4.0) * 0.42;
        }
        return float4(col, 1.0);
      }

      """
    ),
    (
      "waves",
      """
      // Ribbons of light rolling slowly across a dark violet sky.
      float4 background(float2 uv, float2 size, float time) {
        float aspect = size.x / size.y;
        float x = uv.x * aspect;
        float3 col = mix(float3(0.03, 0.02, 0.07), float3(0.07, 0.035, 0.14), uv.y);
        for (int i = 0; i < 5; i++) {
          float k = float(i);
          float y = 0.34 + k * 0.08
            + 0.06 * sin(x * (1.5 + k * 0.3) + time * (0.22 + k * 0.04) + k)
            + 0.025 * sin(x * 3.3 - time * 0.3 + k * 2.0);
          float d = abs(uv.y - y);
          float glow = exp(-d * 120.0) * 0.45 + exp(-d * 16.0) * 0.1;
          col += glow * mix(float3(0.35, 0.45, 1.0), float3(0.9, 0.42, 0.95), k / 4.0);
        }
        return float4(col, 1.0);
      }

      """
    ),
    (
      "halftone",
      """
      // A cloud drifting over dark zinc, drawn as a halftone of small dots.
      float4 background(float2 uv, float2 size, float time) {
        float span = max(size.x, size.y);
        float2 q = uv * size / span;
        float2 warp = float2(
          rolling::fbm(q * 2.6 + float2(0.0, time * 0.035)), rolling::fbm(q * 2.6 + float2(5.2, -time * 0.03)));
        float cloud = rolling::fbm(q * 2.2 + warp * 1.7 + float2(time * 0.018, -time * 0.01));
        float light = exp(-pow(length(q - float2(0.5, 0.42) * size / span) * 2.1, 2.0));
        float cell = size.y / 140.0;
        float2 g = fmod(uv * size, cell) - cell * 0.5;
        float level = smoothstep(0.3, 0.68, cloud) * (0.35 + 0.65 * light);
        float r = level * cell * 0.4;
        float dots = r > 0.05 ? 1.0 - smoothstep(r - 0.8, r + 0.8, length(g)) : 0.0;
        float3 col = float3(0.035, 0.035, 0.043) + light * 0.035 + dots * (0.16 + 0.26 * light);
        return float4(col, 1.0);
      }

      """
    ),
    (
      "contours",
      """
      // Contour lines of a slowly shifting landscape, like a moving map.
      static float height(float2 p, float time) {
        return rolling::fbm(p + float2(time * 0.02, -time * 0.015) + rolling::fbm(p * 0.7 - time * 0.01));
      }

      float4 background(float2 uv, float2 size, float time) {
        float scale = 2.2;
        float2 p = uv * float2(size.x / size.y, 1.0) * scale;
        float e = scale / size.y;
        float h = height(p, time) * 16.0;
        float hx = height(p + float2(e, 0.0), time) * 16.0;
        float hy = height(p + float2(0.0, e), time) * 16.0;
        // How far, in pixels, to the nearest line.
        float slope = max(length(float2(hx - h, hy - h)), 1e-4);
        float d = abs(fract(h + 0.5) - 0.5) / slope;
        float line = 1.0 - smoothstep(0.5, 1.5, d);
        float strong = fmod(floor(h + 0.5), 4.0) == 0.0 ? 1.0 : 0.0;
        float3 ground = mix(float3(0.05, 0.06, 0.07), float3(0.025, 0.03, 0.035), uv.y);
        float3 col = mix(ground, float3(0.72, 0.8, 0.86), line * (0.14 + 0.2 * strong));
        return float4(col, 1.0);
      }

      """
    ),
  ]
}

/// Carries a shader through Core Image's arguments.
private final class EntryBox: NSObject {
  let entry: Shaders.Entry
  init(_ entry: Shaders.Entry) { self.entry = entry }
}

/// Runs a shader's kernel inside Core Image's own command buffer, into the
/// texture Core Image hands it, so frames are drawn and synchronised with
/// the rest of the picture.
private final class ShaderKernel: CIImageProcessorKernel {
  struct Frame {
    var origin: SIMD2<Float>
    var region: SIMD2<Float>
    var size: SIMD2<Float>
    var time: Float
    var flip: Float

    init(region: CGRect, size: CGSize, time: Double, flip: Bool) {
      origin = SIMD2(Float(region.minX), Float(region.minY))
      self.region = SIMD2(Float(region.width), Float(region.height))
      self.size = SIMD2(Float(size.width), Float(size.height))
      self.time = Float(time)
      self.flip = flip ? 1 : 0
    }
  }

  override class var outputFormat: CIFormat { .RGBAh }

  override class func process(with inputs: [CIImageProcessorInput]?, arguments: [String: Any]?, output: CIImageProcessorOutput) throws {
    guard let entry = (arguments?["entry"] as? EntryBox)?.entry, let size = arguments?["size"] as? CGSize,
      let time = arguments?["time"] as? Double, let commands = output.metalCommandBuffer, let texture = output.metalTexture
    else { throw RollingError("a shader background needs Metal") }
    let state = try Shaders.pipeline(entry, device: commands.device)
    guard let encoder = commands.makeComputeCommandEncoder() else { throw RollingError("couldn't draw \(entry.name)") }
    // Core Image's textures run top-down while its coordinates run up.
    encode(encoder, state, texture, frame: Frame(region: output.region, size: size, time: time, flip: true))
    encoder.endEncoding()
  }

  static func encode(_ encoder: MTLComputeCommandEncoder, _ state: MTLComputePipelineState, _ texture: MTLTexture, frame: Frame) {
    var frame = frame
    encoder.setComputePipelineState(state)
    encoder.setTexture(texture, index: 0)
    encoder.setBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
    let w = state.threadExecutionWidth
    let h = max(1, state.maxTotalThreadsPerThreadgroup / w)
    encoder.dispatchThreads(
      MTLSize(width: texture.width, height: texture.height, depth: 1), threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
  }
}
