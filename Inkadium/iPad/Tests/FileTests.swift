import PDFKit
import XCTest

@testable import Inkadium

@MainActor final class FileTests: XCTestCase {
  // Reading, writing and taking back work with the types of the iPad too.
  func testDocumentsAndWorkingCopy() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let m = Board(root: root)
    m.page.items = []
    try m.insertText(TextFile.markdown("# Titel\n\nEin **fetter** Text\n- Punkt"), title: "T", at: CGPoint(x: 40, y: 40))
    var t = Item(kind: .table, box: CGRect(x: 40, y: 300, width: 0, height: 0))
    CellGrid(rows: [["a", "=1+1"]]).apply(to: &t)
    m.insert(t)
    let docx = try Exporter.write(.word, [m.page], "Probe", m.assets)
    let text = try TextFile.docx(docx.url).text
    XCTAssertTrue(text.string.contains("Titel\nEin fetter Text\n• Punkt"), text.string)
    let xlsx = try Exporter.write(.excel, [m.page], "Probe", m.assets)
    XCTAssertEqual(try TableFile.Book(xlsx.url).rows(0), [["a", "=1+1"]])
    XCTAssertNil(Printout.hint("docx"))
    XCTAssertNil(Printout.hint("xlsx"))
    XCTAssertTrue(PDFDocument(url: try Printout.pdf(docx.url))?.string?.contains("Titel") == true)
    XCTAssertTrue(PDFDocument(url: try Printout.pdf(xlsx.url))?.string?.contains("=1+1") == true)
    XCTAssertNil(Printout.hint("rtf"))
    let rtf = root.appendingPathComponent("a.rtf")
    try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]).write(to: rtf)
    XCTAssertTrue(PDFDocument(url: try Printout.pdf(rtf))?.string?.contains("fetter") == true)
    XCTAssertTrue(try TextFile.rtf(rtf).string.contains("fetter"))

    let opener = FileDesk.opener
    defer { FileDesk.opener = opener }
    var opened: URL?
    FileDesk.opener = { u, _, _ in opened = u }
    m.insert(try m.attachment(docx.url, at: .zero))
    let card = try XCTUnwrap(m.page.items.last)
    m.files.open(card)
    try FileManager.default.removeItem(at: XCTUnwrap(opened))
    try FileManager.default.copyItem(at: xlsx.url, to: XCTUnwrap(opened))
    m.files.check(settled: true)
    let now = try XCTUnwrap(m.page.items.last)
    XCTAssertTrue(now.id == card.id && now.asset != card.asset && m.notice != nil)
    XCTAssertEqual(try Data(contentsOf: m.assets.appendingPathComponent(now.asset)), try Data(contentsOf: xlsx.url))
  }
}
