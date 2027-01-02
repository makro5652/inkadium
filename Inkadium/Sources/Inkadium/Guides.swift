import SwiftUI

// Symmetry axes and drawing guides.
enum GuideKind: String, Codable, CaseIterable {
  case none = "Aus"
  case iso = "Isometrisch"
  case one = "Ein Fluchtpunkt"
  case two = "Zwei Fluchtpunkte"
}
enum AidGrip: Equatable {
  case center, turn
  case vanish(Int)
}
// Where the axes and guides of a page lie. Kept on this device, never part of the document.
struct DrawingAids: Codable, Equatable {
  var center: CGPoint?  // Nil: middle of the sheet or of the view.
  var angle = 0.0, segments = 6, handles = true
  var guide = GuideKind.none, vanish = [CGPoint](), align = false

  static let modes = ["Aus", "Links/rechts", "Oben/unten", "Vierfach", "Radial", "Mandala"]
  static let key = "NWZeichenhilfen"
  static func load(_ defaults: UserDefaults = .standard) -> [String: DrawingAids] {
    defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: DrawingAids].self, from: $0) } ?? [:]
  }
  static func store(_ all: [String: DrawingAids], _ defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(all), forKey: key)
  }

  static let isoStep = 10 * 72 / 25.4, slope = tan(Double.pi / 6)
  // Unit vectors a stroke that starts here can follow.
  func directions(at p: CGPoint) -> [CGVector] {
    let upright = CGVector(dx: 0, dy: 1), level = CGVector(dx: 1, dy: 0)
    let c = cos(Double.pi / 6)
    let far = vanish.compactMap { v -> CGVector? in
      let d = hypot(v.x - p.x, v.y - p.y)
      return d < 1 ? nil : CGVector(dx: (v.x - p.x) / d, dy: (v.y - p.y) / d)
    }
    switch guide {
    case .none: return []
    case .iso: return [upright, CGVector(dx: c, dy: 0.5), CGVector(dx: c, dy: -0.5)]
    case .one: return far + [level, upright]
    case .two: return far + [upright]
    }
  }
}

extension Item {
  // Mirrored at a line through the center: the vertical or the horizontal one, turned by an angle.
  private func flipped(vertical: Bool, _ center: CGPoint, _ turn: Double) -> Item {
    var t = self
    let (x, y) = (box.midX - center.x, box.midY - center.y)
    let (u, v) = vertical ? (-x, y) : (x, -y)
    let (c, s) = (cos(2 * turn), sin(2 * turn))
    t.box = box.offsetBy(dx: u * c - v * s - x, dy: u * s + v * c - y)
    let a = 2 * turn - (angle ?? 0)
    if a != 0 || angle != nil { t.angle = a }
    if vertical { t.sx = -(sx ?? 1) } else { t.sy = -(sy ?? 1) }
    return t
  }
  // The stroke and its copies. They only differ in place, rotation and mirroring, so pressure, grain
  // and random parts of a brush stay the same.
  func reflected(_ mode: String, around center: CGPoint, angle turn: Double = 0, segments: Int = 6) -> [Item] {
    func rays() -> [Item] {
      (0..<segments).map { $0 == 0 ? self : around(center, by: 2 * .pi * Double($0) / Double(segments)) }
    }
    let list: [Item]
    switch mode {
    case "Links/rechts": list = [self, flipped(vertical: true, center, turn)]
    case "Oben/unten": list = [self, flipped(vertical: false, center, turn)]
    case "Vierfach":
      let side = flipped(vertical: true, center, turn)
      list = [self, side, flipped(vertical: false, center, turn), side.flipped(vertical: false, center, turn)]
    case "Radial": list = rays()
    case "Mandala": list = rays().flatMap { [$0, $0.flipped(vertical: true, center, turn)] }
    default: list = [self]
    }
    return list.enumerated().map { i, item in
      var t = item
      if i > 0 { t.id = UUID() }
      return t
    }
  }
  // Binds a freehand stroke to one direction. The widths of its points stay.
  mutating func align(along ways: [CGVector]) {
    func far(_ p: CGPoint) -> CGFloat { hypot(p.x - points[0].x, p.y - points[0].y) }
    guard let a = points.first, let b = points.max(by: { far($0) < far($1) }), a != b else { return }
    func along(_ w: CGVector, _ p: CGPoint) -> CGFloat { (p.x - a.x) * w.dx + (p.y - a.y) * w.dy }
    guard let way = ways.max(by: { abs(along($0, b)) < abs(along($1, b)) }) else { return }
    points = points.map {
      let d = along(way, $0)
      return CGPoint(x: a.x + way.dx * d, y: a.y + way.dy * d)
    }
  }
}

extension Board {
  var aid: DrawingAids {
    get { aids[page.id.uuidString] ?? DrawingAids() }
    set { aids[page.id.uuidString] = newValue == DrawingAids() ? nil : newValue }
  }
  func chooseGuide(_ kind: GuideKind) {
    aid.guide = kind
    aid.vanish = canvas?.defaultVanish(kind) ?? []
  }
}

extension Canvas {
  // While a handle is dragged the new place is only known here. The board would rebuild the interface.
  var aids: DrawingAids { aiding?.aids ?? m.aid }
  var guide: GuideKind { m.annotated == nil && !m.privacy ? aids.guide : .none }
  var aligning: Bool { guide != .none && aids.align }
  // The sheet in view, or the view itself on endless paper.
  private var stage: CGRect { m.page.paper == .free ? viewport : m.page.rect(m.page.index(at: world(bounds.center).y)) }
  func defaultVanish(_ kind: GuideKind) -> [CGPoint] {
    let r = stage
    let y = r.minY + r.height * 0.38
    switch kind {
    case .one: return [CGPoint(x: r.midX, y: y)]
    case .two: return [CGPoint(x: r.minX + r.width * 0.04, y: y), CGPoint(x: r.maxX - r.width * 0.04, y: y)]
    default: return []
    }
  }
  func copies(_ t: Item) -> [Item] {
    t.reflected(mirrorMode, around: symmetryCenter, angle: aids.angle, segments: aids.segments)
  }

  // MARK: Handles

  private var axis: Double { aids.angle + (mirrorMode == "Oben/unten" ? 0 : -.pi / 2) }
  // In view coordinates. Those of the symmetry keep a distance, because drawings often start in its center.
  var aidHandles: [(grip: AidGrip, p: CGPoint)] {
    guard aids.handles, m.annotated == nil, !m.privacy, !m.readOnly, ![.hand, .laser].contains(m.tool) else { return [] }
    func place(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * m.scale + m.offset.x, y: p.y * m.scale + m.offset.y) }
    var list = [(grip: AidGrip, p: CGPoint)]()
    if mirrorMode != "Aus" {
      let c = place(symmetryCenter), (x, y) = (84 * cos(axis), 84 * sin(axis))
      list = [(.turn, CGPoint(x: c.x + x, y: c.y + y)), (.center, CGPoint(x: c.x - x, y: c.y - y))]
    }
    if [.one, .two].contains(guide) {
      list += aids.vanish.enumerated().map { (.vanish($0.offset), place($0.element)) }
    }
    return list
  }
  func aidGrip(at p: CGPoint) -> AidGrip? {
    #if os(macOS)
      let reach = 14.0
    #else
      let reach = 22.0
    #endif
    return aidHandles.first { hypot($0.p.x - p.x, $0.p.y - p.y) <= reach }?.grip
  }
  func pressAid(_ grip: AidGrip, again: Bool) {
    guard again else {
      if case .vanish(let i) = grip { aiding = (grip, m.aid, m.aid.vanish[i]) } else { aiding = (grip, m.aid, symmetryCenter) }
      return
    }
    switch grip {
    case .center: m.aid.center = nil
    case .turn: m.aid.angle = 0
    case .vanish(let i): m.aid.vanish[i] = defaultVanish(m.aid.guide)[i]
    }
  }
  func dragAid(_ p: CGPoint) {
    guard let (grip, _, from) = aiding else { return }
    let moved = CGPoint(x: from.x + p.x - start.x, y: from.y + p.y - start.y)
    switch grip {
    case .center: aiding!.aids.center = moved
    case .vanish(let i): aiding!.aids.vanish[i] = moved
    case .turn:
      let step = Double.pi / 12
      let a = atan2(p.y - from.y, p.x - from.x) - (mirrorMode == "Oben/unten" ? 0 : -.pi / 2)
      let near = (a / step).rounded() * step
      // Common angles hold a little, with shift they always do.
      aiding!.aids.angle = remainder(shift || abs(a - near) < 0.04 ? near : a, 2 * .pi)
    }
  }

  // MARK: Drawing. Only ever called for the screen of the person who draws.

  func paintAids(_ c: CGContext) {
    let z = m.scale
    var view = viewport
    if m.page.paper != .free { view = view.intersection(CGRect(origin: .zero, size: m.page.size)) }
    guard !view.isNull else { return }
    c.saveGState()
    defer { c.restoreGState() }
    func lines(_ color: NSColor, _ alpha: CGFloat, _ list: [(CGPoint, CGPoint)]) {
      c.setStrokeColor(color.withAlphaComponent(alpha).cgColor)
      for (a, b) in list {
        c.move(to: a)
        c.addLine(to: b)
      }
      c.strokePath()
    }
    func reach(_ p: CGPoint) -> Double { view.corners.map { hypot($0.x - p.x, $0.y - p.y) }.max()! }
    func ray(_ p: CGPoint, _ a: Double, from r: Double = 0) -> (CGPoint, CGPoint) {
      let far = max(r, reach(p))
      return (CGPoint(x: p.x + r * cos(a), y: p.y + r * sin(a)), CGPoint(x: p.x + far * cos(a), y: p.y + far * sin(a)))
    }
    c.setLineWidth(0.7 / z)
    if guide == .iso {
      var step = DrawingAids.isoStep
      while step * z < 16 { step *= 2 }
      let (k, wide) = (DrawingAids.slope, step * cos(Double.pi / 6))
      var list = stride(from: ceil(view.minX / wide) * wide, through: view.maxX, by: wide).map {
        (CGPoint(x: $0, y: view.minY), CGPoint(x: $0, y: view.maxY))
      }
      for k in [k, -k] {
        let ends = [view.minY - k * view.minX, view.minY - k * view.maxX, view.maxY - k * view.minX, view.maxY - k * view.maxX]
        for y in stride(from: ceil(ends.min()! / step) * step, through: ends.max()!, by: step) {
          list.append((CGPoint(x: view.minX, y: y + k * view.minX), CGPoint(x: view.maxX, y: y + k * view.maxX)))
        }
      }
      lines(.systemTeal, 0.4, list)
    } else if guide != .none {
      let middle = stage.center
      for (i, v) in aids.vanish.enumerated() {
        // A point far away needs a denser fan, or hardly a line would cross the sheet.
        var n = 48
        while n < 768, 2 * .pi * hypot(v.x - middle.x, v.y - middle.y) / Double(n) > 60 { n *= 2 }
        let step = 2 * .pi / Double(n)
        lines(i == 0 ? .systemTeal : .systemOrange, 0.4, (0..<n).map { ray(v, Double($0) * step, from: 4 / z / step) })
      }
      if let a = aids.vanish.first, let b = aids.vanish.last {
        let way = a == b ? 0 : atan2(b.y - a.y, b.x - a.x)
        c.setLineWidth(1.2 / z)
        lines(.systemTeal, 0.8, [ray(a, way), ray(a, way + .pi)])
      }
    }
    if mirrorMode != "Aus" {
      c.setLineWidth(1 / z)
      c.setLineDash(phase: 0, lengths: [6 / z, 4 / z])
      let n = mirrorMode == "Radial" ? aids.segments : mirrorMode == "Mandala" ? 2 * aids.segments : mirrorMode == "Vierfach" ? 4 : 2
      lines(.systemTeal, 0.75, (0..<n).map { ray(symmetryCenter, axis + 2 * .pi * Double($0) / Double(n)) })
    }
  }
  // In view coordinates and not clipped to the sheet, because vanishing points often lie beside it.
  func paintAidHandles(_ c: CGContext) {
    for (grip, p) in aidHandles {
      let r = CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)
      c.setFillColor(NSColor.white.cgColor)
      c.setStrokeColor((grip == .vanish(1) ? NSColor.systemOrange : .systemTeal).cgColor)
      c.setLineWidth(2)
      c.fillEllipse(in: r)
      c.strokeEllipse(in: r)
      if grip == .turn {
        c.addArc(center: p, radius: 5, startAngle: -0.4, endAngle: 4.2, clockwise: false)
      } else {
        c.addLines(between: [CGPoint(x: p.x - 5, y: p.y), CGPoint(x: p.x + 5, y: p.y)])
        c.addLines(between: [CGPoint(x: p.x, y: p.y - 5), CGPoint(x: p.x, y: p.y + 5)])
      }
      c.strokePath()
    }
  }
}
