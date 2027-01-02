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
}
