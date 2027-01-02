import SwiftUI
import UniformTypeIdentifiers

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
        #if os(iOS)
          if end == "docx" || end == "xlsx" {
            Text(end == "docx" ? "Ausdruck als Text" : "Ausdruck als Werteliste").font(.caption).foregroundStyle(.secondary)
          }
        #endif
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
      .sheet(isPresented: $desk.exporting) { ExportPanel(m: m).guided("Sichern") }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in desk.check() }
      .confirmationDialog(
        desk.offers.first.map { "„\($0.name)“ · \($0.reason.rawValue)" } ?? "",
        // Nobody in class should read file names.
        isPresented: Binding(
          get: { !desk.offers.isEmpty && !m.privacy },
          set: { if !$0, let o = desk.offers.first { later(o) } }),
        titleVisibility: .visible, presenting: desk.offers.first
      ) { o in
        if o.reason == .restart || o.reason == .failed { Button("Änderungen übernehmen") { desk.accept(o) } }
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
      .background(.regularMaterial, in: Capsule()).overlay(Capsule().stroke(.secondary.opacity(0.3)))
      .padding(.top, 156)  // Below the bar of a selection, in every design.
  }
  // The dialog also closes after a button did its work. Then the offer is gone already.
  private func later(_ o: FileOffer) { DispatchQueue.main.async { if desk.offers.first == o { desk.later(o) } } }
}

// One place for everything that leaves the app.
struct ExportPanel: View {
  let m: Board
  @Environment(\.dismiss) private var dismiss
  @State var range = Board.ExportRange.page
  @State var format = Exporter.Format.pdf
  @State private var grid = true
  @State private var flat = false
  var body: some View {
    let pages = m.exportPages(range)
    let count = [.csv, .excel].contains(format) ? Exporter.tables(pages).count
      : format == .files ? pages.reduce(0) { $0 + Exporter.items($1).filter { $0.kind == .file }.count } : pages.count
    VStack(alignment: .leading, spacing: 14) {
      Text("Exportieren").font(.title2.bold())
      Picker("Umfang", selection: $range) {
        ForEach(Board.ExportRange.allCases) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      Text("„\(m.exportName(range))“ · \(pages.count) \(pages.count == 1 ? "Seite" : "Seiten")").foregroundStyle(.secondary).lineLimit(1)
      Picker("Format", selection: $format) {
        ForEach(Exporter.Format.allCases) { Text($0.rawValue).tag($0) }
      }
      Text(format.note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if format == .pdf {
        Toggle("Raster und Linien mitdrucken", isOn: $grid)
        Toggle("Abgeflacht, nicht mehr bearbeitbar", isOn: $flat)
      }
      if count == 0 {
        Text(format == .files ? "Hier gibt es keine Anhänge." : "Hier gibt es keine Tabellen.").foregroundStyle(.orange)
      } else if [.csv, .excel, .files].contains(format) {
        Text("\(count) " + (format == .files ? (count == 1 ? "Anhang" : "Anhänge") : count == 1 ? "Tabelle" : "Tabellen"))
      }
      Divider()
      Text("Private Objekte und ausgeblendete Ebenen werden nicht exportiert.").font(.caption).foregroundStyle(.secondary)
      HStack {
        Spacer()
        Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Exportieren …") {
          dismiss()
          // The sheet has to be gone before the next window asks for a place.
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { m.export(range, format, grid: grid, flat: flat) }
        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(count == 0)
      }
    }.padding(24)
      .sizable("export", 460, 500, least: CGSize(width: 380, height: 470), sheet: true)
  }
}
#if !os(macOS)
  // Files dragged from another app, or copied in "Dateien".
  enum Dropped {
    static func load(_ list: [NSItemProvider], _ done: @escaping ([URL]) -> Void) {
      let group = DispatchGroup()
      var found = [Int: URL]()
      for (i, p) in list.enumerated() {
        guard let type = p.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .data) == true }) else { continue }
        group.enter()
        p.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
          // The file is gone when this returns.
          let copy = url.flatMap { u in
            (try? Files.temporary(u.lastPathComponent)).flatMap { (try? FileManager.default.copyItem(at: u, to: $0)) != nil ? $0 : nil }
          }
          DispatchQueue.main.async {
            if let copy { found[i] = copy }
            group.leave()
          }
        }
      }
      group.notify(queue: .main) { done(found.sorted { $0.key < $1.key }.map(\.value)) }
    }
  }
#endif
extension View {
  // On the Mac the canvas takes files itself.
  @ViewBuilder func takesFiles(_ m: Board) -> some View {
    #if os(macOS)
      self
    #else
      onDrop(of: [.data], isTargeted: nil) { list, place in
        let p = m.canvas?.world(place) ?? m.middle
        Dropped.load(list) { m.receive($0, at: p) }
        return true
      }
    #endif
  }
}
