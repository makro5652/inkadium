import SwiftUI

// Tape covers a spot of the page until somebody taps it. In the file it is an ordinary filled rectangle,
// so apps that do not know it show a closed area. What is uncovered is known only here and is never saved.
// It hides things from view, it does not protect them: the page itself keeps what lies below.
enum Tape {
  static let role = "klebeband"
  static let layer = "Klebeband"  // Not listed anywhere, and unknown layers lie on top of all others.
  static let key = "NWKlebeband"
  static let width = 20.0  // At least, so that a simple line makes a strip.
  static var color: String {
    get { UserDefaults.standard.string(forKey: key) ?? "F2C14E" }
    set { UserDefaults.standard.set(newValue, forKey: key) }
  }
  static func strip(from a: CGPoint, to b: CGPoint) -> Item {
    let (w, h) = (max(width, abs(b.x - a.x)), max(width, abs(b.y - a.y)))
    var t = Item(
      kind: .rect, box: CGRect(x: (a.x + b.x - w) / 2, y: (a.y + b.y - h) / 2, width: w, height: h),
      ink: Ink(color: color, width: 1), fill: color)
    t.role = role
    t.layer = layer
    return t
  }
}
extension Item {
  var isTape: Bool { role == Tape.role && kind == .rect }
}
extension Paint {
  func tape(_ t: Item, open: Bool = false) {
    let c = NSGraphicsContext.current!.cgContext
    c.saveGState()
    defer { c.restoreGState() }
    c.concatenate(t.transform)
    let color = NSColor(hex: t.fill ?? t.ink.color)
    if open {
      // Dark below the colour, so that it can be found on any paper.
      c.setLineDash(phase: 0, lengths: [6, 4])
      for (tone, width) in [(NSColor.black.withAlphaComponent(0.3), 1.6), (color, 0.9)] {
        c.setStrokeColor(tone.cgColor)
        c.stroke(t.box, width: width)
      }
    } else {
      c.setFillColor(color.cgColor)
      c.fill(t.box.insetBy(dx: -0.5, dy: -0.5))
      c.setStrokeColor(NSColor.black.withAlphaComponent(0.16).cgColor)
      c.stroke(t.box, width: 1)
    }
  }
}
extension Board {
  var tapes: [Item] { page.items.filter(\.isTape) }
  var coveringTapes: [Item] { page.items.filter { $0.isTape && !peeled.contains($0.id) } }
  func covered(_ p: CGPoint) -> Bool { page.items.contains { $0.isTape && !peeled.contains($0.id) && $0.hit(p, 0) } }
  // No change to the page: nothing to undo, nothing to save.
  func peel(_ open: Bool, _ ids: [UUID]? = nil) {
    let ids = ids ?? tapes.map(\.id)
    if open { peeled.formUnion(ids) } else { peeled.subtract(ids) }
    canvas?.needsDisplay = true
  }
  @discardableResult func tapTape(_ p: CGPoint) -> Bool {
    guard !reading.picking, let t = page.items.last(where: { $0.isTape && $0.hit(p, 0) }) else { return false }
    peel(!peeled.contains(t.id), [t.id])
    return true
  }
  func exportWithoutTape(_ s: Sheet) {
    var bare = s
    bare.items.removeAll(where: \.isTape)
    export([bare])
  }
}
// What can be read at a place: inside the chosen area and not below tape.
struct Readable {
  var area: CGRect?, tapes: [Item]
  init?(_ area: CGRect?, _ tapes: [Item], _ t: Item) {
    self.area = area
    self.tapes = tapes.filter { $0.bounds.intersects(t.bounds) }
    if area == nil && self.tapes.isEmpty { return nil }
  }
  func contains(_ p: CGPoint) -> Bool { area?.contains(p) != false && !tapes.contains { $0.hit(p, 0) } }
}
