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
  // Nothing lies beside the sheets. Endless paper has room for everything.
  var onSheets: Bool {
    paper == .free || items.allSatisfy { CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains($0.bounds) }
  }
  // Changes the paper. Nothing may end up outside the sheets and nothing is scaled: what does not fit
  // where it is moves in or on to a further sheet. False, and nothing changed, if that cannot be done.
  // Endless paper keeps its number of sheets for the way back, also over a restart and on other devices.
  mutating func change(to next: Paper, fixed: Bool) -> Bool {
    if next == paper { return true }
    var s = self
    if next == .free {
      s.paper = next
      self = s
      return true
    }
    let size = next.size, column = paper == .free, height = paper.size.height, kept = column ? count : 1
    let frames = Set(s.items.indices.filter { s.items[$0].kind == .frame })
    // A heading may be wider than the new sheet.
    for i in s.items.indices where s.items[i].role == Heading.title && s.items[i].bounds.maxX > size.width + 0.5 {
      let width = max(70, size.width - max(0, s.items[i].box.minX) - Heading.left)
      s.items[i].textWidth = width
      s.items[i].box.size = s.items[i].titleSize(s.items[i].styled)
      s.clearDate()
    }
    // Printouts of an endless page get a sheet each if they do not already lie on one.
    let cut = column && !fixed && s.printouts.contains { p in
      let i = Int(max(0, p.bounds.minY) / size.height)
      return !CGRect(x: 0, y: CGFloat(i) * size.height, width: size.width, height: size.height).insetBy(dx: -0.5, dy: -0.5).contains(p.bounds)
    }
    // Print frames would stay behind.
    if cut && !frames.isEmpty { return false }
    if cut {
      var p = s
      if p.spread(next), zip(p.items, s.items).allSatisfy({ $0.sx == $1.sx && $0.sy == $1.sy }) {
        p.count = max(p.count, kept)
        self = p
        return true
      }
    }
    // What belongs together moves together, also across the edge between two sheets.
    let old = s.items
    var sources = [[(members: [Int], box: CGRect)]](repeating: [], count: column ? 1 : count)
    for unit in s.pieces(frames, [], limit: min(600, size.height)) {
      let i = column ? 0 : index(at: unit.box.midY)
      sources[i].append((unit.members, unit.box.offsetBy(dx: 0, dy: -CGFloat(i) * height)))
    }
    var at = 0  // The first new sheet of each old one. Empty sheets keep theirs.
    for (i, units) in sources.enumerated() {
      let all = units.reduce(CGRect.null) { $0.union($1.box) }
      // An endless page may run on over the edges between sheets.
      func fits(_ r: CGRect) -> Bool {
        r.isNull || r.minX >= -0.5 && r.minY >= -0.5 && r.maxX <= size.width + 0.5 && (column || r.maxY <= size.height + 0.5)
      }
      var moves = units.map { _ in CGPoint.zero }, used = 1
      var low = all.isNull ? 0 : all.maxY
      if !units.allSatisfy({ fits($0.box) }) {
        // Print frames would stay behind.
        if !frames.isEmpty { return false }
        let shift = CGPoint(x: max(0, -all.minX), y: max(0, -all.minY))
        if column && all.maxX + shift.x <= size.width + 0.5 {
          moves = units.map { _ in shift }
          low += shift.y
        } else {
          guard let flow = Self.flow(units.map(\.box), size) else { return false }
          (moves, used) = (flow.moves, flow.sheets)
          low = 0
        }
      }
      if column { used = max(used, Int(ceil((low - 0.5) / size.height))) }
      for (unit, move) in zip(units, moves) {
        for k in unit.members {
          s.items[k].box = s.items[k].box.offsetBy(dx: move.x, dy: move.y + CGFloat(at) * size.height - CGFloat(i) * height)
        }
      }
      // Frames stay on their sheet.
      for k in frames where !column && index(at: s.items[k].bounds.midY) == i {
        s.items[k].box.origin.y += CGFloat(at) * size.height - CGFloat(i) * height
      }
      at += used
    }
    let most = fixed ? (column ? 1 : count) : 100
    guard at <= most else { return false }
    // A frame and what it shows go the same way, or nothing changes.
    func way(_ k: Int) -> CGPoint { CGPoint(x: s.items[k].box.minX - old[k].box.minX, y: s.items[k].box.minY - old[k].box.minY) }
    for f in frames {
      for k in old.indices where old[k].bounds.intersects(old[f].bounds) {
        if hypot(way(k).x - way(f).x, way(k).y - way(f).y) > 0.5 { return false }
      }
    }
    s.paper = next
    s.count = min(most, max(at, kept))
    self = s
    return true
  }
  // Puts boxes, from top to bottom, onto sheets of this size. A box keeps its place beside the others
  // where it can, moves in from the side, and goes below what it would cover. Nil: one is too large.
  private static func flow(_ boxes: [CGRect], _ size: CGSize) -> (moves: [CGPoint], sheets: Int)? {
    var moves = boxes.map { _ in CGPoint.zero }, sheet = 0, shift: CGFloat = 0
    var placed = [(new: CGRect, old: CGRect)]()
    for k in boxes.indices.sorted(by: { (boxes[$0].minY, boxes[$0].minX) < (boxes[$1].minY, boxes[$1].minX) }) {
      let r = boxes[k]
      guard r.width <= size.width + 0.5 && r.height <= size.height + 0.5 else { return nil }
      let x = max(0, min(r.minX, size.width - r.width))
      var y = max(0, r.minY - shift)
      while true {
        if y + r.height > size.height + 0.5 {
          sheet += 1
          placed = []
          y = max(0, min(36, size.height - r.height))
          shift = r.minY - y
        }
        let new = CGRect(x: x, y: y, width: r.width, height: r.height)
        guard let hit = placed.first(where: { $0.new.intersects(new) && !$0.old.intersects(r) }) else {
          placed.append((new, r))
          break
        }
        y = hit.new.maxY + 4
      }
      moves[k] = CGPoint(x: x - r.minX, y: y - r.minY + CGFloat(sheet) * size.height)
    }
    return (moves, sheet + 1)
  }
}

extension Board {
  // The former paper, else that of new pages. The other orientation if the content only fits there.
  private func sheetPaper() -> Paper {
    let wanted = formerPaper[page.id] ?? (newPaper == .landscape ? .landscape : .portrait)
    let order: [Paper] = [wanted, wanted == .portrait ? .landscape : .portrait]
    func works(_ p: Paper) -> Bool {
      var s = page
      return s.change(to: p, fixed: fixedSheets)
    }
    // The heading is narrowed to fit, it does not decide.
    let width = page.items.filter { $0.role != Heading.title && $0.role != Heading.date }.reduce(0) { max($0, $1.bounds.maxX) }
    return order.first { width <= $0.size.width + 0.5 && works($0) } ?? order.first(where: works) ?? wanted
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
