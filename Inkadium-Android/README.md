# Inkadium für Android

Eigenständige App in Kotlin mit eigenem Editor und lokaler Datenbank. Sie braucht weder Browser noch Webversion. Hefte liegen auf dem Gerät und werden auf Wunsch über den Kursserver mit Mac und iPad abgeglichen, über dieselben Aufrufe wie die iPad-App. Der Server muss dafür nicht aktualisiert werden.

## Installieren

1. Auf dem Handy mit Android 9 oder neuer [Inkadium-Android-2.4.0.apk](Ausgabe/Inkadium-Android-2.4.0.apk) laden und öffnen. Android fragt einmalig, ob der Browser Apps installieren darf.
2. Die Version 1 (Hülle um die Webversion) wird dabei ersetzt.
3. Für den Abgleich oben rechts **Konto** öffnen und anmelden. Voreingestellt ist https://inkadium.de. Es erscheinen alle Hefte, für die am Mac oder iPad **Abgleichen** eingeschaltet ist.

## Umfang

- Hefte, Ordner, Abschnitte, Seiten und Unterseiten, Favoriten, Suche, Archiv für 30 Tage
- Füller, Kugelschreiber, Bleistift, Pinsel, Filzstift, Textmarker mit Stiftdruck, Radierer für Teile oder ganze Striche, Formen
- Formen auch durch Stillhalten am Ende eines Strichs
- Auswählen, verschieben, drehen, skalieren, strecken, stauchen, spiegeln, färben, anordnen, sperren; Bilder zuschneiden
- Text mit Formatierung, Formeln, Tabellen, Fotos, Bilder, PDF, Dateien, Links, Tonaufnahmen
- Lernkarten je Heft, auch viele auf einmal aus einer Liste, Vorlagen und Versionen (beide nur auf diesem Gerät)
- Präsentationsmodus mit Laserpointer, ohne private Objekte
- Kurse: Lernende bearbeiten Aufgaben, geben ab und ziehen zurück. Lehrkräfte verteilen Seiten mit Frist, korrigieren und geben mit Rückmeldung zurück.
- Kopieren und ausschneiden zwischen Seiten, Texte und Bilder aus der Zwischenablage
- Bilder, PDF und Texte aus anderen Apps über **Teilen** in ein Heft übernehmen
- Stift, Farbe, Strichstärke und Listenposition bleiben erhalten, zuletzt geöffnete Seiten stehen auf der Startseite
- Teilen als PDF oder Bild

Mit einem Stift schreibt nur noch der Stift, Finger verschieben das Blatt. Das hintere Ende oder die Taste des Stifts radiert.

**Nur am Mac, am iPad oder im Browser:** Kurse und Klassen anlegen, Gruppen, Seiten der Inhaltsbibliothek ändern, Codes. Kurse brauchen eine Verbindung. Ungesendete Arbeit bleibt auf dem Gerät, bis sie gesendet ist. Strecken und stauchen lässt sich jeweils ein Objekt. Angaben, die diese App nicht kennt, bleiben beim Bearbeiten im Heft erhalten.

## Datenschutz

Das Passwort wird nicht gespeichert, nur ein Zugang für dieses Gerät, verschlüsselt mit einem Schlüssel des Geräts. Ein verlorenes Gerät sperrt ein neues Passwort aus. Seine lokalen Hefte schützt dann die Bildschirmsperre.

## Bauen und testen

Nötig sind JDK 17 oder neuer und das Android-SDK (`ANDROID_HOME`).

```bash
./gradlew testDebugUnitTest
export INKADIUM_KEYSTORE=/pfad/inkadium-android.jks
read -rs INKADIUM_KEYSTORE_PASSWORD && export INKADIUM_KEYSTORE_PASSWORD
./gradlew lintRelease assembleRelease
```

Der Abgleichtest läuft nur mit `INKADIUM_TEST=http://127.0.0.1:PORT`, einem leeren lokalen Kursserver mit dem Konto `admin` und dem Passwort `nur-ein-test-1!`. Vor jeder neuen Ausgabe `versionCode` und `versionName` in `app/build.gradle` erhöhen.

**Schlüssel:** Er gehört nicht ins Repository. Ohne ihn lässt sich eine installierte App nicht aktualisieren.
