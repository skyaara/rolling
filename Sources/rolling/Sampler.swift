import AppKit

/// Samples the cursor at 120 Hz while recording and, when the input isn't
/// ours, listens for clicks, scrolls and key chords, so a recording driven by
/// a person or another agent still gets click effects and smooth zooms.
/// Plain typing is never logged: only chords with ⌘, ⌃ or ⌥ and named keys.
final class Sampler: @unchecked Sendable {
  private let log: Log
  private let window: WindowTracker
  private let listen: Bool
  private let followWindow: Bool
  /// The apps recorded: keys typed into any of them count. Empty for a
  /// whole display, where keys typed into any app do.
  private let pids: Set<pid_t>
  private let lock = NSLock()
  private var running = false
  private var tapLoop: CFRunLoop?
  private var lastScroll = 0.0

  init(log: Log, window: WindowTracker, pids: Set<pid_t>, listen: Bool, followWindow: Bool) {
    self.log = log
    self.pids = pids
    self.window = window
    self.listen = listen
    self.followWindow = followWindow
  }

  private var isRunning: Bool {
    return lock.withLock { running }
  }

  func start() {
    lock.withLock { running = true }
    let sampler = Thread { [self] in sample() }
    sampler.qualityOfService = .userInteractive
    sampler.start()
    if listen {
      let tap = Thread { [self] in runTap() }
      tap.qualityOfService = .userInteractive
      tap.start()
    }
  }

  func stop() {
    lock.lock()
    running = false
    let loop = tapLoop
    lock.unlock()
    if let loop { CFRunLoopStop(loop) }
  }

  private func sample() {
    let period = 1.0 / 120
    var next = hostNow()
    var n = 0
    while isRunning {
      if followWindow, n % 6 == 0 { window.refresh() }
      n += 1
      let now = hostNow()
      if let p = CGEvent(source: nil)?.location { log.sampled(at: now, window.local(p)) }
      next += period
      let wait = next - hostNow()
      if wait > 0 { pause(wait) } else { next = hostNow() }
    }
  }

  private func runTap() {
    let types: [CGEventType] = [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]
    let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
    let me = Unmanaged.passUnretained(self).toOpaque()
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask,
        callback: { _, type, event, info in
          if let info { Unmanaged<Sampler>.fromOpaque(info).takeUnretainedValue().heard(type, event) }
          return Unmanaged.passUnretained(event)
        }, userInfo: me)
    else {
      tell("rolling: can't listen for clicks (Accessibility is off); recording without click effects\n")
      return
    }
    let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
    lock.lock()
    tapLoop = CFRunLoopGetCurrent()
    let stillRunning = running
    lock.unlock()
    guard stillRunning else { return }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    CFRunLoopRun()
    CGEvent.tapEnable(tap: tap, enable: false)
  }

  private func heard(_ type: CGEventType, _ event: CGEvent) {
    let now = hostNow()
    let p = window.local(event.location)
    let size = window.frame.size
    // Only what happens to the recorded window (or region): a click elsewhere
    // on screen or a chord typed into another app is none of the video's business.
    if type == .keyDown {
      if !pids.isEmpty {
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier, pids.contains(front) else { return }
      }
    } else if p.x < 0 || p.y < 0 || p.x > size.width || p.y > size.height {
      return
    }
    switch type {
    case .leftMouseDown:
      log.add(Event(t: now, kind: .click, x: p.x, y: p.y))
    case .rightMouseDown:
      log.add(Event(t: now, kind: .rightClick, x: p.x, y: p.y))
    case .scrollWheel:
      // One mark per flick is plenty to keep the moment from being cut.
      if now - lastScroll > 0.25 {
        lastScroll = now
        log.add(Event(t: now, kind: .scroll, x: p.x, y: p.y))
      }
    case .keyDown:
      let code = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
      if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
      if let label = Keys.label(code: code, flags: event.flags) {
        log.add(Event(t: now, kind: .key, text: label))
      } else {
        log.add(Event(t: now, kind: .type))
      }
    default:
      break
    }
  }
}
