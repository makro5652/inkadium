import SwiftUI

extension Notification.Name {
  static let arrangeBars = Notification.Name("Inkadium.arrangeBars")
}

extension PersonalDesk {
  // The tool bar belongs to the chosen tool set, every other bar to its design.
  func layout(_ bar: BarKind, _ design: String) -> BarLayout {
    if bar == .tools && BarKind.family(design) != "Revu" {
      if let own = options.bar.layout { return own }
      let flag = { UserDefaults.standard.object(forKey: "Inkadium." + $0) as? Bool ?? true }
      return BarKind.migrated(tools: options.bar.tools, shapes: flag("showShapes"), insert: flag("showInsert"), laser: flag("showLaser"))
    }
    return options.bars?[bar.key(design)] ?? BarLayout()
  }
  func setLayout(_ layout: BarLayout, _ bar: BarKind, _ design: String) {
    if bar == .tools && BarKind.family(design) != "Revu" {
      options.bar.layout = layout
    } else {
      options.bars = (options.bars ?? [:]).merging([bar.key(design): layout]) { $1 }
    }
  }
  func shown(_ bar: BarKind, _ design: String) -> [String] { layout(bar, design).shown(bar.items(design)) }

  func reset(_ bar: BarKind, _ design: String) {
    let defaults = UserDefaults.standard
    switch bar {
    case .tools:
      if BarKind.family(design) == "Revu" {
        options.bars?[bar.key(design)] = nil
      } else {
        for key in ["showShapes", "showInsert", "showLaser"] { defaults.removeObject(forKey: "Inkadium." + key) }
        options.bar = ToolSet()
        defaults.set(design == "macOS" ? "links" : "oben", forKey: "NWToolEdge")
        options.hide = false
      }
    case .pen:
      options.bars?[bar.key(design)] = nil
      defaults.set(true, forKey: "NWPenBar")
    default: options.bars?[bar.key(design)] = nil
    }
  }
}

// One slider for the size of all bars, in "Ansicht" and in "Leisten anpassen". It acts while it is dragged.
struct BarSizeSlider: View {
  let old: Int
  @AppStorage(BarSize.key) private var stored = 0.0
  var body: some View {
    let percent = BarSize.percent(stored: stored, old: old)
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Größe der Leisten")
        Spacer()
        Text("\(Int(percent)) %").monospacedDigit()
        Button("Auf 100 %") { stored = 100 }.disabled(percent == 100).frame(minHeight: 44)
          .accessibilityLabel("Größe der Leisten auf 100 Prozent setzen")
      }
      Slider(value: Binding(get: { percent }, set: { stored = BarSize.clamp($0) }), in: BarSize.range, step: 5) {
        Text("Größe der Leisten")
      }.labelsHidden().frame(minHeight: 44)
        .simultaneousGesture(TapGesture(count: 2).onEnded { stored = 100 })
        .accessibilityValue("\(Int(percent)) Prozent")
    }
  }
}

// The sheet "Leisten anpassen" and the way the Mac menu opens it.
struct Arranging: ViewModifier {
  @ObservedObject var m: Board
  @ObservedObject var personal: PersonalDesk
  @Binding var open: BarKind?
  func body(content: Content) -> some View {
    content
      .sheet(isPresented: Binding(get: { open != nil }, set: { if !$0 { open = nil } })) {
        BarEditor(m: m, personal: personal, bar: open ?? .tools) { open = nil }
      }
      .onReceive(NotificationCenter.default.publisher(for: .arrangeBars)) { _ in
        if !m.privacy {
          m.finishInline()
          open = .tools
        }
      }
  }
}

struct BarEditor: View {
  @ObservedObject var m: Board
  @ObservedObject var personal: PersonalDesk
  @State var bar: BarKind
  let close: () -> Void
  @State private var setName = ""
  @AppStorage("NWDesign") private var design = "Kompakt"
  @AppStorage("AquaTheme") private var appearance = "System"
  @AppStorage("NWToolEdge") private var toolEdge = "oben"
  @AppStorage("NWPenBar") private var penBar = true
  @AppStorage(BarSize.key) private var barPercent = 0.0

  private var bars: [BarKind] { BarKind.of(design) }
  private var current: BarKind { bars.contains(bar) ? bar : .tools }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Leisten anpassen").font(.title2.bold()).lineLimit(1)
        Spacer()
        Button("Alles zurücksetzen") {
          for b in bars { personal.reset(b, design) }
          barPercent = 100
        }.frame(minHeight: 44)
        Button("Fertig", action: close).keyboardShortcut(.cancelAction).buttonStyle(.borderedProminent).frame(minHeight: 44)
      }
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          look
          Divider()
          if bars.count > 1 {
            Picker("Leiste", selection: Binding(get: { current }, set: { bar = $0 })) {
              ForEach(bars, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
          }
          Text("Ein- und ausblenden. Ziehen oder Pfeile ändern die Reihenfolge.").font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          rows
          Button("Leiste „\(current.title)“ zurücksetzen") { personal.reset(current, design) }.frame(minHeight: 44)
          options
          Divider()
          more
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2)
      }
    }.padding([.horizontal, .top], 18)
      .sizable("bars", 520, 620, least: CGSize(width: 360, height: 360), sheet: true)
  }

  // iOS hides the label of a menu picker outside a form.
  private func labelled<Value: Hashable, Choices: View>(
    _ title: String, selection: Binding<Value>, @ViewBuilder _ choices: () -> Choices
  ) -> some View {
    HStack {
      Text(title)
      Spacer()
      Picker(title, selection: selection, content: choices).labelsHidden().fixedSize()
    }.frame(minHeight: 44)
  }

  private var look: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Darstellung").font(.headline)
      labelled("Design", selection: $design) {
        ForEach(visualStyles, id: \.self) { Text($0) }
      }
      Text("Hell oder dunkel")
      Picker("Hell oder dunkel", selection: $appearance) {
        Text("Hell").tag("Aqua")
        Text("Dunkel").tag("Dunkel")
        Text("System").tag("System")
      }.pickerStyle(.segmented).labelsHidden().frame(minHeight: 44)
      BarSizeSlider(old: personal.options.bar.size)
      labelled("Akzentfarbe", selection: $personal.options.accent) {
        Text("Standard").tag("")
        Text("Blau").tag("2263BA")
        Text("Violett").tag("7945AC")
        Text("Grün").tag("13704D")
        Text("Rostrot").tag("B1462D")
      }
    }
  }

  private var rows: some View {
    let items = current.items(design), layout = personal.layout(current, design), list = layout.arranged(items)
    func change(_ edit: (inout BarLayout) -> Void) {
      var next = layout
      edit(&next)
      personal.setLayout(next, current, design)
    }
    return VStack(spacing: 2) {
      ForEach(list, id: \.id) { item in
        HStack(spacing: 4) {
          Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).accessibilityHidden(true)
          Toggle(isOn: Binding(get: { layout.shows(item) }, set: { on in change { $0.show(item, on) } })) {
            Label {
              Text(item.title + (item.fixed ? " · immer sichtbar" : "")).lineLimit(2)
            } icon: {
              Image(systemName: item.icon).frame(width: 22)
            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          }.disabled(item.fixed)
          arrow("chevron.up", "\(item.title) nach vorn", item.id != list.first?.id) { change { $0.move(item.id, by: -1, items) } }
          arrow("chevron.down", "\(item.title) nach hinten", item.id != list.last?.id) { change { $0.move(item.id, by: 1, items) } }
        }.padding(.horizontal, 8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
          .draggable("bar:" + item.id)
          .dropDestination(for: String.self) { values, _ in
            guard let value = values.first, value.hasPrefix("bar:") else { return false }
            change { $0.move(String(value.dropFirst(4)), to: item.id, items) }
            return true
          }
      }
    }
  }
  private func arrow(_ symbol: String, _ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(!on).opacity(on ? 1 : 0.3).help(title).accessibilityLabel(title)
  }

  @ViewBuilder private var options: some View {
    switch current {
    case .tools where design != "Revu":
      if !design.hasPrefix("Aqua") {
        labelled("Lage", selection: $toolEdge) {
          ForEach(["links", "oben", "rechts", "unten", "schwebend"], id: \.self) { Text($0).tag($0) }
        }
      }
      Toggle("Beschriftungen", isOn: $personal.options.bar.labels).frame(minHeight: 44)
      Toggle("Gruppen trennen", isOn: $personal.options.bar.groups).frame(minHeight: 44)
      Toggle("Werkzeuge im Fokusmodus einklappen", isOn: $personal.options.hide).frame(minHeight: 44)
      labelled("Werkzeugsatz", selection: $personal.options.active) {
        ForEach(personal.options.sets.keys.sorted(), id: \.self) { Text($0).tag($0) }
      }
      HStack {
        TextField("Name für einen neuen Satz", text: $setName).textFieldStyle(.roundedBorder)
        Button("Als Kopie sichern") {
          personal.options.sets[setName] = personal.options.bar
          personal.options.active = setName
          setName = ""
        }.disabled(setName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || personal.options.sets[setName] != nil || setName == "Empfehlung")
      }
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          Button("Stift merken") { personal.options.bar.ink = m.savedPen }
          Button("Farbe merken") {
            if !personal.options.bar.colors.contains(m.ink.color) { personal.options.bar.colors.append(m.ink.color) }
          }
          Button("Favoriten leeren") { (personal.options.bar.ink, personal.options.bar.colors) = (nil, []) }
        }.buttonStyle(.bordered).fixedSize()
      }
    case .pen:
      Toggle("Stiftleiste über dem Blatt zeigen", isOn: $penBar).frame(minHeight: 44)
    default: EmptyView()
    }
  }

  private var more: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Weiteres").font(.headline)
      Toggle("Kurse", isOn: $personal.options.courses).frame(minHeight: 44)
      Toggle("Lernkarten", isOn: $personal.options.cards).frame(minHeight: 44)
      ForEach(personal.options.keys.indices, id: \.self) { i in
        labelled("⌥⌘\(i + 1)", selection: $personal.options.keys[i]) {
          ForEach(BarKind.toolOrder, id: \.self) { Text($0.rawValue).tag($0) }
        }
      }
    }
  }
}
