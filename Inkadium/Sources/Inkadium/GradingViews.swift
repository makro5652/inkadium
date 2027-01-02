import SwiftUI

// Points for each criterion, with an optional comment.
struct ScoreGrid: View {
  @Binding var scores: [Score]
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(scores.indices, id: \.self) { i in
        let s = scores[i]
        HStack {
          Text(s.name).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 4)
          TextField("Punkte", text: field(i, \.points)).frame(width: 70).multilineTextAlignment(.trailing)
            .foregroundStyle(s.valid ? Color.primary : Color.red)
            .accessibilityLabel("\(s.name): Punkte von \(Rubric.number(s.max))")
            #if os(iOS)
              .keyboardType(.decimalPad)
            #endif
          Text("von " + Rubric.number(s.max)).monospacedDigit()
        }.frame(minHeight: 44)
        TextField("Kommentar (optional)", text: field(i, \.comment)).accessibilityLabel("\(s.name): Kommentar")
      }
      Text("Summe: \(Rubric.number(scores.compactMap(\.value).reduce(0, +))) von \(Rubric.number(scores.map(\.max).reduce(0, +)))")
        .font(.headline)
    }.textFieldStyle(.roundedBorder)
  }
  // By index, but safe when the rubric just became shorter.
  private func field(_ i: Int, _ key: WritableKeyPath<Score, String>) -> Binding<String> {
    Binding(
      get: { scores.indices.contains(i) ? scores[i][keyPath: key] : "" },
      set: { if scores.indices.contains(i) { scores[i][keyPath: key] = $0 } })
  }
}

// The rubric of a task, one criterion per line.
struct RubricEditor: View {
  @ObservedObject var school: School
  let page: String
  let old: [Criterion]
  let done: ([Criterion]?) -> Void  // Nil: nothing changed.
  @State private var text = ""
  @State private var name = ""
  @State private var error = ""
  @State private var templates = [(name: String, criteria: [Criterion])]()
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Bewertungsraster").font(.headline)
      Text("Je Zeile ein Kriterium mit Höchstpunkten, zum Beispiel „Beobachtung 3“. Leer bedeutet ohne Raster. Gilt für alle Kopien; zurückgegebene Bewertungen bleiben, wie sie sind.")
        .font(.caption).fixedSize(horizontal: false, vertical: true)
      TextEditor(text: $text).frame(height: 150).border(Color.secondary.opacity(0.4)).accessibilityLabel("Kriterien")
      if !templates.isEmpty {
        HStack {
          Menu("Vorlage einsetzen") {
            ForEach(templates, id: \.name) { t in Button(t.name) { text = Rubric.lines(t.criteria) } }
          }
          Menu("Vorlage löschen") {
            ForEach(templates, id: \.name) { t in
              Button(t.name, role: .destructive) {
                school.act {
                  _ = try await school.call("saveRubricTemplate", ["name": t.name, "criteria": NSNull()])
                  templates.removeAll { $0.name == t.name }
                }
              }
            }
          }
        }.fixedSize()
      }
      TextField("Als Vorlage speichern unter (optional)", text: $name).textFieldStyle(.roundedBorder)
      if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
      HStack {
        Button("Abbrechen") { done(nil) }
        Spacer()
        Button("Raster speichern") { save() }.buttonStyle(.borderedProminent)
      }.frame(minHeight: 44)
    }.task {
      text = Rubric.lines(old)
      school.act {
        templates = try await school.call("rubricTemplates").rows("templates").map { ($0.text("name"), Rubric.list($0.rows("criteria"))) }
      }
    }
  }
  private func save() {
    guard let list = Rubric.parse(text) else {
      error = "Am Ende jeder Zeile stehen die Höchstpunkte."
      return
    }
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    school.act {
      do {
        if !title.isEmpty && !list.isEmpty {
          _ = try await school.call("saveRubricTemplate", ["name": title, "criteria": list.map(\.json)])
        }
        if list == old {
          done(nil)
          return
        }
        _ = try await school.call("setRubric", [
          "id": page, "criteria": list.isEmpty ? NSNull() : list.map(\.json) as Any,
          "before": old.isEmpty ? NSNull() : old.map(\.json) as Any,
        ])
        done(list)
      } catch { self.error = error.localizedDescription }
    }
  }
}

struct AnonymousTarget: Identifiable {
  let id = UUID()
  let sheets: [CGImage], answers: [String]
}

// The preview is the very picture the class will see. Only the button at the end shows it.
struct AnonymousPreview: View {
  @ObservedObject var m: Board
  let target: AnonymousTarget
  @Environment(\.dismiss) private var dismiss
  @State private var index = 0
  @State private var covers = [CGRect]()
  @State private var live: CGRect?
  private var picture: CGImage? {
    Board.anonymousImage(
      target.sheets[index], covers: covers + [live].compactMap { $0 },
      answer: target.answers.indices.contains(index) ? target.answers[index] : "")
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Anonym zeigen").font(.title2.bold())
      Text("Genau das sieht die Klasse. Namen auf dem Blatt und die Handschrift können erkennbar sein. Zum Abdecken mit Finger, Stift oder Maus ein Rechteck ziehen.")
        .font(.callout).fixedSize(horizontal: false, vertical: true)
      if target.sheets.count > 1 {
        Stepper("Blatt \(index + 1) von \(target.sheets.count)", value: $index, in: 0...(target.sheets.count - 1))
          .onChange(of: index) { covers = [] }
      }
      if let picture {
        Image(decorative: picture, scale: 1).resizable().aspectRatio(contentMode: .fit)
          .overlay(
            GeometryReader { area in
              Color.clear.contentShape(Rectangle()).gesture(
                DragGesture(minimumDistance: 6)
                  .onChanged { live = cover($0, area.size) }
                  .onEnded {
                    covers.append(cover($0, area.size))
                    live = nil
                  })
            }
          ).border(Color.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityElement().accessibilityLabel("Vorschau für die Klasse, \(covers.count) Abdeckungen")
      }
      HStack {
        Button("Kopfzeile abdecken") {
          let sheet = target.sheets[index]
          covers.append(CGRect(x: 0, y: 0, width: 1, height: 0.12 * Double(sheet.width) / Double(sheet.height)))
        }
        Button("Letzte Abdeckung entfernen") { _ = covers.popLast() }.disabled(covers.isEmpty)
      }.frame(minHeight: 44)
      HStack {
        Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Der Klasse zeigen") {
          if let picture { m.showAnonymous(picture) }
          dismiss()
        }.buttonStyle(.borderedProminent)
      }.frame(minHeight: 44)
    }.padding(20)
    #if os(macOS)
      .frame(width: 560, height: 700)
    #endif
  }
  // The typed answer makes the picture longer than the sheet, covers are measured on the sheet.
  private func cover(_ drag: DragGesture.Value, _ size: CGSize) -> CGRect {
    let sheet = target.sheets[index]
    let height = size.width * CGFloat(sheet.height) / CGFloat(sheet.width)
    let a = drag.startLocation, b = drag.location
    return CGRect(
      x: min(a.x, b.x) / size.width, y: min(a.y, b.y) / height,
      width: abs(a.x - b.x) / size.width, height: abs(a.y - b.y) / height)
  }
}
