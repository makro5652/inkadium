import SwiftUI

enum BrushTip: String, Codable, CaseIterable {
  case nib = "Tusche"
  case reed = "Bandzug"
  case ribbon = "Doppelspur"
  case bristle = "Borsten"
  case charcoal = "Kohle"
  case chalk = "Kreide"
  case wash = "Lasur"
  case air = "Airbrush"
  case spray = "Sprühfarbe"
  case dot = "Perlen"
  case dash = "Striche"
  case star = "Sterne"
  case cross = "Kreuze"
  case hatch = "Schraffur"
  case glow = "Licht"
  case wave = "Welle"

  var style: Ink {
    let sizes: [BrushTip: Double] = [
      .nib: 6, .reed: 14, .ribbon: 10, .bristle: 20, .charcoal: 14, .chalk: 12, .air: 42, .wash: 36,
      .spray: 38, .star: 24, .glow: 21, .dash: 8, .wave: 14,
    ]
    var ink = Ink(
      width: sizes[self] ?? 12, smooth: 36, nib: "studio", presetTool: .pen, pressure: true)
    ink.tip = self
    ink.opacity = self == .wash ? 0.47 : self == .air ? 0.72 : 1
    ink.spacing = [.dash, .star, .dot, .cross].contains(self) ? 1.32 : self == .hatch ? 0.46 : 0.17
    ink.texture = 0.58
    ink.taper = self == .nib ? 0.65 : 0
    return ink
  }
}
struct BrushPoint {
  var p: CGPoint, angle: CGFloat, radius: CGFloat, distance: CGFloat, index: Int
  var edge = false  // First or last point of a piece, off the regular grid.
}

// Sample by distance, independent of the event rate. Limit work on very long strokes.
extension Item {
  func brushSamples(_ pts: [CGPoint]) -> [BrushPoint] {
    guard let first = pts.first else { return [] }
    let w = max(0.001, ink.width)
    let step = max(w * max(0.05, ink.spacing ?? 0.17), 0.24)
    var distances: [CGFloat] = [0]
    for (a, b) in zip(pts, pts.dropFirst()) {
      distances.append(distances.last! + hypot(b.x - a.x, b.y - a.y))
    }
    let length = distances.last!
    guard length.isFinite else { return [] }
    if length < 0.00001 {
      return [.init(p: first, angle: 0, radius: w * 0.5, distance: 0, index: 0)]
    }
    // Pieces of an erased stroke keep sampling on the grid of the original stroke.
    let offset = CGFloat(strokeStart ?? 0)
    let total = max(CGFloat(strokeLength ?? 0), offset + length)
    let interval = max(step, total / 4096)
    let discrete = BrushVariant(ink)?.discrete
      ?? ink.tip.map { [.dot, .dash, .cross, .star, .spray, .hatch].contains($0) } ?? false
    let epsilon = interval * 0.0001
    var stops = [(CGFloat, Int)]()
    if discrete {
      var n = Int(ceil((offset - epsilon) / interval))
      while CGFloat(n) * interval <= offset + length + epsilon {
        stops.append((min(length, max(0, CGFloat(n) * interval - offset)), n))
        n += 1
      }
    } else {
      var n = Int(floor((offset + epsilon) / interval))
      stops.append((0, n))
      n += 1
      while CGFloat(n) * interval < offset + length - epsilon {
        stops.append((CGFloat(n) * interval - offset, n))
        n += 1
      }
      stops.append((length, n))
    }
    var result = [BrushPoint]()
    result.reserveCapacity(stops.count)
    var i = 1
    let pressure = tiltWidths?.count == pts.count ? tiltWidths : nil
    let taperLength = max(0.001, min(total * 0.36, w * 3))
    let curve = StrokeCurve(pts)
    for (d, n) in stops {
      while i + 1 < pts.count && (distances[i] < d || distances[i] == distances[i - 1]) { i += 1 }
      let f = min(1, max(0, (d - distances[i - 1]) / max(0.000001, distances[i] - distances[i - 1])))
      let (p, angle) = curve.at(i, f)
      let force = (pressure?[i - 1] ?? 1) * (1 - f) + (pressure?[i] ?? 1) * f
      let global = offset + d
      let edge = min(1, max(0, min(global, total - global)) / taperLength)
      let taper = 1 - (1 - edge) * (ink.taper ?? 0)
      result.append(
        .init(
          p: p, angle: angle,
          radius: w * 0.5 * max(0.05, min(1.5, force)) * max(0.05, taper), distance: global,
          index: n, edge: !discrete && abs(CGFloat(n) * interval - global) > epsilon * 2))
    }
    return result
  }
  var closedPath: CGPath? {
    if kind == .rect { return CGPath(rect: box, transform: nil) }
    if kind == .oval { return CGPath(ellipseIn: box, transform: nil) }
    guard isStroke || kind == .line, points.count >= 4, let a = points.first, let b = points.last,
      hypot(a.x - b.x, a.y - b.y) <= max(4, ink.width * 0.6)
    else { return nil }
    let path = CGMutablePath()
    let shift = CGAffineTransform(translationX: box.minX, y: box.minY)
    if isStroke {
      path.addPath(StrokeCurve(filtered).path, transform: shift)
    } else {
      path.addLines(between: filtered, transform: shift)
    }
    path.closeSubpath()
    return path
  }
}

struct Grain {
  var state: UInt64
  // Seeded per sample, so erasing one part never changes the grain elsewhere.
  init(_ index: Int) {
    state = (UInt64(bitPattern: Int64(index)) &+ 1) &* 0x9E37_79B9_7F4A_7C15
    state = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
    state ^= state >> 27
  }
  mutating func next() -> CGFloat {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return CGFloat(state >> 40) / 16_777_216
  }
}

// Smooth random curve, the same for every piece of a stroke.
private func drift(_ x: CGFloat, _ lane: Int) -> CGFloat {
  let i = Int(floor(x))
  func value(_ i: Int) -> CGFloat {
    var g = Grain(i &* 8191 &+ lane &* 131)
    return g.next()
  }
  let f = x - floor(x)
  let s = f * f * (3 - 2 * f)
  return value(i) * (1 - s) + value(i + 1) * s
}

extension BrushVariant {
  // The coats from bottom to top and how wide each one is. `more` grows as the grain gets finer.
  fileprivate func coats(_ more: CGFloat) -> ([BrushGeometry.Coat], [CGFloat]) {
    typealias Coat = BrushGeometry.Coat
    switch self {
    case .graphite:
      return ([Coat(alpha: 0.28), Coat(alpha: 0.55, paper: 0.42 * more), Coat(alpha: 0.65, paper: 0.6 * more)], [0.9, 1, 0.66])
    case .crayon:
      return ([Coat(alpha: 0.3), Coat(alpha: 0.55, paper: 0.5 * more), Coat(alpha: 0.85, paper: 0.66 * more)], [])
    case .softCharcoal: return ([Coat(alpha: 0.5, paper: 0.5 * more), Coat(alpha: 0.85, paper: 0.36 * more)], [0.98, 0.78])
    case .sanguine: return ([0.42, 0.6, 0.78].map { Coat(alpha: 0.9, paper: $0 * more) }, [])
    case .inkBrush: return ([Coat(), Coat(alpha: 0.92, lift: true)], [])
    case .gel: return ([Coat(tone: -0.35), Coat(), Coat(alpha: 0.6, white: true)], [])
    case .dryBrush: return ([Coat(alpha: 0.7, paper: 0.6 * more), Coat(alpha: 0.95, paper: 0.8 * more)], [])
    case .gouache: return ([Coat(), Coat(alpha: 0.55, tone: 0.22), Coat(alpha: 0.5, tone: -0.2)], [])
    case .oil: return ([Coat(), Coat(alpha: 0.6, tone: -0.42), Coat(alpha: 0.7, tone: 0.5)], [])
    case .watercolor:
      return ([Coat()] + [0.15, 0.14, 0.13].map { Coat(alpha: $0, lift: true) }, [1, 0.95, 0.87, 0.74])
    case .pastel:
      return ([Coat(alpha: 0.85, paper: 0.72 * more), Coat(alpha: 0.9, paper: 0.52 * more), Coat(alpha: 0.75, paper: 0.26 * more, tone: 0.38)], [1, 0.82, 0.9])
    case .sponge: return ([Coat(paper: 0.62 * more), Coat(alpha: 0.9, lift: true)], [])
    case .smoke: return ([], [])
    case .halftone: return ([0.16, 0.36, 0.62].map { Coat(paper: $0 * more) }, [1, 0.8, 0.5])
    case .neon: return ([Coat(), Coat(tone: 0.8)], [0.23, 0.1])
    case .glitter: return ([Coat(), Coat(tone: 0.6)], [])
    case .leaves: return ([Coat(), Coat(tone: 0.5)], [])
    case .grass: return ([Coat(tone: -0.3), Coat(), Coat(tone: 0.28)], [])
    case .contour: return ([Coat(), Coat(lift: true)], [])
    case .pointed, .splatter, .crosshatch: return ([Coat()], [1])
    }
  }
  // Share of paper left uncovered by soft dabs. Nil: no dabs.
  fileprivate var soft: CGFloat? {
    switch self {
    case .softCharcoal: return 0.72
    case .pastel: return 0.7
    case .watercolor: return 0.8
    case .smoke: return 0.2
    case .neon: return 0.5
    default: return nil
    }
  }
  fileprivate func dab(_ s: BrushPoint) -> BrushPoint {
    var q = s
    switch self {
    case .smoke:
      var random = Grain(s.index)
      let (far, a) = (random.next() * 0.6, random.next() * 2 * CGFloat.pi)
      q.p.x += far * s.radius * cos(a)
      q.p.y += far * s.radius * sin(a)
      q.radius *= 0.3 + 0.55 * random.next()
    case .watercolor, .neon: q.radius *= 1.35
    default: q.radius *= 1.1
    }
    return q
  }
}

final class BrushGeometry {
  // One coat of colour. Paper lets it through only in part, lifting takes colour away again.
  struct Coat {
    var alpha: CGFloat = 1, paper: CGFloat?, lift = false, white = false
    var tone = 0.0, shade = 2  // Lighter or darker than the ink, and one of the jittered colours.
  }
  let points: [CGPoint], widths: [Double]?, style: Ink
  let start: Double?, length: Double?, grain: CGPoint?
  // Each layer consists of short path sections. Filling one huge path with thousands of
  // overlapping parts is far slower than filling many small ones.
  let layers: [[CGPath]]
  let coats: [Coat]
  // Soft dabs of colour below the layers.
  let dabs: [BrushPoint], flow: CGFloat
  let cost: Int
  // Side of one grain in points (256 grains have to fill whole points), and how unevenly pigment dries.
  private let tooth: CGFloat, mottle: CGFloat
  // How much larger the spots of pigment are, and which paper the coats lie on.
  private let blotch: CGFloat, paper: BrushTexture.Paper
  private let variant: BrushVariant?
  // Needs blending that a PDF does not know, so exports get a finely resolved image.
  var painterly: Bool {
    mottle > 0 || !dabs.isEmpty || coats.contains { $0.paper != nil || variant != nil && $0.lift }
  }

  init(_ item: Item) {
    points = item.points
    widths = item.tiltWidths
    style = item.ink
    start = item.strokeStart
    length = item.strokeLength
    grain = item.grain
    let tip = style.tip
    let texture = CGFloat(style.texture ?? 0.58)
    let more = 1.35 - 0.6 * texture
    var mottle: CGFloat = 0, tooth: CGFloat = 0.5
    let scales: [CGFloat]  // Width of each coat.
    let variant = BrushVariant(style)
    self.variant = variant
    blotch = variant == .watercolor || variant == .smoke ? 1.25 : 0.625
    switch variant {
    case .halftone: paper = .screen
    case .softCharcoal, .pastel, .sponge: paper = .rough
    default: paper = .fine
    }
    var coats: [Coat]
    if let variant {
      (coats, scales) = variant.coats(more)
      switch variant {
      case .graphite: tooth = 0.375
      case .crayon: tooth = 0.3125
      case .dryBrush: tooth = 0.625
      // Eight cells fill the tile. Whole points keep it in step with the pixels.
      case .halftone: tooth = max(2, (style.width / 7).rounded()) / 32
      case .watercolor, .smoke: mottle = texture
      default: break
      }
    } else {
    switch tip {
    case nil where style.nib == "pencil":
      tooth = 0.3125
      scales = [1.12, 0.74]
      coats = [Coat(alpha: 0.62, paper: 0.55), Coat(alpha: 0.8, paper: 0.8)]
    case .chalk:
      scales = [1, 0.88, 0.7]
      coats = [0.26, 0.52, 0.72].map { Coat(paper: $0 * more) }
    case .charcoal:
      scales = [0.94, 1, 0.8, 0.52]
      coats =
        [Coat(alpha: 0.42, paper: 0.85)] + [0.2, 0.4, 0.58].map { Coat(alpha: 0.85, paper: $0 * more) }
    case .wash:
      // Pigment gathers at the rim, so the inside is thinned step by step.
      mottle = texture
      scales = [1] + (1...8).map { 1 - CGFloat($0) * 0.045 }
      coats = [Coat()] + (1...8).map { _ in Coat(alpha: 0.075, lift: true) }
    case .bristle:
      scales = [1, 1, 1, 1]
      coats = [Coat(alpha: 0.2), Coat(alpha: 0.45), Coat(alpha: 0.7), Coat(alpha: 0.95)]
    case .spray:
      scales = [1, 1, 1]
      coats = [Coat(alpha: 0.35), Coat(alpha: 0.65), Coat(alpha: 0.95)]
    case .glow:
      scales = [0.38, 0.17]
      coats = [Coat(alpha: 0.85), Coat(white: true)]
    case .air:
      scales = []
      coats = []
    default:
      scales = [1]
      coats = [Coat()]
    }
    }
    // Every jittered colour gets its own set of coats.
    let plain = coats.count
    let tinted = (style.hueJitter ?? 0) > 0 && style.stamps && tip != .air && tip != .glow
    if tinted {
      coats = (0..<Jitter.shades).flatMap { shade in
        coats.map { coat in
          var coat = coat
          coat.shade = shade
          return coat
        }
      }
    }
    let home = tinted ? 2 * plain : 0
    var shift = home
    self.coats = coats
    self.mottle = mottle
    self.tooth = tooth
    var paths = coats.map { _ in CGMutablePath() }
    var sections = coats.map { _ in [CGPath]() }
    let samples = tip == nil ? item.penSamples : item.brushSamples(item.filtered)
    cost = samples.count * (paths.count * 240 + 220)
    let jitters = style.stamps
    func stamp(_ s: BrushPoint) -> BrushPoint { jitters ? Jitter(s.index).move(s, item.ink) : s }
    let soft = variant?.soft ?? (tip == .air ? 0.1 : tip == .glow ? 0.16 : nil)
    if let soft {
      dabs = variant.map { v in samples.map { v.dab(stamp($0)) } } ?? samples.map(stamp)
      // The regular distance. First and last step are shorter and differ after erasing.
      let gap = samples.count > 3
        ? samples[2].distance - samples[1].distance
        : variant != nil && samples.count == 1
          ? style.width : style.width * CGFloat(style.spacing ?? 0.17)
      flow = 1 - pow(soft, min(1, gap / max(0.001, style.width) * 2))
    } else {
      dabs = []
      flow = 1
    }
    struct Lane {
      var p: CGPoint, r: CGFloat, layer: Int, angle: CGFloat?, left = CGPoint.zero, right = CGPoint.zero
    }
    var lanes = [Int: Lane]()
    var section = false
    let ground = 99  // Paint between the bristles. Its ends are straight.
    func disk(_ k: Int, _ p: CGPoint, _ r: CGFloat) {
      paths[k + shift].addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
    }
    func quad(_ k: Int, _ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) {
      paths[k + shift].addLines(between: [a, b, c, d])
      paths[k + shift].closeSubpath()
    }
    // Any outline. All of them turn the same way round, otherwise overlaps would cancel out.
    func shape(_ k: Int, _ corners: [CGPoint]) {
      var area: CGFloat = 0
      for (a, b) in zip(corners, corners.dropFirst() + corners.prefix(1)) { area += a.x * b.y - b.x * a.y }
      paths[k + shift].addLines(between: area < 0 ? corners.reversed() : corners)
      paths[k + shift].closeSubpath()
    }
    // A band of changing width with round ends. Neighbours share their edge.
    func strand(_ lane: Int, _ layer: Int, _ p: CGPoint, _ r: CGFloat) {
      guard var a = lanes[lane] else {
        lanes[lane] = Lane(p: p, r: r, layer: layer, angle: nil)
        return
      }
      guard hypot(p.x - a.p.x, p.y - a.p.y) > 0.0001 else { return }
      let angle = atan2(p.y - a.p.y, p.x - a.p.x)
      let n = CGPoint(x: sin(angle), y: -cos(angle))
      let turn = a.angle.map { abs(remainder(angle - $0, 2 * .pi)) } ?? .infinity
      if turn > 0.4 {
        a.left = CGPoint(x: a.p.x + n.x * a.r, y: a.p.y + n.y * a.r)
        a.right = CGPoint(x: a.p.x - n.x * a.r, y: a.p.y - n.y * a.r)
      }
      if section || turn > 0.4 && (lane != ground || a.angle != nil) { disk(layer, a.p, a.r) }
      let left = CGPoint(x: p.x + n.x * r, y: p.y + n.y * r)
      let right = CGPoint(x: p.x - n.x * r, y: p.y - n.y * r)
      quad(layer, a.left, left, right, a.right)
      lanes[lane] = Lane(p: p, r: r, layer: layer, angle: angle, left: left, right: right)
    }
    var broad: (CGPoint, CGPoint)?
    for (number, sample) in samples.enumerated() {
      section = number > 0 && number % (variant == .sponge ? 8 : 40) == 0
      if section {
        for k in paths.indices where !paths[k].isEmpty {
          sections[k].append(paths[k])
          paths[k] = CGMutablePath()
        }
      }
      let s = stamp(sample)
      if tinted { shift = Jitter(s.index).shade * plain }
      let r = s.radius
      var random = Grain(s.index)
      func point(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
        CGPoint(
          x: s.p.x + r * (along * cos(s.angle) - across * sin(s.angle)),
          y: s.p.y + r * (along * sin(s.angle) + across * cos(s.angle)))
      }
      let way = s.distance / max(0.01, style.width)
      if let variant {
        func curve(_ x: CGFloat, _ lane: Int) -> CGFloat { drift(way * x, lane) }
        // Hairs side by side. Each has its own width, zero where it has run dry.
        func hairs(_ n: Int, _ spread: CGFloat, _ wander: CGFloat, _ size: (Int) -> (Int, CGFloat)) {
          for i in 0..<n {
            let (layer, width) = size(i)
            let place = (CGFloat(i) / CGFloat(n - 1) * 2 - 1) * spread
            strand(i, layer, point(0, place + (curve(0.4, i + 40) - 0.5) * wander), r * max(0, width))
          }
        }
        switch variant {
        case .graphite, .softCharcoal, .pastel, .halftone:
          for k in scales.indices { strand(k, k, s.p, r * scales[k]) }
        case .crayon:
          strand(ground, 0, s.p, r * 0.97)
          strand(50, 1, s.p, r)
          hairs(6, 0.8, 0.2) { i in (2, 0.05 + 0.16 * curve(0.5, i)) }
        case .sanguine:
          hairs(9, 0.9, 0.05) { i in (i * 4 % 3, 0.06 + 0.1 * curve(0.3, i)) }
        case .inkBrush:
          // Pressure counts twice. The further the way, the more hairs leave gaps.
          let force = r * 2 / max(0.01, style.width)
          let wide = r * pow(max(0.05, force), 0.45)
          strand(50, 0, s.p, wide)
          for i in 0..<9 {
            let dry = curve(0.28, i) + min(0.5, way * 0.016) - 0.78
            let place = (CGFloat(i) - 4) * 0.2 + (curve(0.5, i + 40) - 0.5) * 0.14
            strand(i, 1, CGPoint(x: s.p.x - sin(s.angle) * wide * place, y: s.p.y + cos(s.angle) * wide * place),
              wide * min(0.075, max(0, dry * 0.28)))
          }
        case .gel:
          let wet = r * (0.92 + 0.1 * curve(0.5, 1))
          strand(0, 0, s.p, wet)
          strand(1, 1, s.p, wet * 0.76)
          // The gloss always lies towards the top left.
          strand(2, 2, CGPoint(x: s.p.x - wet * 0.25, y: s.p.y - wet * 0.3), wet * (0.08 + 0.12 * curve(0.9, 2)))
        case .pointed:
          // Hairlines sideways and upwards, swelling on the way down.
          let down = samples.count == 1 ? 0.5 : max(0, sin(s.angle))
          strand(0, 0, s.p, r * (0.1 + 0.9 * pow(down, 1.25)))
        case .dryBrush:
          hairs(18, 0.96, 0.1) { i in
            let wet = drift(way * 0.7 + CGFloat(i) * 7.3, i) * 1.7 - 0.25 - texture * 0.5 - min(0.25, way * 0.008)
            return (i * 5 % 2, (0.035 + 0.05 * drift(CGFloat(i) * 3.7, 77)) * min(1, max(way == 0 ? 0.5 : 0, wet * 3)))
          }
        case .gouache:
          strand(ground, 0, s.p, r * (0.88 + 0.06 * curve(1.1, 90)))
          for (i, side) in [-0.8, 0.8].enumerated() {
            strand(50 + i, 0, point(0, side), r * (0.08 + 0.13 * curve(1.9, 80 + i)))
          }
          hairs(9, 0.76, 0.12) { i in
            (1 + i % 2, 0.13 * min(1, max(0, curve(0.22, i) * 1.8 - 0.55)))
          }
        case .oil:
          strand(ground, 0, s.p, r * 0.9)
          // Ridges of thick paint: every furrow has a lit edge beside it.
          for i in 0..<7 {
            let place = (CGFloat(i) - 3) * 0.27 + (curve(0.45, i + 40) - 0.5) * 0.22
            let deep = 0.018 + 0.075 * curve(0.5, i)
            strand(i, 1, point(0, place), r * deep)
            strand(i + 10, 2, point(0, place - deep - 0.035), r * (0.012 + 0.05 * curve(0.7, i + 10)))
            strand(i + 20, 0, point(0, (CGFloat(i) - 3) * 0.31), r * (0.03 + 0.06 * curve(0.6, i + 20)))
          }
        case .watercolor:
          let p = point(0, (curve(0.5, 3) - 0.5) * 0.3)
          let edge = r * (0.72 + 0.34 * curve(1.3, 1))
          for k in scales.indices { strand(k, k, p, edge * scales[k]) }
          if s.index % 11 == 3, !s.edge {
            let side: CGFloat = random.next() < 0.5 ? -1 : 1
            disk(0, point(random.next() - 0.5, side * (1.05 + 0.3 * random.next())), r * (0.02 + 0.07 * random.next()))
          }
        case .sponge:
          // Patches of foam, then pores that stay open.
          for k in 0..<16 {
            let pore = k >= 7
            let (far, a) = (sqrt(random.next()) * (pore ? 0.9 : 0.7), random.next() * 2 * .pi)
            let size = random.next()
            disk(pore ? 1 : 0, point(far * cos(a), far * sin(a)), r * (pore ? 0.03 + 0.12 * size * size : 0.18 + 0.2 * size))
          }
        case .splatter:
          for _ in 0..<9 {
            let (far, a) = (pow(random.next(), 0.7) * 1.35, random.next() * 2 * .pi)
            let size = 0.025 + 0.24 * pow(random.next(), 5)
            let p = point(far * cos(a), far * sin(a))
            disk(0, p, r * size)
            // Fast drops leave a tail that points outwards.
            if random.next() < 0.4 {
              let long = size * (1.6 + 2.2 * random.next())
              let way = a + s.angle
              shape(0, [
                CGPoint(x: p.x - sin(way) * r * size * 0.9, y: p.y + cos(way) * r * size * 0.9),
                CGPoint(x: p.x + sin(way) * r * size * 0.9, y: p.y - cos(way) * r * size * 0.9),
                CGPoint(x: p.x + cos(way) * r * long, y: p.y + sin(way) * r * long),
              ])
            }
          }
        case .smoke: break
        case .neon:
          // Two tubes side by side. They stay calm, only their shine is jittered.
          for side in [0, 1] {
            let away = sample.radius * (side == 0 ? -0.46 : 0.46)
            let p = CGPoint(x: sample.p.x - sin(sample.angle) * away, y: sample.p.y + cos(sample.angle) * away)
            for k in scales.indices { strand(side * 2 + k, k, p, sample.radius * scales[k]) }
          }
        case .glitter:
          for k in 0..<5 {
            let center = point((random.next() - 0.5) * 1.3, (random.next() - 0.5) * 1.9)
            let size = r * (k == 0 ? 0.35 + 0.45 * random.next() : 0.04 + 0.16 * pow(random.next(), 2))
            let turn = s.angle - sample.angle + (random.next() - 0.5) * 0.3
            func rays(_ layer: Int, _ size: CGFloat) {
              shape(layer, (0..<8).map { j in
                let a = CGFloat(j) * .pi / 4 + turn
                let far = size * (j % 2 == 0 ? (j % 4 == 0 ? 0.72 : 1) : 0.17)
                return CGPoint(x: center.x + cos(a) * far, y: center.y + sin(a) * far)
              })
            }
            rays(0, size)
            if k == 0 { rays(1, size * 0.5) }
          }
        case .crosshatch:
          for side in [-1.0, 1.0] {
            let a = side * 0.9 + (random.next() - 0.5) * 0.14
            let (front, back) = (0.72 + 0.28 * random.next(), 0.72 + 0.28 * random.next())
            let (x, y) = (cos(a), sin(a))
            let (thick, thin) = (0.055, 0.02)
            shape(0, [
              point(x * front - y * thin, y * front + x * thin), point(x * front + y * thin, y * front - x * thin),
              point(-x * back * 0.3 + y * thick, -y * back * 0.3 - x * thick),
              point(-x * back + y * thin, -y * back - x * thin), point(-x * back - y * thin, -y * back + x * thin),
              point(-x * back * 0.3 - y * thick, -y * back * 0.3 + x * thick),
            ])
          }
        case .leaves:
          let turned = shift
          shift = home
          strand(ground, 0, sample.p, sample.radius * 0.05)
          shift = turned
          if s.index % 4 == 0, !s.edge {
            let side: CGFloat = s.index % 8 == 0 ? 1 : -1
            let a = s.angle + side * (0.75 + 0.3 * random.next())
            let long = r * (0.85 + 0.35 * random.next())
            func leaf(_ layer: Int, _ from: CGFloat, _ to: CGFloat, _ wide: CGFloat) {
              let steps = 8
              func edge(_ k: Int, _ sign: CGFloat) -> CGPoint {
                let t = CGFloat(k) / CGFloat(steps)
                // Widest before the middle, pointed at the end, slightly bent.
                let w = sign * wide * sin(.pi * pow(t, 0.75)) * (1 - 0.25 * t) + side * 0.12 * t * t
                let l = from + (to - from) * t
                return CGPoint(x: s.p.x + long * (l * cos(a) - w * sin(a)), y: s.p.y + long * (l * sin(a) + w * cos(a)))
              }
              shape(layer, (0...steps).map { edge($0, 1) } + (1..<steps).reversed().map { edge($0, -1) })
            }
            leaf(0, 0.06, 1, 0.24)
            leaf(1, 0.12, 0.86, 0.022)
          }
        case .grass:
          let lean = s.angle - sample.angle
          for k in 0..<4 {
            let x = s.p.x + r * (random.next() - 0.5) * 0.7
            let y = s.p.y + r * (0.62 + 0.25 * random.next())
            let high = r * (0.7 + 1.1 * pow(random.next(), 1.5))
            let a = (random.next() - 0.5) * 0.5 + lean
            let bend = (random.next() - 0.5) * 0.9
            let wide = r * (0.03 + 0.03 * random.next())
            func blade(_ t: CGFloat, _ sign: CGFloat) -> CGPoint {
              let (u, v) = (bend * high * t * t * 0.6 + sign * wide * (1 - t * t), -high * t)
              return CGPoint(x: x + u * cos(a) - v * sin(a), y: y + u * sin(a) + v * cos(a))
            }
            let steps: [CGFloat] = [0, 0.25, 0.5, 0.75, 1]
            shape(k % 3, steps.map { blade($0, 1) } + steps.dropLast().reversed().map { blade($0, -1) })
          }
        case .contour:
          strand(0, 0, s.p, r)
          strand(1, 1, s.p, max(0.05, r - max(0.7, style.width * 0.09)))
        }
        continue
      }
      switch tip {
      case nil, .chalk, .charcoal, .glow:
        // The core of a light stays calm, only its shine is jittered.
        for k in paths.indices { strand(k, k, sample.p, sample.radius * scales[k]) }
      case .air: break
      case .wash:
        let edge = 1 - texture * 0.2 * drift(way * 1.7, 1)
        for k in paths.indices { strand(k, k, s.p, r * edge * scales[k]) }
      case .nib:
        strand(0, 0, s.p, r * (0.33 + 0.67 * abs(sin(s.angle - 0.35))))
      case .reed:
        // A flat pen held at a fixed angle.
        let a = CGPoint(x: s.p.x + 0.8 * r, y: s.p.y - 0.52 * r)
        let b = CGPoint(x: s.p.x - 0.8 * r, y: s.p.y + 0.52 * r)
        if let (c, d) = broad {
          let turned = (a.x - d.x) * (b.y - c.y) - (a.y - d.y) * (b.x - c.x)
          if turned > 0 { quad(0, c, a, b, d) } else { quad(0, d, b, a, c) }
        }
        broad = (a, b)
        for (k, p) in [a, s.p, b].enumerated() { strand(k, 0, p, r * 0.07) }
      case .ribbon:
        for k in [0, 1] { strand(k, 0, point(0, k == 0 ? -0.58 : 0.58), r * 0.19) }
      case .wave:
        strand(0, 0, point(0, 0.62 * sin(way * 3)), r * 0.15)
      case .bristle:
        strand(ground, 0, s.p, r * 0.86)
        for k in 0..<19 {
          // Hairs run dry and take up colour again gradually.
          let wet = drift(way * 0.55 + CGFloat(k) * 7.3, k) * 1.5 - texture * 0.75
          let shift = (drift(way * 0.4, k + 40) - 0.5) * 0.07
          let across = (CGFloat(k) - 9) * 0.102 + shift
          let body = (0.045 + 0.055 * drift(CGFloat(k) * 3.7, 77)) * min(1, max(0, wet * 2.5))
          strand(k, 1 + k * 7 % 3, point(0, across), r * body)
        }
      case .spray:
        for k in 0..<26 {
          let radius = pow(random.next(), 0.72) * (0.72 + texture * 0.36)
          let angle = random.next() * 2 * CGFloat.pi
          let size = 0.014 + 0.05 * pow(random.next(), 4)
          disk(k % 3, point(radius * cos(angle), radius * sin(angle)), max(0.22, r * size))
        }
      case .dot: disk(0, s.p, r * 0.72)
      case .star:
        for j in 0..<10 {
          let a = CGFloat(j) * CGFloat.pi / 5 - CGFloat.pi / 2 + s.angle - sample.angle
          let size = r * (j % 2 == 0 ? 1 : 0.43)
          let p = CGPoint(x: s.p.x + cos(a) * size, y: s.p.y + sin(a) * size)
          if j == 0 { paths[shift].move(to: p) } else { paths[shift].addLine(to: p) }
        }
        paths[shift].closeSubpath()
      case .cross, .dash, .hatch:
        let bars: [CGFloat] = tip == .cross ? [0.785, -0.785] : [tip == .hatch ? -1.12 : 0]
        for angle in bars {
          let x = cos(angle) * 0.86
          let y = sin(angle) * 0.86
          let w: CGFloat = tip == .hatch ? 0.12 : 0.23
          paths[shift].addLines(between: [
            point(x - y * w, y + x * w), point(x + y * w, y - x * w), point(-x + y * w, -y - x * w),
            point(-x - y * w, -y + x * w),
          ])
          paths[shift].closeSubpath()
        }
      }
    }
    shift = home
    for (key, lane) in lanes where key != ground { disk(lane.layer, lane.p, lane.r) }
    for k in paths.indices where !paths[k].isEmpty { sections[k].append(paths[k]) }
    layers = sections
  }
  func matches(_ t: Item) -> Bool {
    style == t.ink && start == t.strokeStart && length == t.strokeLength && points == t.points
      && widths == t.tiltWidths && grain == t.grain
  }
  func extent(_ size: CGSize) -> CGRect {
    // Pressure can widen pens beyond their box.
    let room = style.width * (style.tip == nil ? 0.8 : 0.4 + (style.stamps ? 0.5 * (style.scatter ?? 0) : 0))
    return CGRect(origin: .zero, size: size).insetBy(dx: -room, dy: -room)
  }
  // The grain belongs to the place where the stroke began. It must not swim while drawing.
  private var anchor: CGPoint { grain ?? points.first ?? .zero }
  private var picture: (image: CGImage, area: CGRect, density: CGFloat)?
  var pictureCost: Int { picture.map { $0.image.bytesPerRow * $0.image.height } ?? 0 }
  // Rendered at the next half power of two, so zooming rarely renders again. Exports have to get
  // an image and accept a lower resolution for very large strokes.
  func screenImage(_ size: CGSize, scale: CGFloat, always: Bool = false) -> (
    image: CGImage, area: CGRect
  )? {
    guard scale.isFinite, scale > 0 else { return nil }
    var area = extent(size)
    var density = pow(2, ceil(log2(scale) * 2 - 0.001) / 2)
    if always {
      density = min(
        density, 8000 / max(area.width, area.height), sqrt(5_900_000 / (area.width * area.height)))
    }
    if let picture, picture.density == density { return (picture.image, picture.area) }
    // Pixels are counted from the anchor, so pieces of an erased stroke keep the same pixels.
    // Steps of four keep them in phase when the image is scaled down.
    let left = ceil((anchor.x - area.minX) * density / 4) * 4
    let top = ceil((anchor.y - area.minY) * density / 4) * 4
    let width = left + ceil((area.maxX - anchor.x) * density / 4) * 4
    let height = top + ceil((area.maxY - anchor.y) * density / 4) * 4
    area = CGRect(
      x: anchor.x - left / density, y: anchor.y - top / density, width: width / density,
      height: height / density)
    guard width >= 1, height >= 1, width < 8192, height < 8192, width * height < 6_000_000,
      let c = CGContext(
        data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    c.scaleBy(x: density, y: density)
    c.translateBy(x: -area.minX, y: -area.minY)
    draw(c, size)
    guard let image = c.makeImage() else { return nil }
    picture = (image, area, density)
    return (image, area)
  }
  func draw(_ c: CGContext, _ bounds: CGSize) {
    let col = NSColor(hex: style.color)
    let gradient =
      style.gradient
      ? CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [col.cgColor, NSColor(hex: style.end).cgColor] as CFArray, locations: nil) : nil
    c.saveGState()
    defer { c.restoreGState() }
    c.setAlpha(min(1, max(0, style.opacity ?? 1)))
    // Full-page transparency layers dominate the cost, so limit them to the stroke.
    let area = extent(bounds)
    c.clip(to: area)
    let visible = c.boundingBoxOfClipPath
    func color(_ hex: String, _ coat: Coat) -> CGColor {
      let c = BrushColor.toned(
        BrushColor.shaded(BrushTexture.rgb(hex), coat.shade, style.hueJitter ?? 0), coat.tone)
      return CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
    }
    func tile(_ image: CGImage, _ unit: CGFloat) {
      let side = CGFloat(BrushTexture.side) * unit
      c.setBlendMode(.destinationIn)
      c.interpolationQuality = .medium
      c.draw(image, in: CGRect(x: anchor.x, y: anchor.y, width: side, height: side), byTiling: true)
    }
    c.beginTransparencyLayer(in: area, auxiliaryInfo: nil)
    drawDabs(c, bounds, visible)
    for k in layers.indices where !layers[k].isEmpty {
      let coat = coats[k]
      c.saveGState()
      defer { c.restoreGState() }
      c.setAlpha(coat.alpha)
      if coat.lift { c.setBlendMode(.destinationOut) }
      // Sections overlap. Group them so a translucent layer does not darken at the joints.
      let grouped = coat.paper != nil || (coat.alpha < 1 && layers[k].count > 1)
      if grouped { c.beginTransparencyLayer(in: area, auxiliaryInfo: nil) }
      if let gradient, !coat.white, !coat.lift {
        c.saveGState()
        for path in layers[k] { c.addPath(path) }
        c.clip()
        let toned = coat.tone == 0 && coat.shade == 2
          ? gradient
          : CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [color(style.color, coat), color(style.end, coat)] as CFArray, locations: nil)!
        c.drawLinearGradient(
          toned, start: .zero, end: CGPoint(x: bounds.width, y: bounds.height),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
      } else {
        c.setFillColor(
          coat.white
            ? NSColor.white.cgColor
            : coat.tone == 0 && coat.shade == 2 ? col.cgColor : color(style.color, coat))
        for path in layers[k] where path.boundingBoxOfPath.intersects(visible) {
          c.addPath(path)
          c.fillPath()
        }
      }
      if let paper = coat.paper { tile(BrushTexture.paper(paper, self.paper), tooth) }
      if grouped { c.endTransparencyLayer() }
    }
    if mottle > 0 { tile(BrushTexture.pigment(mottle), blotch) }
    c.endTransparencyLayer()
  }
  private func drawDabs(_ c: CGContext, _ bounds: CGSize, _ visible: CGRect) {
    guard !dabs.isEmpty else { return }
    let (a, b) = (BrushTexture.rgb(style.color), BrushTexture.rgb(style.end))
    let square = max(0.001, bounds.width * bounds.width + bounds.height * bounds.height)
    let plain = BrushTexture.dab(a)
    let jitter = style.stamps ? style.hueJitter ?? 0 : 0
    c.saveGState()
    defer { c.restoreGState() }
    c.setAlpha(flow)
    for s in dabs {
      let box = CGRect(x: s.p.x - s.radius, y: s.p.y - s.radius, width: s.radius * 2, height: s.radius * 2)
      guard box.intersects(visible) else { continue }
      let shade = jitter > 0 ? Jitter(s.index).shade : 2
      var image = shade == 2 ? plain : BrushTexture.dab(BrushColor.shaded(a, shade, jitter))
      if style.gradient {
        let t = Double(min(1, max(0, (s.p.x * bounds.width + s.p.y * bounds.height) / square)))
        let f = (t * 24).rounded() / 24
        let mixed = (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f)
        image = BrushTexture.dab(BrushColor.shaded(mixed, shade, jitter))
      }
      c.draw(image, in: box)
    }
  }
}

extension Board {
  func fillShape(at point: CGPoint, clear: Bool) {
    guard
      let i = page.items.lastIndex(where: { item in
        !item.locked && page.visible(item) && (!privacy || !item.hidden)
          && item.closedPath?.contains(point.applying(item.transform.inverted())) == true
      })
    else {
      status = "Geschlossene Form wählen"
      return
    }
    let color = clear ? nil : ink.color
    edit { $0.items[i].fill = color }
  }

  // Move control points on the active layer. Preserve object transforms and stroke identity.
  func pushInk(from a: CGPoint, to b: CGPoint, checkpointNeeded: inout Bool) {
    let radius = warpSize
    let dx = b.x - a.x
    let dy = b.y - a.y
    let square = dx * dx + dy * dy
    guard square > 0 else { return }
    var sheet = page
    var changedAny = false
    let area = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(dx), height: abs(dy)).insetBy(
      dx: -radius, dy: -radius)
    for i in sheet.items.indices {
      var t = sheet.items[i]
      guard t.isStroke, !t.locked, (t.layer ?? "Notizen") == layer, sheet.visible(t),
        !privacy || !t.hidden, t.bounds.intersects(area)
      else { continue }
      let matrix = t.transform
      let inv = matrix.inverted()
      var moved = false
      var pts = [CGPoint]()
      for sample in t.points {
        var p = CGPoint(x: sample.x + t.box.minX, y: sample.y + t.box.minY).applying(matrix)
        let u = min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / square))
        let d = hypot(p.x - a.x - u * dx, p.y - a.y - u * dy)
        if d < radius {
          let weight = pow(1 - d / radius, 2) * 0.86
          p.x += dx * weight
          p.y += dy * weight
          moved = true
        }
        pts.append(p.applying(inv))
      }
      if moved {
        t.points = pts
        t.finish()
        let center = t.box.center.applying(matrix)
        t.box = t.box.offsetBy(dx: center.x - t.box.midX, dy: center.y - t.box.midY)
        sheet.items[i] = t
        changedAny = true
      }
    }
    if changedAny {
      if checkpointNeeded {
        checkpoint()
        checkpointNeeded = false
      }
      page = sheet
      changed()
    }
  }
}
extension Item {
  mutating func straighten(from a: CGPoint, to b: CGPoint) {
    let end = AngleGuide.endpoint(from: a, to: b)
    points = [a, end]
    if let pressure = tiltWidths, let first = pressure.first {
      tiltWidths = [first, pressure.last ?? first]
    }
  }
  func reflected(_ mode: String, around center: CGPoint) -> [Item] {
    guard isStroke, mode != "Aus" else { return [self] }
    var copies = [self]
    for (x, y) in [(true, false), (false, true), (true, true)] {
      guard
        mode == "Vierfach" || (mode == "Links/rechts" && x && !y)
          || (mode == "Oben/unten" && y && !x)
      else { continue }
      var t = self
      t.id = UUID()
      if x {
        t.box.origin.x = 2 * center.x - box.maxX
        t.sx = -(sx ?? 1)
      }
      if y {
        t.box.origin.y = 2 * center.y - box.maxY
        t.sy = -(sy ?? 1)
      }
      copies.append(t)
    }
    return copies
  }
}

extension Board {
  func activateStudio(_ tip: BrushTip) { activateStudio(tip.style) }
  func activateStudio(_ style: Ink) {
    var next = style
    next.color = ink.color
    next.end = ink.end
    next.gradient = ink.gradient
    usePen(next)
  }
  func toggleStudio() {
    finishInline()
    if !studio {
      writingTool = savedPen.presetTool ?? .pen
      writingPen = slot(tool) == .pen ? savedPen : pens[.pen] ?? PenPreset.defaults[0].ink
    }
    studio.toggle()
    if studio {
      ribbon = "Zeichnen"
      if let lastBrush {
        usePen(lastBrush)
      } else if ink.tip == nil {
        activateStudio(.nib)
      } else {
        chooseTool(.pen)
      }
    }
  }
}
