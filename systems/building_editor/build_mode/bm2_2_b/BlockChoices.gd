extends RefCounted
## Build mode BM2.2: the player's style choices on a block plan. Every function changes
## the plan it is given (a trial) and returns whether there was anything to act on; the
## session turns that into a preview or one undo step.
##
## `target` is {"scope": &"building" | &"part" | &"surface", "part": id, "surface": place},
## where a place is what BlockPlan.place_of() returns, or a roof as {sid, face 4}.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Matching := preload("res://systems/building_editor/build_mode/bm9_1_b/Matching.gd")
const ACTIONS: Array[StringName] = [
	&"set_family", &"choose", &"shuffle", &"lock", &"unlock", &"restore_automatic", &"match_selection",
]
const SCOPES: Array[StringName] = [&"building", &"part", &"surface"]
## Fields one wall bay can have; `size` is only written by an import.
const PLACE_FIELDS: Array[StringName] = [&"detail", &"entry", &"wall", &"accent"]
## Shapes of one door; without a choice the family or the path decides.
const ENTRIES: Array[StringName] = [&"single", &"double", &"arch"]
const ROOF_FIELDS: Array[StringName] = [&"roof", &"pitch", &"overhang", &"gables", &"roof_finish"]
const LABELS := {
	&"wall": "Walls", &"roof_finish": "Roof finish", &"foundation": "Foundation", &"trim": "Trim", &"frame": "Window frames",
	&"accent": "Doors and shutters", &"roof": "Roof shape", &"pitch": "Roof pitch", &"overhang": "Overhang", &"gables": "Gables", &"windows": "Windows",
	&"spacing": "Window spacing", &"entrance": "Entrance", &"extras": "Details", &"drainage": "Gutters and pipes",
	&"lights": "Outside lights", &"detail": "Opening", &"entry": "Door shape",
}
const FACES: Array[String] = ["Front wall", "Right wall", "Back wall", "Left wall"]


static func apply(plan: BlockPlan, action: StringName, payload: Dictionary, target: Dictionary) -> bool:
	plan.to_masses()
	var field := StringName(str(payload.get("field", "")))
	match action:
		&"set_family":
			return set_family(plan, StringName(str(payload.get("value", ""))), target)
		&"choose" when payload.get("values") is Dictionary:
			# Several fields at once, as a saved palette has them.
			var done := false
			for name: Variant in payload["values"]:
				var one := payload.duplicate()
				one.erase("values")
				one.merge({"field": name, "value": payload["values"][name]}, true)
				done = apply(plan, action, one, target) or done
			return done
		&"choose" when str(payload.get("scope", "")) == "matching":
			return accepts(field, payload.get("value")) and Matching.choose(plan, field, payload["value"], payload.get("like"))
		&"choose":
			return choose(plan, field, payload.get("value"), str(payload.get("state", BuildDetail.CUSTOM)), target)
		&"shuffle":
			return shuffle(plan, target)
		&"lock":
			return lock(plan, field, target)
		&"unlock":
			return unlock(plan, field, target)
		&"restore_automatic":
			return restore(plan, field, target)
		&"match_selection":
			return match_selection(plan, target)
	return false


# --- targets ------------------------------------------------------------------


static func _on_roof(target: Dictionary) -> bool:
	return target["scope"] == &"surface" and int((target["surface"] as Dictionary).get("face", -1)) == BuildDetail.FACE_ROOF


## The parts a target covers.
static func parts_of(plan: BlockPlan, target: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match StringName(target["scope"]):
		&"building":
			out.assign(plan.masses)
		&"part", &"surface":
			var id := int(target["part"])
			if target["scope"] == &"surface":
				id = int((target["surface"] as Dictionary).get("sid", 0))
			# A wall of a cut-out belongs to the part it is cut from.
			var index := int(plan.frame_of(id).get("index", -1))
			if index >= 0:
				out.append(plan.masses[index])
	return out


## The wall bay a surface target is on now, or y -1.
static func _bay(plan: BlockPlan, target: Dictionary) -> Vector4i:
	var place: Dictionary = target["surface"]
	return Vector4i(0, -1, 0, 0) if place.is_empty() or int(place["face"]) > 3 else plan.face_of(place)


static func _is_part_row(row: Variant, sid: int, field: String = "") -> bool:
	return BuildDetail.is_usable(row) and int(row["sid"]) == sid and int(row["face"]) == BuildDetail.FACE_PART \
		and (field.is_empty() or str(row["field"]) == field)


## Rows a target covers, part-wide and single bays alike.
static func rows_in(plan: BlockPlan, target: Dictionary, field: StringName = &"") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if target["scope"] == &"surface" and not _on_roof(target):
		var key := _bay(plan, target)
		var here: Dictionary = plan.placed_at(Vector3i(key.x, key.y, key.z), key.w) if key.y >= 0 else {}
		for name: String in here:
			if field == &"" or name == String(field):
				out.append(here[name])
		return out
	var ids: Array[int] = []
	for mass in parts_of(plan, target):
		ids.append(int(mass["id"]))
		if mass.has("cuts"):
			ids.append_array(BlockPlan.Cuts.ids(mass))
	if target["scope"] == &"building":
		ids.append(BuildDetail.SID_BUILDING)
	for row: Variant in plan.overrides:
		if not BuildDetail.is_usable(row) or not int(row["sid"]) in ids or (field != &"" and str(row["field"]) != String(field)):
			continue
		if _on_roof(target) and not (int(row["face"]) == BuildDetail.FACE_PART and StringName(str(row["field"])) in ROOF_FIELDS):
			continue
		if field == &"" and str(row["field"]) == "size":
			continue # An imported opening's exact size goes with its own bay only.
		out.append(row)
	return out


static func drop_rows(plan: BlockPlan, rows: Array[Dictionary]) -> void:
	# By identity: two equal rows are still two rows.
	plan.overrides = plan.overrides.filter(func(row: Variant) -> bool:
		for gone in rows:
			if row is Dictionary and is_same(row, gone):
				return false
		return true)


## Write one part-wide choice, replacing the one that is there.
static func set_part(plan: BlockPlan, sid: int, field: String, value: Variant, state: String, was_auto: bool = false) -> void:
	for row: Variant in plan.overrides:
		if _is_part_row(row, sid, field):
			row["value"] = value
			row["state"] = state
			if was_auto:
				row["was"] = "auto"
			else:
				(row as Dictionary).erase("was")
			return
	var made := BuildDetail.make(sid, BuildDetail.FACE_PART, 0, {}, field, value, state)
	if was_auto:
		made["was"] = "auto"
	plan.overrides.append(made)


static func set_place(plan: BlockPlan, key: Vector4i, field: String, value: Variant, state: String, was_auto: bool = false) -> void:
	var cell := Vector3i(key.x, key.y, key.z)
	var row: Dictionary = plan.placed_at(cell, key.w).get(field, {})
	if row.is_empty():
		var place := plan.place_of(cell, key.w)
		row = BuildDetail.make(place["sid"], key.w, place["storey"], place, field, value, state)
		plan.overrides.append(row)
	row["value"] = value
	row["state"] = state
	if was_auto:
		row["was"] = "auto"
	else:
		row.erase("was")


## Before the grid or the rules change: every old hand-set face of the building keeps its
## place in metres, whichever part the edit is about.
static func convert_all(plan: BlockPlan) -> void:
	var held := plan.masses.any(func(mass: Dictionary) -> bool: return not (mass["faces"] as Dictionary).is_empty())
	if not held:
		return
	for mass in plan.masses:
		convert_faces(plan, mass)
	plan.rebuild_cells()


## Old hand-set faces become rows, against the grid as it is before the edit (BM2.1 §6).
static func convert_faces(plan: BlockPlan, mass: Dictionary) -> void:
	var old: Dictionary = mass["faces"]
	if old.is_empty():
		return
	var span := plan.mass_cells(mass)
	var keys := old.keys()
	keys.sort()
	for key: String in keys:
		var bits := key.split(":")
		if bits.size() != 3 or int(bits[0]) < 0 or int(bits[0]) > 3:
			continue
		var dir := int(bits[0])
		var first := span[0] if dir % 2 == 0 else span[2]
		var last := span[1] if dir % 2 == 0 else span[3]
		var length := BlockPlan.side_length(mass, dir)
		var line := first + int(bits[2])
		var centre := (int(bits[2]) + 0.5) * BuildDetail.SLOT
		var cell := Vector3i(line, int(bits[1]), span[2] if dir == 0 else span[3])
		if dir % 2 == 1:
			cell = Vector3i(span[1] if dir == 1 else span[0], int(bits[1]), line)
		var owner := plan.mass_of(cell)
		if line <= last and not owner.is_empty() and not is_same(owner, mass) and plan.shows_wall(cell, dir):
			# Another part has this wall now, and the choice shows on it.
			var there := plan.place_of(cell, dir)
			plan.overrides.append(BuildDetail.make(there["sid"], dir, there["storey"], there, "detail", str(old[key])))
			continue
		if line <= last:
			var lines := plan.xs if dir % 2 == 0 else plan.zs
			centre = (BlockPlan.line(lines, line) + BlockPlan.line(lines, line + 1)) * 0.5 - float(mass["x"] if dir % 2 == 0 else mass["z"])
		var place := BuildDetail.anchor(length, centre) if centre <= length else {"from": BuildDetail.FROM_START, "at_m": centre}
		plan.overrides.append(BuildDetail.make(int(mass["id"]), dir, int(bits[1]) - int(mass["base"]), place, "detail", str(old[key])))
	mass["faces"] = {}


# --- actions ------------------------------------------------------------------


static func set_family(plan: BlockPlan, family: StringName, target: Dictionary) -> bool:
	if not family in Styles.ids():
		return false
	var chosen := parts_of(plan, target)
	if chosen.is_empty():
		return false
	convert_all(plan)
	if plan.gen == BuildDetail.RULES_LEGACY:
		# The other parts keep their old look, automatic details included.
		for mass in plan.masses:
			mass["gen"] = BuildDetail.RULES_LEGACY
	for mass in chosen:
		mass.erase("gen")
		mass["family"] = String(family)
		mass["style"] = String(Styles.to_style(family))
	plan.gen = maxi(plan.gen, BuildDetail.RULES_LATEST)
	if chosen.size() == plan.masses.size():
		plan.family = family
		plan.style = Styles.to_style(family)
		var shape := Styles.form(family)
		plan.facade = shape["facade"]
		if plan.heights.is_empty():
			plan.ground_height = shape["ground"]
			plan.story_height = shape["upper"]
	plan.rebuild_cells()
	return true


static func _is_material(id: StringName) -> bool:
	if Styles.Manifest.MATERIALS.has(id) or BuildingMaterials.ALBEDO.has(id):
		return true
	var bits := String(id).split("|")
	return bits.size() == 2 and BuildingMaterials.PAINTED_FINISHES.has(StringName(bits[0])) and BuildingMaterials.ALBEDO.has(StringName(bits[1]))


static func accepts(field: StringName, value: Variant) -> bool:
	if value == null:
		return false
	match field:
		&"pitch", &"gables", &"overhang":
			return value is int or value is float
		&"drainage", &"lights":
			return value is bool
		&"roof":
			return StringName(str(value)) in BlockPlan.ROOFS
		&"windows":
			return StringName(str(value)) in BlockMass.WINDOWS
		&"spacing":
			return StringName(str(value)) in BlockMass.SPACINGS
		&"entrance":
			return StringName(str(value)) in Styles.ENTRANCES
		&"extras":
			return StringName(str(value)) in Styles.EXTRAS
		&"detail":
			return StringName(str(value)) in BlockPlan.DETAILS
		&"entry":
			return StringName(str(value)) in ENTRIES
	return field in Styles.MATERIAL_FIELDS and _is_material(StringName(str(value)))


static func choose(plan: BlockPlan, field: StringName, value: Variant, state: String, target: Dictionary) -> bool:
	var hiding := state == BuildDetail.OFF
	if hiding:
		if not (field in Styles.TOGGLES or field == &"detail"):
			return false
		value = false if field in Styles.TOGGLES else "blank"
	elif not accepts(field, value):
		return false
	if value is StringName:
		value = String(value)
	if field in Styles.TOGGLES:
		state = BuildDetail.CUSTOM if value else BuildDetail.OFF
	if target["scope"] == &"surface" and not _on_roof(target):
		var key := _bay(plan, target)
		if key.y < 0 or not field in PLACE_FIELDS:
			return false
		var cell := Vector3i(key.x, key.y, key.z)
		if field == &"entry" and plan.detail_at(cell, key.w, plan.auto_door()) != &"door":
			return false
		if field in [&"detail", &"entry"] and not plan.link_at(cell, key.w).is_empty():
			# The player's word goes over a door a path made.
			_yield_link(plan, plan.link_at(cell, key.w), field, value)
			if field == &"entry":
				plan.rebuild_cells()
				return true
		if field == &"detail" and StringName(str(value)) == &"garden_door" and key.y > 0 and not BlockPlan.Sets.can_step_out(plan, key):
			return false
		var held: Dictionary = plan.placed_at(cell, key.w).get(String(field), {})
		set_place(plan, key, String(field), value, BuildDetail.LOCKED if held.get("state") == BuildDetail.LOCKED else state)
		if field == &"detail":
			# The exact size belonged to the opening that was here.
			drop_rows(plan, rows_in(plan, target, &"size"))
		plan.rebuild_cells()
		return true
	if not field in Styles.PART_FIELDS:
		return false
	var chosen := parts_of(plan, target).filter(func(mass: Dictionary) -> bool: return plan.is_styled(mass))
	if chosen.is_empty():
		return false
	var whole: bool = target["scope"] == &"building" and chosen.size() == plan.masses.size()
	if whole:
		# A part's own choice would hide the new one; only a locked one may.
		drop_rows(plan, rows_in(plan, target, field).filter(func(row: Dictionary) -> bool:
			return int(row["face"]) == BuildDetail.FACE_PART and int(row["sid"]) != 0 and row["state"] != BuildDetail.LOCKED))
		set_part(plan, BuildDetail.SID_BUILDING, String(field), value, state)
	else:
		for mass in chosen:
			var held: Dictionary = Styles.part_rows(plan, int(mass["id"])).get(String(field), {})
			var keeps: bool = held.get("state") == BuildDetail.LOCKED and int(held["sid"]) != 0
			set_part(plan, int(mass["id"]), String(field), value, BuildDetail.LOCKED if keeps else state)
	plan.rebuild_cells()
	return true


## A door that follows a path gets a shape or another opening by hand. The link stays, so
## the path is not asked again: as the player's own, or switched off.
static func _yield_link(plan: BlockPlan, link: Dictionary, field: StringName, value: Variant) -> void:
	var id := int(link["id"])
	var rows: Array = plan.links.duplicate(true)
	if field == &"entry":
		var kind := "door" if str(value) == "single" else str(value)
		var done := BlockPlan.Links.act(plan, rows, id, LinkRules.VARIANT, kind)
		plan.set_links(done["rows"])
		return
	if str(value) == "door":
		return
	var unlocked := LinkRules.act(rows, id, LinkRules.UNLOCK)
	var done := LinkRules.act(unlocked["rows"] if unlocked["ok"] else rows, id, LinkRules.DISABLE)
	plan.set_links(done["rows"])


static func _next_seed(from: int, sid: int, salt: StringName) -> int:
	var next := BuildDetail.roll(from, sid, 0, 0, 0, salt) % 997 + 1
	return next if next != from else next % 997 + 1


static func shuffle(plan: BlockPlan, target: Dictionary) -> bool:
	if target["scope"] == &"surface" and not _on_roof(target):
		var key := _bay(plan, target)
		if key.y < 0 or not plan.is_styled(plan.mass_of(Vector3i(key.x, key.y, key.z))):
			return false
		var here := plan.placed_at(Vector3i(key.x, key.y, key.z), key.w)
		if here.has("detail") or (here.get("roll", {}) as Dictionary).get("state") == BuildDetail.LOCKED:
			return false
		var cell := Vector3i(key.x, key.y, key.z)
		var shown := plan.detail_at(cell, key.w, plan.auto_door())
		if shown == &"door":
			return false
		var seed_here := int(here["roll"]["value"]) if here.has("roll") else plan.seed_value
		# A new roll that shows the same window would look like a dead button.
		for attempt in 12:
			seed_here = _next_seed(seed_here, attempt, &"bay")
			set_place(plan, key, "roll", seed_here, BuildDetail.CUSTOM)
			plan.rebuild_cells()
			if plan.detail_at(cell, key.w, plan.auto_door()) != shown:
				break
		return true
	if target["scope"] == &"building":
		convert_all(plan)
		for mass in plan.masses:
			mass.erase("gen")
		plan.gen = maxi(plan.gen, BuildDetail.RULES_LATEST)
		plan.seed_value = plan.seed_value % 997 + 1
		drop_rows(plan, rows_in(plan, target, &"roll").filter(func(row: Dictionary) -> bool: return row["state"] == BuildDetail.CUSTOM))
		plan.rebuild_cells()
		return true
	var done := false
	for mass in parts_of(plan, target):
		if not plan.is_styled(mass):
			continue
		var held: Dictionary = Styles.part_rows(plan, int(mass["id"])).get("roll", {})
		if held.get("state") == BuildDetail.LOCKED:
			continue
		set_part(plan, int(mass["id"]), "roll", _next_seed(int(plan.look_of(mass)["seed"]), int(mass["id"]), &"part"), BuildDetail.CUSTOM)
		done = true
	plan.rebuild_cells()
	return done


static func lock(plan: BlockPlan, field: StringName, target: Dictionary) -> bool:
	if target["scope"] == &"surface" and not _on_roof(target):
		var key := _bay(plan, target)
		if key.y < 0:
			return false
		var name := &"detail" if field == &"" else field
		if not name in PLACE_FIELDS:
			return false
		var cell := Vector3i(key.x, key.y, key.z)
		var own := plan.placed_at(cell, key.w)
		if not own.has(String(name)):
			set_place(plan, key, String(name), String(value_at(plan, key, name)), BuildDetail.LOCKED, true)
		elif own[String(name)]["state"] == BuildDetail.LOCKED:
			return false
		else:
			own[String(name)]["state"] = BuildDetail.LOCKED
		plan.rebuild_cells()
		return true
	var done := false
	for mass in parts_of(plan, target):
		if not plan.is_styled(mass):
			continue
		var id := int(mass["id"])
		var look := plan.look_of(mass)
		var rows := Styles.part_rows(plan, id)
		var wanted: Array[StringName] = Styles.PART_FIELDS.duplicate()
		if _on_roof(target):
			wanted = ROOF_FIELDS.duplicate()
		if field != &"":
			wanted = [field]
		for name in wanted:
			if not name in Styles.PART_FIELDS or look["states"][name] == BuildDetail.LOCKED:
				continue
			var value: Variant = look[name]
			set_part(plan, id, String(name), String(value) if value is StringName else value, BuildDetail.LOCKED, not rows.has(String(name)))
			done = true
		if field == &"" and not _on_roof(target):
			if (rows.get("roll", {}) as Dictionary).get("state") != BuildDetail.LOCKED:
				set_part(plan, id, "roll", look["seed"], BuildDetail.LOCKED, not rows.has("roll"))
				done = true
			for row in rows_in(plan, {"scope": &"part", "part": id, "surface": {}}):
				if int(row["face"]) >= 0 and row["state"] == BuildDetail.CUSTOM:
					row["state"] = BuildDetail.LOCKED
					done = true
	plan.rebuild_cells()
	return done


static func unlock(plan: BlockPlan, field: StringName, target: Dictionary) -> bool:
	var gone: Array[Dictionary] = []
	var done := false
	for row in rows_in(plan, target, field):
		if row["state"] != BuildDetail.LOCKED:
			continue
		done = true
		if row.get("was") == "auto":
			gone.append(row)
		else:
			# A hidden detail was off before it was locked.
			row["state"] = BuildDetail.OFF if StringName(str(row["field"])) in Styles.TOGGLES and row["value"] == false else BuildDetail.CUSTOM
	drop_rows(plan, gone)
	plan.rebuild_cells()
	return done


static func restore(plan: BlockPlan, field: StringName, target: Dictionary) -> bool:
	var narrow: bool = target["scope"] == &"surface" and not _on_roof(target)
	if target["scope"] != &"building" and not narrow:
		_push_down(plan, field, target)
	var also_locked: bool = field != &"" or target["scope"] == &"surface"
	var gone := rows_in(plan, target, field).filter(func(row: Dictionary) -> bool:
		return also_locked or row["state"] != BuildDetail.LOCKED)
	if narrow and field == &"":
		gone = gone.filter(func(row: Dictionary) -> bool: return str(row["field"]) != "size")
	if gone.is_empty():
		return false
	drop_rows(plan, _with_sizes(plan, gone))
	plan.rebuild_cells()
	return true


## `rows` and the imported sizes of the openings among them: a size goes with its opening.
static func _with_sizes(plan: BlockPlan, rows: Array[Dictionary]) -> Array[Dictionary]:
	var out := rows.duplicate()
	for row: Variant in plan.overrides:
		if BuildDetail.is_usable(row) and str(row["field"]) == "size" \
				and rows.any(func(gone: Dictionary) -> bool: return str(gone["field"]) == "detail" and BlockPlan.same_place(gone, row)):
			out.append(row)
	return out


## A building-wide choice becomes one of each other part, so taking it off this part
## leaves the rest as it is.
static func _push_down(plan: BlockPlan, field: StringName, target: Dictionary) -> void:
	var mine: Array[int] = []
	for mass in parts_of(plan, target):
		mine.append(int(mass["id"]))
	var wide: Array[Dictionary] = []
	for row: Variant in plan.overrides:
		if _is_part_row(row, BuildDetail.SID_BUILDING) and (field == &"" or str(row["field"]) == String(field)) \
				and (not _on_roof(target) or StringName(str(row["field"])) in ROOF_FIELDS):
			wide.append(row)
	for row in wide:
		for mass in plan.masses:
			var id := int(mass["id"])
			if id in mine and row["state"] != BuildDetail.LOCKED:
				continue
			var own := plan.overrides.any(func(other: Variant) -> bool: return _is_part_row(other, id, str(row["field"])))
			if not own:
				var copy := row.duplicate(true)
				copy["sid"] = id
				plan.overrides.append(copy)
	drop_rows(plan, wide)


static func match_selection(plan: BlockPlan, target: Dictionary) -> bool:
	if target["scope"] == &"surface" and not _on_roof(target):
		var key := _bay(plan, target)
		if key.y < 0:
			return false
		var cell := Vector3i(key.x, key.y, key.z)
		var mass := plan.mass_of(cell)
		var door := plan.auto_door()
		var shown := String(plan.detail_at(cell, key.w, door))
		if shown == "door":
			return false
		var span := plan.mass_cells(mass)
		var done := false
		for level in range(int(mass["base"]), int(mass["base"]) + int(mass["floors"])):
			if (level == 0) != (key.y == 0):
				continue
			for i in range(span[0], span[1] + 1) if key.w % 2 == 0 else range(span[2], span[3] + 1):
				var at := Vector4i(i if key.w % 2 == 0 else key.x, level, key.z if key.w % 2 == 0 else i, key.w)
				var there := Vector3i(at.x, at.y, at.z)
				if at == key or at == door or not plan.shows_wall(there, key.w) or not is_same(plan.mass_of(there), mass):
					continue
				var held: Dictionary = plan.placed_at(there, key.w).get("detail", {})
				if held.get("state") == BuildDetail.LOCKED or String(plan.detail_at(there, key.w, door)) in [shown, "door"]:
					continue
				if not held.is_empty():
					drop_rows(plan, _with_sizes(plan, [held]).filter(func(row: Dictionary) -> bool: return not is_same(row, held)))
				set_place(plan, at, "detail", shown, BuildDetail.CUSTOM)
				done = true
		plan.rebuild_cells()
		return done
	var chosen := parts_of(plan, target)
	if chosen.is_empty() or plan.masses.size() < 2:
		return false
	var source := chosen[0]
	var from := int(source["id"])
	var rows := Styles.part_rows(plan, from)
	convert_all(plan)
	for mass in plan.masses:
		var id := int(mass["id"])
		if id == from:
			continue
		for key in BlockMass.LOOK_KEYS:
			mass[key] = source[key]
		for key: String in ["family", "gen"]:
			if source.has(key):
				mass[key] = source[key]
			else:
				mass.erase(key)
		var stale: Array[Dictionary] = []
		for row: Variant in plan.overrides:
			if _is_part_row(row, id) and row["state"] != BuildDetail.LOCKED:
				stale.append(row)
		drop_rows(plan, stale)
		for field: String in rows:
			var row: Dictionary = rows[field]
			if int(row["sid"]) == 0 or plan.overrides.any(func(other: Variant) -> bool: return _is_part_row(other, id, field)):
				continue
			set_part(plan, id, field, row["value"], BuildDetail.OFF if row["state"] == BuildDetail.OFF else BuildDetail.CUSTOM)
	plan.rebuild_cells()
	return true


# --- what the HUD shows -------------------------------------------------------


static func value_at(plan: BlockPlan, key: Vector4i, field: StringName) -> StringName:
	var cell := Vector3i(key.x, key.y, key.z)
	match field:
		&"detail":
			return plan.detail_at(cell, key.w, plan.auto_door())
		&"wall":
			return plan.wall_material_of(cell, key.w)
		&"entry":
			var shape := plan.entry_at(cell, key.w)
			if shape != &"":
				return shape
			return &"double" if float(plan.opening_at(cell, key.w, &"door").get("width", 1.0)) > 1.35 else &"single"
	var own: Dictionary = plan.placed_at(cell, key.w).get(String(field), {})
	if not own.is_empty():
		return StringName(str(own["value"]))
	var look := plan.look_of(plan.mass_of(cell))
	return StringName(str(look.get(field, plan.mass_of(cell).get(String(field), ""))))


static func family_of(plan: BlockPlan, target: Dictionary) -> StringName:
	var found: StringName = &""
	var first := true
	for mass in parts_of(plan, target):
		var here := StringName(str(mass.get("family", ""))) if plan.is_styled(mass) else &""
		if not first and here != found:
			return &"mixed"
		found = here
		first = false
	return found


static func surface_info(plan: BlockPlan, place: Dictionary) -> Dictionary:
	var frame := plan.frame_of(int(place["sid"])) if not place.is_empty() else {}
	if frame.is_empty():
		return {}
	if int(place["face"]) == BuildDetail.FACE_ROOF:
		return {"part": int(place["sid"]), "face": 4, "storey": 0, "label": "Roof", "detail": &"", "state": "auto"}
	var key := plan.face_of(place)
	if key.y < 0:
		return {}
	var row := plan.detail_row(Vector3i(key.x, key.y, key.z), key.w, value_at(plan, key, &"detail"))
	return {"part": int(place["sid"]), "face": key.w, "storey": int(place["storey"]),
		"label": "%s, floor %d" % [FACES[key.w] if not frame["cut"] else "Cut-out wall", key.y + 1], "detail": value_at(plan, key, &"detail"),
		"state": str(row.get("state", "auto"))}


static func counts(plan: BlockPlan, target: Dictionary) -> Dictionary:
	var out := {"custom": 0, "locked": 0}
	for row in rows_in(plan, target):
		if str(row["field"]) == "size":
			continue
		out["locked" if row["state"] == BuildDetail.LOCKED else "custom"] += 1
	return out


## One row per thing the scope can choose; see BM2.2.interface.md section 3.
static func choice_rows(plan: BlockPlan, target: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if target["scope"] == &"surface" and not _on_roof(target):
		var key := _bay(plan, target)
		if key.y < 0:
			return out
		var cell := Vector3i(key.x, key.y, key.z)
		var styled := plan.is_styled(plan.mass_of(cell))
		var family := StringName(str(plan.mass_of(cell).get("family", "")))
		for field in PLACE_FIELDS:
			if field == &"accent" and not styled:
				continue
			if field == &"entry" and value_at(plan, key, &"detail") != &"door":
				continue
			var row: Dictionary = plan.placed_at(cell, key.w).get(String(field), {})
			if field == &"detail":
				row = plan.detail_row(cell, key.w, value_at(plan, key, field))
			if field in [&"detail", &"entry"] and not plan.link_at(cell, key.w).is_empty():
				row = plan.link_at(cell, key.w)
			out.append(_row(field, value_at(plan, key, field), str(row.get("state", "auto")), family, key.y == 0))
		return out
	var chosen := parts_of(plan, target).filter(func(mass: Dictionary) -> bool: return plan.is_styled(mass))
	if chosen.is_empty():
		return out
	for field in Styles.PART_FIELDS:
		if (field == &"gables" and target["scope"] == &"building") or (_on_roof(target) and not field in ROOF_FIELDS):
			continue
		if field == &"overhang" and not chosen.any(func(mass: Dictionary) -> bool: return Styles.has_eaves(mass, plan.look_of(mass))):
			continue
		var look := plan.look_of(chosen[0])
		var state: String = look["states"][field]
		for mass: Dictionary in chosen:
			if plan.look_of(mass)["states"][field] != state or plan.look_of(mass)[field] != look[field]:
				state = "mixed"
		out.append(_row(field, look[field], state, look["family"], true))
	return out


static func _row(field: StringName, value: Variant, state: String, family: StringName, ground: bool) -> Dictionary:
	var out := {"field": String(field), "label": LABELS[field], "kind": "choice", "value": value, "state": state,
		"options": [], "can_hide": field in Styles.TOGGLES}
	if field in Styles.MATERIAL_FIELDS:
		out["kind"] = "material"
		var slot := &"roof" if field == &"roof_finish" else field
		var ids: Array[StringName] = Styles.Manifest.slot_choices(family, slot)
		var plain := BlockPlan.ROOF_COLORS if field == &"roof_finish" else BlockPlan.PAINTS
		for id in plain:
			ids.append(id)
		if not StringName(str(value)) in ids:
			ids.push_front(StringName(str(value)))
		for id in ids:
			out["options"].append({"id": id, "label": material_label(id), "color": BuildingMaterials.swatch(id)})
		return out
	match field:
		&"pitch":
			out["kind"] = "range"
			out["min"] = BlockMass.PITCH_MIN
			out["max"] = BlockMass.PITCH_MAX
			return out
		&"overhang":
			out["kind"] = "range"
			out["min"] = 0.0
			out["max"] = Styles.OVERHANG_MAX
			return out
		&"drainage", &"lights":
			out["kind"] = "toggle"
			return out
	var ids: Array = []
	match field:
		&"roof":
			ids = BlockPlan.ROOFS
		&"windows":
			ids = BlockMass.WINDOWS
		&"spacing":
			ids = BlockMass.SPACINGS
		&"entrance":
			ids = Styles.ENTRANCES
		&"extras":
			ids = Styles.EXTRAS
		&"detail":
			ids = BlockPlan.DETAILS.filter(func(id: StringName) -> bool:
				return id != &"balcony" if ground else id != &"shop")
		&"entry":
			ids = ENTRIES
	for id: StringName in ids:
		out["options"].append({"id": id, "label": String(id).capitalize()})
	return out


static func material_label(id: StringName) -> String:
	var info: Dictionary = Styles.Manifest.material_info(id)
	if not info.is_empty():
		return info["label"]
	return String(id).trim_prefix("paint_").trim_prefix("roof_").replace("|paint_", " ").capitalize()
