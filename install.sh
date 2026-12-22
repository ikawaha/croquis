#!/bin/sh
# Installs croquis: clones the source into a temporary folder, builds it with
# build.sh, and puts croquis.app in ~/Applications.
#
#   curl -fsSL https://raw.githubusercontent.com/ikawaha/croquis/main/install.sh | sh
#
# CROQUIS_REF picks the branch or tag to build (main by default),
# CROQUIS_REPO the repository to clone it from, and
# CROQUIS_SIGN_IDENTITY is passed on to build.sh.
#
# Everything is in main, which runs on the last line, so a download cut
# short runs nothing.
set -eu

repo="${CROQUIS_REPO:-https://github.com/ikawaha/croquis.git}"
ref="${CROQUIS_REF:-main}"

say() { printf 'croquis: %s\n' "$*"; }
fail() { printf 'croquis: %s\n' "$*" >&2; exit 1; }

main() {
	[ "$(uname -s)" = Darwin ] || fail "croquis runs on macOS only."
	[ "$(uname -m)" = arm64 ] || fail "croquis needs a Mac with Apple silicon."

	major="$(sw_vers -productVersion | cut -d. -f1)"
	[ "$major" -ge 26 ] || fail "croquis needs macOS 26 or later (this Mac has $(sw_vers -productVersion))."

	if ! xcode-select -p >/dev/null 2>&1; then
		fail "the Xcode Command Line Tools are missing. Install them with
  xcode-select --install
and run this again."
	fi
	command -v git >/dev/null 2>&1 || fail "git is missing."
	command -v swift >/dev/null 2>&1 || fail "swift is missing."

	swift_version="$(swift --version 2>/dev/null | sed -n 's/.*Swift version \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p' | head -n 1)"
	set -- $swift_version
	if [ $# -ne 2 ] || [ "$1" -lt 6 ] || { [ "$1" -eq 6 ] && [ "$2" -lt 2 ]; }; then
		fail "croquis needs Swift 6.2 or later. Update the Xcode Command Line Tools in System Settings › General › Software Update."
	fi

	work="$(mktemp -d "${TMPDIR:-/tmp}/croquis-install.XXXXXX")"
	trap 'rm -rf "$work"' EXIT INT TERM

	say "getting the source ($ref)…"
	git clone --quiet --branch "$ref" "$repo" "$work/croquis"

	say "building (this takes a few minutes the first time)…"
	"$work/croquis/build.sh" install

	say "installed in ~/Applications/croquis.app."
	say "the first time you take a picture, allow croquis in System Settings › Privacy & Security › Screen & System Audio Recording."
}

main "$@"
