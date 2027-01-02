import AVFoundation
import PDFKit
import SwiftUI

#if os(macOS)
@main struct Inkadium: App {
  @AppStorage("AquaTheme") var appearance = "System"
  @AppStorage("NWDesign") var design = "Kompakt"
  var scheme: ColorScheme? {
    if design == "Revu" { return .dark }
    return appearance == "System" ? nil : (appearance == "Dunkel" ? .dark : .light)
  }
  init() {
    Appearance.settle()
    // "macOS" followed "Kompakt" as the default on the Mac. Switch once, Aqua and Revu were chosen and stay.
    if !UserDefaults.standard.bool(forKey: "NWMacGesetzt") {
      if [nil, "Kompakt"].contains(UserDefaults.standard.string(forKey: "NWDesign")) {
        UserDefaults.standard.set("macOS", forKey: "NWDesign")
      }
      // Beside the sheet the floating tools cover nothing.
      if UserDefaults.standard.string(forKey: "NWToolEdge") == nil { UserDefaults.standard.set("links", forKey: "NWToolEdge") }
      UserDefaults.standard.set(true, forKey: "NWMacGesetzt")
    }
  }
  #if TEST_APP
    @StateObject var m = Board(
      root: FileManager.default.temporaryDirectory.appendingPathComponent(
        "Inkadium-Tests-" + UUID().uuidString))
  #else
    @StateObject var m = Board()
  #endif
  var body: some Scene {
    Window("Inkadium", id: "board") {
      Desk(m: m).navigationTitle(m.page.name + " – " + m.bookTitle(m.page.book)).frame(minWidth: 960, minHeight: 620).tint(teal).preferredColorScheme(scheme)
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in
          m.finishInline()
          m.finishRecording()
          m.save()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
          m.save(whole: false)
        }
    }.defaultSize(width: 1270, height: 830).commands {
      CommandGroup(replacing: .newItem) {
        Group {
          Button("Neue Seite") { m.newPage() }.keyboardShortcut("n")
          Button("Blatt hinzufügen") { m.addSheet() }.keyboardShortcut(
            "n", modifiers: [.command, .option]
          ).disabled(!m.canAddSheets)
          Button("Sichern") { m.save() }.keyboardShortcut("s")
          Button("Beispielnotizbuch öffnen") { m.example() }
          Button("PDF importieren …") { m.choose(.pdf) }.keyboardShortcut("o")
          Button("PDF exportieren …") { m.export([m.page]) }.keyboardShortcut("e", modifiers: [.command, .shift])
          Button("Alle Notizbücher sichern …") { m.backup() }
          Button("Sicherung laden …") { m.importBackup() }
        }
      }
      CommandGroup(replacing: .help) {
        Button("Inkadium-Hilfe") { m.handbook = true }.keyboardShortcut("?")
      }
      CommandGroup(replacing: .undoRedo) {
        Button("Rückgängig") { m.performUndo(false) }.keyboardShortcut("z").disabled(
          (m.past.isEmpty && m.writing == nil && m.spreadsheet == nil) || m.editor != nil)
        Button("Wiederholen") { m.performUndo(true) }.keyboardShortcut(
          "z", modifiers: [.shift, .command]
        )
        .disabled((m.future.isEmpty && m.writing == nil && m.spreadsheet == nil) || m.editor != nil)
      }
      CommandGroup(after: .toolbar) {
        Button("Leisten anpassen …") { NotificationCenter.default.post(name: .arrangeBars, object: nil) }
      }
      CommandMenu("Tafel") {
        Button("Vorlesen") { m.readAloud() }.keyboardShortcut("l", modifiers: [.command, .option])
        Button("Bereich vorlesen") { m.pickReadingArea() }
        Button("Ganze Seite vorlesen") { m.readPage() }
        Divider()
        Group {
          Button("Präsentationsfenster") { m.present() }.keyboardShortcut(
            "p", modifiers: [.command, .shift])
          Button(m.still == nil ? "Standbild für Zuschauer" : "Live fortsetzen") { m.toggleStill() }
            .disabled(m.projector == nil)
          Button("Vorige Seite") { m.neighbor(-1) }.keyboardShortcut(
            .leftArrow, modifiers: [.command, .option]).disabled(!m.canStep(-1))
          Button("Nächste Seite") { m.neighbor(1) }.keyboardShortcut(
            .rightArrow, modifiers: [.command, .option]).disabled(!m.canStep(1))
          Button("Fokusmodus") { m.toggleFocus() }.keyboardShortcut(
            "f", modifiers: [.command, .shift])
          Button("Gruppieren") { m.groupSelection(true) }.keyboardShortcut("g", modifiers: [.command, .option]).disabled(
            m.selected.count < 2)
          Button("Gruppe lösen") { m.groupSelection(false) }.keyboardShortcut(
            "g", modifiers: [.command, .option, .shift]
          ).disabled(!m.grouped)
          Button("Auswahl einpassen") { m.focusSelection() }.keyboardShortcut("2").disabled(
            m.selected.isEmpty)
          Button("Alles zeigen") { m.fit() }.keyboardShortcut("0")
          Button("Duplizieren") { m.duplicate() }.keyboardShortcut("d").disabled(
            m.selection.isEmpty)
          Button("Bild einfügen …") { m.choose(.image) }.keyboardShortcut(
            "i", modifiers: [.command, .shift])
          Button("Pinselstudio") { m.toggleStudio() }.keyboardShortcut(
            "b", modifiers: [.command, .shift])
          Button("Formel einfügen …") { m.formula() }.keyboardShortcut(
            "m", modifiers: [.control, .command]
          ).disabled(m.equation != nil)
          Button("Audio einfügen …") { m.choose(.audio) }
          Button("Link einfügen …") { m.link() }.keyboardShortcut("k", modifiers: [.command, .option])
          Button("Aus Zwischenablage einfügen") { m.paste() }
        }.disabled(m.writing != nil || m.spreadsheet != nil)
      }
    }
    Settings {
      StorageSettings(m: m).preferredColorScheme(scheme)
    }
  }
}
#endif
struct EditBox: View {
  let editor: Editor
  @State var text: String
  let done: () -> Void
  @FocusState var focus: Bool
  init(_ e: Editor, done: @escaping () -> Void) {
    editor = e
    self.done = done
    _text = State(initialValue: e.text)
  }
  func submit() {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { return }
    done()
    editor.apply(value)
  }
  var body: some View {
    HStack {
      Text(editor.title).bold().lineLimit(1)
      TextField(editor.title, text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(
        .roundedBorder
      ).focused($focus).onAppear { focus = true }.onSubmit { submit() }
      Button("Abbrechen") { done() }.keyboardShortcut(.cancelAction)
      Button("Speichern") { submit() }.buttonStyle(.borderedProminent)
        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }.padding(.horizontal, 16).padding(.vertical, 8)
  }
}
struct ZoomButton: View {
  let m: Board
  @ObservedObject var level: ZoomLevel
  var body: some View {
    Button("\(level.percent) %") { m.zoom(1 / m.scale) }.buttonStyle(.plain).monospacedDigit()
  }
}
struct Desk: View {
  @ObservedObject var m: Board
  @StateObject var school = School()
  @StateObject var sync = BookSyncer()
  @State var syncing = false
  @Environment(\.scenePhase) var phase
  @State var courses = false
  @State var account = false  // Together with courses: the account instead of the courses.
  @State var sharing: ShareRequest?
  @State var courseSheet: CourseSheet?
  @State var jump = false
  @StateObject var personal = PersonalDesk()
  @State var space: String?
  @State var interests = [String]()
  @State var editingCover: Node?
  @State var draftCover = CoverStyle(color: "1D5860")
  @State var spaceQuery = ""
  @State var reference: (UUID, String, PDFDocument)?
  @State var toolsVisible = false
  @State var floatPosition = CGSize.zero
  @State var archive = false
  @State var preview: PDFDocument?
  @AppStorage("NWDesign") var design = "Kompakt"
  @State var arranging: BarKind?
  @AppStorage(BarSize.key) var barPercent = 0.0
  var barScale: CGFloat { BarSize.scale(BarSize.percent(stored: barPercent, old: personal.options.bar.size), mouse: BarSize.mouse) }
  func target(_ base: CGFloat) -> CGFloat { BarSize.target(base, barScale) }
  @State var fullScreen = false
  @State var narrow = false
  @State var tight = false  // The course buttons need the room of the labels.
  @State var choosingBook = false
  @State var bookQuery = ""
  @State var stars = false
  @AppStorage("Seitenvorschau") var previews = true
  @FocusState var searching: Bool
  @State var query = ""
  @State var settings = false
  @State var curtain = false
  var guideTopic: String {
    if courses { return account ? "Start" : "Kurse" }
    if m.privacy { return "Präsentieren" }
    if m.page.course?.correcting == true { return "Korrektur" }
    if m.page.course != nil { return "Kurse" }
    if m.studio { return "Zeichnen" }
    return m.page.items.isEmpty ? "Start" : "Zeichnen"
  }
  // State of the "Kompakt" layout.
  @State var pop: CompactPop?
  @State var compactAnchor = Tool.pen
  @State var timerAsked = false
  @State var topInset = CGFloat.zero
  @AppStorage("NWZeileAus") var rowHidden = false
  @AppStorage("NWToolEdge") var toolEdge = "oben"
  @AppStorage("NWPenBar") var penBar = true
  @State var penOptions = false
  @AppStorage("NWSidePinned") var sidePinned = false
  @AppStorage("AquaTheme") var appearance = "System"
  #if !os(macOS)
    @AppStorage(PadInput.key) var fingerDraws = false
  #endif
  @ViewBuilder var layout: some View {
    HStack(spacing: 0) {
      Group {
        if mac { AnyView(macLayout) } else { otherLayout }
      }.frame(maxWidth: .infinity)
      if !mac { referencePane }
    }
  }
  @ViewBuilder var otherLayout: some View {
    if design == "Kompakt" { AnyView(compactLayout) } else if aqua { AnyView(aquaLayout) } else { AnyView(classicLayout) }
  }
  var classicLayout: some View {
    VStack(spacing: 0) {
      if !m.focusMode {
        top.environment(\.narrow, slim)
        Divider()
      }
      HStack(spacing: 0) {
        if !m.privacy && !m.focusMode && !fullScreen && !m.studio {
          bookRail
          if choosingBook {
            if !narrow { bookDirectory.frame(width: 256) }
          } else if m.showSide && !narrow {
            side.frame(width: previews ? 270 : 222)
          }
          Divider()
        }
        VStack(spacing: 0) {
          if !m.focusMode {
            ribbon
            Divider()
          } else {
            focusTools
            Divider()
          }
          if let draft = m.equation { FormulaBar(draft, board: m).id(draft.id) }
          if let editor = m.editor { EditBox(editor) { m.editor = nil }.id(editor.id) }
          if let pending = m.incoming.first {
            pdfBar(pending).padding(.horizontal, 16).padding(.vertical, 8).background(teal.opacity(0.1))
          }
          if !m.privacy && !m.focusMode {
            CourseBar(m: m, school: school).barSized(barScale)
          }
          Surface(board: m).takesFiles(m).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            .overlay(alignment: .bottom) { undoNotice }
            .overlay { TextBarLayer(m: m, state: m.textBar).barSized(barScale) }
            .overlay(alignment: .top) { ReadingBar(reading: m.reading) }
          if showBottom {
            Divider()
            bottom
          }
        }.overlay(alignment: .leading) { floatingSide }
        if m.studio && !m.focusMode {
          Divider()
          BrushStudio(m: m)
        }
        if verticalTools {
          Divider()
          revuTools
        }
      }
    }
  }
  // Four parts, because the compiler gives up on one long chain on slower machines.
  // Erased in between: the full type of the window took nearly all of the 8 MB stack.
  var body: some View {
    AnyView(watched)
      .background { workspaceKeys }
      .tint(accent)
      .disabled(space != nil)
      .accessibilityHidden(space != nil)
      .overlay {
        if space != nil {
          workspacePanel.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background).accessibilityAddTraits(.isModal)
        }
      }
      .onChange(of: m.page.id, initial: true) { _, id in personal.visit(id) }
      .onChange(of: m.privacy) { _, on in if on { reference = nil; space = nil } }
      .onChange(of: m.focusMode) { _, _ in toolsVisible = false }
      .overlay(alignment: .bottomTrailing) {
        if courses || preview != nil || jump || m.pick != nil {
          GuideButton(topic: preview != nil ? "Sichern" : guideTopic).padding(8)
        }
      }
      .overlay {
        if m.privacy && curtain {
          Color.black.ignoresSafeArea().overlay {
            Button("Einblenden") { curtain = false }.buttonStyle(.borderedProminent)
          }
        }
      }
      .onChange(of: m.privacy) { _, _ in curtain = false }
      .sheet(isPresented: $m.handbook) { Handbook(context: "Alle") }
      .sheet(isPresented: $m.study) { StudyPanel(m: m).guided("Lernen") }
      .modifier(DrawingSheets(m: m))
      .modifier(Arranging(m: m, personal: personal, open: $arranging))
      .overlay(alignment: .top) { AnyView(FileHost(m: m, desk: m.files)) }
      .sheet(isPresented: $archive) { ArchiveView(m: m, show: $archive).guided("Sichern") }
      .confirmationDialog(
        "Das Ziel dieses Links liegt im Archiv.",
        isPresented: Binding(get: { m.lost != nil }, set: { if !$0 { m.lost = nil } }),
        titleVisibility: .visible
      ) {
        Button("Zurückholen und öffnen") {
          if let id = m.lost { m.recover(id) }
          m.lost = nil
        }
        Button("Abbrechen", role: .cancel) { m.lost = nil }
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in m.purgeArchive() }
      .sheet(item: $m.clip) { PlayerSheet(clip: $0).guided("Einfügen") }

      .alert(
        "Hinweis",
        isPresented: Binding(get: { m.error != nil }, set: { if !$0 { m.error = nil } })
      ) {
        Button("OK") { m.error = nil }
      } message: {
        Text(m.error ?? "")
      }
      .onChange(of: m.page.book) { _, _ in
        m.rememberBook()
        if !courses, sharing == nil, courseSheet == nil, let id = school.courseID(m), school.cid != id {
          school.cid = id
          school.act { try await school.refresh() }
        }
      }
      .onChange(of: m.privacy) { _, v in if v { choosingBook = false } }
      .onChange(of: m.current) { _, _ in
        // Beside the sheet the list may stay. Where it covers the sheet it has to go.
        if narrow && !onGround { m.showSide = false }
        if !m.page.matches(query, place: m.outline.path(m.page.node)) { query = "" }
        if m.page.star != true { stars = false }
      }
      .onChange(of: m.tool) { _, t in
        if m.reading.picking { m.reading.stop() }
        if t != .select { m.selection = [] }
        if ![Tool.pen, .marker, .felt, .erase, .hand].contains(t) { m.annotationID = nil }
      }
      .onReceive(Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()) { _ in
        if m.replay && m.player != nil { m.canvas?.needsDisplay = true }
        if m.playing != nil && m.player?.isPlaying != true { m.playing = nil }
      }
  }
  var covered: some View {
    AnyView(layout).background(Color(nsColor: .windowBackgroundColor))
      .onChange(of: design) { _, _ in
        m.finishInline()
        pop = nil
        m.canvas?.needsDisplay = true
      }
      .modifier(WindowMode(board: m, fullScreen: $fullScreen))
      .onGeometryChange(for: Bool.self) {
        $0.size.width < 1180
      } action: {
        tight = $0
      }
      .onGeometryChange(for: Bool.self) {
        $0.size.width < 950
      } action: {
        narrow = $0
        if $0 { m.showSide = false }
      }
      .disabled(jump || m.pick != nil || courses || preview != nil)
      .overlay {
        if jump { JumpPanel(items: jumps, show: $jump) }
        if let pick = m.pick {
          JumpPanel(
            items: targets(pick),
            show: Binding(get: { m.pick != nil }, set: { if !$0 { m.pick = nil } }),
            hint: pick == .link ? "Linkziel suchen" : "Verschieben nach")
        }
        if courses {
          SchoolView(m: m, school: school, show: $courses, account: $account) {
            courses = false
            syncing = true
          }.background(Color(nsColor: .windowBackgroundColor))
        }
        if let preview {
          VStack {
            HStack {
              Text("PDF-Vorschau · " + String(preview.pageCount) + " Blatt").font(.headline)
              Spacer()
              Button("Exportieren …") { m.export([m.page]) }
              Button("Schließen") { self.preview = nil }
            }
            PDFPreview(doc: preview)
          }.padding().background(Color(nsColor: .windowBackgroundColor))
        }
      }
      .overlay(alignment: .top) {
        if m.copying {
          ProgressView(m.transferStatus).padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(.top, 70).allowsHitTesting(false)
        }
      }
  }
  var connected: some View {
    AnyView(covered)
      .onAppear {
        school.attach(m)
        sync.attach(m, school)
        if m.fresh && School.saved == nil { openSpace("Einrichtung") }
        else if personal.options.home && !m.damaged { openSpace("Start") }
        m.fresh = false
      }
      .task {
        var wait = 0
        while !Task.isCancelled {
          if school.user.isEmpty && !school.busy && School.saved != nil && !courses {
            // Offline at the start: try again every half minute.
            if wait <= 0 {
              _ = try? await school.resume()
              wait = 30
            }
            wait -= 1
          }
          sync.tick()
          do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
        }
      }
      .onChange(of: phase) { _, now in
        guard now != .inactive else { return }
        school.halted = false
        sync.hurry()
      }
      .sheet(isPresented: $syncing) {
        SyncPanel(m: m, school: school, sync: sync, show: $syncing) { openAccount() }.guided("Sichern")
      }
      .sheet(item: $sharing) { request in
        ShareView(m: m, school: school, request: request) {
          sharing = nil
        } signIn: {
          sharing = nil
          courses = true
        }.guided("Kurse")
      }
      .sheet(item: $courseSheet) { courseSheetView($0).guided("Kurse") }
      .confirmationDialog(
        m.question?.title ?? "",
        isPresented: Binding(get: { m.question != nil }, set: { if !$0 { m.question = nil } }),
        titleVisibility: .visible, presenting: m.question
      ) { q in
        Button(q.button) { q.action() }
        if let second = q.second {
          Button(second.title, role: .destructive) { second.action() }
        }
        Button("Abbrechen", role: .cancel) {}
      }
  }
  var watched: some View {
    AnyView(connected)
      .onChange(of: m.page.id) { _, _ in
        school.opened(m.page.id)
        guard !school.user.isEmpty, school.outdated(m.page) else { return }
        let id = m.page.id
        school.act { try await school.load(m, id) }
      }
      .onChange(of: courses) { _, open in
        if !open {
          account = false
          m.fresh = false
        }
        if open && !school.busy && !school.user.isEmpty {
          if let id = school.courseID(m) { school.cid = id }
          school.run { try await school.sync(m) }
        }
      }
      .task {
        while !Task.isCancelled {
          do { try await Task.sleep(nanoseconds: 12_000_000_000) } catch { return }
          guard !school.busy, !school.halted, !school.user.isEmpty, !m.copying, !m.editingInline else { continue }
          if !courses, sharing == nil, courseSheet == nil, let id = school.courseID(m), school.cid != id { school.cid = id }
          school.busy = true
          do {
            try await school.sync(m)
            school.syncStatus =
              school.refused.values.first.map { "Nicht alles gesendet · " + $0 }
              ?? "Aktualisiert · " + Date.now.formatted(date: .omitted, time: .shortened)
          } catch {
            school.syncStatus = "Sync pausiert · " + error.localizedDescription
            school.halted = SchoolError.refused(error) && school.refused.isEmpty
          }
          school.busy = false
        }
      }
  }
  func icon(_ name: String, _ hint: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Group {
        if name == "arrow.uturn.backward" || name == "arrow.uturn.forward" {
          AquaGlyph(name: "undo", size: 19 * barScale).scaleEffect(
            x: name == "arrow.uturn.forward" ? -1 : 1, y: 1)
        } else {
          Image(systemName: name).font(.system(size: 15 * barScale, weight: .medium))
        }
      }.frame(
        width: target(44), height: target(44)
      )
      .contentShape(Rectangle())
    }.buttonStyle(.plain).help(hint).accessibilityLabel(hint)
      .accessibilityShowsLargeContentViewer { Label(hint, systemImage: name) }
  }
  var slim: Bool { narrow || tight && (teacherHere || tasksHere) }
  var top: some View {
    let row = topRow.environment(\.barScale, barScale).environment(\.narrow, slim)
    return ViewThatFits(in: .horizontal) {
      row
      ScrollView(.horizontal, showsIndicators: false) { row.fixedSize() }
    }.frame(height: target(design == "Revu" ? 45 : 60))
      .background { if design == "Revu" { Color.black } else { AquaChrome() } }
  }
  private var topRow: some View {
    HStack(spacing: 6 * barScale) {
      if !fullScreen && !m.privacy && !m.studio {
        icon("sidebar.left", "Seiten ein- oder ausklappen") { togglePages() }.keyboardShortcut(
          "s", modifiers: [.control, .command])
      }
      screenButton
      if !m.privacy && !fullScreen {
        Button {
          m.studio = false
          choosingBook = false
          showBooks()
        } label: {
          Mark().frame(width: target(44), height: target(44)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Alle Hefte").accessibilityLabel("Alle Hefte")
      } else {
        Mark().frame(width: target(44), height: target(44))
      }
      Divider().frame(height: 20)
      if !m.privacy {
        Button {
          rename()
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(m.outline.path(m.page.node)).font(.bar(.caption1, barScale)).foregroundStyle(.secondary)
            Text(m.page.name).font(.bar(.headline, barScale, .semibold))
          }.lineLimit(1).truncationMode(.tail).frame(minWidth: slim ? 32 : 70, alignment: .leading)
        }.buttonStyle(.plain).help(m.page.name + " · umbenennen")
      }
      Spacer()
      courseButtons
      if !m.privacy {
        Button {
          m.finishInline()
          jump = true
        } label: {
          HStack(spacing: 7 * barScale) {
            Image(systemName: "magnifyingglass")
            if !slim { Text("Suche").fixedSize() }
          }
          .font(.bar(.body, barScale)).padding(.horizontal, 12 * barScale).frame(height: 31 * barScale).background(
            Color(nsColor: .textBackgroundColor), in: Capsule()
          ).overlay(Capsule().stroke(.secondary.opacity(0.42)))
        }.buttonStyle(.plain).keyboardShortcut("k", modifiers: [.command, .shift]).help(
          "Seiten und Befehle finden · ⇧⌘K"
        ).accessibilityLabel("Suche")
        Button {
          m.finishInline()
          courses = true
        } label: {
          AquaLabel(name: "Kurse", art: "users")
        }.buttonStyle(AquaButton())
      }
      icon("arrow.uturn.backward", "Rückgängig") { m.performUndo(false) }.disabled(m.past.isEmpty)
      icon("arrow.uturn.forward", "Wiederholen") { m.performUndo(true) }.disabled(m.future.isEmpty)
      Menu {
        Button("Bild …") { m.choose(.image) }
        Button("Audio …") { m.choose(.audio) }
        Button("Tabelle") { m.table() }
        chemistry
        Button("PDF als Objekt oder Seiten …") { m.choose(.pdf) }
        Button("Link / YouTube …") { m.link() }
        Button("Zwischenablage") { m.paste() }
      } label: {
        AquaLabel(name: "Einfügen", art: "plus")
      }.fixedSize()
      Button {
        togglePrivacy()
      } label: {
        AquaLabel(name: m.privacy ? "Ansicht beenden" : "Präsentationsmodus", art: "view")
      }.fixedSize()
      Menu {
        exportItems
        Divider()
        Button("Alle Notizbücher sichern …") { m.backup() }
        Button("Sicherung laden …") { m.importBackup() }
      } label: {
        AquaLabel(name: "Export", art: "export")
      }.fixedSize().controlSize(.large)
    }.padding(.horizontal, 16 * barScale).font(.bar(.body, barScale))
  }
  func openAccount() {
    m.finishInline()
    account = true
    courses = true
  }
  func togglePrivacy() {
    m.finishInline()
    m.selection = []
    m.incoming = []
    m.editor = nil
    m.privacy.toggle()
    m.stop()
  }
  func pdfBar(_ pending: PendingPDF) -> some View {
    let name = Label(pending.url.lastPathComponent, systemImage: "doc.richtext").lineLimit(1)
      .truncationMode(.middle)
    return ViewThatFits(in: .horizontal) {
      HStack {
        name.frame(minWidth: 120, alignment: .leading)
        Spacer()
        HStack { importChoices(pending) }.fixedSize()
      }
      VStack(alignment: .leading) {
        name
        ScrollView(.horizontal, showsIndicators: false) { HStack { importChoices(pending) }.fixedSize() }
      }
    }
  }
  // "Seite" is an entry of the notebook, "Blatt" the A4 paper in it.
  @ViewBuilder func pdfChoices(_ n: Int) -> some View {
    Button("Als eine Seite · \(n) " + (n == 1 ? "Blatt" : "Blätter")) { m.resolvePDF(.onePage) }
      .buttonStyle(.borderedProminent)
    if m.canAddSheets { Button("In diese Seite") { m.resolvePDF(.here) } }
    if n > 1 { Button("Als \(n) einzelne Seiten") { m.resolvePDF(.pages) } }
    Button("Als Objekt") { m.resolvePDF(.object) }
    Button("Abbrechen") { m.incoming.removeFirst() }
  }
  @ViewBuilder var sheetItems: some View {
    Button("Blatt hinzufügen") { m.addSheet() }.disabled(!m.canAddSheets)
    Button("Dieses Blatt entfernen") { m.removeSheet() }
      .disabled(!m.canAddSheets || m.page.count < 2)
  }
  @ViewBuilder var exportItems: some View {
    Button("Exportieren …") {
      m.finishInline()
      m.files.exporting = true
    }.help("PDF, Word, Markdown, Bilder, Tabellen und Anhänge · Seite, Abschnitt oder Heft")
    Button("PDF-Vorschau") {
      m.finishInline()
      do { preview = try m.document([m.page]) } catch { m.error = error.localizedDescription }
    }
    Button("Seite als PDF … (\(m.printRects(m.page).count) Blatt)") { m.export([m.page]) }
    Button("Abgeflachtes PDF …") { m.export([m.page], flat: true) }
    Button("Seite ohne Raster …") { m.export([m.page], grid: false) }
    if !m.tapes.isEmpty { Button("Seite ohne Klebeband …") { m.exportWithoutTape(m.page) } }
    Button("Heft als abgeflachtes PDF …") {
      m.export(
        m.treePages(m.page.book).map { m.lib.pages[$0] }, flat: true,
        name: m.bookTitle(m.page.book))
    }
    Button("Ganzes Heft als PDF …") {
      m.export(
        m.treePages(m.page.book).map { m.lib.pages[$0] }, name: m.bookTitle(m.page.book))
    }
  }
  // The on-screen keyboard leaves little room for the sheet.
  var showBottom: Bool {
    #if os(macOS)
      return true
    #else
      return !m.editingInline
    #endif
  }
  // On a narrow screen the page list covers the sheet instead of squeezing it.
  @ViewBuilder var floatingSide: some View {
    if narrow && !m.privacy && !m.focusMode && !fullScreen && !m.studio
      && (choosingBook || m.showSide)
    {
      Group {
        if choosingBook { bookDirectory } else { side }
      }.frame(width: 290).background(Color(nsColor: .windowBackgroundColor))
        .compositingGroup().shadow(color: .black.opacity(0.25), radius: 12, x: 4)
    }
  }
  var side: some View {
    VStack(alignment: .leading, spacing: 12) {
      pageHeader
      if m.courseTag(m.page.node) != nil {
        HStack {
          Button {
            m.finishInline()
            courses = true
          } label: {
            Label(school.user.isEmpty ? "Verbinden" : "Kurs verwalten", systemImage: "person.2")
          }
          Text(school.syncStatus).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            .help(school.syncStatus)
        }
        if !school.user.isEmpty {
          if school.teacher {
            Button { courseSheet = .raffle } label: { Label("Zufallswahl", systemImage: "dice") }
          } else {
            Button {
              courseSheet = .tasks
            } label: {
              HStack(spacing: 6) {
                Label("Meine Aufgaben", systemImage: "checklist").fixedSize()
                CountBadge(count: openTasks)
              }.frame(maxWidth: .infinity, minHeight: 30).contentShape(Rectangle())
            }.buttonStyle(.bordered).controlSize(.large)
          }
        }
      }
      libraryList
      Divider()
      HStack {
        if personal.options.cards { Button {
          m.study = true
        } label: {
          Label("Lernkarten", systemImage: "rectangle.stack")
        }.buttonStyle(.plain).padding(.leading, 6) }
        Button {
          query = ""
          m.example()
        } label: {
          Label("Beispiel", systemImage: "sparkles")
        }.buttonStyle(.plain).foregroundStyle(teal).padding(.leading, 6).help("Beispielnotizbuch öffnen")
      }.font(.callout)
      Menu {
        ForEach(Paper.allCases, id: \.self) { p in
          Button(p.rawValue) {
            query = ""
            stars = false
            m.newPage(p)
          }
        }
        Divider()
        NewPagePickers(m: m)
        Toggle("Überschrift mit Datum auf neuen Seiten", isOn: $m.headings)
      } label: {
        Label("Neue Seite", systemImage: "plus")
      } primaryAction: {
        query = ""
        stars = false
        m.newPage()
      }.controlSize(.large).buttonStyle(.borderedProminent).tint(teal)
    }.padding(14).background(
      LinearGradient(
        colors: mac ? [] : [teal.opacity(0.095), teal.opacity(0.02), Color.blue.opacity(0.08)],
        startPoint: .topLeading, endPoint: .bottomTrailing)).behindKeyboard(m.naming != nil)
  }
  var toolOrder: [Tool] { BarKind.toolOrder }
  var verticalTools: Bool { design == "Revu" && !fullScreen && !m.focusMode && !m.studio }
  var revuTools: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(spacing: 1) {
        ForEach(personal.shown(.tools, design).compactMap(Tool.init(rawValue:)), id: \.self) { t in
          if [.pen, .line, .space].contains(t) { Divider() }
          toolButton(t)
        }
      }.padding(.vertical, 5)
    }.frame(width: target(44) + 2).background(AquaChrome()).arrangeable(self, .tools).environment(\.barScale, barScale)
  }
  func toolButton(_ t: Tool) -> some View {
    Button {
      m.chooseTool(t)
    } label: {
      Group {
        if let art = t.aquaArt {
          AquaGlyph(name: art, size: 23 * barScale)
        } else {
          Image(systemName: t.icon).font(.system(size: 16 * barScale, weight: .medium))
        }
      }.frame(
        width: target(44), height: target(44)
      ).foregroundStyle(t == m.tool ? Color.white : Color.primary).background(
        t == m.tool
          ? (design == "Revu"
            ? Color(nsColor: NSColor(hex: "155982"))
            : Color(nsColor: NSColor(hex: design == "Aqua Modern" ? "007984" : "0069BC"))) : .clear,
        in: RoundedRectangle(cornerRadius: design == "Revu" ? 0 : 8)
      ).contentShape(Rectangle())
    }.buttonStyle(.plain).help(t.rawValue).accessibilityLabel(t.rawValue)
  }
  var tools: some View {
    GeometryReader { proxy in
      let count = max(1, min(toolOrder.count, Int((proxy.size.width - 424) / 48)))
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 4) {
          if !verticalTools {
            ForEach(Array(toolOrder.prefix(count)), id: \.self) { t in toolButton(t) }
            if count < toolOrder.count {
              Menu {
                ForEach(Array(toolOrder.dropFirst(count)), id: \.self) { t in
                  Button {
                    m.chooseTool(t)
                  } label: {
                    Label(t.rawValue, systemImage: t.icon)
                  }
                }
              } label: {
                Image(systemName: "ellipsis.circle")
              }
              .menuStyle(.borderlessButton).fixedSize().help("Weitere Werkzeuge")
            }
          } else {
            Label(m.tool.rawValue, systemImage: m.tool.icon)
          }
          Divider().frame(height: 22).padding(.horizontal, 4)
          Menu(m.autoShapes ? "Formen ✓" : "Formen") {
            Toggle("Auch ohne Stillhalten erkennen", isOn: $m.autoShapes)
            ForEach([Tool.triangle, .square, .pentagon, .hexagon], id: \.self) { shape in
              Button(shape.rawValue) { m.tool = shape }
            }
          }.fixedSize()
          chemistry
          Menu {
            Button("Bild …") { m.choose(.image) }
            Button("Audio …") { m.choose(.audio) }
            Button("PDF …") { m.choose(.pdf) }
          } label: {
            Image(systemName: "square.and.arrow.down").frame(width: target(44), height: target(44))
          }
          .menuStyle(.borderlessButton).fixedSize().help("Importieren").accessibilityLabel(
            "Importieren")
          Spacer()
          Menu {
            Section("Format") {
              ForEach(Paper.allCases, id: \.self) { p in
                Button((p == m.page.paper ? "✓ " : "") + p.rawValue) { m.setPaper(p) }
              }
            }
            Section("Blätter") { sheetItems }
            Section("Raster") {
              ForEach(Grid.allCases, id: \.self) { g in
                Button((g == m.page.grid ? "✓ " : "") + g.rawValue) { m.edit { $0.grid = g } }
              }
            }
          } label: {
            Image(systemName: "square.grid.3x3").frame(width: target(44), height: target(44))
          }.menuStyle(.borderlessButton).fixedSize().help(
            "Papier · " + m.page.paper.rawValue + ", " + m.page.grid.rawValue
          ).accessibilityLabel("Papierformat und Raster")
        }.fixedSize().padding(.horizontal, 12 * barScale).frame(height: target(52)).font(.bar(.body, barScale))
          .controlSize(barScale < 0.9 ? .small : .regular).environment(\.barScale, barScale)
      }
    }.frame(height: target(52))
  }
  var presetStrip: some View {
    HStack(spacing: 3 * barScale) {
      ForEach(PenPreset.defaults.indices, id: \.self) { i in
        let pen = PenPreset.defaults[i]
        let active = m.tool == pen.tool && m.ink == pen.ink && m.pressure == pen.ink.pressure
        Button {
          m.usePen(pen.ink)
        } label: {
          VStack(spacing: 2) {
            PenArt(kind: PenArt.kind(pen.ink, pen.tool), color: pen.ink.color, solid: active, size: 28 * barScale)
          }.frame(width: target(44), height: target(44)).background(
            active ? teal.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 6)
          )
          .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? teal : Color.clear))
          .contentShape(Rectangle())
        }.buttonStyle(.plain).help(pen.name).accessibilityLabel(pen.name).accessibilityAddTraits(
          active ? .isSelected : [])
      }
    }
  }
  var options: some View {
    GeometryReader { proxy in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 7 * barScale) {
          if m.tool != .text {
            Button {
              m.toggleStudio()
            } label: {
              Label("Pinsel", systemImage: "paintbrush.pointed.fill").frame(
                minWidth: 80 * barScale, minHeight: target(44)
              ).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Pinselstudio · ⇧B")
            presetStrip
            Divider().frame(height: 20)
          }
          if proxy.size.width > 1120 || m.tool == .text {
            ForEach(
              ["101820", "0033A0", "00843D", "DA291C", "FF8200", "8031A7", "FEDD00"], id: \.self
            ) {
              hex in
              Button {
                m.ink.color = hex
              } label: {
                Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: 19 * barScale, height: 19 * barScale)
                  .padding(3)
                  .overlay(
                    Circle().stroke(
                      m.ink.color == hex ? Color.primary : Color.clear, lineWidth: 1.4))
                  .touchable()
              }.buttonStyle(.plain).accessibilityLabel("Farbe " + Palette.name(hex))
                .accessibilityAddTraits(m.ink.color == hex ? .isSelected : [])
            }
          }
          PaletteButton(title: "Stiftfarbe", hex: $m.ink.color)
          Divider().frame(height: 18)
          if m.tool == .text {
            Slider(value: $m.fontSize, in: 10...80).frame(width: 110)
            Text("\(Int(m.fontSize)) pt")
          } else {
            if proxy.size.width > 820 {
              WidthSlider(width: $m.ink.width).frame(width: 94)
            }
            if proxy.size.width > 720 {
              Text(String(format: "%.1f pt", m.ink.width)).monospacedDigit()
            }
          }
          Button {
            settings.toggle()
          } label: {
            Image(systemName: "slider.horizontal.3").frame(width: target(44), height: target(44)).contentShape(
              Rectangle())
          }.buttonStyle(.plain).help("Stifteinstellungen").accessibilityLabel("Stifteinstellungen")
            .popover(isPresented: $settings) { penSettings.sizable("pen", 340) }
          Menu {
            Button("Aktuellen Stift speichern …") {
              m.prompt("Stiftname") { s in
                m.checkpoint()
                m.lib.presets[s] = m.savedPen
                m.changed()
              }
            }
            ForEach(m.lib.presets.keys.sorted(), id: \.self) { s in
              Button(s) {
                if let ink = m.lib.presets[s] {
                  m.usePen(ink)
                }
              }
            }
          } label: {
            Image(systemName: "star").frame(width: target(44), height: target(44))
          }
          .menuStyle(.borderlessButton).fixedSize().help("Favoriten").accessibilityLabel(
            "Favoriten")
          Spacer()
        }.fixedSize().padding(.horizontal, 12 * barScale).frame(height: target(50))
          .font(.bar(.body, barScale)).environment(\.barScale, barScale)
      }
    }.frame(height: target(50))
  }
  func color(_ key: WritableKeyPath<Ink, String>) -> Binding<Color> {
    Binding(
      get: { Color(nsColor: NSColor(hex: m.ink[keyPath: key])) },
      set: { m.ink[keyPath: key] = NSColor($0).hex })
  }
  #if os(macOS)
    var penPressure: String { "Grafiktablett · Stiftdruck" }
  #else
    var penPressure: String { "Apple Pencil · Stiftdruck" }
  #endif
  // The stroke as it will look on the sheet.
  var penSample: Ink {
    var ink = m.penInk
    if m.tool == .marker { ink.opacity = Paint.marker }
    return ink
  }
  var penSettings: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Stifteinstellungen").font(.headline)
      BrushSample(ink: penSample).frame(height: 48).background(
        m.ink.color == "FFFFFF" ? Color.gray : Color.white, in: RoundedRectangle(cornerRadius: 8)
      ).accessibilityHidden(true)
      HStack {
        WidthSlider(width: $m.ink.width)
        Text(String(format: "%.1f pt", m.ink.width)).monospacedDigit().frame(width: 58, alignment: .trailing)
      }
      HStack {
        ForEach([0.25, 0.35, 0.5, 0.7, 1.0], id: \.self) { width in
          Button(String(format: "%g", width)) { m.ink.width = width * 72 / 25.4 }
        }
        Text("mm")
      }
      Toggle("Formen auch ohne Stillhalten erkennen", isOn: $m.autoShapes)
      Toggle(penPressure, isOn: $m.pressure).onChange(of: m.pressure) { _, value in
        m.ink.pressure = value
      }
      DrawingAidButtons(m: m)
      Toggle("Glättung", isOn: $m.ink.enabled)
      HStack {
        Slider(value: $m.ink.smooth, in: 0...100)
        Text("\(Int(m.ink.smooth)) %").monospacedDigit()
      }.disabled(!m.ink.enabled)
      Divider()
      Toggle("Farbverlauf", isOn: $m.ink.gradient)
      HStack {
        Text("Start")
        PaletteButton(title: "Startfarbe", hex: $m.ink.color)
        Text("Ende")
        PaletteButton(title: "Endfarbe", hex: $m.ink.end)
      }
    }.padding(20).frame(minWidth: 300, maxWidth: .infinity)
  }
  @ViewBuilder var undoNotice: some View {
    if let text = m.notice {
      HStack(spacing: 12) {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        Text(text).lineLimit(1)
        Button("Rückgängig") { m.performUndo(false) }.frame(minHeight: 44)
      }.padding(.horizontal, 16).background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(.secondary.opacity(0.3))).padding(.bottom, 14)
        .accessibilityElement(children: .contain)
        .task(id: text) {
          do { try await Task.sleep(nanoseconds: 8_000_000_000) } catch { return }
          m.notice = nil
        }
    }
  }
  // For the separate window. What the audience sees is different from this sheet while the button is filled.
  @ViewBuilder var audienceButtons: some View {
    if m.projector != nil {
      #if os(iOS)
        Button { m.stopPresenting() } label: { Label("Präsentation beenden", systemImage: "stop.circle").labelStyle(.iconOnly) }
      #endif
      Button(m.blackout ? "Einblenden" : "Abdunkeln") {
        m.blackout.toggle()
        m.projector?.contentView?.needsDisplay = true
      }
      if m.still == nil {
        Button { m.toggleStill() } label: { Label("Standbild für Zuschauer", systemImage: "pause.rectangle") }
          .labelStyle(.iconOnly).help("Standbild für Zuschauer").accessibilityLabel("Standbild für Zuschauer")
      } else {
        Button { m.toggleStill() } label: {
          Label(narrow ? "Live fortsetzen" : "Standbild für Zuschauer · Live fortsetzen", systemImage: "pause.rectangle.fill").fixedSize()
            .padding(.horizontal, 10).frame(minHeight: target(28))
            .foregroundStyle(.white).background(Color(nsColor: NSColor(hex: "B3460F")), in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain).help("Live fortsetzen").accessibilityLabel("Live fortsetzen")
          .accessibilityValue("Zuschauer sehen ein Standbild")
      }
    }
  }
  var curtainButton: some View {
    icon("moon.fill", "Präsentationsmodus abdunkeln") { curtain = true }
  }
  @ViewBuilder func saveIndicator(compact: Bool) -> some View {
    let saved = m.status == "Gesichert"
    let failed = m.status.contains("fehler") || m.status.contains("gesperrt")
    let title = saved ? "Lokal gesichert" : m.status
    HStack(spacing: 4) {
      if m.status == "Sichere …" {
        ProgressView().controlSize(.small)
      } else if saved {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
      } else if failed {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
      }
      if !compact || failed { Text(title).lineLimit(1) }
    }.help(title).accessibilityElement(children: .ignore).accessibilityLabel(title)
  }
  // Green, yellow or red for the open notebook, in every layout next to the zoom.
  @ViewBuilder var syncLight: some View {
    if !m.privacy, let id = m.outline.shelf(m.page.node)?.id, let s = sync.light(id) {
      Button {
        m.finishInline()
        if m.lib.nodes?.first(where: { $0.id == id })?.course != nil { courses = true } else { syncing = true }
      } label: {
        SyncDot(light: s.light).frame(width: 36, height: 44).contentShape(Rectangle())
      }.buttonStyle(.plain).help(s.light.name + " · " + s.text).accessibilityLabel("Abgleich: " + s.light.name)
        .accessibilityHint(s.text)
    }
  }
  // The clock keeps running while the row scrolls, so the row is never swapped for another.
  var bottom: some View {
    GeometryReader { geo in
      ScrollView(.horizontal, showsIndicators: false) { bottomRow.frame(minWidth: geo.size.width, idealWidth: geo.size.width) }
    }.frame(height: target(44)).background(AquaChrome()).environment(\.barScale, barScale)
  }
  private var bottomRow: some View {
    HStack(spacing: 4 * barScale) {
      if m.focusMode && m.recording {
        Button("● Stopp") { m.finishRecording() }.foregroundStyle(.red)
      }

      if m.copying { ProgressView().controlSize(.small).help("Bibliothek wird kopiert") }
      audienceButtons
      if let job = m.page.assignment {
        Text(job.body).lineLimit(1).help(job.body).frame(maxWidth: 170)
      }
      icon("chevron.left", "Vorige Seite") { m.neighbor(-1) }
      icon("chevron.right", "Nächste Seite") { m.neighbor(1) }
      Text(m.tool.rawValue).bold()
      if m.player == nil {
        let ids = m.treePages(m.page.book).map { m.lib.pages[$0].id }
        Text("\((ids.firstIndex(of:m.page.id) ?? 0)+1) / \(ids.count)").monospacedDigit()
          .foregroundStyle(.secondary)
      }
      if let player = m.player {
        icon(player.isPlaying ? "pause.fill" : "play.fill", "Wiedergabe") {
          if player.isPlaying {
            player.pause()
            m.playing = nil
          } else {
            player.play()
            m.playing =
              m.page.items.first { $0.kind == .audio && $0.asset == player.url?.lastPathComponent }?
              .id
          }
        }
        AudioControls(m: m, player: player)
        Toggle("Verlauf", isOn: $m.replay).toggleStyle(.button)
        icon("stop.fill", "Audio beenden") { m.stop() }
      }
      Spacer()
      if !m.studio { LessonClock() }
      if m.player == nil {
        saveIndicator(compact: false)
      }
      icon("minus", "Verkleinern") { m.zoom(0.8) }
      ZoomButton(m: m, level: m.zoomLevel)
      icon("plus", "Vergrößern") { m.zoom(1.25) }
      icon("arrow.up.left.and.arrow.down.right", "Alles zeigen") { m.fit() }
      syncLight
      icon("dot.viewfinder", "Ansicht zentrieren") { m.standardView() }
      if m.privacy { curtainButton }
      workspaceButtons
      GuideButton(topic: guideTopic)
    }.font(.bar(.callout, barScale)).padding(.horizontal, 12 * barScale).frame(height: target(44))
  }
}
