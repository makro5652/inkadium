import SwiftUI

// Brush variants: nib "studio.<name>" on top of a known tip, so older apps draw the tip.
enum BrushVariant: String, CaseIterable {
  case graphite = "studio.bleistift6b"
  case crayon = "studio.buntstift"
  case softCharcoal = "studio.kohleweich"
  case sanguine = "studio.roetel"
  case inkBrush = "studio.tuschpinsel"
  case gel = "studio.gelstift"
  case pointed = "studio.spitzfeder"
  case dryBrush = "studio.trockenpinsel"
  case gouache = "studio.gouache"
  case oil = "studio.oel"
  case watercolor = "studio.aquarellnass"
  case pastel = "studio.pastell"
  case sponge = "studio.schwamm"
  case splatter = "studio.farbspritzer"
  case smoke = "studio.rauch"
  case halftone = "studio.halbton"
  case neon = "studio.neon"
  case glitter = "studio.glitzer"
  case crosshatch = "studio.kreuzschraffur"
  case leaves = "studio.blaetter"
  case grass = "studio.gras"
  case contour = "studio.kontur"

  // Nil for unknown names, which then draw the plain tip.
  init?(_ ink: Ink) {
    guard let tip = ink.tip, let nib = ink.nib, let known = Self(rawValue: nib), known.tip == tip
    else { return nil }
    self = known
  }
  // Title, group, tip, width, opacity, spacing, taper.
  private var recipe: (String, BrushGroup, BrushTip, Double, Double, Double, Double) {
    switch self {
    case .graphite: return ("6B-Bleistift", .sketch, .charcoal, 6, 1, 0.17, 0.3)
    case .crayon: return ("Buntstift", .sketch, .chalk, 7, 1, 0.17, 0)
    case .softCharcoal: return ("Weiche Kohle", .sketch, .charcoal, 32, 1, 0.17, 0)
    case .sanguine: return ("Rötel", .sketch, .chalk, 18, 1, 0.17, 0)
    case .inkBrush: return ("Tuschpinsel", .ink, .nib, 18, 1, 0.12, 0.8)
    case .gel: return ("Gelstift", .ink, .nib, 5, 1, 0.17, 0)
    case .pointed: return ("Spitzfeder", .ink, .reed, 13, 1, 0.1, 0.4)
    case .dryBrush: return ("Trockenpinsel", .paint, .bristle, 30, 1, 0.17, 0)
    case .gouache: return ("Gouache", .paint, .bristle, 28, 1, 0.17, 0)
    case .oil: return ("Ölpinsel", .paint, .bristle, 30, 1, 0.17, 0)
    case .watercolor: return ("Aquarell nass", .paint, .wash, 36, 0.62, 0.15, 0)
    case .pastel: return ("Pastell", .paint, .chalk, 24, 1, 0.17, 0)
    case .sponge: return ("Schwamm", .paint, .spray, 42, 0.9, 0.48, 0)
    case .splatter: return ("Farbspritzer", .effect, .spray, 42, 1, 0.55, 0)
    case .smoke: return ("Rauch", .effect, .air, 46, 0.9, 0.09, 0)
    case .halftone: return ("Rasterpunkte", .effect, .spray, 40, 1, 0.17, 0)
    case .neon: return ("Neonröhre", .effect, .glow, 22, 1, 0.17, 0)
    case .glitter: return ("Glitzer", .effect, .star, 30, 1, 0.6, 0)
    case .crosshatch: return ("Kreuzschraffur", .pattern, .hatch, 24, 1, 0.3, 0)
    case .leaves: return ("Blätter", .pattern, .star, 32, 1, 0.16, 0)
    case .grass: return ("Gras", .pattern, .hatch, 34, 1, 0.26, 0)
    case .contour: return ("Konturstift", .pattern, .ribbon, 16, 1, 0.17, 0)
    }
  }
  var title: String { recipe.0 }
  var group: BrushGroup { recipe.1 }
  var tip: BrushTip { recipe.2 }
  // Single stamps on a fixed grid, as opposed to a continuous trace.
  var discrete: Bool { [.sponge, .splatter, .glitter, .crosshatch, .grass].contains(self) }
  var style: Ink {
    var ink = tip.style
    (_, _, _, ink.width, ink.opacity, ink.spacing, ink.taper) = recipe
    ink.nib = rawValue
    return ink
  }
}
enum BrushGroup: String, CaseIterable {
  case sketch = "Skizzieren", ink = "Tuschen", paint = "Malen", effect = "Effekte", pattern = "Muster"
}
struct StudioBrush: Identifiable {
  let id: String, title: String, group: BrushGroup, style: Ink
  static let all: [StudioBrush] =
    BrushTip.allCases.map { .init(id: $0.rawValue, title: $0.rawValue, group: $0.group, style: $0.style) }
    + BrushVariant.allCases.map { .init(id: $0.rawValue, title: $0.title, group: $0.group, style: $0.style) }
  static func of(_ ink: Ink) -> StudioBrush? {
    guard let tip = ink.tip else { return nil }
    let id = BrushVariant(ink)?.rawValue ?? tip.rawValue
    return all.first { $0.id == id }
  }
}
extension BrushTip {
  var group: BrushGroup {
    switch self {
    case .charcoal, .chalk: return .sketch
    case .nib, .reed: return .ink
    case .bristle, .wash: return .paint
    case .air, .spray, .glow: return .effect
    case .dot, .dash, .star, .cross, .hatch, .wave, .ribbon: return .pattern
    }
  }
}

// Random variation from stamp to stamp. Brushes that draw one continuous trace have none.
extension Ink {
  var stamps: Bool {
    if let v = BrushVariant(self) { return v.discrete || v == .leaves || v == .smoke || v == .neon }
    return tip.map { [.dot, .dash, .star, .cross, .hatch, .spray, .air, .glow].contains($0) } ?? false
  }
  // Round stamps look the same in every direction.
  var turns: Bool {
    if let v = BrushVariant(self) { return [.glitter, .crosshatch, .leaves, .grass].contains(v) }
    return tip.map { [.dash, .star, .cross, .hatch].contains($0) } ?? false
  }
  var usesTexture: Bool {
    if let v = BrushVariant(self) {
      return [
        .graphite, .crayon, .softCharcoal, .sanguine, .dryBrush, .watercolor, .pastel, .sponge, .smoke,
        .halftone,
      ].contains(v)
    }
    return tip.map { [.bristle, .wash, .spray, .chalk, .charcoal].contains($0) } ?? false
  }
}
// Values 0...1 that belong to one stamp. The order of the numbers is part of the format.
struct Jitter {
  static let shades = 5
  let across: CGFloat, along: CGFloat, size: CGFloat, turn: CGFloat, shade: Int
  init(_ index: Int) {
    var random = Grain(index &* 7919 &+ 524_287)
    across = random.next() * 2 - 1
    along = random.next() * 2 - 1
    size = random.next()
    turn = random.next() * 2 - 1
    shade = min(Self.shades - 1, Int(random.next() * CGFloat(Self.shades)))
  }
  func move(_ s: BrushPoint, _ ink: Ink) -> BrushPoint {
    var q = s
    if let scatter = ink.scatter {
      let (x, y) = (along * 0.35 * scatter * s.radius, across * 1.2 * scatter * s.radius)
      q.p.x += x * cos(s.angle) - y * sin(s.angle)
      q.p.y += x * sin(s.angle) + y * cos(s.angle)
    }
    if let amount = ink.sizeJitter { q.radius *= 1 - 0.8 * size * amount }
    if let amount = ink.angleJitter, ink.turns { q.angle += turn * .pi * amount }
    return q
  }
}
enum BrushColor {
  typealias RGB = (Double, Double, Double)
  // Shade 2 is the plain colour. Grey has no hue, so the brightness changes as well.
  static func shaded(_ c: RGB, _ shade: Int, _ amount: Double) -> RGB {
    guard shade != 2, amount > 0 else { return c }
    let turn = Double(shade - 2) / 2 * amount * 0.25
    let light = [0.12, -0.24, 0, 0.24, -0.12][shade] * amount
    let (high, low) = (max(c.0, c.1, c.2), min(c.0, c.1, c.2))
    let range = high - low
    var hue = 0.0
    if range > 0 {
      if high == c.0 { hue = (c.1 - c.2) / range } else if high == c.1 { hue = (c.2 - c.0) / range + 2 } else {
        hue = (c.0 - c.1) / range + 4
      }
    }
    let value = min(1, max(0, high + light))
    let strength = high > 0 ? range / high : 0
    hue += turn * 6
    func channel(_ n: Double) -> Double {
      var k = (n + hue).truncatingRemainder(dividingBy: 6)
      if k < 0 { k += 6 }
      return value - value * strength * max(0, min(k, 4 - k, 1))
    }
    return (channel(5), channel(3), channel(1))
  }
  // Towards white (positive) or black (negative).
  static func toned(_ c: RGB, _ tone: Double) -> RGB {
    func f(_ x: Double) -> Double { tone < 0 ? x * (1 + tone) : x + (1 - x) * tone }
    return (f(c.0), f(c.1), f(c.2))
  }
}

// A brush of one's own as a file.
struct BrushFile: Codable {
  static let limit = 65536
  var format = "inkadium-pinsel", version = 1
  var name: String, ink: Ink
  enum Problem: LocalizedError {
    case large, unreadable, values, unnamed
    var errorDescription: String? {
      switch self {
      case .large: return "Die Datei ist zu groß für einen Pinsel."
      case .unreadable: return "Die Datei enthält keinen lesbaren Inkadium-Pinsel."
      case .values: return "Die Pinseldatei enthält ungültige Werte."
      case .unnamed: return "Der Pinsel in der Datei hat keinen gültigen Namen."
      }
    }
  }
  static func data(_ name: String, _ ink: Ink) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(BrushFile(name: name, ink: ink))
  }
  static func read(_ url: URL) throws -> BrushFile {
    // Read no more than needed to see that a file is too large.
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    return try read(try handle.read(upToCount: limit + 1) ?? Data())
  }
  static func read(_ data: Data) throws -> BrushFile {
    guard data.count <= limit else { throw Problem.large }
    guard var file = try? JSONDecoder().decode(BrushFile.self, from: data),
      file.format == "inkadium-pinsel", file.ink.tip != nil, file.ink.foreignTip == nil
    else { throw Problem.unreadable }
    file.name = file.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !file.name.isEmpty, file.name.count <= 60,
      !file.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    else { throw Problem.unnamed }
    let ink = file.ink
    func inside(_ x: Double?, _ range: ClosedRange<Double>) -> Bool { x.map(range.contains) ?? true }
    func colour(_ hex: String) -> Bool { hex.utf8.count == 6 && hex.allSatisfy { $0.isASCII && $0.isHexDigit } }
    guard colour(ink.color), colour(ink.end), inside(ink.width, 0.5...96), inside(ink.smooth, 0...100),
      inside(ink.opacity, 0.02...1), inside(ink.spacing, 0.05...3),
      [ink.texture, ink.taper, ink.scatter, ink.sizeJitter, ink.angleJitter, ink.hueJitter, ink.tilt]
        .allSatisfy({ inside($0, 0...1) }),
      ink.nib.map({ $0 == "studio" || $0.hasPrefix("studio.") && $0.utf8.count <= 64 }) ?? true
    else { throw Problem.values }
    file.ink.presetTool = .pen
    return file
  }
}
extension Library {
  // Adds a number if the name is taken.
  func freePreset(_ name: String) -> String {
    guard presets[name] != nil else { return name }
    return (2...).lazy.map { "\(name) \($0)" }.first { presets[$0] == nil }!
  }
}
