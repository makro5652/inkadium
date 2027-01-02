import CoreGraphics
import Foundation

// What the user makes of a bar: the order of its entries and the hidden ones. One type for all bars.
struct BarItem: Equatable {
  let id: String, title: String, icon: String
  var fixed = false  // Cannot be hidden.
}

struct BarLayout: Codable, Equatable {
  var order: [String] = []
  var hidden: Set<String> = []

  // Every entry of the bar in the chosen order. New ones take their place behind their usual neighbour.
  func arranged(_ items: [BarItem]) -> [BarItem] {
    var ids: [String] = []
    for id in order where !ids.contains(id) && items.contains(where: { $0.id == id }) { ids.append(id) }
    for (i, item) in items.enumerated() where !ids.contains(item.id) {
      let before = items[..<i].reversed().compactMap { ids.firstIndex(of: $0.id) }.first
      ids.insert(item.id, at: before.map { $0 + 1 } ?? 0)
    }
    return ids.compactMap { id in items.first { $0.id == id } }
  }
  func shows(_ item: BarItem) -> Bool { item.fixed || !hidden.contains(item.id) }
  func shown(_ items: [BarItem]) -> [String] { arranged(items).filter(shows).map(\.id) }

  mutating func show(_ item: BarItem, _ on: Bool) {
    if on { hidden.remove(item.id) } else if !item.fixed { hidden.insert(item.id) }
  }
  // One place to the front (-1) or to the back (1).
  mutating func move(_ id: String, by step: Int, _ items: [BarItem]) {
    var ids = arranged(items).map(\.id)
    guard let i = ids.firstIndex(of: id), ids.indices.contains(i + step) else { return }
    ids.swapAt(i, i + step)
    order = ids
  }
  // Dragged onto another entry.
  mutating func move(_ id: String, to target: String, _ items: [BarItem]) {
    var ids = arranged(items).map(\.id)
    guard let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else { return }
    ids.insert(ids.remove(at: from), at: to)
    order = ids
  }
}

enum BarKind: String, CaseIterable {
  case top, tools, pen, foot
  var title: String {
    switch self {
    case .top: "Oben"
    case .tools: "Werkzeuge"
    case .pen: "Stifte"
    case .foot: "Unten"
    }
  }
  // The designs that share a layout. "Aqua Modern" and "Aqua Klassik" are one.
  static func family(_ design: String) -> String { design.hasPrefix("Aqua") ? "Aqua" : design }
  func key(_ design: String) -> String { rawValue + ":" + Self.family(design) }
  // The bars a design really has. "Revu" only lets its tool column be arranged.
  static func of(_ design: String) -> [BarKind] {
    switch family(design) {
    case "Revu": [.tools]
    case "Aqua": [.top, .tools, .foot]
    default: allCases
    }
  }

  static let toolOrder: [Tool] = [
    .select, .lasso, .hand, .pen, .felt, .marker, .erase, .text, .line, .arrow, .rect, .oval,
    .hexagon, .tape, .space, .laser, .frame,
  ]
  // The tools that existed when "not in the list" meant hidden. Do not extend: later tools show up by themselves.
  static let tools110: [Tool] = [
    .select, .lasso, .hand, .pen, .felt, .marker, .erase, .text, .line, .arrow, .rect, .oval,
    .hexagon, .tape, .space, .laser, .frame,
  ]

  func items(_ design: String) -> [BarItem] {
    let family = Self.family(design)
    func item(_ id: String, _ title: String, _ icon: String, fixed: Bool = false) -> BarItem {
      BarItem(id: id, title: title, icon: icon, fixed: fixed)
    }
    let pages = item("pages", "Seitenspalte", "sidebar.left")
    let course = item("course", "Kurs-Knöpfe", "person.2", fixed: true)
    let undo = item("undo", "Rückgängig und Wiederholen", "arrow.uturn.backward")
    let search = item("search", "Suche und Befehle", "magnifyingglass", fixed: true)
    let overview = item("overview", "Übersicht", "square.grid.2x2", fixed: true)
    let view = item("view", "Ansicht", "rectangle.inset.filled", fixed: true)
    let more = item("more", "Mehr", "ellipsis.circle", fixed: true)
    switch self {
    case .top:
      switch family {
      case "macOS": return [undo, course, search, overview, view, more]
      case "Aqua":
        return [
          pages, item("books", "Alle Hefte", "books.vertical", fixed: true), item("title", "Seitenname", "textformat"),
          item("ribbon", "Reiter", "menubar.rectangle", fixed: true), course, undo, search,
          item("present", "Präsentationsmodus", "person.2.crop.square.stack"), more,
        ]
      default:
        return [pages, item("place", "Notizbuch · Abschnitt · Seite", "book.closed", fixed: true), search, undo, course, overview, view, more]
      }
    case .tools:
      let tools = Self.toolOrder.map { item($0.rawValue, $0.rawValue, $0.icon) }
      return family == "Revu"
        ? tools : tools + [item("shapes", "Formen", "square.on.circle"), item("insert", "Einfügen", "plus.circle"), item("color", "Farbwähler", "paintpalette")]
    case .pen:
      let pen = [
        item("pens", "Stiftarten", "pencil.tip"), item("widths", "Strichstärken", "lineweight"), item("colors", "Farben", "circle.fill"),
        item("palette", "Farbwähler", "paintpalette"), item("settings", "Stifteinstellungen", "slider.horizontal.3", fixed: true),
      ]
      #if os(macOS)
        return pen
      #else
        return pen + [item("finger", "Mit dem Finger zeichnen", "hand.draw")]
      #endif
    case .foot:
      return [
        item("save", "Speicheranzeige", "checkmark.circle"), item("home", "Startseite", "house"), item("note", "Schnellnotiz", "square.and.pencil"),
        item("help", "Hilfe", "questionmark.circle"),
        item("sync", "Abgleich-Ampel", "circle.fill"), item("center", "Ansicht zentrieren", "dot.viewfinder"),
        item("zoom", "Zoom", "plus.magnifyingglass"), item("pager", "Seite vor und zurück", "chevron.left.chevron.right"),
      ]
    }
  }

  // Takes over what was set before version 1.11: the visible tools and the three switches.
  static func migrated(tools: [Tool], shapes: Bool, insert: Bool, laser: Bool) -> BarLayout {
    let rest = tools110.filter { !tools.contains($0) }
    var layout = BarLayout(order: (tools + rest).map(\.rawValue) + ["shapes", "insert", "color"], hidden: Set(rest.map(\.rawValue)))
    if !shapes { layout.hidden.insert("shapes") }
    if !insert { layout.hidden.insert("insert") }
    if !laser { layout.hidden.insert(Tool.laser.rawValue) }
    return layout
  }
}

// The size of a window the user has enlarged or shrunk. Never larger than the screen.
enum WindowSize {
  static func key(_ name: String) -> String { "NWGroesse." + name }
  static func parse(_ text: String) -> CGSize? {
    let parts = text.split(separator: ",").compactMap { Double($0) }
    return parts.count == 2 && parts.allSatisfy({ $0.isFinite && $0 > 0 }) ? CGSize(width: parts[0], height: parts[1]) : nil
  }
  static func text(_ size: CGSize) -> String { "\(Int(size.width.rounded())),\(Int(size.height.rounded()))" }
  static func fit(_ size: CGSize, min least: CGSize, max most: CGSize) -> CGSize {
    CGSize(width: min(max(size.width, least.width), most.width), height: min(max(size.height, least.height), most.height))
  }
}

// The size of all bars, one value per device in percent.
enum BarSize {
  static let key = "NWLeistenGroesse"
  static let range = 60.0...140.0
  static func clamp(_ percent: Double) -> Double {
    guard percent.isFinite else { return 100 }
    return min(max((percent / 5).rounded() * 5, range.lowerBound), range.upperBound)
  }
  // Until the slider is used, the former choice small, medium, large of the tool bar counts.
  static func percent(stored: Double, old: Int) -> Double { clamp(stored > 0 ? stored : Double(old) / 44 * 100) }
  // With a mouse the usual size is a little smaller.
  static func scale(_ percent: Double, mouse: Bool) -> CGFloat { CGFloat(percent / 100 * (mouse ? 0.9 : 1)) }
  // A length that grows and shrinks with the bar. A finger keeps 32 points although the picture shrinks further.
  static func target(_ base: CGFloat, _ scale: CGFloat, touch: Bool) -> CGFloat {
    touch && scale < 1 ? max(base * scale, min(base, 32)) : base * scale
  }
  #if os(macOS)
    static let mouse = true
  #else
    static let mouse = false
  #endif
  static func target(_ base: CGFloat, _ scale: CGFloat) -> CGFloat { target(base, scale, touch: !mouse) }
}
