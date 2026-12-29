#!/usr/bin/env bash
# Copies into the client what it shares with the game: the look of the menus, the rules of mods, the fonts, sounds and
# texts. The originals are in the game's repository; the copies are committed here, so that the client is
# whole without it, and never edited: change the original, commit it there and run this.
#
# Usage: tools/sync.sh [REF]           copies from that commit of the game (main); uncommitted changes do not come along
#        tools/sync.sh --check [REF]   copies nothing: names what is not as in the game, exits with 1 if anything
# GAME=path: the game's repository, ../direction-down by default. Needs python3.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tools/lib/common.sh"
check=
if [ "${1:-}" = --check ]; then
	check=1
	shift
fi
ref=${1:-main}
need_game

look=(ink ink_box ink_panel ink_rule ui_style ui_theme hud_style mod_downloader
	logo_mark logo_title logo_intro)
rules=(mod_info mod_requirements pck_reader mod_set mod_library modpack mod_start mod_tags mod_contents)
# Read by those scripts from beside themselves.
data=(mod_tags.json)
sounds=(ui_hover_01 ui_click_01 ui_click_02 ui_back_01 ui_error_01 ui_slider_01)

commit=$(git -C "$game" rev-parse --verify --quiet "$ref^{commit}") \
	|| { echo "sync.sh: the game has no commit $ref" >&2; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ddsync.XXXXXX")
trap 'rm -rf "$work"' EXIT
from="$work/game"
to="$work/client"
mkdir -p "$from" "$to/shared/sounds" "$to/shared/lang" "$to/assets/fonts" "$to/assets/logo" "$to/mods/core"

wanted=(assets/fonts assets/logo mods/core/lang mods/core/mod.json icon.svg)
for name in "${look[@]}"; do wanted+=("src/client/$name.gd" "src/client/$name.gd.uid"); done
for name in "${rules[@]}"; do wanted+=("src/shared/mods/$name.gd" "src/shared/mods/$name.gd.uid"); done
for name in "${data[@]}"; do wanted+=("src/shared/mods/$name"); done
for name in "${sounds[@]}"; do wanted+=("mods/core/sounds/ui/$name.wav"); done
git -C "$game" archive "$commit" -- "${wanted[@]}" | tar -x -C "$from"

# The scripts keep their ids, so that opening the project in the editor does not rewrite anything.
cp "$from"/src/client/*.gd* "$from"/src/shared/mods/*.gd* "$to/shared/"
for name in "${data[@]}"; do cp "$from/src/shared/mods/$name" "$to/shared/"; done
cp "$from"/mods/core/sounds/ui/*.wav "$to/shared/sounds/"
cp "$from"/assets/fonts/*.ttf "$from"/assets/fonts/OFL*.txt "$to/assets/fonts/"
cp "$from"/assets/logo/*.png "$to/assets/logo/"
# The base game, as far as the client needs it: mods name it in "requires".
cp "$from/mods/core/mod.json" "$to/mods/core/"
cp "$from/icon.svg" "$to/icon.svg"
# Of the game's texts only those about mods and those the shared scripts name: this repository is public, the story is
# not in it.
python3 - "$from/mods/core/lang" "$to/shared/lang" "$to/shared" <<'PY'
import glob, json, os, sys
source, target, scripts = sys.argv[1:]
code = "".join(open(path, encoding="utf-8").read() for path in glob.glob(os.path.join(scripts, "*.gd")))
for name in sorted(os.listdir(source)):
    if name.endswith(".json"):
        with open(os.path.join(source, name), encoding="utf-8") as f:
            texts = json.load(f)
        with open(os.path.join(target, name), "w", encoding="utf-8", newline="\n") as f:
            json.dump({k: v for k, v in texts.items() if k.startswith("MODS_") or '"%s"' % k in code}, f,
                      ensure_ascii=False, indent="\t")
            f.write("\n")
PY

# Every file of the copies, here and there; what Godot adds beside them (.import) is the client's own.
copies() { # copies <folder>
	local place places=()
	for place in shared assets mods icon.svg; do
		[ ! -e "$1/$place" ] || places+=("$place")
	done
	[ ${#places[@]} -gt 0 ] || return 0
	(cd "$1" && find "${places[@]}" -type f ! -name '*.import' ! -name .DS_Store ! -path shared/from.txt | LC_ALL=C sort)
}
copies "$root" >"$work/had"
copies "$to" >"$work/has"
[ -s "$work/has" ] || { echo "sync.sh: nothing came from the game" >&2; exit 2; }

if [ -n "$check" ]; then
	different=0
	LC_ALL=C sort -u "$work/had" "$work/has" >"$work/all"
	while IFS= read -r file; do
		cmp -s "$root/$file" "$to/$file" && continue
		different=1
		echo "$file"
	done <"$work/all"
	if [ $different -ne 0 ]; then
		echo "sync.sh: not as in the game's $ref; tools/sync.sh $ref brings them here" >&2
		exit 1
	fi
	echo "sync.sh: all $(wc -l <"$work/has" | tr -d ' ') copies are as in the game's $ref"
	exit 0
fi

LC_ALL=C comm -23 "$work/had" "$work/has" | while IFS= read -r gone; do
	rm -f "$root/$gone" "$root/$gone.import"
done
cp -R "$to/." "$root/"
{
	echo "Copied from the game by tools/sync.sh. Do not edit: change the originals."
	echo "commit $commit"
	echo "date $(git -C "$game" show -s --format=%cs "$commit")"
} >"$root/shared/from.txt"

# A copy that names something of the game the client does not have does not compile.
if ! command -v "$godot" >/dev/null 2>&1; then
	echo "sync.sh: no Godot (GODOT=path), so the scripts were not checked" >&2
	exit 0
fi
if ! check_scripts; then
	echo "sync.sh: copy what is missing too (the lists in tools/sync.sh) or stub it in src/stubs/" >&2
	exit 1
fi
echo "sync.sh: copied from $(git -C "$game" log -1 --format='%h (%cs)' "$commit")"
