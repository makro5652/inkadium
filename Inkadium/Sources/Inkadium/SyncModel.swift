import CryptoKit
import Foundation

// What this device knows about a notebook on the server. Lives in the library file, so that
// content and state can never drift apart.
struct SyncMark: Codable, Equatable {
  var rev: Int
  var hash: String?  // nil: deleted
}
struct BookSync: Codable, Equatable {
  var account: String, born: Int
  var cursor = 0
  var marks = [String: SyncMark]()
  // Entries this app cannot read, with their revision. They stay untouched on the server and here.
  var later: [String: Int]?
  var reader: String?  // The app that could not read them. Another one tries again.
  static let app = "\(SyncBody.version)-" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")
  var from: Int { reader == Self.app ? cursor : min(cursor, (later?.values.min() ?? .max) - 1) }
}
// One entry on the server. Unknown fields next to the page are not kept: the library has no place for them.
// Raise the version when a new field must not get lost in older apps.
struct SyncBody: Codable {
  static let version = 4
  var v = 1  // 2: a subpage. 3: several sheets. 4: layer styles or brush dynamics. Everything else stays readable for older apps.
  var node: Node?, color: String?
  var page: Sheet?
  var card: Card?
  var order: [UUID]?
  var kind: String { node != nil ? "node" : page != nil ? "page" : card != nil ? "card" : "order" }
  func encoded() throws -> Data {
    let e = JSONEncoder()
    e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    var body = self
    body.v = page?.needsLayers == true ? 4 : page?.sheets != nil ? 3 : page?.parent != nil ? 2 : 1
    return try e.encode(body)
  }
  static func decode(_ data: Data) throws -> SyncBody {
    struct Head: Decodable { var v: Int }
    guard try JSONDecoder().decode(Head.self, from: data).v <= version else {
      throw SchoolError("Ein Heft enthält Neueres. Bitte Inkadium auf diesem Gerät aktualisieren.")
    }
    return try JSONDecoder().decode(SyncBody.self, from: data)
  }
  static func hash(_ data: Data) -> String {
    SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
  }
}
struct SyncRow {
  var id: UUID, rev: Int
  var body: Data?
}
struct SyncPull {
  var book: UUID, since: Int
  var rows: [SyncRow]
}
struct SyncPlan {
  var sets = [(book: UUID, id: UUID, body: SyncBody)]()
  var drops = [UUID: Set<UUID>]()
  var sync: [String: BookSync]
  var bases = [(id: UUID, data: Data)]()
  var copies = 0
  var held = 0  // Entries that wait for a newer app since this round.
}

// Finds out what a notebook consists of. Remembers pages, hashing full ones takes a moment.
// Not thread-safe, used by one sync round at a time.
final class SyncScan {
  private var seen = [UUID: (sheet: Sheet, hash: String)]()

  static func orderID(_ book: UUID) -> UUID { School.stable("Reihenfolge|" + book.uuidString) }
  func bodies(_ lib: Library, _ o: Outline, _ book: UUID) -> [UUID: SyncBody] {
    guard let root = o.nodes[book], o.shelf(book)?.id == book else { return [:] }
    var result = [UUID: SyncBody]()
    var order = [UUID]()
    for var n in o.branch(book) {
      let color = lib.colors?[n.tag]
      n.key = nil
      n.deleted = nil
      if n.id == book { n.parent = nil }
      order.append(n.id)
      result[n.id] = SyncBody(node: n, color: color)
    }
    for i in o.treePages(book) where lib.pages[i].course == nil {
      var s = lib.pages[i]
      s.book = ""
      s.section = nil
      order.append(s.id)
      result[s.id] = SyncBody(page: s)
    }
    for var c in lib.cards ?? [] where c.book == root.tag {
      c.book = ""
      result[c.id] = SyncBody(card: c)
    }
    result[Self.orderID(book)] = SyncBody(order: order)
    return result
  }
  func hash(_ id: UUID, _ body: SyncBody) throws -> String {
    if let s = body.page, let old = seen[id], old.sheet == s { return old.hash }
    let value = SyncBody.hash(try body.encoded())
    if let s = body.page { seen[id] = (s, value) }
    return value
  }

  // Decides for every change from the server what happens here. Own changes always survive.
  func plan(_ lib: Library, _ pulls: [SyncPull], device: String, base: (UUID) -> Data?) throws -> SyncPlan {
    var plan = SyncPlan(sync: lib.sync ?? [:])
    let o = Outline(lib)
    for pull in pulls {
      guard var state = plan.sync[pull.book.uuidString] else { continue }
      let local = bodies(lib, o, pull.book)
      let (found, held) = Self.read(pull, state, o)
      for row in pull.rows where held.contains(row.id) {
        if state.later?[row.id.uuidString] != row.rev { plan.held += 1 }
        state.later = (state.later ?? [:]).merging([row.id.uuidString: row.rev]) { $1 }
        state.reader = BookSync.app
      }
      for row in pull.rows where !held.contains(row.id) {
        let key = row.id.uuidString
        let mark = state.marks[key]
        guard row.rev > (mark?.rev ?? 0) else { continue }
        // Readable now. Whatever waited for it has to be fetched once more.
        if state.later?.removeValue(forKey: key) != nil { state.reader = nil }
        let mine = try local[row.id].map { try hash(row.id, $0) }
        guard let body = found[row.id] else {
          state.marks[key] = SyncMark(rev: row.rev, hash: nil)
          // Changed here after it was deleted elsewhere: stays and is sent again.
          if mine != nil && mine == mark?.hash { plan.drops[pull.book, default: []].insert(row.id) }
          continue
        }
        let clean = try body.encoded()
        let theirs = SyncBody.hash(clean)
        state.marks[key] = SyncMark(rev: row.rev, hash: theirs)
        plan.bases.append((row.id, clean))
        if mine == theirs { continue }
        guard mine != nil, mine != mark?.hash, body.order == nil, let own = local[row.id], own.kind == body.kind else {
          plan.sets.append((pull.book, row.id, body))
          continue
        }
        let before = base(row.id).flatMap { SyncBody.hash($0) == mark?.hash ? $0 : nil }
        let (merged, clash) = try Self.merge(before, try own.encoded(), clean, kind: body.kind)
        plan.sets.append((pull.book, row.id, try SyncBody.decode(merged)))
        if clash, let page = own.page {
          var copy = Library.copies([], [page]).pages[0]
          copy.name += " · Stand vom " + device
          plan.sets.append((pull.book, copy.id, SyncBody(page: copy)))
          plan.copies += 1
        }
      }
      if state.later?.isEmpty == true { state.later = nil }
      if state.later == nil { state.reader = nil }
      state.cursor = max(state.cursor, pull.since)
      plan.sync[pull.book.uuidString] = state
    }
    return plan
  }

  // What can be read, and what has to wait: newer entries and everything inside a container that waits.
  private static func read(_ pull: SyncPull, _ state: BookSync, _ o: Outline) -> ([UUID: SyncBody], Set<UUID>) {
    var found = [UUID: SyncBody]()
    var held = Set((state.later ?? [:]).keys.compactMap { UUID(uuidString: $0) })
    for row in pull.rows where row.rev > (state.marks[row.id.uuidString]?.rev ?? 0) {
      found[row.id] = row.body.flatMap { try? SyncBody.decode($0) }
      if row.body != nil && found[row.id] == nil { held.insert(row.id) } else { held.remove(row.id) }
    }
    while let id = found.first(where: { id, body in
      guard !held.contains(id), let home = body.node?.parent ?? body.page?.node else { return false }
      return held.contains(home) && o.nodes[home] == nil
    })?.key { held.insert(id) }
    return (found, held)
  }

  // Combines two versions that share an origin. Objects of a page are compared one by one.
  static func merge(_ base: Data?, _ mine: Data, _ theirs: Data, kind: String) throws -> (Data, Bool) {
    func read(_ d: Data) throws -> [String: NSObject] {
      try JSONSerialization.jsonObject(with: d) as? [String: NSObject] ?? [:]
    }
    func fields(_ b: [String: NSObject]?, _ m: [String: NSObject], _ t: [String: NSObject]) -> [String: NSObject] {
      var r = t
      for k in Set(m.keys).union(t.keys) {
        if let b, m[k] != b[k], t[k] == b[k] { r[k] = m[k] }
        if b == nil, t[k] == nil { r[k] = m[k] }
      }
      return r
    }
    // Layers that were changed in both places, by name. Whoever moved them decides on the order.
    // The browser and Android do the same. One property changed twice: the server counts.
    func joined(_ b: [[String: NSObject]], _ m: [[String: NSObject]], _ t: [[String: NSObject]]) -> [[String: NSObject]] {
      func names(_ l: [[String: NSObject]]) -> [NSObject?] { l.map { $0["name"] } }
      func find(_ l: [[String: NSObject]], _ name: NSObject?) -> [String: NSObject]? { l.first { $0["name"] == name } }
      let (first, rest) = names(b) == names(t) ? (m, t) : (t, m)
      return (first + rest.filter { find(first, $0["name"]) == nil }).compactMap { x in
        let (old, own, other) = (find(b, x["name"]), find(m, x["name"]), find(t, x["name"]))
        if let own, let other { return fields(old, own, other) }
        return old == x ? nil : x  // Deleted in one place, unless the other one changed it.
      }
    }
    let b = try base.map(read)
    let m = try read(mine)
    let t = try read(theirs)
    var result = fields(b, m, t)
    var clash = false
    var repapered = false  // The two versions have other paper or another number of sheets.
    if let mi = m[kind] as? [String: NSObject], let ti = t[kind] as? [String: NSObject] {
      let bi = b?[kind] as? [String: NSObject]
      var inner = fields(bi, mi, ti)
      if kind == "page" {
        if let ml = mi["layers"] as? [[String: NSObject]], let tl = ti["layers"] as? [[String: NSObject]],
          mi["layers"] != bi?["layers"], ti["layers"] != bi?["layers"]
        {
          inner["layers"] = joined(bi?["layers"] as? [[String: NSObject]] ?? [], ml, tl) as NSArray
        }
        func list(_ d: [String: NSObject]?) -> [[String: NSObject]] { d?["items"] as? [[String: NSObject]] ?? [] }
        func table(_ d: [String: NSObject]?) -> [NSObject: [String: NSObject]] {
          Dictionary(list(d).compactMap { i in i["id"].map { ($0, i) } }, uniquingKeysWith: { a, _ in a })
        }
        // Hidden in one place stays hidden, whatever the other place hid or showed besides.
        func off(_ d: [String: NSObject]?) -> [String] { d?["off"] as? [String] ?? [] }
        let (bo, mo, to) = (off(bi), off(mi), off(ti))
        if mi["off"] != bi?["off"], ti["off"] != bi?["off"] {
          let names = to.filter { !bo.contains($0) || mo.contains($0) } + mo.filter { !bo.contains($0) && !to.contains($0) }
          inner["off"] = names.isEmpty ? nil : names as NSArray
        }
        // A layer with objects was renamed or deleted in one place and changed in the other: nobody can tell where that belongs.
        func on(_ d: [String: NSObject]?) -> Set<String> { Set(list(d).map { $0["layer"] as? String ?? "Notizen" }) }
        func style(_ d: [String: NSObject]?, _ n: String) -> [String: NSObject]? {
          (d?["layers"] as? [[String: NSObject]])?.first { $0["name"] as? String == n }
        }
        let (mn, tn) = (on(mi), on(ti))
        clash = on(bi).contains { n in
          let own = mn.contains(n) || style(mi, n) != nil
          if own == (tn.contains(n) || style(ti, n) != nil) { return false }
          let kept = own ? mi : ti
          return style(kept, n) != style(bi, n) || off(kept).contains(n) != bo.contains(n)
        }
        let (bt, mt, tt) = (table(bi), table(mi), table(ti))
        var items = [[String: NSObject]]()
        for theirs in list(ti) {
          guard let id = theirs["id"] else { continue }
          let before = bt[id]
          if let own = mt[id] {
            if own == theirs || own == before {
              items.append(theirs)
            } else if theirs == before {
              items.append(own)
            } else {
              clash = true
              items.append(theirs)
            }
          } else if before == nil || before != theirs {
            items.append(theirs)  // New there, or changed there after it was deleted here.
          }
        }
        for own in list(mi) {
          guard let id = own["id"], tt[id] == nil else { continue }
          if bt[id] == nil || bt[id] != own { items.append(own) }
        }
        inner["items"] = items as NSArray
        repapered = mi["paper"] != ti["paper"] || mi["sheets"] != ti["sheets"]
      }
      result[kind] = inner as NSDictionary
    }
    // What one of the two versions hides is never shown by combining them, whatever was renamed or moved.
    func conceal(_ d: [String: NSObject]) -> [String: NSObject] {
      guard kind == "page", var page = d["page"] as? [String: NSObject], var items = page["items"] as? [[String: NSObject]] else { return d }
      func flag(_ i: [String: NSObject]) -> Bool { i["hidden"] as? Bool == true }
      func tape(_ i: [String: NSObject]) -> Bool { i["role"] as? String == "klebeband" && i["kind"] as? String == "Rechteck" }
      func layer(_ i: [String: NSObject]) -> String { i["layer"] as? String ?? "Notizen" }
      func hidden(_ v: [String: NSObject]?) -> (ids: Set<NSObject>, all: Set<NSObject>) {
        let p = v?["page"] as? [String: NSObject], off = Set(p?["off"] as? [String] ?? [])
        let list = p?["items"] as? [[String: NSObject]] ?? []
        return (Set(list.filter { flag($0) || !tape($0) && off.contains(layer($0)) }.compactMap { $0["id"] }), Set(list.compactMap { $0["id"] }))
      }
      let (hb, hm, ht) = (hidden(b), hidden(m), hidden(t))
      // Shown again in one place counts, as long as the other did not hide it anew.
      let need = hm.ids.intersection(ht.ids).union(hm.ids.union(ht.ids).subtracting(hb.ids))
      var off = page["off"] as? [String] ?? []
      let shown = items.indices.filter { i in
        items[i]["id"].map(need.contains) == true && !flag(items[i]) && (tape(items[i]) || !off.contains(layer(items[i])))
      }
      if shown.isEmpty { return d }
      // A layer goes off as a whole if all on it was hidden. Else only the objects that were.
      let whole = Set(shown.map { layer(items[$0]) }).filter { name in
        items.allSatisfy { tape($0) || layer($0) != name || $0["id"].map(need.contains) == true }
      }
      for i in shown {
        if tape(items[i]) || !whole.contains(layer(items[i])) { items[i]["hidden"] = true as NSNumber } else if !off.contains(layer(items[i])) { off.append(layer(items[i])) }
      }
      page["items"] = items as NSArray
      if !off.isEmpty { page["off"] = off as NSArray }
      var d = d
      d["page"] = page as NSDictionary
      return d
    }
    let merged = try JSONSerialization.data(withJSONObject: conceal(result))
    // Nothing written in one place may end up beside the paper of the other. Then this version becomes a copy.
    if repapered, let page = try? SyncBody.decode(merged).page, !page.onSheets {
      let kept = conceal(t)
      return (kept == t ? theirs : try JSONSerialization.data(withJSONObject: kept), true)
    }
    return (merged, clash)
  }
}

extension Library {
  mutating func apply(_ plan: SyncPlan) {
    var list = nodes ?? []
    var bin = trashNodes ?? []
    let ids = Set(plan.sets.map(\.id))
    for (book, id, body) in plan.sets {
      guard var n = body.node else { continue }
      if let i = list.firstIndex(where: { $0.id == id }) {
        n.key = list[i].key
        if id == book { n.parent = list[i].parent }
        list[i] = n
      } else {
        if let old = bin.first(where: { $0.id == id }) {
          n.key = old.key
          if id == book { n.parent = old.parent }
        }
        list.append(n)
      }
      if let color = body.color { colors = (colors ?? [:]).merging([n.tag: color]) { _, new in new } }
    }
    bin.removeAll { n in ids.contains(n.id) && list.contains { $0.id == n.id } }
    // Containers that were archived here, but hold something that changed elsewhere.
    var known = Set(list.map(\.id))
    func reach(_ id: UUID?, _ book: UUID) -> UUID {
      guard let id else { return book }
      var next: UUID? = id
      while let i = next, !known.contains(i) {
        guard var n = bin.first(where: { $0.id == i }) else { break }
        bin.removeAll { $0.id == i }
        n.deleted = nil
        if i == book, let p = n.parent, !known.contains(p) { n.parent = nil }
        list.append(n)
        known.insert(i)
        next = n.parent
      }
      if !known.contains(book) {
        list.append(Node(id: book, kind: .book, title: "Wiederhergestellt"))
        known.insert(book)
      }
      return known.contains(id) ? id : book
    }
    for (book, id, body) in plan.sets where body.node != nil && id != book {
      if let i = list.firstIndex(where: { $0.id == id }) { list[i].parent = reach(list[i].parent, book) }
    }
    var places = Dictionary(pages.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
    for (book, id, body) in plan.sets {
      guard var s = body.page else { continue }
      s.arrangeLayers()  // Merging appends new objects at the end.
      s.node = reach(s.node, book)
      if let i = places[id] {
        pages[i] = s
      } else {
        places[id] = pages.count
        pages.append(s)
      }
    }
    trash?.removeAll { ids.contains($0.id) }
    // Deletions. A container stays as long as something in it stays.
    nodes = list
    trashNodes = bin
    var o = Outline(self)
    for (book, gone) in plan.drops {
      let out = Set(pages.filter { gone.contains($0.id) && o.shelf($0.node)?.id == book }.map(\.id))
      trash = (trash ?? []) + pages.filter { out.contains($0.id) }
      pages.removeAll { out.contains($0.id) }
      cards?.removeAll { gone.contains($0.id) }
      o = Outline(self)
      var left = Set(o.branch(book).map(\.id).filter(gone.contains))
      if o.shelf(book)?.id != book { left = [] }
      let used = Set(pages.compactMap(\.node))
      while let keep = left.first(where: { id in
        used.contains(id) || (o.children[id] ?? []).contains { !left.contains($0.id) }
      }) { left.remove(keep) }
      for var n in nodes ?? [] where left.contains(n.id) {
        n.deleted = n.parent.map(left.contains) == true ? nil : .now
        trashNodes = (trashNodes ?? []) + [n]
      }
      nodes?.removeAll { left.contains($0.id) }
    }
    for (book, id, body) in plan.sets {
      if var c = body.card, let tag = nodes?.first(where: { $0.id == book })?.tag {
        c.book = tag
        if let i = cards?.firstIndex(where: { $0.id == id }) { cards![i] = c } else { cards = (cards ?? []) + [c] }
      }
    }
    if trash?.isEmpty == true { trash = nil }
    if trashNodes?.isEmpty == true { trashNodes = nil }
    if pages.isEmpty { pages = [Sheet()] }
    for (book, _, body) in plan.sets { if let order = body.order { arrange(book, order) } }
    adopt()
  }
  // Sorts a notebook. What the list does not know stays behind its neighbour.
  private mutating func arrange(_ book: UUID, _ order: [UUID]) {
    let rank = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
    let o = Outline(self)
    func sorted<T: Identifiable>(_ list: [T], _ slots: [Int]) -> [T] where T.ID == UUID {
      var last = -1
      let ranked = slots.map { i in
        last = rank[list[i].id] ?? last
        return (last, i)
      }.sorted { $0 < $1 }
      var result = list
      for (slot, item) in zip(slots, ranked) { result[slot] = list[item.1] }
      return result
    }
    let inside = Set(o.branch(book).map(\.id))
    nodes = sorted(nodes ?? [], (nodes ?? []).indices.filter { nodes![$0].id != book && inside.contains(nodes![$0].id) })
    pages = sorted(pages, o.treePages(book).sorted())
  }
}
extension Sheet {
  // Names of all media a page needs.
  var media: Set<String> {
    func walk(_ list: [Item]) -> [String] {
      list.flatMap { [$0.asset, $0.recordingID ?? ""] + walk(($0.marks ?? [:]).values.flatMap { $0 }) }
    }
    return Set(walk(items).filter { !$0.isEmpty && $0 != Board.linkMark && !$0.contains("/") && !$0.hasPrefix(".") })
  }
}
