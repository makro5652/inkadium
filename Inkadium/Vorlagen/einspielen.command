#!/bin/bash
# Wartet, bis Inkadium geschlossen ist, und fügt dann Vorlagen und Sticker hinzu (und Lernbilder.inkadium, falls vorhanden).
set -euo pipefail
cd "$(dirname "$0")"
./bauen.command
LIB="${1:-$HOME/Library/Application Support/Tafelwerk}"
offen() { pgrep -f "Inkadium.app/Contents/MacOS/Inkadium" >/dev/null || pgrep -f "lokal.command|swiftc.*Inkadium" >/dev/null; }
echo "Warte, bis Inkadium geschlossen ist …"
ruhe=0
while [ $ruhe -lt 3 ]; do if offen; then ruhe=0; else ruhe=$((ruhe+1)); fi; sleep "${PAUSE:-3}"; done
PROBE="$(mktemp -d)/probe"; trap 'rm -rf "$(dirname "$PROBE")"' EXIT
cp -Rc "$LIB" "$PROBE"
echo "Probelauf:"; ./Einspielen einspielen Lernbilder.inkadium "$PROBE"; python3 felder.py "$LIB" "$PROBE"
SICHER="$HOME/Library/Application Support/Inkadium-Sicherung-vor-Vorlagen-$(date +%Y%m%d-%H%M%S)"
cp -Rc "$LIB" "$SICHER"; echo "Sicherung: $SICHER"
if offen; then echo "Inkadium wurde wieder geöffnet. Nichts geändert, bitte erneut starten."; exit 1; fi
./Einspielen einspielen Lernbilder.inkadium "$LIB"
if pgrep -f "Inkadium.app/Contents/MacOS/Inkadium" >/dev/null; then echo "ACHTUNG: Inkadium wurde währenddessen geöffnet. Bitte schließen und Ergebnis prüfen."; exit 1; fi
echo "Fertig."
