#!/usr/bin/env bash
# A try-out of the client with no GitHub: exports of the game become releases served on this machine, and the client's
# window opens against them. Install the older version, update to the newer one, switch between them, install a mod,
# press Play. Ctrl+C stops everything.
#
# The client and the game it starts get a home folder of their own (.home beside the exports), so nothing of them
# touches your settings, profile or saves. It is kept from run to run, and started afresh when the builds change.
#
# Usage: tools/try.sh [VERSION=BUILD ...] [--fresh] [--prepare|--check]
#   With no VERSION=BUILD every export in build/try of the game's sources is taken, named by its version: 0.1.0.zip and
#   0.2.0.zip (macOS), or folders 0.1.0/ and 0.2.0/ (Windows, Linux); 0.2.0.md is what the client shows as new in
#   0.2.0. See README.md.
#   --fresh     forget what was installed in an earlier try
#   --prepare   only make the releases and say what an update downloads
#   --check     no window: install, update, add a mod and start the game headless, then say whether all worked
# PORT (28200) is where they are served; TRY_DIR another folder than build/try; GAME where the game's sources are
# (../direction-down).
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tools/lib/common.sh"
need_game
try=${TRY_DIR:-$game/build/try}
port=${PORT:-28200}
usage="usage: tools/try.sh [VERSION=BUILD ...] [--fresh] [--prepare|--check]"

mode=window
fresh=
builds=()
for arg in "$@"; do
	case "$arg" in
		--fresh) fresh=1 ;;
		--prepare) mode=prepare ;;
		--check) mode=check ;;
		*=*) builds+=("$arg") ;;
		*) echo "$usage" >&2; exit 2 ;;
	esac
done

if [ ${#builds[@]} -eq 0 ] && [ -d "$try" ]; then
	while IFS= read -r name; do
		version=${name%.zip}
		if [[ "$version" =~ ^[0-9]+(\.[0-9]+)*(-[0-9A-Za-z.]+)?$ ]]; then
			builds+=("$version=$try/$name")
		else
			echo "try: $try/$name is not named by a version, left out" >&2
		fi
	done < <(ls "$try" | grep -v '\.md$' | sort -V)
fi
if [ ${#builds[@]} -eq 0 ]; then
	echo "try: no exported game in $try" >&2
	echo "Put exports there, named by version: 0.1.0.zip and 0.2.0.zip (macOS), or folders 0.1.0/ and 0.2.0/." >&2
	echo "An export: godot --headless --path $game --export-release \"macOS\" $try/0.2.0.zip" >&2
	exit 1
fi
[ ${#builds[@]} -ge 2 ] || echo "try: only one version, so there is nothing to update to" >&2

mkdir -p "$try"
try=$(cd "$try" && pwd -P)
site="$try/.site"
home="$try/.home"
[ "$mode" = check ] && home="$try/.check"

server=
window=
cleanup() {
	[ -n "$window" ] && kill_tree "$window"
	[ -n "$server" ] && kill_tree "$server"
	window=
	server=
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# Releases are made anew each time: a build may have been replaced under the same name.
rm -rf "$site"
echo "try: making releases of ${#builds[@]} build(s)..."
GAME="$game" "$root/tools/release_local.sh" "$site" "${builds[@]}" --serve="$port" >"$try/.serve.log" 2>&1 &
server=$!
until grep -q "mock GitHub on" "$try/.serve.log"; do
	if ! kill -0 "$server" 2>/dev/null; then
		tail -n 20 "$try/.serve.log" >&2
		echo "try: could not serve the releases (is port $port taken? set PORT)" >&2
		server=
		exit 1
	fi
	sleep 0.3
done
grep -E "^(measure_update|make_catalogue)" "$try/.serve.log" || true
if [ "$mode" = prepare ]; then
	echo "try: ready. Run tools/try.sh to open the client."
	exit 0
fi

# What was installed by an earlier try is of no use once the builds are others.
mark=$(for pair in "${builds[@]}"; do echo "$pair"; ls -lR "${pair#*=}"; done | cksum)
if [ -d "$home" ] && { [ -n "$fresh" ] || [ "$mode" = check ] || [ "$(cat "$home/.builds" 2>/dev/null)" != "$mark" ]; }; then
	rm -rf "$home"
fi
mkdir -p "$home"
echo "$mark" >"$home/.builds"

address="http://127.0.0.1:$port"
options=(--repo=local/direction-down --github-web="$address" --github-api="$address" --mods-api="$address"
	--data-dir="$home/client-data" --no-redirect)
# The client, and the game it starts, look for their folders under this home.
own_home() {
	export HOME="$home" APPDATA="$home/AppData"
	unset XDG_DATA_HOME XDG_CONFIG_HOME XDG_CACHE_HOME
}

if [ "$mode" = check ]; then
	(own_home && "$godot" --headless --path "$root" --script res://tests/run.gd -- --test=try_flow --try-check \
		--mock-root="$site" --work="$home/work" "${options[@]}") >"$try/.check.log" 2>&1 || true
	grep -E "^(try:|FAILED|SCRIPT ERROR)|all checks passed" "$try/.check.log" || true
	if grep -q "all checks passed" "$try/.check.log" && ! grep -q "SCRIPT ERROR" "$try/.check.log"; then
		echo "try: everything worked"
		exit 0
	fi
	echo "try: the check failed, see $try/.check.log" >&2
	exit 1
fi

echo "try: opening the client (Ctrl+C here stops it all)"
echo "try: its folders are under $home"
(own_home && exec "$godot" --path "$root" -- "${options[@]}") &
window=$!
wait "$window" || true
window=
