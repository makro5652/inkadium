import Foundation

private func precondition(_ ok: @autoclosure () -> Bool, line: UInt = #line) {
  guard !ok() else { return }
  print("FEHLER: BarTests Zeile \(line)")
  exit(1)
}

// Arrangement of the bars: order, hiding, what is taken over, reset, new entries, window sizes.
func barTests() throws {
  let items = ["a", "b", "c"].map { BarItem(id: $0, title: $0, icon: "x", fixed: $0 == "b") }
  var layout = BarLayout()
  precondition(layout.shown(items) == ["a", "b", "c"])
  layout.move("c", by: -1, items)
  precondition(layout.shown(items) == ["a", "c", "b"])
  layout.move("a", by: -1, items)
  layout.move("b", by: 1, items)
  precondition(layout.shown(items) == ["a", "c", "b"])
  layout.move("a", to: "b", items)
  precondition(layout.shown(items) == ["c", "b", "a"])
  layout.show(items[2], false)
  layout.show(items[1], false)  // fixed
  precondition(layout.shown(items) == ["b", "a"])
  layout.hidden.insert("b")  // even a stored value cannot hide it
  precondition(layout.shown(items) == ["b", "a"])

  // A new entry appears behind its usual neighbour, an unknown one is ignored.
  let more = [items[0], BarItem(id: "neu", title: "neu", icon: "x"), items[1], items[2]]
  layout.order.append("weg")
  precondition(layout.shown(more) == ["b", "a", "neu"])
  precondition(BarLayout(order: ["c", "a"]).arranged(items).map(\.id) == ["c", "a", "b"])
  let stored = try JSONDecoder().decode(BarLayout.self, from: JSONEncoder().encode(layout))
  precondition(stored == layout)

  // Settings of 1.10: same tools in the same order, the three switches.
  let old = BarKind.migrated(tools: [.pen, .select, .laser], shapes: false, insert: true, laser: false)
  let bar = BarKind.tools.items("Kompakt")
  precondition(old.shown(bar) == ["Stift", "Auswahl", "insert", "color"])
  precondition(old.arranged(bar).count == bar.count)
  let standard = BarKind.migrated(tools: [.select, .lasso, .hand, .pen, .marker, .erase, .text, .laser], shapes: true, insert: true, laser: true)
  precondition(standard.shown(bar) == [Tool.select, .lasso, .hand, .pen, .marker, .erase, .text, .laser].map(\.rawValue) + ["shapes", "insert", "color"])
  // A tool that did not exist then is shown.
  let later = bar + [BarItem(id: "Zirkel", title: "Zirkel", icon: "x")]
  precondition(standard.shown(later).contains("Zirkel"))

  // Every design has its bars, ids are unique, and the way to this window cannot be hidden.
  for design in ["Kompakt", "macOS", "Aqua Modern", "Aqua Klassik", "Revu"] {
    for kind in BarKind.of(design) {
      let ids = kind.items(design).map(\.id)
      precondition(!ids.isEmpty && Set(ids).count == ids.count)
    }
    let top = BarKind.top.items(design)
    precondition(top.contains { $0.fixed && ($0.id == "view" || $0.id == "ribbon") })
  }
  precondition(BarKind.top.key("Aqua Modern") == BarKind.top.key("Aqua Klassik"))
  precondition(BarKind.of("Revu") == [.tools])

  // One size for all bars: 60 to 140 % in steps of 5, the former small, medium, large taken over.
  precondition(BarSize.clamp(10) == 60 && BarSize.clamp(900) == 140 && BarSize.clamp(83) == 85 && BarSize.clamp(.nan) == 100)
  precondition([36, 44, 56].map { BarSize.percent(stored: 0, old: $0) } == [80, 100, 125])
  precondition(BarSize.percent(stored: 65, old: 56) == 65)
  precondition(BarSize.scale(100, mouse: false) == 1 && BarSize.scale(100, mouse: true) == 0.9)
  precondition(BarSize.target(44, 1, touch: true) == 44 && BarSize.target(44, 1.4, touch: true) == 44 * 1.4)
  precondition(BarSize.target(44, 0.6, touch: true) == 32 && BarSize.target(44, 0.6, touch: false) == 44 * 0.6)
  precondition(BarSize.target(20, 0.6, touch: true) == 20)

  precondition(WindowSize.parse("") == nil && WindowSize.parse("a,3") == nil && WindowSize.parse("-1,5") == nil)
  let size = CGSize(width: 440, height: 500)
  precondition(WindowSize.parse(WindowSize.text(size)) == size)
  let least = CGSize(width: 300, height: 300), screen = CGSize(width: 1000, height: 700)
  precondition(WindowSize.fit(CGSize(width: 10, height: 9000), min: least, max: screen) == CGSize(width: 300, height: 700))
  // A screen smaller than the minimum wins.
  precondition(WindowSize.fit(size, min: least, max: CGSize(width: 250, height: 250)) == CGSize(width: 250, height: 250))
}
