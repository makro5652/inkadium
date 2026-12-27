# Inkadium für Android

Die App öffnet die Web-App des Kursservers als eigenständige App (Trusted Web Activity). Funktionen und Aussehen kommen vom Server. Eine neue APK ist nur nötig, wenn sich die Hülle selbst ändert.

## Installieren

1. Voraussetzungen: Android 8 oder neuer und ein aktuelles Chrome. Hefte sind nur sichtbar, wenn für sie der Abgleich eingeschaltet ist.
2. Die Datei [Inkadium-Android-1.0.0.apk](Ausgabe/Inkadium-Android-1.0.0.apk) auf dem Handy laden und öffnen. Android fragt einmalig, ob der Browser Apps installieren darf.
3. Anmelden und **Angemeldet bleiben** aktiviert lassen. Nur dann startet die App auch ohne Verbindung.

**Server:** Voreingestellt ist https://inkadium.de. Für einen eigenen Server lange auf das App-Symbol drücken und **Server wählen** öffnen. Der Server braucht den Stand mit `/app/manifest.webmanifest`. Bei älteren Servern erscheint oben die Adresszeile des Browsers, und Offline-Start sowie Handyansicht fehlen.

## Ohne Verbindung

Schreiben, Fotos und Löschen werden auf dem Gerät gesichert und später abgeglichen. Bilder und PDF, die auf diesem Gerät noch nie geöffnet waren, fehlen bis zur nächsten Verbindung. Kursaufgaben brauchen eine Verbindung.

Wer sich abmeldet, entfernt die abgeglichenen Hefte von diesem Gerät. Ein verlorenes Gerät lässt sich mit einem neuen Passwort aussperren. Seine lokale Kopie schützt dann nur noch die Bildschirmsperre.

## Bauen

Nötig sind JDK 17 oder neuer und das Android-SDK (`ANDROID_HOME`).

```bash
export INKADIUM_KEYSTORE=/pfad/inkadium-android.jks
read -rs INKADIUM_KEYSTORE_PASSWORD && export INKADIUM_KEYSTORE_PASSWORD
./gradlew lintRelease assembleRelease
```

Das Ergebnis liegt unter `app/build/outputs/apk/release` und kommt mit neuer Versionsnummer und Prüfsumme nach `Ausgabe`. Vor jeder neuen Ausgabe `versionCode` und `versionName` in `app/build.gradle` erhöhen.

**Schlüssel:** Er gehört nicht ins Repository. Ohne ihn lässt sich eine installierte App nicht aktualisieren, nur entfernen und neu installieren. Sein Fingerabdruck steht in `Inkadium-Server/public/assetlinks.json`. Bei Veröffentlichung im Play Store signiert Google neu, dann muss dort zusätzlich der Fingerabdruck aus der Play Console stehen.
