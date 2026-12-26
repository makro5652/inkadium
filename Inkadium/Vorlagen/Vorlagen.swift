import Foundation
func R(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
enum Vorlagen {
  static func seite(_ name: String, quer: Bool = false, _ f: (Blatt) -> Void) -> Sheet {
    let b = Blatt(); b.vorlage = true; f(b)
    return Sheet(name: name, paper: quer ? .landscape : .portrait, grid: .plain, items: b.items)
  }
  static let L = 36.0, B = a4.width - 72
  static func alle() -> [Sheet] { arbeitsblaetter() + arbeiten() + tafeln() + finanzen() + projekte() + planung() }

  static func arbeitsblaetter() -> [Sheet] { [
    seite("Arbeitsblatt · Standard") { b in
      b.schulkopf("Thema des Arbeitsblatts")
      b.text("Kurze Einleitung: Worum geht es, und warum ist das wichtig?", L, 100, 11.5, breit: B)
      b.aufgabe(1, "Nenne …", 134); b.zeilen(66, 180, 493, 4)
      b.aufgabe(2, "Beschreibe …", 274); b.zeilen(66, 320, 493, 6)
      b.aufgabe(3, "Erkläre …", 462); b.zeilen(66, 508, 493, 7)
      b.kasten(R(L, 680, B, 120), gruen, fill: hGruen, 1.2); b.text("Hilfe", 48, 690, 11, gruen, fett: true); b.text("Diese Wörter helfen dir: …", 48, 708, 11, breit: 490) },
    seite("Arbeitsblatt · Text und Aufgaben") { b in
      b.schulkopf("Thema des Arbeitsblatts")
      b.kasten(R(L, 100, B, 290), blau, fill: "F7FAFE", 1.2); b.text("M1  Überschrift des Textes", 48, 110, 12, blau, fett: true); b.text("Hier steht der Informationstext …", 48, 132, 11.5, breit: 490); b.text("Quelle: …", 48, 370, 8.5, grau)
      b.aufgabe(1, "Lies den Text. Markiere die wichtigsten Fachbegriffe.", 408); b.aufgabe(2, "Fasse den Text in eigenen Worten zusammen.", 440); b.zeilen(66, 486, 493, 6)
      b.aufgabe(3, "Begründe …", 630); b.zeilen(66, 676, 493, 6) },
    seite("Arbeitsblatt · Versuchsprotokoll") { b in
      b.schulkopf("Titel des Versuchs", "Versuchsprotokoll", farbe: tuerkis)
      func t(_ s: String, _ y: Double, _ n: Int) { b.text(s, L, y, 12, tuerkis, fett: true); b.zeilen(L, y + 40, B, n) }
      t("Frage", 98, 1); t("Vermutung", 146, 2)
      b.text("Material und Chemikalien", L, 220, 12, tuerkis, fett: true); b.zeilen(L, 260, 250, 6)
      b.kasten(R(302, 220, 257, 168), tuerkis, 1.2); b.text("Skizze (beschriftet)", 312, 226, 10, tuerkis)
      b.kasten(R(L, 398, B, 26), rot, fill: hRot, 1); b.text("Sicherheit:   Schutzbrille ☐    Handschuhe ☐    Abzug ☐    Entsorgung: …", 46, 404, 10.5)
      t("Durchführung", 434, 3); t("Beobachtung", 536, 4); t("Auswertung und Antwort auf die Frage", 662, 5) },
    seite("Arbeitsblatt · Lückentext mit Wortspeicher") { b in
      b.schulkopf("Thema des Arbeitsblatts")
      b.kasten(R(L, 100, B, 74), gelb, fill: hGelb, 1.2); b.text("Wortspeicher", 48, 108, 11, "9A6A00", fett: true); b.text("Begriff 1  ·  Begriff 2  ·  Begriff 3  ·  Begriff 4  ·  Begriff 5  ·  Begriff 6", 48, 128, 12, breit: 490)
      b.aufgabe(1, "Setze die Begriffe aus dem Wortspeicher in die Lücken ein.", 194)
      b.text((1...6).map { _ in "Der Satz beginnt hier und ____________________ steht in der Lücke.\n" }.joined(separator: "\n"), 66, 228, 12.5, breit: 480)
      b.aufgabe(2, "Schreibe mit drei Begriffen einen eigenen Merksatz.", 480); b.zeilen(66, 526, 493, 4)
      b.aufgabe(3, "Erkläre deinem Nachbarn einen Begriff. Notiere, was unklar war.", 636); b.zeilen(66, 682, 493, 5) },
    seite("Arbeitsblatt · Abbildung beschriften") { b in
      b.schulkopf("Bau von …")
      b.aufgabe(1, "Beschrifte die Abbildung mit den Fachbegriffen.", 102)
      b.kasten(R(168, 136, 260, 330), grau, 1.2); b.text("Abbildung hier einfügen", 0, 290, 11, grau, mitte: 298)
      for i in 0..<5 { let y = 170 + Double(i) * 64; b.linie(P(L, y), P(140, y), tinte, 0.9); b.linie(P(140, y), P(168, y), blau, 1); b.linie(P(455, y), P(559, y), tinte, 0.9); b.linie(P(428, y), P(455, y), blau, 1) }
      b.aufgabe(2, "Ordne jedem Bauteil seine Funktion zu.", 486); b.tabelle(66, 514, [180, 313], ["Bauteil", "Funktion"], b.leer(7)) },
    seite("Arbeitsblatt · Vergleichstabelle") { b in
      b.schulkopf("… und … im Vergleich")
      b.aufgabe(1, "Vergleiche. Fülle die Tabelle aus.", 102)
      b.tabelle(L, 134, [133, 195, 195], ["Merkmal", "A", "B"], b.leer(9))
      b.aufgabe(2, "Nenne Gemeinsamkeiten und Unterschiede.", 494); b.zeilen(66, 540, 493, 5); b.aufgabe(3, "Ziehe ein Fazit.", 670); b.zeilen(66, 716, 493, 4) },
    seite("Arbeitsblatt · Drei Niveaus") { b in
      b.schulkopf("Thema des Arbeitsblatts"); b.text("Wähle dein Niveau. Du kannst jederzeit wechseln.", L, 98, 11)
      for (i, (s, f, h)) in [("★  Basis", gruen, hGruen), ("★★  Standard", blau, hBlau), ("★★★  Profi", lila, hLila)].enumerated() { let y = 122 + Double(i) * 230
        b.kasten(R(L, y, B, 216), f, 1.3); b.kasten(R(L, y, B, 26), f, fill: h, 1.3, radius: 6); b.text(s, 48, y + 6, 12, f, fett: true); b.text("Aufgabe: …", 48, y + 36, 11.5, breit: 490); b.zeilen(48, y + 84, 498, 5) } },
    seite("Arbeitsblatt · Fachbegriffe") { b in
      b.schulkopf("Fachbegriffe zum Thema …"); b.text("Trage Artikel, Plural und eine Erklärung ein. Bilde dann einen Beispielsatz.", L, 98, 11, breit: B)
      b.tabelle(L, 122, [48, 115, 90, 270], ["Artikel", "Begriff", "Plural", "Erklärung oder Beispielsatz"], b.leer(18)) },
  ] }

  static func arbeiten() -> [Sheet] {
    func kopf(_ b: Blatt, _ s: String) { b.text(s, L, 26, 9, grau); b.linie(P(L, 42), P(W - 36, 42)); b.linie(P(W - 92, 42), P(W - 92, H - 36), "D5DAE1", 0.8) }
    return [
    seite("Klassenarbeit · Deckblatt") { b in
      b.kasten(R(L, 32, B, 92), tinte, 1.3, radius: 4)
      b.text("Klassenarbeit Nr. __ in Klasse ____", 48, 42, 17, fett: true); b.text("Fach: ______________     Thema: ______________________________", 48, 70, 11); b.text("Name: ______________________________     Datum: ______________", 48, 96, 11)
      b.kasten(R(L, 140, B, 118), blau, fill: hBlau, 1.2); b.text("Hinweise", 48, 149, 12, blau, fett: true)
      b.text("•  Bearbeitungszeit: ____ Minuten\n•  Lies zuerst alle Aufgaben. Achte auf die Operatoren.\n•  Schreibe leserlich und lass den Korrekturrand frei.\n•  Erlaubte Hilfsmittel: …", 48, 170, 11.5, breit: 490)
      b.text("Übersicht", L, 276, 13, fett: true)
      let u = b.tabelle(L, 298, [203, 160, 160], ["Aufgabe", "Mögliche BE", "Erreichte BE"], [["1"], ["2"], ["3"], ["4"], ["Summe"]], summe: true)
      b.text("Note:", L, u + 24, 15, fett: true); b.linie(P(84, u + 44), P(170, u + 44), tinte, 1); b.text("Durchschnitt:", 210, u + 27, 11); b.linie(P(284, u + 42), P(350, u + 42))
      b.text("Rückmeldung", L, u + 66, 13, fett: true); b.zeilen(L, u + 110, B, 4)
      b.linie(P(L, H - 60), P(250, H - 60), tinte, 0.9); b.text("Datum, Unterschrift Lehrkraft", L, H - 55, 9, grau); b.linie(P(330, H - 60), P(W - 36, H - 60), tinte, 0.9); b.text("Unterschrift Eltern", 330, H - 55, 9, grau) },
    seite("Klassenarbeit · Aufgabenseite") { b in
      kopf(b, "Klassenarbeit  ·  Fach  ·  Klasse"); b.text("Aufgabe 1: Titel der Aufgabe", L, 54, 15, fett: true); b.text("__ BE", 0, 57, 11, kursiv: true, rechts: W - 40)
      b.text("Kontext: Ein kurzer Text aus Alltag oder Technik führt in die Aufgabe ein. (M1, M2)", L, 80, 11.5, breit: 455)
      for (i, (s, n)) in [("1.1  Nenne …", 5), ("1.2  Erkläre mithilfe von M1 …", 8), ("1.3  Beurteile die Aussage in M2 …", 8)].enumerated() { let y = [122.0, 312, 566][i]
        b.text(s, L, y, 12, fett: true, breit: 440); b.text("(__ BE)", 0, y + 1, 10.5, kursiv: true, rechts: W - 40); b.zeilen(L, y + 46, 455, n) } },
    seite("Klassenarbeit · Materialseite") { b in
      b.text("Material zu Aufgabe 1", L, 30, 16, fett: true); b.linie(P(L, 56), P(W - 36, 56))
      b.text("M1  Informationstext", L, 68, 12, blau, fett: true); b.kasten(R(L, 88, B, 190), blau, 1.1); b.text("Text …", 48, 98, 11.5, breit: 490)
      b.text("M2  Messwerte", L, 294, 12, blau, fett: true); b.tabelle(L, 316, [173, 70, 70, 70, 70, 70], ["Größe", "1", "2", "3", "4", "5"], b.leer(3))
      b.text("M3  Abbildung oder Diagramm", L, 474, 12, blau, fett: true); b.kasten(R(L, 494, B, 190), blau, 1.1)
      b.text("M4  Aussage", L, 700, 12, blau, fett: true); b.kasten(R(L, 720, B, 70), blau, 1.1); b.text("„…“", 48, 732, 12, breit: 490) },
    seite("Klassenarbeit · Erwartungshorizont") { b in
      b.titel("Erwartungshorizont", "Klassenarbeit Nr. __  ·  Klasse ____  ·  Name: ______________________", farbe: rot, x: L)
      b.tabelle(L, 98, [46, 277, 46, 52, 102], ["Aufg.", "Die Schülerin / der Schüler …", "AFB", "BE", "Erreicht / Hinweis"], [["1.1", "nennt …", "I"], ["", "", "I"], ["1.2", "erklärt …", "II"], ["", "", "II"], ["1.3", "beurteilt …", "III"], ["", "", "III"], ["2.1", "beschreibt …", "I"], ["", "", "II"], ["2.2", "wertet aus …", "II"], ["", "", "II"], ["2.3", "bewertet …", "III"], ["", "", "III"], ["", "Darstellung und Fachsprache"], ["", "Summe"]], farbe: hRot, summe: true)
      b.text("Richtwert der Anforderungsbereiche: AFB I etwa 25 %, AFB II etwa 50 %, AFB III etwa 25 %", L, 640, 9.5, grau); b.text("Kommentar", L, 664, 12, fett: true); b.zeilen(L, 706, B, 4) },
    seite("Klassenarbeit · Kurztest") { b in
      b.schulkopf("Kurztest: Thema", "Schriftliche Übung  ·  15 Minuten", farbe: rot)
      b.aufgabe(1, "Kreuze an. Es ist immer genau eine Antwort richtig.", 104, farbe: rot, rechts: "__ BE")
      for (i, s) in ["Frage A", "Frage B", "Frage C"].enumerated() { let y = 134 + Double(i) * 48; b.text(s + ": …", 66, y, 11.5); for j in 0..<3 { b.haken(66 + Double(j) * 160, y + 21, "Antwort \(j + 1)") } }
      b.aufgabe(2, "Definiere den Begriff …", 292, farbe: rot, rechts: "__ BE"); b.zeilen(66, 338, 493, 4)
      b.aufgabe(3, "Erkläre …", 450, farbe: rot, rechts: "__ BE"); b.zeilen(66, 496, 493, 8)
      b.kasten(R(L, 710, B, 70), rot, fill: hRot, 1.2); b.text("Erreicht:  ____ von ____ BE          Note: ______          Unterschrift: ____________________", 50, 738, 11.5) },
    seite("Klassenarbeit · Checkliste zum Lernen") { b in
      b.schulkopf("Checkliste: Thema der Arbeit", "Vorbereitung auf die Klassenarbeit am ________", farbe: gruen)
      b.text("Schätze dich ehrlich ein und übe dann gezielt.", L, 98, 11)
      b.tabelle(L, 122, [241, 50, 42, 50, 140], ["Ich kann …", "sicher", "fast", "noch nicht", "Üben mit (Seite, Blatt)"], [["… nennen"], ["… beschreiben"], ["… erklären"], ["… vergleichen"], ["… anwenden"], ["… beurteilen"]] + b.leer(6), farbe: hGruen, gr: 9.5)
      b.text("Mein Lernplan", L, 610, 13, gruen, fett: true); b.tabelle(L, 632, [103, 320, 100], ["Tag", "Was übe ich?", "Erledigt"], b.leer(4), farbe: hGruen) },
  ] }

  static func tafeln() -> [Sheet] { [
    seite("Tafelbild · Leitfrage und drei Schritte") { b in
      b.tafel("Thema der Stunde"); b.sticker("Glühbirne · Idee", 530, 56, 0.72)
      b.notiz(R(36, 126, 523, 150), "1 · Einstieg", 0, "Beobachtung oder Problem …"); b.pfeil(P(297, 282), P(297, 304), tinte, 3)
      b.notiz(R(36, 324, 523, 210), "2 · Erarbeitung", 1, "Wichtige Ergebnisse …"); b.pfeil(P(297, 540), P(297, 562), tinte, 3)
      b.notiz(R(36, 582, 523, 120), "3 · Sicherung", 2, "Antwort auf die Leitfrage …")
      b.kasten(R(36, 726, 523, 78), gelb, fill: hGelb, 2.4, radius: 10); b.text("Merke:", 50, 734, 15, rot, fett: true) },
    seite("Tafelbild · Sechs Felder") { b in
      b.tafel("Thema auf einen Blick"); b.sticker("Lupe", 530, 54, 0.62)
      for i in 0..<6 { b.notiz(R(36 + Double(i % 2) * 269, 126 + Double(i / 2) * 212, 254, 180), "\(i + 1) · Aspekt", i) }
      b.text("Wortspeicher: …", 40, 780, 13, breit: 510) },
    seite("Tafelbild · Mindmap", quer: true) { b in
      b.skizze = true; let c = P(H / 2, W / 2)
      for i in 0..<6 { let (f, h) = farben[i], x = [150.0, 421, 692][i % 3], y = i < 3 ? 95.0 : 500
        b.pfad("M \(c.x + (x - c.x) * 0.22) \(c.y + (i < 3 ? -48 : 48)) Q \((c.x + x) / 2) \((c.y + y) / 2 + (i < 3 ? 26 : -26)) \(x) \(y + (i < 3 ? 40 : -40))", f, 4)
        b.kasten(R(x - 100, y - 40, 200, 80), f, fill: h, 2.4, radius: 24); b.text("Aspekt \(i + 1)", 0, y - 34, 15, f, fett: true, mitte: x) }
      b.kreis(c.x, c.y, 130, tinte, 3.4, fill: hGelb, ry: 54); b.text("Thema", 0, c.y - 19, 27, fett: true, mitte: c.x) },
    seite("Tafelbild · Ablauf in fünf Schritten") { b in
      b.tafel("Ablauf von …", "Schritt für Schritt")
      for i in 0..<5 { let y = 118 + Double(i) * 138, (f, h) = farben[i]; b.kreis(64, y + 52, 26, f, 2.6, fill: f); b.text("\(i + 1)", 0, y + 34, 26, "FFFFFF", fett: true, mitte: 64)
        b.kasten(R(108, y, 451, 108), f, fill: h, 2, radius: 12); b.text("Schritt \(i + 1): …", 124, y + 8, 15, f, fett: true); if i < 4 { b.pfeil(P(64, y + 84), P(64, y + 160), tinte, 3) } } },
    seite("Tafelbild · Vergleich", quer: true) { b in
      b.tafel("… und … im Vergleich"); b.notiz(R(36, 124, 250, 330), "A", 0); b.notiz(R(556, 124, 250, 330), "B", 1); b.notiz(R(306, 154, 230, 270), "Gemeinsam", 2)
      b.pfeil(P(305, 300), P(289, 300), blau, 2.6); b.pfeil(P(537, 300), P(553, 300), rot, 2.6)
      b.kasten(R(36, 478, 770, 84), gelb, fill: hGelb, 2.4, radius: 10); b.text("Fazit:", 52, 486, 16, rot, fett: true) },
    seite("Tafelbild · Kreislauf") { b in
      b.tafel("Kreislauf von …"); let c = P(W / 2, 415), n = 5
      for i in 0..<n { let w = Double(i) * 72 - 90, (f, h) = farben[i], a = w * .pi / 180, x = c.x + 180 * cos(a), y = c.y + 210 * sin(a)
        let v = (w + 25) * .pi / 180, e = (w + 47) * .pi / 180; b.pfeil(P(c.x + 180 * cos(v), c.y + 210 * sin(v)), P(c.x + 180 * cos(e), c.y + 210 * sin(e)), f, 4, bogen: -0.12)
        b.kasten(R(x - 72, y - 40, 144, 80), f, fill: h, 2.3, radius: 14); b.text("Station \(i + 1)", 0, y - 34, 14, f, fett: true, mitte: x) }
      b.kreis(c.x, c.y, 72, tinte, 2.6, fill: hGelb, ry: 46); b.text("Antrieb", 0, c.y - 12, 17, fett: true, mitte: c.x)
      b.kasten(R(36, 706, 523, 96), gelb, fill: hGelb, 2.4, radius: 10); b.text("Merke:", 50, 714, 15, rot, fett: true) },
    seite("Tafelbild · Ursache und Wirkung", quer: true) { b in
      b.tafel("Warum …?", "Ursachen, Ereignis, Folgen")
      for i in 0..<3 { let y = 134 + Double(i) * 142; b.notiz(R(36, y, 220, 104), "Ursache \(i + 1)", 0); b.notiz(R(586, y, 220, 104), "Folge \(i + 1)", 1)
        b.pfeil(P(262, y + 52), P(314, 330 + Double(i - 1) * 36), blau, 3); b.pfeil(P(528, 330 + Double(i - 1) * 36), P(580, y + 52), rot, 3) }
      b.kreis(421, 330, 104, gelb, 3.2, fill: hGelb, ry: 82); b.text("Ereignis", 0, 314, 21, fett: true, mitte: 421) },
    seite("Tafelbild · Zeitstrahl", quer: true) { b in
      b.tafel("Entwicklung von …", "Von … bis …"); b.pfeil(P(36, 336), P(810, 336), tinte, 5)
      for i in 0..<6 { let x = 100 + Double(i) * 122, oben = i % 2 == 0, (f, h) = farben[i]; b.linie(P(x, 336), P(x, oben ? 262 : 410), f, 2.4); b.kreis(x, 336, 9, f, 2.4, fill: "FFFFFF")
        b.kasten(R(x - 64, oben ? 122 : 410, 128, 140), f, fill: h, 2, radius: 10); b.text("Jahr", 0, oben ? 128 : 416, 15, f, fett: true, mitte: x) } },
    seite("Tafelbild · Versuch") { b in
      b.tafel("Versuch: …", "Frage: …"); b.sticker("Erlenmeyerkolben", 530, 60, 0.7)
      b.notiz(R(36, 126, 254, 230), "Aufbau", 0); b.notiz(R(305, 126, 254, 230), "Beobachtung", 1); b.notiz(R(36, 386, 523, 190), "Deutung", 2)
      b.notiz(R(36, 606, 523, 80), "Gleichung", 4); b.kasten(R(36, 712, 523, 90), gelb, fill: hGelb, 2.4, radius: 10); b.text("Ergebnis:", 50, 720, 15, rot, fett: true) },
    seite("Tafelbild · Pro und Contra") { b in
      b.tafel("Sollte man …?", "Unsere Streitfrage"); b.sticker("Waage", 516, 58, 0.62)
      b.notiz(R(36, 126, 254, 440), "Pro", 2); b.notiz(R(305, 126, 254, 440), "Contra", 1)
      for i in 0..<5 { let y = 170 + Double(i) * 80; b.text("+", 48, y - 10, 20, gruen, fett: true); b.text("–", 317, y - 10, 20, rot, fett: true) }
      b.notiz(R(36, 598, 523, 90), "Kriterien", 0); b.notiz(R(36, 716, 523, 88), "Unser Urteil", 4) },
    seite("Tafelbild · Leeres Plakat") { b in
      b.tafel("Überschrift"); b.kasten(R(28, 112, 539, 698), tinte, 2.4, radius: 16); b.sticker("Stern", 536, 52, 0.55); b.sticker("Stift", 486, 56, 0.6) },
  ] }

  static func finanzen() -> [Sheet] { [
    seite("Finanzen · Monatsbudget") { b in
      b.titel("Monatsbudget", "Monat: ______________", farbe: gruen); b.text("Einnahmen", 42, 98, 13, gruen, fett: true)
      let u = b.tabelle(42, 118, [251, 130, 130], ["Quelle", "Geplant", "Tatsächlich"], [["Gehalt"], ["Weitere"], ["Summe"]], farbe: hGruen, summe: true)
      b.text("Ausgaben", 42, u + 14, 13, rot, fett: true)
      let v = b.tabelle(42, u + 34, [181, 110, 110, 110], ["Kategorie", "Geplant", "Tatsächlich", "Differenz"], [["Wohnen"], ["Lebensmittel"], ["Mobilität"], ["Versicherungen"], ["Kinder und Schule"], ["Freizeit"], ["Abos"], ["Rücklagen"], [""], ["Summe"]], farbe: hRot, summe: true)
      b.kasten(R(42, v + 16, 511, 58), blau, fill: hBlau, 1.3); b.text("Einnahmen – Ausgaben =", 56, v + 36, 14, blau, fett: true) },
    seite("Finanzen · Ausgabenliste") { b in
      b.titel("Ausgaben", "Zeitraum: ______________", farbe: rot); b.tabelle(42, 98, [70, 201, 100, 70, 70], ["Datum", "Wofür?", "Kategorie", "Bezahlt mit", "Betrag"], b.leer(18) + [["", "Summe"]], farbe: hRot, gr: 9.5, summe: true) },
    seite("Finanzen · Sparziel") { b in
      b.titel("Sparziel", "Ich spare für: ____________________________", farbe: gelb)
      b.kasten(R(42, 104, 511, 84), gelb, fill: hGelb, 1.4); for (i, s) in ["Zielbetrag", "Bis wann?", "Pro Monat"].enumerated() { b.text(s, 58 + Double(i) * 170, 114, 11, "9A6A00", fett: true); b.linie(P(58 + Double(i) * 170, 168), P(192 + Double(i) * 170, 168), tinte, 1) }
      b.text("Male für jede erreichte Etappe ein Feld aus.", 42, 206, 11)
      for i in 0..<20 { b.kasten(R(42 + Double(i % 10) * 51.8, 228 + Double(i / 10) * 52, 45, 45), gelb, 1.4); b.text("\((i + 1) * 5) %", 0, 244 + Double(i / 10) * 52, 9, grau, mitte: 64.5 + Double(i % 10) * 51.8) }
      b.tabelle(42, 348, [100, 211, 100, 100], ["Datum", "Notiz", "Eingezahlt", "Stand"], b.leer(12), farbe: hGelb) },
    seite("Finanzen · Jahresübersicht", quer: true) { b in
      b.titel("Jahresübersicht", "Jahr: ________", farbe: gruen); b.tabelle(42, 94, [94] + Array(repeating: 48.5, count: 12) + [80], ["", "Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez", "Summe"], [["Einnahmen"], ["Wohnen"], ["Lebensmittel"], ["Mobilität"], ["Versicherung"], ["Freizeit"], ["Reisen"], ["Sonstiges"], ["Gespart"], [""], ["Ergebnis"]], farbe: hGruen, gr: 9.5, summe: true) },
    seite("Finanzen · Verträge und Abos") { b in
      b.titel("Verträge und Abos", "Was läuft, was kostet es und wann kann ich kündigen?", farbe: lila); b.tabelle(42, 98, [156, 70, 75, 110, 100], ["Anbieter / Vertrag", "Betrag", "Rhythmus", "Kündbar bis", "Behalten?"], b.leer(16) + [["Kosten pro Jahr"]], farbe: hLila, summe: true) },
  ] }

  static func projekte() -> [Sheet] { [
    seite("Projekt · Steckbrief") { b in
      b.titel("Projektname", "Beginn: ____________    Ziel-Termin: ____________    Verantwortlich: ____________", farbe: tuerkis)
      func k(_ r: CGRect, _ s: String, _ f: String, _ h: String) { b.kasten(r, f, fill: h, 1.3); b.text(s, r.minX + 12, r.minY + 9, 12, f, fett: true) }
      k(R(42, 104, 511, 90), "Ziel: Woran erkenne ich, dass es fertig ist?", tuerkis, hTuerkis); k(R(42, 208, 249, 130), "Warum?", blau, "FFFFFF"); k(R(304, 208, 249, 130), "Gehört nicht dazu", rot, "FFFFFF")
      b.text("Meilensteine", 42, 354, 13, tuerkis, fett: true); b.tabelle(42, 374, [311, 100, 100], ["Meilenstein", "Termin", "Status"], b.leer(5), farbe: hTuerkis)
      k(R(42, 594, 249, 130), "Material, Geld, Hilfe", gelb, "FFFFFF"); k(R(304, 594, 249, 130), "Risiken und Plan B", lila, "FFFFFF"); k(R(42, 738, 511, 64), "Nächster kleiner Schritt", gruen, hGruen) },
    seite("Projekt · Tracker", quer: true) { b in
      b.titel("Projekttracker", "Stand: ____________", farbe: tuerkis); b.tabelle(42, 94, [180, 90, 75, 75, 80, 72, 186], ["Aufgabe", "Wer?", "Start", "Fällig", "Status", "Fortschritt", "Nächster Schritt / Notiz"], b.leer(12), farbe: hTuerkis)
      b.text("Status: offen  ·  in Arbeit  ·  wartet  ·  fertig", 42, 552, 10, grau) },
    seite("Projekt · Kanban-Tafel", quer: true) { b in
      b.titel("Kanban-Tafel", "Karten mit dem Lasso verschieben", farbe: blau)
      for (i, (s, f, h)) in [("Ideen", lila, hLila), ("Zu erledigen", rot, hRot), ("In Arbeit", gelb, hGelb), ("Fertig", gruen, hGruen)].enumerated() { let x = 42 + Double(i) * 192; b.kasten(R(x, 98, 182, 466), f, fill: "FCFCFD", 1.4); b.kasten(R(x, 98, 182, 30), f, fill: h, 1.4); b.text(s, 0, 105, 13, f, fett: true, mitte: x + 91) }
      for i in 0..<4 { let x = 52 + Double(i) * 192; b.zusammen { b.kasten(R(x, 142, 162, 58), grau, fill: "FFFFFF", 1); b.text("Karte \(i + 1)", x + 10, 150, 11) } } },
    seite("Projekt · Zeitplan", quer: true) { b in
      b.titel("Zeitplan", "Zeitraum: ____________    Balken mit dem Textmarker einzeichnen", farbe: blau); b.tabelle(42, 94, [194] + Array(repeating: 47, count: 12), ["Arbeitspaket"] + (1...12).map { "W \($0)" }, b.leer(12), gr: 9.5) },
    seite("Projekt · Besprechung") { b in
      b.titel("Besprechung", "Datum: ____________    Teilnehmende: ______________________________", farbe: blau)
      b.text("Themen", 42, 100, 13, blau, fett: true); for i in 0..<4 { b.text("\(i + 1).", 42, 124 + Double(i) * 24, 11.5); b.linie(P(60, 138 + Double(i) * 24), P(553, 138 + Double(i) * 24)) }
      b.text("Notizen", 42, 232, 13, blau, fett: true); b.zeilen(42, 274, 511, 9); b.text("Entscheidungen", 42, 486, 13, gruen, fett: true); b.zeilen(42, 528, 511, 3)
      b.text("Aufgaben", 42, 596, 13, rot, fett: true); b.tabelle(42, 618, [311, 100, 100], ["Was?", "Wer?", "Bis wann?"], b.leer(4), farbe: hRot) },
    seite("Projekt · Rückblick") { b in
      b.titel("Rückblick", "Projekt: ______________________    Datum: ____________", farbe: lila)
      for (i, (s, f, h)) in [("Was lief gut?", gruen, hGruen), ("Was lief nicht gut?", rot, hRot), ("Was habe ich gelernt?", blau, hBlau), ("Was mache ich nächstes Mal anders?", lila, hLila)].enumerated() { let y = 104 + Double(i) * 176; b.kasten(R(42, y, 511, 162), f, fill: h, 1.3); b.text(s, 56, y + 10, 13, f, fett: true) } },
    seite("Projekt · Ideensammlung") { b in
      b.titel("Ideensammlung", "Thema: ____________________________", farbe: gelb); b.skizze = true
      for i in 0..<9 { let (f, h) = farben[i % 6]; b.kasten(R(42 + Double(i % 3) * 174, 108 + Double(i / 3) * 190, 162, 172), f, fill: h, 1.8, radius: 10) }
      b.skizze = false; b.text("Beste Idee:", 42, 690, 13, fett: true); b.zeilen(42, 732, 511, 3) },
  ] }

  static func planung() -> [Sheet] {
    let tage = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    return [
    seite("Planung · Tagesplan") { b in
      b.titel("Tagesplan", "Datum: ______________", farbe: blau); b.text("Zeitplan", 42, 100, 13, blau, fett: true)
      for i in 0..<16 { let y = 126 + Double(i) * 41; b.text(String(format: "%02d:00", i + 6), 42, y, 10, grau); b.linie(P(80, y + 8), P(300, y + 8), "CBD3DD") }
      b.kasten(R(320, 104, 233, 130), rot, fill: hRot, 1.3); b.text("Die drei wichtigsten Dinge", 332, 112, 12, rot, fett: true); for i in 0..<3 { b.haken(334, 142 + Double(i) * 28, "") }
      b.text("Aufgaben", 320, 252, 13, blau, fett: true); for i in 0..<10 { b.haken(322, 280 + Double(i) * 27, ""); b.linie(P(342, 294 + Double(i) * 27), P(553, 294 + Double(i) * 27), "CBD3DD") }
      b.kasten(R(320, 570, 233, 210), grau, 1.1); b.text("Notizen", 332, 578, 12, fett: true) },
    seite("Planung · Wochenplan", quer: true) { b in
      b.titel("Wochenplan", "Woche vom ________ bis ________", farbe: blau)
      for (i, s) in (tage + ["Notizen"]).enumerated() { let x = 42 + Double(i % 4) * 192, y = 98 + Double(i / 4) * 236, (f, h) = i == 7 ? (grau, hGrau) : farben[i % 6]; b.kasten(R(x, y, 182, 224), f, 1.2); b.kasten(R(x, y, 182, 26), f, fill: h, 1.2, radius: 6); b.text(s, x + 10, y + 6, 12, f, fett: true); if i < 7 { b.zeilen(x + 10, y + 56, 162, 7) } } },
    seite("Planung · Monatskalender", quer: true) { b in
      b.titel("Monat: ______________", farbe: gruen)
      b.tabelle(42, 78, Array(repeating: 108.2, count: 7), tage, Array(repeating: Array(repeating: "\n\n\n", count: 7), count: 6), farbe: hGruen, gr: 11) },
    seite("Planung · Prioritäten", quer: true) { b in
      b.titel("Prioritäten", "Wichtig oder dringend?", farbe: rot)
      for (i, (s, u, f, h)) in [("Sofort erledigen", "wichtig und dringend", rot, hRot), ("Einplanen", "wichtig, nicht dringend", blau, hBlau), ("Abgeben", "dringend, nicht wichtig", gelb, hGelb), ("Streichen", "weder noch", grau, hGrau)].enumerated() { let x = 42 + Double(i % 2) * 385, y = 98 + Double(i / 2) * 236; b.kasten(R(x, y, 373, 224), f, fill: h, 1.4); b.text(s, x + 14, y + 10, 14, f, fett: true); b.text(u, x + 14, y + 30, 10, grau) } },
    seite("Planung · Gewohnheiten", quer: true) { b in
      b.titel("Gewohnheiten", "Monat: ______________", farbe: gruen); let w = 20.3
      for i in 0..<31 { b.text("\(i + 1)", 0, 98, 8.5, grau, mitte: 172 + w * (Double(i) + 0.5)) }
      b.tabelle(42, 114, [130] + Array(repeating: w, count: 31), ["Gewohnheit"], b.leer(12), farbe: hGruen, gr: 9) },
    seite("Planung · Stundenentwurf") { b in
      b.titel("Stundenentwurf", "Klasse: ______    Fach: ____________    Datum: ____________    Thema: ____________________", farbe: tuerkis)
      b.kasten(R(42, 100, 511, 74), tuerkis, fill: hTuerkis, 1.3); b.text("Lernziel: Die Lernenden können …", 54, 109, 11.5, tuerkis, fett: true)
      b.tabelle(42, 188, [48, 85, 200, 78, 100], ["Zeit", "Phase", "Inhalt und Impulse", "Sozialform", "Material"], [["", "Einstieg"], ["", "Erarbeitung"], [""], ["", "Sicherung"], [""], ["", "Übung"], [""], ["", "Abschluss"], [""]], farbe: hTuerkis)
      b.text("Differenzierung", 42, 546, 12, tuerkis, fett: true); b.zeilen(42, 586, 511, 2); b.text("Hausaufgabe", 42, 624, 12, tuerkis, fett: true); b.zeilen(42, 664, 511, 1)
      b.text("Nach der Stunde: Was ändere ich?", 42, 684, 12, rot, fett: true); b.zeilen(42, 726, 511, 4) },
    seite("Planung · Unterrichtsreihe", quer: true) { b in
      b.titel("Unterrichtsreihe", "Klasse: ______    Fach: ____________    Thema: ______________________", farbe: tuerkis); b.tabelle(42, 94, [36, 70, 170, 200, 142, 140], ["Nr.", "Datum", "Stundenthema", "Kompetenz / Lernziel", "Material", "Notiz"], (1...12).map { ["\($0)"] }, farbe: hTuerkis) },
    seite("Notizen · Cornell-Methode") { b in
      b.titel("Thema", "Datum: ____________    Fach: ____________", farbe: lila); b.linie(P(190, 98), P(190, 660), lila, 1.6); b.linie(P(42, 660), P(553, 660), lila, 1.6)
      b.text("Stichworte und Fragen", 42, 100, 11, lila, fett: true); b.text("Notizen", 202, 100, 11, lila, fett: true); b.zeilen(202, 142, 351, 22); b.text("Zusammenfassung", 42, 668, 11, lila, fett: true); b.zeilen(42, 710, 511, 4) },
    seite("Notizen · Lesenotiz") { b in
      b.titel("Titel des Buchs", "Autorin / Autor: ______________________    Gelesen: ____________", farbe: gelb)
      for (s, y, n) in [("Worum geht es?", 100.0, 4), ("Die drei wichtigsten Gedanken", 228, 6), ("Zitate mit Seitenzahl", 404, 5), ("Was nehme ich mit?", 556, 5)] { b.text(s, 42, y, 13, "9A6A00", fett: true); b.zeilen(42, y + 42, 511, n) }
      b.text("Bewertung:", 42, 740, 13, fett: true); for i in 0..<5 { b.pfad("M 50 6 L 63 36 L 95 39 L 71 60 L 78 92 L 50 75 L 22 92 L 29 60 L 5 39 L 37 36 Z", gelb, 1.4, x: 126 + Double(i) * 34, y: 734, z: 0.29) } },
  ] }
}
