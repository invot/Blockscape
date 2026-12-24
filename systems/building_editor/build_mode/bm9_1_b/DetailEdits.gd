extends RefCounted
## Build mode BM9.1: what a player does with the small details of a building (CR-104), on a
## trial plan, and what the HUD shows about them. Every function says in `why` when it can't.
## An id is the slot's name (text) while a detail is automatic and a number once it has a row.

const Catalog := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailCatalog.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailLayout.gd")

const ACTIONS: Array[StringName] = [&"set_detail_rules", &"shuffle_details", &"set_detail", &"set_details", &"lock_detail", &"unlock_detail",
	&"detach_detail", &"duplicate_detail", &"remove_detail", &"restore_detail", &"move_detail", &"rotate_detail", &"add_detail"]
const PREVIEWS: Array[StringName] = [&"set_detail_rules", &"set_detail", &"set_details", &"add_detail", &"restore_detail"]
const PICK := "Select a detail first."
const LOCKED := "It is locked. Unlock it first."
const FULL := "That is as many details as one building can have."
const MOVES: Array[String] = ["along_m", "up_m", "off_m"]
const COUNTED := {"auto": "auto", DetailRules.CUSTOM: "custom", DetailRules.LOCKED: "locked", DetailRules.OFF: "off",
	DetailRules.DETACHED: "detached", DetailRules.PLACED: "placed"}


# --- reading ------------------------------------------------------------------


static func id_of(value: Variant) -> Variant:
	if value is int or value is float:
		return int(value)
	var text := str(value)
	return int(text) if text.is_valid_int() else text


static func is_none(id: Variant) -> bool:
	return (id is int and id == 0) or (id is String and id.is_empty())


static func cents(plan: BlockPlan) -> int:
	var lost: Array = []
	for entry in plan.own_details():
		if entry["status"] == AttachmentRules.LOST:
			lost.append(entry["id"])
	return DetailRules.cents(plan.detail_rows, lost)


## The detail with this id. A slot's name also finds the row that has the slot by now.
static func entry_of(plan: BlockPlan, id: Variant) -> Dictionary:
	var entry: Dictionary = plan.detail_site().find(id_of(id))
	if entry.is_empty() and id_of(id) is String:
		for one in plan.details():
			if one["state"] in DetailRules.IN_SLOT and DetailRules.slot_key(one["slot"]) == str(id):
				return one
	return entry


static func same(plan: BlockPlan, id: Variant, picked: Variant) -> bool:
	return not is_none(picked) and str(entry_of(plan, id).get("id", id)) == str(picked)


## The id a detail goes by after a change: the same place may have got a row or lost it.
static func followed(plan: BlockPlan, id: Variant, slot: Dictionary) -> Variant:
	var site := plan.detail_site()
	if not site.find(id).is_empty():
		return id
	if not slot.is_empty():
		var key := DetailRules.slot_key(slot)
		for entry: Dictionary in site.entries:
			if entry["state"] != DetailRules.PLACED and not (entry["slot"] as Dictionary).is_empty() and DetailRules.slot_key(entry["slot"]) == key:
				return entry["id"]
	return 0


## What an action would change: {count, labels, ids}.
static func difference(before: BlockPlan, after: BlockPlan) -> Dictionary:
	var ids: Array = []
	var labels: Array[String] = []
	var was := {}
	for entry in before.details():
		was[_place_key(entry)] = entry
	for entry in after.details():
		var key := _place_key(entry)
		var old: Dictionary = was.get(key, {})
		was.erase(key)
		if old.is_empty() or _face_of(old) != _face_of(entry):
			ids.append(entry["id"] if old.is_empty() else old["id"])
			labels.append(_named(entry))
	for key: String in was:
		ids.append(was[key]["id"])
		labels.append(_named(was[key]))
	return {"count": ids.size(), "labels": labels, "ids": ids}


static func _place_key(entry: Dictionary) -> String:
	return "#%d" % entry["id"] if entry["state"] in [DetailRules.PLACED, DetailRules.DETACHED] else DetailRules.slot_key(entry["slot"])


static func _face_of(entry: Dictionary) -> Array:
	return [entry["state"] == DetailRules.OFF, entry["item"], entry["status"], entry["parts"], entry["colours"], entry["text"]]


static func _named(entry: Dictionary) -> String:
	return "%s, %s" % [entry["label"], str(entry["host_label"]).to_lower()] if not str(entry["host_label"]).is_empty() else str(entry["label"])


# --- changing the plan --------------------------------------------------------


## Do one action. `picked` is the selected detail, `near` the wall bay last clicked.
static func apply(plan: BlockPlan, action: StringName, payload: Dictionary, picked: Variant, near: Dictionary, why: Array, made: Array) -> bool:
	match action:
		&"set_detail_rules":
			return _set_rules(plan, payload, why)
		&"shuffle_details":
			if not _generates(plan):
				why.append("Turn the automatic details on first.")
				return false
			plan.set_detail_rules(DetailRules.with_rules(plan.detail_rules, {"roll": int(plan.detail_rules.get("roll", 0)) + 1}))
			return true
		&"add_detail":
			return add(plan, str(payload.get("item", payload.get("value", ""))), payload.get("host", {}), near, why, made, payload.get("finishes", {}))
		&"set_details":
			var changed := false
			for one: Variant in payload.get("ids", []):
				var entry := entry_of(plan, one)
				if entry.is_empty() or entry["state"] in [DetailRules.LOCKED, DetailRules.OFF]:
					continue
				var next := plan.duplicate_plan()
				if _set_values(next, entry["id"], payload.get("values", {}), [], []):
					plan.set_details(next.detail_rows, next.next_id)
					changed = true
			if not changed:
				why.append("None of these can take that.")
			return changed
		&"restore_detail":
			if str(payload.get("scope", "")) == "building":
				var left := plan.detail_rows.filter(func(row: Variant) -> bool:
					return not DetailRules.is_usable(row) or not row["state"] in [DetailRules.CUSTOM, DetailRules.OFF])
				if left.size() == plan.detail_rows.size():
					why.append("Everything there is automatic already.")
					return false
				plan.set_details(left)
				return true
	var entry := entry_of(plan, payload.get("id", picked))
	if entry.is_empty():
		why.append(PICK)
		return false
	var id: Variant = entry["id"]
	made.assign([id])
	match action:
		&"set_detail":
			return _set_values(plan, id, payload.get("values", {payload.get("key", ""): payload.get("value")}), why, made)
		&"lock_detail":
			if _refused(why, _why_lock(entry)):
				return false
			return _write(plan, DetailRules.locked(_row_of(plan, entry), entry["id"] is String), made)
		&"unlock_detail":
			if entry["state"] != DetailRules.LOCKED:
				why.append("It isn't locked.")
				return false
			var row := DetailRules.unlocked(entry["row"])
			if not row.is_empty():
				return _write(plan, row, made)
			plan.set_details(DetailRules.without(plan.detail_rows, id), plan.next_mass_id())
			made.assign([followed(plan, id, entry["slot"])])
			return true
		&"detach_detail":
			if _refused(why, _why_detach(entry)):
				return false
			return _own_place(plan, entry, plan.detail_site().host_here(entry), 0.0, why, made)
		&"duplicate_detail":
			return _duplicate(plan, entry, why, made)
		&"remove_detail":
			return remove(plan, entry, why, made)
		&"restore_detail":
			if _refused(why, _why_restore(entry)):
				return false
			plan.set_details(DetailRules.restored(plan.detail_rows, id), plan.next_mass_id())
			made.assign([followed(plan, 0, entry["slot"])])
			return true
		&"move_detail":
			if bool(payload.get("rehost", false)):
				var there := _anywhere(plan, Catalog.item(entry["item"]), near)
				return _own_place(plan, entry, there, 0.0, why, made)
			return _move(plan, entry, float(payload.get("along", 0.0)), float(payload.get("up", 0.0)), float(payload.get("off", payload.get("out", 0.0))), why, made)
		&"rotate_detail":
			if _refused(why, _why_rotate(entry)):
				return false
			var turn := float((entry["row"] as Dictionary).get("turn_deg", 0.0)) + float(payload.get("by_deg", 45.0))
			return _set_values(plan, id, {"turn_deg": turn}, why, made)
	return false


static func _refused(why: Array, reason: String) -> bool:
	if reason.is_empty():
		return false
	why.append(reason)
	return true


static func _generates(plan: BlockPlan) -> bool:
	return not plan.detail_rules.is_empty() and float(plan.detail_rules["density"]) > 0.0


static func _set_rules(plan: BlockPlan, payload: Dictionary, why: Array) -> bool:
	var values: Dictionary = payload.get("values", {})
	if payload.has("key"):
		values = {payload["key"]: payload.get("value")}
	if payload.has("on"):
		if not bool(payload["on"]):
			values = {"density": 0.0}
		elif not _generates(plan):
			values = {"density": DetailRules.DENSITY}
	if values.has("set") and not str(values["set"]).is_empty() and not StringName(str(values["set"])) in Catalog.Decor.collections():
		why.append("There is no such set.")
		return false
	var next := DetailRules.with_rules(plan.detail_rules, values)
	if next == plan.detail_rules or (plan.detail_rules.is_empty() and float(next["density"]) <= 0.0):
		return false
	plan.set_detail_rules(next)
	return true


## The row of a detail, a new one with a number of its own while it is automatic. Not written yet.
static func _row_of(plan: BlockPlan, entry: Dictionary) -> Dictionary:
	if entry["id"] is int:
		return entry["row"]
	var row := DetailRules.make(plan.next_mass_id(), entry["item"], entry["slot"])
	if int(entry["nth"]) > 0:
		row["spot"] = int(entry["nth"])
	if entry["at"].has("bay") and entry["at"]["role"] in ["window_box", "shutter"]:
		row["opening"] = String(entry["at"]["bay"]["detail"]) # Shuffle leaves it its window.
	return row


static func _write(plan: BlockPlan, row: Dictionary, made: Array) -> bool:
	var next := maxi(plan.next_id, int(row["id"]) + 1) if DetailRules.find(plan.detail_rows, int(row["id"])).is_empty() else plan.next_id
	plan.set_details(DetailRules.with_row(plan.detail_rows, row), next)
	made.assign([int(row["id"])])
	return true


static func _set_values(plan: BlockPlan, id: Variant, values: Dictionary, why: Array, made: Array) -> bool:
	var entry: Dictionary = plan.detail_site().find(id)
	var moves := {}
	var next := {}
	var finishes := {}
	for key: Variant in values:
		if str(key) in MOVES:
			moves[str(key)] = float(values[key])
		elif str(key).begins_with("finish:"):
			finishes[str(key).trim_prefix("finish:")] = str(values[key])
		elif str(key) in ["item", "turn_deg", "text"]:
			next[str(key)] = values[key]
	if not moves.is_empty():
		var spot := _measures(entry)
		if spot.is_empty():
			why.append(str(entry["reason"]))
			return false
		return _move(plan, entry, (moves.get("along_m", spot["along_m"]) - spot["along_m"]) * float(spot["right"]), moves.get("up_m", spot["up_m"]) - spot["up_m"],
			moves.get("off_m", spot["off_m"]) - spot["off_m"], why, made)
	if entry["state"] == DetailRules.OFF and not next.has("item"):
		why.append("It was removed. Restore it or choose an item.")
		return false
	if not finishes.is_empty():
		next["finishes"] = finishes
	if next.has("item"):
		var about := Catalog.item(str(next["item"]))
		if about.is_empty() or not _suits(entry, about):
			why.append("That doesn't fit this place." if not about.is_empty() else "There is no such item.")
			return false
		next["cents"] = Catalog.cents_of(about["id"])
	if next.is_empty():
		return false
	var row := DetailRules.customized(_row_of(plan, entry), next)
	if entry["id"] is int and row == entry["row"]:
		return false
	if next.has("item") and str(next["item"]) != entry["item"]:
		row.erase("size")
		row.erase("spot")
	_write(plan, row, made)
	var there: Dictionary = plan.detail_site().find(int(row["id"]))
	if there["status"] in [AttachmentRules.LOST, Layout.DORMANT] and entry["status"] != there["status"]:
		why.append(there["reason"])
		return false
	if not (there["problem"] as Dictionary).is_empty() and (entry["problem"] as Dictionary).is_empty():
		why.append(there["problem"]["reason"])
		return false
	return true


## Whether an item can take the place of a detail.
static func _suits(entry: Dictionary, about: Dictionary) -> bool:
	if not (entry["slot"] as Dictionary).is_empty() and entry["state"] != DetailRules.DETACHED:
		return str(entry["slot"]["role"]) in about["roles"]
	var now := Catalog.item(entry["item"])
	return now.is_empty() or (Catalog.stands(now) == Catalog.stands(about) and about["mount"] != &"shutter")


## Metres of its place as the sliders show them, {} for one that stands nowhere.
static func _measures(entry: Dictionary) -> Dictionary:
	if (entry["spot"] as Dictionary).is_empty():
		return {}
	var part: Array = entry["spot"]["parts"][0]
	var wall: Dictionary = entry["spot"]["wall"]
	return {"along_m": float(part[0]), "up_m": 0.0 if is_nan(part[1]) else float(part[1]), "off_m": float(part[2]), "length": float(wall["length"]),
		"right": Layout.right_of(wall["face"]), "kind": wall["kind"]}


## `along` counts to the right as seen from in front.
static func _move(plan: BlockPlan, entry: Dictionary, along: float, up: float, off: float, why: Array, made: Array) -> bool:
	if _refused(why, _why_detach(entry)) or absf(along) + absf(up) + absf(off) < 0.001:
		return false
	var wall: Dictionary = entry["spot"]["wall"]
	var part: Array = entry["spot"]["parts"][0]
	var there := float(part[0]) + along * Layout.right_of(wall["face"])
	var host: Dictionary
	if Catalog.stands(Catalog.item(entry["item"])):
		host = plan.detail_site().host_at(Layout.point_on(wall, there, float(part[2]) + off), wall["level"], wall)
		var lift := (0.0 if is_nan(part[1]) else float(part[1])) + up
		if lift > 0.005 and host["kind"] in [AttachmentRules.WALL, AttachmentRules.ATTACHMENT]:
			host["up_m"] = snappedf(lift, DetailRules.SNAP_M)
	else:
		host = DetailRules.on_wall(AttachmentRules.wall_host(wall["sid"], wall["face"], wall["storey"], wall["length"], clampf(there, 0.0, wall["length"])),
			0.0, float(part[1]) + up)
	return _own_place(plan, entry, host, 0.0, why, made)


## Give a detail a place of its own, where it ends up after stepping aside.
static func _own_place(plan: BlockPlan, entry: Dictionary, host: Dictionary, turn: float, why: Array, made: Array) -> bool:
	if host.is_empty():
		why.append("There is no room for it.")
		return false
	var row := DetailRules.detached(_row_of(plan, entry), host)
	row.erase("spot")
	row["turn_deg"] = fposmod(_turn_on(entry) + turn, 360.0) if entry["state"] != DetailRules.PLACED and entry["state"] != DetailRules.DETACHED else float(row["turn_deg"])
	if not (entry["spot"] as Dictionary).is_empty() and not row.has("size"):
		var scale: Vector2 = entry["spot"]["parts"][0][4]
		if not scale.is_equal_approx(Vector2.ONE):
			row["size"] = [snappedf(scale.x, 0.01), snappedf(scale.y, 0.01)]
	var site := plan.detail_site()
	var there: Dictionary = site.tried(row, entry["id"])
	if there["status"] == AttachmentRules.LOST:
		why.append(there["reason"])
		return false
	if there["status"] == AttachmentRules.MOVED:
		row["host"] = site.host_here(there)
	return _write(plan, row, made)


## How it is turned now, the slot's own turn included.
static func _turn_on(entry: Dictionary) -> float:
	if (entry["spot"] as Dictionary).is_empty():
		return float((entry["row"] as Dictionary).get("turn_deg", 0.0))
	return float(entry["spot"]["parts"][0][3])


static func _duplicate(plan: BlockPlan, entry: Dictionary, why: Array, made: Array) -> bool:
	if _refused(why, _why_duplicate(entry)):
		return false
	if plan.detail_rows.size() >= DetailRules.MAX_ROWS:
		why.append(FULL)
		return false
	var site := plan.detail_site()
	var spot: Dictionary = entry["spot"]
	var part: Array = spot["parts"][0]
	var wall: Dictionary = spot["wall"]
	var about := Catalog.item(entry["item"])
	var wide: float = (about["box"] as AABB).size.x * float((part[4] as Vector2).x) + 0.08
	if absf(sin(deg_to_rad(float(part[3])))) > 0.7:
		wide = maxf(wide, (about["box"] as AABB).size.z + 0.08)
	var id := plan.next_mass_id()
	var last := "There is no room beside it."
	for steps: int in [1, -1, 2, -2, 3, -3]:
		var along := float(part[0]) + wide * steps * Layout.right_of(wall["face"])
		if along < 0.0 or (along > float(wall["length"])):
			continue
		var host: Dictionary = site.host_at(Layout.point_on(wall, along, part[2]), wall["level"], wall) if Catalog.stands(about) \
			else DetailRules.on_wall(AttachmentRules.wall_host(wall["sid"], wall["face"], wall["storey"], wall["length"], along), part[2], part[1])
		var row := DetailRules.copy_of(entry["row"] if not (entry["row"] as Dictionary).is_empty() else {"item": entry["item"]}, id, host, Catalog.cents_of(entry["item"]))
		row["turn_deg"] = fposmod(_turn_on(entry), 360.0)
		if not (part[4] as Vector2).is_equal_approx(Vector2.ONE):
			row["size"] = [snappedf(part[4].x, 0.01), snappedf(part[4].y, 0.01)]
		var there: Dictionary = site.tried(row)
		if there["status"] == AttachmentRules.LOST:
			continue
		if there["status"] == AttachmentRules.MOVED:
			row["host"] = site.host_here(there)
		return _write(plan, row, made)
	why.append(last)
	return false


## Put a new item somewhere: at `host`, else on the wall last clicked, else beside the front door.
static func add(plan: BlockPlan, id: String, host: Dictionary, near: Dictionary, why: Array, made: Array, finishes: Dictionary = {}, turn: float = 0.0) -> bool:
	var about := Catalog.item(id)
	if about.is_empty():
		why.append("There is no such item.")
		return false
	if about["mount"] == &"shutter":
		why.append("Shutters belong to a window. Select a window's shutters to change them.")
		return false
	if plan.detail_rows.size() >= DetailRules.MAX_ROWS:
		why.append(FULL)
		return false
	var site := plan.detail_site()
	if host.is_empty():
		host = _anywhere(plan, about, near)
	if host.is_empty():
		why.append("There is no room for it. Point at another place.")
		return false
	var row := DetailRules.place(plan.next_mass_id(), id, host, Catalog.cents_of(id), finishes, turn)
	var there: Dictionary = site.tried(row)
	if there["status"] == AttachmentRules.LOST:
		why.append(there["reason"])
		return false
	if there["status"] == AttachmentRules.MOVED:
		row["host"] = site.host_here(there)
	return _write(plan, row, made)


## Put something where a pointer is: the detail `id`, or a new `item` when there is none.
static func put(plan: BlockPlan, id: Variant, item: String, hit: Dictionary, turn: float, why: Array, made: Array) -> bool:
	var entry := entry_of(plan, id) if not is_none(id) else {}
	if not entry.is_empty():
		item = entry["item"]
		if _refused(why, _why_detach(entry) if entry["status"] != AttachmentRules.LOST else ""):
			return false
	var about := Catalog.item(item)
	if about.is_empty():
		why.append("There is no such item.")
		return false
	var there: Dictionary = plan.detail_site().host_under(about, hit)
	if there.has("why"):
		why.append(there["why"])
		return false
	return add(plan, item, there["host"], {}, why, made, {}, turn) if entry.is_empty() else _own_place(plan, entry, there["host"], turn, why, made)


## A free place without a pointer, {} when there is none.
static func _anywhere(plan: BlockPlan, about: Dictionary, near: Dictionary) -> Dictionary:
	if about.is_empty():
		return {}
	var site := plan.detail_site()
	var walls: Array = []
	if not near.is_empty() and int(near.get("face", -1)) in range(4):
		var wall: Dictionary = site.wall_of(int(near["sid"]), int(near["face"]), int(near.get("storey", 0)))
		if not wall.is_empty():
			walls.append([wall, BuildDetail.resolve(near, wall["length"])])
	if site.door.y == 0:
		for bay: Dictionary in site.bays:
			if bay["key"] == site.door:
				walls.append([bay["wall"], (bay["hole"] as Rect2).get_center().x])
	for bay: Dictionary in site.bays:
		walls.append([bay["wall"], (float(bay["from"]) + float(bay["to"])) * 0.5])
		if walls.size() > 40:
			break
	var box: AABB = about["box"]
	var back := -box.position.z + 0.1
	for place: Array in walls:
		var wall: Dictionary = place[0]
		for step: int in [0, 1, -1, 2, -2, 3, -3]:
			var along: float = float(place[1]) + step * 0.9
			if along < 0.0 or along > float(wall["length"]):
				continue
			for out: float in ([back, back + 0.4] if Catalog.stands(about) else [0.0]):
				var host: Dictionary = site.host_at(Layout.point_on(wall, along, out), wall["level"], wall) if Catalog.stands(about) \
					else DetailRules.on_wall(AttachmentRules.wall_host(wall["sid"], wall["face"], wall["storey"], wall["length"], along), 0.0, 1.6 - box.get_center().y)
				var there: Dictionary = site.tried(DetailRules.place(1, about["id"], host, 0))
				if there["status"] != AttachmentRules.LOST:
					return site.host_here(there)
	return {}


static func remove(plan: BlockPlan, entry: Dictionary, why: Array, made: Array) -> bool:
	if _refused(why, LOCKED if entry["state"] == DetailRules.LOCKED else ("It is removed already." if entry["state"] == DetailRules.OFF else "")):
		return false
	if entry["id"] is String:
		_write(plan, DetailRules.suppressed(_row_of(plan, entry)), made)
	else:
		plan.set_details(DetailRules.removed(plan.detail_rows, entry["id"]), plan.next_mass_id())
	made.assign([0])
	return true


# --- what is offered ----------------------------------------------------------


static func _why_lock(entry: Dictionary) -> String:
	match entry["state"]:
		DetailRules.LOCKED:
			return "It is locked already."
		DetailRules.OFF:
			return "It was removed."
		DetailRules.DETACHED, DetailRules.PLACED:
			return "It is yours already and never changes by itself."
	return ""


static func _why_detach(entry: Dictionary) -> String:
	if entry["state"] == DetailRules.LOCKED:
		return LOCKED
	if (entry["spot"] as Dictionary).is_empty():
		return str(entry["reason"]) if not str(entry["reason"]).is_empty() else "It was removed."
	if (entry["parts"] as Array).size() > 1:
		return "Shutters stay with their window."
	return ""


static func _why_duplicate(entry: Dictionary) -> String:
	if (entry["spot"] as Dictionary).is_empty():
		return str(entry["reason"]) if not str(entry["reason"]).is_empty() else "It was removed."
	return "Shutters stay with their window." if (entry["parts"] as Array).size() > 1 else ""


static func _why_restore(entry: Dictionary) -> String:
	return "You added it. There is nothing automatic to go back to." if entry["state"] == DetailRules.PLACED else ("It is automatic already." if entry["id"] is String else "")


static func _why_rotate(entry: Dictionary) -> String:
	if entry["state"] == DetailRules.LOCKED:
		return LOCKED
	if entry["state"] == DetailRules.OFF:
		return "It was removed."
	var about := Catalog.item(entry["item"])
	return "It hangs on the wall." if about.is_empty() or not Catalog.stands(about) else ""


static func _can(entry: Dictionary) -> Dictionary:
	var detach := _why_detach(entry)
	return {"lock": _why_lock(entry), "unlock": "" if entry["state"] == DetailRules.LOCKED else "It isn't locked.",
		"detach": detach if not detach.is_empty() or entry["state"] not in [DetailRules.DETACHED, DetailRules.PLACED] else "It has a place of its own already.",
		"duplicate": _why_duplicate(entry), "restore": _why_restore(entry),
		"remove": LOCKED if entry["state"] == DetailRules.LOCKED else ("It is removed already." if entry["state"] == DetailRules.OFF else ""),
		"move": detach if entry["status"] != AttachmentRules.LOST else "", "rotate": _why_rotate(entry), "replace": ""}


# --- for the HUD --------------------------------------------------------------


static func rules_info(plan: BlockPlan) -> Dictionary:
	var counts := {"auto": 0, "custom": 0, "locked": 0, "off": 0, "detached": 0, "placed": 0}
	for entry in plan.details():
		counts[COUNTED[entry["state"]]] += 1
	return {"on": _generates(plan), "density": float(plan.detail_rules.get("density", 0.0)), "set": str(plan.detail_rules.get("set", "")),
		"automatic": Catalog.set_for(plan), "sets": Catalog.sets(), "counts": counts}


static func rows(plan: BlockPlan, picked: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in plan.details():
		out.append(_line(entry, picked))
	return out


static func _line(entry: Dictionary, picked: Variant) -> Dictionary:
	var issues: Array[Dictionary] = []
	if entry["status"] == AttachmentRules.LOST:
		issues.append(DetailRules.lost_issue(entry["row"], entry["label"], entry["reason"]))
	var problem: Dictionary = entry["problem"]
	if not problem.is_empty():
		issues.append(problem.merged({"severity": AttachmentRules.ADVISORY, "target": entry["id"]}))
	return {"id": entry["id"], "item": entry["item"], "label": entry["label"], "family": entry["family"], "state": entry["state"], "status": entry["status"],
		"host_label": entry["host_label"], "reason": entry["reason"] if problem.is_empty() else problem["reason"], "issues": issues,
		"selected": typeof(picked) == typeof(entry["id"]) and picked == entry["id"]}


static func info(plan: BlockPlan, picked: Variant) -> Dictionary:
	var entry: Dictionary = plan.detail_site().find(picked) if not is_none(picked) else {}
	if entry.is_empty():
		return {}
	var out := _line(entry, picked)
	var about := Catalog.item(entry["item"])
	var row: Dictionary = entry["row"]
	out["cost_cents"] = int(row.get("cents", 0)) if entry["state"] == DetailRules.PLACED and entry["status"] != AttachmentRules.LOST else 0
	out["can"] = _can(entry)
	var items: Array[Dictionary] = []
	for one: Dictionary in Catalog.items():
		if _suits(entry, one):
			items.append({"id": one["id"], "label": one["label"], "family": one["family"], "cents": one["cents"]})
	out["items"] = items
	var slots: Array[Dictionary] = []
	for slot: Dictionary in about.get("slots", []):
		var value := str((entry["finishes"] as Dictionary).get(String(slot["id"]), ""))
		slots.append({"id": slot["id"], "label": slot["label"], "value": value, "color": entry["colours"][slot["id"]], "chosen": not value.is_empty()})
	out["slots"] = slots
	out["properties"] = _properties(entry, about)
	var matching: Array = []
	for other in plan.details():
		if other["item"] == entry["item"] and not is_same(other["id"], entry["id"]) and other["state"] != DetailRules.OFF:
			matching.append(other["id"])
	out["matching"] = matching
	return out


static func _properties(entry: Dictionary, about: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if about.is_empty() or entry["state"] == DetailRules.OFF:
		return out
	var at := _measures(entry)
	if not at.is_empty() and (entry["parts"] as Array).size() == 1 and entry["state"] != DetailRules.LOCKED and at["kind"] != AttachmentRules.GROUND:
		out.append(_slider("along_m", "Along", "m", 0.0, snappedf(at["length"], 0.1), 0.1, at["along_m"]))
		if Catalog.stands(about):
			if at["kind"] == AttachmentRules.WALL:
				out.append(_slider("off_m", "From the wall", "m", 0.0, 3.0, 0.1, at["off_m"]))
		else:
			out.append(_slider("up_m", "Height", "m", 0.0, 6.0, 0.1, at["up_m"]))
	if _why_rotate(entry).is_empty():
		out.append(_slider("turn_deg", "Turn", "°", 0.0, 345.0, 15.0, float((entry["row"] as Dictionary).get("turn_deg", 0.0))))
	if about["id"] == "house_number":
		out.append({"id": "text", "label": "Number", "kind": &"text", "unit": "", "min": 0.0, "max": 4.0, "step": 1.0, "value": entry["text"], "default": ""})
	return out


static func _slider(id: String, label: String, unit: String, low: float, high: float, step: float, value: float) -> Dictionary:
	return {"id": id, "label": label, "kind": &"slider", "unit": unit, "min": low, "max": high, "step": step, "value": value, "default": value if id != "turn_deg" else 0.0}


## Everything that can be placed.
static func shop() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for one: Dictionary in Catalog.items():
		if one["mount"] != &"shutter":
			out.append({"id": one["id"], "label": one["label"], "family": one["family"], "stands": Catalog.stands(one), "cents": one["cents"], "sets": one["sets"]})
	return out


# --- together with parts ------------------------------------------------------


## The details of copied parts and attachments. `all` as PlantEdits.copies() gives it.
static func add_copies(plan: BlockPlan, all: Dictionary) -> void:
	if not plan.detail_rows.is_empty():
		plan.detail_rows.append_array(DetailRules.copied(plan.detail_rows, all, plan.next_mass_id(), Catalog.cents_of))


## `sids` has the part, its cut-outs and every attachment on them.
static func mirror(plan: BlockPlan, sids: Dictionary, sideways: bool) -> void:
	for i in plan.detail_rows.size():
		var row: Variant = plan.detail_rows[i]
		if not DetailRules.is_usable(row):
			continue
		var on: Dictionary = row["slot"] if row["state"] in DetailRules.IN_SLOT else row["host"]
		if not sids.has(int(on.get("sid", -1))):
			continue
		var depth := (sids[int(on["sid"])] as Vector2).y
		row = DetailRules.mirrored(row, sideways)
		if row.get("host") is Dictionary and row["host"]["kind"] == AttachmentRules.ROOF and not sideways and row["state"] not in DetailRules.IN_SLOT:
			row["host"]["across_m"] = snappedf(depth - float(row["host"]["across_m"]), DetailRules.SNAP_M)
		plan.detail_rows[i] = row


## What stands in the garden, away from every wall, when the whole building is mirrored.
static func mirror_ground(plan: BlockPlan, sideways: bool, about: float) -> void:
	for i in plan.detail_rows.size():
		var row: Variant = plan.detail_rows[i]
		if not DetailRules.is_usable(row) or row["state"] in DetailRules.IN_SLOT or row["host"]["kind"] != AttachmentRules.GROUND:
			continue
		row = DetailRules.mirrored(row, sideways)
		var host: Dictionary = row["host"]
		var at := "x_m" if sideways else "z_m"
		host[at] = snappedf(about * 2.0 - float(host[at]), DetailRules.SNAP_M)
		var turn := posmod(int(host.get("turn", 0)), 4)
		if (turn % 2 == 1) == sideways:
			host["turn"] = (turn + 2) % 4
		plan.detail_rows[i] = row


## Remember where things are while the plan has no parts to name.
static func hold(plan: BlockPlan) -> void:
	for row: Variant in plan.detail_rows:
		if not DetailRules.is_usable(row):
			continue
		var held := {}
		for name: String in ["slot", "host"]:
			if row.get(name) is Dictionary:
				var spot := _held(plan, row[name])
				if not spot.is_empty():
					held[name] = spot
		if not held.is_empty():
			row["held"] = held


static func _held(plan: BlockPlan, on: Dictionary) -> Dictionary:
	if str(on.get("kind", "wall")) not in [AttachmentRules.WALL, AttachmentRules.ROOF]:
		return {}
	var frame := plan.frame_of(int(on["sid"]))
	if frame.is_empty():
		return {}
	var level := int(frame["base"]) + int(on["storey"])
	if str(on.get("kind", "")) == AttachmentRules.ROOF:
		return {"x_m": float(frame["x"]) + BuildDetail.resolve(on, frame["w"]), "z_m": float(frame["z"]) + float(on["across_m"]), "level": level, "face": BlockPlan.DIR_UP}
	var dir := int(on["face"])
	var at := Layout.point_on({"face": dir, "start": float(frame["x"] if dir % 2 == 0 else frame["z"]), "line": Layout.Platform.Rules.wall_line(frame, dir)},
		BuildDetail.resolve(on, BlockPlan.side_length(frame, dir)), 0.0)
	return {"x_m": at.x, "z_m": at.y, "level": level, "face": dir}


static func rebind(plan: BlockPlan) -> void:
	for row: Variant in plan.detail_rows:
		if not DetailRules.is_usable(row) or not row.get("held") is Dictionary:
			continue
		var held: Dictionary = row["held"]
		row.erase("held")
		for name: String in held:
			_bind(plan, row[name], held[name])


static func _bind(plan: BlockPlan, on: Dictionary, held: Dictionary) -> void:
	var dir := int(held["face"])
	var at := Vector2(float(held["x_m"]), float(held["z_m"]))
	var inside := plan.cell_at(at - (Vector2(BlockPlan.DIRS[dir]) * 0.1 if dir < 4 else Vector2.ZERO))
	var cell := Vector3i(inside.x, int(held["level"]), inside.y)
	var mass := plan.mass_of(cell)
	if mass.is_empty():
		on["sid"] = 0
		return
	var place: Dictionary
	if dir > 3:
		place = AttachmentRules.roof_host(int(mass["id"]), cell.y - int(mass["base"]), float(mass["w"]), at.x - float(mass["x"]), at.y - float(mass["z"]))
	else:
		var frame := plan.frame_at(cell, dir)
		place = AttachmentRules.wall_host(int(frame["id"]), dir, cell.y - int(frame["base"]), BlockPlan.side_length(frame, dir),
			at[dir % 2] - float(frame["x"] if dir % 2 == 0 else frame["z"]))
	if not on.has("kind"):
		place.erase("kind")
	on.merge(place, true)


## Give the rows of a part that was split to the pieces that have their walls now. `move` is
## PartSplitter's own rule for one wall row.
static func split(plan: BlockPlan, frames: Dictionary, move: Callable) -> void:
	for row: Variant in plan.detail_rows:
		if not DetailRules.is_usable(row):
			continue
		for name: String in ["slot", "host"]:
			var on: Variant = row.get(name)
			if on is Dictionary and str(on.get("kind", "wall")) == AttachmentRules.WALL and frames.has(int(on.get("sid", 0))):
				move.call(on, frames[int(on["sid"])])
