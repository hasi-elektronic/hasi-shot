#!/bin/bash
# Importiert das von developer.apple.com heruntergeladene Developer-ID-Zertifikat (.cer),
# verknüpft es mit dem lokalen Private Key aus ~/.hasishot-signing, exportiert ein .p12
# und legt MAC_CERT_P12 / MAC_CERT_PASSWORD als Secrets im Environment release-signing an.
# Aufruf: scripts/import-devid-cert.sh ~/Downloads/developerID_application.cer
set -euo pipefail
CER="${1:?Pfad zur .cer-Datei fehlt}"
DIR="$HOME/.hasishot-signing"
KEY="$DIR/devid.key"
[ -f "$KEY" ] || { echo "Private Key $KEY fehlt (CSR wurde auf einem anderen Mac erzeugt?)"; exit 1; }
openssl x509 -inform DER -in "$CER" -out "$DIR/devid.pem" 2>/dev/null || cp "$CER" "$DIR/devid.pem"
openssl x509 -in "$DIR/devid.pem" -noout -subject | grep -q "Developer ID Application" || { echo "Das ist kein Developer-ID-Application-Zertifikat"; exit 1; }
PASS="$(openssl rand -hex 16)"
# OpenSSL 3 erzeugt standardmäßig ein PKCS12-Format, das macOS nicht importieren kann → -legacy (LibreSSL kennt das Flag nicht).
openssl pkcs12 -export -legacy -inkey "$KEY" -in "$DIR/devid.pem" -out "$DIR/devid.p12" -passout "pass:$PASS" -name "Developer ID Application" 2>/dev/null \
  || openssl pkcs12 -export -inkey "$KEY" -in "$DIR/devid.pem" -out "$DIR/devid.p12" -passout "pass:$PASS" -name "Developer ID Application"
security import "$DIR/devid.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$PASS" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
echo "Im Schlüsselbund:"
security find-identity -v -p codesigning | grep "Developer ID Application" || { echo "Identität nicht gefunden – fehlt das Apple-Intermediate-Zertifikat?"; exit 1; }
base64 -i "$DIR/devid.p12" | gh secret set MAC_CERT_P12 --repo hasi-elektronic/hasi-shot --env release-signing
printf '%s' "$PASS" | gh secret set MAC_CERT_PASSWORD --repo hasi-elektronic/hasi-shot --env release-signing
echo "$PASS" > "$DIR/devid.p12.password"
chmod 600 "$DIR"/*
echo "GitHub-Secrets gesetzt. Jetzt: scripts/build-app.sh --install && scripts/make-dmg.sh ~/Library/Caches/hasishot-build/HasiShot.app --notarize"
