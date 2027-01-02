import SwiftUI

// The layout "macOS": the window of a current Apple app. Toolbar and sidebar come from the system,
// so they follow its look by themselves (Liquid Glass from macOS 26 on). The tools float on glass.
extension Desk {
  var macLayout: some View {
    NavigationSplitView(
      columnVisibility: Binding(
        get: { macSide ? .all : .detailOnly },
        set: { now in
          // The system also reports the columns it has just been told about.
          if (now != .detailOnly) != macSide { showMacSide(!macSide) }
        })
    ) {
      (choosingBook ? AnyView(bookDirectory) : AnyView(side)).navigationSplitViewColumnWidth(min: 222, ideal: previews ? 270 : 240, max: 380)
        .toolbar(removing: m.privacy ? .sidebarToggle : nil)
    } detail: {
      HStack(spacing: 0) {
        VStack(spacing: 0) {
          tabStrip
          if !m.privacy && !m.focusMode { CourseBar(m: m, school: school).barSized(barScale) }
          AnyView(compactCanvas).overlay(alignment: .bottom) { toolOverlay }
            .overlay(alignment: toolEdge == "rechts" ? .trailing : .leading) {
              if sideTools { toolStrip(.vertical).modifier(Glass(radius: 24)).arrangeable(self, .tools).padding(10)
                // The button that ends the focus mode sits in the corner above.
                .padding(.top, m.focusMode && toolEdge == "rechts" ? 52 : 0) }
            }
        }
        if m.studio && !m.focusMode {
          Divider()
          BrushStudio(m: m)
        }
        referencePane
      }
      #if os(macOS)
        .background(Color(nsColor: .underPageBackgroundColor))
      #else
        .background(Color(uiColor: .secondarySystemBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(m.focusMode ? .hidden : .visible, for: .navigationBar)
      #endif
      .toolbar { macToolbar }
    }
    #if os(macOS)
      // The system toolbar cannot be scaled, it only knows a compact form.
      .onChange(of: barScale < BarSize.scale(100, mouse: true), initial: true) { _, small in
        DispatchQueue.main.async { m.canvas?.window?.toolbarStyle = small ? .unifiedCompact : .automatic }
      }
    #endif
    #if os(macOS)
    .navigationTitle(macTitle)
    .modifier(NoTitle())
    .toolbar(m.focusMode ? .hidden : .automatic, for: .windowToolbar)
    #else
      .navigationSplitViewStyle(.balanced)
    #endif
    .background {
      Button("Seiten ein- oder ausklappen") { showMacSide(!macSide) }.keyboardShortcut("s", modifiers: [.control, .command])
        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
    }
  }
  // For the Window menu. Before macOS 15 it cannot be taken out of the toolbar, and the class need not read it.
  #if os(macOS)
  var macTitle: String {
    if #available(macOS 15, *), !m.privacy { return m.page.name }
    return ""
  }
  #endif
  func showMacSide(_ on: Bool) {
    guard !m.privacy, !m.focusMode else { return }
    m.studio = false
    choosingBook = false
    m.showSide = on
  }
  var macSide: Bool {
    !m.privacy && !m.focusMode && !m.studio && (m.showSide || choosingBook)
  }
  @ToolbarContentBuilder var macToolbar: some ToolbarContent {
    #if os(macOS)
    ToolbarItem(placement: .navigation) { if !m.privacy { placePicker } }
    // Without a title nothing else pushes the buttons to the edge.
    ToolbarItem(placement: .principal) { Spacer() }
    #else
    ToolbarItem(placement: .topBarLeading) {
      if !m.privacy { placePicker.frame(width: narrow || (tight && macSide) || (macSide && teacherHere) ? 165 : tight || teacherHere || tasksHere ? 360 : 520) }
    }
    #endif
    // Three groups, as many capsules as before in the usual order.
    ToolbarItemGroup(placement: .primaryAction) {
      if m.privacy { Button("Ansicht beenden") { togglePrivacy() } }
      ForEach(macTopIDs.prefix(1), id: \.self) { macTopItem($0) }
    }
    ToolbarItemGroup(placement: .primaryAction) { ForEach(macTopIDs.dropFirst().prefix(1), id: \.self) { macTopItem($0) } }
    ToolbarItemGroup(placement: .primaryAction) { ForEach(macTopIDs.dropFirst(2), id: \.self) { macTopItem($0) } }
  }
  var macTopIDs: [String] { personal.shown(.top, design) }
  @ViewBuilder func macTopItem(_ id: String) -> some View {
    switch id {
    case "undo" where !m.privacy && !narrow:
      Button { m.performUndo(false) } label: { Label("Rückgängig", systemImage: "arrow.uturn.backward") }
        .disabled(m.past.isEmpty && !m.editingInline).help("Rückgängig")
      Button { m.performUndo(true) } label: { Label("Wiederholen", systemImage: "arrow.uturn.forward") }
        .disabled(m.future.isEmpty && !m.editingInline).help("Wiederholen")
    case "course": courseButtons
    case "search" where !m.privacy:
      Button {
        m.finishInline()
        jump = true
      } label: { Label("Suche", systemImage: "magnifyingglass") }
        .keyboardShortcut("k", modifiers: [.command, .shift]).help("Seiten und Befehle finden · ⇧⌘K")
    case "overview":
      Button {
        m.finishInline()
        pop = .overview
      } label: { Label("Übersicht", systemImage: "square.grid.2x2") }
        .help("Übersicht").popover(isPresented: popped(.overview)) { compactOverview }
    case "view":
      Button { pop = .view } label: { Label("Ansicht", systemImage: "rectangle.inset.filled") }
        .help("Ansicht")
        .popover(isPresented: Binding(get: { pop == .view || pop == .layers }, set: { if !$0 { pop = nil } })) {
          if pop == .layers { LayerPanel(m: m).presentationCompactAdaptation(.popover) }
          else { viewPanel }
        }
    case "more":
      Menu { moreItems } label: { Label("Mehr", systemImage: "ellipsis") }
        .menuIndicator(.hidden).help("Weitere Funktionen")
    default: EmptyView()
    }
  }
  var mac: Bool { design == "macOS" }
  var sideTools: Bool { mac && !collapsedTools && ["links", "rechts"].contains(toolEdge) }
}

private struct NoTitle: ViewModifier {
  // The toolbar names notebook, section and page already.
  func body(content: Content) -> some View {
    #if os(macOS)
      if #available(macOS 15, *) { content.toolbar(removing: .title) } else { content }
    #else
      content
    #endif
  }
}
// Floating controls. The system glass also follows "Transparenz reduzieren" and "Kontrast erhöhen".
struct Glass: ViewModifier {
  var radius: CGFloat = 16
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    if #available(macOS 26, iOS 26, *) {
      content.clipShape(shape).glassEffect(.regular, in: shape)
    } else {
      content.clipShape(shape).background(.regularMaterial, in: shape)
        .overlay(shape.stroke(.separator, lineWidth: 0.5)).shadow(color: .black.opacity(0.18), radius: 8, y: 2)
    }
  }
}
