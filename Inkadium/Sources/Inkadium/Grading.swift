import ImageIO
import SwiftUI

// Marking with a rubric, and a pupil's solution without a name in the class window.

struct Criterion: Equatable {
  var name: String, max: Double
  var json: JSON { ["name": name, "max": max] }
}

// Points stay text while they are typed.
struct Score: Equatable {
  var name: String, max: Double
  var points = "", comment = ""
  var value: Double? { Rubric.amount(points) }
  // Empty is fine, everything else from 0 to the highest number in halves.
  var valid: Bool {
    points.isEmpty || value.map { $0 <= max && ($0 * 2).rounded() == $0 * 2 } == true
  }
  var json: JSON {
    ["name": name, "max": max, "points": value as Any? ?? NSNull(), "comment": comment]
  }
}

enum Rubric {
  static func amount(_ text: String) -> Double? {
    let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    guard t.range(of: #"^[0-9]+(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
    return Double(t)
  }
  static func number(_ x: Double) -> String { x.formatted(.number.grouping(.never).locale(Locale(identifier: "de_DE"))) }
  // One criterion per line, the highest number of points at its end. Nil if a line lacks it.
  static func parse(_ text: String) -> [Criterion]? {
    var result = [Criterion]()
    for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
      guard let cut = line.lastIndex(where: { " \t:;=".contains($0) }), let most = amount(String(line[line.index(after: cut)...]))
      else { return nil }
      let name = line[..<cut].trimmingCharacters(in: CharacterSet(charactersIn: " \t:;="))
      guard !name.isEmpty else { return nil }
      result.append(Criterion(name: name, max: most))
    }
    return result
  }
  static func lines(_ list: [Criterion]) -> String { list.map { $0.name + " " + number($0.max) }.joined(separator: "\n") }
  static func list(_ rows: [JSON]) -> [Criterion] { rows.map { Criterion(name: $0.text("name"), max: $0.number("max") ?? 0) } }
  // The fields for a rubric, filled from earlier points of the same name.
  static func scores(_ rubric: [Criterion], _ rows: [JSON]) -> [Score] {
    rubric.map { c in
      let old = rows.first { $0.text("name") == c.name }
      return Score(name: c.name, max: c.max, points: old?.number("points").map(number) ?? "", comment: old?.text("comment") ?? "")
    }
  }
  // What of a saved or typed marking does not fit the rubric on screen. It goes only after a confirmation.
  // Typed points come as points, comment and highest number by name.
  static func conflict(_ rubric: [Criterion], draft: JSON, typed: [String: [String]], total: String = "") -> [String] {
    var result = [String]()
    let saved = draft.rows("scores")
    if !saved.isEmpty {
      if draft["stale"] as? Bool == true || list(saved) != rubric { result = summary(saved) }
    } else if !rubric.isEmpty, let points = draft.number("points") {
      result = ["Gesamtpunkte ohne Aufschlüsselung: \(number(points))"]
    }
    if !rubric.isEmpty && !total.isEmpty { result.append("Auf diesem Gerät: Gesamtpunkte ohne Aufschlüsselung: \(total)") }
    for (name, t) in typed.sorted(by: { $0.key < $1.key }) where t.count == 3 && !(t[0].isEmpty && t[1].isEmpty) {
      if !rubric.contains(where: { $0.name == name && number($0.max) == t[2] }) {
        result.append("Auf diesem Gerät: \(name): \(t[0].isEmpty ? "–" : t[0])" + (t[1].isEmpty ? "" : " · " + t[1]))
      }
    }
    return result
  }
  // What was given back, one line per criterion.
  static func summary(_ rows: [JSON]) -> [String] {
    rows.map { r in
      "\(r.text("name")): \(r.number("points").map(number) ?? "–") von \(number(r.number("max") ?? 0))"
        + (r.text("comment").isEmpty ? "" : " · " + r.text("comment"))
    }
  }
}

extension Board {
  // Also true for the empty sheet afterwards, which stays until an own page is open.
  var anonymousShown: Bool { still != nil && still === anonymousPicture }
  var anonymousActive: Bool { anonymousShown && anonymousPicture !== Self.blankSheet }

  // One picture per sheet with the work of the pupil only: no correction, no name, no title.
  func anonymousSheets(_ s: Sheet) throws -> [CGImage] {
    let theirs = Set(s.course?.aside ?? [])
    return try coursePictures(s, paper: true, of: s.items.filter { theirs.contains($0.id) }).compactMap { p in
      guard let comma = p.image.firstIndex(of: ","), let data = Data(base64Encoded: String(p.image[p.image.index(after: comma)...])),
        let source = CGImageSourceCreateWithData(data as CFData, nil)
      else { return nil }
      return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
  }
  // Exactly what the class gets. Covers are parts of the sheet from its top left, the typed answer follows below.
  static func anonymousImage(_ sheet: CGImage, covers: [CGRect], answer: String = "") -> CGImage? {
    let width = CGFloat(sheet.width), height = CGFloat(sheet.height)
    let text = answer.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
    let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 36), .foregroundColor: NSColor.black]
    let tall = text.length == 0 ? 0 : min(3000, ceil(text.boundingRect(
      with: CGSize(width: width - 120, height: 3000), options: .usesLineFragmentOrigin, attributes: attributes).height) + 96)
    guard
      let c = CGContext(
        data: nil, width: sheet.width, height: Int(height + tall), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    c.setFillColor(NSColor.white.cgColor)
    c.fill(CGRect(x: 0, y: 0, width: width, height: height + tall))
    c.draw(sheet, in: CGRect(x: 0, y: tall, width: width, height: height))
    c.translateBy(x: 0, y: height + tall)
    c.scaleBy(x: 1, y: -1)
    if tall > 0 {
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
      text.draw(in: CGRect(x: 60, y: height + 48, width: width - 120, height: tall - 96), withAttributes: attributes)
      NSGraphicsContext.restoreGraphicsState()
    }
    c.setFillColor(NSColor(white: 0.13, alpha: 1).cgColor)
    for r in covers { c.fill(CGRect(x: r.minX * width, y: r.minY * height, width: r.width * width, height: r.height * height)) }
    return c.makeImage()
  }
  func showAnonymous(_ picture: CGImage) {
    if projector == nil { present(showing: picture) }
    guard projector != nil else { return }
    anonymousPicture = picture
    blackout = false
    still = picture
  }
  // What a class window starts with, set before it draws for the first time. After an anonymous show a
  // sheet of a pupil never comes up by itself, no matter how the window was closed.
  func startStill(showing picture: CGImage? = nil) {
    if let picture {
      anonymousPicture = picture
    } else if anonymousPicture != nil {
      anonymousPicture = page.course?.tag.area == "student" ? Self.blankSheet : nil
    }
    still = anonymousPicture
  }
  // While a sheet of a pupil is open, the class gets an empty sheet and nothing else.
  func endAnonymous() {
    guard anonymousShown else { return }
    if page.course?.tag.area != "student" {
      anonymousPicture = nil
      still = nil
    } else if anonymousActive {
      anonymousPicture = Self.blankSheet
      still = anonymousPicture
    } else {
      notice = "Die Klasse sieht ein leeres Blatt. Live geht es erst auf einer eigenen Seite weiter."
    }
  }
  private static let blankSheet: CGImage? = {
    let c = CGContext(
      data: nil, width: 1240, height: 1754, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    c?.setFillColor(NSColor.white.cgColor)
    c?.fill(CGRect(x: 0, y: 0, width: 1240, height: 1754))
    return c?.makeImage()
  }()
}
