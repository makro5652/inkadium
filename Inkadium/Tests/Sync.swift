import AppKit
import Combine

func check(_ ok: Bool, _ text: String, line: Int = #line) {
  guard ok else {
    print("FEHLER Zeile \(line): \(text)")
    exit(1)
  }
}
@MainActor final class Device {
  let m: Board, school = School(), sync = BookSyncer(), dir: URL
  init(_ name: String) {
    dir = FileManager.default.temporaryDirectory.appendingPathComponent("SyncTest-" + UUID().uuidString)
    m = Board(root: dir)
    sync.device = name
  }
  func login(_ user: String, _ password: String, _ server: String = CommandLine.arguments[1]) async throws {
    school.server = server
    school.take(try await school.call("login", ["login": user, "password": password]))
    sync.attach(m, school)
  }
  func run(line: Int = #line) async {
    await sync.run()
    check(sync.status.hasPrefix("Abgeglichen") || sync.status.isEmpty, sync.status, line: line)
    check(m.error == nil, m.error ?? "", line: line)
  }
  func page(_ name: String) -> Sheet? { m.lib.pages.first { $0.name == name } }
  func pages(_ book: UUID) -> [String] { m.outline.treePages(book).map { m.lib.pages[$0].name } }
  func edit(_ name: String, _ f: (inout Sheet) -> Void) {
    m.go(m.lib.pages.firstIndex { $0.name == name }!)
    m.edit(f)
  }
  func add(_ name: String, in node: UUID) -> UUID {
    var s = Sheet(name: name)
    s.node = node
    m.rearrange { $0.pages.append(s) }
    return s.id
  }
}
extension School {
  static func fresh(_ server: String) -> School {
    let s = School()
    s.server = server
    return s
  }
}
func stroke(_ y: CGFloat, _ color: String = "112233") -> Item {
  var t = Item(kind: .pen)
  t.ink.color = color
  t.points = (0...12).map { CGPoint(x: 10.123 + CGFloat($0) * 7.7, y: y + 0.1) }
  t.finish()
  return t
}
// One switch for everything: new notebooks, those of other devices and those of another account.
@MainActor func everything(_ password: String) async throws {
  let c = Device("Alles"), d = Device("Alles 2")
  defer { for x in [c, d] { try? FileManager.default.removeItem(at: x.dir) } }
  try await c.login("lehrer", password)
  try await d.login("lehrer", password)
  let first = c.m.newNode(.book, "Erstes", in: nil)!, other = c.m.newNode(.book, "Anderes Konto", in: nil)!
  _ = c.add("Eins", in: first)
  _ = c.add("Zwei", in: other)
  c.m.lib.sync = [other.uuidString: BookSync(account: "https://x|y|", born: 3)]
  await c.run()
  check(!c.sync.isOn(first) && c.sync.foreign(other), "Ohne Schalter bleibt alles, wie es ist")
  try await c.sync.turnAll(true)
  check(c.sync.isOn(first) && c.sync.foreign(other), "Alle Hefte eingeschaltet, das fremde bleibt")
  check(c.m.move(c.page("Eins")!.id, to: other) && c.m.question != nil && c.page("Eins")?.node == first, "Rückfrage vor dem anderen Konto")
  c.m.question = nil
  c.m.lib.unsync(other.uuidString)
  c.m.lib.syncOff = nil
  try await c.sync.turnAll(true)
  check(!c.sync.isOn(other) && c.sync.foreign(other), "Auch nach dem Ausschalten bleibt es beim alten Konto")
  try await c.sync.turnOn(other, "Anderes Konto")
  await c.run()
  check(!c.sync.foreign(other), "Einzeln übernommen")
  try await d.sync.turnAll(true)
  check(d.page("Eins") != nil && d.page("Zwei") != nil, "Alles auf dem zweiten Gerät")
  let later = d.m.newNode(.book, "Später", in: nil)!
  _ = d.add("Drei", in: later)
  await d.sync.run(again: false)
  check(d.sync.isOn(later), "Neues Heft von selbst")
  await c.run()
  check(c.page("Drei") != nil, "Neues Heft kommt an")
  try await c.sync.turnOff(first, everywhere: true)
  await d.run()
  await d.run()
  await c.run()
  check(!c.sync.isOn(first) && !d.sync.isOn(first) && d.page("Eins") != nil, "Ausgeschaltet bleibt ausgeschaltet")
  try await d.sync.turnOn(first, "Erstes")
  await d.run()
  check(d.sync.isOn(first), "Wieder einzeln eingeschaltet")
  for id in (d.m.lib.sync ?? [:]).keys { try await d.sync.turnOff(UUID(uuidString: id)!, everywhere: true) }
  // Signing out with an expired session still ends the access of this device.
  await c.school.remember(true)
  let server = c.school.server, token = DeviceKey.read(server)
  check(token != nil, "Zugang gespeichert")
  _ = try await c.school.call("logout")
  try await c.school.signOut()
  DeviceKey.write(server, token)
  let back = try await School.fresh(server).resume()
  check(!back && DeviceKey.read(server) == nil, "Abgemeldet auch auf dem Server")
  print("✓ Alle Hefte")
}
// Notebooks arrive one by one: what stops the second one does not hold back the first.
@MainActor func oneByOne(_ password: String) async throws {
  let c = Device("Quelle"), d = Device("Ziel"), gate = CommandLine.arguments[2]
  defer { for x in [c, d] { try? FileManager.default.removeItem(at: x.dir) } }
  try await c.login("lehrer", password)
  let a = c.m.newNode(.book, "A ohne Bild", in: nil)!, b = c.m.newNode(.book, "B mit Bild", in: nil)!
  _ = c.add("Erste", in: a)
  _ = c.add("Zweite", in: b)
  let picture = UUID().uuidString + ".png"
  try Data(repeating: 5, count: 4000).write(to: c.m.assets.appendingPathComponent(picture))
  c.edit("Zweite") { $0.items = [Item(kind: .image, box: CGRect(x: 0, y: 0, width: 9, height: 9), asset: picture)] }
  try await c.sync.turnOn(a, "A ohne Bild")
  try await c.sync.turnOn(b, "B mit Bild")
  _ = try await URLSession.shared.data(from: URL(string: gate + "/test?download")!)
  try await d.login("lehrer", password, gate)
  try await d.sync.turnAll(true)
  check(d.page("Erste") != nil && d.page("Zweite") == nil && d.sync.isOn(b), "Erstes Heft da, zweites vorgemerkt")
  check(d.sync.failed && d.sync.fetching == nil && d.sync.arrival(b) == "Unterbrochen", d.sync.status + d.sync.arrival(b))
  _ = try await URLSession.shared.data(from: URL(string: gate + "/test?")!)
  // Moved into the missing notebook meanwhile: it must not get lost on the way.
  c.m.rearrange { l in l.pages[l.pages.firstIndex { $0.name == "Erste" }!].node = b }
  await c.run()
  var seen = Set<String>()
  let watch = d.sync.$status.sink { seen.insert($0) }
  await d.run()
  watch.cancel()
  check(d.pages(b) == c.pages(b) && d.pages(a) == c.pages(a) && d.page("Erste") != nil, "Zweites Heft nachgeholt: \(d.pages(b))")
  check(seen.contains("„B mit Bild“ · Bilder und Dateien · 1 von 1"), "\(seen)")
  for id in [a, b] { try await c.sync.turnOff(id, everywhere: true) }
  print("✓ Ein Heft nach dem anderen")
}
// Pages with layers and brush dynamics, changed on two devices.
@MainActor func layered(_ password: String) async throws {
  let a = Device("Mac"), b = Device("iPad")
  defer { for x in [a, b] { try? FileManager.default.removeItem(at: x.dir) } }
  try await a.login("lehrer", password)
  try await b.login("lehrer", password)
  let book = a.m.newNode(.book, "Ebenen", in: nil)!
  let id = a.add("Bild", in: book)
  func on(_ layer: String, _ y: CGFloat) -> Item {
    var t = stroke(y)
    t.layer = layer
    return t
  }
  a.edit("Bild") {
    $0.items = [on("Unten", 1), on("Oben", 2)]
    $0.items[0].ink.scatter = 0.4
    $0.items[0].ink.extra = ["neu": .double(0.5)]
    $0.layers = [LayerStyle(name: "Unten"), LayerStyle(name: "Oben")]
    $0.layers![0].extra = ["maske": .text("m")]
    $0.extra = ["neu": .object(["x": .null])]
  }
  try await a.sync.turnOn(book, "Ebenen")
  try await b.sync.turnOn(book, "Ebenen")
  func raw() async throws -> JSON {
    let d = try await a.school.call("pull", ["books": [["id": book.uuidString.lowercased(), "since": 0, "born": a.m.lib.sync![book.uuidString]!.born]]])
    let e = d.rows("books")[0].rows("entries").first { $0.text("id") == id.uuidString.lowercased() }!
    return try JSONSerialization.jsonObject(with: Data(e.text("body").utf8)) as! JSON
  }
  check(try await raw()["v"] as? Int == 4, "Fassung 4")
  func same(line: Int = #line) {
    let (x, y) = (a.page("Bild")!, b.page("Bild")!)
    check(x.items == y.items && x.layers == y.layers && x.extra == y.extra && x.extra != nil, "Gleich auf beiden", line: line)
  }
  same()
  // After that two more rounds change nothing.
  func settle(line: Int = #line) async {
    for d in [a, b, a, b] { await d.run(line: line) }
    let quiet = (a.m.lib.sync!.mapValues(\.marks), b.m.lib.sync!.mapValues(\.marks))
    for d in [a, b, a, b] { await d.run(line: line) }
    check(a.m.lib.sync!.mapValues(\.marks) == quiet.0 && b.m.lib.sync!.mapValues(\.marks) == quiet.1 && quiet.0 == quiet.1, "Kommt zur Ruhe", line: line)
    same(line: line)
  }
  a.edit("Bild") { $0.layers![0].opacity = 0.5 }
  b.edit("Bild") { $0.items.insert(on("Unten", 3), at: 1) }
  await settle()
  var now = b.page("Bild")!
  check(now.layers?[0].opacity == 0.5 && now.items.map(\.layer) == ["Unten", "Unten", "Oben"], "Deckkraft und Strich, in der Ordnung der Ebenen")
  check(now.items[0].ink.scatter == 0.4 && now.layers?[0].extra == ["maske": .text("m")], "Dynamik und Unbekanntes")
  // The same layer in different ways, and the order by one of them.
  a.edit("Bild") { $0.layers![0].opacity = 0.3 }
  b.edit("Bild") {
    $0.layers![0].blend = "Aufhellen"
    $0.layers!.append(LayerStyle(name: "Neu"))
    $0.layers!.swapAt(0, 1)
  }
  await settle()
  now = a.page("Bild")!
  check(now.layers?.map(\.name) == ["Oben", "Unten", "Neu"] && now.layers?[1].opacity == 0.3 && now.layers?[1].blend == "Aufhellen", "Beide Änderungen an einer Ebene")
  check(now.items.map(\.layer) == ["Oben", "Unten", "Unten"], "Objekte folgen")
  // The same property: the server counts, as for the name of a page.
  a.edit("Bild") { $0.layers![1].opacity = 0.1 }
  b.edit("Bild") { $0.layers![1].opacity = 0.9 }
  await settle()
  check(a.page("Bild")?.layers?[1].opacity == 0.1 && !a.pages(book).contains { $0.contains("Stand vom") }, "Server gilt, ohne Kopie")
  // The same object: a copy with everything in it.
  a.edit("Bild") { $0.items[0].ink.color = "FF0000" }
  b.edit("Bild") {
    $0.items[0].ink.color = "00FF00"
    $0.layers![1].blend = "Abdunkeln"
  }
  let mine = b.page("Bild")!
  await settle()
  for d in [a, b] {
    let copies = d.m.lib.pages.filter { $0.name == "Bild · Stand vom iPad" }
    check(copies.count == 1 && copies[0].items == mine.items && copies[0].layers == mine.layers && copies[0].extra == mine.extra, "Kopie vollständig")
  }
  check(a.page("Bild")?.items[0].ink.color == "FF0000" && a.page("Bild")?.layers?[1].blend == "Abdunkeln", "Seite vereint")
  // Hidden on one device and renamed on the other, whoever sends first: never visible, one copy.
  for (name, hider, renamer) in [("Erst", a, b), ("Dann", b, a)] {
    _ = a.add(name, in: book)
    a.edit(name) {
      $0.items = [on("Unten", 1), on("Unten", 2)]
      $0.layers = [LayerStyle(name: "Unten")]
    }
    for d in [a, b, a] { await d.run() }
    hider.edit(name) { $0.off = ["Unten"] }
    renamer.edit(name) {
      $0.layers![0].name = "Neu"
      for i in $0.items.indices { $0.items[i].layer = "Neu" }
    }
    for d in [a, b, a, b, a, b] { await d.run() }
    for d in [a, b] {
      let p = d.page(name)!
      check(p.items.count == 2 && p.items.allSatisfy { $0.hidden || (p.off ?? []).contains($0.layer ?? "Notizen") }, "\(name): bleibt ausgeblendet")
      check(d.m.lib.pages.filter { $0.name.hasPrefix(name + " · Stand vom") }.count == 1, "\(name): genau eine Kopie")
    }
  }
  try await a.sync.turnOff(book, everywhere: true)
  print("✓ Ebenen auf zwei Geräten")
}
// A newer app writes what this one cannot read. That waits on the server, everything else goes on.
@MainActor func newer(_ password: String) async throws {
  let a = Device("Mac"), b = Device("iPad")
  defer { for x in [a, b] { try? FileManager.default.removeItem(at: x.dir) } }
  try await a.login("lehrer", password)
  try await b.login("lehrer", password)
  let book = a.m.newNode(.book, "Neueres", in: nil)!, key = book.uuidString
  let old = a.add("Alt", in: book), plain = a.add("Normal", in: book)
  a.edit("Alt") { $0.items = [stroke(1)] }
  try await a.sync.turnOn(book, "Neueres")
  try await b.sync.turnOn(book, "Neueres")
  func text(_ body: SyncBody, _ v: Int) throws -> String {
    var x = try JSONSerialization.jsonObject(with: body.encoded()) as! JSON
    x["v"] = v
    return String(decoding: try JSONSerialization.data(withJSONObject: x, options: .sortedKeys), as: UTF8.self)
  }
  // All entries of the notebook as the server has them.
  func server() async throws -> [UUID: (rev: Int, body: String)] {
    let d = try await a.school.call("pull", ["books": [["id": key.lowercased(), "since": 0, "born": a.m.lib.sync![key]!.born]]])
    return Dictionary(uniqueKeysWithValues: d.rows("books")[0].rows("entries").map { (UUID(uuidString: $0.text("id"))!, ($0["rev"] as! Int, $0.text("body"))) })
  }
  var changed = a.page("Alt")!
  changed.book = ""
  changed.items.append(stroke(2))
  var fresh = Sheet(book: "", name: "Ganz neu")
  fresh.node = book
  let section = Node(parent: book, kind: .section, title: "Neue Art")
  var inside = Sheet(book: "", name: "Darin")
  inside.node = section.id
  let orderID = SyncScan.orderID(book)
  var state = try await server()
  let order = try SyncBody.decode(Data(state[orderID]!.body.utf8)).order!
  func entry(_ id: UUID, _ kind: String, _ body: String) -> JSON {
    ["id": id.uuidString.lowercased(), "kind": kind, "base": state[id]?.rev ?? 0, "body": body, "files": [Any]()]
  }
  let v = SyncBody.version + 1
  _ = try await a.school.call("push", ["book": key.lowercased(), "born": a.m.lib.sync![key]!.born, "entries": [
    entry(inside.id, "page", try text(SyncBody(page: inside), 1)), entry(old, "page", try text(SyncBody(page: changed), v)),
    entry(fresh.id, "page", try text(SyncBody(page: fresh), v)), entry(section.id, "node", try text(SyncBody(node: section), v)),
    entry(orderID, "order", try text(SyncBody(order: order + [section.id, fresh.id, inside.id]), 1)),
  ]])
  state = try await server()
  let waiting = [old, fresh.id, section.id, inside.id]
  a.edit("Normal") { $0.items = [stroke(3)] }
  a.edit("Alt") { $0.items.append(stroke(4)) }
  await a.run()
  await b.run()
  check(a.sync.status.contains("4 Einträge stammen aus einem neueren Inkadium"), a.sync.status)
  check(a.sync.light(book)?.light == .bad && a.m.notice?.contains("aktualisieren") == true, "Hinweis")
  check(a.page("Alt")?.items.count == 2 && a.page("Ganz neu") == nil && a.page("Darin") == nil, "Hier bleibt alles, wie es ist")
  check(b.page("Normal")?.items.count == 1, "Der Rest wird abgeglichen")
  // Moving or deleting here does not reach what waits either.
  let other = b.m.newNode(.book, "Anderes", in: nil)!
  try await b.sync.turnOn(other, "Anderes")
  b.m.rearrange { l in l.pages[l.pages.firstIndex { $0.id == old }!].node = other }
  await b.run()
  b.m.rearrange { l in l.pages.removeAll { $0.id == old } }
  for d in [a, b, a, b] { await d.run() }
  let quiet = try await server()
  for id in waiting { check(quiet[id]! == state[id]!, "Auf dem Server unberührt") }
  for d in [a, b, a, b] { await d.run() }
  let again = try await server()
  check(again.mapValues(\.rev) == quiet.mapValues(\.rev), "Kein Hin und Her")
  a.m.save()
  check(Board(root: a.dir).lib.sync?[key]?.later?.count == 4, "Nach dem Neustart noch bekannt")
  // Another app asks again, this one still cannot read it.
  a.m.lib.sync![key]!.reader = "älter"
  check(a.m.lib.sync![key]!.from < a.m.lib.sync![key]!.cursor, "Setzt davor an")
  await a.run()
  check(a.m.lib.sync![key]!.reader == BookSync.app && a.m.lib.sync![key]!.later?.count == 4, "Erneut versucht")
  // And one that can: the same entries, now readable, with what was changed here in the meantime.
  var lib = a.m.lib
  lib.sync![key]!.reader = "älter"
  let since = lib.sync![key]!.from
  let rows = again.filter { $0.value.rev > since }.map { id, e in
    SyncRow(id: id, rev: e.rev, body: Data(e.body.replacingOccurrences(of: "\"v\":\(v)", with: "\"v\":1").utf8))
  }
  check(waiting.allSatisfy { id in rows.contains { $0.id == id } }, "Alles dabei")
  let plan = try SyncScan().plan(lib, [SyncPull(book: book, since: again.values.map(\.rev).max()!, rows: rows)], device: "Mac") { id in
    try? Data(contentsOf: a.dir.appendingPathComponent("Abgleich/" + id.uuidString + ".json"))
  }
  lib.apply(plan)
  check(plan.sync[key]?.later == nil && plan.sync[key]?.reader == nil && plan.held == 0 && plan.copies == 0, "Nichts wartet mehr")
  check(lib.pages.first { $0.id == old }?.items.count == 3 && lib.pages.first { $0.id == inside.id }?.node == section.id, "Nachgeholt und vereint")
  check(lib.pages.contains { $0.id == fresh.id } && lib.pages.contains { $0.id == plain }, "Neue Seite da")
  for id in [book, other] { try await b.sync.turnOff(id, everywhere: true) }
  print("✓ Neuere Einträge warten")
}
// What the licence refuses is not asked again and again, and nothing here gets lost.
@MainActor func farewell(_ password: String) async throws {
  let admin = School(), own = Device("Abschied")
  defer { try? FileManager.default.removeItem(at: own.dir) }
  admin.server = CommandLine.arguments[1]
  _ = try await admin.call("login", ["login": "admin", "password": password])
  let made = try await admin.call("operatorCreate", ["kind": "private", "name": "Kim", "login": "kim@example.org"])
  let s = own.school
  s.server = CommandLine.arguments[1]
  _ = try await s.call("login", ["login": made.text("login"), "password": made.text("password")])
  _ = try await s.call("password", ["current": made.text("password"), "password": "kims-passwort-1"])
  s.take(try await s.call("login", ["login": made.text("login"), "password": "kims-passwort-1"]))
  let pages = own.m.lib.pages
  do {
    try await s.deleteAccount("falsches-passwort")
    check(false, "Falsches Passwort löscht")
  } catch { check((error as? SchoolError)?.status == 403 && !s.user.isEmpty, "\(error)") }
  try await s.deleteAccount("kims-passwort-1")
  check(s.user.isEmpty && s.notice.contains("gelöscht") && own.m.lib.pages == pages, "Konto weg, Hefte da")
  let gone = try await admin.call("operatorAccounts", ["query": "kim@example.org"]).rows("list")
  check(gone.isEmpty, "Konto auf dem Server gelöscht")
  print("✓ Konto löschen")
}
@MainActor func licence(_ old: School, _ password: String) async throws {
  check(School().server == School.home && School.saved == nil, "Voreingestellter Server")
  check(old.license.text("plan") == "bestand" && old.allows("courses") && !old.booksFull, "Bestehende Einrichtung ohne Grenzen")
  let without = School()
  check(without.license.isEmpty && without.allows("courses") && !without.booksFull, "Server ohne Tarife: alles wie bisher")
  let c = Device("Tarif"), gate = CommandLine.arguments[2]
  defer { try? FileManager.default.removeItem(at: c.dir) }
  // Sets what is refused, returns how often that happened so far.
  @discardableResult func deny(_ ops: String) async throws -> Int {
    let (d, _) = try await URLSession.shared.data(from: URL(string: gate + "/test?" + ops)!)
    return (try JSONSerialization.jsonObject(with: d) as! JSON)["refused"] as! Int
  }
  try await c.login("lehrer", password, gate)
  let s = c.school
  check(s.booksText == "2 von 2" && s.booksFull && s.allows("sync") && !s.allows("courses"), "Tarif gelesen")
  let book = c.m.newNode(.book, "Tarif", in: nil)!
  func mark(_ id: UUID) -> SyncMark? { c.m.lib.sync?[book.uuidString]?.marks[id.uuidString] }

  try await deny("bookOn")
  do {
    try await c.sync.turnOn(book, "Tarif")
    check(false, "Heft über der Grenze")
  } catch { check(SchoolError.refused(error) && error.localizedDescription.contains("Tarif"), "\(error)") }
  check(!c.sync.isOn(book) && c.m.outline.nodes[book] != nil, "Heft bleibt nur hier")
  try await deny("")
  func light(_ l: SyncLight, _ what: String, line: Int = #line) {
    let now = c.sync.light(book)
    check(now?.light == l, "Licht \(what): \(String(describing: now))", line: line)
  }
  light(.bad, "nicht eingeschaltet")
  try await c.sync.turnOn(book, "Tarif")
  light(.good, "eingeschaltet")

  // No room for a picture: text still goes out, the page with the picture waits.
  var before = try await deny("upload")
  let picture = UUID().uuidString + ".png"
  try Data(repeating: 7, count: 5000).write(to: c.m.assets.appendingPathComponent(picture))
  let text = c.add("Text", in: book), image = c.add("Bild", in: book)
  c.edit("Bild") { $0.items = [Item(kind: .image, box: CGRect(x: 0, y: 0, width: 9, height: 9), asset: picture)] }
  await c.sync.run()
  check(mark(text) != nil && mark(image) == nil && c.sync.status.contains("nicht gesendet"), c.sync.status)
  light(.bad, "Bild fehlt")
  await c.sync.run(again: false)
  var count = try await deny("")
  check(count == before + 1 && c.page("Bild")?.items.count == 1, "Bild nur einmal versucht")
  await c.run()
  check(mark(image) != nil, "Nachgeholt")
  light(.good, "nachgeholt")

  // Refused altogether: waits instead of trying every second.
  before = try await deny("pull")
  c.edit("Text") { $0.items.append(stroke(10)) }
  c.sync.tick()
  light(.busy, "geschrieben")
  let pages = c.m.lib.pages
  await c.sync.run()
  c.sync.tick()
  try await Task.sleep(nanoseconds: 4_500_000_000)
  c.sync.tick()
  try await Task.sleep(nanoseconds: 300_000_000)
  count = try await deny("")
  check(c.sync.halted && count == before + 1 && c.m.lib.pages == pages, "Keine Wiederholung: \(count - before)")
  await c.run()
  check(!c.sync.halted, "Weiter nach Aufforderung")
  light(.good, "nach Aufforderung")
  // Written during a transfer: not yet on the server, so not green either.
  c.edit("Text") { $0.items.append(stroke(20)) }
  let round = Task { await c.sync.run() }
  while !c.sync.running { await Task.yield() }
  try await Task.sleep(nanoseconds: 1_000_000)
  c.edit("Text") { $0.items.append(stroke(30)) }
  await round.value
  let after = c.sync.light(book)?.light
  try await deny("push")
  await c.sync.run()
  check(after != .good || !c.sync.halted, "Grün, obwohl noch etwas fehlte")
  try await deny("")
  await c.run()
  light(.good, "danach")
  c.school.server = "http://127.0.0.1:9"
  await c.sync.run()
  light(.bad, "ohne Verbindung")
  c.school.server = gate
  await c.run()
  light(.good, "wieder verbunden")

  // The same for a course.
  s.attach(c.m)
  s.cid = try await s.call("createCourse", ["title": "Tarif"]).text("id")
  try await s.sync(c.m, all: true)
  before = try await deny("createNode")
  // The new section starts a round by itself.
  let section = c.m.newNode(.section, "Neu", in: s.heading(s.cid, "prep"))!
  for _ in 0..<100 where s.busy || s.refused.isEmpty { try await Task.sleep(nanoseconds: 50_000_000) }
  check(s.refused[section] != nil && c.m.error?.contains("Tarif") == true, "Abschnitt abgelehnt und gemeldet")
  try await s.sync(c.m)
  count = try await deny("")
  check(count == before + 1 && c.m.outline.nodes[section] != nil, "Kurs fragt nur einmal: \(count - before)")
  try await s.sync(c.m, all: true)
  check(c.m.outline.nodes[section]?.course != nil && s.refused.isEmpty, "Kurs nachgeholt")
  print("✓ Tarif und Status 402")
}
@main struct SyncTest {
  @MainActor static func main() async throws {
    setvbuf(stdout, nil, _IONBF, 0)
    let (a, b) = (Device("Mac"), Device("iPad"))
    defer { for d in [a, b] { try? FileManager.default.removeItem(at: d.dir) } }
    let password = ProcessInfo.processInfo.environment["TEST_PASS"]!
    try await a.login("lehrer", password)
    try await b.login("lehrer", password)

    // A notebook with everything in it.
    let bio = a.m.newNode(.book, "Bio", in: nil)!
    let cells = a.m.newNode(.section, "Zelle", in: bio)!
    let secret = a.m.newNode(.book, "Nur hier", in: nil)!
    let first = a.add("Mikroskop", in: cells)
    _ = a.add("Privates", in: secret)
    let picture = UUID().uuidString + ".png"
    var bytes = Data(count: 9_000_000)
    bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, 9_000_000) }
    try bytes.write(to: a.m.assets.appendingPathComponent(picture))
    a.edit("Mikroskop") { $0.items = [stroke(10), Item(kind: .image, box: CGRect(x: 0, y: 0, width: 9, height: 9), asset: picture)] }
    a.m.lib.cards = [Card(book: a.m.bookNode(bio.uuidString)!.tag, front: "ATP?", back: "Energie")]
    a.m.lib.colors = [a.m.bookNode(bio.uuidString)!.tag: "AA0000"]
    a.m.changed()

    // Nothing leaves the device before the switch is on.
    await a.run()
    try await a.sync.refresh()
    check(a.sync.remote.isEmpty, "Heft ohne Schalter auf dem Server")
    try await a.sync.turnOn(bio, "Bio")
    check(a.sync.remote.map { $0.text("title") } == ["Bio"], "Nur das eingeschaltete Heft")
    check(!a.m.lib.pages.isEmpty && a.m.lib.sync?.count == 1, "Schalter gemerkt")

    // The second device sees it in the list, and gets it only on request.
    await b.run()
    check(b.page("Mikroskop") == nil, "Ungefragt geladen")
    try await b.sync.refresh()
    check(b.sync.remote.count == 1, "Liste")
    try await b.sync.turnOn(bio, "Bio")
    check(b.page("Mikroskop")?.items == a.page("Mikroskop")?.items, "Seite gleich, bis auf die letzte Stelle")
    check(b.pages(bio) == a.pages(bio), "Reihenfolge")
    check(b.m.outline.nodes[cells]?.parent == bio && b.m.outline.nodes[bio]?.title == "Bio", "Gliederung")
    check(try Data(contentsOf: b.m.assets.appendingPathComponent(picture)) == bytes, "Bild")
    check(b.m.lib.cards?.first?.front == "ATP?" && b.m.lib.cards?.first?.book == b.page("Mikroskop")?.book, "Lernkarte")
    check(b.m.bookHex(b.page("Mikroskop")!.book) == "AA0000", "Farbe")
    check(b.page("Privates") == nil, "Fremdes Heft übertragen")
    print("✓ Erstes Übertragen mit Bild, Karten, Farbe und Gliederung")

    // Quiet rounds send nothing.
    let quiet = (a.m.lib.sync, b.m.lib.sync)
    await b.run()
    await a.run()
    await b.run()
    await a.run()
    check(a.m.lib.sync?.mapValues(\.marks) == quiet.0?.mapValues(\.marks) && b.m.lib.sync?.mapValues(\.marks) == quiet.1?.mapValues(\.marks), "Ruhe ohne Änderung")

    // Different pages, then different objects of one page.
    let second = b.add("Zellkern", in: cells)
    a.edit("Mikroskop") { $0.items.append(stroke(20)) }
    await a.run()
    b.edit("Mikroskop") { $0.items.append(stroke(30)) }
    await b.run()
    await a.run()
    check(a.page("Mikroskop")?.items.count == 4 && a.page("Mikroskop") == b.page("Mikroskop").map { s in var s = s; s.book = a.page("Mikroskop")!.book; return s }, "Beide Striche auf beiden Geräten")
    check(a.page("Zellkern") != nil && a.pages(bio) == b.pages(bio), "Neue Seite")
    check(!a.pages(bio).contains { $0.contains("Stand vom") }, "Unnötige Kopie")
    // Deleting an object there and adding one here.
    let old = a.page("Mikroskop")!.items[0].id
    a.edit("Mikroskop") { $0.items.removeAll { $0.id == old } }
    b.edit("Mikroskop") { $0.items.append(stroke(40)) }
    await a.run()
    await b.run()
    await a.run()
    check(a.page("Mikroskop")?.items.count == 4 && a.page("Mikroskop")?.items.contains { $0.id == old } == false, "Gelöschtes Objekt bleibt gelöscht")
    check(a.page("Mikroskop")?.items == b.page("Mikroskop")?.items, "Gleich nach dem Zusammenführen")
    print("✓ Änderungen auf derselben Seite werden vereint")

    // The same object changed at both places: nothing is lost.
    a.edit("Mikroskop") { $0.items[1].ink.color = "FF0000" }
    b.edit("Mikroskop") { $0.items[1].ink.color = "00FF00" }
    await a.run()
    await b.run()
    await a.run()
    check(a.page("Mikroskop")?.items[1].ink.color == "FF0000" && b.page("Mikroskop")?.items[1].ink.color == "FF0000", "Server gilt")
    check(a.page("Mikroskop · Stand vom iPad")?.items[1].ink.color == "00FF00", "Eigener Stand als Kopie")
    check(a.pages(bio) == b.pages(bio), "Kopie auf beiden")
    print("✓ Widerspruch bleibt als Kopie erhalten")

    // Undo does not take back the work of the other device.
    a.edit("Zellkern") { $0.items.append(stroke(50)) }
    b.edit("Mikroskop") { $0.items.append(stroke(60)) }
    await b.run()
    await a.run()
    let count = a.page("Mikroskop")!.items.count
    a.m.undo()
    check(a.page("Zellkern")?.items.isEmpty == true && a.page("Mikroskop")?.items.count == count, "Rückgängig nur für Eigenes")
    await a.run()
    await b.run()
    check(b.page("Mikroskop")?.items.count == count && b.page("Zellkern")?.items.isEmpty == true, "Rückgängig wandert mit")
    a.m.undo(true)
    await a.run()
    await b.run()
    check(b.page("Zellkern")?.items.count == 1, "Wiederholen wandert mit")
    print("✓ Rückgängig")

    // Moving, renaming, sorting.
    let genes = b.m.newNode(.section, "Genetik", in: bio)!
    b.m.move(second, to: genes)
    b.m.renameNode(cells, "Cytologie")
    b.m.move(genes, to: bio, before: cells)
    await b.run()
    await a.run()
    check(a.page("Zellkern")?.node == genes && a.m.outline.nodes[cells]?.title == "Cytologie", "Verschoben und umbenannt")
    check(a.m.outline.children[bio]?.map(\.title) == ["Genetik", "Cytologie"], "Sortiert")
    check(a.pages(bio) == b.pages(bio), "Reihenfolge nach Verschieben")
    print("✓ Gliederung")

    // Deleting a section while the other device still writes in it.
    let doomed = a.m.newNode(.section, "Alt", in: bio)!
    let kept = a.add("Bleibt", in: doomed)
    _ = a.add("Geht", in: doomed)
    await a.run()
    await b.run()
    a.m.deleteNode(doomed)
    b.edit("Bleibt") { $0.items.append(stroke(5)) }
    await a.run()
    await b.run()
    check(b.page("Bleibt") != nil && b.page("Geht") == nil && b.m.outline.nodes[doomed] != nil, "Beschriebenes überlebt")
    check(b.m.lib.trash?.contains { $0.name == "Geht" } == true, "Rest im Archiv")
    await a.run()
    check(a.page("Bleibt")?.items.count == 1 && a.page("Bleibt")?.node == doomed && a.page("Geht") == nil, "Kommt mit Abschnitt zurück")
    check(a.m.lib.trash?.contains { $0.id == kept } != true, "Nicht zugleich im Archiv")
    a.m.deleteNode(doomed)
    await a.run()
    await b.run()
    check(b.page("Bleibt") == nil && b.m.trashRoots.contains { $0.id == doomed }, "Ganzer Abschnitt im Archiv")
    b.m.restoreNode(doomed)
    await b.run()
    await a.run()
    check(a.page("Bleibt") != nil && a.m.outline.nodes[doomed] != nil, "Zurückgeholt")
    print("✓ Löschen, Archiv und Zurückholen")

    // The whole notebook.
    a.m.deleteNode(bio)
    await a.run()
    await b.run()
    check(b.m.outline.nodes[bio] == nil && b.m.trashRoots.contains { $0.id == bio }, "Heft im Archiv")
    try await b.sync.refresh()
    check(b.sync.remote.isEmpty, "Gelöschtes Heft nicht mehr angeboten")
    b.m.restoreNode(bio)
    await b.run()
    await a.run()
    check(a.page("Mikroskop")?.items == b.page("Mikroskop")?.items && a.pages(bio) == b.pages(bio), "Heft zurück")
    check(a.m.lib.trashNodes?.contains { $0.id == bio } != true, "Archiv leer")
    print("✓ Ganzes Heft löschen und zurückholen")

    // Leaving a synchronised notebook asks first.
    check(a.m.move(first, to: secret) && a.m.question != nil && a.page("Mikroskop")?.node == cells, "Rückfrage beim Verschieben")
    a.m.question?.action()
    a.m.question = nil
    await a.run()
    await b.run()
    check(a.page("Mikroskop")?.node == secret && b.page("Mikroskop") == nil, "Nur noch auf diesem Gerät")
    check(b.m.lib.trash?.contains { $0.id == first } == true, "Drüben im Archiv")

    // A restart in between, and a state that was never saved.
    a.m.save()
    let restarted = Board(root: a.dir)
    check(restarted.lib == a.m.lib, "Stand übersteht den Neustart")
    let before = b.m.lib
    b.edit("Zellkern") { $0.items.append(stroke(70)) }
    await b.run()
    b.m.lib = before
    b.m.changed()
    await b.run()
    await a.run()
    check(a.page("Zellkern")?.items.count == 2 && b.page("Zellkern")?.items.count == 2, "Verlorener Stand schadet nicht")

    // In the browser: only finished pictures, without private objects.
    let web = a.m.newNode(.book, "Web", in: nil)!
    let shownPage = a.add("Sichtbar", in: web)
    a.edit("Sichtbar") {
      var open = Item(kind: .text, box: CGRect(x: 40, y: 40, width: 300, height: 30), value: "Zellatmung")
      open.ink.width = 18
      var secret = open
      secret.id = UUID()
      secret.box.origin.y = 100
      secret.value = "Musterlösung"
      secret.hidden = true
      $0.items = [open, secret]
    }
    try await a.sync.turnOn(web, "Web")
    check(!a.sync.isShown(web), "Im Browser nur auf Wunsch")
    try await a.sync.show(web, true)
    check(a.sync.isShown(web) && a.sync.address(web) == nil && a.sync.web.count == 1, "Nur dieses Heft, noch ohne Freigabe")
    var seen = try await a.school.call("webBook", ["book": web.uuidString.lowercased()])
    // A new notebook starts with an empty page of its own.
    func own() -> JSON { seen.rows("pages").first { $0.text("id") == shownPage.uuidString.lowercased() } ?? [:] }
    let text = own().text("text")
    check(text.contains("Zellatmung") && !text.contains("Muster"), "Privates fehlt: " + text)
    check(seen.rows("pages").count == 2, "Alle Seiten des Hefts")
    a.edit("Sichtbar") { $0.name = "Atmung" }
    await a.run()
    await a.sync.showInBrowser()
    seen = try await a.school.call("webBook", ["book": web.uuidString.lowercased()])
    check(own().text("title") == "Atmung", "Änderung erscheint")
    // Written on in the browser: the picture says where its objects are, the app understands the result.
    let id = web.uuidString.lowercased(), pid = shownPage.uuidString.lowercased()
    let raw = try await a.school.call("webPage", ["book": id, "id": pid])
    let shown = raw["shown"] as? JSON ?? [:]
    let sheets = try JSONSerialization.jsonObject(with: Data(shown.text("sheets").utf8)) as! [JSON]
    let page = a.page("Atmung")!
    check(sheets.count == 1 && sheets[0]["items"] as? [String] == [page.items[0].id.uuidString], "Nur Sichtbares im Bild")
    check((sheets[0]["box"] as? [Double])?.first == 0 && shown.text("body") == raw.text("body"), "Endlose Seite beginnt links oben")
    var content = try JSONSerialization.jsonObject(with: Data(raw.text("body").utf8)) as! JSON
    var inner = content["page"] as! JSON
    let browser = try JSONSerialization.jsonObject(with: Data(ProcessInfo.processInfo.environment["BROWSER_PAGE"]!.utf8)) as! JSON
    var made = browser["page"] as! JSON
    inner["items"] = (inner["items"] as! [Any]) + (made["items"] as! [Any])
    content["page"] = inner
    made["node"] = web.uuidString
    func body(_ x: JSON) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: x), as: UTF8.self) }
    let fresh = made.text("id").lowercased()
    _ = try await a.school.call("push", ["book": id, "born": seen["born"]!, "entries": [
      ["id": pid, "kind": "page", "base": raw["rev"]!, "body": try body(content), "files": [Any]()],
      ["id": fresh, "kind": "page", "base": 0, "body": try body(["v": 1, "page": made]), "files": [Any]()],
    ]])
    await a.run()
    let written = a.page("Atmung")!.items
    check(written.count == 6 && written[1].hidden, "Aus dem Browser, Privates bleibt: \(written.count)")
    let line = written.last!
    check(line.kind == .marker && line.points.count == 3 && line.hit(CGPoint(x: 150, y: 210), 4), "Strich liegt richtig")
    let sheet = a.page("Im Browser")!
    check(sheet.titleItem?.value == "Im Browser" && sheet.items.count == 4 && sheet.node == web, "Neue Seite aus dem Browser")
    await a.run()
    await a.sync.showInBrowser()
    let after = try await a.school.call("webPage", ["book": id, "id": pid])
    check((after["shown"] as? JSON)?.text("body") == after.text("body"), "Neues Bild nach dem Abgleich: " + a.sync.status)
    print("✓ Im Browser geschrieben")
    try await a.sync.share(web, "Glucose1")
    check(a.sync.address(web)?.contains("/heft#") == true && BookSyncer.code(a.sync.address(web)!) != nil, "Adresse und QR-Code")
    try await a.sync.share(web, nil)
    check(a.sync.address(web) == nil && a.sync.isShown(web), "Freigabe beendet")
    try await a.sync.show(web, false)
    check(!a.sync.isShown(web), "Nicht mehr im Browser")
    print("✓ Browseransicht")

    // Signed in without a password after a restart. Only in the test's own keychain entry.
    defer { DeviceKey.write(a.school.server, nil) }
    await a.school.remember(true)
    let again = School()
    again.server = a.school.server
    let back = try await again.resume()
    check(back && again.user.text("login") == "lehrer", "Angemeldet bleiben")
    check(again.device == a.school.device, "Zugang nach dem Neustart bekannt")
    _ = try await a.school.call("unlinkDevice", ["id": a.school.device!])
    let blocked = try await School.fresh(a.school.server).resume()
    check(!blocked && DeviceKey.read(a.school.server) == nil, "Gesperrtes Gerät")
    print("✓ Angemeldet bleiben")

    // Switching off.
    try await b.sync.turnOff(bio, everywhere: false)
    b.edit("Zellkern") { $0.items.append(stroke(80)) }
    await b.run()
    await a.run()
    check(a.page("Zellkern")?.items.count == 2, "Ausgeschaltet wird nichts gesendet")
    try await b.sync.turnOn(bio, "Bio")
    await a.run()
    check(a.page("Zellkern")?.items.count == 3 && a.pages(bio) == b.pages(bio), "Wieder eingeschaltet ohne Doppelte")
    try await a.sync.turnOff(bio, everywhere: true)
    await b.run()
    check(!b.sync.isOn(bio) && b.page("Zellkern") != nil && b.m.error == nil, "Überall beendet, Inhalt bleibt")
    print("✓ Schalter")

    try await layered(password)
    try await newer(password)
    try await everything(password)
    try await oneByOne(password)
    try await licence(a.school, password)
    try await farewell(password)

    // An older app does not touch what a newer one wrote.
    var newer = try SyncBody(page: Sheet()).encoded()
    newer = Data(String(decoding: newer, as: UTF8.self).replacingOccurrences(of: "\"v\":1", with: "\"v\":\(SyncBody.version + 1)").utf8)
    check((try? SyncBody.decode(newer)) == nil, "Neueres Format")

    // Without the common version nobody loses anything either.
    let base = Sheet(name: "S", items: [stroke(1)])
    var x = base, y = base
    x.items.append(stroke(2))
    y.items.append(stroke(3))
    let (data, clash) = try SyncScan.merge(nil, try SyncBody(page: x).encoded(), try SyncBody(page: y).encoded(), kind: "page")
    check(try SyncBody.decode(data).page?.items.count == 3 && !clash, "Vereinigung ohne Ausgangsstand")
    // A crop is part of the object: it travels and merges like any other change.
    let photo = Sheet(name: "S", items: [Item(kind: .image, box: CGRect(x: 0, y: 0, width: 100, height: 80), asset: "a.png")])
    var cut = photo, drawn = photo, other = photo
    cut.items[0].crop(to: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5))
    drawn.items.append(stroke(4))
    other.items[0].crop(to: CGRect(x: 0.4, y: 0.4, width: 0.5, height: 0.5))
    func body(_ s: Sheet) throws -> Data { try SyncBody(page: s).encoded() }
    check(SyncBody.hash(try body(cut)) != SyncBody.hash(try body(photo)), "Zuschnitt ändert den Fingerabdruck")
    let (both, none) = try SyncScan.merge(try body(photo), try body(cut), try body(drawn), kind: "page")
    let merged = try SyncBody.decode(both).page!
    check(!none && merged.items.count == 2 && merged.items[0] == cut.items[0], "Zuschnitt und Strich zusammengeführt")
    check(try SyncScan.merge(try body(photo), try body(cut), try body(other), kind: "page").1, "Zwei Zuschnitte sind ein Konflikt")
    // Another paper in one place, writing in the other: never anything outside the new sheet.
    // The same cases in handbook.test.mjs and CoreTest.kt.
    func paged(_ paper: Paper, _ y: Double?) throws -> Data {
      var s = base
      s.paper = paper
      s.items = y.map { [Item(kind: .rect, box: CGRect(x: 10, y: $0, width: 50, height: 20))] } ?? []
      s.items.indices.forEach { s.items[$0].id = base.items[0].id }
      return try body(s)
    }
    let empty = try paged(.portrait, nil)
    let turnedThere = (try paged(.portrait, 750), try paged(.landscape, nil))
    // Without a common origin the paper of the server counts, so only the second pair leaves something outside.
    for (from, (mine, theirs)) in [(empty, (try paged(.landscape, nil), try paged(.portrait, 750))), (empty, turnedThere), (nil, turnedThere)] {
        let (d, clash) = try SyncScan.merge(from, mine, theirs, kind: "page")
        let (got, sent) = (try SyncBody.decode(d).page, try SyncBody.decode(theirs).page)
        check(clash && got == sent, "Außerhalb des neuen Blatts: Kopie statt Mischung")
    }
    let (turned, copyNeeded) = try SyncScan.merge(empty, try paged(.landscape, nil), try paged(.portrait, 100), kind: "page")
    let turnedPage = try SyncBody.decode(turned).page!
    check(!copyNeeded && turnedPage.paper == .landscape && turnedPage.items.count == 1, "Passt alles: wie bisher")
    do {
    // What was hidden is never shown by a merge. The same cases in handbook.test.mjs and CoreTest.kt.
    func hidden(_ layer: String, _ off: [String]?, _ items: [(String, Bool)]? = nil, _ paper: Paper = .portrait) throws -> Data {
      var s = base
      s.paper = paper
      s.layers = [LayerStyle(name: layer)]
      s.off = off
      let list = items ?? [(layer, false), (layer, false)]
      s.items = list.enumerated().map { n, x in
        var t = Item(kind: .rect, box: CGRect(x: 10, y: 750, width: 50, height: 20))
        t.id = [base.items[0].id, UUID(uuidString: "00000000-0000-0000-0000-000000000002")!][n]
        (t.layer, t.hidden) = x
        return t
      }
      return try body(s)
    }
    func visible(_ from: Data?, _ mine: Data, _ theirs: Data) throws -> [String] {
      let p = try SyncBody.decode(try SyncScan.merge(from, mine, theirs, kind: "page").0).page!
      return p.items.filter { !$0.hidden && !(p.off ?? []).contains($0.layer ?? "Notizen") }.map { $0.layer ?? "Notizen" }
    }
    let was = try hidden("X", nil), hid = try hidden("X", ["X"]), renamed = try hidden("Y", nil)
    for (mine, theirs) in [(hid, renamed), (renamed, hid)] {
      for from in [was, nil] { check(try visible(from, mine, theirs).isEmpty, "Umbenannt und ausgeblendet") }
    }
    let split = try hidden("X", nil, [("X", false), ("Z", false)])
    let (a1, b1) = (try hidden("X", ["X"], [("X", false), ("Z", false)]), try hidden("X", nil, [("Z", false), ("Z", false)]))
    for (mine, theirs) in [(a1, b1), (b1, a1)] { check(try visible(split, mine, theirs) == ["Z"], "Verschoben: nur das Verborgene bleibt weg") }
    let one = try hidden("X", nil, [("X", false)]), private1 = try hidden("X", nil, [("X", true)])
    var moved = try SyncBody.decode(one).page!
    moved.items[0].value = "neu"
    let changed = try body(moved)
    for (mine, theirs) in [(private1, changed), (changed, private1)] { check(try visible(one, mine, theirs).isEmpty, "Privat und geändert") }
    check(try visible(one, try hidden("X", ["X"], [], .landscape), one).isEmpty, "Serverfassung beim Papier")
    check(try visible(hid, was, hid) == ["X", "X"], "Wieder eingeblendet gilt")
    }
    // The same results as `joined` in store.js and Json.kt.
    func layers(_ b: String?, _ m: String, _ t: String) throws -> String {
      func page(_ l: String) -> Data { Data(#"{"v":4,"page":{"items":[],"layers":\#(l)}}"#.utf8) }
      let (d, clash) = try SyncScan.merge(b.map(page), page(m), page(t), kind: "page")
      check(!clash, "Ebenen machen keine Kopie")
      let p = (try JSONSerialization.jsonObject(with: d) as! JSON)["page"] as! JSON
      return String(decoding: try JSONSerialization.data(withJSONObject: p["layers"]!, options: .sortedKeys), as: UTF8.self)
    }
    let two = #"[{"name":"A"},{"name":"B"}]"#
    check(try layers(two, #"[{"name":"A","opacity":1},{"name":"B"}]"#, #"[{"name":"B"},{"maske":[1],"name":"A"}]"#) == #"[{"name":"B"},{"maske":[1],"name":"A","opacity":1}]"#, "Ordnung dort, Werte von beiden")
    check(try layers(two, #"[{"name":"B"},{"name":"A","neu":1}]"#, #"[{"name":"A"},{"name":"B","neu":2}]"#) == #"[{"name":"B","neu":2},{"name":"A","neu":1}]"#, "Ordnung hier")
    check(try layers(two, #"[{"name":"B"}]"#, #"[{"name":"A"},{"name":"B"},{"name":"C"}]"#) == #"[{"name":"B"},{"name":"C"}]"#, "Hier gelöscht, dort ergänzt")
    check(try layers(two, #"[{"name":"B"}]"#, #"[{"name":"A","neu":1},{"name":"B"}]"#) == #"[{"name":"B"},{"name":"A","neu":1}]"#, "Gelöscht, aber dort geändert: bleibt")
    check(try layers(nil, #"[{"name":"A","neu":1}]"#, #"[{"name":"A","opacity":0.5}]"#) == #"[{"name":"A","neu":1,"opacity":0.5}]"#, "Ohne Ausgangsstand")
    // Hidden here and there: both stay hidden, in any order. The same cases in handbook.test.mjs and CoreTest.kt.
    func off(_ b: String, _ m: String, _ t: String) throws -> [String] {
      func page(_ l: String) -> Data { Data(#"{"v":1,"page":{"items":[],"off":\#(l)}}"#.utf8) }
      let d = try SyncScan.merge(page(b), page(m), page(t), kind: "page").0
      return ((try JSONSerialization.jsonObject(with: d) as! JSON)["page"] as! JSON)["off"] as? [String] ?? []
    }
    check(try off("[]", #"["A"]"#, #"["B"]"#) == ["B", "A"], "Beide Ebenen bleiben verborgen")
    check(try off(#"["A","B"]"#, #"["B"]"#, #"["A"]"#) == [], "Beide wieder sichtbar")
    // Renamed here, made invisible there: a copy instead of silently showing it.
    func torn(_ l: String, _ name: String, _ off: String = "[]") -> Data {
      Data(#"{"v":4,"page":{"items":[{"id":"1","layer":"\#(name)"}],"off":\#(off),"layers":[\#(l)]}}"#.utf8)
    }
    let (start, renamed) = (torn(#"{"name":"A"}"#, "A"), torn(#"{"name":"C"}"#, "C"))
    check(try SyncScan.merge(start, renamed, torn(#"{"name":"A","opacity":0}"#, "A"), kind: "page").1, "Umbenannt und durchsichtig")
    check(try SyncScan.merge(start, torn(#"{"name":"A"}"#, "A", #"["A"]"#), renamed, kind: "page").1, "Ausgeblendet und umbenannt")
    check(try !SyncScan.merge(start, renamed, start, kind: "page").1, "Nur umbenannt")
    print("Abgleich in Ordnung")
  }
}
