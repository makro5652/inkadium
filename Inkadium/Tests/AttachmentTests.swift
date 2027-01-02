import AppKit
import PDFKit

// Attachments, printouts, import and export of documents. No program is opened here.
enum AttachmentTests {
  static func check(_ ok: @autoclosure () throws -> Bool, _ what: String = "", line: UInt = #line) rethrows {
    guard try !ok() else { return }
    print("FEHLER: AttachmentTests Zeile \(line) \(what)")
    exit(1)
  }
  static func run(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let opener = FileDesk.opener
    defer { FileDesk.opener = opener }
    try external(root.appendingPathComponent("extern"))
    try reading(root)
    try importing(root.appendingPathComponent("einlesen"))
    try printouts(root.appendingPathComponent("ausdruck"))
    try exports(root.appendingPathComponent("export"))
    print("attachmentTests OK")
  }
  static func names() throws {
    check(Attachment.safeName("../../a/b:c.docx") == "-..-a-b-c.docx", Attachment.safeName("../../a/b:c.docx"))
    check(Attachment.safeName("Rechnung\u{202E}xcod.command") == "Rechnungxcod.command")
    check(Attachment.safeName("~$x.docx") == "$x.docx" && Attachment.safeName(" \n") == "Datei")
    check(Attachment.safeName(String(repeating: "ä", count: 300) + ".docx").utf8.count < 200)
    var t = Item(kind: .file, value: "Bericht.docx", asset: "x.command")
    check(Attachment.name(t) == "Bericht.docx.command")
    t.asset = "x.DOCX"
    check(Attachment.name(t) == "Bericht.docx")
  }
  // Word and LibreOffice write a new file and put it in the place of the old one.
  static func swap(_ url: URL, _ text: String) throws {
    let new = url.deletingLastPathComponent().appendingPathComponent(".neu")
    try Data(text.utf8).write(to: new)
    _ = try FileManager.default.replaceItemAt(url, withItemAt: new)
  }
  static func external(_ root: URL) throws {
    try names()
    let fm = FileManager.default
    var opened = [URL]()
    FileDesk.opener = { url, _, _ in opened.append(url) }
    let source = root.deletingLastPathComponent().appendingPathComponent("Plan.txt")
    try Data("eins".utf8).write(to: source)
    var m = Board(root: root)
    m.insert(try m.attachment(source, at: .zero))
    let card = m.page.items.last!, first = card.asset, id = m.page.id
    func text(_ b: Board? = nil) throws -> String {
      let b = b ?? m
      return try String(contentsOf: b.assets.appendingPathComponent(b.lib.pages.first { $0.id == id }!.items.first { $0.id == card.id }!.asset), encoding: .utf8)
    }
    m.files.open(card)
    check(m.error == nil && opened.count == 1 && opened[0].lastPathComponent == "Plan.txt", m.error ?? "")
    let work = opened[0]
    check(!work.path.hasPrefix(m.assets.path) && work.path.contains(FileDesk.folderName))
    // The same copy again, not a second one.
    m.files.open(card)
    check(opened[1] == work && m.files.copies.count == 1)
    // Lock files and an unchanged file mean nothing.
    try Data("x".utf8).write(to: work.deletingLastPathComponent().appendingPathComponent("~$Plan.txt"))
    try Data("x".utf8).write(to: work.deletingLastPathComponent().appendingPathComponent(".~lock.Plan.txt#"))
    try swap(work, "eins")
    let steps = m.past.count
    m.files.check()
    m.files.check()
    try check(m.past.count == steps && text() == "eins")
    // Saved by replacing, then in place. Each is one new medium and one undo step.
    try swap(work, "zwei")
    m.files.check()
    check(m.past.count == steps, "erst wenn die Datei ruht")
    m.files.check()
    try check(text() == "zwei" && m.past.count == steps + 1 && m.notice == "„Plan.txt“ übernommen")
    // Media cannot be written: nothing is lost, and nothing is tried every second.
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: m.assets.path)
    try swap(work, "voll")
    for _ in 0..<3 { m.files.check() }
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: m.assets.path)
    try check(text() == "zwei" && m.files.offers.map(\.reason) == [.failed] && m.error != nil)
    m.error = nil
    m.files.accept(m.files.offers[0])
    try check(text() == "voll" && m.files.offers.isEmpty)
    m.undo()
    try swap(work, "zwei")
    for _ in 0..<2 { m.files.check() }
    while m.past.count > steps + 1 { m.past.removeLast() }
    let handle = try FileHandle(forWritingTo: work)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(" drei".utf8))
    try handle.close()
    m.files.check()
    m.files.check()
    m.files.check()
    try check(text() == "zwei drei" && m.past.count == steps + 2)
    try check(String(contentsOf: m.assets.appendingPathComponent(first), encoding: .utf8) == "eins", "Medien bleiben unverändert")
    m.undo()
    try check(text() == "zwei")
    m.undo()
    try check(text() == "eins")
    // Undone is no change from elsewhere, the next saving counts again. Also from another page.
    m.newPage()
    let other = m.page.id
    try swap(work, "vier")
    // The timer alone.
    RunLoop.main.run(until: .now + 3.5)
    try check(text() == "vier" && m.page.id == other)
    // Half a package is not taken.
    // Writing goes on undisturbed.
    m.canvas = nil
    // On another device the attachment got another file.
    let i = m.lib.pages.firstIndex { $0.id == id }!, j = m.lib.pages[i].items.firstIndex { $0.id == card.id }!
    let mine = m.lib.pages[i].items[j].asset
    m.lib.pages[i].items[j].asset = first
    m.files.check(settled: true)
    try swap(work, "fünf")
    m.files.check(settled: true)
    try check(text() == "fünf", "eigene frühere Fassung")
    let foreign = UUID().uuidString + ".txt"
    try Data("fremd".utf8).write(to: m.assets.appendingPathComponent(foreign))
    m.lib.pages[i].items[j].asset = foreign
    try swap(work, "sechs")
    let media = try fm.contentsOfDirectory(atPath: m.assets.path).count
    m.files.check(settled: true)
    try check(text() == "fremd" && m.files.offers.map(\.reason) == [.changed] && m.files.offers[0].name == "Plan.txt")
    try check(fm.contentsOfDirectory(atPath: m.assets.path).count == media, "kein liegengebliebenes Medium")
    _ = mine
    // As a copy on the open page. From now on the program works on the copy.
    m.files.insertCopy(m.files.offers[0])
    check(m.files.offers.isEmpty && m.page.id == other && m.page.items.last!.kind == .file && m.page.items.last!.id != card.id)
    try swap(work, "sieben")
    m.files.check(settled: true)
    try check(String(contentsOf: m.assets.appendingPathComponent(m.page.items.last!.asset), encoding: .utf8) == "sieben")
    try check(text() == "fremd")
    // Deleted object.
    m.page.items.removeAll { $0.kind == .file }
    try swap(work, "acht")
    m.files.check(settled: true)
    check(m.files.offers.map(\.reason) == [.gone])
    m.files.later(m.files.offers[0])
    m.files.check(settled: true)
    check(m.files.offers.isEmpty, "einmal gefragt genügt")
    // A restart finds what was not taken over, and asks.
    m.save()
    m = Board(root: root)
    m.files.resume()
    check(m.files.offers.map(\.reason) == [.gone])
    m.files.discard(m.files.offers[0])
    m = Board(root: root)
    m.files.resume()
    check(m.files.offers.isEmpty && m.files.copies.count == 1)
    // Saved while the app was closed.
    m.go(m.lib.pages.firstIndex { $0.id == id }!)
    m.files.open(m.page.items.first { $0.id == card.id }!)
    let second = opened.last!
    check(second != work)
    m.save()
    try swap(second, "neun")
    m = Board(root: root)
    m.files.resume()
    check(m.files.offers.map(\.reason) == [.restart])
    try check(text() == "fremd")
    m.files.accept(m.files.offers[0])
    try check(text() == "neun" && m.files.offers.isEmpty && m.past.count == 1)
    // Ended after the page was stored, before that was noted: no question.
    let note = root.appendingPathComponent(FileDesk.folderName + "/" + second.deletingLastPathComponent().lastPathComponent + ".json")
    var c = try JSONDecoder().decode(WorkingCopy.self, from: Data(contentsOf: note))
    c.hash = "alt"
    try JSONEncoder().encode(c).write(to: note)
    m = Board(root: root)
    m.files.resume()
    check(m.files.offers.isEmpty)
    // Steps in between go with the undo history, the first and the last file stay.
    for s in ["zehn", "elf"] {
      try swap(second, s)
      m.files.check(settled: true)
    }
    let between = m.files.copies.first { $0.id == c.id }!.assets.dropFirst().dropLast()
    check(between.count == 2 && between.allSatisfy { fm.fileExists(atPath: m.assets.appendingPathComponent($0).path) })
    m.save()
    m = Board(root: root)
    m.files.resume()
    check(between.allSatisfy { !fm.fileExists(atPath: m.assets.appendingPathComponent($0).path) })
    try check(text() == "elf" && fm.fileExists(atPath: m.assets.appendingPathComponent(foreign).path))
    // Locked pages and objects.
    let k = m.lib.pages.firstIndex { $0.id == id }!, l = m.lib.pages[k].items.firstIndex { $0.id == card.id }!
    m.lib.pages[k].items[l].locked = true
    try swap(second, "zwölf")
    m.files.check(settled: true)
    try check(text() == "elf" && m.files.offers.map(\.reason) == [.locked])
    m.lib.pages[k].items[l].locked = false
    m.lib.pages[k].layers = [LayerStyle(name: m.lib.pages[k].items[l].layerName, locked: true)]
    check(m.files.obstacle(c) == .locked)
    m.lib.pages[k].layers = nil
    m.files.later(m.files.offers[0])
    // Old copies nobody changed disappear, but not if another file lies beside them.
    m = Board(root: root)
    m.files.resume(now: .now + 30 * 86400)
    check(!m.files.copies.isEmpty && fm.fileExists(atPath: second.path), "geänderte Kopie bleibt")
    check(fm.fileExists(atPath: work.path), "Sperrdateien liegen daneben")
    // Another version by hand.
    m.go(m.lib.pages.firstIndex { $0.id == id }!)
    let docx = root.deletingLastPathComponent().appendingPathComponent("Neu.md")
    try Data("# Neu".utf8).write(to: docx)
    m.replaceAttachment(m.page.items.first { $0.id == card.id }!, by: docx)
    try check(text() == "# Neu" && m.page.items.first { $0.id == card.id }!.value == "Neu.md" && m.error == nil)
    // Programs, scripts and names that lead out of the folder.
    let count = opened.count
    for (name, body) in [("Hilfe.command", "ls"), ("Text.txt", "#!/bin/sh\nls"), ("a.scpt", "x"), ("b.webloc", "x")] {
      let u = root.deletingLastPathComponent().appendingPathComponent(name)
      try Data(body.utf8).write(to: u)
      let t = try m.attachment(u, at: .zero)
      m.insert(t)
      m.error = nil
      m.files.open(t)
      check(m.error != nil && opened.count == count, name)
    }
    m.error = nil
    m.files.open(Item(kind: .file, value: "x.txt", asset: "../Bibliothek.json"))
    check(m.error != nil && opened.count == count)
    m.error = nil
    check((try? m.attachment(root, at: .zero)) == nil, "Ordner")
    // Files from a server carry the mark of the system, and so does the copy for the other program.
    let mark = m.page.items.first { $0.id == card.id }!
    Attachment.quarantine(m.assets.appendingPathComponent(mark.asset))
    m.files.open(mark)
    check(opened.count == count + 1 && Attachment.foreign(opened.last!) && !Attachment.foreign(work))
    // An unfinished package waits.
    let pack = root.deletingLastPathComponent().appendingPathComponent("p.docx")
    try Data("PK\u{3}\u{4} halb".utf8).write(to: pack)
    check(!Attachment.whole(pack) && Attachment.whole(source))
    print("Extern bearbeiten: Übernahme, Rückgängig, Konflikte, Neustart und Schutz OK")
  }

  // MARK: Reading

  static func d(_ s: String) -> Data { Data(s.utf8) }
  static let types = d(#"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"#)
  static let start = d(#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="r1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"#)
  static func word(_ body: String, _ more: [(name: String, data: Data)] = []) -> Data {
    Zip.pack([
      (name: "[Content_Types].xml", data: types), (name: "_rels/.rels", data: start),
      (name: "word/document.xml", data: d(#"<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><w:body>"# + body + "</w:body></w:document>")),
    ] + more)
  }
  static func excel(_ cells: String, _ more: [(name: String, data: Data)] = []) -> Data {
    Zip.pack([
      (name: "xl/workbook.xml", data: d(#"<workbook xmlns:r="r"><sheets><sheet name="Noten" sheetId="1" r:id="a"/><sheet name="Zwei" sheetId="2" r:id="b"/></sheets></workbook>"#)),
      (name: "xl/_rels/workbook.xml.rels", data: d(#"<Relationships><Relationship Id="a" Target="worksheets/sheet1.xml"/><Relationship Id="b" Target="/xl/worksheets/sheet2.xml"/></Relationships>"#)),
      (name: "xl/worksheets/sheet1.xml", data: d("<worksheet><sheetData>" + cells + "</sheetData></worksheet>")),
      (name: "xl/worksheets/sheet2.xml", data: d(#"<worksheet><sheetData><row r="1"><c r="A1"><v>2</v></c></row></sheetData></worksheet>"#)),
    ] + more)
  }
  static func fails(_ what: String, _ f: () throws -> Void, line: UInt = #line) {
    do { try f() } catch { return }
    check(false, what, line: line)
  }
  static func reading(_ root: URL) throws {
    // Packed by another program, with compression.
    let folder = root.appendingPathComponent("zip"), fm = FileManager.default
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let long = String(repeating: "Inkadium ", count: 5000)
    try d(long).write(to: folder.appendingPathComponent("a.txt"))
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    (p.arguments, p.currentDirectoryURL, p.standardOutput) = (["-q", "a.zip", "a.txt"], folder, FileHandle.nullDevice)
    try p.run()
    p.waitUntilExit()
    let real = try Data(contentsOf: folder.appendingPathComponent("a.zip"))
    try check(Zip(real).read("a.txt") == d(long))
    // Damaged and hostile packages.
    fails("kein Zip") { _ = try Zip(d("nichts")) }
    fails("leer") { _ = try Zip(Data()) }
    fails("abgeschnitten") { _ = try Zip(real.prefix(60)) }
    for name in ["../../x", "/etc/x", "a\\b", "a/../../b"] { fails(name) { _ = try Zip(Zip.pack([(name: name, data: d("x"))])) } }
    fails("doppelt") { _ = try Zip(Zip.pack([(name: "a", data: d("x")), (name: "a", data: d("y"))])) }
    let at = real.range(of: Data([0x50, 0x4B, 1, 2]))!.lowerBound
    func changed(_ offset: Int, _ bytes: [UInt8]) -> Data {
      var z = real
      z.replaceSubrange((at + offset)..<(at + offset + bytes.count), with: bytes)
      return z
    }
    fails("Bombe: mehr Inhalt als angegeben") { _ = try Zip(changed(24, [10, 0, 0, 0])).read("a.txt") }
    fails("riesig angegeben") { _ = try Zip(changed(24, [255, 255, 255, 127])).read("a.txt") }
    fails("falsche Prüfsumme") { _ = try Zip(changed(16, [1, 2, 3, 4])).read("a.txt") }
    fails("Verweis ins Leere") { _ = try Zip(changed(42, [255, 255, 255, 0])).read("a.txt") }
    fails("verschlüsselt") { _ = try Zip(changed(8, [1, 0])) }
    var state: UInt64 = 7
    for _ in 0..<3000 {  // Random damage must not crash.
      var z = real
      for _ in 0..<3 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        z[Int(state >> 33) % z.count] = UInt8(truncatingIfNeeded: state >> 20)
      }
      _ = try? Zip(z).read("a.txt")
    }
    let file = root.appendingPathComponent("t.docx"), sheet = root.appendingPathComponent("t.xlsx")
    for evil in [#"<!DOCTYPE a [<!ENTITY x SYSTEM "file:///etc/passwd">]><a>&x;</a>"#, #"<!DOCTYPE l [<!ENTITY a "aaaa"><!ENTITY b "&a;&a;">]><l>&b;</l>"#] {
      try Zip.pack([(name: "word/document.xml", data: d(evil))]).write(to: file)
      fails("Entität") { _ = try TextFile.docx(file) }
      try Zip.pack([(name: "word/document.xml", data: evil.data(using: .utf16)!)]).write(to: file)
      fails("Entität in UTF-16") { _ = try TextFile.docx(file) }
    }

    // Tables.
    check(TableFile.csv("a;b\r\n\"x;\"\"y\"\"\nz\";2,5\r\n") == [["a", "b"], ["x;\"y\"\nz", "2,5"]])
    check(TableFile.csv("a,b\n1,\n") == [["a", "b"], ["1", ""]] && TableFile.csv("a\tb;c") == [["a", "b;c"]])
    check(TableFile.csv("'=1+1;'s Haus") == [["=1+1", "'s Haus"]])
    check(TableFile.number("3,5") == 3.5 && TableFile.number("-2") == -2 && TableFile.number("007") == nil && TableFile.number("1e5") == nil && TableFile.number("1.000,5") == nil)
    try d("Größe;1").write(to: root.appendingPathComponent("u.csv"))
    try check(TableFile.text(root.appendingPathComponent("u.csv")) == "Größe;1")
    try "Größe;1".data(using: .windowsCP1252)!.write(to: root.appendingPathComponent("u.csv"))
    try check(TableFile.text(root.appendingPathComponent("u.csv")) == "Größe;1")
    try excel(
      #"<row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="inlineStr"><is><t>drei</t></is></c></row><row r="3"><c r="A3"><v>0.30000000000000004</v></c><c r="B3" s="1"><v>46024</v></c><c r="C3" s="2"><v>0.125</v></c><c r="D3" t="b"><v>1</v></c><c r="E3" t="str"><f>A1</f><v>Text</v></c></row>"#,
      [
        (name: "xl/sharedStrings.xml", data: d("<sst><si><r><t>Na</t></r><r><t>me</t></r><rPh><t>x</t></rPh></si></sst>")),
        (name: "xl/styles.xml", data: d(#"<styleSheet><numFmts><numFmt numFmtId="170" formatCode="0.0%"/></numFmts><cellStyleXfs><xf numFmtId="9"/></cellStyleXfs><cellXfs><xf numFmtId="0"/><xf numFmtId="14"/><xf numFmtId="170"/></cellXfs></styleSheet>"#)),
      ]).write(to: sheet)
    let book = try TableFile.Book(sheet), rows = try book.rows(0)
    check(book.names == ["Noten", "Zwei"] && rows == [["Name", "", "drei", "", ""], ["", "", "", "", ""], ["0,3", "02.01.2026", "12,5 %", "WAHR", "Text"]], "\(rows)")
    try check(book.rows(1) == [["2"]])
    // A cell far away must not fill the memory.
    try excel(#"<row r="1"><c r="A1"><v>1</v></c></row><row r="1048576"><c r="XFD1048576"><v>1</v></c></row><row r="-5"><c r="AAAAAAAAAAAA1"><v>1</v></c></row>"#).write(to: sheet)
    try check(TableFile.Book(sheet).rows(0).count == 2)

    // Texts.
    let md = TextFile.markdown("# Säuren\n\nEin **fetter** und *schräger*\nText mit [Link](https://a.de) und [böse](file:///etc).\n\n- eins\n  - zwei\n1) drei\n- [x] fertig\n> Zitat\n```\na * b\n```\n")
    check(md.string == "Säuren\nEin fetter und schräger Text mit Link und böse.\n\n• eins\n  • zwei\n1. drei\n☑ fertig\nZitat\na * b" || md.string == "Säuren\nEin fetter und schräger Text mit Link und böse.\n• eins\n  • zwei\n1. drei\n☑ fertig\nZitat\na * b", md.string)
    func font(_ a: NSAttributedString, _ s: String) -> NSFont { a.attribute(.font, at: (a.string as NSString).range(of: s).location, effectiveRange: nil) as! NSFont }
    func link(_ a: NSAttributedString, _ s: String) -> Any? { a.attribute(.link, at: (a.string as NSString).range(of: s).location, effectiveRange: nil) }
    check(font(md, "Säuren").pointSize == 28 && NSFontManager.shared.traits(of: font(md, "fetter")).contains(.boldFontMask))
    check(NSFontManager.shared.traits(of: font(md, "schräger")).contains(.italicFontMask) && link(md, "Link") != nil && link(md, "böse") == nil)
    let para = { (style: String, text: String) in "<w:p><w:pPr>" + style + "</w:pPr><w:r><w:t>" + text + "</w:t></w:r></w:p>" }
    let list = { (level: Int, id: Int) in "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(id)\"/></w:numPr>" }
    try word(
      para(#"<w:pStyle w:val="berschrift2"/>"#, "Titel")
        + #"<w:p><w:r><w:t xml:space="preserve">Ganz </w:t></w:r><w:r><w:rPr><w:b/><w:i w:val="0"/><w:u w:val="single"/></w:rPr><w:t>dick</w:t></w:r><w:r><w:rPr><w:vertAlign w:val="subscript"/></w:rPr><w:t>2</w:t></w:r><w:hyperlink r:id="l"><w:r><w:t>Netz</w:t></w:r></w:hyperlink><w:del><w:r><w:delText>weg</w:delText></w:r></w:del></w:p>"#
        + para(list(0, 1), "A") + para(list(1, 1), "B") + para(list(0, 1), "C") + para(list(0, 2), "D") + para(#"<w:jc w:val="center"/>"#, "Mitte")
        + "<w:tbl><w:tr><w:tc>" + para("", "x") + "</w:tc><w:tc>" + para("", "y") + "</w:tc></w:tr></w:tbl><w:p><w:r><w:drawing/></w:r></w:p>",
      [
        (name: "word/styles.xml", data: d(#"<w:styles xmlns:w="w"><w:style w:styleId="berschrift2"><w:name w:val="heading 2"/></w:style></w:styles>"#)),
        (name: "word/_rels/document.xml.rels", data: d(#"<Relationships><Relationship Id="l" Target="https://b.de"/></Relationships>"#)),
        (name: "word/numbering.xml", data: d(#"<w:numbering xmlns:w="w"><w:abstractNum w:abstractNumId="7"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl><w:lvl w:ilvl="1"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum><w:abstractNum w:abstractNumId="8"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="7"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="8"/></w:num></w:numbering>"#)),
      ]).write(to: file)
    let (text, pictures) = try TextFile.docx(file)
    check(text.string.hasPrefix("Titel\nGanz dick2Netz\n1. A\n    • B\n2. C\n• D\nMitte\nx \ty \t\n") && pictures == 1, text.string)
    check(font(text, "Titel").pointSize == 22 && NSFontManager.shared.traits(of: font(text, "dick")) == .boldFontMask && link(text, "Netz") != nil)
    print("Zip, Tabellen, Markdown und Word einlesen OK")
  }
  static func importing(_ root: URL) throws {
    let m = Board(root: root), box = root.deletingLastPathComponent()
    func file(_ name: String, _ data: Data) throws -> URL {
      let u = box.appendingPathComponent(name)
      try data.write(to: u)
      return u
    }
    // Several files of all kinds at once: documents ask one after the other, the rest is there at once.
    let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
    let before = m.page.items.count
    m.receive([try file("a.md", d("# Hallo\n\n- Welt")), try file("b.csv", d("Stoff;pH\nEssig;3")), try file("c.ggb", d("geo")), try file("d.png", png), try file("e.key", d("x"))], at: .zero)
    check(m.error == nil && m.incoming.map { $0.url.lastPathComponent } == ["a.md", "b.csv", "e.key"], m.error ?? "")
    check(m.page.items.dropFirst(before).map(\.kind) == [.file, .image])
    m.importText()
    let t = m.page.items.last!
    check(t.kind == .text && t.value == "Hallo\n• Welt" && t.rich != nil && t.box.height > 40, t.value)
    m.importTable()
    check(m.page.items.last!.cells?.data.map { $0.map(\.value) } == [["Stoff", "pH"], ["Essig", "3"]] && m.page.items.last!.bounds.width > 90)
    check(Printout.hint("key") != nil)
    m.importFile()
    check(m.incoming.isEmpty && m.page.items.last!.value == "e.key" && m.error == nil)
    let count = m.page.items.count
    m.undo()
    check(m.page.items.count == count - 1)
    // A broken picture is still an error, and the others arrive.
    m.receive([try file("f.png", d("kein Bild")), try file("g.zip", d("z"))], at: .zero)
    check(m.error?.contains("f.png") == true && m.page.items.last!.value == "g.zip")
    m.error = nil
    // A long text gets a page with a block on every sheet, in one step.
    m.page.paper = .portrait
    let (pages, steps) = (m.lib.pages.count, m.past.count)
    m.receive([try file("lang.txt", d((1...400).map { "Zeile \($0)" }.joined(separator: "\n")))], at: CGPoint(x: 0, y: 60))
    m.importText()
    check(m.lib.pages.count == pages + 1 && m.past.count == steps + 1 && m.page.name == "lang" && m.page.count > 5 && m.page.items.count == m.page.count)
    check(m.page.items.enumerated().allSatisfy { m.page.rect($0).contains($1.box) })
    check(m.page.items.map(\.value).joined().components(separatedBy: "\n").filter { $0.hasPrefix("Zeile") }.count == 400)
    m.undo()
    check(m.lib.pages.count == pages)
    // Too many rows are cut, and that is said.
    m.receive([try file("viel.csv", d((1...900).map { "\($0);x" }.joined(separator: "\n")))], at: .zero)
    m.importTable()
    check(m.page.items.last!.cells?.rows == TableFile.rows && m.notice?.contains("200") == true)
    m.receive([try file("leer.csv", d(";;\n"))], at: .zero)
    m.importTable()
    check(m.error?.contains("leer") == true)
    print("Import mehrerer Dateien als Text, Tabelle und Anhang OK")
  }

  // MARK: Printouts

  static func pdf(_ url: URL, _ words: [String], wide: Bool = false) throws {
    var b = CGRect(origin: .zero, size: wide ? Paper.landscape.size : a4)
    let c = CGContext(url as CFURL, mediaBox: &b, nil)!
    for w in words {
      c.beginPDFPage(nil)
      CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: w, attributes: [.font: NSFont.systemFont(ofSize: 30)])), c)
      c.endPDFPage()
    }
    c.closePDF()
  }
  static func wait(_ m: Board) {
    let end = Date.now + 150
    while m.files.busy != nil, Date.now < end { RunLoop.main.run(until: .now + 0.05) }
    check(m.files.busy == nil, "Zeitlimit")
  }
  static func printouts(_ root: URL) throws {
    let box = root.deletingLastPathComponent(), m = Board(root: root)
    let (two, three, one) = (box.appendingPathComponent("zwei.pdf"), box.appendingPathComponent("drei.pdf"), box.appendingPathComponent("eins.pdf"))
    try pdf(two, ["alpha", "beta"])
    try pdf(three, ["gamma", "delta", "epsilon"])
    try pdf(one, ["zeta"], wide: true)
    let doc = box.appendingPathComponent("Blatt.docx")
    try word("<w:p><w:r><w:t>Hallo Ausdruck</w:t></w:r></w:p>").write(to: doc)
    // File and printout together, tied to each other.
    m.incoming = [PendingPDF(url: two, pageID: m.page.id, point: .zero, sheets: 2, card: doc)]
    m.resolvePDF(.onePage)
    check(m.error == nil && m.page.count == 2, m.error ?? "")
    let card = m.page.items.first { $0.kind == .file }!
    check(card.value == "Blatt.docx" && m.page.rect(0).contains(card.box) && m.hasPrintout(card.id) && card.group == nil)
    check(m.page.items.filter { $0.label == Printout.mark + card.id.uuidString }.map(\.index) == [1, 2])
    let id = m.page.id, steps = m.past.count
    var stroke = Item(kind: .pen, points: [CGPoint(x: 50, y: a4.height + 90), CGPoint(x: 150, y: a4.height + 120)])
    stroke.finish()
    m.insert(stroke)
    let notes = m.page.items.filter { $0.kind != .pdf }
    // As many sheets as before: new pictures, one step, the notes stay.
    let same = box.appendingPathComponent("neu.pdf")
    try pdf(same, ["eta", "theta"])
    m.page.layers = [LayerStyle(name: m.page.items.first { $0.kind == .pdf }!.layerName, locked: true)]
    fails("Gesperrter Ausdruck") { try m.refresh(card.id, by: same) }
    m.page.layers = nil
    try m.refresh(card.id, by: same)
    check(m.past.count == steps + 2 && m.page.items.filter { $0.kind != .pdf } == notes && m.page.pdfText == "eta\ntheta", m.page.pdfText ?? "")
    check(Set(m.page.items.filter { $0.kind == .pdf }.map(\.asset)).count == 1 && m.question == nil)
    // More sheets: asked first.
    try m.refresh(card.id, by: three)
    check(m.question != nil && m.page.count == 2)
    m.question!.action()
    m.question = nil
    check(m.page.count == 3 && m.page.items.filter { $0.kind == .pdf }.map(\.index) == [1, 2, 3] && m.page.items.filter { $0.kind != .pdf } == notes)
    check(m.page.rect(2).insetBy(dx: -1, dy: -1).contains(m.page.items.last!.box) && m.page.pdfText?.contains("epsilon") == true)
    // Fewer sheets, lying the other way. The sheet with the note stays, the empty one goes.
    try m.refresh(card.id, by: one)
    m.question!.action()
    m.question = nil
    check(m.page.count == 2 && m.page.items.filter { $0.kind == .pdf }.count == 1 && m.page.items.filter { $0.kind != .pdf } == notes)
    check(m.page.rect(0).insetBy(dx: -1, dy: -1).contains(m.page.items.first { $0.kind == .pdf }!.box))
    m.undo()
    check(m.page.count == 3)
    // A page for every sheet.
    m.incoming = [PendingPDF(url: two, pageID: id, point: .zero, sheets: 2, card: doc)]
    m.resolvePDF(.pages)
    let (own, pages) = (m.page.items.first { $0.kind == .file }!, m.lib.pages.count)
    try m.refresh(own.id, by: three)
    m.question!.action()
    m.question = nil
    check(m.lib.pages.count == pages + 1 && m.lib.pages.filter { $0.items.contains { $0.label == Printout.mark + own.id.uuidString } }.map(\.name) == ["zwei · 1", "zwei · 2", "zwei · 3"])
    // An object to leaf through with marks on it.
    m.incoming = [PendingPDF(url: two, pageID: id, point: CGPoint(x: 300, y: 300), sheets: 2, card: doc)]
    m.resolvePDF(.object)
    let object = m.page.items.first { $0.media }!, file = m.page.items.last!
    m.changeMedia(object.id) { $0.index = 2; $0.marks = [2: [stroke]] }
    try m.refresh(file.id, by: three)
    let fresh = m.page.items.first { $0.id == object.id }!
    check(m.question == nil && fresh.pdfCount == 3 && fresh.index == 2 && fresh.marks?[2]?.count == 1 && fresh.asset != object.asset)
    // The printout of something private is private.
    m.changeMedia(file.id) { $0.hidden = true }
    m.incoming = [PendingPDF(url: two, pageID: id, point: .zero, sheets: 2, link: file.id)]
    m.resolvePDF(.onePage)
    check(m.page.items.allSatisfy(\.hidden) && m.page.items.count == 2)

    // Without LibreOffice: a plain version for texts, for everything else the way to get one.
    let office = Printout.office
    defer { Printout.office = office }
    Printout.office = { nil }
    check(Printout.hint("xlsx")?.contains("LibreOffice") == true && Printout.hint("docx") == nil && Printout.hint("pages") != nil)
    try check(PDFDocument(url: Printout.pdf(doc))?.string?.contains("Hallo Ausdruck") == true)
    fails("xlsx ohne LibreOffice") { _ = try Printout.pdf(box.appendingPathComponent("b.xlsx")) }
    // A program that hangs is stopped.
    let hang = box.appendingPathComponent("haengt")
    try d("#!/bin/sh\nexec sleep 60\n").write(to: hang)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hang.path)
    Printout.office = { hang }
    let start = Date.now
    fails("Zeitlimit") { _ = try Printout.pdf(doc, limit: 1) }
    check(Date.now.timeIntervalSince(start) < 10)
    Printout.office = office
    guard office() != nil else { return print("Ausdruck OK, ohne LibreOffice auf diesem Rechner") }
    // The real thing: choose "Beides", change the file, renew the printout.
    m.newPage()
    m.receive([doc], at: .zero)
    m.importPrintout(both: true)
    wait(m)
    check(m.error == nil && m.incoming.first?.sheets == 1 && m.incoming.first?.card == doc && m.incoming.first?.url.lastPathComponent == "Blatt.pdf", m.error ?? "")
    m.resolvePDF(.onePage)
    check(m.page.name == "Blatt" && m.page.pdfText?.contains("Hallo Ausdruck") == true)
    var opened: URL?
    FileDesk.opener = { u, _, _ in opened = u }
    let tied = m.page.items.first { $0.kind == .file }!
    m.files.open(tied)
    try word("<w:p><w:r><w:t>Neue Fassung</w:t></w:r></w:p>").write(to: opened!, options: .atomic)
    m.files.check(settled: true)
    check(m.files.stale?.card == tied.id)
    m.refreshPrintout(tied.id)
    wait(m)
    check(m.error == nil && m.page.pdfText?.contains("Neue Fassung") == true && m.files.stale == nil, m.error ?? "")
    let calc = box.appendingPathComponent("Noten.xlsx")
    fails("kaputte Datei") { try d("PK kaputt").write(to: calc); _ = try Printout.pdf(calc) }
    print("Ausdruck mit LibreOffice, Auffrischen und Notizen OK")
  }

  // MARK: Export

  static func exports(_ root: URL) throws {
    let m = Board(root: root), box = root.deletingLastPathComponent(), fm = FileManager.default
    m.page.name = "Säuren & <Basen>"
    m.page.items = []
    m.page.paper = .portrait
    func put(_ t: Item, _ y: Double, secret: Bool = false, layer: String? = nil) {
      var t = t
      t.box.origin = CGPoint(x: 60, y: y)
      (t.hidden, t.layer) = (secret, layer)
      m.page.items.append(t)
    }
    func words(_ a: NSAttributedString) throws -> Item {
      var t = Item(kind: .text)
      try t.setStyled(a)
      return t
    }
    put(try words(TextFile.markdown("## Kapitel\n\nEin **fetter** Text mit *Betonung* & <Zeichen>, [Netz](https://a.de/?x=1&y=2).\n- eins\n- [ ] offen\n1. Schritt")), 80)
    put(try words(TextFile.plain("- kein Punkt\u{1}")), 260)
    var g = CellGrid(rows: [["Stoff", "Wert"], ["=SUMME(A1)", "3,5"], ["-5", "007"], ["@x;\"y\"", "a\nb"]])
    var table = Item(kind: .table, box: .zero)
    g.apply(to: &table)
    put(table, 320)
    var stroke = Item(kind: .pen, points: [CGPoint(x: 0, y: 0), CGPoint(x: 120, y: 40)])
    stroke.ink.color = "FF0000"
    stroke.finish()
    put(stroke, 560)
    put(try words(TextFile.plain("GEHEIM")), 610, secret: true)
    put(try words(TextFile.plain("LOESUNG")), 640, layer: "Lösungen")
    m.page.off = ["Lösungen"]
    var secretTable = table
    secretTable.cells = CellGrid(rows: [["GEHEIM"]])
    put(secretTable, 660, secret: true)
    try d("drin").write(to: box.appendingPathComponent("Anlage.txt"))
    for y in [700.0, 760] { put(try m.attachment(box.appendingPathComponent("Anlage.txt"), at: .zero), y) }
    try d("GEHEIM").write(to: box.appendingPathComponent("Privat.txt"))
    put(try m.attachment(box.appendingPathComponent("Privat.txt"), at: .zero), 780, secret: true)
    put(Item(kind: .file, box: CGRect(x: 0, y: 0, width: 304, height: 56), value: "fort.pdf", asset: "fort.pdf"), 790)
    let before = m.page
    func out(_ f: Exporter.Format) throws -> (url: URL, folder: Bool, missing: [String]) { try Exporter.write(f, m.exportPages(.page), m.exportName(.page), m.assets) }
    func clean(_ s: String, _ what: String) { check(!s.contains("GEHEIM") && !s.contains("LOESUNG"), what) }

    // Markdown, and back.
    let md = try out(.markdown)
    check(md.folder && md.url.lastPathComponent == "Säuren & <Basen>", md.url.path)
    let text = try String(contentsOf: fm.contentsOfDirectory(at: md.url, includingPropertiesForKeys: nil).first { $0.pathExtension == "md" }!, encoding: .utf8)
    clean(text, "Markdown")
    check(text.contains("## Kapitel\n") && text.contains("Ein **fetter** Text mit *Betonung* & \\<Zeichen>, [Netz](<https://a.de/?x=1&y=2>).") && text.contains("- eins\n- [ ] offen\n1. Schritt"), text)
    check(text.contains("\\- kein Punkt") && text.contains("| =SUMME(A1) | 3,5 |") && text.contains("a<br>b") && text.contains("](Bilder/1.png)"), text)
    try check(NSImage(contentsOf: md.url.appendingPathComponent("Bilder/1.png")) != nil && fm.contentsOfDirectory(atPath: md.url.appendingPathComponent("Bilder").path) == ["1.png"])
    let again = TextFile.markdown(text)
    check(again.string.contains("Ein fetter Text mit Betonung & <Zeichen>, Netz.") && again.string.contains("☐ offen") && again.string.contains("- kein Punkt"), again.string)
    try clean(String(contentsOf: out(.text).url, encoding: .utf8), "Text")

    // Word, read again by ourselves.
    let docx = try out(.word)
    check(!docx.folder && docx.url.pathExtension == "docx")
    let back = try TextFile.docx(docx.url)
    clean(back.text.string, "Word")
    clean(String(decoding: try Data(contentsOf: docx.url), as: UTF8.self), "Word roh")
    check(back.pictures == 1 && back.text.string.contains("Kapitel\nEin fetter Text mit Betonung & <Zeichen>, Netz.\n• eins\n☐ offen\n1. Schritt\n- kein Punkt"), back.text.string)
    let bold = back.text.attribute(.font, at: (back.text.string as NSString).range(of: "fetter").location, effectiveRange: nil) as! NSFont
    check(NSFontManager.shared.traits(of: bold).contains(.boldFontMask))

    // Tables: texts stay texts, numbers are numbers.
    let csv = try out(.csv)
    check(!csv.folder)
    let raw = try String(contentsOf: csv.url, encoding: .utf8)
    clean(raw, "CSV")
    check(raw.contains("'=SUMME(A1);3,5\r\n-5;007\r\n\"'@x;\"\"y\"\"\";\"a\nb\""), raw)
    try check(TableFile.csv(TableFile.text(csv.url)) == g.data.map { $0.map(\.value) })
    let xlsx = try out(.excel)
    let book = try TableFile.Book(xlsx.url)
    try check(book.names.count == 1 && book.rows(0) == g.data.map { $0.map(\.value) }, "\(book.names)")
    let sheet = try String(decoding: Zip(xlsx.url).read("xl/worksheets/sheet1.xml"), as: UTF8.self)
    check(!sheet.contains("<f>") && sheet.contains("<v>3.5</v>") && sheet.contains(">007<"))
    g = CellGrid(rows: [["x"]])
    let many = Exporter.excel((0..<3).map { _ in ("Ein sehr langer Name: mit [Zeichen] / und mehr", g) })
    try many.write(to: box.appendingPathComponent("m.xlsx"))
    let names = try TableFile.Book(box.appendingPathComponent("m.xlsx")).names
    check(Set(names).count == 3 && names.allSatisfy { $0.count <= 31 && !$0.contains("[") }, "\(names)")

    // Attachments with their names, without the private one.
    let files = try out(.files)
    try check(files.folder && Set(fm.contentsOfDirectory(atPath: files.url.path)) == ["Anlage.txt", "Anlage 2.txt"] && files.missing == ["fort.pdf"])
    // A picture of the page, the same as in the PDF.
    m.addSheet()
    let png = try out(.png)
    try check(png.folder && fm.contentsOfDirectory(atPath: png.url.path).count == 2)
    m.undo()
    try check(!out(.png).folder)
    check(m.page == before, "der Export ändert nichts")
    // A covered title does not come back as the name of the page. Cut off or invisible words stay out.
    do {
      var s = Sheet(name: "GEHEIM")
      s.paper = .free
      var title = try words(TextFile.plain("GEHEIM"))
      (title.role, title.hidden, title.box) = (Heading.title, true, CGRect(x: 0, y: 0, width: 200, height: 40))
      var half = try words(TextFile.plain("LOESUNG"))
      half.box = CGRect(x: 150, y: 100, width: 200, height: 40)
      var clear = half
      (clear.id, clear.layer, clear.box) = (UUID(), "Klar", CGRect(x: 10, y: 50, width: 90, height: 40))
      var open = try words(TextFile.plain("sichtbar"))
      open.box = CGRect(x: 10, y: 150, width: 90, height: 40)
      s.items = [title, half, clear, open, Item(kind: .frame, box: CGRect(x: 0, y: 0, width: 200, height: 300))]
      s.layers = [LayerStyle(name: "Notizen"), LayerStyle(name: "Klar", opacity: 0)]
      for text in [Exporter.text([s], m.assets), try Exporter.markdown([s], m.assets) { _ in "bild.png" }] {
        clean(text, "Ausschnitt")
        check(text.contains("sichtbar"), text)
      }
    }
    // Only what lies within the print frames.
    m.page.paper = .free
    m.page.items.append(Item(kind: .frame, box: CGRect(x: 0, y: 60, width: 500, height: 190)))
    let part = try String(contentsOf: out(.text).url, encoding: .utf8)
    check(part.contains("Kapitel") && !part.contains("kein Punkt") && !part.contains("SUMME"), part)
    m.page = before

    guard let office = Printout.office() else { return print("Export OK, ohne Gegenprobe in LibreOffice") }
    _ = office
    // LibreOffice opens both, with everything in place.
    let printed = try PDFDocument(url: Printout.pdf(docx.url))!.string!
    clean(printed, "Word in LibreOffice")
    check(printed.contains("Kapitel") && printed.contains("fetter") && printed.contains("=SUMME(A1)") && printed.contains("3,5"), printed)
    let calc = try PDFDocument(url: Printout.pdf(xlsx.url))!.string!
    check(calc.contains("=SUMME(A1)") && calc.contains("007") && calc.contains("Stoff"), calc)
    if let keep = ProcessInfo.processInfo.environment["ABLAGE"] {
      for u in try [docx.url, xlsx.url, Printout.pdf(docx.url)] { try? fm.copyItem(at: u, to: URL(fileURLWithPath: keep).appendingPathComponent("probe." + u.pathExtension)) }
    }
    print("Export nach Markdown, Word, Excel, CSV, PNG und Anhänge OK, mit LibreOffice gegengeprüft")
  }
}
