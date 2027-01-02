import SwiftUI

extension Desk {
  // For a selected attachment.
  @ViewBuilder func fileBar(_ t: Item) -> some View {
    Button("Öffnen") { m.files.open(t) }.buttonStyle(.borderedProminent)
      .help("Öffnet die Datei in ihrem Programm. Was du dort sicherst, übernimmt Inkadium.")
    #if os(macOS)
      Menu("Öffnen mit …") {
        ForEach(Attachment.programs(for: t), id: \.url) { p in Button(p.name) { m.files.open(t, with: p.url) } }
      }.fixedSize()
      Button("Sichern …") { m.saveAttachment(t) }
    #else
      Button("Teilen …") { m.saveAttachment(t) }
    #endif
    Button("Neue Fassung einsetzen …") { m.replaceAttachment(t) }.disabled(m.readOnly)
  }
}
// Questions about files, one host for all of them.
struct FileHost: View {
  let m: Board
  @ObservedObject var desk: FileDesk
  @State private var calm = true
  var body: some View {
    Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
      .onAppear { desk.resume() }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in desk.check() }
      .confirmationDialog(
        desk.offers.first.map { "„\($0.name)“ · \($0.reason.rawValue)" } ?? "",
        // Nobody in class should read file names.
        isPresented: Binding(
          get: { !desk.offers.isEmpty && !m.privacy },
          set: { if !$0, let o = desk.offers.first { later(o) } }),
        titleVisibility: .visible, presenting: desk.offers.first
      ) { o in
        if o.reason == .restart { Button("Änderungen übernehmen") { desk.accept(o) } }
        Button("Als Kopie auf dieser Seite einfügen") { desk.insertCopy(o) }
        Button("Sichern …") { desk.export(o) }
        Button("Änderungen verwerfen", role: .destructive) { desk.discard(o) }
        Button("Später", role: .cancel) { desk.later(o) }
      }
  }
  // The dialog also closes after a button did its work. Then the offer is gone already.
  private func later(_ o: FileOffer) { DispatchQueue.main.async { if desk.offers.first == o { desk.later(o) } } }
}
