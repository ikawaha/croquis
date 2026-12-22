#!/bin/sh
# Builds build/croquis.app, for this Mac only.
#
# Signs with the identity in $CROQUIS_SIGN_IDENTITY when it is set, else with
# "hako Local Signing" when the keychain has it (hako's make-cert.sh makes
# it), else ad hoc. An ad hoc signature changes with each build, and macOS
# then asks for the Screen Recording permission again; a fixed identity
# keeps it.
#
#   ./build.sh            build build/croquis.app
#   ./build.sh install    and copy it to ~/Applications
set -eu
unset CDPATH
cd "$(dirname "$0")"

app="build/croquis.app"
swift build -c release --product croquis
bin="$(swift build -c release --show-bin-path)/croquis"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp LICENSE LICENSE-phosphor.txt AppIcon.icns "$app/Contents/Resources/"
cp "$bin" "$app/Contents/MacOS/croquis"
plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD 2>/dev/null || echo 0)" "$app/Contents/Info.plist"

identity="${CROQUIS_SIGN_IDENTITY:-}"
if [ -z "$identity" ] && security find-certificate -c "hako Local Signing" >/dev/null 2>&1; then
	identity="hako Local Signing"
fi
codesign --force --options runtime --sign "${identity:--}" "$app"
echo "$app"

if [ "${1:-}" = install ]; then
	mkdir -p "$HOME/Applications"
	osascript -e 'tell application id "com.github.ikawaha.croquis" to quit' 2>/dev/null || true
	rm -rf "$HOME/Applications/croquis.app"
	cp -R "$app" "$HOME/Applications/"
	echo "$HOME/Applications/croquis.app"
fi
