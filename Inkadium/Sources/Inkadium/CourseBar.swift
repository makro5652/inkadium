import SwiftUI

struct CourseBar: View {
  @ObservedObject var m: Board
  @ObservedObject var school: School
  @State var withdrawing = false
  @State private var adopting = false
  @State var answering = false
  @State var feedback = ""
  @State var draftKey = ""
  private func editFeedback(_ value: String) {
    feedback = value
    UserDefaults.standard.set(value, forKey: draftKey)
  }
  @State private var grade: School.Assessment?
  @State private var score = ""
  @State private var maximum = ""
  @State private var history = false
  @State private var reviewing: UUID?
  @State var copies = false
  @State var submitting = false
  @State var reporting = false
  @State var reason = ""
  var body: some View {
    if let c = m.page.course {
      let online = c.tag.account == school.account && !school.user.isEmpty && school.active(c.tag.course)
      let work = c.tag.area == "student" && online ? school.work(m.page.id) : nil
      VStack(alignment: .leading, spacing: 6) {
        if c.tag.staff && c.tag.area == "student" && online { flow }
        HStack(spacing: 12) {
          Label(caption(c), systemImage: symbol(c)).font(.callout.weight(.medium)).lineLimit(1)
          if c.stale {
            Label("Korrektur bezieht sich auf älteren Stand", systemImage: "clock.badge.exclamationmark")
              .font(.caption).foregroundStyle(.orange)
          }
          if let work, work.due != nil, !c.tag.staff { work.label.font(.callout).lineLimit(1) }
          Spacer(minLength: 0)
          if !school.user.isEmpty && c.tag.account == school.account && !school.active(c.tag.course) {
            Text("Kurs archiviert · wird nicht abgeglichen").font(.caption).foregroundStyle(.secondary)
          } else if !online {
            Text("Nicht verbunden").font(.caption).foregroundStyle(.secondary)
          } else if c.loaded == nil && !c.original {
            ProgressView().controlSize(.small)
            Text("Wird geladen …").font(.caption)
          }
          if online && school.sources && c.template && !c.original && c.loaded == c.version && c.seeded == false {
            Button("Hier weiterbearbeiten …") { adopting = true }
              .confirmationDialog(
                "Das Bild der Seite wird zur Grundlage. Darauf kannst du schreiben, das Gezeichnete selbst bleibt ein Bild. Besser ist es, Inkadium zuerst auf dem Gerät zu öffnen, auf dem die Seite angelegt wurde.",
                isPresented: $adopting, titleVisibility: .visible
              ) {
                Button("Hier weiterbearbeiten") { school.adopt(m, m.page.id) }
                Button("Abbrechen", role: .cancel) {}
              }
          }
          if online && c.unsent {
            Label(
              school.unseeded[m.page.id] == nil ? "Wird für andere Geräte hochgeladen" : "Nur hier bearbeitbar · Speicher voll",
              systemImage: "icloud.and.arrow.up"
            ).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
          if c.tag.staff && c.tag.area != "student" {
            if online { CopiesButton(m: m, school: school, source: m.page.id) }
          } else if c.tag.area == "student" {
            if !c.answers.joined().isEmpty || (!c.tag.staff && c.editable) {
              Button("Antwort") { answering.toggle() }.popover(isPresented: $answering) { answers(c) }
            }
            if c.tag.staff && online && (c.state == "submitted" || school.supportsFeedback) {
              Button("Rückmeldung …") { openReview(c) }
                .buttonStyle(.borderedProminent).popover(isPresented: $copies) { review }
            }
            if !c.tag.staff && c.state == "submitted" && online && school.modern == true {
              Button("Abgabe zurückziehen …") { withdrawing = true }
                .confirmationDialog(
                  "Abgabe zurückziehen? Du kannst danach weiterarbeiten und musst neu abgeben.",
                  isPresented: $withdrawing, titleVisibility: .visible
                ) {
                  Button("Zurückziehen") { school.withdraw(m) }
                  Button("Abbrechen", role: .cancel) {}
                }
            }
            if !c.tag.staff && c.editable && online {
              Button("Abgeben …") { submitting = true }.buttonStyle(.borderedProminent)
                .confirmationDialog(
                  "Seite abgeben? Bis zur Rückgabe lässt sie sich nicht mehr ändern.",
                  isPresented: $submitting, titleVisibility: .visible
                ) {
                  Button("Abgeben") { school.submit(m) }
                  Button("Abbrechen", role: .cancel) {}
                }
            }
          }
          if !c.editable && c.loaded != nil {
            Button("Kopie anlegen") { m.copyCourse(m.page) }
          }
          if online {
            Button("Melden …", systemImage: "flag") { reporting = true }.labelStyle(.iconOnly)
              .help("Unangemessenen Inhalt melden").accessibilityLabel("Unangemessenen Inhalt melden")
              .alert("Inhalt melden", isPresented: $reporting) {
                TextField("Was ist daran unangemessen?", text: $reason)
                Button("Melden") { report() }
                Button("Abbrechen", role: .cancel) { reason = "" }
              } message: {
                Text("Die Meldung geht mit deinem Namen an die Administration der Einrichtung und den Betreiber.")
              }
          }
        }
        let body = c.bodies.filter { !$0.isEmpty }.joined(separator: "\n")
        if !body.isEmpty { Text(body).font(.callout).lineLimit(3).help(body).textSelection(.enabled) }
        if let list = c.responses, let last = list.first {
          HStack {
            Text(last).lineLimit(2).textSelection(.enabled)
            Button("Rückmeldungen (\(list.count))") { history = true }.popover(isPresented: $history) {
              ScrollView {
                VStack(alignment: .leading) {
                  ForEach(list.indices, id: \.self) { i in
                    Text(list[i]).textSelection(.enabled)
                    Divider()
                  }
                }.padding()
              }.frame(width: 340, height: 260)
            }
          }.font(.callout).foregroundStyle(teal)
        } else if !c.feedback.isEmpty && !c.tag.staff {
          Text("Rückmeldung: " + c.feedback).font(.callout).foregroundStyle(teal).textSelection(.enabled)
        }
      }.padding(.horizontal, 16).padding(.vertical, 8).background(teal.opacity(0.09))
    }
  }
  private func report() {
    let id = m.page.id, text = reason
    reason = ""
    Task {
      do {
        _ = try await school.call("report", ["id": id.uuidString.lowercased(), "reason": text])
        m.notice = "Danke, der Inhalt ist gemeldet."
      } catch { m.error = error.localizedDescription }
    }
  }
  // Through all submissions of the same task.
  @ViewBuilder var flow: some View {
    let list = school.submissions(m.page.id)
    if let i = list.firstIndex(where: { $0.id == m.page.id }) {
      HStack(spacing: 12) {
        Button { go(list[i - 1].id) } label: { Label("Vorige Abgabe", systemImage: "chevron.left") }
          .keyboardShortcut(.leftArrow, modifiers: [.command, .shift]).disabled(i == 0)
        Text("\(i + 1) von \(list.count)").monospacedDigit().font(.callout.bold())
        Button { go(list[i + 1].id) } label: {
          HStack { Text("Nächste Abgabe"); Image(systemName: "chevron.right") }
        }.keyboardShortcut(.rightArrow, modifiers: [.command, .shift]).disabled(i == list.count - 1)
        let pending = list.filter { $0.state == "submitted" }.count
        if let next = school.nextWaiting(after: m.page.id) {
          Button("Noch offen · "+String(pending)) { go(next) }
            .help("Zur nächsten offenen Abgabe wechseln")
        }
        Spacer(minLength: 0)
        if let due = list[i].due {
          Text("Fällig " + ShortDate.text(due) + (list[i].late ? " · verspätet" : ""))
            .font(.caption).foregroundStyle(list[i].late || list[i].overdue() ? Color.red : Color.secondary).lineLimit(1)
        }
      }
    }
  }
  // The strokes of this page stay in the library and go out with the sync that follows.
  func go(_ id: UUID) {
    m.finishInline()
    guard m.open(id) else { return }
    school.act { try await school.sync(m) }
  }
  func caption(_ c: CoursePage) -> String {
    switch c.tag.area {
    case "library":
      return c.tag.staff
        ? "Für den ganzen Kurs sichtbar" + (c.original ? "" : " · nur lesen") : "Inhaltsbibliothek · nur lesen"
    case "prep": return "Nur für Lehrkräfte sichtbar" + (c.original ? "" : " · nur lesen")
    default:
      let place = m.outline.chain(m.page.node).first { $0.course?.heading == true && $0.course?.owner != nil }
      return c.tag.staff ? (place?.title ?? "Schülerheft") + " · " + c.stateName + " · Korrektur" : c.stateName
    }
  }
  func symbol(_ c: CoursePage) -> String {
    c.tag.area == "library" ? "eye" : c.tag.area == "prep" ? "lock" : c.tag.staff ? "pencil.and.outline" : "person"
  }
  func answers(_ c: CoursePage) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      let count = max(1, c.bodies.count, c.answers.count)
      ForEach(0..<count, id: \.self) { i in
        if count > 1 { Text("Blatt \(i + 1)").font(.caption.bold()) }
        if c.tag.staff || !c.editable {
          Text(c.answers.indices.contains(i) ? c.answers[i] : "").textSelection(.enabled)
        } else {
          TextField("Antwort", text: answer(i, count), axis: .vertical).lineLimit(3...10)
            .textFieldStyle(.roundedBorder)
        }
      }
    }.padding().frame(width: 360)
  }
  func answer(_ i: Int, _ count: Int) -> Binding<String> {
    Binding(
      get: {
        let list = m.page.course?.answers ?? []
        return list.indices.contains(i) ? list[i] : ""
      },
      set: { v in
        var list = m.page.course?.answers ?? []
        while list.count < count { list.append("") }
        list[i] = v
        m.page.course?.answers = list
        m.changed()
      })
  }
  private func openReview(_ c: CoursePage) {
    let id = m.page.id
    school.act {
      let data = school.supportsFeedback ? try await school.call("page", ["id": id.uuidString.lowercased()]) : [:]
      guard m.page.id == id, school.account == c.tag.account else { return }
      reviewing = id
      let key = "Inkadium.feedback|\(c.tag.account)|\(id)|\(c.version)"
      let draft = data["draft"] as? JSON
      grade = (draft?["rev"] as? Int).map { School.Assessment(draft: $0, maximum: data.number("maximum")) }
      maximum = grade?.maximum?.formatted(.number.grouping(.never)) ?? ""
      draftKey = key + (grade.map { "|Entwurf-\($0.draft)" } ?? "")
      let local = UserDefaults.standard
      score = local.string(forKey: draftKey + "|Punkte") ?? draft?.number("points")?.formatted(.number.grouping(.never)) ?? ""
      let previous = grade?.draft == 0 ? local.string(forKey: key) : nil
      feedback = local.string(forKey: draftKey) ?? previous ?? draft?.text("text") ?? c.feedback
      copies = true
    }
  }
  private func amount(_ value: String) -> Double? {
    let text = value.replacingOccurrences(of: ",", with: ".")
    guard text.range(of: #"^[0-9]+(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
    return Double(text)
  }
  private var valid: Bool {
    guard let grade else { return true }
    return maximum == (grade.maximum?.formatted(.number.grouping(.never)) ?? "")
      && (score.isEmpty || (amount(score) ?? .infinity) <= (grade.maximum ?? -1))
  }
  var review: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack { Text("Rückmeldung").font(.headline); Spacer(); GuideButton(topic: "Korrektur") }
      TextField("Text für die Schülerin oder den Schüler", text: Binding(get: { feedback }, set: editFeedback), axis: .vertical)
        .lineLimit(4...10).textFieldStyle(.roundedBorder)
      if let grade, let id = reviewing {
        HStack {
          TextField("Punkte", text: Binding(get: { score }, set: {
            score = $0
            UserDefaults.standard.set($0, forKey: draftKey + "|Punkte")
          })).disabled(grade.maximum == nil)
          Text("von")
          TextField("Höchstpunktzahl", text: $maximum)
          Button("Für Aufgabe setzen") {
            let value = amount(maximum)
            school.act {
              _ = try await school.call("setMaximum", ["id": id.uuidString.lowercased(),
                "maximum": value as Any? ?? NSNull(), "before": grade.maximum as Any? ?? NSNull()])
              self.grade?.maximum = value
              if value == nil {
                score = ""
                UserDefaults.standard.removeObject(forKey: draftKey + "|Punkte")
              }
              maximum = value?.formatted(.number.grouping(.never)) ?? ""
            }
          }.disabled(!maximum.isEmpty && !(1...1000).contains(amount(maximum) ?? 0))
        }.textFieldStyle(.roundedBorder)
        Text("Die Höchstpunktzahl gilt für alle Kopien. Entwürfe sehen nur Lehrkräfte des Kurses.").font(.caption)
        Button("Entwurf speichern") {
          var value = grade
          value.points = amount(score)
          let text = feedback, key = draftKey
          school.act {
            _ = try await school.saveDraft(id, text, value)
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: key + "|Punkte")
            copies = false
          }
        }.disabled(!valid)
      } else {
        Text("Privater Entwurf auf diesem Gerät · Versand erst beim Abschließen oder Zurückgeben").font(.caption)
      }
      Menu("Textbausteine") {
        ForEach(school.snippets, id: \.self) { s in
          Button(String(s.prefix(60))) { editFeedback(feedback + (feedback.isEmpty ? "" : " ") + s) }
        }
        if !school.snippets.isEmpty { Divider() }
        let text = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        Button("Diesen Text als Baustein speichern") {
          school.snippets = school.snippets.filter { $0 != text } + [text]
        }.disabled(text.isEmpty)
        if !school.snippets.isEmpty {
          Menu("Baustein löschen") {
            ForEach(school.snippets, id: \.self) { s in
              Button(String(s.prefix(60)), role: .destructive) { school.snippets.removeAll { $0 == s } }
            }
          }
        }
      }.fixedSize()
      HStack {
        Button("Überarbeiten lassen") { close("returned") }
        Button(m.page.course?.state == "submitted" ? "Korrektur abschließen" : "Rückmeldung senden") { close("reviewed") }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
      }.disabled(!valid)
    }.padding().frame(width: 400).disabled(school.busy || reviewing != m.page.id)
  }
  func close(_ state: String) {
    copies = false
    let id = m.page.id
    let key = draftKey, sent = feedback
    grade?.points = amount(score)
    school.review(m, state, sent, grade: grade) {
      if UserDefaults.standard.string(forKey: key) == sent { UserDefaults.standard.removeObject(forKey: key) }
      UserDefaults.standard.removeObject(forKey: key + "|Punkte")
      // On to the next one that waits.
      if m.page.id == id, let next = school.nextWaiting(after: id) { go(next) }
    }
  }
}
