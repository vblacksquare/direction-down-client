#!/usr/bin/env bash
# CI only (needs gh, GH_TOKEN and GH_REPO, where releases go): the `index` release holds what the client reads:
# versions.json, which the game's releases write; client.json, which the client's do; and mods.json, which only the
# crawler writes (.github/workflows/catalogue.yml). Each writes its own file only, so none undoes another's.
#   release_index.sh fetch <dir> <list>...   brings these lists into <dir>; nothing if there is no index yet
#   release_index.sh publish <dir>           creates the index release if there is none and uploads <dir>, the lists last
# A failing gh stops the script: a list that could not be read must never be replaced by a shorter one.
set -euo pipefail
usage="usage: release_index.sh fetch <dir> <list>... | publish <dir>"
command=${1:?$usage}
dir=${2:?$usage}
shift 2
tag=index

exists() {
	local tags
	tags=$(gh release list --limit 1000 --json tagName --jq '.[].tagName') || exit 1
	grep -qxF "$tag" <<<"$tags"
}

case "$command" in
fetch)
	[ $# -gt 0 ] || { echo "$usage" >&2; exit 2; }
	mkdir -p "$dir"
	exists || exit 0
	assets=$(gh release view "$tag" --json assets --jq '.assets[].name')
	for list in "$@"; do
		if grep -qxF "$list" <<<"$assets"; then
			gh release download "$tag" --dir "$dir" --pattern "$list" --clobber
		fi
	done
	;;
publish)
	exists || gh release create "$tag" --latest=false --title "Versions and mods" \
		--notes "What the Direction Down client reads: the lists of versions and the mod catalogue."
	files=()
	lists=()
	for file in "$dir"/*; do
		[ -f "$file" ] || continue
		case "$file" in
			*/versions.json | */mods.json | */client.json) lists+=("$file") ;;
			*) files+=("$file") ;;
		esac
	done
	# What the lists name is there before they name it.
	[ ${#files[@]} -eq 0 ] || gh release upload "$tag" "${files[@]}" --clobber
	[ ${#lists[@]} -eq 0 ] || gh release upload "$tag" "${lists[@]}" --clobber
	;;
*)
	echo "$usage" >&2
	exit 2
	;;
esac
