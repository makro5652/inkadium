import AVFoundation
import SwiftUI
import PDFKit
import UniformTypeIdentifiers

extension Board {
  var middle: CGPoint {
    CGPoint(
      x: ((canvas?.bounds.midX ?? 400) - offset.x) / scale,
      y: ((canvas?.bounds.midY ?? 300) - offset.y) / scale)
  }
  func choose(_ type: UTType) {
    pickFiles([type], multiple: true) { [self] in receive($0, at: middle) }
  }
  func receive(_ urls: [URL], at p: CGPoint) {
    finishInline()
    var failed = [String]()
    defer { if !failed.isEmpty { error = failed.joined(separator: "\n") } }
    for (i, u) in urls.enumerated() {
      if u.pathExtension.lowercased() == "pdf" {
        incoming.append(
          PendingPDF(
            url: u, pageID: page.id,
            point: CGPoint(x: p.x + CGFloat(i * 24), y: p.y + CGFloat(i * 24)),
            sheets: PDFDocument(url: u)?.pageCount ?? 1))
        continue
      }
      let end = u.pathExtension.lowercased()
      if Self.asks(end) {
        incoming.append(
          PendingPDF(
            url: u, pageID: page.id, point: CGPoint(x: p.x + CGFloat(i * 28), y: p.y + CGFloat(i * 28)),
            tables: end == "xlsx" ? (try? TableFile.Book(u).names) ?? [] : []))
        continue
      }
      do {
        try load(u, at: CGPoint(x: p.x + CGFloat(i * 28), y: p.y + CGFloat(i * 28)))
      } catch {
        failed.append(u.lastPathComponent + " – " + error.localizedDescription)
      }
    }
  }
  // Returns the name of the new medium.
  @discardableResult func load(_ u: URL, at p: CGPoint, pdf place: PDFPlace = .onePage) throws -> String {
    let type = UTType(filenameExtension: u.pathExtension) ?? .data
    let fileName = UUID().uuidString + "." + u.pathExtension
    let path = assets.appendingPathComponent(fileName)
    let title = u.deletingPathExtension().lastPathComponent
    if type.conforms(to: .pdf) || u.pathExtension.lowercased() == "pdf" {
      guard let pdf = PDFDocument(url: u), !pdf.isLocked, pdf.pageCount > 0 else {
        throw CocoaError(.fileReadCorruptFile)
      }
      if place == .object {
        guard let first = pdf.page(at: 0) else { throw CocoaError(.fileReadCorruptFile) }
        let size = first.bounds(for: .cropBox).size
        guard min(size.width, size.height) > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let z = min(420 / size.width, 500 / size.height)
        let w = size.width * z
        let h = size.height * z
        try FileManager.default.copyItem(at: u, to: path)
        insert(
          Item(
            kind: .pdf, box: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h),
            value: title, asset: fileName, pdfCount: pdf.pageCount))
        return fileName
      }
      if place != .pages {
        try sheets(pdf, u, path, title, here: place == .here)
        return fileName
      }
      var batch = [Sheet]()
      for n in 0..<pdf.pageCount {
        guard let pg = pdf.page(at: n) else { throw CocoaError(.fileReadCorruptFile) }
        let size = pg.bounds(for: .cropBox).size
        let paper: Paper = size.width > size.height ? .landscape : .portrait
        let bg = Item(
          kind: .pdf, box: Self.fitted(size, CGRect(origin: .zero, size: paper.size)), asset: fileName,
          index: n + 1, locked: true)
        batch.append(
          Sheet(
            book: page.book, name: "\(title) · \(n+1)", paper: paper, grid: .plain, items: [bg],
            node: page.node, pdfText: pg.string))
      }
      try FileManager.default.copyItem(at: u, to: path)
      checkpoint()
      let start = lib.pages.count
      lib.pages += batch
      go(start)
      tool = .pen
      changed()
    } else if type.conforms(to: .audio)
      || ["wav", "mp3", "m4a", "aac", "aiff", "caf", "flac"].contains(u.pathExtension.lowercased())
    {
      _ = try AVAudioPlayer(contentsOf: u)
      try FileManager.default.copyItem(at: u, to: path)
      insert(
        Item(
          kind: .audio, box: CGRect(x: p.x - 145, y: p.y - 28, width: 290, height: 56),
          value: title, asset: fileName))
    } else if !type.conforms(to: .image) {
      let t = try attachment(u, at: p)
      insert(t)
      return t.asset
    } else {
      guard let image = NSImage(contentsOf: u), image.size.width > 0, image.size.height > 0 else {
        throw CocoaError(.fileReadUnsupportedScheme)
      }
      let z = min(1, 400 / image.size.width, 480 / image.size.height)
      let w = image.size.width * z
      let h = image.size.height * z
      try FileManager.default.copyItem(at: u, to: path)
      insert(
        Item(
          kind: .image, box: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h),
          value: title, asset: fileName))
    }
    return fileName
  }
  static func fitted(_ size: CGSize, _ r: CGRect) -> CGRect {
    let z = min(r.width / max(1, size.width), r.height / max(1, size.height))
    return CGRect(
      x: r.midX - size.width * z / 2, y: r.midY - size.height * z / 2, width: size.width * z,
      height: size.height * z)
  }

  // MARK: Several sheets on one page

  // The sheets of a distributed page belong to the teacher.
  var fixedSheets: Bool {
    readOnly || page.course.map { $0.correcting || (!$0.tag.staff && $0.tag.fixed) } ?? false
  }
  var canAddSheets: Bool { page.paper != .free && !fixedSheets }
  private func sheets(_ pdf: PDFDocument, _ from: URL, _ path: URL, _ title: String, here: Bool) throws {
    guard !here || canAddSheets else { throw SchoolError("Hier lassen sich keine Blätter hinzufügen.") }
    let list = (0..<pdf.pageCount).compactMap { pdf.page(at: $0) }
    guard list.count == pdf.pageCount else { throw CocoaError(.fileReadCorruptFile) }
    let sizes = list.map(\.readSize)
    var s = page
    if !here {
      s = Sheet(book: page.book, name: title, grid: .plain, node: page.node)
      // All sheets of a page lie the same way, as most of the file does.
      let wide = sizes.filter { $0.width > $0.height }.count
      let tie = wide * 2 == sizes.count && sizes[0].width > sizes[0].height
      s.paper = wide * 2 > sizes.count || tie ? .landscape : .portrait
    }
    // An empty last sheet gets used.
    let last = s.rect(s.count - 1)
    let first = s.items.contains { $0.bounds.intersects(last) } ? s.count : s.count - 1
    s.count = first + list.count
    s.items += sizes.enumerated().map { n, size in
      Item(
        kind: .pdf, box: Self.fitted(size, s.rect(first + n)), asset: path.lastPathComponent, index: n + 1,
        locked: true)
    }
    if s.layers != nil { s.startLayers(layer) }
    let text = ([s.pdfText ?? ""] + list.map { $0.string ?? "" }).filter { !$0.isEmpty }
    s.pdfText = text.isEmpty ? nil : text.joined(separator: "\n")
    try FileManager.default.copyItem(at: from, to: path)
    if here {
      edit { $0 = s }
      show(first)
    } else {
      add(s)
    }
    tool = .pen
  }
  func show(_ sheet: Int) {
    offset.y = max(50, (canvas?.coveredTop ?? 0) + 18) - page.rect(sheet).minY * scale
  }
  func addSheet() {
    finishInline()
    guard canAddSheets else { return }
    edit { $0.count += 1 }
    show(page.count - 1)
  }
  // Takes out the sheet in the middle of the view with everything on it. The others move up.
  func removeSheet() {
    finishInline()
    guard canAddSheets, page.count > 1 else { return }
    let i = page.index(at: middle.y)
    let sheet = page.rect(i)
    selection = []
    let old = page
    edit { s in
      s.items.removeAll { old.index(at: $0.bounds.midY) == i }
      for k in s.items.indices where s.items[k].bounds.midY >= sheet.maxY {
        s.items[k].box.origin.y -= sheet.height
      }
      s.count -= 1
    }
    show(min(i, page.count - 1))
    notice = "Blatt \(i + 1) entfernt"
  }
  func setPaper(_ paper: Paper) {
    finishInline()
    let fixed = fixedSheets
    edit { s in
      if paper != .free, !fixed, s.spread(paper) { return }
      let old = s
      s.paper = paper
      if paper == .free {
        s.sheets = nil
      } else if old.paper == .free {
        // Everything written on the endless page stays visible.
        let low = old.extent.isNull ? 0 : old.extent.maxY - 1
        s.count = fixed ? 1 : min(100, max(1, Int(ceil(low / paper.size.height))))
      } else {
        for k in s.items.indices {
          let i = old.index(at: s.items[k].bounds.midY)
          s.items[k].box.origin.y += CGFloat(i) * (paper.size.height - old.paper.size.height)
        }
      }
    }
    standardView()
  }
  func paste() {
    if pasteItems() { return }
    #if !os(macOS)
      let copied = UIPasteboard.general.itemProviders.filter {
        $0.suggestedName != nil && !$0.hasItemConformingToTypeIdentifier(UTType.image.identifier) && !$0.canLoadObject(ofClass: NSURL.self)
      }
      if !copied.isEmpty { return Dropped.load(copied) { [self] in receive($0, at: middle) } }
    #endif
    let pb = NSPasteboard.general
    if let files = pb.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty
    {
      receive(files, at: middle)
    } else if let data = pb.data(forType: .png) ?? pb.data(forType: .tiff) {
      let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString + (pb.data(forType: .png) != nil ? ".png" : ".tiff"))
      do {
        try data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try load(tmp, at: middle)
      } catch { self.error = error.localizedDescription }
    } else if let text = pb.string(forType: .string), let id = NodeLink.target(text) {
      insertLink(id)
    } else if let text = pb.string(forType: .string) {
      var item = Item(kind: .text, box: CGRect(origin: middle, size: .zero), value: text)
      item.ink.width = fontSize
      item.box.size = (text as NSString).size(withAttributes: [
        .font: NSFont.systemFont(ofSize: fontSize)
      ])
      insert(item)
    }
  }
  func link() {
    finishInline()
    pick = .link
  }
  func webLink() {
    prompt("Link oder YouTube-Adresse", "https://") { [self] str in
      guard let url = URL(string: str), ["https", "http"].contains(url.scheme?.lowercased()),
        url.host != nil
      else {
        error = "Bitte eine vollständige Webadresse eingeben."
        return
      }
      insert(
        Item(
          kind: .link, box: CGRect(x: middle.x - 165, y: middle.y - 28, width: 330, height: 56),
          value: str))
    }
  }
}

// Worksheets printed on an endless page, as they come from OneNote: one A4 sheet for each, below each other.
extension Sheet {
  var printouts: [Item] {
    items.filter {
      let s = $0.bounds.size, short = min(s.width, s.height)
      return $0.locked && ($0.kind == .image || $0.kind == .pdf) && short > 300
        && (1.3...1.5).contains(max(s.width, s.height) / short)
    }
  }
  private struct Part {
    var members: [Int], frame: CGRect, printed = false
    mutating func add(_ more: [Int], _ box: CGRect) {
      members += more
      frame = frame.union(box)
    }
  }
  private typealias Plan = [(part: Part, scale: CGFloat, count: Int)]
  // What was written on or beside a printout stays there. Only if both are too large for the sheet they shrink together.
  // False if there is nothing to spread. Without "wanted" the paper is chosen so that little has to shrink.
  mutating func spread(_ wanted: Paper? = nil) -> Bool {
    guard paper == .free else { return false }
    // Each column is a document of its own, so one column follows the other.
    var columns = [[Item]]()
    for p in printouts.sorted(by: { $0.bounds.minX < $1.bounds.minX }) {
      if let first = columns.last?.first, p.bounds.minX < first.bounds.midX { columns[columns.count - 1].append(p) } else { columns.append([p]) }
    }
    let prints = columns.flatMap { $0.sorted { $0.bounds.minY < $1.bounds.minY } }
    guard !prints.isEmpty else { return false }
    let frames = prints.map(\.bounds)
    let spots = prints.map { p in items.firstIndex { $0.id == p.id }! }
    var parts = zip(spots, frames).map { Part(members: [$0], frame: $1, printed: true) }
    var loose = [Int: Part]()  // Behind which printout, -1: above the first.
    for (members, box) in pieces(Set(spots), frames) {
      let shared = frames.map { f -> CGFloat in
        let r = f.intersection(box)
        return r.isNull ? 0 : r.width * r.height
      }
      func gap(_ i: Int) -> CGFloat { max(frames[i].minX - box.midX, box.midX - frames[i].maxX, 0) }
      let level = frames.indices.filter { frames[$0].minY <= box.midY && box.midY <= frames[$0].maxY }
      let most = frames.indices.max { shared[$0] < shared[$1] }!
      if let i = shared[most] > 0 ? most : level.min(by: { gap($0) < gap($1) }) {
        parts[i].add(members, box)
      } else {
        // The closest printout above, in the same column if there is one.
        let above = frames.indices.filter { frames[$0].maxY < box.midY }
          .min { (gap($0), -frames[$0].maxY) < (gap($1), -frames[$1].maxY) }
        loose[above ?? -1, default: Part(members: [], frame: .null)].add(members, box)
      }
    }
    let wide = frames.filter { $0.width > $0.height }.count * 2 > frames.count
    var chosen: Paper = wanted ?? (wide ? .landscape : .portrait)
    var plan = Self.plan(parts, loose, chosen.size)
    if wanted == nil {
      let other: Paper = chosen == .portrait ? .landscape : .portrait
      let turned = Self.plan(parts, loose, other.size)
      func lost(_ p: Plan) -> CGFloat { p.reduce(0) { $0 + 1 - $1.scale } / CGFloat(p.count) }
      if lost(turned) + 0.05 < lost(plan) { (plan, chosen) = (turned, other) }
    }
    let total = plan.reduce(0) { $0 + $1.count }
    guard total <= 100 else { return false }
    let size = chosen.size
    var at = 0
    for (n, step) in plan.enumerated() {
      let f = step.part.frame, z = step.scale, w = f.width * z, h = f.height * z
      // The first sheet keeps its heading where it is.
      let x = z < 1 ? (size.width - w) / 2 : min(max(0, f.minX), size.width - w)
      let y = n == 0 && z == 1 && f.minY >= 0 && f.maxY <= size.height
        ? f.minY : max(0, min(36, (size.height * CGFloat(step.count) - h) / 2))
      for i in step.part.members {
        if z != 1 { items[i] = items[i].around(.zero, factor: z) }
        items[i].box.origin.x += x - f.minX * z
        items[i].box.origin.y += y - f.minY * z + CGFloat(at) * size.height
      }
      at += step.count
    }
    paper = chosen
    count = total
    return true
  }
  private static func plan(_ parts: [Part], _ loose: [Int: Part], _ size: CGSize) -> Plan {
    let edge: CGFloat = 18
    var list = parts, own = [Int: Part]()
    for (i, more) in loose {
      let k = max(0, i)
      if list[k].frame.union(more.frame).height <= size.height - edge { list[k].add(more.members, more.frame) } else { own[i] = more }
    }
    var result = Plan()
    func add(_ p: Part) {
      let f = p.frame
      let across = f.width <= size.width ? 1 : (size.width - 2 * edge) / f.width
      guard !p.printed else {
        return result.append((p, min(across, f.height <= size.height ? 1 : (size.height - 2 * edge) / f.height), 1))
      }
      // Writing without a printout may run on over several sheets.
      result.append((p, across, max(1, Int(ceil((f.height * across + 2 * edge) / size.height)))))
    }
    if let head = own[-1] { add(head) }
    for i in list.indices {
      add(list[i])
      if let more = own[i] { add(more) }
    }
    return result
  }
  // Groups, and strokes that touch, stay together unless that would tie several printouts to each other.
  private func pieces(_ without: Set<Int>, _ frames: [CGRect]) -> [(members: [Int], box: CGRect)] {
    let list = items.indices.filter { !without.contains($0) }
    let boxes = list.map { items[$0].bounds.insetBy(dx: -3, dy: -3) }
    let sorted = list.indices.sorted { boxes[$0].minY < boxes[$1].minY }
    func gather(_ touching: Bool) -> [(members: [Int], box: CGRect)] {
      var root = Array(list.indices), groups = [UUID: Int]()
      func find(_ i: Int) -> Int {
        var i = i
        while root[i] != i { i = root[i] }
        return i
      }
      func join(_ a: Int, _ b: Int) {
        let (a, b) = (find(a), find(b))
        root[max(a, b)] = min(a, b)
      }
      for a in list.indices {
        guard let g = items[list[a]].group else { continue }
        if let b = groups[g] { join(a, b) } else { groups[g] = a }
      }
      if touching {
        for (k, a) in sorted.enumerated() {
          for b in sorted[(k + 1)...] {
            if boxes[b].minY > boxes[a].maxY { break }
            if boxes[a].intersects(boxes[b]) { join(a, b) }
          }
        }
      }
      return Dictionary(grouping: list.indices, by: find).sorted { $0.key < $1.key }.map { _, m in
        (m.map { list[$0] }, m.reduce(CGRect.null) { $0.union(items[list[$1]].bounds) })
      }
    }
    let single = gather(false)
    return gather(true).flatMap { piece -> [(members: [Int], box: CGRect)] in
      if piece.box.height <= 600 && frames.filter({ $0.intersects(piece.box) }).count < 2 { return [piece] }
      let inside = Set(piece.members)
      return single.filter { inside.contains($0.members[0]) }
    }
  }
}
