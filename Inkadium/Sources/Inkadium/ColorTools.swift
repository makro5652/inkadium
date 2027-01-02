import SwiftUI

// Own palettes and colour harmonies.
struct ColorSet: Codable, Equatable, Identifiable {
  var id = UUID()
  var name: String
  var colors = [String]()
  static let limit = 28
  static let key = "NWPaletten", chosenKey = "NWPalette"
  // The palette opens from many places that do not know the board.
  static weak var board: Board?
  static func load(_ defaults: UserDefaults = .standard) -> [ColorSet] {
    defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([ColorSet].self, from: $0) } ?? []
  }
  static func store(_ sets: [ColorSet], _ defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(sets), forKey: key)
  }
  mutating func add(_ hex: String) {
    let hex = hex.uppercased()
    if colors.count < Self.limit, !colors.contains(hex) { colors.append(hex) }
  }
  mutating func move(_ hex: String, _ step: Int) {
    guard let i = colors.firstIndex(of: hex), colors.indices.contains(i + step) else { return }
    colors.swapAt(i, i + step)
  }
  // Greys first, then around the colour wheel.
  mutating func sort() {
    func rank(_ hex: String) -> (Double, Double) {
      let c = HSV(hex)
      return c.s < 0.08 ? (-1, c.v) : (c.h, c.v)
    }
    colors.sort { rank($0) < rank($1) }
  }
}

struct HSV {
  var h: Double, s: Double, v: Double  // Hue in degrees, the others 0...1.
  init(_ hex: String) {
    let x = Int(hex, radix: 16) ?? 0
    let (r, g, b) = (Double(x >> 16) / 255, Double((x >> 8) & 255) / 255, Double(x & 255) / 255)
    let (high, low) = (max(r, g, b), min(r, g, b))
    let d = high - low
    v = high
    s = high == 0 ? 0 : d / high
    h = d == 0 ? 0 : high == r ? (g - b) / d : high == g ? (b - r) / d + 2 : (r - g) / d + 4
    h = (h * 60 + 360).truncatingRemainder(dividingBy: 360)
  }
  var hex: String {
    func part(_ n: Double) -> Int {
      let k = (n + h / 60).truncatingRemainder(dividingBy: 6)
      return Int(((v - v * s * max(0, min(k, 4 - k, 1))) * 255).rounded())
    }
    return String(format: "%02X%02X%02X", part(5), part(3), part(1))
  }
}
enum Harmony: String, CaseIterable {
  case complement = "Komplementär"
  case analog = "Analog"
  case triad = "Triadisch"
  case split = "Geteilt-komplementär"
  var short: String { self == .complement ? "Kompl." : self == .split ? "Geteilt" : rawValue }
  // Grey has no hue to turn.
  func colors(_ hex: String) -> [String] {
    let c = HSV(hex)
    guard c.s >= 0.08, c.v >= 0.08 else { return [] }
    let turns: [Double] = self == .complement ? [180] : self == .analog ? [330, 30] : self == .triad ? [120, 240] : [150, 210]
    return turns.map {
      var t = c
      t.h = (c.h + $0).truncatingRemainder(dividingBy: 360)
      return t.hex
    }
  }
}

// Median cut over the distinct colours, so that a large plain background does not use up all places.
enum MainColors {
  static func find(_ pixels: [UInt8], _ count: Int = 8) -> [String] {  // RGBA, premultiplied.
    typealias Bin = (sum: [Double], n: Double)
    var bins = [Int: Bin]()
    for i in stride(from: 0, to: pixels.count - 3, by: 4) where pixels[i + 3] > 127 {
      let rgb = (0..<3).map { min(255, Double(pixels[i + $0]) * 255 / Double(pixels[i + 3])) }
      let key = rgb.reduce(0) { $0 << 5 | Int($1) >> 3 }
      let old = bins[key] ?? ([0, 0, 0], 0)
      bins[key] = (zip(old.sum, rgb).map { $0 + $1 }, old.n + 1)
    }
    func mean(_ b: Bin, _ k: Int) -> Double { b.sum[k] / b.n }
    func widest(_ box: [Bin]) -> (k: Int, range: Double) {
      (0..<3).map { k in
        let values = box.map { mean($0, k) }
        return (k, values.max()! - values.min()!)
      }.max { $0.1 < $1.1 }!
    }
    var boxes = bins.isEmpty ? [] : [bins.sorted { $0.key < $1.key }.map(\.value)]
    while boxes.count < count {
      let spans = boxes.map(widest)
      // Shades closer than this look alike.
      guard let i = boxes.indices.max(by: { spans[$0].range < spans[$1].range }), spans[i].range > 24 else { break }
      let sorted = boxes[i].sorted { mean($0, spans[i].k) < mean($1, spans[i].k) }
      boxes[i] = Array(sorted[..<(sorted.count / 2)])
      boxes.append(Array(sorted[(sorted.count / 2)...]))
    }
    let found = boxes.map { box -> (String, Double) in
      let n = box.reduce(0) { $0 + $1.n }
      let c = (0..<3).map { k in Int((box.reduce(0) { $0 + $1.sum[k] } / n).rounded()) }
      return (String(format: "%02X%02X%02X", c[0], c[1], c[2]), n)
    }
    var seen = Set<String>()
    return found.sorted { ($0.1, $0.0) > ($1.1, $1.0) }.map(\.0).filter { seen.insert($0).inserted }
  }
}
extension Board {
  var pictures: [Item] {
    let all = page.items.filter { $0.kind == .image && page.visible($0) && !(privacy && $0.hidden) }
    let chosen = all.filter { selection.contains($0.id) }
    return chosen.isEmpty ? all : chosen
  }
  func mainColors(_ t: Item) -> [String] {
    guard assetExists(t) else { return [] }
    let side = 96.0, f = side / max(t.box.width, t.box.height, 1)
    let (w, h) = (max(1, Int(t.box.width * f)), max(1, Int(t.box.height * f)))
    var plain = t
    (plain.marks, plain.angle, plain.sx, plain.sy) = (nil, nil, nil, nil)
    plain.box = CGRect(x: 0, y: 0, width: w, height: h)
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    pixels.withUnsafeMutableBytes { bytes in
      guard let c = CGContext(
        data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      c.translateBy(x: 0, y: CGFloat(h))
      c.scaleBy(x: 1, y: -1)
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
      Paint(assets).draw(plain)
      NSGraphicsContext.restoreGraphicsState()
    }
    return MainColors.find(pixels)
  }
  private func assetExists(_ t: Item) -> Bool {
    FileManager.default.fileExists(atPath: assets.appendingPathComponent(t.asset).path)
  }
}

// Chooses, creates, orders and deletes palettes.
struct ColorSetMenu: View {
  @Binding var sets: [ColorSet]
  @Binding var chosen: String
  let hex: String
  @State private var deleting = false
  private var index: Int? { sets.firstIndex { $0.id.uuidString == chosen } }
  private func add(_ name: String, _ colors: [String]) {
    let set = ColorSet(name: name, colors: colors)
    sets.append(set)
    ColorSet.store(sets)
    chosen = set.id.uuidString
  }
  private func move(_ step: Int) {
    guard let i = index, sets.indices.contains(i + step) else { return }
    sets.swapAt(i, i + step)
    ColorSet.store(sets)
  }
  var body: some View {
    let pictures = ColorSet.board?.pictures ?? []
    Menu(index.map { sets[$0].name } ?? "Pantone") {
      Picker("Palette", selection: $chosen) {
        Text("Pantone").tag("")
        ForEach(sets) { Text($0.name).tag($0.id.uuidString) }
      }.pickerStyle(.inline)
      Divider()
      Button("Neue Palette") { add("Palette \(sets.count + 1)", [hex.uppercased()]) }
      if pictures.count == 1 {
        Button("Palette aus dem Bild") { take(pictures[0], "Bildfarben") }
      } else if !pictures.isEmpty {
        Menu("Palette aus einem Bild") {
          ForEach(Array(pictures.enumerated()), id: \.element.id) { i, t in
            Button("Bild \(i + 1) " + t.value) { take(t, "Bild \(i + 1)") }
          }
        }
      }
      if let i = index {
        Divider()
        Button("Farben nach Farbton ordnen") {
          sets[i].sort()
          ColorSet.store(sets)
        }
        Button("Palette weiter nach oben") { move(-1) }.disabled(i == 0)
        Button("Palette weiter nach unten") { move(1) }.disabled(i == sets.count - 1)
        Button("Palette löschen …", role: .destructive) { deleting = true }
      }
    }.fixedSize().accessibilityLabel("Palette wählen")
      .confirmationDialog("Palette „\(index.map { sets[$0].name } ?? "")“ löschen?", isPresented: $deleting) {
        Button("Löschen", role: .destructive) {
          sets.removeAll { $0.id.uuidString == chosen }
          ColorSet.store(sets)
          chosen = ""
        }
      }
  }
  private func take(_ t: Item, _ name: String) {
    let colors = ColorSet.board?.mainColors(t) ?? []
    if !colors.isEmpty { add(name, colors) }
  }
}
struct ColorSetEditor<Swatch: View>: View {
  @Binding var sets: [ColorSet]
  let index: Int, hex: String, cell: CGFloat
  let swatch: (String) -> Swatch
  private func change(_ f: (inout ColorSet) -> Void) {
    f(&sets[index])
    ColorSet.store(sets)
  }
  var body: some View {
    let set = sets[index]
    TextField("Name der Palette", text: Binding(get: { set.name }, set: { name in change { $0.name = name } }))
      .textFieldStyle(.roundedBorder).accessibilityLabel("Name der Palette")
    LazyVGrid(
      columns: Array(repeating: GridItem(.fixed(cell), spacing: 4), count: 7), alignment: .leading, spacing: 4
    ) {
      ForEach(set.colors, id: \.self) { color in
        swatch(color).contextMenu {
          Button("Nach links") { change { $0.move(color, -1) } }
          Button("Nach rechts") { change { $0.move(color, 1) } }
          Button("Entfernen", role: .destructive) { change { $0.colors.removeAll { $0 == color } } }
        }
      }
      if set.colors.count < ColorSet.limit, !set.colors.contains(hex.uppercased()) {
        Button { change { $0.add(hex) } } label: {
          Image(systemName: "plus.circle").font(.system(size: cell - 14)).frame(width: cell, height: cell)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Aktuelle Farbe aufnehmen").accessibilityLabel("Aktuelle Farbe aufnehmen")
      }
    }
  }
}
