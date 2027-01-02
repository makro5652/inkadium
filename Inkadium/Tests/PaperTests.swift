import AppKit

// New pages, the change to endless paper and back, the edges of endless paper and the tool after a turn.
@MainActor func paperTests(_ tmp: URL) {
  defer { for key in [NewPages.paper, NewPages.sheets] { UserDefaults.standard.removeObject(forKey: key) } }
  let m = Board(root: tmp.appendingPathComponent("papier"))
  m.headings = false
  defer { UserDefaults.standard.removeObject(forKey: Heading.key) }

  m.newPaper = .portrait
  m.newSheets = 1
  m.edit { $0.grid = .squares; $0.tint = "FFEECC" }
  m.newPage()
  precondition(m.page.paper == .portrait && m.page.sheets == nil && m.page.grid == .squares && m.page.tint == "FFEECC")
  m.newPaper = .landscape
  m.newSheets = 3
  precondition(NewPages.storedPaper == .landscape && NewPages.storedSheets == 3)
  m.newPage()
  precondition(m.page.paper == .landscape && m.page.count == 3)
  m.newPage(.free)
  precondition(m.page.paper == .free && m.page.sheets == nil)
  m.newPage(.portrait)
  precondition(m.page.paper == .portrait && m.page.count == 1, "ausdrücklich gewählt: ein Blatt")
  print("Neue Seiten nach Einstellung OK")

  // To endless paper and back, nothing gets lost.
  m.newPage()
  func block(_ x: Double, _ y: Double) -> Item { Item(kind: .rect, box: CGRect(x: x, y: y, width: 60, height: 40), ink: Ink()) }
  m.edit { $0.items = [block(700, 10), block(50, 1300)] }
  let before = m.page
  m.setEndless(true)
  precondition(m.page.paper == .free && m.page.items == before.items)
  m.setEndless(false)
  precondition(m.page.paper == .landscape && m.page.count == 3 && m.page.items == before.items, "zurück ins alte Format")
  m.undo()
  precondition(m.page.paper == .free)
  // Left of and above the sheet: moves in. One step takes it back.
  m.edit { $0.items = [block(-200, -100), block(100, 900)] }
  let loose = m.page
  m.setPaper(.portrait)
  precondition(m.error == nil && m.page.paper == .portrait && m.page.items[0].bounds.minX >= -1 && m.page.items[0].bounds.minY >= -1)
  precondition(m.page.items.allSatisfy { CGRect(origin: .zero, size: m.page.size).insetBy(dx: -0.5, dy: -0.5).contains($0.bounds) })
  m.undo()
  precondition(m.page == loose)
  // Wide content: the switch takes the orientation in which it can stay where it is. Wider than any
  // single object may be stays endless.
  m.formerPaper = [:]
  m.newPaper = .portrait
  m.edit { $0.items = [block(0, 0), block(700, 10)] }
  m.setEndless(false)
  precondition(m.page.paper == .landscape && m.error == nil)
  m.setEndless(true)
  m.edit { $0.items = [Item(kind: .rect, box: CGRect(x: 0, y: 0, width: 2000, height: 40), ink: Ink())] }
  let (wide, steps) = (m.page, m.past.count)
  m.setEndless(false)
  precondition(m.error != nil && m.page == wide && m.past.count == steps)
  m.error = nil
  // The heading of an endless page fits onto the sheet.
  m.headings = true
  m.newPage(.free)
  m.setPaper(.portrait)
  precondition(m.error == nil && m.page.paper == .portrait && m.page.count == 1)
  m.headings = false
  print("Papierwechsel ohne Verlust OK")

  // No change of paper leaves anything outside the sheets or drops empty ones.
  func onSheets() -> Bool {
    m.page.items.allSatisfy { t in (0..<m.page.count).contains { m.page.rect($0).insetBy(dx: -0.5, dy: -0.5).contains(t.bounds) } }
  }
  m.error = nil
  m.formerPaper = [:]
  m.newPage(.portrait)
  m.edit { $0.items = [block(50, 100), block(50, 750)] }
  m.setPaper(.landscape)
  precondition(m.error == nil && m.page.paper == .landscape && onSheets() && m.page.count == 2, "Hoch zu Quer: unten")
  m.undo()
  m.setPaper(.landscape)
  m.edit { $0.items = [block(700, 100), block(20, 100)] }
  m.setPaper(.portrait)
  precondition(m.error == nil && m.page.paper == .portrait && onSheets(), "Quer zu Hoch: rechts")
  // A group stays together.
  m.newPage(.portrait)
  let group = UUID()
  m.edit { s in
    s.items = [block(50, 540), block(50, 590)]
    for i in s.items.indices { s.items[i].group = group }
  }
  m.setPaper(.landscape)
  precondition(onSheets() && abs(m.page.items[1].box.minY - m.page.items[0].box.minY - 50) < 0.01, "Gruppe")
  // Too high or too wide for one sheet: refused, nothing changes.
  for (paper, next, size) in [(Paper.portrait, Paper.landscape, CGSize(width: 60, height: 700)), (.landscape, .portrait, CGSize(width: 700, height: 60))] {
    m.newPage(paper)
    m.edit { $0.items = [Item(kind: .rect, box: CGRect(origin: CGPoint(x: 20, y: 20), size: size), ink: Ink())] }
    let (same, steps) = (m.page, m.past.count)
    m.setPaper(next)
    precondition(m.error != nil && m.page == same && m.past.count == steps, "zu groß für \(next.rawValue)")
    m.error = nil
  }
  // Empty sheets survive every change, also by way of endless paper.
  for (from, to) in [(Paper.portrait, Paper.portrait), (.portrait, .landscape), (.landscape, .portrait)] {
    m.newPage(from)
    m.edit { $0.count = 4; $0.items = [block(50, 100)] }
    m.setPaper(.free)
    m.setPaper(to)
    precondition(m.page.count >= 4 && onSheets(), "leere Blätter \(from) \(to): \(m.page.count)")
    m.setPaper(to == .portrait ? .landscape : .portrait)
    precondition(m.page.count >= 4 && onSheets())
  }
  // A printout across the edge of two sheets gets a sheet, in its size. Print frames stay with their content.
  m.newPage(.free)
  m.edit { $0.items = [Item(kind: .image, box: CGRect(x: 40, y: 600, width: 446, height: 631), asset: "a.png", locked: true)] }
  m.setPaper(.portrait)
  precondition(m.error == nil && onSheets() && m.page.items[0].box.size == CGSize(width: 446, height: 631), "Ausdruck")
  m.newPage(.free)
  m.edit { $0.items = [block(700, 10), Item(kind: .frame, box: CGRect(origin: .zero, size: a4))] }
  let framed = m.page
  m.setPaper(.portrait)
  precondition(m.error != nil && m.page == framed, "Druckrahmen")
  m.error = nil
  print("Papierwechsel bleibt auf den Blättern OK")

  // Shared cases, the same in paper.test.mjs.
  func endless(_ items: [Item], sheets: Int? = nil) -> Sheet { Sheet(paper: .free, grid: .plain, items: items, sheets: sheets) }
  func area(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ kind: Tool = .rect) -> Item {
    Item(kind: kind, box: CGRect(x: x, y: y, width: w, height: h), ink: Ink())
  }
  // 6: a wide heading neither decides the format nor covers the date.
  var title = area(40, 30, 762, 17, .text), date = area(40, 55, 150, 12, .text)
  (title.role, title.textWidth, title.value, date.role, date.value) = (Heading.title, 762, String(repeating: "Neutralisation ", count: 5), Heading.date, "Heute")
  title.ink.width = 12
  m.formerPaper = [:]
  m.newPaper = .portrait
  m.newPage(.free)
  m.edit { $0.items = [title, date] }
  m.setEndless(false)
  precondition(m.page.paper == .portrait && abs(m.page.items[0].box.width - (a4.width - 80)) < 0.01, "Titel: \(m.page.paper) \(m.page.items[0].box.width)")
  precondition(m.page.items[0].box.height > 17 && m.page.items[1].box.minY >= m.page.items[0].box.maxY, "Datum darunter")
  // 7: the number of sheets stays with the endless page, also after a restart.
  var three = Sheet(paper: .portrait, items: [area(10, 10, 50, 20)], sheets: 3)
  precondition(three.change(to: .free, fixed: false) && three.sheets == 3, "Blattzahl bleibt")
  var back = endless([area(10, 10, 50, 20)], sheets: 3)
  precondition(back.change(to: .portrait, fixed: false) && back.count == 3, "Blattzahl nach Neustart")
  // 8: print frames move with their content, or nothing changes.
  var framedNote = endless([area(0, 842, 595, 842, .frame), area(50, 900, 60, 40)])
  let note = framedNote.items
  precondition(framedNote.change(to: .portrait, fixed: false) && framedNote.items == note && framedNote.count == 2, "8a")
  var sheet = area(40, 600, 446, 631, .image)
  sheet.locked = true
  var framedPrint = endless([area(0, 0, 595, 842, .frame), sheet])
  let printed = framedPrint
  precondition(!framedPrint.change(to: .portrait, fixed: false) && framedPrint == printed, "8b: Rahmen und Ausdruck")
  var across = Sheet(paper: .landscape, items: [area(0, 400, 500, 300, .frame), area(50, 600, 60, 40)], sheets: 2)
  let crossed = across
  precondition(!across.change(to: .portrait, fixed: false) && across == crossed, "8c: Rahmen über die Blattgrenze")
  let order = Board.printRects(Sheet(paper: .portrait, items: [area(10, 10, 100, 100, .frame)], sheets: 2))
  precondition(order == [CGRect(x: 10, y: 10, width: 100, height: 100)], "Rahmen vor Blättern")
  print("Gemeinsame Papierfälle OK")

  // Zooming and swiping on a large page.
  do {
    let canvas = Canvas(m)
    canvas.frame = CGRect(x: 0, y: 0, width: 800, height: 900)
    m.canvas = canvas
    let strokes = (0..<2500).map { i -> Item in
      var t = Item(kind: .pen, ink: Ink(), points: (0..<20).map { CGPoint(x: Double(i % 50) * 11 + Double($0), y: Double(i / 50) * 16) })
      t.finish()
      return t
    }
    for paper in [Paper.portrait, .free] {
      m.newPage(paper)
      m.edit { $0.items = strokes }
      let start = Date()
      for k in 0..<300 {
        m.zoom(k % 2 == 0 ? 1.01 : 1 / 1.01)
        m.panBegan()
        m.pan(5, 5)
        m.pan(-5, -5)
        m.panEnded()
      }
      print("MESSUNG \(paper.rawValue): 300 Schritte in \(Int(-start.timeIntervalSinceNow * 1000)) ms")
    }
    m.canvas = nil
  }

  // The extent follows every change.
  m.newPage(.free)
  m.edit { $0.items = [block(10, 10)] }
  precondition(m.contentExtent.maxX < 80)
  m.page.items.append(block(900, 10))
  precondition(m.contentExtent.maxX > 900)
  print("Ausdehnung zwischengespeichert OK")

  // Endless paper ends at its first A4 sheet and its content until a second swipe.
  let canvas = Canvas(m)
  canvas.frame = CGRect(x: 0, y: 0, width: 400, height: 500)
  m.canvas = canvas
  m.newPage(.free)
  m.standardView()
  precondition(abs(m.offset.x - 18) < 0.01 && abs(m.scale - 364 / a4.width) < 0.001, "oben links das Blatt")
  m.scale = 2
  let start = CGPoint(x: 18, y: 50)
  let end = CGPoint(x: 400 - 18 - a4.width * 2, y: 500 - 50 - a4.height * 2)
  func swipe(_ dx: CGFloat, _ dy: CGFloat) {
    m.panBegan()
    m.pan(dx, dy)
    m.panEnded()
  }
  func at(_ p: CGPoint) -> Bool { abs(m.offset.x - p.x) < 0.01 && abs(m.offset.y - p.y) < 0.01 }
  for (d, stop) in [
    (CGPoint(x: 3000, y: 0), CGPoint(x: start.x, y: start.y)), (CGPoint(x: -3000, y: 0), CGPoint(x: end.x, y: start.y)),
    (CGPoint(x: 0, y: 3000), CGPoint(x: start.x, y: start.y)), (CGPoint(x: 0, y: -3000), CGPoint(x: start.x, y: end.y)),
  ] {
    m.offset = start
    m.edge = PanEdge()
    swipe(d.x, d.y)
    precondition(at(stop), "Grenze \(d): \(m.offset)")
    // A swipe has to begin at the edge. At the right and lower end the first one only got there.
    if d.x < 0 || d.y < 0 {
      swipe(d.x / 30, d.y / 30)
      precondition(at(stop), "erst dort angesetzt \(d): \(m.offset)")
    }
    swipe(d.x / 30, d.y / 30)
    precondition(at(CGPoint(x: stop.x + d.x / 30, y: stop.y + d.y / 30)), "zweiter Wisch \(d): \(m.offset)")
  }
  // Content beyond the sheet widens the bounds.
  m.page.items = [block(900, 10)]
  m.offset = start
  m.edge = PanEdge()
  swipe(-5000, 0)
  precondition(at(CGPoint(x: 400 - 18 - 960 * 2, y: 50)), "\(m.offset)")
  // Zooming keeps working at every edge.
  for point in [CGPoint.zero, CGPoint(x: 400, y: 500)] {
    for factor in [4.0, 0.1, 3.0] {
      let z = m.scale
      m.zoom(factor, at: point)
      precondition(abs(m.scale - min(12, z * factor)) < 0.0001)
    }
  }
  // A4 pages go on freely to the right and down.
  m.newPage(.portrait)
  m.offset = start
  m.edge = PanEdge()
  swipe(-3000, -3000)
  precondition(at(CGPoint(x: start.x - 3000, y: start.y - 3000)))
  m.canvas = nil
  print("Grenzen des Endlospapiers OK")

  // Every turn of the page takes up the hand.
  for tool in [Tool.pen, .marker, .select, .erase, .text] {
    m.tool = tool
    m.newPage()
    precondition(m.tool == .hand, "neue Seite \(tool)")
  }
  m.tool = .pen
  m.go(0)
  precondition(m.tool == .hand)
  m.tool = .pen
  m.go(0)
  precondition(m.tool == .pen, "dieselbe Seite ist kein Wechsel")
  _ = m.open(m.lib.pages[1].id)
  precondition(m.tool == .hand)
  m.tool = .pen
  let other = m.newNode(.book, "Anderes Heft", in: nil)!
  precondition(m.tool == .hand && m.page.paper == m.newPaper)
  m.go(0)
  m.tool = .erase
  m.openBook(m.bookNode(m.lib.pages.first { $0.node == other }!.book)!.tag)
  precondition(m.tool == .hand && m.page.node == other)
  // Undo is no turn of the page.
  m.edit { $0.items = [block(10, 10)] }
  m.go(0)
  m.tool = .select
  m.undo()
  precondition(m.page.node == other && m.tool == .select)
  print("Hand nach Seitenwechsel OK")
}
