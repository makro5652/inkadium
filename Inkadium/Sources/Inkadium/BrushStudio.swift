import SwiftUI
import UniformTypeIdentifiers

final class BrushSampleView: NSView {
  override var isFlipped: Bool { true }
  var ink = Ink() { didSet { if oldValue != ink { needsDisplay = true } } }
  override func draw(_ dirtyRect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    var sample = ink
    sample.width = min(bounds.height * 0.48, sample.width)
    let pad = sample.width * 0.65 + 3
    let span = max(1, bounds.width - 2 * pad)
    var item = Item(kind: .pen, ink: sample)
    for i in 0...64 {
      let t = CGFloat(i) / 64
      item.points.append(
        .init(x: pad + t * span, y: bounds.midY + sin(t * 6.28) * bounds.height * 0.19))
    }
    c.saveGState()
    BrushGeometry(item).draw(c, bounds.size)
    c.restoreGState()
  }
}
struct BrushSample: NSViewRepresentable {
  var ink: Ink
  func makeNSView(context: Context) -> BrushSampleView { BrushSampleView() }
  func updateNSView(_ view: BrushSampleView, context: Context) { view.ink = ink }
}
// Equal steps change the width by equal ratios. Fine pens would otherwise share a few pixels.
struct WidthSlider: View {
  @Binding var width: Double
  var body: some View {
    Slider(
      value: Binding(get: { log(min(96, max(0.5, width))) }, set: { width = exp($0) }),
      in: log(0.5)...log(96)
    ).accessibilityLabel("Strichbreite").accessibilityValue(String(format: "%.1f pt", width))
  }
}
struct BrushStudio: View {
  @ObservedObject var m: Board
  @State private var edit = false
  @State private var name = ""
  @State private var flash = ""
  @State private var search = ""
  @State private var shown = BrushStudio.everything
  @State private var renaming: String?
  @State private var newName = ""
  // Brush ids, one per line. They belong to the device, not to the library.
  @AppStorage("NWPinselFavoriten") private var favourites = ""
  @AppStorage("NWPinselZuletzt") private var recent = ""
  private static let everything = "Alle Pinsel"
  private static let own = "Eigene", liked = "Favoriten", lately = "Zuletzt benutzt"
  private static let fileType = UTType(filenameExtension: "inkpinsel", conformingTo: .data) ?? .data
  struct Entry: Identifiable {
    var id: String, title: String, style: Ink
    var own: Bool { id.hasPrefix("eigen:") }
  }
  private var mine: [Entry] {
    m.lib.presets.filter { $0.value.tip != nil }.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
      .map { Entry(id: "eigen:" + $0.key, title: $0.key, style: $0.value) }
  }
  private static let library: [(BrushGroup, [Entry])] = BrushGroup.allCases.map { group in
    (group, StudioBrush.all.filter { $0.group == group }.map { brush in
      var style = brush.style
      style.color = style.tip == .glow ? "7754CF" : "184E66"
      return Entry(id: brush.id, title: brush.title, style: style)
    })
  }
  private var sections: [(title: String, entries: [Entry])] {
    let groups = Self.library.map { (title: $0.0.rawValue, entries: $0.1) } + [(title: Self.own, entries: mine)]
    let known = Dictionary(groups.flatMap(\.entries).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    func pick(_ list: String) -> [Entry] { list.split(separator: "\n").compactMap { known[String($0)] } }
    let word = search.trimmingCharacters(in: .whitespacesAndNewlines)
    if !word.isEmpty {
      return groups.map { group in
        (group.title, group.entries.filter { group.title.localizedStandardContains(word) || $0.title.localizedStandardContains(word) })
      }.filter { !$0.entries.isEmpty }
    }
    let personal = [(title: Self.lately, entries: pick(recent)), (title: Self.liked, entries: pick(favourites))]
    if shown == Self.everything {
      return (personal.map { ($0.title, Array($0.entries.prefix($0.title == Self.lately ? 4 : 99))) } + groups)
        .filter { !$0.entries.isEmpty || $0.title == Self.own }
    }
    return (personal + groups).filter { $0.title == shown }
  }
  private func choose(_ entry: Entry) {
    if entry.own {
      m.usePen(entry.style)
    } else if let brush = StudioBrush.all.first(where: { $0.id == entry.id }) {
      m.activateStudio(brush.style)
    }
    recent = ([entry.id] + recent.split(separator: "\n").map(String.init).filter { $0 != entry.id }).prefix(8)
      .joined(separator: "\n")
  }
  private func isFavourite(_ id: String) -> Bool { favourites.split(separator: "\n").contains { $0 == id } }
  private func toggleFavourite(_ id: String) {
    var list = favourites.split(separator: "\n").map(String.init)
    if isFavourite(id) { list.removeAll { $0 == id } } else { list.append(id) }
    favourites = list.joined(separator: "\n")
  }
  // Keeps favourites and recent brushes in step with a renamed or deleted brush.
  private func replace(_ key: String, by new: String?) {
    func swap(_ list: String) -> String {
      list.split(separator: "\n").compactMap { $0 == "eigen:" + key ? new.map { "eigen:" + $0 } : String($0) }
        .joined(separator: "\n")
    }
    favourites = swap(favourites)
    recent = swap(recent)
  }
  private func rename(_ key: String, to text: String) {
    let new = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !new.isEmpty, new != key, let ink = m.lib.presets[key] else { return }
    guard m.lib.presets[new] == nil else {
      m.error = "Der Name „\(new)“ ist schon vergeben."
      return
    }
    m.checkpoint()
    m.lib.presets.removeValue(forKey: key)
    m.lib.presets[new] = ink
    m.changed()
    replace(key, by: new)
  }
  private func delete(_ key: String) {
    m.checkpoint()
    m.lib.presets.removeValue(forKey: key)
    m.changed()
    replace(key, by: nil)
  }
  private func export(_ entry: Entry) {
    let file = entry.title.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
    m.saveFile(file + ".inkpinsel", type: Self.fileType) {
      try BrushFile.data(entry.title, entry.style).write(to: $0, options: .atomic)
    }
  }
  private func importBrushes() {
    m.pickFiles([Self.fileType], multiple: true) { urls in
      var problems = [String]()
      var files = [BrushFile]()
      for url in urls {
        do { files.append(try BrushFile.read(url)) } catch {
          problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
        }
      }
      if !files.isEmpty {
        m.checkpoint()
        for file in files {
          flash = m.lib.freePreset(file.name)
          m.lib.presets[flash] = file.ink
        }
        m.changed()
        search = ""
        shown = Self.own
      }
      if !problems.isEmpty { m.error = problems.joined(separator: "\n") }
    }
  }
  @ViewBuilder private func actions(_ entry: Entry) -> some View {
    Button(isFavourite(entry.id) ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") { toggleFavourite(entry.id) }
    if entry.own {
      Button("Umbenennen …") {
        newName = entry.title
        renaming = entry.title
      }
      Button("Exportieren …") { export(entry) }
      Button("Pinsel löschen", role: .destructive) { delete(entry.title) }
    }
  }
  private func cell(_ entry: Entry, _ selected: Bool) -> some View {
    Button {
      choose(entry)
    } label: {
      VStack(spacing: 2) {
        BrushSample(ink: entry.style).frame(height: 36)
        Text(entry.title).font(.caption.weight(.medium)).lineLimit(1).foregroundStyle(
          Color(nsColor: NSColor(hex: entry.style.color == "FFFFFF" ? "FFFFFF" : "213743")))
      }.padding(5).background(
        entry.style.color == "FFFFFF" ? Color.gray : Color.white, in: RoundedRectangle(cornerRadius: 8)
      ).overlay(
        RoundedRectangle(cornerRadius: 8).stroke(
          selected ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: selected ? 2 : 1)
      ).overlay(alignment: .topLeading) {
        if isFavourite(entry.id) {
          Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.orange).padding(5)
        }
      }.padding(2)
    }.buttonStyle(.plain).contextMenu { actions(entry) }
      .accessibilityLabel(entry.title + (isFavourite(entry.id) ? ", Favorit" : ""))
      .accessibilityAddTraits(selected ? .isSelected : [])
      .accessibilityAction(named: isFavourite(entry.id) ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") {
        toggleFavourite(entry.id)
      }
      .overlay(alignment: .topTrailing) {
        if entry.own {
          Menu {
            actions(entry)
          } label: {
            Image(systemName: "ellipsis.circle").foregroundStyle(Color(nsColor: NSColor(hex: "213743")))
              .frame(width: 30, height: 30).contentShape(Rectangle())
          }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Aktionen für " + entry.title)
        }
      }
  }
  private var bookshelf: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        TextField("Pinsel suchen", text: $search).textFieldStyle(.roundedBorder)
        Picker("Gruppe", selection: $shown) {
          ForEach([Self.everything, Self.lately, Self.liked], id: \.self) { Text($0) }
          Divider()
          ForEach(BrushGroup.allCases.map(\.rawValue) + [Self.own], id: \.self) { Text($0) }
        }.pickerStyle(.menu).labelsHidden().frame(width: 124).disabled(!search.isEmpty)
      }
      if !flash.isEmpty && m.lib.presets[flash] != nil {
        Label(flash + " gespeichert", systemImage: "checkmark.circle.fill").font(.caption)
      }
      let list = sections
      let selected = StudioBrush.of(m.ink)?.id
      if list.isEmpty { Text("Kein Pinsel gefunden.").font(.callout).foregroundStyle(.secondary).padding(.vertical) }
      ForEach(list, id: \.title) { section in
        HStack {
          Text(section.title).font(.caption.bold()).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
          Spacer()
          if section.title == Self.own {
            Button("Importieren …") { importBrushes() }.font(.caption).buttonStyle(.plain).foregroundStyle(teal)
              .frame(minHeight: 28).contentShape(Rectangle())
          }
        }
        if section.entries.isEmpty {
          Text(
            section.title == Self.own
              ? "Unter Einstellungen kannst du deinen Pinsel speichern."
              : section.title == Self.liked
                ? "Markiere einen Pinsel mit dem Stern neben seinem Namen." : "Noch kein Pinsel benutzt."
          ).font(.callout).foregroundStyle(.secondary)
        }
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
          ForEach(section.entries) { entry in
            cell(entry, entry.own ? entry.style == m.savedPen : entry.id == selected)
          }
        }
      }
    }
  }
  private func parameter(_ key: WritableKeyPath<Ink, Double?>, _ fallback: Double) -> Binding<
    Double
  > {
    Binding(get: { m.ink[keyPath: key] ?? fallback }, set: { m.ink[keyPath: key] = $0 })
  }
  // Nil means off. Pages without these values stay readable for older apps.
  private func jitter(_ key: WritableKeyPath<Ink, Double?>) -> Binding<Double> {
    Binding(get: { m.ink[keyPath: key] ?? 0 }, set: { m.ink[keyPath: key] = $0 < 0.005 ? nil : $0 })
  }
  private func slider(
    _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ percent: Bool = true
  ) -> some View {
    VStack(spacing: 2) {
      HStack {
        Text(title)
        Spacer()
        Text(
          percent
            ? String(format: "%.0f %%", 100 * value.wrappedValue)
            : String(format: "%.1f pt", value.wrappedValue)
        ).monospacedDigit().foregroundStyle(.secondary)
      }.font(.callout)
      Slider(value: value, in: range).controlSize(.small).accessibilityLabel(title)
    }
  }
  var body: some View {
    VStack(spacing: 6) {
      HStack {
        Image(systemName: "paintbrush.pointed.fill")
        Text("Pinselstudio").font(.headline)
        Spacer()
        Button {
          m.studio = false
        } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 17)).frame(
            width: 44, height: 44
          ).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
          .help("Pinselstudio schließen · esc")
          .accessibilityLabel("Pinselstudio schließen")
      }
      HStack(spacing: 6) {
        ForEach([Tool.pen, .pipette, .bucket, .warp, .erase], id: \.self) { tool in
          Button {
            if tool == .pen && m.ink.tip == nil {
              m.activateStudio(.nib)
            } else {
              m.chooseTool(tool)
            }
          } label: {
            Image(systemName: tool == .pen ? "paintbrush.pointed" : tool.icon).font(
              .system(size: 16)
            ).frame(maxWidth: .infinity, minHeight: 44)
              .foregroundStyle(m.tool == tool ? Color.white : Color.primary)
              .background(
                m.tool == tool
                  ? Color(nsColor: NSColor(hex: "007984")) : Color.secondary.opacity(0.09),
                in: RoundedRectangle(cornerRadius: 7))
          }.buttonStyle(.plain).accessibilityLabel(tool == .pen ? "Pinsel" : tool.rawValue)
            .accessibilityAddTraits(m.tool == tool ? .isSelected : []).help(
              tool == .pen ? "Pinsel" : tool.rawValue)
        }
      }
      if m.tool == .warp {
        slider("Verformen · Radius", $m.warpSize, 8...160, false)
        Text("Über Striche der aktiven Ebene ziehen.").font(.caption)
      } else if m.tool == .pipette || m.tool == .bucket {
        Text(
          m.tool == .pipette
            ? "Farbe mit einem Klick aufnehmen."
            : "In eine geschlossene Form klicken. Mit ⌥ die Füllung entfernen."
        ).font(.caption)
      }
      HStack(spacing: 0) {
        PaletteButton(title: "Farbe", hex: $m.ink.color)
        ForEach(["101820", "005EB8", "00A499", "D50032", "FFFFFF"], id: \.self) { hex in
          Button {
            m.ink.color = hex
          } label: {
            Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: 22, height: 22).padding(2)
              .overlay(
                Circle().stroke(m.ink.color == hex ? Color.primary : Color.secondary.opacity(0.22))
              )
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel(Palette.name(hex)).accessibilityAddTraits(m.ink.color == hex ? .isSelected : [])
        }
      }
      if let brush = StudioBrush.of(m.ink), m.tool == .pen {
        HStack {
          Text(brush.title).font(.callout.bold())
          Button {
            toggleFavourite(brush.id)
          } label: {
            Image(systemName: isFavourite(brush.id) ? "star.fill" : "star").foregroundStyle(
              isFavourite(brush.id) ? Color.orange : Color.secondary
            ).frame(width: 30, height: 28).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel("Favorit")
            .accessibilityAddTraits(isFavourite(brush.id) ? .isSelected : [])
            .help(isFavourite(brush.id) ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
          Spacer()

          Text("#" + m.ink.color).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        BrushSample(ink: m.ink).frame(height: 54).background(
          m.ink.color == "FFFFFF" ? Color.gray : Color.white, in: RoundedRectangle(cornerRadius: 9))
        VStack(spacing: 2) {
          HStack {
            Text("Größe")
            Spacer()
            Text(String(format: "%.1f pt", m.ink.width)).monospacedDigit().foregroundStyle(.secondary)
          }.font(.callout)
          WidthSlider(width: $m.ink.width).controlSize(.small)
        }
        slider("Deckkraft", parameter(\.opacity, 1), 0.02...1)
      }
      Picker("Bereich", selection: $edit) {
        Text("Bibliothek").tag(false)
        Text("Einstellungen").tag(true)
      }.pickerStyle(.segmented).labelsHidden()
      ScrollView {
        VStack(spacing: 8) {
        if !edit {
          bookshelf
        } else if let brush = StudioBrush.of(m.ink) {
          VStack(alignment: .leading, spacing: 10) {
            Button("Pinsel zurücksetzen") { m.activateStudio(brush.style) }.buttonStyle(.plain).foregroundStyle(teal)
            slider("Abstand", parameter(\.spacing, 0.17), 0.06...3)
            slider("Verjüngung", parameter(\.taper, 0), 0...1)
            if m.ink.usesTexture {
              slider("Körnung", parameter(\.texture, 0.58), 0...1)
            }
            if m.ink.stamps {
              slider("Streuung", jitter(\.scatter), 0...1)
              slider("Größe variieren", jitter(\.sizeJitter), 0...1)
              if m.ink.turns { slider("Winkel variieren", jitter(\.angleJitter), 0...1) }
              slider("Farbe variieren", jitter(\.hueJitter), 0...1)
            }
            slider("Neigung", jitter(\.tilt), 0...1)
            Text("Wirkt beim Zeichnen mit dem Apple Pencil.").font(.caption).foregroundStyle(.secondary)
            Toggle("Stiftdruck", isOn: $m.pressure).onChange(of: m.pressure) { _, v in
              m.ink.pressure = v
            }
            Toggle("Glättung", isOn: $m.ink.enabled)
            if m.ink.enabled {
              Slider(value: $m.ink.smooth, in: 0...100).accessibilityLabel("Glättung")
            }
            HStack {
              Toggle("Farbverlauf", isOn: $m.ink.gradient)
              Spacer()
              PaletteButton(title: "Endfarbe", hex: $m.ink.end)
            }
            if m.lib.presets[name.trimmingCharacters(in: .whitespacesAndNewlines)] != nil {
              Text("Dieser Name ist vergeben. Wähle einen anderen Namen.").font(.callout)
            }
            HStack {
              TextField("Pinselname", text: $name)
              Button("Speichern") {
                let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
                m.checkpoint()
                m.lib.presets[key] = m.savedPen
                m.changed()
                flash = key
                name = ""
                shown = Self.own
                search = ""
                edit = false
              }.disabled(
                name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  || m.lib.presets[name.trimmingCharacters(in: .whitespacesAndNewlines)] != nil)
            }
          }
        } else {
          Button("Studiopinsel wählen") { edit = false }
        }
        }
      }
      Divider()
      Picker("Spiegeln", selection: $m.symmetry) {
        ForEach(["Aus", "Links/rechts", "Oben/unten", "Vierfach"], id: \.self) { Text($0) }
      }.disabled(m.annotated != nil)
    }.padding(.horizontal, 12).padding(.bottom, 12).frame(width: 292).background(
      Color(nsColor: .windowBackgroundColor))
      .alert("Pinsel umbenennen", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
        TextField("Pinselname", text: $newName)
        Button("Umbenennen") { [renaming] in if let renaming { rename(renaming, to: newName) } }
        Button("Abbrechen", role: .cancel) {}
      }
  }
}
