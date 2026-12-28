// The question Rolling asks before it uses an app, which keeps itself out of every recording. Here macOS lays out the
// same window from the same words (see worded in ../../src/system/allow/question.blood) and draws it to
// pictures: ask.png, pressed.png with Allow for an Hour held down, and the pointer.
//
//   ask ROLLING.app FOLDER
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
app.appearance = NSAppearance(named: .darkAqua)
let folder = URL(fileURLWithPath: CommandLine.arguments[2]), sharp: CGFloat = 4

func save(_ name: String, _ size: NSSize, _ draw: (NSBitmapImageRep) -> Void) {
  let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * sharp), pixelsHigh: Int(size.height * sharp), bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  r.size = size
  draw(r)
  try! r.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
}

let box = NSAlert()
box.messageText = "Let Rolling record and control Longway?"
box.informativeText = "Claude asked for this. Rolling could record what Longway shows, and click and type in it."
box.icon = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1])
let buttons = ["Don't Allow", "Allow for an Hour", "Always Allow…"].map(box.addButton)
buttons.forEach { $0.keyEquivalent = "" }
box.layout()
let all = box.window.contentView!.superview!
box.window.appearance = app.appearance
all.layoutSubtreeIfNeeded()
save("ask.png", all.bounds.size) { all.cacheDisplay(in: all.bounds, to: $0) }
buttons[1].highlight(true)
save("pressed.png", all.bounds.size) { all.cacheDisplay(in: all.bounds, to: $0) }

let arrow = NSCursor.arrow.image
save("pointer.png", arrow.size) {
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: $0)
  arrow.draw(in: NSRect(origin: .zero, size: arrow.size))
}
print(all.bounds.size, buttons[1].convert(buttons[1].bounds, to: all), arrow.size, NSCursor.arrow.hotSpot)
