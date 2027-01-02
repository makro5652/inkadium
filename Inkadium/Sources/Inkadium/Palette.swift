import SwiftUI

// Pantone colors are screen approximations, stored as hex like every other color.
enum Palette {
  struct Swatch: Identifiable {
    let name: String, hex: String
    var id: String { hex }
    init(_ name: String, _ hex: String) { (self.name, self.hex) = (name, hex) }
  }
  static let solid = [
    Swatch("Schwarz · Pantone Black 6 C", "101820"), Swatch("Pantone Cool Gray 11 C", "53565A"),
    Swatch("Pantone Cool Gray 7 C", "97999B"), Swatch("Weiß", "FFFFFF"),
    Swatch("Pantone Classic Blue 19-4052", "0F4C81"), Swatch("Pantone 286 C", "0033A0"),
    Swatch("Pantone 300 C", "005EB8"), Swatch("Pantone Process Blue C", "0085CA"),
    Swatch("Pantone 3272 C", "00A499"), Swatch("Pantone 348 C", "00843D"),
    Swatch("Pantone 376 C", "84BD00"), Swatch("Pantone Yellow C", "FEDD00"),
    Swatch("Pantone 123 C", "FFC72C"), Swatch("Pantone 151 C", "FF8200"),
    Swatch("Pantone Warm Red C", "F9423A"), Swatch("Pantone 485 C", "DA291C"),
    Swatch("Pantone 199 C", "D50032"), Swatch("Pantone Rhodamine Red C", "E10098"),
    Swatch("Pantone 527 C", "8031A7"), Swatch("Pantone 2685 C", "330072"),
    Swatch("Pantone 469 C", "693F23"),
  ]
  // For markers and filled areas.
  static let pastel = [
    Swatch("Pastellgelb · Pantone 100 C", "F6EB61"), Swatch("Pastellgrün · Pantone 365 C", "C2E189"),
    Swatch("Pastellblau · Pantone 290 C", "B9D9EB"), Swatch("Pastellrosa · Pantone 182 C", "FABBCB"),
    Swatch("Pastellorange · Pantone 1345 C", "FDD086"),
  ]
  static let colors = solid + pastel
  static func name(_ hex: String) -> String {
    colors.first { $0.hex == hex.uppercased() }?.name ?? "Farbe " + hex
  }

  static let recentKey = "NWRecentColors"
  static func recent(_ defaults: UserDefaults = .standard) -> [String] {
    defaults.stringArray(forKey: recentKey) ?? []
  }
  static func remember(_ hex: String, _ defaults: UserDefaults = .standard) {
    let hex = hex.uppercased()
    guard !colors.contains(where: { $0.hex == hex }) else { return }
    defaults.set(Array(([hex] + recent(defaults).filter { $0 != hex }).prefix(8)), forKey: recentKey)
  }
  // A color wheel reports every step of a drag. Only the color it rests on counts as used.
  private static var pending: DispatchWorkItem?
  static func rememberSoon(_ hex: String) {
    pending?.cancel()
    let work = DispatchWorkItem { remember(hex) }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
  }
}

// A color as a round sample. The hairline keeps white visible.
struct ColorDot: View {
  let hex: String
  var size: CGFloat = 26
  var body: some View {
    Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: size, height: size)
      .overlay(Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1))
  }
}

// The one color control of the app: a dot that opens the palette.
struct PaletteButton: View {
  let title: String
  @Binding var hex: String
  var size: CGFloat = 26
  @State private var open = false
  @Environment(\.barScale) private var scale
  #if os(macOS)
    private var target: CGFloat { (size + 8) * scale }
  #else
    private var target: CGFloat { BarSize.target(max(size, 44), scale) }
  #endif
  var body: some View {
    Button {
      open = true
    } label: {
      ColorDot(hex: hex, size: size * scale).frame(width: target, height: target).contentShape(Rectangle())
    }.buttonStyle(.plain).help(title).accessibilityLabel(title).accessibilityValue(Palette.name(hex))
      .popover(isPresented: $open) { PaletteGrid(title: title, hex: $hex) { open = false }.unscaled() }
  }
}

struct PaletteGrid: View {
  let title: String
  @Binding var hex: String
  let close: () -> Void
  @State private var sets = ColorSet.load()
  @AppStorage(ColorSet.chosenKey) private var chosen = ""
  #if os(macOS)
    private let base: CGFloat = 32
  #else
    private let base: CGFloat = 44
  #endif
  @AppStorage(WindowSize.key("colors")) private var size = ""
  // The swatches grow with the window.
  private var cell: CGFloat { max(base, ((min(WindowSize.parse(size)?.width ?? 0, base * 11) - 52) / 7).rounded(.down)) }
  private func swatch(_ value: String, _ role: String = "") -> some View {
    let chosen = value == hex.uppercased()
    return Button {
      hex = value
      Palette.remember(value)
      close()
    } label: {
      ColorDot(hex: value, size: cell - 10)
        .padding(3).overlay(Circle().stroke(chosen ? Color.primary : .clear, lineWidth: 2))
        .frame(width: cell, height: cell).contentShape(Rectangle())
    }.buttonStyle(.plain).help(role + Palette.name(value)).accessibilityLabel(role + Palette.name(value))
      .accessibilityAddTraits(chosen ? .isSelected : [])
  }
  private func grid(_ values: [String]) -> some View {
    LazyVGrid(
      columns: Array(repeating: GridItem(.fixed(cell), spacing: 4), count: 7), alignment: .leading,
      spacing: 4
    ) {
      ForEach(values, id: \.self) { swatch($0) }
    }
  }
  var body: some View {
    let recent = Palette.recent()
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(title).font(.headline).lineLimit(1)
        Spacer()
        ColorSetMenu(sets: $sets, chosen: $chosen, hex: hex)
      }
      if let i = sets.firstIndex(where: { $0.id.uuidString == chosen }) {
        ColorSetEditor(sets: $sets, index: i, hex: hex, cell: cell) { swatch($0) }
      } else {
        grid(Palette.solid.map(\.hex))
        grid(Palette.pastel.map(\.hex))
      }
      if !recent.isEmpty {
        Text("Zuletzt benutzt").font(.caption).foregroundStyle(.secondary)
        grid(recent)
      }
      HStack(alignment: .top, spacing: 4) {
        ForEach(Harmony.allCases, id: \.self) { kind in
          let values = kind.colors(hex)
          if !values.isEmpty {
            VStack(spacing: 0) {
              HStack(spacing: 4) { ForEach(values, id: \.self) { swatch($0, kind.rawValue + ": ") } }
              Text(kind.short).font(.caption2).lineLimit(1).fixedSize().foregroundStyle(.secondary).accessibilityHidden(true)
            }
          }
        }
      }
      Divider()
      #if os(macOS)
        // A ColorPicker dies with its popover as soon as the color panel takes over.
        Button("Eigene Farbe …") {
          let binding = $hex
          ColorPanel.shared.open(hex) {
            binding.wrappedValue = $0
            Palette.rememberSoon($0)
          }
          close()
        }
      #else
        ColorPicker(
          "Eigene Farbe …",
          selection: Binding(
            get: { Color(nsColor: NSColor(hex: hex)) },
            set: {
              hex = NSColor($0).hex
              Palette.rememberSoon(hex)
            }), supportsOpacity: false
        ).frame(minHeight: 44)
      #endif
      Text("Pantone-Farben sind für den Bildschirm angenähert.").font(.caption2)
        .foregroundStyle(.secondary)
    }.padding(14)
      .sizable("colors", base * 7 + 52, least: CGSize(width: base * 7 + 52, height: 0), widthOnly: true, widest: base * 11)
  }
}

#if os(macOS)
  final class ColorPanel: NSObject {
    static let shared = ColorPanel()
    private var pick: ((String) -> Void)?
    func open(_ hex: String, _ pick: @escaping (String) -> Void) {
      let panel = NSColorPanel.shared
      // Without a target, preselecting the current color does not report a change.
      panel.setTarget(nil)
      panel.showsAlpha = false
      panel.color = NSColor(hex: hex)
      self.pick = pick
      panel.setTarget(self)
      panel.setAction(#selector(changed(_:)))
      panel.makeKeyAndOrderFront(nil)
    }
    @objc private func changed(_ panel: NSColorPanel) { pick?(panel.color.hex) }
  }
#endif
