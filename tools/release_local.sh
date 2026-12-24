#!/usr/bin/env bash
# Builds releases the client understands from exports of the game on this machine, laid out as GitHub serves them,
# and says how much updating from each to the next downloads. With --serve the folder is served on this machine for
# the client to try them.
#
# Usage: tools/release_local.sh OUT VERSION=BUILD [VERSION=BUILD ...] [--serve[=PORT]]
#   BUILD: an exported game: its folder (Windows, Linux or macOS), or the macOS .zip. Oldest version first.
#   What the client shows as new in it: a file beside it with the ending .md, laid out as the message of a tag (the
#   title on the first line, an empty line, Markdown).
# The mods of the catalogue are packed from the game's sources (GAME=path, ../direction-down by default).
# Example, two neighbouring builds:
#   tools/release_local.sh build/site 0.1.0=build/windows-old 0.2.0=build/windows --serve
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tools/lib/common.sh"
need_game
usage="usage: tools/release_local.sh OUT VERSION=BUILD [VERSION=BUILD ...] [--serve[=PORT]]"

serve=
builds=()
out=${1:?$usage}
shift
for arg in "$@"; do
	case "$arg" in
		--serve) serve=28200 ;;
		--serve=*) serve=${arg#*=} ;;
		*=*) builds+=("$arg") ;;
		*) echo "$usage" >&2; exit 2 ;;
	esac
done
[ ${#builds[@]} -gt 0 ] || { echo "$usage" >&2; exit 2; }

mkdir -p "$out"
out=$(cd "$out" && pwd -P)
repo="$out/local/direction-down"

platform_of() { # platform_of <build>
	case "$1" in *.zip) echo macos; return ;; esac
	if compgen -G "$1/*.exe" >/dev/null; then
		echo windows
	elif compgen -G "$1/*.x86_64" >/dev/null || compgen -G "$1/*.arm64" >/dev/null; then
		echo linux
	elif compgen -G "$1/*.app" >/dev/null; then
		echo macos
	else
		echo "release_local: no exported game in $1" >&2
		return 1
	fi
}

if [ ! -f "$game/mods_src/catalogue.json" ]; then
	echo "release_local: $game has no mods_src/catalogue.json: is it on a branch older than its main? (GAME=path)" >&2
	exit 1
fi
[ -d "$game/.godot" ] || "$godot" --headless --path "$game" --import >/dev/null 2>&1
check_scripts
tool() { # tool <script of tools/> <its arguments>
	local script=$1
	shift
	"$godot" --headless --path "$root" --script "res://tools/$script.gd" -- "$@"
}

previous=
for pair in "${builds[@]}"; do
	version=${pair%%=*}
	build=${pair#*=}
	build=$(cd "$(dirname "$build")" && pwd -P)/$(basename "$build")
	platform=$(platform_of "$build")
	words=()
	if [ -s "${build%.zip}.md" ]; then
		sed 1d "${build%.zip}.md" >"$out/.notes.md"
		words=(--title="$(head -n 1 "${build%.zip}.md")" --notes="$out/.notes.md")
	fi
	tool make_release --version="$version" --out="$repo/v$version" --index="$repo/index" "--$platform=$build" \
		${words[@]+"${words[@]}"}
	if [ -n "$previous" ]; then
		tool measure_update --old="$repo/v$previous" --new="$repo/v$version" | grep measure_update
	fi
	previous=$version
done

# The mod catalogue of the example mods, so that the client's mod page has something to show.
packs="$out/.packs"
mkdir -p "$packs"
for mod in "$game"/mods_src/*/; do
	"$godot" --headless --path "$game" --script res://tools/pack_mod.gd -- "${mod%/}" "$packs" >/dev/null
done
tool make_catalogue --packs="$packs" --out="$repo/index" --meta="$game/mods_src/catalogue.json" | grep make_catalogue

if [ -n "$serve" ]; then
	echo "Serving $out on port $serve (Ctrl+C stops). Try it with:"
	echo "  $godot --path $root -- --github-web=http://127.0.0.1:$serve --github-api=http://127.0.0.1:$serve --repo=local/direction-down --data-dir=$out/client-data"
	exec python3 "$root/tests/mock_github.py" "$out" "$serve"
fi
