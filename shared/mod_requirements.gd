class_name ModRequirements
## What a mod needs to run (mod.json): `api`, the version of the mod API it was written for, `requires`, other
## mods and the versions of each it takes, `optional`, mods it works with if they are there, `conflicts`, mods it cannot
## run beside, and `load_after`, mods it only wants to come after.
## A version range is comparisons apart by spaces, all of which must hold (">=1.2 <2.0", "=1.3"); a plain version is
## the least one; "" or "*" is any.
## A mod whose needs are not met is not started: refused with a reason, instead of failing in the middle of a run.

## ModApi.VERSION, which says when it changes. It stands here because this is read before the game's classes are loaded
## (ModSet), and naming ModApi would load them.
const API_VERSION := "1.24"

## The API the mods are judged against: this game's own. The client (a repository of its own, which has a copy of this
## script), which judges them for a game it has not started, sets that version's.
static var game_api := API_VERSION


## `ids` with every mod after the ones it requires or loads after, otherwise in the same order.
## by_id: mod id -> ModInfo. Mods that need each other stay as they are.
static func ordered(ids: Array, by_id: Dictionary) -> Array:
	var out: Array = []
	var visiting: Dictionary = {}
	for id: String in ids:
		_visit(id, ids, by_id, visiting, out)
	return out


static func _visit(id: String, ids: Array, by_id: Dictionary, visiting: Dictionary, out: Array) -> void:
	if id in out or visiting.has(id):
		return
	visiting[id] = true
	var info: ModInfo = by_id[id]
	for before: String in info.requires.keys() + info.optional.keys() + info.load_after:
		if before in ids:
			_visit(before, ids, by_id, visiting, out)
	out.append(id)


## Which of `running` cannot run, and why: mod id -> [translation key, values...], the first reason found.
## `running` are the mods meant to run together, in load order; one that is refused takes those that require it along.
## installed: every mod found, by id, to tell a mod that is switched off from one that is not there.
static func problems(running: Array, installed: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var left: Dictionary = {}
	var order: Array = []
	for info: ModInfo in running:
		var reason := api_problem(info)
		if reason.is_empty():
			reason = range_problem(info)
		if reason.is_empty():
			left[info.id] = info
			order.append(info.id)
		else:
			out[info.id] = reason
	var changed := true
	while changed:
		changed = false
		for id: String in left.keys():
			var reason := _missing(left[id], left, installed)
			if not reason.is_empty():
				out[id] = reason
				left.erase(id)
				changed = true
		# One conflict at a time, and then the needs again: a mod refused for one thing must not count against another.
		if not changed:
			var found := _conflict(order, left)
			if not found.is_empty():
				out[found[0]] = found[1]
				left.erase(found[0])
				changed = true
	return out


## Why this game cannot run a mod written for `info.api`, or []. The same major number is needed, and a game that
## has everything the mod may use: at least its minor number. A mod that names no version is let through.
static func api_problem(info: ModInfo) -> Array:
	if info.api == "":
		return []
	var wanted := numbers(info.api)
	var ours := numbers(game_api)
	if wanted[0] < ours[0]:
		return ["MODS_API_OLD", info.api, game_api]
	if compare(info.api, game_api) > 0:
		return ["MODS_API_NEW", info.api, game_api]
	return []


static func _missing(info: ModInfo, running: Dictionary, installed: Dictionary) -> Array:
	for id: String in info.requires:
		var wanted := str(info.requires[id])
		var found: ModInfo = installed.get(id)
		if found == null:
			return ["MODS_NEEDS_MISSING" if _plain(wanted) else "MODS_NEEDS_MISSING_RANGE", id, wanted]
		if not satisfies(found.version, wanted):
			return ["MODS_NEEDS_NEWER" if _plain(wanted) else "MODS_NEEDS_VERSION", id, wanted, found.version]
		# Otherwise the server and the clients would disagree on whether the mod runs.
		if found.side != "both" and found.side != info.side:
			return ["MODS_NEEDS_SIDE", id, found.side, info.side]
		if not running.has(id):
			return ["MODS_NEEDS_OFF", id]
	for id: String in info.optional:
		var found: ModInfo = running.get(id)
		# One of the other side only is not there for the other one: judged only where both are, or the two would differ.
		if found and (found.side == "both" or found.side == info.side) \
				and not satisfies(found.version, str(info.optional[id])):
			return ["MODS_OPTIONAL_VERSION", id, str(info.optional[id]), found.version]
	return []


## The first pair of mods that cannot run together: [the one to refuse, the reason], or []. A mod of one side gives way
## to one of both, so that server and clients agree; otherwise the one lower in the load order does.
static func _conflict(order: Array, running: Dictionary) -> Array:
	for i in order.size():
		var later: ModInfo = running.get(order[i])
		if later == null:
			continue
		for j in i:
			var earlier: ModInfo = running.get(order[j])
			if earlier == null or not (_rules_out(later, earlier) or _rules_out(earlier, later)):
				continue
			var gives := later
			var stays := earlier
			if later.side == "both" and earlier.side != "both":
				gives = earlier
				stays = later
			return [gives.id, ["MODS_CONFLICT", stays.id, stays.version]]
	return []


static func _rules_out(a: ModInfo, b: ModInfo) -> bool:
	return a.conflicts.has(b.id) and satisfies(b.version, str(a.conflicts[b.id]))


## A version range of mod.json that cannot be read, or [].
static func range_problem(info: ModInfo) -> Array:
	for field: String in ["requires", "optional", "conflicts"]:
		var named: Dictionary = info.get(field)
		for id: String in named:
			if not valid_range(str(named[id])):
				return ["MODS_BAD_RANGE", field, id, str(named[id])]
	return []


static func valid_range(wanted: String) -> bool:
	return _comparisons(wanted) != null


## Whether `version` is one of those `wanted` names (see the class). False for a range that cannot be read.
static func satisfies(version: String, wanted: String) -> bool:
	var list: Variant = _comparisons(wanted)
	if list == null:
		return false
	return (list as Array).all(func(c: Array) -> bool: return _meets(compare(version, c[1]), c[0]))


## Whether a version that compares as `order` to the one of a range meets its `operator`; none means at least.
static func _meets(order: int, operator: String) -> bool:
	match operator:
		">":
			return order > 0
		"<":
			return order < 0
		"<=":
			return order <= 0
		"=", "==":
			return order == 0
	return order >= 0


## [[operator, version]], null if `wanted` is no range.
static func _comparisons(wanted: String) -> Variant:
	var text := wanted.strip_edges()
	if text == "" or text == "*":
		return []
	var token := RegEx.create_from_string("^(>=|<=|==|>|<|=)?\\s*(v?\\d+(\\.\\d+){0,2}([-+][0-9A-Za-z.+-]*)?)(\\s+|$)")
	var out: Array = []
	while text != "":
		var found := token.search(text)
		if found == null:
			return null
		out.append([found.get_string(1), found.get_string(2)])
		text = text.substr(found.get_end()).strip_edges()
	return out


## Whether a range is just the least version.
static func _plain(wanted: String) -> bool:
	var list: Variant = _comparisons(wanted)
	return list != null and (list as Array).size() == 1 and list[0][0] == ""


## The reason in English, for the log.
static func describe(reason: Array) -> String:
	match reason[0]:
		"MODS_API_OLD":
			return "written for mod API %s, this game has %s: the mod needs an update" % reason.slice(1)
		"MODS_API_NEW":
			return "written for mod API %s, this game has %s: the game needs an update" % reason.slice(1)
		"MODS_NEEDS_MISSING":
			return "needs the mod %s (%s or newer), which is not installed" % reason.slice(1)
		"MODS_NEEDS_NEWER":
			return "needs the mod %s %s or newer, %s is installed" % reason.slice(1)
		"MODS_NEEDS_SIDE":
			return "needs the mod %s, whose side \"%s\" does not cover \"%s\"" % reason.slice(1)
		"MODS_BROKEN_SCRIPTS":
			return "a script of the game it replaces does not work with this version"
		"MODS_NEEDS_OFF":
			return "needs the mod %s, which does not run" % reason.slice(1)
		"MODS_NEEDS_MISSING_RANGE":
			return "needs the mod %s %s, which is not installed" % reason.slice(1)
		"MODS_NEEDS_VERSION":
			return "needs the mod %s %s, %s is installed" % reason.slice(1)
		"MODS_OPTIONAL_VERSION":
			return "works with the mod %s only as %s, %s is installed" % reason.slice(1)
		"MODS_CONFLICT":
			return "cannot run beside the mod %s %s: switch one of them off" % reason.slice(1)
		"MODS_BAD_RANGE":
			return "mod.json: \"%s\" names for %s the versions \"%s\", which cannot be read" % reason.slice(1)
	return str(reason)  # gdlint: ignore=max-returns


## -1, 0 or 1. Numbers separated by dots, a missing one is 0; "v" in front and a suffix like "-beta" are ignored.
static func compare(a: String, b: String) -> int:
	var x := numbers(a)
	var y := numbers(b)
	for i in 3:
		if x[i] != y[i]:
			return -1 if x[i] < y[i] else 1
	return 0


## The first three numbers of a version.
static func numbers(version: String) -> Array[int]:
	var parts := version.strip_edges().trim_prefix("v").get_slice("-", 0).get_slice("+", 0).split(".")
	var out: Array[int] = []
	for i in 3:
		out.append(int(parts[i]) if i < parts.size() else 0)
	return out
