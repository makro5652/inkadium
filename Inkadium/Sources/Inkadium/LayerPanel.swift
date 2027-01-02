import SwiftUI

// Opens the layers of the page. The label names the active one.
struct LayersButton: View {
  @ObservedObject var m: Board
  @State private var open = false
  var body: some View {
    Button { open = true } label: { Label(m.layer, systemImage: "square.3.layers.3d").lineLimit(1) }
      .fixedSize().help("Ebenen").accessibilityLabel("Ebenen, aktiv: \(m.layer)")
      .popover(isPresented: $open) { LayerPanel(m: m).presentationCompactAdaptation(.popover) }
  }
}

// The layers of the page, the topmost first, and below them the look of the active one.
struct LayerPanel: View {
  @ObservedObject var m: Board
  @AppStorage(WindowSize.key("layers")) private var size = ""
  @State private var renaming: String?
  @State private var name = ""
  @State private var note: String?
  @State private var ask: Question?
  @State private var sliding = false
  @State private var stepped = false
  @State private var goal: String?
  @FocusState private var typing: Bool

  var body: some View {
    let list = Array(m.page.layerOrder(m.layer).reversed())
    let items = Dictionary(grouping: m.page.items, by: \.layerName)
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 0) {
        Text("Ebenen").font(.headline)
        Spacer()
        Menu {
          Button("Alle Ebenen zeigen") { m.edit { $0.off = [] } }.disabled(m.page.off?.isEmpty != false)
          Button("Objekte entsperren") { m.unlockObjects() }.disabled(m.readOnly || !m.page.items.contains(where: \.locked))
        } label: {
          Image(systemName: "ellipsis.circle").frame(width: 36, height: 36).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Alle Ebenen")
        Button {
          note = nil
          if let new = m.newLayer() { rename(new) }
        } label: {
          Image(systemName: "plus").frame(width: 36, height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Neue Ebene").accessibilityLabel("Neue Ebene").disabled(m.readOnly)
      }.padding(.leading, 6)
      let rows = VStack(spacing: 2) {
        ForEach(list, id: \.name) { style in row(style, items[style.name] ?? [], list) }
      }
      ViewThatFits(in: .vertical) {
        rows
        ScrollView { rows }
      }.frame(maxHeight: size.isEmpty ? 330 : .infinity)
      if let note {
        Label(note, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
      }
      Divider()
      look(list).disabled(m.readOnly)
    }
    .padding(12).sizable("layers", 340, least: CGSize(width: 300, height: 320))
    .confirmationDialog(
      ask?.title ?? "", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }),
      titleVisibility: .visible, presenting: ask
    ) { q in
      Button(q.button, role: .destructive) { q.action() }
      Button("Abbrechen", role: .cancel) {}
    }
    .onChange(of: m.page.id) { _, _ in (renaming, note) = (nil, nil) }
  }

  private func row(_ style: LayerStyle, _ items: [Item], _ list: [LayerStyle]) -> some View {
    let layer = style.name, active = layer == m.layer
    let hidden = m.page.off?.contains(layer) == true, locked = style.locked == true
    let limited = style.clip == true && layer != list.last?.name
    return HStack(spacing: 2) {
      HStack(spacing: 8) {
        if limited { Image(systemName: "arrow.turn.left.down").font(.caption).foregroundStyle(.secondary) }
        LayerPicture(page: m.page, items: items, folder: m.assets)
        VStack(alignment: .leading, spacing: 1) {
          if renaming == layer {
            TextField("Name", text: $name).textFieldStyle(.roundedBorder).focused($typing)
              .onSubmit { finish(layer) }
              .onChange(of: typing) { _, on in if !on && renaming == layer { finish(layer) } }
          } else {
            Text(layer).fontWeight(active ? .semibold : .regular).lineLimit(1).truncationMode(.middle)
            Text(details(style, items.count)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
        }
        Spacer(minLength: 0)
      }
      .frame(minHeight: 48).contentShape(Rectangle()).opacity(hidden ? 0.5 : 1)
      .onTapGesture { choose(layer) }
      .accessibilityElement(children: renaming == layer ? .contain : .ignore)
      .accessibilityLabel(
        "\(layer), \(details(style, items.count))\(limited ? ", begrenzt" : "")\(hidden ? ", ausgeblendet" : "")\(locked ? ", gesperrt" : "")")
      .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
      .accessibilityAction { choose(layer) }
      toggle(hidden ? "eye.slash" : "eye", hidden ? "\(layer) einblenden" : "\(layer) ausblenden", hidden) { m.showLayer(layer) }
      toggle(locked ? "lock.fill" : "lock.open", locked ? "\(layer) entsperren" : "\(layer) sperren", locked) {
        m.updateLayer(layer) { $0.locked = locked ? nil : true }
      }.disabled(m.readOnly)
      Menu {
        actions(layer, list)
      } label: {
        Image(systemName: "ellipsis").frame(width: 32, height: 44).contentShape(Rectangle())
      }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("\(layer) bearbeiten")
    }
    .padding(.horizontal, 6)
    .background(
      active ? teal.opacity(0.16) : goal == layer ? Color.secondary.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8))
    .contextMenu { actions(layer, list) }
    .draggable("ebene:" + layer)
    .dropDestination(for: String.self) { values, _ in
      guard let moved = values.first, moved.hasPrefix("ebene:"), let place = m.layers.firstIndex(of: layer) else { return false }
      m.moveLayer(String(moved.dropFirst(6)), to: place)
      return true
    } isTargeted: { over in
      if over { goal = layer } else if goal == layer { goal = nil }
    }
  }
  private func details(_ style: LayerStyle, _ count: Int) -> String {
    ([count == 1 ? "1 Objekt" : "\(count) Objekte"] + (style.alpha < 1 ? ["\(Int((style.alpha * 100).rounded())) %"] : [])
      + (style.mode != .normal ? [style.mode.rawValue] : [])).joined(separator: " · ")
  }
  private func toggle(_ symbol: String, _ hint: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
    Button {
      note = nil
      action()
    } label: {
      Image(systemName: symbol).foregroundStyle(on ? Color.primary : .secondary).frame(width: 32, height: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).help(hint).accessibilityLabel(hint)
  }
  @ViewBuilder private func actions(_ layer: String, _ list: [LayerStyle]) -> some View {
    let place = list.count - 1 - (list.firstIndex { $0.name == layer } ?? 0)
    if !m.readOnly {
      Button("Umbenennen") { rename(layer) }
      Button("Duplizieren") { m.duplicateLayer(layer) }
      Button("Nach unten zusammenfügen") {
        if let loss = m.mergeLoss(layer) {
          later { ask = Question(title: loss, button: "Zusammenfügen") { note = m.mergeLayer(layer) } }
        } else {
          note = m.mergeLayer(layer)
        }
      }.disabled(place == 0)
      Divider()
      Button("Nach oben") { m.moveLayer(layer, to: place + 1) }.disabled(place == list.count - 1)
      Button("Nach unten") { m.moveLayer(layer, to: place - 1) }.disabled(place == 0)
      Divider()
    }
    Button("Alles auswählen") { m.selectLayer(layer) }
    Button(m.soloed(layer) ? "Wieder alle zeigen" : "Nur diese zeigen") { m.soloLayer(layer) }
    if !m.readOnly {
      if !m.selection.isEmpty {
        Button("Auswahl hierher verschieben") {
          if m.page.locked(layer) { note = "„\(layer)“ ist gesperrt. Entsperre die Ebene zuerst." } else { m.moveSelection(to: layer) }
        }
      }
      Divider()
      Button("Löschen …", role: .destructive) {
        later { ask = Question(title: m.deleteQuestion(layer), button: "Löschen") { note = m.deleteLayer(layer) } }
      }
    }
  }
  // The menu has to be gone before the question can appear.
  private func later(_ action: @escaping () -> Void) {
    note = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: action)
  }
  private func choose(_ layer: String) {
    guard renaming != layer else { return }
    note = nil
    m.layer = layer
    if m.page.off?.contains(layer) == true { m.showLayer(layer) }
  }
  private func rename(_ layer: String) {
    (renaming, name, note) = (layer, layer, nil)
    DispatchQueue.main.async { typing = true }
  }
  private func finish(_ layer: String) {
    renaming = nil
    note = m.renameLayer(layer, name)
  }

  // MARK: Look of the active layer

  @ViewBuilder private func look(_ list: [LayerStyle]) -> some View {
    let layer = m.layer, style = list.first { $0.name == layer } ?? LayerStyle(name: layer)
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("Deckkraft")
        Slider(
          value: Binding(
            get: { style.alpha },
            set: { value in
              let v = (value * 100).rounded() / 100
              // One undo step for the whole movement.
              if m.updateLayer(layer, step: !(sliding && stepped), { $0.opacity = v < 1 ? v : nil }) { stepped = sliding }
            }), in: 0...1
        ) { on in (sliding, stepped) = (on, false) }.accessibilityLabel("Deckkraft von \(layer)")
        Text("\(Int((style.alpha * 100).rounded())) %").monospacedDigit().frame(width: 48, alignment: .trailing)
      }
      Picker(
        "Mischmodus",
        selection: Binding(
          get: { style.mode }, set: { mode in m.updateLayer(layer) { $0.blend = mode == .normal ? nil : mode.rawValue } })
      ) { ForEach(LayerBlend.allCases, id: \.self) { Text($0.rawValue) } }
      Toggle(
        "Auf Ebene darunter begrenzen",
        isOn: Binding(get: { style.clip == true }, set: { on in m.updateLayer(layer) { $0.clip = on ? true : nil } })
      ).disabled(layer == list.last?.name && style.clip != true)
    }.padding(.horizontal, 6)
  }
}

// A small picture of one layer. Comes a little later, so writing and opening stay quick.
private struct LayerPicture: View {
  let page: Sheet, items: [Item], folder: URL
  @State private var picture: NSImage?
  var body: some View {
    RoundedRectangle(cornerRadius: 4).fill(.white)
      .overlay { if let picture, !items.isEmpty { Image(nsImage: picture).resizable().scaledToFit() } }
      .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 4))
      .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.35)))
      .accessibilityHidden(true)
      .task(id: items) {
        try? await Task.sleep(nanoseconds: picture == nil ? 50_000_000 : 400_000_000)
        guard !Task.isCancelled, !items.isEmpty else { return }
        let sheet = Sheet(paper: page.paper, grid: .plain, items: items.map { var t = $0; t.hidden = false; return t }, sheets: page.sheets), folder = folder
        let result = await Task.detached(priority: .utility) { Paint(folder).miniature(sheet) }.value
        if !Task.isCancelled { picture = result }
      }
  }
}
