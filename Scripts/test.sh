#!/bin/sh
# Runs the unit tests. With only the Command Line Tools installed, the Swift Testing macro
# plugin lives in a subfolder the compiler does not search, so pass its path explicitly.
set -eu
dev="$(xcode-select -p)"
plugins="$dev/usr/lib/swift/host/plugins/testing"
if [ -d "$plugins" ]; then
  exec swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
fi
exec swift test "$@"
