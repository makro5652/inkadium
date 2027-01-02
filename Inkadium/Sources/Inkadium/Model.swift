import AVFoundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

let a4 = CGSize(width: 210 * 72.0 / 25.4, height: 297 * 72.0 / 25.4)
enum Paper: String, Codable, CaseIterable {
  case free = "Endlos"
  case portrait = "A4 Hoch"
  case landscape = "A4 Quer"
  var size: CGSize { self == .landscape ? CGSize(width: a4.height, height: a4.width) : a4 }
}
enum Grid: String, Codable, CaseIterable {
  case plain = "Blanko"
  case dots = "Punkte"
  case squares = "Karos"
  case lines = "Linien"
}
enum Tool: String, Codable, CaseIterable {
  case pipette = "Pipette"
  case bucket = "Fläche füllen"
  case warp = "Verformen"
  case select = "Auswahl"
  case hand = "Hand"
  case pen = "Stift"
  case marker = "Textmarker"
  case erase = "Radierer"
  case text = "Text"
  case line = "Linie"
  case arrow = "Pfeil"
  case rect = "Rechteck"
  case oval = "Ellipse"
  case triangle = "Dreieck"
  case square = "Quadrat"
  case pentagon = "Fünfeck"
  case hexagon = "Sechseck"
  var sides: Int? {
    switch self {
    case .triangle: return 3
    case .square: return 4
    case .pentagon: return 5
    case .hexagon: return 6
    default: return nil
    }
  }
  case laser = "Laser"
  case tape = "Klebeband"  // Makes rectangles, no object has this kind.
  case frame = "Druckrahmen"
  case image = "Bild"
  case pdf = "PDF"
  case audio = "Audio"
  case link = "Link"
  case lasso = "Lasso"
  case space = "Platz einfügen"
  case felt = "Marker"
  case table = "Tabelle"
  case file = "Datei"
  var icon: String {
    switch self {
    case .pipette: return "eyedropper"
    case .bucket: return "drop.fill"
    case .warp: return "hand.draw"
    case .lasso: return "lasso"
    case .space: return "arrow.up.and.down"
    case .felt: return "paintbrush.pointed"
    case .table: return "tablecells"
    case .file: return "paperclip"
    case .select: return "cursorarrow"
    case .hand: return "hand.raised"
    case .pen: return "pencil.tip"
    case .marker: return "highlighter"
    case .erase: return "eraser"
    case .text: return "character.textbox"
    case .line: return "line.diagonal"
    case .arrow: return "arrow.up.right"
    case .rect: return "rectangle"
    case .oval: return "oval"
    case .triangle: return "triangle"
    case .square: return "square"
    case .pentagon: return "pentagon"
    case .hexagon: return "hexagon"
    case .laser: return "scope"
    case .tape: return "rectangle.fill"
    case .frame: return "printer"
    case .image: return "photo"
    case .pdf: return "doc"
    case .audio: return "waveform"
    case .link: return "link"
    }
  }
}
// A JSON value from a newer version. It is carried along and written back.
// shortcut: numbers beyond 64 bits or double precision are rounded, keep the text if one ever needs them.
enum Unknown: Codable, Equatable {
  case null, bool(Bool), int(Int64), uint(UInt64), double(Double), text(String), list([Unknown]), object([String: Unknown])
  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      self = .null
    } else if let x = try? c.decode(Bool.self) {
      self = .bool(x)
    } else if let x = try? c.decode(Int64.self) {
      self = .int(x)
    } else if let x = try? c.decode(UInt64.self) {
      self = .uint(x)
    } else if let x = try? c.decode(Double.self) {
      self = .double(x)
    } else if let x = try? c.decode(String.self) {
      self = .text(x)
    } else if let x = try? c.decode([Unknown].self) {
      self = .list(x)
    } else {
      self = .object(try c.decode([String: Unknown].self))
    }
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .null: try c.encodeNil()
    case .bool(let x): try c.encode(x)
    case .int(let x): try c.encode(x)
    case .uint(let x): try c.encode(x)
    case .double(let x): try c.encode(x)
    case .text(let x): try c.encode(x)
    case .list(let x): try c.encode(x)
    case .object(let x): try c.encode(x)
    }
  }
}
// Reads and writes like the automatic Codable, but keeps what this version does not know.
// Every stored property has to be named once in `fields`, BackupTest checks that.
protocol Keeping: Codable {
  init()
  static var known: Set<String> { get }  // All names in `fields`.
  var extra: [String: Unknown]? { get set }
  mutating func fields<C: FieldCoder>(_ c: inout C) throws
}
protocol FieldCoder {
  mutating func field<T: Codable>(_ name: String, _ value: inout T) throws
  mutating func field<T: Codable>(_ name: String, _ value: inout T?) throws
}
struct FieldKey<Owner: Keeping>: CodingKey {
  var stringValue: String
  var intValue: Int? { nil }
  init(_ name: String) { stringValue = name }
  // Used by `allKeys`, which therefore lists only what is unknown. Listing everything takes too long.
  init?(stringValue: String) {
    if Owner.known.contains(stringValue) { return nil }
    self.stringValue = stringValue
  }
  init?(intValue: Int) { nil }
}
struct FieldReader<Owner: Keeping>: FieldCoder {
  let box: KeyedDecodingContainer<FieldKey<Owner>>
  mutating func field<T: Codable>(_ name: String, _ value: inout T) throws {
    let key = FieldKey<Owner>(name)
    // The container has faster ways for these.
    if T.self == Double.self {
      value = try box.decode(Double.self, forKey: key) as! T
    } else if T.self == String.self {
      value = try box.decode(String.self, forKey: key) as! T
    } else if T.self == Bool.self {
      value = try box.decode(Bool.self, forKey: key) as! T
    } else {
      value = try box.decode(T.self, forKey: key)
    }
  }
  mutating func field<T: Codable>(_ name: String, _ value: inout T?) throws {
    // Most fields are missing. Asking first is much faster than the general way.
    let key = FieldKey<Owner>(name)
    value = box.contains(key) ? try box.decodeIfPresent(T.self, forKey: key) : nil
  }
}
struct FieldWriter<Owner: Keeping>: FieldCoder {
  var box: KeyedEncodingContainer<FieldKey<Owner>>
  mutating func field<T: Codable>(_ name: String, _ value: inout T) throws {
    let key = FieldKey<Owner>(name)
    if let x = value as? Double {
      try box.encode(x, forKey: key)
    } else if let x = value as? String {
      try box.encode(x, forKey: key)
    } else if let x = value as? Bool {
      try box.encode(x, forKey: key)
    } else {
      try box.encode(value, forKey: key)
    }
  }
  mutating func field<T: Codable>(_ name: String, _ value: inout T?) throws {
    if var value { try field(name, &value) }
  }
}
struct FieldNames: FieldCoder {
  var names = Set<String>()
  mutating func field<T: Codable>(_ name: String, _ value: inout T) { names.insert(name) }
  mutating func field<T: Codable>(_ name: String, _ value: inout T?) { names.insert(name) }
}
extension Keeping {
  static func names() -> Set<String> {
    var (empty, c) = (Self(), FieldNames())
    try? empty.fields(&c)
    return c.names
  }
  init(from decoder: Decoder) throws {
    self.init()
    var c = FieldReader<Self>(box: try decoder.container(keyedBy: FieldKey<Self>.self))
    try fields(&c)
    for k in c.box.allKeys {
      extra = extra ?? [:]
      extra![k.stringValue] = try c.box.decode(Unknown.self, forKey: k)
    }
  }
  func encode(to encoder: Encoder) throws {
    var (copy, c) = (self, FieldWriter<Self>(box: encoder.container(keyedBy: FieldKey<Self>.self)))
    try copy.fields(&c)
    for (name, value) in extra ?? [:] { try c.box.encode(value, forKey: FieldKey(name)) }
  }
}
struct Ink: Keeping, Equatable {
  var color = "000000", end = "00A991", gradient = false, width = 2.5, smooth = 25.0, enabled = true
  var tip: BrushTip?
  var opacity: Double?, spacing: Double?, texture: Double?, taper: Double?
  var nib: String?, presetTool: Tool?, pressure: Bool?
  // Brush dynamics since 1.10, all 0...1. Nil draws exactly like before.
  var scatter: Double?, sizeJitter: Double?, angleJitter: Double?, hueJitter: Double?, tilt: Double?
  var foreignTip: String?  // Name of a newer tip, drawn as .nib here. Gone as soon as another tip is chosen.
  static let known = names()
  var extra: [String: Unknown]?
  var dynamic: Bool {
    scatter != nil || sizeJitter != nil || angleJitter != nil || hueJitter != nil || tilt != nil
  }
  mutating func fields<C: FieldCoder>(_ c: inout C) throws {
    try c.field("color", &color)
    try c.field("end", &end)
    try c.field("gradient", &gradient)
    try c.field("width", &width)
    try c.field("smooth", &smooth)
    try c.field("enabled", &enabled)
    var name = tip == .nib ? foreignTip ?? tip?.rawValue : tip?.rawValue
    try c.field("tip", &name)
    if let name {
      let known = BrushTip(rawValue: name)
      (tip, foreignTip) = (known ?? .nib, known == nil ? name : nil)
    }
    try c.field("opacity", &opacity)
    try c.field("spacing", &spacing)
    try c.field("texture", &texture)
    try c.field("taper", &taper)
    try c.field("nib", &nib)
    try c.field("presetTool", &presetTool)
    try c.field("pressure", &pressure)
    try c.field("scatter", &scatter)
    try c.field("sizeJitter", &sizeJitter)
    try c.field("angleJitter", &angleJitter)
    try c.field("hueJitter", &hueJitter)
    try c.field("tilt", &tilt)
  }
}
extension NSColor {
  convenience init(hex: String) {
    let x = Int(hex, radix: 16) ?? 0
    self.init(
      srgbRed: Double(x >> 16) / 255, green: Double((x >> 8) & 255) / 255,
      blue: Double(x & 255) / 255, alpha: 1)
  }
  var hex: String {
    let c = usingColorSpace(.sRGB) ?? .black
    return String(
      format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255),
      Int(c.blueComponent * 255))
  }
}
struct Item: Identifiable, Keeping, Equatable {
  var id = UUID(), kind: Tool = .pen, box: CGRect = .zero, ink = Ink(), points = [CGPoint](),
    value = "", asset = "", index = 1, locked = false, hidden = false
  var fill: String?
  var label: String?  // Shown title of a link inside the library.
  // Position of an erased piece within its original brush stroke. Keeps grain, pattern and taper.
  var strokeStart: Double?, strokeLength: Double?
  var grain: CGPoint?  // Where the original stroke began, seen from the erased piece.
  var formula: Bool?
  var textWidth: Double?, marks: [Int: [Item]]?, pdfCount: Int?, rich: Data?, cells: CellGrid?
  var group: UUID?
  var role: String?  // Title or date in the heading of a page, or tape.
  var crop: CGRect?  // Shown part of a picture in unit coordinates. The file stays whole.
  var angle: Double?, sx: Double?, sy: Double?, layer: String?, second: Double?,
    recordingID: String?
  var bold: Bool?, italic: Bool?, underline: Bool?, face: String?, tiltWidths: [Double]?
  static let known = names()
  var extra: [String: Unknown]?
  mutating func fields<C: FieldCoder>(_ c: inout C) throws {
    try c.field("id", &id)
    try c.field("kind", &kind)
    try c.field("box", &box)
    try c.field("ink", &ink)
    try c.field("points", &points)
    try c.field("value", &value)
    try c.field("asset", &asset)
    try c.field("index", &index)
    try c.field("locked", &locked)
    try c.field("hidden", &hidden)
    try c.field("fill", &fill)
    try c.field("label", &label)
    try c.field("strokeStart", &strokeStart)
    try c.field("strokeLength", &strokeLength)
    try c.field("grain", &grain)
    try c.field("formula", &formula)
    try c.field("textWidth", &textWidth)
    try c.field("marks", &marks)
    try c.field("pdfCount", &pdfCount)
    try c.field("rich", &rich)
    try c.field("cells", &cells)
    try c.field("group", &group)
    try c.field("role", &role)
    try c.field("crop", &crop)
    try c.field("angle", &angle)
    try c.field("sx", &sx)
    try c.field("sy", &sy)
    try c.field("layer", &layer)
    try c.field("second", &second)
    try c.field("recordingID", &recordingID)
    try c.field("bold", &bold)
    try c.field("italic", &italic)
    try c.field("underline", &underline)
    try c.field("face", &face)
    try c.field("tiltWidths", &tiltWidths)
  }
  var isStroke: Bool { kind == .pen || kind == .marker || kind == .felt }
  mutating func finish() {
    guard let p = points.first else { return }
    var minX = p.x
    var maxX = p.x
    var minY = p.y
    var maxY = p.y
    for q in points {
      minX = min(q.x, minX)
      maxX = max(q.x, maxX)
      minY = min(q.y, minY)
      maxY = max(q.y, maxY)
    }
    let reach = self.reach
    let pad = ink.width * (ink.tip == nil && reach == 1 ? 0.5 : 0.85) * reach
    box = CGRect(
      x: minX - pad, y: minY - pad, width: maxX - minX + 2 * pad, height: maxY - minY + 2 * pad)
    points = points.map { CGPoint(x: $0.x - box.minX, y: $0.y - box.minY) }
  }
  var filtered: [CGPoint] {
    guard kind != .line, ink.enabled, ink.smooth > 0, points.count > 2 else { return points }
    var result = points
    for i in 1..<(points.count - 1) {
      let p = result[i - 1]
      let q = points[i]
      let d = hypot(q.x - p.x, q.y - p.y)
      let weight = 1 - 0.88 * ink.smooth / 100 / (1 + d / 28)
      result[i] = CGPoint(x: p.x + (q.x - p.x) * weight, y: p.y + (q.y - p.y) * weight)
    }
    return result
  }
  func hit(_ point: CGPoint, _ radius: CGFloat) -> Bool {
    let scaleX = abs(sx ?? 1), scaleY = abs(sy ?? 1)
    let border = kind == .rect || kind == .frame
    let path = isStroke || kind == .line || kind == .arrow
    let half = kind == .frame ? 0.5 : (border || path ? ink.width / 2 : 0)
    let p = point.applying(transform.inverted())
    let rx = radius / max(0.000001, scaleX) + half
    let ry = radius / max(0.000001, scaleY) + half
    guard box.insetBy(dx: -rx, dy: -ry).contains(p) else { return false }
    if fill != nil, closedPath?.contains(p) == true { return true }
    if border {
      let x = abs(p.x - box.midX) - box.width / 2
      let y = abs(p.y - box.midY) - box.height / 2
      if x <= 0 || y <= 0 || kind == .frame { return x >= -rx || y >= -ry }
      return strokeCut(.zero, .zero, CGPoint(x: x, y: y), radius) != nil
    }
    if !path { return true }
    let local = CGPoint(x: p.x - box.minX, y: p.y - box.minY)
    guard var last = points.first else { return false }
    for (i, q) in filtered.enumerated() {
      if strokeCut(last, q, local, radius, breadth(i)) != nil { return true }
      last = q
    }
    return false
  }
}
struct Assignment: Codable, Equatable {
  var feedback: String?
  var server: String, user: String, job: String, batch: UUID, index: Int, count: Int, rev: Int,
    body: String, answer: String, landscape: Bool
}
struct Sheet: Identifiable, Keeping, Equatable {
  var id = UUID(), book = "Unterricht", name = "Neue Seite", paper = Paper.free, grid = Grid.dots,
    items = [Item]()
  var sourcePage: UUID?  // Only snapshots remember the original page.
  var section: String?, assignment: Assignment?
  var course: CoursePage?
  var node: UUID?  // Place in the tree. Book and section are derived from it.
  var parent: UUID?  // Page above this one in the same place. Without it there the page stands on its own.
  var off: [String]?
  var layers: [LayerStyle]?  // From bottom to top. Nil: layers only group objects, as before 1.10.
  var pdfText: String?
  var tint: String?, star: Bool?, tags: String?
  var sheets: Int?  // A4 sheets below each other, nil: one.
  static let known = names()
  var extra: [String: Unknown]?
  mutating func fields<C: FieldCoder>(_ c: inout C) throws {
    try c.field("id", &id)
    try c.field("book", &book)
    try c.field("name", &name)
    try c.field("paper", &paper)
    try c.field("grid", &grid)
    try c.field("items", &items)
    try c.field("sourcePage", &sourcePage)
    try c.field("section", &section)
    try c.field("assignment", &assignment)
    try c.field("course", &course)
    try c.field("node", &node)
    try c.field("parent", &parent)
    try c.field("off", &off)
    try c.field("layers", &layers)
    try c.field("pdfText", &pdfText)
    try c.field("tint", &tint)
    try c.field("star", &star)
    try c.field("tags", &tags)
    try c.field("sheets", &sheets)
  }
  var extent: CGRect {
    items.filter { visible($0) && !$0.hidden && $0.kind != .frame }.reduce(CGRect.null) {
      $0.union($1.bounds)
    }
  }
}
// The sheets of an A4 page follow each other without a gap, so strokes may cross the edge.
extension Sheet {
  var count: Int {
    get { max(1, sheets ?? 1) }
    set { sheets = newValue > 1 ? newValue : nil }
  }
  var size: CGSize { CGSize(width: paper.size.width, height: paper.size.height * CGFloat(count)) }
  func rect(_ i: Int) -> CGRect {
    CGRect(origin: CGPoint(x: 0, y: CGFloat(i) * paper.size.height), size: paper.size)
  }
  func index(at y: CGFloat) -> Int { min(count - 1, max(0, Int(y / paper.size.height))) }
}
struct PageShare: Codable, Equatable {
  var account: String, course: String, section: String, remote: String, rev: Int, signature: String
}
struct Library: Keeping, Equatable {
  var autoDrafts: [String: String]?
  var courseBooks: [String: String]?, sharedPages: [String: PageShare]?
  var colors: [String: String]?, cards: [Card]?
  var handouts: [String: String]?  // Templates made from private content, per account and course.
  var trash: [Sheet]?, versions: [Sheet]?, templates: [Sheet]?
  var nodes: [Node]?, trashNodes: [Node]?
  var sync: [String: BookSync]?  // Notebooks that are kept in step with the server.
  var syncAll: String?  // The account all notebooks go to, new ones and those of other devices too.
  var syncOff: [String]?  // Taken out by hand, not switched on again by that.
  var syncWas: [String: String]?  // The account a notebook belonged to before its sync ended.
  func owner(_ book: UUID) -> String? { sync?[book.uuidString]?.account ?? syncWas?[book.uuidString] }
  mutating func unsync(_ book: String) {
    if let account = sync?[book]?.account { syncWas = (syncWas ?? [:]).merging([book: account]) { $1 } }
    sync?[book] = nil
    syncOff = (syncOff ?? []) + [book]
  }
  var pages = [Sheet(book: "Mein erstes Notizbuch", name: "Meine erste Notiz")], presets = [String: Ink]()
  static let known = names()
  var extra: [String: Unknown]?
  mutating func fields<C: FieldCoder>(_ c: inout C) throws {
    try c.field("autoDrafts", &autoDrafts)
    try c.field("courseBooks", &courseBooks)
    try c.field("sharedPages", &sharedPages)
    try c.field("colors", &colors)
    try c.field("cards", &cards)
    try c.field("handouts", &handouts)
    try c.field("trash", &trash)
    try c.field("versions", &versions)
    try c.field("templates", &templates)
    try c.field("nodes", &nodes)
    try c.field("trashNodes", &trashNodes)
    try c.field("sync", &sync)
    try c.field("syncAll", &syncAll)
    try c.field("syncOff", &syncOff)
    try c.field("syncWas", &syncWas)
    try c.field("pages", &pages)
    try c.field("presets", &presets)
  }
}
struct Editor: Identifiable {
  let id = UUID()
  var title: String, text: String
  let apply: (String) -> Void
}
final class ZoomLevel: ObservableObject {
  @Published fileprivate(set) var value = 100
  var percent: Int {
    get { value }
    set { if newValue != value { value = newValue } }
  }
}
// Its own object, so that a stroke redraws the pen bar and not the whole window.
final class Inking: ObservableObject {
  @Published private(set) var on = false
  func set(_ value: Bool) { if on != value { on = value } }
}
final class Board: ObservableObject {
  @Published var equation: EquationDraft?
  @Published var lib = Library() { didSet { extentCache = nil; cachedOutline = nil } }
  private var extentCache: (page: UUID, rect: CGRect)?
  // The extent of the open page, computed again only after a change.
  var contentExtent: CGRect {
    if let c = extentCache, c.page == page.id { return c.rect }
    let rect = page.extent
    extentCache = (page.id, rect)
    return rect
  }
  var cachedOutline: Outline?  // Lists ask for it in every row, see `outline`.
  @Published var collapsed = Set<String>()
  @Published var pinnedBooks = [String]()
  @Published var recentBooks = [String]()
  var lastPages = [String: UUID]()
  @Published var current = 0
  @Published var place: UUID?  // Last tapped node of the side column. New pages go there.
  @Published var symmetry = "Aus"
  @Published var aids = DrawingAids.load() { didSet { DrawingAids.store(aids) } }
  // Short confirmation with an undo button. Any further change dismisses it.
  @Published var notice: String?
  var lastBrush: Ink?
  var writingPen: Ink?, writingTool = Tool.pen
  // Marker and felt pen keep their own colour and width. All other tools share the pen.
  var pens = [Tool: Ink]()
  func slot(_ t: Tool) -> Tool { t == .marker || t == .felt ? t : .pen }
  @Published var studio = false {
    didSet {
      if !studio && oldValue {
        if ink.tip != nil { lastBrush = ink }
        guard let pen = writingPen else { return }
        writingPen = nil
        if [.pen, .warp, .bucket, .pipette].contains(tool) { tool = writingTool }
        pens[.pen] = pen
        if slot(tool) == .pen {
          ink = pen
          pressure = pen.pressure ?? true
        }
      }
    }
  }
  @Published var warpSize = 44.0
  private(set) var formerTool = Tool.pen
  @Published var tool = Tool.pen {
    didSet {
      if tool != oldValue { formerTool = oldValue }
      if tool != .select && cropDraft != nil { cropDraft = nil }
      let (old, new) = (slot(oldValue), slot(tool))
      if old != new {
        var kept = ink
        kept.pressure = pressure
        pens[old] = kept
        ink = pens[new] ?? PenPreset.defaults.first { $0.tool == new }!.ink
        pressure = ink.pressure ?? true
      }
      updateTextBar()
    }
  }
  @Published var ink = PenPreset.defaults[0].ink
  @Published var selection = Set<UUID>() {
    didSet {
      if let c = cropDraft, selection != [c.id] { cropDraft = nil }
      updateTextBar()
    }
  }
  @Published var cropDraft: CropDraft?
  @Published var transcript: Transcript?
  @Published var stickerPanel = false
  // Not published: moving the sheet must not rebuild the whole interface for every frame.
  let zoomLevel = ZoomLevel()
  var scale = 1.0 {
    didSet {
      zoomLevel.percent = Int(scale * 100)
      unplaced = false
      #if os(macOS)
        if let canvas { canvas.window?.invalidateCursorRects(for: canvas) }
      #endif
      viewMoved()
    }
  }
  var offset = CGPoint(x: 50, y: 50) { didSet { viewMoved() } }
  var edge = PanEdge()
  private func viewMoved() {
    canvas?.needsDisplay = true
    positionInline()
    updateTextBar()
  }
  @Published var privacy = false
  @Published var showSide = true
  @Published var incoming = [PendingPDF]()
  @Published var annotationID: UUID?
  @Published var writing: WordSession?
  @Published var spreadsheet: GridSession?
  var inlineCheckpoint = false
  var inlineHost: GridDocument?
  var inlineOrigin = CGPoint.zero
  var inlineUnit = CGSize(width: 1, height: 1)
  var inlineAngle = 0.0
  let textBar = TextBarState()
  let inking = Inking()
  var textBarItems = [Item]()
  var dismissing = false
  var activeCell = (0, 0)
  @Published var editor: Editor?
  @Published var naming: Naming? { didSet { if naming == nil && oldValue != nil { listRound += 1 } } }
  var tapped: UUID?  // Page chosen in the list. It is in view already, the list does not move.
  private(set) var listRound = 0  // Counts finished names, see freshList.
  var unplaced = false  // The canvas has no size yet.
  @Published var error: String?
  @Published var pick: Pick?
  @Published var lost: UUID?  // Deleted link target.
  @Published var question: Question?
  // Set while the app is connected to a course server.
  var courseCall: ((String, [String: Any]) -> Void)?
  var courseChanged: (() -> Void)?
  var courseSeek: ((UUID) -> Void)?
  var refused: UUID?
  var publishing = false
  @Published var playing: UUID?
  @Published var fontSize = 22.0
  @Published var past = [Library]()
  @Published var future = [Library]()
  @Published var status = "Lokal"
  var page: Sheet {
    get { lib.pages[current] }
    set { lib.pages[current] = newValue }
  }
  @Published var ribbon = "Zeichnen"
  @Published var recording = false
  @Published var bold = false
  @Published var italic = false
  @Published var underline = false
  @Published var face = "System"
  @Published var focusMode = false
  @Published var study = false
  var cardDraft = ""  // Lines the card panel starts with.
  @Published var clip: Clip?
  @Published var scanning = false
  @Published var replay = false
  let reading = Reading()
  @Published var blackout = false
  @Published var projector: NSWindow?
  // Picture the audience keeps seeing while the page here goes on. Made of what it may see only.
  @Published var still: CGImage? { didSet { projector?.contentView?.needsDisplay = true } }
  var anonymousPicture: CGImage?  // While this is the still, a pupil's solution is shown without a name.
  @Published var peeled = Set<UUID>()  // Tape that is open right now. Never saved.
  var copied = [Item](), copyToken: String?
  @Published var headings = UserDefaults.standard.object(forKey: Heading.key) as? Bool ?? true {
    didSet { UserDefaults.standard.set(headings, forKey: Heading.key) }
  }
  @Published var newPaper = NewPages.storedPaper {
    didSet { UserDefaults.standard.set(newPaper.rawValue, forKey: NewPages.paper) }
  }
  @Published var newSheets = NewPages.storedSheets {
    didSet { UserDefaults.standard.set(newSheets, forKey: NewPages.sheets) }
  }
  var formerPaper = [UUID: (paper: Paper, count: Int)]()  // What an endless page was before, for the way back.
  var beforeTitle: (tool: Tool, ribbon: String)?  // Drawing goes on after the title.
  @Published var autoShapes = UserDefaults.standard.bool(forKey: "FormenErkennen") {
    didSet { UserDefaults.standard.set(autoShapes, forKey: "FormenErkennen") }
  }
  @Published var snap = false
  @Published var eraseMode = "Teilstück"
  @Published var eraseActive = UserDefaults.standard.bool(forKey: "RadiererNurEbene") {
    didSet { UserDefaults.standard.set(eraseActive, forKey: "RadiererNurEbene") }
  }
  @Published var eraserSize = UserDefaults.standard.string(forKey: "RadiererGroesse") ?? "Mittel" {
    didSet { UserDefaults.standard.set(eraserSize, forKey: "RadiererGroesse") }
  }
  static let eraserSizes = ["Klein", "Mittel", "Groß"]
  // On screen. Only the eraser for parts has a size, the others take whatever they touch.
  var eraserRadius: CGFloat {
    eraseMode != "Teilstück" ? 10 : eraserSize == "Klein" ? 4 : eraserSize == "Groß" ? 24 : 10
  }
  @Published var layer = "Notizen"
  @Published var tabs = [UUID]()
  var positions = [UUID: (Double, CGPoint)]()
  @Published var pressure = true
  @Published var handbook = false
  var account: String?  // Signed in to courses.
  var recorder: AVAudioRecorder?
  var recPage: UUID?
  var player: AVAudioPlayer?
  weak var canvas: Canvas?
  @Published var root: URL
  @Published var copying = false
  @Published var transferStatus = ""
  // Old names on purpose, here and "Tafelwerk" below: existing libraries are found under them.
  static let storageKey = "NotizwerkBibliothekURL"
  var file: URL { root.appendingPathComponent("Bibliothek.json") }
  var pending: DispatchWorkItem?
  let disk = DispatchQueue(label: "de.tafelwerk.bibliothek", qos: .utility)
  private(set) lazy var files = FileDesk(self)
  let writer = LibraryWriter()  // Only used on the disk queue.
  var generation = 0
  var damaged = false
  var fresh = false  // The own library did not exist before this start.
  var assets: URL { root.appendingPathComponent("Medien") }
  init(root explicit: URL? = nil) {
    let custom = explicit == nil ? UserDefaults.standard.url(forKey: Board.storageKey) : nil
    let root =
      explicit ?? custom
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Tafelwerk")
    self.root = root
    var moved = false
    do {
      if custom != nil
        && (!FileManager.default.fileExists(atPath: file.path)
          || !FileManager.default.fileExists(atPath: assets.path))
      {
        throw NSError(
          domain: "Bibliothek", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey:
              "Speicherordner fehlt. Bitte Laufwerk verbinden und Inkadium neu starten. "
              + root.path
          ])
      }
      try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
      if FileManager.default.fileExists(atPath: file.path) {
        var (loaded, data) = try LibraryWriter.load(file)
        if let next = ServerMove.library(data) {
          loaded = try JSONDecoder().decode(Library.self, from: next)
          data = next
          moved = true
        }
        guard !loaded.pages.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        lib = loaded
        if loaded.nodes == nil {
          let old = root.appendingPathComponent("Stand-vor-0.13.json")
          if !FileManager.default.fileExists(atPath: old.path) {
            try data.write(to: old, options: .withoutOverwriting)
          }
        }
        adopt()
        resumeWorkspace()
        let recovery = root.appendingPathComponent("Stand-vor-0.6.json")
        if !FileManager.default.fileExists(atPath: recovery.path) {
          try data.write(to: recovery, options: .withoutOverwriting)
        }
        try data.write(to: root.appendingPathComponent("LetzterStart.json"), options: .atomic)
      } else {
        unplaced = true
        fresh = explicit == nil
        if fresh {
          page.paper = newPaper
          if newPaper != .free { page.count = newSheets }
        }
      }
      adopt()
      purgeArchive()
      if moved { save() }
    } catch {
      damaged = true
      self.error = "Speicherproblem. Original bleibt geschützt. " + error.localizedDescription
    }
  }
  // Not whole: only what changed, for moments that come often.
  func save(whole: Bool = true) {
    if !damaged { adopt() }
    keepWorkspace()
    generation += 1
    pending?.cancel()
    guard !damaged else {
      status = "Speichern gesperrt"
      return
    }
    let snapshot = lib
    let destination = file
    do {
      try disk.sync { try writer.save(snapshot, to: destination, whole: whole) }
      status = "Gesichert"
    } catch {
      self.error = error.localizedDescription
      status = "Speicherfehler"
    }
  }
  func changed() {
    guard !damaged else {
      status = "Speichern gesperrt"
      return
    }
    if page.layers != nil || page.items.contains(where: \.isTape) {
      var s = page
      s.arrangeLayers()
      if s.items != page.items { page = s }
    }
    adopt()
    status = "Sichere …"
    pending?.cancel()
    generation += 1
    let revision = generation
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.generation == revision else { return }
      let snapshot = self.lib
      let destination = self.file
      let writer = self.writer
      self.disk.async { [weak self] in
        let result = Result {
          try writer.save(snapshot, to: destination, whole: false)
        }
        DispatchQueue.main.async { [weak self] in
          guard let self, self.generation == revision else { return }
          switch result {
          case .success: self.status = "Gesichert"
          case .failure(let err):
            self.error = err.localizedDescription
            self.status = "Speicherfehler"
          }
        }
      }
    }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
  }
  func checkpoint() {
    notice = nil
    past.append(lib)
    if past.count > 60 { past.removeFirst() }
    future = []
  }
  func edit(_ f: (inout Sheet) -> Void) {
    var s = page
    f(&s)
    if readOnly && (s.items != page.items || s.paper != page.paper || s.sheets != page.sheets || s.grid != page.grid || s.layers != page.layers) {
      refuse()
      return
    }
    if page.breaksLock(s) { return refuseLocked() }
    checkpoint()
    page = s
    changed()
  }
  func undo(_ redo: Bool = false) {
    finishInline()
    notice = nil
    annotationID = nil
    let id = page.id, old = page
    let (sync, all, off, was) = (lib.sync, lib.syncAll, lib.syncOff, lib.syncWas)
    if redo {
      guard let l = future.popLast() else { return }
      past.append(lib)
      current = 0
      lib = l
    } else {
      guard let l = past.popLast() else { return }
      future.append(lib)
      current = 0
      lib = l
    }
    (lib.syncAll, lib.syncOff, lib.syncWas) = (all, off, was)
    lib.sync = sync  // Undo is a new change, not a return to an old server state.
    if let now = redo ? past.last : future.last, now.nodes?.contains(where: { $0.course != nil }) == true {
      var l = lib
      l.keepCourses(from: now)
      lib = l
    }
    let before = redo ? past.last : future.last
    let there = lib.pages.firstIndex { $0.id == id }
    current = there ?? before.flatMap { neighbour(of: id, in: $0) } ?? 0
    if there == nil {
      place = page.node
      showPosition()
    }
    selection = []
    settleLayer(old)
    stop()
    // The change may lie on another page. Show it, or it looks as if nothing had happened.
    if there != nil, let before {
      let old = Dictionary(before.pages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      let touched = lib.pages.indices.filter { old[lib.pages[$0].id] != lib.pages[$0] }
      if let first = touched.first, !touched.contains(current) { go(first, hand: false) }
    }
    changed()
  }
  // The page to show when this one is gone: the next one of its section, else of its notebook.
  private func neighbour(of id: UUID, in before: Library) -> Int? {
    guard let k = before.pages.firstIndex(where: { $0.id == id }) else { return nil }
    let old = before.pages[k]
    let near = Array(before.pages[(k + 1)...]) + before.pages[..<k].reversed()
    for s in near.filter({ $0.node == old.node }) + near.filter({ $0.book == old.book }) {
      if let i = lib.pages.firstIndex(where: { $0.id == s.id }) { return i }
    }
    return nil
  }
  func go(_ i: Int, hand: Bool = true) {
    finishInline()
    editor = nil
    equation = nil
    annotationID = nil
    rememberBook()
    positions[page.id] = (scale, offset)
    stop()
    selection = []
    let old = page
    current = i
    peeled = []
    settleLayer(old)
    place = page.node
    rememberBook()
    collapsed.remove(page.book)
    showPosition()
    if hand && page.id != old.id { handAfterTurn() }
  }
  func add(_ s: Sheet) {
    checkpoint()
    var s = s
    if s.node == nil && s.section == nil && s.book == page.book { s.node = page.node }
    if let node = s.node { s.node = landing(node) }
    defer { if let node = s.node, courseTag(node) != nil { courseChanged?() } }
    lib.pages.append(s)
    adopt()  // go() needs the book of the node.
    go(lib.pages.firstIndex { $0.id == s.id } ?? lib.pages.count - 1)
    changed()
  }
  // A new page in the place that was used last and with the look of the current page.
  func newPage(_ paper: Paper? = nil, in node: UUID? = nil, under parent: Sheet? = nil) {
    let chosen = place.flatMap { outline.nodes[$0]?.id }
    var s = like(Sheet(book: page.book), paper)
    s.node = parent?.node ?? landing(node ?? chosen ?? page.node)
    s.parent = parent?.id
    if let parent { unfold(parent) }
    for n in outline.chain(s.node) { collapsed.remove(n.tag) }
    add(s)
    #if os(macOS)
      if canvas != nil { editTitle() }
    #endif
  }
  // Grid and color of the current page. Without a paper of its own, that of the setting "Neue Seiten".
  func like(_ sheet: Sheet, _ paper: Paper? = nil) -> Sheet {
    var s = sheet
    s.paper = paper ?? newPaper
    if paper == nil && s.paper != .free { s.count = newSheets }
    s.grid = page.grid
    s.tint = page.tint
    return headed(s)
  }
  func removePage() {
    guard lib.pages.count > 1 else { return }
    if let c = page.course {
      if c.tag.writable && !c.tag.fixed {
        course("deleteNode", page.id)
      } else {
        error =
          c.tag.staff
          ? "In Schülerheften kannst du nichts löschen."
          : "Diese Seite gehört zum Kurs und lässt sich nicht löschen."
      }
      return
    }
    checkpoint()
    let i = current
    lib.trash = (lib.trash ?? []) + [page]
    let near = lib.pages.indices.filter { $0 != i && lib.pages[$0].node == page.node }
    let peers =
      near.isEmpty
      ? lib.pages.indices.filter { $0 != i && lib.pages[$0].book == page.book } : near
    let next = peers.first { $0 > i } ?? peers.last ?? (i > 0 ? i - 1 : 1)
    go(next)
    if next > i { current = next - 1 }
    lib.pages.remove(at: i)
    changed()
    notice = "Seite in den Papierkorb gelegt"
  }
  // How a page opens: 150 percent from its top, narrower only where the sheet would not fit.
  func standardView() {
    let area = canvas?.bounds.size ?? .zero
    let known = area.width > 1
    let free = page.paper == .free
    let width = page.paper.size.width  // Endless paper opens like an A4 sheet.
    let space = known ? area.width : 1100
    scale = min(1.5, max(0.1, (space - 36) / width))
    var start = CGPoint.zero
    // Endless pages may have everything far away from the origin.
    if free, !contentExtent.isNull {
      let b = contentExtent
      if !CGRect(x: 0, y: 0, width: width, height: 500).intersects(b) { start = b.origin }
    }
    offset = CGPoint(
      x: (space - width * scale) / 2 - start.x * scale,
      y: max(50, (canvas?.coveredTop ?? 0) + 18) - start.y * scale)
    unplaced = !known
    edge = PanEdge()
  }
  func fit() {
    let size = canvas?.bounds.size ?? CGSize(width: 900, height: 700)
    var b = CGRect(origin: .zero, size: page.size)
    if page.paper == .free {
      b = page.items.filter { page.visible($0) && (!privacy || !$0.hidden) }.reduce(CGRect.null) {
        $0.union($1.bounds)
      }
    }
    if b.isNull || (page.paper == .free && page.onlyHeading) {
      scale = 1
      offset = CGPoint(x: 50, y: 50)
      return
    }
    var area = CGRect(origin: .zero, size: size)
    // In the design "macOS" the sheet goes beside the floating bars.
    if UserDefaults.standard.string(forKey: "NWDesign") == "macOS" {
      let edge = UserDefaults.standard.string(forKey: "NWToolEdge"), top = canvas?.coveredTop ?? 0
      area.origin = CGPoint(x: edge == "links" ? 56 : 0, y: top)
      area.size.width -= ["links", "rechts"].contains(edge) ? 56 : 0
      area.size.height -= top + (edge == "unten" ? 58 : 0)
    }
    scale = max(
      0.001, min(2, min((area.width - 36) / max(1, b.width), (area.height - 36) / max(1, b.height)))
    )
    offset = CGPoint(x: area.midX - b.midX * scale, y: area.midY - b.midY * scale)
  }
  func zoom(_ factor: CGFloat, at: CGPoint? = nil) {
    let p = at ?? CGPoint(x: (canvas?.bounds.midX ?? 400), y: (canvas?.bounds.midY ?? 300))
    let z = min(12, max(0.001, scale * factor))
    let moved = CGPoint(x: p.x + (offset.x - p.x) * z / scale, y: p.y + (offset.y - p.y) * z / scale)
    // Zooming must not slip past the edges of the page either.
    let before = panLimit(scale, for: offset), low = panFloor(scale)
    let after = panLimit(z, for: moved), floor = panFloor(z)
    var next = CGPoint(
      x: !edge.openX && offset.x <= before.x + 0.5 ? min(moved.x, after.x) : moved.x,
      y: !edge.openY && offset.y <= before.y + 0.5 ? min(moved.y, after.y) : moved.y)
    if !edge.endX && offset.x >= low.x - 0.5 { next.x = max(next.x, floor.x) }
    if !edge.endY && offset.y >= low.y - 0.5 { next.y = max(next.y, floor.y) }
    offset = next
    scale = z
  }
  func changeSelected(_ f: (inout Item) -> Void) {
    let ids = Set(selected.map { $0.id })
    edit { s in for i in s.items.indices where ids.contains(s.items[i].id) { f(&s.items[i]) } }
  }
  func delete() {
    let ids = selection, s = page
    edit { $0.items.removeAll { ids.contains($0.id) && !s.fixed($0) } }
    selection = []
  }
  func duplicate() {
    var copies = uniqueGroups(selected)
    for i in copies.indices {
      copies[i].id = UUID()
      copies[i].box = copies[i].box.offsetBy(dx: 22, dy: 22)
      copies[i].locked = false
    }
    edit { $0.items += copies }
    selection = Set(copies.map { $0.id })
  }
  func stop() {
    reading.stop()
    player?.stop()
    playing = nil
    player = nil
  }
  func play(_ item: Item) {
    if playing == item.id, player?.isPlaying == true {
      player?.pause()
      playing = nil
      return
    }
    do {
      let url = assets.appendingPathComponent(item.asset)
      if player?.url != url { player = try AVAudioPlayer(contentsOf: url) }
      guard player?.play() == true else { throw CocoaError(.fileReadUnknown) }
      playing = item.id
    } catch { self.error = "Audio konnte nicht abgespielt werden. " + error.localizedDescription }
  }
  func prompt(_ title: String, _ value: String = "", _ f: @escaping (String) -> Void) {
    finishInline()
    editor = Editor(title: title, text: value, apply: f)
  }
  func insert(_ source: Item) {
    finishInline()
    if layerClosed(hidden: false) { return }
    annotationID = nil
    let item = newItem(source)
    edit {
      $0.off?.removeAll { $0 == item.layer }
      $0.items.append(item)
    }
    selection = [item.id]
    tool = .select
  }
  func write(at p: CGPoint, old: Item? = nil, prefix: String = "") {
    finishInline()
    if let old, old.formula == true {
      formula(old)
      return
    }
    var t = old ?? Item(kind: .text, box: CGRect(origin: p, size: .zero))
    if old == nil {
      t.value = prefix
      t.ink.width = fontSize
      t.face = face
      t.bold = bold
      t.italic = italic
      t.underline = underline
    }
    beginWord(t)
  }

}

struct Card: Codable, Identifiable, Equatable {
  var id = UUID()
  var book: String, front: String, back: String
  var known = false
}
extension Card {
  // Texts and tables of a page as lines for cards. Of a table the first column asks, the others answer.
  static func text(_ items: [Item]) -> String {
    items.map { t -> String in
      guard t.kind == .table else { return t.value }
      let rows = t.cells?.data.map { $0.map(\.value) } ?? t.rows
      let breaks = CharacterSet.newlines.union(CharacterSet(charactersIn: "\t"))
      return rows.compactMap { row -> String? in
        let cells = row.map {
          $0.components(separatedBy: breaks).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        }
        guard cells.contains(where: { !$0.isEmpty }) else { return nil }
        return cells[0] + "\t" + cells.dropFirst().filter { !$0.isEmpty }.joined(separator: " · ")
      }.joined(separator: "\n")
    }.joined(separator: "\n")
  }
  // One card in each line, question and answer apart by a tab, a semicolon or a dash with spaces.
  static func lines(_ text: String, book: String) -> (cards: [Card], rest: [String]) {
    var cards = [Card](), rest = [String]()
    for line in text.components(separatedBy: .newlines)
    where !line.trimmingCharacters(in: .whitespaces).isEmpty {
      let cuts = [";", " | ", " – ", " — ", " - "].compactMap { line.range(of: $0) }
      let cut = line.range(of: "\t") ?? cuts.min { $0.lowerBound < $1.lowerBound }
      let front = cut.map { line[..<$0.lowerBound].trimmingCharacters(in: .whitespaces) } ?? ""
      let back = cut.map { line[$0.upperBound...].trimmingCharacters(in: .whitespaces) } ?? ""
      if front.isEmpty || back.isEmpty { rest.append(line) } else {
        cards.append(Card(book: book, front: front, back: back))
      }
    }
    return (cards, rest)
  }
}
