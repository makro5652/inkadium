import Foundation

func layerTests() throws {
  var s = Sheet()
  s.items = ["B", "A", nil, "B"].map { var t = Item(); t.layer = $0; return t }
  let ids = s.items.map(\.id)
  s.arrangeLayers()
  precondition(s.items.map(\.id) == ids, "ohne Ebenenstile bleibt die Reihenfolge")
  s.layers = [LayerStyle(name: "A"), LayerStyle(name: "B")]
  s.arrangeLayers()
  precondition(s.items.map(\.id) == [ids[1], ids[0], ids[3], ids[2]], "Reihenfolge folgt den Ebenen")
  print("layerTests OK")
}
