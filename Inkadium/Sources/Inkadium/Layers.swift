import SwiftUI

// How a layer of a page is drawn. Objects refer to it by name (Item.layer).
struct LayerStyle: Keeping, Equatable {
  var name = ""
  var opacity: Double?  // 0...1, nil: 1
  var blend: String?  // Raw value of LayerBlend. Kept as text, so unknown modes survive.
  var locked: Bool?
  var clip: Bool?  // Shows only where the layer below has colour.
  static let known = names()
  var extra: [String: Unknown]?
  mutating func fields<C: FieldCoder>(_ c: inout C) throws {
    try c.field("name", &name)
    try c.field("opacity", &opacity)
    try c.field("blend", &blend)
    try c.field("locked", &locked)
    try c.field("clip", &clip)
  }
}
enum LayerBlend: String, CaseIterable {
  case normal = "Normal"
  case multiply = "Multiplizieren"
  case screen = "Negativ multiplizieren"
  case overlay = "Ineinanderkopieren"
  case darken = "Abdunkeln"
  case lighten = "Aufhellen"
  case color = "Farbe"
  var mode: CGBlendMode {
    switch self {
    case .normal: return .normal
    case .multiply: return .multiply
    case .screen: return .screen
    case .overlay: return .overlay
    case .darken: return .darken
    case .lighten: return .lighten
    case .color: return .color
    }
  }
}
extension LayerStyle {
  var alpha: Double { min(1, max(0, opacity ?? 1)) }
  var mode: LayerBlend { blend.flatMap(LayerBlend.init) ?? .normal }
  // The layer has to be finished as a picture of its own before it goes onto the sheet.
  var fades: Bool { alpha < 1 || mode != .normal }
}
extension Item {
  var layerName: String { layer ?? "Notizen" }
}
extension Sheet {
  // Older apps would drop these fields when saving, so such pages get a higher version.
  var needsLayers: Bool {
    layers != nil || items.contains { $0.ink.dynamic || $0.marks?.values.contains { $0.contains { $0.ink.dynamic } } == true }
  }
  func style(_ layer: String) -> LayerStyle? { layers?.first { $0.name == layer } }
  // With layers, the order of the items follows the order of the layers. Every consumer (screen, PDF,
  // browser, Android) then only has to walk through the items. Unknown layers lie on top.
  mutating func arrangeLayers() {
    guard layers != nil || items.contains(where: \.isTape) else { return }
    let layers = layers ?? []
    let rank = Dictionary(layers.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { a, _ in a })
    // Tape covers whatever is added later too, also in apps that take it for a rectangle.
    func place(_ t: Item) -> Int { t.isTape ? .max : layers.isEmpty ? 0 : rank[t.layer ?? "Notizen"] ?? layers.count }
    let places = items.map(place)
    guard zip(places, places.dropFirst()).contains(where: { $0 > $1 }) else { return }
    items = zip(places, items.indices).sorted { $0 < $1 }.map { items[$0.1] }
  }
}
extension Sheet {
  // The one place that decides what may be changed. Hidden layers, private objects and locks are
  // independent of each other.
  func locked(_ layer: String) -> Bool { layers != nil && style(layer)?.locked == true }
  func fixed(_ t: Item) -> Bool { t.locked || locked(t.layerName) }
  func editable(_ t: Item, _ privacy: Bool) -> Bool { visible(t) && !fixed(t) && (!privacy || !t.hidden) }
  // Something in a locked layer would change. Whole sheets may go or move, as with locked objects.
  func breaksLock(_ next: Sheet) -> Bool {
    let names = Set((layers ?? []).filter { $0.locked == true }.map(\.name))
    guard !names.isEmpty, paper == next.paper, sheets == next.sheets else { return false }
    return items.filter { names.contains($0.layerName) } != next.items.filter { names.contains($0.layerName) }
  }

  // All layers from bottom to top. Without a list they come in the order of their first object.
  func layerOrder(_ active: String) -> [LayerStyle] {
    var list = layers ?? [], known = Set(list.map(\.name))
    func add(_ name: String, bottom: Bool = false) {
      guard known.insert(name).inserted else { return }
      list.insert(LayerStyle(name: name), at: bottom ? (list.first?.name == Self.background ? 1 : 0) : list.count)
    }
    for t in items where !t.isTape { add(t.layerName) }
    if layers == nil {
      add("Material", bottom: true)
      add("Notizen")
      add("Lösungen")
    }
    add(active)
    return list
  }
  static let background = "Hintergrund"
  // Writes the list down. From then on empty layers stay and layers can have a style.
  mutating func startLayers(_ active: String) {
    // Worksheets lie in "Notizen" like the notes on them. They must not fade or go with the notes.
    var under = true, moved = false
    for i in items.indices {
      let t = items[i], sheet = t.kind == .pdf && !t.media
      if t.locked, sheet && layers == nil || t.layer == nil && (sheet || under && t.kind == .image) {
        items[i].layer = Self.background
        moved = true
      } else if t.role == nil && t.kind != .frame && !sheet {
        under = false
      }
    }
    if moved {
      if off?.contains("Notizen") == true, off?.contains(Self.background) == false { off?.append(Self.background) }
      if layers?.contains(where: { $0.name == Self.background }) != true {
        layers = [LayerStyle(name: Self.background)] + layerOrder(active).filter { $0.name != Self.background }
      }
    }
    layers = layerOrder(active)
    arrangeLayers()
  }
  // The layer that limits a clipped one: the next below that is not clipped itself.
  func base(of layer: String) -> String? {
    guard let list = layers, let i = list.firstIndex(where: { $0.name == layer }), i > 0, list[i].clip == true else { return nil }
    return (list[..<i].last { $0.clip != true } ?? list[0]).name
  }
}

extension Board {
  // From bottom to top.
  var layers: [String] { page.layerOrder(layer).map(\.name) }
  // The active layer takes nothing new. Says why.
  func layerClosed(hidden: Bool = true) -> Bool {
    if hidden && page.off?.contains(layer) == true {
      error = "Die aktive Ebene ist ausgeblendet. Wähle eine sichtbare Ebene."
    } else if page.locked(layer) {
      refuseLocked(layer)
    } else {
      return false
    }
    return true
  }
  func refuseLocked(_ name: String? = nil) {
    error = (name.map { "Die Ebene „\($0)“ ist gesperrt." } ?? "Auf einer gesperrten Ebene lässt sich nichts ändern.")
      + " Entsperre sie im Ebenenfenster oder wähle eine andere."
  }
  // Another page or an undo step may not know the active layer.
  func settleLayer(_ old: Sheet) {
    guard old.layers != nil || page.layers != nil else { return }
    let now = page.layers ?? page.layerOrder("Notizen")
    guard !now.contains(where: { $0.name == layer }), !page.items.contains(where: { $0.layerName == layer }) else { return }
    if old.id == page.id, let i = old.layerOrder(layer).firstIndex(where: { $0.name == layer }) {
      let same = old.layers?.count == now.count
      layer = now[min(now.count - 1, max(0, same ? i : i - 1))].name
    } else {
      layer = now.contains { $0.name == "Notizen" } ? "Notizen" : now.last?.name ?? "Notizen"
    }
  }
  // Changes to the layers themselves, one undo step. They may also rename or move what is locked.
  @discardableResult func editLayers(step: Bool = true, _ f: (inout Sheet) -> Void) -> Bool {
    finishInline()
    if readOnly {
      refuse()
      return false
    }
    var s = page
    s.startLayers(layer)
    f(&s)
    s.arrangeLayers()
    guard s != page else { return false }
    if step { checkpoint() }
    page = s
    changed()
    return true
  }
  // False in `step` joins the change to the last undo step, for a slider that is being dragged.
  @discardableResult func updateLayer(_ name: String, step: Bool = true, _ f: (inout LayerStyle) -> Void) -> Bool {
    let old = page.style(name) ?? LayerStyle(name: name)
    var new = old
    f(&new)
    if new == old { return false }
    if new.locked == true { selection = [] }
    return editLayers(step: step) { s in
      if let i = s.layers!.firstIndex(where: { $0.name == name }) { s.layers![i] = new }
    }
  }
  private func freeName(_ first: String, _ next: (Int) -> String) -> String {
    let taken = Set(layers.map { $0.lowercased() })
    var name = first, n = 2
    while taken.contains(name.lowercased()) {
      name = next(n)
      n += 1
    }
    return name
  }
  // Above the active layer.
  @discardableResult func newLayer() -> String? {
    let name = freeName("Ebene 1") { "Ebene \($0)" }, active = layer
    guard editLayers({ s in
      let i = s.layers!.firstIndex { $0.name == active } ?? s.layers!.count - 1
      s.layers!.insert(LayerStyle(name: name), at: i + 1)
    }) else { return nil }
    layer = name
    return name
  }
  // Each of these returns what speaks against it, or nil.
  func renameLayer(_ old: String, _ new: String) -> String? {
    let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
    if new == old { return nil }
    if new.isEmpty { return "Die Ebene braucht einen Namen." }
    if layers.contains(where: { $0 != old && $0.lowercased() == new.lowercased() }) { return "Eine Ebene „\(new)“ gibt es schon." }
    func rename(_ s: inout Sheet) {
      for i in s.items.indices where s.items[i].layerName == old { s.items[i].layer = new }
      if let i = s.layers?.firstIndex(where: { $0.name == old }) { s.layers![i].name = new }
      if let i = s.off?.firstIndex(of: old) { s.off![i] = new }
    }
    guard editLayers(rename) else { return nil }
    if layer == old { layer = new }
    return nil
  }
  func duplicateLayer(_ name: String) {
    let foreign = Set(page.course?.aside ?? [])
    let copy = freeName(name + " Kopie") { "\(name) Kopie \($0)" }
    let done = editLayers { s in
      guard let i = s.layers!.firstIndex(where: { $0.name == name }) else { return }
      var style = s.layers![i]
      style.name = copy
      s.layers!.insert(style, at: i + 1)
      if s.off?.contains(name) == true { s.off!.append(copy) }
      s.items += uniqueGroups(s.items.filter { $0.layerName == name && !foreign.contains($0.id) }).map { old in
        var t = old
        t.id = UUID()
        t.layer = copy
        t.role = nil  // A page has one title.
        t.marks = t.marks?.mapValues { $0.map { var mark = $0; mark.id = UUID(); return mark } }
        return t
      }
    }
    if done && page.off?.contains(copy) != true { layer = copy }
  }
  // What gets lost when the layer joins the one below.
  func mergeLoss(_ name: String) -> String? {
    let list = page.layerOrder(layer)
    guard let i = list.firstIndex(where: { $0.name == name }), i > 0 else { return nil }
    let (upper, lower) = (list[i], list[i - 1])
    let limits = upper.clip == true || (lower.clip == true && i > 1) || (i + 1 < list.count && list[i + 1].clip == true)
    let filled = [upper, lower].allSatisfy { l in page.items.contains { $0.layerName == l.name } }
    guard limits || filled && (upper.fades || lower.fades) else { return nil }
    return "Das Zusammenfügen verändert das Aussehen. Für alles gelten dann Deckkraft, Mischmodus und Begrenzung von „\(lower.name)“."
  }
  func mergeLayer(_ name: String) -> String? {
    let list = page.layerOrder(layer)
    guard let i = list.firstIndex(where: { $0.name == name }), i > 0 else { return "Darunter liegt keine Ebene." }
    let (upper, lower) = (list[i], list[i - 1])
    if upper.locked == true || lower.locked == true { return "Eine der beiden Ebenen ist gesperrt. Entsperre sie zuerst." }
    if [upper.name, lower.name].contains(where: { page.off?.contains($0) == true }) {
      return "Eine der beiden Ebenen ist ausgeblendet. Blende sie zuerst ein."
    }
    let done = editLayers { s in
      let empty = !s.items.contains { $0.layerName == lower.name }
      for k in s.items.indices where s.items[k].layerName == name { s.items[k].layer = lower.name }
      s.layers!.removeAll { $0.name == name }
      // An empty layer has no look of its own to keep.
      if empty, let k = s.layers!.firstIndex(where: { $0.name == lower.name }) {
        (s.layers![k].opacity, s.layers![k].blend) = (upper.opacity, upper.blend)
      }
    }
    if done { layer = lower.name }
    return nil
  }
  func deleteQuestion(_ name: String) -> String {
    let list = page.items.filter { $0.layerName == name }
    let parts = [(list.filter(\.locked).count, "gesperrt"), (list.filter(\.hidden).count, "privat")].filter { $0.0 > 0 }
    let what = list.isEmpty ? "„\(name)“ löschen?" : "„\(name)“ mit \(list.count == 1 ? "einem Objekt" : "\(list.count) Objekten") löschen?"
    return what + (parts.isEmpty ? "" : " Davon " + parts.map { "\($0.0) \($0.1)" }.joined(separator: ", ") + ".")
  }
  func deleteLayer(_ name: String) -> String? {
    let foreign = Set(page.course?.aside ?? [])
    if page.locked(name) { return "„\(name)“ ist gesperrt. Entsperre die Ebene zuerst." }
    if layers.count < 2 { return "Die letzte Ebene bleibt." }
    if page.items.contains(where: { $0.layerName == name && foreign.contains($0.id) }) {
      return "„\(name)“ enthält Inhalte aus dem Kurs und bleibt."
    }
    selection = []
    let old = page
    editLayers { s in
      s.items.removeAll { $0.layerName == name }
      s.layers!.removeAll { $0.name == name }
      s.off?.removeAll { $0 == name }
    }
    settleLayer(old)
    return nil
  }
  // The place counts from the bottom.
  func moveLayer(_ name: String, to place: Int) {
    let list = layers
    guard let i = list.firstIndex(of: name), list.indices.contains(place), i != place else { return }
    editLayers { s in
      guard let from = s.layers!.firstIndex(where: { $0.name == name }),
        let to = s.layers!.firstIndex(where: { $0.name == list[place] })
      else { return }
      s.layers!.insert(s.layers!.remove(at: from), at: to)
    }
  }
  func selectLayer(_ name: String) {
    finishInline()
    tool = .select
    selection = Set(page.items.filter { $0.layerName == name && page.editable($0, privacy) }.map(\.id))
  }
  // Only this layer, the second time all of them.
  func soloed(_ name: String) -> Bool { layers.allSatisfy { ($0 == name) != (page.off?.contains($0) == true) } }
  func soloLayer(_ name: String) {
    let others = soloed(name) ? [] : layers.filter { $0 != name }
    selection = []
    edit { $0.off = others }
    layer = name
  }
  func moveSelection(to name: String) {
    if page.locked(name) { return refuseLocked(name) }
    changeSelected { if !$0.isTape { $0.layer = name } }
    selection = []
  }
  func unlockObjects() {
    edit { s in
      for i in s.items.indices where (s.items[i].kind != .pdf || s.items[i].media) && !s.locked(s.items[i].layerName) {
        s.items[i].locked = false
      }
    }
  }
}
