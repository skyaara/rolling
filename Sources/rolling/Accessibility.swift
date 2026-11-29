import AppKit
import ApplicationServices
import ScreenCaptureKit

/// Finding things on screen through the Accessibility tree, so a script can
/// name a button by its label instead of guessing at pixels.
enum AX {
  static func isTrusted(prompt: Bool) -> Bool {
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
  }

  static func app(_ pid: pid_t) -> AXUIElement {
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, 1.5)
    return element
  }

  static func value(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value
  }

  static func string(_ element: AXUIElement, _ attribute: String) -> String? {
    value(element, attribute) as? String
  }

  /// What the tree walks need of one element, read in a single round trip
  /// to the app (one call instead of one per attribute: each is a message
  /// the app's main thread has to answer).
  struct Node {
    let element: AXUIElement
    let role: String?
    let children: [AXUIElement]
    let frame: CGRect?
    /// Title, description, value, placeholder, identifier, help: the texts
    /// a script can name it by, in that order of preference.
    let title: String?, description: String?, value: String?, placeholder: String?, identifier: String?, help: String?

    var labels: [String] { [title, description, value, placeholder, identifier, help].compactMap { $0 } }
  }

  private static let nodeAttributes = [
    kAXRoleAttribute, kAXChildrenAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXTitleAttribute,
    kAXDescriptionAttribute, kAXValueAttribute, kAXPlaceholderValueAttribute, kAXIdentifierAttribute, kAXHelpAttribute,
  ] as CFArray

  static func node(_ element: AXUIElement) -> Node {
    var out: CFArray?
    let read = AXUIElementCopyMultipleAttributeValues(element, nodeAttributes, AXCopyMultipleAttributeOptions(rawValue: 0), &out)
    let values = (read == .success ? out as? [AnyObject] : nil) ?? []
    func at(_ i: Int) -> AnyObject? {
      guard i < values.count else { return nil }
      let v = values[i]
      // A missing attribute comes back as an AXValue holding its error.
      if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError { return nil }  // swiftlint:disable:this force_cast
      return v
    }
    func text(_ i: Int) -> String? {
      guard let s = (at(i) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
      return s
    }
    var frame: CGRect?
    if let p = at(2), let z = at(3), CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(z) == AXValueGetTypeID() {
      var point = CGPoint.zero
      var size = CGSize.zero
      AXValueGetValue(p as! AXValue, .cgPoint, &point)  // swiftlint:disable:this force_cast
      AXValueGetValue(z as! AXValue, .cgSize, &size)  // swiftlint:disable:this force_cast
      frame = CGRect(origin: point, size: size)
    }
    return Node(
      element: element, role: at(0) as? String, children: (at(1) as? [AXUIElement]) ?? [], frame: frame,
      title: text(4), description: text(5), value: text(6), placeholder: text(7), identifier: text(8), help: text(9))
  }

  static func children(_ element: AXUIElement) -> [AXUIElement] {
    (value(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
  }

  static func frame(_ element: AXUIElement) -> CGRect? {
    guard let position = value(element, kAXPositionAttribute), let size = value(element, kAXSizeAttribute),
      CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
    else { return nil }
    var point = CGPoint.zero
    var extent = CGSize.zero
    // swiftlint:disable:next force_cast
    AXValueGetValue(position as! AXValue, .cgPoint, &point)
    // swiftlint:disable:next force_cast
    AXValueGetValue(size as! AXValue, .cgSize, &extent)
    return CGRect(origin: point, size: extent)
  }

  static func setFrame(_ element: AXUIElement, origin: CGPoint?, size: CGSize?) {
    if var size, let value = AXValueCreate(.cgSize, &size) {
      AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
    }
    if var origin, let value = AXValueCreate(.cgPoint, &origin) {
      AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
    }
  }

  static func windows(_ pid: pid_t) -> [AXUIElement] {
    (value(app(pid), kAXWindowsAttribute) as? [AXUIElement]) ?? []
  }

  static func focusedWindow(_ pid: pid_t) -> AXUIElement? {
    let app = app(pid)
    if let w = value(app, kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() {
      return (w as! AXUIElement)  // swiftlint:disable:this force_cast
    }
    if let w = value(app, kAXMainWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() {
      return (w as! AXUIElement)  // swiftlint:disable:this force_cast
    }
    return windows(pid).first
  }

  /// The app's window whose frame is closest to `frame`.
  /// How tall `window`'s title bar is, in points: twice the close button's
  /// middle, as macOS centres the buttons in it. 0 when the window is full
  /// screen, where the title bar is hidden; nil when it has no close button.
  static func titleBar(_ window: AXUIElement) -> Double? {
    if (value(window, "AXFullScreen") as? Bool) == true { return 0 }
    guard let button = value(window, kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID(),
      let b = frame(button as! AXUIElement),  // swiftlint:disable:this force_cast
      let w = frame(window)
    else { return nil }
    let bar = ((b.midY - w.minY) * 2).rounded()
    return (12...120).contains(bar) ? bar : nil
  }

  static func window(_ pid: pid_t, near frame: CGRect) -> AXUIElement? {
    windows(pid).min { a, b in
      distance(Self.frame(a), frame) < distance(Self.frame(b), frame)
    }
  }

  private static func distance(_ a: CGRect?, _ b: CGRect) -> Double {
    guard let a else { return .infinity }
    return abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height)
  }

  static func raise(_ window: AXUIElement, pid: pid_t) {
    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    AXUIElementSetAttributeValue(app(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
  }

  struct Query {
    var text: String?
    var role: String?
    var id: String?
    var index: Int

    var label: String {
      [text.map { "\"\($0)\"" }, role.map { "role \($0)" }, id.map { "id \($0)" }]
        .compactMap { $0 }.joined(separator: " ")
    }
  }

  /// The element `query` names under `root`, preferring an exact label over
  /// one that only contains the text, and visible elements over hidden ones.
  static func find(_ query: Query, in root: AXUIElement, within bounds: CGRect?) -> AXUIElement? {
    let wantRole = query.role.map(normalizeRole)
    let needle = query.text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    var exact: [AXUIElement] = []
    var partial: [AXUIElement] = []
    var queue: [(AXUIElement, Int)] = [(root, 0)]
    var head = 0
    while head < queue.count, head < 25_000 {
      let (element, depth) = queue[head]
      head += 1
      let n = node(element)
      if depth < 60 {
        for child in n.children { queue.append((child, depth + 1)) }
      }
      if let wantRole, n.role != wantRole { continue }
      if let id = query.id, n.identifier != id { continue }
      guard let frame = n.frame, frame.width > 0, frame.height > 0 else { continue }
      if let bounds, !bounds.insetBy(dx: -4, dy: -4).intersects(frame) { continue }
      guard let needle else {
        exact.append(element)
        if exact.count > query.index { break }
        continue
      }
      let labels = n.labels.map { $0.lowercased() }
      if labels.contains(needle) {
        exact.append(element)
        // Exact matches outrank partial ones, so the one asked for is found.
        if exact.count > query.index { break }
      } else if labels.contains(where: { $0.contains(needle) }) {
        partial.append(element)
      }
    }
    let matches = exact + partial
    guard query.index < matches.count else { return nil }
    return matches[query.index]
  }

  /// Every labelled element on screen under `root`, for writing scripts:
  /// role, label and centre in points relative to `origin`.
  static func describe(_ root: AXUIElement, origin: CGPoint, limit: Int = 400) -> [String] {
    var lines: [String] = []
    walk(root) { n in
      guard lines.count < limit else { return false }
      guard let frame = n.frame, frame.width > 0, frame.height > 0 else { return true }
      let label = [n.title, n.description, n.value, n.placeholder, n.identifier].compactMap { $0 }.first { $0.count < 80 }
      guard let label else { return true }
      let role = (n.role ?? "?").replacingOccurrences(of: "AX", with: "")
      lines.append(String(format: "%-14@ %-40@ x %4.0f  y %4.0f", role as NSString, "\"\(label)\"" as NSString, frame.midX - origin.x, frame.midY - origin.y))
      return true
    }
    return lines
  }

  /// Every element under `root`, breadth first. Each level's elements are
  /// read in parallel: the app answers them one at a time, but the round
  /// trips overlap instead of queueing behind each other.
  /// `visit` sees them in order and returns false to stop.
  static func walk(_ root: AXUIElement, maxDepth: Int = 60, maxNodes: Int = 25_000, visit: (Node) -> Bool) {
    var seen = 0
    var level = [root]
    var depth = 0
    while !level.isEmpty, depth <= maxDepth, seen < maxNodes {
      let current = level
      let read = UnsafeMutableBufferPointer<Node?>.allocate(capacity: current.count)
      read.initialize(repeating: nil)
      DispatchQueue.concurrentPerform(iterations: current.count) { i in read[i] = node(current[i]) }
      let nodes = read.compactMap { $0 }
      read.deallocate()
      for n in nodes {
        seen += 1
        if !visit(n) { return }
      }
      level = nodes.flatMap(\.children)
      depth += 1
    }
  }

  /// The window `rolling elements` reads, found through Accessibility alone
  /// (no screen-capture query): the one titled `title`, else the focused or
  /// main window, else the largest. Waits for it only while the app is still
  /// starting up.
  static func window(_ app: NSRunningApplication, title: String?) async -> AXUIElement? {
    let pid = app.processIdentifier
    let starting = app.launchDate.map { Date().timeIntervalSince($0) < 5 } ?? false
    let deadline = Date().addingTimeInterval(starting ? 5 : 0.25)
    while true {
      let candidates = windows(pid).filter { w in
        guard let f = frame(w) else { return false }
        return f.width >= 80 && f.height >= 60 && (value(w, kAXMinimizedAttribute) as? Bool) != true
      }
      var pick: AXUIElement?
      if let title {
        let lower = title.lowercased()
        pick = candidates.first { (string($0, kAXTitleAttribute) ?? "").lowercased().contains(lower) }
      } else if let focused = focusedWindow(pid), candidates.contains(where: { CFEqual($0, focused) }) {
        pick = focused
      }
      func area(_ w: AXUIElement) -> Double { frame(w).map { $0.width * $0.height } ?? 0 }
      pick = pick ?? candidates.max { area($0) < area($1) }
      if let pick { return pick }
      if Date() > deadline { return nil }
      try? await Task.sleep(nanoseconds: 50_000_000)
    }
  }

  private static func normalizeRole(_ role: String) -> String {
    if role.hasPrefix("AX") { return role }
    let names = [
      "button": "AXButton", "textfield": "AXTextField", "field": "AXTextField", "text": "AXStaticText",
      "link": "AXLink", "checkbox": "AXCheckBox", "menuitem": "AXMenuItem", "row": "AXRow",
      "cell": "AXCell", "tab": "AXRadioButton", "image": "AXImage", "popup": "AXPopUpButton",
      "textarea": "AXTextArea", "searchfield": "AXTextField", "slider": "AXSlider", "list": "AXList",
    ]
    return names[role.lowercased()] ?? "AX" + role.prefix(1).uppercased() + role.dropFirst()
  }
}

/// Finding, launching and placing the app a recording is of.
enum Apps {
  static func running(_ name: String) -> NSRunningApplication? {
    let lower = name.lowercased()
    return NSWorkspace.shared.runningApplications.first { app in
      app.bundleIdentifier?.lowercased() == lower || app.localizedName?.lowercased() == lower
    }
  }

  static func url(for name: String) -> URL? {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { return url }
    let file = name.hasSuffix(".app") ? name : name + ".app"
    if name.hasPrefix("/") { return URL(fileURLWithPath: file) }
    let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices"]
    return roots.map { URL(fileURLWithPath: $0).appendingPathComponent(file) }
      .first { FileManager.default.fileExists(atPath: $0.path) }
  }

  /// The app, launched if it isn't running, in front.
  static func open(_ name: String) async throws -> NSRunningApplication {
    if let app = running(name) {
      app.activate(options: [.activateAllWindows])
      return app
    }
    guard let url = url(for: name) else { throw RollingError("no app named \(name)") }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    let deadline = hostNow() + 15
    while hostNow() < deadline {
      if app.isFinishedLaunching, !AX.windows(app.processIdentifier).isEmpty { break }
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    return app
  }

  /// The window to record: the one whose title contains `title`, else the
  /// focused window, else the app's largest.
  static func window(of app: NSRunningApplication, title: String?) async throws -> (SCWindow, SCShareableContent) {
    let pid = app.processIdentifier
    let deadline = hostNow() + 5
    while true {
      let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
      let candidates: [SCWindow] = content.windows.filter { (w: SCWindow) -> Bool in
        guard w.owningApplication?.processID == pid, w.windowLayer == 0 else { return false }
        return w.frame.width >= 80 && w.frame.height >= 60
      }
      var pick: SCWindow?
      if let title {
        let lower = title.lowercased()
        pick = candidates.first { ($0.title ?? "").lowercased().contains(lower) }
      } else if let focused = AX.focusedWindow(pid), let frame = AX.frame(focused) {
        func gap(_ w: SCWindow) -> Double {
          let a: Double = abs(w.frame.minX - frame.minX) + abs(w.frame.minY - frame.minY)
          return a + abs(w.frame.width - frame.width)
        }
        pick = candidates.min { gap($0) < gap($1) }
      }
      func area(_ w: SCWindow) -> Double { Double(w.frame.width * w.frame.height) }
      pick = pick ?? candidates.max { area($0) < area($1) }
      if let pick { return (pick, content) }
      if hostNow() > deadline {
        let names = candidates.map { "\"\($0.title ?? "")\"" }.joined(separator: ", ")
        throw RollingError("no window of \(app.localizedName ?? "the app")\(title.map { " titled \"\($0)\"" } ?? "") is on screen\(names.isEmpty ? "" : "; it has \(names)")")
      }
      try await Task.sleep(nanoseconds: 200_000_000)
    }
  }

  /// Sizes the window to `size` points and centres it on its screen, unless
  /// `origin` places it.
  static func place(_ window: SCWindow, pid: pid_t, size: CGSize?, origin: CGPoint?) {
    guard size != nil || origin != nil, let ax = AX.window(pid, near: window.frame) else { return }
    var target = origin
    if target == nil, let size {
      let screens = NSScreen.screens
      let primaryHeight = screens.first?.frame.height ?? 0
      // NSScreen frames have a bottom-left origin; windows a top-left one.
      let screen = screens.first { s in
        let top = primaryHeight - s.frame.maxY
        return CGRect(x: s.frame.minX, y: top, width: s.frame.width, height: s.frame.height).contains(CGPoint(x: window.frame.midX, y: window.frame.midY))
      } ?? NSScreen.main
      if let visible = screen?.visibleFrame {
        let top = primaryHeight - visible.maxY
        target = CGPoint(x: (visible.midX - size.width / 2).rounded(), y: (top + (visible.height - size.height) / 2).rounded())
      }
    }
    AX.setFrame(ax, origin: target, size: size)
    AX.setFrame(ax, origin: nil, size: size)
  }
}
