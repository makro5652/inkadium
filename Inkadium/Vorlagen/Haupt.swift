import AppKit
// vorschau <Ordner> | beigaben <Vorlagen.json> | bedienen <leerer Ordner>
@main struct Haupt {
  static func bogen(_ url: URL, _ list: [(String, [Item], CGSize?)], _ cols: Int, _ w: Double, _ h: Double) throws {
    let rows = (list.count + cols - 1) / cols
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w) * cols, pixelsHigh: Int(h) * rows, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: r)!.cgContext
    c.translateBy(x: 0, y: h * Double(rows)); c.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    NSColor(hex: "D0D6DE").setFill(); c.fill(R(0, 0, w * Double(cols), h * Double(rows)))
    let paint = Paint(URL(fileURLWithPath: "/tmp"))
    for (i, (name, items, size)) in list.enumerated() {
      c.saveGState(); c.translateBy(x: Double(i % cols) * w, y: Double(i / cols) * h)
      let area = size.map { CGRect(origin: .zero, size: $0) } ?? items.reduce(CGRect.null) { $0.union($1.bounds) }.insetBy(dx: -4, dy: -4)
      let z = min((w - 8) / area.width, (h - 24) / area.height)
      (name as NSString).draw(at: P(4, 3), withAttributes: [.font: NSFont.systemFont(ofSize: 12)])
      c.translateBy(x: 4, y: 20); c.scaleBy(x: z, y: z); c.translateBy(x: -area.minX, y: -area.minY)
      NSColor.white.setFill(); c.fill(area); for t in items { paint.draw(t) }; c.restoreGState()
    }
    try r.representation(using: .png, properties: [:])!.write(to: url)
  }
  static func main() throws {
    let a = CommandLine.arguments, fm = FileManager.default
    var neu = Vorlagen.alle(), sticker = Motive.sticker()
    precondition(Set(neu.map(\.name)).count == neu.count && Set(sticker.map(\.name)).count == sticker.count)
    precondition(neu.allSatisfy { $0.items.allSatisfy { !$0.locked && [.rect, .oval, .line, .arrow, .text, .table].contains($0.kind) && !($0.kind == .table && $0.group != nil) } })
    for s in neu { for t in s.items { let r = CGRect(origin: .zero, size: s.paper.size); if !r.contains(t.box) { print("ragt hinaus:", s.name, t.kind, t.value.prefix(30), t.box) } } }
    if a[1] == "vorschau" {
      let o = URL(fileURLWithPath: a[2])
      for (n, teil) in stride(from: 0, to: neu.count, by: 12).enumerated() { try bogen(o.appendingPathComponent("v\(n).png"), neu[teil..<min(teil + 12, neu.count)].map { ($0.name, $0.items, $0.paper.size) }, 4, 480, 690) }
      try bogen(o.appendingPathComponent("sticker.png"), sticker.map { ($0.name, $0.items, nil) }, 10, 190, 160)
      print(neu.count, "Vorlagen,", sticker.count, "Sticker"); return
    }
    if a[1] == "beigaben" {  // The file every app carries.
      let e = JSONEncoder(); e.outputFormatting = .sortedKeys
      struct Alles: Encodable { let templates: [Sheet], stickers: [Sticker] }
      // The app recognizes copies in older libraries by their id, so ids stay for good.
      let vorher = fm.fileExists(atPath: a[2]) ? try Beigaben.load(URL(fileURLWithPath: a[2]).deletingLastPathComponent()) : Beigaben()
      for i in neu.indices { if let alt = vorher.templates.first(where: { $0.name == neu[i].name }) { neu[i].id = alt.id } }
      for i in sticker.indices { if let alt = vorher.stickers.first(where: { $0.name == sticker[i].name }) { sticker[i].id = alt.id } }
      try e.encode(Alles(templates: neu, stickers: sticker)).write(to: URL(fileURLWithPath: a[2])); return
    }
    if a[1] == "bedienen" {  // Uses every template like a person would.
      let m = Board(root: URL(fileURLWithPath: a[2])); var n = 0
      for s in neu {
        m.restore(s); m.tool = .select
        for old in m.page.items where !m.page.items.isEmpty {
          guard let vorher = m.page.items.first(where: { $0.id == old.id }) else { fatalError("weg: \(s.name)") }
          m.selection = m.expandGroups([old.id]); precondition(m.selected.contains { $0.id == old.id }, "nicht wählbar: \(s.name)")
          m.nudge(5, 5); precondition(m.page.items.first { $0.id == old.id }!.box.minX == vorher.box.minX + 5)
          if m.grouped { m.groupSelection(false); precondition(!m.grouped) }
          m.selection = [old.id]; m.changeSelected { $0.ink.color = "FF0000" }; n += 1
        }
        m.selection = Set(m.page.items.map(\.id)); m.delete(); precondition(m.page.items.isEmpty, "Rest: \(s.name)")
      }
      print("bedient:", neu.count, "Vorlagen,", n, "Objekte"); return
    }
    fatalError("vorschau, beigaben oder bedienen")
  }
}
