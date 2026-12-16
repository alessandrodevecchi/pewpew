#!/bin/sh
# Builds Screenshotter.app into build/, signs it and optionally installs it.
#
#   ./Scripts/bundle.sh             build and sign build/Screenshotter.app
#   ./Scripts/bundle.sh --install   also copy it to ~/Applications
#
# Signing: uses the identity in SCREENSHOTTER_SIGN_ID, else "Screenshotter Local" if it
# exists in the keychain (see Scripts/make-signing-cert.sh), else ad-hoc. With ad-hoc
# signing macOS may ask for the Screen Recording permission again after each rebuild.
set -eu

cd "$(dirname "$0")/.."
APP_NAME="Screenshotter"
BUNDLE_ID="dev.screenshotter.app"
VERSION="0.1.0"
APP="build/$APP_NAME.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/$APP_NAME"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Debug symbols go to .build/Screenshotter.dSYM, outside the app, for symbolicating crash
# reports. The app gets a stripped copy; the build output keeps its symbols.
DSYM=".build/$APP_NAME.dSYM"
rm -rf "$DSYM"
dsymutil "$BIN" -o "$DSYM"
strip -o "$APP/Contents/MacOS/$APP_NAME" "$BIN"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSScreenCaptureUsageDescription</key><string>Screenshotter takes screenshots of the area or window you select.</string>
</dict>
</plist>
PLIST

SIGN_ID="${SCREENSHOTTER_SIGN_ID:-}"
if [ -z "$SIGN_ID" ] && security find-identity -p codesigning 2>/dev/null | grep -q "Screenshotter Local"; then
  SIGN_ID="Screenshotter Local"
fi
if [ -n "$SIGN_ID" ]; then
  codesign --force --options runtime --sign "$SIGN_ID" "$APP"
  echo "==> Signed with \"$SIGN_ID\""
else
  codesign --force --sign - "$APP"
  echo "==> Signed ad-hoc"
fi

if [ "${1:-}" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$APP_NAME.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "==> Installed to $HOME/Applications/$APP_NAME.app"
fi
