import AppKit
import CoreGraphics

/// A border in the accent colour around the screen being recorded, with
/// Rolling's logo at the top, so it's plain that Rolling has that screen: hands off while
/// a script drives it. It's a window of Rolling's own, which no recording
/// includes (they take only the recorded apps' windows), so it never shows
/// in a video. It ignores the mouse, and stays on the Space it was shown on:
/// the one being recorded.
@MainActor
enum Outline {
  private static var window: NSWindow?

  /// Shows the border around the display with this id, replacing any shown.
  static func show(display: CGDirectDisplayID) {
    hide()
    let screen = NSScreen.screens.first {
      ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display
    } ?? NSScreen.main
    guard let screen else { return }
    let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.ignoresMouseEvents = true
    window.level = .screenSaver
    window.collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
    window.isReleasedWhenClosed = false
    // Kept out of screen sharing where macOS honours it; recordings leave it
    // out anyway.
    window.sharingType = .none
    let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
    window.contentView = Border(frame: NSRect(origin: .zero, size: screen.frame.size), top: menuBar)
    window.setFrame(screen.frame, display: false)
    window.orderFrontRegardless()
    // A script's steps can hold the main thread from here on, so draw now.
    window.display()
    CATransaction.flush()
    self.window = window
  }

  static func hide() {
    window?.orderOut(nil)
    window = nil
    CATransaction.flush()
  }

  /// The logo: three squircle panes of brass, stacked back faint to front
  /// bright, as on the site and the app icon, drawn into a square.
  static func mark(in rect: NSRect) {
    let unit = rect.width / 32
    let brass = NSGradient(
      starting: NSColor(srgbRed: 0xe8 / 255.0, green: 0xc1 / 255.0, blue: 0x5a / 255.0, alpha: 1),
      ending: NSColor(srgbRed: 0xb8 / 255.0, green: 0x89 / 255.0, blue: 0x2a / 255.0, alpha: 1))
    for (i, opacity) in [0.3, 0.55, 1.0].enumerated() {
      let offset = (Double(i) - 1) * 3.6
      let pane = NSBezierPath()
      for k in 0..<72 {
        let t = Double(k) / 72 * 2 * .pi
        let x = 16 + offset + copysign(pow(abs(cos(t)), 0.4), cos(t)) * 9
        // The site's y runs down; AppKit's runs up.
        let y = 32 - (16 + offset + copysign(pow(abs(sin(t)), 0.4), sin(t)) * 9)
        let p = NSPoint(x: rect.minX + x * unit, y: rect.minY + y * unit)
        if k == 0 { pane.move(to: p) } else { pane.line(to: p) }
      }
      pane.close()
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current?.cgContext.setAlpha(opacity)
      brass?.draw(in: pane, angle: -45)
      NSGraphicsContext.restoreGraphicsState()
    }
  }

  private final class Border: NSView {
    let top: CGFloat

    init(frame: NSRect, top: CGFloat) {
      self.top = top
      super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirty: NSRect) {
      let accent = KitHex.parse(Appearance.accent).map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) }
        ?? NSColor.systemYellow
      let width: CGFloat = 3
      // Built-in displays have rounded corners; follow them.
      let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: width / 2, dy: width / 2), xRadius: 12, yRadius: 12)
      edge.lineWidth = width
      accent.setStroke()
      edge.stroke()

      // Rolling's mark under the menu bar, on a dark tile so it reads on any wallpaper.
      let side: CGFloat = 30
      let tile = NSRect(x: (bounds.width - side) / 2, y: bounds.height - top - side - 10, width: side, height: side)
      NSColor(white: 0.08, alpha: 0.85).setFill()
      NSBezierPath(roundedRect: tile, xRadius: 8, yRadius: 8).fill()
      Outline.mark(in: tile.insetBy(dx: 3, dy: 3))
    }
  }
}
