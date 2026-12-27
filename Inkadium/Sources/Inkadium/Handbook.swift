import SwiftUI

// The browser uses the same catalogue. A test compares both bundled resources.
private struct Topic: Decodable, Identifiable {
  let group: String
  let title: String
  let body: String
  var id: String { title }
  static let all: [Topic] = {
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let locations = [Bundle.main.resourceURL, source].compactMap { $0 }
    for location in locations {
      if let data = try? Data(contentsOf: location.appendingPathComponent("Beigaben/guide.json")),
        let rows = try? JSONDecoder().decode([Topic].self, from: data) { return rows }
    }
    return []
  }()
}

struct Handbook: View {
  let context: String
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  @State private var section: String?
  private var results: [Topic] {
    let filter = section ?? context
    return Topic.all.filter { t in
      if query.isEmpty { return filter == "Alle" || t.group == filter }
      return (t.group + " " + t.title + " " + t.body).localizedStandardContains(query)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Inkadium-Hilfe", systemImage: "questionmark.circle").font(.title2.bold())
        Spacer()
        Button("Fertig") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      TextField("In allen Themen suchen", text: $query).textFieldStyle(.roundedBorder)
      HStack {
        Menu(query.isEmpty ? section ?? context : "Alle Themen") {
          ForEach(["Alle"] + Set(Topic.all.map(\.group)).sorted(), id: \.self) { name in
            Button(name) { query = ""; section = name }
          }
        }.fixedSize()
        Spacer()
        Button("Alle Themen") { query = ""; section = "Alle" }
      }
      Divider()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 18) {
          if results.isEmpty {
            Text(Topic.all.isEmpty ? "Hilfedatei fehlt. Bitte die vollständige App installieren." : "Kein Treffer. Versuche einen kürzeren Begriff.")
          }
          ForEach(results) { topic in
            VStack(alignment: .leading, spacing: 6) {
              Text(topic.group).font(.caption.bold()).foregroundStyle(teal)
              Text(topic.title).font(.headline)
              Text(topic.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Divider()
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.id(query + (section ?? context))
    }.padding(22)
    #if os(macOS)
    .frame(width: 550, height: 520)
    #endif
  }
}

struct GuideButton: View {
  let topic: String
  @State private var open = false
  var body: some View {
    Button { open = true } label: {
      Image(systemName: "questionmark.circle").frame(width: 32, height: 32)
    }.buttonStyle(.plain).keyboardShortcut("?", modifiers: .command)
      .accessibilityLabel("Hilfe").help("Inkadium-Hilfe")
      .sheet(isPresented: $open) { Handbook(context: topic) }
  }
}

extension View {
  func guided(_ topic: String) -> some View {
    safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
      GuideButton(topic: topic).padding(.horizontal, 12)
    }
  }
}
