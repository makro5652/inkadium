import SwiftUI

// Paper of new pages and the change between endless paper and A4 sheets. Settings of this device.
enum NewPages {
  static let paper = "NeueSeitenPapier", sheets = "NeueSeitenBlaetter"
  static var storedPaper: Paper { Paper(rawValue: UserDefaults.standard.string(forKey: paper) ?? "") ?? .portrait }
  static var storedSheets: Int { min(10, max(1, UserDefaults.standard.integer(forKey: sheets))) }
}

struct NewPagePickers: View {
  @ObservedObject var m: Board
  var body: some View {
    Picker("Neue Seiten", selection: $m.newPaper) {
      Text("Hochformat").tag(Paper.portrait)
      Text("Querformat").tag(Paper.landscape)
      Text("Endlos").tag(Paper.free)
    }.pickerStyle(.menu)
    Picker("Blätter je neuer Seite", selection: $m.newSheets) {
      ForEach(1...10, id: \.self) { Text($0 == 1 ? "1 Blatt" : "\($0) Blätter").tag($0) }
    }.pickerStyle(.menu).disabled(m.newPaper == .free)
  }
}

extension Sheet {
  // Changes the paper. From endless paper to A4 nothing may end up outside the sheets: content left of
  // or above the first one moves in. False, and nothing changed, if it cannot fit.
  mutating func change(to next: Paper, fixed: Bool) -> Bool {
    if next != .free, !fixed, spread(next) { return true }
    let old = self
    var s = self
    s.paper = next
    if next == .free {
      s.sheets = nil
    } else if old.paper == .free {
      let size = next.size, slack: CGFloat = 24  // Strokes may hang over the edge a little.
      // The heading of an endless page may be wider than the sheet.
      for i in s.items.indices where s.items[i].role == Heading.title && s.items[i].box.maxX > size.width {
        let width = max(70, size.width - s.items[i].box.minX - Heading.left)
        s.items[i].textWidth = width
        s.items[i].box.size = s.items[i].titleSize(s.items[i].styled)
        s.clearDate()
      }
      var all = s.items.reduce(CGRect.null) { $0.union($1.bounds) }
      if !all.isNull {
        let dx = all.minX < -slack ? -all.minX : 0, dy = all.minY < -slack ? -all.minY : 0
        for i in s.items.indices { s.items[i].box = s.items[i].box.offsetBy(dx: dx, dy: dy) }
        all = all.offsetBy(dx: dx, dy: dy)
        if all.maxX > size.width + slack { return false }
      }
      let needed = all.isNull ? 1 : max(1, Int(ceil((all.maxY - slack) / size.height)))
      if needed > (fixed ? 1 : 100) { return false }
      s.count = needed
    } else {
      for k in s.items.indices {
        let i = old.index(at: s.items[k].bounds.midY)
        s.items[k].box.origin.y += CGFloat(i) * (next.size.height - old.paper.size.height)
      }
    }
    self = s
    return true
  }
}

extension Board {
  // The former paper, or the other orientation if the content only fits there.
  private func sheetPaper() -> Paper {
    let wanted = formerPaper[page.id] ?? (newPaper == .landscape ? .landscape : .portrait)
    var s = page
    if s.change(to: wanted, fixed: fixedSheets) { return wanted }
    return wanted == .portrait ? .landscape : .portrait
  }
  func setEndless(_ endless: Bool) {
    guard endless != (page.paper == .free) else { return }
    setPaper(endless ? .free : sheetPaper())
  }
  // Turning the page takes up the hand. On the iPad a chosen pen stays.
  func handAfterTurn() {
    #if !os(macOS)
      if [.pen, .marker, .felt].contains(tool) { return }
    #endif
    tool = .hand
  }
}
