extends RefCounted
## What the player reads about a link (BM6.4): what it is, why it is there, where,
## and which buttons make sense. Pure functions over BM6.5's view rows.

const FACES: Array[String] = ["Front", "Right side", "Back", "Left side"]


static func is_fence(row: Dictionary) -> bool:
	return StringName(row.get("target_kind", &"")) == &"fence" or str(row.get("track", "")) == "line"


static func noun(row: Dictionary) -> String:
	if is_fence(row):
		return "gate"
	match str(row.get("kind", "")):
		"closed":
			return "closed windows"
		"clear":
			return "cleared decoration"
	return "entrance"


## What the player calls it: "Front door", "Back double doors, floor 2", "Garden arch".
static func name_of(row: Dictionary) -> String:
	var value: Dictionary = row.get("value", {}) if row.get("value") is Dictionary else {}
	var form := str(value.get("form", value.get("variant", row.get("kind", ""))))
	if is_fence(row):
		return {"arch": "Garden arch", "gap": "Opening"}.get(form, "Gate")
	var thing: String = {"double": "double doors", "arch": "arched doors", "closed": "windows"}.get(
		str(row.get("kind", "")) if str(row.get("kind", "")) == "closed" else form, "door")
	if str(row.get("kind", "")) == "clear":
		return "Decoration"
	var part := str(row.get("track", "")).split(":")
	if part.size() != 3 or not part[1].is_valid_int():
		return thing.capitalize() if thing == "door" else thing[0].to_upper() + thing.substr(1)
	var storey := int(part[2])
	return "%s %s%s" % [FACES[clampi(int(part[1]), 0, 3)], thing, "" if storey <= 0 else " on floor %d" % (storey + 1)]


## Its state in a few words.
static func state_words(row: Dictionary) -> String:
	var paths := 0
	var kind := str(row.get("kind", ""))
	for source: Variant in row.get("sources", []):
		if str(source).begins_with("path:"):
			paths += 1
	var alone := (row.get("sources", []) as Array).is_empty()
	match str(row.get("state", "")):
		LinkRules.CUSTOM:
			return "your choice, no path" if alone else "your choice"
		LinkRules.LOCKED:
			return "locked, no path" if alone else "locked"
		LinkRules.OFF:
			return "turned off"
		LinkRules.OFFER:
			return "suggested for the path"
	if kind == "closed":
		return "closed by the wall in front"
	if kind == "clear":
		return "moved aside for paving"
	if alone:
		return "no path leads here"
	return "follows %d paths" % paths if paths > 1 else "follows the path"


## The one line of a link. `among` says how far along, to tell two of a name apart.
static func line(row: Dictionary, among: bool = false) -> String:
	var name := name_of(row)
	if among:
		name = "%s %s" % [name, distance(row)]
	return "%s, %s" % [name, state_words(row)]


## For a card that already carries the name: the state and the place.
static func line_named(row: Dictionary) -> String:
	var state := state_words(row)
	return "%s, %s%s" % [state[0].to_upper() + state.substr(1), distance(row), " the fence" if is_fence(row) else ""]


static func distance(row: Dictionary) -> String:
	return "%.1f m along" % float(row.get("at_m", 0.0))


## [{verb, label, tip, value}] in the order they are offered.
static func actions(row: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sourceless := (row.get("sources", []) as Array).is_empty()
	for verb: StringName in LinkRules.verbs_for(row):
		match verb:
			LinkRules.ACCEPT:
				out.append(_action(verb, "Accept", "Put the %s there" % noun(row), row.duplicate(true)))
			LinkRules.CUSTOMIZE:
				# Only an automatic one can still become the player's own.
				if str(row.get("state", "")) == LinkRules.AUTO:
					out.append(_action(verb, "Customize", "Keep it as yours; the path no longer moves it", {}))
			LinkRules.VARIANT:
				var others := variants(row)
				if not others.is_empty():
					out.append(_action(verb, "Change variant", "", null, others))
			LinkRules.LOCK:
				out.append(_action(verb, "Lock", "Keep it where it is"))
			LinkRules.UNLOCK:
				out.append(_action(verb, "Unlock", "Let it be changed again"))
			LinkRules.DISABLE:
				out.append(_action(verb, "Disable automatic",
					"Close the fence over this path" if is_fence(row) else "No entrance for this path"))
			LinkRules.RESTORE:
				out.append(_action(verb, "Restore automatic",
					"Without a path the original comes back" if sourceless else "Follow the path again"))
	# A list of one variant is shown as that button.
	for i in out.size():
		var others: Array = out[i]["variants"]
		if others.size() == 1:
			out[i] = _action(LinkRules.VARIANT, "Make it: %s" % str(others[0]["label"]), "", others[0]["id"])
	return out


## The variants other than the one shown.
static func variants(row: Dictionary) -> Array:
	var value: Dictionary = row.get("value", {}) if row.get("value") is Dictionary else {}
	var now := str(value.get("variant", value.get("form", row.get("kind", ""))))
	return (row.get("variants", []) as Array).filter(
		func(item: Dictionary) -> bool: return str(item.get("id", "")) != now)


## {blocking, text} or {} when there is nothing to say.
static func issue_of(row: Dictionary) -> Dictionary:
	var issue: Dictionary = row.get("issue", {}) if row.get("issue") is Dictionary else {}
	var text := str(issue.get("text", ""))
	var remedy := str(issue.get("remedy", ""))
	var blocking := StringName(issue.get("severity", &"")) == LinkRules.BLOCKING
	# A locked one with nothing wrong is no problem; "Locked" and Unlock say it.
	if text.is_empty():
		return {}
	return {"blocking": blocking, "text": ("%s %s" % [text, remedy]).strip_edges()}


## Where "Show" looks, Vector3.INF when the row has no place.
static func focus_of(row: Dictionary) -> Vector3:
	var issue: Dictionary = row.get("issue", {}) if row.get("issue") is Dictionary else {}
	for point: Variant in [issue.get("focus"), row.get("position")]:
		if point is Vector3:
			return point
	return Vector3.INF


## The short tag beside a predicted change, "" when nothing changes.
static func preview_tag(row: Dictionary) -> String:
	var what := noun(row)
	if str(row.get("state", "")) == LinkRules.OFFER:
		return "Suggested %s" % what
	match StringName(row.get("change", LinkRules.KEPT)):
		LinkRules.ADDED:
			var value: Dictionary = row.get("value", {}) if row.get("value") is Dictionary else {}
			var form := str(value.get("form", value.get("variant", row.get("kind", ""))))
			if form == "gap":
				return "Fence opens"
			if what == "closed windows":
				return "Windows close"
			if what == "cleared decoration":
				return "Decoration moves aside"
			return "New %s%s" % [{"double": "double ", "arch": "arched "}.get(form, ""),
				"door" if what == "entrance" and form in ["door", "double", "arch"] else what]
		LinkRules.MOVED:
			return "%s moves here" % what.capitalize()
		LinkRules.REMOVED:
			return "%s goes" % what.capitalize()
	return ""


static func _action(verb: StringName, label: String, tip: String, value: Variant = null,
		others: Array = []) -> Dictionary:
	return {"verb": verb, "label": label, "tip": tip, "value": value, "variants": others}
