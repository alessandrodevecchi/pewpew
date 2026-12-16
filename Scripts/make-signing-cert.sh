#!/usr/bin/env bash
# make-signing-cert.sh: creates a LOCAL self-signed code signing certificate (no Apple
# account) and imports it into the login keychain, so Scripts/bundle.sh signs with a stable
# identity. With a stable signature the Screen Recording permission survives rebuilds.
# Adapted from TalkieTalkie.
#
# Usage: ./Scripts/make-signing-cert.sh
# Idempotent: exits if the identity already exists.
# One step asks for the login keychain password (system prompt).
set -euo pipefail

CN="Screenshotter Local"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning 2>/dev/null | grep -q "$CN"; then
  echo "Identity \"$CN\" already exists. Nothing to do."
  exit 0
fi

# macOS LibreSSL writes PKCS#12 files that the Keychain can import. OpenSSL 3 and later
# (for example from Homebrew) default to AES and PBKDF2, which `security import` rejects
# with "MAC verification failed".
OPENSSL=/usr/bin/openssl

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> Generating a self-signed code signing certificate"
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -subj "/CN=$CN" \
  -addext "basicConstraints=critical,CA:FALSE" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" >/dev/null 2>&1

"$OPENSSL" pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/cert.p12" -name "$CN" -passout pass:screenshotter >/dev/null 2>&1

echo "==> Importing into the login keychain (codesign may use it)"
security import "$TMP/cert.p12" -k "$KEYCHAIN" -P screenshotter -T /usr/bin/codesign >/dev/null

echo "==> Allowing codesign to use the key (enter the keychain password if asked)"
security set-key-partition-list -S apple-tool:,apple: -s -l "$CN" "$KEYCHAIN" >/dev/null 2>&1 || {
  echo "   (partition list not set: codesign may ask for key access the first time)"
}

echo "==> Done. Available identities:"
security find-identity -p codesigning | grep "$CN" || echo "   (identity $CN not found)"
echo ""
echo "Now rebuild with ./Scripts/relaunch.sh (it uses this identity)."
