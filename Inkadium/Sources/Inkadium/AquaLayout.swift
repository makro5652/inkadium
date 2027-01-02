import SwiftUI

// "Aqua Modern" and "Aqua Klassik": one bar with the tabs, one row of tools, then only the sheet.
// Tools that come and go float above it, as in "Kompakt". Books and pages always stand beside the sheet.
extension Desk {
  var aqua: Bool { design.hasPrefix("Aqua") }
  var aquaLayout: some View {
    VStack(spacing: 0) {
      if m.focusMode {
        focusTools
      } else {
        aquaTop.environment(\.narrow, slim)
        tabStrip.background(AquaChrome())
        if !rowHidden {
          Divider()
          aquaRow
        }
      }
      Divider()
      HStack(spacing: 0) {
        if aquaSide {
          // A narrow window keeps this room for the sheet. The bar above has a button for the books.
          if !narrow { bookRail }
          if choosingBook {
            bookDirectory.frame(width: 256)
          } else {
            side.frame(width: previews ? 270 : 222)
          }
          Divider()
        }
        VStack(spacing: 0) {
          if !m.privacy && !m.focusMode { CourseBar(m: m, school: school).barSized(barScale) }
          compactCanvas
        }
      }
    }
  }
  // The books belong to the column of pages. Both leave together.
  var aquaSide: Bool {
    !m.privacy && !m.focusMode && !fullScreen && !m.studio && (m.showSide || choosingBook)
  }

  var aquaTop: some View {
    let row = HStack(spacing: slim ? 0 : 4 * barScale) {
      ForEach(personal.shown(.top, design), id: \.self) { aquaTopItem($0) }
    }.padding(.horizontal, 8 * barScale).font(.bar(.body, barScale))
    return ViewThatFits(in: .horizontal) {
      row
      ScrollView(.horizontal, showsIndicators: false) { row.fixedSize() }
    }.frame(height: target(44)).background(AquaChrome()).arrangeable(self, .top).environment(\.barScale, barScale)
      .background {
        if !m.privacy && !personal.shown(.top, design).contains("pages") {
          Button("Seiten ein- oder ausklappen") { togglePages() }.keyboardShortcut("s", modifiers: [.control, .command])
            .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
      }
  }
  @ViewBuilder func aquaTopItem(_ id: String) -> some View {
    switch id {
    case "pages" where !m.privacy && !fullScreen:
      icon("sidebar.left", "Seiten ein- oder ausklappen") {
        m.studio = false
        togglePages()
      }.keyboardShortcut("s", modifiers: [.control, .command])
    case "books" where !m.privacy && !fullScreen:
      Button {
        m.studio = false
        choosingBook = false
        showBooks()
      } label: {
        AquaGlyph(name: "notebook", size: 26 * barScale).frame(width: target(40), height: target(44))
          .contentShape(Rectangle())
      }.buttonStyle(.plain).help("Alle Hefte").accessibilityLabel("Alle Hefte")
    case "title" where !m.privacy:
      Button {
        rename()
      } label: {
        VStack(alignment: .leading, spacing: 0) {
          let path = m.outline.path(m.page.node)
          if !path.isEmpty { Text(path).font(.bar(.caption2, barScale)).foregroundStyle(.secondary) }
          Text(m.page.name).font(.bar(.callout, barScale, .bold))
        }.lineLimit(1).truncationMode(.tail)
          .frame(minWidth: 60 * barScale, maxWidth: 230 * barScale, alignment: .leading)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).padding(.trailing, 6).help(m.page.name + " · umbenennen")
    case "ribbon":
      ribbonTabs
      Spacer(minLength: 4)
      if m.recording {
        Button { m.finishRecording() } label: {
          Label("Aufnahme stoppen", systemImage: "stop.circle.fill").labelStyle(.iconOnly)
            .frame(width: target(44), height: target(44)).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.red).help("Aufnahme stoppen")
      }
    case "course": courseButtons
    case "undo":
      icon("arrow.uturn.backward", "Rückgängig") { m.performUndo(false) }
        .disabled(m.past.isEmpty && !m.editingInline)
      icon("arrow.uturn.forward", "Wiederholen") { m.performUndo(true) }
        .disabled(m.future.isEmpty && !m.editingInline)
    case "search" where !m.privacy:
      icon("magnifyingglass", "Seiten und Befehle finden · ⇧⌘K") {
        m.finishInline()
        jump = true
      }.keyboardShortcut("k", modifiers: [.command, .shift])
    case "present" where !m.privacy:
      icon("person.2.crop.square.stack", "Präsentationsmodus") { togglePrivacy() }
    case "more":
      if m.privacy { Button("Ansicht beenden") { togglePrivacy() }.fixedSize() }
      compactMore
    default: EmptyView()
    }
  }

  // One row for the chosen tab. A second click on the tab hides it.
  var aquaRow: some View {
    let height = m.ribbon == "Zeichnen" ? target(44) + (personal.options.bar.labels ? 19 * barScale : 2) : target(46)
    return ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: (m.ribbon == "Zeichnen" ? 2 : 13) * barScale) {
        switch m.ribbon {
        case "Start": startTools
        case "Einfügen": insertTools
        case "Ansicht":
          viewTools
          designMenu
          if !m.privacy {
            tile(m.tabs.contains(m.page.id) ? "pin.fill" : "pin", "Anheften") { m.pin() }
            layersMenu.disabled(m.editingInline)
          }
        default: aquaTools
        }
      }.fixedSize().padding(.horizontal, 12 * barScale).frame(height: height).font(.bar(.body, barScale))
    }.frame(height: height).background(Color(nsColor: .controlBackgroundColor)).arrangeable(self, .tools).environment(\.barScale, barScale)
  }
  @ViewBuilder var aquaTools: some View {
    personalTools
    Divider().frame(height: 22 * barScale).padding(.horizontal, 6 * barScale)
    WidthSlider(width: $m.ink.width).frame(width: 100 * barScale).controlSize(barScale < 0.9 ? .small : .regular)
    Text(String(format: "%.1f pt", m.ink.width)).font(.bar(.callout, barScale)).monospacedDigit()
      .frame(width: 54 * barScale, alignment: .trailing)
    Divider().frame(height: 22 * barScale).padding(.horizontal, 6 * barScale)
    presetStrip
    icon("paintbrush.pointed.fill", "Pinselstudio · ⇧B") { m.toggleStudio() }
  }
}
