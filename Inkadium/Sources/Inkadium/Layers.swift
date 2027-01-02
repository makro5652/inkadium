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
extension Sheet {
  // Older apps would drop these fields when saving, so such pages get a higher version.
  var needsLayers: Bool {
    layers != nil || items.contains { $0.ink.dynamic || $0.marks?.values.contains { $0.contains { $0.ink.dynamic } } == true }
  }
  func style(_ layer: String) -> LayerStyle? { layers?.first { $0.name == layer } }
  // With layers, the order of the items follows the order of the layers. Every consumer (screen, PDF,
  // browser, Android) then only has to walk through the items. Unknown layers lie on top.
  mutating func arrangeLayers() {
    guard let layers else { return }
    let rank = Dictionary(layers.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { a, _ in a })
    func place(_ t: Item) -> Int { rank[t.layer ?? "Notizen"] ?? layers.count }
    let places = items.map(place)
    guard zip(places, places.dropFirst()).contains(where: { $0 > $1 }) else { return }
    items = zip(places, items.indices).sorted { $0 < $1 }.map { items[$0.1] }
  }
}
