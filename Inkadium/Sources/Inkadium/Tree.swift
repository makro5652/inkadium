import SwiftUI

enum NodeKind: String, Codable, CaseIterable {
  case book = "Heft"
  case folder = "Ordner"
  case section = "Abschnitt"
  var icon: String {
    switch self {
    case .book: return "book.closed"
    case .folder: return "folder"
    case .section: return "bookmark"
    }
  }
  func accepts(_ kind: NodeKind) -> Bool { self != .section }
}
// Names are typed where they stand, as in OneNote. No window opens for them.
enum Naming: Equatable {
  case create(NodeKind, UUID?), rename(UUID)
  private static let draft = UUID()
  var row: UUID { if case .rename(let id) = self { id } else { Self.draft } }
}
struct Node: Identifiable, Codable, Equatable {
  var id = UUID()
  var parent: UUID?
  var kind: NodeKind
  var title: String
  // Fixed name of books from before 0.13. Colors, cards, pins and courses refer to the tag.
  var key: String?
  var deleted: Date?  // Set on the top node of an archived branch.
  var course: CourseTag?
  var tag: String { key ?? id.uuidString }
}
enum Pick: Equatable {
  case link
  case move(UUID)
}

// Lookup tables for one state of the library. Order follows the lists: pages first, then nodes.
struct Outline {
  var nodes = [UUID: Node]()
  var children = [UUID?: [Node]]()
  var pages = [UUID: [Int]]()  // Subpages directly behind their page.
  var subpages = [UUID: [Int]]()
  var levels = [Int: Int]()  // Depth of subpages.
  private var holders = [UUID: UUID]()  // Subpage to the page above it.
  init(_ lib: Library) {
    for n in lib.nodes ?? [] {
      nodes[n.id] = n
      children[n.parent, default: []].append(n)
    }
    for (i, s) in lib.pages.enumerated() {
      if let id = s.node { pages[id, default: []].append(i) }
    }
    if lib.pages.contains(where: { $0.parent != nil }) { nest(lib.pages) }
  }
  private mutating func nest(_ all: [Sheet]) {
    let places = Dictionary(all.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
    for (node, list) in pages {
      func parent(_ i: Int) -> Int? {
        guard all[i].course == nil, let p = all[i].parent.flatMap({ places[$0] }), p != i,
          all[p].node == node, all[p].course == nil else { return nil }
        return p
      }
      var top = [Int]()
      var below = [Int: [Int]]()
      for i in list {
        if let p = parent(i) { below[p, default: []].append(i) } else { top.append(i) }
      }
      guard !below.isEmpty else { continue }
      var result = [Int]()
      var seen = Set<Int>()
      func add(_ i: Int, _ level: Int) {
        guard seen.insert(i).inserted else { return }
        result.append(i)
        if level > 0 { levels[i] = level }
        let inside = (below[i] ?? []).filter { !seen.contains($0) }
        if !inside.isEmpty { subpages[all[i].id] = inside }
        for j in inside {
          holders[all[j].id] = all[i].id
          add(j, level + 1)
        }
      }
      for i in top { add(i, 0) }
      // Two devices can make pages each other's subpage. The first one of such a ring stands on its own.
      for i in list { add(i, 0) }
      pages[node] = result
    }
  }
  // Pages above a subpage, the nearest first.
  func above(_ id: UUID) -> [UUID] {
    var result = [UUID]()
    var next = id
    while let p = holders[next] {
      result.append(p)
      next = p
    }
    return result
  }
  // From the top level down to the node itself.
  func chain(_ id: UUID?) -> [Node] {
    var result = [Node]()
    var seen = Set<UUID>()
    var next = id
    while let id = next, let n = nodes[id], seen.insert(id).inserted {
      result.append(n)
      next = n.parent
    }
    return result.reversed()
  }
  // The outermost book. Pages in folders outside of books use the topmost folder.
  func shelf(_ id: UUID?) -> Node? {
    let path = chain(id)
    return path.first { $0.kind == .book } ?? path.first
  }
  // Outermost books, and top folders with pages of their own, in the order of the book list.
  var shelves: [Node] {
    (children[nil] ?? []).flatMap { branch($0.id) }.filter { n in
      shelf(n.id)?.id == n.id && (n.kind == .book || pages[n.id]?.isEmpty == false)
    }
  }
  func branch(_ id: UUID) -> [Node] {
    guard let n = nodes[id] else { return [] }
    return [n] + (children[id] ?? []).flatMap { branch($0.id) }
  }
  func treePages(_ id: UUID) -> [Int] { branch(id).flatMap { pages[$0.id] ?? [] } }
  func path(_ id: UUID?) -> String { chain(id).map(\.title).joined(separator: " › ") }
}

extension Library {
  // Gives every page a place and derives book and section from it.
  @discardableResult mutating func adopt() -> Bool {
    var list = nodes ?? []
    var known = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var dirty = nodes == nil
    for i in list.indices {
      var seen: Set<UUID> = [list[i].id]
      var next = list[i].parent
      while let id = next {
        guard let parent = known[id], seen.insert(id).inserted else {
          if known[id] == nil && id != list[i].parent { break }
          list[i].parent = nil
          known[list[i].id] = list[i]
          dirty = true
          break
        }
        next = parent.parent
      }
    }
    var tags = Dictionary(list.map { ($0.tag, $0.id) }, uniquingKeysWith: { a, _ in a })
    var sections = [String: UUID]()
    for n in list where n.kind == .section {
      let name = (n.parent?.uuidString ?? "") + n.title
      if sections[name] == nil { sections[name] = n.id }
    }
    for i in pages.indices {
      if let id = pages[i].node, known[id] != nil { continue }
      var tag = pages[i].book
      if tags[tag] == nil && UUID(uuidString: tag) != nil { tag = "Wiederhergestellt" }
      let book: UUID
      if let id = tags[tag] {
        book = id
      } else {
        let n = Node(kind: .book, title: tag, key: tag)
        list.append(n)
        known[n.id] = n
        tags[tag] = n.id
        book = n.id
      }
      pages[i].node = book
      if let title = pages[i].section, !title.isEmpty, known[book]?.kind != .section {
        let name = book.uuidString + title
        if sections[name] == nil {
          let n = Node(parent: book, kind: .section, title: title)
          list.append(n)
          known[n.id] = n
          sections[name] = n.id
        }
        pages[i].node = sections[name]
      }
      dirty = true
    }
    if dirty { nodes = list }
    let outline = Outline(self)
    var places = [UUID: (book: String, section: String?)]()
    for n in list {
      places[n.id] = (outline.shelf(n.id)?.tag ?? n.tag, n.kind == .section ? n.title : nil)
    }
    for i in pages.indices {
      guard let id = pages[i].node, let place = places[id],
        pages[i].book != place.book || pages[i].section != place.section
      else { continue }
      pages[i].book = place.book
      pages[i].section = place.section
      dirty = true
    }
    // Subpages stand behind their page in the file too, so they keep their place when it is deleted.
    if !outline.subpages.isEmpty {
      let old = pages
      for list in outline.pages.values {
        for (slot, i) in zip(list.sorted(), list) where slot != i {
          pages[slot] = old[i]
          dirty = true
        }
      }
    }
    return dirty
  }
  mutating func relabel(_ target: UUID, _ title: String) {
    let value = NodeLink.string(target)
    for i in pages.indices {
      for j in pages[i].items.indices
      where pages[i].items[j].value == value && pages[i].items[j].label != title {
        pages[i].items[j].label = title
      }
    }
  }
  // New identities for a copied branch. Links inside the copy lead to the copies.
  static func copies(_ nodes: [Node], _ pages: [Sheet]) -> (
    nodes: [Node], pages: [Sheet], map: [UUID: UUID]
  ) {
    var map = [UUID: UUID]()
    for id in nodes.map(\.id) + pages.map(\.id) { map[id] = UUID() }
    let list = nodes.map { old in
      var n = old
      n.id = map[old.id]!
      n.key = nil
      n.course = nil
      n.parent = old.parent.map { map[$0] ?? $0 }
      return n
    }
    let sheets = pages.map { old in
      var s = old
      s.id = map[old.id]!
      s.node = old.node.map { map[$0] ?? $0 }
      s.parent = old.parent.map { map[$0] ?? $0 }
      s.assignment = nil
      s.course = nil
      for i in s.items.indices {
        if let id = NodeLink.target(s.items[i].value), let copy = map[id] {
          s.items[i].value = NodeLink.string(copy)
        }
      }
      return s
    }
    return (list, sheets, map)
  }
}

enum NodeLink {
  // Old name on purpose: links in existing notebooks and on the server start with it.
  static let prefix = "notizwerk://"
  static func string(_ id: UUID) -> String { prefix + id.uuidString }
  static func target(_ value: String) -> UUID? {
    guard value.hasPrefix(prefix) else { return nil }
    return UUID(uuidString: String(value.dropFirst(prefix.count)))
  }
}

extension Board {
  var outline: Outline {
    if let cachedOutline { return cachedOutline }
    let o = Outline(lib)
    cachedOutline = o
    return o
  }
  func bookNode(_ tag: String) -> Node? { lib.nodes?.first { $0.tag == tag } }
  func bookTitle(_ tag: String) -> String { bookNode(tag)?.title ?? tag }
  func treePages(_ tag: String) -> [Int] {
    guard let n = bookNode(tag) else { return lib.pages.indices.filter { lib.pages[$0].book == tag } }
    return outline.treePages(n.id)
  }

  func adopt() {
    var copy = lib
    guard copy.adopt() else { return }
    let open = lib.pages.indices.contains(current) ? page.id : nil
    lib = copy
    if let open, let i = lib.pages.firstIndex(where: { $0.id == open }), i != current { current = i }
  }
  // One undo step for changes to the tree. The open page stays open if it still exists.
  func rearrange(open: UUID? = nil, _ change: (inout Library) -> Void) {
    finishInline()
    checkpoint()
    let id = open ?? page.id
    var next = lib
    change(&next)
    next.adopt()
    guard let target = next.pages.firstIndex(where: { $0.id == id }) ?? next.pages.indices.first
    else { return }
    if next.pages[target].id != page.id {
      positions[page.id] = (scale, offset)
      stop()
      selection = []
      annotationID = nil
    }
    let moved = next.pages[target].id != page.id
    current = 0
    lib = next
    current = target
    if moved {
      place = page.node
      showPosition()
      handAfterTurn()
    }
    changed()
  }
  func showPosition() {
    if let v = positions[page.id] {
      scale = v.0
      offset = v.1
      edge = PanEdge()
    } else {
      standardView()
    }
  }

  @discardableResult
  func newNode(_ kind: NodeKind, _ title: String, in parent: UUID?) -> UUID? {
    let parent = landing(parent)
    guard parent == nil || outline.nodes[parent!]?.kind.accepts(kind) == true else { return nil }
    if mayWrite(parent), courseTag(parent) != nil {
      guard courseCall != nil else {
        error = "Zum Ändern der Kursgliederung bitte im Kurs anmelden."
        return nil
      }
      let n = Node(parent: parent, kind: kind, title: title)
      rearrange { $0.nodes = ($0.nodes ?? []) + [n] }
      courseChanged?()
      return n.id
    }
    let n = Node(parent: parent, kind: kind, title: title)
    // Books and sections start with a page, folders stay empty.
    var s = like(Sheet())
    s.node = n.id
    rearrange(open: kind == .folder ? nil : s.id) {
      $0.nodes = ($0.nodes ?? []) + [n]
      if kind != .folder { $0.pages.append(s) }
    }
    return n.id
  }
  func renameNode(_ id: UUID, _ title: String) {
    if let t = lib.nodes?.first(where: { $0.id == id })?.course, t.area != nil {
      if t.writable && !t.fixed && !t.heading { course("renameNode", id, ["title": title]) }
      return
    }
    rearrange {
      guard let i = $0.nodes?.firstIndex(where: { $0.id == id }) else { return }
      $0.nodes![i].title = title
      $0.relabel(id, title)
    }
  }
  func renamePage(_ title: String, of id: UUID? = nil) {
    let id = id ?? page.id
    guard let p = lib.pages.first(where: { $0.id == id }) else { return }
    if let c = p.course, !(c.original && c.tag.staff) {
      if c.tag.writable && !c.tag.fixed {
        if id == page.id, page.titleItem.map({ $0.value != title }) == true { edit { $0.setTitle(title) } }
        course("renameNode", id, ["title": title])
      }
      return
    }
    rearrange {
      guard let i = $0.pages.firstIndex(where: { $0.id == id }) else { return }
      $0.pages[i].name = title
      $0.pages[i].setTitle(title)
      $0.relabel(id, title)
    }
  }

  func canMove(_ id: UUID, to parent: UUID?) -> Bool {
    if canMoveCourse(id, to: parent) == false { return false }
    let o = outline
    if let n = o.nodes[id] {
      guard let parent else { return n.kind != .section }
      return o.nodes[parent]?.kind.accepts(n.kind) == true
        && !o.chain(parent).contains { $0.id == id }
    }
    return parent != nil && o.nodes[parent!] != nil && lib.pages.contains { $0.id == id }
  }
  // Moves a page or node to the end of a container or in front of a sibling.
  @discardableResult
  func move(
    _ id: UUID, to parent: UUID?, before sibling: UUID? = nil, under page: UUID? = nil, confirmed: Bool = false
  ) -> Bool {
    guard id != sibling, canMove(id, to: parent) else { return false }
    let above = page.map { [$0] + outline.above($0) } ?? sibling.map { outline.above($0) } ?? []
    guard !above.contains(id) else { return false }
    if moveCourse(id, to: parent, before: sibling) { return true }
    // Leaving a synchronised notebook means disappearing from the other devices.
    let o = outline
    if !confirmed, let from = o.shelf(o.nodes[id] == nil ? lib.pages.first { $0.id == id }?.node : id), let to = o.shelf(parent),
      let account = lib.sync?[to.id.uuidString]?.account, let owner = lib.owner(from.id), owner != account
    {
      question = Question(
        title: "„\(to.title)“ wird mit einem anderen Konto abgeglichen. „\(title(of: id) ?? "")“ liegt danach auch dort.",
        button: "Trotzdem verschieben",
        action: { [weak self] in self?.move(id, to: parent, before: sibling, under: page, confirmed: true) })
      return true
    }
    if !confirmed, let from = o.shelf(o.nodes[id] == nil ? lib.pages.first { $0.id == id }?.node : id),
      from.id != id, lib.sync?[from.id.uuidString] != nil, case let to = o.shelf(parent), to?.id != from.id,
      to.map({ lib.sync?[$0.id.uuidString] == nil }) != false
    {
      question = Question(
        title: "„\(to?.title ?? "Oberste Ebene")“ wird nicht abgeglichen. „\(title(of: id) ?? "")“ bleibt dann nur auf diesem Gerät und wandert auf den anderen ins Archiv.",
        button: "Trotzdem verschieben",
        action: { [weak self] in self?.move(id, to: parent, before: sibling, under: page, confirmed: true) })
      return true
    }
    defer { if courseTag(parent) != nil { courseChanged?() } }
    if let p = lib.pages.first(where: { $0.id == page }) { unfold(p) }
    rearrange {
      if let i = $0.nodes?.firstIndex(where: { $0.id == id }) {
        var n = $0.nodes!.remove(at: i)
        n.parent = parent
        let j = $0.nodes!.firstIndex { $0.id == sibling } ?? $0.nodes!.count
        $0.nodes!.insert(n, at: j)
      } else if let i = $0.pages.firstIndex(where: { $0.id == id }) {
        for j in $0.pages.indices where o.above($0.pages[j].id).contains(id) { $0.pages[j].node = parent }
        var s = $0.pages.remove(at: i)
        s.node = parent
        s.parent = above.first
        let j = $0.pages.firstIndex { $0.id == sibling } ?? $0.pages.count
        $0.pages.insert(s, at: j)
      }
    }
    return true
  }

  // MARK: Subpages

  // Pages beside this one, without what lies below them.
  func siblings(_ s: Sheet) -> [Int] {
    let o = outline
    let parent = o.above(s.id).first
    return (s.node.flatMap { o.pages[$0] } ?? []).filter { o.above(lib.pages[$0].id).first == parent }
  }
  func parentPage(_ s: Sheet) -> Sheet? {
    outline.above(s.id).first.flatMap { id in lib.pages.first { $0.id == id } }
  }
  // The page in front, which can take this one in.
  func pageAbove(_ s: Sheet) -> Sheet? {
    let list = siblings(s)
    guard let i = list.firstIndex(where: { lib.pages[$0].id == s.id }), i > 0 else { return nil }
    return lib.pages[list[i - 1]].course == nil ? lib.pages[list[i - 1]] : nil
  }
  // Below a page as its last subpage, or one level up behind the page it was in.
  func nest(_ id: UUID, under parent: UUID?) {
    let o = outline
    guard let s = lib.pages.first(where: { $0.id == id }), s.course == nil, id != parent,
      parent.map({ !o.above($0).contains(id) }) != false
    else { return }
    let above = o.above(id)
    if let p = lib.pages.first(where: { $0.id == parent }) { unfold(p) }
    rearrange {
      guard let i = $0.pages.firstIndex(where: { $0.id == id }) else { return }
      var s = $0.pages.remove(at: i)
      s.parent = parent
      let behind = above.first.flatMap { old in
        parent == above.dropFirst().first ? old : nil
      }
      let j = $0.pages.firstIndex { $0.id == behind }.map { $0 + 1 } ?? $0.pages.count
      $0.pages.insert(s, at: j)
    }
  }
  func fold(_ id: UUID) {
    if collapsed.remove(id.uuidString) == nil { collapsed.insert(id.uuidString) }
  }
  // Everything inside a notebook that can be folded: sections, folders, notebooks and pages with subpages.
  func foldables(_ root: UUID) -> Set<String> {
    let o = outline
    return Set(o.branch(root).filter { $0.id != root }.map(\.tag))
      .union(o.treePages(root).map { lib.pages[$0].id }.filter { o.subpages[$0]?.isEmpty == false }.map(\.uuidString))
  }
  // Folders of the list of notebooks. Those inside a notebook belong to its pages.
  var folders: Set<String> {
    let o = outline
    return Set((lib.nodes ?? []).filter { n in
      n.kind == .folder && !o.chain(n.id).contains { $0.kind == .book }
        && (o.children[n.id] ?? []).contains { $0.kind != .section }
    }.map(\.tag))
  }
  func foldAll(_ keys: Set<String>, _ close: Bool) {
    if close { collapsed.formUnion(keys) } else { collapsed.subtract(keys) }
  }
  func unfold(_ s: Sheet) {
    for id in [s.id] + outline.above(s.id) { collapsed.remove(id.uuidString) }
  }
  func canShift(_ id: UUID, _ amount: Int) -> Bool {
    guard let n = outline.nodes[id], let list = outline.children[n.parent],
      let i = list.firstIndex(where: { $0.id == id })
    else { return false }
    return list.indices.contains(i + amount) && (n.course?.area == nil || canMove(id, to: n.parent))
  }
  func canShift(_ s: Sheet, _ amount: Int) -> Bool {
    if s.course != nil && !canMove(s.id, to: s.node) { return false }
    let list = siblings(s)
    return list.firstIndex { lib.pages[$0].id == s.id }.map { list.indices.contains($0 + amount) } ?? false
  }
  func shiftNode(_ id: UUID, _ amount: Int) {
    guard let n = outline.nodes[id], let list = outline.children[n.parent],
      let i = list.firstIndex(where: { $0.id == id }), list.indices.contains(i + amount)
    else { return }
    let other = list[i + amount].id
    if n.course?.area != nil {
      if amount < 0 {
        move(id, to: n.parent, before: other)
      } else {
        move(id, to: n.parent, before: list.indices.contains(i + 2) ? list[i + 2].id : nil)
      }
      return
    }
    rearrange {
      guard let a = $0.nodes?.firstIndex(where: { $0.id == id }),
        let b = $0.nodes?.firstIndex(where: { $0.id == other })
      else { return }
      $0.nodes!.swapAt(a, b)
    }
  }

  @discardableResult
  func deleteNode(_ id: UUID) -> Bool {
    if let t = lib.nodes?.first(where: { $0.id == id })?.course, t.area != nil {
      if t.writable && !t.fixed && !t.heading { course("deleteNode", id) }
      return true
    }
    let o = outline
    let branch = o.branch(id)
    let ids = Set(branch.map(\.id))
    let gone = Set(o.treePages(id))
    guard !branch.isEmpty else { return false }
    guard gone.count < lib.pages.count else {
      error = "Die letzte Seite der Bibliothek lässt sich nicht löschen."
      return false
    }
    let left = lib.pages.indices.filter { !gone.contains($0) }
    let next =
      gone.contains(current)
      ? left.first { lib.pages[$0].book == page.book } ?? left[0] : current
    var bin = branch
    bin[0].deleted = .now
    rearrange(open: lib.pages[next].id) { l in
      l.trash = (l.trash ?? []) + gone.sorted().map { l.pages[$0] }
      l.trashNodes = (l.trashNodes ?? []) + bin
      l.pages = left.map { l.pages[$0] }
      l.nodes?.removeAll { ids.contains($0.id) }
    }
    let shared = branch[0].course != nil
    let synced = o.shelf(id).map { lib.sync?[$0.id.uuidString] != nil } == true
    notice =
      "„\(branch[0].title)“ ins Archiv verschoben"
      + (shared ? ". Der Kurs auf dem Server bleibt unverändert" : synced ? ", auch auf deinen anderen Geräten" : "")
    return true
  }
  // Top nodes of deleted branches.
  var trashRoots: [Node] {
    let list = lib.trashNodes ?? []
    let ids = Set(list.map(\.id))
    return list.filter { $0.deleted != nil || $0.parent == nil || !ids.contains($0.parent!) }
  }
  var loosePages: [Sheet] {
    let ids = Set((lib.trashNodes ?? []).map(\.id))
    return (lib.trash ?? []).filter { $0.node == nil || !ids.contains($0.node!) }
  }
  // An archived node with everything below it that was deleted along with it.
  func archived(_ id: UUID) -> [Node] {
    var bin = Library()
    bin.nodes = lib.trashNodes
    let o = Outline(bin)
    func collect(_ n: Node) -> [Node] {
      [n] + (o.children[n.id] ?? []).filter { $0.deleted == nil }.flatMap(collect)
    }
    return o.nodes[id].map(collect) ?? []
  }
  // Archived notebooks expire. Sections and folders without notebooks stay until removed by hand.
  func daysLeft(_ id: UUID, now: Date = .now) -> Int? {
    let branch = archived(id)
    guard let day = branch.first?.deleted, branch.contains(where: { $0.kind == .book }) else {
      return nil
    }
    return max(0, Int(ceil(30 - now.timeIntervalSince(day) / 86400)))
  }
  func purgeArchive(now: Date = .now) {
    let old = trashRoots.filter { daysLeft($0.id, now: now) == 0 }.map(\.id)
    if !old.isEmpty { erase(old) }
  }
  // Removes archived branches for good, including media that nothing else uses.
  func erase(_ roots: [UUID]) {
    guard !damaged, !copying else { return }
    let ids = Set(roots.flatMap { archived($0).map(\.id) })
    let gone = (lib.trash ?? []).filter { $0.node != nil && ids.contains($0.node!) }
    var next = lib
    next.trashNodes?.removeAll { ids.contains($0.id) }
    next.trash?.removeAll { $0.node != nil && ids.contains($0.node!) }
    lib = next
    past = []
    future = []
    save()
    guard status == "Gesichert", let rest = try? JSONEncoder().encode(lib) else { return }
    // Searched as bytes, so that even a damaged sticker file still protects its media.
    var stickers = Data()
    if FileManager.default.fileExists(atPath: stickerFile.path) {
      guard let data = try? Data(contentsOf: stickerFile) else { return }
      stickers = data
    }
    func files(_ items: [Item]) -> [String] {
      items.flatMap { [$0.asset] + files(($0.marks ?? [:]).values.flatMap { $0 }) }
    }
    for name in Set(gone.flatMap { files($0.items) })
    where !name.isEmpty && !name.contains("/") && rest.range(of: Data(name.utf8)) == nil
      && stickers.range(of: Data(name.utf8)) == nil
    {
      try? FileManager.default.removeItem(at: assets.appendingPathComponent(name))
    }
  }
  func restoreNode(_ id: UUID) {
    var branch = archived(id)
    let ids = Set(branch.map(\.id))
    guard !branch.isEmpty else { return }
    branch[0].deleted = nil
    let sheets = (lib.trash ?? []).filter { $0.node != nil && ids.contains($0.node!) }
    rearrange(open: sheets.first?.id) {
      $0.nodes = ($0.nodes ?? []) + branch
      $0.pages += sheets
      $0.trashNodes?.removeAll { ids.contains($0.id) }
      $0.trash?.removeAll { $0.node != nil && ids.contains($0.node!) }
    }
  }
  func duplicateNode(_ id: UUID) {
    let o = outline
    let copy = Library.copies(o.branch(id), o.treePages(id).map { lib.pages[$0] })
    guard var first = copy.nodes.first else { return }
    first.title += " Kopie"
    rearrange(open: copy.pages.first?.id) {
      $0.nodes = ($0.nodes ?? []) + [first] + copy.nodes.dropFirst()
      $0.pages += copy.pages
    }
  }

  func title(of id: UUID) -> String? {
    lib.nodes?.first { $0.id == id }?.title ?? lib.pages.first { $0.id == id }?.name
  }
  func copyLink(_ id: UUID) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(NodeLink.string(id), forType: .string)
  }
  func insertLink(_ id: UUID) {
    guard let title = title(of: id) else {
      error = "Das Ziel dieses Links gibt es hier nicht."
      return
    }
    var t = Item(
      kind: .link, box: CGRect(x: middle.x - 165, y: middle.y - 28, width: 330, height: 56),
      value: NodeLink.string(id))
    t.label = title
    insert(t)
  }
  // Opens a page, or the last used page inside a node.
  @discardableResult func open(_ id: UUID) -> Bool {
    // Two accounts of one course share the ids. The signed-in one comes first.
    if let i = lib.pages.firstIndex(where: { $0.id == id && $0.course != nil && $0.course?.tag.account == account })
      ?? lib.pages.firstIndex(where: { $0.id == id })
    {
      go(i)
      return true
    }
    let o = outline
    guard let n = o.nodes[id] else { return false }
    let list = o.treePages(id)
    let last = lastPages[n.tag]
    guard let i = list.first(where: { lib.pages[$0].id == last }) ?? list.first else {
      return false
    }
    go(i)
    return true
  }
  func follow(_ id: UUID) {
    if open(id) { return }
    if let title = title(of: id) {
      error = "„\(title)“ ist noch leer."
    } else if (lib.trashNodes ?? []).contains(where: { $0.id == id })
      || (lib.trash ?? []).contains(where: { $0.id == id })
    {
      lost = id
    } else if let courseSeek, page.course != nil {
      courseSeek(id)
    } else {
      error = "Das Ziel dieses Links gibt es hier nicht oder es ist nicht freigegeben."
    }
  }
  // Brings a deleted link target back. A page inside a deleted branch needs the whole branch.
  func recover(_ id: UUID) {
    var bin = Library()
    bin.nodes = lib.trashNodes
    let sheet = (lib.trash ?? []).first { $0.id == id }
    if let root = Outline(bin).chain(sheet?.node ?? id).last(where: { $0.deleted != nil }) {
      restoreNode(root.id)
    } else if let sheet {
      restore(sheet, trash: true)
    }
    follow(id)
  }
}
