import PDFKit
import XCTest

@testable import Inkadium

@MainActor final class PadTests: XCTestCase {
  var m: Board!
  var canvas: Canvas!
  var window: UIWindow!
  override func setUp() async throws {
    m = Board(
      root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    canvas = Canvas(m)
    canvas.frame = CGRect(x: 0, y: 0, width: 800, height: 900)
    m.canvas = canvas
    window = UIWindow(frame: canvas.frame)
    window.addSubview(canvas)
    window.isHidden = false
    m.page.paper = .portrait
    m.scale = 1
    m.offset = .zero
  }
  func drag(_ a: CGPoint, _ b: CGPoint, pressure: Float? = nil, clicks: Int = 1) {
    canvas.mouseDown(with: NSEvent(at: a, clicks: clicks, pressure: pressure))
    for i in 1...10 {
      let f = CGFloat(i) / 10
      canvas.mouseDragged(
        with: NSEvent(
          at: CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), pressure: pressure))
    }
    canvas.mouseUp(with: NSEvent(at: b, pressure: pressure))
  }
  func pixel(_ image: UIImage, _ p: CGPoint) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: 4)
    let c = CGContext(
      data: &out, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let i = image.cgImage!
    c.draw(
      i, in: CGRect(x: -p.x, y: p.y + 1 - CGFloat(i.height), width: CGFloat(i.width),
        height: CGFloat(i.height)))
    return out
  }
  var picture: UIImage {
    let f = UIGraphicsImageRendererFormat()
    f.scale = 1
    return UIGraphicsImageRenderer(bounds: canvas.bounds, format: f).image {
      canvas.layer.render(in: $0.cgContext)
    }
  }

  func testPencilStrokeIsStoredDrawnSavedAndErased() async throws {
    m.usePen(PenPreset.defaults[1].ink)
    m.pressure = true
    m.ink.width = 12
    m.ink.color = "FF0000"
    drag(CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 200), pressure: 0.6)
    XCTAssertEqual(m.page.items.count, 1)
    let stroke = try XCTUnwrap(m.page.items.first)
    XCTAssertEqual(stroke.tiltWidths?.count, stroke.points.count)
    try await checkTiles("Strich")
    let hit = pixel(picture, CGPoint(x: 250, y: 200))
    XCTAssertGreaterThan(hit[0], 200)
    XCTAssertLessThan(hit[1], 60)
    XCTAssertGreaterThan(pixel(picture, CGPoint(x: 250, y: 300))[1], 200)
    XCTAssertEqual(canvas.sample(at: CGPoint(x: 250, y: 200))?.hex, "FF0000")
    m.save()
    XCTAssertEqual(Board(root: m.root).page.items, m.page.items)
    m.chooseTool(.erase)
    for (mode, left) in [("Teilstück", 2), ("Alles", 0)] {
      m.eraseMode = mode
      drag(CGPoint(x: 250, y: 150), CGPoint(x: 250, y: 250))
      XCTAssertEqual(m.page.items.count, left, mode)
      m.performUndo(false)
      XCTAssertEqual(m.page.items.count, 1)
    }
  }
  func testPageTurnTakesTheHandButKeepsAPen() {
    defer { for key in [NewPages.paper, NewPages.sheets] { UserDefaults.standard.removeObject(forKey: key) } }
    m.newPaper = .portrait
    m.newSheets = 2
    for tool in [Tool.pen, .marker, .felt] {
      m.tool = tool
      m.newPage()
      XCTAssertEqual(m.tool, tool)
      m.go(0)
      XCTAssertEqual(m.tool, tool)
    }
    XCTAssertEqual(m.page.paper, .portrait)
    for tool in [Tool.select, .erase, .text, .rect] {
      m.tool = tool
      m.go(m.current == 0 ? 1 : 0)
      XCTAssertEqual(m.tool, .hand, tool.rawValue)
    }
    m.tool = .select
    m.go(m.current)
    XCTAssertEqual(m.tool, .select)
  }
  func testClassDisplay() throws {
    let external = UIWindow(frame: canvas.bounds)
    m.startPresenting(on: external)
    let view = try XCTUnwrap(external.contentView as? Audience)
    view.frame = canvas.bounds
    let f = UIGraphicsImageRendererFormat()
    f.scale = 1
    func color() -> [UInt8] {
      let image = UIGraphicsImageRenderer(bounds: view.bounds, format: f).image { _ in view.draw(view.bounds) }
      return Array(pixel(image, CGPoint(x: 100, y: 100)).prefix(3))
    }
    var item = Item(kind: .rect, box: CGRect(x: 50, y: 50, width: 120, height: 120), fill: "FF0000")
    item.hidden = true
    m.page.items = [item]
    XCTAssertNotEqual(color(), [255, 0, 0])
    m.page.items[0].hidden = false
    XCTAssertEqual(color(), [255, 0, 0])
    m.toggleStill()
    m.page.items.removeAll()
    XCTAssertEqual(color(), [255, 0, 0])
    m.blackout = true
    XCTAssertEqual(color(), [0, 0, 0])
    m.blackout = false
    m.toggleStill()
    XCTAssertNotEqual(color(), [255, 0, 0])
    m.stopPresenting()
    XCTAssertNil(m.projector)
    XCTAssertNil(external.contentView)
  }
  // Needs a simulator or iPad with a second display. Otherwise the whole iPad would be mirrored.
  func testExternalDisplayIsOurs() async throws {
    for _ in 0..<50 where ClassDisplay.connected == nil { try await Task.sleep(nanoseconds: 100_000_000) }
    try XCTSkipIf(ClassDisplay.connected == nil, "Kein externer Bildschirm")
    let w = try XCTUnwrap(ClassDisplay.connected?.window)
    XCTAssertFalse(w.screen === UIScreen.main)
    XCTAssertFalse(w.contentView is Audience, "Nichts vor dem Start")
    m.present()
    XCTAssertTrue(m.projector === w && w.contentView is Audience)
    m.stopPresenting()
    XCTAssertFalse(w.contentView is Audience)
    XCTAssertEqual(UIApplication.shared.connectedScenes.filter { $0.session.role == .windowApplication }.count, 1)
  }
  func testTapeOnTiles() async throws {
    m.chooseTool(.tape)
    drag(CGPoint(x: 50, y: 60), CGPoint(x: 360, y: 160))
    XCTAssertEqual(m.tapes.count, 1)
    try await checkTiles("Klebeband")
    XCTAssertTrue(m.tapTape(CGPoint(x: 100, y: 80)))
    try await checkTiles("Aufgedeckt")
    m.go(m.current)
    XCTAssertTrue(m.peeled.isEmpty)
  }
  func testTiltedPencilWidensTheStroke() throws {
    m.usePen(PenPreset.defaults[2].ink)
    m.ink.tilt = 1
    for (tilt, width) in [(CGPoint.zero, 0.9), (CGPoint(x: -0.6, y: 0.7), 3.6)] {
      let events = (0...4).map { NSEvent(at: CGPoint(x: 100 + 40 * $0, y: 200), pressure: 0.5) }
      events.forEach { $0.tilt = tilt }
      canvas.mouseDown(with: events[0])
      events.dropFirst().forEach { canvas.mouseDragged(with: $0) }
      canvas.mouseUp(with: events[4])
      let widths = try XCTUnwrap(m.page.items.last?.tiltWidths)
      XCTAssertEqual(widths.count, m.page.items.last?.points.count)
      XCTAssertTrue(widths.allSatisfy { abs($0 - width) < 0.001 }, "\(widths)")
    }
  }
  func testGuidesAndHandlesLieAboveTheTiles() async throws {
    defer { m.aid = DrawingAids() }
    m.toggleStudio()
    m.symmetry = "Mandala"
    drag(CGPoint(x: 330, y: 300), CGPoint(x: 420, y: 340), pressure: 0.5)
    XCTAssertEqual(m.page.items.count, 12)
    try await checkTiles("Mandala")
    m.symmetry = "Aus"
    m.chooseGuide(.two)
    m.aid.vanish[1].x = 700  // Beside the sheet.
    try await checkTiles("Fluchtpunkte")
    XCTAssertEqual(canvas.aidGrip(at: CGPoint(x: 710, y: m.aid.vanish[1].y)), .vanish(1))
    drag(CGPoint(x: 700, y: m.aid.vanish[1].y), CGPoint(x: 720, y: 400))
    XCTAssertEqual(m.aid.vanish[1], CGPoint(x: 720, y: 400))
    XCTAssertEqual(m.page.items.count, 12)
    m.privacy = true
    try await checkTiles("Klassenansicht")
  }
  // Waits until the background threads are done and compares with a complete drawing.
  func checkTiles(_ step: String, _ limit: Double = 0.004) async throws {
    // In the app Surface reports every change of the board to the canvas.
    canvas.needsDisplay = true
    for _ in 0..<200 {
      canvas.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(20))
      canvas.layoutIfNeeded()
      if canvas.tiles.settled { break }
    }
    XCTAssertTrue(canvas.tiles.settled, step)
    let f = UIGraphicsImageRendererFormat()
    f.scale = canvas.traitCollection.displayScale
    let size = canvas.bounds.size
    let want = UIGraphicsImageRenderer(size: size, format: f).image {
      canvas.paintContent($0.cgContext, forClass: false)
    }
    let got = UIGraphicsImageRenderer(size: size, format: f).image {
      canvas.layer.render(in: $0.cgContext)
    }
    func bytes(_ i: UIImage) -> [UInt8] {
      let (w, h) = (i.cgImage!.width, i.cgImage!.height)
      var out = [UInt8](repeating: 0, count: w * h * 4)
      let c = CGContext(
        data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      c.draw(i.cgImage!, in: CGRect(x: 0, y: 0, width: w, height: h))
      return out
    }
    let (a, b) = (bytes(want), bytes(got))
    var wrong = 0
    for i in stride(from: 0, to: a.count, by: 4)
    where (0..<3).contains(where: { abs(Int(a[i + $0]) - Int(b[i + $0])) > 60 }) { wrong += 1 }
    let share = Double(wrong) / Double(a.count / 4)
    print("KACHELN \(step): \(share * 100) % abweichend")
    if share > limit {
      for (n, i) in [("soll", want), ("ist", got)] {
        let x = XCTAttachment(image: i)
        x.name = "9 \(step) \(n)"
        x.lifetime = .keepAlways
        add(x)
      }
    }
    XCTAssertLessThanOrEqual(share, limit, step)
  }
  func testLayerStylesInTiles() async throws {
    for (n, layer) in ["Skizze", "Schatten", "Licht"].enumerated() {
      for k in 0..<4 {
        var t = Item(kind: k % 2 == 0 ? .rect : .oval, box: CGRect(x: 40 + 110 * k, y: 60 + 170 * n + 30 * k, width: 260, height: 300))
        (t.fill, t.layer) = (["3399CC", "CC4D66", "F4C542"][n], layer)
        t.ink.width = 6
        m.page.items.append(t)
      }
    }
    m.layer = "Schatten"
    for (step, change) in [
      ("Deckkraft", { $0.opacity = 0.5 }), ("Mischmodus", { $0.blend = LayerBlend.multiply.rawValue }), ("Begrenzt", { $0.clip = true }),
    ] as [(String, (inout LayerStyle) -> Void)] {
      m.updateLayer("Schatten", change)
      try await checkTiles("Ebene " + step)
    }
    m.moveLayer("Schatten", to: m.layers.count - 1)
    try await checkTiles("Ebene verschoben")
    m.updateLayer("Schatten") { $0.locked = true }
    let before = m.page
    m.usePen(PenPreset.defaults[1].ink)
    drag(CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 200))
    XCTAssertEqual(m.page, before)
    XCTAssertTrue(m.error?.contains("gesperrt") == true)
  }
  func testTilesShowTheSameAsACompleteDrawing() async throws {
    SpeedTests.fill(m, strokes: 250, texts: 12)
    m.page.paper = .free
    m.tool = .pen
    try await checkTiles("volles Blatt")
    m.offset = CGPoint(x: -123, y: 77)
    try await checkTiles("verschoben")
    m.zoom(1.7)
    try await checkTiles("gezoomt")
    m.scale = 0.4
    m.offset = .zero
    try await checkTiles("verkleinert")
    m.scale = 1
    m.usePen(PenPreset.defaults[6].ink)
    drag(CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 420), pressure: 0.5)
    try await checkTiles("Textmarker")
    m.chooseTool(.erase)
    drag(CGPoint(x: 60, y: 60), CGPoint(x: 300, y: 60))
    try await checkTiles("radiert")
    m.performUndo(false)
    try await checkTiles("rückgängig")
    m.tool = .select
    m.selection = [m.page.items[40].id]
    let c = m.page.items[40].bounds.center
    drag(c, CGPoint(x: c.x + 200, y: c.y + 150))
    try await checkTiles("bewegt")
    m.selection = []
    m.page.grid = .squares
    m.page.tint = "FFF8E0"
    canvas.needsDisplay = true
    try await checkTiles("Papier")
    m.add(Sheet(paper: .portrait))
    m.scale = 0.8
    m.offset = CGPoint(x: 90, y: 40)
    try await checkTiles("neue Seite A4")
  }
  func testAppBringsTemplatesAndStickers() {
    XCTAssertGreaterThanOrEqual(Beigaben.app.templates.count, 46)
    XCTAssertGreaterThanOrEqual(Beigaben.app.stickers.count, 68)
  }
  func testSecondSheetCanBeWrittenOn() {
    m.addSheet()
    m.show(1)
    m.tool = .pen
    let count = m.page.items.count
    drag(CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 320))
    XCTAssertEqual(m.page.count, 2)
    XCTAssertEqual(m.page.items.count, count + 1)
    XCTAssertGreaterThan(m.page.items.last!.box.minY, a4.height)
  }
  func testObjectChangesAreFound() {
    let a = (0..<6).map { Item(kind: .rect, box: CGRect(x: $0, y: 0, width: 5, height: 5)) }
    XCTAssertTrue(PadTiles.changes(a, a).new.isEmpty)
    var b = a
    b.remove(at: 2)
    XCTAssertEqual(PadTiles.changes(a, b).old.map(\.id), [a[2].id])
    b = a
    b[1].box.origin.x = 50
    b[4].box.origin.x = 60
    XCTAssertEqual(PadTiles.changes(a, b).new.map(\.id), [a[1].id, a[4].id])
    b = [a[1], a[0]] + a[2...]
    XCTAssertEqual(PadTiles.changes(a, b).new.count, 2, "Neue Reihenfolge")
  }
  func testCancelledStrokeLeavesNothing() {
    m.usePen(PenPreset.defaults[1].ink)
    canvas.mouseDown(with: NSEvent(at: CGPoint(x: 100, y: 100)))
    canvas.mouseDragged(with: NSEvent(at: CGPoint(x: 200, y: 200)))
    canvas.cancelInput()
    XCTAssertTrue(m.page.items.isEmpty)
    XCTAssertTrue(m.past.isEmpty)
  }
  func testSmallSelectionCanBeMovedAndScaledWithFingers() {
    var t = Item(kind: .rect, box: CGRect(x: 200, y: 200, width: 60, height: 60))
    t.ink.width = 2
    m.insert(t)
    drag(CGPoint(x: 230, y: 230), CGPoint(x: 280, y: 230))
    XCTAssertEqual(m.page.items[0].box.minX, 250, accuracy: 0.1)
    drag(CGPoint(x: 316, y: 266), CGPoint(x: 376, y: 326))
    XCTAssertGreaterThan(m.page.items[0].bounds.width, 100)
  }
  func testTextEditingListAndRichTextSurvive() throws {
    m.write(at: CGPoint(x: 80, y: 80))
    var w = try XCTUnwrap(m.writing)
    w.view.insertText(
      NSAttributedString(string: "Wasser ist H2O", attributes: w.view.typingAttributes),
      replacementRange: NSRange(location: 0, length: 0))
    w.view.setSelectedRange(NSRange(location: 0, length: 6))
    w.trait(.boldFontMask)
    XCTAssertTrue(w.flags.contains(.boldFontMask))
    m.finishInline()
    XCTAssertNil(m.writing)
    let t = try XCTUnwrap(m.page.items.first)
    XCTAssertEqual(t.value, "Wasser ist H2O")
    let font = try XCTUnwrap(t.styled.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
    XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.traitBold))
    let plain = try XCTUnwrap(t.styled.attribute(.font, at: 8, effectiveRange: nil) as? UIFont)
    XCTAssertFalse(plain.fontDescriptor.symbolicTraits.contains(.traitBold))
    m.write(at: t.box.origin, old: t)
    w = try XCTUnwrap(m.writing)
    w.view.setSelectedRange(NSRange(location: 0, length: 0))
    w.list("• ")
    w.view.setSelectedRange(NSRange(location: w.view.string.utf16.count, length: 0))
    XCTAssertTrue(w.textView(w.view, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    XCTAssertEqual(w.view.string, "• Wasser ist H2O\n• ")
    m.finishInline()
  }
  func testStickyNoteGrowsWhileTyping() throws {
    m.stickyNote("FFE98A")
    let before = m.page.items
    let text = try XCTUnwrap(before.last)
    m.write(at: text.box.origin, old: text)
    let view = try XCTUnwrap(m.writing?.view)
    view.insertText(
      NSAttributedString(string: String(repeating: "Zeile\n", count: 20), attributes: view.typingAttributes),
      replacementRange: NSRange(location: 0, length: text.value.utf16.count))
    let card = try XCTUnwrap(m.page.items.first)
    XCTAssertGreaterThan(card.box.height, 170)
    XCTAssertEqual(card.box.maxY, m.page.items.last!.box.maxY + 12, accuracy: 0.001)
    m.finishInline()
    m.performUndo(false)
    XCTAssertEqual(m.page.items, before)
  }
  func testTableEditing() throws {
    m.table(point: CGPoint(x: 300, y: 300))
    let s = try XCTUnwrap(m.spreadsheet)
    let f = s.fields[0][0]
    f.stringValue = "Stoff"
    s.controlTextDidChange(Notification(name: .init("x"), object: f))
    let rows = s.grid.rows
    s.row = rows - 1
    XCTAssertTrue(
      s.control(
        s.fields[rows - 1][0], textView: NSTextView(),
        doCommandBy: #selector(NSResponder.insertNewline(_:))))
    XCTAssertEqual(s.grid.rows, rows + 1)
    m.finishInline()
    XCTAssertEqual(m.page.items.first?.cells?.data[0][0].value, "Stoff")
  }
  func testTextWrittenOnTheMacKeepsItsLook() throws {
    // RTF as AppKit writes it, including its private name for the system font.
    let rtf =
      #"{\rtf1\ansi\ansicpg1252\cocoartf2822{\fonttbl\f0\fnil\fcharset0 .SFNS-Bold;\f1\fnil\fcharset0 .SFNS-Regular;}{\colortbl;\red255\green255\blue255;\red32\green43\blue60;}\pard\pardirnatural\f0\b\fs48 \cf2 Titel \f1\b0\fs36 Text}"#
    var t = Item(kind: .text, value: "Titel Text")
    t.rich = Data(rtf.utf8)
    let a = try XCTUnwrap(t.styled.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
    let b = try XCTUnwrap(t.styled.attribute(.font, at: 7, effectiveRange: nil) as? UIFont)
    XCTAssertEqual(a.pointSize, 24)
    XCTAssertEqual(b.pointSize, 18)
    XCTAssertTrue(a.fontDescriptor.symbolicTraits.contains(.traitBold))
    XCTAssertTrue(b.fontName.hasPrefix(".SF"), b.fontName)
    XCTAssertFalse(b.fontDescriptor.symbolicTraits.contains(.traitBold))
  }
  func testExportPreviewAndBackupRoundTrip() throws {
    m.textItem("Säure und Base")
    XCTAssertNoThrow(try m.addFormulaForTest())
    let doc = try m.document([m.page])
    XCTAssertEqual(doc.pageCount, 1)
    XCTAssertTrue(doc.page(at: 0)?.string?.contains("Säure und Base") == true)
    XCTAssertEqual(try m.coursePictures(m.page, paper: true).count, 1)
    let thumb = try XCTUnwrap(Paint(m.assets).miniature(m.page))
    XCTAssertEqual(thumb.cgImage?.width, 230)
    m.save()
    let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.copyItem(at: m.root, to: copy)
    let before = m.lib.pages.count
    try m.merge(copy)
    XCTAssertEqual(m.lib.pages.count, before * 2)
  }
  func testCopyAndPasteObjects() {
    m.textItem("Kopie")
    canvas.copySelection()
    XCTAssertTrue(m.pasteItems())
    XCTAssertEqual(m.page.items.map(\.value), ["Kopie", "Kopie"])
  }
  func testLongPressMenu() {
    var line = Item(kind: .rect, box: CGRect(x: 200, y: 200, width: 100, height: 100))
    line.ink.width = 2
    m.insert(line)
    m.selection = []
    XCTAssertFalse(canvas.input.pick(CGPoint(x: 500, y: 500)), "neben dem Objekt")
    XCTAssertTrue(canvas.input.pick(CGPoint(x: 190, y: 250)), "ein Finger trifft nicht genau")
    XCTAssertEqual(canvas.input.actions.map(\.title), ["Kopieren", "Ausschneiden", "Duplizieren", "Löschen"])
    let run = { (n: Int) in self.canvas.input.actions[n].performWithSender(nil, target: nil) }
    run(0)
    XCTAssertEqual(m.copied.count, 1)
    run(2)
    XCTAssertEqual(m.page.items.count, 2)
    XCTAssertEqual(m.selection, [m.page.items[1].id])
    run(3)
    XCTAssertEqual(m.page.items.map(\.id), [line.id])
    XCTAssertTrue(canvas.input.pick(CGPoint(x: 200, y: 250)))
    run(1)
    XCTAssertTrue(m.page.items.isEmpty)
    m.page.items = [line]
    m.page.items[0].locked = true
    XCTAssertFalse(canvas.input.pick(CGPoint(x: 200, y: 250)), "gesperrt")
  }
  func testExampleLessonLoads() {
    m.example()
    XCTAssertNil(m.error)
    XCTAssertGreaterThan(m.lib.pages.count, 1)
  }
}
extension Board {
  fileprivate func addFormulaForTest() throws {
    var t = Item(kind: .text, box: CGRect(x: 50, y: 500, width: 200, height: 80))
    t.value = "{a + b} over c"
    t.formula = true
    t.ink.width = 24
    _ = try FormulaParser.layout(t.value, size: 24)
    insert(t)
  }
}
