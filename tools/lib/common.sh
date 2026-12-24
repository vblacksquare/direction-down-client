# Shared by the scripts in tools/ (sourced, not run). The caller sets `root`, the client's folder, first.

# GODOT=path overrides; else the macOS app, else `godot` on the PATH (CI).
godot=${GODOT:-}
if [ -z "$godot" ]; then
	godot=/Applications/Godot.app/Contents/MacOS/Godot
	[ -x "$godot" ] || godot=godot
fi

# The game's sources, a private repository of their own. Only some scripts need them: they call need_game.
game=${GAME:-$root/../direction-down}

need_game() {
	if [ ! -f "$game/src/shared/mods/mod_requirements.gd" ]; then
		echo "$(basename "$0"): the game's sources are not in $game (GAME=path names another place)" >&2
		return 1
	fi
	game=$(cd "$game" && pwd -P)
}

# Godot's user:// lives under HOME. A check gets a HOME of its own in $1, a folder its caller removes at the end, so it
# never reads or writes the settings, profile and logs of whoever runs it.
use_home() {
	mkdir -p "$1"
	# The physical path: under a link (macOS's $TMPDIR) Godot fails to open folders of user:// and lists res:// instead.
	HOME=$(cd "$1" && pwd -P)
	export HOME
	unset XDG_DATA_HOME XDG_CONFIG_HOME XDG_CACHE_HOME
}

# Imports the client's project and loads every script of it. A script that does not compile is said by Godot's import,
# which still exits with 0; this returns 1 and says which.
check_scripts() {
	local log ok=0
	log=$(mktemp "${TMPDIR:-/tmp}/ddscripts.XXXXXX")
	{
		"$godot" --headless --path "$root" --import &&
			"$godot" --headless --path "$root" --quit-after 3600 --script res://tools/check_scripts.gd
	} >"$log" 2>&1 || true
	if grep -qE "SCRIPT ERROR|Parse Error" "$log" || ! grep -q "check_scripts: ok" "$log"; then
		grep -E -A1 "SCRIPT ERROR|Parse Error|check_scripts" "$log" >&2 || tail -20 "$log" >&2
		echo "$(basename "$0"): the client's scripts do not compile" >&2
		ok=1
	fi
	rm -f "$log"
	return $ok
}

# Kills a process of ours and its children, and nothing else.
kill_tree() {
	local child
	for child in $(pgrep -P "$1" 2>/dev/null); do
		kill_tree "$child"
	done
	kill "$1" 2>/dev/null
}
