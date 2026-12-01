import CoreGraphics
import Foundation

/// Moves the real mouse and types on the real keyboard, the way a person
/// would: curved, eased mouse paths at 120 Hz, keys at a human pace.
final class Driver {
  private let source = CGEventSource(stateID: .hidSystemState)
  private var rng: Rng
  /// Above 1 is faster.
  let speed: Double
  private var buttonDown = false

  init(seed: UInt64, speed: Double) {
    rng = Rng(seed: seed)
    self.speed = max(0.1, speed)
  }

  var position: CGPoint { CGEvent(source: nil)?.location ?? .zero }

  // MARK: Mouse

  /// One real input at a time: steps run together take turns with the one
  /// mouse and keyboard, each turn a moment long.
  static let input = NSLock()

  /// Glides to `target` along a gentle arc, slowing into it.
  func move(to target: CGPoint, duration: Double? = nil) {
    glide(from: position, to: target, duration: duration) { p in
      post(buttonDown ? .leftMouseDragged : .mouseMoved, at: p)
    }
  }

  /// The same glide as `move`, from `start`, handing each point to `step`
  /// rather than moving the real mouse: for a cursor that is only drawn.
  func glide(from start: CGPoint, to target: CGPoint, duration: Double? = nil, _ step: (CGPoint) -> Void) {
    let dx = target.x - start.x
    let dy = target.y - start.y
    let distance = (dx * dx + dy * dy).squareRoot()
    guard distance > 0.5 else {
      step(target)
      return
    }
    let time = (duration ?? min(1.0, max(0.28, 0.22 + distance / 1500))) / speed
    // A control point off to one side makes the path an arc, as a wrist does.
    let bend = distance * (0.06 + 0.08 * rng.next()) * (rng.next() < 0.5 ? -1 : 1)
    let control = CGPoint(x: start.x + dx / 2 - dy / distance * bend, y: start.y + dy / 2 + dx / distance * bend)
    let steps = max(2, Int(time * 120))
    let begin = hostNow()
    for i in 1...steps {
      let u = ease(Double(i) / Double(steps))
      let a = 1 - u
      let p = CGPoint(
        x: a * a * start.x + 2 * a * u * control.x + u * u * target.x,
        y: a * a * start.y + 2 * a * u * control.y + u * u * target.y)
      step(p)
      let due = begin + time * Double(i) / Double(steps)
      pause(due - hostNow())
    }
  }

  func click(at point: CGPoint, button: CGMouseButton = .left, count: Int = 1) {
    let (down, up): (CGEventType, CGEventType) = button == .right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
    for n in 1...max(1, count) {
      post(down, at: point, button: button, clicks: n)
      pause(0.06 + 0.03 * rng.next())
      post(up, at: point, button: button, clicks: n)
      if n < count { pause(0.09) }
    }
  }

  /// Takes the real mouse to `point` and clicks there, in one turn: for a
  /// drawn cursor that has just glided there. The jump doesn't show, as the
  /// real cursor isn't recorded.
  func jumpClick(at point: CGPoint, button: CGMouseButton = .left, count: Int = 1) {
    Self.input.lock()
    defer { Self.input.unlock() }
    post(.mouseMoved, at: point)
    pause(0.02)
    click(at: point, button: button, count: count)
  }

  func drag(to target: CGPoint, duration: Double?) {
    let start = position
    post(.leftMouseDown, at: start)
    buttonDown = true
    pause(0.12)
    move(to: target, duration: duration)
    pause(0.08)
    post(.leftMouseUp, at: target)
    buttonDown = false
  }

  /// Scrolls by `dy` points (positive is down) and `dx` (positive is right),
  /// spread over `duration` like a trackpad flick.
  func scroll(dx: Double, dy: Double, duration: Double) {
    let steps = max(4, Int(duration / speed * 60))
    var sentX = 0.0
    var sentY = 0.0
    let begin = hostNow()
    for i in 1...steps {
      let u = easeOut(Double(i) / Double(steps))
      let wantX = dx * u
      let wantY = dy * u
      let stepX = Int32((wantX - sentX).rounded())
      let stepY = Int32((wantY - sentY).rounded())
      sentX += Double(stepX)
      sentY += Double(stepY)
      if stepX != 0 || stepY != 0,
        let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: -stepY, wheel2: -stepX, wheel3: 0)
      {
        e.post(tap: .cghidEventTap)
      }
      pause(begin + duration / speed * Double(i) / Double(steps) - hostNow())
    }
  }

  private func post(_ type: CGEventType, at point: CGPoint, button: CGMouseButton = .left, clicks: Int = 1) {
    guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button) else { return }
    // No modifier rides along on a plain click.
    e.flags = []
    if type != .mouseMoved { e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
    e.post(tap: .cghidEventTap)
  }

  /// The minimum-jerk profile, the shape of a person's reach: no sudden
  /// start or stop, fastest halfway.
  private func ease(_ u: Double) -> Double {
    u * u * u * (10 - 15 * u + 6 * u * u)
  }

  private func easeOut(_ u: Double) -> Double { 1 - pow(1 - min(1, max(0, u)), 3) }

  // MARK: Keyboard

  /// Types `text` at about `cps` characters a second, a little unevenly;
  /// into the app `pid` when given, whether or not it is in front.
  func type(_ text: String, cps: Double, to pid: pid_t? = nil) {
    for ch in text {
      if ch == "\n" {
        tap(key: Keys.code["return"]!, flags: [], to: pid)
      } else if let (code, shift) = Keys.character(ch) {
        tap(key: code, flags: shift ? .maskShift : [], to: pid)
      } else {
        unicode(String(ch), to: pid)
      }
      var gap = 1 / max(1, cps * speed)
      gap *= 0.65 + 0.7 * rng.next()
      if ch == " " || ch == "," || ch == "." { gap *= 1.4 }
      pause(gap)
    }
  }

  /// Presses a key chord like `cmd+shift+k` and returns how it reads, `⌘⇧K`.
  /// Into the app `pid` when given, whether or not it is in front.
  @discardableResult
  func key(_ chord: String, to pid: pid_t? = nil) throws -> String {
    let (code, flags, label) = try Keys.parse(chord)
    tap(key: code, flags: flags, to: pid)
    return label
  }

  /// A key pressed and let go; sent to the app `pid` rather than whichever
  /// is in front, when given. Each press is one turn with the keyboard.
  private func tap(key: CGKeyCode, flags: CGEventFlags, to pid: pid_t? = nil) {
    Self.input.lock()
    defer { Self.input.unlock() }
    // Modifiers go down before the key and up after it, each its own
    // event, as on a keyboard: apps that follow modifiers by those events
    // (Zed, other GPU-drawn apps) would otherwise think ⌘ is still held,
    // and take the next click as a ⌘-click.
    let held = Self.modifiers.filter { flags.contains($0.flag) }
    var now: CGEventFlags = []
    for m in held {
      now.insert(m.flag)
      modifier(m.code, down: true, flags: now, to: pid)
    }
    for down in [true, false] {
      guard let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
      e.flags = flags
      send(e, to: pid)
      if down { pause(0.02 + 0.02 * rng.next()) }
    }
    for m in held.reversed() {
      now.remove(m.flag)
      modifier(m.code, down: false, flags: now, to: pid)
    }
  }

  private static let modifiers: [(flag: CGEventFlags, code: CGKeyCode)] = [
    (.maskControl, 59), (.maskAlternate, 58), (.maskShift, 56), (.maskCommand, 55),
  ]

  /// A modifier key going down or up: a flags-changed event with what's
  /// still held.
  private func modifier(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, to pid: pid_t?) {
    guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
    e.type = .flagsChanged
    e.flags = flags
    send(e, to: pid)
    pause(0.01)
  }

  private func unicode(_ s: String, to pid: pid_t? = nil) {
    Self.input.lock()
    defer { Self.input.unlock() }
    let units = Array(s.utf16)
    for down in [true, false] {
      guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
      e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
      send(e, to: pid)
    }
  }

  private func send(_ e: CGEvent, to pid: pid_t?) {
    if let pid { e.postToPid(pid) } else { e.post(tap: .cghidEventTap) }
  }
}

/// US keyboard key codes and how chords are written.
enum Keys {
  static let code: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
    "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
    "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
    "p": 35, "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43,
    "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51, "backspace": 51,
    "escape": 53, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126, "forwarddelete": 117,
    "home": 115, "end": 119, "pageup": 116, "pagedown": 121, "f1": 122, "f2": 120, "f3": 99, "f4": 118,
    "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
  ]

  private static let shifted: [Character: Character] = [
    "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
    "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\", ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/", "~": "`",
  ]

  static func character(_ ch: Character) -> (CGKeyCode, Bool)? {
    if ch == " " { return (49, false) }
    if let base = shifted[ch], let code = code[String(base)] { return (code, true) }
    let s = String(ch)
    if let code = code[s], s.count == 1 { return (code, false) }
    let lower = s.lowercased()
    if lower != s, let code = code[lower], lower.count == 1 { return (code, true) }
    return nil
  }

  private static let symbols: [String: String] = [
    "return": "↩", "enter": "↩", "tab": "⇥", "space": "Space", "delete": "⌫", "backspace": "⌫",
    "escape": "esc", "esc": "esc", "left": "←", "right": "→", "up": "↑", "down": "↓",
    "forwarddelete": "⌦", "pageup": "⇞", "pagedown": "⇟", "home": "↖", "end": "↘",
  ]

  static func parse(_ chord: String) throws -> (CGKeyCode, CGEventFlags, String) {
    var flags: CGEventFlags = []
    var label = ""
    var key: String?
    for raw in chord.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
      switch raw {
      case "cmd", "command", "⌘": flags.insert(.maskCommand); label += "⌘"
      case "shift", "⇧": flags.insert(.maskShift); label += "⇧"
      case "opt", "option", "alt", "⌥": flags.insert(.maskAlternate); label += "⌥"
      case "ctrl", "control", "⌃": flags.insert(.maskControl); label += "⌃"
      case "fn": flags.insert(.maskSecondaryFn)
      default: key = raw
      }
    }
    guard let key, let code = code[key] else { throw RollingError("unknown key in \"\(chord)\"") }
    // Order modifiers the way macOS menus show them: ⌃⌥⇧⌘.
    let order: [Character] = ["⌃", "⌥", "⇧", "⌘"]
    label = String(order.filter { label.contains($0) })
    label += symbols[key] ?? key.uppercased()
    return (code, flags, label)
  }

  /// How a key event read off the keyboard is shown, or nil for plain typing,
  /// which is never logged.
  static func label(code key: CGKeyCode, flags: CGEventFlags) -> String? {
    let special = symbols.first { Self.code[$0.key] == key && $0.key != "enter" && $0.key != "backspace" && $0.key != "esc" }
    let hasChordModifier = flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate)
    guard hasChordModifier || special != nil else { return nil }
    var label = ""
    if flags.contains(.maskControl) { label += "⌃" }
    if flags.contains(.maskAlternate) { label += "⌥" }
    if flags.contains(.maskShift) { label += "⇧" }
    if flags.contains(.maskCommand) { label += "⌘" }
    if let special { return label + special.value }
    guard let name = name(of: key) else { return nil }
    return label + name.uppercased()
  }

  private static func name(of value: CGKeyCode) -> String? {
    code.first { $0.value == value && $0.key.count == 1 }?.key ?? code.first { $0.value == value }?.key
  }
}
