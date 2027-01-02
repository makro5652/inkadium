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
}
