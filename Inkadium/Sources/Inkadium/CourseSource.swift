import Foundation

// The editable page of a course on the server, so every device of every teacher of the course can go on with it.
// The class only ever gets pictures. Private objects and recordings return to the same account only.
struct SourceParts {
  var shared: Sheet
  var own: Sheet?  // The whole page, if something in it is not for the other teachers.
  // A file, say a PDF, with private and shared parts. It cannot be split, so the original stays with its author.
  var closed: Bool
  var media: Set<String> { closed ? [] : shared.media }
  var ownMedia: Set<String> { (own?.media ?? []).subtracting(media) }

  init(_ s: Sheet, _ items: [Item]) {
    var full = s
    full.items = items
    full.course = nil
    full.node = nil
    full.parent = nil
    full.section = nil
    full.assignment = nil
    full.sourcePage = nil
    full.book = ""
    shared = full
    shared.star = nil
    shared.tags = nil
    shared.items = items.filter { !Self.personal($0) }.map {
      var t = $0
      t.recordingID = nil
      t.second = nil
      t.extra = nil
      t.marks = Self.plain(t.marks)
      return t
    }
    let secret = items.filter(Self.personal)
    // Nobody knows what a newer app keeps in there. The own part has it.
    shared.extra = nil
    // The name of a layer can give away what only private objects lie on.
    let hidden = Self.layers(secret).subtracting(Self.layers(shared.items))
    shared.layers?.removeAll { hidden.contains($0.name) }
    shared.off?.removeAll(where: hidden.contains)
    if secret.contains(where: { $0.kind == .pdf }) { shared.pdfText = nil }
    closed = !Set(secret.map(\.asset)).subtracting([""]).isDisjoint(with: shared.media)
    own = shared == full ? nil : full
  }
  static func personal(_ t: Item) -> Bool { t.hidden || t.kind == .audio }
  private static func plain(_ marks: [Int: [Item]]?) -> [Int: [Item]]? {
    marks?.mapValues { $0.map { var t = $0; t.extra = nil; return t } }
  }
  private static func layers(_ items: [Item]) -> Set<String> { Set(items.map { $0.layer ?? "Notizen" }) }

  // Somebody else went on with the page: their state, plus what only this account has.
  static func combine(_ shared: Sheet, _ own: Sheet) -> Sheet {
    var s = shared
    s.star = own.star
    if own.items.contains(where: { personal($0) && $0.kind == .pdf }) { s.pdfText = own.pdfText }
    s.tags = own.tags
    s.extra = own.extra ?? s.extra
    let mine = Dictionary(own.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for i in s.items.indices {
      guard let old = mine[s.items[i].id] else { continue }
      s.items[i].extra = old.extra ?? s.items[i].extra
      if s.items[i].marks == plain(old.marks) { s.items[i].marks = old.marks }
      guard let recording = old.recordingID else { continue }
      s.items[i].recordingID = recording
      s.items[i].second = old.second
    }
    s.items.removeAll { mine[$0.id].map(personal) == true }
    // Layers of private objects only, back above the one they lay on.
    let secret = layers(own.items.filter(personal))
    if s.layers != nil {
      for (i, l) in (own.layers ?? []).enumerated() where secret.contains(l.name) && s.style(l.name) == nil {
        let under = own.layers![..<i].last { s.style($0.name) != nil }
        let at = s.layers!.firstIndex { $0.name == under?.name }.map { $0 + 1 } ?? 0
        s.layers!.insert(l, at: at)
      }
    }
    let off = (own.off ?? []).filter { secret.contains($0) && s.off?.contains($0) != true }
    if !off.isEmpty { s.off = (s.off ?? []) + off }
    // Back to the place above the object that was below it.
    var below: UUID?
    for t in own.items {
      if personal(t) {
        let at = below.flatMap { id in s.items.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        s.items.insert(t, at: at)
        below = t.id
      } else if s.items.contains(where: { $0.id == t.id }) {
        below = t.id
      }
    }
    return s
  }
}

extension CoursePage {
  var template: Bool { tag.staff && (tag.area == "library" || tag.area == "prep") }
  // Editable here, but other devices cannot go on with it yet.
  var unsent: Bool { template && original && seeded == false }
}
extension School {
  private func remote(_ id: UUID) -> String { id.uuidString.lowercased() }
  // Two accounts of one course on the same device have pages with the same id.
  func spot(_ board: Board, _ id: UUID) -> Int? {
    board.lib.pages.firstIndex { $0.id == id && ($0.course == nil || $0.course?.tag.account == account) }
  }
  // The picture becomes the base of a new original, for pages made in the browser or whose device is gone.
  func adopt(_ board: Board, _ id: UUID) {
    guard sources, let i = spot(board, id), let c = board.lib.pages[i].course, c.template, !c.original, c.loaded == c.version,
      c.seeded == false
    else { return }
    board.lib.pages[i].course?.original = true
    board.changed()
    act { [self] in try await sync(board) }
  }

  // A page with its original. Without room for that the class still gets the picture.
  func send(_ op: String, _ args: JSON, _ board: Board, _ s: Sheet) async throws -> (answer: JSON, seeded: Bool) {
    if sources, unseeded[s.id] == nil {
      do {
        let source = try await source(board, s, known: op != "createNode")
        return (try await call(op, args.merging(["source": source]) { $1 }), true)
      } catch where SchoolError.refused(error) {
        unseeded[s.id] = error.localizedDescription
      }
    }
    return (try await call(op, args), false)
  }
  // For pages from before, and after an older app changed them. The class does not notice.
  func seed(_ board: Board, _ s: Sheet) async throws {
    guard sources, let c = s.course, c.unsent, unseeded[s.id] == nil else { return }
    do {
      let source = try await source(board, s, known: true)
      _ = try await call("putSource", ["id": remote(s.id), "rev": c.rev, "source": source])
    } catch where SchoolError.refused(error) {
      unseeded[s.id] = error.localizedDescription
      return
    }
    guard let i = spot(board, s.id), board.lib.pages[i].course?.rev == c.rev else { return }
    board.lib.pages[i].course?.seeded = true
    board.changed()
  }
  private func source(_ board: Board, _ s: Sheet, known: Bool) async throws -> JSON {
    let parts = SourceParts(s, board.ownItems(s))
    let folder = board.assets, files = files
    let (shared, own) = (parts.media, parts.ownMedia)
    // Still growing. The page goes out again when the recording is done.
    let growing = board.recorder?.url.lastPathComponent
    if let growing, shared.union(own).contains(growing) { late.insert(s.id) }
    var hashes = try await Task.detached(priority: .utility) {
      try files.hashes(shared.union(own).filter { $0 != growing }, folder)
    }.value
    func list(_ names: Set<String>) -> [JSON] { names.sorted().compactMap { n in hashes[n].map { ["name": n, "hash": $0] } } }
    var (there, mine) = (Set<String>(), Set<String>())
    if known, !shared.union(own).isEmpty {
      let d = try await call("sourceFiles", ["id": remote(s.id)])
      there = Set(d.rows("files").map { $0.text("hash") })
      mine = Set(d.rows("own").map { $0.text("hash") })
      // Missing on this device, but not on the server.
      for (rows, names) in [(d.rows("files"), shared), (d.rows("own"), own)] {
        for f in rows where names.contains(f.text("name")) && hashes[f.text("name")] == nil { hashes[f.text("name")] = f.text("hash") }
      }
    }
    let wanted = Set(shared.compactMap { hashes[$0] }).subtracting(there).union(Set(own.compactMap { hashes[$0] }).subtracting(mine))
    if !wanted.isEmpty {
      let d = try await call("blobs", ["hashes": Array(wanted)])
      let names = Dictionary(hashes.map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
      for m in d.rows("missing") {
        guard let name = names[m.text("hash")] else { continue }
        try await sendFile(
          folder.appendingPathComponent(name), m.text("hash"), m["offset"] as? Int ?? 0, d["chunk"] as? Int ?? 8 << 20)
      }
    }
    func text(_ s: Sheet) throws -> String { String(decoding: try SyncBody(page: s).encoded(), as: UTF8.self) }
    var result: JSON = ["body": parts.closed ? "" : try text(parts.shared), "files": list(shared)]
    if let page = parts.own { result["own"] = ["body": try text(page), "files": list(own)] as JSON }
    return result
  }

  // False: only the picture can be shown.
  func loadSource(_ board: Board, _ id: UUID) async throws -> Bool {
    let d: JSON, page: Sheet
    do {
      d = try await call("source", ["id": remote(id)])
      func sheet(_ d: JSON) throws -> Sheet {
        guard let s = try SyncBody.decode(Data(d.text("body").utf8)).page else { throw SchoolError("Seite unlesbar.") }
        var l = Library()
        l.pages = [s]
        // One bad name would make every later backup fail.
        guard Backup.media(l).allSatisfy(Backup.safe) else { throw SchoolError("Seite unlesbar.") }
        return s
      }
      let own = d["own"] as? JSON
      if let own, own["current"] as? Bool == true {
        page = try sheet(own)
      } else {
        let shared = try sheet(d)
        // Another teacher names a file without having sent it: a file of this device must not go out for that.
        let listed = Set(d.rows("files").map { $0.text("name") })
        guard !shared.media.contains(where: { !listed.contains($0) && FileManager.default.fileExists(atPath: board.assets.appendingPathComponent($0).path) })
        else { throw SchoolError("Eine Datei passt nicht zur Seite.") }
        page = try own.map { SourceParts.combine(shared, try sheet($0)) } ?? shared
      }
      let needed = page.media
      for (rows, more) in [(d.rows("files"), "&node=" + remote(id)), (own?.rows("files") ?? [], "")] {
        for f in rows {
          let (name, hash) = (f.text("name"), f.text("hash"))
          let file = board.assets.appendingPathComponent(name)
          guard needed.contains(name) else { continue }
          if FileManager.default.fileExists(atPath: file.path) {
            // Never another file under the same name: it would be sent along with the next change.
            let (files, folder) = (files, board.assets)
            guard try await Task.detached(operation: { try files.hashes([name], folder) }).value[name] == hash else {
              throw SchoolError("Eine Datei passt nicht zur Seite.")
            }
            continue
          }
          let tmp = try await loadBlob(hash, more)
          defer { try? FileManager.default.removeItem(at: tmp) }
          guard try await Task.detached(operation: { try MediaIndex.hash(tmp) }).value == hash else {
            throw SchoolError("Eine Datei kam beschädigt an.")
          }
          try? FileManager.default.moveItem(at: tmp, to: file)
          guard FileManager.default.fileExists(atPath: file.path) else { throw SchoolError("Eine Datei ließ sich nicht speichern. Ist noch Platz frei?") }
          Attachment.quarantine(file)
        }
      }
    } catch let error where error is SchoolError || error is DecodingError {
      if let rev = spot(board, id).flatMap({ board.lib.pages[$0].course?.rev }) { unreadable[id] = rev }
      return false
    }
    guard !board.editingInline, board.canvas?.draft == nil, let i = spot(board, id),
      var c = board.lib.pages[i].course, !c.original
    else { return true }
    let old = board.lib.pages[i]
    var s = page
    s.id = id
    s.node = old.node
    s.parent = old.parent
    s.book = old.book
    s.section = old.section
    s.star = old.star ?? page.star
    s.tags = old.tags ?? page.tags
    c.title = d.text("title")
    s.name = c.title
    c.original = true
    c.seeded = true
    c.rev = d["rev"] as? Int ?? c.rev
    c.shown = c.rev
    c.version = d["version"] as? Int ?? c.version
    c.loaded = c.version
    c.aside = []
    s.course = c
    s.arrangeLayers()
    let signature = try board.courseSignature(s)
    s.course?.signature = signature
    board.lib.pages[i] = s
    // Older steps would bring back the state from before.
    board.past = []
    board.future = []
    if id == board.page.id {
      board.selection = []
      if old.course?.loaded == nil && old.items.isEmpty { board.standardView() }
      board.canvas?.needsDisplay = true
    }
    board.changed()
    return true
  }
}
