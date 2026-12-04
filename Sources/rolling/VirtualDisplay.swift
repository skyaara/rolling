import AppKit
import ObjectiveC
import ScreenCaptureKit

/// A hidden 2x (HiDPI) display to record a window on, so an app on a 1x
/// screen draws its text and lines at twice the pixels, as on a Retina one.
///
/// macOS makes it with `CGVirtualDisplay`, which Sidecar and display tools
/// use but isn't public API: its classes are reached through the
/// Objective-C runtime, and every step checks what it got, so a macOS that
/// changes them fails with a message, not a crash.
///
/// The display lives in a helper process (`rolling _display WxH`) that runs
/// AppKit's event loop, which the display needs to come up and change mode.
/// It exits when its input closes, so a recording that ends, fails or
/// crashes never leaves a display behind; macOS then moves the window back
/// onto a real screen.
final class HiDPIDisplay {
  let id: CGDirectDisplayID
  /// Where it is, in global points from the top-left of the main display.
  let bounds: CGRect
  private let process: Process
  private let input: Pipe

  /// Margins around a window placed on it: room for a menu bar on top.
  static let margin = CGSize(width: 32, height: 48)

  /// The smallest 16:9 display, in even points, that holds a window of
  /// `size` with the margins. macOS brings a 16:9 virtual display up at 2x by
  /// itself; one of another shape (a lyrics bar's 1464x456) comes up at 1x
  /// and won't switch.
  static func points(fitting size: CGSize) -> CGSize {
    let need = CGSize(width: size.width + margin.width * 2, height: size.height + margin.height * 2)
    let width = max(need.width, need.height * 16 / 9)
    let even = { (v: Double) in (v / 2).rounded(.up) * 2 }
    return CGSize(width: even(width), height: even(width * 9 / 16))
  }

  /// A display just big enough for a window of `size` points.
  init(fitting size: CGSize) throws {
    guard let path = Bundle.main.executablePath else { throw RollingError("can't find Rolling's own binary to make a 2x display") }
    let points = Self.points(fitting: size)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = ["_display", "\(Int(points.width))x\(Int(points.height))"]
    let input = Pipe(), output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    try process.run()
    // Its one line: the display's id and bounds, or why there's none.
    let lock = NSLock()
    var line = Data()
    let done = DispatchSemaphore(value: 0)
    output.fileHandleForReading.readabilityHandler = { handle in
      let chunk = handle.availableData
      lock.lock()
      defer { lock.unlock() }
      line.append(chunk)
      if chunk.isEmpty || line.contains(0x0A) {
        handle.readabilityHandler = nil
        done.signal()
      }
    }
    _ = done.wait(timeout: .now() + 15)
    output.fileHandleForReading.readabilityHandler = nil
    lock.lock()
    let got = line
    lock.unlock()
    let parts = String(decoding: got, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
    guard parts.count == 5, parts[0] != "error", let id = UInt32(parts[0]),
      let x = Double(parts[1]), let y = Double(parts[2]), let w = Double(parts[3]), let h = Double(parts[4])
    else {
      process.terminate()
      let why = parts.first == "error" ? parts.dropFirst().joined(separator: " ") : "it didn't come up"
      throw RollingError("can't make a 2x display: \(why)")
    }
    self.id = id
    bounds = CGRect(x: x, y: y, width: w, height: h)
    self.process = process
    self.input = input
  }

  /// Where a window's top-left goes on it.
  var windowOrigin: CGPoint { CGPoint(x: bounds.minX + Self.margin.width, y: bounds.minY + Self.margin.height) }

  /// Removes the display: the helper exits when its input closes.
  func close() {
    guard process.isRunning else { return }
    try? input.fileHandleForWriting.close()
    let deadline = Date().addingTimeInterval(3)
    while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    if process.isRunning { process.terminate() }
  }

  deinit { close() }

  // MARK: The helper process

  /// `rolling _display WxH`: makes the display, prints `id x y width height`
  /// (or `error why`), keeps it until its input closes.
  static func serve(_ spec: String?) -> Never {
    setvbuf(stdout, nil, _IONBF, 0)
    let size = spec.map { $0.lowercased().split(separator: "x").compactMap { Double($0) } } ?? []
    guard size.count == 2, size[0] >= 100, size[1] >= 100 else {
      print("error _display needs WIDTHxHEIGHT in points")
      exit(64)
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    var kept: AnyObject?
    Thread.detachNewThread {
      do {
        let (display, id) = try make(width: UInt32(size[0]), height: UInt32(size[1]))
        kept = display
        let b = CGDisplayBounds(id)
        print("\(id) \(Int(b.minX)) \(Int(b.minY)) \(Int(b.width)) \(Int(b.height))")
      } catch {
        print("error \(error)")
        exit(1)
      }
      // Until Rolling closes its end, or goes away.
      while !FileHandle.standardInput.availableData.isEmpty {}
      withExtendedLifetime(kept) {}
      exit(0)
    }
    app.run()
    exit(0)
  }

  /// Makes a display of `width` by `height` points at 2x and waits until
  /// it's in that mode.
  private static func make(width: UInt32, height: UInt32) throws -> (AnyObject, CGDirectDisplayID) {
    func type(_ name: String) throws -> NSObject.Type {
      guard let type = NSClassFromString(name) as? NSObject.Type else { throw RollingError("this macOS has no \(name)") }
      return type
    }
    func implementation(_ type: NSObject.Type, _ selector: Selector) throws -> IMP {
      guard type.instancesRespond(to: selector), let imp = class_getMethodImplementation(type, selector) else {
        throw RollingError("\(type) has no \(selector)")
      }
      return imp
    }
    func fresh(_ type: NSObject.Type) -> AnyObject { (type as AnyObject).perform(NSSelectorFromString("alloc")).takeUnretainedValue() }
    typealias InitDescriptor = @convention(c) (AnyObject, Selector, AnyObject) -> Unmanaged<AnyObject>?
    typealias InitMode = @convention(c) (AnyObject, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?
    typealias ApplySettings = @convention(c) (AnyObject, Selector, AnyObject) -> Bool

    let descriptor = try type("CGVirtualDisplayDescriptor").init()
    descriptor.setValue(DispatchQueue.main, forKey: "queue")
    descriptor.setValue("Rolling 2x", forKey: "name")
    descriptor.setValue(width * 2, forKey: "maxPixelsWide")
    descriptor.setValue(height * 2, forKey: "maxPixelsHigh")
    // About 254 pixels an inch: a Retina density, so macOS treats it as one.
    descriptor.setValue(NSValue(size: NSSize(width: Double(width) * 0.2, height: Double(height) * 0.2)), forKey: "sizeInMillimeters")
    descriptor.setValue(0x524F, forKey: "vendorID")
    descriptor.setValue(0x4C4C, forKey: "productID")
    descriptor.setValue(UInt32(getpid()), forKey: "serialNum")

    let displayType = try type("CGVirtualDisplay")
    let initDisplay = NSSelectorFromString("initWithDescriptor:")
    guard
      let display = unsafeBitCast(try implementation(displayType, initDisplay), to: InitDescriptor.self)(
        fresh(displayType), initDisplay, descriptor)?.takeRetainedValue()
    else { throw RollingError("macOS refused the display") }

    let modeType = try type("CGVirtualDisplayMode")
    let initMode = NSSelectorFromString("initWithWidth:height:refreshRate:")
    let makeMode = unsafeBitCast(try implementation(modeType, initMode), to: InitMode.self)
    // The full pixel size, and the same in points: the 2x mode is made from them.
    let modes = [(width * 2, height * 2), (width, height)].compactMap { makeMode(fresh(modeType), initMode, $0.0, $0.1, 60)?.takeRetainedValue() }
    let settings = try type("CGVirtualDisplaySettings").init()
    settings.setValue(1, forKey: "hiDPI")
    settings.setValue(modes, forKey: "modes")
    let apply = NSSelectorFromString("applySettings:")
    guard unsafeBitCast(try implementation(displayType, apply), to: ApplySettings.self)(display, apply, settings) else {
      throw RollingError("macOS refused the display's modes")
    }
    guard let id = (display as? NSObject)?.value(forKey: "displayID") as? UInt32, id != 0 else { throw RollingError("the display has no id") }

    // Up, then switched to its 2x mode: width by height points, twice the pixels.
    let deadline = Date().addingTimeInterval(8)
    while CGDisplayCopyDisplayMode(id) == nil, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
    let offered = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
    guard let doubled = offered.first(where: { $0.width == Int(width) && $0.pixelWidth == Int(width) * 2 }) else {
      throw RollingError("macOS offered no 2x mode")
    }
    if CGDisplayCopyDisplayMode(id)?.pixelWidth != doubled.pixelWidth {
      let error = CGDisplaySetDisplayMode(id, doubled, nil)
      guard error == .success else { throw RollingError("macOS wouldn't switch it to 2x (\(error.rawValue))") }
    }
    while CGDisplayCopyDisplayMode(id)?.pixelWidth != doubled.pixelWidth, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    guard CGDisplayCopyDisplayMode(id)?.pixelWidth == doubled.pixelWidth else { throw RollingError("it didn't switch to 2x in time") }
    return (display, id)
  }
}

/// A window moved onto a `HiDPIDisplay` for a recording, and back where it
/// was after.
final class OnHiDPI {
  let display: HiDPIDisplay
  private let pid: pid_t
  private let home: CGPoint
  private let size: CGSize
  private var undone = false

  init(window: SCWindow, pid: pid_t) throws {
    guard let ax = AX.window(pid, near: window.frame) else { throw RollingError("can't move the window: Accessibility can't reach it") }
    display = try HiDPIDisplay(fitting: window.frame.size)
    self.pid = pid
    home = window.frame.origin
    size = window.frame.size
    AX.setFrame(ax, origin: display.windowOrigin, size: nil)
  }

  /// Whether `window` landed on the display.
  func holds(_ window: SCWindow) -> Bool { display.bounds.contains(CGPoint(x: window.frame.midX, y: window.frame.midY)) }

  /// Puts the window back and removes the display; again does nothing.
  func undo() {
    guard !undone else { return }
    undone = true
    if let ax = AX.window(pid, near: CGRect(origin: display.windowOrigin, size: size)) { AX.setFrame(ax, origin: home, size: nil) }
    display.close()
  }

  deinit { undo() }
}
