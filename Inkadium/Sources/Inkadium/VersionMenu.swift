import SwiftUI

extension Desk {
  @ViewBuilder var versionItems: some View {
    let versions = (m.lib.versions ?? []).reversed()
    Button("Version sichern") { m.finishInline(); m.snapshot() }
    Section("Diese Seite · als Kopie öffnen") {
      let matches = versions.filter { $0.sourcePage == m.page.id }
      if matches.isEmpty { Text("Noch keine Version") }
      ForEach(matches) { sheet in
        Button(sheet.name + " · " + String(sheet.items.count) + " Objekte") { m.restore(sheet) }
      }
    }
    Menu("Weitere Seiten und ältere Versionen") {
      ForEach(versions.filter { $0.sourcePage != m.page.id }) { sheet in
        Button(sheet.name) { m.restore(sheet) }
      }
    }
  }
}
