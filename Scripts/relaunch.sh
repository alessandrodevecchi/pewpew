#!/bin/sh
# Rebuilds, installs to ~/Applications and restarts PewPew.
set -eu
cd "$(dirname "$0")/.."
./Scripts/bundle.sh --install
pkill -x PewPew 2>/dev/null || true
pkill -x Screenshotter 2>/dev/null || true
sleep 0.5
open "$HOME/Applications/PewPew.app"
echo "==> PewPew restarted"
