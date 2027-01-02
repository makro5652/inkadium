import AppKit
import PDFKit

// What the class sees: the window "Präsentieren", the class view and everything that is handed out.
func boardViewTests() throws {
  let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("../../work/" + UUID().uuidString)
  let m = Board(root: root)
  let canvas = Canvas(m)
  canvas.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
  m.canvas = canvas
  m.page = Sheet(name: "Tafel", paper: .portrait, grid: .plain)
  m.scale = 1
  m.offset = .zero
  let audience = Audience(m)
  audience.frame = canvas.frame

  func bitmap(_ size: CGSize, _ draw: (CGContext) -> Void) -> NSBitmapImageRep {
    let c = CGContext(
      data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: size.height)
    c.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    draw(c)
    NSGraphicsContext.restoreGraphicsState()
    return NSBitmapImageRep(cgImage: c.makeImage()!)
  }
  func shown() -> NSBitmapImageRep { bitmap(audience.bounds.size) { _ in audience.draw(audience.bounds) } }
  func own() -> NSBitmapImageRep { bitmap(canvas.bounds.size) { canvas.paintContent($0, forClass: false) } }
  func red(_ b: NSBitmapImageRep) -> Int {
    var n = 0
    for x in 0..<b.pixelsWide {
      for y in 0..<b.pixelsHigh {
        let c = b.colorAt(x: x, y: y)!
        if c.redComponent > 0.6 && c.greenComponent < 0.35 && c.blueComponent < 0.35 { n += 1 }
      }
    }
    return n
  }
  func block(_ r: CGRect, _ color: String) -> Item { Item(kind: .rect, box: r, ink: Ink(color: color, width: 1), fill: color) }

  // A picture, green on the left and red on the right. The red half was cut off.
  let file = bitmap(CGSize(width: 200, height: 100)) { c in
    c.setFillColor(NSColor(hex: "00FF00").cgColor)
    c.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
    c.setFillColor(NSColor(hex: "FF0000").cgColor)
    c.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
  }
  try file.representation(using: .png, properties: [:])!.write(to: m.assets.appendingPathComponent("halb.png"))
  var picture = Item(kind: .image, box: CGRect(x: 50, y: 50, width: 100, height: 100), asset: "halb.png")
  picture.crop = CGRect(x: 0, y: 0, width: 0.5, height: 1)
  m.page.items = [picture]
  precondition(red(shown()) == 0 && red(own()) == 0)
  m.startCrop(picture)
  precondition(m.cropping != nil && red(shown()) == 0, "Die Klasse sieht Weggeschnittenes")
  m.cropDraft!.unit = Item.whole
  precondition(red(own()) > 1000, "Die Lehrkraft sieht das ganze Bild")
  precondition(red(shown()) == 0, "Noch nicht bestätigt")
  m.finishCrop()
  precondition(red(shown()) > 1000)

  // Nothing private: objects, notes on a private picture, hidden layers, selection, guides.
  picture.hidden = true
  m.page.items = [picture]
  let empty = shown().tiffRepresentation
  m.annotationID = picture.id
  canvas.draft = Item(kind: .pen, ink: Ink(color: "FF0000", width: 20), points: [CGPoint(x: 60, y: 60), CGPoint(x: 140, y: 140)])
  precondition(red(own()) > 1000 && shown().tiffRepresentation == empty, "Notiz auf privatem Bild")
  m.annotationID = nil
  m.page.off = [m.layer]
  precondition(shown().tiffRepresentation == empty, "Strich auf ausgeblendeter Ebene")
  m.page.off = nil
  canvas.draft = nil
  m.page.items = [block(CGRect(x: 50, y: 50, width: 60, height: 60), "00FF00")]
  let plain = shown().tiffRepresentation
  m.tool = .select
  m.selection = [m.page.items[0].id]
  canvas.lasso = [CGPoint(x: 10, y: 10), CGPoint(x: 200, y: 20), CGPoint(x: 90, y: 200)]
  canvas.gap = CGPoint(x: 10, y: 250)
  canvas.marquee = CGRect(x: 10, y: 10, width: 100, height: 100)
  precondition(shown().tiffRepresentation == plain, "Auswahl ist zu sehen")
  canvas.cancelInput()
  m.chooseGuide(.two)
  precondition(shown().tiffRepresentation == plain, "Hilfslinien sind zu sehen")
  m.aid = DrawingAids()
  m.selection = []
  print("Zuschauerbild ohne Weggeschnittenes, Auswahl und Privates OK")

  // MARK: Still picture for the audience
  m.page.items = [block(CGRect(x: 50, y: 50, width: 60, height: 60), "FF0000"), block(CGRect(x: 200, y: 50, width: 60, height: 60), "FF0000")]
  m.page.items[1].hidden = true
  m.present()
  let window = m.projector!
  // The size of a connected display would change how large the squares are drawn.
  window.setFrame(CGRect(x: 0, y: 0, width: 900, height: 648), display: false)
  let screen = window.contentView as! Audience
  precondition(screen.board === m)
  let (lib, past) = (m.lib, m.past.count)
  m.toggleStill()
  let still = m.still!
  precondition(max(still.width, still.height) <= 4096)
  let held = shown()
  precondition((2000...7000).contains(red(held)), "Nur das sichtbare Quadrat \(red(held))")
  let pages = m.lib.pages.count
  m.lib.pages += [Sheet(name: "Lösung", paper: .portrait, items: [block(CGRect(x: 0, y: 0, width: 300, height: 300), "FF0000")]), Sheet(name: "Leer")]
  for i in pages..<m.lib.pages.count {
    m.go(i)
    m.zoom(1.7)
    m.page.items.append(block(CGRect(x: 10, y: 10, width: 300, height: 90), "0000FF"))
    precondition(shown().tiffRepresentation == held.tiffRepresentation, "Das Standbild bewegt sich")
  }
  m.blackout = true
  precondition(shown().colorAt(x: 80, y: 80)!.hex == "000000", "Abdunkeln hat Vorrang")
  m.blackout = false
  precondition(shown().tiffRepresentation == held.tiffRepresentation)
  m.toggleStill()
  precondition(m.still == nil && shown().tiffRepresentation != held.tiffRepresentation)
  // A still taken in the dark shows the page, not the dark.
  m.blackout = true
  m.toggleStill()
  m.blackout = false
  precondition(shown().colorAt(x: 200, y: 150)!.hex != "000000")
  window.close()
  precondition(m.still == nil && m.projector == nil, "Schließen verwirft das Standbild")
  m.toggleStill()
  precondition(m.still == nil)
  m.present()
  precondition(m.projector != nil && m.still == nil)
  m.projector!.close()
  m.go(0)
  m.lib = lib
  m.go(0)
  precondition(m.past.count == past)
  m.scale = 1
  m.offset = .zero
  print("Standbild für Zuschauer OK")

  // MARK: Tape
  func event(_ type: NSEvent.EventType, _ p: CGPoint, _ clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(
      with: type, location: canvas.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      eventNumber: 0, clickCount: clicks, pressure: 1)!
  }
  func drag(_ a: CGPoint, _ b: CGPoint, _ clicks: Int = 1) {
    canvas.mouseDown(with: event(.leftMouseDown, a, clicks))
    if a != b { canvas.mouseDragged(with: event(.leftMouseDragged, b)) }
    canvas.mouseUp(with: event(.leftMouseUp, b, clicks))
  }
  func tap(_ p: CGPoint, _ clicks: Int = 1) { drag(p, p, clicks) }
  m.selection = []
  m.page.items = [block(CGRect(x: 60, y: 60, width: 80, height: 40), "FF0000")]
  m.tool = .tape
  drag(CGPoint(x: 50, y: 80), CGPoint(x: 150, y: 82))
  precondition(m.page.items.count == 2 && m.page.items[1].box.size == CGSize(width: 100, height: Tape.width), "Streifen")
  m.undo()
  drag(CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 110))
  let tape = m.page.items.last!
  let inside = CGPoint(x: 100, y: 80)
  precondition(tape.isTape && tape.kind == .rect && tape.fill != nil && tape.fill == tape.ink.color, "Ältere Apps zeichnen eine deckende Fläche")
  let again = try JSONDecoder().decode(Sheet.self, from: JSONEncoder().encode(m.page))
  precondition(again == m.page && again.extra == nil && SyncBody(page: again).v == 1)
  precondition(red(shown()) == 0 && red(own()) == 0)
  // Anything added later lies below, in every app that draws the objects in their order.
  m.edit { $0.items.append(block(CGRect(x: 70, y: 70, width: 20, height: 20), "FF0000")) }
  precondition(m.page.items.last!.id == tape.id && red(shown()) == 0)
  // A stroke that is still being drawn lies below as well.
  var wet = Item(kind: .pen, ink: Ink(color: "FF0000", width: 12), points: [CGPoint(x: 60, y: 80), CGPoint(x: 140, y: 80)])
  wet.ink.smooth = 0
  canvas.draft = wet
  precondition(red(shown()) == 0 && red(own()) == 0, "Strich über dem Klebeband")
  canvas.draft = nil
  let before = m.lib, steps = m.past.count
  tap(inside)
  precondition(m.peeled == [tape.id] && red(shown()) > 2000 && red(own()) > 2000)
  m.tool = .hand
  tap(inside)
  precondition(m.peeled.isEmpty && red(shown()) == 0)
  drag(inside, CGPoint(x: 120, y: 95))
  precondition(m.peeled.isEmpty, "Verschieben der Ansicht deckt nichts auf")
  m.offset = .zero
  m.tool = .select
  tap(inside, 2)
  precondition(m.peeled == [tape.id])
  tap(CGPoint(x: 110, y: 90))
  precondition(m.selection == [m.page.items[0].id], "Durch offenes Klebeband erreicht man den Inhalt")
  tap(CGPoint(x: 50, y: 51))
  precondition(m.selection == [tape.id], "Der Rand wählt das Klebeband")
  m.peel(false)
  m.selection = []
  precondition(m.lib == before && m.past.count == steps, "Aufdecken ändert nichts an der Seite")
  tap(inside)
  precondition(m.selection == [tape.id])
  m.peel(true)
  m.go(m.current)
  precondition(m.peeled.isEmpty, "Neu geöffnete Seiten sind zugedeckt")
  // Nothing is rubbed out unseen, and tape only goes when it was chosen.
  m.tool = .erase
  m.eraseMode = "Alles"
  tap(inside)
  m.clearType("Formen", book: false)
  precondition(m.page.items.count == 1 && m.page.items[0].isTape)
  m.undo()
  precondition(m.page.items.count == 3)
  m.tool = .pen
  m.selection = [tape.id]
  m.duplicate()
  precondition(m.tapes.count == 2 && !m.page.onlyHeading)
  m.delete()
  // See-through, limited and hidden layers do not touch it.
  m.page.layers = [LayerStyle(name: "Notizen", opacity: 0.3), LayerStyle(name: "Lösungen", clip: true)]
  m.page.items.append(block(CGRect(x: 60, y: 60, width: 60, height: 40), "FF0000"))
  m.page.items[m.page.items.count - 1].layer = "Lösungen"
  m.changed()
  precondition(m.page.items.last!.isTape && !m.layers.contains(Tape.layer))
  m.page.off = [Tape.layer]
  let solid = shown()
  for x in [55, 75, 100, 145] { precondition(solid.colorAt(x: x, y: 80)! == solid.colorAt(x: 52, y: 80)!, "deckend bei \(x)") }
  m.page.off = nil
  m.page.layers = nil

  // What leaves the app: the file must not contain what the tape hides.
  var secret = Item(kind: .text, box: CGRect(x: 60, y: 300, width: 200, height: 24), value: "Geheimwort Ethanol")
  secret.ink.width = 18
  secret.box.size = Item.textSize(secret.styled, 300)
  var free = secret
  free.id = UUID()
  free.value = "Offen sichtbar"
  free.box.origin.y = 400
  var link = Item(kind: .link, box: CGRect(x: 60, y: 330, width: 150, height: 40), value: NodeLink.string(UUID()))
  link.label = "Lösung"
  let strip = Tape.strip(from: CGPoint(x: 50, y: 290), to: CGPoint(x: 300, y: 380))
  m.page = Sheet(name: "Blatt", paper: .portrait, grid: .plain, items: [secret, free, link, strip], sheets: 2)
  var wide = free
  wide.id = UUID()
  wide.box.origin.y = a4.height + 100
  m.page.items.insert(wide, at: 0)
  let pdf = root.appendingPathComponent("Klebeband.pdf")
  func text(_ s: Sheet) throws -> [String] {
    try m.exportPDF(pdf, [s])
    let d = PDFDocument(url: pdf)!
    return (0..<d.pageCount).map { d.page(at: $0)!.string ?? "" }
  }
  precondition(!Exporter.text([m.page], m.assets).contains("Geheim"), "Klebeband im Textexport")
  var out = try text(m.page)
  precondition(out.count == 2 && !out[0].contains("Geheim") && out[1].contains("Offen"), "\(out)")
  precondition(PDFDocument(url: pdf)!.page(at: 0)!.annotations.isEmpty && m.courseLinks(m.page).isEmpty)
  // An object from the covered sheet that reaches onto the next one.
  var tall = m.page
  tall.items.removeAll { $0.id == wide.id }
  tall.items[0].box = CGRect(x: 60, y: 820, width: 200, height: 60)
  tall.items[3].box = CGRect(x: 50, y: 845, width: 260, height: 60)
  out = try text(tall)
  precondition(!out.joined().contains("Geheim"), "Inhalt steckt im Nachbarblatt")
  var bare = m.page
  bare.items.removeAll(where: \.isTape)
  out = try text(bare)
  precondition(out[0].contains("Geheimwort") && m.courseLinks(bare).count == 1)
  var marks = [UUID]()
  try Board.writePDF(pdf, [m.page], m.assets, picture: { marks += $1 })
  precondition(marks.contains(strip.id) && PDFDocument(url: pdf)!.string?.contains("Geheim") != true)
  var long = Sheet(name: "Lang", paper: .free, grid: .plain, items: [secret, strip])
  long.items.append(block(CGRect(x: 0, y: 12_000, width: 20, height: 20), "FF0000"))
  try Board.writePDF(pdf, [long], m.assets, picture: { _, _ in })
  m.page.items = [block(CGRect(x: 60, y: 300, width: 100, height: 40), "FF0000"), strip]
  let raw = try m.coursePictures(m.page, paper: true)[0].image.components(separatedBy: ",")[1]
  precondition(red(NSBitmapImageRep(data: Data(base64Encoded: raw)!)!) == 0, "Kursbild zeigt Abgedecktes")
  m.peel(true)
  let opened = try m.coursePictures(m.page, paper: true)[0].image.components(separatedBy: ",")[1]
  precondition(opened == raw, "Aufdecken gilt nur auf diesem Gerät")

  // Reading aloud and VoiceOver in the class view.
  m.page.items = [secret, free, strip]
  m.go(m.current)
  m.privacy = true
  func read() -> String { m.passage(m.readable()).blocks.flatMap(\.texts).joined(separator: " ") }
  precondition(!read().contains("Geheim") && read().contains("Offen"), read())
  precondition(!canvas.spoken.contains { $0.id == secret.id } && canvas.spoken.contains { $0.isTape })
  m.peel(true)
  precondition(read().contains("Geheimwort Ethanol") && canvas.spoken.count == 3)
  m.peel(false)
  // Only half of it is covered.
  m.page.items[2].box = CGRect(x: 60 + secret.box.width * 0.58, y: 290, width: 200, height: 40)
  precondition(read().contains("Geheimwort") && !read().contains("Ethanol"), read())
  m.privacy = false
  print("Klebeband: Zeichnen, Aufdecken, PDF, Kurse und Vorlesen OK")
}
