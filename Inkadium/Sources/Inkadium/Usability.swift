import SwiftUI

struct SheetPreview: View {
  let page: Sheet
  let folder: URL
  @State private var picture: NSImage?
  @State private var refresh = UUID()
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 5).fill(.white)
      if let picture {
        Image(nsImage: picture).resizable().scaledToFit().padding(2)
      } else {
        Image(systemName: page.paper == .free ? "infinity" : "doc.text").foregroundStyle(teal)
      }
    }.frame(width: 92, height: 100).overlay(
      RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.22))
    )
    .onChange(of: page, initial: true) { _, _ in refresh = UUID() }
    .task(id: refresh) {
      // Full pages take a while to draw. Do not repeat that after every single stroke.
      do { try await Task.sleep(nanoseconds: picture == nil ? 260_000_000 : 900_000_000) } catch {
        return
      }
      guard !Task.isCancelled else { return }
      let (page, folder) = (page, folder)
      let result = await Task.detached(priority: .utility) { Paint(folder).miniature(page) }.value
      if !Task.isCancelled { picture = result }
    }
  }
}
extension Paint {
  func miniature(_ sheet: Sheet) -> NSImage? {
    let objects = sheet.items.filter { sheet.visible($0) && !$0.hidden && $0.kind != .frame }

    let b =
      sheet.paper == .free && !sheet.extent.isNull
      ? sheet.extent.insetBy(dx: -10, dy: -10) : CGRect(origin: .zero, size: sheet.paper.size)
    let size = CGSize(width: 230, height: 250)
    let z = min(size.width / max(1, b.width), size.height / max(1, b.height))
    guard
      let c = CGContext(
        data: nil, width: 230, height: 250, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    c.translateBy(x: size.width / 2, y: size.height / 2)
    c.scaleBy(x: z, y: -z)
    c.translateBy(x: -b.midX, y: -b.midY)
    c.clip(to: b)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    paper(sheet.grid, b, z, sheet.tint)
    stack(objects, sheet.layers, c, b, margin: 0) { draw($0) }
    return c.makeImage().map { NSImage(cgImage: $0, size: size) }
  }
}
extension Sheet {
  func matches(_ q: String, place: String = "") -> Bool {
    if q.isEmpty { return true }
    if [place, name, tags ?? "", pdfText ?? ""].contains(where: {
      $0.localizedCaseInsensitiveContains(q)
    }) {
      return true
    }
    return items.contains { $0.value.localizedCaseInsensitiveContains(q) }
  }
  func snippet(_ q: String) -> String {
    if !q.isEmpty {
      for source in [tags ?? "", pdfText ?? ""] + items.map({ $0.value }) {
        if let hit = source.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) {
          let begin =
            source.index(hit.lowerBound, offsetBy: -9, limitedBy: source.startIndex)
            ?? source.startIndex
          return (begin == source.startIndex ? "" : "…")
            + source[begin...].prefix(55).replacingOccurrences(of: "\n", with: " ")
        }
      }
    }
    return paper.rawValue
  }
}
extension Desk {
  func pageLine(_ page: Sheet, filter: String, number: Int, children: Int = 0) -> some View {
    let active = m.page.id == page.id
    return HStack(spacing: 5) {
      // No button: buttons swallow the mouse and the row could not be dragged.
      HStack(spacing: 8) {
          if children > 0 {
            let open = !m.collapsed.contains(page.id.uuidString)
            Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption2.bold())
              .foregroundStyle(.secondary).frame(width: foldWidth, height: 28).contentShape(Rectangle())
              .onTapGesture { m.fold(page.id) }
              .accessibilityLabel(open ? "Unterseiten einklappen" : "Unterseiten ausklappen")
              .accessibilityAddTraits(.isButton).accessibilityAction { m.fold(page.id) }
          }
          if previews { SheetPreview(page: page, folder: m.assets) }
          VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
              Text(String(format: "%02d", number)).font(.caption.monospacedDigit().bold())
                .foregroundStyle(active ? teal : Color.secondary)
              Text(page.name).font(.callout.weight(.semibold)).lineLimit(previews ? 3 : 2).help(page.name)
              if school.news.contains(page.id) { NewDot() }
            }
            if !filter.isEmpty {
              Text(page.snippet(filter)).font(.caption).lineLimit(2).foregroundStyle(.secondary)
            } else if stars {
              Text(m.outline.path(page.node)).font(.caption).lineLimit(1).foregroundStyle(.secondary)
            }
            if active, page.untitled, page.course == nil, !m.readOnly { TitleHint(m: m, page: page) }
          }
          Spacer(minLength: 1)
      }.contentShape(Rectangle()).onTapGesture { choose(page) }
        .accessibilityElement(children: children > 0 ? .contain : .combine)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { choose(page) }
    }.padding(.horizontal, 7).padding(.vertical, 4).frame(minHeight: 30).background(
      active ? teal.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 9)
    )
    .overlay(alignment: .leading) {
      if active { Capsule().fill(teal).frame(width: 3).padding(.vertical, 9) }
    }
    .draggable(page.id.uuidString)
    .modifier(PageDrop(nests: page.course == nil) { drop([$0], on: page, into: $1) })
    .contextMenu { pageMenu(page) }
    .swipeMenu { pageMenu(page) }
  }
  @ViewBuilder func pageMenu(_ page: Sheet) -> some View {
    Button("Umbenennen") {
      m.finishInline()
      m.naming = .rename(page.id)
    }
    Button(page.star == true ? "Favorit entfernen" : "Favorit") {
      if let i = m.lib.pages.firstIndex(where: { $0.id == page.id }) {
        m.finishInline()
        m.checkpoint()
        m.lib.pages[i].star = page.star != true
        m.changed()
      }
    }
    if m.canShift(page, -1) {
      Button("Eine Seite nach oben") {
        activate(page)
        m.movePage(-1)
      }
    }
    if m.canShift(page, 1) {
      Button("Eine Seite nach unten") {
        activate(page)
        m.movePage(1)
      }
    }
    Button("Duplizieren") {
      var s = page
      s.id = UUID()
      s.assignment = nil
      s.course = nil
      for i in s.items.indices { s.items[i].locked = s.items[i].locked && s.items[i].kind != .pen }
      s.name += " Kopie"
      m.add(s)
    }
    if page.course == nil {
      Button("Neue Unterseite") { m.newPage(under: page) }
      if let above = m.pageAbove(page) {
        Button("Zur Unterseite von „\(above.name)“ machen") { m.nest(page.id, under: above.id) }
      }
      if let parent = m.parentPage(page) {
        Button("Eine Ebene höher") { m.nest(page.id, under: m.parentPage(parent)?.id) }
      }
    }
    if page.course?.tag.area != "student" && page.course?.tag.staff != false {
      Button("Verteilen …") { share(page.id) }
      Button("Mit Code zeigen …") { share(page.id, code: true) }
    }
    Button("Verschieben nach …") { m.pick = .move(page.id) }.disabled(
      page.course.map { !$0.tag.writable || $0.tag.fixed } ?? false)
    Button("Link kopieren") { m.copyLink(page.id) }
    Button("Seite löschen", role: .destructive) {
      activate(page)
      m.removePage()
    }.disabled(m.lib.pages.count < 2 || page.course.map { !$0.tag.writable || $0.tag.fixed } ?? false)
  }
  var foldWidth: CGFloat {
    #if os(macOS)
      return 20
    #else
      return 28
    #endif
  }
  func choose(_ s: Sheet) {
    m.tapped = s.id
    activate(s)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if m.tapped == s.id { m.tapped = nil } }
    m.canvas?.window?.makeFirstResponder(m.canvas)
  }
  func activate(_ s: Sheet) {
    if let i = m.lib.pages.firstIndex(where: { $0.id == s.id }) { m.go(i) }
  }
  var chemistry: some View {
    Menu {
      ForEach(Chemistry.allCases, id: \.self) { kind in
        Button(kind.rawValue) { m.addChemistry(kind) }
      }
    } label: {
      Label("Chemie", systemImage: "atom")
    }.fixedSize().help("Strukturformeln und Bindungen")
  }
  var focusTools: some View {
    HStack(spacing: 3 * barScale) {
      ForEach(
        [Tool.select, .lasso, .pen, .marker, .erase, .text, .hexagon, .hand, .laser], id: \.self
      ) { t in
        icon(t.icon, t.rawValue) { m.chooseTool(t) }.background(
          m.tool == t ? teal.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 7))
      }
      Divider().frame(height: 18)
      ForEach(["101820", "0033A0", "DA291C", "00843D", "FEDD00"], id: \.self) { hex in
        Button {
          m.ink.color = hex
          if ![Tool.pen, .marker, .felt].contains(m.tool) { m.chooseTool(.pen) }
        } label: {
          Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: 17 * barScale, height: 17 * barScale).padding(3 * barScale)
            .overlay(Circle().stroke(m.ink.color == hex ? Color.primary : .clear))
        }.buttonStyle(.plain).accessibilityLabel(Palette.name(hex))
      }
      icon("arrow.uturn.backward", "Rückgängig") { m.undo() }.disabled(m.past.isEmpty)
      icon("arrow.uturn.forward", "Wiederholen") { m.undo(true) }.disabled(m.future.isEmpty)
      Spacer()
      if m.annotated != nil { Button("Beschriftung beenden") { m.endMarks() } }
      chemistry
      screenButton
      icon("rectangle.compress.vertical", "Fokus beenden") { m.toggleFocus() }
    }.padding(.horizontal, 14 * barScale).frame(height: target(46)).font(.bar(.body, barScale)).environment(\.barScale, barScale)
  }
}

// Below the name of the open page while it has none of its own. Nothing is renamed without the tap.
struct TitleHint: View {
  @ObservedObject var m: Board
  let page: Sheet
  @State private var guess: String?
  var body: some View {
    Group {
      if let guess {
        Button {
          m.renamePage(guess, of: page.id)
        } label: {
          Label(guess, systemImage: "wand.and.stars").font(.caption).lineLimit(2)
            .multilineTextAlignment(.leading).foregroundStyle(teal)
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Als Titel übernehmen").accessibilityLabel("Titel übernehmen: " + guess)
      } else {
        Color.clear.frame(height: 0)
      }
    }.task(id: page) {
      // Not while somebody is still writing.
      do { try await Task.sleep(nanoseconds: 1_500_000_000) } catch { return }
      let (page, assets) = (page, m.assets)
      let result = await Task.detached(priority: .utility) { page.titleGuess(assets) }.value
      if !Task.isCancelled { guess = result }
    }
  }
}
