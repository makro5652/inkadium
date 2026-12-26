#!/bin/bash
# Gleiche Schritte wie .github/workflows/mac.yml, aber lokal; danach Installation in /Applications.
# Aufruf: ./Inkadium/lokal.command [--schnell]   (--schnell = nur bauen und installieren)
set -eu
cd "$(dirname "$0")/.."
if test "${1:-}" != --schnell; then
  (cd Inkadium-Server && npm ci --ignore-scripts --omit=optional >/dev/null)
  jobs=()
  for t in check tree course sync backup interface; do
    ./Inkadium/Tests/$t.command ${TMPDIR:-/tmp}/inkadium-ansichten & jobs+=($!)
  done
  failed=0
  for j in "${jobs[@]}"; do wait "$j" || failed=1; done
  test $failed = 0 || { echo "Tests fehlgeschlagen, nichts installiert."; exit 1; }
fi
./Inkadium/build.command
codesign --verify --strict Inkadium.app
osascript -e 'quit app id "de.tafelwerk.editor"' 2>/dev/null || true
rm -rf /Applications/Inkadium.app /Applications/Notizwerk.app
ditto Inkadium.app /Applications/Inkadium.app
open /Applications/Inkadium.app
echo "Inkadium $(defaults read "$PWD/Inkadium.app/Contents/Info.plist" CFBundleShortVersionString) installiert und gestartet"
