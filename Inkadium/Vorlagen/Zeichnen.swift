import AppKit
let W = a4.width, H = a4.height
let blau = "1F5FA8", rot = "C4452D", gruen = "2E7D4F", gelb = "E0A100", lila = "6B4FA0", tinte = "22304A", grau = "8A94A3", tuerkis = "00857A"
let hBlau = "E4EEFA", hRot = "FBE7E1", hGruen = "E3F3E8", hGelb = "FFF3C4", hLila = "EEE8F8", hGrau = "F1F3F6", hTuerkis = "DDF3F0"
let farben = [(blau, hBlau), (rot, hRot), (gruen, hGruen), (gelb, hGelb), (lila, hLila), (tuerkis, hTuerkis)]
func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

// Collects items of one sheet or sticker.
final class Blatt {
  var items = [Item](), skizze = false
  var vorlage = false  // Templates use the shapes of the app, nothing is locked. Stickers are pen strokes.
  var gruppe: UUID?
  private var rahmen = [(CGRect, UUID)]()
  // What belongs together moves together. Text in a group still opens with a double click.
  func zusammen(_ f: () -> Void) { let alt = gruppe; gruppe = gruppe ?? UUID(); f(); gruppe = alt }
  private func platz(_ b: CGRect) -> UUID? { gruppe ?? (vorlage ? rahmen.first { $0.0.insetBy(dx: -4, dy: -16).contains(P(b.midX, b.midY)) && b.width <= $0.0.width + 8 }?.1 : nil) }
  func strich(_ pts: [CGPoint], _ farbe: String = tinte, _ breite: Double = 1.6, fill: String? = nil) {
    var t = Item(kind: vorlage ? .line : .pen)
    t.points = pts; t.ink = Ink(color: farbe, width: breite, smooth: 0, enabled: false)
    t.fill = fill; t.finish(); t.group = platz(t.box); items.append(t)
  }
  // SVG path with absolute M L Q C Z, moved and scaled. Each part becomes a stroke.
  func pfad(_ d: String, _ farbe: String = tinte, _ breite: Double = 3, fill: String? = nil, x: Double = 0, y: Double = 0, z: Double = 1) {
    var tok = [String](), cur = ""
    for ch in d { if ch.isLetter { if !cur.isEmpty { tok.append(cur); cur = "" }; tok.append(String(ch)) } else if ch == " " || ch == "," { if !cur.isEmpty { tok.append(cur); cur = "" } } else { cur.append(ch) } }
    if !cur.isEmpty { tok.append(cur) }
    var i = 0, cmd = "", pts = [CGPoint]()
    func n() -> Double { defer { i += 1 }; guard i < tok.count, let v = Double(tok[i]) else { fatalError("Pfad: \(d)") }; return v }
    func q() -> CGPoint { let a = n(), b = n(); return P(x + a * z, y + b * z) }
    func gerade(_ b: CGPoint) { let a = pts.last!, k = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 20)); for s in 1...k { let t = Double(s) / Double(k); pts.append(P(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)) } }
    func ende() { if pts.count > 1 { strich(pts, farbe, breite, fill: fill) }; pts = [] }
    while i < tok.count {
      if Double(tok[i]) == nil { cmd = tok[i]; i += 1 }
      switch cmd {
      case "M": ende(); pts = [q()]; cmd = "L"
      case "L": gerade(q())
      case "Q": let a = pts.last!, b = q(), c = q(); for s in 1...10 { let t = Double(s) / 10, u = 1 - t; pts.append(P(u*u*a.x + 2*u*t*b.x + t*t*c.x, u*u*a.y + 2*u*t*b.y + t*t*c.y)) }
      case "C": let a = pts.last!, b = q(), c = q(), e = q(); for s in 1...14 { let t = Double(s) / 14, u = 1 - t; pts.append(P(u*u*u*a.x + 3*u*u*t*b.x + 3*u*t*t*c.x + t*t*t*e.x, u*u*u*a.y + 3*u*u*t*b.y + 3*u*t*t*c.y + t*t*t*e.y)) }
      case "Z": if let f = pts.first { gerade(f) }; ende()
      default: fatalError("Befehl \(cmd)")
      }
    }
    ende()
  }
  func form(_ k: Tool, _ r: CGRect, _ farbe: String, _ breite: Double, _ fill: String?) {
    var t = Item(kind: k, box: r, ink: Ink(color: farbe, width: breite)); t.fill = fill; t.group = platz(r); items.append(t)
  }
  func kreis(_ cx: Double, _ cy: Double, _ r: Double, _ farbe: String = tinte, _ breite: Double = 3, fill: String? = nil, ry: Double? = nil, von: Double = 0, bis: Double = 360) {
    if vorlage, bis - von == 360 { form(.oval, CGRect(x: cx - r, y: cy - (ry ?? r), width: 2 * r, height: 2 * (ry ?? r)), farbe, breite, fill); return }
    let k = max(12, Int(abs(bis - von) / 8))
    strich((0...k).map { let a = (von + (bis - von) * Double($0) / Double(k)) * .pi / 180; return P(cx + r * cos(a), cy + (ry ?? r) * sin(a)) }, farbe, breite, fill: fill)
  }
  func linie(_ a: CGPoint, _ b: CGPoint, _ farbe: String = grau, _ breite: Double = 0.8) { strich([a, b], farbe, breite) }
  func pfeil(_ a: CGPoint, _ b: CGPoint, _ farbe: String = tinte, _ breite: Double = 2.4, bogen: Double = 0) {
    if vorlage, bogen == 0 { var t = Item(kind: .arrow, ink: Ink(color: farbe, width: breite), points: [a, b]); t.finish(); items.append(t); return }
    zusammen { pfeilstriche(a, b, farbe, breite, bogen) }
  }
  private func pfeilstriche(_ a: CGPoint, _ b: CGPoint, _ farbe: String, _ breite: Double, _ bogen: Double) {
    let m = P((a.x + b.x) / 2 - (b.y - a.y) * bogen, (a.y + b.y) / 2 + (b.x - a.x) * bogen)
    strich((0...12).map { let t = Double($0) / 12, u = 1 - t; return P(u*u*a.x + 2*u*t*m.x + t*t*b.x, u*u*a.y + 2*u*t*m.y + t*t*b.y) }, farbe, breite)
    let w = atan2(b.y - m.y, b.x - m.x), l = 5 + breite * 2.6
    strich([P(b.x - l * cos(w - 0.5), b.y - l * sin(w - 0.5)), b, P(b.x - l * cos(w + 0.5), b.y - l * sin(w + 0.5))], farbe, breite)
  }
  // Rounded box, in sketch style with slightly bent edges.
  func kasten(_ r: CGRect, _ farbe: String = tinte, fill: String? = nil, _ breite: Double = 1.4, radius: Double = 8) {
    // The first frame around something carries it. Frames inside another one join its group.
    if vorlage, gruppe == nil, platz(r) == nil { rahmen.append((r, UUID())) }
    if vorlage, !skizze { form(.rect, r, farbe, breite, fill); return }
    let (a, b, c, d) = (r.minX, r.minY, r.maxX, r.maxY), k = min(radius, r.width / 2, r.height / 2), w = skizze ? 2.2 : 0
    pfad("M \(a+k) \(b) Q \((a+c)/2) \(b-w) \(c-k) \(b+w/2) Q \(c) \(b) \(c) \(b+k) Q \(c+w) \((b+d)/2) \(c-w/2) \(d-k) Q \(c) \(d) \(c-k) \(d) Q \((a+c)/2) \(d+w) \(a+k) \(d-w/2) Q \(a) \(d) \(a) \(d-k) Q \(a-w) \((b+d)/2) \(a+w/2) \(b+k) Q \(a) \(b) \(a+k) \(b) Z", farbe, breite, fill: fill)
  }
  var schrift: String { skizze ? "ChalkboardSE-Regular" : "Helvetica Neue" }
  @discardableResult func text(_ s: String, _ x: Double, _ y: Double, _ gr: Double = 11, _ farbe: String = tinte, fett: Bool = false, kursiv: Bool = false, breit: Double? = nil, mitte: Double? = nil, rechts: Double? = nil) -> CGRect {
    var t = Item(kind: .text, value: s)
    t.face = skizze ? (fett ? "ChalkboardSE-Bold" : "ChalkboardSE-Regular") : "Helvetica Neue"
    if fett && !skizze { t.bold = true }; if kursiv && !skizze { t.italic = true }
    t.ink = Ink(color: farbe, width: gr)
    if let breit { t.textWidth = breit; t.box = CGRect(origin: P(x, y), size: Item.textSize(t.styled, breit)) } else {
      let g = t.styled.size(); t.box = CGRect(x: x, y: y, width: ceil(g.width) + 4, height: ceil(g.height) + 2)
      if let mitte { t.box.origin.x = mitte - g.width / 2 }; if let rechts { t.box.origin.x = rechts - g.width }
    }
    t.group = platz(t.box); items.append(t); return t.box
  }
  func zeilen(_ x: Double, _ y: Double, _ b: Double, _ n: Int, abstand: Double = 24) { zusammen { for i in 0..<max(0, n) { linie(P(x, y + Double(i) * abstand), P(x + b, y + Double(i) * abstand), "B4BDC9", 0.7) } } }
  // Editable table. Rows are at least 34 pt high in the app. Returns the lower edge.
  @discardableResult func tabelle(_ x: Double, _ y: Double, _ breiten: [Double], _ kopf: [String], _ zeilen: [[String]], farbe: String = hBlau, gr: Double = 10, summe: Bool = false) -> Double {
    var g = CellGrid(Item(kind: .table)); g.widths = breiten
    let alle = [kopf] + zeilen
    g.data = alle.enumerated().map { i, r in breiten.indices.map { j in
      let s = i == 0 || (summe && i == alle.count - 1)
      return Cell(value: j < r.count ? r[j] : "", style: CellStyle(face: schrift, size: gr, fg: tinte, bg: s ? farbe : "FFFFFF", bold: s)) } }
    var t = Item(kind: .table); t.cells = g; t.value = g.data.map { $0.map(\.value).joined(separator: "|") }.joined(separator: "\n")
    t.box = CGRect(origin: P(x, y), size: g.size); items.append(t); return t.box.maxY
  }
  func leer(_ n: Int) -> [[String]] { Array(repeating: [], count: n) }
  func haken(_ x: Double, _ y: Double, _ s: String, _ gr: Double = 11, breit: Double? = nil) { zusammen { kasten(CGRect(x: x, y: y + 1, width: 11, height: 11), tinte, 1.1, radius: 1.5); if !s.isEmpty { text(s, x + 18, y - 1, gr, breit: breit) } } }
  // Heading of plain pages.
  func titel(_ s: String, _ unter: String = "", farbe: String = blau, x: Double = 42) {
    text(s, x, 34, 22, tinte, fett: true); linie(P(x, 66), P(x + 70, 66), farbe, 3)
    if !unter.isEmpty { text(unter, x, 73, 10.5, "5F6875") }
  }
  func schulkopf(_ titel: String, _ art: String = "Arbeitsblatt", farbe: String = blau) {
    kasten(CGRect(x: 36, y: 28, width: W - 72, height: 58), grau, 0.9, radius: 6)
    text(art, 46, 34, 8.5, farbe, fett: true); text(titel, 46, 47, 17, tinte, fett: true)
    text("Name:", 330, 38, 9.5); linie(P(364, 50), P(W - 48, 50)); text("Klasse:", 330, 62, 9.5); linie(P(364, 74), P(432, 74)); text("Datum:", 440, 62, 9.5); linie(P(474, 74), P(W - 48, 74))
  }
  func aufgabe(_ n: Int, _ s: String, _ y: Double, farbe: String = blau, rechts: String = "", breit: Double = 440) {
    zusammen { kreis(48, y + 8, 10, farbe, 1.2, fill: farbe); text("\(n)", 0, y + 1.5, 11, "FFFFFF", fett: true, mitte: 48) }
    text(s, 66, y + 1, 11.5, breit: breit); if !rechts.isEmpty { text(rechts, 0, y + 1, 10, kursiv: true, rechts: W - 40) }
  }
  // Heading of a sketchnote board.
  func tafel(_ s: String, _ unter: String = "Leitfrage: …", farbe: String = gelb, b: Double = H) {
    skizze = true; text(s, 40, 22, 30, tinte, fett: true)
    pfad("M 40 66 Q 130 59 210 66 Q 270 70 330 63", farbe, 4); text(unter, 42, 72, 14, blau)
  }
  func schild(_ s: String, _ x: Double, _ y: Double, _ farbe: String) {
    let g = NSAttributedString(string: s, attributes: [.font: NSFont(name: "ChalkboardSE-Bold", size: 13)!]).size()
    kasten(CGRect(x: x, y: y, width: g.width + 20, height: 24), farbe, fill: farbe, 1.4, radius: 5); text(s, x + 10, y + 2.5, 13, "FFFFFF", fett: true)
  }
  func notiz(_ r: CGRect, _ s: String, _ i: Int, _ inhalt: String = "") {
    let (f, h) = farben[i % 6]; kasten(r, f, fill: h, 2, radius: 12); schild(s, r.minX + 14, r.minY - 12, f)
    if !inhalt.isEmpty { text(inhalt, r.minX + 14, r.minY + 20, 12, breit: r.width - 28) }
  }
  func sticker(_ name: String, _ x: Double, _ y: Double, _ z: Double) {  // A drawing of the sticker set as decoration, centred at x, y.
    let b = Blatt(); b.skizze = true; Motive.alle[name]!(b)
    let g = UUID(), r = b.items.reduce(CGRect.null) { $0.union($1.box) }
    for old in b.items { var t = old; t.points = t.points.map { P($0.x * z, $0.y * z) }; t.ink.width *= z
      t.box = CGRect(x: x + (t.box.minX - r.midX) * z, y: y + (t.box.minY - r.midY) * z, width: t.box.width * z, height: t.box.height * z); t.kind = .line; t.group = g; items.append(t) }
  }
}
