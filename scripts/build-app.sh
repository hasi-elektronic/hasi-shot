#!/bin/bash
# Baut HasiShot.app. Mit --install: nach /Applications kopieren und starten.
set -euo pipefail
cd "$(dirname "$0")/.."
SCRATCH="$HOME/Library/Caches/hasishot-build"
swift build -c release --scratch-path "$SCRATCH"
APP="$SCRATCH/HasiShot.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$SCRATCH/release/HasiShot" "$APP/Contents/MacOS/HasiShot"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Stabile Signatur: Apple-Development-Zertifikat, wenn vorhanden. Ad-hoc-Signaturen ändern sich bei jedem Build,
# dann verliert macOS die Bildschirmaufnahme-Berechtigung und fragt erneut.
# Reihenfolge: Developer ID (verteilbar, notarisierbar) vor Apple Development (nur lokal).
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
IDENTITY="$(echo "$IDENTITIES" | grep -oE '"Developer ID Application: [^"]+"' | head -1 | tr -d '"' || true)"
[ -n "$IDENTITY" ] || IDENTITY="$(echo "$IDENTITIES" | grep -oE '"Apple Development: [^"]+"' | head -1 | tr -d '"' || true)"
if [ -n "$IDENTITY" ]; then
  # Sicherer Zeitstempel nur für Notarisierung nötig (CI). Lokal hängt Apples Timestamp-Server gelegentlich minutenlang.
  TIMESTAMP="${CODESIGN_TIMESTAMP:-${CI:+--timestamp}}"
  codesign --force --sign "$IDENTITY" --identifier com.hasielektronic.hasishot --options runtime ${TIMESTAMP:---timestamp=none} "$APP"
  echo "Signiert mit: $IDENTITY"
else
  codesign --force --sign - --identifier com.hasielektronic.hasishot "$APP"
  echo "Signiert ad-hoc (kein Zertifikat gefunden)"
fi
echo "Gebaut: $APP"
if [ "${1:-}" = "--install" ]; then
  pkill -x HasiShot 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x HasiShot >/dev/null || break; sleep 0.3; done
  pkill -9 -x HasiShot 2>/dev/null || true
  rm -rf /Applications/HasiShot.app
  cp -R "$APP" /Applications/HasiShot.app
  open /Applications/HasiShot.app
  echo "Installiert und gestartet: /Applications/HasiShot.app"
fi
