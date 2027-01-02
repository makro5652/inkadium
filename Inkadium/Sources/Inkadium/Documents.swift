import CoreText
import PDFKit
import SwiftUI
import zlib

// Reads documents of other programs: packages (docx, xlsx), Markdown, plain text and tables. All of it may come from strangers.

// MARK: Zip

struct Zip {
  static let most = 5000, entryLimit = 60 << 20, totalLimit = 200 << 20
  static var broken: SchoolError { SchoolError("Die Datei ist beschädigt oder kein Dokument dieser Art.") }
  private let data: Data
  private var entries = [String: (at: Int, packed: Int, size: Int, method: Int, crc: UInt32)]()
  private final class Used { var bytes = 0 }
  private let used = Used()  // Unpacked so far, for all entries together.

  init(_ url: URL) throws {
    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Self.totalLimit else {
      throw SchoolError("Die Datei ist zu groß zum Einlesen.")
    }
    try self.init(try Data(contentsOf: url))
  }
  // Nothing is ever written to the disk from here. Names with a way out are refused all the same.
  init(_ bytes: Data) throws {
    data = Data(bytes)
    let tail = max(0, data.count - 65_557)
    guard data.count >= 22, let end = data.range(of: Data([0x50, 0x4B, 5, 6]), options: .backwards, in: tail..<data.count)?.lowerBound,
      end + 22 <= data.count
    else { throw Self.broken }
    let count = word(end + 10)
    var at = long(end + 16)
    guard count <= Self.most else { throw Self.broken }
    for _ in 0..<count {
      guard at + 46 <= data.count, long(at) == 0x0201_4B50 else { throw Self.broken }
      let (flags, method, length) = (word(at + 8), word(at + 10), word(at + 28))
      let next = at + 46 + length + word(at + 30) + word(at + 32)
      guard next <= data.count, let name = String(data: data[(at + 46)..<(at + 46 + length)], encoding: .utf8) else { throw Self.broken }
      let parts = name.components(separatedBy: "/")
      guard flags & 1 == 0, !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0"), !parts.contains(".."), entries[name] == nil else { throw Self.broken }
      entries[name] = (long(at + 42), long(at + 20), long(at + 24), method, UInt32(long(at + 16)))
      at = next
    }
  }
  private func word(_ i: Int) -> Int { Int(data[i]) | Int(data[i + 1]) << 8 }
  private func long(_ i: Int) -> Int { word(i) | word(i + 2) << 16 }
  func has(_ name: String) -> Bool { entries[name] != nil }
  func read(_ name: String) throws -> Data {
    guard let e = entries[name], e.at + 30 <= data.count, long(e.at) == 0x0403_4B50 else { throw Self.broken }
    let from = e.at + 30 + word(e.at + 26) + word(e.at + 28)
    guard from + e.packed <= data.count else { throw Self.broken }
    used.bytes += e.size
    guard e.size <= Self.entryLimit, used.bytes <= Self.totalLimit else { throw SchoolError("Das Dokument ist entpackt zu groß.") }
    let packed = data.subdata(in: from..<(from + e.packed))
    let out: Data
    switch e.method {
    case 0: out = packed
    case 8: out = try Self.inflated(packed, e.size)
    default: throw Self.broken
    }
    guard out.count == e.size, Self.sum(out) == e.crc else { throw Self.broken }
    return out
  }
  static func sum(_ d: Data) -> UInt32 {
    d.withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count))) }
  }
  // Never more than what the table of contents promised.
  private static func inflated(_ packed: Data, _ size: Int) throws -> Data {
    guard size > 0, !packed.isEmpty else { return Data() }
    var (input, out, s) = (packed, Data(count: size), z_stream())
    guard inflateInit2_(&s, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw broken }
    defer { inflateEnd(&s) }
    let result = input.withUnsafeMutableBytes { i in
      out.withUnsafeMutableBytes { o in
        s.next_in = i.bindMemory(to: UInt8.self).baseAddress
        s.avail_in = uInt(i.count)
        s.next_out = o.bindMemory(to: UInt8.self).baseAddress
        s.avail_out = uInt(o.count)
        return inflate(&s, Z_FINISH)
      }
    }
    guard result == Z_STREAM_END, s.total_out == uLong(size) else { throw broken }
    return out
  }
  // Word and Excel read packages without compression too.
  static func pack(_ files: [(name: String, data: Data)]) -> Data {
    var (out, list) = (Data(), Data())
    func add(_ d: inout Data, _ values: [(Int, Int)]) { for (v, n) in values { for k in 0..<n { d.append(UInt8(v >> (8 * k) & 255)) } } }
    for f in files {
      let (name, at, crc) = (Data(f.name.utf8), out.count, Int(sum(f.data)))
      // Names in UTF-8, 1 January 1980.
      let shared = [(20, 2), (0x800, 2), (0, 2), (0, 2), (33, 2), (crc, 4), (f.data.count, 4), (f.data.count, 4), (name.count, 2), (0, 2)]
      add(&out, [(0x0403_4B50, 4)] + shared)
      out += name + f.data
      add(&list, [(0x0201_4B50, 4), (20, 2)] + shared + [(0, 2), (0, 2), (0, 2), (0, 4), (at, 4)])
      list += name
    }
    let at = out.count
    out += list
    add(&out, [(0x0605_4B50, 4), (0, 2), (0, 2), (files.count, 2), (files.count, 2), (list.count, 4), (at, 4), (0, 2)])
    return out
  }
}

// MARK: XML

final class XMLWalk: NSObject, XMLParserDelegate {
  var start: (String, [String: String]) -> Void = { _, _ in }, end: (String) -> Void = { _ in }, text: (String) -> Void = { _ in }
  // Names without their prefix. Office files declare no entities, so a file that does is refused.
  func run(_ data: Data) throws {
    guard !data.contains(0), data.range(of: Data("<!DOCTYPE".utf8)) == nil, data.range(of: Data("<!ENTITY".utf8)) == nil else { throw Zip.broken }
    let p = XMLParser(data: data)
    p.shouldResolveExternalEntities = false
    p.delegate = self
    guard p.parse() else { throw Zip.broken }
  }
  static func plain(_ s: String) -> String { s.lastIndex(of: ":").map { String(s[s.index(after: $0)...]) } ?? s }
  func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
    start(Self.plain(name), Dictionary(a.map { (Self.plain($0), $1) }, uniquingKeysWith: { a, _ in a }))
  }
  func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { end(Self.plain(name)) }
  func parser(_ p: XMLParser, foundCharacters s: String) { text(s) }
}

// MARK: Tables

enum TableFile {
  static let rows = 200, columns = 40
  static func text(_ url: URL) throws -> String {
    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 20 << 20 else { throw SchoolError("Die Datei ist zu groß zum Einlesen.") }
    let d = try Data(contentsOf: url)
    if d.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: d.dropFirst(3), as: UTF8.self) }
    if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]), let s = String(data: d, encoding: .utf16) { return s }
    guard !d.contains(0), let s = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252) else {
      throw SchoolError("Das ist keine Textdatei.")
    }
    return s
  }
  // German Excel writes semicolons, others commas or tabs. Quotes may hold any of them and line breaks.
  static func csv(_ text: String) -> [[String]] {
    let s = Array(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
    var (quoted, counts) = (false, [Character: Int]())
    for c in s {
      if c == "\"" { quoted.toggle() } else if c == "\n" && !quoted { break } else if !quoted { counts[c, default: 0] += 1 }
    }
    let cut = ["\t", ";", ","].max { (counts[$0] ?? 0) < (counts[$1] ?? 0) }! as Character
    var (rows, row, cell, i) = ([[String]](), [String](), "", 0)
    quoted = false
    func close() { row.append(unguarded(cell)); cell = "" }
    while i < s.count, rows.count <= Self.rows {
      let c = s[i]
      if quoted {
        if c != "\"" { cell.append(c) } else if i + 1 < s.count, s[i + 1] == "\"" { cell.append("\""); i += 1 } else { quoted = false }
      } else if c == "\"" && cell.isEmpty {
        quoted = true
      } else if c == cut {
        close()
      } else if c == "\n" {
        close()
        rows.append(row)
        row = []
      } else {
        cell.append(c)
      }
      i += 1
    }
    if !cell.isEmpty || !row.isEmpty { close(); rows.append(row) }
    return rows
  }
  // What our own export puts in front of texts that Excel would take for a formula.
  static func risky(_ s: String) -> Bool { s.first.map { "=+-@\t\r".contains($0) } == true && number(s) == nil }
  private static func unguarded(_ s: String) -> String { s.hasPrefix("'") && risky(String(s.dropFirst())) ? String(s.dropFirst()) : s }
  // A number as people write it here: 1234,5 or 1234.5, no leading zeros, no separators in between.
  static func number(_ s: String) -> Double? {
    guard s.range(of: #"^[+-]?(0|[1-9][0-9]{0,14})([.,][0-9]{1,14})?$"#, options: .regularExpression) != nil else { return nil }
    return Double(s.replacingOccurrences(of: ",", with: "."))
  }

  // MARK: Excel

  struct Book {
    fileprivate let zip: Zip, paths: [String], early: Bool
    let names: [String]
    init(_ url: URL) throws {
      zip = try Zip(url)
      var (sheets, targets, early) = ([(String, String)](), [String: String](), false)
      let w = XMLWalk()
      w.start = { name, a in
        if name == "sheet", let id = a["id"] { sheets.append((a["name"] ?? "Tabelle", id)) }
        if name == "workbookPr" { early = ["1", "true"].contains(a["date1904"]) }
      }
      try w.run(zip.read("xl/workbook.xml"))
      let r = XMLWalk()
      r.start = { name, a in if name == "Relationship", let id = a["Id"] { targets[id] = a["Target"] } }
      try r.run(zip.read("xl/_rels/workbook.xml.rels"))
      let zip = zip
      let found = sheets.compactMap { name, id in
        targets[id].map { (name, $0.hasPrefix("/") ? String($0.dropFirst()) : "xl/" + $0) }
      }.filter { zip.has($0.1) && $0.1.contains("worksheets/") }
      guard !found.isEmpty else { throw Zip.broken }
      (names, paths, self.early) = (found.map(\.0), found.map(\.1), early)
    }
    // Values as Excel showed them last. Formulas are not calculated.
    func rows(_ index: Int) throws -> [[String]] {
      guard paths.indices.contains(index) else { throw Zip.broken }
      var shared = [String]()
      if zip.has("xl/sharedStrings.xml") {
        let w = XMLWalk()
        var (on, ruby, text) = (false, false, "")
        w.start = { name, _ in
          if name == "si" { text = "" }
          if name == "rPh" { ruby = true }
          on = name == "t" && !ruby
        }
        w.text = { if on { text += $0 } }
        w.end = { name in
          on = false
          if name == "rPh" { ruby = false }
          if name == "si" { shared.append(text) }
        }
        try w.run(zip.read("xl/sharedStrings.xml"))
      }
      let formats = try formats()
      var (out, cell, type, style, value, on, inline) = ([Int: [Int: String]](), (0, 0), "", 0, "", false, false)
      var (line, column, more) = (-1, -1, false)
      let w = XMLWalk()
      w.start = { name, a in
        switch name {
        case "row":
          line = a["r"].flatMap { Int($0) }.map { $0 - 1 } ?? line + 1
          column = -1
        case "c":
          column = a["r"].flatMap(Self.column) ?? column + 1
          cell = (line, column)
          (type, style, value) = (a["t"] ?? "n", a["s"].flatMap { Int($0) } ?? 0, "")
        case "is": inline = true
        case "v": on = true
        case "t": on = inline
        default: break
        }
      }
      w.text = { if on { value += $0 } }
      w.end = { name in
        if name == "v" || name == "t" { on = false }
        if name == "is" { inline = false }
        guard name == "c", !value.isEmpty else { return }
        // One row more than shown tells that something is missing.
        guard cell.0 <= TableFile.rows, cell.1 < TableFile.columns, cell.0 >= 0, cell.1 >= 0 else { return more = true }
        switch type {
        case "s": value = Int(value).flatMap { shared.indices.contains($0) ? shared[$0] : nil } ?? ""
        case "b": value = value == "1" ? "WAHR" : "FALSCH"
        case "n": value = Self.show(value, formats.indices.contains(style) ? formats[style] : .plain, early)
        default: break
        }
        out[cell.0, default: [:]][cell.1] = value
      }
      try w.run(zip.read(paths[index]))
      guard let last = out.keys.max() else { return more ? [[]] : [] }
      let width = (out.values.compactMap { $0.keys.max() }.max() ?? 0) + 1
      var rows = (0...last).map { r in (0..<width).map { out[r]?[$0] ?? "" } }
      if more && rows.count <= TableFile.rows { rows.append([]) }
      return rows
    }
    enum Format { case plain, percent(Int), date, time, both }
    private func formats() throws -> [Format] {
      guard zip.has("xl/styles.xml") else { return [] }
      var (own, list, on) = ([Int: String](), [Format](), false)
      let w = XMLWalk()
      w.start = { name, a in
        if name == "numFmt", let id = a["numFmtId"].flatMap({ Int($0) }) { own[id] = a["formatCode"] }
        if name == "cellXfs" { on = true }
        if name == "xf", on {
          let id = a["numFmtId"].flatMap { Int($0) } ?? 0
          list.append(Self.format(id, own[id]))
        }
      }
      w.end = { if $0 == "cellXfs" { on = false } }
      try w.run(zip.read("xl/styles.xml"))
      return list
    }
    static func format(_ id: Int, _ code: String?) -> Format {
      switch id {
      case 9: return .percent(0)
      case 10: return .percent(2)
      case 14...17: return .date
      case 18...21, 45...47: return .time
      case 22: return .both
      default: break
      }
      guard let code else { return .plain }
      // Without quoted text, colours and countries.
      let c = code.replacingOccurrences(of: #""[^"]*"|\[[^\]]*\]|\\."#, with: "", options: .regularExpression).lowercased()
      if let p = c.firstIndex(of: "%") { return .percent(c[..<p].firstIndex(of: ".").map { c[$0..<p].filter { "0#".contains($0) }.count } ?? 0) }
      let (day, hour) = (c.contains("d") || c.contains("y"), c.contains("h") || c.contains("s"))
      return day && hour ? .both : day ? .date : hour ? .time : .plain
    }
    static func show(_ raw: String, _ f: Format, _ early: Bool) -> String {
      guard let x = Double(raw), x.isFinite else { return raw }
      func plain(_ x: Double, _ digits: Int? = nil) -> String {
        digits.map { String(format: "%.\($0)f", x) }?.replacingOccurrences(of: ".", with: ",")
          ?? String(format: "%.15g", x).replacingOccurrences(of: ".", with: ",")
      }
      let d = DateFormatter()
      d.locale = Locale(identifier: "de_DE")
      d.timeZone = TimeZone(identifier: "UTC")
      switch f {
      case .plain: return plain(x)
      case .percent(let n): return plain(x * 100, n) + " %"
      case .date: d.dateFormat = "dd.MM.yyyy"
      case .time: d.dateFormat = "HH:mm"
      case .both: d.dateFormat = "dd.MM.yyyy HH:mm"
      }
      guard x >= 0, x < 2_958_466 else { return plain(x) }
      // Excel counts a 29 February 1900 that never was.
      let days = early ? x + 1462 : x < 60 ? x + 1 : x
      return d.string(from: Date(timeIntervalSince1970: ((days - 25569) * 86400).rounded()))
    }
    static func column(_ r: String) -> Int? {
      let letters = r.prefix { $0.isLetter }.uppercased().unicodeScalars
      guard !letters.isEmpty, letters.count <= 3, letters.allSatisfy({ (65...90).contains($0.value) }) else { return nil }
      return letters.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
    }
  }
}
extension CellGrid {
  // Columns as wide as their content needs, within reason.
  init(rows input: [[String]]) {
    self.init(Item(kind: .table))
    let count = max(1, input.map(\.count).max() ?? 1)
    data = input.enumerated().map { i, row in
      (0..<count).map { Cell(value: $0 < row.count ? row[$0] : "", style: CellStyle(bg: i == 0 ? "D8EFEC" : "FFFFFF", bold: i == 0)) }
    }
    widths = (0..<count).map { j in
      min(260, max(48, data.map { ceil(($0[j].value as NSString).size(withAttributes: $0[j].style.attrs).width) + 18 }.max() ?? 48))
    }
  }
}

// MARK: Texts

enum TextFile {
  static let size = 17.0
  static func font(_ level: Int?, _ traits: NSFontTraitMask = []) -> NSFont {
    let f = NSFont.systemFont(ofSize: level.map { [28, 22, 18][min(3, max(1, $0)) - 1] } ?? size, weight: level == nil ? .regular : .bold)
    return traits.isEmpty ? f : NSFontManager.shared.convert(f, toHaveTrait: traits)
  }
  static func plain(_ s: String) -> NSAttributedString {
    NSAttributedString(
      string: s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"),
      attributes: [.font: font(nil), .foregroundColor: NSColor(hex: "000000")])
  }
  // Blocks line by line, emphasis and links by the system.
  static func markdown(_ s: String) -> NSAttributedString {
    let out = NSMutableAttributedString()
    let black = NSColor(hex: "000000")
    var (code, open) = (false, false)  // Open: the next plain line belongs to the same paragraph.
    func add(_ text: NSAttributedString) {
      if out.length > 0 { out.append(NSAttributedString(string: "\n", attributes: [.font: font(nil), .foregroundColor: black])) }
      out.append(text)
    }
    for line in s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
      let t = line.trimmingCharacters(in: .whitespaces)
      if t.hasPrefix("```") || t.hasPrefix("~~~") {
        code.toggle()
        open = false
        continue
      }
      if code {
        add(NSAttributedString(string: line, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 15, weight: .regular), .foregroundColor: black]))
        continue
      }
      func match(_ pattern: String) -> String? { t.range(of: pattern, options: .regularExpression).map { String(t[$0]) } }
      let indent = String(repeating: " ", count: min(12, line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }))
      if t.isEmpty {
        if open { add(NSAttributedString(string: "", attributes: nil)) }
        open = false
      } else if match(#"^([-*_] *){3,}$"#) != nil {
        open = false
      } else if let m = match("^#{1,6} +") {
        let level = m.filter { $0 == "#" }.count
        add(inline(String(t.dropFirst(m.count)).replacingOccurrences(of: #" +#+$"#, with: "", options: .regularExpression), font(level), black))
        open = false
      } else if let m = match(#"^([-*+]|[0-9]+[.)]) +(\[[ xX]\] +)?"#) {
        let mark = m.contains("[") ? (m.contains("[ ]") ? "☐ " : "☑ ") : m.first!.isNumber ? m.filter(\.isNumber) + ". " : "• "
        let item = NSMutableAttributedString(string: indent + mark, attributes: [.font: font(nil), .foregroundColor: black])
        item.append(inline(String(t.dropFirst(m.count)), font(nil), black))
        add(item)
        open = false
      } else if let m = match("^> ?") {
        let q = NSMutableAttributedString(attributedString: inline(String(t.dropFirst(m.count)), font(nil, .italicFontMask), NSColor(hex: TextRules.quoteColor)))
        let p = NSMutableParagraphStyle()
        (p.firstLineHeadIndent, p.headIndent) = (24, 24)
        q.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: q.length))
        add(q)
        open = false
      } else {
        let text = inline(t, font(nil), black)
        if open { out.append(NSAttributedString(string: " ", attributes: [.font: font(nil), .foregroundColor: black])); out.append(text) } else { add(text) }
        // Two spaces or a backslash at the end break the line.
        open = !line.hasSuffix("  ")
      }
    }
    return out
  }
  private static func inline(_ s: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString {
    let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    guard let a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
      return NSAttributedString(string: s, attributes: base)
    }
    let out = NSMutableAttributedString()
    for r in a.runs {
      var b = base
      let i = r.inlinePresentationIntent ?? []
      var traits = NSFontTraitMask()
      if i.contains(.stronglyEmphasized) { traits.insert(.boldFontMask) }
      if i.contains(.emphasized) { traits.insert(.italicFontMask) }
      if i.contains(.code) { b[.font] = NSFont.monospacedSystemFont(ofSize: font.pointSize - 2, weight: .regular) }
      if !traits.isEmpty { b[.font] = NSFontManager.shared.convert(b[.font] as! NSFont, toHaveTrait: traits) }
      if i.contains(.strikethrough) { b[.strikethroughStyle] = 1 }
      if let u = r.link, TextRules.allowed(u) { b[.link] = u }
      out.append(NSAttributedString(string: String(a[r.range].characters), attributes: b))
    }
    return out
  }
  // Sizes and headings stay, fonts and colours become those of the app.
  static func rtf(_ url: URL) throws -> NSAttributedString {
    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 50 << 20 else { throw SchoolError("Die Datei ist zu groß zum Einlesen.") }
    let a = try NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
    let out = NSMutableAttributedString()
    // Most text is body text, whatever its size. Larger text stays larger.
    var sizes = [Double: Int]()
    a.enumerateAttribute(.font, in: NSRange(location: 0, length: a.length)) { f, r, _ in sizes[Double((f as? NSFont)?.pointSize ?? 12), default: 0] += r.length }
    let body = sizes.max { $0.value < $1.value }?.key ?? 12
    a.enumerateAttribute(.font, in: NSRange(location: 0, length: a.length)) { f, r, _ in
      let z = Double((f as? NSFont)?.pointSize ?? CGFloat(body)) / body
      let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: min(72, max(8, (size17 * z).rounded()))), .foregroundColor: NSColor(hex: "000000")]
      out.append(TextRules.clean(a.attributedSubstring(from: r), into: base))
    }
    // Cocoa writes list markers between tabs.
    let marks = try NSRegularExpression(pattern: "(?m)^\\t([•◦▪⁃‣∙·]|[0-9]+[.)]?)\\t")
    for m in marks.matches(in: out.string, range: NSRange(location: 0, length: out.length)).reversed() {
      let mark = (out.string as NSString).substring(with: m.range(at: 1))
      out.replaceCharacters(in: m.range, with: mark.first!.isNumber ? mark.filter(\.isNumber) + ". " : "• ")
    }
    return out
  }
  private static let size17 = size

  // MARK: Word

  // Paragraphs with headings, emphasis, lists and links. Pictures stay in the file.
  static func docx(_ url: URL) throws -> (text: NSAttributedString, pictures: Int) {
    let zip = try Zip(url)
    struct Style { var level: Int?, list: String?, depth = 0 }
    var (styles, links, kinds, abstract) = ([String: Style](), [String: String](), [String: [Int: String]](), [String: [Int: String]]())
    func part(_ name: String, _ start: @escaping (String, [String: String]) -> Void, _ end: @escaping (String) -> Void = { _ in }) throws {
      guard zip.has(name) else { return }
      let w = XMLWalk()
      (w.start, w.end) = (start, end)
      try w.run(zip.read(name))
    }
    var id = ""
    try part("word/styles.xml", { name, a in
      if name == "style" { id = a["styleId"] ?? ""; styles[id] = Style() }
      let v = a["val"] ?? ""
      // Word keeps the English names inside, whatever language it speaks.
      if name == "name", v.lowercased() == "title" { styles[id]?.level = 1 }
      if name == "name", v.lowercased().hasPrefix("heading "), let n = Int(v.dropFirst(8)) { styles[id]?.level = n }
      if name == "numId" { styles[id]?.list = v }
      if name == "ilvl" { styles[id]?.depth = Int(v) ?? 0 }
    })
    try part("word/_rels/document.xml.rels", { name, a in if name == "Relationship", let id = a["Id"] { links[id] = a["Target"] } })
    var (number, level) = ("", 0)
    try part("word/numbering.xml", { name, a in
      switch name {
      case "abstractNum": number = a["abstractNumId"] ?? ""
      case "num": id = a["numId"] ?? ""
      case "lvl": level = Int(a["ilvl"] ?? "") ?? 0
      case "numFmt": abstract[number, default: [:]][level] = a["val"]
      case "abstractNumId": kinds[id] = abstract[a["val"] ?? ""]
      default: break
      }
    })
    let (out, black) = (NSMutableAttributedString(), NSColor(hex: "000000"))
    var (traits, more, style, align, link) = (NSFontTraitMask(), [NSAttributedString.Key: Any](), Style(), NSTextAlignment.left, URL?.none)
    var (begin, on, run, cells, skip, pictures, listed) = (0, false, false, 0, 0, 0, false)
    var counters = [String: Int]()
    func attributes() -> [NSAttributedString.Key: Any] {
      var a = more
      a[.font] = font(style.level, traits)
      a[.foregroundColor] = black
      a[.link] = link
      return a
    }
    func add(_ s: String) { out.append(NSAttributedString(string: s, attributes: attributes())) }
    func isOn(_ a: [String: String]) -> Bool { !["0", "false", "none", "off"].contains(a["val"] ?? "1") }
    // Between paragraphs and rows, not within the cells of a table.
    var gap = false
    func breakLine() {
      if gap && cells == 0 { add("\n"); gap = false }
    }
    let w = XMLWalk()
    w.start = { name, a in
      if name == "Fallback" { skip += 1 }
      guard skip == 0 else { return }
      switch name {
      case "p":
        breakLine()
        (begin, style, align, traits, more, listed) = (out.length, Style(), .left, [], [:], false)
      case "pStyle": style = styles[a["val"] ?? ""] ?? Style()
      case "ilvl" where !run: style.depth = Int(a["val"] ?? "") ?? 0
      case "numId" where !run: style.list = a["val"] == "0" ? nil : a["val"]
      case "jc": align = ["center": .center, "right": .right, "end": .right, "both": .justified][a["val"] ?? ""] ?? .left
      case "r": (run, traits, more) = (true, [], [:])
      case "b" where run: if isOn(a) { traits.insert(.boldFontMask) }
      case "i" where run: if isOn(a) { traits.insert(.italicFontMask) }
      case "u" where run: if isOn(a) { more[.underlineStyle] = 1 }
      case "strike" where run: if isOn(a) { more[.strikethroughStyle] = 1 }
      case "vertAlign" where run: more[.superscript] = a["val"] == "superscript" ? 1 : a["val"] == "subscript" ? -1 : nil
      case "hyperlink": link = a["id"].flatMap { links[$0] }.flatMap { URL(string: $0) }.flatMap { TextRules.allowed($0) ? $0 : nil }
      case "t": on = true
      case "tab" where run: add("\t")
      case "br" where run, "cr" where run: add(cells > 0 ? " " : "\n")
      case "drawing", "pict": pictures += 1
      case "tr": breakLine()
      case "tc": cells += 1
      default: break
      }
      if on, !listed, let n = style.list {
        listed = true
        let kind = kinds[n]?[style.depth] ?? "bullet", key = "\(n)/\(style.depth)"
        counters[key, default: 0] += 1
        for k in counters.keys where k.hasPrefix(n + "/") && (Int(k.dropFirst(n.count + 1)) ?? 0) > style.depth { counters[k] = 0 }
        let (t, m) = (traits, more)
        (traits, more) = ([], [:])
        add(String(repeating: "    ", count: min(8, max(0, style.depth))) + (kind == "bullet" || kind == "none" ? "• " : "\(counters[key]!). "))
        (traits, more) = (t, m)
      }
    }
    w.text = { if on && skip == 0 { add($0) } }
    w.end = { name in
      if name == "Fallback" { skip -= 1 }
      guard skip == 0 else { return }
      switch name {
      case "t": on = false
      case "r": run = false
      case "hyperlink": link = nil
      case "p":
        if align != .left, out.length > begin {
          let p = NSMutableParagraphStyle()
          p.alignment = align
          out.addAttribute(.paragraphStyle, value: p, range: NSRange(location: begin, length: out.length - begin))
        }
        if cells > 0 { add(" ") } else { gap = true }
      case "tc":
        cells -= 1
        add("\t")
      case "tr": if cells == 0 { gap = true }
      default: break
      }
    }
    try w.run(zip.read("word/document.xml"))
    return (out, pictures)
  }
  // One text for each sheet, split between paragraphs.
  static func split(_ text: NSAttributedString, width: Double, height: Double) -> [NSAttributedString] {
    let body = text.string as NSString
    var (parts, from, at) = ([NSAttributedString](), 0, 0)
    var used = 0.0
    while at < body.length {
      let r = body.paragraphRange(for: NSRange(location: at, length: 0))
      let h = Item.textSize(text.attributedSubstring(from: r), width).height
      // A break at the end counts as a line of its own.
      let one = body.substring(with: r).hasSuffix("\n") && r.length > 1
        ? Item.textSize(text.attributedSubstring(from: NSRange(location: r.location, length: r.length - 1)), width).height : h
      if used + one > height, at > from {
        parts.append(text.attributedSubstring(from: NSRange(location: from, length: at - from)))
        (from, used) = (at, 0)
      }
      used += one - 6
      at = NSMaxRange(r)
    }
    if at > from { parts.append(text.attributedSubstring(from: NSRange(location: from, length: at - from))) }
    return parts
  }
}

// MARK: Printouts

enum Printout {
  // On the sheets of a printout, followed by the id of its attachment. "label" is an old field that is only
  // shown for links and cards, so older apps keep it. "group" would tie the card to the sheets when it is moved.
  static let mark = "ausdruck:"
  static let programs = ["/Applications/LibreOffice.app", NSHomeDirectory() + "/Applications/LibreOffice.app"]
  // Exchanged by the tests.
  static var office: () -> URL? = {
    #if os(macOS)
      // Inside the sandbox of the App Store another program cannot be used for this.
      guard ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil else { return nil }
      return programs.map { URL(fileURLWithPath: $0 + "/Contents/MacOS/soffice") }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    #else
      return nil
    #endif
  }
  private static func simple(_ end: String) -> Bool {
    #if os(macOS)
      return ["rtf", "docx"].contains(end)
    #else
      return ["rtf", "docx", "xlsx"].contains(end)
    #endif
  }
  // Nil: possible. Otherwise what to do instead.
  static func hint(_ end: String) -> String? {
    let end = end.lowercased()
    if ["pages", "numbers", "key"].contains(end) { return "Ausdruck: Die Datei dort als PDF exportieren und dieses einfügen." }
    if office() != nil || simple(end) { return nil }
    #if os(macOS)
      if ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil { return "Ausdruck: Die Datei in ihrem Programm als PDF sichern und dieses einfügen." }
      return "Für einen Ausdruck wird LibreOffice gebraucht (kostenlos). Oder die Datei in ihrem Programm als PDF sichern."
    #else
      return "Für dieses Format die Datei in ihrer App als PDF sichern und einfügen."
    #endif
  }
  // The result lies in a folder of its own and carries the name of the document.
  static func pdf(_ url: URL, name: String? = nil, limit: TimeInterval = 120) throws -> URL {
    let fm = FileManager.default
    let box = fm.temporaryDirectory.appendingPathComponent("Ausdruck-" + UUID().uuidString)
    try fm.createDirectory(at: box, withIntermediateDirectories: true)
    let name = Attachment.safeName(name ?? url.lastPathComponent), end = (name as NSString).pathExtension.lowercased()
    let out = box.appendingPathComponent((name as NSString).deletingPathExtension + ".pdf")
    do {
      // LibreOffice would print a damaged package as a page of odd characters.
      guard Attachment.whole(url) else { throw SchoolError("") }
      if let program = office() {
        #if os(macOS)
          try convert(url, end, program, box, limit)
          try fm.moveItem(at: box.appendingPathComponent("datei.pdf"), to: out)
        #endif
      } else if simple(end) {
        try draw(url, end, to: out)
      } else {
        throw SchoolError(hint(end) ?? "")
      }
      guard let doc = PDFDocument(url: out), doc.pageCount > 0 else { throw SchoolError("") }
      return out
    } catch {
      try? fm.removeItem(at: box)
      throw (error as? SchoolError).flatMap { $0.localizedDescription.isEmpty ? nil : $0 }
        ?? SchoolError("„\(name)“ ließ sich nicht als Ausdruck umwandeln. Als Datei kannst du sie trotzdem einfügen.")
    }
  }
  #if os(macOS)
    private static func convert(_ url: URL, _ end: String, _ program: URL, _ box: URL, _ limit: TimeInterval) throws {
      let fm = FileManager.default
      let user = box.appendingPathComponent("profil/user"), input = box.appendingPathComponent("datei." + end)
      try fm.createDirectory(at: user, withIntermediateDirectories: true)
      // A profile of its own: no macros, no objects that start something, nothing loaded from elsewhere.
      let scripting = [("DisableMacrosExecution", "true"), ("MacroSecurityLevel", "3"), ("DisableActiveContent", "true"), ("BlockUntrustedRefererLinks", "true")]
        .map { ("Common/Security/Scripting", $0.0, $0.1) }
      let list = scripting + [("Writer/Content/Update", "Link", "0"), ("Calc/Content/Update", "Link", "2")]
      try Data((#"<?xml version="1.0" encoding="UTF-8"?><oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">"#
        + list.map { #"<item oor:path="/org.openoffice.Office.\#($0.0)"><prop oor:name="\#($0.1)" oor:op="fuse"><value>\#($0.2)</value></prop></item>"# }.joined()
        + "</oor:items>").utf8).write(to: user.appendingPathComponent("registrymodifications.xcu"))
      try fm.copyItem(at: url, to: input)
      defer { try? fm.removeItem(at: box.appendingPathComponent("profil")); try? fm.removeItem(at: input) }
      let p = Process()
      p.executableURL = program
      p.arguments = ["-env:UserInstallation=" + box.appendingPathComponent("profil").absoluteString, "--headless", "--norestore", "--nolockcheck", "--nodefault",
        "--convert-to", "pdf", "--outdir", box.path, input.path]
      (p.standardInput, p.standardOutput, p.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
      let done = DispatchSemaphore(value: 0)
      p.terminationHandler = { _ in done.signal() }
      try p.run()
      guard done.wait(timeout: .now() + limit) == .success else {
        kill(p.processIdentifier, SIGKILL)
        done.wait()
        throw SchoolError("Der Ausdruck hat zu lange gedauert und wurde abgebrochen.")
      }
    }
  #endif
  // Plain pages with the text of the document.
  private static func draw(_ url: URL, _ end: String, to out: URL) throws {
    #if os(macOS)
      let type = end == "docx" ? NSAttributedString.DocumentType.officeOpenXML : .rtf
      let text = try NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil)
    #else
      let text: NSAttributedString
      switch end {
      case "docx":
        let doc = try TextFile.docx(url)
        guard doc.pictures == 0 else { throw SchoolError("Für einen Ausdruck mit Bildern die Word-Datei als PDF sichern und einfügen.") }
        text = doc.text
      case "xlsx":
        let book = try TableFile.Book(url)
        let sheets = try book.names.indices.map { index in
          let rows = try book.rows(index)
          guard rows.count <= TableFile.rows, !rows.contains(where: { $0.isEmpty }) else {
            throw SchoolError("Für große Tabellen die Excel-Datei als PDF sichern und einfügen.")
          }
          return book.names[index] + "\n" + rows.map { $0.joined(separator: "  │  ") }.joined(separator: "\n")
        }
        text = NSAttributedString(string: sheets.joined(separator: "\n\n"), attributes: [.font: UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)])
      default: text = try TextFile.rtf(url)
      }
    #endif
    guard text.length > 0, let c = CGContext(out as CFURL, mediaBox: nil, nil) else { throw SchoolError("") }
    let setter = CTFramesetterCreateWithAttributedString(text)
    var (at, box) = (0, CGRect(origin: .zero, size: a4))
    while at < text.length {
      c.beginPage(mediaBox: &box)
      let f = CTFramesetterCreateFrame(setter, CFRange(location: at, length: 0), CGPath(rect: box.insetBy(dx: 57, dy: 57), transform: nil), nil)
      CTFrameDraw(f, c)
      c.endPage()
      let n = CTFrameGetVisibleStringRange(f).length
      guard n > 0 else { throw SchoolError("Der Ausdruck ist unvollständig. Bitte als PDF einfügen.") }
      at += n
    }
    c.closePDF()
  }
}

extension PDFPage {
  // The page as it is read, a rotated one lies on its side.
  var readSize: CGSize {
    let s = bounds(for: .cropBox).size
    return rotation % 180 == 0 ? s : CGSize(width: s.height, height: s.width)
  }
}

// MARK: Onto the page

extension Board {
  static let textEndings: Set<String> = ["txt", "text", "md", "markdown", "rtf", "docx"], tableEndings: Set<String> = ["csv", "tsv", "xlsx"]
  // Documents for which there is a choice.
  static func asks(_ end: String) -> Bool { Attachment.office.contains(end) || textEndings.contains(end) || tableEndings.contains(end) }

  // Takes the question away and turns to the page it was asked for.
  private func answerImport() -> PendingPDF? {
    guard !incoming.isEmpty else { return nil }
    let request = incoming.removeFirst()
    if let i = lib.pages.firstIndex(where: { $0.id == request.pageID }), i != current { go(i) }
    return request
  }
  func importFile() {
    guard let r = answerImport() else { return }
    do { insert(try attachment(r.url, at: r.point)) } catch { self.error = error.localizedDescription }
  }
  func importText() {
    guard let r = answerImport() else { return }
    do {
      var (text, pictures) = (NSAttributedString(), 0)
      switch r.url.pathExtension.lowercased() {
      case "docx": (text, pictures) = try TextFile.docx(r.url)
      case "rtf": text = try TextFile.rtf(r.url)
      case "md", "markdown": text = TextFile.markdown(try TableFile.text(r.url))
      default: text = TextFile.plain(try TableFile.text(r.url))
      }
      try insertText(text, title: r.url.deletingPathExtension().lastPathComponent, at: r.point)
      if pictures > 0, error == nil { notice = "Text eingefügt, " + (pictures == 1 ? "ein Bild steht" : "\(pictures) Bilder stehen") + " nur in der Datei" }
    } catch { self.error = r.url.lastPathComponent + " – " + error.localizedDescription }
  }
  func insertText(_ source: NSAttributedString, title: String, at p: CGPoint) throws {
    let text = NSMutableAttributedString(attributedString: source)
    while let c = text.string.unicodeScalars.last, CharacterSet.whitespacesAndNewlines.contains(c) { text.deleteCharacters(in: NSRange(location: text.length - 1, length: 1)) }
    guard text.length > 0 else { throw SchoolError("Die Datei enthält keinen Text.") }
    guard text.length <= 400_000 else { throw SchoolError("Der Text ist zu lang für eine Seite. Füge ihn als Datei oder Ausdruck ein.") }
    ListStyle.hang(text)
    func block(_ t: NSAttributedString, _ at: CGPoint, _ width: Double) throws -> Item {
      var item = Item(kind: .text)
      item.ink.width = TextFile.size
      item.ink.color = "000000"
      try item.setStyled(t)
      item.textWidth = width
      item.box = CGRect(origin: at, size: Item.textSize(item.styled, width))
      return newItem(item)
    }
    let edge = 48.0
    if page.paper == .free { return insert(try block(text, p, 560)) }
    let width = page.paper.size.width - 2 * edge, sheet = page.rect(page.index(at: p.y)), y = max(sheet.minY + edge, p.y)
    if y + Item.textSize(text, width).height <= sheet.maxY - edge / 2 { return insert(try block(text, CGPoint(x: edge, y: y), width)) }
    // Too long for the rest of this sheet: a page of its own with a block on every sheet.
    let parts = TextFile.split(text, width: width, height: page.paper.size.height - 2 * edge)
    guard parts.count <= 100 else { throw SchoolError("Der Text ist zu lang für eine Seite. Füge ihn als Datei oder Ausdruck ein.") }
    var s = Sheet(book: page.book, name: title, paper: page.paper, grid: .plain, node: page.node)
    s.count = parts.count
    s.items = try parts.enumerated().map { n, t in try block(t, CGPoint(x: edge, y: s.rect(n).minY + edge), width) }
    add(s)
    tool = .select
  }
  func importTable(_ index: Int = 0) {
    guard let r = answerImport() else { return }
    do {
      var rows = r.url.pathExtension.lowercased() == "xlsx" ? try TableFile.Book(r.url).rows(index) : TableFile.csv(try TableFile.text(r.url))
      let more = rows.count > TableFile.rows || rows.contains { $0.count > TableFile.columns }
      rows = rows.prefix(TableFile.rows).map { Array($0.prefix(TableFile.columns)) }
      guard rows.contains(where: { $0.contains { !$0.isEmpty } }) else { throw SchoolError("Die Tabelle ist leer.") }
      var (g, t) = (CellGrid(rows: rows), Item(kind: .table, box: CGRect(origin: r.point, size: .zero)))
      if page.paper != .free {
        let (wide, room) = (g.widths.reduce(0, +), page.paper.size.width - 40)
        if wide > room { g.widths = g.widths.map { max(24, $0 * room / wide) } }
      }
      g.apply(to: &t)
      if page.paper != .free {
        t.box.origin.x = max(10, min(t.box.minX, page.size.width - t.box.width - 10))
        t.box.origin.y = max(10, min(t.box.minY, page.size.height - t.box.height - 10))
      }
      insert(t)
      if more, error == nil { notice = "Nur die ersten \(TableFile.rows) Zeilen und \(TableFile.columns) Spalten eingefügt" }
    } catch { self.error = r.url.lastPathComponent + " – " + error.localizedDescription }
  }

  // MARK: Printouts

  // Afterwards the usual question for a PDF follows. If it fails, the file can still be chosen.
  func importPrintout(both: Bool) {
    guard let r = incoming.first, files.busy == nil else { return }
    printout(r.url, name: r.url.lastPathComponent) { [weak self] result in
      guard let self, let i = self.incoming.firstIndex(where: { $0.url == r.url }) else { return }
      switch result {
      case .success(let pdf):
        self.incoming[i] = PendingPDF(
          url: pdf, pageID: r.pageID, point: r.point, sheets: PDFDocument(url: pdf)?.pageCount ?? 1, card: both ? r.url : nil)
      case .failure(let error): self.error = error.localizedDescription
      }
    }
  }
  // For an attachment that lies on the page already.
  func addPrintout(_ t: Item) {
    guard files.busy == nil, let file = try? attachmentFile(t) else { return }
    let (id, name) = (page.id, Attachment.name(t))
    printout(file, name: name) { [weak self] result in
      switch result {
      case .success(let pdf):
        self?.incoming.append(
          PendingPDF(url: pdf, pageID: id, point: CGPoint(x: t.box.midX, y: t.box.maxY + 260), sheets: PDFDocument(url: pdf)?.pageCount ?? 1, link: t.id))
      case .failure(let error): self?.error = error.localizedDescription
      }
    }
  }
  private func printout(_ url: URL, name: String, _ done: @escaping @MainActor (Result<URL, Error>) -> Void) {
    files.busy = "Ausdruck wird erstellt …"
    Task { @MainActor in
      let result = await Task.detached(priority: .userInitiated) { Result { try Printout.pdf(url, name: name) } }.value
      files.busy = nil
      done(result)
    }
  }
  // Notes which attachment the new sheets belong to. Part of the step that inserted them.
  func tie(_ asset: String, _ r: PendingPDF) throws {
    guard let i = lib.pages.firstIndex(where: { $0.items.contains { $0.asset == asset } }), let sheet = lib.pages[i].items.first(where: { $0.asset == asset }) else { return }
    var card = try r.card.map { try attachment($0, at: .zero) }
    guard let id = r.link ?? card?.id else { return }
    // The printout of something private is private.
    let secret = r.link.map { id in lib.pages.contains { $0.items.contains { $0.id == id && $0.hidden } } } ?? false
    for p in lib.pages.indices {
      for k in lib.pages[p].items.indices where lib.pages[p].items[k].asset == asset {
        lib.pages[p].items[k].label = Printout.mark + id.uuidString
        if secret { lib.pages[p].items[k].hidden = true }
      }
    }
    if card != nil {
      // In the upper margin of the first sheet, or below the object.
      let b = lib.pages[i].paper == .free || sheet.media ? sheet.box : lib.pages[i].rect(lib.pages[i].index(at: sheet.box.midY))
      card!.box = sheet.media
        ? CGRect(x: b.minX, y: b.maxY + 12, width: 304, height: 56) : CGRect(x: b.maxX - 258, y: b.minY + 6, width: 250, height: 44)
      lib.pages[i].items.append(newItem(card!))
    }
    changed()
  }
  private func sheets(of card: UUID) -> [(page: Int, item: Int)] {
    let spots = lib.pages.indices.flatMap { p in
      lib.pages[p].items.indices.filter {
        let t = lib.pages[p].items[$0]
        return t.kind == .pdf && t.label == Printout.mark + card.uuidString
      }.map { (p, $0) }
    }
    // PDF backgrounds are position-locked. A course or layer lock prevents refreshing the entire set.
    return spots.allSatisfy { p, i in
      let page = lib.pages[p], item = page.items[i]
      return !page.courseFixed(item) && !page.locked(item.layerName)
    } ? spots : []
  }
  func hasPrintout(_ card: UUID) -> Bool { lib.pages.contains { $0.items.contains { $0.kind == .pdf && $0.label == Printout.mark + card.uuidString } } }
  func refreshPrintout(_ card: UUID) {
    files.stale = nil
    guard files.busy == nil, let t = lib.pages.lazy.flatMap(\.items).first(where: { $0.id == card }) else { return }
    do {
      printout(try attachmentFile(t), name: Attachment.name(t)) { [weak self] result in
        guard let self else { return }
        do {
          let pdf = try result.get()
          defer { try? FileManager.default.removeItem(at: pdf.deletingLastPathComponent()) }
          try self.refresh(card, by: pdf)
        } catch { self.error = error.localizedDescription }
      }
    } catch { self.error = error.localizedDescription }
  }
  // New pictures under the notes. Everything else on the pages stays where it is.
  func refresh(_ card: UUID, by pdf: URL) throws {
    finishInline()
    let spots = sheets(of: card)
    guard let new = PDFDocument(url: pdf), new.pageCount > 0, let one = spots.first else { throw SchoolError("Zu diesem Anhang gibt es keinen Ausdruck, der sich ändern lässt.") }
    let old = PDFDocument(url: assets.appendingPathComponent(lib.pages[one.page].items[one.item].asset))
    let had = old?.pageCount ?? spots.map { lib.pages[$0.page].items[$0.item].index }.max()!
    let asset = try storeAttachment(pdf)
    let (name, n) = (lib.pages.lazy.flatMap(\.items).first { $0.id == card }?.value ?? "", new.pageCount)
    if n == had || spots.allSatisfy({ lib.pages[$0.page].items[$0.item].pdfCount != nil }) { return exchange(card, asset, new, old, had) }
    question = Question(
      title: "Der Ausdruck von „\(name)“ hat jetzt \(n) statt \(had) Blätter. Deine Notizen bleiben an ihrer Stelle, passen dort aber vielleicht nicht mehr. "
        + (n > had ? "Neue Blätter kommen ans Ende." : "Entfallene Blätter werden leer."),
      button: "Ausdruck anpassen") { [weak self] in self?.exchange(card, asset, new, old, had) }
  }
  private func exchange(_ card: UUID, _ asset: String, _ new: PDFDocument, _ old: PDFDocument?, _ had: Int) {
    let spots = sheets(of: card), n = new.pageCount
    guard !spots.isEmpty else { return }
    func size(_ i: Int) -> CGSize { new.page(at: i - 1)?.readSize ?? a4 }
    func words(_ d: PDFDocument?, _ list: [Int]) -> String { list.compactMap { d?.page(at: $0 - 1)?.string }.filter { !$0.isEmpty }.joined(separator: "\n") }
    checkpoint()
    var model: (page: Int, item: Item)?  // The last sheet, new ones look like it.
    for (p, list) in Dictionary(grouping: spots, by: \.page) {
      var s = lib.pages[p]
      let (before, removed) = (list.map { s.items[$0.item].index }, list.filter { s.items[$0.item].pdfCount == nil && s.items[$0.item].index > n }.map { s.items[$0.item].id })
      for (_, k) in list where !removed.contains(s.items[k].id) {
        s.items[k].asset = asset
        if s.items[k].pdfCount != nil { (s.items[k].pdfCount, s.items[k].index) = (n, min(n, s.items[k].index)) }
        let (z, b) = (size(s.items[k].index), s.items[k].box)
        if abs(z.width / max(1, z.height) - b.width / max(1, b.height)) > 0.01 {
          s.items[k].box = Self.fitted(z, s.items[k].pdfCount == nil && s.paper != .free ? s.rect(s.index(at: b.midY)) : b)
        }
        if s.items[k].pdfCount == nil, s.items[k].index >= (model?.item.index ?? 0) { model = (p, s.items[k]) }
      }
      s.items.removeAll { removed.contains($0.id) }
      for _ in removed where s.count > 1 && !s.items.contains(where: { $0.bounds.intersects(s.rect(s.count - 1)) }) { s.count -= 1 }
      // Search finds the new words.
      let (was, now) = (words(old, before), words(new, before.filter { $0 <= n }))
      if let text = s.pdfText, !was.isEmpty, text.contains(was) { s.pdfText = text.replacingOccurrences(of: was, with: now) }
      lib.pages[p] = s
    }
    if n > had, let (p, last) = model {
      let apart = Set(spots.map(\.page)).count > 1
      for i in (had + 1)...n {
        var t = last
        (t.id, t.index, t.marks) = (UUID(), i, nil)
        if apart {
          let s = lib.pages[p]
          var fresh = Sheet(book: s.book, name: s.name.replacingOccurrences(of: #"\d+$"#, with: "\(i)", options: .regularExpression), paper: s.paper, grid: s.grid, node: s.node, pdfText: words(new, [i]))
          t.box = Self.fitted(size(i), CGRect(origin: .zero, size: s.paper == .free ? a4 : s.paper.size))
          fresh.items = [t]
          lib.pages.insert(fresh, at: p + i - had)
          if p < current { current += 1 }
        } else {
          if lib.pages[p].paper == .free {
            t.box = Self.fitted(size(i), last.box.offsetBy(dx: 0, dy: CGFloat(i - had) * (last.box.height + 24)))
          } else {
            lib.pages[p].count += 1
            t.box = Self.fitted(size(i), lib.pages[p].rect(lib.pages[p].count - 1))
          }
          lib.pages[p].items.append(t)
          if let text = lib.pages[p].pdfText { lib.pages[p].pdfText = text + "\n" + words(new, [i]) }
        }
      }
    }
    selection = []
    changed()
    canvas?.needsDisplay = true
    notice = "Ausdruck aktualisiert"
  }
}
