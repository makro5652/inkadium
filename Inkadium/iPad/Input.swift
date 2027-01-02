import SwiftUI
import UIKit

// Apple Pencil, fingers and trackpad drive the same mouse functions as on the Mac.
// Two fingers always move and zoom. Once a pencil was used, a single finger moves the page
// while a drawing tool is active, so a resting hand leaves no marks.
final class PadInput: NSObject, UIPencilInteractionDelegate, UIGestureRecognizerDelegate,
  UIEditMenuInteractionDelegate
{
  static let key = "FingerZeichnet"
  static var fingerDraws: Bool {
    get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: key) }
  }
  private static var pencilSeen: Bool {
    get { UserDefaults.standard.bool(forKey: "StiftErkannt") }
    set { UserDefaults.standard.set(newValue, forKey: "StiftErkannt") }
  }
  unowned let canvas: Canvas
  private var active: UITouch?  // Touch that acts as the mouse.
  private var pressed = false  // mouseDown was sent for it.
  private var origin = CGPoint.zero
  private var fingers = [UITouch]()
  private var pan: UITouch?
  private var hold: DispatchWorkItem?
  private lazy var menu = UIEditMenuInteraction(delegate: self)
  init(_ c: Canvas) {
    canvas = c
    super.init()
    c.isMultipleTouchEnabled = true
    c.accessibilityIdentifier = "Zeichenfläche"
    c.accessibilityLabel = "Zeichenfläche"
    let pencil = UIPencilInteraction()
    pencil.delegate = self
    c.addInteraction(pencil)
    let wheel = UIPanGestureRecognizer(target: self, action: #selector(scroll))
    wheel.allowedScrollTypesMask = .all
    wheel.allowedTouchTypes = []
    c.addGestureRecognizer(wheel)
    c.addInteraction(menu)
  }
  private var m: Board { canvas.m }
  private var drawing: Bool {
    !m.reading.picking && ![Tool.select, .text, .hand, .laser, .pipette, .bucket, .frame].contains(m.tool)
  }

  private func event(_ t: UITouch, at p: CGPoint? = nil) -> NSEvent {
    var pressure: Float?
    if t.type == .pencil {
      let force = t.maximumPossibleForce > 0 ? t.force / t.maximumPossibleForce : 0.35
      pressure = Float(pow(max(0, min(1, force)), 0.6))
    }
    let e = NSEvent(
      at: canvas.convert(p ?? t.preciseLocation(in: canvas), to: nil), clicks: t.tapCount,
      pressure: pressure, flags: flags)
    if t.type == .pencil {
      let (flat, way) = (1 - t.altitudeAngle / (.pi / 2), t.azimuthAngle(in: canvas))
      e.tilt = CGPoint(x: flat * cos(way), y: flat * sin(way))
    }
    return e
  }
  var flags: NSEvent.ModifierFlags = []
  private func note(_ e: UIEvent?) {
    flags = []
    guard let f = e?.modifierFlags else { return }
    if f.contains(.shift) { flags.insert(.shift) }
    if f.contains(.alternate) { flags.insert(.option) }
    if f.contains(.command) { flags.insert(.command) }
  }

  func began(_ touches: Set<UITouch>, _ e: UIEvent?) {
    note(e)
    for t in touches {
      if t.type == .pencil {
        if !Self.pencilSeen {
          Self.pencilSeen = true
          Self.fingerDraws = false
        }
        cancel()
        fingers = []
        pan = nil
        active = t
        pressed = true
        canvas.mouseDown(with: event(t))
        if !drawing { wait(t) }
        continue
      }
      // The hand rests on the screen while the pencil writes.
      if active?.type == .pencil { continue }
      if t.type == .direct { fingers.append(t) }
      if fingers.count == 2 {
        hold?.cancel()
        cancel()
        pan = nil
        m.panBegan()
      } else if fingers.count < 2 {
        let grip = canvas.aidGrip(at: t.preciseLocation(in: canvas)) != nil
        if t.type == .direct && drawing && !Self.fingerDraws && !grip {
          pan = t
          m.panBegan()
        } else {
          active = t
          pressed = false
          origin = t.preciseLocation(in: canvas)
        }
        if !grip { wait(t) }
      }
    }
  }
  func moved(_ touches: Set<UITouch>, _ e: UIEvent?) {
    note(e)
    if let t = held, touches.contains(t) {
      let p = t.preciseLocation(in: canvas)
      if hypot(p.x - start.x, p.y - start.y) > 8 { hold?.cancel() }
    }
    if fingers.count >= 2 {
      let (a, b) = (fingers[0], fingers[1])
      guard touches.contains(a) || touches.contains(b) else { return }
      let (p, q) = (a.location(in: canvas), b.location(in: canvas))
      let (r, s) = (a.previousLocation(in: canvas), b.previousLocation(in: canvas))
      let mid = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
      shift(mid.x - (r.x + s.x) / 2, mid.y - (r.y + s.y) / 2)
      let before = hypot(r.x - s.x, r.y - s.y)
      if before > 10 { m.zoom(hypot(p.x - q.x, p.y - q.y) / before, at: mid) }
      return
    }
    if let t = pan, touches.contains(t) {
      let (p, q) = (t.location(in: canvas), t.previousLocation(in: canvas))
      shift(p.x - q.x, p.y - q.y)
      return
    }
    guard let t = active, touches.contains(t) else { return }
    if !pressed {
      let p = t.preciseLocation(in: canvas)
      guard hypot(p.x - origin.x, p.y - origin.y) > 6 else { return }
      press(t)
    }
    for part in e?.coalescedTouches(for: t) ?? [t] { canvas.mouseDragged(with: event(part)) }
  }
  func ended(_ touches: Set<UITouch>, _ e: UIEvent?) {
    note(e)
    hold?.cancel()
    if let t = active, touches.contains(t) {
      if !pressed { press(t) }
      canvas.mouseUp(with: event(t))
      active = nil
      pressed = false
    }
    drop(touches)
  }
  func cancelled(_ touches: Set<UITouch>) {
    hold?.cancel()
    if let t = active, touches.contains(t) { cancel() }
    drop(touches)
  }

  // MARK: Long press on an object

  private weak var held: UITouch?
  private var start = CGPoint.zero
  private func wait(_ t: UITouch) {
    hold?.cancel()
    held = t
    start = t.preciseLocation(in: canvas)
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.pick(self.start) else { return }
      // The touch is used up. It neither draws nor moves anything any more.
      self.cancel()
      if self.pan != nil {
        self.pan = nil
        self.m.panEnded()
      }
      self.menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: self.start))
    }
    hold = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
  }
  // Selects what lies under the finger. A selection of several objects stays together.
  func pick(_ point: CGPoint) -> Bool {
    guard !m.privacy, !m.reading.picking, !m.editingInline, m.annotated == nil else { return false }
    let p = canvas.world(point)
    if !m.selected.isEmpty {
      let box = SelectionBox(m.selected, m.scale)
      if box.rect.contains(p.applying(box.matrix.inverted())) { return true }
    }
    // Thin lines need more room for a finger than for a mouse.
    guard let t = canvas.hit(p) ?? m.page.items.last(where: { m.page.editable($0, false) && $0.hit(p, 14 / m.scale) })
    else { return false }
    m.selection = m.expandGroups([t.id])
    canvas.needsDisplay = true
    return true
  }
  var actions: [UIAction] {
    func action(_ title: String, _ symbol: String, _ attributes: UIMenuElement.Attributes = [], _ run: @escaping () -> Void) -> UIAction {
      UIAction(title: title, image: UIImage(systemName: symbol), attributes: attributes) { _ in run() }
    }
    let copy = action("Kopieren", "doc.on.doc") { [unowned self] in canvas.copySelection() }
    if m.readOnly { return [copy] }
    return [
      copy,
      action("Ausschneiden", "scissors") { [unowned self] in canvas.cut(nil) },
      action("Duplizieren", "plus.square.on.square") { [unowned self] in
        m.duplicate()
        // The copy lies next to the original and wants to be moved.
        let copies = m.selection
        m.chooseTool(.select)
        m.selection = copies
      },
      action("Löschen", "trash", .destructive) { [unowned self] in m.delete() },
    ]
  }
  func editMenuInteraction(
    _ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]
  ) -> UIMenu? { UIMenu(children: actions) }
  func editMenuInteraction(
    _ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration,
    animator: UIEditMenuInteractionAnimating
  ) {
    // With a pen in hand nothing stays selected. The chosen action still needs the selection.
    animator.addCompletion { [weak self] in
      guard let self, self.m.tool != .select else { return }
      self.m.selection = []
      self.canvas.needsDisplay = true
    }
  }

  private func press(_ t: UITouch) {
    pressed = true
    canvas.mouseDown(with: event(t, at: origin))
  }
  private func drop(_ touches: Set<UITouch>) {
    if let t = pan, touches.contains(t) {
      pan = nil
      m.panEnded()
      if t.phase == .ended, t.tapCount == 1 {
        let p = canvas.world(t.location(in: canvas))
        if !m.tapTape(p) { m.tapTitle(p) }
      }
    }
    if fingers.contains(where: touches.contains) {
      // Remaining fingers of a zoom must not start to draw.
      if fingers.count >= 2 { m.panEnded() }
      fingers = fingers.filter { !touches.contains($0) }
    }
  }
  private func cancel() {
    if active != nil && pressed { canvas.cancelInput() }
    active = nil
    pressed = false
  }
  private func shift(_ dx: CGFloat, _ dy: CGFloat) {
    m.pan(dx, dy)
    canvas.needsDisplay = true
  }
  @objc private func scroll(_ g: UIPanGestureRecognizer) {
    if g.state == .began { m.panBegan() }
    defer { if g.state == .ended { m.panEnded() } }
    let d = g.translation(in: canvas)
    g.setTranslation(.zero, in: canvas)
    if g.modifierFlags.contains(.command) {
      m.zoom(exp(min(0.65, max(-0.65, d.y * 0.012))), at: g.location(in: canvas))
    } else {
      shift(d.x, d.y)
    }
  }
  // Double tap on the pencil does what the settings of the iPad say.
  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    switch UIPencilInteraction.preferredTapAction {
    case .ignore, .runSystemShortcut: return
    case .showColorPalette, .showInkAttributes, .showContextualPalette: return m.toggleStudio()
    case .switchPrevious: return m.chooseTool(m.formerTool)
    default: m.chooseTool(m.tool == .erase ? m.formerTool : .erase)
    }
  }
}

extension Canvas {
  func sample(at p: CGPoint) -> NSColor? {
    var pixel = [UInt8](repeating: 0, count: 4)
    guard
      let c = CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    c.translateBy(x: 0, y: 1)
    c.scaleBy(x: 1, y: -1)
    c.translateBy(x: -floor(p.x), y: -floor(p.y))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    paintContent(c, forClass: true)
    return withExtendedLifetime(c) {
      NSColor(
        red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
        blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
  }
  override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { input.began(t, e) }
  override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) { input.moved(t, e) }
  override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { input.ended(t, e) }
  override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { input.cancelled(t) }
  // The canvas takes no text. Without this a menu opened over it can bring up the keyboard.
  override var inputView: UIView? { UIView() }
  override func copy(_ sender: Any?) { copySelection() }
  override func cut(_ sender: Any?) {
    copySelection()
    m.delete()
  }
  override func paste(_ sender: Any?) { m.paste() }
  override func pressesBegan(_ presses: Set<UIPress>, with e: UIPressesEvent?) {
    guard let key = presses.first?.key,
      key.modifierFlags.intersection([.command, .control, .alternate]).isEmpty
    else {
      super.pressesBegan(presses, with: e)
      return
    }
    let shift = key.modifierFlags.contains(.shift)
    let step = shift ? 10.0 : 1.0
    switch key.keyCode {
    case .keyboardLeftArrow where !m.selection.isEmpty: m.nudge(-step, 0)
    case .keyboardRightArrow where !m.selection.isEmpty: m.nudge(step, 0)
    case .keyboardUpArrow where !m.selection.isEmpty: m.nudge(0, -step)
    case .keyboardDownArrow where !m.selection.isEmpty: m.nudge(0, step)
    case .keyboardDeleteOrBackspace, .keyboardDeleteForward:
      if !m.selection.isEmpty { m.delete() }
    case .keyboardEscape: escape()
    default:
      if shift && key.charactersIgnoringModifiers.lowercased() == "b" {
        m.toggleStudio()
      } else if let t = Canvas.shortcuts[key.charactersIgnoringModifiers] {
        m.tool = t
      } else {
        super.pressesBegan(presses, with: e)
      }
    }
  }
}
