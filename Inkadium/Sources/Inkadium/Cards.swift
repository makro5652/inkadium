import SwiftUI

struct StudyPosition {
  var index = 0
  var revealed: UUID?
  mutating func update(_ cards: [Card]) {
    index = min(index, max(0, cards.count - 1))
    if cards.isEmpty || cards[index].id != revealed { revealed = nil }
  }
  mutating func added(_ cards: [Card]) {
    index = max(0, cards.count - 1)
    revealed = nil
  }
}

struct StudyPanel: View {
  @ObservedObject var m: Board
  @State private var question = ""
  @State private var answer = ""
  @State private var position = StudyPosition()
  @State private var openOnly = false
  @State private var many = ""
  @State private var several = false
  @Environment(\.dismiss) var dismiss
  var every: [Card] { (m.lib.cards ?? []).filter { $0.book == m.page.book } }
  // With nothing left to learn all cards are shown again.
  var cards: [Card] {
    let left = every.filter { !$0.known }
    return openOnly && !left.isEmpty ? left : every
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Lernkarten · " + m.bookTitle(m.page.book)).font(.title2.bold())
        Spacer()
        Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      let index = position.index
      if cards.indices.contains(index) {
        let card = cards[index]
        let reveal = position.revealed == card.id
        Text("\(index+1) / \(cards.count)    ·    \(every.filter { $0.known }.count) von \(every.count) gewusst")
          .foregroundStyle(.secondary)
        Toggle("Nur offene Karten", isOn: $openOnly).disabled(every.allSatisfy { $0.known })
          .onChange(of: openOnly) { _, _ in
            position = StudyPosition()
          }
        ScrollView {
          Text(reveal ? card.back : card.front).font(.title2).textSelection(.enabled).frame(
            maxWidth: .infinity, minHeight: 130
          ).padding(10)
        }.frame(height: 170).background(teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
        HStack {
          Button(reveal ? "Frage" : "Antwort") { position.revealed = reveal ? nil : card.id }
          Button(card.known ? "Wiederholen" : "Gewusst") {
            if let i = m.lib.cards?.firstIndex(where: { $0.id == card.id }) {
              m.checkpoint()
              m.lib.cards?[i].known.toggle()
              m.changed()
            }
          }
          Button("Löschen", role: .destructive) {
            m.checkpoint()
            m.lib.cards?.removeAll { $0.id == card.id }
            m.changed()
            position.revealed = nil
          }
          Spacer()
          Button("Weiter") {
            position.revealed = nil
            position.index = (index + 1) % cards.count
          }
        }
      } else {
        Text("Lege die erste Karte für dieses Heft an.")
      }
      Divider()
      TextField("Frage", text: $question).textFieldStyle(.roundedBorder)
      TextField("Antwort", text: $answer).textFieldStyle(.roundedBorder)
      Button("Karte hinzufügen") {
        m.checkpoint()
        m.lib.cards = (m.lib.cards ?? []) + [Card(book: m.page.book, front: question, back: answer)]
        m.changed()
        position.added(cards)
        question = ""
        answer = ""
      }.disabled(question.isEmpty || answer.isEmpty)
      DisclosureGroup("Mehrere Karten einfügen", isExpanded: $several) {
        VStack(alignment: .leading, spacing: 8) {
          Text("Eine Karte je Zeile: Frage; Antwort. Auch zwei Spalten aus einer Tabelle lassen sich einfügen.")
            .font(.caption).foregroundStyle(.secondary)
          TextEditor(text: $many).frame(height: 90)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
          Button("Karten anlegen") {
            let found = Card.lines(many, book: m.page.book)
            m.checkpoint()
            m.lib.cards = (m.lib.cards ?? []) + found.cards
            m.changed()
            // Lines without an answer stay to be completed.
            many = found.rest.joined(separator: "\n")
            position.revealed = nil
          }.disabled(Card.lines(many, book: "").cards.isEmpty)
        }
      }
    }.padding(25).sizable("study", 530, sheet: true, widthOnly: true)
      .onChange(of: cards) { _, current in position.update(current) }
      .onAppear {
        guard !m.cardDraft.isEmpty else { return }
        many = m.cardDraft
        m.cardDraft = ""
        several = true
      }
  }
}
extension Desk {
  func bookColor(_ book: String) -> Binding<String> {
    Binding(
      get: { m.bookHex(book) },
      set: {
        var colors = m.lib.colors ?? [:]
        colors[book] = $0
        m.lib.colors = colors
        m.changed()
      })
  }
}
