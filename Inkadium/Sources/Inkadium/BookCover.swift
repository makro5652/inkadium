import SwiftUI

struct CoverStyle: Codable, Equatable {
  static let patterns = ["Uni", "Punkte", "Karos", "Diagonal", "Wellen", "Bögen"]
  static let fonts = ["Klassisch", "Modern", "Rund", "Schreibmaschine", "Handschrift"]
  static let palette = ["1D5860","386EA1","232F53","6C538E","AA5364","C36A47","C9943B","63826B","324344","151719"]
  var color: String
  var pattern = "Wellen"
  var font = "Klassisch"
  var size = 19
  var label = true
  var band = true
  var typeface: Font {
    let n = CGFloat(size)
    switch font {
    case "Handschrift": return .custom("Noteworthy-Bold", size: n)
    case "Schreibmaschine": return .system(size: n, weight: .medium, design: .monospaced)
    case "Modern": return .system(size: n, weight: .bold)
    case "Rund": return .system(size: n, weight: .bold, design: .rounded)
    default: return .system(size: n, weight: .semibold, design: .serif)
    }
  }
}

struct BookCover: View {
  let title: String
  let style: CoverStyle
  var motif: some View {
    SwiftUI.Canvas { context, size in
      var path = Path()
      for y in stride(from: -8.0, through: size.height + 12, by: 12) {
        switch style.pattern {
        case "Punkte":
          for x in stride(from: 7.0, to: size.width, by: 12) {
            path.addEllipse(in: CGRect(x: x, y: y, width: 2, height: 2))
          }
        case "Karos":
          path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
          path.move(to: CGPoint(x: y, y: 0)); path.addLine(to: CGPoint(x: y, y: size.height))
        case "Diagonal":
          for offset in [0.0, size.height] {
            path.move(to: CGPoint(x: 0, y: y + offset))
            path.addLine(to: CGPoint(x: size.width, y: y + offset - size.width))
          }
        case "Wellen", "Bögen":
          path.move(to: CGPoint(x: 0, y: y))
          for x in stride(from: 0.0, to: size.width, by: 24) {
            let dy: CGFloat = style.pattern == "Bögen" ? -18 : (Int(x / 24).isMultiple(of: 2) ? -11 : 11)
            path.addQuadCurve(to: CGPoint(x: x+24, y: y), control: CGPoint(x: x+12, y: y+dy))
          }
        default: break
        }
      }
      context.stroke(path, with: .color(.white.opacity(0.22)), lineWidth: 1)
    }
  }
  var body: some View {
    ZStack(alignment: .top) {
      Color(nsColor: NSColor(hex: style.color))
      motif
      LinearGradient(colors: [.white.opacity(0.09), .clear, .black.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)
      HStack(spacing: 0) {
        LinearGradient(colors: [.black.opacity(0.36), .white.opacity(0.15), .black.opacity(0.23)], startPoint: .leading, endPoint: .trailing).frame(width: 10)
        Rectangle().fill(.white.opacity(0.24)).frame(width: 1)
        Spacer()
        if style.band {
          Rectangle().fill(.black.opacity(0.38)).frame(width: 6).shadow(radius: 1, x: 1).padding(.trailing, 10)
        }
      }
      Text(title).font(style.typeface).multilineTextAlignment(.center).lineLimit(4)
        .minimumScaleFactor(0.56).foregroundStyle(style.label ? Color.black.opacity(0.84) : .white)
        .padding(.vertical, 11).padding(.horizontal, 5).frame(width: 109)
        .background(style.label ? Color.white.opacity(0.94) : .black.opacity(0.18), in: RoundedRectangle(cornerRadius: 3))
        .padding(.top, 37)
    }.frame(width: 152, height: 201).clipShape(RoundedRectangle(cornerRadius: 6))
      .background(RoundedRectangle(cornerRadius: 6).fill(.white).offset(y: 3))
      .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: NSColor(hex: style.color))).offset(y: 5))
      .shadow(color: .black.opacity(0.18), radius: 5, x: 2, y: 6).padding(.bottom, 9)
      .accessibilityElement(children: .ignore).accessibilityLabel(title)
  }
}

extension Desk {
  func cover(_ node: Node) -> CoverStyle {
    personal.options.covers?[node.id.uuidString] ?? CoverStyle(color: m.bookHex(node.tag),
      pattern: CoverStyle.patterns[Int(node.id.uuid.0) % CoverStyle.patterns.count])
  }
  func designCover(_ node: Node) {
    editingCover = node
    draftCover = cover(node)
    space = "Einband gestalten"
  }
  var shelf: some View {
    let books = (m.lib.nodes ?? []).filter {
      $0.kind == .book && (spaceQuery.isEmpty || $0.title.localizedStandardContains(spaceQuery))
    }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    return LazyVGrid(columns: [GridItem(.adaptive(minimum: 174), spacing: 12)], spacing: 26) {
      if spaceQuery.isEmpty {
        Button {
          space = nil
          newBook()
        } label: {
          VStack {
            VStack(spacing: 14) {
              Image(systemName: "plus").font(.largeTitle)
              Text("Neues Notizbuch").font(.callout.bold())
            }.frame(width: 152, height: 205)
              .background(accent.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
              .overlay(RoundedRectangle(cornerRadius: 8).stroke(accent.opacity(0.48), style: StrokeStyle(lineWidth: 1.5, dash: [6,5])))
            Text("Anlegen").font(.caption).hidden()
          }.foregroundStyle(accent)
        }.buttonStyle(.plain)
      }
      ForEach(books) { node in
        VStack(spacing: 6) {
          Button {
            space = nil
            switchBook(node.tag)
          } label: {
            BookCover(title: node.title, style: cover(node))
          }.buttonStyle(.plain).help(node.title)
          HStack(spacing: 8) {
            Text(node.title).lineLimit(1).font(.callout.weight(.medium))
            Button { designCover(node) } label: { Image(systemName: "paintpalette") }
              .accessibilityLabel("Einband gestalten · " + node.title).help("Einband gestalten")
          }.frame(width: 158)
        }.contextMenu {
          Button("Einband gestalten") { designCover(node) }
          Button("Umbenennen") { space = nil; rename(node) }
          Button("Daneben anzeigen") {
            if let page = m.lib.pages.first(where: { $0.book == node.tag }) { pinBeside(page) }
          }.disabled(!m.lib.pages.contains { $0.book == node.tag })
        }
      }
    }.padding(.vertical, 12)
  }
  @ViewBuilder var coverEditor: some View {
    if let node = editingCover {
      VStack(spacing: 18) {
        BookCover(title: node.title, style: draftCover)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 38))]) {
          ForEach(CoverStyle.palette, id: \.self) { hex in
            Button { draftCover.color = hex } label: {
              Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: 34, height: 34)
                .overlay { if draftCover.color == hex { Image(systemName: "checkmark").foregroundStyle(.white) } }
            }.buttonStyle(.plain).accessibilityLabel(Palette.name(hex))
          }
          PaletteButton(title: "Eigene Farbe", hex: $draftCover.color)
        }
        Picker("Muster", selection: $draftCover.pattern) {
          ForEach(CoverStyle.patterns, id: \.self) { Text($0).tag($0) }
        }
        Picker("Schrift", selection: $draftCover.font) {
          ForEach(CoverStyle.fonts, id: \.self) { Text($0).tag($0) }
        }
        Stepper("Schriftgröße · \(draftCover.size) pt", value: $draftCover.size, in: 13...30)
        Toggle("Titeletikett", isOn: $draftCover.label)
        Toggle("Gummiband", isOn: $draftCover.band)
        HStack {
          Button("Abbrechen") { space = "Start" }
          Spacer()
          Button("Einband speichern") {
            var covers = personal.options.covers ?? [:]
            covers[node.id.uuidString] = draftCover
            personal.options.covers = covers
            space = "Start"
          }.buttonStyle(.borderedProminent)
        }
        Text("Einbände werden auf diesem Gerät gespeichert.").font(.caption).foregroundStyle(.secondary)
      }.frame(maxWidth: 510).frame(maxWidth: .infinity)
    }
  }
}
