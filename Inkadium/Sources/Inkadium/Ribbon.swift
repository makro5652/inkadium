import SwiftUI

extension Desk {
  var ribbon: some View {
    VStack(spacing: 0) {
      HStack(spacing: 5 * barScale) {
        ribbonTabs
        Spacer()
        designMenu
        if m.recording {
          Button("● Aufnahme stoppen") { m.finishRecording() }.foregroundStyle(.red)
        }
        if !m.privacy {
          icon(m.tabs.contains(m.page.id) ? "pin.fill" : "pin", m.tabs.contains(m.page.id) ? "Seite lösen" : "Seite als Tab anheften") {
            m.pin()
          }
          layersMenu.disabled(m.editingInline)
        }
      }.font(.bar(.body, barScale)).padding(.horizontal, 12 * barScale).frame(height: target(design == "Revu" ? 36 : 44)).background(AquaChrome())
        .environment(\.barScale, barScale)
      Divider()
      tabStrip
      if let word = m.writing {
        ScrollView(.horizontal, showsIndicators: false) { WordTools(session: word).fixedSize() }
          .fixedSize(horizontal: false, vertical: true).frame(minHeight: editorHeight)
      } else if let grid = m.spreadsheet {
        ScrollView(.horizontal, showsIndicators: false) { GridTools(s: grid).fixedSize().barSized(barScale) }
          .fixedSize(horizontal: false, vertical: true).frame(minHeight: (editorHeight + 5) * min(barScale, 1))
      } else {
        if m.studio && m.ribbon == "Zeichnen" {
          studioToolbar
        } else if m.ribbon == "Zeichnen" {
          tools
        } else {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 13 * barScale) {
              if m.ribbon == "Start" {
                startTools
              } else if m.ribbon == "Einfügen" {
                insertTools
              } else {
                viewTools
              }
            }.fixedSize().padding(.horizontal, 14 * barScale).frame(height: target(54)).font(.bar(.body, barScale))
          }
        }
        Divider()
        if let item = m.annotated {
          HStack {
            mediaBar(item)
            Spacer()
          }.padding(.horizontal, 12 * barScale).frame(height: target(46)).barSized(barScale)
        }
        if !m.selection.isEmpty && m.tool == .select {
          selectionBar
        } else if m.tool == .erase {
          eraserBar
        } else if m.tool == .tape {
          tapeBar
        } else if !m.studio && (m.ribbon == "Zeichnen" || m.ribbon == "Start") {
          options
        }
      }
    }.background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
  }
  @ViewBuilder var ribbonTabs: some View {
        ForEach(["Start", "Einfügen", "Zeichnen", "Ansicht"], id: \.self) { s in
          Button {
            m.finishInline()
            rowHidden = aqua && s == m.ribbon && !rowHidden
            if s != "Zeichnen" { m.studio = false }
            m.ribbon = s
          } label: {
            AquaLabel(
              name: s,
              art: ["Start": "home", "Einfügen": "plus", "Zeichnen": "pen", "Ansicht": "view"][s]
                ?? "home"
            )
            .font(.system(size: 12.5 * barScale, weight: .semibold))
            .padding(.horizontal, 10 * barScale).frame(height: 29 * barScale)
            .foregroundStyle(s == m.ribbon ? Color.white : Color.primary)
            .shadow(
              color: s == m.ribbon && design == "Aqua Klassik" ? .black.opacity(0.45) : .clear,
              radius: 1, y: 1
            )
            .background { if s == m.ribbon { Gel() } }
            .contentShape(Capsule())
          }.buttonStyle(.plain).accessibilityLabel(s)
            .accessibilityAddTraits(s == m.ribbon ? .isSelected : [])
            .help(aqua && s == m.ribbon ? "Zeile ein- oder ausblenden" : s)
        }
  }
  var designMenu: some View {
        Menu {
          Picker("Design", selection: $design) {
            ForEach(visualStyles, id: \.self) { Text($0) }
          }.pickerStyle(.inline)
          #if !os(macOS)
            PadSettings()
          #endif
        } label: {
          Image(systemName: "paintpalette")
        }
        .menuStyle(.borderlessButton).fixedSize().help("Design wechseln · " + design)
        .accessibilityLabel("Design wechseln")
  }
  @ViewBuilder var tabStrip: some View {
      if !m.tabs.isEmpty && !m.privacy {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8 * barScale) {
            ForEach(m.tabs, id: \.self) { id in
              if let i = m.lib.pages.firstIndex(where: { $0.id == id }) {
                HStack {
                  Button(m.lib.pages[i].name) { m.go(i) }
                  Button {
                    m.tabs.removeAll { $0 == id }
                  } label: {
                    Image(systemName: "xmark")
                  }
                }.buttonStyle(.plain).padding(6 * barScale).background(
                  teal.opacity(i == m.current ? 0.2 : 0.06), in: RoundedRectangle(cornerRadius: 7))
                  .draggable("tab:" + id.uuidString).dropDestination(for: String.self) { values, _ in return tabDrop(id, values) }
              }
            }
          }.padding(.horizontal, 12 * barScale).font(.bar(.body, barScale))
        }.frame(height: 33 * barScale)
      }
  }
  var editorHeight: CGFloat {
    #if os(macOS)
      return 100
    #else
      return 122
    #endif
  }
  var studioToolbar: some View {
    HStack(spacing: 6) {
      ForEach([Tool.select, .lasso, .hand], id: \.self) { t in
        Button {
          m.chooseTool(t)
        } label: {
          Image(systemName: t.icon).font(.system(size: 17 * barScale)).frame(width: target(44), height: target(44))
            .background(
              m.tool == t ? teal.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(t.rawValue).accessibilityLabel(t.rawValue)
      }
      Divider().frame(height: 22)
      Menu("Formen") {
        ForEach(
          [Tool.line, .arrow, .rect, .oval, .triangle, .square, .pentagon, .hexagon], id: \.self
        ) { t in
          Button {
            m.chooseTool(t)
          } label: {
            Label(t.rawValue, systemImage: t.icon)
          }
        }
      }.fixedSize()
      Spacer()
      Text("⇧ ziehen · gerade Linie").font(.callout).foregroundStyle(.secondary).lineLimit(1)
    }.padding(.horizontal, 12 * barScale).frame(height: target(52)).font(.bar(.body, barScale))
  }
  var layersMenu: some View { LayersButton(m: m) }
  func tile(_ symbol: String, _ text: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 4 * barScale) {
        Image(systemName: symbol).font(.system(size: 17 * barScale)).foregroundStyle(teal).frame(height: 20 * barScale)
        Text(text).font(.bar(.caption1, barScale))
      }.frame(minWidth: 39 * barScale).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  @ViewBuilder var startTools: some View {
    tile("textformat", "Text") { m.tool = .text }
    Menu(m.face) {
      ForEach(
        ["System", "Helvetica Neue", "Georgia", "Avenir Next", "Menlo", "Chalkboard SE"], id: \.self
      ) { f in Button(f) { m.face = f } }
    }
    Stepper("\(Int(m.fontSize)) pt", value: $m.fontSize, in: 8...100)
    Toggle(isOn: $m.bold) { Image(systemName: "bold") }.toggleStyle(.button)
    Toggle(isOn: $m.italic) { Image(systemName: "italic") }.toggleStyle(.button)
    Toggle(isOn: $m.underline) { Image(systemName: "underline") }.toggleStyle(.button)
    Button(m.selected.first?.formula == true ? "Formel bearbeiten" : "Text bearbeiten") {
      if let t = m.selected.first { m.write(at: t.box.origin, old: t) }
    }
    .disabled(m.selected.count != 1 || m.selected.first?.kind != .text)
    Menu("Listen") {
      Button("Aufzählung") { m.write(at: m.middle, prefix: "• ") }
      Button("Nummerierung") { m.write(at: m.middle, prefix: "1. ") }
      Button("Aufgaben") { m.write(at: m.middle, prefix: "☐ ") }
    }
    tile("bolt", "Schnellnotiz") {
      m.add(m.headed(Sheet(book: "Schnellnotizen", name: Date.now.formatted())))
      m.tool = .text
    }
    tile("star", "Favorit") { m.edit { $0.star = !($0.star ?? false) } }
    tile("tag", "Tags") {
      m.prompt("Schlagwörter", m.page.tags ?? "") { str in m.edit { $0.tags = str } }
    }
  }
  @ViewBuilder var insertTools: some View {
    chemistry
    tile("tablecells", "Tabelle") { m.table() }
    tile("paperclip", "Datei") { m.attach() }
    tile("doc.richtext", "PDF") { m.choose(.pdf) }
    tile("photo", "Bild") { m.choose(.image) }
    tile("doc.on.clipboard", "Einsetzen") { m.paste() }
    tile("link", "Link") { m.link() }
    tile("function", "Formel") {
      m.formula()
    }
    tile("calendar", "Datum") { m.textItem(Date.now.formatted(date: .long, time: .omitted)) }
    tile("clock", "Zeit") { m.textItem(Date.now.formatted()) }
    Menu("Formen") {
      ForEach(
        [Tool.line, .arrow, .rect, .oval, .triangle, .square, .pentagon, .hexagon], id: \.self
      ) { t in
        menuRow(t.rawValue, t.icon) { m.tool = t }
      }
      placedShapes
    }
    tile("waveform", "Audio") { m.choose(.audio) }
    tile(m.recording ? "stop.circle.fill" : "mic", "Aufnahme") { m.record() }
    Menu("Sticker") {
      ForEach(["⭐️", "💡", "✅", "❓", "⚠️", "🧪", "🔬", "🧬", "📝"], id: \.self) { s in
        Button(s) { m.textItem(s, 48) }
      }
      Divider()
      stickerItems
    }
  }
  @ViewBuilder var viewTools: some View {
    tile("display", "Präsentieren") { m.present() }
    tile("speaker.wave.2", "Vorlesen") { m.readAloud() }
    tile("rectangle.dashed", "Bereich vorlesen") { m.pickReadingArea() }
    tile("doc.plaintext", "Ganze Seite vorlesen") { m.readPage() }
    if !m.privacy {
      tile("text.viewfinder", m.scanning ? "Erkenne …" : "Text erkennen") { m.recognize() }
        .disabled(m.scanning)
    }
    tile("arrow.up.left.and.arrow.down.right", "Alles") { m.fit() }
    tile("arrow.left.and.right", "Breite") { m.fitWidth() }
    Menu("Zoom") {
      ForEach([25, 50, 75, 100, 125, 150, 200, 400], id: \.self) { pct in
        Button("\(pct) %") { m.zoom(Double(pct) / 100 / m.scale) }
      }
    }
    Menu("Papier") {
      Toggle("Überschrift mit Datum auf neuen Seiten", isOn: $m.headings)
      Divider()
      ForEach(Grid.allCases, id: \.self) { g in Button(g.rawValue) { m.edit { $0.grid = g } } }
      Divider()
      ForEach(Paper.allCases, id: \.self) { p in
        Button(p.rawValue) { m.setPaper(p) }
      }
      Divider()
      sheetItems
    }
    HStack(spacing: 2) {
      PaletteButton(
        title: "Blattfarbe",
        hex: Binding(
          get: { m.page.tint ?? "FFFFFF" }, set: { c in m.edit { $0.tint = c } }), size: 20)
      Text("Blatt")
    }
    Menu("Vorlagen") {
      templateItems
    }
    if !m.privacy {
      Menu("Versionen") {
        versionItems
      }
      Button("Synchronisation …") { syncing = true }
      Button("Konto …") { openAccount() }
      Button("Archiv …") { archive = true }
      Toggle("Einrasten", isOn: $m.snap)
    }
    tile(
      fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      fullScreen ? "Fenster" : "Vollbild"
    ) { toggleWindow() }
    tile("rectangle.expand.vertical", "Fokus") { m.toggleFocus() }
    if !m.privacy { tile("slider.horizontal.3", "Leisten") { openSpace("Anpassen") } }
  }
  @ViewBuilder var selectionBar: some View {
    if m.cropping != nil {
      cropBar
    } else {
      objectBar
    }
  }
  var objectBar: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 10 * barScale) {
        Text("\(m.selection.count) ausgewählt").font(.bar(.callout, barScale, .bold))
        icon("scope", "Auswahl einpassen · ⌘2") { m.focusSelection() }
        if !m.handwriting.isEmpty {
          Button(m.scanning ? "Erkenne …" : "In Text umwandeln") { m.transcribe() }
            .disabled(m.scanning)
        }
        Button { m.readAloud() } label: { Label("Vorlesen", systemImage: "speaker.wave.2") }
        if m.selected.contains(where: { ($0.kind == .text || $0.kind == .table) && $0.formula != true }) {
          Button("Lernkarten daraus") {
            m.cardDraft = Card.text(
              m.selected.filter { ($0.kind == .text || $0.kind == .table) && $0.formula != true })
            m.study = true
          }
        }
        if let t = m.selected.first(where: \.isTape) {
          let open = m.peeled.contains(t.id)
          Button(open ? "Zudecken" : "Aufdecken") { m.peel(!open, m.selected.filter(\.isTape).map(\.id)) }
          tapeColor
        }
        if m.grouped { Button("Gruppe lösen") { m.groupSelection(false) } }
        if m.units.count > 1 {
          Button("Gruppieren") { m.groupSelection(true) }
          Menu("Ausrichten") {
            ForEach(Arrange.allCases, id: \.self) { kind in
              Button(kind.rawValue) { m.arrange(kind) }
            }
          }
        }
        if m.selected.count == 1, let t = m.selected.first {
          if t.media { mediaBar(t) }
          if t.isStroke { Button("Stift übernehmen") { m.adoptPen(t) }.help("Mit Farbe, Größe und Spitze dieses Strichs weiterzeichnen") }
          if t.kind == .file { fileBar(t) }
          if t.kind == .text {
            Button(m.selected.first?.formula == true ? "Formel bearbeiten" : "Text bearbeiten") {
              m.write(at: t.box.origin, old: t)
            }.buttonStyle(
              .borderedProminent)
          }
          if t.kind == .table {
            Button("Tabelle bearbeiten") { m.table(t) }.buttonStyle(.borderedProminent)
          }
        }
        if !m.selected.contains(where: { $0.kind == .frame }) {
          icon("rotate.left", "90° nach links") { m.rotateSelection(-90) }
          icon("rotate.right", "90° nach rechts") { m.rotateSelection(90) }
          if m.selected.count == 1 {
            Menu("Strecken") {
              Button("Breite ändern …") { m.askStretch(wide: true) }
              Button("Höhe ändern …") { m.askStretch(wide: false) }
              Button("Breiter") { m.stretch(wide: true, by: 1.1) }
              Button("Schmaler") { m.stretch(wide: true, by: 1 / 1.1) }
              Button("Höher") { m.stretch(wide: false, by: 1.1) }
              Button("Flacher") { m.stretch(wide: false, by: 1 / 1.1) }
            }
          }
          Menu("Transformieren") {
            Button("Um Winkel drehen …") {
              m.prompt("Drehung in Grad · relativ", "45") { s in
                if let d = Double(s.replacingOccurrences(of: ",", with: ".")) {
                  m.rotateSelection(d)
                }
              }
            }
            Button("Horizontal spiegeln") { m.flip(true) }
            Button("Vertikal spiegeln") { m.flip(false) }
            Button("Größe und Drehung zurücksetzen") {
              m.changeSelected {
                $0.angle = nil
                $0.sx = nil
                $0.sy = nil
              }
            }
          }
        }
        icon("plus.square.on.square", "Duplizieren") { m.duplicate() }
        icon("lock", "Auswahl sperren") {
          m.changeSelected { $0.locked = true }
          m.selection = []
        }
        if !m.privacy {
          icon("eye.slash", "Privat ein/aus") { m.changeSelected { if !$0.isTape { $0.hidden.toggle() } } }
        }
        Menu("Anordnen") {
          Button("Nach vorne") {
            let ids = m.selection
            m.edit { s in
              s.items =
                s.items.filter { !ids.contains($0.id) } + s.items.filter { ids.contains($0.id) }
            }
          }
          Button("Nach hinten") {
            let ids = m.selection
            m.edit { s in
              s.items =
                s.items.filter { $0.kind == .pdf && !$0.media }
                + s.items.filter { ids.contains($0.id) }
                + s.items.filter { !ids.contains($0.id) && ($0.kind != .pdf || $0.media) }
            }
          }
          Button("Aktuellen Stift anwenden") {
            let style = m.ink
            m.changeSelected { t in
              if t.isStroke || [.arrow, .line, .rect, .oval].contains(t.kind) && !t.isTape {
                t.ink = style
                if t.kind == .marker { t.ink.width *= 5 }
              }
            }
          }
          Button("Nur Glättung anwenden") {
            let style = m.ink
            m.changeSelected { t in
              if t.isStroke {
                t.ink.enabled = style.enabled
                t.ink.smooth = style.smooth
              }
            }
          }
        }
        icon("trash", "Löschen") { m.delete() }.foregroundStyle(.red)
        Text("Ecke · Größe   Seite · Strecken   Kreis · Drehen").font(.bar(.caption1, barScale)).foregroundStyle(
          .secondary)
      }.fixedSize().padding(.horizontal, 14 * barScale).frame(height: target(46))
    }.frame(height: target(46)).barSized(barScale)
  }
  // For new tape, and for the chosen one.
  var tapeColor: some View {
    PaletteButton(
      title: "Farbe des Klebebands",
      hex: Binding(
        get: { m.selected.first(where: \.isTape)?.fill ?? Tape.color },
        set: { hex in
          Tape.color = hex
          m.objectWillChange.send()
          if m.selected.contains(where: \.isTape) {
            m.changeSelected { if $0.isTape { ($0.fill, $0.ink.color) = (hex, hex) } }
          }
        }))
  }
  var tapeBar: some View {
    oneLine {
      Button("Alle aufdecken") { m.peel(true) }.disabled(m.tapes.isEmpty)
      Button("Alle zudecken") { m.peel(false) }.disabled(m.tapes.isEmpty)
      tapeColor
      Text("Ziehen klebt ab, Antippen deckt auf und wieder zu").font(.bar(.caption1, barScale)).foregroundStyle(.secondary).lineLimit(1)
    }
  }
  var eraserBar: some View {
    oneLine {
      Picker("Radieren", selection: $m.eraseMode) {
        ForEach(["Teilstück", "Alles", "Handschrift", "Textmarker", "Formen"], id: \.self) { s in
          Text(s).tag(s)
        }
      }.pickerStyle(.segmented).fixedSize()
      if m.eraseMode == "Teilstück" {
        Picker("Größe", selection: $m.eraserSize) {
          ForEach(Board.eraserSizes, id: \.self) { Text($0).tag($0) }
        }.pickerStyle(.segmented).fixedSize()
      }
      Toggle("Nur aktive Ebene", isOn: $m.eraseActive).fixedSize().help("Radiert nur auf „\(m.layer)“")
      if !m.privacy {
        Menu("Nach Typ entfernen") {
          ForEach(Board.types.keys.sorted(), id: \.self) { s in
            Menu(s) {
              Button("Auf dieser Seite") { m.clearType(s, book: false) }
              Button("Im ganzen Heft") { m.clearType(s, book: true) }
            }
          }
        }.fixedSize()
      }
    }
  }
  private func oneLine<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 12 * barScale, content: content).fixedSize().padding(.horizontal, 15 * barScale).frame(height: target(46))
    }.frame(height: target(46)).barSized(barScale)
  }
}
