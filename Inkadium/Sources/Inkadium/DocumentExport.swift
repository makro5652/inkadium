import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// Writes pages for other programs. What the PDF leaves out (private objects, hidden layers, everything outside of
// the print frames) is left out here too, and pictures are made by the PDF export itself.
enum Exporter {
  enum Format: String, CaseIterable, Identifiable {
    case pdf = "PDF", word = "Word", markdown = "Markdown mit Bildern", text = "Text", png = "Bilder (PNG)"
    case excel = "Tabellen für Excel", csv = "Tabellen als CSV", files = "Anhänge"
    var id: String { rawValue }
    var note: String {
      switch self {
      case .pdf: return "Sieht überall gleich aus, auch beim Drucken."
      case .word: return "Texte und Tabellen bleiben bearbeitbar. Zeichnungen und PDF-Seiten werden zu Bildern. Text, der auf einem Bild steht, gehört zum Bild."
      case .markdown: return "Ein Ordner mit einer Textdatei und den Bildern dazu."
      case .text: return "Nur die Wörter, ohne Zeichnungen und Gestaltung."
      case .png: return "Ein Bild für jedes Blatt."
      case .excel: return "Eine Datei, jede Tabelle auf einem eigenen Blatt."
      case .csv: return "Eine Datei je Tabelle. Texte, die Excel für Formeln halten würde, bekommen ein ' davor."
      case .files: return "Die angehängten Dateien mit ihren Namen."
      }
    }
  }
  enum Part {
    case text(NSAttributedString, shade: String?), table(CellGrid), picture(Data, CGSize, String), link(String, String), file(String)
  }

  // MARK: Content

  static func items(_ s: Sheet) -> [Item] {
    let areas = Board.printRects(s)
    let covers = s.items.filter { $0.isTape && !$0.hidden }.map(\.bounds)
    return s.items.filter { t in
      (t.isTape || !covers.contains { $0.intersects(t.bounds) }) &&
      s.visible(t) && s.style(t.layerName)?.opacity != 0 && !t.hidden && t.kind != .frame && t.asset != Board.linkMark && areas.contains { $0.intersects(t.bounds) }
    }
  }
  // False if a frame or the layer below cuts something off. The words alone would give it away.
  private static func whole(_ s: Sheet, _ t: Item) -> Bool {
    s.base(of: t.layerName) == nil && (!s.items.contains { s.visible($0) && $0.kind == .frame && !$0.hidden }
      || Board.printRects(s).contains { $0.insetBy(dx: -1, dy: -1).contains(t.bounds) })
  }
  private static func overlap(_ a: CGRect, _ b: CGRect) -> Double {
    let r = a.intersection(b)
    return r.isNull ? 0 : r.width * r.height / max(1, a.width * a.height)
  }
  // From top to bottom. Drawn things that lie beside each other become one picture.
  static func parts(_ s: Sheet, _ assets: URL) throws -> [Part] {
    let all = items(s), backs = all.filter { $0.kind == .image || $0.kind == .pdf }.map(\.bounds)
    // The card of a sticky note becomes the colour behind its text.
    var shades = [UUID: String]()
    for t in all where t.kind == .text { if let g = t.group, let c = all.first(where: { $0.group == g && $0.kind == .rect && $0.fill != nil }) { shades[g] = c.fill } }
    func drawn(_ t: Item) -> Bool {
      ![.text, .table, .link, .audio, .file].contains(t.kind) || t.formula == true
        || [.text, .table].contains(t.kind) && (!whole(s, t) || backs.contains { overlap(t.bounds, $0) > 0.5 })
    }
    var out = [(y: CGFloat, x: CGFloat, part: Part)]()
    var bands = [(sheet: Int, box: CGRect, items: [Item])]()
    for t in all.filter(drawn).sorted(by: { $0.bounds.minY < $1.bounds.minY }) {
      if t.kind == .rect, t.fill != nil, t.group.map({ shades[$0] != nil }) == true { continue }
      let (b, n) = (t.bounds, s.paper == .free ? 0 : s.index(at: t.bounds.midY))
      if let k = bands.lastIndex(where: { $0.sheet == n && b.minY < $0.box.maxY + 10 && b.maxY > $0.box.minY - 10 }) {
        bands[k].box = bands[k].box.union(b)
        bands[k].items.append(t)
      } else {
        bands.append((n, b, [t]))
      }
    }
    let areas = Board.printRects(s)
    let framed = s.items.contains { s.visible($0) && $0.kind == .frame && !$0.hidden }
    for band in bands {
      var box = band.box.insetBy(dx: -4, dy: -4)
      if framed || s.paper != .free { box = areas.map { $0.intersection(box) }.filter { !$0.isNull }.reduce(.null) { $0.union($1) } }
      guard !box.isNull, box.width >= 1, box.height >= 1 else { continue }
      // In the order of the page, so that nothing covers what it did not cover before.
      let ids = Set(band.items.map(\.id)), list = s.items.filter { ids.contains($0.id) }
      let words = list.filter { [.image, .text].contains($0.kind) && whole(s, $0) }.map(\.value).filter { !$0.isEmpty }.joined(separator: ", ")
      out.append((box.minY, box.minX, .picture(try picture(s, list, box, assets), box.size, words.isEmpty ? "Zeichnung" : String(words.prefix(300)))))
    }
    for t in all where !drawn(t) {
      let part: Part
      switch t.kind {
      case .text:
        if t.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
        part = .text(t.styled, shade: t.group.flatMap { shades[$0] })
      case .table: part = .table(t.cells ?? CellGrid(t))
      case .link: part = .link(t.label ?? t.value, t.value)
      default: part = .file(t.kind == .audio ? "Audio: " + t.value : "Anhang: " + Attachment.name(t))
      }
      out.append((t.bounds.minY, t.bounds.minX, part))
    }
    return out.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.map(\.part)
  }
  private static func picture(_ s: Sheet, _ list: [Item], _ box: CGRect, _ assets: URL) throws -> Data {
    var one = s
    one.tint = nil
    var frame = Item(kind: .frame, box: box)
    frame.layer = list.first?.layer  // That one is visible.
    one.items = list + [frame]
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try Board.writePDF(tmp, [one], assets, grid: false)
    guard let doc = PDFDocument(url: tmp), let page = doc.page(at: 0) else { throw CocoaError(.fileReadCorruptFile) }
    // The export centres the frame on a sheet of paper.
    let paper = page.bounds(for: .mediaBox).size, z = min(paper.width / box.width, paper.height / box.height)
    let part = CGRect(x: (paper.width - box.width * z) / 2, y: (paper.height - box.height * z) / 2, width: box.width * z, height: box.height * z)
    return try withExtendedLifetime(doc) { try png(page, part, scale: min(3, 3000 / max(box.width, box.height)) / z) }
  }
  static func png(_ page: PDFPage, _ part: CGRect, scale: CGFloat) throws -> Data {
    let (w, h) = (max(1, Int((part.width * scale).rounded())), max(1, Int((part.height * scale).rounded())))
    let out = NSMutableData()
    guard let ref = page.pageRef,
      let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.scaleBy(x: scale, y: scale)
    c.translateBy(x: -part.minX, y: -part.minY)
    c.drawPDFPage(ref)
    guard let image = c.makeImage(), let d = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(d, image, nil)
    guard CGImageDestinationFinalize(d) else { throw CocoaError(.fileWriteUnknown) }
    return out as Data
  }

  // MARK: Paragraphs

  private static func paragraphs(_ a: NSAttributedString) -> [NSAttributedString] {
    let body = a.string as NSString
    var (out, at) = ([NSAttributedString](), 0)
    while at < body.length {
      var (start, end, content) = (0, 0, 0)
      body.getParagraphStart(&start, end: &end, contentsEnd: &content, for: NSRange(location: at, length: 0))
      out.append(a.attributedSubstring(from: NSRange(location: start, length: content - start)))
      at = end
    }
    return out
  }
  // The styles of the text bar, seen by their size.
  private static func level(_ p: NSAttributedString) -> Int? {
    guard p.length > 0, let f = p.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, NSFontManager.shared.traits(of: f).contains(.boldFontMask) else { return nil }
    return [36: 1, 28: 1, 22: 2, 18: 3][Int(f.pointSize.rounded())]
  }
  private static func runs(_ p: NSAttributedString, _ f: (String, [NSAttributedString.Key: Any]) -> Void) {
    p.enumerateAttributes(in: NSRange(location: 0, length: p.length)) { a, r, _ in
      f((p.string as NSString).substring(with: r).replacingOccurrences(of: "\u{FFFC}", with: ""), a)
    }
  }
  private static func on(_ a: [NSAttributedString.Key: Any], _ key: NSAttributedString.Key) -> Int { (a[key] as? NSNumber)?.intValue ?? 0 }
  private static func heading(_ s: Sheet) -> String? { s.items.contains { $0.role == Heading.title && !$0.value.isEmpty } ? nil : s.name }

  // MARK: Markdown and text

  static func escape(_ s: String) -> String {
    s.replacingOccurrences(of: #"([\\`*_\[\]<])"#, with: #"\\$1"#, options: .regularExpression)
  }
  static func markdown(_ pages: [Sheet], _ assets: URL, picture: (Data) throws -> String) throws -> String {
    var blocks = [String]()
    for s in pages {
      if let h = heading(s) { blocks.append("# " + escape(h)) }
      for part in try parts(s, assets) {
        switch part {
        case .picture(let d, _, let words): blocks.append("![\(escape(words.components(separatedBy: .newlines).joined(separator: " ")))](\(try picture(d)))")
        case .link(let title, let target): blocks.append(TextRules.link(target) == nil ? escape(title) : "[\(escape(title))](<\(target)>)")
        case .file(let name): blocks.append("*" + escape(name) + "*")
        case .table(let g):
          func row(_ r: [Cell]) -> String {
            "| " + r.map { escape($0.value).replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: "<br>") }.joined(separator: " | ") + " |"
          }
          blocks.append(([row(g.data[0]), "|" + String(repeating: " --- |", count: g.cols)] + g.data.dropFirst().map(row)).joined(separator: "\n"))
        case .text(let a, _):
          var list = [String]()
          func close() { if !list.isEmpty { blocks.append(list.joined(separator: "\n")); list = [] } }
          for p in paragraphs(a) {
            let mark = (p.string as NSString).range(of: Lists.pattern, options: .regularExpression)
            let marked = mark.location != NSNotFound
            let (rest, top) = (marked ? p.attributedSubstring(from: NSRange(location: mark.length, length: p.length - mark.length)) : p, level(p))
            var line = ""
            runs(rest) { text, a in
              var (body, pre, post) = (text, "", "")
              // Marks must touch the words.
              while let c = body.first, c.isWhitespace { pre.append(body.removeFirst()) }
              while let c = body.last, c.isWhitespace { post = String(body.removeLast()) + post }
              if !body.isEmpty {
                let traits = NSFontManager.shared.traits(of: a[.font] as? NSFont ?? .systemFont(ofSize: 17))
                body = escape(body)
                if on(a, .strikethroughStyle) != 0 { body = "~~" + body + "~~" }
                if traits.contains(.italicFontMask) { body = "*" + body + "*" }
                if traits.contains(.boldFontMask), top == nil { body = "**" + body + "**" }
                if let u = TextRules.url(a[.link]), TextRules.allowed(u) { body = "[\(body)](<\(u.absoluteString)>)" }
              }
              line += pre + body + post
            }
            if marked {
              let m = (p.string as NSString).substring(with: mark), indent = m.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
              let sign = m.trimmingCharacters(in: .whitespaces)
              list.append(String(repeating: " ", count: indent) + (["•": "- ", "☐": "- [ ] ", "☑": "- [x] "][sign] ?? sign + " ") + line)
            } else {
              close()
              if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
              // A line that only looks like a heading, a list or a quotation.
              if top == nil { line = line.replacingOccurrences(of: #"^(\s*)([#>+-]|\d+(?=[.)]\s))"#, with: #"$1\\$2"#, options: .regularExpression).replacingOccurrences(of: #"^(\s*)\\(\d+)([.)])"#, with: #"$1$2\\$3"#, options: .regularExpression) }
              blocks.append((top.map { String(repeating: "#", count: $0) + " " } ?? "") + line)
            }
          }
          close()
        }
      }
    }
    return blocks.joined(separator: "\n\n") + "\n"
  }
  static func text(_ pages: [Sheet], _ assets: URL) -> String {
    pages.map { s in
      let list = items(s).filter { whole(s, $0) }.sorted { ($0.bounds.minY, $0.bounds.minX) < ($1.bounds.minY, $1.bounds.minX) }.compactMap { t -> String? in
        switch t.kind {
        case .text, .link: return t.kind == .link && t.label != nil ? t.label : t.value
        case .table: return (t.cells ?? CellGrid(t)).data.map { $0.map { $0.value.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\t") }.joined(separator: "\n")
        case .file: return "Anhang: " + Attachment.name(t)
        default: return nil
        }
      }
      return ((heading(s).map { [$0] } ?? []) + list).joined(separator: "\n\n")
    }.joined(separator: "\n\n\n") + "\n"
  }

  // MARK: Word

  // Characters XML does not know would make the whole file unreadable.
  static func xml(_ s: String) -> String {
    String(String.UnicodeScalarView(s.unicodeScalars.filter { ($0.value >= 32 && $0.value < 0xFFFE) || $0.value > 0xFFFF || $0 == "\t" || $0 == "\n" }))
      .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
  }
  private static let head = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
  private static let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  private static func relations(_ list: [(id: String, type: String, target: String, out: Bool)]) -> Data {
    Data((head + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#
      + list.map { #"<Relationship Id="\#($0.id)" Type="\#(office)/\#($0.type)" Target="\#(xml($0.target))"\#($0.out ? #" TargetMode="External""# : "")/>"# }.joined()
      + "</Relationships>").utf8)
  }
  static func word(_ pages: [Sheet], _ assets: URL) throws -> Data {
    var (body, media, links) = ("", [(name: String, data: Data)](), [(id: String, type: String, target: String, out: Bool)]())
    let wide = !pages.isEmpty && pages.allSatisfy { $0.paper == .landscape }
    let paper = wide ? Paper.landscape.size : a4, room = CGSize(width: paper.width - 114, height: paper.height - 130)
    func run(_ text: String, _ a: [NSAttributedString.Key: Any], in cell: CellStyle? = nil) -> String {
      let f = a[.font] as? NSFont ?? .systemFont(ofSize: 17), traits = NSFontManager.shared.traits(of: f), family: String? = f.familyName
      var p = ""
      if !f.fontName.hasPrefix("."), let family { p += #"<w:rFonts w:ascii="\#(xml(family))" w:hAnsi="\#(xml(family))" w:cs="\#(xml(family))"/>"# }
      if traits.contains(.boldFontMask) { p += "<w:b/>" }
      if traits.contains(.italicFontMask) { p += "<w:i/>" }
      if on(a, .strikethroughStyle) != 0 { p += "<w:strike/>" }
      let color = (a[.foregroundColor] as? NSColor)?.hex ?? "000000"
      if color != "000000" { p += #"<w:color w:val="\#(color)"/>"# }
      p += #"<w:sz w:val="\#(Int((f.pointSize * 2).rounded()))"/>"#
      if on(a, .underlineStyle) != 0 || a[.link] != nil { p += #"<w:u w:val="single"/>"# }
      if on(a, .superscript) != 0 { p += #"<w:vertAlign w:val="\#(on(a, .superscript) > 0 ? "superscript" : "subscript")"/>"# }
      let words = text.components(separatedBy: "\u{2028}").map { line in
        line.components(separatedBy: "\t").map { #"<w:t xml:space="preserve">\#(xml($0))</w:t>"# }.joined(separator: "<w:tab/>")
      }.joined(separator: "<w:br/>")
      let r = "<w:r><w:rPr>\(p)</w:rPr>\(words)</w:r>"
      guard let u = TextRules.url(a[.link]), ["http", "https", "mailto"].contains(u.scheme?.lowercased()) else { return r }
      links.append(("l\(links.count)", "hyperlink", u.absoluteString, true))
      return #"<w:hyperlink r:id="\#(links.last!.id)">\#(r)</w:hyperlink>"#
    }
    func paragraph(_ runs: String, _ properties: String = "") { body += "<w:p>" + (properties.isEmpty ? "" : "<w:pPr>\(properties)</w:pPr>") + runs + "</w:p>" }
    func flow(_ a: NSAttributedString, _ shade: String?) {
      for p in paragraphs(a) {
        var line = ""
        runs(p) { line += run($0, $1) }
        let style = p.length > 0 ? p.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle : nil
        var q = level(p).map { #"<w:pStyle w:val="Heading\#($0)"/>"# } ?? ""
        if let shade { q += #"<w:shd w:val="clear" w:color="auto" w:fill="\#(shade)"/>"# }
        if let s = style, s.headIndent > 0 || s.firstLineHeadIndent > 0 {
          let (left, first) = (Int(s.headIndent * 20), Int((s.firstLineHeadIndent - s.headIndent) * 20))
          q += #"<w:ind w:left="\#(left)" \#(first < 0 ? "w:hanging" : "w:firstLine")="\#(abs(first))"/>"#
        }
        let side = [NSTextAlignment.center: "center", .right: "right", .justified: "both"][style?.alignment ?? .left]
        if let side { q += #"<w:jc w:val="\#(side)"/>"# }
        paragraph(line, q)
      }
    }
    for (n, s) in pages.enumerated() {
      if n > 0 { paragraph(#"<w:r><w:br w:type="page"/></w:r>"#) }
      if let h = heading(s) { paragraph(run(h, [.font: TextFile.font(1)]), #"<w:pStyle w:val="Heading1"/>"#) }
      for part in try parts(s, assets) {
        switch part {
        case .text(let a, let shade): flow(a, shade)
        case .link(let title, let target): paragraph(run(title, TextRules.link(target).map { [.link: $0] } ?? [:]))
        case .file(let name): paragraph(run(name, [:]))
        case .picture(let d, let size, let words):
          let z = min(1, room.width / size.width, room.height / size.height), k = media.count + 1
          let box = #"cx="\#(Int(size.width * z * 12700))" cy="\#(Int(size.height * z * 12700))""#
          media.append(("word/media/bild\(k).png", d))
          links.append(("b\(k)", "image", "media/bild\(k).png", false))
          paragraph(#"<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent \#(box)/><wp:docPr id="\#(k)" name="Bild \#(k)" descr="\#(xml(words.replacingOccurrences(of: "\n", with: " ")))"/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="\#(k)" name="Bild \#(k)"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="b\#(k)"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext \#(box)/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>"#)
        case .table(let g):
          let z = min(1, room.width / max(1, g.widths.reduce(0, +))), widths = g.widths.map { Int($0 * z * 20) }
          let line = ["top", "left", "bottom", "right", "insideH", "insideV"].map { #"<w:\#($0) w:val="single" w:sz="4" w:space="0" w:color="86ABAC"/>"# }.joined()
          body += #"<w:tbl><w:tblPr><w:tblW w:w="\#(widths.reduce(0, +))" w:type="dxa"/><w:tblBorders>\#(line)</w:tblBorders><w:tblLayout w:type="fixed"/></w:tblPr><w:tblGrid>"# + widths.map { #"<w:gridCol w:w="\#($0)"/>"# }.joined() + "</w:tblGrid>"
          for row in g.data {
            body += "<w:tr>"
            for (j, cell) in row.enumerated() {
              body += #"<w:tc><w:tcPr><w:tcW w:w="\#(widths[j])" w:type="dxa"/><w:shd w:val="clear" w:color="auto" w:fill="\#(cell.style.bg)"/></w:tcPr>"#
              for t in cell.value.components(separatedBy: "\n") { paragraph(run(t, cell.style.attrs), cell.style.align == 0 ? "" : #"<w:jc w:val="\#(cell.style.align == 1 ? "center" : "right")"/>"#) }
              body += "</w:tc>"
            }
            body += "</w:tr>"
          }
          body += "</w:tbl>"
          paragraph("")  // Word joins tables that touch.
        }
      }
    }
    let size = #"<w:pgSz w:w="\#(Int(paper.width * 20))" w:h="\#(Int(paper.height * 20))"\#(wide ? #" w:orient="landscape""# : "")/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="709" w:footer="709" w:gutter="0"/>"#
    let document = head + #"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="\#(office)" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>\#(body)<w:sectPr>\#(size)</w:sectPr></w:body></w:document>"#
    let styles = head + #"<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:sz w:val="34"/><w:lang w:val="de-DE"/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>"#
      + (1...3).map { #"<w:style w:type="paragraph" w:styleId="Heading\#($0)"><w:name w:val="heading \#($0)"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="160" w:after="80"/><w:outlineLvl w:val="\#($0 - 1)"/></w:pPr></w:style>"# }.joined() + "</w:styles>"
    let main = "application/vnd.openxmlformats-officedocument.wordprocessingml."
    return Zip.pack([
      ("[Content_Types].xml", types([("/word/document.xml", main + "document.main+xml"), ("/word/styles.xml", main + "styles+xml")])),
      ("_rels/.rels", relations([("r1", "officeDocument", "word/document.xml", false)])),
      ("word/document.xml", Data(document.utf8)), ("word/styles.xml", Data(styles.utf8)),
      ("word/_rels/document.xml.rels", relations([("s1", "styles", "styles.xml", false)] + links)),
    ] + media)
  }
  private static func types(_ list: [(String, String)]) -> Data {
    Data((head + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>"#
      + list.map { #"<Override PartName="\#($0.0)" ContentType="\#($0.1)"/>"# }.joined() + "</Types>").utf8)
  }

  // MARK: Tables

  static func tables(_ pages: [Sheet]) -> [(name: String, grid: CellGrid)] {
    pages.flatMap { s -> [(name: String, grid: CellGrid)] in
      let list = items(s).filter { $0.kind == .table && whole(s, $0) }.sorted { ($0.bounds.minY, $0.bounds.minX) < ($1.bounds.minY, $1.bounds.minX) }
      return list.enumerated().map { (list.count > 1 ? "\(s.name) \($0 + 1)" : s.name, $1.cells ?? CellGrid($1)) }
    }
  }
  // Semicolons and the mark at the start are what a German Excel expects.
  static func csv(_ g: CellGrid) -> Data {
    Data(("\u{FEFF}" + g.data.map { row in
      row.map { c -> String in
        let v = TableFile.risky(c.value) ? "'" + c.value : c.value
        return v.contains { ";\"\n\r\t".contains($0) } ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
      }.joined(separator: ";")
    }.joined(separator: "\r\n") + "\r\n").utf8)
  }
  // Texts are written as texts, so nothing turns into a formula.
  static func excel(_ list: [(name: String, grid: CellGrid)]) -> Data {
    var names = [String]()
    for t in list {
      var base = t.name
      for c in ["\\", "/", "?", "*", "[", "]", ":"] { base = base.replacingOccurrences(of: c, with: "-") }
      base = base.trimmingCharacters(in: CharacterSet(charactersIn: "' "))
      if base.isEmpty { base = "Tabelle" }
      // At most 31 characters, counted as Excel does.
      func cut(_ s: String, _ n: Int) -> String { var s = s; while s.utf16.count > n { s.removeLast() }; return s }
      var (name, n) = (cut(base, 31), 2)
      while names.contains(where: { $0.lowercased() == name.lowercased() }) { name = cut(base, 27) + " \(n)"; n += 1 }
      names.append(name)
    }
    let space = "http://schemas.openxmlformats.org/spreadsheetml/2006/main", main = "application/vnd.openxmlformats-officedocument.spreadsheetml."
    func column(_ j: Int) -> String { (j >= 26 ? column(j / 26 - 1) : "") + String(UnicodeScalar(UInt8(65 + j % 26))) }
    let sheets = list.map { t -> Data in
      let widths = t.grid.widths.enumerated().map { #"<col min="\#($0 + 1)" max="\#($0 + 1)" width="\#(String(format: "%.1f", $1 / 6.5))" customWidth="1"/>"# }.joined()
      let rows = t.grid.data.enumerated().map { i, row in
        #"<row r="\#(i + 1)">"# + row.enumerated().map { j, c in
          let at = #"r="\#(column(j))\#(i + 1)" s="\#(c.style.bold ? 1 : 0)""#
          if let x = TableFile.number(c.value) { return "<c \(at)><v>\(x)</v></c>" }
          return #"<c \#(at) t="inlineStr"><is><t xml:space="preserve">\#(xml(String(c.value.prefix(32_000))))</t></is></c>"#
        }.joined() + "</row>"
      }.joined()
      return Data((head + #"<worksheet xmlns="\#(space)"><cols>\#(widths)</cols><sheetData>\#(rows)</sheetData></worksheet>"#).utf8)
    }
    let book = names.enumerated().map { #"<sheet name="\#(xml($1))" sheetId="\#($0 + 1)" r:id="r\#($0 + 1)"/>"# }.joined()
    let wrap = #"applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>"#
    let styles = #"<styleSheet xmlns="\#(space)"><fonts count="2"><font><sz val="11"/><name val="Arial"/></font><font><b/><sz val="11"/><name val="Arial"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="2"><xf fontId="0" \#(wrap)<xf fontId="1" applyFont="1" \#(wrap)</cellXfs></styleSheet>"#
    return Zip.pack([
      ("[Content_Types].xml", types([("/xl/workbook.xml", main + "sheet.main+xml"), ("/xl/styles.xml", main + "styles+xml")] + names.indices.map { ("/xl/worksheets/sheet\($0 + 1).xml", main + "worksheet+xml") })),
      ("_rels/.rels", relations([("r1", "officeDocument", "xl/workbook.xml", false)])),
      ("xl/workbook.xml", Data((head + #"<workbook xmlns="\#(space)" xmlns:r="\#(office)"><sheets>\#(book)</sheets></workbook>"#).utf8)),
      ("xl/_rels/workbook.xml.rels", relations(names.indices.map { ("r\($0 + 1)", "worksheet", "worksheets/sheet\($0 + 1).xml", false) } + [("s", "styles", "styles.xml", false)])),
      ("xl/styles.xml", Data((head + styles).utf8)),
    ] + sheets.enumerated().map { ("xl/worksheets/sheet\($0 + 1).xml", $1) })
  }

  // MARK: Files

  // A file, or a folder if there are several. Lies in a folder of its own until it is put in place.
  static func write(_ format: Format, _ pages: [Sheet], _ name: String, _ assets: URL) throws -> (url: URL, folder: Bool, missing: [String]) {
    let fm = FileManager.default
    let box = fm.temporaryDirectory.appendingPathComponent("Export-" + UUID().uuidString)
    let folder = box.appendingPathComponent(Attachment.safeName(name))
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    var (taken, missing) = (Set<String>(), [String]())
    func free(_ raw: String) -> URL {
      let safe = Attachment.safeName(raw) as NSString, end = safe.pathExtension
      var (name, n) = (safe as String, 2)
      while !taken.insert(name.lowercased()).inserted { name = safe.deletingPathExtension + " \(n)" + (end.isEmpty ? "" : "." + end); n += 1 }
      return folder.appendingPathComponent(name)
    }
    do {
      switch format {
      case .pdf: break  // Goes its own way, links between pages need the library.
      case .word: try word(pages, assets).write(to: free(name + ".docx"))
      case .text: try Data(text(pages, assets).utf8).write(to: free(name + ".txt"))
      case .markdown:
        var n = 0
        let out = try markdown(pages, assets) { data in
          if n == 0 { try fm.createDirectory(at: folder.appendingPathComponent("Bilder"), withIntermediateDirectories: true) }
          n += 1
          try data.write(to: folder.appendingPathComponent("Bilder/\(n).png"))
          return "Bilder/\(n).png"
        }
        try Data(out.utf8).write(to: free(name + ".md"))
      case .png:
        let tmp = box.appendingPathComponent("seiten.pdf")
        try Board.writePDF(tmp, pages, assets)
        guard let doc = PDFDocument(url: tmp) else { throw CocoaError(.fileWriteUnknown) }
        var n = 0
        for s in pages {
          for k in 0..<Board.printRects(s).count {
            try autoreleasepool {
              guard let p = doc.page(at: n) else { throw CocoaError(.fileWriteUnknown) }
              try png(p, p.bounds(for: .mediaBox), scale: 2.5).write(to: free(s.name + (k > 0 ? " Blatt \(k + 1)" : "") + ".png"))
            }
            n += 1
          }
        }
      case .excel: try excel(tables(pages)).write(to: free(name + ".xlsx"))
      case .csv: for t in tables(pages) { try csv(t.grid).write(to: free(t.name + ".csv")) }
      case .files:
        for s in pages {
          for t in items(s) where t.kind == .file {
            let from = assets.appendingPathComponent(t.asset)
            guard Backup.safe(t.asset), Attachment.Stamp(from) != nil else { missing.append(Attachment.name(t)); continue }
            let to = free(Attachment.name(t))
            try fm.copyItem(at: from, to: to)
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: to.path)
            if s.course != nil { Attachment.quarantine(to) }
          }
        }
      }
      let list = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      guard !list.isEmpty else { throw SchoolError(missing.isEmpty ? "Hier gibt es nichts zu exportieren." : "Die Anhänge sind auf diesem Gerät nicht vorhanden.") }
      let single = list.count == 1 && format != .markdown
      return (single ? list[0] : folder, !single, missing)
    } catch {
      try? fm.removeItem(at: box)
      throw error
    }
  }
}

extension Board {
  enum ExportRange: String, CaseIterable, Identifiable {
    case page = "Seite", section = "Abschnitt", book = "Heft"
    var id: String { rawValue }
  }
  func exportPages(_ range: ExportRange) -> [Sheet] {
    switch range {
    case .page: return [page]
    case .section: return page.node.map { outline.treePages($0).map { lib.pages[$0] } } ?? [page]
    case .book: return treePages(page.book).map { lib.pages[$0] }
    }
  }
  func exportName(_ range: ExportRange) -> String {
    switch range {
    case .page: return page.name
    case .section: return page.node.flatMap { outline.nodes[$0]?.title } ?? page.name
    case .book: return bookTitle(page.book)
    }
  }
  // Built in the background, then the question where to put it.
  func export(_ range: ExportRange, _ format: Exporter.Format, grid: Bool = true, flat: Bool = false) {
    finishInline()
    let (pages, name, assets) = (exportPages(range), exportName(range), assets)
    if format == .pdf { return export(pages, grid: grid, flat: flat, name: name) }
    guard files.busy == nil, !pages.isEmpty else { return }
    files.busy = "Export wird erstellt …"
    Task { @MainActor in
      let result = await Task.detached(priority: .userInitiated) { Result { try Exporter.write(format, pages, name, assets) } }.value
      files.busy = nil
      do { place(try result.get()) } catch { self.error = error.localizedDescription }
    }
  }
  private func place(_ out: (url: URL, folder: Bool, missing: [String])) {
    let fm = FileManager.default, name = out.url.lastPathComponent, source = out.url
    // The file is one level deeper than the folder it was made in.
    let box = out.folder ? source.deletingLastPathComponent() : source.deletingLastPathComponent().deletingLastPathComponent()
    if out.folder {
      saveFolder(name, prompt: "Hier sichern") { to in
        defer { try? fm.removeItem(at: box) }
        guard !fm.fileExists(atPath: to.path) else { throw SchoolError("„\(name)“ gibt es dort schon. Wähle einen anderen Ort, es wurde nichts überschrieben.") }
        try fm.copyItem(at: source, to: to)
      }
    } else {
      saveFile(name, type: UTType(filenameExtension: source.pathExtension), reveal: true) { to in
        try Data(contentsOf: source).write(to: to, options: .atomic)
        if Attachment.foreign(source) { Attachment.quarantine(to) }
      }
      try? fm.removeItem(at: box)
    }
    if !out.missing.isEmpty { error = "Auf diesem Gerät nicht vorhanden: " + out.missing.joined(separator: ", ") }
  }
}
