#!/usr/bin/env bash
# CI only (Linux x86_64): downloads the pinned Godot from its official GitHub release into $1, checking it
# against the release's SHA512-SUMS.txt. With `templates` as $2 it also installs the export templates
# (over 1 GB). Files already in $1 (a CI cache) are not downloaded again. Puts `GODOT=` into $GITHUB_ENV.
set -euo pipefail
dir=${1:?usage: setup_godot.sh <dir> [templates]}
version=${GODOT_VERSION:?set GODOT_VERSION, e.g. 4.8-stable}
base="https://github.com/godotengine/godot/releases/download/$version"
editor="Godot_v${version}_linux.x86_64"
templates="Godot_v${version}_export_templates.tpz"
mkdir -p "$dir"

fetch() { # fetch <release file>: downloads it into $dir and verifies it
	[ -f "$dir/$1" ] && return
	curl -fsSL --retry 3 -o "$dir/SHA512-SUMS.txt" "$base/SHA512-SUMS.txt"
	curl -fsSL --retry 3 -o "$dir/$1.part" "$base/$1"
	local want got
	want=$(awk -v f="$1" '$2 == f || $2 == "*" f { print $1 }' "$dir/SHA512-SUMS.txt")
	got=$(sha512sum "$dir/$1.part" | awk '{ print $1 }')
	[ -n "$want" ] && [ "$want" = "$got" ] || { echo "checksum mismatch for $1" >&2; exit 1; }
	mv "$dir/$1.part" "$dir/$1"
}

fetch "$editor.zip"
unzip -oq "$dir/$editor.zip" -d "$dir/bin"
chmod +x "$dir/bin/$editor"
if [ -n "${GITHUB_ENV:-}" ]; then
	echo "GODOT=$dir/bin/$editor" >>"$GITHUB_ENV"
fi

if [ "${2:-}" = templates ]; then
	fetch "$templates"
	rm -rf "$dir/unpacked"
	unzip -oq "$dir/$templates" -d "$dir/unpacked"
	# The folder is named after the version the templates report, e.g. 4.8.stable.
	target="$HOME/.local/share/godot/export_templates/$(tr -d '[:space:]' <"$dir/unpacked/templates/version.txt")"
	mkdir -p "$(dirname "$target")"
	rm -rf "$target"
	mv "$dir/unpacked/templates" "$target"
fi
