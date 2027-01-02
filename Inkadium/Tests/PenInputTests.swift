import AppKit
import PDFKit

private func near(_ a: CGPoint, _ b: CGPoint, _ limit: Double = 0.001) -> Bool { hypot(a.x - b.x, a.y - b.y) < limit }
private extension Item {
  var onSheet: [CGPoint] { points.map { CGPoint(x: $0.x + box.minX, y: $0.y + box.minY).applying(transform) } }
}

func penInputTests() throws {
  let d = UserDefaults.standard
  func forget() { [PenCurve.key, DrawingAids.key].forEach(d.removeObject) }
  forget()
  defer { forget() }
  let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("../../work/" + UUID().uuidString)
  let m = Board(root: root)
  let canvas = Canvas(m)
  canvas.frame = CGRect(x: 0, y: 0, width: 700, height: 800)
  m.canvas = canvas
  m.page = Sheet(name: "Eingabe", paper: .portrait, grid: .plain)
  m.scale = 1
  m.offset = .zero

  // A pressure and a tilt make it an event of a tablet.
  func event(_ type: NSEvent.EventType, _ p: CGPoint, _ pressure: Double? = nil, _ tilt: Double = 0, clicks: Int = 1,
    flags: NSEvent.ModifierFlags = []) -> NSEvent
  {
    let e = NSEvent.mouseEvent(
      with: type, location: canvas.convert(p, to: nil), modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
      eventNumber: 0, clickCount: clicks, pressure: Float(pressure ?? 1))!
    guard let pressure, let c = e.cgEvent else { return e }
    c.setIntegerValueField(.mouseEventSubtype, value: 1)
    c.setDoubleValueField(.mouseEventPressure, value: pressure)
    c.setDoubleValueField(.tabletEventTiltX, value: tilt)
    return NSEvent(cgEvent: c)!
  }
  func draw(_ points: [CGPoint], _ pressure: Double? = nil, _ tilt: Double = 0, flags: NSEvent.ModifierFlags = []) {
    canvas.mouseDown(with: event(.leftMouseDown, points[0], pressure, tilt, flags: flags))
    for p in points.dropFirst() { canvas.mouseDragged(with: event(.leftMouseDragged, p, pressure, tilt, flags: flags)) }
    canvas.mouseUp(with: event(.leftMouseUp, points.last!, pressure, tilt, flags: flags))
  }
  let wave = (0...30).map { CGPoint(x: 150 + Double($0) * 5, y: 200 + 30 * sin(Double($0) / 4)) }

  // Pressure curve
  let steps = (0...100).map { Double($0) / 100 }
  for p in steps {
    precondition(PenCurve.strength(p, 1) == max(0.2, min(1.65, p * 1.5 + 0.15)))
    precondition(PenCurve.strength(p, 0.6) >= PenCurve.strength(p, 1) && PenCurve.strength(p, 1) >= PenCurve.strength(p, 1.7))
  }
  for (_, g) in PenCurve.presets + [("", 0.4), ("", 2.5)] {
    let values = steps.map { PenCurve.strength($0, g) }
    precondition(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 } && values[0] == 0.2 && values[100] == 1.65)
  }
  precondition(PenCurve.exponent == 1)
  m.usePen(BrushTip.charcoal.style)
  draw(wave, 0.5)
  let normal = m.page.items.last!
  precondition(normal.tiltWidths!.count == normal.points.count, "\(normal.tiltWidths!.count) \(normal.points.count)")
  precondition(normal.tiltWidths!.allSatisfy { abs($0 - 0.9) < 0.005 }, "\(normal.tiltWidths![0])")
  d.set(1.7, forKey: PenCurve.key)
  draw(wave, 0.5)
  precondition(m.page.items[0] == normal, "gespeicherte Striche bleiben")
  let soft = m.page.items.last!.tiltWidths!
  precondition(soft.allSatisfy { abs($0 - PenCurve.strength(0.5, 1.7)) < 0.005 }, "genau einmal angewandt")
  draw(wave)
  precondition(m.page.items.last!.tiltWidths == nil, "Maus ohne Druck")
  d.removeObject(forKey: PenCurve.key)

  // Tilt
  precondition(PenCurve.spread(1, 0) == 1 && PenCurve.spread(0.35, 1) == 1 && PenCurve.spread(1, 1) == 4)
  let spreads = steps.map { PenCurve.spread($0, 0.7) }
  precondition(zip(spreads, spreads.dropFirst()).allSatisfy { $0 <= $1 })
  draw(wave, 0.5, 0.9)
  precondition(m.page.items.last!.tiltWidths == normal.tiltWidths, "ohne Neigungswert am Pinsel wie bisher")
  m.ink.tilt = 1
  draw(wave, 0.5, 0.1)
  precondition(m.page.items.last!.tiltWidths == normal.tiltWidths, "aufrecht")
  draw(wave, 0.5, 0.9)
  let flat = m.page.items.last!
  precondition(flat.tiltWidths!.count == flat.points.count && flat.tiltWidths!.allSatisfy { abs($0 - 3.6) < 0.02 }, "\(flat.tiltWidths![0])")
  let w = flat.ink.width
  precondition(abs(flat.brushSamples(flat.filtered)[9].radius - w / 2 * 3.6) < 0.2)
  precondition(flat.box.insetBy(dx: w * 1.8, dy: w * 1.8).contains(CGPoint(x: wave[0].x + w * 1.8, y: wave[0].y)))
  precondition(m.erases(flat, CGPoint(x: wave[15].x, y: wave[15].y - w * 1.5), 1), "auch am Rand zu treffen")
  precondition(!m.erases(normal, CGPoint(x: wave[15].x, y: wave[15].y - w * 1.5), 1))
  let parts = flat.fragments(at: wave[15], radius: 2)
  precondition(parts.count == 2 && parts.allSatisfy { $0.tiltWidths!.count == $0.points.count && $0.tiltWidths!.max()! > 3.5 })
  var old = normal
  old.tiltWidths = normal.points.map { _ in 5 }
  precondition(abs(old.brushSamples(old.filtered)[9].radius - w / 2 * 1.5) < 0.0001, "alte Striche behalten ihre Grenze")
  m.pressure = false
  draw(wave, 0.5, 0.9)
  precondition(m.page.items.last!.tiltWidths!.allSatisfy { abs($0 - 4) < 0.001 }, "Neigung auch ohne Druck")
  m.usePen(PenPreset.defaults[2].ink)
  m.ink.tilt = 1
  m.autoShapes = true
  let ring = (0...40).map { i in CGPoint(x: 300 + 70 * cos(Double(i) / 20 * .pi), y: 400 + 70 * sin(Double(i) / 20 * .pi)) }
  draw(ring, 0.5, 0.9)
  let circle = m.page.items.last!
  precondition(circle.kind == .oval && circle.tiltWidths == nil && abs(circle.box.width - 140) < 4, "\(circle.kind) \(circle.box)")
  m.autoShapes = false

  // Symmetry: every copy is the exact image of the stroke, one undo takes all of them back.
  m.toggleStudio()
  m.activateStudio(.bristle)
  m.ink.scatter = 0.4
  let center = CGPoint(x: 260, y: 330)
  for turn in [0, 0.4, -2.5] {
    m.aid = DrawingAids(center: center, angle: turn)
    func rotated(_ p: CGPoint, _ a: Double) -> CGPoint {
      let (x, y) = (p.x - center.x, p.y - center.y)
      return CGPoint(x: center.x + x * cos(a) - y * sin(a), y: center.y + x * sin(a) + y * cos(a))
    }
    // Mirrored at the line through the center with this direction.
    func mirror(_ p: CGPoint, _ way: Double) -> CGPoint {
      let q = rotated(p, -way)
      return rotated(CGPoint(x: q.x, y: 2 * center.y - q.y), way)
    }
    for n in 3...12 {
      m.aid.segments = n
      let rays = (0..<n).map { 2 * Double.pi * Double($0) / Double(n) }
      let up = turn - .pi / 2
      let images: [(String, [(CGPoint) -> CGPoint])] = [
        ("Aus", [{ $0 }]), ("Links/rechts", [{ $0 }, { mirror($0, up) }]), ("Oben/unten", [{ $0 }, { mirror($0, turn) }]),
        ("Vierfach", [{ $0 }, { mirror($0, up) }, { mirror($0, turn) }, { rotated($0, .pi) }]),
        ("Radial", rays.map { a in { rotated($0, a) } }),
        ("Mandala", rays.flatMap { a in [{ rotated($0, a) }, { mirror(rotated($0, a), up) }] }),
      ]
      for (mode, maps) in images {
        m.symmetry = mode
        let (count, past) = (m.page.items.count, m.past.count)
        draw(wave, 0.7)
        let made = Array(m.page.items[count...])
        precondition(made.count == maps.count && Set(made.map(\.id)).count == made.count, mode)
        for (item, map) in zip(made, maps) {
          precondition(zip(item.onSheet, made[0].onSheet).allSatisfy { near($0, map($1)) }, "\(mode) \(n) \(turn)")
          precondition(item.points == made[0].points && item.tiltWidths == made[0].tiltWidths && item.ink == made[0].ink)
          precondition(item.grain == made[0].grain && item.tiltWidths?.count == item.points.count && BrushGeometry(made[0]).matches(item))
        }
        precondition(m.past.count <= 60 && (past == 60 || m.past.count == past + 1))
        m.undo()
        precondition(m.page.items.count == count, "ein Rückgängig-Schritt")
      }
    }
  }
  // As stored before 1.10.
  let plain = normal.reflected("Vierfach", around: center)
  precondition(plain.map { $0.sx ?? 1 } == [1, -1, 1, -1] && plain.map { $0.sy ?? 1 } == [1, 1, -1, -1] && plain.allSatisfy { $0.angle == nil })
  m.symmetry = "Links/rechts"
  m.aid = DrawingAids(center: center)
  m.chooseTool(.rect)
  let before = m.page.items.count
  draw([CGPoint(x: 280, y: 100), CGPoint(x: 330, y: 160)])
  precondition(m.page.items.count == before + 2 && abs(m.page.items.last!.bounds.minX - 190) < 0.01, "auch Formen")

  // Handles
  m.chooseTool(.pen)
  let (count, past) = (m.page.items.count, m.past.count)
  func handle(_ grip: AidGrip) -> CGPoint { canvas.aidHandles.first { $0.grip == grip }!.p }
  let c = handle(.center)
  draw([c, CGPoint(x: c.x + 20, y: c.y + 9), CGPoint(x: c.x + 40, y: c.y - 30)])
  precondition(near(canvas.symmetryCenter, CGPoint(x: 300, y: 300)))
  draw([handle(.turn), CGPoint(x: 400, y: 301)])
  precondition(abs(m.aid.angle - .pi / 2) < 0.0001, "rastet ein: \(m.aid.angle)")
  draw([handle(.turn), CGPoint(x: 350, y: 365)])
  precondition(abs(m.aid.angle - .pi / 2 - atan2(65, 50)) < 0.0001)
  canvas.mouseDown(with: event(.leftMouseDown, handle(.center), clicks: 2))
  canvas.mouseUp(with: event(.leftMouseUp, handle(.center), clicks: 2))
  precondition(m.aid.center == nil && near(canvas.symmetryCenter, m.page.rect(0).center))
  precondition(m.page.items.count == count && m.past.count == past, "Griffe zeichnen nicht")
  precondition(DrawingAids.load()[m.page.id.uuidString] == m.aid, "auf dem Gerät gemerkt")
  m.symmetry = "Aus"
  m.toggleStudio()

  // Guides appear on the own screen only.
  func picture(_ paint: (CGContext) -> Void) -> [UInt8] {
    var bytes = [UInt8](repeating: 255, count: 700 * 800 * 4)
    bytes.withUnsafeMutableBytes {
      let c = CGContext(
        data: $0.baseAddress, width: 700, height: 800, bitsPerComponent: 8, bytesPerRow: 2800,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
      paint(c)
      NSGraphicsContext.restoreGraphicsState()
    }
    return bytes
  }
  func views() throws -> [[UInt8]] {
    let url = root.appendingPathComponent("Hilfen.pdf")
    try m.exportPDF(url, [m.page])
    let file = PDFDocument(url: url)!
    return [
      picture { canvas.paintContent($0, forClass: false) }, picture { canvas.paintContent($0, forClass: true) },
      picture { file.page(at: 0)!.draw(with: .mediaBox, to: $0) },
    ]
  }
  m.aid = DrawingAids()
  let none = try views()
  precondition(Set(none[2]).count > 20, "das PDF zeigt die Striche")
  let sheet = m.page
  for kind in GuideKind.allCases where kind != .none {
    m.chooseGuide(kind)
    let now = try views()
    precondition(now[0] != none[0] && now[1] == none[1] && now[2] == none[2], kind.rawValue)
    precondition(m.page == sheet && canvas.aids.vanish.count == (kind == .iso ? 0 : kind == .one ? 1 : 2))
  }

  // Aligned strokes
  func bound(_ a: CGPoint, _ b: CGPoint) -> Item {
    draw((0...20).map { i in
      let f = Double(i) / 20
      return CGPoint(x: a.x + (b.x - a.x) * f + 3 * sin(f * 9), y: a.y + (b.y - a.y) * f + 3 * sin(f * 12))
    }, 0.6)
    return m.page.items.last!
  }
  m.usePen(PenPreset.defaults[2].ink)
  m.aid.vanish = [CGPoint(x: 60, y: 300), CGPoint(x: 560, y: 320)]
  let a = CGPoint(x: 300, y: 500)
  func off(_ t: Item, _ target: CGPoint) -> Double {
    let l = hypot(target.x - a.x, target.y - a.y)
    return t.onSheet.map { abs(($0.x - a.x) * (target.y - a.y) - ($0.y - a.y) * (target.x - a.x)) / l }.max()!
  }
  precondition(off(bound(a, CGPoint(x: 200, y: 410)), m.aid.vanish[0]) > 1, "ohne Ausrichten frei")
  m.aid.align = true
  for (end, target) in [(CGPoint(x: 200, y: 410), m.aid.vanish[0]), (CGPoint(x: 420, y: 420), m.aid.vanish[1]), (CGPoint(x: 310, y: 640), CGPoint(x: 300, y: 0))] {
    let t = bound(a, end)
    precondition(t.isStroke && t.points.count == 22 && t.tiltWidths?.count == 22 && off(t, target) < 0.001, "\(end)")
  }
  m.chooseGuide(.iso)
  for (end, target) in [(CGPoint(x: 400, y: 450), CGPoint(x: 300 + cos(Double.pi / 6), y: 499.5)), (CGPoint(x: 200, y: 450), CGPoint(x: 300 - cos(Double.pi / 6), y: 499.5))] {
    precondition(off(bound(a, end), target) < 0.001)
  }
  m.chooseGuide(.one)
  precondition(off(bound(a, CGPoint(x: 420, y: 510)), CGPoint(x: 600, y: 500)) < 0.001, "waagerecht")
  m.privacy = true
  precondition(!canvas.aligning && canvas.aidHandles.isEmpty)
  m.privacy = false
  m.aid = DrawingAids()
  precondition(m.aids.isEmpty)

  // Colours
  let six = ["C01020", "20A040", "1030C0", "F0D020", "F4F4F4", "101010"]
  var pixels = [UInt8]()
  for (i, hex) in six.enumerated() {
    let x = Int(hex, radix: 16)!
    // The background takes most of the picture.
    for _ in 0..<(hex == "F4F4F4" ? 9000 : 100 + i) { pixels += [UInt8(x >> 16), UInt8((x >> 8) & 255), UInt8(x & 255), 255] }
  }
  pixels += [9, 200, 200, 0]
  let found = MainColors.find(pixels)
  precondition(Set(found) == Set(six) && found[0] == "F4F4F4", "\(found)")
  precondition(MainColors.find([]).isEmpty)
  let sample = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("../Testmaterial/Farbprobe.png")
  try m.load(sample, at: CGPoint(x: 300, y: 300))
  let main = m.mainColors(m.pictures.last!)
  precondition((5...8).contains(main.count) && Set(main).count == main.count, "\(main)")
  for hex in six + Palette.colors.map(\.hex) { precondition(HSV(hex).hex == hex, hex) }
  precondition(Harmony.complement.colors("FF0000") == ["00FFFF"] && Harmony.triad.colors("FF0000") == ["00FF00", "0000FF"])
  precondition(Harmony.analog.colors("FF0000") == ["FF0080", "FF8000"] && Harmony.split.colors("FF0000") == ["00FF80", "0080FF"])
  precondition(Harmony.allCases.allSatisfy { $0.colors("808080").isEmpty })
  let suite = "NWPaletten-" + UUID().uuidString
  let store = UserDefaults(suiteName: suite)!
  defer { store.removePersistentDomain(forName: suite) }
  var set = ColorSet(name: "Chemie", colors: ["0000FF", "FF0000"])
  set.add("ff0000")
  set.add("808080")
  set.move("0000FF", 1)
  precondition(set.colors == ["FF0000", "0000FF", "808080"])
  set.move("FF0000", -1)
  set.sort()
  precondition(set.colors == ["808080", "FF0000", "0000FF"])
  ColorSet.store([set, ColorSet(name: "Leer")], store)
  precondition(ColorSet.load(store).map(\.name) == ["Chemie", "Leer"] && ColorSet.load(store)[0] == set)

  // Taking over a pen again and again does not change its width, nor anything in the library.
  m.lib.presets["Meiner"] = Ink(width: 9)
  for style in [PenPreset.defaults[0].ink, PenPreset.defaults[5].ink, PenPreset.defaults[6].ink, BrushTip.wash.style] {
    if style.tip != nil { m.toggleStudio() }
    m.usePen(style)
    m.ink.scatter = 0.3
    m.ink.color = "123456"
    let pen = (m.tool, m.ink)
    draw(wave)
    if m.studio { m.toggleStudio() }
    for _ in 0..<10 {
      let t = m.page.items.last!
      m.usePen(PenPreset.defaults[1].ink)
      let (lib, past) = (m.lib, m.past.count)
      m.chooseTool(.select)
      m.selection = [t.id]
      m.adoptPen(t)
      precondition(m.lib == lib && m.past.count == past && m.selection.isEmpty)
      precondition(m.tool == pen.0 && abs(m.ink.width - pen.1.width) < 0.000001 && m.studio == (style.tip != nil), "\(m.tool) \(m.ink.width)")
      var same = m.ink
      same.width = pen.1.width
      precondition(same == pen.1)
      draw(wave)
      if m.studio { m.toggleStudio() }
    }
  }
  print("Druckkurve, Neigung, Symmetrie, Hilfslinien, Farben und Stift übernehmen OK")
}
