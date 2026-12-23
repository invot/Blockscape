class_name LinkRules
extends RefCounted
## Links (CR-100): doors, arches and gates that are there because a path leads to them.
## A building or a fence stores its own links as small rows. A link lies over what the
## player or the generator made and never rewrites it, so dropping the row brings the
## original back.
##
## Pure functions over plain data, shared by the building and the fence provider, so both
## follow a path, respect a player's choice and answer a button in the same way.
##
## Row: {id, kind, sources, track, at_m, width_m, value, state}, optional prior and was.
## Unknown keys and rows this build can't read are kept as they are.

const AUTO := "auto"       ## follows its path
const CUSTOM := "custom"   ## changed by the player; a path never touches it
const LOCKED := "locked"   ## as custom, and refuses changes until unlocked
const OFF := "off"         ## the player wants nothing built here for this path
const OFFER := "offer"     ## a suggestion; never stored
const STATES: Array[String] = [AUTO, CUSTOM, LOCKED, OFF]

const ACCEPT := &"accept"
const CUSTOMIZE := &"customize"
const VARIANT := &"variant"
const LOCK := &"lock"
const UNLOCK := &"unlock"
const DISABLE := &"disable"
const RESTORE := &"restore"

const ADDED := &"added"
const MOVED := &"moved"
const REMOVED := &"removed"
const RELEASED := &"released" ## the player's own link stays; only its list of paths changed
const KEPT := &"kept"

const ADVISORY := &"advisory"
const BLOCKING := &"blocking"

## The path being drawn for the first time. Only in previews.
const PENDING := "path:new"
## How far from the edge of an opening a path may arrive and still use it.
const REACH_M := 0.25
const SNAP_M := 0.01
const OTHER_TRACK := 100000.0
## Keys of `customize` that move or resize the link; every other key belongs to its value.
const PLACE_KEYS: Array[String] = ["track", "at_m", "width_m", "kind"]


## The stable name of what causes a link: "path:path_1f".
static func source(kind: StringName, id: StringName) -> String:
	return "%s:%s" % [kind, id]


## A row the game can work with. A damaged one is left alone and shown nowhere.
static func is_usable(row: Variant) -> bool:
	if not row is Dictionary:
		return false
	var data: Dictionary = row
	for key: String in ["id", "at_m", "width_m"]:
		if not _is_number(data.get(key)):
			return false
	if int(data["id"]) <= 0 or not str(data.get("state", "")) in STATES or not data.get("sources") is Array \
			or not data.get("value", {}) is Dictionary:
		return false
	for name: Variant in data["sources"]:
		if not (name is String or name is StringName):
			return false
	var value: Dictionary = data.get("value", {})
	for key: Variant in value:
		if str(key).ends_with("_m") and not _is_number(value[key]):
			return false
	return true


static func _is_number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value))


static func next_id(rows: Array) -> int:
	var top := 0
	for row: Variant in rows:
		if row is Dictionary and ((row as Dictionary).get("id") is int or (row as Dictionary).get("id") is float):
			top = maxi(top, int(row["id"]))
	return top + 1


static func find(rows: Array, link_id: int) -> Dictionary:
	for row: Variant in rows:
		if is_usable(row) and int(row["id"]) == link_id:
			return row
	return {}


## What the player calls it.
static func noun(row: Dictionary) -> String:
	return "gate" if str(row.get("kind", "")).contains("gate") else "entrance"


## The buttons that make sense for a row, stored or offered.
static func verbs_for(row: Dictionary) -> Array[StringName]:
	match str(row.get("state", "")):
		OFFER:
			return [ACCEPT]
		AUTO:
			return [CUSTOMIZE, VARIANT, LOCK, DISABLE]
		CUSTOM:
			if (row.get("sources", []) as Array).is_empty():
				return [CUSTOMIZE, VARIANT, LOCK, RESTORE]
			return [CUSTOMIZE, VARIANT, LOCK, DISABLE, RESTORE]
		LOCKED:
			return [UNLOCK]
		OFF:
			return [RESTORE]
	return []


## Openings wanted in the same track that overlap or are closer than `gap_m` become one,
## caused by every path among them. The first one along the track lends kind and value.
static func merge_wanted(wanted: Array, gap_m: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in _ordered(wanted):
		var last: Dictionary = {} if out.is_empty() else out[-1]
		var from := float(item["at_m"]) - float(item["width_m"]) * 0.5
		if last.is_empty() or str(last["track"]) != str(item["track"]) \
				or from - (float(last["at_m"]) + float(last["width_m"]) * 0.5) > gap_m:
			out.append(item)
			continue
		var start := minf(float(last["at_m"]) - float(last["width_m"]) * 0.5, from)
		var end := maxf(float(last["at_m"]) + float(last["width_m"]) * 0.5, float(item["at_m"]) + float(item["width_m"]) * 0.5)
		last["at_m"] = snappedf((start + end) * 0.5, SNAP_M)
		last["width_m"] = snappedf(end - start, SNAP_M)
		last["sources"] = _union(last["sources"], item["sources"])
		for key: String in ["essential", "blocked"]:
			if bool(item.get(key, false)):
				last[key] = true
	return out


## Bring the stored rows in line with the openings the paths want now.
## wanted: [{kind, sources, track, at_m, width_m, value, prior?, essential?, blocked?}].
## essential: must exist, as a gate where a path runs through a fence. blocked: the player's
## own part is in the way, so it can only be offered.
## Returns {rows, changes: [{change, id, row, was}], offers, issues, changed}. The input is
## not modified, and a second call with the result changes nothing.
static func resolve(rows: Array, wanted: Array, reach_m: float = REACH_M) -> Dictionary:
	var wants := _ordered(wanted)
	var stored: Array[Dictionary] = []
	var foreign: Array = []
	for row: Variant in rows:
		if is_usable(row):
			stored.append((row as Dictionary).duplicate(true))
		elif row is Dictionary:
			foreign.append(row)
	stored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	var alive: Dictionary = {} ## every source that touches this building or fence
	for want in wants:
		for name: String in want["sources"]:
			alive[name] = true

	var taken: Dictionary = {}    ## want index -> true
	var next_rows: Dictionary = {} ## row id -> row as it will be
	var issues: Array[Dictionary] = []
	var left_behind: Dictionary = {} ## sources whose own link stayed where it was

	# The player's own links first. They stay put and serve whatever arrives there.
	for row in stored:
		if not str(row["state"]) in [CUSTOM, LOCKED]:
			continue
		var now := row.duplicate(true)
		var here: Array = []
		var widest := 0.0
		for i in wants.size():
			if taken.has(i) or str(wants[i]["track"]) != str(row.get("track", "")):
				continue
			if absf(float(wants[i]["at_m"]) - float(row["at_m"])) > float(row["width_m"]) * 0.5 + reach_m:
				continue
			taken[i] = true
			here = _union(here, wants[i]["sources"])
			widest = maxf(widest, float(wants[i]["width_m"]))
		var sources: Array = here
		if here.is_empty():
			sources = _strings(row["sources"]).filter(func(name: String) -> bool: return alive.has(name))
			for name: String in sources:
				left_behind[name] = true
			if not sources.is_empty():
				issues.append(_issue(row, "The path no longer leads to this %s." % noun(row), _remedy(row, "Restore automatic to let it follow the path.")))
			else:
				issues.append(_issue(row, "No path leads to this %s." % noun(row), _remedy(row, "Restore automatic to remove it.")))
		elif widest > float(row["width_m"]) + 0.05:
			issues.append(_issue(row, "This %s is narrower than the path." % noun(row), _remedy(row, "Restore automatic to fit it to the path.")))
		now["sources"] = sources
		next_rows[int(row["id"])] = now

	# Then the nearest pairs of a link and a contact of the same path.
	var pairs: Array[Dictionary] = []
	for row in stored:
		if next_rows.has(int(row["id"])):
			continue
		for i in wants.size():
			if taken.has(i) or _common(row["sources"], wants[i]["sources"]).is_empty():
				continue
			if str(row["state"]) == AUTO and bool(wants[i].get("blocked", false)):
				continue
			var far := absf(float(row["at_m"]) - float(wants[i]["at_m"]))
			if str(row.get("track", "")) != str(wants[i]["track"]):
				far += OTHER_TRACK
			pairs.append({"far": snappedf(far, SNAP_M), "row": row, "want": i})
	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["far"] != b["far"]:
			return a["far"] < b["far"]
		if int(a["row"]["id"]) != int(b["row"]["id"]):
			return int(a["row"]["id"]) < int(b["row"]["id"])
		return a["want"] < b["want"])
	var spent: Dictionary = {} ## row id of an `off` link -> the sources it has silenced
	for pair in pairs:
		var row: Dictionary = pair["row"]
		var id := int(row["id"])
		var i: int = pair["want"]
		if taken.has(i):
			continue
		if str(row["state"]) == AUTO:
			if next_rows.has(id):
				continue
			taken[i] = true
			next_rows[id] = _follow(row, wants[i])
			continue
		# One `off` link silences one contact of each of its paths.
		var used: Array = spent.get(id, [])
		var mine := _common(row["sources"], wants[i]["sources"]).filter(func(name: String) -> bool: return not name in used)
		if mine.is_empty():
			continue
		if not next_rows.has(id):
			var now := row.duplicate(true)
			for key: String in ["track", "at_m", "width_m"]:
				now[key] = wants[i][key]
			now["sources"] = []
			next_rows[id] = now
		next_rows[id]["sources"] = _union(next_rows[id]["sources"], mine)
		spent[id] = used + mine
		var others: Array = (wants[i]["sources"] as Array).filter(func(name: String) -> bool: return not name in mine)
		if others.is_empty():
			taken[i] = true
		else:
			wants[i]["sources"] = others

	# What nobody covers yet is new, or a suggestion.
	var offers: Array[Dictionary] = []
	var fresh := next_id(rows)
	for i in wants.size():
		if taken.has(i):
			continue
		var want := wants[i]
		var row := _follow({"id": fresh, "state": AUTO}, want)
		var moved_away: bool = not bool(want.get("essential", false)) \
			and (want["sources"] as Array).any(func(name: String) -> bool: return left_behind.has(name))
		if moved_away or bool(want.get("blocked", false)):
			row["id"] = -1 - offers.size()
			row["state"] = OFFER
			if bool(want.get("blocked", false)):
				row["blocked"] = true
				issues.append(_issue(row, "Your own part is where the path arrives.", "Accept to put the %s there." % noun(row)))
			offers.append(row)
			continue
		next_rows[fresh] = row
		fresh += 1

	var changes: Array[Dictionary] = []
	var before: Dictionary = {}
	for row in stored:
		before[int(row["id"])] = row
		if not next_rows.has(int(row["id"])):
			changes.append({"change": REMOVED, "id": int(row["id"]), "row": {}, "was": row})
	var ids := next_rows.keys()
	ids.sort()
	var out: Array = []
	for id: int in ids:
		var row: Dictionary = next_rows[id]
		out.append(row)
		if not before.has(id):
			changes.append({"change": ADDED, "id": id, "row": row, "was": {}})
		elif before[id] != row:
			var moved := MOVED if str(row["state"]) == AUTO else RELEASED
			changes.append({"change": moved, "id": id, "row": row, "was": before[id]})
	out.append_array(foreign)
	return {"rows": out, "changes": changes, "offers": offers, "issues": issues, "changed": not changes.is_empty()}


## The player's own click on one link. Returns {ok, rows, reason}; `rows` is a new array.
## accept takes the offer as `value`, customize a Dictionary, variant the variant's id.
static func act(rows: Array, link_id: int, verb: StringName, value: Variant = null) -> Dictionary:
	var out := rows.duplicate(true)
	if verb == ACCEPT:
		if not value is Dictionary or str((value as Dictionary).get("state", "")) != OFFER:
			return _refuse(rows, "That suggestion is gone. Select the building or fence again.")
		var offer: Dictionary = (value as Dictionary).duplicate(true)
		var mine := {"id": next_id(rows), "state": CUSTOM if bool(offer.get("blocked", false)) else AUTO}
		out.append(_follow(mine, offer))
		return {"ok": true, "rows": out, "reason": ""}
	var row := find(out, link_id)
	if row.is_empty():
		return _refuse(rows, "That entrance or gate is gone. Select the building or fence again.")
	var state := str(row["state"])
	if state == LOCKED and verb != UNLOCK and verb != LOCK:
		return _refuse(rows, "This %s is locked. Unlock it to change it." % noun(row))
	match verb:
		CUSTOMIZE:
			if not value is Dictionary:
				return _refuse(rows, "Nothing was changed.")
			var content: Dictionary = row.get("value", {})
			for key: Variant in value:
				if str(key) in PLACE_KEYS:
					row[str(key)] = value[key]
				else:
					content[key] = value[key]
			row["value"] = content
			row["state"] = CUSTOM
		VARIANT:
			var content: Dictionary = row.get("value", {})
			content["variant"] = value
			row["value"] = content
			row["state"] = CUSTOM
		LOCK:
			if state != LOCKED:
				row["was"] = state
				row["state"] = LOCKED
		UNLOCK:
			if state == LOCKED:
				row["state"] = str(row.get("was", CUSTOM)) if str(row.get("was", CUSTOM)) in [AUTO, CUSTOM] else CUSTOM
				row.erase("was")
		DISABLE:
			if (row["sources"] as Array).is_empty():
				out.erase(row)
			else:
				row["state"] = OFF
		RESTORE:
			if (row["sources"] as Array).is_empty():
				out.erase(row)
			else:
				row["state"] = AUTO
		_:
			return _refuse(rows, "Nothing was changed.")
	return {"ok": true, "rows": out, "reason": ""}


## The rows a design, template or copy takes along: the player's own, without their paths.
static func strip(rows: Array) -> Array:
	var out: Array = []
	for row: Variant in rows:
		if not is_usable(row):
			out.append(row)
		elif str(row["state"]) in [CUSTOM, LOCKED]:
			var copy: Dictionary = (row as Dictionary).duplicate(true)
			copy["sources"] = []
			if str(copy.get("was", "")) == AUTO:
				copy["was"] = CUSTOM
			out.append(copy)
	return out


# --- internals ----------------------------------------------------------------


static func _follow(row: Dictionary, want: Dictionary) -> Dictionary:
	var out := row.duplicate(true)
	out["kind"] = str(want.get("kind", ""))
	out["sources"] = _strings(want["sources"])
	out["track"] = str(want["track"])
	out["at_m"] = float(want["at_m"])
	out["width_m"] = float(want["width_m"])
	out["value"] = (want.get("value", {}) as Dictionary).duplicate(true)
	if want.has("prior"):
		out["prior"] = want["prior"]
	else:
		out.erase("prior")
	return out


## Copies in a fixed order, with numbers that survive a save and a second measurement.
static func _ordered(wanted: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item: Dictionary in wanted:
		var copy := item.duplicate(true)
		copy["track"] = str(item.get("track", ""))
		copy["at_m"] = snappedf(float(item.get("at_m", 0.0)), SNAP_M)
		copy["width_m"] = snappedf(float(item.get("width_m", 0.0)), SNAP_M)
		copy["sources"] = _strings(item.get("sources", []))
		out.append(copy)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["track"] != b["track"]:
			return a["track"] < b["track"]
		if a["at_m"] != b["at_m"]:
			return a["at_m"] < b["at_m"]
		return ",".join(PackedStringArray(a["sources"])) < ",".join(PackedStringArray(b["sources"])))
	return out


static func _strings(list: Array) -> Array:
	var out: Array = []
	for item: Variant in list:
		if not str(item) in out:
			out.append(str(item))
	out.sort()
	return out


static func _union(a: Array, b: Array) -> Array:
	return _strings(a + b)


static func _common(a: Array, b: Array) -> Array:
	return _strings(a).filter(func(name: String) -> bool: return name in b)


static func _issue(row: Dictionary, text: String, remedy: String) -> Dictionary:
	return {"severity": ADVISORY, "text": text, "remedy": remedy, "link_id": int(row["id"])}


static func _remedy(row: Dictionary, otherwise: String) -> String:
	return "Unlock it to change it." if str(row["state"]) == LOCKED else otherwise


static func _refuse(rows: Array, reason: String) -> Dictionary:
	return {"ok": false, "rows": rows, "reason": reason}
