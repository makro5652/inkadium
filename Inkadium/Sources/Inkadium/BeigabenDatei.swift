import Foundation

// Templates and stickers that come with the app. They stay in the app and are never written
// into a library. Built by Vorlagen/bauen.command.
struct Beigaben: Decodable {
  var templates = [Sheet]()
  var stickers = [Sticker]()
  static let app = (try? load(Bundle.main.resourceURL?.appendingPathComponent("Beigaben"))) ?? Beigaben()
  static func load(_ folder: URL?) throws -> Beigaben {
    guard let folder else { return Beigaben() }
    return try JSONDecoder().decode(
      Beigaben.self, from: Data(contentsOf: folder.appendingPathComponent("Vorlagen.json")))
  }
  // Early test libraries hold copies of ours with the same id. They must not show up twice.
  func own(_ list: [Sheet]) -> [Sheet] {
    let ids = Set(templates.map(\.id))
    return list.filter { !ids.contains($0.id) }
  }
  func missing(in own: [Sticker]) -> [Sticker] {
    let ids = Set(own.map(\.id))
    return stickers.filter { !ids.contains($0.id) }
  }
  // "Arbeitsblatt · Standard" stands in the menu "Arbeitsblatt".
  var groups: [(name: String, sheets: [Sheet])] {
    var list = [(name: String, sheets: [Sheet])]()
    for sheet in templates {
      let name = sheet.name.components(separatedBy: " · ")[0]
      if list.last?.name != name { list.append((name, [])) }
      list[list.count - 1].sheets.append(sheet)
    }
    return list
  }
}
