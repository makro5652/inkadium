import SwiftUI

// Drawn pens for the tool bars. The shapes stand upright in a 24 point square, the tip points down.
// The web app has the same table in penart.js.
struct PenArt: View {
  static let parts: [String: [(String, String)]] = [
    "fountain": [("body", "M8 1 L16 1 L16 10 L8 10 Z"), ("ink", "M8.5 10 L15.5 10 Q16.5 15 12 23 Q7.5 15 8.5 10 Z"), ("line", "M12 22 L12 15")],
    "ball": [("body", "M8.5 1 L15.5 1 L15.5 13 L8.5 13 Z"), ("dark", "M8.5 13 L15.5 13 L13.2 19 L10.8 19 Z"), ("ink", "M10.8 19 L13.2 19 L12 23 Z")],
    "correct": [("ink", "M8.5 1 L15.5 1 L15.5 9 L8.5 9 Z"), ("body", "M8.5 9 L15.5 9 L15.5 13 L13.2 19 L10.8 19 L8.5 13 Z"), ("ink", "M10.8 19 L13.2 19 L12 23 Z")],
    "pencil": [("ink", "M8 1 L16 1 L16 13 L14 11.5 L12 13 L10 11.5 L8 13 Z"), ("wood", "M8 13 L10 11.5 L12 13 L14 11.5 L16 13 L13.5 19 L10.5 19 Z"), ("ink", "M10.5 19 L13.5 19 L12 23 Z"), ("line", "M10.6 1 L10.6 11.5"), ("line", "M13.4 1 L13.4 11.5")],
    "brush": [("body", "M10.5 1 L13.5 1 L15 10 L9 10 Z"), ("dark", "M9 10 L15 10 L15.5 13 L8.5 13 Z"), ("ink", "M8.5 13 L15.5 13 Q17.5 18 12 23 Q6.5 18 8.5 13 Z")],
    "felt": [("ink", "M7 1 L17 1 L17 11 L7 11 Z"), ("dark", "M7 11 L17 11 L14.5 16.5 L9.5 16.5 Z"), ("ink", "M9.5 16.5 L14.5 16.5 L14.5 19 Q14.5 22 12 22 Q9.5 22 9.5 19 Z")],
    "marker": [("ink", "M6.5 1 L17.5 1 L17.5 9 L6.5 9 Z"), ("dark", "M6.5 9 L17.5 9 L15.5 15 L8.5 15 Z"), ("ink", "M8.5 15 L15.5 15 L15.5 18 L8.5 22.5 Z")],
    "eraser": [("body", "M7 2 L17 2 L17 13 L7 13 Z"), ("rubber", "M7 13 L17 13 L17 19 Q17 21 15 21 L9 21 Q7 21 7 19 Z")],
    "laser": [("body", "M9 1 L15 1 L15 13 L9 13 Z"), ("line", "M12 4 L12 6.5"), ("beam", "M10.5 16 L13.5 16 L13.5 19 L10.5 19 Z"), ("line", "M12 21 L12 23"), ("line", "M7 16 L8 17"), ("line", "M17 16 L16 17")],
  ]
  let kind: String
  var color = "000000"
  var solid = true
  var size: CGFloat = 26

  static func path(_ text: String) -> Path {
    var path = Path(), rest = text.split(separator: " ")[...]
    func number() -> CGFloat { CGFloat(Double(rest.removeFirst().drop { $0.isLetter }) ?? 0) }
    while let word = rest.first {
      switch word.first {
      case "M": path.move(to: CGPoint(x: number(), y: number()))
      case "L": path.addLine(to: CGPoint(x: number(), y: number()))
      case "Q":
        let control = CGPoint(x: number(), y: number())
        path.addQuadCurve(to: CGPoint(x: number(), y: number()), control: control)
      default:
        path.closeSubpath()
        rest.removeFirst()
      }
    }
    return path
  }
  // Two ball pens share a nib, the red one corrects.
  static func kind(_ ink: Ink, _ tool: Tool) -> String {
    if tool == .marker { return "marker" }
    if tool == .felt { return "felt" }
    if ink.tip != nil { return "brush" }
    if ink.nib == "ball" && ink.color == "D33548" { return "correct" }
    return ink.nib.flatMap { parts[$0] == nil ? nil : $0 } ?? "fountain"
  }
  var body: some View {
    SwiftUI.Canvas { c, area in
      c.scaleBy(x: area.width / 24, y: area.height / 24)
      c.translateBy(x: 12, y: 12)
      c.rotate(by: .degrees(42))
      c.translateBy(x: -12, y: -12)
      let tints = ["ink": color, "body": "F4F2EC", "wood": "F0CF9B", "rubber": "F2A0AE", "beam": "F0433A"]
      for (role, text) in Self.parts[kind] ?? [] {
        let path = Self.path(text)
        if role == "dark" {
          c.fill(path, with: .foreground)
        } else if let tint = tints[role], solid || ["ink", "beam"].contains(role) {
          c.fill(path, with: .color(Color(nsColor: NSColor(hex: tint))))
        }
        c.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
      }
    }.frame(width: size, height: size).accessibilityHidden(true)
  }
}

struct FadeWhileInking: ViewModifier {
  @ObservedObject var state: Inking
  func body(content: Content) -> some View {
    content.opacity(state.on ? 0.15 : 1).allowsHitTesting(!state.on).animation(.easeOut(duration: 0.15), value: state.on)
  }
}

extension Board {
  func penInk(for tool: Tool) -> Ink {
    slot(tool) == slot(self.tool)
      ? ink : pens[slot(tool)] ?? PenPreset.defaults.first { $0.tool == slot(tool) }!.ink
  }
}

extension Desk {
  // The tool row. White symbols need a dark ground in both appearances.
  var band: Color {
    personal.options.accent.isEmpty
      ? Color(nsColor: .dynamic(light: "0F6470", dark: "174750"))
      : Color(nsColor: NSColor(hex: personal.options.accent))
  }
  func art(_ t: Tool) -> PenArt? {
    let size = 28 * barScale
    switch t {
    case .pen, .marker, .felt:
      let shown = t == .pen && m.tool == .felt ? .felt : t
      let ink = m.penInk(for: shown)
      return PenArt(kind: PenArt.kind(ink, shown), color: ink.color, size: size)
    case .erase: return PenArt(kind: "eraser", size: size)
    case .laser: return PenArt(kind: "laser", size: size)
    default: return nil
    }
  }
  var showsPenBar: Bool {
    penBar && !aqua && !m.privacy && !m.studio && !collapsedTools && [.pen, .felt, .marker].contains(m.tool)
  }
  var penBarView: some View {
    ViewThatFits(in: .horizontal) {
      penBarRow
      ScrollView(.horizontal, showsIndicators: false) { penBarRow }
    }.environment(\.barScale, barScale)
  }
  private var penBarRow: some View {
    let marker = m.tool == .marker
    let current = PenArt.kind(m.ink, m.tool)
    let widths = m.tool == .pen ? [1.4, 2.5, 5] : [1.9, 3.3, 6]
    let base = marker ? ["FFCF12", "8DE08A", "F5A3CF", "7EC8E3", "FFA94D"] : ["000000", "0033A0", "DA291C", "00843D", "8031A7"]
    let colors = base + personal.options.bar.colors.filter { !base.contains($0) }
    let shown = personal.shown(.pen, design)
    return HStack(spacing: 2 * barScale) {
      ForEach(shown, id: \.self) { id in
        if id != shown.first && (id == "widths" || id == "colors") { Divider().frame(height: 26 * barScale).padding(.horizontal, 4 * barScale) }
        switch id {
        case "pens":
          ForEach(PenPreset.defaults.indices, id: \.self) { i in
            let pen = PenPreset.defaults[i], kind = PenArt.kind(pen.ink, pen.tool), active = kind == current
            Button {
              if active { penOptions = true } else { m.usePen(pen.ink) }
            } label: {
              PenArt(kind: kind, color: active ? m.ink.color : pen.ink.color, solid: active, size: 26 * barScale)
                .frame(width: target(44), height: target(44))
                .background(active ? accent.opacity(0.24) : .clear, in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).help(pen.name).accessibilityLabel(pen.name)
              .accessibilityAddTraits(active ? .isSelected : [])
          }
        case "widths":
          ForEach(widths.indices, id: \.self) { i in
            let active = abs(m.ink.width - widths[i]) < 0.05
            Button { m.ink.width = widths[i] } label: {
              Capsule().frame(width: 20 * barScale, height: [1.5, 3.5, 6][i] * barScale).frame(width: target(40), height: target(40))
                .background(active ? Color.primary.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 11))
                .frame(height: target(44)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(["Fein", "Mittel", "Breit"][i]).accessibilityLabel("Strich " + ["fein", "mittel", "breit"][i])
              .accessibilityAddTraits(active ? .isSelected : [])
          }
        case "colors":
          ForEach(colors, id: \.self) { hex in
            let active = m.ink.color == hex
            Button { m.ink.color = hex } label: {
              Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: 24 * barScale, height: 24 * barScale)
                .overlay(Circle().stroke(.secondary.opacity(0.5), lineWidth: 0.5)).padding(4 * barScale)
                .overlay(Circle().stroke(active ? Color.primary : .clear, lineWidth: 2))
                .frame(width: target(38), height: target(44)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(Palette.name(hex)).accessibilityLabel("Farbe " + Palette.name(hex))
              .accessibilityAddTraits(active ? .isSelected : [])
          }
        case "palette":
          PaletteButton(title: "Stiftfarbe", hex: $m.ink.color).frame(width: target(44), height: target(44))
            .overlay {
              Image(systemName: "chevron.down").font(.system(size: 9 * barScale, weight: .bold)).foregroundStyle(.white)
                .shadow(color: .black, radius: 1).allowsHitTesting(false).accessibilityHidden(true)
            }
        case "settings":
          icon("slider.horizontal.3", "Stifteinstellungen") { penOptions = true }
            .popover(isPresented: $penOptions, arrowEdge: .top) { fitted { compactPen }.sizable("pen", 340) }
        case "finger":
          #if !os(macOS)
            icon(fingerDraws ? "hand.draw.fill" : "hand.draw", "Mit dem Finger zeichnen") { fingerDraws.toggle() }
              .background(fingerDraws ? accent.opacity(0.24) : .clear, in: RoundedRectangle(cornerRadius: 11))
              .accessibilityValue(fingerDraws ? "Ein" : "Aus")
          #endif
        default: EmptyView()
        }
      }
    }.padding(.horizontal, 8 * barScale).padding(.vertical, 3 * barScale)
  }
}
