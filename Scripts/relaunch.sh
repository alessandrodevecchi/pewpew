#!/bin/sh
# Rebuilds, installs to ~/Applications and restarts Screenshotter.
set -eu
cd "$(dirname "$0")/.."
./Scripts/bundle.sh --install
pkill -x Screenshotter 2>/dev/null || true
sleep 0.5
open "$HOME/Applications/Screenshotter.app"
echo "==> Screenshotter restarted"
