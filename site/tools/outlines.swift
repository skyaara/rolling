// Writes the outlines of the letters the headings use as Blood, from a font file:
//   swift tools/outlines.swift FONT.ttf "ROLLING WHAT IT CAN DO SET IT UP" > letters.blood
// Curves are cut into short lines. Everything is in thousandths of the type's size, y down from the baseline.
import CoreText
import Foundation
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let face = CTFontCreateWithFontDescriptor((CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as! [CTFontDescriptor])[0], 1000, nil)
print("/// The letters of the headings, from Chainsaw Carnage by GGBotNet (SIL Open Font License 1.1, in\n/// web/licenses). Made by tools/outlines.swift: don't edit it.\nnamespace site\n")
print("/// Each letter, how far it is to the next, and its loops: corners in thousandths of the type's size.\npub const LETTERS: [(str, i32, str); \(Set(CommandLine.arguments[2]).subtracting([" "]).count + 1)] = [")
print("    (\" \", \({ var ch: UniChar = 32, g = CGGlyph(0), a = CGSize.zero; CTFontGetGlyphsForCharacters(face, &ch, &g, 1); CTFontGetAdvancesForGlyphs(face, .horizontal, &g, &a, 1); return Int(a.width.rounded()) }()), \"\")")
for c in Set(CommandLine.arguments[2]).subtracting([" "]).sorted() {
  var ch = c.utf16.first!, g = CGGlyph(0), a = CGSize.zero
  CTFontGetGlyphsForCharacters(face, &ch, &g, 1); CTFontGetAdvancesForGlyphs(face, .horizontal, &g, &a, 1)
  var loops: [[(Int, Int)]] = [], at = CGPoint.zero
  func put(_ p: CGPoint) { let q = (Int(p.x.rounded()), Int((-p.y).rounded())); if let l = loops[loops.count - 1].last, l == q { return }; loops[loops.count - 1].append(q) }
  CTFontCreatePathForGlyph(face, g, nil)?.applyWithBlock { e in
    let p = e.pointee.points
    switch e.pointee.type {
    case .moveToPoint: loops.append([]); put(p[0]); at = p[0]
    case .addLineToPoint: put(p[0]); at = p[0]
    case .addQuadCurveToPoint:
      let n = max(1, min(6, Int((hypot(p[1].x - at.x, p[1].y - at.y) / 14).rounded(.up))))
      for i in 1...n { let t = CGFloat(i) / CGFloat(n), u = 1 - t; put(CGPoint(x: u*u*at.x + 2*u*t*p[0].x + t*t*p[1].x, y: u*u*at.y + 2*u*t*p[0].y + t*t*p[1].y)) }
      at = p[1]
    default: break
    }
  }
  // Specks too small to see once the metal has run over them are left out.
  let kept = loops.filter { l in let x = l.map { $0.0 }, y = l.map { $0.1 }; return l.count > 2 && max(x.max()! - x.min()!, y.max()! - y.min()!) > 16 }
  print("    (\"\(c)\", \(Int(a.width.rounded())), \"\(kept.map { $0.map { "\($0.0) \($0.1)" }.joined(separator: " ") }.joined(separator: ";"))\")")
}
print("]")
