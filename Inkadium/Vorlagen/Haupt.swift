import AppKit
// vorschau <Ordner> | einspielen <Lernbilder.inkadium> <Bibliotheksordner>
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
    let a = CommandLine.arguments, fm = FileManager.default, neu = Vorlagen.alle(), sticker = Motive.sticker()
    precondition(Set(neu.map(\.name)).count == neu.count && Set(sticker.map(\.name)).count == sticker.count)
    precondition(neu.allSatisfy { $0.items.allSatisfy { !$0.locked && [.rect, .oval, .line, .arrow, .text, .table].contains($0.kind) && !($0.kind == .table && $0.group != nil) } })
    for s in neu { for t in s.items { let r = CGRect(origin: .zero, size: s.paper.size); if !r.contains(t.box) { print("ragt hinaus:", s.name, t.kind, t.value.prefix(30), t.box) } } }
    if a[1] == "vorschau" {
      let o = URL(fileURLWithPath: a[2])
      for (n, teil) in stride(from: 0, to: neu.count, by: 12).enumerated() { try bogen(o.appendingPathComponent("v\(n).png"), neu[teil..<min(teil + 12, neu.count)].map { ($0.name, $0.items, $0.paper.size) }, 4, 480, 690) }
      try bogen(o.appendingPathComponent("sticker.png"), sticker.map { ($0.name, $0.items, nil) }, 10, 190, 160)
      print(neu.count, "Vorlagen,", sticker.count, "Sticker"); return
    }
    if a[1] == "bedienen" {  // Uses every template of a library copy like a person would.
      let m = Board(root: URL(fileURLWithPath: a[2])); var n = 0
      for s in m.lib.templates ?? [] {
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
      print("bedient:", m.lib.templates?.count ?? 0, "Vorlagen,", n, "Objekte"); return
    }
    let e = JSONEncoder(); e.outputFormatting = .sortedKeys
    let root = URL(fileURLWithPath: a[3]), m = Board(root: root)
    guard !m.damaged else { fatalError("Bibliothek beschädigt") }
    let old = m.lib, ids = Set(old.pages.map(\.id)), nodes = Set((old.nodes ?? []).map(\.id)), own = try m.stickers()
    if fm.fileExists(atPath: a[2]), !(old.nodes ?? []).contains(where: { $0.parent == nil && $0.title.hasPrefix("Lernbilder") }) {
      let s = try Backup.open(URL(fileURLWithPath: a[2])); defer { try? fm.removeItem(at: s.folder) }
      try m.merge(s.folder)
      for i in m.lib.nodes!.indices where !nodes.contains(m.lib.nodes![i].id) && m.lib.nodes![i].parent == nil {
        m.lib.nodes![i].title = "Lernbilder"; m.lib.colors = (m.lib.colors ?? [:]).merging([m.lib.nodes![i].tag: "00A991"]) { _, n in n }
      }
    }
    // Templates of this set are replaced, own ones stay.
    let namenNeu = Set(neu.map(\.name)), eigene = (old.templates ?? []).filter { !namenNeu.contains($0.name) }
    m.lib.templates = eigene + neu
    let namen = Set(own.map(\.name))
    guard m.changeStickers({ $0 += sticker.filter { !namen.contains($0.name) } }) else { fatalError(m.error ?? "") }
    m.save()
    let n = Board(root: root)
    guard m.status == "Gesichert", try e.encode(n.lib.pages.filter { ids.contains($0.id) }) == e.encode(old.pages),
      try e.encode((n.lib.nodes ?? []).filter { nodes.contains($0.id) }) == e.encode(old.nodes ?? []),
      try e.encode(Array((n.lib.templates ?? []).prefix(eigene.count))) == e.encode(eigene),
      try Array(n.stickers().prefix(own.count)) == own else { fatalError("alte Inhalte verändert: \(m.status)") }
    let lost = Backup.media(n.lib).filter { !fm.fileExists(atPath: n.assets.appendingPathComponent($0).path) }
    print("fertig: Seiten", old.pages.count, "->", n.lib.pages.count, "| Vorlagen", n.lib.templates?.count ?? 0, "| Sticker", try n.stickers().count, "| fehlende Medien", lost.count)
  }
}
