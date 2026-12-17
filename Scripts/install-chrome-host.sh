#!/bin/sh
# Registers PewPew as the Chrome native messaging host of the PewPew extension
# (Extensions/Chrome). Run once after installing the app with relaunch.sh.
set -eu
APP_BIN="${PEWPEW_BIN:-$HOME/Applications/PewPew.app/Contents/MacOS/PewPew}"
# Fixed by the "key" in Extensions/Chrome/manifest.json.
EXTENSION_ID="peaknebimgomegojdlhkngbdcpmahjle"
DIR="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"

[ -x "$APP_BIN" ] || { echo "PewPew not found at $APP_BIN" >&2; exit 1; }
mkdir -p "$DIR"
cat > "$DIR/dev.pewpew.app.json" <<JSON
{
  "name": "dev.pewpew.app",
  "description": "PewPew screenshots",
  "path": "$APP_BIN",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://$EXTENSION_ID/"]
}
JSON
echo "==> Chrome host registered: $DIR/dev.pewpew.app.json"
