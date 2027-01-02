import AVFoundation
import PDFKit
import SwiftUI

extension Item {
  var attributes: [NSAttributedString.Key: Any] {
    var font =
      NSFont(name: face ?? "System", size: ink.width) ?? NSFont.systemFont(ofSize: ink.width)
    if bold == true { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
    if italic == true { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
    return [
      .font: font, .foregroundColor: NSColor(hex: ink.color),
      .underlineStyle: underline == true ? NSUnderlineStyle.single.rawValue : 0,
    ]
  }
  var rows: [[String]] {
    value.components(separatedBy: "\n").map {
      $0.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
  }
}
extension Board {
  func textItem(_ str: String, _ size: CGFloat = 18) {
    var t = Item(kind: .text, value: str)
    t.ink.width = size
    let s = (str as NSString).size(withAttributes: t.attributes)
    t.box = CGRect(
      x: middle.x - s.width / 2, y: middle.y - s.height / 2, width: s.width + 8,
      height: s.height + 8)
    insert(t)
  }
  func table(_ old: Item? = nil, point: CGPoint? = nil) {
    var t = old ?? Item(kind: .table, box: CGRect(origin: middle, size: .zero), ink: ink)
    let g = t.cells ?? CellGrid(t)
    activeCell = (0, 0)
    if let p = point {
      let local = p.applying(t.transform.inverted())
      activeCell = g.location(local, t.box)
    }
    t.cells = g
    beginTable(t)
  }
  func attach() {
    pickFiles([.item], multiple: true) { [self] urls in
      // Documents ask how, everything else becomes an attachment here. Pictures have their own button.
      receive(urls.filter { Self.asks($0.pathExtension.lowercased()) }, at: middle)
      for (i, url) in urls.filter({ !Self.asks($0.pathExtension.lowercased()) }).enumerated() {
        let p = CGPoint(x: middle.x + CGFloat(i * 28), y: middle.y + CGFloat(i * 28))
        do { insert(try attachment(url, at: p)) } catch { self.error = error.localizedDescription }
      }
    }
  }
  func saveAttachment(_ t: Item) {
    do {
      let file = try attachmentFile(t), foreign = page.course != nil || Attachment.foreign(file)
      saveFile(Attachment.name(t)) { u in
        try Data(contentsOf: file).write(to: u, options: .atomic)
        if foreign { Attachment.quarantine(u) }
      }
    } catch { self.error = error.localizedDescription }
  }
  func record() {
    if recording {
      finishRecording()
      return
    }
    AVCaptureDevice.requestAccess(for: .audio) { [weak self] ok in
      DispatchQueue.main.async { [weak self] in
        guard let self, !self.recording else { return }
        guard ok else {
          self.error = "Kein Mikrofonzugriff. Bitte in den Systemeinstellungen prüfen."
          return
        }
        do {
          self.stop()
          let url = self.assets.appendingPathComponent(UUID().uuidString + ".m4a")
          let rec = try AVAudioRecorder(
            url: url,
            settings: [
              AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
              AVEncoderBitRateKey: 96000,
            ])
          guard rec.record() else { throw CocoaError(.fileWriteUnknown) }
          self.recPage = self.page.id
          self.recorder = rec
          self.recording = true
        } catch { self.error = error.localizedDescription }
      }
    }
  }
  // False: the recording is there, but could not be saved with its page.
  @discardableResult func finishRecording() -> Bool {
    guard let rec = recorder else { return false }
    rec.stop()
    recording = false
    recorder = nil
    let item = Item(
      kind: .audio, box: CGRect(x: middle.x - 144, y: middle.y - 28, width: 288, height: 56),
      value: "Aufnahme " + Date.now.formatted(date: .numeric, time: .shortened),
      asset: rec.url.lastPathComponent)
    keep(item)
    save()
    return status == "Gesichert" && (lib.pages + (lib.trash ?? [])).contains { $0.items.contains { $0.asset == item.asset } }
  }
  // A page deleted meanwhile keeps its recording in the archive. It must not land in another notebook.
  func keep(_ recording: Item) {
    if let i = lib.pages.firstIndex(where: { $0.id == recPage }) {
      go(i)
      // A recording must never get lost to a lock.
      if page.locked(layer) { layer = layers.last { !page.locked($0) } ?? "Aufnahmen" }
    } else if let i = lib.trash?.firstIndex(where: { $0.id == recPage }) {
      lib.trash![i].items.append(recording)
      changed()
      notice = "Die Aufnahme liegt bei ihrer gelöschten Seite im Archiv"
      return
    }
    insert(recording)
  }
  func snapshot() {
    var s = page
    s.sourcePage = page.id
    s.name += " · " + Date.now.formatted(date: .numeric, time: .standard)
    s.id = UUID()
    checkpoint()
    lib.versions = (lib.versions ?? []) + [s]
    changed()
  }
  func template() {
    var s = page
    s.id = UUID()
    checkpoint()
    lib.templates = (lib.templates ?? []) + [s]
    changed()
  }
  func restore(_ s: Sheet, trash: Bool = false) {
    var copy = s
    copy.sourcePage = nil
    // Pages from the trash keep their identity, so links still find them.
    if !trash || lib.pages.contains(where: { $0.id == s.id }) { copy.id = UUID() }
    if !trash {
      copy.assignment = nil
      copy.parent = nil
    }
    if copy.course != nil {
      copy = Library.copies([], [copy]).pages[0]
      if courseTag(copy.node) == nil { copy.node = nil }
    }
    add(copy)
    if trash {
      lib.trash?.removeAll { $0.id == s.id }
      changed()
    }
  }
  func fitWidth() {
    let b = page.paper == .free ? page.extent : CGRect(origin: .zero, size: page.paper.size)
    guard !b.isNull, b.width > 0, let v = canvas else {
      fit()
      return
    }
    scale = min(12, max(0.001, (v.bounds.width - 50) / b.width))
    offset = CGPoint(x: v.bounds.midX - b.midX * scale, y: 25 - b.minY * scale)
  }
  func polygon(_ kind: String) {
    let p = middle
    let points: [CGPoint]
    switch kind {
    case "Dreieck": points = [.init(x: 0, y: -60), .init(x: 80, y: 60), .init(x: -80, y: 60)]
    case "Raute":
      points = [.init(x: 0, y: -65), .init(x: 85, y: 0), .init(x: 0, y: 65), .init(x: -85, y: 0)]
    default:
      points = [
        .init(x: -40, y: -45), .init(x: 90, y: -45), .init(x: 40, y: 45), .init(x: -90, y: 45),
      ]
    }
    var t = Item(
      kind: .pen, ink: ink,
      points: (points + [points[0]]).map { CGPoint(x: p.x + $0.x, y: p.y + $0.y) })
    t.ink.enabled = false
    t.finish()
    insert(t)
  }
  func axes() { insert(Item.axes(at: middle, ink)) }
  static let noteColors = [("Gelb", "FFE98A"), ("Rosa", "F9C6DC"), ("Grün", "C4EBB0"), ("Blau", "BFE3F5"), ("Orange", "FFD3A1")]
  // A coloured card and a text above it, held together as a group.
  func stickyNote(_ color: String) {
    if readOnly { return refuse() }
    if layerClosed(hidden: false) { return }
    finishInline()
    annotationID = nil
    let group = UUID(), p = middle
    var card = Item(kind: .rect, box: CGRect(x: p.x - 85, y: p.y - 85, width: 170, height: 170))
    card.ink.color = color
    card.ink.width = 1
    card.fill = color
    card.group = group
    var text = Item(kind: .text, box: CGRect(x: p.x - 73, y: p.y - 73, width: 146, height: 28), value: "Notiz")
    text.ink.width = 18
    text.ink.color = "101820"
    text.textWidth = 146
    text.group = group
    let items = [newItem(card), newItem(text)]
    edit {
      $0.off?.removeAll { $0 == items[0].layer }
      $0.items += items
    }
    selection = Set(items.map(\.id))
    tool = .select
  }
}
extension Board {
  static let types: [String: [Tool]] = [
    "Handschrift": [.pen, .felt], "Textmarker": [.marker], "Formen": [.rect, .oval, .line, .arrow],
    "Bilder": [.image], "Text": [.text], "Audio": [.audio], "Tabellen": [.table],
  ]
  func erases(_ t: Item, _ p: CGPoint, _ radius: CGFloat) -> Bool {
    // Inside a shape there is nothing to rub out in parts.
    erasable(t) && t.hit(p, radius) && (eraseMode != "Teilstück" || t.outlined.hit(p, radius))
  }
  func erasable(_ t: Item) -> Bool {
    if t.isTape { return false }
    if ["Alles", "Teilstück"].contains(eraseMode) {
      return [.pen, .marker, .felt, .rect, .oval, .line, .arrow].contains(t.kind)
    }
    return Self.types[eraseMode]?.contains(t.kind) == true
  }
  func clearType(_ type: String, book: Bool) {
    let affected = lib.pages.indices.filter {
      $0 == current || (book && lib.pages[$0].book == page.book)
    }
    let count = affected.reduce(0) { sum, i in
      sum
        + lib.pages[i].items.filter {
          !lib.pages[i].fixed($0) && !$0.isTape && Self.types[type]?.contains($0.kind) == true
        }.count
    }
    guard count > 0 else {
      status = "Nichts zu entfernen · " + type
      return
    }
    checkpoint()
    stop()
    selection = []
    for i in affected {
      let s = lib.pages[i]
      lib.pages[i].items.removeAll { !s.fixed($0) && !$0.isTape && Self.types[type]?.contains($0.kind) == true }
    }
    changed()
    notice = "\(type) · \(count) \(count == 1 ? "Objekt" : "Objekte") entfernt"
  }
  func newItem(_ original: Item) -> Item {
    if original.isTape { return original }
    var t = original
    t.layer = layer
    t.role = nil
    if recording, let rec = recorder {
      t.recordingID = rec.url.lastPathComponent
      t.second = rec.currentTime
    }
    return t
  }
  func showLayer(_ name: String) {
    selection = []
    edit { s in
      var hidden = s.off ?? []
      if hidden.contains(name) { hidden.removeAll { $0 == name } } else { hidden.append(name) }
      s.off = hidden
      if hidden.contains(layer) { layer = layers.first { !hidden.contains($0) } ?? "Neue Notizen" }
    }
  }
  func pin() {
    if tabs.contains(page.id) { tabs.removeAll { $0 == page.id } } else { tabs.append(page.id) }
  }
}
extension Sheet {
  func visible(_ t: Item) -> Bool { t.isTape || off?.contains(t.layerName) != true }
}
