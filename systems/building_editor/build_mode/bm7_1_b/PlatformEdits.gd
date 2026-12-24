extends RefCounted
## Build mode BM7.1: what a player does with a deck, porch or balcony, on a trial plan, and
## what the HUD shows about them. Every function says in `why` when it can't.

const Rules := preload("res://systems/building_editor/build_mode/bm7_1_b/Platforms.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Edits := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeEdits.gd")
const Cuts := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeCuts.gd")
const Trellises := preload("res://systems/building_editor/build_mode/bm8_1_b/Trellises.gd")

## Those that change the plan; selecting and arming the tool are the session's.
const ACTIONS: Array[StringName] = [
	&"add_attachment", &"set_attachment", &"set_attachment_preset", &"set_attachment_finish",
	&"reset_attachment", &"remove_attachment", &"move_attachment",
]
const PREVIEWS: Array[StringName] = [&"add_attachment", &"set_attachment", &"set_attachment_preset", &"set_attachment_finish"]
const FULL := "That is as many decks and balconies as one building can have."
const PICK := "Select a deck, porch or balcony first."


static func type_of(row: Dictionary) -> String:
	return "balcony" if str(row["type"]) == "loggia" else str(row["type"])


static func presets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for preset in Rules.PRESETS:
		out.append({"id": preset["id"], "type": type_of(preset), "label": preset["label"], "hint": preset["hint"]})
	for preset in Trellises.PRESETS:
		out.append({"id": preset["id"], "type": Trellises.TYPE, "label": preset["label"], "hint": preset["hint"]})
	return out


static func has_preset(id: StringName) -> bool:
	return not Rules.preset(id).is_empty() or not Trellises.preset(id).is_empty()


## Do one action on a trial that is made of parts. `made` gets the id it was about.
static func apply(plan: BlockPlan, action: StringName, payload: Dictionary, picked: int, near: Dictionary, part: int, why: Array, made: Array[int]) -> bool:
	var id := int(payload.get("id", picked))
	if action == &"add_attachment":
		var named := StringName(str(payload.get("preset", payload.get("value", ""))))
		var trellis := Trellises.preset(named)
		if not trellis.is_empty():
			return _has_room(plan, why) and _put_in(plan, Trellises.spot_for(plan, plan.next_mass_id(), trellis, near, part, picked, trellis["width"], why), why, made)
		var wanted := Rules.preset(named)
		if wanted.is_empty():
			return false
		var hit := Rules.best_wall(plan, wanted, near, part, why)
		return not hit.is_empty() and add(plan, wanted["id"], hit, Rect2(), why, made)
	made.assign([id])
	if action == &"set_attachment_finish":
		var ids: Array = payload.get("ids", [id])
		var finishes: Dictionary = payload.get("finishes", {payload.get("slot", ""): payload.get("value", "")})
		var done := false
		for one: Variant in ids:
			var target := AttachmentRules.find(plan.attachments, int(one))
			for slot: Variant in finishes:
				var rules: GDScript = Trellises if Trellises.is_mine(target) else Rules
				done = (not target.is_empty() and rules.set_finish(target, str(slot), str(finishes[slot]))) or done
		plan.place_platforms()
		return done
	var row := AttachmentRules.find(plan.attachments, id)
	if row.is_empty():
		why.append(PICK)
		return false
	match action:
		&"set_attachment":
			var values: Dictionary = payload.get("values", {payload.get("key", ""): payload.get("value")})
			if not set_values(plan, id, values):
				return false
		&"set_attachment_preset":
			if not wear(plan, row, StringName(str(payload.get("value", payload.get("preset", "")))), why):
				return false
		&"reset_attachment":
			if Trellises.is_mine(row):
				Trellises.reset(row, str(payload.get("what", "")) == "all")
			else:
				row["finishes"] = {}
				if str(payload.get("what", "")) == "all":
					row["params"] = {}
		&"remove_attachment":
			remove(plan, row)
			made.assign([0])
		&"move_attachment":
			if bool(payload.get("rehost", false)):
				if not _rehost(plan, row, near, part, why):
					return false
			elif not move(plan, id, float(payload.get("along", 0.0)), float(payload.get("out", 0.0))):
				return false
	plan.rebuild_cells()
	return true


## Put a new one where the pointer is: over `rect` in plan metres, or at a click.
static func add(plan: BlockPlan, preset: StringName, hit: Dictionary, rect: Rect2, why: Array, made: Array[int]) -> bool:
	var trellis := Trellises.preset(preset)
	if not trellis.is_empty():
		return _has_room(plan, why) and _put_in(plan, Trellises.placed(plan, plan.next_mass_id(), trellis, hit, rect, why), why, made)
	var wanted := Rules.preset(preset)
	if wanted.is_empty() or not _has_room(plan, why):
		return false
	var id := plan.next_mass_id()
	var row := Rules.placed(plan, id, wanted, hit, rect, why)
	if row.is_empty():
		if why.is_empty():
			why.append("It can't go there.")
		return false
	if row["type"] == "loggia" and not _recess(plan, row, why):
		return false
	return _put_in(plan, row, why, made)


static func _has_room(plan: BlockPlan, why: Array) -> bool:
	if plan.attachments.size() >= Rules.MOST:
		why.append(FULL)
	return plan.attachments.size() < Rules.MOST


static func _put_in(plan: BlockPlan, row: Dictionary, why: Array, made: Array[int]) -> bool:
	if row.is_empty():
		if why.is_empty():
			why.append("It can't go there.")
		return false
	plan.attachments.append(row)
	if Trellises.is_mine(row):
		# A new one that has no place is refused; only one that lost its place later stays.
		plan.place_platforms()
		var shape := plan.platform(int(row["id"]))
		if shape.get("status", AttachmentRules.LOST) == AttachmentRules.LOST:
			why.append(str(shape.get("why", "")) if not str(shape.get("why", "")).is_empty() else "It can't go there.")
			return false
	plan.next_id = maxi(plan.next_id, int(row["id"]) + 1)
	made.assign([int(row["id"])])
	plan.rebuild_cells()
	return true


## Cut the recess a balcony of this type stands in and hang it on its back wall.
static func _recess(plan: BlockPlan, row: Dictionary, why: Array) -> bool:
	var host: Dictionary = row["host"]
	var frame := plan.frame_of(int(host["sid"]))
	if frame.is_empty() or frame["cut"] or plan.masses[int(frame["index"])]["shape"] == "tower":
		why.append("A recessed balcony goes in a straight outer wall.")
		return false
	var dir := int(host["face"])
	var length := BlockPlan.side_length(frame, dir)
	var fit := AttachmentRules.fit_on(row, length, Cuts.MIN_CUT, float(row["width_m"]))
	var half := float(fit["width_m"]) * 0.5
	var at := {"dir": dir, "line": Rules.wall_line(frame, dir), "start": float(frame["x"] if dir % 2 == 0 else frame["z"])}
	var depth := maxf(float(row["depth_m"]), Cuts.MIN_CUT)
	var area := Layout.area_of(at, float(fit["at_m"]) - half, float(fit["at_m"]) + half, -depth, 0.0)
	var cut := Edits.carve(plan, area, int(frame["base"]) + int(host["storey"]), 1, &"terrace", true)
	if cut == 0:
		why.append(Edits.NOTHING_TO_CUT)
		return false
	var found := Cuts.find(plan, cut)
	var box := Cuts.box_of(found[0], found[1])
	var wide := float(box["w"] if dir % 2 == 0 else box["d"])
	row["host"] = AttachmentRules.wall_host(cut, dir, 0, wide, wide * 0.5)
	row["width_m"] = wide
	row["depth_m"] = float(box["d"] if dir % 2 == 0 else box["w"])
	if int(row["id"]) <= cut:
		row["id"] = plan.next_mass_id()
	return true


## A recess goes with its balcony.
static func remove(plan: BlockPlan, row: Dictionary) -> void:
	plan.next_id = plan.next_mass_id()
	if row["type"] == "loggia":
		plan.remove_cut(int(row["host"]["sid"]))
	plan.attachments = AttachmentRules.without(plan.attachments, int(row["id"]))


static func set_values(plan: BlockPlan, id: int, values: Dictionary) -> bool:
	var row := AttachmentRules.find(plan.attachments, id)
	if row.is_empty():
		return false
	var done := false
	for key: Variant in values:
		if Trellises.is_mine(row):
			done = Trellises.set_value(row, str(key), values[key]) or done
		elif row["type"] == "loggia" and str(key) in ["width_m", "depth_m"]:
			done = _reshape_recess(plan, row, str(key), values[key]) or done
		else:
			done = Rules.set_value(plan, row, str(key), values[key]) or done
	plan.rebuild_cells()
	return done


static func _reshape_recess(plan: BlockPlan, row: Dictionary, key: String, value: Variant) -> bool:
	var cut := int(row["host"]["sid"])
	var found := Cuts.find(plan, cut)
	if found.is_empty() or not (value is int or value is float):
		return false
	var box := Cuts.box_of(found[0], found[1])
	var dir := int(row["host"]["face"])
	var metres := maxf(snappedf(float(value), Rules.STEP), Cuts.MIN_CUT)
	var across := (key == "width_m") == (dir % 2 == 0)
	var at := "x" if across else "z"
	var size := "w" if across else "d"
	var from := float(box[at])
	if key == "width_m":
		from += (float(box[size]) - metres) * 0.5
	elif dir == 1 or dir == 2:
		from += float(box[size]) - metres
	if not Edits.set_cut(plan, cut, {at: snappedf(from, Rules.STEP), size: metres}, true):
		return false
	row[key] = metres
	return true


## Another preset. Between a recess and a balcony that stands out the wall changes along.
static func wear(plan: BlockPlan, row: Dictionary, preset: StringName, why: Array) -> bool:
	if Trellises.is_mine(row):
		return Trellises.wear(row, preset)
	var next := Rules.preset(preset)
	if next.is_empty() or type_of(next) != type_of(row):
		return false
	if next["type"] == row["type"]:
		return Rules.wear(row, preset)
	var shape := plan.platform(int(row["id"]))
	if shape.is_empty() or shape["status"] == AttachmentRules.LOST:
		why.append("Move it to a wall first.")
		return false
	if next["type"] == "loggia":
		var trial := row.duplicate(true)
		trial.merge({"type": "loggia", "preset": String(preset), "params": {}, "depth_m": next["depth"], "lift_m": next["lift"]}, true)
		(trial["host"] as Dictionary).erase("wrap_start_m")
		(trial["host"] as Dictionary).erase("wrap_end_m")
		if not _recess(plan, trial, why):
			return false
		var id := int(row["id"])
		row.merge(trial, true)
		row["id"] = id
		return true
	var out := Vector2(BlockPlan.DIRS[shape["dir"]])
	var front: Vector2 = (shape["anchor"] as Vector2) + out * float(shape["depth"])
	plan.next_id = plan.next_mass_id()
	plan.remove_cut(int(row["host"]["sid"]))
	plan.rebuild_cells()
	var at := plan.cell_at(front - out * 0.1)
	var cell := Vector3i(at.x, int(shape["level"]), at.y)
	var frame := plan.frame_at(cell, shape["dir"])
	if frame.is_empty():
		why.append("There is no wall left for it.")
		return false
	var axis := int(shape["dir"]) % 2
	row["type"] = next["type"]
	row["host"] = AttachmentRules.wall_host(int(frame["id"]), shape["dir"], cell.y - int(frame["base"]),
		BlockPlan.side_length(frame, shape["dir"]), front[axis] - float(frame["x"] if axis == 0 else frame["z"]))
	return Rules.wear(row, preset)


## Along its host and, where nothing holds it there, out from it.
static func move(plan: BlockPlan, id: int, along: float, out: float) -> bool:
	var row := AttachmentRules.find(plan.attachments, id)
	if Trellises.is_mine(row):
		return Trellises.move(plan, id, along, out)
	var shape := plan.platform(id)
	if row.is_empty() or shape.is_empty() or shape["status"] == AttachmentRules.LOST:
		return false
	var host: Dictionary = row["host"]
	match str(host["kind"]):
		AttachmentRules.GROUND:
			var by := Vector2(along, out * Layout.way_of(shape["dir"]))
			if int(shape["dir"]) % 2 == 1:
				by = Vector2(by.y, by.x)
			host["x_m"] = snappedf(float(host["x_m"]) + by.x, AttachmentRules.SNAP_M)
			host["z_m"] = snappedf(float(host["z_m"]) + by.y, AttachmentRules.SNAP_M)
		AttachmentRules.ROOF:
			var room := BlockMass.area(plan.frame_of(int(host["sid"])))
			var rect: Rect2 = shape["rects"][0]
			var least := rect.size * 0.5 + Vector2.ONE * 0.35
			var at := (rect.get_center() - room.position + Vector2(along, -out)).clamp(least, (room.size - least).max(least))
			row["host"] = AttachmentRules.roof_host(int(host["sid"]), int(host["storey"]), room.size.x, at.x, at.y)
		_:
			if row["type"] == "loggia":
				return _move_recess(plan, row, shape, along)
			var length := float(shape["length"])
			var wide := float(shape["to"]) - float(shape["from"])
			var from := clampf(float(shape["from"]) + along, 0.0, maxf(0.0, length - wide))
			Rules.put(row, length, from, from + wide)
	plan.rebuild_cells()
	return true


static func _move_recess(plan: BlockPlan, row: Dictionary, shape: Dictionary, along: float) -> bool:
	var cut := int(row["host"]["sid"])
	var found := Cuts.find(plan, cut)
	if found.is_empty():
		return false
	var box := Cuts.box_of(found[0], found[1])
	var at := "x" if int(shape["dir"]) % 2 == 0 else "z"
	var room := BlockMass.area(found[0])
	var axis := 0 if at == "x" else 1
	var size := float(box["w" if axis == 0 else "d"])
	var from := clampf(float(box[at]) + along, room.position[axis], room.end[axis] - size)
	if not Edits.set_cut(plan, cut, {at: from}, true):
		return false
	plan.rebuild_cells()
	return true


## A lost one gets the best free wall of what stands now.
static func _rehost(plan: BlockPlan, row: Dictionary, near: Dictionary, part: int, why: Array) -> bool:
	if Trellises.is_mine(row):
		return Trellises.rehost(plan, row, near, part, why)
	var wanted := Rules.preset_of(row)
	var hit := Rules.best_wall(plan, wanted, near, part, why)
	if hit.is_empty():
		return false
	var fresh := Rules.placed(plan, int(row["id"]), wanted, hit, Rect2(), why)
	if fresh.is_empty():
		return false
	fresh["depth_m"] = Rules.depth_of(row)
	fresh["width_m"] = Rules.width_of(row)
	if row["type"] == "loggia" and not _recess(plan, fresh, why):
		return false
	row["host"] = fresh["host"]
	if row["type"] == "loggia":
		row["width_m"] = fresh["width_m"]
		row["depth_m"] = fresh["depth_m"]
	return true


# --- for the HUD --------------------------------------------------------------


static func status_of(shape: Dictionary) -> StringName:
	for issue: Dictionary in shape["issues"]:
		if issue["severity"] == AttachmentRules.BLOCKING:
			return &"blocked"
	return shape["status"]


## Why these can't be built, or "".
static func blocking_reason(plan: BlockPlan) -> String:
	for shape in plan.attached():
		for issue: Dictionary in shape["issues"]:
			if issue["severity"] == AttachmentRules.BLOCKING:
				return "%s: %s %s" % [shape["label"], issue["reason"], issue["remedy"]]
	return ""


static func rows(plan: BlockPlan, picked: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for shape in plan.attached():
		var row: Dictionary = shape["row"]
		out.append({"id": shape["id"], "type": type_of(row), "preset": _preset_id(row), "label": shape["label"],
			"selected": shape["id"] == picked, "status": status_of(shape), "issues": shape["issues"]})
	return out


static func _preset_id(row: Dictionary) -> StringName:
	return (Trellises if Trellises.is_mine(row) else Rules).preset_of(row)["id"]


static func info(plan: BlockPlan, picked: int) -> Dictionary:
	var shape := plan.platform(picked)
	if shape.is_empty():
		return {}
	var row: Dictionary = shape["row"]
	var matching: Array[int] = []
	for other in plan.attached():
		if type_of(other["row"]) == type_of(row):
			matching.append(int(other["id"]))
	if Trellises.is_mine(row):
		var known := {"id": picked, "type": Trellises.TYPE, "preset": _preset_id(row), "label": shape["label"], "status": status_of(shape),
			"cost_cents": int(shape["cents"]), "matching": matching, "issues": shape["issues"]}
		known.merge(Trellises.info(shape))
		return known
	var middle: Vector2 = (shape["rects"][0] as Rect2).get_center() if not (shape["rects"] as Array).is_empty() else Vector2.ZERO
	return {"id": picked, "type": type_of(row), "preset": Rules.preset_of(row)["id"], "label": shape["label"], "status": status_of(shape),
		"cost_cents": int(shape["cents"]), "area_m2": float(shape.get("area", 0.0)), "lift_m": float(row.get("lift_m", 0.0)),
		"rise_m": snappedf(float(shape["y"]) - Layout.ground_at(plan, middle), 0.01),
		"properties": _properties(plan, row, shape), "slots": _slots(row, shape), "matching": matching, "issues": shape["issues"]}


static func _properties(plan: BlockPlan, row: Dictionary, shape: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var preset := Rules.preset_of(row)
	var usual := {"width_m": preset["width"], "depth_m": preset["depth"], "lift_m": preset["lift"],
		"wrap_start_m": preset.get("wrap", [0.0, 0.0])[0], "wrap_end_m": preset.get("wrap", [0.0, 0.0])[1]}
	for item: Array in Rules.PROPERTIES:
		var id: String = item[0]
		if not _has(row, shape, id):
			continue
		var value: Variant
		match id:
			"width_m":
				value = float(shape["to"]) - float(shape["from"]) if shape["status"] != AttachmentRules.LOST else Rules.width_of(row)
			"depth_m":
				value = float(shape["depth"]) if shape["status"] != AttachmentRules.LOST else Rules.depth_of(row)
			"lift_m":
				value = float(row.get("lift_m", 0.0))
			"wrap_start_m", "wrap_end_m":
				value = float(row["host"].get(id, 0.0))
			_:
				value = Rules.param(row, id)
		var why := _why_not(plan, row, shape, id)
		var one := {"id": id, "label": item[1], "group": item[2], "unit": item[3], "kind": &"select", "min": 0.0, "max": 0.0, "step": 0.0,
			"value": value, "enabled": why.is_empty(), "why": why, "options": [],
			"default": usual[id] if usual.has(id) else (preset["params"] as Dictionary).get(id, Rules.DEFAULTS[id])}
		if Rules.OPTIONS.has(id):
			for option: Array in Rules.OPTIONS[id]:
				(one["options"] as Array).append({"id": option[0], "label": option[1]})
		elif Rules.RANGES.has(id):
			var span: Array = Rules.RANGES[id]
			one.merge({"kind": &"stepper" if id == "levels" else &"slider", "min": span[0], "max": span[1], "step": span[2]}, true)
			if id == "width_m" and float(shape["length"]) > 1.0:
				one["max"] = minf(span[1], float(shape["length"])) if shape["kind"] in [AttachmentRules.WALL, AttachmentRules.ATTACHMENT] else span[1]
			elif id in Rules.WRAP_KEYS and shape["kind"] == AttachmentRules.WALL:
				var frame := plan.frame_of(int(row["host"]["sid"]))
				if not frame.is_empty():
					one["max"] = float(frame["d"] if int(shape["dir"]) % 2 == 0 else frame["w"])
		else:
			one["kind"] = &"toggle"
		out.append(one)
	return out


## Whether a type has a property at all.
static func _has(row: Dictionary, shape: Dictionary, id: String) -> bool:
	match str(row["type"]):
		"awning":
			return id in ["width_m", "depth_m", "lift_m", "column_height"]
		"loggia":
			return id in ["width_m", "depth_m", "lift_m", "rail_sides", "rail_infill", "rail_height", "door"]
	if id in ["full_width", "wrap_start_m", "wrap_end_m", "door", "brackets", "bracket_style"]:
		return shape["kind"] == AttachmentRules.WALL
	return id != "levels" or (row["type"] == "deck" and shape["kind"] != AttachmentRules.ROOF)


static func _why_not(plan: BlockPlan, row: Dictionary, shape: Dictionary, id: String) -> String:
	if shape["status"] == AttachmentRules.LOST:
		return "Move it to another place first."
	var juliet := Rules.is_juliet(row)
	match id:
		"width_m":
			if bool(Rules.param(row, "full_width")):
				return "It is as wide as the wall."
		"wrap_start_m", "wrap_end_m":
			if bool(plan.frame_of(int(row["host"]["sid"])).get("cut", false)):
				return "There is no corner to go round."
		"levels":
			if (shape["rects"] as Array).size() > 1:
				return "A deck that goes round a corner has one level."
		"cover", "screen", "columns", "connection":
			if juliet:
				return "It is too shallow. Make it deeper first."
		"column_height":
			if row["type"] != "awning" and str(Rules.param(row, "cover")) == "none" and str(Rules.param(row, "screen")) != "insect":
				return "Choose a cover first."
		"column_spacing":
			if not str(Rules.param(row, "columns")) in ["evenly", "auto"] or not (shape["used"] as Dictionary).has(&"post"):
				return "It has no evenly spaced posts."
		"post_style":
			if not (shape["used"] as Dictionary).has(&"post"):
				return "It has no posts."
		"bracket_style":
			if not (shape["used"] as Dictionary).has(&"bracket"):
				return "It has no brackets."
		"brackets":
			if int(shape["level"]) == 0 or (shape["used"] as Dictionary).has(&"post"):
				return "It doesn't hang on its wall."
		"skirt":
			if juliet or (int(shape["level"]) > 0 and shape["kind"] != AttachmentRules.ROOF):
				return "It is not near the ground."
		"rail_infill", "rail_height":
			if str(Rules.param(row, "rail_sides")) == "none":
				return "It has no rails."
		"connection_side", "connection_at", "connection_width":
			if not (shape["access"] as Dictionary).has("edge"):
				return "It has no steps."
	return ""


static func _slots(row: Dictionary, shape: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot in Rules.Finishes.COMPONENTS:
		match str(row["type"]):
			"awning":
				if not slot in [&"roof", &"trim"]:
					continue
			"loggia":
				if not slot in [&"floor", &"trim", &"infill", &"rail"]:
					continue
		if slot == &"bracket" and shape["kind"] != AttachmentRules.WALL:
			continue
		out.append({"id": slot, "label": Rules.Finishes.component_label(slot), "value": Rules.finish(row, slot),
			"chosen": (row["finishes"] as Dictionary).has(String(slot)), "default": Rules.usual_finish(row, slot),
			"used": (shape.get("used", {}) as Dictionary).has(slot), "choices": _offered(row, slot)})
	return out


## Boards for posts, balusters and upright boarding are offered standing.
static func _offered(row: Dictionary, slot: StringName) -> Array[StringName]:
	var out := Rules.offers(row, slot)
	var style: String = {&"post": "square", &"infill": str(Rules.param(row, "rail_infill")), &"skirt": str(Rules.param(row, "skirt"))}.get(slot, "")
	if style.is_empty() or not Rules.Finishes.parse(Rules.Kit.default_key(StringName(style)))["turn"]:
		return out
	var standing: Array[StringName] = []
	for id in out:
		standing.append(Rules.Finishes.key(id, String(id).begins_with("bx_board_")))
	return standing


# --- from the Studio ----------------------------------------------------------


## The decks, porches, balconies and awnings of a Studio design, for its copy in blocks.
## `plan` is made of parts, in the metres of the design.
static func adopt(plan: BlockPlan, blueprint: BuildingBlueprint) -> void:
	if blueprint == null or not blueprint.blocks.is_empty() or not plan.attachments.is_empty():
		return
	var records: Array[Dictionary] = []
	var stories: Variant = blueprint.authoring.get("stories", [])
	if not stories is Array:
		return
	for i in (stories as Array).size():
		var features: Variant = stories[i].get("features", {}) if stories[i] is Dictionary else null
		var rows: Variant = features.get("details", []) if features is Dictionary else null
		if not rows is Array:
			continue
		for row: Variant in rows:
			if row is Dictionary and str(row.get("descriptor_id", "")) in Rules.TYPES and records.size() < Rules.MOST:
				records.append({"storey": i, "record": row})
	if records.is_empty():
		return
	var walls: Array[Dictionary] = []
	var seen := {}
	for cell: Vector3i in plan.cells:
		if plan.in_tower(cell):
			continue
		for dir in 4:
			var frame := plan.frame_at(cell, dir) if plan.exposed(cell, dir) else {}
			var about := [frame.get("id", 0), dir, cell.y]
			if frame.is_empty() or seen.has(about):
				continue
			seen[about] = true
			var at := {"dir": dir, "line": Rules.wall_line(frame, dir), "start": float(frame["x"] if dir % 2 == 0 else frame["z"])}
			var length := BlockPlan.side_length(frame, dir)
			walls.append({"sid": frame["id"], "face": dir, "storey": cell.y - int(frame["base"]), "level": cell.y,
				"a": Layout.area_of(at, 0.0, 0.0, 0.0, 0.0).position, "b": Layout.area_of(at, length, length, 0.0, 0.0).position})
	plan.attachments = AttachmentRules.from_details(records, walls, plan.next_mass_id())["rows"]
	for row: Dictionary in plan.attachments:
		plan.next_id = maxi(plan.next_id, int(row["id"]) + 1)
		if row["host"]["kind"] == AttachmentRules.WALL:
			# Doors of blocks have no high sill for the floor to end at.
			row["lift_m"] = minf(float(row["lift_m"]), Layout.FLUSH - 0.01)
	plan.rebuild_cells()
