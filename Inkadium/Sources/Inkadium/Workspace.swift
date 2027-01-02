import SwiftUI
import PDFKit

struct ToolSet: Codable, Equatable {
  static let standard: [Tool] = [.select, .lasso, .hand, .pen, .marker, .erase, .text, .laser]
  var tools = standard
  var labels = false
  var size = 44
  var ink: Ink?
  var colors: [String] = []
  var groups = true
}

struct WorkspaceOptions: Codable {
  static let interests = ["Notizen & Organisation", "Studieren & Lernen", "Unterrichten",
                          "Zeichnen & Gestalten", "Arbeiten & Planen", "Selbst zusammenstellen"]
  var covers: [String: CoverStyle]?
  var choices: [String] = []
  var sets = ["Standard": ToolSet()]
  var active = "Standard"
  var home = false, hide = false, courses = true, cards = true
  var accent = ""
  var recent: [UUID] = []
  var keys: [Tool] = [.pen, .erase, .text]
  var bar: ToolSet {
    get { sets[active] ?? ToolSet() }
    set { sets[active] = newValue }
  }
  mutating func apply(_ selection: [String]) {
    choices = selection
    guard !selection.isEmpty, !selection.contains(Self.interests[5]) else { return }
    let ids = selection.compactMap { Self.interests.firstIndex(of: $0) }
    courses = ids.contains(2) || ids.contains(1)
    cards = courses
    let presets: [[Tool]] = [[.pen,.text], [.marker,.text,.pen], [.pen,.laser,.marker],
                             [.pen,.erase,.lasso], [.text,.select,.marker]]
    var order = [Tool]()
    for tool in ids.flatMap({ presets[$0] }) + ToolSet.standard where !order.contains(tool) {
      order.append(tool)
    }
    active = "Empfehlung"
    sets[active] = ToolSet(tools: order)
  }
}

final class PersonalDesk: ObservableObject {
  static let key = "Inkadium.workspace.v1"
  @Published var options: WorkspaceOptions {
    didSet {
      if let data = try? JSONEncoder().encode(options) {
        UserDefaults.standard.set(data, forKey: Self.key)
      }
    }
  }
  init() {
    options = UserDefaults.standard.data(forKey: Self.key)
      .flatMap { try? JSONDecoder().decode(WorkspaceOptions.self, from: $0) } ?? WorkspaceOptions()
  }
  func visit(_ id: UUID) {
    options.recent = [id] + options.recent.filter { $0 != id }.prefix(11)
  }
}

extension Desk {
  var accent: Color {
    personal.options.accent.isEmpty ? (design == "Aqua Klassik" ? Color(nsColor: NSColor(hex: "0069BC")) : teal)
      : Color(nsColor: NSColor(hex: personal.options.accent))
  }
  func openSpace(_ name: String) {
    guard !m.privacy else { return }
    m.finishInline()
    interests = personal.options.choices
    spaceQuery = ""
    space = name
  }
  var workspaceButtons: some View {
    HStack(spacing: 2) {
      if !m.privacy {
        icon("house", "Startseite und Einstellungen") { openSpace("Start") }
        icon("square.and.pencil", "Schnellnotiz im aktuellen Abschnitt") { m.newPage(.free) }
      }
    }
  }
  var workspaceKeys: some View {
    Group {
      if !m.privacy && !courses && preview == nil && !jump && space == nil && m.pick == nil {
        Button("Befehle") { m.finishInline(); jump = true }.keyboardShortcut("k")
        ForEach(personal.options.keys.indices, id: \.self) { i in
          Button("Werkzeug \(i+1)") { m.chooseTool(personal.options.keys[i]) }
            .keyboardShortcut(KeyEquivalent(Character(String(i+1))), modifiers: [.command,.option])
        }
      }
    }.frame(width: 0, height: 0).clipped().accessibilityHidden(true)
  }
  func pinBeside(_ page: Sheet) {
    do {
      let doc = try m.document([page])
      reference = (page.id, page.name, doc)
      space = nil
    } catch { m.error = error.localizedDescription }
  }
  @ViewBuilder var referencePane: some View {
    if let ref = reference, !m.privacy {
      VStack {
        HStack {
          Text(ref.1).lineLimit(1)
          Spacer()
          Button("Tauschen") {
            if let i = m.lib.pages.firstIndex(where: { $0.id == ref.0 }) {
              let old = m.page
              pinBeside(old)
              m.go(i)
            }
          }.disabled(!m.lib.pages.contains { $0.id == ref.0 })
          icon("xmark", "Vergleich schließen") { reference = nil }
        }
        PDFPreview(doc: ref.2).id(ObjectIdentifier(ref.2))
        Text("Lesekopie").font(.caption).foregroundStyle(.secondary)
      }.padding(8).frame(minWidth: 220, idealWidth: 340, maxWidth: 420)
    }
  }
  func tabDrop(_ target: UUID, _ values: [String]) -> Bool {
    guard let value = values.first, value.hasPrefix("tab:"),
          let id = UUID(uuidString: String(value.dropFirst(4))),
          let from = m.tabs.firstIndex(of: id), let to = m.tabs.firstIndex(of: target)
    else { return false }
    m.tabs.remove(at: from)
    m.tabs.insert(id, at: to)
    m.keepWorkspace()
    return true
  }
  var personalTools: some View {
    let bar = personal.options.bar
    return Group {
      ForEach(bar.tools, id: \.self) { t in
        if bar.groups && t == .pen && t != bar.tools.first { Divider().frame(width: 4, height: 4) }
        switch t {
        case .pen: compactTool(.pen, .pen, also: [.felt])
        case .marker: compactTool(.marker, .pen)
        case .erase: compactTool(.erase, .erase)
        case .text: compactTool(.text, .text)
        case .tape: compactTool(.tape, .tape)
        case .laser: if showLaser { compactTool(.laser) }
        default: compactTool(t)
        }
      }
      if showShapes { shapeMenu }
      if showInsert { insertMenu }
      // Only while there is something to uncover.
      if !bar.tools.contains(.tape) && (m.tool == .tape || !m.tapes.isEmpty) { compactTool(.tape, .tape) }

      if let ink = bar.ink {
        Button { m.usePen(ink) } label: {
          toolFace("star", false, art: PenArt(kind: PenArt.kind(ink, ink.presetTool ?? .pen), color: ink.color, size: CGFloat(bar.size) * 0.64))
        }.buttonStyle(.plain).help("Lieblingsstift").accessibilityLabel("Lieblingsstift")
      }
      ForEach(bar.colors, id: \.self) { hex in
        Button { m.ink.color = hex } label: {
          Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: 22, height: 22)
            .overlay(Circle().stroke(Color.secondary)).padding(3)
            .overlay(Circle().stroke(m.ink.color == hex ? Color.primary : .clear, lineWidth: 2)).padding(2).touchable()
        }.buttonStyle(.plain).help("Stiftfarbe " + Palette.name(hex)).accessibilityLabel("Farbe " + Palette.name(hex))
          .accessibilityAddTraits(m.ink.color == hex ? .isSelected : [])
      }
    }
  }
  var workspacePanel: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        if space != "Start" { Button("Start") { openSpace("Start") } }
        Text(space == "Start" ? "Meine Notizbücher" : (space ?? "")).font(.title.bold())
        Spacer()
        GuideButton(topic: "Start")
        Button(space == "Einrichtung" ? "Später" : "Schließen") { space = nil }
          .keyboardShortcut(.cancelAction)
      }
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          switch space {
          case "Einband gestalten": coverEditor
          case "Einrichtung": setupChoices
          case "Anpassen": barSettings
          case "Vorlagen": gallery
          case "Verlauf": undoGallery
          default: homeContent
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
      }
    }.padding(22).frame(maxWidth: 1200).tint(accent)
  }
  var setupChoices: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Was möchtest du mit Inkadium machen?").font(.title2)
      Text("Mehrfachauswahl möglich. Alle Funktionen bleiben über die Suche erreichbar.")
      ForEach(WorkspaceOptions.interests, id: \.self) { name in
        Toggle(name, isOn: Binding(get: { interests.contains(name) }, set: { on in
          if on { interests.append(name) } else { interests.removeAll { $0 == name } }
        }))
      }
      Button("Weiter") {
        personal.options.apply(interests)
        if interests.contains("Unterrichten") { showLaser = true }
        openSpace(interests.contains("Selbst zusammenstellen") ? "Anpassen" : "Start")
      }.buttonStyle(.borderedProminent)
    }
  }
  var homeContent: some View {
    VStack(alignment: .leading, spacing: 12) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          Button("Schnellnotiz") { space = nil; m.newPage(.free) }.buttonStyle(.borderedProminent)
          Button("PDF öffnen") { space = nil; m.choose(.pdf) }
          Button("Vorlagen") { openSpace("Vorlagen") }
          Button("Anpassen") { openSpace("Anpassen") }
          Menu("Weitere Funktionen") {
            Button("Verlauf") { openSpace("Verlauf") }
            Button("Einrichtung") { openSpace("Einrichtung") }
            Button("Archiv") { space = nil; archive = true }
            Button("Beispielnotizbuch öffnen") { space = nil; m.example() }
            if personal.options.courses { Button("Kurse") { space = nil; courses = true } }
            if personal.options.cards { Button("Lernkarten") { space = nil; m.study = true } }
            if personal.options.choices.contains("Zeichnen & Gestalten") {
              Button("Pinselstudio") { space = nil; if !m.studio { m.toggleStudio() } }
            }
          }.fixedSize()
        }.buttonStyle(.bordered).controlSize(.large)
      }
      TextField("Seiten und Notizbücher durchsuchen", text: $spaceQuery).textFieldStyle(.roundedBorder)
      shelf
      Divider()
      if spaceQuery.isEmpty {
        pageGroup("Zuletzt geöffnet", personal.options.recent.compactMap { id in m.lib.pages.first { $0.id == id } })
        pageGroup("Favoriten", m.lib.pages.filter { $0.star == true })
      } else {
        pageGroup("Suchergebnisse", m.lib.pages.filter { $0.matches(spaceQuery, place: m.outline.path($0.node)) })
      }
      Toggle("Beim Start diese Übersicht zeigen", isOn: $personal.options.home)
    }
  }
  @ViewBuilder func pageGroup(_ title: String, _ pages: [Sheet]) -> some View {
    if !pages.isEmpty {
      Text(title).font(.headline)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 12) {
        ForEach(pages, id: \.id) { page in
          VStack {
            Button {
              if let i = m.lib.pages.firstIndex(where: { $0.id == page.id }) { space = nil; m.go(i) }
            } label: {
              VStack {
                SheetPreview(page: page, folder: m.assets)
                Text(page.name).lineLimit(1)
              }
            }.buttonStyle(.plain)
            Button("Daneben anzeigen") { pinBeside(page) }.font(.caption)
          }
        }
      }
    }
  }
  var gallery: some View {
    let grid: Grid = personal.options.choices.contains("Zeichnen & Gestalten") ? .plain :
      (personal.options.choices.contains("Arbeiten & Planen") ? .lines : .dots)
    return LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))]) {
      ForEach((m.lib.templates ?? []) + ([grid] + Grid.allCases.filter { $0 != grid }).map {
        Sheet(name: $0.rawValue, paper: .portrait, grid: $0)
      }, id: \.id) { page in
        Button {
          var copy = page
          copy.book = m.page.book
          copy.node = m.page.node
          space = nil
          m.restore(copy)
        } label: {
          VStack { SheetPreview(page: page, folder: m.assets); Text(page.name) }
        }.buttonStyle(.plain)
      }
    }
  }
  var undoGallery: some View {
    VStack(alignment: .leading) {
      Text("Vorschau der aktuellen Seite. Rückgängig betrifft die gesamte Bibliothek.")
      HStack {
        Button("Rückgängig") { m.undo() }.disabled(m.past.isEmpty)
        Button("Wiederholen") { m.undo(true) }.disabled(m.future.isEmpty)
      }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))]) {
        ForEach(0..<min(20, m.past.count), id: \.self) { i in
          if let page = m.past[m.past.count - i - 1].pages.first(where: { $0.id == m.page.id }) {
            VStack { SheetPreview(page: page, folder: m.assets); Text("−\(i+1) · \(page.name)") }
          }
        }
      }
    }
  }
  var barSettings: some View {
    VStack(alignment: .leading, spacing: 12) {
      Picker("Werkzeugleiste", selection: $personal.options.active) {
        ForEach(personal.options.sets.keys.sorted(), id: \.self) { Text($0).tag($0) }
      }
      HStack {
        TextField("Name der neuen Leiste", text: $setName).textFieldStyle(.roundedBorder)
        Button("Als Kopie sichern") {
          personal.options.sets[setName] = personal.options.bar
          personal.options.active = setName
          setName = ""
        }.disabled(setName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || personal.options.sets[setName] != nil || setName == "Empfehlung")
        Button("Zurücksetzen") { personal.options.bar = ToolSet() }
      }
      Text("Zeichenwerkzeuge · zum Sortieren ziehen").font(.headline)
      ForEach(personal.options.bar.tools, id: \.self) { t in
        HStack {
          Image(systemName: "line.3.horizontal")
          Label(t.rawValue, systemImage: t.icon)
          Spacer()
          Button("Ausblenden") { personal.options.bar.tools.removeAll { $0 == t } }
        }.padding(5).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
          .draggable("tool:" + t.rawValue)
          .dropDestination(for: String.self) { items, _ in
            var list = personal.options.bar.tools
            guard let from = list.firstIndex(where: { "tool:" + $0.rawValue == items.first }),
              let to = list.firstIndex(of: t) else { return false }
            list.insert(list.remove(at: from), at: to)
            personal.options.bar.tools = list
            return true
          }
      }
      Menu("Werkzeug hinzufügen") {
        ForEach(toolOrder.filter { !personal.options.bar.tools.contains($0) }, id: \.self) { t in
          Button(t.rawValue) { personal.options.bar.tools.append(t) }
        }
      }
      Toggle("Gruppen trennen", isOn: $personal.options.bar.groups)
      Toggle("Beschriftungen", isOn: $personal.options.bar.labels)
      Picker("Größe", selection: $personal.options.bar.size) {
        Text("Klein").tag(36); Text("Normal").tag(44); Text("Groß").tag(56)
      }.pickerStyle(.segmented)
      Picker(visualStyles.contains("macOS") ? "Position in macOS und Kompakt" : "Position im Design Kompakt", selection: $toolEdge) {
        ForEach(["links","oben","rechts","unten","schwebend"], id: \.self) { Text($0).tag($0) }
      }
      Toggle("Stiftleiste über dem Blatt zeigen", isOn: $penBar)
      Toggle("Werkzeuge im Fokusmodus einklappen", isOn: $personal.options.hide)
      HStack {
        Button("Stift merken") { personal.options.bar.ink = m.savedPen }
        Button("Farbe merken") {
          if !personal.options.bar.colors.contains(m.ink.color) { personal.options.bar.colors.append(m.ink.color) }
        }
        Button("Favoriten leeren") { personal.options.bar.ink = nil; personal.options.bar.colors = [] }
      }
      Text("Schnellzugriff").font(.headline)
      Toggle("Kurse", isOn: $personal.options.courses)
      Toggle("Lernkarten", isOn: $personal.options.cards)
      Picker("Akzent", selection: $personal.options.accent) {
        Text("Standard").tag(""); Text("Blau").tag("2263BA"); Text("Violett").tag("7945AC")
        Text("Grün").tag("13704D"); Text("Rostrot").tag("B1462D")
      }
      ForEach(personal.options.keys.indices, id: \.self) { i in
        Picker("⌥⌘\(i+1)", selection: $personal.options.keys[i]) {
          ForEach(toolOrder, id: \.self) { t in Text(t.rawValue).tag(t) }
        }
      }
    }
  }
}
