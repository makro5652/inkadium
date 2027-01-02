// Brush variants: nib "studio.<name>" on top of a known tip, so older apps draw the tip.
import AppKit
import PDFKit

private func wave(_ ink: Ink, width: Double? = nil) -> Item {
  var ink = ink
  if let width { ink.width = width }
  var t = Item(kind: .pen, ink: ink)
  for i in 0...90 {
    let x = Double(i) * 4 + 20
    t.points.append(CGPoint(x: x, y: 60 + 22 * sin(x / 38)))
  }
  t.tiltWidths = (0...90).map { 0.75 + 0.4 * sin(Double($0) / 9) }
  t.finish()
  return t
}
// Tone of each block of 8 pixels. Single grains do not count as a difference.
private func tones(_ a: [UInt8]) -> [Int] {
  var result = [Int](repeating: 0, count: 100 * 30 * 3)
  for y in 0..<240 {
    for x in 0..<800 {
      let block = (y / 8 * 100 + x / 8) * 3
      for k in 0..<3 { result[block + k] += Int(a[(y * 800 + x) * 4 + k]) }
    }
  }
  return result
}
private func differing(_ a: [Int], _ b: [Int]) -> Int {
  stride(from: 0, to: a.count, by: 3).filter { i in (i..<i + 3).contains { abs(a[$0] - b[$0]) > 64 * 12 } }.count
}
// Erases twice and compares everything that lies away from the cuts.
private func erased(_ stroke: Item, _ name: String) {
  let before = Smoke.bitmap([stroke])
  func cut(_ t: Item, _ x: Double) -> [Item] {
    t.fragments(at: CGPoint(x: x, y: 60 + 22 * sin(x / 38)), radius: 6)
  }
  let first = cut(stroke, 150)
  precondition(first.count == 2, "\(name): \(first.count) Teile")
  let second = cut(first[1], 270)
  precondition(second.count == 2, "\(name): \(second.count) Teile nach zweitem Schnitt")
  let after = Smoke.bitmap([first[0]] + second)
  let limit = BrushGeometry(stroke).painterly ? 64 : 24
  var different = 0
  for y in 0..<240 {
    for x in 0..<800 where abs(Double(x) / 2 - 150) >= 42 && abs(Double(x) / 2 - 270) >= 42 {
      let i = (y * 800 + x) * 4
      if (0..<3).contains(where: { abs(Int(before[i + $0]) - Int(after[i + $0])) > limit }) { different += 1 }
    }
  }
  precondition(different <= 12, "\(name): \(different) Bildpunkte verändert")
}

func brushVariantTests() throws {
  let all = BrushVariant.allCases
  precondition(all.count >= 14 && Set(StudioBrush.all.map(\.title)).count == BrushTip.allCases.count + all.count)
  // Same width and colour for all, so only the way of drawing counts.
  func neutral(_ ink: Ink) -> Ink {
    var ink = ink
    ink.color = "205080"
    ink.opacity = 1
    return ink
  }
  var pictures = BrushTip.allCases.map { ($0.rawValue, tones(Smoke.bitmap([wave(neutral($0.style), width: 16)]))) }
  for v in all {
    let stroke = wave(neutral(v.style), width: 16)
    let picture = Smoke.bitmap([stroke])
    precondition(picture == Smoke.bitmap([stroke]), "\(v.title) ist nicht deterministisch")
    let tone = tones(picture)
    for (other, image) in pictures {
      let n = differing(tone, image)
      precondition(n >= 20, "\(v.title) sieht aus wie \(other) (\(n))")
    }
    pictures.append((v.title, tone))
    var plain = stroke
    plain.ink.nib = "studio"
    precondition(differing(tone, tones(Smoke.bitmap([plain]))) >= 20, "\(v.title) gleicht der Grundspitze")
    // Unknown names, and names on a foreign tip, draw the tip itself.
    var unknown = stroke
    unknown.ink.nib = "studio.gibtesnicht"
    precondition(Smoke.bitmap([unknown]) == Smoke.bitmap([plain]), v.title)
    unknown.ink.nib = v.rawValue
    unknown.ink.tip = v.tip == .wave ? .dot : .wave
    precondition(BrushVariant(unknown.ink) == nil)

    precondition(!v.style.dynamic, "\(v.title) darf alte Seiten nicht hochstufen")
    let copy = try JSONDecoder().decode(Item.self, from: JSONEncoder().encode(stroke))
    precondition(copy == stroke && Smoke.bitmap([copy]) == picture, v.title)
    var tapered = wave(v.style, width: 16)
    tapered.ink.taper = 0.6
    erased(tapered, v.title)
    var dot = Item(kind: .pen, ink: v.style, points: [CGPoint(x: 200, y: 60)])
    dot.finish()
    precondition(Smoke.bitmap([dot]).contains { $0 < 215 }, "\(v.title): Punkt unsichtbar")
    var long = Item(kind: .pen, ink: v.style, points: (0..<400).map { CGPoint(x: Double($0 % 2) * 2000, y: Double($0)) })
    long.ink.width = 1
    long.finish()
    precondition(long.brushSamples(long.filtered).count <= 4098, v.title)
  }
  print("\(all.count) neue Pinsel: eigenständig, deterministisch, Teilradieren, JSON, Einzelpunkt OK")

  // The PDF shows each brush where the screen shows it.
  let pdf = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
  defer { try? FileManager.default.removeItem(at: pdf) }
  for v in all {
    var page = Sheet(book: "Kunst", name: v.title, paper: .landscape, grid: .plain)
    page.items = [wave(v.style)]
    try Board.writePDF(pdf, [page], FileManager.default.temporaryDirectory)
    let document = PDFDocument(url: pdf)!
    let image = document.page(at: 0)!.thumbnail(of: CGSize(width: 842, height: 595), for: .mediaBox)
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    withExtendedLifetime(document) {}
    let scale = Double(rep.pixelsWide) / 842
    var dark = 0
    for x in stride(from: 20, to: 380, by: 3) {
      for y in stride(from: 20, to: 110, by: 3) {
        let c = rep.colorAt(x: Int(Double(x) * scale), y: Int(Double(y) * scale))!.usingColorSpace(.sRGB)!
        if c.redComponent < 0.85 { dark += 1 }
      }
    }
    precondition(dark > 15, "\(v.title) fehlt im PDF (\(dark))")
  }
  print("PDF-Ausgabe der neuen Pinsel OK")

  // Dynamics: every offered value changes the picture, the same way each time, also after erasing.
  let keys: [(String, WritableKeyPath<Ink, Double?>)] = [
    ("Streuung", \.scatter), ("Größe", \.sizeJitter), ("Winkel", \.angleJitter), ("Farbe", \.hueJitter),
  ]
  for brush in StudioBrush.all {
    for (name, key) in keys {
      let offered = brush.style.stamps && (name != "Winkel" || brush.style.turns)
      var stroke = wave(neutral(brush.style), width: 16)
      let still = Smoke.bitmap([stroke])
      stroke.ink[keyPath: key] = 1
      let moved = Smoke.bitmap([stroke])
      precondition((still != moved) == offered, "\(brush.title): \(name)")
      guard offered else { continue }
      precondition(moved == Smoke.bitmap([stroke]), "\(brush.title): \(name) nicht deterministisch")
      erased(stroke, "\(brush.title) mit \(name)")
    }
    var tilted = wave(brush.style)
    let level = Smoke.bitmap([tilted])
    tilted.ink.tilt = 1
    precondition(Smoke.bitmap([tilted]) == level, "Neigung wirkt nur beim Aufzeichnen")
  }
  // Grey has no hue and still varies.
  precondition(BrushColor.shaded((0.5, 0.5, 0.5), 3, 1) != (0.5, 0.5, 0.5))
  let red = BrushColor.shaded((1, 0, 0), 2, 1)
  precondition(red == (1, 0, 0))
  print("Streuung, Größe, Winkel und Farbe je Tupfer OK")

  // Brushes as files.
  var ink = BrushVariant.leaves.style
  ink.scatter = 0.4
  let data = try BrushFile.data("Ranke", ink)
  let back = try BrushFile.read(data)
  precondition(back.name == "Ranke" && back.ink == ink)
  func changed(_ edit: (inout [String: Any], inout [String: Any]) -> Void) throws -> Data {
    var file = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    var style = file["ink"] as! [String: Any]
    edit(&file, &style)
    if file["ink"] != nil { file["ink"] = style }
    return try JSONSerialization.data(withJSONObject: file)
  }
  let newer = try BrushFile.read(changed { $0["neu"] = 1; $1["spaeter"] = ["a": 1] })
  var expectedInk = ink
  expectedInk.extra = ["spaeter": .object(["a": .int(1)])]
  precondition(newer.ink == expectedInk, "Unbekannte Felder stören")
  var broken = [Data(), Data("kein JSON".utf8), data.dropLast(20), data + Data(repeating: 32, count: BrushFile.limit)]
  broken += try [
    changed { $0["format"] = "anderes"; $1["x"] = 0 }, changed { $0["ink"] = nil; $1["x"] = 0 },
    changed { $0["name"] = "  "; $1["x"] = 0 }, changed { $0["name"] = String(repeating: "x", count: 61); $1["x"] = 0 },
    changed { $0["name"] = "a\nb"; $1["x"] = 0 }, changed { $1["tip"] = "Unbekannt"; $0["x"] = 0 },
    changed { $1["tip"] = nil; $0["x"] = 0 }, changed { $1["width"] = 5000; $0["x"] = 0 },
    changed { $1["width"] = -1; $0["x"] = 0 }, changed { $1["width"] = "breit"; $0["x"] = 0 },
    changed { $1["spacing"] = 0; $0["x"] = 0 }, changed { $1["opacity"] = 3; $0["x"] = 0 },
    changed { $1["hueJitter"] = 1.5; $0["x"] = 0 }, changed { $1["scatter"] = -0.1; $0["x"] = 0 },
    changed { $1["color"] = "zzzzzz"; $0["x"] = 0 }, changed { $1["end"] = "12"; $0["x"] = 0 },
    changed { $1["nib"] = "fountain"; $0["x"] = 0 },
  ]
  for (i, bad) in broken.enumerated() {
    precondition((try? BrushFile.read(Data(bad))) == nil, "Kaputte Datei \(i) angenommen")
  }
  for brush in StudioBrush.all {
    let read = try BrushFile.read(BrushFile.data(brush.title, brush.style))
    precondition(read.ink == brush.style, brush.title)
  }
  var library = Library()
  library.presets = ["Ranke": ink, "Ranke 2": ink]
  precondition(library.freePreset("Ranke") == "Ranke 3" && library.freePreset("Neu") == "Neu")
  print("Pinseldateien: Rundlauf, unbekannte Felder und \(broken.count) kaputte Dateien OK")
}
