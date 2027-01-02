import AppKit
import SwiftUI
import Vision

// Renders the real interface in an off-screen window and drives the canvas with input events.
// The optimised build drops the message of a failed check, this one names the line.
private func precondition(_ ok: @autoclosure () -> Bool, _ what: @autoclosure () -> String = "", line: UInt = #line) {
  guard !ok() else { return }
  print("FEHLER: Zeile \(line) \(what())")
  exit(1)
}
@main struct InterfaceTest {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in
      do {
        try await run()
        exit(0)
      } catch {
        print(error)
        exit(1)
      }
    }
    app.run()
  }
  // A course notebook as the server describes it, for all designs and the new dialogs.
  @MainActor static func courseViews(
    _ m: Board, _ window: NSWindow, _ out: URL, _ capture: (String) async throws -> Void
  ) async throws {
    let s = School()
    s.server = "https://kurse.example"
    s.user = ["id": "l", "name": "Frau Beispiel", "role": "teacher"]
    s.courses = [["id": "k", "title": "Chemie 9b"]]
    s.cid = "k"
    s.modern = true
    let ids = (0..<60).map { _ in UUID().uuidString.lowercased() }
    let now = Date.now.timeIntervalSince1970
    func row(_ i: Int, _ kind: String, _ title: String, _ area: String, _ parent: Int?, _ more: JSON = [:]) -> JSON {
      (["id": ids[i], "kind": kind, "title": title, "area": area, "parent": parent.map { ids[$0] } ?? "", "rev": 1, "version": 1] as JSON)
        .merging(more) { $1 }
    }
    let names = ["Anna Muster", "Ben Beispiel", "Cem Probe", "Dana Test", "Emil Vorlage", "Finja Demo"]
    var nodes: [JSON] = [
      row(0, "section", "Alkane", "library", nil), row(1, "page", "Ethan", "library", 0, ["mine": true, "shown": now + 2400]),
      row(2, "folder", "Nächste Woche", "prep", nil, ["shown": now + 6 * 86400]), row(3, "page", "Alkene", "prep", 2),
    ]
    let states = ["submitted", "submitted", "open", "returned", "reviewed", "open"]
    for (k, name) in names.enumerated() {
      for (n, task) in [(1, "Ethan"), (3, "Alkene")] {
        let at = 4 + k * 3 + (n == 1 ? 0 : 1)
        nodes.append(row(at, "page", task, "student", nil, [
          "owner": "p\(k)", "state": states[n == 1 ? k : (k + 2) % 6], "source": ids[n], "fixed": true,
          "due": n == 1 ? now - 86400 : now + 5 * 86400, "handed": now - (k == 1 ? 3600 : 100_000),
          "fresh": k == 0,
        ]))
      }
      _ = name
    }
    let detail: JSON = [
      "course": ["id": "k", "title": "Chemie 9b", "owner": "l"], "standards": ["Mitschrift", "Hausaufgaben"],
      "members": names.enumerated().map { ["id": "p\($0.offset)", "name": $0.element, "role": "student"] },
      "groups": [["id": "g", "title": "Gruppe A", "members": ["p0"]]],
      "nodes": nodes,
    ]
    s.details = ["k": detail]
    s.ensureBooks(m)
    s.mirror(m, detail)
    s.digest("k")
    for i in m.lib.pages.indices where m.lib.pages[i].course != nil {
      let c = m.lib.pages[i].course!
      m.lib.pages[i].course!.loaded = c.version
      m.lib.pages[i].course!.shown = c.rev
      m.lib.pages[i].course!.loadedCorrection = c.correction
    }
    let page = UUID(uuidString: ids[4])!
    let i = m.lib.pages.firstIndex { $0.id == page }!
    m.lib.pages[i].course!.answers = ["C2H6"]
    m.lib.pages[i].course!.bodies = ["Zeichne die Strukturformel von Ethan."]
    m.collapsed = []
    m.showSide = true
    m.tool = .pen
    precondition(s.submissions(page).count == 4)
    func desk(_ design: String, _ dark: Bool, _ school: School = s) {
      UserDefaults.standard.set(design, forKey: "NWDesign")
      UserDefaults.standard.set(true, forKey: "NWKompaktStart")
      window.appearance = NSAppearance(named: dark || design == "Revu" ? .darkAqua : .aqua)
      window.contentView = NSHostingView(
        rootView: Desk(m: m, school: school).tint(teal).environment(\.colorScheme, dark || design == "Revu" ? .dark : .light))
    }
    func shoot(_ name: String, _ width: CGFloat, _ height: CGFloat) async throws {
      window.setContentSize(NSSize(width: width, height: height))
      let view = window.contentView!
      view.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 700_000_000)
      m.fit()
      try await Task.sleep(nanoseconds: 300_000_000)
      view.displayIfNeeded()
      precondition(view.bounds.width <= width + 0.5, "\(name) zu breit \(view.bounds.width)")
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
    }
    let shown = m.lib.pages
    let old = window.contentView
    for design in ["macOS", "Aqua Modern", "Aqua Klassik", "Revu", "Kompakt"] {
      let short = "Kurs-" + design.replacingOccurrences(of: " ", with: "-")
      for dark in design == "Revu" ? [true] : [false, true] {
        desk(design, dark)
        m.open(page)
        m.showSide = true
        try await shoot(short + (dark ? "-dunkel" : ""), 1280, 860)
        if !dark || design == "Revu" {
          // "Revu" needs 996 points even without a course, its tool column comes on top.
          try await shoot(short + "-960", design == "Revu" ? 1000 : 960, 620)
          m.showSide = false
          try await shoot(short + "-iPad-hoch", 834, 1100)
        }
      }
    }
    desk("Aqua Modern", false)
    m.open(UUID(uuidString: ids[1])!)
    try await shoot("Kurs-Bibliotheksseite", 1280, 860)
    // The account in every design, signed out too.
    let member = School()
    member.server = s.server
    member.take([
      "user": ["id": "x", "name": "Kim Beispiel", "login": "kim.beispiel@musterschule", "role": "admin",
        "org": ["id": "o", "title": "Musterschule Neustadt", "handle": "musterschule"]] as JSON,
      "license": ["plan": "frei", "title": "Frei", "state": "trial", "until": 1_800_000_000, "books": 3, "booksUsed": 3,
        "storage": 524_288_000, "used": 73_400_320, "features": ["sync", "webapp"]] as JSON,
    ])
    let guest = School()
    guest.server = s.server
    func accountDesk(_ design: String, _ dark: Bool, _ school: School) {
      desk(design, dark)
      window.contentView = NSHostingView(
        rootView: Desk(m: m, school: school, courses: true, account: true).tint(teal)
          .environment(\.colorScheme, dark || design == "Revu" ? .dark : .light))
    }
    for design in visualStyles {
      let short = "Konto-" + design.replacingOccurrences(of: " ", with: "-")
      for dark in design == "Revu" ? [true] : [false, true] {
        accountDesk(design, dark, member)
        try await shoot(short + (dark ? "-dunkel" : ""), 1280, 860)
        accountDesk(design, dark, guest)
        try await shoot(short + "-Anmelden" + (dark ? "-dunkel" : ""), 1000, 620)
      }
    }
    accountDesk("Kompakt", false, member)
    try await shoot("Konto-iPad-hoch", 834, 1100)
    window.contentView = old
    window.appearance = nil
    UserDefaults.standard.set("Aqua Modern", forKey: "NWDesign")
    precondition(m.lib.pages.count == shown.count)

    func picture<V: View>(_ name: String, _ size: CGSize, _ dark: Bool = false, _ v: V) async throws {
      let host = NSHostingView(
        rootView: v.tint(teal).frame(width: size.width, height: size.height, alignment: .top)
          .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, dark ? .dark : .light))
      host.frame = CGRect(origin: .zero, size: size)
      let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      w.isReleasedWhenClosed = false
      w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      w.contentView = host
      try await Task.sleep(nanoseconds: 500_000_000)
      let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
      host.cacheDisplay(in: host.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
    }
    let library = UUID(uuidString: ids[1])!
    let share = CGSize(width: 540, height: 660)
    m.open(library)
    for dark in [false, true] {
      let suffix = dark ? "-dunkel" : ""
      try await picture("Teilen-verteilen" + suffix, share, dark, ShareView(m: m, school: s, request: ShareRequest(), done: {}, signIn: {}))
      try await picture("Teilen-Code" + suffix, share, dark, ShareView(m: m, school: s, request: ShareRequest(code: true), done: {}, signIn: {}))
    }
    try await picture("Teilen-Code-aktiv", CGSize(width: 520, height: 480), false, CodeView(m: m, school: s, source: library, done: {}, embedded: true, active: ("ETHAN2026", Date(timeIntervalSince1970: now + 2400))))
    m.open(page)
    try await picture("Teilen-Auswahl", share, false, ShareView(m: m, school: s, request: ShareRequest(), done: {}, signIn: {}))
    try await picture("Teilen-abgemeldet", CGSize(width: 460, height: 220), false, ShareView(m: m, school: School(), request: ShareRequest(), done: {}, signIn: {}))

    let tasks = CGSize(width: 600, height: 560)
    let first = s.overview["k"]!.tasks[0].id
    for dark in [false, true] {
      let suffix = dark ? "-dunkel" : ""
      try await picture("Aufgaben-Lehrkraft" + suffix, tasks, dark, TasksView(m: m, school: s, done: {}, expanded: [first]))
      try await picture("Aufgaben-Personen" + suffix, tasks, dark, TasksView(m: m, school: s, done: {}, expanded: ["p2"], people: true))
      let criteria = Rubric.parse("Beobachtung 3\nDeutung 4\nFachsprache 2")!
      var marked = Rubric.scores(criteria, [])
      marked[0].points = "2,5"
      marked[0].comment = "Genau beschrieben"
      try await picture("Bewertungsraster" + suffix, CGSize(width: 420, height: 380), dark, ScoreGrid(scores: .constant(marked)).padding())
      try await picture("Bewertungsraster-Bearbeiten" + suffix, CGSize(width: 420, height: 420), dark, RubricEditor(school: s, page: "", old: criteria, done: { _ in }).padding())
      let paper = Board.anonymousImage(
        CGContext(data: nil, width: 1190, height: 1684, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!, covers: [], answer: "Es schäumt.")!
      try await picture("Anonym-Vorschau" + suffix, CGSize(width: 560, height: 700), dark, AnonymousPreview(m: m, target: AnonymousTarget(sheets: [paper], answers: ["C6H6"])))
      let plan: JSON = ["count": 3, "blocked": ["Ethan"], "recipients": names.enumerated().map { ["id": "p\($0)", "name": $1, "newCount": [2, 1, 0, 0, 0, 0][$0]] as JSON }]
      try await picture("Verteilen-Vorschau" + suffix, CGSize(width: 520, height: 400), dark, DistributeView(m: m, school: s, source: library, done: {}, embedded: true, plan: plan))
    }
    let pupil = School()
    pupil.server = s.server
    pupil.user = ["id": "p0", "name": "Anna Muster", "role": "student"]
    pupil.courses = s.courses
    pupil.cid = "k"
    pupil.modern = true
    var mine = Overview()
    mine.mine = [
      Work(id: UUID(), owner: "p0", name: "", title: "Stoffmenge und Teilchenzahl", state: "open", due: now - 90000),
      Work(id: UUID(), owner: "p0", name: "", title: "Versuchsprotokoll Titration", state: "returned", due: now + 2 * 86400, handed: now - 9000),
      Work(id: UUID(), owner: "p0", name: "", title: "Strukturformeln der Alkane", state: "open", due: now + 6 * 86400),
      Work(id: UUID(), owner: "p0", name: "", title: "Mitschrift Orbitale", state: "open"),
      Work(id: UUID(), owner: "p0", name: "", title: "Ethan", state: "submitted", due: now - 86400, handed: now - 3600),
      Work(id: UUID(), owner: "p0", name: "", title: "Methan", state: "reviewed", due: now - 86400, handed: now - 90000),
    ]
    pupil.overview = ["k": mine]
    for dark in [false, true] {
      try await picture("Aufgaben-Lernende" + (dark ? "-dunkel" : ""), tasks, dark, TasksView(m: m, school: pupil, done: {}))
    }
    try await picture("Kursverwaltung", CGSize(width: 1000, height: 860), false, SchoolView(m: m, school: s, show: .constant(true), account: .constant(false)) {})
    guest.server = "http://127.0.0.1:9"
    try await picture("Konto-geschlossen", CGSize(width: 560, height: 560), false, SignIn(m: m, school: guest, signup: false) {})
    m.fresh = true
    try await picture("Konto-Willkommen", CGSize(width: 560, height: 400), false, SignIn(m: m, school: guest) {})
    m.fresh = false
    let syncer = BookSyncer()
    syncer.attach(m, member)
    try await picture("Abgleich-Tarif", CGSize(width: 600, height: 560), false, SyncPanel(m: m, school: member, sync: syncer, show: .constant(true), connect: {}))
    syncer.status = "„8 Biologie“ · Bilder und Dateien · 120 von 300"
    syncer.progress = 0.4
    try await picture("Abgleich-Fortschritt", CGSize(width: 560, height: 200), false, SyncState(sync: syncer, waiting: 3).padding())
    syncer.progress = nil
    syncer.status = ""
    try await picture("Codes-gesperrt", CGSize(width: 520, height: 420), false, CodeView(m: m, school: member, source: library, done: {}, embedded: true))
    try await picture("Codes-und-Kurs", CGSize(width: 700, height: 520), false,
      VStack(alignment: .leading, spacing: 16) {
        ActiveCodes(m: m, school: s, codes: [ids[1]: "ETHAN2026", ids[2]: "K7MNPQ4R"])
        Divider()
        CourseSettings(m: m, school: s, teachers: [["id": "t", "name": "Herr Kollege"], ["id": "l", "name": "Frau Beispiel"]], search: "koll")
      }.padding())
    for dark in [false, true] {
      try await picture("Zufallswahl" + (dark ? "-dunkel" : ""), CGSize(width: 520, height: 640), dark,
        RaffleView(school: s, done: {}, pick: "p2", groups: [["p0", "p1", "p2"], ["p3", "p4", "p5"]]))
    }
    let crowd: [JSON] = (0..<60).map { ["id": "s\($0)", "name": "Kind\($0) Müller", "login": "kind\($0).mueller", "class": $0 < 30 ? "7a" : "7b", "role": "student"] }
    try await picture("Schuelersuche", CGSize(width: 720, height: 520), false, PupilView(m: m, school: s, all: crowd, search: "müller kind5", grade: "7b").padding())
  }
  // "Leisten anpassen": the window itself, arranged bars in every design, and enlarged windows.
  // The picture of the window server. Only it shows glass as the screen does.
  @MainActor static func onScreen(_ w: NSWindow, _ file: URL) -> NSBitmapImageRep? {
    try? FileManager.default.removeItem(at: file)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-o", "-l\(w.windowNumber)", file.path]
    guard (try? p.run()) != nil else { return nil }
    p.waitUntilExit()
    return (try? Data(contentsOf: file)).flatMap { NSBitmapImageRep(data: $0) }
  }

  // Share of the points that differ clearly.
  static func differing(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else { return 1 }
    var all = 0, other = 0
    for y in stride(from: 0, to: a.pixelsHigh, by: 2) {
      for x in stride(from: 0, to: a.pixelsWide, by: 2) {
        all += 1
        if let c = a.colorAt(x: x, y: y), let d = b.colorAt(x: x, y: y), abs(c.brightnessComponent - d.brightnessComponent) > 0.25 {
          other += 1
        }
      }
    }
    return Double(other) / Double(all)
  }

  @MainActor static func barWindows(_ out: URL) async throws {
    let m = Board(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    m.page = Sheet(name: "Leisten", paper: .portrait, grid: .dots)
    m.tool = .pen
    m.showSide = false
    let defaults = UserDefaults.standard
    let before = [PersonalDesk.key, "NWDesign", "NWToolEdge", "NWGroesse.overview"].map { ($0, defaults.object(forKey: $0)) }
    defer { for (key, value) in before { defaults.set(value, forKey: key) } }
    defaults.removeObject(forKey: PersonalDesk.key)
    defaults.set(true, forKey: "NWKompaktStart")
    defaults.set("oben", forKey: "NWToolEdge")
    func picture<V: View>(_ name: String, _ size: CGSize, _ dark: Bool, _ v: V) async throws {
      let host = NSHostingView(
        rootView: v.tint(teal).frame(width: size.width, height: size.height, alignment: .top)
          .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, dark ? .dark : .light))
      host.frame = CGRect(origin: .zero, size: size)
      let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      w.isReleasedWhenClosed = false
      w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      w.contentView = host
      try await Task.sleep(nanoseconds: 900_000_000)
      host.displayIfNeeded()
      let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
      host.cacheDisplay(in: host.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
      w.contentView = nil
    }
    let personal = PersonalDesk()
    defaults.set("Kompakt", forKey: "NWDesign")
    for dark in [false, true] {
      try await picture("Leisten-Fenster" + (dark ? "-dunkel" : ""), CGSize(width: 540, height: 660), dark,
        BarEditor(m: m, personal: personal, bar: .tools, close: {}))
    }
    try await picture("Leisten-Fenster-Oben", CGSize(width: 540, height: 660), false, BarEditor(m: m, personal: personal, bar: .top, close: {}))

    for design in ["Kompakt", "macOS", "Aqua Modern", "Revu"] {
      let tools = BarKind.tools.items(design)
      var layout = personal.layout(.tools, design)
      layout.move(design == "Revu" ? "Text" : "insert", to: "Auswahl", tools)
      for id in ["Lasso", "Laserpointer", "Hand"] { if let item = tools.first(where: { $0.id == id }) { layout.show(item, false) } }
      personal.setLayout(layout, .tools, design)
      for (kind, hidden, first) in [(BarKind.top, ["pages", "undo"], "overview"), (.foot, ["zoom", "help"], "pager"), (.pen, ["widths"], "colors")] {
        guard BarKind.of(design).contains(kind) else { continue }
        let items = kind.items(design)
        var layout = personal.layout(kind, design)
        for item in items where hidden.contains(item.id) { layout.show(item, false) }
        layout.move(first, to: layout.arranged(items)[0].id, items)
        personal.setLayout(layout, kind, design)
      }
    }
    precondition(PersonalDesk().shown(.tools, "Kompakt").first == "insert")
    precondition(!PersonalDesk().shown(.tools, "Kompakt").contains("Lasso"))
    precondition(PersonalDesk().shown(.top, "Kompakt").first == "overview")
    for (design, dark) in [("Kompakt", false), ("Kompakt", true), ("macOS", false), ("Aqua Modern", false), ("Revu", true)] {
      defaults.set(design, forKey: "NWDesign")
      try await picture("Leisten-angepasst-" + design + (dark ? "-dunkel" : ""), CGSize(width: 1100, height: 720), dark, Desk(m: m))
    }
    personal.reset(.tools, "Kompakt")
    personal.reset(.top, "Kompakt")
    precondition(PersonalDesk().shown(.tools, "Kompakt").contains("Lasso"))
    precondition(PersonalDesk().shown(.top, "Kompakt") == BarKind.top.items("Kompakt").map(\.id))

    // 60, 100 and 140 % in the smallest window: nothing may be wider than the window.
    let scaled = defaults.object(forKey: BarSize.key)
    defer { defaults.set(scaled, forKey: BarSize.key) }
    defaults.removeObject(forKey: PersonalDesk.key)
    m.showSide = false
    for design in ["Kompakt", "macOS", "Aqua Modern", "Revu"] {
      defaults.set(design, forKey: "NWDesign")
      for percent in [60.0, 100, 140] {
        defaults.set(percent, forKey: BarSize.key)
        for width in [960.0, 1280] {
          let dark = design == "Revu"
          let host = NSHostingView(rootView: Desk(m: m).tint(teal).environment(\.colorScheme, dark ? .dark : .light))
          let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
          w.isReleasedWhenClosed = false
          w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
          w.contentView = host
          try await Task.sleep(nanoseconds: 900_000_000)
          m.fit()
          try await Task.sleep(nanoseconds: 300_000_000)
          host.displayIfNeeded()
          precondition(host.bounds.width <= width + 0.5, "\(design) \(percent) % zu breit: \(host.bounds.width)")
          let file = out.appendingPathComponent("Groesse-\(design)-\(Int(percent))-\(Int(width)).png")
          w.orderFrontRegardless()
          try await Task.sleep(nanoseconds: 500_000_000)
          if let light = onScreen(w, file) {
            // "Hell" must look the same on a dark system.
            if !dark {
              NSApp.appearance = NSAppearance(named: .darkAqua)
              try await Task.sleep(nanoseconds: 700_000_000)
              let other = out.appendingPathComponent("Groesse-Systemdunkel-\(design)-\(Int(percent))-\(Int(width)).png")
              let shade = onScreen(w, other)
              NSApp.appearance = nil
              precondition(shade.map { differing(light, $0) < 0.005 } == true, "\(design) \(percent) % sieht bei dunklem System anders aus")
              try? FileManager.default.removeItem(at: other)
            }
          } else {
            // Without the right to record the screen. Glass shows some symbols white in this picture.
            print("Leisten: keine Fensteraufnahme für " + file.lastPathComponent)
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: file)
          }
          w.orderOut(nil)
          w.contentView = nil
        }
      }
    }
    // The bars that come with a tool or a selection.
    let text = Item(kind: .text, box: CGRect(x: 60, y: 160, width: 220, height: 40), ink: Ink(color: "253853", width: 18), value: "Aufgabe 1")
    m.page.items = [text]
    for design in ["Kompakt", "Revu"] {
      defaults.set(design, forKey: "NWDesign")
      let dark = design == "Revu"
      for (state, tool) in [("Auswahl", Tool.select), ("Radierer", .erase), ("Klebeband", .tape), ("Tabelle", .select)] {
        // Only Revu has bars for eraser and tape, the others keep them in popovers.
        if design == "Kompakt" && (tool == .erase || tool == .tape) { continue }
        for percent in [60.0, 100, 140] {
          defaults.set(percent, forKey: BarSize.key)
          m.tool = tool
          m.selection = state == "Auswahl" ? [text.id] : []
          let host = NSHostingView(rootView: Desk(m: m).tint(teal).environment(\.colorScheme, dark ? .dark : .light))
          let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
          w.isReleasedWhenClosed = false
          w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
          w.contentView = host
          try await Task.sleep(nanoseconds: 900_000_000)
          m.fit()
          m.tool = tool  // The window may take up another tool when it opens.
          if state == "Tabelle" { m.table() }
          try await Task.sleep(nanoseconds: 600_000_000)
          host.displayIfNeeded()
          precondition(host.bounds.width <= 960.5, "\(design) \(state) \(percent) % zu breit: \(host.bounds.width)")
          let file = out.appendingPathComponent("Groesse-Kontext-\(design)-\(state)-\(Int(percent)).png")
          w.orderFrontRegardless()
          try await Task.sleep(nanoseconds: 500_000_000)
          if onScreen(w, file) == nil { print("Leisten: keine Fensteraufnahme für " + file.lastPathComponent) }
          w.orderOut(nil)
          w.contentView = nil
          m.spreadsheet = nil
          m.page.items = [text]
        }
      }
    }
    m.page.items = []
    m.selection = []
    m.tool = .pen
    defaults.set(0.0, forKey: BarSize.key)
    defaults.set("Kompakt", forKey: "NWDesign")
    try await picture("Groesse-Regler", CGSize(width: 340, height: 100), false, BarSizeSlider(old: 56).padding(8))

    // The same window with the usual and with a chosen size, the content grows along.
    defaults.set("Kompakt", forKey: "NWDesign")
    for (name, size) in [("Standard", ""), ("Gross", "640,640")] {
      defaults.set(size, forKey: "NWGroesse.overview")
      let host = NSHostingView(rootView: Desk(m: m).compactOverview.tint(teal))
      precondition(host.fittingSize.width == (size.isEmpty ? 440 : 640), "Übersicht \(host.fittingSize)")
      try await picture("Leisten-Uebersicht-" + name, host.fittingSize, false, Desk(m: m).compactOverview)
    }
    print("Leisten OK")
  }
  // The layer panel alone and as a popover of the real layouts, light and dark.
  @MainActor static func layerPanels(_ out: URL) async throws {
    let m = Board(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    m.page = Sheet(name: "Ebenen", paper: .portrait, grid: .dots)
    for (n, layer) in ["Skizze", "Notizen", "Schatten mit einem ziemlich langen Namen", "Lösungen"].enumerated() {
      for k in 0..<(n + 2) {
        var t = Item(kind: k % 2 == 0 ? .oval : .rect, box: CGRect(x: 60 + 70 * k, y: 90 + 130 * n, width: 160, height: 120))
        t.ink = Ink(color: ["214076", "CE5F31", "00715F", "9936BF"][n], width: 6)
        (t.fill, t.layer) = (k % 2 == 0 ? "F4C542" : nil, layer)
        m.page.items.append(t)
      }
    }
    m.layer = "Schatten mit einem ziemlich langen Namen"
    m.updateLayer(m.layer) { ($0.opacity, $0.blend, $0.clip) = (0.6, LayerBlend.multiply.rawValue, true) }
    m.updateLayer("Skizze") { $0.locked = true }
    m.page.off = ["Lösungen"]
    func shot(_ view: NSView, _ name: String) throws {
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
    }
    for dark in [false, true] {
      let suffix = dark ? "-dunkel" : "-hell"
      for (name, content) in [("Ebenen", AnyView(LayerPanel(m: m))), ("Ebenen-Radierer", AnyView(Desk(m: m).eraserSettings))] {
        let host = NSHostingView(
          rootView: content.tint(teal).environment(\.colorScheme, dark ? .dark : .light).background(Color(nsColor: .windowBackgroundColor)))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        w.contentView = host
        try await Task.sleep(nanoseconds: 900_000_000)
        precondition(host.fittingSize.height < 720 && host.fittingSize.width <= 340, "\(name) \(host.fittingSize)")
        try shot(host, name + suffix)
      }
    }
    // Far outside of every screen, a popover needs a window that is open.
    final class Far: NSWindow { override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } }
    let window = Far(
      contentRect: NSRect(x: -9000, y: -9000, width: 1100, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    UserDefaults.standard.set(true, forKey: "NWKompaktStart")
    m.showSide = false
    // The way a user takes: the button "Ansicht", then the row with the layers. Found by their words.
    func find(_ w: NSWindow, _ word: String) throws -> CGPoint? {
      let view = w.contentView!.superview ?? w.contentView!
      // A popover that is just opening has no size yet.
      guard view.bounds.width > 1, view.bounds.height > 1, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
      view.cacheDisplay(in: view.bounds, to: rep)
      let request = VNRecognizeTextRequest()
      request.recognitionLanguages = ["de-DE"]
      try VNImageRequestHandler(cgImage: rep.cgImage!).perform([request])
      guard let box = (request.results ?? []).first(where: { $0.topCandidates(1).first?.string.contains(word) == true })?.boundingBox else { return nil }
      return CGPoint(x: box.midX * w.frame.width, y: box.midY * w.frame.height)
    }
    func click(_ w: NSWindow, _ word: String) throws -> Bool {
      guard let p = try find(w, word) else { return false }
      press(w, p)
      return true
    }
    func press(_ w: NSWindow, _ p: CGPoint) {
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        NSApp.postEvent(
          NSEvent.mouseEvent(
            with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false)
      }
    }
    func pops() -> [NSWindow] { NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("Popover") } }
    for (design, dark) in [("Kompakt", false), ("Kompakt", true), ("macOS", false), ("macOS", true)] {
      let name = "Ebenen-" + design + (dark ? "-dunkel" : "-hell")
      UserDefaults.standard.set(design, forKey: "NWDesign")
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.contentView = NSHostingView(rootView: Desk(m: m).tint(teal).environment(\.colorScheme, dark ? .dark : .light))
      window.orderFrontRegardless()
      try await Task.sleep(nanoseconds: 1_500_000_000)
      if let view = window.toolbar?.items.first(where: { $0.label == "Ansicht" })?.view {
        press(window, view.convert(view.bounds.center, to: nil))
      } else {
        let there = try click(window, "Ansicht")
        precondition(there, name + ": Ansicht")
      }
      // Slow computers get more time. In "macOS" both share one popover, so its words decide.
      func opened(_ what: String, showing word: String) async throws -> NSWindow {
        func there() throws -> Bool { try pops().count == 1 && find(pops()[0], word) != nil }
        for _ in 0..<100 { if try there() { break }; try await Task.sleep(nanoseconds: 100_000_000) }
        let shown = try there()
        if !shown {
          FileHandle.standardError.write(Data("\(name): \(what) geht nicht auf, \(pops().count) offen\n".utf8))
          for (n, w) in pops().enumerated() { try shot(w.contentView!, "fehler-\(n)") }
        }
        precondition(shown)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        return pops()[0]
      }
      let first = try await opened("Ansicht", showing: "Ebenen")
      let row = try click(first, "Ebenen")
      precondition(row, name + ": Zeile")
      let pop = try await opened("Ebenen", showing: "Deckkraft")
      // The material behind the content is not part of the picture.
      let content = pop.contentView!
      content.wantsLayer = true
      content.layer?.backgroundColor = NSColor(hex: dark ? "2A2A2E" : "F4F4F6").cgColor
      try shot(content, name)
      pop.close()
      window.contentView = nil
    }
    window.orderOut(nil)
    UserDefaults.standard.set("Aqua Modern", forKey: "NWDesign")
    print("Ebenenfenster OK")
  }
  // Crop mode, stickers and the check of recognised handwriting, wide and narrow, light and dark.
  @MainActor static func drawingTools(_ out: URL) async throws {
    let m = Board(
      root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    m.page = Sheet(name: "Werkzeuge", paper: .free, grid: .dots)
    try m.load(cwd.appendingPathComponent("../Testmaterial/Farbprobe.png"), at: CGPoint(x: 300, y: 250))
    m.page.items[0].box = CGRect(x: 140, y: 100, width: 320, height: 320)
    var strokes = [Item]()
    for (i, line) in [[(0.0, 0.0), (0, 50)], [(30, 0), (30, 50)], [(0, 25), (30, 25)], [(48, 0), (48, 50)]].enumerated() {
      var t = Item(kind: .pen, ink: Ink(color: "C01020", width: 3), points: line.map { CGPoint(x: 520 + $0.0, y: 140 + $0.1) })
      t.ink.enabled = false
      t.finish()
      t.layer = i == 0 ? "Notizen" : t.layer
      strokes.append(t)
    }
    m.page.items += strokes
    for (i, name) in ["Versuchsaufbau Destillation", "Haken", "Merke!", "Rückfrage", "Bunsenbrenner"].enumerated() {
      let items = i == 0 ? [m.page.items[0]] : i == 1 ? strokes : [Item(kind: .text, box: CGRect(x: 0, y: 0, width: 90, height: 60), ink: Ink(color: "163E59", width: 40), value: ["!", "?", "B"][i - 2])]
      precondition(m.saveSticker(name, items))
    }
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    func shot(_ view: NSView, _ name: String) async throws {
      view.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 1_000_000_000)
      view.displayIfNeeded()
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
    }
    let t = Transcript(page: m.page.id, strokes: strokes, text: "Hallo zusammen,\ndie Lösung ist blau.")
    for (mode, dark) in [("hell", false), ("dunkel", true)] {
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      for (width, size) in [("breit", CGSize(width: 600, height: 560)), ("schmal", CGSize(width: 360, height: 620))] {
        let extra = try Beigaben.load(URL(fileURLWithPath: "Beigaben"))
        guard extra.templates.count >= 46, extra.stickers.count >= 68, extra.groups.count == Set(extra.groups.map(\.name)).count,
          extra.own(extra.templates + [Sheet(name: "Eigene")]).map(\.name) == ["Eigene"],
          extra.missing(in: [extra.stickers[0]]).count == extra.stickers.count - 1,
          extra.templates.allSatisfy({ !$0.items.contains(where: \.locked) })
        else {
          print("FEHLER: mitgelieferte Vorlagen und Sticker")
          exit(1)
        }
        for (name, content) in [("Sticker", AnyView(StickerPanel(m: m, extra: extra))), ("Handschrift", AnyView(TranscriptPanel(m: m, transcript: t)))] {
          let host = NSHostingView(rootView: content.tint(teal).environment(\.colorScheme, dark ? .dark : .light).background(Color(nsColor: .windowBackgroundColor)))
          host.frame = CGRect(origin: .zero, size: size)
          window.setContentSize(size)
          window.contentView = host
          try await shot(host, "\(name)-\(width)-\(mode)")
        }
      }
    }
    for (name, design, dark) in [("Zuschnitt", "Aqua Modern", false), ("Zuschnitt-Kompakt", "Kompakt", true)] {
      UserDefaults.standard.set(design, forKey: "NWDesign")
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      let view = NSHostingView(rootView: Desk(m: m).tint(teal).environment(\.colorScheme, dark ? .dark : .light))
      window.setContentSize(NSSize(width: 1280, height: 860))
      window.contentView = view
      m.showSide = false
      try await Task.sleep(nanoseconds: 700_000_000)
      m.fit()
      let image = m.page.items[0]
      m.tool = .select
      m.selection = [image.id]
      try await shot(view, name + "-vorher")
      m.startCrop(image)
      let canvas = m.canvas!
      func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
        let q = CGPoint(x: p.x * m.scale + m.offset.x, y: p.y * m.scale + m.offset.y)
        return NSEvent.mouseEvent(
          with: type, location: canvas.convert(q, to: nil), modifierFlags: [], timestamp: 0,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
      }
      // Drag the lower right corner into the picture, then move the chosen part.
      for (from, to) in [(CGPoint(x: 460, y: 420), CGPoint(x: 370, y: 330)), (CGPoint(x: 250, y: 200), CGPoint(x: 280, y: 215))] {
        canvas.mouseDown(with: event(.leftMouseDown, from))
        canvas.mouseDragged(with: event(.leftMouseDragged, to))
        canvas.mouseUp(with: event(.leftMouseUp, to))
      }
      let unit = m.cropDraft!.unit
      precondition(abs(unit.width - 230.0 / 320) < 0.01 && abs(unit.minX - 30.0 / 320) < 0.01 && abs(unit.minY - 15.0 / 320) < 0.01, "\(unit)")
      precondition(m.page.items[0] == image && m.selection == [image.id])
      try await shot(view, name + "-Griffe")
      window.setContentSize(NSSize(width: 960, height: 620))
      try await shot(view, name + "-Griffe-schmal")
      m.finishCrop()
      precondition(m.page.items[0].crop == unit && abs(m.page.items[0].box.minX - 170) < 1.5)
      try await shot(view, name + "-fertig-schmal")
      m.selection = Set(strokes.map(\.id))
      try await shot(view, name + "-Striche-schmal")
      m.undo()
      precondition(m.page.items[0] == image)
      window.contentView = nil
    }
    UserDefaults.standard.set("Aqua Modern", forKey: "NWDesign")
    print("Zuschnittgriffe, Sticker und Handschrift-Prüfung abgebildet")
  }
  // Symmetry, guides, pen pressure and palettes.
  @MainActor static func drawingAids(_ out: URL) async throws {
    let m = Board(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    m.page = Sheet(name: "Zeichenhilfen", paper: .portrait, grid: .plain)
    let sample = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("../Testmaterial/Farbprobe.png")
    try m.load(sample, at: CGPoint(x: 120, y: 120))
    m.showSide = false
    let defaults = UserDefaults.standard
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    func shot(_ view: NSView, _ name: String) async throws {
      window.contentView = view
      try await Task.sleep(nanoseconds: 700_000_000)
      if view.bounds.width > 1000 {
        m.fit()
        try await Task.sleep(nanoseconds: 300_000_000)
      }
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
    }
    func desk(_ dark: Bool) -> NSView {
      window.setContentSize(NSSize(width: 1280, height: 860))
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      return NSHostingView(rootView: Desk(m: m).tint(teal).environment(\.colorScheme, dark ? .dark : .light))
    }
    defaults.set("macOS", forKey: "NWDesign")
    m.toggleStudio()
    m.activateStudio(.charcoal)
    m.ink.color = "8031A7"
    m.symmetry = "Mandala"
    try await shot(desk(false), "Hilfen-Symmetrie-leer")
    let canvas = m.canvas!
    var stroke = Item(kind: .pen, ink: m.ink, points: (0...40).map { i in
      CGPoint(x: canvas.symmetryCenter.x + 30 + Double(i) * 3, y: canvas.symmetryCenter.y - 60 + 25 * sin(Double(i) / 5))
    })
    stroke.tiltWidths = stroke.points.indices.map { 0.4 + Double($0) / 40 }
    stroke.finish()
    m.aid.angle = 0.2
    m.edit { $0.items += canvas.copies(stroke) }
    try await shot(desk(false), "Hilfen-Mandala")
    m.symmetry = "Aus"
    for kind in GuideKind.allCases.dropFirst() {
      m.chooseGuide(kind)
      try await shot(desk(kind == .one), "Hilfen-" + kind.rawValue.replacingOccurrences(of: " ", with: "-"))
    }
    // The finest preview: twelve mirrored segments of an elaborate brush.
    m.symmetry = "Mandala"
    m.aid.segments = 12
    m.activateStudio(.bristle)
    let c = CGContext(
      data: nil, width: 2400, height: 1600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    canvas.draft = Item(kind: .pen, ink: m.ink, points: (0..<300).map { CGPoint(x: 300 + Double($0) * 0.8, y: 300 + 60 * sin(Double($0) / 14)) })
    let begin = Date()
    for i in 0..<10 {
      canvas.draft!.points.append(CGPoint(x: 540 + i, y: 300))
      canvas.paintOverlay(c, forClass: false)
    }
    c.flush()
    print(String(format: "Mandala-Vorschau mit 24 Strichen · %.0f ms je Bild", Date().timeIntervalSince(begin) * 100))
    NSGraphicsContext.restoreGraphicsState()
    canvas.cancelInput()
    m.studio = false
    m.chooseTool(.select)
    m.selection = [m.page.items.last!.id]
    try await shot(desk(false), "Hilfen-Stift-uebernehmen")
    m.studio = true
    let set = ColorSet(name: "Chemie", colors: ["C01020", "20A040", "1030C0", "F0D020"])
    for dark in [false, true] {
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      func small(_ name: String, _ width: CGFloat, _ height: CGFloat, _ v: some View) async throws {
        window.setContentSize(NSSize(width: width, height: height))
        try await shot(NSHostingView(rootView: v.tint(teal).frame(width: width, height: height, alignment: .top)
          .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, dark ? .dark : .light)), name + (dark ? "-dunkel" : ""))
      }
      let aids = DrawingAidButtons(m: m)
      try await small("Hilfen-Tafeln", 860, 400, HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 12) { aids.symmetry }.frame(width: 258)
        VStack(alignment: .leading, spacing: 12) { aids.guides }.frame(width: 258)
        VStack(alignment: .leading, spacing: 12) { PressurePanel(m: m) }.frame(width: 258)
      }.padding())
      ColorSet.store([set])
      for (name, chosen) in [("Hilfen-Palette", ""), ("Hilfen-Palette-eigene", set.id.uuidString)] {
        defaults.set(chosen, forKey: ColorSet.chosenKey)
        try await small(name, 300, 520, PaletteGrid(title: "Stiftfarbe", hex: .constant("D50032")) {})
      }
    }
    [ColorSet.key, ColorSet.chosenKey, DrawingAids.key].forEach(defaults.removeObject)
    window.contentView = nil
    defaults.set("Aqua Modern", forKey: "NWDesign")
    print("Zeichenhilfen, Stiftdruck und Paletten abgebildet")
  }
  // Writing and formatting in text blocks: pictures, and real clicks on the bar at the marked text.
  @MainActor static func textBlocks(_ m: Board, _ window: NSWindow, _ view: NSHostingView<some View>, _ out: URL, redesign: (String, Bool) -> Void) async throws {
    func wait(_ ms: UInt64 = 600) async throws { try await Task.sleep(nanoseconds: ms * 1_000_000) }
    func shot(_ name: String) async throws {
      view.layoutSubtreeIfNeeded()
      try await wait()
      view.displayIfNeeded()
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
    }
    func frame() {
      m.scale = 1.3
      m.offset = CGPoint(x: 40, y: 140)
    }
    redesign("Aqua Modern", false)
    window.setContentSize(NSSize(width: 1280, height: 860))
    m.newPage(.portrait)
    try await shot("Seitenkopf-Schreiben")
    m.finishInline()
    try await shot("Seitenkopf-leer")
    m.renamePage("Säuren und Basen im Alltag")
    try await shot("Seitenkopf")
    m.add(Sheet(book: "Chemie", name: "Textblöcke", paper: .portrait, grid: .squares))
    m.showSide = false
    m.tool = .text
    try await wait()
    frame()
    func block(_ y: Double, _ value: String, _ edit: (WordSession) -> Void = { _ in }) async throws {
      var t = Item(kind: .text, box: CGRect(x: 40, y: y, width: 0, height: 0), ink: Ink(color: "203040", width: 17), value: value)
      t.textWidth = 390
      m.beginWord(t)
      try await wait(150)
      edit(m.writing!)
      try await wait(150)
      m.finishInline()
    }
    func all(_ w: WordSession) { w.view.setSelectedRange(NSRange(location: 0, length: w.view.string.utf16.count)) }
    try await block(30, "Säuren und Basen") { all($0); m.formatText { $0.style("Titel") } }
    try await block(90, "Protokoll führen\nSchutzbrille tragen\nAbfälle entsorgen und den Arbeitsplatz gründlich reinigen") {
      all($0)
      m.formatText { $0.list("☐ ") }
      m.writing!.check(0)
    }
    try await block(210, "Eine Säure ist ein Protonendonator, eine Base ein Protonenakzeptor nach Brönsted. Die Reaktion heißt Protolyse.\nMerksatz für das Heft\nH2O ist ein Ampholyt, siehe example.org") { w in
      func mark(_ s: String) { w.view.setSelectedRange((w.view.string as NSString).range(of: s)) }
      mark("Protonendonator"); m.formatText { $0.set(.boldFontMask, true); $0.property(.foregroundColor, NSColor(hex: "C62828")) }
      mark("Protonenakzeptor"); m.formatText { $0.property(.backgroundColor, NSColor(hex: "FFF3A0")) }
      mark("Merksatz"); m.formatText { $0.style("Zitat") }
      mark("2"); m.formatText { $0.script(-1, true) }
      mark("example.org"); m.formatText { $0.link("example.org") }
    }
    m.tool = .select
    m.selection = []
    m.canvas!.hovered = m.page.items[1].id
    m.canvas!.needsDisplay = true
    try await shot("Text-Bloecke")
    m.canvas!.hovered = nil
    m.selection = [m.page.items[2].id]
    m.updateTextBar()
    try await shot("Text-Block-gewaehlt")
    m.selection = []
    m.tool = .text
    let target = m.page.items[2]
    m.beginWord(target)
    try await wait()
    frame()
    try await shot("Text-Schreiben")
    let w = m.writing!
    let mark = (w.view.string as NSString).range(of: "Protolyse")
    window.makeFirstResponder(w.view)
    w.view.setSelectedRange(mark)
    try await shot("Text-Leiste")
    precondition(m.textBar.anchor != nil, "Leiste fehlt")
    // A real click on the bar must keep the marking and the keyboard.
    m.finishInline()
    window.setContentSize(NSSize(width: 960, height: 620))
    redesign("Kompakt", false)
    try await wait()
    frame()
    m.tool = .text
    m.beginWord(m.page.items[2])
    try await wait()
    frame()
    m.writing!.view.setSelectedRange(mark)
    try await shot("Text-Leiste-Kompakt")
    window.setContentSize(NSSize(width: 520, height: 700))
    try await wait()
    frame()
    m.offset = CGPoint(x: 10, y: 140)
    try await shot("Text-Leiste-schmal")
    window.setContentSize(NSSize(width: 1280, height: 860))
    redesign("Kompakt", true)
    try await wait()
    frame()
    try await shot("Text-Leiste-dunkel")
    redesign("Revu", true)
    try await wait()
    frame()
    try await shot("Text-Leiste-Revu")
    redesign("Aqua Klassik", false)
    try await wait()
    frame()
    try await shot("Text-Leiste-Klassik")
    m.finishInline()
    // Turned block while writing and finished, to compare by eye.
    var turned = m.page.items[2]
    turned.angle = 0.25
    m.page.items[2] = turned
    redesign("Aqua Modern", false)
    try await wait()
    frame()
    try await shot("Text-gedreht-fertig")
    m.tool = .text
    m.beginWord(turned)
    try await wait()
    frame()
    try await shot("Text-gedreht-Schreiben")
    m.finishInline()
    // Books and pages push the sheet aside, also in a narrow window, and stay when another page opens.
    for design in ["Aqua Klassik", "Aqua Modern", "macOS"] {
      redesign(design, false)
      // The system sizes its sidebar smaller without a real window scene. 960 is the smallest window.
      let least: CGFloat = design == "macOS" ? 150 : 220
      for width in [design == "macOS" ? 960.0 : 800, 1280] {
        window.setContentSize(NSSize(width: width, height: 860))
        try await wait()
        func left() -> CGFloat { m.canvas!.convert(m.canvas!.bounds, to: nil).minX }
        m.showSide = false
        try await wait()
        for _ in 0..<80 where left() >= 1 { try await wait(100) }
        precondition(left() < 1, "\(design) \(width): ohne Leiste \(left())")
        m.showSide = true
        try await wait()
        for _ in 0..<80 where left() <= least { try await wait(100) }
        precondition(left() > least, "\(design) \(width): Leiste liegt über dem Blatt \(left())")
        m.newPage(.portrait)
        try await wait()
        precondition(m.showSide && left() > least, "\(design) \(width): Leiste nach Seitenwechsel")
        m.finishInline()
        try await shot("Seitenleiste-\(design)-\(Int(width))")
      }
    }
    let book = m.bookNode(m.page.book)!.id
    for name in ["Säuren", "Basen", "Salze"] { m.newPage(in: m.newNode(.section, name, in: book)!) }
    m.finishInline()
    try await shot("Seitenleiste-Abschnitte")
    m.foldAll(m.foldables(book), true)
    try await shot("Seitenleiste-eingeklappt")
    m.foldAll(m.foldables(book), false)
  }
  @MainActor static func run() async throws {
    do {
      let first = Card(book: "Heft", front: "A", back: "1")
      let next = Card(book: "Heft", front: "B", back: "2")
      var position = StudyPosition(revealed: first.id)
      position.update([next])
      precondition(position.revealed == nil)
      position.added([first, next])
      precondition(position.index == 1)
      position.revealed = next.id
      position.update([first])
      precondition(position.index == 0 && position.revealed == nil)
    }
    setvbuf(stdout, nil, _IOLBF, 0)  // A crash must not swallow what was printed before.
    // Slow computers get more time, but the result has to come.
    func settled(_ what: String, _ done: () -> Bool) async throws {
      for _ in 0..<100 where !done() { try await Task.sleep(nanoseconds: 100_000_000) }
      guard done() else {
        print("FEHLER: " + what)
        exit(1)
      }
    }
    let out = URL(fileURLWithPath: CommandLine.arguments[1])
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    // The parts run side by side, see interface.command. Without a number everything runs.
    let part = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2])! : 0
    func runs(_ n: Int) -> Bool { part == 0 || part == n }
    if runs(1) {
      try await layerPanels(out)
      try await barWindows(out)
      try await drawingTools(out)
      try await drawingAids(out)
    }
    let m = Board(
      root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    UserDefaults.standard.set("Aqua Modern", forKey: "NWDesign")
    m.page = Sheet(book: "Kunst", name: "Pinselproben", paper: .landscape, grid: .plain)
    let colors = [
      "214076", "046D82", "5A45AA", "CE5F31", "46485C", "1F7989", "00715F", "2150DE", "9936BF",
      "3B8A5F", "155695", "C57400", "B54964", "0E7277", "824BD2", "2C6CC7",
    ]
    for (i, tip) in BrushTip.allCases.enumerated() {
      let x = CGFloat(i / 4) * 201 + 36
      let y = CGFloat(i % 4) * 138 + 39
      var text = Item(
        kind: .text, box: CGRect(x: x, y: y, width: 170, height: 30),
        ink: Ink(color: "253853", width: 15), value: tip.rawValue)
      text.bold = true
      m.page.items.append(text)
      var ink = tip.style
      ink.color = colors[i]
      var t = Item(kind: .pen, ink: ink)
      for n in 0...100 {
        let f = CGFloat(n) / 100
        t.points.append(.init(x: x + f * 158, y: y + 69 + sin(f * 6.28) * 19))
      }
      t.finish()
      m.page.items.append(t)
    }
    let document = try m.document([m.page])
    let picture = withExtendedLifetime(document) {
      document.page(at: 0)!.thumbnail(of: CGSize(width: 1050, height: 800), for: .mediaBox)
    }
    try NSBitmapImageRep(data: picture.tiffRepresentation!)!.representation(
      using: .png, properties: [:])!.write(to: out.appendingPathComponent("Pinsel.png"))

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860), styleMask: [.borderless],
      backing: .buffered, defer: false)
    let view = NSHostingView(
      rootView: Desk(m: m).tint(teal).environment(\.colorScheme, .light))
    window.contentView = view
    func capture(_ name: String) async throws {
      view.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 700_000_000)
      m.fit()
      try await Task.sleep(nanoseconds: 300_000_000)
      view.displayIfNeeded()
      // A larger width means the interface no longer fits the smallest window.
      precondition(view.bounds.width <= window.contentLayoutRect.width + 0.5, name)
      precondition(!name.hasSuffix("schmal") || view.bounds.width <= 960.5, "\(name) zu breit")
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(
        to: out.appendingPathComponent(name + ".png"))
    }
    if runs(1) {
    m.studio = true
    m.activateStudio(.bristle)
    try await capture("Pinselstudio")
    window.setContentSize(NSSize(width: 960, height: 620))
    try await capture("Pinselstudio-schmal")
    m.studio = false
    try await capture("Zeichnen-schmal")
    m.tool = .select
    m.selection = [m.page.items[1].id, m.page.items[3].id]
    try await capture("Auswahl-schmal")
    m.clearType("Text", book: false)
    try await capture("Hinweis-schmal")
    m.performUndo(false)
    precondition(m.page.items.count == 32)
    m.focusMode = true
    try await capture("Fokus-schmal")
    m.focusMode = false
    window.setContentSize(NSSize(width: 1280, height: 860))
    m.tool = .pen
    try await capture("Zeichnen")
    m.tool = .tape
    let strip = Tape.strip(from: CGPoint(x: 50, y: 90), to: CGPoint(x: 390, y: 145))
    m.page.items.append(strip)
    try await capture("Klebeband")
    m.present()
    m.toggleStill()
    precondition(m.still != nil)
    try await capture("Standbild")
    m.projector?.close()
    m.page.items.removeAll { $0.id == strip.id }
    m.tool = .pen
    }

    // The layouts "Kompakt" and "macOS", light and dark, wide and at the smallest window.
    let pages = m.lib.pages, side = m.showSide
    for (name, dark) in [("Kompakt-hell", false), ("Kompakt-dunkel", true), ("macOS-hell", false), ("macOS-dunkel", true)] where runs(1) {
      UserDefaults.standard.set(String(name.prefix { $0 != "-" }), forKey: "NWDesign")
      UserDefaults.standard.set(true, forKey: "NWKompaktStart")
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      view.rootView = Desk(m: m).tint(teal).environment(\.colorScheme, dark ? .dark : .light)
      m.showSide = false
      try await capture(name)
      window.setContentSize(NSSize(width: 960, height: 620))
      try await capture(name + "-schmal")
      m.showSide = true
      m.tool = .select
      m.selection = [m.page.items[1].id]
      try await capture(name + "-Seiten-Auswahl-schmal")
      for edge in ["oben", "unten", "rechts"] {
        UserDefaults.standard.set(edge, forKey: "NWToolEdge")
        try await capture(name + "-" + edge + "-schmal")
      }
      UserDefaults.standard.set("links", forKey: "NWToolEdge")
      m.selection = []
      m.showSide = false
      m.privacy = true
      try await capture(name + "-Klassenansicht-schmal")
      m.privacy = false
      m.tool = .pen
      window.setContentSize(NSSize(width: 1280, height: 860))
    }
    // Read aloud: the bar and the area tool, in both layouts. Only the states, no sound.
    for design in ["Aqua Modern", "Kompakt"] where runs(2) {
      for dark in [false, true] {
        UserDefaults.standard.set(design, forKey: "NWDesign")
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        view.rootView = Desk(m: m).tint(teal).environment(\.colorScheme, dark ? .dark : .light)
        m.showSide = false
        for (width, suffix) in [(1280.0, ""), (960.0, "-schmal")] {
          let name = "Vorlesen-" + (design == "Kompakt" ? "kompakt" : "klassisch") + (dark ? "-dunkel" : "-hell")
          window.setContentSize(NSSize(width: width, height: width == 960 ? 620 : 860))
          m.reading.speaking = true
          try await capture(name + "-Leiste" + suffix)
          m.tool = .select
          m.selection = [m.page.items[1].id]
          try await capture(name + "-Auswahl" + suffix)
          m.selection = []
          m.tool = .pen
          m.reading.speaking = false
          // The tool change has to arrive first, it would cancel the area tool.
          try await capture(name + "-Stift" + suffix)
          m.reading.picking = true
          m.canvas!.marquee = CGRect(x: 180, y: 120, width: 330, height: 200)
          m.canvas!.needsDisplay = true
          try await capture(name + "-Bereich" + suffix)
          precondition(m.reading.picking && m.selection.isEmpty, name)
          m.canvas!.marquee = nil
          m.reading.stop()
        }
        m.reading.recognizing = true
        try await capture("Vorlesen-" + design + (dark ? "-dunkel" : "-hell") + "-Erkennen")
        m.reading.stop()
      }
    }
    window.appearance = nil
    UserDefaults.standard.set("Aqua Modern", forKey: "NWDesign")
    view.rootView = Desk(m: m).tint(teal).environment(\.colorScheme, .light)
    if runs(2) {
    m.ribbon = "Ansicht"
    try await capture("Vorlesen-Ansicht-schmal")
    m.ribbon = "Zeichnen"
    m.beginWord(m.page.items[0])
    try await capture("Vorlesen-Textleiste-schmal")
    m.finishInline()
    }
    m.selection = []
    m.tool = .pen
    m.past = []
    m.page = pages[m.current]
    UserDefaults.standard.set("Aqua Modern", forKey: "NWDesign")
    window.appearance = nil
    view.rootView = Desk(m: m).tint(teal).environment(\.colorScheme, .light)
    m.showSide = side
    precondition(m.lib.pages == pages)

    guard runs(3) || runs(4) else { return }
    let start = m.page.id
    let book = m.newNode(.book, "Chemie 9b", in: m.newNode(.folder, "Schuljahr 26/27", in: nil))!
    let folder = m.newNode(.folder, "Säuren und Basen", in: book)!
    m.newNode(.section, "Theorie", in: folder)
    let deep = m.newNode(.folder, "Versuche", in: folder)!
    let lab = m.newNode(.section, "Titration", in: deep)!
    m.insertLink(folder)
    if runs(3) {
    try await capture("Baum")
    window.setContentSize(NSSize(width: 960, height: 620))
    try await capture("Baum-schmal")
    let sample = PendingPDF(
      url: URL(fileURLWithPath: "../Testmaterial/Arbeitsblatt.pdf"), pageID: m.page.id, point: .zero)
    let (lib, at, node, tool, selection) = (m.lib, m.current, m.place, m.tool, m.selection)
    m.page = Sheet(book: m.page.book, name: "Mehrere Blätter", paper: .portrait, node: m.page.node)
    m.addSheet()
    m.incoming = [sample]
    try await capture("Blaetter-schmal")
    m.resolvePDF(.here)
    window.setContentSize(NSSize(width: 1280, height: 860))
    try await capture("Blaetter")
    window.setContentSize(NSSize(width: 960, height: 620))
    // Documents: the question after dropping them, a selected attachment, the note about an old printout, the export.
    m.page = Sheet(book: m.page.book, name: "Dateien", node: m.page.node)
    let word = PendingPDF(url: URL(fileURLWithPath: "/tmp/Arbeitsblatt Säuren.docx"), pageID: m.page.id, point: .zero)
    m.incoming = [word]
    try await capture("Dateien-Einfuegen-schmal")
    m.incoming = [PendingPDF(url: URL(fileURLWithPath: "/tmp/Noten.xlsx"), pageID: m.page.id, point: .zero, tables: ["Noten", "Mitarbeit"])]
    window.setContentSize(NSSize(width: 1280, height: 860))
    try await capture("Dateien-Einfuegen")
    m.incoming = []
    m.insert(Item(kind: .file, box: CGRect(x: 120, y: 120, width: 304, height: 56), value: "Arbeitsblatt Säuren.docx", asset: "a.docx"))
    m.files.stale = (UUID(), "Arbeitsblatt Säuren.docx")
    for design in ["macOS", "Kompakt", "Aqua Modern"] {
      UserDefaults.standard.set(design, forKey: "NWDesign")
      try await capture("Dateien-Anhang-" + design.replacingOccurrences(of: " ", with: "-"))
    }
    m.files.stale = nil
    for (format, range) in [(Exporter.Format.pdf, Board.ExportRange.page), (.csv, .book)] {
      let panel = NSHostingView(rootView: ExportPanel(m: m, range: range, format: format).background(Color(nsColor: .windowBackgroundColor)))
      panel.frame.size = panel.fittingSize
      let sheet = NSWindow(contentRect: panel.frame, styleMask: .borderless, backing: .buffered, defer: false)
      sheet.contentView = panel
      try await Task.sleep(nanoseconds: 300_000_000)
      let rep = panel.bitmapImageRepForCachingDisplay(in: panel.bounds)!
      panel.cacheDisplay(in: panel.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("Dateien-Export-\(format == .pdf ? "PDF" : "CSV").png"))
    }
    window.setContentSize(NSSize(width: 960, height: 620))
    m.incoming = []
    m.lib = lib
    m.go(at)
    (m.place, m.tool, m.selection) = (node, tool, selection)
    window.setContentSize(NSSize(width: 1280, height: 860))
    // Names are typed in the row itself.
    func field(_ view: NSView) -> NSTextField? {
      if let f = view as? NSTextField, f.isEditable, f.placeholderString?.contains("suchen") != true { return f }
      return view.subviews.lazy.compactMap { field($0) }.first
    }
    func type(_ naming: Naming, _ text: String, _ shot: String) async throws {
      m.naming = naming
      try await capture(shot)
      guard let f = field(window.contentView!) else { fatalError("Kein Namensfeld: " + shot) }
      if case .create = naming, !f.stringValue.isEmpty {
        print("FEHLER: \(shot) beginnt mit „\(f.stringValue)“")
        exit(1)
      }
      window.makeFirstResponder(f)
      let editor = f.currentEditor() as! NSTextView
      editor.selectAll(nil)
      editor.insertText(text, replacementRange: editor.selectedRange())
      editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      try await settled(shot) { m.naming == nil }
      precondition(m.editor == nil, shot)
    }
    try await type(.create(.section, folder), "Praxis", "Name-neu")
    let fresh = m.outline.children[folder]!.last!
    precondition(fresh.title == "Praxis" && fresh.kind == .section && m.page.node == fresh.id)
    try await type(.rename(folder), "Laugen", "Name-Ordner")
    precondition(m.outline.nodes[folder]!.title == "Laugen")
    try await type(.rename(m.page.id), "Blatt 1", "Name-Seite")
    precondition(m.page.name == "Blatt 1")
    try await type(.rename(book), "Chemie 9c", "Name-Heft")
    precondition(m.outline.nodes[book]!.title == "Chemie 9c")
    let count = m.lib.nodes!.count
    try await type(.create(.folder, folder), " ", "Name-leer")
    precondition(m.lib.nodes!.count == count, "leerer Name legt nichts an")
    print("Namen direkt in der Zeile OK")
    window.setContentSize(NSSize(width: 960, height: 620))
    m.pick = .move(lab)
    try await capture("Verschieben-schmal")
    m.pick = nil
    }
    if runs(4) { try await courseViews(m, window, out, capture) }
    if part == 4 { return }
    m.pick = nil
    precondition(m.deleteNode(book))
    let archive = NSHostingView(rootView: ArchiveView(m: m, show: .constant(true)))
    archive.frame = NSRect(x: 0, y: 0, width: 580, height: 430)
    let sheet = NSWindow(
      contentRect: archive.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    sheet.contentView = archive
    archive.layoutSubtreeIfNeeded()
    let shot = archive.bitmapImageRepForCachingDisplay(in: archive.bounds)!
    archive.cacheDisplay(in: archive.bounds, to: shot)
    try shot.representation(using: .png, properties: [:])!.write(
      to: out.appendingPathComponent("Archiv.png"))
    m.restoreNode(book)
    let desk = NSHostingView(
      rootView: Desk(m: m, choosingBook: true).tint(teal).environment(\.colorScheme, .light))
    desk.frame = NSRect(x: 0, y: 0, width: 960, height: 620)
    sheet.setContentSize(desk.frame.size)
    sheet.contentView = desk
    desk.layoutSubtreeIfNeeded()
    try await Task.sleep(nanoseconds: 500_000_000)
    let list = desk.bitmapImageRepForCachingDisplay(in: desk.bounds)!
    desk.cacheDisplay(in: desk.bounds, to: list)
    try list.representation(using: .png, properties: [:])!.write(
      to: out.appendingPathComponent("Heftauswahl.png"))
    sheet.contentView = nil
    window.setContentSize(NSSize(width: 1280, height: 860))
    view.layoutSubtreeIfNeeded()
    precondition(m.open(start))

    try await textBlocks(m, window, view, out) { name, dark in
      UserDefaults.standard.set(name, forKey: "NWDesign")
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      view.rootView = Desk(m: m).tint(teal).environment(\.colorScheme, dark ? .dark : .light)
    }
    window.appearance = nil
    precondition(m.open(start))
    m.studio = true
    m.activateStudio(.bristle)
    try await Task.sleep(nanoseconds: 500_000_000)
    let canvas = m.canvas!
    func event(
      _ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ flags: NSEvent.ModifierFlags = []
    ) -> NSEvent {
      NSEvent.mouseEvent(
        with: type, location: canvas.convert(CGPoint(x: x, y: y), to: nil), modifierFlags: flags,
        timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
        clickCount: 1, pressure: 0.6)!
    }
    m.page.paper = .free
    let count = m.page.items.count
    canvas.mouseDown(with: event(.leftMouseDown, 30, 30))
    canvas.mouseDragged(with: event(.leftMouseDragged, 170, 95))
    canvas.mouseUp(with: event(.leftMouseUp, 280, 36, .shift))
    let line = m.page.items.last!
    precondition(line.points.count == 2 && line.points[0].y == line.points[1].y)
    precondition(m.page.items.count == count + 1)
    m.symmetry = "Vierfach"
    canvas.mouseDown(with: event(.leftMouseDown, 60, 60))
    canvas.mouseDragged(with: event(.leftMouseDragged, 90, 130))
    canvas.mouseUp(with: event(.leftMouseUp, 140, 90))
    precondition(m.page.items.count == count + 5)
    precondition(Set(m.page.items.map(\.id)).count == m.page.items.count)
    m.symmetry = "Aus"
    // Holding the pen still turns the stroke into a shape. Pulling on resizes it, lifting off keeps it.
    let brush = (m.tool, m.ink, m.autoShapes)
    m.tool = .pen
    m.ink = Ink()
    m.autoShapes = false
    func ring(_ i: Int) -> CGPoint {
      let a = Double(i) / 40 * 2 * .pi
      return CGPoint(x: 200 + 60 * cos(a), y: 200 + 60 * sin(a))
    }
    for (hold, pull) in [(false, 0.0), (true, 0), (true, 60)] {
      canvas.mouseDown(with: event(.leftMouseDown, ring(0).x, ring(0).y))
      for i in 1...40 { canvas.mouseDragged(with: event(.leftMouseDragged, ring(i).x, ring(i).y)) }
      if hold { try await settled("Halten ergibt eine Ellipse") { canvas.draft?.kind == .oval } }
      precondition((canvas.draft?.kind == .oval) == hold)
      if pull > 0 { canvas.mouseDragged(with: event(.leftMouseDragged, 260 + pull, 200)) }
      canvas.mouseUp(with: event(.leftMouseUp, 260 + pull, 200))
      let made = m.page.items.removeLast()
      precondition(made.kind == (hold ? .oval : .pen))
      if hold {
        let wide = made.box.width * m.scale
        precondition(abs(wide - (pull > 0 ? 240 : 120)) < 8, "Breite \(wide)")
      }
    }
    (m.tool, m.ink, m.autoShapes) = brush
    func middle(_ type: CGEventType, _ x: Double, _ y: Double) -> NSEvent {
      NSEvent(
        cgEvent: CGEvent(
          mouseEventSource: nil, mouseType: type, mouseCursorPosition: .init(x: x, y: y),
          mouseButton: .center)!)!
    }
    let old = m.offset
    canvas.otherMouseDown(with: middle(.otherMouseDown, 140, 120))
    canvas.otherMouseDragged(with: middle(.otherMouseDragged, 202, 151))
    canvas.otherMouseUp(with: middle(.otherMouseUp, 202, 151))
    precondition(abs(m.offset.x - old.x - 62) < 0.01 && abs(abs(m.offset.y - old.y) - 31) < 0.01)
    // Past the start of the page only the second swipe in the same direction moves the view.
    m.page.paper = .portrait
    let kept = m.page.items
    m.page.items = []
    func swipe(_ dx: CGFloat, _ dy: CGFloat) {
      m.panBegan()
      for _ in 0..<10 { m.pan(dx / 10, dy / 10) }
      m.panEnded()
    }
    func home() -> CGPoint {
      m.standardView()
      return m.offset
    }
    var rest = home()
    swipe(0, 100)
    precondition(m.offset == rest, "erstes Wischen nach oben hält")
    swipe(0, 100)
    precondition(m.offset.y == rest.y + 100 && m.offset.x == rest.x, "zweites Wischen geht weiter")
    swipe(0, 50)
    precondition(abs(m.offset.y - rest.y - 150) < 0.01, "danach frei")
    swipe(0, -200)
    swipe(0, 100)
    precondition(m.offset == rest, "zurück auf der Seite wieder gesperrt")
    rest = home()
    swipe(100, 0)
    swipe(0, 100)
    precondition(m.offset == rest, "andere Richtung zählt nicht")
    rest = home()
    swipe(100, 0)
    try await Task.sleep(nanoseconds: 1_100_000_000)
    swipe(100, 0)
    precondition(m.offset == rest, "zu spät")
    swipe(100, 0)
    precondition(abs(m.offset.x - rest.x - 100) < 0.01, "nach links")
    rest = home()
    m.zoom(0.8)
    precondition(m.offset.y == rest.y && m.offset.x >= rest.x, "Verkleinern bleibt oben")
    // Dragged objects take the view along without a second swipe.
    let card = Item(kind: .rect, box: CGRect(x: 100, y: 60, width: 80, height: 60))
    m.page.items = [card]
    rest = home()
    m.tool = .select
    m.selection = [card.id]
    let grab = CGPoint(x: rest.x + 140 * m.scale, y: rest.y + 90 * m.scale)
    canvas.mouseDown(with: event(.leftMouseDown, grab.x, grab.y))
    canvas.mouseDragged(with: event(.leftMouseDragged, grab.x, 6))
    precondition(!canvas.moving.isEmpty, "Objekt gegriffen")
    try await settled("Ansicht läuft beim Verschieben mit") { m.offset.y > rest.y + 60 }
    canvas.mouseUp(with: event(.leftMouseUp, grab.x, 6))
    let stopped = m.offset
    try await Task.sleep(nanoseconds: 200_000_000)
    precondition(m.offset == stopped && m.offset.x == rest.x, "nach dem Loslassen steht die Ansicht")
    precondition(m.page.items[0].box.minY < -30 && abs(m.page.items[0].box.minX - 100) < 8, "\(m.page.items[0].box)")
    m.page.items = kept
    m.selection = []
    m.page.paper = .free
    m.standardView()
    print("Rand, doppeltes Wischen und Mitlaufen OK")
    let zoom = m.scale
    let wheel = CGEvent(
      scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)!
    wheel.flags = []  // A key held down on the keyboard must not change the test.
    canvas.scrollWheel(with: NSEvent(cgEvent: wheel)!)
    precondition(m.scale != zoom)
    print("Shift, Spiegeln, mittlere Maustaste und Mausrad OK")

    // The laser trail grows while pressed, fades afterwards and leaves nothing on the sheet.
    m.studio = false
    m.fit()
    m.tool = .laser
    let untouched = m.page.items
    canvas.mouseDown(with: event(.leftMouseDown, 200, 200))
    for x in 1...40 { canvas.mouseDragged(with: event(.leftMouseDragged, 200 + 6 * CGFloat(x), 200 + 40 * sin(CGFloat(x) / 5))) }
    precondition(canvas.trail.points.count == 41 && canvas.trail.released == nil)
    try await Task.sleep(nanoseconds: 900_000_000)
    precondition(canvas.trail.points.count == 41, "Spur bleibt beim Halten")
    let lit = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
    canvas.cacheDisplay(in: canvas.bounds, to: lit)
    try lit.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("Laser.png"))
    canvas.mouseUp(with: event(.leftMouseUp, 440, 200))
    precondition(canvas.laser == nil && !canvas.trail.points.isEmpty)
    canvas.mouseDown(with: event(.leftMouseDown, 200, 320))
    canvas.mouseDragged(with: event(.leftMouseDragged, 420, 330))
    precondition(canvas.trail.earlier.count == 1 && canvas.trail.released == nil, "der vorige Buchstabe bleibt")
    let both = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
    canvas.cacheDisplay(in: canvas.bounds, to: both)
    try both.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("Laser-Schrift.png"))
    canvas.mouseUp(with: event(.leftMouseUp, 420, 330))
    try await settled("Laserspur verblasst") { canvas.trail.points.isEmpty }
    precondition(m.page.items == untouched)

    // One quick movement of the eraser takes every stroke on its way.
    m.page.items = (0..<5).map { i in
      var t = Item(kind: .pen, points: [CGPoint(x: 100 + i * 60, y: 50), CGPoint(x: 100 + i * 60, y: 250)])
      t.finish()
      return t
    }
    m.scale = 1
    m.offset = .zero
    m.eraseMode = "Alles"
    m.tool = .erase
    canvas.mouseDown(with: event(.leftMouseDown, 60, 150))
    canvas.mouseDragged(with: event(.leftMouseDragged, 400, 150))
    canvas.mouseUp(with: event(.leftMouseUp, 400, 150))
    precondition(m.page.items.isEmpty, "Radierer lässt \(m.page.items.count) Striche stehen")
    m.performUndo(false)
    precondition(m.page.items.count == 5)
    // The eraser for parts takes everything under it, as wide as chosen.
    let size = m.eraserSize
    m.eraseMode = "Teilstück"
    var gaps = [CGFloat]()
    for name in Board.eraserSizes {
      m.eraserSize = name
      m.page.items = [100, 106].map { x in
        var t = Item(kind: .line, points: [CGPoint(x: x, y: 50), CGPoint(x: x, y: 250)])
        t.finish()
        return t
      }
      canvas.mouseDown(with: event(.leftMouseDown, 100, 150))
      canvas.mouseUp(with: event(.leftMouseUp, 100, 150))
      precondition(m.page.items.count == (name == "Klein" ? 3 : 4), "\(name): \(m.page.items.count)")
      gaps.append(m.page.items[1].box.minY - m.page.items[0].box.maxY)
    }
    precondition(gaps[0] > 0 && gaps[0] < gaps[1] && gaps[1] < gaps[2], "\(gaps)")
    m.eraserSize = size
    m.eraseMode = "Alles"
    m.page.items = untouched
    print("Laserspur und schneller Radierer OK")

    func frames(_ label: String) {
      let start = Date()
      for _ in 0..<10 {
        m.offset.x += 3
        let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
      }
      print(label, String(format: "· %.0f ms je Bild", Date().timeIntervalSince(start) * 100))
    }
    frames("Pinselseite verschieben, erster Durchgang")
    frames("Pinselseite verschieben, mit Zwischenspeicher")

    // Cost of one preview frame for a long stroke.
    let c = CGContext(
      data: nil, width: 2400, height: 1600, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for brush in StudioBrush.all {
      var usual = Item(kind: .pen, ink: brush.style)
      for i in 0..<300 {
        usual.points.append(CGPoint(x: Double(i) * 3 + 60, y: 300 + 90 * sin(Double(i) / 14)))
      }
      usual.finish()
      let begin = Date()
      BrushGeometry(usual).draw(c, usual.box.size)
      c.flush()
      let normal = Date().timeIntervalSince(begin) * 1000
      var long = Item(kind: .pen, ink: brush.style)
      for i in 0..<3000 {
        let a = Double(i) * 0.02
        long.points.append(
          CGPoint(x: 1200 + (200 + a * 9) * cos(a), y: 800 + (200 + a * 9) * sin(a)))
      }
      long.finish()
      let start = Date()
      let geometry = BrushGeometry(long)
      let built = Date()
      geometry.draw(c, long.box.size)
      c.flush()
      let end = Date()
      print(
        String(
          format: "%@ · %d Proben · Aufbau %.0f ms · Zeichnen %.0f ms · üblicher Strich %.0f ms", brush.title,
          long.brushSamples(long.filtered).count, built.timeIntervalSince(start) * 1000,
          end.timeIntervalSince(built) * 1000, normal))
    }
  }
}
