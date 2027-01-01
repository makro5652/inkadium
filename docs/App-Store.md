# Inkadium im App Store

Stand 1.9.2, geprüft gegen die App Review Guidelines vom 16.10.2026. iPad und Mac sind zwei Einträge in App Store Connect, weil sie verschiedene Kennungen haben (`de.tafelwerk.notizwerk.ipad`, `de.tafelwerk.editor`).

## Vor dem Einreichen zu erledigen

- [ ] Bezahlte Mitgliedschaft im Apple Developer Program. Mit einer kostenlosen Apple-ID geht weder TestFlight noch App Store.
- [ ] Impressum, Datenschutz und AGB unter `/verwaltung` › Rechtstexte ausfüllen. Solange Lücken in eckigen Klammern stehen, zeigt der Server die Seite nicht, und die App würde abgelehnt (5.1.1). Die Texte rechtlich prüfen lassen.
- [ ] Server ab 1.9.2 ausrollen. Ältere kennen die Meldung von Inhalten nicht, und „Konto verwalten“ zeigt dort Tarife.
- [ ] E-Mail-Versand einrichten und beim Betreiberkonto eine E-Mail-Adresse als Anmeldename, sonst stehen Meldungen nur im Protokoll der Verwaltung.
- [ ] Testkonten für die Prüfung: eine Lehrkraft und eine Lernende in einem Beispielkurs ohne echte Daten (2.1).
- [ ] Entscheiden, wie verkauft wird, bevor Bezahlung eingeschaltet wird (siehe „Bezahlung“).
- [ ] Vor dem Einschalten der Registrierung für Einrichtungen: Wer selbst eine Einrichtung anlegt, kann ihr Konto bisher nicht selbst löschen (5.1.1(v)).
- [ ] Markenrecherche zum Namen Inkadium. Die Designs „Aqua Modern“ und „Aqua Klassik“ tragen den Namen einer früheren Apple-Oberfläche, ein anderer Name wäre sicherer (5.2.5).
- [ ] Erklärung zum Händlerstatus nach dem Digital Services Act in App Store Connect.

## Was die Regeln verlangen und wo es steht

| Regel | Umsetzung |
|---|---|
| 5.1.1(i) Datenschutz | Links im Anmeldefenster und im Konto, auch ohne Konto erreichbar |
| 5.1.1(v) Nutzung ohne Konto | beim ersten Start „Später“, danach sofort schreiben. Anmelden ist freiwillig |
| 5.1.1(v) Konto löschen | Kurse › Konto › „Konto löschen …“, sofort, mit Passwort. Schulkonten löscht die Einrichtung |
| 1.2 Inhalte anderer | Fähnchen in der Kurszeile meldet an Einrichtung und Betreiber. Konten lassen sich sperren, Lernende aus Kursen entfernen. Kurse sind geschlossene Gruppen, Inhalte sieht die Klasse erst, wenn eine Lehrkraft sie freigibt |
| 1.2 Gäste | Wer mit Code oder Passwort liest, meldet im Browser über „Melden“ |
| 1.6 Konten auf einem Gerät | „Alle Hefte abgleichen“ lässt Hefte anderer Konten dort. Übernehmen geht nur einzeln und mit Rückfrage. Abmelden beendet den Gerätezugang auch auf dem Server |
| 5.1.2(i) YouTube | Der Player lädt erst nach „Video laden“, vorher geht nichts an Google |
| 2.4.5 Mac | Ziel `InkadiumMac` mit Sandbox. Kein eigener Updater, kein Anmeldeobjekt |
| 2.5.4 Hintergrund | nur `fetch` für den Abgleich |
| 2.5.14 Aufnahme | nur nach Tippen auf „Aufnahme“, die laufende Aufnahme ist in jeder Leiste sichtbar |
| 3.1.1 Kauf | In der App gibt es keine Preise und keinen Kaufhinweis. `/konto?app` blendet Tarife aus |
| 4.8 Anmeldung | eigenes Konto, keine fremden Anbieter |
| Datenschutzmanifest | `Inkadium/PrivacyInfo.xcprivacy` |
| Verschlüsselung | nur HTTPS und Prüfsummen, `ITSAppUsesNonExemptEncryption` ist aus |

## Apples Designrichtlinien

Geprüft mit der Codex CLI gegen die Human Interface Guidelines. Umgesetzt: VoiceOver liest Texte, Bilder, Links und Aufnahmen auf der Zeichenfläche einzeln, Farbknöpfe haben Namen und Auswahl, Leisten wachsen mit der Textgröße, Trefferflächen von 44 Punkt auf dem iPad, das Archiv passt in schmale Fenster, Neuinstallationen folgen Hell und Dunkel des Systems, „Bewegung reduzieren“ und „Transparenz reduzieren“ wirken, das Doppeltippen des Apple Pencil folgt den iPad-Einstellungen, die Hilfe steht im Hilfemenü.

Offen: Handschrift wird für VoiceOver nur gezählt, nicht vorgelesen.

## Bezahlung

Zurzeit sind Registrierung und Bezahlung auf inkadium.de ausgeschaltet. So ist die App ein kostenloses Begleitprogramm (3.1.3(f)). Werden Tarife an Privatleute verkauft und in der App genutzt, verlangt 3.1.3(b), dieselben Tarife dort auch als In-App-Kauf anzubieten. Verträge direkt mit Schulen sind davon ausgenommen (3.1.3(c)).

## Angaben in App Store Connect

- Kategorie: Produktivität, zweite Kategorie Bildung. Nicht die Kategorie „Kinder“.
- Datenschutz: kein Tracking. Mit der Person verknüpft und nur für die Funktion der App: Name, E-Mail-Adresse, Nutzer-ID, Fotos oder Videos, Audiodaten, andere Nutzerinhalte, Produktinteraktion (Lesestatus von Kursseiten, letzte Nutzung eines Geräts). Nur bei Anmeldung.
- Altersfreigabe: Fragen wahrheitsgemäß beantworten. Nutzerinhalte: ja, in geschlossenen Kursen. Zugriff auf YouTube über eingefügte Links. Kein offener Browser, keine Werbung, kein Chat.
- Datenschutz-URL `https://inkadium.de/datenschutz`, Support-URL `https://inkadium.de/impressum`.
- Bildschirmfotos ohne echte Namen, ohne Android oder Windows.

Hinweis an die Prüfung (Englisch):

> Inkadium is a note-taking app for teachers and students. Every drawing and writing tool works without an account: tap "Später" on first launch to skip personalization and start writing. Signing in is optional, under "Kurse". An account only adds sync and closed class courses. Demo accounts: [teacher], [student]. Account deletion: Kurse > Konto > "Konto löschen …" (private accounts; school accounts are managed by the school). Reporting content: flag button in the bar above a course page. Nothing is sold in the app. The microphone is used only after tapping "Aufnahme". The user interface is in German.

## Bauen und hochladen

```bash
cd Inkadium/iPad
INKADIUM_TEAM=DEINE_TEAM_ID xcodegen generate
open InkadiumPad.xcodeproj
```

In Xcode Schema `InkadiumPad` oder `InkadiumMac` wählen, Product › Archive, dann Distribute App › App Store Connect.

**Mac-Bibliothek:** Beim ersten Start verschiebt macOS `~/Library/Application Support/Tafelwerk` in den Container der App. Die selbst gebaute Fassung aus `build.command` findet sie danach nicht mehr. Deshalb vorher sichern und danach nur noch die Fassung aus dem App Store benutzen. Wer einen eigenen Speicherordner gewählt hat, erstellt vorher eine Sicherung und lädt sie in der neuen Fassung.
