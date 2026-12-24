import SwiftUI
// The app the clips show being filmed: a small trip planner. `film.sh` builds it, and it takes nothing
// from outside and keeps nothing.
struct Stop: Identifiable, Equatable { let id: String; let time: String; let note: String; let at: CGPoint }
let ink: Color = Color(red: 0.91, green: 0.895, blue: 0.87), soft: Color = Color(red: 0.55, green: 0.535, blue: 0.51), line: Color = Color(red: 0.15, green: 0.145, blue: 0.145), page: Color = Color(red: 0.055, green: 0.052, blue: 0.055)
let red: Color = Color(red: 0.863, green: 0.122, blue: 0.227)
/// How many times larger than usual everything in the window is drawn, for `zoomed` in a script.
let Z = CGFloat(Double(ProcessInfo.processInfo.environment["Z"] ?? "1") ?? 1)
final class Trip: ObservableObject {
    @Published var days: [[Stop]] = [
        [Stop(id: "Mercado da Ribeira", time: "09:30", note: "Breakfast", at: .init(x: 0.23, y: 0.66)), Stop(id: "Elevador da Bica", time: "11:00", note: "Ride up", at: .init(x: 0.33, y: 0.50)),
         Stop(id: "Livraria Bertrand", time: "12:15", note: "Books", at: .init(x: 0.49, y: 0.41))],
        [Stop(id: "Museu do Azulejo", time: "10:00", note: "Tiles", at: .init(x: 0.86, y: 0.20)), Stop(id: "Feira da Ladra", time: "12:30", note: "Flea market", at: .init(x: 0.74, y: 0.34)),
         Stop(id: "Alfama", time: "15:00", note: "Walk down", at: .init(x: 0.66, y: 0.50)), Stop(id: "Casa do Chá", time: "17:30", note: "Tea", at: .init(x: 0.44, y: 0.60))]]
    @Published var day = 0; @Published var adding = false; @Published var text = ""; @Published var finding = false; @Published var saved = false
    func add() {
        guard !text.isEmpty else { return }
        finding = true
        let known: [String: (String, String, CGPoint)] = ["Miradouro": ("14:00", "Viewpoint", .init(x: 0.71, y: 0.27)), "Miradouro da Graça": ("14:00", "Viewpoint", .init(x: 0.71, y: 0.27)), "Castelo": ("16:30", "Castle", .init(x: 0.60, y: 0.56))]
        let (time, note, at) = known[text] ?? ("18:00", "Stop", .init(x: 0.5, y: 0.5))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { withAnimation(.spring(duration: 0.55, bounce: 0.28)) {
            self.days[0].append(Stop(id: self.text, time: time, note: note, at: at)); self.finding = false; self.adding = false; self.text = "" } }
    }
}
struct Map: View {
    @ObservedObject var t: Trip
    var body: some View { GeometryReader { g in
        let s = g.size
        ZStack(alignment: .topLeading) {
            Canvas { c, z in
                c.fill(Path(CGRect(origin: .zero, size: z)), with: .color(Color(red: 0.075, green: 0.072, blue: 0.076)))
                func p(_ x: Double, _ y: Double) -> CGPoint { .init(x: x * z.width, y: y * z.height) }
                for b in [(0.05, 0.08, 0.17, 0.14), (0.62, 0.60, 0.13, 0.09), (0.80, 0.42, 0.14, 0.12)] {
                    c.fill(Path(roundedRect: CGRect(x: b.0 * z.width, y: b.1 * z.height, width: b.2 * z.width, height: b.3 * z.height), cornerRadius: 14 * Z), with: .color(Color(red: 0.105, green: 0.115, blue: 0.105))) }
                for i in 0..<15 { var r = Path(); let k = Double(i) / 14; r.move(to: p(k * 1.3 - 0.15, -0.05)); r.addQuadCurve(to: p(k * 1.1 - 0.12, 0.98), control: p(k * 1.2 + 0.02, 0.5))
                    c.stroke(r, with: .color(Color(red: 0.165, green: 0.158, blue: 0.162)), lineWidth: (i % 4 == 1 ? 9 : 4) * Z) }
                for i in 0..<10 { var r = Path(); let k = Double(i) / 9; r.move(to: p(-0.05, k * 0.95 + 0.03)); r.addQuadCurve(to: p(1.05, k * 0.80 - 0.05), control: p(0.45, k * 0.95 + 0.06))
                    c.stroke(r, with: .color(Color(red: 0.165, green: 0.158, blue: 0.162)), lineWidth: (i % 3 == 1 ? 9 : 4) * Z) }
                var w = Path(); w.move(to: p(-0.05, 0.86)); w.addCurve(to: p(1.05, 0.68), control1: p(0.35, 0.70), control2: p(0.62, 0.92)); w.addLine(to: p(1.05, 1.1)); w.addLine(to: p(-0.05, 1.1)); w.closeSubpath()
                c.fill(w, with: .color(Color(red: 0.125, green: 0.045, blue: 0.06)))
            }
            let stops = t.days[t.day]
            Path { r in for (i, q) in stops.enumerated() { let at = CGPoint(x: q.at.x * s.width, y: q.at.y * s.height); if i == 0 { r.move(to: at) } else { r.addLine(to: at) } } }
                .stroke(red, style: StrokeStyle(lineWidth: 3.5 * Z, lineCap: .round, lineJoin: .round, dash: [1 * Z, 8 * Z]))
            ForEach(Array(stops.enumerated()), id: \.element.id) { i, q in
                Text("\(i + 1)").font(.system(size: 14 * Z, weight: .bold)).foregroundStyle(.white).frame(width: 32 * Z, height: 32 * Z)
                    .background(Circle().fill(red)).overlay(Circle().stroke(Color(red: 0.075, green: 0.072, blue: 0.076), lineWidth: 3 * Z)).shadow(color: .black.opacity(0.25), radius: 5 * Z, y: 3 * Z)
                    .position(x: q.at.x * s.width, y: q.at.y * s.height).transition(.scale(scale: 0.1).combined(with: .opacity))
            }
        }.clipped()
    } }
}
struct Planner: View {
    @ObservedObject var t: Trip; @FocusState var on: Bool
    var tabs: some View {
            HStack(spacing: 8 * Z) { ForEach(0..<2) { d in
                Button { withAnimation(.spring(duration: 0.5, bounce: 0.12)) { t.day = d } } label: {
                    Text("Day \(d + 1)").font(.system(size: 13 * Z, weight: .semibold)).foregroundStyle(t.day == d ? page : ink).frame(maxWidth: .infinity).frame(height: 32 * Z)
                        .background(RoundedRectangle(cornerRadius: 8 * Z).fill(t.day == d ? ink : Color(red: 0.12, green: 0.115, blue: 0.118))).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Day \(d + 1)") } }.padding(.top, 20 * Z)
    }
    var rows: some View {
            VStack(spacing: 0) { ForEach(Array(t.days[t.day].enumerated()), id: \.element.id) { i, q in
                row(i, q) } }.padding(.top, 14 * Z)
    }
    func row(_ i: Int, _ q: Stop) -> some View {
                HStack(spacing: 12 * Z) {
                    Text("\(i + 1)").font(.system(size: 12 * Z, weight: .bold)).foregroundColor(red).frame(width: 26 * Z, height: 26 * Z).background(Circle().fill(red.opacity(0.18)))
                    VStack(alignment: .leading, spacing: 2 * Z) { Text(q.id).font(.system(size: 14 * Z, weight: .semibold)).foregroundStyle(ink); Text(q.note).font(.system(size: 12 * Z)).foregroundStyle(soft) }
                    Spacer(); Text(q.time).font(.system(size: 12 * Z).monospacedDigit()).foregroundStyle(soft)
                }.frame(height: 58 * Z).overlay(alignment: .bottom) { line.frame(height: 1 * Z) }.transition(.move(edge: .top).combined(with: .opacity))
    }
    // The system's own buttons don't grow with the rest, so it draws them.
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9 * Z) {
                ForEach(0..<3) { _ in Circle().fill(Color(white: 0.24)).overlay(Circle().stroke(Color(white: 0.36), lineWidth: 0.5 * Z)).frame(width: 14 * Z, height: 14 * Z) }
                Text("Itinerary").font(.system(size: 13 * Z, weight: .semibold)).foregroundStyle(Color(white: 0.36)).padding(.leading, 6 * Z)
                Spacer()
            }.padding(.leading, 9 * Z).frame(height: 32 * Z).background(page)
            HStack(spacing: 0) { side; line.frame(width: 1 * Z); map }
        }.environment(\.colorScheme, .dark) .ignoresSafeArea() }
    var side: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Lisbon").font(.system(size: 26 * Z, weight: .bold)).foregroundStyle(ink)
            Text("2 days, 14 to 15 March").font(.system(size: 13 * Z)).foregroundStyle(soft).padding(.top, 3 * Z)
            tabs
            rows
            if t.adding {
                HStack(spacing: 8 * Z) {
                    TextField("Where to?", text: $t.text).textFieldStyle(.plain).font(.system(size: 14 * Z)).focused($on).onSubmit { t.add() }.accessibilityLabel("Where to?")
                    if t.finding { ProgressView().controlSize(.small).scaleEffect(Z).frame(width: 16 * Z, height: 16 * Z) }
                }.padding(.horizontal, 12 * Z).frame(height: 40 * Z).background(RoundedRectangle(cornerRadius: 9 * Z).stroke(red, lineWidth: 1.5 * Z)).padding(.top, 14 * Z)
            }
            Spacer()
            Button { withAnimation(.spring(duration: 0.35, bounce: 0.1)) { t.adding = true }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { on = true } } label: {
                HStack(spacing: 8 * Z) { Image(systemName: "plus").font(.system(size: 13 * Z, weight: .bold)); Text("Add stop").font(.system(size: 14 * Z, weight: .semibold)) }.foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 42 * Z).background(RoundedRectangle(cornerRadius: 10 * Z).fill(red)).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Add stop")
        }.padding(24 * Z).frame(width: 316 * Z).background(page)
    }
    var map: some View {
        Map(t: t).overlay(alignment: .topTrailing) { if t.saved { Text("Saved").font(.system(size: 13 * Z, weight: .semibold)).foregroundStyle(page).padding(.horizontal, 14 * Z).frame(height: 32 * Z)
            .background(Capsule().fill(ink)).padding(16 * Z).transition(.move(edge: .top).combined(with: .opacity)).accessibilityLabel("Saved") } }
    }
}
class D: NSObject, NSApplicationDelegate {
    var w: NSWindow!; let t = Trip()
    @objc func save() { withAnimation(.spring(duration: 0.4, bounce: 0.2)) { t.saved = true } }
    func applicationDidFinishLaunching(_ n: Notification) {
        w = NSWindow(contentRect: NSRect(x: 140, y: 120, width: 1040 * Z, height: 692 * Z), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Itinerary"; w.appearance = NSAppearance(named: .darkAqua); w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { w.standardWindowButton(b)?.isHidden = true }; w.backgroundColor = NSColor(red: 0.055, green: 0.052, blue: 0.055, alpha: 1); w.contentView = NSHostingView(rootView: Planner(t: t))
        let m = NSMenu(), i = NSMenuItem(), f = NSMenu(title: "File"); f.addItem(withTitle: "Save", action: #selector(save), keyEquivalent: "s").target = self; i.submenu = f; m.addItem(NSMenuItem()); m.addItem(i); NSApp.mainMenu = m
        w.orderFrontRegardless()
    }
}
let a = NSApplication.shared; a.setActivationPolicy(.accessory); let d = D(); a.delegate = d; a.run()
