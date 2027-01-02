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
    let end = (Attachment.name(t) as NSString).pathExtension.lowercased()
    if Attachment.office.contains(end), Printout.hint(end) == nil, !m.readOnly {
      if m.hasPrintout(t.id) {
        Button("Ausdruck aktualisieren") { m.refreshPrintout(t.id) }
      } else {
        Button("Ausdruck einfügen …") { m.addPrintout(t) }
      }
    }
  }
  // How a dropped or chosen file comes onto the page.
  @ViewBuilder func importChoices(_ r: PendingPDF) -> some View {
    let end = r.url.pathExtension.lowercased()
    if end == "pdf" {
      pdfChoices(r.sheets)
    } else {
      FileChoices(m: m, desk: m.files, request: r, end: end)
    }
  }
}
private struct FileChoices: View {
  let m: Board
  @ObservedObject var desk: FileDesk
  let request: PendingPDF, end: String
  var body: some View {
    if let busy = desk.busy {
      ProgressView().controlSize(.small)
      Text(busy)
    } else {
      Button("Als Datei") { m.importFile() }.buttonStyle(.borderedProminent)
        .help("Die Datei bleibt erhalten und öffnet sich per Doppelklick in ihrem Programm.")
      if Board.textEndings.contains(end) { Button("Als Text") { m.importText() }.help("Bearbeitbarer Text auf der Seite") }
      if request.tables.count > 1 {
        Menu("Als Tabelle") {
          ForEach(Array(request.tables.enumerated()), id: \.offset) { i, name in Button(name) { m.importTable(i) } }
        }.fixedSize()
      } else if Board.tableEndings.contains(end) {
        Button("Als Tabelle") { m.importTable() }
      }
      if Attachment.office.contains(end) {
        let hint = Printout.hint(end)
        Button("Als Ausdruck") { m.importPrintout(both: false) }.disabled(hint != nil)
        Button("Beides") { m.importPrintout(both: true) }.disabled(hint != nil).help("Seitenbilder zum Beschriften und die Datei dazu")
        if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
      }
      Button("Abbrechen") { if !m.incoming.isEmpty { m.incoming.removeFirst() } }
    }
  }
}
// Questions about files, one host for all of them.
struct FileHost: View {
  let m: Board
  @ObservedObject var desk: FileDesk
  var body: some View {
    notes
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
  @ViewBuilder private var notes: some View {
    if let busy = desk.busy, m.incoming.isEmpty {
      note { ProgressView().controlSize(.small); Text(busy) }.allowsHitTesting(false)
    } else if let old = desk.stale, !m.privacy {
      note {
        Text("Der Ausdruck von „\(old.name)“ ist älter als die Datei.").lineLimit(1).truncationMode(.middle)
        Button("Ausdruck aktualisieren") { m.refreshPrintout(old.card) }
        Button { desk.stale = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("Schließen")
      }
    } else {
      Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
    }
  }
  private func note<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    HStack(spacing: 10) { content() }.padding(.horizontal, 14).padding(.vertical, 8)
      .background(.regularMaterial, in: Capsule()).overlay(Capsule().stroke(.secondary.opacity(0.3))).padding(.top, 110)
  }
  // The dialog also closes after a button did its work. Then the offer is gone already.
  private func later(_ o: FileOffer) { DispatchQueue.main.async { if desk.offers.first == o { desk.later(o) } } }
}
