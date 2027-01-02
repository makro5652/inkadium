import SwiftUI
import UniformTypeIdentifiers

// What is drawn of a sheet, independent of the board. The iPad draws it on background threads.
struct PageScene {
  var paper: Paper, sheets = 1, grid: Grid, tint: String?, items: [Item], playing: UUID?
  var layers: [LayerStyle]?
  var peeled = Set<UUID>()
  var guide = false  // Marks the first A4 sheet of endless paper. Never for the class or on paper.
  var size: CGSize { Sheet(paper: paper, sheets: sheets).size }
  // Expects sheet coordinates. Draws only what touches the area.
  @discardableResult func draw(_ paint: Paint, _ c: CGContext, _ area: CGRect, _ z: CGFloat) -> Bool
  {
    let r = paper == .free ? area : CGRect(origin: .zero, size: size)
    let visible = area.intersection(r)
    guard !visible.isNull else { return false }
    c.clip(to: r)
    paint.paper(grid, visible, z, tint)
    if guide && paper == .free {
      c.setStrokeColor(NSColor(hex: "9AA7B5").cgColor)
      c.stroke(CGRect(origin: .zero, size: a4), width: 1 / z)
    }
    let frames = items.filter { $0.kind == .frame }.map(\.id)
    paint.stack(items, layers, c, area, margin: 24) { t in
      if peeled.contains(t.id) { paint.tape(t, open: true) } else if t.kind != .frame { paint.draw(t, playing == t.id) }
    } after: { t in
      if t.kind == .frame {
        paint.draw(t)
        let n = frames.firstIndex(of: t.id)! + 1
        paint.label(
          "A4  ·  \(n)", CGPoint(x: t.box.minX + 5, y: t.box.minY + 4), 13 / z, .systemTeal, true)
      }
      if t.hidden {
        c.setStrokeColor(NSColor.systemOrange.cgColor)
        c.stroke(t.bounds, width: 1 / z)
        paint.label(
          "Privat", CGPoint(x: t.bounds.minX, y: t.bounds.minY - 16 / z), 12 / z, .systemOrange,
          true)
      }
    }
    // Where one sheet ends and the next begins. Only on screen.
    for i in 1..<max(1, paper == .free ? 1 : sheets) {
      let y = CGFloat(i) * paper.size.height
      guard visible.insetBy(dx: 0, dy: -24 / z).contains(CGPoint(x: visible.midX, y: y)) else { continue }
      c.setFillColor(NSColor(hex: "9AA7B5").cgColor)
      c.fill(CGRect(x: 0, y: y - 1 / z, width: r.width, height: 2 / z))
      paint.label("Blatt \(i + 1)", CGPoint(x: r.width - 52 / z, y: y + 4 / z), 11 / z, NSColor(hex: "7B8794"))
    }
    return true
  }
}
struct Surface: NSViewRepresentable {
  @ObservedObject var board: Board
  func makeNSView(context: Context) -> Canvas {
    let v = Canvas(board)
    board.canvas = v
    ColorSet.board = board
    return v
  }
  func updateNSView(_ v: Canvas, context: Context) {
    v.m.positionInline()
    v.m.updateTextBar()
    v.needsDisplay = true
    v.window?.invalidateCursorRects(for: v)
  }
}
final class Canvas: NSView {
  var middleDrag: CGPoint?
  private var tapped: CGPoint?, press = CGPoint.zero  // Put down with the hand and not moved yet.
  private var grab: CGPoint?, follow: Timer?, wheelTime = 0.0
  var warpStart: CGPoint?
  var needsWarpCheckpoint = true
  var symmetryCenter: CGPoint {
    aids.center ?? (m.page.paper == .free
      ? world(bounds.center) : m.page.rect(m.page.index(at: world(bounds.center).y)).center)
  }
  var mirrorMode: String { m.studio && m.annotated == nil ? m.symmetry : "Aus" }
  var aiding: (grip: AidGrip, aids: DrawingAids, from: CGPoint)?  // Handle being dragged.
  let m: Board
  var paint: Paint
  // Floating bars and the keyboard hide this much of the canvas (layout "Kompakt").
  var coveredTop = CGFloat.zero, coveredBottom = CGFloat.zero
  var hull: SelectionBox?, grip = Grip.move, shift = false
  var lasso = [CGPoint](), gap: CGPoint?
  var cropGrip: CropGrip?
  var hovered: UUID?, reopen: (UUID, NSRange)?
  var trail = LaserTrail()
  // The shape a stroke became because the pen was held still, and where that was.
  var rubbing = false
  var snapped: (shape: Item, at: CGPoint)?
  private var rest: Timer?, restAt = CGPoint.zero
  var start = CGPoint.zero, last = CGPoint.zero, draft: Item?, marquee: CGRect?, laser: CGPoint?,
    moving = [Item](), resizing = false, space = false, panning = false, erasing = false
  #if !os(macOS)
    lazy var input = PadInput(self)
    lazy var tiles = PadTiles(self)
    private var shown = CGSize.zero
    // Several changes in one frame lead to one update.
    override var needsDisplay: Bool {
      get { false }
      set { if newValue { setNeedsLayout() } }
    }
    // VoiceOver reads the objects one by one, the sheet itself comes last. While text or a table is
    // edited it must reach the editor inside the canvas.
    override var accessibilityElements: [Any]? {
      get {
        if m.editingInline { return nil }
        let list = spoken.map { item -> UIAccessibilityElement in
          let e = SpokenItem(accessibilityContainer: self)
          e.accessibilityLabel = name(item)
          e.accessibilityTraits = item.media ? .image : .staticText
          e.accessibilityFrameInContainerSpace = onScreen(item.bounds)
          e.pick = { [weak self] in
            if item.isTape { return self?.m.peel(self?.m.peeled.contains(item.id) == false, [item.id]) ?? () }
            self?.m.selection = [item.id]
            self?.needsDisplay = true
          }
          return e
        }
        let sheet = UIAccessibilityElement(accessibilityContainer: self)
        sheet.accessibilityLabel = "Zeichenfläche"
        sheet.accessibilityValue = "\(m.page.items.count) Objekte"
        sheet.accessibilityTraits = .allowsDirectInteraction
        sheet.accessibilityFrameInContainerSpace = bounds
        return list + [sheet]
      }
      set {}
    }
    override var accessibilityValue: String? {
      get { "\(m.page.items.count) Objekte" }
      set {}
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      if m.unplaced { m.standardView() }
      _ = input
      tiles.update()
      if m.still == nil && !m.blackout { m.projector?.contentView?.needsDisplay = true }
      guard bounds.size != shown else { return }
      shown = bounds.size
      // The on-screen keyboard shrinks the canvas. Keep the edited text above it.
      DispatchQueue.main.async { [weak m] in m?.exposeEditor() }
    }
  #endif
  // Handwriting has no words, its strokes are only counted.
  private func name(_ t: Item) -> String {
    t.isTape ? "Klebeband, " + (m.peeled.contains(t.id) ? "aufgedeckt" : "zugedeckt") : t.spokenName
  }
  var spoken: [Item] {
    let tapes = m.privacy ? m.coveringTapes.map(\.bounds) : []
    return m.page.items.filter { t in
      t.isTape || !tapes.contains { $0.intersects(t.bounds) }
    }.filter {
      m.page.visible($0) && !(m.privacy && $0.hidden) && !$0.isStroke && $0.kind != .frame && $0.bounds.width > 0
    }.sorted { ($0.bounds.minY, $0.bounds.minX) < ($1.bounds.minY, $1.bounds.minX) }
  }
  private func onScreen(_ r: CGRect) -> CGRect {
    let (o, u) = (world(.zero), world(CGPoint(x: 1, y: 1)))
    let (w, h) = (max(0.0001, u.x - o.x), max(0.0001, u.y - o.y))
    return CGRect(x: (r.minX - o.x) / w, y: (r.minY - o.y) / h, width: r.width / w, height: r.height / h)
  }
  #if os(macOS)
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Zeichenfläche" }
    override func accessibilityValue() -> Any? { "\(m.page.items.count) Objekte" }
    override func accessibilityChildren() -> [Any]? {
      let list = spoken.map { item -> Any in
        let inWindow = convert(onScreen(item.bounds), to: nil)
        return NSAccessibilityElement.element(
          withRole: item.media ? .image : .staticText, frame: window?.convertToScreen(inWindow) ?? inWindow,
          label: name(item), parent: self)
      }
      return list + (super.accessibilityChildren() ?? [])
    }
  #endif
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  init(_ board: Board) {
    m = board
    paint = Paint(board.assets, screen: true)
    super.init(frame: .zero)
    #if os(macOS)
      registerForDraggedTypes([.fileURL])
    #endif
  }
  required init?(coder: NSCoder) { fatalError() }
  #if os(macOS)
  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    // Later: the first sizes of a new window are not final yet.
    if m.unplaced { DispatchQueue.main.async { [weak m] in if let m, m.unplaced { m.standardView() } } }
  }
  override func resetCursorRects() {
    addCursorRect(bounds, cursor: pointer)
  }
  private static var rings = [Int: NSCursor]()
  // Shows the true size of the eraser and of broad pens.
  private static func ring(_ diameter: CGFloat) -> NSCursor {
    let d = Int(min(160, diameter).rounded())
    if let cursor = rings[d] { return cursor }
    let side = CGFloat(d + 4)
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
      let circle = NSBezierPath(ovalIn: r.insetBy(dx: 2, dy: 2))
      circle.lineWidth = 3
      NSColor.white.withAlphaComponent(0.85).setStroke()
      circle.stroke()
      circle.lineWidth = 1.2
      NSColor.darkGray.setStroke()
      circle.stroke()
      return true
    }
    let cursor = NSCursor(image: image, hotSpot: NSPoint(x: side / 2, y: side / 2))
    rings[d] = cursor
    return cursor
  }
  var pointer: NSCursor {
    if m.reading.picking { return .crosshair }
    if space || m.tool == .hand { return .openHand }
    switch m.tool {
    case .select: return .arrow
    case .text: return .iBeam
    case .erase: return Self.ring(2 * m.eraserRadius)
    case .pen, .marker, .felt:
      let width = m.penInk.width * m.scale
      return width < 9 ? .crosshair : Self.ring(width)
    default: return .crosshair
    }
  }
  #endif
  func local(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  func world(_ p: CGPoint) -> CGPoint {
    CGPoint(x: (p.x - m.offset.x) / m.scale, y: (p.y - m.offset.y) / m.scale)
  }
  #if os(macOS)
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
  }
  override func mouseMoved(with e: NSEvent) { hover(world(local(e))) }
  override func mouseExited(with e: NSEvent) { hover(nil) }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    sender.draggingPasteboard.canReadObject(
      forClasses: [NSURL.self],
      options: [.urlReadingFileURLsOnly: true]) ? .copy : []
  }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard
      let urls = sender.draggingPasteboard.readObjects(
        forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
    else { return false }
    m.receive(urls, at: world(convert(sender.draggingLocation, from: nil)))
    return true
  }
  #endif
  func handle(_ b: CGRect) -> CGRect {
    let s = 11 / m.scale
    return CGRect(x: b.maxX - s / 2, y: b.maxY - s / 2, width: s, height: s)
  }
  #if os(macOS)
  override func draw(_ dirtyRect: NSRect) {
    m.projector?.contentView?.needsDisplay = true
    paintContent(NSGraphicsContext.current!.cgContext, forClass: m.privacy)
  }
  #endif
  var backdrop: NSColor {
    let design = UserDefaults.standard.string(forKey: "NWDesign")
    if design == "Revu" { return NSColor(hex: "505052") }
    #if os(macOS)
      if design == "macOS" { return .underPageBackgroundColor }
    #else
      if design == "macOS" { return .secondarySystemBackground }
    #endif
    return .dynamic(light: design == "Aqua Klassik" ? "BDCEE1" : "E6EFF1", dark: "1E2128")
  }
  // Part of the sheet that the view shows.
  var viewport: CGRect {
    CGRect(
      origin: world(.zero),
      size: CGSize(width: bounds.width / m.scale, height: bounds.height / m.scale))
  }
  func paintContent(_ c: CGContext, forClass: Bool) {
    backdrop.setFill()
    bounds.fill()
    c.saveGState()
    defer {
      c.restoreGState()
      if !forClass { paintAidHandles(c) }
    }
    c.translateBy(x: m.offset.x, y: m.offset.y)
    c.scaleBy(x: m.scale, y: m.scale)
    let page = scene(forClass: forClass)
    guard page.draw(paint, c, viewport, m.scale) else { return }
    paintOverlay(c, forClass: forClass)
  }
  // Everything that belongs to the sheet itself. Without lifted objects while they are dragged.
  func scene(forClass: Bool, lifted: Bool = true) -> PageScene {
    let s = m.page
    // The class keeps the confirmed part, also while the whole picture is open for cropping here.
    let cropping = self === m.canvas && !forClass ? m.cropping?.item.id : nil
    let items = s.items.compactMap { item -> Item? in
      var t = item
      if self === m.canvas && t.id == m.editingID { return nil }
      if t.id == cropping { t.crop(to: Item.whole) }  // The whole picture while choosing.
      if !moving.isEmpty, m.selection.contains(t.id) {
        if !lifted { return nil }
        t = target(t, world(last))
      }
      if !s.visible(t) { return nil }
      if m.replay, let player = m.player, let file = t.recordingID,
        file == player.url?.lastPathComponent, let when = t.second, player.currentTime < when
      {
        return nil
      }
      if forClass && (t.hidden || t.kind == .frame) { return nil }
      return t
    }
    return PageScene(
      paper: s.paper, sheets: s.count, grid: s.grid, tint: s.tint, items: items, playing: m.playing, layers: s.layers, peeled: m.peeled, guide: !forClass)
  }
  // Selection, guides and the unfinished stroke, on top of the sheet.
  func paintOverlay(_ c: CGContext, forClass: Bool) {
    let z = m.scale
    let s = m.page
    let view = viewport
    if !forClass { paintAids(c) }
    if !forClass { frames.forEach { $0.draw(c) } }
    if !forClass, !m.readOnly, var ghost = s.titleItem, ghost.value.isEmpty, ghost.id != m.editingID, s.visible(ghost) {
      ghost.value = "Titel"
      ghost.rich = nil
      ghost.role = nil
      ghost.ink.color = "A3ABB6"
      paint.draw(ghost)
    }
    if !forClass, let crop = m.cropping {
      paintCrop(c, crop.item, crop.unit)
    } else if !forClass, m.tool == .select, !m.selection.isEmpty {
      let chosen = s.items.compactMap { item -> Item? in
        guard m.selection.contains(item.id), s.visible(item), !s.fixed(item),
          item.id != m.editingID
        else { return nil }
        let t = moving.isEmpty ? item : target(item, world(last))
        return t.bounds.insetBy(dx: -24, dy: -24).intersects(view) ? t : nil
      }
      if chosen.contains(where: { $0.kind == .frame }) {
        for t in chosen {
          c.setStrokeColor(NSColor.systemBlue.cgColor)
          c.stroke(t.bounds, width: 2 / z)
        }
      } else if !chosen.isEmpty {
        SelectionBox(chosen, z).display(c, z, chosen.count == 1)
      }
    }
    if !forClass, let q = gap {
      c.setFillColor(NSColor.systemTeal.withAlphaComponent(0.13).cgColor)
      c.fill(
        CGRect(x: view.minX, y: min(q.y, start.y), width: view.width, height: abs(q.y - start.y)))
      c.setStrokeColor(NSColor.systemTeal.cgColor)
      c.move(to: CGPoint(x: view.minX, y: q.y))
      c.addLine(to: CGPoint(x: view.maxX, y: q.y))
      c.strokePath()
    }
    if !forClass && !lasso.isEmpty {
      c.setStrokeColor(NSColor.systemBlue.cgColor)
      c.setLineWidth(1.5 / z)
      c.setLineDash(phase: 0, lengths: [5 / z, 3 / z])
      c.addLines(between: lasso)
      c.closePath()
      c.strokePath()
    }
    // Notes on a private picture stay as private as the picture.
    if let t = draft, t.isTape {
      paint.tape(t)
    } else if var t = draft, !forClass || m.annotated.map({ !$0.hidden }) ?? !((s.off ?? []).contains(m.layer)) {
      if shift && t.isStroke { t.straighten(from: start, to: world(last)) }
      if !shift && t.isStroke && aligning { t.align(along: aids.directions(at: start)) }
      if snapped == nil && m.tool.sides == nil && (t.isStroke || t.kind == .arrow || t.kind == .line) { t.finish() }
      let copies = self.copies(t)
      paint.drafting = copies.count <= 4  // Many copies share one image.
      defer { paint.drafting = false }
      paint.lifted(m.annotated == nil ? m.layer : nil, of: s, forClass, c, view) {
        for var item in copies {
          item.id = t.id  // Mirrored previews share one cached geometry.
          paint.draw(item)
        }
      }
      // The stroke ends up below the tape, so it is never seen above it.
      for tape in m.coveringTapes where s.visible(tape) && !(forClass && tape.hidden) { paint.tape(tape) }
    }
    if !forClass, shift, snapped == nil {
      var angle: CGFloat?
      if let t = draft, t.kind == .line || t.kind == .arrow, let q = t.points.last, q != start {
        angle = atan2(q.y - start.y, q.x - start.x)
      } else if draft?.isStroke == true, world(last) != start {
        let q = AngleGuide.endpoint(from: start, to: world(last))
        angle = atan2(q.y - start.y, q.x - start.x)
      } else if grip == .rotate, let first = moving.first, let hull {
        angle = (target(first, world(last)).angle ?? 0) - (first.angle ?? 0) + hull.rotation
      }
      if let angle {
        let q = world(last)
        let badge = CGRect(x: q.x + 12 / z, y: q.y - 32 / z, width: 54 / z, height: 23 / z)
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: badge, xRadius: 6 / z, yRadius: 6 / z).fill()
        let degrees = (Int((angle * 180 / .pi).rounded()) % 360 + 360) % 360
        paint.label(
          "\(degrees)°", CGPoint(x: badge.minX + 9 / z, y: badge.minY + 3 / z), 13 / z, .white, true
        )
      }
    }
    if !forClass || m.reading.picking, let b = marquee {
      c.setFillColor(NSColor.systemBlue.withAlphaComponent(0.12).cgColor)
      c.fill(b)
      c.setStrokeColor(NSColor.systemBlue.cgColor)
      c.stroke(b, width: 1 / z)
    }
    #if !os(macOS)
      // The pencil has no pointer that shows the size.
      if rubbing && !forClass {
        let (q, r) = (world(last), m.eraserRadius / z)
        c.setStrokeColor(NSColor.darkGray.cgColor)
        c.setLineWidth(1.2 / z)
        c.strokeEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
      }
    #endif
    if trail.page == m.page.id { trail.draw(c, z, dot: laser) }
  }
  func hit(_ p: CGPoint) -> Item? {
    m.page.items.last {
      // Open tape lets through to what lies below, only its edge can be taken.
      let open = m.peeled.contains($0.id)
      return m.page.editable($0, m.privacy) && (open ? $0.outlined : $0).hit(p, 6 / m.scale)
    }
  }
  func erase(_ p: CGPoint) {
    if m.covered(p) { return }  // Nothing disappears unseen.
    if let t = m.annotated {
      let pt = p.applying(t.mediaMatrix.inverted())
      var marks = t.marks?[t.index] ?? []
      let radius = m.eraserRadius / m.scale / max(0.001, abs(t.sx ?? 1))
      if let j = marks.lastIndex(where: { m.erases($0, pt, radius) }),
        let i = m.page.items.firstIndex(where: { $0.id == t.id })
      {
        if !erasing {
          m.checkpoint()
          erasing = true
        }
        if m.eraseMode == "Teilstück" {
          marks.replaceSubrange(j...j, with: marks[j].fragments(at: pt, radius: radius))
        } else {
          marks.remove(at: j)
        }
        m.page.items[i].marks?[t.index] = marks
        m.changed()
      }
      return
    }
    let partly = m.eraseMode == "Teilstück"
    let radius = (partly ? m.eraserRadius : 8) / m.scale
    // A wide eraser touches several strokes at once. Whole objects go one by one, the topmost first.
    let hits = m.page.items.filter {
      m.page.editable($0, m.privacy) && (!m.eraseActive || $0.layerName == m.layer)
        && m.erases($0, p, radius)
    }
    guard let top = hits.last else { return }
    if !erasing {
      m.checkpoint()
      erasing = true
    }
    let gone = Set((partly ? hits : [top]).map(\.id))
    m.page.items = m.page.items.flatMap { t in
      !gone.contains(t.id) ? [t] : partly ? t.fragments(at: p, radius: radius) : []
    }
    m.changed()
  }
  override func mouseDown(with e: NSEvent) {
    last = local(e)
    if !space && m.tool != .hand && !m.reading.picking && pressFrame(world(last)) { return }
    m.finishInline()
    window?.makeFirstResponder(self)
    last = local(e)
    shift = e.modifierFlags.contains(.shift)
    start = world(last)
    if !space, m.cropping == nil, !m.reading.picking, let grip = aidGrip(at: last) {
      pressAid(grip, again: e.clickCount == 2)
      needsDisplay = true
      return
    }
    m.inking.set([.pen, .felt, .marker].contains(m.tool))
    // Choosing an area to read changes nothing on the sheet, so it also works on read-only pages.
    if m.reading.picking {
      marquee = CGRect(origin: start, size: .zero)
      needsDisplay = true
      return
    }
    panning = space || m.tool == .hand
    if panning {
      m.panBegan()
      (tapped, press) = (start, last)
      return
    }
    let p = start
    if m.cropping != nil {
      cropGrip = gripCrop(p)
      return
    }
    guard
      m.tool == .select || m.page.paper == .free
        || CGRect(origin: .zero, size: m.page.size).contains(p)
    else { return }
    if m.tool != .select { m.selection = [] }
    let covered = m.covered(p)
    if !covered, [.select, .hand].contains(m.tool), m.readOnly || e.clickCount == 2, let id = m.courseLink(at: p) {
      m.follow(id)
      return
    }
    if !covered, [.select, .text, .hand].contains(m.tool), !e.modifierFlags.contains(.shift),
      m.textClick(p, open: m.tool == .hand || e.modifierFlags.contains(.command))
    {
      return
    }
    if m.readOnly && [.select, .tape].contains(m.tool) && m.tapTape(p) { return }
    if m.readOnly && ![.select, .lasso, .laser, .pipette, .hand].contains(m.tool) {
      m.refuse()
      return
    }
    // Notes on a picture belong to the picture, a text may lie on another layer.
    let writes = m.tool == .text ? hit(p)?.kind != .text : m.annotated == nil && (m.tool == .warp || m.tool.sides != nil
      || [.pen, .marker, .felt, .line, .arrow, .rect, .oval].contains(m.tool) || m.tool == .erase && m.eraseActive)
    if writes && m.layerClosed() { return }
    switch m.tool {
    case .pipette:
      if let color = sample(at: last) {
        m.ink.color = color.hex
        m.chooseTool(.pen)
      }
      return
    case .bucket:
      m.fillShape(at: p, clear: e.modifierFlags.contains(.option))
      return
    case .warp:
      warpStart = p
      needsWarpCheckpoint = true
      return
    case .lasso: lasso = [p]
    case .space: gap = p
    case .select:
      let active = m.selected
      if !active.isEmpty && !active.contains(where: { $0.kind == .frame }) {
        let box = SelectionBox(active, m.scale)
        if let action = box.grip(p, m.scale, active.count == 1) {
          hull = box
          grip = action
          moving = active
          return
        }
        if e.clickCount == 1 && !e.modifierFlags.contains(.shift)
          && box.rect.contains(p.applying(box.matrix.inverted())) && hit(p)?.kind != .audio
        {
          hull = box
          moving = active
          return
        }
      }
      if let t = hit(p) {
        if t.isTape && e.clickCount == 2 {
          m.peel(!m.peeled.contains(t.id), [t.id])
          return
        }
        if t.kind == .audio
          && (p.applying(t.transform.inverted()).x < t.box.minX + 44 || e.clickCount == 2)
        {
          m.play(t)
          return
        }
        if e.clickCount == 2 && t.media {
          m.annotate(t)
          return
        }
        if e.clickCount == 2 && t.kind == .file {
          m.files.open(t)
          return
        }
        if t.group == nil && e.clickCount >= 1 && t.kind == .table
          && !e.modifierFlags.contains(.shift)
          && (e.clickCount == 2
            || t.box.insetBy(dx: 6, dy: 6).contains(p.applying(t.transform.inverted())))
        {
          m.table(t, point: p)
          return
        }
        if t.kind == .text && (e.clickCount == 2 || t.role == Heading.title && t.value.isEmpty) {
          m.write(at: p, old: t)
          if t.formula != true { m.wordCaret(at: p, item: t, word: true) }
          return
        }
        if e.clickCount == 2 && t.kind == .link, let id = NodeLink.target(t.value) {
          m.follow(id)
          return
        }
        if e.clickCount == 2 && t.kind == .link, let u = URL(string: t.value),
          ["https", "http"].contains(u.scheme)
        {
          if let clip = Clip(t.value) { m.clip = clip } else { NSWorkspace.shared.open(u) }
          return
        }
        if e.modifierFlags.contains(.shift) {
          if m.selection.contains(t.id) {
            m.selection.subtract(m.expandGroups([t.id]))
          } else {
            m.selection.formUnion(m.expandGroups([t.id]))
          }
          return
        }
        if !m.selection.contains(t.id) { m.selection = m.expandGroups([t.id]) }
        moving = m.selected
        hull = SelectionBox(moving, m.scale)
      } else {
        m.selection = []
        marquee = CGRect(origin: p, size: .zero)
      }
    case .text:
      if let t = hit(p), t.kind == .text {
        m.write(at: p, old: t)
        if t.formula != true { m.wordCaret(at: p, item: t, word: false) }
      } else {
        m.write(at: p)
      }
    case .erase:
      rubbing = true
      erase(p)
    case .laser:
      laser = p
      trail.begin(p, on: m.page.id)
    case .tape: draft = Tape.strip(from: p, to: p)
    case .frame: m.insert(Item(kind: .frame, box: CGRect(origin: p, size: a4)))
    case .triangle, .square, .pentagon, .hexagon:
      draft = Polygons.outline(m.tool.sides!, p, p, m.ink)
    case .pen, .marker, .felt, .line, .arrow, .rect, .oval:
      draft = Item(kind: m.tool, box: CGRect(origin: p, size: .zero), ink: m.penInk, points: [p])
      #if os(macOS)
        NSEvent.isMouseCoalescingEnabled = false  // Every position, for round strokes.
      #endif
      if m.pressure || (m.ink.tilt ?? 0) > 0, m.tool == .pen && e.subtype == .tabletPoint {
        draft?.tiltWidths = [inputStrength(e)]
      }
    default: break
    }
    needsDisplay = true
  }
  func dragRect(_ p: CGPoint) -> CGRect {
    CGRect(
      x: min(p.x, start.x), y: min(p.y, start.y), width: abs(p.x - start.x),
      height: abs(p.y - start.y))
  }
  override func mouseDragged(with e: NSEvent) {
    shift = e.modifierFlags.contains(.shift)
    let pos = local(e)
    let p = world(pos)
    if panning {
      m.pan(pos.x - last.x, pos.y - last.y)
      if hypot(pos.x - press.x, pos.y - press.y) > 4 { tapped = nil }
      last = pos
      return
    }
    if m.cropping != nil {
      dragCrop(p)
      return
    }
    if aiding != nil {
      dragAid(p)
      needsDisplay = true
      return
    }
    if let a = warpStart {
      m.pushInk(from: a, to: p, checkpointNeeded: &needsWarpCheckpoint)
      warpStart = p
      needsDisplay = true
      return
    }
    if !lasso.isEmpty { lasso.append(p) }
    if gap != nil { gap = p }
    if !moving.isEmpty {
      if grab == nil { grab = CGPoint(x: start.x * m.scale + m.offset.x, y: start.y * m.scale + m.offset.y) }
      last = pos
      followDrag()
    }
    if laser != nil {
      laser = p
      trail.points.append(p)
    } else if marquee != nil {
      marquee = dragRect(p)
    } else if draft != nil {
      if draft!.isTape {
        last = pos
        draft = Tape.strip(from: start, to: p)
      } else if snapped != nil {
        last = pos
        draft = resized(p)
      } else if let n = m.tool.sides {
        draft = Polygons.outline(n, start, p, m.ink)
      } else if draft!.isStroke {
        last = pos
        draft!.points.append(p)
        draft?.tiltWidths?.append(inputStrength(e))
        awaitRest(pos)
      } else if [.line, .arrow].contains(draft!.kind) {
        last = pos
        draft!.points = [start, shift ? AngleGuide.endpoint(from: start, to: p) : p]
      } else {
        draft!.box = dragRect(p)
      }
    } else if m.tool == .erase {
      // A quick movement must not jump over strokes.
      let from = world(last)
      let steps = max(1, Int(ceil(hypot(p.x - from.x, p.y - from.y) * m.scale / m.eraserRadius)))
      for i in 1...steps {
        let f = CGFloat(i) / CGFloat(steps)
        erase(CGPoint(x: from.x + (p.x - from.x) * f, y: from.y + (p.y - from.y) * f))
      }
      last = pos
    }
    needsDisplay = true
  }
  #if os(macOS)
  override func flagsChanged(with event: NSEvent) {
    shift = event.modifierFlags.contains(.shift)
    if snapped == nil, draft?.kind == .line || draft?.kind == .arrow {
      let p = world(last)
      draft?.points = [start, shift ? AngleGuide.endpoint(from: start, to: p) : p]
    }
    needsDisplay = true
    super.flagsChanged(with: event)
  }
  #endif
  // Objects held at the edge of the view take the view along, also past the start of the page.
  private var followStep: CGPoint {
    guard !moving.isEmpty, grip == .move, let grab else { return .zero }
    func step(_ now: CGFloat, _ from: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
      if now < low + 36 && now < from - 8 { return min(1, (low + 36 - now) / 36) * 12 }
      if now > high - 36 && now > from + 8 { return -min(1, (now - high + 36) / 36) * 12 }
      return 0
    }
    return CGPoint(
      x: step(last.x, grab.x, bounds.minX, bounds.maxX), y: step(last.y, grab.y, bounds.minY, bounds.maxY))
  }
  private func followDrag() {
    guard follow == nil, followStep != .zero else { return }
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
      guard let self, self.followStep != .zero else {
        t.invalidate()
        self?.follow = nil
        return
      }
      let d = self.followStep
      self.m.offset = CGPoint(x: self.m.offset.x + d.x, y: self.m.offset.y + d.y)
    }
    follow = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  // Holding the pen still at the end of a stroke turns it into the shape it looks like.
  private func awaitRest(_ pos: CGPoint) {
    guard rest == nil || hypot(pos.x - restAt.x, pos.y - restAt.y) > 4 else { return }
    rest?.invalidate()
    restAt = pos
    let timer = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in self?.snapShape() }
    rest = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  private func snapShape() {
    guard var t = draft, t.kind == .pen, t.ink.tip == nil, !shift, !aligning, snapped == nil, m.annotated == nil else { return }
    t.finish()
    t.recognizeShape()
    guard t.kind != .pen else { return }
    let p = world(last)
    draft = t.stretched(from: p, to: p)
    snapped = (draft!, p)
    needsDisplay = true
  }
  // Lifting the pen trembles a little and must not change the size.
  private func resized(_ p: CGPoint) -> Item? {
    snapped.map { hypot(p.x - $0.at.x, p.y - $0.at.y) * m.scale < 5 ? $0.shape : $0.shape.stretched(from: $0.at, to: p) }
  }
  func cancelInput() {
    m.inking.set(false)
    rest?.invalidate()
    rest = nil
    snapped = nil
    rubbing = false
    follow?.invalidate()
    follow = nil
    grab = nil
    #if os(macOS)
      NSEvent.isMouseCoalescingEnabled = true
    #endif
    if laser != nil { releaseLaser() }
    warpStart = nil
    aiding = nil
    hull = nil
    grip = .move
    gap = nil
    lasso = []
    panning = false
    tapped = nil
    laser = nil
    marquee = nil
    moving = []
    draft = nil
    erasing = false
    resizing = false
    cropGrip = nil
    reopen = nil
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    shift = e.modifierFlags.contains(.shift)
    let back = reopen
    defer {
      cancelInput()
      if let back { m.reopen(back.0, back.1) }
      m.updateTextBar()
    }
    if panning { m.panEnded() }
    if panning, let tapped { m.tapTape(tapped) }
    if panning || m.cropping != nil { return }
    let p = world(local(e))
    if let aiding {
      if aiding.aids != m.aid { m.aid = aiding.aids }
      return
    }
    if m.reading.picking {
      // A mere click keeps the tool waiting for a drag.
      if let b = marquee, max(b.width, b.height) * m.scale > 8 { m.readArea(b) }
      return
    }
    if !lasso.isEmpty {
      let path = CGMutablePath()
      path.addLines(between: lasso)
      path.closeSubpath()
      m.selection = Set(
        m.page.items.filter { t in
          guard m.page.editable(t, m.privacy) else { return false }
          if t.isStroke {
            return t.points.contains {
              path.contains(
                CGPoint(x: $0.x + t.box.minX, y: $0.y + t.box.minY).applying(t.transform))
            }
          }
          return path.contains(CGPoint(x: t.box.midX, y: t.box.midY))
        }.map { $0.id })
      m.selection = m.expandGroups(m.selection)
      m.tool = .select
      return
    }
    if gap != nil {
      let dy = p.y - start.y
      m.edit { s in
        for i in s.items.indices
        where !s.fixed(s.items[i]) && s.items[i].box.minY >= start.y
          && (!m.privacy || !s.items[i].hidden)
        { s.items[i].box.origin.y += dy }
      }
      m.tool = .select
      return
    }
    if let t = draft, t.isTape {
      if hypot(p.x - start.x, p.y - start.y) * m.scale > 6 {
        m.edit { $0.items.append(Tape.strip(from: start, to: p)) }
      } else {
        m.tapTape(start)
      }
      return
    }
    if var t = draft {
      if let shape = resized(p) {
        t = shape
      } else if let n = m.tool.sides {
        t = Polygons.outline(n, start, p, m.ink)
      } else if t.kind == .line || t.kind == .arrow {
        guard p != start else { return }
        t.points = [start, shift ? AngleGuide.endpoint(from: start, to: p) : p]
        t.finish()
      } else if t.isStroke {
        t.points.append(p)
        let strength = t.tiltWidths?.last ?? 1
        t.tiltWidths?.append(strength)
        if shift { t.straighten(from: start, to: p) } else if aligning { t.align(along: aids.directions(at: start)) }
        t.finish()
        if !shift && !aligning && t.ink.tip == nil && m.autoShapes && m.annotated == nil { t.recognizeShape() }
      } else {
        t.box = dragRect(p)
        if min(t.box.width, t.box.height) < 1 { return }
      }
      if let media = m.annotated, t.isStroke {
        let mark = media.localMark(t)
        if CGRect(origin: .zero, size: media.box.size).intersects(mark.box) {
          m.changeMedia(media.id) { obj in
            var marks = obj.marks ?? [:]
            marks[obj.index, default: []].append(mark)
            obj.marks = marks
          }
        }
        return
      }
      let placed = copies(t).map { m.newItem($0) }
      m.edit { $0.items.append(contentsOf: placed) }
    } else if let b = marquee, !b.isEmpty {
      m.selection = Set(
        m.page.items.filter {
          m.page.editable($0, m.privacy) && b.intersects($0.bounds)
        }.map { $0.id })
      m.selection = m.expandGroups(m.selection)
    } else if !moving.isEmpty, p != start {
      m.edit { s in
        for t in moving {
          if let i = s.items.firstIndex(where: { $0.id == t.id }) { s.items[i] = target(t, p) }
        }
      }
    }
  }
  #if os(macOS)
  override func otherMouseDown(with e: NSEvent) {
    guard e.buttonNumber == 2 else {
      super.otherMouseDown(with: e)
      return
    }
    m.finishInline()
    window?.makeFirstResponder(self)
    middleDrag = local(e)
    m.panBegan()
    NSCursor.closedHand.set()
  }
  override func otherMouseDragged(with e: NSEvent) {
    guard e.buttonNumber == 2, let old = middleDrag else {
      super.otherMouseDragged(with: e)
      return
    }
    let point = local(e)
    m.pan(point.x - old.x, point.y - old.y)
    middleDrag = point
    needsDisplay = true
  }
  override func otherMouseUp(with e: NSEvent) {
    guard e.buttonNumber == 2 else {
      super.otherMouseUp(with: e)
      return
    }
    middleDrag = nil
    m.panEnded()
    window?.invalidateCursorRects(for: self)
    resetPointer()
  }
  func resetPointer() { pointer.set() }
  override func scrollWheel(with e: NSEvent) {
    let precise = e.hasPreciseScrollingDeltas
    let gesture = e.phase != [] || e.momentumPhase != []
    if e.modifierFlags.contains(.command) || !precise || (!gesture && e.scrollingDeltaX == 0) {
      let direction: CGFloat = !gesture && e.isDirectionInvertedFromDevice ? -1 : 1
      let delta = e.scrollingDeltaY * direction * (precise ? 0.012 : 0.12)
      m.zoom(exp(min(0.65, max(-0.65, delta))), at: local(e))
    } else {
      // Devices without gesture phases: a pause separates two swipes.
      if !gesture && e.timestamp - wheelTime > 0.25 {
        m.panEnded()
        m.panBegan()
      }
      wheelTime = e.timestamp
      if e.phase.contains(.began) { m.panBegan() }
      m.pan(e.scrollingDeltaX, e.scrollingDeltaY)
      if !e.phase.isDisjoint(with: [.ended, .cancelled]) { m.panEnded() }
    }
    needsDisplay = true
  }
  override func magnify(with e: NSEvent) { m.zoom(max(0.1, 1 + e.magnification), at: local(e)) }
  override func keyDown(with e: NSEvent) {
    if e.modifierFlags.intersection([.command, .control, .option]).isEmpty, !m.selection.isEmpty,
      (123...126).contains(e.keyCode)
    {
      let step = e.modifierFlags.contains(.shift) ? 10.0 : 1.0
      switch e.keyCode {
      case 123: m.nudge(-step, 0)
      case 124: m.nudge(step, 0)
      case 125: m.nudge(0, step)
      default: m.nudge(0, -step)
      }
      return
    }
    if e.modifierFlags.contains(.shift) && e.charactersIgnoringModifiers?.lowercased() == "b" {
      m.toggleStudio()
      return
    }
    switch e.keyCode {
    case 49:
      space = true
      window?.invalidateCursorRects(for: self)
    case 51, 117: if !m.selection.isEmpty { m.delete() }
    case 53:
      escape()
    default:
      if let t = Canvas.shortcuts[e.charactersIgnoringModifiers ?? ""] {
        m.tool = t
      } else {
        super.keyDown(with: e)
      }
    }
  }
  override func keyUp(with e: NSEvent) {
    if e.keyCode == 49 {
      space = false
      window?.invalidateCursorRects(for: self)
    }
  }
  override func resignFirstResponder() -> Bool {
    space = false
    return true
  }
  #endif
  static let shortcuts: [String: Tool] = [
    "b": .pen, "e": .erase, "v": .select, "h": .hand, "t": .text, "m": .marker, "l": .laser,
    "a": .lasso, "6": .hexagon,
  ]
  func escape() {
    if m.cropping != nil {
      m.cropDraft = nil
      needsDisplay = true
      return
    }
    if m.reading.picking {
      m.reading.stop()
      cancelInput()
      return
    }
    if m.studio {
      m.studio = false
      return
    }
    if m.annotated != nil {
      m.endMarks()
      return
    }
    if m.focusMode {
      m.toggleFocus()
      return
    }
    m.selection = []
    m.tool = .select
  }
  override func selectAll(_ sender: Any?) {
    m.tool = .select
    m.selection = Set(
      m.page.items.filter { m.page.editable($0, m.privacy) }.map {
        $0.id
      })
  }
}

extension Item {
  var spokenName: String {
    let words = value.trimmingCharacters(in: .whitespacesAndNewlines)
    switch kind {
    case .text: return formula == true ? "Formel " + words : words.isEmpty ? "Leeres Textfeld" : words
    case .link: return "Link " + (label ?? words)
    case .image, .pdf, .audio, .file, .table: return words.isEmpty ? kind.rawValue : kind.rawValue + " " + words
    default: return kind.rawValue
    }
  }
}
#if !os(macOS)
  private final class SpokenItem: UIAccessibilityElement {
    var pick: () -> Void = {}
    override func accessibilityActivate() -> Bool {
      pick()
      return true
    }
  }
#endif
