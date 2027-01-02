import SwiftUI

// A handle in the corner that makes a popover or sheet larger and smaller. Double click or tap: as before.
// The size is kept per window on this device.
extension View {
  func sizable(
    _ key: String, _ width: CGFloat, _ height: CGFloat? = nil, least: CGSize = CGSize(width: 260, height: 220),
    sheet: Bool = false, column: Bool = false,
    widthOnly: Bool = false, widest: CGFloat? = nil
  ) -> some View {
    modifier(
      Sizable(
        key: key, width: width, height: height, least: least, sheet: sheet, column: column, widthOnly: widthOnly || column,
        widest: widest))
  }
}

private struct Sizable: ViewModifier {
  let width: CGFloat
  let height: CGFloat?
  let least: CGSize
  let sheet: Bool
  let column: Bool  // A column beside the sheet: handle at its inner edge.
  let widthOnly: Bool  // The height follows the content.
  let widest: CGFloat?
  @AppStorage private var stored: String
  @State private var shown = CGSize.zero
  @State private var start: CGSize?

  init(key: String, width: CGFloat, height: CGFloat?, least: CGSize, sheet: Bool, column: Bool, widthOnly: Bool, widest: CGFloat?) {
    _stored = AppStorage(wrappedValue: "", WindowSize.key(key))
    (self.width, self.height, self.least, self.sheet, self.column) = (width, height, least, sheet, column)
    (self.widthOnly, self.widest) = (widthOnly, widest)
  }

  private var largest: CGSize {
    let screen = screenRoom
    return CGSize(width: min(widest ?? screen.width, screen.width), height: screen.height)
  }
  private var screenRoom: CGSize {
    #if os(macOS)
      let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
    #else
      let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first?.bounds.size }.first
        ?? CGSize(width: 1024, height: 768)
      // Before iOS 18 a sheet keeps the size of the system.
      if sheet, #unavailable(iOS 18) { return CGSize(width: min(540, screen.width - 80), height: min(600, screen.height - 120)) }
    #endif
    return CGSize(width: screen.width - 60, height: screen.height - 120)
  }

  private func resize(to size: CGSize) {
    stored = WindowSize.text(WindowSize.fit(size, min: least, max: largest))
  }

  func body(content: Content) -> some View {
    let chosen = WindowSize.parse(stored)
    let limit = largest
    let wide = min(chosen?.width ?? width, limit.width)
    let high = widthOnly ? nil : (chosen?.height ?? height).map { min($0, limit.height) }
    let framed = content.padding(.bottom, widthOnly ? 0 : 20)
      .frame(width: wide)
      .frame(height: high, alignment: .top)
      .frame(maxHeight: column ? .infinity : nil)
      .onGeometryChange(for: CGSize.self) { $0.size } action: { shown = $0 }
      .overlay(alignment: column ? .bottomLeading : .bottomTrailing) { handle }
    return Group {
      if #available(iOS 18, macOS 15, *), sheet { framed.presentationSizing(.fitted) } else { framed }
    }.unscaled()
  }

  private var handle: some View {
    Image(systemName: "arrow.up.left.and.arrow.down.right")
      .font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
      .rotationEffect(.degrees(column ? 90 : 0))
      .frame(width: 24, height: 24).background(.regularMaterial, in: Circle())
      .frame(width: 44, height: 44, alignment: column ? .bottomLeading : .bottomTrailing)
      .contentShape(Rectangle())
      .onTapGesture(count: 2) { stored = "" }
      .highPriorityGesture(
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
          .onChanged { drag in
            let from = start ?? shown
            start = from
            // A centred sheet grows to both sides, so it has to grow twice as fast to follow the pointer.
            #if os(macOS)
              let x: CGFloat = sheet ? 2 : 1, y: CGFloat = 1
            #else
              let x: CGFloat = sheet ? 2 : 1, y: CGFloat = sheet ? 2 : 1
            #endif
            resize(to: CGSize(width: from.width + (column ? -1 : x) * drag.translation.width, height: from.height + y * drag.translation.height))
          }
          .onEnded { _ in start = nil }
      )
      .contextMenu {
        Button("Größer") { scale(1.15) }
        Button("Kleiner") { scale(1 / 1.15) }
        Button("Standardgröße") { stored = "" }
      }
      .help("Ziehen ändert die Fenstergröße · Doppelklick: Standard")
      .accessibilityElement().accessibilityLabel("Fenstergröße")
      .accessibilityValue("\(Int(shown.width)) mal \(Int(shown.height)) Punkte")
      .accessibilityAdjustableAction { scale($0 == .increment ? 1.15 : 1 / 1.15) }
      .accessibilityAction(named: "Standardgröße") { stored = "" }
  }

  private func scale(_ factor: CGFloat) {
    resize(to: CGSize(width: shown.width * factor, height: shown.height * (widthOnly ? 1 : factor)))
  }
}

// Set on the bars only. Windows and popovers set it back to 1.
private struct BarScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
  var barScale: CGFloat {
    get { self[BarScaleKey.self] }
    set { self[BarScaleKey.self] = newValue }
  }
}
extension Font {
  // A text style of the system in the size of the bars, never too small to read.
  static func bar(_ style: NSFont.TextStyle, _ scale: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .system(size: max(8, NSFont.preferredFont(forTextStyle: style).pointSize * scale), weight: weight)
  }
}

extension View {
  // A bar in the chosen size: lengths, text and system controls.
  func barSized(_ scale: CGFloat) -> some View {
    environment(\.barScale, scale).font(.bar(.body, scale))
      .controlSize(scale < 0.9 ? .small : scale > 1.15 ? .large : .regular)
  }
  // Windows and popovers opened from a bar would inherit its size.
  func unscaled() -> some View { environment(\.barScale, 1).environment(\.font, nil).controlSize(.regular) }
}
