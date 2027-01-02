import SwiftUI

// The "Kompakt" layout: one slim bar on top, the tools along one edge, everything else in menus
// and popovers. Nothing that comes and goes may change the size of the canvas.

let compactBar = Color(nsColor: .dynamic(light: "F3F5F7", dark: "30343F"))

enum CompactPop: Equatable { case pen, erase, text, tape, view, overview, tabs, layers }

extension Desk {
  var collapsedTools: Bool { personal.options.hide && m.focusMode && !toolsVisible }
  var compactLayout: some View {
    VStack(spacing: 0) {
      if !m.focusMode { compactTop }
      if !collapsedTools && toolEdge == "oben" { compactTools(.horizontal) }
      HStack(spacing: 0) {
        if !collapsedTools && toolEdge == "links" { compactTools(.vertical) }
        if compactSide && sidePinned && !narrow { side.frame(width: previews ? 270 : 222) }
        VStack(spacing: 0) {
          // The course bar is the one bar that may take room from the sheet.
          if !m.privacy && !m.focusMode { CourseBar(m: m, school: school).barSized(barScale) }
          compactCanvas
        }
        if !collapsedTools && toolEdge == "rechts" { compactTools(.vertical) }
      }
      if !collapsedTools && toolEdge == "unten" { compactTools(.horizontal) }
    }
    .overlay(alignment: .bottom) { toolOverlay }
    .onGeometryChange(for: CGFloat.self) {
      $0.safeAreaInsets.top
    } action: {
      topInset = $0
    }
    .background(compactBar.ignoresSafeArea())
    // The sheet reaches the lower edge of the screen and keeps its size under the keyboard.
    .ignoresSafeArea(toolEdge == "unten" ? .keyboard : .all, edges: .bottom)
    .onAppear {
      if !UserDefaults.standard.bool(forKey: "NWKompaktStart") {
        m.showSide = false
        UserDefaults.standard.set(true, forKey: "NWKompaktStart")
      }
    }
    #if !os(macOS)
      .onReceive(
        NotificationCenter.default.publisher(
          for: UIResponder.keyboardWillChangeFrameNotification)
      ) { note in
        guard let canvas = m.canvas, let window = canvas.window,
          let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        else { return }
        let keys = canvas.convert(end, from: window.screen.coordinateSpace)
        canvas.coveredBottom = max(0, canvas.bounds.maxY - keys.minY)
        DispatchQueue.main.async { m.exposeEditor() }
      }
    #endif
  }
  @ViewBuilder var toolOverlay: some View {
    if collapsedTools {
      icon("pencil.tip", "Werkzeuge einblenden") { toolsVisible = true }.background(.regularMaterial, in: Circle())
        .padding(.bottom, mac ? 10 : 0)
    } else if toolEdge == "schwebend" {
      GeometryReader { geo in
        let w = min(540, geo.size.width * 0.85)
        let bar = HStack {
          Image(systemName: "arrow.up.and.down.and.arrow.left.and.right").foregroundStyle(mac ? Color.secondary : .white).padding(10 * barScale).font(.bar(.body, barScale))
            .gesture(DragGesture(coordinateSpace: .named("palette")).onChanged { drag in
              floatPosition = CGSize(width: drag.location.x + w/2 - 20, height: drag.location.y)
            })
            // The same without dragging.
            .contextMenu {
              Button("Nach oben") { floatPosition = CGSize(width: geo.size.width / 2, height: 44) }
              Button("Nach unten") { floatPosition = .zero }
              Button("Nach links") { floatPosition = CGSize(width: w / 2, height: geo.size.height / 2) }
              Button("Nach rechts") { floatPosition = CGSize(width: geo.size.width - w / 2, height: geo.size.height / 2) }
            }
            .accessibilityLabel("Werkzeugleiste verschieben").help("Ziehen oder Rechtsklick")
          if mac { toolStrip(.horizontal).frame(maxWidth: .infinity).arrangeable(self, .tools) } else { compactTools(.horizontal) }
        }.frame(width: w)
        Group {
          if mac { bar.modifier(Glass(radius: 26)) } else { bar.background(band, in: Capsule()).clipShape(Capsule()).shadow(radius: 5) }
        }
          .position(x: min(geo.size.width-w/2, max(w/2, floatPosition == .zero ? geo.size.width/2 : floatPosition.width)),
                    y: min(geo.size.height-44, max(44, floatPosition == .zero ? geo.size.height-100 : floatPosition.height)))
      }.coordinateSpace(name: "palette")
    } else if mac && toolEdge == "unten" {
      toolStrip(.horizontal).modifier(Glass(radius: 24)).arrangeable(self, .tools).padding(10)
    }
  }
  var compactSide: Bool {
    !m.privacy && !m.focusMode && !m.studio && m.showSide && !choosingBook
  }

  var compactCanvas: some View {
    Surface(board: m).takesFiles(m).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
      .overlay { TextBarLayer(m: m, state: m.textBar).barSized(barScale) }
      .overlay(alignment: .bottom) { undoNotice.padding(.bottom, narrow ? 52 : mac && toolEdge == "unten" ? target(44) + 14 : 0) }
      .overlay(alignment: toolEdge == "rechts" && !aqua ? .bottomLeading : .bottomTrailing) {
        compactHUD.padding(.bottom, mac && toolEdge == "unten" ? target(44) + 14 : 0)
      }
      .overlay(alignment: .top) { compactPanels }
      .overlay(alignment: .topTrailing) {
        if m.focusMode && !aqua {
          icon("rectangle.compress.vertical", "Fokus beenden") { m.toggleFocus() }
            .background(.regularMaterial, in: Circle()).padding(8)
        }
      }
      .overlay(alignment: .trailing) {
        if m.studio && !m.focusMode && !mac {
          BrushStudio(m: m).compositingGroup().shadow(color: .black.opacity(0.25), radius: 12, x: -4)
        }
      }
      .overlay(alignment: .leading) { compactFloatingSide }
  }

  var floating: Bool {
    !aqua && !mac && !m.privacy && !m.focusMode && !m.studio
      && (choosingBook || (m.showSide && (!sidePinned || narrow)))
  }
  @ViewBuilder var compactFloatingSide: some View {
    if floating {
      VStack(spacing: 0) {
        if choosingBook {
          bookDirectory
        } else {
          side
          if !narrow {
            Button {
              sidePinned = true
            } label: {
              Label("Spalte anheften", systemImage: "pin").frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(teal)
          }
        }
      }.frame(width: 290).background(Color(nsColor: .windowBackgroundColor))
        .compositingGroup().shadow(color: .black.opacity(0.25), radius: 12, x: 4)
    }
  }

  // MARK: Top bar

  var compactTop: some View {
    HStack(spacing: 4 * barScale) {
      if m.privacy {
        Spacer()
        Button("Ansicht beenden") { togglePrivacy() }.frame(minHeight: target(44))
      }
      ForEach(personal.shown(.top, design), id: \.self) { compactTopItem($0) }
    }.padding(.horizontal, 6 * barScale).frame(height: target(44)).environment(\.barScale, barScale)
      #if !os(macOS)
        // A tall status bar has room below its text. Without this an 11 inch iPad stays under 88 %.
        // Not on the Mac: the title bar would cover the row.
        .padding(.top, -min(8, max(0, topInset - 24)))
      #endif
      .background(compactBar.ignoresSafeArea(edges: .top))
      .arrangeable(self, .top)
      // The shortcut stays when the button is hidden.
      .background {
        if !m.privacy && !personal.shown(.top, design).contains("pages") {
          Button("Seiten ein- oder ausklappen") { togglePages() }.keyboardShortcut("s", modifiers: [.control, .command])
            .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
      }
  }
  @ViewBuilder func compactTopItem(_ id: String) -> some View {
    switch id {
    case "pages" where !m.privacy:
      named("sidebar.left", "Spalte", "Seiten ein- oder ausklappen") {
        m.studio = false
        togglePages()
      }.keyboardShortcut("s", modifiers: [.control, .command])
    case "place" where !m.privacy: placePicker
    case "search" where !m.privacy:
      named("magnifyingglass", "Suche", "Suche") {
        m.finishInline()
        jump = true
      }.keyboardShortcut("k", modifiers: [.command, .shift])
    case "undo" where !m.privacy && !narrow: compactUndo
    case "course": courseButtons
    case "overview":
      named("square.grid.2x2", "Übersicht", "Übersicht") {
        m.finishInline()
        pop = .overview
      }.popover(isPresented: popped(.overview)) { compactOverview }
    case "view":
      named("rectangle.inset.filled", "Ansicht", "Ansicht") { pop = .view }
        .popover(isPresented: popped(.view)) { viewPanel }
        .background { layersAnchor }
    case "more": compactMore
    default: EmptyView()
    }
  }
  var viewPanel: some View {
    fitted { compactView }.sizable("view", 340)
  }

  // Next to the search. Where the top bar is missing or tight, with the tools.
  @ViewBuilder var compactUndo: some View {
    icon("arrow.uturn.backward", "Rückgängig") { m.performUndo(false) }.disabled(
      m.past.isEmpty && !m.editingInline)
    icon("arrow.uturn.forward", "Wiederholen") { m.performUndo(true) }.disabled(
      m.future.isEmpty && !m.editingInline)
  }

  var compactTabs: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(m.tabs, id: \.self) { id in
        if let i = m.lib.pages.firstIndex(where: { $0.id == id }) {
          HStack {
            Button {
              pop = nil
              m.go(i)
            } label: {
              Text(m.lib.pages[i].name).lineLimit(1).bold(i == m.current)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            icon("xmark", "Tab schließen") { m.tabs.removeAll { $0 == id } }
          }.draggable("tab:" + id.uuidString).dropDestination(for: String.self) { values, _ in return tabDrop(id, values) }
        }
      }
      row(
        m.tabs.contains(m.page.id) ? "Seite lösen" : "Seite als Tab anheften",
        m.tabs.contains(m.page.id) ? "pin.slash" : "pin"
      ) { m.pin() }
    }.padding(12).sizable("tabs", 300, widthOnly: true).presentationCompactAdaptation(.popover)
  }

  // Thumbnails draw everything, so private objects are taken out first in the class view.
  func classCopy(_ page: Sheet) -> Sheet {
    var page = page
    if m.privacy { page.items.removeAll { $0.hidden } }
    return page
  }

  var compactOverview: some View {
    let ids = m.treePages(m.page.book)
    return VStack(spacing: 8) {
      HStack {
        Text(m.privacy ? "Übersicht" : m.bookTitle(m.page.book)).font(.headline).lineLimit(1)
        Spacer()
        Button {
          pop = nil
          m.newPage()
        } label: {
          Label("Neue Seite", systemImage: "plus").frame(minHeight: 44)
        }
      }
      ScrollViewReader { proxy in
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
            ForEach(Array(ids.enumerated()), id: \.element) { number, i in
              let page = m.lib.pages[i]
              Button {
                pop = nil
                m.go(i)
              } label: {
                VStack(spacing: 3) {
                  SheetPreview(page: classCopy(page), folder: m.assets).overlay(
                    RoundedRectangle(cornerRadius: 5).stroke(
                      i == m.current ? teal : .clear, lineWidth: 3))
                  Text(m.privacy ? "\(number + 1)" : "\(number + 1) · " + page.name).font(.caption)
                    .lineLimit(1)
                }.contentShape(Rectangle())
              }.buttonStyle(.plain).id(i)
                .accessibilityLabel("Seite \(number + 1)")
            }
          }.padding(4)
        }.onAppear { proxy.show(m.current) }
      }
    }.padding(14).sizable("overview", 440, 500, least: CGSize(width: 300, height: 300)).presentationCompactAdaptation(.popover)
  }

  var compactMore: some View {
    Menu {
      moreItems
    } label: {
      namedLabel("ellipsis.circle", "Mehr")
    }.menuOrder(.fixed).menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      .help("Weitere Funktionen").accessibilityLabel("Mehr")
  }
  @ViewBuilder var moreItems: some View {
      if !m.privacy {
        if personal.options.courses { Button {
          m.finishInline()
          courses = true
        } label: {
          Label("Kurse", systemImage: "person.2")
        } }
        Button {
          m.finishInline()
          syncing = true
        } label: {
          Label("Synchronisation …", systemImage: "arrow.triangle.2.circlepath")
        }
        Button {
          openAccount()
        } label: {
          Label("Konto …", systemImage: "person.crop.circle")
        }
      }
      Menu {
        exportItems
      } label: {
        Label("Exportieren", systemImage: "square.and.arrow.up")
      }
      Button {
        m.backup()
      } label: {
        Label("Alle Notizbücher sichern …", systemImage: "externaldrive")
      }
      Button {
        m.importBackup()
      } label: {
        Label("Sicherung laden …", systemImage: "arrow.down.doc")
      }
      Divider()
      Menu {
        templateItems
      } label: {
        Label("Vorlagen", systemImage: "doc.on.doc")
      }
      if !m.privacy {
        Menu {
          versionItems
        } label: {
          Label("Versionen", systemImage: "clock.arrow.circlepath")
        }
        Button {
          archive = true
        } label: {
          Label("Archiv …", systemImage: "archivebox")
        }
      }
      if personal.options.cards { Button {
        m.study = true
      } label: {
        Label("Lernkarten", systemImage: "rectangle.stack")
      } }
      Divider()
      Button {
        m.prompt("Schlagwörter", m.page.tags ?? "") { str in m.edit { $0.tags = str } }
      } label: {
        Label("Tags", systemImage: "tag")
      }
      Button {
        m.edit { $0.star = !($0.star ?? false) }
      } label: {
        Label(
          m.page.star == true ? "Favorit entfernen" : "Favorit",
          systemImage: m.page.star == true ? "star.fill" : "star")
      }
      Button {
        m.readAloud()
      } label: {
        Label("Vorlesen", systemImage: "speaker.wave.2")
      }
      if !m.privacy {
        Button {
          m.recognize()
        } label: {
          Label(m.scanning ? "Erkenne …" : "Text erkennen", systemImage: "text.viewfinder")
        }.disabled(m.scanning)
      }
      Button {
        m.record()
      } label: {
        Label(
          m.recording ? "Aufnahme stoppen" : "Aufnahme",
          systemImage: m.recording ? "stop.circle.fill" : "mic")
      }
      Divider()
      Button(role: .destructive) {
        m.removePage()
      } label: {
        Label("Seite löschen", systemImage: "trash")
      }.disabled(
        m.lib.pages.count < 2 || m.page.course.map { !$0.tag.writable || $0.tag.fixed } ?? false)
  }

  // MARK: Tools

  func compactTools(_ axis: Axis) -> some View {
    let extent = target(44) + (personal.options.bar.labels ? 28 * barScale : 4)
    return toolStrip(axis)
      .frame(maxWidth: axis == .horizontal ? .infinity : nil, maxHeight: axis == .vertical ? .infinity : nil, alignment: axis == .vertical ? .top : .center)
      .frame(width: axis == .vertical ? extent : nil, height: axis == .horizontal ? extent : nil)
      .background(band.ignoresSafeArea(edges: toolEdge == "unten" ? .bottom : []))
      .arrangeable(self, .tools)
  }
  func toolStrip(_ axis: Axis) -> some View {
    let layout =
      axis == .vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 2 * barScale))
    let tools = layout {
      personalTools
      if m.focusMode || m.privacy || narrow { compactUndo.foregroundStyle(onGround ? Color.primary : .white) }
    }.padding(2 * barScale)
    // Centred while there is room, otherwise it scrolls.
    return ViewThatFits(in: axis == .vertical ? .vertical : .horizontal) {
      tools
      ScrollView(axis == .vertical ? .vertical : .horizontal, showsIndicators: false) { tools }
    }.environment(\.barScale, barScale)
  }
  // No coloured row behind the tools.
  var onGround: Bool { aqua || mac }
  // Tapping the active tool opens its settings.
  @ViewBuilder func compactTool(_ t: Tool, _ settings: CompactPop? = nil, also: [Tool] = [])
    -> some View
  {
    let active = m.tool == t || also.contains(m.tool)
    let button = Button {
      if active, let settings {
        compactAnchor = t
        pop = settings
      } else {
        m.chooseTool(t)
      }
    } label: {
      VStack(spacing: 0) {
        toolFace(t.icon, active, art: art(t))
        if personal.options.bar.labels { Text(t.rawValue).font(.bar(.caption2, barScale)).foregroundStyle(onGround ? Color.primary : .white).lineLimit(1).minimumScaleFactor(0.6).frame(width: 60 * barScale) }
      }
    }.buttonStyle(.plain).help(t.rawValue).accessibilityLabel(t.rawValue)
      .accessibilityAddTraits(active ? .isSelected : [])
    if let settings {
      button.popover(
        isPresented: Binding(
          get: { pop == settings && compactAnchor == t }, set: { if !$0 { pop = nil } }),
        arrowEdge: popEdge
      ) {
        fitted {
          switch settings {
          case .erase: eraserSettings
          case .text: textSettings
          case .tape: tapeSettings
          default: compactPen
          }
        }.modifier(PenWindow(on: settings == .pen))
      }
    } else {
      button
    }
  }
  var popEdge: Edge {
    if aqua { return .top }
    switch toolEdge {
    case "rechts": return .trailing
    case "oben": return .top
    case "unten": return .bottom
    default: return .leading
    }
  }
  // On the coloured row the chosen tool is a white tile, elsewhere a coloured one.
  func toolFace(_ symbol: String, _ active: Bool, art: PenArt? = nil, onBand: Bool = true) -> some View {
    let n = target(44), row = onBand && !onGround
    return Group {
      if var art {
        let _ = (art.solid = active && row)
        art
      } else {
        Image(systemName: symbol).font(.system(size: 18 * barScale, weight: .medium))
      }
    }.frame(width: n, height: n)
      .foregroundStyle(row ? (active ? Color(nsColor: NSColor(hex: "16323A")) : .white) : (active && !mac ? .white : .primary))
      .background(
        active ? (row ? .white : accent.opacity(mac ? 0.2 : 1)) : .clear,
        in: RoundedRectangle(cornerRadius: mac ? n / 2 : 10).inset(by: row ? 3 : mac ? 1 : 0)
      ).contentShape(Rectangle())
  }
  func toolMenu<Content: View>(
    _ title: String, _ symbol: String, _ active: Bool, @ViewBuilder _ content: () -> Content
  ) -> some View {
    Menu {
      content()
    } label: {
      toolFace(symbol, active)
    }.menuOrder(.fixed).menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
      .frame(width: target(44), height: target(44)).help(title).accessibilityLabel(title)
  }
  @ViewBuilder var placedShapes: some View {
    menuRow("Raute", "diamond") { m.polygon("Raute") }
    menuRow("Parallelogramm", "skew") { m.polygon("Parallelogramm") }
    menuRow("Koordinatensystem", "chart.xyaxis.line") { m.axes() }
  }
  var shapeMenu: some View {
    let shapes = [Tool.line, .arrow, .rect, .oval, .triangle, .square, .pentagon, .hexagon]
    return toolMenu(
      "Formen", shapes.contains(m.tool) ? m.tool.icon : "square.on.circle", shapes.contains(m.tool)
    ) {
      Toggle("Auch ohne Stillhalten erkennen", isOn: $m.autoShapes)
      Divider()
      ForEach(shapes, id: \.self) { t in
        Button {
          m.chooseTool(t)
        } label: {
          Label(t.rawValue, systemImage: t.icon)
        }
      }
      placedShapes
    }
  }
  var insertMenu: some View {
    toolMenu("Einfügen", "plus.circle", [.space, .frame].contains(m.tool)) {
      menuRow("Seite", "doc.badge.plus") { m.newPage() }
      menuRow("Bild …", "photo") { m.choose(.image) }
      menuRow("PDF als Objekt oder Seiten …", "doc.richtext") { m.choose(.pdf) }
      menuRow("Datei …", "paperclip") { m.attach() }
      menuRow("Audio …", "waveform") { m.choose(.audio) }
      menuRow(m.recording ? "Aufnahme stoppen" : "Aufnahme", "mic") { m.record() }
      menuRow("Link / YouTube …", "link") { m.link() }
      menuRow("Zwischenablage", "doc.on.clipboard") { m.paste() }
      Divider()
      Menu {
        ForEach(Board.noteColors, id: \.1) { name, hex in Button(name) { m.stickyNote(hex) } }
      } label: {
        Label("Haftnotiz", systemImage: "note.text")
      }
      menuRow("Tabelle", "tablecells") { m.table() }
      menuRow("Formel", "function") { m.formula() }
      chemistry
      menuRow("Datum", "calendar") {
        m.textItem(Date.now.formatted(date: .long, time: .omitted))
      }
      menuRow("Zeit", "clock") { m.textItem(Date.now.formatted()) }
      Menu {
        ForEach(["⭐️", "💡", "✅", "❓", "⚠️", "🧪", "🔬", "🧬", "📝"], id: \.self) { s in
          Button(s) { m.textItem(s, 48) }
        }
        Divider()
        stickerItems
      } label: {
        Label("Sticker", systemImage: "face.smiling")
      }
      menuRow("Schnellnotiz", "bolt") {
        m.add(m.headed(Sheet(book: "Schnellnotizen", name: Date.now.formatted())))
        m.tool = .text
      }
      Divider()
      menuRow("Klebeband", Tool.tape.icon) { m.chooseTool(.tape) }
      menuRow("Platz einfügen", Tool.space.icon) { m.chooseTool(.space) }
      menuRow("Druckrahmen", "printer") { m.chooseTool(.frame) }
    }
  }
  func menuRow(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Label(title, systemImage: symbol) }
  }

  // MARK: Popover contents

  // Takes its natural height and scrolls only if the screen is too small for that.
  func fitted<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    let inner = content()
    return ViewThatFits(in: .vertical) {
      inner
      ScrollView { inner }
    }.presentationCompactAdaptation(.popover).unscaled()
  }
  func row(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  var compactPen: some View {
    VStack(alignment: .leading, spacing: 0) {
      presetStrip.padding(.top, 20).padding(.horizontal, 7)
      penSettings
      VStack(alignment: .leading, spacing: 0) {
        Divider()
        Menu {
          Button("Aktuellen Stift speichern …") {
            pop = nil
            m.prompt("Stiftname") { s in
              m.checkpoint()
              m.lib.presets[s] = m.savedPen
              m.changed()
            }
          }
          ForEach(m.lib.presets.keys.sorted(), id: \.self) { s in
            Button(s) { if let ink = m.lib.presets[s] { m.usePen(ink) } }
          }
        } label: {
          Label("Gespeicherte Stifte", systemImage: "star").frame(minHeight: 44)
        }.tint(.primary)
        row("Filzstift", Tool.felt.icon) {
          pop = nil
          m.chooseTool(.felt)
        }
        row("Pinselstudio", "paintbrush.pointed.fill") {
          pop = nil
          m.toggleStudio()
        }
      }.padding([.horizontal, .bottom], 20)
    }
  }
  var eraserSettings: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(["Teilstück", "Alles", "Handschrift", "Textmarker", "Formen"], id: \.self) { s in
        row(s, m.eraseMode == s ? "checkmark.circle.fill" : "circle") { m.eraseMode = s }
        if s == "Teilstück" && m.eraseMode == s {
        Picker("Größe", selection: $m.eraserSize) {
            ForEach(Board.eraserSizes, id: \.self) { Text($0).tag($0) }
          }.pickerStyle(.segmented).labelsHidden().padding(.bottom, 8)
        }
      }
      Divider()
      Toggle("Nur aktive Ebene", isOn: $m.eraseActive).frame(minHeight: 44)
      if !m.privacy {
        Divider()
        Menu {
          ForEach(Board.types.keys.sorted(), id: \.self) { s in
            Menu(s) {
              Button("Auf dieser Seite") { m.clearType(s, book: false) }
              Button("Im ganzen Heft") { m.clearType(s, book: true) }
            }
          }
        } label: {
          Label("Nach Typ entfernen", systemImage: "trash").frame(minHeight: 44)
        }.tint(.primary)
      }
    }.padding(16).frame(width: 250)
  }
  var textSettings: some View {
    VStack(alignment: .leading, spacing: 10) {
      Menu {
        ForEach(
          ["System", "Helvetica Neue", "Georgia", "Avenir Next", "Menlo", "Chalkboard SE"],
          id: \.self
        ) { f in Button(f) { m.face = f } }
      } label: {
        Label("Schrift · " + m.face, systemImage: "textformat").frame(minHeight: 44)
      }.tint(.primary)
      Stepper("\(Int(m.fontSize)) pt", value: $m.fontSize, in: 8...100)
      HStack {
        Toggle(isOn: $m.bold) { Image(systemName: "bold").frame(width: 30, height: 30) }
          .accessibilityLabel("Fett")
        Toggle(isOn: $m.italic) { Image(systemName: "italic").frame(width: 30, height: 30) }
          .accessibilityLabel("Kursiv")
        Toggle(isOn: $m.underline) { Image(systemName: "underline").frame(width: 30, height: 30) }
          .accessibilityLabel("Unterstrichen")
      }.toggleStyle(.button)
      Divider()
      ForEach(
        [("Aufzählung", "list.bullet", "• "), ("Nummerierung", "list.number", "1. "),
          ("Aufgaben", "checklist", "☐ ")], id: \.0
      ) { title, symbol, prefix in
        row(title, symbol) {
          pop = nil
          m.write(at: m.middle, prefix: prefix)
        }
      }
    }.padding(16).frame(width: 260)
  }
  var tapeSettings: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Ziehen klebt ab, Antippen deckt auf und wieder zu.").font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      row("Alle aufdecken", "eye") { m.peel(true) }.disabled(m.tapes.isEmpty)
      row("Alle zudecken", "eye.slash") { m.peel(false) }.disabled(m.tapes.isEmpty)
      HStack {
        Text("Farbe")
        Spacer()
        tapeColor.frame(width: 44, height: 44)
      }
    }.padding(16).frame(width: 260)
  }
  func wide(_ title: String) -> some View {
    Text(title).lineLimit(1).fixedSize().frame(maxWidth: .infinity, minHeight: 30)
  }
  var compactView: some View {
    VStack(alignment: .leading, spacing: 8) {
      // These leave the popover. It has to be gone before something else can appear.
      row(m.privacy ? "Ansicht beenden" : "Präsentationsmodus", "eye") { leave { togglePrivacy() } }
      row(m.focusMode ? "Fokus beenden" : "Fokus", "rectangle.expand.vertical") {
        leave { m.toggleFocus() }
      }
      #if os(macOS)
        row(fullScreen ? "Vollbild beenden" : "Vollbild", "arrow.up.left.and.arrow.down.right") {
          leave { toggleWindow() }
        }
      #endif
      row("Präsentieren", "display") { leave { m.present() } }
      row("Timer", "timer") { leave { timerAsked = true } }
      row("Vorlesen", "speaker.wave.2") { leave { m.readAloud() } }
      row("Bereich vorlesen", "rectangle.dashed") { leave { m.pickReadingArea() } }
      row("Ganze Seite vorlesen", "doc.plaintext") { leave { m.readPage() } }
      Divider()
      Picker(
        "Papier",
        selection: Binding(
          get: { m.page.paper },
          set: { m.setPaper($0) })
      ) { ForEach(Paper.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
        .labelsHidden()
      Toggle("Endlospapier", isOn: Binding(get: { m.page.paper == .free }, set: { m.setEndless($0) }))
        .frame(minHeight: 44)
      if m.page.paper != .free {
        VStack(alignment: .leading) {
          Text(m.page.count == 1 ? "1 Blatt" : "\(m.page.count) Blätter")
          HStack { sheetItems }.buttonStyle(.bordered)
        }
      }
      Picker(
        "Raster",
        selection: Binding(get: { m.page.grid }, set: { g in m.edit { $0.grid = g } })
      ) { ForEach(Grid.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
        .labelsHidden()
      HStack {
        Text("Blattfarbe")
        Spacer()
        PaletteButton(
          title: "Blattfarbe",
          hex: Binding(get: { m.page.tint ?? "FFFFFF" }, set: { c in m.edit { $0.tint = c } })
        ).frame(width: 44, height: 44)
      }
      HStack {
        Button { m.fit() } label: { wide("Alles zeigen") }
        Button { m.fitWidth() } label: { wide("Breite") }
        Menu {
          ForEach([25, 50, 75, 100, 125, 150, 200, 400], id: \.self) { pct in
            Button("\(pct) %") { m.zoom(Double(pct) / 100 / m.scale) }
          }
        } label: {
          wide("Zoom")
        }
      }.buttonStyle(.bordered)
      Divider()
      if !m.privacy {
        Toggle("Einrasten", isOn: $m.snap)
        VStack(alignment: .leading, spacing: 0) {
          Text("Neue Seiten").font(.caption).foregroundStyle(.secondary)
          HStack { NewPagePickers(m: m).labelsHidden() }.frame(minHeight: 44)
        }
        Toggle("Überschrift mit Datum auf neuen Seiten", isOn: $m.headings)
          .fixedSize(horizontal: false, vertical: true)
        if !mac { Toggle("Seitenspalte anheften", isOn: $sidePinned) }
      }
      #if !os(macOS)
        Toggle("Mit dem Finger zeichnen", isOn: $fingerDraws)
      #endif
      if !m.privacy {
        row("Ebenen · " + m.layer, "square.3.layers.3d") {
          if mac { pop = .layers } else { leave { pop = .layers } }
        }.disabled(m.editingInline)
      }
      BarSizeSlider(old: personal.options.bar.size)
      row("Leisten und Darstellung …", "slider.horizontal.3") { leave { openSpace("Anpassen") } }
    }.padding(16)
  }
  // Opened from "Ansicht", at the same button.
  var layersAnchor: some View {
    Color.clear.popover(isPresented: popped(.layers)) { LayerPanel(m: m).presentationCompactAdaptation(.popover) }
  }
  func leave(_ action: @escaping () -> Void) {
    pop = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: action)
  }
  func popped(_ value: CompactPop) -> Binding<Bool> {
    Binding(get: { pop == value }, set: { if !$0 && pop == value { pop = nil } })
  }

  // MARK: Floating

  var compactHUD: some View {
    let ids = m.treePages(m.page.book)
    let number = (ids.firstIndex(of: m.current) ?? 0) + 1
    return VStack(alignment: toolEdge == "rechts" ? .leading : .trailing, spacing: 6) {
      if let player = m.player {
        HStack {
          icon(player.isPlaying ? "pause.fill" : "play.fill", player.isPlaying ? "Pause" : "Wiedergabe") {
            if player.isPlaying {
              player.pause()
              m.playing = nil
            } else {
              player.play()
              m.playing =
                m.page.items.first {
                  $0.kind == .audio && $0.asset == player.url?.lastPathComponent
                }?.id
            }
          }
          AudioControls(m: m, player: player)
          Toggle("Verlauf", isOn: $m.replay).toggleStyle(.button)
          icon("stop.fill", "Audio beenden") { m.stop() }
        }.chip()
      }
      // The clock stays outside what may scroll: it keeps its running time when the row is swapped.
      let row = HStack(spacing: 2 * barScale) {
        if m.recording {
          Button("● Aufnahme stoppen") { m.finishRecording() }.foregroundStyle(.red).frame(
            minHeight: target(44)
          ).padding(.horizontal, 8 * barScale)
        }
        if m.copying { ProgressView().controlSize(.small).help("Bibliothek wird kopiert") }
        audienceButtons.frame(minHeight: target(44))
        if let job = m.page.assignment {
          Text(job.body).lineLimit(1).help(job.body).frame(maxWidth: 170)
        }
        if m.privacy { curtainButton }
        ForEach(personal.shown(.foot, design), id: \.self) { footItem($0, number, ids.count) }
      }
      HStack(spacing: 2 * barScale) {
        LessonClock(ask: $timerAsked)
        ViewThatFits(in: .horizontal) {
          row
          ScrollView(.horizontal, showsIndicators: false) { row }.fixedSize(horizontal: false, vertical: true)
        }
      }.chip().arrangeable(self, .foot)
    // The corner of an iPad window carries the system's resize handle.
    }.font(.bar(.callout, barScale)).padding(.vertical, 14 * barScale).padding(.horizontal, mac ? 22 * barScale : max(22, 22 * barScale))
      .environment(\.barScale, barScale)
  }

  @ViewBuilder func footItem(_ id: String, _ number: Int, _ count: Int) -> some View {
    switch id {
    case "save" where !m.privacy: saveIndicator(compact: true)
    case "home" where !m.privacy: icon("house", "Startseite und Einstellungen") { openSpace("Start") }
    case "note" where !m.privacy: icon("square.and.pencil", "Schnellnotiz im aktuellen Abschnitt") { m.newPage(.free) }
    case "help": GuideButton(topic: guideTopic)
    case "sync": syncLight
    case "center": icon("dot.viewfinder", "Ansicht zentrieren") { m.standardView() }
    case "zoom": ZoomTap(m: m, level: m.zoomLevel)
    case "pager":
      HStack(spacing: 2 * barScale) {
        icon("chevron.left", "Vorige Seite") { m.neighbor(-1) }.disabled(number <= 1)
        Text("\(number) / \(count)").monospacedDigit().fixedSize()
        icon("chevron.right", "Nächste Seite") { m.neighbor(1) }.disabled(number >= count)
      }
    default: EmptyView()
    }
  }

  // Bars that appear only when needed. They float, so the sheet does not move.
  var compactPanels: some View {
    VStack(spacing: 6) {
      if mac && toolEdge == "oben" && !collapsedTools { toolStrip(.horizontal).modifier(Glass(radius: 24)).arrangeable(self, .tools) }
      ReadingBar(reading: m.reading)
      if let draft = m.equation { FormulaBar(draft, board: m).id(draft.id).panel() }
      if let editor = m.editor { EditBox(editor) { m.editor = nil }.id(editor.id).panel() }
      if let pending = m.incoming.first {
        pdfBar(pending).padding(.horizontal, 16).padding(.vertical, 8).panel()
      }
      if let word = m.writing {
        ScrollView(.horizontal, showsIndicators: false) { WordTools(session: word).fixedSize() }
          .fixedSize(horizontal: false, vertical: true).frame(minHeight: editorHeight).panel()
      } else if let grid = m.spreadsheet {
        ScrollView(.horizontal, showsIndicators: false) { GridTools(s: grid).fixedSize().barSized(barScale) }
          .fixedSize(horizontal: false, vertical: true).frame(minHeight: (editorHeight + 5) * min(barScale, 1)).panel()
      } else {
        if let item = m.annotated {
          HStack {
            mediaBar(item)
          }.padding(.horizontal, 12 * barScale).frame(height: target(46)).barSized(barScale).panel()
        }
        if !m.selection.isEmpty && m.tool == .select { selectionBar.panel() }
        if showsPenBar { penBarView.panel().arrangeable(self, .pen).modifier(FadeWhileInking(state: m.inking)) }
      }
    }.padding(8).padding(.leading, floating ? 290 : 0)
      .padding(toolEdge == "rechts" ? .trailing : .leading, sideTools ? target(44) + 12 : 0).padding(.trailing, m.focusMode && !aqua ? 52 : 0)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: { height in
        // Edited text must not end up behind these bars.
        m.canvas?.coveredTop = height > 16 ? height : 0
        DispatchQueue.main.async { m.exposeEditor() }
      }
  }
}

extension View {
  // Right click or long press on a bar leads to "Leisten anpassen".
  func arrangeable(_ desk: Desk, _ bar: BarKind) -> some View {
    contentShape(Rectangle()).contextMenu {
      if !desk.m.privacy {
        Button {
          desk.m.finishInline()
          desk.arranging = bar
        } label: {
          Label("Leisten anpassen …", systemImage: "slider.horizontal.3")
        }
      }
    }
  }
  fileprivate func panel() -> some View { modifier(Panel()) }
  fileprivate func chip() -> some View {
    modifier(Chip())
  }
}
// Only the pen popover is worth enlarging, the other tool menus are small.
private struct PenWindow: ViewModifier {
  let on: Bool
  func body(content: Content) -> some View {
    if on { content.sizable("pen", 340) } else { content }
  }
}
private struct Panel: ViewModifier {
  @AppStorage("NWDesign") private var design = "Kompakt"
  func body(content: Content) -> some View {
    if design == "macOS" {
      content.modifier(Glass())
    } else {
      content.background(compactBar, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12)).shadow(color: .black.opacity(0.25), radius: 8)
    }
  }
}
private struct Chip: ViewModifier {
  @AppStorage("NWDesign") private var design = "Kompakt"
  @Environment(\.accessibilityReduceTransparency) private var solid
  func body(content: Content) -> some View {
    if design == "macOS" {
      content.padding(.horizontal, 8).modifier(Glass(radius: 22))
    } else {
      content.padding(.horizontal, 4).background(
        solid ? AnyShapeStyle(compactBar) : AnyShapeStyle(.regularMaterial.opacity(0.85)), in: RoundedRectangle(cornerRadius: 12))
    }
  }
}

// Tap shows 100 %, a long press shows everything.
struct ZoomTap: View {
  let m: Board
  @ObservedObject var level: ZoomLevel
  @Environment(\.barScale) private var scale
  var body: some View {
    Text("\(level.percent) %").monospacedDigit().frame(minWidth: 56 * scale, minHeight: BarSize.target(44, scale))
      .contentShape(Rectangle())
      .onTapGesture { m.zoom(1 / m.scale) }
      .onLongPressGesture { m.fit() }
      .help("Tippen: 100 % · Halten: Alles zeigen")
      .accessibilityAddTraits(.isButton).accessibilityAction { m.zoom(1 / m.scale) }
      .accessibilityAction(named: "Alles zeigen") { m.fit() }
  }
}
