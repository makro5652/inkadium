import SwiftUI

// How hard and how flat the pen is held. Applied once while recording, stored strokes never change.
enum PenCurve {
  static let key = "NWDruckkurve"
  static let presets = [("Leicht", 0.6), ("Normal", 1.0), ("Kräftig", 1.7)]
  static var exponent: Double { UserDefaults.standard.object(forKey: key) as? Double ?? 1 }
  static func strength(_ pressure: Double, _ exponent: Double = exponent) -> Double {
    let p = exponent == 1 ? pressure : pow(max(0, min(1, pressure)), exponent)
    return max(0.2, min(1.65, p * 1.5 + 0.15))
  }
  // From 0, upright, to 1, flat on the glass. The usual writing posture changes nothing.
  static func spread(_ flat: Double, _ tilt: Double) -> Double {
    let f = max(0, min(1, (flat - 0.4) / 0.4))
    return 1 + 3 * tilt * f * f * (3 - 2 * f)
  }
}
extension NSEvent {
  var flatness: Double { subtype == .tabletPoint ? min(1, hypot(tilt.x, tilt.y)) : 0 }
}
extension Item {
  // Strokes of a tilted pencil are wider than their pen. 1 for every other stroke.
  func breadth(_ i: Int) -> Double {
    guard (ink.tilt ?? 0) > 0, let w = tiltWidths, w.count == points.count else { return 1 }
    return max(1, w[i])
  }
  var reach: Double { (ink.tilt ?? 0) > 0 ? points.indices.map(breadth).max() ?? 1 : 1 }
  // Only the visible outline, as a line. Parts of it can be rubbed out.
  var outlined: Item {
    var t = self
    t.fill = nil
    guard kind == .rect || kind == .oval else { return t }
    let (w, h) = (box.width, box.height)
    t.kind = .line
    t.points =
      kind == .rect
      ? CGRect(origin: .zero, size: box.size).corners
      : (0..<72).map {
        let a = Double($0) / 36 * .pi
        return CGPoint(x: w / 2 * (1 + cos(a)), y: h / 2 * (1 + sin(a)))
      }
    t.points.append(t.points[0])
    return t
  }
  // Undo rotation only in the distance calculation. A stretched round tip is an ellipse.
  func strokeCut(_ a: CGPoint, _ b: CGPoint, _ point: CGPoint, _ radius: Double, _ breadth: Double = 1) -> (Double, Double)? {
    let u = abs(sx ?? 1), v = abs(sy ?? 1)
    let x = Double(point.x - a.x) * u, y = Double(point.y - a.y) * v
    let dx = Double(b.x - a.x) * u, dy = Double(b.y - a.y) * v
    let length = hypot(dx, dy)
    let c = length == 0 ? 1 : dx / length, s = length == 0 ? 0 : dy / length
    let along = x * c + y * s, across = y * c - x * s
    let w = ink.width / 2 * u * breadth, h = ink.width / 2 * v * breadth
    guard abs(across) < radius + hypot(w * s, h * c) else { return nil }
    let extent = radius + hypot(w * c, h * s)
    guard along > -extent, along < length + extent else { return nil }
    // The eraser adds its radius along the ellipse normal. Find each end of this chord.
    func reach(_ offset: Double) -> Double {
      if w == h { return sqrt(max(0, pow(radius + w, 2) - offset * offset)) }
      var low = -Double.pi / 2, high = Double.pi / 2
      var distance = 0.0
      for _ in 0..<32 {
        let angle = (low + high) / 2
        let nx = c * cos(angle) - s * sin(angle), ny = s * cos(angle) + c * sin(angle)
        let d = hypot(w * nx, h * ny)
        let px = nx * (radius + w * w / d), py = ny * (radius + h * h / d)
        distance = px * c + py * s
        if py * c - px * s < offset { low = angle } else { high = angle }
      }
      return distance
    }
    let right = reach(across)
    let start = along - right, end = along + (w == h ? right : reach(-across))
    guard start < length, end > 0 else { return nil }
    if length == 0 { return (0, 1) }
    return (max(0, start / length), min(1, end / length))
  }
  // Re-center each piece without losing the original transform.
  func fragments(at point: CGPoint, radius: CGFloat) -> [Item] {
    if kind == .rect || kind == .oval { return outlined.fragments(at: point, radius: radius) }
    guard isStroke || kind == .line || kind == .arrow, points.count > 1 else { return [] }
    let samples = filtered
    // Freeze the visible width per point. Direction-dependent nibs and pressure survive the cut.
    let widths = strokeWidths(samples) ?? (tiltWidths?.count == samples.count ? tiltWidths : nil)
    struct Piece {
      var points = [CGPoint](), widths = [Double](), start = 0.0
    }
    var pieces = [Piece]()
    var piece = Piece()
    var travelled = 0.0
    let matrix = transform
    func world(_ p: CGPoint) -> CGPoint {
      CGPoint(x: box.minX + p.x, y: box.minY + p.y).applying(matrix)
    }
    func close() {
      if piece.points.count > 1 { pieces.append(piece) }
      piece = Piece()
    }
    let p = point.applying(matrix.inverted())
    let local = CGPoint(x: p.x - box.minX, y: p.y - box.minY)
    for i in 1..<samples.count {
      let a = samples[i - 1]
      let b = samples[i]
      if a == b { continue }
      let segment = Double(hypot(b.x - a.x, b.y - a.y))
      let begin = travelled
      travelled += segment
      func add(_ t: Double) {
        if piece.points.isEmpty { piece.start = begin + segment * t }
        piece.points.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        if let widths { piece.widths.append(widths[i - 1] * (1 - t) + widths[i] * t) }
      }
      guard let (lo, hi) = strokeCut(a, b, local, radius, breadth(i)) else {
        if piece.points.isEmpty { add(0) }
        add(1)
        continue
      }
      if piece.points.isEmpty && lo > 0 { add(0) }
      if lo > 0 { add(lo) }
      close()
      if hi < 1 {
        add(hi)
        add(1)
      }
    }
    close()
    let length = strokeLength ?? travelled
    return pieces.compactMap { part in
      var t = self
      t.id = UUID()
      t.ink.enabled = false
      t.fill = nil
      // Only the piece with the tip stays an arrow.
      if kind == .arrow && part.points.last != samples.last { t.kind = .line }
      t.tiltWidths = widths == nil ? nil : part.widths
      if t.ink.nib == "fountain" || t.ink.nib == "brush" { t.ink.nib = nil }
      if ink.tip != nil {
        t.strokeStart = (strokeStart ?? 0) + part.start
        t.strokeLength = length
      }
      t.points = part.points
      t.finish()
      if let anchor = grain ?? points.first {
        t.grain = CGPoint(x: anchor.x - t.box.minX, y: anchor.y - t.box.minY)
      }
      // A gap between two stamps of a pattern brush would leave an invisible object.
      if ink.tip != nil && t.brushSamples(t.points).isEmpty { return nil }
      let p = world(t.box.center)
      t.box = t.box.offsetBy(dx: p.x - t.box.midX, dy: p.y - t.box.midY)
      return t
    }
  }
  mutating func recognizeShape() {
    guard kind == .pen, points.count >= 4, let first = points.first, let last = points.last else {
      return
    }
    if reach > 1 {
      // The wide edge of a flat pencil does not belong to the shape.
      var thin = self
      thin.tiltWidths = nil
      thin.points = points.map { CGPoint(x: $0.x + box.minX, y: $0.y + box.minY) }
      thin.finish()
      thin.recognizeShape()
      if thin.kind != kind { self = thin }
      return
    }
    let d = hypot(last.x - first.x, last.y - first.y)
    if d > 35,
      points.allSatisfy({
        abs(($0.x - first.x) * (last.y - first.y) - ($0.y - first.y) * (last.x - first.x)) / d
          < max(2.5, d * 0.025)
      })
    {
      kind = .line
      points = [first, last]
      tiltWidths = nil
      return
    }
    if let outline = Polygons.detect(points) {
      let origin = box.origin
      points = outline.map { CGPoint(x: origin.x + $0.x, y: origin.y + $0.y) }
      kind = .line
      ink.enabled = false
      tiltWidths = nil
      finish()
      return
    }
    guard min(box.width, box.height) > 30, d < max(box.width, box.height) * 0.22 else { return }
    let norm = points.map { CGPoint(x: 2 * $0.x / box.width - 1, y: 2 * $0.y / box.height - 1) }
    guard Set(norm.map { ($0.x < 0 ? 1 : 0) + ($0.y < 0 ? 2 : 0) }).count == 4 else { return }
    let oval = norm.reduce(0.0) { $0 + abs(hypot($1.x, $1.y) - 1) } / Double(norm.count)
    let rect = norm.reduce(0.0) { $0 + abs(max(abs($1.x), abs($1.y)) - 1) } / Double(norm.count)
    if min(oval, rect) < 0.11 {
      kind = oval < rect ? .oval : .rect
      tiltWidths = nil
      points = []
    }
  }
}
extension Canvas {
  func copySelection() {
    let list = m.selected
    guard !list.isEmpty else { return }
    let paste = NSPasteboard.general
    paste.clearContents()
    let token = UUID().uuidString
    m.copied = list
    m.copyToken = token
    paste.setString(token, forType: .init("de.tafelwerk.selection"))
    if list.count == 1, let t = list.first, t.kind == .text {
      paste.setString(t.value, forType: .string)
    }
  }
  func inputStrength(_ e: NSEvent) -> Double {
    (m.pressure ? PenCurve.strength(Double(e.pressure)) : 1) * PenCurve.spread(e.flatness, m.ink.tilt ?? 0)
  }
}
extension Board {
  func pasteItems() -> Bool {
    guard let token = copyToken,
      NSPasteboard.general.string(forType: .init("de.tafelwerk.selection")) == token,
      !copied.isEmpty
    else { return false }
    if layerClosed(hidden: false) { return true }
    let b = copied.reduce(CGRect.null) { $0.union($1.bounds) }
    let p = middle
    let items = uniqueGroups(copied).map { old -> Item in
      var t = old
      t.id = UUID()
      if !t.isTape { t.layer = layer }
      t.box = t.box.offsetBy(dx: p.x - b.midX, dy: p.y - b.midY)
      return t
    }
    edit { $0.items += items }
    selection = Set(items.map { $0.id })
    tool = .select
    return true
  }
  func movePage(_ amount: Int) {
    let indices = siblings(page)
    guard let p = indices.firstIndex(of: current), indices.indices.contains(p + amount) else {
      return
    }
    let j = indices[p + amount]
    if page.course != nil {
      let next = amount < 0 ? j : p + 2 < indices.count ? indices[p + 2] : nil
      if let node = page.node { move(page.id, to: node, before: next.map { lib.pages[$0].id }) }
      return
    }
    checkpoint()
    lib.pages.swapAt(current, j)
    current = j
    changed()
  }
  #if os(macOS)
  func present(showing picture: CGImage? = nil) {
    if let w = projector {
      w.makeKeyAndOrderFront(nil)
      return
    }
    let screen = NSScreen.screens.first { $0 != canvas?.window?.screen } ?? NSScreen.main
    let w = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 900, height: 620),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered,
      defer: false, screen: screen)
    w.isReleasedWhenClosed = false
    w.title = "Inkadium · Klasse"
    w.collectionBehavior = [.fullScreenPrimary]
    let view = Audience(self)
    // Before the view is in the window: it must not be able to draw the live page first.
    startStill(showing: picture)
    w.contentView = view
    if let screen, screen != canvas?.window?.screen {
      w.setFrame(screen.visibleFrame, display: true)
    } else {
      w.center()
    }
    projector = w
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self, weak w] _ in
      guard let self, projector === w else { return }
      projector = nil
      still = nil
    }
    w.makeKeyAndOrderFront(nil)
  }
  #endif
}
final class Audience: NSView {
  weak var board: Board?
  let paint: Paint
  init(_ m: Board) {
    board = m
    paint = Paint(m.assets, screen: true)
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    NSColor(hex: "E3E9ED").setFill()
    bounds.fill()
    guard let m = board, let editor = m.canvas, editor.bounds.width > 1, editor.bounds.height > 1
    else { return }
    if m.blackout {
      NSColor.black.setFill()
      bounds.fill()
      return
    }
    if let still = m.still {
      let f = min(bounds.width / CGFloat(still.width), bounds.height / CGFloat(still.height))
      let size = CGSize(width: CGFloat(still.width) * f, height: CGFloat(still.height) * f)
      NSImage(cgImage: still, size: size).draw(
        in: CGRect(origin: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), size: size),
        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      return
    }
    live(editor)
  }
  private func live(_ editor: Canvas) {
    let f = min(bounds.width / editor.bounds.width, bounds.height / editor.bounds.height)
    let c = NSGraphicsContext.current!.cgContext
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: bounds.midX - editor.bounds.midX * f, y: bounds.midY - editor.bounds.midY * f)
    c.scaleBy(x: f, y: f)
    c.clip(to: editor.bounds)
    editor.paintContent(c, forClass: true)
  }
  // The live view as it would be drawn now, also while the window is dark.
  func picture() -> CGImage? {
    guard let editor = board?.canvas, editor.bounds.width > 1, bounds.width > 1, bounds.height > 1 else { return nil }
    #if os(macOS)
      let density = window?.backingScaleFactor ?? 1
    #else
      let density = 1.0
    #endif
    let z = min(density, 4096 / max(bounds.width, bounds.height))
    guard
      let c = CGContext(
        data: nil, width: max(1, Int(bounds.width * z)), height: max(1, Int(bounds.height * z)), bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    c.translateBy(x: 0, y: CGFloat(c.height))
    c.scaleBy(x: CGFloat(c.width) / bounds.width, y: -CGFloat(c.height) / bounds.height)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    NSColor(hex: "E3E9ED").setFill()
    bounds.fill()
    live(editor)
    return c.makeImage()
  }
}
extension Board {
  func toggleStill() {
    if anonymousShown { return endAnonymous() }
    still = still == nil ? (projector?.contentView as? Audience)?.picture() : nil
  }
}

struct PenPreset {
  let name: String, symbol: String, tool: Tool, ink: Ink
  init(
    _ name: String, _ symbol: String, _ tool: Tool, _ color: String, _ width: Double,
    _ smooth: Double, _ pressure: Bool, _ nib: String
  ) {
    self.name = name
    self.symbol = symbol
    self.tool = tool
    self.ink = Ink(
      color: color, width: width, smooth: smooth, enabled: smooth > 0, nib: nib, presetTool: tool,
      pressure: pressure)
  }
  static let defaults = [
    PenPreset("Füller", "pencil.tip", .pen, "000000", 2.5, 35, true, "fountain"),
    PenPreset("Kugelschreiber", "pencil", .pen, "000000", 1.4, 18, false, "ball"),
    PenPreset("Bleistift", "pencil.line", .pen, "515968", 1.7, 8, true, "pencil"),
    PenPreset("Pinsel", "paintbrush.pointed", .pen, "00877A", 5.2, 52, true, "brush"),
    PenPreset("Korrekturstift", "pencil.and.outline", .pen, "D33548", 2.2, 26, false, "ball"),
    PenPreset("Filzstift", "paintbrush", .felt, "7743B6", 1.9, 22, false, "felt"),
    PenPreset("Textmarker", "highlighter", .marker, "FFCF12", 3.3, 12, false, "marker"),
  ]
}
extension Board {
  func usePen(_ style: Ink) {
    chooseTool(style.presetTool ?? .pen)
    ink = style
    pressure = style.pressure ?? true
    selection = []
  }
  // Takes over the pen a stroke was drawn with.
  func adoptPen(_ t: Item) {
    guard t.isStroke else { return }
    var style = t.ink
    style.width *= sqrt(abs((t.sx ?? 1) * (t.sy ?? 1)))
    if t.kind == .marker { style.width /= 5 }
    if t.kind == .felt { style.width /= 2.5 }
    style.presetTool = t.kind
    // Studio brushes belong to the studio, which gives the writing pen back when it closes.
    if (style.tip != nil) != studio {
      if !studio { lastBrush = style }
      toggleStudio()
    }
    usePen(style)
  }
  // Marker and felt pen are broader than the chosen width.
  var penInk: Ink {
    var style = ink
    if tool == .marker { style.width *= 5 }
    if tool == .felt { style.width *= 2.5 }
    return style
  }
  var savedPen: Ink {
    var style = ink
    style.presetTool = [.pen, .felt, .marker].contains(tool) ? tool : .pen
    style.pressure = pressure
    return style
  }
}
extension Item {
  // A virtual slanted nib keeps direction-sensitive strokes available with a mouse.
  func strokeWidths(_ samples: [CGPoint]) -> [Double]? {
    guard kind == .pen, samples.count > 1 else { return nil }
    let pressure = tiltWidths?.count == samples.count ? tiltWidths : nil
    guard ink.nib == "fountain" || ink.nib == "brush" else { return pressure }
    var way = [0.0]
    for (p, q) in zip(samples, samples.dropFirst()) {
      way.append(way.last! + Double(hypot(q.x - p.x, q.y - p.y)))
    }
    let taper = max(0.001, min(way.last! * 0.35, ink.width * 2.5))
    let raw = samples.indices.map { i in
      let p = samples[max(0, i - 1)]
      let q = samples[min(samples.count - 1, i + 1)]
      let a = Double(atan2(q.y - p.y, q.x - p.x))
      return ink.nib == "fountain" ? 0.5 + 0.78 * abs(sin(a - 0.42)) : 0.65 + 0.66 * abs(sin(a))
    }
    return samples.indices.map { i in
      // Mouse positions are whole pixels. Without an average the width would flicker.
      let near = raw[max(0, i - 3)...min(raw.count - 1, i + 3)]
      let factor = (pressure?[i] ?? 1) * near.reduce(0, +) / Double(near.count)
      if ink.nib == "fountain" { return factor }
      let edge = min(1, min(way[i], way.last! - way[i]) / taper)
      return factor * (0.2 + 0.8 * sin(edge * .pi / 2))
    }
  }
  var varies: Bool {
    ink.nib == "fountain" || ink.nib == "brush" || tiltWidths?.count == points.count
  }
  // Points of a pen along its curve, close enough together to look round.
  var penSamples: [BrushPoint] {
    let pts = filtered
    guard let first = pts.first else { return [] }
    let widths = strokeWidths(pts)
    func radius(_ i: Int) -> CGFloat { ink.width / 2 * CGFloat(widths?[i] ?? 1) }
    var result = [BrushPoint(p: first, angle: 0, radius: radius(0), distance: 0, index: 0)]
    let curve = StrokeCurve(pts)
    for i in pts.indices.dropFirst() where pts[i] != pts[i - 1] {
      let n = curve.pieces(i)
      for k in 1...n {
        let f = CGFloat(k) / CGFloat(n)
        let (p, angle) = curve.at(i, f)
        result.append(
          .init(
            p: p, angle: angle, radius: radius(i - 1) * (1 - f) + radius(i) * f, distance: 0,
            index: result.count))
      }
    }
    return result
  }
}
