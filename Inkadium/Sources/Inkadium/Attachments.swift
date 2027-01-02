import SwiftUI
import UniformTypeIdentifiers

// Files on a page as attachments: opening them in other programs and taking back what was saved there.
enum Attachment {
  static let limit = 500 << 20
  static let office: Set<String> = [
    "doc", "docx", "xls", "xlsx", "ppt", "pptx", "odt", "ods", "odp", "rtf", "pages", "numbers", "key",
  ]
  private static let programs: Set<String> = [
    "app", "command", "tool", "terminal", "term", "sh", "zsh", "bash", "csh", "fish", "py", "pyc", "pyw", "rb", "pl", "php", "js",
    "mjs", "jse", "vbs", "ps1", "bat", "cmd", "exe", "msi", "com", "scr", "jar", "jnlp", "scpt", "scptd", "applescript",
    "workflow", "action", "shortcut", "pkg", "mpkg", "dmg", "iso", "img", "webloc", "inetloc", "fileloc", "url", "desktop", "lnk",
    "mobileconfig", "prefpane", "saver", "service", "bundle", "plugin", "kext", "dylib", "so", "framework", "osax", "xpc", "ipa", "apk",
  ]
  // A plain file name from a foreign source, also without characters that turn its ending around.
  static func safeName(_ raw: String) -> String {
    let bad = CharacterSet.controlCharacters.union(.newlines)
    var s = String(String.UnicodeScalarView(raw.unicodeScalars.filter { !bad.contains($0) }))
    for c in ["/", ":", "\\"] { s = s.replacingOccurrences(of: c, with: "-") }
    s = s.trimmingCharacters(in: .whitespaces)
    // Names like these belong to the system or to the lock files of Word and LibreOffice.
    while let c = s.first, ".~".contains(c) { s.removeFirst() }
    let end = (s as NSString).pathExtension
    var stem = (s as NSString).deletingPathExtension
    while stem.utf8.count > 180 { stem.removeLast() }
    s = end.isEmpty || end.utf8.count > 20 ? stem : stem + "." + end
    return s.isEmpty ? "Datei" : s
  }
  // The ending of the stored file decides which program opens it, so the name has to show it.
  static func name(_ t: Item) -> String {
    let name = safeName(t.value), end = (t.asset as NSString).pathExtension
    return end.isEmpty || (name as NSString).pathExtension.lowercased() == end.lowercased() ? name : name + "." + end
  }
  // Programs and scripts are never opened from here.
  static func runs(_ url: URL, _ name: String) -> Bool {
    for end in [url.pathExtension, (name as NSString).pathExtension] {
      if programs.contains(end.lowercased()) { return true }
      if let type = UTType(filenameExtension: end),
        [UTType.executable, .script, .application, .applicationExtension, .framework, .diskImage].contains(where: type.conforms)
      { return true }
    }
    guard let file = try? FileHandle(forReadingFrom: url) else { return true }
    defer { try? file.close() }
    let head = [UInt8]((try? file.read(upToCount: 4)) ?? Data())
    return head.starts(with: [0x23, 0x21]) || head.starts(with: [0x4D, 0x5A])
      || [[0x7F, 0x45, 0x4C, 0x46], [0xCA, 0xFE, 0xBA, 0xBE], [0xCF, 0xFA, 0xED, 0xFE], [0xCE, 0xFA, 0xED, 0xFE], [0xFE, 0xED, 0xFA, 0xCE], [0xFE, 0xED, 0xFA, 0xCF]]
        .contains(head)
  }
  // Came from a server, perhaps from somebody else. The system then checks it before opening.
  static func quarantine(_ url: URL) {
    #if os(macOS)
      var (url, v) = (url, URLResourceValues())
      v.quarantineProperties = [
        kLSQuarantineAgentNameKey as String: "Inkadium", kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
      ]
      try? url.setResourceValues(v)
    #endif
  }
  static func foreign(_ url: URL) -> Bool {
    #if os(macOS)
      return (try? url.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties != nil
    #else
      return false
    #endif
  }
  // Changes with every kind of saving: in place, or as a new file under the old name.
  struct Stamp: Equatable {
    var size: Int, date: Date, number: Int
    init?(_ url: URL) {
      guard let a = try? FileManager.default.attributesOfItem(atPath: url.path), a[.type] as? FileAttributeType == .typeRegular,
        let size = a[.size] as? Int, let date = a[.modificationDate] as? Date, let n = a[.systemFileNumber] as? Int
      else { return nil }
      (self.size, self.date, number) = (size, date, n)
    }
  }
  // A package like docx ends with its table of contents. Without it somebody is still writing.
  static func whole(_ url: URL) -> Bool {
    guard let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else { return false }
    defer { try? file.close() }
    guard size > 0 else { return false }
    try? file.seek(toOffset: 0)
    guard (try? file.read(upToCount: 2)) == Data("PK".utf8) else { return true }
    try? file.seek(toOffset: size - min(size, 65_557))
    return (try? file.readToEnd())?.range(of: Data([0x50, 0x4B, 5, 6])) != nil
  }
}

// A file that is open in another program. Its description lies beside it, so a restart finds it again.
struct WorkingCopy: Codable, Identifiable {
  var id = UUID()
  var page: UUID, item: Item, name: String
  var assets: [String]  // What this copy gave the object, oldest first. Anything else came from elsewhere.
  var hash: String  // Last state that is known to the page.
  var opened = Date.now
}
struct FileOffer: Identifiable, Equatable {
  enum Reason: String {
    case restart = "Die Datei wurde geändert, während Inkadium geschlossen war."
    case gone = "Der Anhang liegt nicht mehr auf seiner Seite."
    case changed = "Der Anhang wurde inzwischen an anderer Stelle geändert."
    case locked = "Die Seite oder der Anhang ist schreibgeschützt."
    case failed = "Die Änderung konnte nicht übernommen werden."
  }
  var id: UUID, name: String, reason: Reason
}

final class FileDesk: ObservableObject {
  // Exchanged by the tests, they must not open programs.
  static var opener: (URL, URL?, Board) -> Void = { url, app, board in
    #if os(macOS)
      let done: (NSRunningApplication?, Error?) -> Void = { [weak board] _, error in
        guard let error else { return }
        DispatchQueue.main.async { board?.error = error.localizedDescription }
      }
      if let app {
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init(), completionHandler: done)
      } else {
        NSWorkspace.shared.open(url, configuration: .init(), completionHandler: done)
      }
    #else
      FilePreview.show(url) { [weak board] in board?.files.check(settled: true) }
    #endif
  }
  weak var m: Board?
  @Published var offers = [FileOffer]()
  @Published var exporting = false  // The export dialog is open.
  @Published var busy: String?  // Shown while another program works for us.
  @Published var stale: (card: UUID, name: String)?  // Its printout is older than the file.
  @Published private(set) var copies = [WorkingCopy]()
  private var handled = [UUID: Attachment.Stamp](), seen = [UUID: Attachment.Stamp](), waiting = Set<UUID>()
  private var timer: Timer?, resumed = false
  init(_ board: Board) { m = board }
  deinit { timer?.invalidate() }

  // Not among the media, those go to the server. A library on another drive keeps its copies on this device.
  var folder: URL {
    let root = m?.root ?? FileManager.default.temporaryDirectory
    let moved = UserDefaults.standard.url(forKey: Board.storageKey)?.standardizedFileURL.path == root.standardizedFileURL.path
    let home = moved
      ? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tafelwerk") : root
    return home.appendingPathComponent(Self.folderName)
  }
  static let folderName = "Arbeitskopien"
  private func box(_ c: WorkingCopy) -> URL { folder.appendingPathComponent(c.id.uuidString) }
  func file(_ c: WorkingCopy) -> URL { box(c).appendingPathComponent(c.name) }
  private func note(_ c: WorkingCopy) -> URL { folder.appendingPathComponent(c.id.uuidString + ".json") }
  private func keep(_ c: WorkingCopy) throws {
    try JSONEncoder().encode(c).write(to: note(c), options: .atomic)
    if let i = copies.firstIndex(where: { $0.id == c.id }) { copies[i] = c } else { copies.append(c) }
    watch()
  }

  // MARK: Opening

  func open(_ t: Item, with app: URL? = nil) {
    guard let m, !m.copying else { return }
    m.finishInline()
    do {
      let source = try m.attachmentFile(t)
      let name = Attachment.name(t)
      if Attachment.runs(source, name) {
        m.error = "Programme und Skripte öffnet Inkadium nicht. Über „Sichern …“ kannst du „\(name)“ ablegen und prüfen."
        return
      }
      resume()
      check(settled: true)
      let current = m.page.items.first { $0.id == t.id } ?? t
      let c = try copies.last {
        $0.item.id == t.id && $0.page == m.page.id && $0.assets.last == current.asset && Attachment.Stamp(file($0)) != nil
      } ?? make(current)
      waiting.remove(c.id)
      offers.removeAll { $0.id == c.id }
      handled[c.id] = nil
      Self.opener(file(c), app, m)
    } catch { m.error = error.localizedDescription }
  }
  private func make(_ t: Item) throws -> WorkingCopy {
    guard let m else { throw CocoaError(.fileNoSuchFile) }
    let fm = FileManager.default, source = try m.attachmentFile(t)
    let c = WorkingCopy(page: m.page.id, item: t, name: Attachment.name(t), assets: [t.asset], hash: try MediaIndex.hash(source))
    try fm.createDirectory(at: box(c), withIntermediateDirectories: true)
    do {
      try fm.copyItem(at: source, to: file(c))
      try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file(c).path)
      if m.page.course != nil { Attachment.quarantine(file(c)) }
      try keep(c)
    } catch {
      try? fm.removeItem(at: box(c))
      throw error
    }
    return c
  }

  // MARK: Taking back

  // Looking once a second finds every way of saving, also on drives that send no events.
  private func watch() {
    guard timer == nil, !copies.isEmpty else { return }
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
    t.tolerance = 0.3
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }
  // A file counts as saved once it stays the same from one look to the next.
  func check(settled: Bool = false) {
    guard let m, !m.copying, !m.damaged else { return }
    for c in copies where !waiting.contains(c.id) {
      guard let now = Attachment.Stamp(file(c)), now != handled[c.id] else { continue }
      guard settled || seen[c.id] == now else {
        seen[c.id] = now
        continue
      }
      // Nothing changes below a stroke or a text that is being written.
      guard !m.editingInline, m.canvas?.draft == nil, m.canvas?.moving.isEmpty != false, m.canvas?.erasing != true else { return }
      take(c, now)
    }
  }
  private func take(_ c: WorkingCopy, _ stamp: Attachment.Stamp) {
    guard let m else { return }
    guard stamp.size <= Attachment.limit else {
      handled[c.id] = stamp
      m.error = "„\(c.name)“ ist zu groß und wurde nicht übernommen."
      return
    }
    do {
      guard let (asset, hash) = try store(c, stamp) else { return }
      handled[c.id] = stamp
      let new = m.assets.appendingPathComponent(asset)
      if hash == c.hash { return try FileManager.default.removeItem(at: new) }
      if let reason = obstacle(c) {
        try FileManager.default.removeItem(at: new)
        return offer(c, reason)
      }
      try adopt(c, asset, hash)
    } catch {
      offer(c, .failed)  // Asks instead of trying again every second.
      m.error = error.localizedDescription
    }
  }
  // The state of the file as a new medium. Media never change, other devices know them by name. Nil: still being written.
  private func store(_ c: WorkingCopy, _ stamp: Attachment.Stamp) throws -> (String, String)? {
    guard let m else { return nil }
    let asset = UUID().uuidString + "." + (c.assets[0] as NSString).pathExtension
    let new = m.assets.appendingPathComponent(asset)
    try FileManager.default.copyItem(at: file(c), to: new)
    guard Attachment.Stamp(file(c)) == stamp, Attachment.whole(new) else {
      try FileManager.default.removeItem(at: new)
      if Attachment.Stamp(file(c)) == stamp { handled[c.id] = stamp }
      return nil
    }
    return (asset, try MediaIndex.hash(new))
  }
  private func place(_ c: WorkingCopy) -> (Int, Int)? {
    guard let m, let i = m.lib.pages.firstIndex(where: { $0.id == c.page }),
      let j = m.lib.pages[i].items.firstIndex(where: { $0.id == c.item.id })
    else { return nil }
    return (i, j)
  }
  func obstacle(_ c: WorkingCopy) -> FileOffer.Reason? {
    guard let m, let (i, j) = place(c) else { return .gone }
    let (s, t) = (m.lib.pages[i], m.lib.pages[i].items[j])
    if s.fixed(t) || s.courseFixed(t) { return .locked }
    return c.assets.contains(t.asset) ? nil : .changed
  }
  private func adopt(_ old: WorkingCopy, _ asset: String, _ hash: String) throws {
    guard let m, let (i, j) = place(old) else { return }
    var c = old
    let before = m.lib.pages[i].items[j].asset
    m.checkpoint()
    m.lib.pages[i].items[j].asset = asset
    m.changed()
    // First the page, then the note: after a crash in between the copy still counts as changed.
    m.save(whole: false)
    guard m.status == "Gesichert" else {
      m.lib.pages[i].items[j].asset = before
      m.past.removeLast()
      m.changed()
      throw SchoolError("„\(c.name)“ wurde nicht übernommen. Die geänderte Datei ist noch da.")
    }
    (c.hash, c.item) = (hash, m.lib.pages[i].items[j])
    c.assets.append(asset)
    do { try keep(c) } catch { m.error = error.localizedDescription }
    m.canvas?.needsDisplay = true
    if !m.privacy { m.notice = "„\(c.name)“ übernommen" }
    if m.hasPrintout(c.item.id), Printout.hint((c.name as NSString).pathExtension) == nil { stale = (c.item.id, c.name) }
  }

  // MARK: What cannot simply be taken back

  private func offer(_ c: WorkingCopy, _ reason: FileOffer.Reason) {
    waiting.insert(c.id)
    offers.removeAll { $0.id == c.id }
    offers.append(FileOffer(id: c.id, name: c.name, reason: reason))
  }
  private func answer(_ o: FileOffer) -> WorkingCopy? {
    offers.removeAll { $0.id == o.id }
    return copies.first { $0.id == o.id }
  }
  func accept(_ o: FileOffer) {
    guard let c = answer(o) else { return }
    waiting.remove(c.id)
    handled[c.id] = nil
    m?.finishInline()
    check(settled: true)
  }
  // Beside everything else, on the page that is open.
  func insertCopy(_ o: FileOffer) {
    guard let m, var c = copies.first(where: { $0.id == o.id }), let stamp = Attachment.Stamp(file(c)) else { return }
    m.finishInline()
    if m.readOnly {
      m.error = "Diese Seite ist schreibgeschützt. Öffne eine eigene Seite und füge die Datei dort ein."
      return
    }
    if m.layerClosed() { return }
    do {
      guard let (asset, hash) = try store(c, stamp) else { return }
      _ = answer(o)
      var t = c.item
      t.id = UUID()
      t.asset = asset
      t.group = nil
      t.locked = false
      t.layer = m.layer
      t.box.origin = CGPoint(x: m.middle.x - t.box.width / 2, y: m.middle.y - t.box.height / 2)
      m.edit { $0.items.append(t) }
      m.selection = [t.id]
      m.tool = .select
      (c.page, c.item, c.assets, c.hash) = (m.page.id, t, [asset], hash)
      handled[c.id] = stamp
      m.save(whole: false)
      if m.status == "Gesichert" { try keep(c) }
      waiting.remove(c.id)
    } catch { m.error = error.localizedDescription }
  }
  func export(_ o: FileOffer) {
    guard let m, let c = copies.first(where: { $0.id == o.id }) else { return }
    m.saveFile(c.name) { try Data(contentsOf: self.file(c)).write(to: $0, options: .atomic) }
  }
  // The file itself stays for a while, a program may still have it open.
  func discard(_ o: FileOffer) {
    guard var c = answer(o) else { return }
    do {
      c.hash = try MediaIndex.hash(file(c))
      try keep(c)
      handled[c.id] = Attachment.Stamp(file(c))
      waiting.remove(c.id)
    } catch { m?.error = error.localizedDescription }
  }
  // Comes back after a restart, or when the attachment is opened again.
  func later(_ o: FileOffer) { _ = answer(o) }

  // MARK: After a restart

  func resume(now: Date = .now) {
    guard !resumed, let m, !m.damaged else { return }
    resumed = true
    let fm = FileManager.default
    for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasSuffix(".json") {
      guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)), let c = try? JSONDecoder().decode(WorkingCopy.self, from: data),
        c.id.uuidString + ".json" == name, Backup.safe(c.name), !c.assets.isEmpty
      else { continue }
      guard let stamp = Attachment.Stamp(file(c)) else {
        // Nothing left to lose, unless a program saved under another name.
        if (try? fm.contentsOfDirectory(atPath: box(c).path))?.isEmpty != false {
          try? fm.removeItem(at: box(c))
          try? fm.removeItem(at: note(c))
        }
        continue
      }
      let hash = try? MediaIndex.hash(file(c))
      // Taken over, but the app ended before it was noted.
      let there = place(c).flatMap { i, j in
        let asset = m.lib.pages[i].items[j].asset
        return Backup.safe(asset) ? try? MediaIndex.hash(m.assets.appendingPathComponent(asset)) : nil
      }
      if hash == c.hash || hash == there {
        let others = (try? fm.contentsOfDirectory(atPath: box(c).path))?.filter { $0 != c.name && $0 != ".DS_Store" }
        if now.timeIntervalSince(max(c.opened, stamp.date)) > 14 * 86400, others == [] {
          try? fm.removeItem(at: box(c))
          try? fm.removeItem(at: note(c))
          continue
        }
        handled[c.id] = stamp
        copies.append(c)
      } else {
        copies.append(c)
        offer(c, obstacle(c) ?? .restart)
      }
    }
    dropSteps()
    watch()
  }
  // Every saving left a file. After a restart no undo step needs the ones in between.
  private func dropSteps() {
    guard let m, m.past.isEmpty, m.future.isEmpty else { return }
    let steps = copies.flatMap { $0.assets.dropFirst().dropLast() }.filter {
      Backup.safe($0) && FileManager.default.fileExists(atPath: m.assets.appendingPathComponent($0).path)
    }
    guard !steps.isEmpty, let lib = try? JSONEncoder().encode(m.lib) else { return }
    var stickers = Data()
    if FileManager.default.fileExists(atPath: m.stickerFile.path) {
      guard let data = try? Data(contentsOf: m.stickerFile) else { return }
      stickers = data
    }
    for name in steps where lib.range(of: Data(name.utf8)) == nil && stickers.range(of: Data(name.utf8)) == nil {
      try? FileManager.default.removeItem(at: m.assets.appendingPathComponent(name))
    }
  }
}

extension Sheet {
  // Nothing on this page may change, or this object belongs to the teacher.
  func courseFixed(_ t: Item) -> Bool { course.map { !$0.editable || $0.aside.contains(t.id) } ?? false }
}
extension Board {
  // Names come from other devices too and must not lead out of the media folder.
  func attachmentFile(_ t: Item) throws -> URL {
    let url = assets.appendingPathComponent(t.asset)
    guard Backup.safe(t.asset), Attachment.Stamp(url) != nil else {
      throw SchoolError("„\(Attachment.safeName(t.value))“ ist auf diesem Gerät nicht vorhanden. Vielleicht läuft der Abgleich noch.")
    }
    return url
  }
  func storeAttachment(_ url: URL) throws -> String {
    guard let stamp = Attachment.Stamp(url.resolvingSymlinksInPath()) else {
      throw SchoolError("Ordner und Pakete lassen sich nicht einfügen. Packe sie vorher als Zip-Datei.")
    }
    guard stamp.size <= Attachment.limit else { throw SchoolError("Die Datei ist größer als 500 MB.") }
    let end = url.pathExtension
    let plain = !end.isEmpty && end.count <= 20 && end.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    let asset = UUID().uuidString + "." + (plain ? end : "bin")
    try FileManager.default.copyItem(at: url.resolvingSymlinksInPath(), to: assets.appendingPathComponent(asset))
    return asset
  }
  func attachment(_ url: URL, at p: CGPoint) throws -> Item {
    Item(
      kind: .file, box: CGRect(x: p.x - 152, y: p.y - 28, width: 304, height: 56),
      value: Attachment.safeName(url.lastPathComponent), asset: try storeAttachment(url))
  }
  func replaceAttachment(_ t: Item) {
    pickFiles([.item]) { [self] urls in if let url = urls.first { replaceAttachment(t, by: url) } }
  }
  func replaceAttachment(_ t: Item, by url: URL) {
    if readOnly { return refuse() }
    if page.fixed(t) || page.courseFixed(t) {
      error = "Dieser Anhang ist gesperrt und lässt sich nicht ersetzen."
      return
    }
    do {
      let asset = try storeAttachment(url)
      changeMedia(t.id) {
        // The same kind of file is a new version and keeps its name.
        if (asset as NSString).pathExtension.lowercased() != ($0.asset as NSString).pathExtension.lowercased() {
          $0.value = Attachment.safeName(url.lastPathComponent)
        }
        $0.asset = asset
      }
      notice = "Neue Fassung eingesetzt"
    } catch { self.error = error.localizedDescription }
  }
}

#if os(macOS)
  extension Attachment {
    // Installed programs for this kind of file, the usual one first.
    static func programs(for t: Item) -> [(name: String, url: URL)] {
      guard let type = UTType(filenameExtension: (name(t) as NSString).pathExtension) else { return [] }
      let first = NSWorkspace.shared.urlForApplication(toOpen: type)
      let all = NSWorkspace.shared.urlsForApplications(toOpen: type).filter { $0 != first }
        .map { (FileManager.default.displayName(atPath: $0.path), $0) }
        .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
      let list = (first.map { [(FileManager.default.displayName(atPath: $0.path), $0)] } ?? []) + all
      return list.filter { Bundle(url: $0.1)?.bundleIdentifier != Bundle.main.bundleIdentifier }
        .map { (($0.0 as NSString).pathExtension == "app" ? ($0.0 as NSString).deletingPathExtension : $0.0, $0.1) }
    }
  }
  extension Canvas {
    func addFileItems(_ menu: NSMenu) {
      guard m.selected.count == 1, let t = m.selected.first, t.kind == .file else { return }
      func item(_ title: String, _ action: Selector, _ app: URL? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        i.representedObject = app
        return i
      }
      menu.addItem(.separator())
      if (try? m.attachmentFile(t)).map({ !Attachment.runs($0, Attachment.name(t)) }) == true {
        menu.addItem(item("Öffnen", #selector(openAttachment)))
        let with = NSMenuItem(title: "Öffnen mit …", action: nil, keyEquivalent: "")
        with.submenu = NSMenu()
        for p in Attachment.programs(for: t) { with.submenu!.addItem(item(p.name, #selector(openAttachment), p.url)) }
        if with.submenu!.numberOfItems > 0 { menu.addItem(with) }
      }
      menu.addItem(item("Sichern …", #selector(storeAttachment)))
      if !m.readOnly { menu.addItem(item("Neue Fassung einsetzen …", #selector(exchangeAttachment))) }
    }
    @objc func openAttachment(_ sender: NSMenuItem) {
      if let t = m.selected.first { m.files.open(t, with: sender.representedObject as? URL) }
    }
    @objc func storeAttachment() { if let t = m.selected.first { m.saveAttachment(t) } }
    @objc func exchangeAttachment() { if let t = m.selected.first { m.replaceAttachment(t) } }
  }
#endif
