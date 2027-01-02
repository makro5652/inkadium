import AppKit
import PDFKit

@main struct TreeTest {
  static func main() throws {
    setvbuf(stdout, nil, _IONBF, 0)
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }

    // A library written before 0.13 has no tree.
    let old = tmp.appendingPathComponent("Alt")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    var lib = Library()
    var a = Sheet(book: "Chemie", name: "A")
    a.section = "Säuren"
    var c = Sheet(book: "Chemie", name: "C")
    c.section = "Säuren"
    lib.pages = [a, Sheet(book: "Chemie", name: "B"), c, Sheet(book: "Bio", name: "D")]
    lib.colors = ["Chemie": "FF0000"]
    lib.cards = [Card(book: "Chemie", front: "?", back: "!")]
    let raw = try JSONEncoder().encode(lib)
    try raw.write(to: old.appendingPathComponent("Bibliothek.json"))
    let m = Board(root: old)
    let saved = try Data(contentsOf: old.appendingPathComponent("Stand-vor-0.13.json"))
    precondition(saved == raw)
    precondition(m.lib.pages.map(\.id) == lib.pages.map(\.id))
    precondition(m.lib.pages.map(\.book) == lib.pages.map(\.book))
    precondition(m.lib.pages.map(\.section) == lib.pages.map(\.section))
    precondition(m.lib.nodes!.map(\.title) == ["Chemie", "Säuren", "Bio"])
    let chemie = m.lib.nodes![0].id
    let acids = m.lib.nodes![1].id
    let bio = m.lib.nodes![2].id
    // Pages of a container come before the nodes inside it.
    precondition(m.treePages("Chemie") == [1, 0, 2])
    m.go(1)
    m.neighbor(1)
    precondition(m.page.name == "A")
    m.go(0)
    m.add(Sheet(book: m.page.book, name: "Neu"))
    precondition(m.page.node == acids && m.page.section == "Säuren")
    m.undo()
    precondition(m.lib.pages.count == 4)
    let id = { (n: Int) in UUID(uuidString: "00000000-0000-0000-0000-00000000000\(n)")! }
    var places = Library(pages: [Sheet(name: "Lose")])
    places.nodes = [
      Node(id: id(1), kind: .folder, title: "Ordner"), Node(id: id(2), parent: id(1), kind: .book, title: "Heft"),
      Node(id: id(3), parent: id(2), kind: .book, title: "Innen"), Node(id: id(4), kind: .folder, title: "Mit Seite"),
    ]
    places.pages[0].node = id(4)
    precondition(Outline(places).shelves.map(\.title) == ["Heft", "Mit Seite"])
    print("Umstellung ohne Verlust OK")

    // Renaming keeps colors, cards and course bindings. The old name is free again.
    m.renameNode(chemie, "Chemie 9b")
    precondition(m.bookTitle("Chemie") == "Chemie 9b" && m.bookHex("Chemie") == "FF0000")
    let second = m.newNode(.book, "Chemie", in: nil)!
    precondition(m.page.book != "Chemie" && m.bookTitle(m.page.book) == "Chemie")
    precondition(m.treePages("Chemie").count == 3)

    // Nesting in any depth, sections hold pages only, no loops.
    let year = m.newNode(.folder, "Schuljahr", in: nil)!
    precondition(m.move(chemie, to: year))
    var deep = chemie
    for i in 1...12 { deep = m.newNode(i % 2 == 0 ? .book : .folder, "Ebene \(i)", in: deep)! }
    precondition(m.outline.chain(deep).count == 14)
    precondition(!m.move(year, to: deep) && !m.move(chemie, to: chemie))
    precondition(m.newNode(.folder, "Nein", in: acids) == nil && !m.move(second, to: acids))
    precondition(!m.canMove(acids, to: nil))
    precondition(m.lib.pages.filter { $0.book == "Chemie" }.count == 9)
    m.go(m.lib.pages.firstIndex { $0.name == "D" }!)
    let d = m.page.id
    precondition(m.move(d, to: acids, before: c.id))
    precondition(m.page.id == d && m.page.book == "Chemie" && m.page.section == "Säuren")
    precondition(m.outline.pages[acids]!.map { m.lib.pages[$0].name } == ["A", "D", "C"])
    precondition(m.outline.pages[bio] == nil && m.bookNode("Bio") != nil)
    m.shiftNode(second, -1)
    precondition(m.outline.children[nil]!.map(\.id) == [second, bio, year])
    print("Verschachteln und Verschieben OK")

    // Links use identities.
    m.insertLink(acids)
    m.insertLink(c.id)
    precondition(m.page.items.map(\.label) == ["Säuren", "C"])
    m.renameNode(acids, "Säuren und Basen")
    m.go(m.lib.pages.firstIndex { $0.id == c.id }!)
    m.renamePage("Titration")
    let source = m.lib.pages.first { $0.id == d }!
    precondition(source.items.map(\.label) == ["Säuren und Basen", "Titration"])
    m.follow(NodeLink.target(source.items[0].value)!)
    precondition(m.page.id == c.id)
    m.open(second)
    m.follow(chemie)
    precondition(m.page.id == c.id)
    m.follow(UUID())
    precondition(m.error != nil)
    m.error = nil
    let empty = m.newNode(.folder, "Leer", in: nil)!
    m.follow(empty)
    precondition(m.error == "„Leer“ ist noch leer.")
    m.error = nil
    let pdf = tmp.appendingPathComponent("Links.pdf")
    try m.exportPDF(pdf, m.outline.treePages(acids).map { m.lib.pages[$0] })
    let doc = PDFDocument(url: pdf)!
    let jumps = doc.page(at: 1)!.annotations
    precondition(jumps.count == 2)
    let targets = jumps.compactMap {
      ($0.destination ?? ($0.action as? PDFActionGoTo)?.destination)?.page
    }
    precondition(Set(targets.map { doc.index(for: $0) }) == [0, 2])
    try m.exportPDF(pdf, [source])
    // Only the link to its own section still has a target.
    precondition(PDFDocument(url: pdf)!.page(at: 0)!.annotations.count == 1)
    print("Links und Sprungziele OK")

    // Copies link to each other, not to the originals.
    let before = m.lib.pages.count
    m.duplicateNode(acids)
    precondition(m.lib.pages.count == before + 3)
    let twin = m.lib.nodes!.last!
    precondition(twin.title == "Säuren und Basen Kopie" && twin.parent == chemie)
    let twins = m.outline.pages[twin.id]!.map { m.lib.pages[$0] }
    precondition(NodeLink.target(twins[1].items[0].value) == twin.id)
    precondition(NodeLink.target(twins[1].items[1].value) == twins[2].id)
    precondition(m.deleteNode(twin.id))

    // Deleting and bringing back a whole branch.
    let state = m.lib
    m.follow(d)
    precondition(m.deleteNode(year))
    precondition(m.lib.pages.allSatisfy { $0.book != "Chemie" } && m.lib.pages.count < before)
    m.follow(c.id)
    precondition(m.lost == c.id)
    m.recover(c.id)
    precondition(m.page.id == c.id && m.lib.pages.count == before)
    precondition(Set(m.lib.nodes!.map(\.id)) == Set(state.nodes!.map(\.id)))
    precondition(m.lib.trashNodes!.count == 1 && m.trashRoots.map(\.id) == [twin.id])
    precondition(m.deleteNode(acids) && m.deleteNode(year))
    m.restoreNode(acids)
    precondition(m.outline.chain(acids).count == 1 && m.page.section == "Säuren und Basen")
    m.restoreNode(year)
    precondition(m.lib.pages.count == before)
    m.save()
    let again = Board(root: old)
    precondition(again.lib == m.lib)
    let single = Board(root: tmp.appendingPathComponent("Eins"))
    precondition(!single.deleteNode(single.page.node!) && single.lib.pages.count == 1)
    print("Papierkorb und Neustart OK")

    // Archived notebooks disappear after 30 days, together with their own media.
    let shelf = Board(root: tmp.appendingPathComponent("Archiv"))
    let own = UUID().uuidString + ".png"
    let both = UUID().uuidString + ".png"
    for name in [own, both] { try Data([1]).write(to: shelf.assets.appendingPathComponent(name)) }
    shelf.insert(Item(kind: .image, asset: both))
    let heft = shelf.newNode(.book, "Alt", in: nil)!
    shelf.insert(Item(kind: .image, asset: own))
    shelf.insert(Item(kind: .image, asset: both))
    let part = shelf.newNode(.section, "Teil", in: heft)!
    precondition(shelf.deleteNode(part) && shelf.deleteNode(heft))
    precondition(shelf.trashRoots.map(\.id) == [part, heft] && shelf.daysLeft(heft) == 30)
    precondition(shelf.daysLeft(part) == nil)
    shelf.save()
    let day = 86400.0
    shelf.purgeArchive(now: .now + 29 * day)
    precondition(shelf.trashRoots.count == 2)
    shelf.lib.trashNodes![1].deleted = .now - 31 * day
    shelf.save()
    let later = Board(root: shelf.root)
    precondition(later.trashRoots.map(\.id) == [part] && later.lib.trash?.count == 1)
    let media = try FileManager.default.contentsOfDirectory(atPath: later.assets.path)
    precondition(media == [both])
    later.erase([part])
    precondition(later.trashRoots.isEmpty && later.lib.trash!.isEmpty && later.past.isEmpty)
    print("Archiv und 30-Tage-Frist OK")

    // A backup arrives as a separate copy.
    let count = single.lib.pages.count
    try single.merge(old)
    precondition(single.lib.pages.count == count + m.lib.pages.count)
    precondition(Set(single.lib.nodes!.map(\.id)).isDisjoint(with: m.lib.nodes!.map(\.id)))
    precondition(single.lib.nodes!.contains { $0.title == "Schuljahr · Kopie" })
    let card = single.lib.cards![0]
    precondition(single.bookTitle(card.book).hasPrefix("Chemie 9b"))

    // A damaged tree with a loop must not hang or hide pages.
    var loop = Library()
    let x = UUID()
    let y = UUID()
    loop.nodes = [
      Node(id: x, parent: y, kind: .folder, title: "X"),
      Node(id: y, parent: x, kind: .folder, title: "Y"),
    ]
    loop.pages[0].node = x
    loop.adopt()
    precondition(Outline(loop).children[nil]?.isEmpty == false)
    precondition(Outline(loop).treePages(Outline(loop).children[nil]![0].id) == [0])
    print("Sicherungsimport und beschädigter Baum OK")

    do {
      // A new page goes where the user was last, with grid and colour of the page before.
      let spot = Board(root: tmp.appendingPathComponent("Ort"))
      let physics = spot.newNode(.book, "Physik", in: nil)!
      let chapter = spot.newNode(.section, "Optik", in: physics)!
      precondition(spot.place == chapter)
      spot.edit {
        $0.paper = .landscape
        $0.grid = .squares
        $0.tint = "FFEECC"
      }
      func looks() -> Bool {
        spot.page.paper == .landscape && spot.page.grid == .squares && spot.page.tint == "FFEECC"
      }
      let empty = spot.newNode(.folder, "Leer", in: physics)!
      spot.newPaper = .landscape
      defer { UserDefaults.standard.removeObject(forKey: NewPages.paper) }
      spot.place = empty  // Tapping the row.
      spot.newPage()
      precondition(spot.page.node == empty && spot.page.book == physics.uuidString)
      precondition(looks() && spot.place == empty)
      let first = spot.lib.pages.firstIndex { $0.node == chapter }!
      spot.place = empty
      spot.go(first)
      precondition(spot.place == chapter)
      spot.newPage(.portrait)
      precondition(spot.page.node == chapter && spot.page.paper == .portrait && spot.page.grid == .squares)
      spot.newPage()
      precondition(looks(), "das Format kommt aus der Einstellung")
      let doomed = spot.newNode(.folder, "Weg", in: physics)!
      spot.place = doomed
      precondition(spot.deleteNode(doomed))
      spot.newPage()
      precondition(spot.page.node == chapter)
      let fresh = spot.newNode(.section, "Akustik", in: physics)!
      precondition(spot.page.node == fresh && looks())
  
      // Course parts without write access send the page to the own part.
      let tag = CourseTag(account: "s|u", course: "c", staff: false, area: "library")
      var mine = CourseTag(account: "s|u", course: "c", staff: false, area: "student", owner: "u")
      mine.heading = true
      let foreign = Node(parent: physics, kind: .folder, title: "Kurs", course: tag)
      let ours = Node(parent: physics, kind: .folder, title: "Meins", course: mine)
      spot.lib.nodes! += [foreign, ours]
      spot.place = foreign.id
      spot.newPage()
      precondition(spot.page.node == ours.id)
      print("Neue Seite am Ort und im Aussehen OK")
    }

    // Accounts follow the server to its new address, text on pages does not.
    do {
      let place = tmp.appendingPathComponent("Umzug")
      try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
      var before = Library()
      before.pages[0].name = ServerMove.old + "/heft"
      before.sync = ["A": BookSync(account: ServerMove.old + "|u|", born: 1, cursor: 5)]
      before.courseBooks = [ServerMove.old + "|u|c": "Kurs", "https://andere.schule|u|d": "Bleibt"]
      let file = place.appendingPathComponent("Bibliothek.json")
      try JSONEncoder().encode(before).write(to: file)
      _ = Board(root: place)
      let after = try LibraryWriter.load(file).library  // Already saved.
      precondition(after.sync == ["A": BookSync(account: "https://inkadium.de|u|", born: 1, cursor: 5)])
      precondition(after.courseBooks == ["https://inkadium.de|u|c": "Kurs", "https://andere.schule|u|d": "Bleibt"])
      precondition(after.pages[0].name == ServerMove.old + "/heft")
      precondition(ServerMove.address("https://notizwerk.clawclaw.cloud/") == "https://inkadium.de")
      print("Neue Serveradresse OK")
    }

    // Subpages.
    do {
      let b = Board(root: tmp.appendingPathComponent("Unterseiten"))
      let book = b.newNode(.book, "Heft", in: nil)!
      let part = b.newNode(.section, "Teil", in: book)!
      let first = b.page.id
      b.add(Sheet(name: "Zwei", node: part))
      let second = b.page.id
      b.newPage(under: b.lib.pages.first { $0.id == first }!)
      let child = b.page.id
      b.newPage(under: b.page)
      let grandchild = b.page.id
      func order(_ node: UUID) -> [UUID] { b.outline.treePages(node).map { b.lib.pages[$0].id } }
      func level(_ id: UUID) -> Int { b.outline.above(id).count }
      precondition(order(part) == [first, child, grandchild, second])
      precondition(level(grandchild) == 2 && level(second) == 0)
      precondition(!b.move(first, to: part, before: grandchild), "nicht in sich selbst")
      b.nest(first, under: grandchild)
      precondition(level(first) == 0)
      b.nest(second, under: first)
      precondition(order(part) == [first, child, grandchild, second] && level(second) == 1)
      b.nest(child, under: nil)
      precondition(order(part) == [first, second, child, grandchild] && level(child) == 0 && level(grandchild) == 1)
      b.go(b.lib.pages.firstIndex { $0.id == child }!)
      b.movePage(-1)
      precondition(order(part) == [child, grandchild, first, second] && b.page.id == child)
      // Moves with everything below it.
      let other = b.newNode(.section, "Anderer", in: book)!
      // Undo shows the page it changes, and menus know where the end is.
      let (one, two) = (b.lib.pages.firstIndex { $0.id == first }!, b.lib.pages.firstIndex { $0.id == child }!)
      b.go(one)
      b.edit { $0.name = "Umbenannt" }
      b.go(two)
      b.undo()
      precondition(b.page.id == first && b.page.name != "Umbenannt")
      b.go(two)
      b.undo(true)
      precondition(b.page.id == first && b.page.name == "Umbenannt")
      b.undo()
      b.go(two)
      let line = b.outline.treePages(book)
      b.go(line.first!)
      precondition(!b.canStep(-1) && b.canStep(1))
      b.go(line.last!)
      precondition(!b.canStep(1) && b.canStep(-1))
      let row = b.siblings(b.lib.pages[line.first!])
      precondition(!b.canShift(b.lib.pages[row.first!], -1) && !b.canShift(b.lib.pages[row.last!], 1))
      b.go(two)
      // Fold everything in the notebook, subpages too, and open it again.
      let keys = b.foldables(book)
      precondition(keys.isSuperset(of: [b.outline.nodes[part]!.tag, b.outline.nodes[other]!.tag]) && !keys.contains(b.outline.nodes[book]!.tag))
      precondition(Set(b.outline.subpages.keys.map(\.uuidString)).isSubset(of: keys) && !b.outline.subpages.isEmpty)
      b.collapsed = ["fremd"]
      b.foldAll(keys, true)
      precondition(b.collapsed == keys.union(["fremd"]))
      b.foldAll(keys, false)
      precondition(b.collapsed == ["fremd"])
      b.collapsed = []
      let shelf = b.newNode(.folder, "Regal", in: nil)!, inner = b.newNode(.folder, "Innen", in: book)!
      precondition(!b.folders.contains(b.outline.nodes[shelf]!.tag), "leerer Ordner")
      _ = b.newNode(.book, "Darin", in: shelf)
      precondition(b.folders == [b.outline.nodes[shelf]!.tag] && b.foldables(book).contains(b.outline.nodes[inner]!.tag))
      b.deleteNode(inner)
      precondition(b.move(child, to: other))
      precondition(order(other).suffix(2) == [child, grandchild] && level(grandchild) == 1)
      let copy = Library.copies([], b.lib.pages.filter { [child, grandchild].contains($0.id) })
      precondition(copy.pages.contains { $0.parent == copy.map[child] })
      // Older apps must refuse subpages, everything else keeps its fingerprint.
      let sheets = b.lib.pages
      for (id, mark) in [(grandchild, "\"v\":2"), (child, "\"v\":1")] {
        let data = try SyncBody(page: sheets.first { $0.id == id }!).encoded()
        precondition(String(decoding: data, as: UTF8.self).contains(mark))
      }
      // Without its page a subpage moves up and stays where it is. Undo brings the order back.
      b.add(Sheet(name: "Ende", node: other))
      let end = b.page.id
      b.go(b.lib.pages.firstIndex { $0.id == child }!)
      b.removePage()
      precondition(order(other).suffix(2) == [grandchild, end] && level(grandchild) == 0)
      b.restore(b.lib.trash!.first { $0.id == child }!, trash: true)
      precondition(level(grandchild) == 1)
      // Deleting once more shows a neighbour, not the first page of the library.
      let doomed = Sheet(name: "Weg", node: other)
      b.add(doomed)
      b.removePage()
      b.undo()
      b.go(b.lib.pages.firstIndex { $0.id == doomed.id }!)
      b.undo(true)
      precondition(!b.lib.pages.contains { $0.id == doomed.id } && b.page.node == other)
      // A recording stays with its deleted page.
      b.recPage = doomed.id
      let shown = b.page
      b.keep(Item(kind: .audio, asset: "ton.m4a"))
      precondition(b.page == shown && b.lib.trash!.first { $0.id == doomed.id }!.items.contains { $0.asset == "ton.m4a" })
      // Dropped on a page of another section: a subpage there, with everything below it.
      precondition(!b.move(child, to: other, under: grandchild), "nicht unter die eigene Unterseite")
      precondition(b.move(child, to: part, under: first))
      precondition(b.outline.above(grandchild) == [child, first] && b.lib.pages.first { $0.id == grandchild }!.node == part)
      precondition(b.move(child, to: other))
      // Layer styles and fields of a newer app come along when copying, deleting and undoing.
      var rich = Sheet(name: "Ebenen", node: other)
      rich.layers = [LayerStyle(name: "Notizen", opacity: 0.5)]
      rich.extra = ["neu": .int(1)]
      b.add(rich)
      let twin = Library.copies([], [b.page]).pages[0]
      precondition(b.page.id == rich.id && twin.id != rich.id && twin.layers == rich.layers && twin.extra == rich.extra)
      b.removePage()
      precondition(b.lib.trash!.contains { $0.id == rich.id && $0.layers == rich.layers && $0.extra == rich.extra })
      b.undo()
      precondition(b.lib.pages.contains { $0.id == rich.id && $0.layers == rich.layers && $0.extra == rich.extra })
      // Titles for pages nobody named.
      precondition(["Ohne Titel", "Neue Seite", Heading.text(.now)].allSatisfy { Sheet(name: $0).untitled })
      precondition(!["Samstag", "Mitose", "Ohne Titel 2"].contains { Sheet(name: $0).untitled })
      var plain = Sheet()
      var low = Item(kind: .text, value: "Später")
      low.box = CGRect(x: 0, y: 300, width: 100, height: 20)
      var high = Item(kind: .text, value: "\n – 12\n  Die   Mitose:\nmehr")
      high.box = CGRect(x: 0, y: 100, width: 100, height: 60)
      var secret = Item(kind: .text, value: "Lösung")
      secret.box = CGRect(x: 0, y: 10, width: 100, height: 20)
      secret.hidden = true
      plain.items = [low, high, secret]
      precondition(plain.titleGuess(tmp) == "Die Mitose")
      precondition(Sheet().titleGuess(tmp) == nil)
      // Two pages below each other after two devices changed them.
      var ring = b.lib
      ring.pages[ring.pages.firstIndex { $0.id == child }!].parent = grandchild
      precondition(Set(Outline(ring).treePages(other)) == Set(b.outline.treePages(other)))
      precondition(!ring.adopt() || !ring.adopt(), "die Reihenfolge kommt zur Ruhe")
      print("Unterseiten OK")
    }
  }
}
