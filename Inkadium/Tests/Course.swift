import AVFoundation
import AppKit

func check(_ ok: Bool, _ text: String, line: Int = #line) {
  guard ok else {
    print("FEHLER Zeile \(line): \(text)")
    exit(1)
  }
}
@main struct CourseTest {
  static var dirs = [URL]()
  @MainActor static func board() -> Board {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    dirs.append(dir)
    return Board(root: dir)
  }
  @MainActor static func connect(_ m: Board, _ login: String, _ password: String, _ server: String? = nil) async throws -> School {
    let s = School()
    s.server = server ?? CommandLine.arguments[1]
    s.user = try await s.call("login", ["login": login, "password": password])["user"] as! JSON
    s.attach(m)
    try await s.sync(m, all: true)
    return s
  }
  // Changes of the outline run in the background.
  @MainActor static func settle(_ s: School) async throws {
    for _ in 0..<6 {
      try await Task.sleep(nanoseconds: 30_000_000)
      while s.busy { try await Task.sleep(nanoseconds: 20_000_000) }
    }
  }
  @MainActor static func sync(_ s: School, _ m: Board) async throws {
    try await settle(s)
    s.act { try await s.sync(m, all: true) }
    try await settle(s)
    check(m.error == nil, m.error ?? "")
  }
  @MainActor static func confirm(_ m: Board, _ s: School) async throws {
    check(m.question != nil, "Rückfrage fehlt")
    m.question?.action()
    m.question = nil
    try await settle(s)
  }
  static func stroke(_ color: String, _ y: CGFloat) -> Item {
    var t = Item(kind: .pen)
    t.ink.color = color
    t.points = (0...20).map { CGPoint(x: 100 + CGFloat($0) * 15, y: y) }
    t.finish()
    return t
  }
  @MainActor static func find(_ m: Board, _ name: String, _ area: String? = nil) -> Sheet? {
    m.lib.pages.first { $0.name == name && (area == nil || $0.course?.tag.area == area) }
  }
  @MainActor static func node(_ m: Board, _ title: String) -> Node? {
    m.lib.nodes?.first { $0.title == title }
  }
  @MainActor static func color(_ m: Board, _ s: Sheet, _ p: CGPoint) throws -> [UInt8] {
    let raw = try m.coursePictures(s, paper: true)[0].image.components(separatedBy: ",")[1]
    let image = NSBitmapImageRep(data: Data(base64Encoded: raw)!)!
    let c = image.colorAt(x: Int(p.x * 2), y: Int(p.y * 2))!
    return [c.redComponent, c.greenComponent, c.blueComponent].map { UInt8($0 * 255) }
  }
  @MainActor static func main() async throws {
    defer { for d in dirs { try? FileManager.default.removeItem(at: d) } }
    let first = ProcessInfo.processInfo.environment["TEST_PASS"]!
    let setup = School()
    setup.server = CommandLine.arguments[1]
    setup.user = try await setup.call("login", ["login": "admin", "password": first])["user"] as! JSON
    let c = try await setup.call("createCourse", ["title": "Chemie"]).text("id")
    let pass = UUID().uuidString
    for login in ["anna", "ben"] {
      _ = try await setup.call(
        "createUser", ["login": login, "name": login.capitalized, "role": "student", "password": first])
      let s = School()
      s.server = setup.server
      _ = try await s.call("login", ["login": login, "password": first])
      let u = try await s.call("password", ["current": first, "password": pass])["user"] as! JSON
      _ = try await setup.call("member", ["course": c, "user": u.text("id"), "add": true])
    }

    // A library from 0.14: one shared page, one private page and a link to the shared one.
    let mac = board()
    let account = setup.server + "|" + setup.user.text("id") + "|"
    let key = "Kurs · Chemie"
    let link = try await setup.call(
      "createNode", ["course": c, "kind": "page", "title": "Tafelbild", "area": "library", "pages": [["title": "T"]]])
    var shared = Sheet(book: key, name: "Tafelbild", paper: .portrait, items: [stroke("0000FF", 200)])
    shared.section = "Ringe"
    let hidden = Sheet(book: key, name: "Nur für mich", items: [stroke("000000", 100)])
    mac.lib.pages[0].items = [Item(kind: .link, value: NodeLink.string(shared.id))]
    mac.lib.pages += [shared, hidden]
    mac.lib.courseBooks = [account + c: key]
    mac.lib.sharedPages = [
      shared.id.uuidString: PageShare(
        account: account, course: c, section: "x", remote: link.text("id"), rev: 1, signature: "alt")
    ]
    mac.adopt()
    let untouched = mac.lib
    let early = School()
    early.server = setup.server
    early.user = setup.user
    early.courses = [["id": c, "title": "Chemie"]]
    early.mirror(mac, ["course": ["id": c], "sections": [JSON](), "live": [JSON]()])
    check(mac.lib == untouched, "Alter Server ändert nichts")
    let teacher = try await connect(mac, "admin", first)
    let board1 = find(mac, "Tafelbild")!
    check(board1.id.uuidString.lowercased() == link.text("id") && board1.course?.original == true, "Kennung")
    check(board1.items.count == 1 && !board1.items[0].locked, "Original bleibt bearbeitbar")
    check(NodeLink.target(mac.lib.pages[0].items[0].value) == board1.id, "Link folgt der neuen Kennung")
    let own = find(mac, "Nur für mich")!
    check(own.course == nil && mac.bookTitle(own.book) == "Kurs · Chemie (privat)", "Privates bleibt privat")
    check(mac.courseTag(own.node) == nil, "Privates Heft gehört nicht zum Kurs")
    check(node(mac, "Vorbereitung") != nil && node(mac, "Schülerhefte") != nil && node(mac, "Anna") != nil, "Bereiche")
    try await sync(teacher, mac)
    try await sync(teacher, mac)
    check(find(mac, "Tafelbild")!.course?.rev == 2, "Genau eine Übertragung")
    check(teacher.detail.rows("nodes").filter { $0.text("kind") == "page" }.count == 1, "Nichts Privates auf dem Server")
    print("Umstellung eines alten Kurshefts OK")

    // Student library.
    let tablet = board()
    let anna = try await connect(tablet, "anna", pass)
    check(node(tablet, "Vorbereitung") == nil && node(tablet, "Ben") == nil && node(tablet, "Mein Heft") != nil, "Sicht der Schülerin")
    tablet.open(board1.id)
    check(tablet.page.course?.loaded == nil && tablet.readOnly, "Noch nicht geladen")
    try await anna.load(tablet, board1.id)
    check(tablet.page.items.count == 1 && tablet.page.items[0].locked && tablet.readOnly, "Nur lesen")
    let beforeNote = tablet.selection
    tablet.stickyNote("FFE98A")
    check(tablet.selection == beforeNote && tablet.page.items.count == 1, "Keine Haftnotiz bei Schreibschutz")
    let blue = try color(tablet, tablet.page, CGPoint(x: 200, y: 200))
    check(blue[2] > 180 && blue[0] < 90, "Bild der Tafel \(blue)")
    tablet.edit { $0.items.append(stroke("FF0000", 50)) }
    check(tablet.page.items.count == 1 && tablet.error != nil, "Schreibschutz")
    tablet.error = nil

    // New section and page in preparation, with a link into the library.
    let prep = node(mac, "Vorbereitung")!.id
    let ring = mac.newNode(.section, "Ringe", in: prep)!
    try await settle(teacher)
    check(mac.lib.nodes!.first { $0.id == ring }?.course?.area == "prep", "Abschnitt auf dem Server")
    var sheet = Sheet(name: "Aufgabe", paper: .portrait, items: [stroke("0000FF", 300)])
    sheet.node = ring
    var jump = Item(kind: .link, box: CGRect(x: 100, y: 500, width: 300, height: 50), value: NodeLink.string(board1.id))
    jump.label = "Tafelbild"
    sheet.items.append(jump)
    mac.add(sheet)
    try await sync(teacher, mac)
    check(find(mac, "Aufgabe")!.course?.rev == 1, "Neue Seite übertragen")
    try await sync(anna, tablet)
    check(find(tablet, "Aufgabe") == nil, "Vorbereitung bleibt verborgen")

    // Second device of the same person: goes on with the page.
    let pad = board()
    let second = try await connect(pad, "admin", first)
    pad.open(sheet.id)
    try await second.load(pad, sheet.id)
    check(pad.page.name == "Aufgabe" && !pad.readOnly && pad.page.items == find(mac, "Aufgabe")!.items, "Zweites Gerät bearbeitet")
    pad.copyCourse(pad.page)
    check(pad.page.course == nil && !pad.readOnly && pad.courseTag(pad.page.node) == nil, "Private Kopie")

    // Search in a whole school: name in any order, class, without accents.
    let many: [JSON] = (0..<1500).map { ["id": "s\($0)", "name": "Kind\($0) Müller", "login": "k\($0)", "class": "\(5 + $0 / 250)\($0 % 2 == 0 ? "a" : "b")"] }
    let began = Date.now
    check(School.find(many, ["s3"], "", "").count == 1, "Mitglieder ohne Suche")
    check(School.find(many, [], "muller kind1499", "").count == 1, "Suche nach Namen")
    check(School.find(many, [], "", "7b").count == 125, "Suche nach Klasse")
    check(Date.now.timeIntervalSince(began) < 0.5, "Suche schnell genug")

    // For everybody with the code, until it ends.
    let end = Int(Date.now.timeIntervalSince1970) + 600
    let made = try await teacher.call("setCode", ["id": sheet.id.uuidString.lowercased(), "expires": end])
    let visitor = School()
    visitor.server = teacher.server
    check(try await visitor.call("openCode", ["code": made.text("code")]).rows("pages").count == 1, "Seite mit Code")
    _ = try await teacher.call("endCode", ["id": sheet.id.uuidString.lowercased()])
    check((try? await visitor.call("openCode", ["code": made.text("code")])) == nil, "Code beendet")

    // Distribute twice.
    let distribute: JSON = ["id": sheet.id.uuidString.lowercased(), "all": true, "section": "Allgemein"]
    check(try await teacher.call("distribute", distribute)["count"] as? Int == 2, "Verteilen")
    check(try await teacher.call("distribute", distribute)["count"] as? Int == 0, "Wiederholung")
    try await sync(anna, tablet)
    let work = find(tablet, "Aufgabe")!
    tablet.open(work.id)
    try await anna.load(tablet, work.id)
    check(!tablet.readOnly && tablet.page.course?.tag.fixed == true, "Eigene Kopie")
    check(tablet.courseLink(at: CGPoint(x: 200, y: 520)) == board1.id, "Link im Seitenbild")
    let before = tablet.lib.pages.count
    tablet.removePage()
    check(tablet.lib.pages.count == before && tablet.error != nil, "Verteilte Seite bleibt")
    tablet.error = nil
    tablet.edit { $0.items.append(stroke("00AA00", 400)) }
    tablet.page.course?.answers = ["C6H6"]
    try await sync(anna, tablet)
    try await sync(anna, tablet)
    check(tablet.page.course?.version == 1 && tablet.page.items.contains { $0.isStroke && !$0.locked }, "Objekte bleiben bearbeitbar")

    // The teacher corrects on a layer of its own.
    try await sync(teacher, mac)
    mac.open(work.id)
    try await teacher.load(mac, work.id)
    check(mac.page.course?.answers == ["C6H6"] && !mac.readOnly, "Schülerseite geöffnet")
    check(mac.page.items.allSatisfy(\.locked), "Schülerarbeit ist gesperrt")
    let green = try color(mac, { var s = mac.page; s.course = nil; return s }(), CGPoint(x: 200, y: 400))
    check(green[1] > 130 && green[0] < 90, "Schülerstrich sichtbar \(green)")
    mac.edit { $0.items.append(stroke("FF0000", 450)) }
    mac.edit { $0.items.append(stroke("FF0000", 460)) }
    mac.undo()
    try await sync(teacher, mac)
    check(mac.page.course?.correction == 1, "Korrektur übertragen")
    mac.undo()
    mac.undo(true)
    check(mac.page.course?.correction == 1 && mac.page.items.filter { !$0.locked }.count == 1, "Rückgängig behält den Serverstand")

    // Shown anonymously: only the work of the pupil, never the correction. Covers are part of the picture.
    func pixel(_ image: CGImage, _ x: CGFloat, _ y: CGFloat) -> [UInt8] {
      let c = NSBitmapImageRep(cgImage: image).colorAt(x: Int(x * 2), y: Int(y * 2))!
      return [c.redComponent, c.greenComponent, c.blueComponent].map { UInt8($0 * 255) }
    }
    let sheets = try mac.anonymousSheets(mac.page)
    check(sheets.count == 1, "Ein Blatt")
    check(pixel(sheets[0], 200, 450)[1] > 200, "Korrektur fehlt im Klassenbild")
    let covered = Board.anonymousImage(sheets[0], covers: [CGRect(x: 0, y: 0, width: 1, height: 0.1)], answer: "C6H6")!
    check(pixel(covered, 200, 40)[0] < 60 && pixel(covered, 200, 400)[1] > 130, "Abdeckung oben, Arbeit sichtbar")
    check(covered.height > sheets[0].height, "Antwort unter dem Blatt")
    mac.anonymousPicture = covered
    mac.still = covered
    mac.toggleStill()
    check(!mac.anonymousActive && mac.still != nil && mac.still !== covered, "Nach dem Beenden ein leeres Blatt")
    let blank = mac.still
    mac.toggleStill()
    mac.toggleStill()
    check(mac.still === blank, "„Live fortsetzen“ zeigt keine Schülerseite")
    let pupilPage = mac.page.id
    mac.open(board1.id)
    mac.toggleStill()
    check(mac.still == nil, "Auf einer eigenen Seite wieder live")
    mac.open(pupilPage)

    // The lock does not depend on the window.
    mac.projector?.close()
    var stills = [CGImage?]()
    let watch = mac.$still.dropFirst().sink { stills.append($0) }
    mac.showAnonymous(covered)
    watch.cancel()
    check(mac.still === covered && stills.allSatisfy { $0 === covered }, "Abdeckung steht vor dem ersten Zeichnen")
    // A view that is already in a window could draw the live page before the lock is set.
    func reopen() {
      mac.projector?.close()
      var late = false
      let order = mac.$still.dropFirst().sink { _ in if mac.projector?.contentView is Audience { late = true } }
      mac.present()
      order.cancel()
      check(!late, "Sperre steht, bevor die Ansicht im Fenster hängt")
    }
    reopen()
    check(mac.still != nil && mac.still !== covered && !mac.anonymousActive, "Neues Klassenfenster: leeres Blatt")
    reopen()
    check(mac.still != nil && !mac.anonymousActive, "Auch beim nächsten Mal")
    mac.projector?.close()
    mac.open(board1.id)
    mac.present()
    check(mac.still == nil, "Auf einer eigenen Seite wieder live")
    mac.projector?.close()
    mac.open(pupilPage)

    try await sync(anna, tablet)
    check(tablet.page.items.filter(\.locked).contains { $0.asset.hasSuffix(".png") }, "Korrektur beim Kind sichtbar")
    check(tablet.page.items.contains { $0.isStroke && !$0.locked }, "Eigener Strich bleibt")
    let sent = try await setup.call("page", ["id": work.id.uuidString.lowercased()])
    check((sent["page"] as? JSON)?["version"] as? Int == 1, "Korrektur ändert die Schülerseite nicht")
    let red = try color(tablet, tablet.page, CGPoint(x: 200, y: 450))
    check(red[1] > 200, "Korrektur ist nicht Teil der Abgabe \(red)")

    // The student goes on, the correction refers to the older state.
    tablet.edit { $0.items.append(stroke("00AA00", 600)) }
    anna.submit(tablet)
    try await settle(anna)
    check(tablet.page.course?.state == "submitted" && tablet.readOnly, "Abgegeben \(anna.notice)")
    try await sync(teacher, mac)
    check(mac.page.course?.stale == true && mac.page.items.filter { !$0.locked }.count == 1, "Hinweis auf älteren Stand")
    check(teacher.supportsFeedback, "Rückmeldungen verfügbar")
    _ = try await teacher.call("setMaximum", ["id": work.id.uuidString.lowercased(), "maximum": 10])
    let grade = School.Assessment(draft: 0, maximum: 10, points: 7.5)
    teacher.review(mac, "returned", "Prüfe C2", grade: grade)
    try await settle(teacher)
    try await sync(anna, tablet)
    check(tablet.page.course?.feedback == "Prüfe C2" && !tablet.readOnly, "Rückgabe \(teacher.notice)")

    check(tablet.page.course?.responses?.first?.contains("von 10 Punkten") == true, "Punkte sichtbar")
    let openGrade = School.Assessment(draft: 2, maximum: 10, points: nil)
    teacher.review(mac, "reviewed", "Denk an den Index", grade: openGrade)
    try await settle(teacher)
    try await sync(anna, tablet)
    check(tablet.page.course?.responses?.count == 2 && !tablet.readOnly, "Neue Rückmeldung ohne neue Abgabe")

    // A rubric: parts add up, the pupil sees them once given back.
    check(Rubric.parse("Beobachtung 3\n\nDeutung: 4,5 ") == [Criterion(name: "Beobachtung", max: 3), Criterion(name: "Deutung", max: 4.5)], "Raster lesen")
    check(Rubric.parse("Ohne Punkte") == nil && Rubric.parse("") == [], "Zeilen ohne Punkte")
    let rubric = Rubric.parse("Beobachtung 3\nDeutung 4")!
    _ = try await teacher.call("setRubric", ["id": work.id.uuidString.lowercased(), "criteria": rubric.map(\.json)])
    let shownRubric = try await teacher.call("page", ["id": work.id.uuidString.lowercased()])
    check(Rubric.list(shownRubric.rows("rubric")) == rubric, "Raster geladen")
    var marked = School.Assessment(draft: (shownRubric["draft"] as! JSON)["rev"] as! Int, maximum: 7, points: nil)
    marked.rubric = rubric
    marked.scores = Rubric.scores(rubric, [])
    marked.scores[0].points = "2,5"
    marked.scores[0].comment = "Genau"
    marked.scores[1].points = "4"
    check(marked.scores.allSatisfy(\.valid) && !Score(name: "x", max: 3, points: "3,5").valid, "Werte prüfen")
    // Returned without all points: the draft is saved, the form learns its revision and stays open.
    var half = marked
    half.scores[1].points = ""
    var saved = 0, closed = false, failure = ""
    teacher.review(mac, "reviewed", "Gut", grade: half, then: { closed = true }, saved: { saved = $0 }, failed: { failure = $0 })
    try await settle(teacher)
    check(saved == half.draft + 1 && !closed && failure.contains("Anna"), "Abgelehnt \(saved) \(failure)")
    mac.error = nil
    marked.draft = saved
    // A changed rubric or a total without parts must be confirmed.
    let draftNow = try await teacher.call("page", ["id": work.id.uuidString.lowercased()])["draft"] as! JSON
    check(Rubric.conflict(rubric, draft: draftNow, typed: [:]).isEmpty, "Passt zum Raster")
    let renamed = Rubric.parse("Beobachten 3\nDeutung 4")!
    check(Rubric.conflict(renamed, draft: draftNow, typed: [:]).joined().contains("Genau"), "Umbenanntes Kriterium")
    check(Rubric.conflict([], draft: draftNow, typed: [:]).joined().contains("Genau"), "Raster entfernt")
    var older = draftNow
    older["stale"] = true
    check(!Rubric.conflict(rubric, draft: older, typed: [:]).isEmpty, "Von älterem Server geändert")
    check(!Rubric.conflict(rubric, draft: ["points": 6], typed: [:]).isEmpty, "Alte Gesamtpunkte")
    check(Rubric.conflict(renamed, draft: [:], typed: ["Beobachtung": ["2", "Offline notiert", "3"]]).joined().contains("Offline notiert"), "Lokal getippt")
    check(Rubric.conflict(rubric, draft: [:], typed: [:], total: "6").joined().contains("6"), "Lokale Gesamtpunkte gehen nicht verloren")
    check(Rubric.conflict([], draft: [:], typed: [:], total: "6").isEmpty, "Ohne Raster kein Konflikt")
    teacher.review(mac, "reviewed", "Gut", grade: marked) { closed = true }
    try await settle(teacher)
    check(closed, "Nach Erfolg schließt das Formular \(teacher.notice)")
    try await sync(anna, tablet)
    let latest = tablet.page.course?.responses?.first ?? ""
    check(latest.contains("6,5 von 7") || latest.contains("6.5 von 7"), "Summe sichtbar \(latest) \(teacher.notice)")
    check(latest.contains("Beobachtung: 2,5 von 3 · Genau") && latest.contains("Deutung: 4 von 4"), "Kriterien sichtbar \(latest)")
    // Conflict: changed in the browser and on the tablet.
    let state = (try await anna.call("page", ["id": work.id.uuidString.lowercased()]))["page"] as! JSON
    _ = try await anna.call(
      "save", ["id": work.id.uuidString.lowercased(), "rev": state["rev"]!, "content": [["answer": "Browser"]]])
    tablet.edit { $0.items.append(stroke("00AA00", 700)) }
    let count = tablet.page.items.count
    try await sync(anna, tablet)
    check(tablet.page.course?.answers == ["Browser"], "Neuer Stand geladen")
    let kept = tablet.lib.pages.first { $0.name.hasPrefix("Aufgabe · eigener Stand") }
    check(kept?.items.count == count && kept?.course == nil, "Eigener Stand bleibt erhalten")

    // Own pages of the student.
    let mine = node(tablet, "Mein Heft")!.id
    var note = Sheet(name: "Mitschrift", items: [stroke("0000FF", 100)])
    note.node = mine
    tablet.add(note)
    try await settle(anna)
    try await sync(anna, tablet)
    check(tablet.page.course?.version == 1 && tablet.page.course?.editable == true, "Eigene Seite übertragen")
    check(!tablet.canMove(note.id, to: node(tablet, "Inhaltsbibliothek")!.id), "Bibliothek ist geschützt")

    // Publishing asks first. Taking a page back asks as well.
    mac.open(sheet.id)
    let shelf = node(mac, "Inhaltsbibliothek")!.id
    check(mac.move(ring, to: shelf), "Verschieben")
    check(mac.lib.nodes!.first { $0.id == ring }?.course?.area == "prep", "Erst nach Rückfrage")
    try await confirm(mac, teacher)
    check(mac.lib.nodes!.first { $0.id == ring }?.course?.area == "library", "Veröffentlicht")
    try await sync(anna, tablet)
    check(find(tablet, "Aufgabe", "library") != nil, "Für den Kurs sichtbar")
    check(mac.page.items.count == 2 && !mac.readOnly, "Original weiter bearbeitbar")
    check(mac.move(sheet.id, to: own.node!), "Zurücknehmen")
    try await confirm(mac, teacher)
    check(find(mac, "Aufgabe")!.course == nil || find(mac, "Aufgabe", "student") != nil, "Wieder privat")
    check(mac.lib.pages.contains { $0.name == "Aufgabe" && $0.course == nil && $0.items.count == 2 }, "Original behalten")
    try await sync(anna, tablet)
    check(find(tablet, "Aufgabe", "library") == nil && find(tablet, "Aufgabe", "student") != nil, "Nur die Kopie bleibt")

    // A template that was deleted elsewhere stays in the archive.
    _ = try await setup.call("deleteNode", ["id": board1.id.uuidString.lowercased()])
    try await sync(teacher, mac)
    check(find(mac, "Tafelbild") == nil && mac.lib.trash?.contains { $0.id == board1.id } == true, "Original im Archiv")
    _ = try await setup.call("restoreNode", ["id": board1.id.uuidString.lowercased()])
    try await sync(teacher, mac)
    check(find(mac, "Tafelbild")?.items.count == 1 && find(mac, "Tafelbild")?.course?.original == true, "Original zurück")

    // Private branch: template in preparation, then distribution.
    let book = mac.newNode(.book, "Reihe", in: nil)!
    let part = mac.newNode(.section, "Einstieg", in: book)!
    _ = part
    teacher.cid = c
    let template = try await teacher.template(mac, book)
    try await sync(teacher, mac)
    check(mac.courseTag(template)?.area == "prep" && mac.courseTag(book) == nil, "Vorlage kopiert")
    check(try await teacher.call("distribute", ["id": template.uuidString.lowercased(), "all": true])["count"] as? Int == 4, "Heft verteilt")

    // Everything survives a restart, also without a connection.
    mac.save()
    let library = Board(root: dirs[0])
    check(library.lib.pages.count == mac.lib.pages.count, "Neustart")
    library.open(work.id)
    check(library.page.items.count == mac.lib.pages.first { $0.id == work.id }!.items.count, "Schülerseite offline lesbar")
    // A backup with course pages can be read again and becomes private.
    let other = board()
    try other.merge(dirs[0])
    check(other.lib.pages.allSatisfy { $0.course == nil } && other.lib.nodes!.allSatisfy { $0.course == nil }, "Sicherung ist privat")
    check(other.lib.pages.count == library.lib.pages.count + 1, "Sicherung vollständig")
    try await anywhere(setup, c, first)
    print("Kursnotizbuch, Rechte, Korrektur, Konflikte und Verteilen OK")

    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let target = dirs[0].deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: target) }
    library.relocate(to: library.assets, defaults: defaults)
    precondition(!library.copying && library.root == dirs[0])
    library.relocate(to: target, defaults: defaults)
    try Data("Test".utf8).write(to: library.assets.appendingPathComponent("test.bin"))
    library.edit { $0.name = "Während der Kopie" }
    while library.copying { try await Task.sleep(nanoseconds: 20_000_000) }
    guard let dest = defaults.url(forKey: Board.storageKey) else {
      throw SchoolError(library.transferStatus)
    }
    let migrated = Board(root: dest)
    precondition(migrated.page.name == "Während der Kopie")
    precondition(
      FileManager.default.fileExists(
        atPath: migrated.assets.appendingPathComponent("test.bin").path))
    precondition(FileManager.default.fileExists(atPath: library.file.path))
    print("Ordnerwechsel und parallele Änderungen OK")
    print("Swift ↔ Server, Seitenbilder und lokale Wiederherstellung OK")
    try await daily(setup, first)
    if CommandLine.arguments.count > 2 { try await old(CommandLine.arguments[2], first) }
  }
}

// One page on several devices and with two teachers.
extension CourseTest {
  @MainActor static func anywhere(_ setup: School, _ c: String, _ first: String) async throws {
    _ = try await setup.call("createUser", ["login": "co", "name": "Co", "role": "teacher", "password": first])
    let fresh = School()
    fresh.server = setup.server
    _ = try await fresh.call("login", ["login": "co", "password": first])
    let pass = UUID().uuidString
    let co = try await fresh.call("password", ["current": first, "password": pass])["user"] as! JSON
    _ = try await setup.call("coTeacher", ["course": c, "user": co.text("id"), "add": true])

    let (mac, pad, other) = (board(), board(), board())
    let a = try await connect(mac, "admin", first), b = try await connect(pad, "admin", first), o = try await connect(other, "co", pass)
    let picture = UUID().uuidString + ".png", secret = UUID().uuidString + ".m4a"
    try Data(repeating: 7, count: 3000).write(to: mac.assets.appendingPathComponent(picture))
    try Data(repeating: 8, count: 2000).write(to: mac.assets.appendingPathComponent(secret))
    var note = Item(kind: .text, box: CGRect(x: 50, y: 50, width: 90, height: 20), value: "Nur für mich")
    note.hidden = true
    var spoken = stroke("0000FF", 200)
    spoken.recordingID = secret
    var page = Sheet(name: "Überall", paper: .portrait, items: [
      spoken, note, Item(kind: .image, box: CGRect(x: 0, y: 300, width: 9, height: 9), asset: picture),
    ])
    page.node = node(mac, "Vorbereitung")!.id
    mac.add(page)
    try await sync(a, mac)
    check(find(mac, "Überall")!.course?.seeded == true, "Original auf dem Server")

    func open(_ s: School, _ m: Board) async throws -> Sheet {
      try await sync(s, m)
      m.open(page.id)
      try await s.load(m, page.id)
      check(m.page.id == page.id && !m.readOnly, "Bearbeitbar")
      return m.page
    }
    check(try await open(b, pad).items == page.items, "Gleiches Konto: alles da")
    check(FileManager.default.fileExists(atPath: pad.assets.appendingPathComponent(secret).path), "Aufnahme")
    let seen = try await open(o, other)
    check(seen.items.count == 2 && !seen.items.contains { $0.hidden || $0.recordingID != nil }, "Privates bleibt beim eigenen Konto")
    check(FileManager.default.fileExists(atPath: other.assets.appendingPathComponent(picture).path), "Bild")
    check(!FileManager.default.fileExists(atPath: other.assets.appendingPathComponent(secret).path), "Fremde Aufnahme")

    // The other teacher goes on, then the first one on the second device, then back at the first.
    other.edit { $0.items.append(stroke("FF0000", 400)) }
    try await sync(o, other)
    var now = try await open(b, pad)
    check(now.items.count == 4 && now.items[1].hidden && now.items[0].recordingID == secret, "Vereint mit Privatem")
    pad.edit { $0.items.append(stroke("00FF00", 500)) }
    try await sync(b, pad)
    now = try await open(a, mac)
    check(now.items == pad.page.items && now.items.count == 5, "Zurück am ersten Gerät")
    check(!mac.lib.pages.contains { $0.name.contains("eigener Stand") }, "Keine Kopie ohne Widerspruch")
    check(try await open(o, other).items.count == 4, "Privates bleibt weiterhin privat")

    // Layers and brush dynamics for everybody, the layer with the solution and what nobody here understands for nobody else.
    _ = try await open(a, mac)
    mac.edit {
      $0.items[0].layer = "Skizze"
      $0.items[0].extra = ["geheim": .text("x")]
      $0.items[0].ink.scatter = 0.3
      var mark = stroke("0000FF", 5)
      mark.extra = ["geheim": .bool(true)]
      $0.items[0].marks = [1: [mark]]
      let i = $0.items.firstIndex { $0.hidden }!
      $0.items[i].layer = "Lösung"
      $0.layers = ["Notizen", "Lösung", "Skizze"].map { LayerStyle(name: $0) }
      $0.layers![1].blend = "Abdunkeln"
      $0.layers![2].opacity = 0.5
      $0.off = ["Lösung"]
      $0.extra = ["geheim": .int(1)]
    }
    try await sync(a, mac)
    let styled = mac.page
    now = try await open(o, other)
    check(now.layers == [LayerStyle(name: "Notizen"), LayerStyle(name: "Skizze", opacity: 0.5)] && now.off == [], "Ebenen ohne die private: \(now.layers ?? [])")
    check(now.items.last?.ink.scatter == 0.3 && now.items.last?.layer == "Skizze", "Pinseldynamik")
    check(!String(decoding: try SyncBody(page: now).encoded(), as: UTF8.self).contains("geheim"), "Unbekanntes bleibt beim eigenen Konto")
    now = try await open(b, pad)
    check(now.items == styled.items && now.layers == styled.layers && now.off == styled.off && now.extra == styled.extra, "Gleiches Konto: alle Ebenen")
    other.edit { $0.layers![1].opacity = 0.25 }
    try await sync(o, other)
    now = try await open(b, pad)
    check(now.layers?.map(\.name) == ["Notizen", "Lösung", "Skizze"] && now.layers?[1].blend == "Abdunkeln" && now.layers?[2].opacity == 0.25, "Nur die Deckkraft geändert, private Ebene wieder dazwischen")
    check(now.items == styled.items && now.off == ["Lösung"] && now.extra == styled.extra, "Privates an seinem Platz")
    _ = try await open(a, mac)
    let rev = mac.page.course?.rev
    for _ in 0..<2 {
      try await sync(a, mac)
      try await sync(b, pad)
    }
    check(mac.page.course?.rev == rev && pad.page.course?.rev == rev && mac.page.layers == pad.page.layers, "Ruhe danach")
    mac.edit {
      $0.layers = nil
      $0.off = nil
    }
    try await sync(a, mac)
    _ = try await open(b, pad)
    check(pad.page.layers == nil && pad.page.items == mac.page.items, "Ebenenstile wieder entfernt")
    print("Ebenen auf Kursseiten OK")

    // Both at once: the later one keeps its state as a copy.
    mac.edit { $0.items.append(stroke("111111", 600)) }
    pad.edit { $0.items.append(stroke("222222", 610)) }
    try await sync(a, mac)
    now = try await open(b, pad)
    check(now.items == mac.page.items, "Neuer Stand")
    check(pad.lib.pages.first { $0.name.hasPrefix("Überall · eigener Stand") }?.items.count == 6, "Eigener Stand als Kopie")

    // From before this version: the picture is there, the original follows by itself and nobody gets a new revision.
    _ = try await a.call("putPage", ["id": id(page.id), "rev": mac.page.course!.rev, "title": "Überall", "pages": [["title": "T"]]])
    try await a.refresh(all: true)
    check(mac.page.course?.original == false && mac.page.course?.seeded == false, "Nur noch ein Bild")
    try await a.load(mac, page.id)
    check(mac.readOnly, "Bild ist nur zum Lesen")
    a.adopt(mac, page.id)
    try await settle(a)
    check(!mac.readOnly && mac.page.course?.seeded == true, "Hier weiterbearbeitet")
    check(try await open(o, other).items.count == mac.page.items.count, "Neue Grundlage für alle")

    // One PDF, one page of it private: nobody else gets the file.
    let paper = UUID().uuidString + ".pdf"
    try Data(repeating: 9, count: 900).write(to: mac.assets.appendingPathComponent(paper))
    var (one, two) = (Item(kind: .pdf, box: CGRect(x: 0, y: 0, width: 9, height: 9), asset: paper), Item(kind: .pdf, box: CGRect(x: 0, y: 20, width: 9, height: 9), asset: paper))
    one.index = 1
    two.index = 2
    two.hidden = true
    var mixed = Sheet(name: "Gemischt", paper: .portrait, items: [one, two])
    mixed.pdfText = "Geheim"
    mixed.node = node(mac, "Vorbereitung")!.id
    mac.add(mixed)
    try await sync(a, mac)
    try await sync(o, other)
    check(find(other, "Gemischt")?.course?.seeded == false, "Gemischtes PDF bleibt beim eigenen Konto")
    check((try? await o.call("source", ["id": id(mixed.id)])) == nil, "Kein Original für andere")
    try await sync(b, pad)
    pad.open(mixed.id)
    try await b.load(pad, mixed.id)
    check(!pad.readOnly && pad.page.items == mixed.items && pad.page.pdfText == "Geheim", "Eigenes zweites Gerät")

    // Somebody names a file that only lies on this device.
    let hushed = UUID().uuidString + ".png"
    try Data("privat".utf8).write(to: mac.assets.appendingPathComponent(hushed))
    try await sync(a, mac)
    _ = try await open(o, other)
    other.edit { $0.items.append(Item(kind: .image, box: CGRect(x: 0, y: 0, width: 9, height: 9), asset: hushed)) }
    try await sync(o, other)
    try await sync(a, mac)
    mac.open(page.id)
    try await a.load(mac, page.id)
    check(mac.readOnly && !mac.page.items.contains { $0.asset == hushed }, "Fremder Dateiname holt nichts hervor")

    // The other account on the same device keeps its pages.
    let both = try await connect(pad, "co", pass)
    check(Set(pad.lib.pages.filter { $0.id == mixed.id }.compactMap { $0.course?.tag.account }).count == 2, "Zwei Konten nebeneinander")
    check(pad.lib.pages.first { $0.id == mixed.id && $0.course?.original == true }?.items == mixed.items, "Original des ersten Kontos bleibt")
    both.reset()

    // While a recording runs its file is not sent, but it follows.
    let growing = UUID().uuidString + ".m4a"
    mac.recorder = try AVAudioRecorder(
      url: mac.assets.appendingPathComponent(growing),
      settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1])
    try Data("halb".utf8).write(to: mac.assets.appendingPathComponent(growing))
    mac.open(mixed.id)
    mac.edit {
      var t = stroke("0000FF", 50)
      t.recordingID = growing
      $0.items.append(t)
    }
    try await sync(a, mac)
    check(a.late.contains(mixed.id), "Wartet auf das Ende der Aufnahme")
    try Data("ganz fertig".utf8).write(to: mac.assets.appendingPathComponent(growing))
    mac.recorder = nil
    try await sync(a, mac)
    _ = try await open(b, pad)
    pad.open(mixed.id)
    try await b.load(pad, mixed.id)
    check((try? Data(contentsOf: pad.assets.appendingPathComponent(growing))) == Data("ganz fertig".utf8), "Ganze Aufnahme")
    var early = Sheet(name: "Früher", paper: .portrait, items: [stroke("0000FF", 200)])
    early.node = node(mac, "Vorbereitung")!.id
    a.sources = false
    mac.add(early)
    try await a.push(mac, force: true)
    check(find(mac, "Früher")?.course?.seeded == nil, "Ohne Original gesendet")
    try await sync(a, mac)
    try await sync(a, mac)
    check(find(mac, "Früher")?.course?.seeded == true && find(mac, "Früher")?.course?.rev == 1, "Nachgereicht")
    try await sync(b, pad)
    pad.open(early.id)
    try await b.load(pad, early.id)
    check(!pad.readOnly && pad.page.items == early.items, "Ältere Seite überall bearbeitbar")
    _ = try await setup.call("coTeacher", ["course": c, "user": co.text("id"), "add": false])
    print("Kursseiten auf jedem Gerät OK")
  }
}
