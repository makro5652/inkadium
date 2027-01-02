import AppKit
import PDFKit

private func draw(_ s: Sheet, _ size: CGSize, zoom: CGFloat = 1, area: CGRect? = nil, screen: Bool = true) -> [UInt8] {
  Smoke.canvas(CGSize(width: size.width * zoom, height: size.height * zoom)) { c in
    c.scaleBy(x: zoom, y: zoom)
    PageScene(
      paper: s.paper, grid: s.grid, tint: s.tint, items: s.items.filter { s.visible($0) }, playing: nil, layers: s.layers
    ).draw(Paint(FileManager.default.temporaryDirectory, screen: screen), c, area ?? CGRect(origin: .zero, size: size), zoom)
  }
}
private func block(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: String, _ layer: String?) -> Item {
  var t = Item(kind: .rect, box: CGRect(x: x, y: y, width: w, height: h))
  (t.ink.color, t.ink.width, t.fill, t.layer) = (color, 0.1, color, layer)
  return t
}
private func line(_ a: CGPoint, _ b: CGPoint, _ width: Double, _ layer: String?, _ kind: Tool = .pen) -> Item {
  var t = Item(kind: kind, ink: Ink(color: "000000", width: width), points: [a, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), b])
  t.ink.nib = "ball"
  t.finish()
  t.layer = layer
  return t
}
private func freshBoard() -> Board {
  Board(root: FileManager.default.temporaryDirectory.appendingPathComponent("Ebenen-" + UUID().uuidString))
}

func layerTests() throws {
  var s = Sheet()
  s.items = ["B", "A", nil, "B"].map { var t = Item(); t.layer = $0; return t }
  let ids = s.items.map(\.id)
  s.arrangeLayers()
  precondition(s.items.map(\.id) == ids, "ohne Ebenenstile bleibt die Reihenfolge")
  s.layers = [LayerStyle(name: "A"), LayerStyle(name: "B")]
  s.arrangeLayers()
  precondition(s.items.map(\.id) == [ids[1], ids[0], ids[3], ids[2]], "Reihenfolge folgt den Ebenen")
  try layerActions()
  layerLocks()
  layerEraser()
  try layerPixels()
  layerSpeed()
  print("layerTests OK")
}

private func layerActions() throws {
  let m = freshBoard()
  // A worksheet below the notes stays apart from them.
  let sheet = Item(kind: .pdf, box: CGRect(x: 0, y: 0, width: 595, height: 842), asset: "x.pdf", locked: true)
  var notes = [block(10, 10, 20, 20, "FF0000", nil), block(40, 10, 20, 20, "00FF00", "Notizen")]
  let group = UUID()
  for i in notes.indices { notes[i].group = group }
  notes[1].hidden = true
  notes[0].locked = true
  m.page = Sheet(paper: .portrait, grid: .plain, items: [sheet] + notes + [block(70, 10, 20, 20, "0000FF", "Skizze")])
  let start = m.page
  m.showLayer("Skizze")
  m.showLayer("Skizze")
  precondition(m.page.layers == nil && m.layers == ["Material", "Notizen", "Skizze", "Lösungen"], "\(m.layers)")
  precondition(m.soloed("Notizen") == false)
  // One step each, back and forth, for everything a layer can do.
  func step(_ what: String, _ act: () -> Void, _ check: () -> Bool) {
    let before = m.page, count = m.past.count, active = m.layer
    act()
    let after = m.page
    precondition(m.past.count == count + 1, "\(what): \(m.past.count - count) Schritte")
    precondition(check(), what)
    precondition(Set(after.items.map(\.id)).count == after.items.count, what)
    m.undo()
    precondition(m.page == before, what + " rückgängig")
    precondition(m.layers.contains(active) && m.layers.contains(m.layer), what)
    m.undo(true)
    precondition(m.page == after && m.layers.contains(m.layer), what + " wiederholt")
  }
  func of(_ name: String) -> [Item] { m.page.items.filter { $0.layerName == name } }
  m.layer = "Notizen"
  step("Deckkraft", { m.updateLayer("Notizen") { $0.opacity = 0.5 } }) {
    m.page.style("Notizen")?.opacity == 0.5 && of(Sheet.background).map(\.id) == [sheet.id] && of("Notizen").count == 2
  }
  precondition(m.layers == [Sheet.background, "Material", "Notizen", "Skizze", "Lösungen"], "\(m.layers)")
  precondition(m.page.items.map(\.id) == start.items.map(\.id), "Anlegen der Liste ändert die Reihenfolge nicht")
  let steps = m.past.count
  precondition(m.updateLayer("Notizen") { $0.opacity = 0.5 } == false && m.past.count == steps, "ohne Änderung kein Schritt")
  for (i, v) in [0.4, 0.3, 0.2].enumerated() { m.updateLayer("Notizen", step: i == 0) { $0.opacity = v } }
  precondition(m.past.count == steps + 1, "ein Zug am Regler ist ein Schritt")
  m.undo()
  precondition(m.page.style("Notizen")?.opacity == 0.5)
  step("Mischmodus", { m.updateLayer("Skizze") { $0.blend = LayerBlend.multiply.rawValue } }) { m.page.style("Skizze")?.mode == .multiply }
  step("Begrenzen", { m.updateLayer("Skizze") { $0.clip = true } }) { m.page.base(of: "Skizze") == "Notizen" }
  m.updateLayer("Skizze") { $0.clip = nil }
  step("Neue Ebene", { m.newLayer() }) { m.layers[3] == "Ebene 1" }
  precondition(of("Ebene 1").isEmpty)
  m.layer = "Notizen"
  precondition(m.layers.contains("Ebene 1"), "leere Ebene bleibt")
  m.layer = "Ebene 1"
  m.undo(); m.undo(true)
  precondition(m.layers.contains(m.layer))
  precondition(m.renameLayer("Ebene 1", "  ") != nil && m.renameLayer("Ebene 1", "notizen ") != nil, "leer und doppelt")
  m.page.off = ["Skizze"]
  step("Umbenennen", { precondition(m.renameLayer("Skizze", " Entwurf ") == nil) }) {
    of("Entwurf").count == 1 && of("Skizze").isEmpty && m.page.off == ["Entwurf"] && m.page.style("Entwurf")?.mode == .multiply
  }
  m.page.off = nil
  step("Nach unten", { m.moveLayer("Entwurf", to: 1) }) { m.layers[1] == "Entwurf" && m.page.items[1].layer == "Entwurf" }
  step("Duplizieren", { m.duplicateLayer("Notizen") }) {
    let (a, b) = (of("Notizen"), of("Notizen Kopie"))
    return b.count == 2 && b.map(\.locked) == a.map(\.locked) && b.map(\.hidden) == a.map(\.hidden) && b[0].group == b[1].group
      && b[0].group != group && Set(a.map(\.id)).isDisjoint(with: b.map(\.id)) && m.page.style("Notizen Kopie")?.opacity == 0.5
      && m.layers.firstIndex(of: "Notizen Kopie") == m.layers.firstIndex(of: "Notizen")! + 1
  }
  m.duplicateLayer("Notizen")
  precondition(m.layers.contains("Notizen Kopie 2"))
  precondition(m.mergeLoss("Notizen Kopie") != nil && m.mergeLoss("Lösungen") == nil)
  step("Zusammenfügen", { precondition(m.mergeLayer("Notizen Kopie 2") == nil) }) {
    of("Notizen").count == 4 && !m.layers.contains("Notizen Kopie 2") && m.layer == "Notizen"
  }
  // Something with a look joins an empty layer and keeps it.
  m.newLayer()
  let empty = m.layer
  m.moveLayer(empty, to: m.layers.firstIndex(of: "Notizen")!)
  precondition(m.mergeLoss("Notizen") == nil && m.mergeLayer("Notizen") == nil && m.page.style(empty)?.opacity == 0.5, "leere Ebene übernimmt das Aussehen")
  m.undo()
  precondition(m.mergeLayer(m.layers[0]) != nil, "unter der untersten liegt nichts")
  step("Löschen", { precondition(m.deleteLayer("Notizen Kopie") == nil) }) { of("Notizen Kopie").isEmpty && !m.layers.contains("Notizen Kopie") }
  precondition(m.deleteQuestion("Notizen").contains("2 gesperrt, 2 privat"), m.deleteQuestion("Notizen"))
  step("Nur diese", { m.soloLayer("Entwurf") }) { m.soloed("Entwurf") && m.page.items.filter(m.page.visible).count == 1 }
  step("Wieder alle", { m.soloLayer("Entwurf") }) { m.page.items.allSatisfy(m.page.visible) }
  m.selectLayer("Notizen")
  precondition(m.selection.count == 2 && m.tool == .select, "Gesperrte Objekte sind nicht dabei")
  step("Auswahl verschieben", { m.moveSelection(to: "Entwurf") }) { of("Entwurf").count == 3 && of("Notizen").count == 2 }
  step("Objekte entsperren", { m.unlockObjects() }) { m.page.items.filter(\.locked).map(\.id) == [sheet.id] }
  // Another page without the active layer.
  m.add(Sheet(items: [], layers: [LayerStyle(name: "Notizen"), LayerStyle(name: "Z")]))
  precondition(m.layer == "Notizen")
  let data = try JSONEncoder().encode(start)
  precondition(!String(data: data, encoding: .utf8)!.contains("layers"), "Seiten ohne Ebenen bleiben bytegleich")
  // A page that may only be read stays as it is.
  let tag = CourseTag(account: "a", course: "k", staff: false, area: "library")
  m.page.course = CoursePage(tag: tag, rev: 1, version: 1)
  precondition(m.readOnly)
  let still = m.page
  m.updateLayer("Z") { $0.locked = true }
  m.newLayer()
  _ = m.renameLayer("Z", "Y")
  m.moveLayer("Z", to: 0)
  precondition(m.page == still, "schreibgeschützt")
}

private func layerLocks() {
  let m = freshBoard()
  m.page = Sheet(paper: .free, grid: .plain)
  m.headings = false
  let canvas = Canvas(m)
  canvas.frame = CGRect(x: 0, y: 0, width: 600, height: 600)
  m.canvas = canvas
  (m.scale, m.offset) = (1, .zero)
  var a = block(20, 20, 60, 60, "FF0000", "A"), b = line(CGPoint(x: 20, y: 150), CGPoint(x: 200, y: 150), 4, "A")
  let c = block(220, 20, 60, 60, "00FF00", "B")
  (a.group, b.group) = (UUID(), UUID())
  m.page.items = [a, b, c]
  m.page.layers = [LayerStyle(name: "A"), LayerStyle(name: "B")]
  m.layer = "A"
  m.selection = [a.id]
  m.updateLayer("A") { $0.locked = true }
  precondition(m.selection.isEmpty)
  let page = m.page, past = m.past.count
  func same(_ what: String) {
    precondition(m.page == page && m.past.count == past, what)
    m.error = nil
  }
  func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
    NSEvent.mouseEvent(
      with: type, location: canvas.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
      clickCount: 1, pressure: 1)!
  }
  func drag(_ p: CGPoint, _ q: CGPoint) {
    canvas.mouseDown(with: event(.leftMouseDown, p))
    canvas.mouseDragged(with: event(.leftMouseDragged, q))
    canvas.mouseUp(with: event(.leftMouseUp, q))
  }
  let (p, q) = (CGPoint(x: 50, y: 50), CGPoint(x: 120, y: 150))
  for tool in [Tool.pen, .marker, .felt, .line, .arrow, .rect, .oval, .triangle, .warp] {
    m.tool = tool
    drag(CGPoint(x: 30, y: 150), CGPoint(x: 150, y: 190))
    precondition(m.error?.contains("gesperrt") == true, "Hinweis bei \(tool)")
    same("\(tool)")
  }
  precondition(canvas.hit(p) == nil && canvas.hit(q) == nil)
  m.tool = .erase
  for mode in ["Teilstück", "Alles", "Handschrift", "Formen"] {
    m.eraseMode = mode
    drag(q, CGPoint(x: 140, y: 150))
    drag(CGPoint(x: 20, y: 40), CGPoint(x: 22, y: 60))
    same("Radierer " + mode)
  }
  m.tool = .bucket
  drag(p, p)
  same("Füllen")
  m.tool = .select
  canvas.selectAll(nil)
  precondition(m.selection == [c.id], "Alles auswählen")
  m.selection = [a.id, b.id]
  m.delete()
  m.selection = [a.id, b.id]
  m.nudge(5, 5)
  m.rotateSelection(90)
  m.selection = []
  precondition(m.page.items == page.items, "Löschen, Schieben, Drehen")
  m.selection = []
  m.tool = .lasso
  canvas.mouseDown(with: event(.leftMouseDown, CGPoint(x: 1, y: 1)))
  for p in [CGPoint(x: 210, y: 1), CGPoint(x: 210, y: 300), CGPoint(x: 1, y: 300)] { canvas.mouseDragged(with: event(.leftMouseDragged, p)) }
  canvas.mouseUp(with: event(.leftMouseUp, CGPoint(x: 1, y: 300)))
  precondition(m.selection.isEmpty, "Lasso")
  m.tool = .select
  drag(CGPoint(x: 2, y: 200), CGPoint(x: 210, y: 2))
  precondition(m.selection.isEmpty, "Rahmen")
  m.page = page
  let before = m.past.count
  m.clearType("Formen", book: true)
  precondition(m.page.items.map(\.id) == [a.id, b.id], "Nach Typ entfernen")
  m.undo()
  precondition(m.page == page && m.past.count == before)
  m.tool = .space
  drag(CGPoint(x: 5, y: 5), CGPoint(x: 5, y: 45))
  precondition(m.page.items[0] == a && m.page.items[1] == b && m.page.items[2].box.minY == 60, "Platz einfügen")
  m.undo()
  m.error = nil
  func refused(_ what: String, _ act: () -> Void) {
    act()
    precondition(m.error?.contains("gesperrt") == true, what)
    precondition(m.page == page, what)
    m.error = nil
  }
  refused("Einfügen") { m.insert(block(0, 0, 5, 5, "000000", nil)) }
  refused("Haftnotiz") { m.stickyNote("FFE98A") }
  refused("Text") { m.write(at: CGPoint(x: 400, y: 400)) }
  precondition(m.writing == nil)
  refused("Tabelle") { m.table() }
  refused("Auf die Ebene verschieben") {
    m.selection = [c.id]
    m.moveSelection(to: "A")
  }
  refused("Beliebige Änderung") { m.edit { $0.items[0].fill = "000000" } }
  m.unlockObjects()
  precondition(m.page.items == page.items)
  precondition(m.deleteLayer("A") != nil && m.mergeLayer("B") != nil && m.page.layers == page.layers, "gesperrte Ebene bleibt")
  // Recordings are never refused.
  m.recPage = m.page.id
  m.keep(Item(kind: .audio, box: CGRect(x: 0, y: 0, width: 10, height: 10), asset: "t.m4a"))
  precondition(m.page.items.contains { $0.asset == "t.m4a" && $0.layer == "B" })
  m.undo()
  m.updateLayer("A") { $0.locked = nil }
  m.tool = .select
  precondition(canvas.hit(p)?.id == a.id)
}

private func layerEraser() {
  let m = freshBoard(), saved = m.eraseActive
  defer { m.eraseActive = saved }
  let canvas = Canvas(m)
  m.canvas = canvas
  (m.scale, m.offset) = (1, .zero)
  for styled in [false, true] {
    for (mode, kind) in [("Teilstück", Tool.pen), ("Alles", .pen), ("Handschrift", .pen), ("Textmarker", .marker), ("Formen", .rect)] {
      let list = ["Unten", "Oben"].map { layer in
        kind == .rect ? block(50, 50, 100, 100, "112233", layer) : line(CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 50), 4, layer, kind)
      }
      m.page = Sheet(paper: .free, items: list, layers: styled ? [LayerStyle(name: "Unten"), LayerStyle(name: "Oben")] : nil)
      (m.eraseMode, m.layer, m.eraseActive) = (mode, "Unten", true)
      canvas.erase(CGPoint(x: 100, y: 50))
      canvas.erasing = false
      precondition(m.page.items.contains(list[1]) && !m.page.items.contains(list[0]), "nur aktive Ebene: " + mode)
      m.eraseActive = false
      m.page.items = list
      canvas.erase(CGPoint(x: 100, y: 50))
      canvas.erasing = false
      precondition(!m.page.items.contains(list[1]), "alle Ebenen: " + mode)
    }
  }
}

private func layerPixels() throws {
  let size = CGSize(width: 200, height: 200)
  func sheet(_ items: [Item], _ layers: [LayerStyle]?, tint: String? = nil) -> Sheet {
    var s = Sheet(paper: .free, grid: .plain, items: items, layers: layers, tint: tint)
    s.arrangeLayers()
    return s
  }
  func at(_ bytes: [UInt8], _ x: Int, _ y: Int, _ width: Int = 200) -> [Double] { (0..<3).map { Double(bytes[(y * width + x) * 4 + $0]) / 255 } }
  func near(_ a: [Double], _ b: [Double], _ limit: Double = 0.012) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= limit } }
  // Pages without styles look as before, also with a list that changes nothing.
  var mixed = [Item]()
  for (i, tip) in BrushTip.allCases.prefix(8).enumerated() {
    var t = line(CGPoint(x: 10, y: 15 + 22 * i), CGPoint(x: 190, y: 20 + 20 * i), 8, i % 2 == 0 ? "A" : "B")
    t.ink = tip.style
    (t.ink.color, t.ink.width) = ("3366AA", 8)
    mixed.append(t)
  }
  mixed.append(line(CGPoint(x: 20, y: 20), CGPoint(x: 180, y: 180), 20, "B", .marker))
  let plain = draw(sheet(mixed, nil), size)
  let former = Smoke.canvas(size) { c in
    c.clip(to: CGRect(origin: .zero, size: size))
    let paint = Paint(FileManager.default.temporaryDirectory, screen: true)
    paint.paper(.plain, CGRect(origin: .zero, size: size), 1, nil)
    for t in mixed { paint.draw(t) }
  }
  precondition(plain == former, "Seite ohne Ebenen pixelgleich")
  let sorted = mixed.filter { $0.layer == "A" } + mixed.filter { $0.layer == "B" }
  precondition(
    draw(sheet(sorted, [LayerStyle(name: "A"), LayerStyle(name: "B")]), size) == draw(sheet(sorted, nil), size), "Liste ohne Stil pixelgleich")

  // Every mode against its definition, on the paper and on the layer below.
  let (lower, upper) = ("3399CC", "CC4D66"), tint = "F0E6C8"
  func rgb(_ hex: String) -> [Double] { let x = Int(hex, radix: 16)!; return [x >> 16, (x >> 8) & 255, x & 255].map { Double($0) / 255 } }
  for mode in LayerBlend.allCases {
    let s = sheet([block(0, 50, 100, 100, lower, "A"), block(50, 50, 100, 100, upper, "B")], [LayerStyle(name: "A"), LayerStyle(name: "B", blend: mode.rawValue)], tint: tint)
    let bytes = draw(s, size)
    for (x, below) in [(75, rgb(lower)), (125, rgb(tint))] {
      let top = rgb(upper), now = at(bytes, x, 100)
      let expected = zip(below, top).map { b, t -> Double in
        switch mode {
        case .normal, .color: return t
        case .multiply: return b * t
        case .screen: return b + t - b * t
        case .overlay: return b <= 0.5 ? 2 * b * t : 1 - 2 * (1 - b) * (1 - t)
        case .darken: return min(b, t)
        case .lighten: return max(b, t)
        }
      }
      if mode == .color {
        func light(_ c: [Double]) -> Double { 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2] }
        precondition(abs(light(now) - light(below)) < 0.02 && now[0] > now[1], "Farbe \(now)")
      } else {
        precondition(near(now, expected), "\(mode) \(now) statt \(expected)")
      }
    }
  }
  // Overlapping strokes of a half transparent layer are no darker than one of them.
  let cross = [line(CGPoint(x: 20, y: 100), CGPoint(x: 180, y: 100), 20, "A"), line(CGPoint(x: 100, y: 20), CGPoint(x: 100, y: 180), 20, "A")]
  let half = draw(sheet(cross, [LayerStyle(name: "A", opacity: 0.5)]), size)
  precondition(near(at(half, 100, 100), [0.5, 0.5, 0.5]) && near(at(half, 50, 100), [0.5, 0.5, 0.5]), "Deckkraft \(at(half, 100, 100))")
  precondition(near(at(draw(sheet(cross, [LayerStyle(name: "A", opacity: 0)]), size), 100, 100), [1, 1, 1]))
  // A highlighter on its own layer still darkens instead of covering.
  let marked = draw(sheet([line(CGPoint(x: 20, y: 100), CGPoint(x: 180, y: 100), 30, "A"), { var t = line(CGPoint(x: 100, y: 20), CGPoint(x: 100, y: 180), 30, "B", .marker); t.ink.color = "FFFF00"; return t }()], [LayerStyle(name: "A"), LayerStyle(name: "B", opacity: 0.8)]), size)
  precondition(near(at(marked, 100, 100), [0, 0, 0]), "Textmarker \(at(marked, 100, 100))")
  // The order decides, whatever came first.
  let two = [block(20, 20, 100, 100, "FF0000", "A"), block(60, 60, 100, 100, "0000FF", "B")]
  precondition(near(at(draw(sheet(two, [LayerStyle(name: "A"), LayerStyle(name: "B")]), size), 90, 90), [0, 0, 1]))
  precondition(near(at(draw(sheet(two, [LayerStyle(name: "B"), LayerStyle(name: "A")]), size), 90, 90), [1, 0, 0]))
  // Limited to the layer below. Two limited layers share the same one.
  // Uneven on purpose: an upside down mask would show.
  let forms = [block(20, 20, 60, 30, "00FF00", "A"), block(0, 0, 200, 100, "FF0000", "B"), block(50, 0, 150, 200, "0000FF", "C")]
  var masks = [LayerStyle(name: "A"), LayerStyle(name: "B", clip: true), LayerStyle(name: "C", clip: true)]
  for zoom in [1.0, 2.0] {
    let w = Int(200 * zoom)
    func pick(_ s: Sheet, _ x: Double, _ y: Double) -> [Double] { at(draw(s, size, zoom: zoom), Int(x * zoom), Int(y * zoom), w) }
    let s = sheet(forms, masks)
    precondition(near(pick(s, 30, 30), [1, 0, 0]) && near(pick(s, 70, 30), [0, 0, 1]), "Maske innen \(pick(s, 30, 30))")
    for (x, y) in [(10.0, 30.0), (30, 60), (30, 10), (150, 150), (70, 170)] { precondition(near(pick(s, x, y), [1, 1, 1]), "Maske außen \(x) \(y)") }
  }
  masks[0].opacity = 0.5
  precondition(near(at(draw(sheet(forms, masks), size), 30, 30), [1, 0.5, 0.5]), "Deckkraft der Grundebene gilt auch darüber")
  masks[0].opacity = nil
  var gone = sheet(forms, masks)
  gone.off = ["A"]
  precondition(draw(gone, size).allSatisfy { $0 == 255 }, "ohne sichtbare Grundebene bleibt die Maske leer")
  precondition(near(at(draw(sheet([block(0, 0, 90, 90, "FF0000", "X")], [LayerStyle(name: "X", clip: true)]), size), 30, 30), [1, 0, 0]), "unterste Ebene")

  // Part by part as on the iPad, and the PDF, both like the whole screen.
  let styles = [
    LayerStyle(name: "A", opacity: 0.7), LayerStyle(name: "B", opacity: 0.6, blend: LayerBlend.multiply.rawValue, clip: true),
    LayerStyle(name: "C", blend: LayerBlend.screen.rawValue), LayerStyle(name: "D", opacity: 0.5, blend: LayerBlend.overlay.rawValue),
  ]
  var all = [
    block(20, 20, 120, 90, "3399CC", "A"), block(70, 50, 120, 100, "CC4D66", "B"), block(100, 90, 80, 90, "557722", "C"),
    block(10, 80, 170, 60, "884411", "D"), line(CGPoint(x: 10, y: 10), CGPoint(x: 190, y: 190), 12, "D"),
  ]
  all.append(Item(kind: .text, box: CGRect(x: 30, y: 60, width: 120, height: 40), ink: Ink(color: "102030", width: 30), value: "Abg", layer: "A"))
  let s = sheet(all, styles, tint: "FFF8E8"), whole = draw(s, size, zoom: 2)
  var joined = [UInt8](repeating: 0, count: whole.count)
  for (x, y) in [(0, 0), (100, 0), (0, 100), (100, 100)] {
    let part = draw(s, size, zoom: 2, area: CGRect(x: x, y: y, width: 100, height: 100))
    for row in (2 * y)..<(2 * y + 200) {
      let from = (row * 400 + 2 * x) * 4
      joined.replaceSubrange(from..<from + 800, with: part[from..<from + 800])
    }
  }
  precondition(zip(whole, joined).allSatisfy { abs(Int($0) - Int($1)) < 4 }, "Kacheln")
  var page = s
  page.paper = .portrait
  let a4Size = Paper.portrait.size
  func deviation(_ a: [UInt8], _ b: [UInt8]) -> Double {
    Double(zip(a, b).filter { abs(Int($0) - Int($1)) > 12 }.count) / Double(a.count)
  }
  let screen = draw(page, a4Size)
  precondition(at(screen, 120, 100, Int(a4Size.width)) != at(screen, 300, 300, Int(a4Size.width)))
  for flat in [false, true] {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Ebenen-\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    var order = [UUID]()
    try Board.writePDF(url, [page], FileManager.default.temporaryDirectory, flat: flat, picture: { order = $1 })
    precondition(order == page.items.map(\.id), "Reihenfolge der Markierungen")
    let pdf = CGPDFDocument(url as CFURL)!.page(at: 1)!
    let printed = Smoke.canvas(a4Size) { c in
      c.translateBy(x: 0, y: a4Size.height)
      c.scaleBy(x: 1, y: -1)
      c.drawPDFPage(pdf)
    }
    let off = deviation(screen, printed)
    precondition(off < 0.002, "PDF\(flat ? " flach" : "") weicht ab: \(off)")
    if !flat { precondition(marks(pdf) == page.items.count, "\(marks(pdf)) Markierungen für \(page.items.count) Objekte") }
  }
  let m = freshBoard()
  let sent = try m.coursePictures(page, paper: true)[0].image
  let source = CGImageSourceCreateWithData(Data(base64Encoded: sent.components(separatedBy: ",")[1])! as CFData, nil)!
  let received = Smoke.canvas(a4Size) { c in
    c.translateBy(x: 0, y: a4Size.height)
    c.scaleBy(x: 1, y: -1)
    c.draw(CGImageSourceCreateImageAtIndex(source, 0, nil)!, in: CGRect(origin: .zero, size: a4Size))
  }
  precondition(deviation(screen, received) < 0.01, "Kursbild weicht ab: \(deviation(screen, received))")
  var restyled = page
  restyled.layers![0].opacity = 0.2
  let signatures = (try m.courseSignature(page), try m.courseSignature(restyled))
  precondition(signatures.0 != signatures.1, "geänderter Stil wird gesendet")
  // The preview of a stroke looks like the finished one.
  let paint = Paint(FileManager.default.temporaryDirectory, screen: true)
  let stroke = line(CGPoint(x: 0, y: 30), CGPoint(x: 200, y: 30), 12, "B")
  let limited = sheet([block(20, 20, 60, 30, "00FF00", "A")], [LayerStyle(name: "A"), LayerStyle(name: "B", opacity: 0.5, clip: true)])
  let preview = Smoke.canvas(size) { c in
    let area = CGRect(origin: .zero, size: size)
    PageScene(paper: .free, grid: .plain, tint: nil, items: limited.items, playing: nil, layers: limited.layers).draw(paint, c, area, 1)
    paint.lifted("B", of: limited, false, c, area) { paint.draw(stroke) }
  }
  let done = draw(sheet(limited.items + [stroke], limited.layers), size)
  precondition(zip(preview, done).allSatisfy { abs(Int($0) - Int($1)) < 4 }, "Vorschau des Strichs")
}
// Marked content of the page and of the groups it draws, without what lies inside of a mark.
private func marks(_ page: CGPDFPage) -> Int {
  final class Count { var n = 0, depth = 0 }
  let count = Count(), table = CGPDFOperatorTableCreate()!
  for name in ["BDC", "BMC"] {
    CGPDFOperatorTableSetCallback(table, name) { _, info in
      let c = Unmanaged<Count>.fromOpaque(info!).takeUnretainedValue()
      if c.depth == 0 { c.n += 1 }
      c.depth += 1
    }
  }
  CGPDFOperatorTableSetCallback(table, "EMC") { _, info in Unmanaged<Count>.fromOpaque(info!).takeUnretainedValue().depth -= 1 }
  CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
    var name: UnsafePointer<CChar>?, object: CGPDFObjectRef?, stream: CGPDFStreamRef?
    guard CGPDFScannerPopName(scanner, &name), let name else { return }
    let content = CGPDFScannerGetContentStream(scanner)
    object = CGPDFContentStreamGetResource(content, "XObject", name)
    guard let object, CGPDFObjectGetValue(object, .stream, &stream), let stream, let dict = CGPDFStreamGetDictionary(stream) else { return }
    var kind: UnsafePointer<CChar>?, resources: CGPDFDictionaryRef?
    guard CGPDFDictionaryGetName(dict, "Subtype", &kind), String(cString: kind!) == "Form",
      CGPDFDictionaryGetDictionary(dict, "Resources", &resources), let resources
    else { return }
    let inner = CGPDFContentStreamCreateWithStream(stream, resources, content)
    let next = CGPDFScannerCreate(inner, sharedTable, info)
    CGPDFScannerScan(next)
  }
  sharedTable = table
  CGPDFScannerScan(CGPDFScannerCreate(CGPDFContentStreamCreateWithPage(page), table, Unmanaged.passUnretained(count).toOpaque()))
  return count.n
}
private var sharedTable: CGPDFOperatorTableRef?

private func layerSpeed() {
  var items = [Item]()
  for i in 0..<900 {
    let (x, y) = (CGFloat(i % 30) * 19 + 10, CGFloat(i / 30) * 27 + 10)
    var t = Item(kind: .pen, ink: Ink(color: "203040", width: 2))
    t.points = (0...20).map { CGPoint(x: x + CGFloat($0), y: y + 8 * sin(CGFloat($0) / 3)) }
    t.finish()
    t.layer = "E\(i * 4 / 900)"
    items.append(t)
  }
  let size = Paper.portrait.size, paint = Paint(FileManager.default.temporaryDirectory, screen: true)
  func time(_ layers: [LayerStyle]?) -> Double {
    var best = Double.infinity
    for _ in 0..<4 {
      _ = Smoke.canvas(CGSize(width: size.width * 2, height: size.height * 2)) { c in
        c.scaleBy(x: 2, y: 2)
        let start = ProcessInfo.processInfo.systemUptime
        PageScene(paper: .portrait, grid: .plain, tint: nil, items: items, playing: nil, layers: layers).draw(paint, c, CGRect(origin: .zero, size: size), 2)
        best = min(best, ProcessInfo.processInfo.systemUptime - start)
      }
    }
    return best * 1000
  }
  let names = (0..<4).map { "E\($0)" }
  let times = [
    time(nil), time(names.map { LayerStyle(name: $0, opacity: 0.6, blend: LayerBlend.multiply.rawValue) }),
    time(names.enumerated().map { LayerStyle(name: $1, opacity: 0.6, clip: $0 % 2 == 1 ? true : nil) }),
  ]
  print(String(format: "900 Striche, A4 in 2x: ohne Stil %.0f ms, 4 Ebenen mit Stil %.0f ms, 2 davon begrenzt %.0f ms", times[0], times[1], times[2]))
  precondition(times[1] < times[0] + 150 && times[2] < times[0] + 250, "zu langsam")
}
