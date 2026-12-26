import SwiftUI

extension Desk {
  @ViewBuilder var templateItems: some View {
    Button("Seite als Vorlage speichern") { m.template() }
    ForEach(Beigaben.app.own(m.lib.templates ?? [])) { s in Button(s.name) { m.restore(s) } }
    Divider()
    ForEach(Beigaben.app.groups, id: \.name) { group in
      Menu(group.name) {
        ForEach(group.sheets) { s in
          Button(s.name.replacingOccurrences(of: group.name + " · ", with: "")) { m.restore(s) }
        }
      }
    }
  }
}
