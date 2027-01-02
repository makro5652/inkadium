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
  precondition(m.page.items.allSatisfy { CGRect(origin: .zero, size: m.page.size).insetBy(dx: -24, dy: -24).contains($0.bounds) })
  m.undo()
  precondition(m.page == loose)
  // Too wide for the upright sheet: the switch takes the other orientation, too wide for both stays endless.
  m.formerPaper = [:]
  m.newPaper = .portrait
  m.edit { $0.items = [block(0, 0), block(700, 10)] }
  m.setPaper(.portrait)
  precondition(m.error != nil && m.page.paper == .free && m.page.items.count == 2)
  m.error = nil
  m.setEndless(false)
  precondition(m.page.paper == .landscape && m.error == nil)
  m.setEndless(true)
  m.edit { $0.items = [block(0, 0), block(2000, 10)] }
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
