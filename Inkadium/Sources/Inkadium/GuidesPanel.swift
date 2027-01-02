import SwiftUI

// Symmetry, guides and pen pressure as three small buttons with a popover each.
struct DrawingAidButtons: View {
  @ObservedObject var m: Board
  @State private var open: String?
  private func button<V: View>(_ title: String, _ symbol: String, _ on: Bool, @ViewBuilder _ panel: @escaping () -> V) -> some View {
    Button { open = title } label: {
      VStack(spacing: 2) {
        Image(systemName: symbol).font(.system(size: 16)).frame(height: 20)
        Text(title).font(.caption)
      }.frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(on ? teal : Color.primary)
        .background((on ? teal : Color.secondary).opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(on ? "Ein" : "Standard")
      .popover(isPresented: Binding(get: { open == title }, set: { if !$0 { open = nil } })) {
        VStack(alignment: .leading, spacing: 12, content: panel).padding(16).frame(width: 290)
      }
  }
  @AppStorage(PenCurve.key) private var exponent = 1.0
  var body: some View {
    HStack(spacing: 6) {
      // Outside the studio nothing is mirrored.
      if m.studio {
        button("Symmetrie", "arrow.left.and.right.righttriangle.left.righttriangle.right", m.symmetry != "Aus") { symmetry }
      }
      button("Hilfslinien", "perspective", m.aid.guide != .none) { guides }
      button("Stiftdruck", "scribble.variable", exponent != 1 || (m.ink.tilt ?? 0) > 0) { PressurePanel(m: m) }
    }.disabled(m.annotated != nil)
  }
  @ViewBuilder private var symmetry: some View {
    Text("Symmetrie").font(.headline)
    Picker("Art", selection: $m.symmetry) { ForEach(DrawingAids.modes, id: \.self) { Text($0) } }
    if m.symmetry != "Aus" {
      if ["Radial", "Mandala"].contains(m.symmetry) {
        Stepper("\(m.aid.segments) Segmente", value: $m.aid.segments, in: 3...12)
      }
      let degrees = Binding(get: { m.aid.angle * 180 / .pi }, set: { m.aid.angle = $0 * .pi / 180 })
      HStack {
        Text("Drehung")
        Slider(value: degrees, in: -180...180).accessibilityLabel("Drehung der Achse")
          .accessibilityValue("\(Int(degrees.wrappedValue.rounded())) Grad")
        Text("\(Int(degrees.wrappedValue.rounded()))°").monospacedDigit().frame(width: 44, alignment: .trailing)
      }
      Toggle("Griffe auf der Fläche", isOn: $m.aid.handles)
      Button("In die Mitte, ohne Drehung") {
        m.aid.center = nil
        m.aid.angle = 0
      }.disabled(m.aid.center == nil && m.aid.angle == 0)
      Text("Griffe ziehen zum Verschieben und Drehen, Doppeltipp setzt zurück.").font(.caption).foregroundStyle(.secondary)
    }
  }
  @ViewBuilder private var guides: some View {
    Text("Hilfslinien").font(.headline)
    Picker("Art", selection: Binding(get: { m.aid.guide }, set: { m.chooseGuide($0) })) {
      ForEach(GuideKind.allCases, id: \.self) { Text($0.rawValue) }
    }
    if m.aid.guide != .none {
      Toggle("Striche ausrichten", isOn: $m.aid.align)
      if m.aid.guide != .iso {
        Toggle("Griffe auf der Fläche", isOn: $m.aid.handles)
        Button("Fluchtpunkte zurücksetzen") { m.chooseGuide(m.aid.guide) }
      }
      Text("Nur für dich sichtbar, nicht im PDF und nicht in der Klassenansicht.").font(.caption).foregroundStyle(.secondary)
    }
  }
}

struct PressurePanel: View {
  @ObservedObject var m: Board
  @AppStorage(PenCurve.key) private var exponent = 1.0
  var body: some View {
    Text("Stiftdruck").font(.headline)
    HStack(spacing: 12) {
      GeometryReader { g in
        let (w, h) = (g.size.width, g.size.height)
        Path { p in
          for i in 0...40 {
            let x = Double(i) / 40
            let y = (PenCurve.strength(x, exponent) - 0.15) / 1.5
            let q = CGPoint(x: x * w, y: h - y * h)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
          }
        }.stroke(teal, lineWidth: 2)
      }.padding(6).frame(width: 84, height: 84)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
      VStack(alignment: .leading) {
        ForEach(PenCurve.presets, id: \.0) { name, value in
          Button { exponent = value } label: {
            Label(name, systemImage: exponent == value ? "checkmark.circle.fill" : "circle").frame(minHeight: 26)
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(exponent == value ? .isSelected : [])
        }
      }
    }
    HStack {
      Text("Leicht").font(.caption)
      Slider(value: Binding(get: { log(exponent) }, set: { exponent = exp($0) }), in: log(0.4)...log(2.5))
        .accessibilityLabel("Druckkurve").accessibilityValue(String(format: "%.2f", exponent))
      Text("Kräftig").font(.caption)
    }.foregroundStyle(.secondary)
    Divider()
    HStack {
      Text("Neigung")
      Slider(value: Binding(get: { m.ink.tilt ?? 0 }, set: { m.ink.tilt = $0 < 0.01 ? nil : $0 }), in: 0...1)
        .accessibilityLabel("Neigung verbreitert den Strich")
      Text("\(Int(((m.ink.tilt ?? 0) * 100).rounded())) %").monospacedDigit().frame(width: 48, alignment: .trailing)
    }.disabled(m.tool != .pen)
    Text("Flach gehalten wird der Strich breiter. Die Druckkurve gilt auf diesem Gerät für alle Stifte und nur für neue Striche.")
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}
