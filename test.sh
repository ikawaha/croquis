#!/bin/sh
# Runs the tests. With the Command Line Tools, swift test does not always
# find the plugin of the macros of Swift Testing (@Test): give its directory.
set -eu
unset CDPATH
cd "$(dirname "$0")"
plugins="$(dirname "$(xcrun --find swift)")/../lib/swift/host/plugins/testing"
exec swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
