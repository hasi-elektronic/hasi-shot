#!/bin/bash
# Erzeugt dist/HasiShot-<version>.dmg aus einer fertigen HasiShot.app.
# Aufruf: scripts/make-dmg.sh <pfad/zu/HasiShot.app> [--notarize]
# Notarisierung braucht: ASC_KEY_PATH (.p8), ASC_KEY_ID, ASC_ISSUER_ID als Umgebungsvariablen.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${1:?Pfad zu HasiShot.app fehlt}"
NOTARIZE="${2:-}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
STAGE="$(mktemp -d)"
mkdir -p dist
DMG="dist/HasiShot-${VERSION}.dmg"
rm -f "$DMG"
cp -R "$APP" "$STAGE/HasiShot.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "HasiShot ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -oE '"Developer ID Application: [^"]+"' | head -1 | tr -d '"' || true)"
if [ -n "$IDENTITY" ]; then
  codesign --force --sign "$IDENTITY" ${CI:+--timestamp} "$DMG"
  echo "DMG signiert: $IDENTITY"
else
  echo "Kein Developer-ID-Zertifikat: DMG unsigniert"
fi

if [ "$NOTARIZE" = "--notarize" ]; then
  : "${ASC_KEY_PATH:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
  xcrun notarytool submit "$DMG" --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" --wait
  xcrun stapler staple "$DMG"
  echo "Notarisiert und gestapelt."
fi
echo "Fertig: $DMG"
