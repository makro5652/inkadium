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
    for (i, u) in urls.enumerated() {
      if u.pathExtension.lowercased() == "pdf" {
        incoming.append(
          PendingPDF(
            url: u, pageID: page.id,
            point: CGPoint(x: p.x + CGFloat(i * 24), y: p.y + CGFloat(i * 24))))
        continue
      }
      do {
        try load(u, at: CGPoint(x: p.x + CGFloat(i * 28), y: p.y + CGFloat(i * 28)))
      } catch {
        self.error = u.lastPathComponent + " – " + error.localizedDescription
      }
    }
  }
  func load(_ u: URL, at p: CGPoint, pdf place: PDFPlace = .pages) throws {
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
        return
      }
      if place != .pages {
        try sheets(pdf, u, path, title, here: place == .here)
        return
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
          asset: fileName))
    }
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
    // The page as it is read, a rotated one lies on its side.
    let sizes = list.map { p -> CGSize in
      let s = p.bounds(for: .cropBox).size
      return p.rotation % 180 == 0 ? s : CGSize(width: s.height, height: s.width)
    }
    var s = page
    if !here {
      s = Sheet(book: page.book, name: title, grid: .plain, node: page.node)
      s.paper = sizes[0].width > sizes[0].height ? .landscape : .portrait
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
