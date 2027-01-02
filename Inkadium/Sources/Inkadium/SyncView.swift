import SwiftUI

// One switch for all notebooks and one for each. Nothing leaves the device before a switch is on.
struct SyncPanel: View {
  @ObservedObject var m: Board
  @ObservedObject var school: School
  @ObservedObject var sync: BookSyncer
  @Binding var show: Bool
  let connect: () -> Void
  @State private var ending: Node?
  @State private var taking: Node?
  @State private var busy = Set<UUID>()
  @State private var problem = ""
  @State private var web: UUID?
  @State private var password = ""
  // Nested notebooks go along with the outer one, course notebooks have their own way.
  private var books: [Node] {
    let o = m.outline
    return (m.lib.nodes ?? []).filter { $0.kind == .book && $0.course == nil && o.shelf($0.id)?.id == $0.id }
  }
  private var elsewhere: [JSON] {
    let here = Set((m.lib.nodes ?? []).map(\.id.uuidString))
    return sync.remote.filter { !here.contains($0.text("id").uppercased()) }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Synchronisation", systemImage: "arrow.triangle.2.circlepath").font(.title2.bold())
        Spacer()
        if sync.online {
          Button("Jetzt abgleichen") { act(nil) { await sync.run() } }.disabled(sync.running)
        }
        Button("Fertig") { show = false }.keyboardShortcut(.cancelAction)
      }
      Text(
        "Eingeschaltete Hefte sind auf allen deinen Geräten gleich. Alle anderen bleiben nur auf diesem Gerät."
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if sync.online {
        HStack(spacing: 10) {
          Text("Angemeldet als " + school.user.text("name")).font(.callout.weight(.medium))
        }
        SyncState(sync: sync, waiting: elsewhere.filter { sync.isOn(UUID(uuidString: $0.text("id")) ?? UUID()) }.count)
        if school.license.number("books") != nil { Text("Hefte in deinem Tarif: " + school.booksText).font(.callout) }
        Toggle(isOn: Binding(get: { sync.all }, set: { on in act(nil) { try await sync.turnAll(on) } })) {
          VStack(alignment: .leading) {
            Text("Alle Hefte abgleichen").font(.headline)
            Text("Auch neue und die von deinen anderen Geräten. Hefte eines anderen Kontos bleiben dort.")
              .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).disabled(!school.allows("sync") || sync.running)
          .padding(12).background(teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
      } else {
        HStack {
          Text("Zum Abgleichen bitte mit deinem Konto anmelden.")
          Spacer()
          Button("Anmelden …") {
            show = false
            connect()
          }.buttonStyle(.borderedProminent)
        }.padding(12).background(teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
      }
      if !problem.isEmpty { Text(problem).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 4) {
          Text("Auf diesem Gerät").font(.headline)
          ForEach(books) { n in
            row(n)
            if web == n.id && sync.isOn(n.id) { browser(n) }
          }
          if !elsewhere.isEmpty {
            Text("Nur auf dem Server").font(.headline).padding(.top, 10)
            ForEach(elsewhere.map { $0.text("id") }, id: \.self) { id in
              if let b = elsewhere.first(where: { $0.text("id") == id }), let uuid = UUID(uuidString: id) {
                HStack {
                  VStack(alignment: .leading) {
                    Text(b.text("title"))
                    Text(pages(b["pages"] as? Int ?? 0)).font(.caption).foregroundStyle(.secondary)
                  }
                  Spacer()
                  if sync.isOn(uuid) {
                    if sync.fetching == uuid { ProgressView().controlSize(.small) }
                    Text(sync.arrival(uuid)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                  } else {
                    if busy.contains(uuid) { ProgressView().controlSize(.small) }
                    Button("Auf dieses Gerät holen") { act(uuid) { try await sync.turnOn(uuid, b.text("title")) } }
                      .disabled(busy.contains(uuid) || !school.allows("sync"))
                  }
                }.padding(.vertical, 5)
              }
            }
          }
        }
      }
      if sync.online && sync.quota > 0 {
        Text(
          "Speicher auf dem Server: \(School.size(sync.used)) von \(School.size(sync.quota)). Wer den Server betreibt, kann die Inhalte technisch lesen."
        ).font(.caption).foregroundStyle(.secondary)
      }
    }.padding(20)
      .sizable("sync", 600, 580, least: CGSize(width: 480, height: 440), sheet: true)
      .task(id: sync.online) { if sync.online { await attempt { try await sync.refresh(); try await sync.loadWeb() } } }
      .confirmationDialog(
        "„\(taking?.title ?? "")“ in dieses Konto übernehmen?",
        isPresented: Binding(get: { taking != nil }, set: { if !$0 { taking = nil } }), titleVisibility: .visible,
        presenting: taking
      ) { n in
        Button("Übernehmen") { act(n.id) { try await sync.turnOn(n.id, n.title) } }
        Button("Abbrechen", role: .cancel) {}
      } message: { _ in
        Text("Das Heft wurde bisher mit einem anderen Konto abgeglichen. Danach liegt sein Inhalt auch in deinem Konto. Die Fassung im anderen Konto bleibt dort unverändert.")
      }
      .confirmationDialog(
        "„\(ending?.title ?? "")“ nicht mehr abgleichen?",
        isPresented: Binding(get: { ending != nil }, set: { if !$0 { ending = nil } }), titleVisibility: .visible,
        presenting: ending
      ) { n in
        Button("Nur auf diesem Gerät beenden") { act(n.id) { try await sync.turnOff(n.id, everywhere: false) } }
        Button("Überall beenden und vom Server löschen", role: .destructive) {
          act(n.id) { try await sync.turnOff(n.id, everywhere: true) }
        }
        Button("Abbrechen", role: .cancel) {}
      } message: { _ in
        Text("Das Heft selbst bleibt auf deinen Geräten.")
      }
  }
  private func row(_ n: Node) -> some View {
    let foreign = sync.foreign(n.id)
    // Notebooks that are on the server already do not count again.
    let full = school.booksFull && !sync.remote.contains { $0.text("id").uppercased() == sync.key(n.id) }
    let locked = sync.online && (!sync.isOn(n.id) || foreign) && (full || !school.allows("sync"))
    return HStack {
      Toggle(
        isOn: Binding(
          get: { sync.isOn(n.id) && !foreign },
          set: { on in
            if on && foreign { taking = n } else if on { act(n.id) { try await sync.turnOn(n.id, n.title) } } else { ending = n }
          })
      ) {
        VStack(alignment: .leading) {
          Text(n.title)
          Text(
            foreign
              ? "Gehört zu einem anderen Konto. Einschalten übernimmt es."
              : !locked
                ? pages(m.outline.treePages(n.id).count)
                : school.allows("sync") ? "Alle Hefte deines Tarifs sind belegt" : School.missing
          )
            .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.toggleStyle(.switch).disabled(
        !sync.online || locked || busy.contains(n.id) || sync.isOn(n.id) && sync.running)
      if busy.contains(n.id) { ProgressView().controlSize(.small) }
      if sync.isOn(n.id), let s = sync.light(n.id) { SyncDot(light: s.light).help(s.text) }
      if sync.isOn(n.id) && sync.online && !foreign {
        Button {
          web = web == n.id ? nil : n.id
          password = ""
        } label: {
          Label(
            sync.address(n.id) != nil ? "Freigegeben" : sync.isShown(n.id) ? "Mit Leseansicht" : "Freigeben …",
            systemImage: "globe")
        }.accessibilityHint("Leseansicht im Browser und Passwort einstellen")
      }
    }.padding(.vertical, 5)
  }
  private func browser(_ n: Node) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Toggle(
        "Leseansicht im Browser bereitstellen",
        isOn: Binding(
          get: { sync.isShown(n.id) },
          set: { on in act(n.id) { try await sync.show(n.id, on) } })
      ).disabled(busy.contains(n.id))
      Text(
        (school.allows("webapp")
          ? "Nur zum Freigeben nötig. Du selbst findest alle abgeglichenen Hefte nach der Anmeldung auf \(school.server) in der Web-App. "
          : "Nach der Anmeldung steht das Heft auf \(school.server) unter „Meine Notizbücher“. ")
          + "Als privat markierte Objekte und ausgeblendete Ebenen fehlen dort. Änderungen erscheinen etwa eine halbe Minute nach dem Schreiben."
      ).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if sync.isShown(n.id) && school.mayShare {
        Divider()
        if let address = sync.address(n.id) {
          HStack(alignment: .top, spacing: 14) {
            if let code = BookSyncer.code(address) {
              Image(decorative: code, scale: 1).interpolation(.none).resizable().frame(width: 110, height: 110)
                .accessibilityLabel("QR-Code der Adresse")
            }
            VStack(alignment: .leading, spacing: 8) {
              Text(address).font(.caption.monospaced()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
              Button("Adresse kopieren") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(address, forType: .string)
              }
              Button("Freigabe beenden", role: .destructive) { act(n.id) { try await sync.share(n.id, nil) } }
            }
          }
        }
        if !school.allows("share") { NotIncluded() }
        HStack {
          SecureField("Passwort für dieses Heft (ab 8 Zeichen)", text: $password).textFieldStyle(.roundedBorder)
          Button(sync.address(n.id) == nil ? "Freigeben" : "Passwort ändern") {
            act(n.id) {
              try await sync.share(n.id, password)
              password = ""
            }
          }.disabled(password.count < 8 || busy.contains(n.id))
        }.disabled(!school.allows("share"))
        Text(
          "Wer Adresse und Passwort hat, kann das ganze Heft ohne Konto lesen. Namen und Leistungen von Lernenden gehören nicht hinein."
        ).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }.padding(12).background(teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
  }
  private func pages(_ n: Int) -> String { n == 1 ? "1 Seite" : "\(n) Seiten" }
  private func act(_ id: UUID?, _ step: @escaping @MainActor () async throws -> Void) {
    if let id { busy.insert(id) }
    Task {
      await attempt(step)
      if let id { busy.remove(id) }
    }
  }
  private func attempt(_ step: @MainActor () async throws -> Void) async {
    problem = ""
    do { try await step() } catch { problem = error.localizedDescription }
  }
}

// What the sync is doing right now, in words.
struct SyncState: View {
  @ObservedObject var sync: BookSyncer
  let waiting: Int  // Notebooks that are still to come to this device.
  private var moving: Bool { sync.progress != nil || sync.fetching != nil || sync.running && sync.pending }
  private var title: String {
    moving ? "Abgleich läuft" : sync.halted ? "Abgleich angehalten" : sync.failed ? "Abgleich unterbrochen"
      : sync.pending || waiting > 0 ? "Wird gleich abgeglichen" : sync.status.isEmpty ? "Kein Heft eingeschaltet" : "Alles aktuell"
  }
  private var color: Color {
    moving ? teal : sync.halted || sync.failed ? .orange : sync.pending || waiting > 0 || sync.status.isEmpty ? .secondary : .green
  }
  private var hint: String? {
    if moving {
      #if os(macOS)
        return "Du kannst das Fenster schließen und weiterarbeiten."
      #else
        return "Du kannst das Fenster schließen und in Inkadium weiterarbeiten. In einer anderen App pausiert der Abgleich nach kurzer Zeit und geht weiter, wenn du zurückkommst."
      #endif
    }
    if sync.halted { return "Mit „Jetzt abgleichen“ versuchst du es noch einmal." }
    return sync.failed ? "Ein neuer Versuch folgt von selbst, solange Inkadium offen ist. Fertig geladene Dateien bleiben erhalten." : nil
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label(
          title,
          systemImage: moving ? "arrow.triangle.2.circlepath" : sync.halted || sync.failed ? "exclamationmark.triangle.fill"
            : color == .green ? "checkmark.circle.fill" : "clock"
        ).font(.headline).foregroundStyle(color)
        Spacer()
        if let p = sync.progress { Text(p.formatted(.percent.precision(.fractionLength(0)))).font(.headline.monospacedDigit()) }
      }
      if !sync.status.isEmpty {
        Text(sync.status).font(.callout.monospacedDigit()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
      }
      if let p = sync.progress { ProgressView(value: p) } else if moving { ProgressView().progressViewStyle(.linear) }
      if waiting > 0 { Text(waiting == 1 ? "Noch 1 Heft zu holen" : "Noch \(waiting) Hefte zu holen").font(.callout) }
      if let hint { Text(hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
      .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
  }
}
