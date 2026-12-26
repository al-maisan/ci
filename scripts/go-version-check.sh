#!/usr/bin/env bash
# Fails when Go has a newer patch release of the pinned minor than the pinned
# version, so the release toolchain gets bumped. The pin is .go-version
# (MAJOR.MINOR.PATCH) or, when GO_VERSION_FILE names a go.mod, its toolchain
# line. Relative paths are relative to the current directory.
# Tests: GO_VERSION_FILE=<file>, GO_DL_JSON=<go.dev/dl/?mode=json file>.
set -euo pipefail

die() {
	echo "go-version-check: $*" >&2
	exit 1
}

file=${GO_VERSION_FILE:-.go-version}
if [[ $(basename "$file") == go.mod ]]; then
	pin="the toolchain line in go.mod"
	have=$(sed -n 's/^toolchain go\([^ ]*\) *$/\1/p' "$file") || die "cannot read $file"
	[[ -n $have ]] || die "go.mod has no toolchain line"
else
	pin=.go-version
	have=$(<"$file") || die "cannot read $file"
fi
[[ $have =~ ^([0-9]+\.[0-9]+)\.[0-9]+$ ]] || die "$pin '$have' is not MAJOR.MINOR.PATCH"
minor=${BASH_REMATCH[1]}
if [[ -n ${GO_DL_JSON:-} ]]; then
	json=$(<"$GO_DL_JSON")
else
	json=$(curl -fsSL --max-time 30 'https://go.dev/dl/?mode=json') || die "cannot read the Go release list"
fi
grep -qE '"version": *"go[0-9]' <<<"$json" || die "no Go versions in the release list (format changed?)"
latest=$(grep -oE "\"version\": *\"go${minor//./\\.}\.[0-9]+\"" <<<"$json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sort -V | tail -1) || true
[[ -n $latest ]] || die "go$minor is no longer supported: move $pin to a supported Go"
[[ $(printf '%s\n' "$have" "$latest" | sort -V | tail -1) == "$have" ]] || die "go$latest is out: bump $pin (go$have)"
echo "go-version-check: go$have is the latest go$minor"
