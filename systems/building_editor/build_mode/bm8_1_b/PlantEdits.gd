extends RefCounted
## Build mode BM8.1: what a player does with the climbing plants of a building (CR-103), on a
## trial plan, and what the HUD shows about them. Every function says in `why` when it can't.

const Library := preload("res://assets/build-mode/climbers/climber_library.gd")
const Trellises := preload("res://systems/building_editor/build_mode/bm8_1_b/Trellises.gd")

const ACTIONS: Array[StringName] = [&"add_climber", &"set_climber", &"move_climber", &"unprune_climber", &"remove_climber"]
const PREVIEWS: Array[StringName] = [&"add_climber", &"set_climber"]
const MOST := 48
const PICK := "Select a plant first."
const WHERE := "Select a wall, a trellis or a porch first."
const PROPERTIES: Array = [
	["coverage", "Coverage", ""], ["height_m", "Height", "m"], ["spread_m", "Spread", "m"], ["maturity", "Age", ""],
	["density", "Density", ""], ["direction", "Direction", ""], ["bloom", "Flower colour", ""],
]


# --- where they stand ---------------------------------------------------------


## Only for BlockPlan.plants(), which keeps it: [{row, spot, grows}] in the order of the rows.
static func locate(plan: BlockPlan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var surfaces := plan.surfaces()
	for row: Variant in plan.climbers:
		if ClimberRules.is_usable(row):
			var spot := ClimberRules.locate(row, surfaces)
			out.append({"row": row, "spot": spot, "grows": spot["status"] != ClimberRules.LOST and Library.has(StringName(str(row["species"])))})
	return out


static func cents(plan: BlockPlan) -> int:
	var out := 0
	for plant in plan.plants():
		out += ClimberRules.ROOT_CENTS if plant["grows"] else 0
	return out


static func label_of(species: String) -> String:
	return str(Library.info(StringName(species)).get("label", "Plant"))


## Why a species can't grow on a surface, or "".
static func refusal(species: String, surface: Dictionary) -> String:
	var about := Library.info(StringName(species))
	if about.is_empty():
		return "There is no such plant."
	if surface.is_empty() or surface["kind"] == &"cover":
		return "Plants root at the foot of a wall, a trellis or a post."
	if bool(about["needs_support"]) and bool(surface["cling"]):
		return "%s needs a trellis to climb." % about["label"]
	return ""


# --- changing the plan --------------------------------------------------------


static func plant(plan: BlockPlan, species: String, surface: Dictionary, along: float, why: Array, made: Array[int]) -> bool:
	var reason := refusal(species, surface)
	if reason.is_empty() and plan.climbers.size() >= MOST:
		reason = "That is as many plants as one building can have."
	if not reason.is_empty():
		why.append(reason)
		return false
	var id := plan.next_mass_id()
	var row := ClimberRules.make(id, species, ClimberRules.host_on(surface, along), hash([id, surface["key"]]) & 0x7fffffff)
	var spot := ClimberRules.locate(row, [surface])
	if spot["status"] == ClimberRules.LOST:
		why.append(spot["reason"])
		return false
	# Pointed at a door, it stands beside it from the start.
	row["host"] = ClimberRules.host_on(surface, (spot["root_m"] as Vector2).x)
	plan.climbers = ClimberRules.with_row(plan.climbers, row)
	plan.next_id = maxi(plan.next_id, id + 1)
	made.assign([id])
	plan.place_platforms()
	return true


## Do one action. `on` is the selected attachment, `near` the wall bay last clicked.
static func apply(plan: BlockPlan, action: StringName, payload: Dictionary, picked: int, on: int, near: Dictionary, why: Array, made: Array[int]) -> bool:
	if action == &"add_climber":
		var spot := _target(plan, str(payload.get("species", payload.get("value", ""))), on, near, why)
		return not spot.is_empty() and plant(plan, str(payload.get("species", payload.get("value", ""))), spot["surface"], spot["along"], why, made)
	var id := int(payload.get("id", picked))
	var row := ClimberRules.find(plan.climbers, id)
	if row.is_empty():
		why.append(PICK)
		return false
	made.assign([id])
	var spot := ClimberRules.locate(row, plan.surfaces())
	match action:
		&"set_climber":
			var values: Dictionary = payload.get("values", {payload.get("key", ""): payload.get("value")})
			if values.has("species"):
				var reason := refusal(str(values["species"]), spot["surface"]) if spot["status"] != ClimberRules.LOST \
					else ("" if Library.has(StringName(str(values["species"]))) else "There is no such plant.")
				if not reason.is_empty():
					why.append(reason)
					return false
			row = ClimberRules.with_values(row, values)
			if values.has("species") and not values.has("bloom"):
				(row["look"] as Dictionary).erase("bloom") # A colour of the other species.
		&"move_climber":
			if bool(payload.get("rehost", false)):
				var there := _target(plan, str(row["species"]), on, near, why)
				if there.is_empty():
					return false
				row = row.duplicate(true)
				row["host"] = ClimberRules.host_on(there["surface"], there["along"])
			elif spot["status"] == ClimberRules.LOST:
				why.append(spot["reason"])
				return false
			else:
				var surface: Dictionary = spot["surface"]
				row = row.duplicate(true)
				row["host"] = ClimberRules.host_on(surface, clampf((spot["root_m"] as Vector2).x + float(payload.get("along", 0.0)), 0.0, (surface["size"] as Vector2).x))
		&"unprune_climber":
			row = ClimberRules.unpruned(row)
		&"remove_climber":
			plan.next_id = plan.next_mass_id()
			plan.climbers = ClimberRules.without(plan.climbers, id)
			made.assign([0])
			plan.place_platforms()
			return true
		_:
			return false
	plan.climbers = ClimberRules.with_row(plan.climbers, row)
	plan.place_platforms()
	return true


## Prune (or let grow again) around `at`, metres from the root. One step of a stroke: the plan
## is only solved again when the stroke is done, for nothing moves meanwhile.
static func prune(plan: BlockPlan, id: int, at: Vector2, radius: float, grow: bool) -> bool:
	var row := ClimberRules.find(plan.climbers, id)
	if row.is_empty():
		return false
	var next := ClimberRules.regrown(row, at, radius) if grow else ClimberRules.pruned(row, at, radius)
	if is_same(next, row):
		return false
	plan.climbers = ClimberRules.with_row(plan.climbers, next)
	return true


## Where a plant goes without a pointer: {surface, along} or {}.
static func _target(plan: BlockPlan, species: String, on: int, near: Dictionary, why: Array) -> Dictionary:
	var surfaces := plan.surfaces()
	var tried: Array[Dictionary] = []
	if on != 0:
		var trellis := GrowthSurfaces.find(surfaces, "trellis:%d" % on)
		if not trellis.is_empty():
			return {"surface": trellis, "along": (trellis["size"] as Vector2).x * 0.5}
		for surface in surfaces:
			if surface["kind"] == &"post" and int(surface["host"]["sid"]) == on:
				return {"surface": surface, "along": GrowthSurfaces.POST_WIDTH * 0.5}
	if not near.is_empty() and int(near.get("face", -1)) in range(4):
		var wall := GrowthSurfaces.find(surfaces, "wall:%d:%d" % [int(near["sid"]), int(near["face"])])
		if not wall.is_empty():
			var length := (wall["size"] as Vector2).x
			var at := BuildDetail.resolve(near, length)
			if refusal(species, wall).is_empty():
				return {"surface": wall, "along": length - at if int(near["face"]) < 2 else at}
			tried.append(wall)
			# A trellis on that wall is what is meant.
			for shape in plan.trellises():
				if shape["status"] != AttachmentRules.LOST and shape["kind"] == AttachmentRules.WALL and int(shape["row"]["host"]["sid"]) == int(near["sid"]) \
						and int(shape["dir"]) == int(near["face"]):
					var trellis := GrowthSurfaces.find(surfaces, "trellis:%d" % shape["id"])
					return {"surface": trellis, "along": (trellis["size"] as Vector2).x * 0.5}
	why.append(refusal(species, tried[0]) if not tried.is_empty() else WHERE)
	return {}


# --- together with parts ------------------------------------------------------


## The plants of copied parts, `names` {old part: new part}. Call it before the
## attachments are copied; the rows go in with add_copies() after that.
static func copies(plan: BlockPlan, names: Dictionary) -> Dictionary:
	var all := names.duplicate()
	all.merge(AttachmentRules.renamed(plan.attachments, names, plan.next_mass_id()))
	return all


static func add_copies(plan: BlockPlan, all: Dictionary) -> void:
	if not plan.climbers.is_empty():
		plan.climbers.append_array(ClimberRules.copied(plan.climbers, all, plan.next_mass_id()))


## A mirrored part's plants grow the other way round, on the wall across or on the same one.
## `sids` has the part, its cut-outs and every attachment on them.
static func mirror(plan: BlockPlan, sids: Dictionary, sideways: bool) -> void:
	for i in plan.climbers.size():
		var row: Variant = plan.climbers[i]
		if not ClimberRules.is_usable(row) or row["host"]["kind"] == ClimberRules.FENCE or not sids.has(int(row["host"]["sid"])):
			continue
		row = ClimberRules.mirrored(row)
		if row["host"]["kind"] == ClimberRules.WALL and (int(row["host"]["face"]) % 2 == 1) == sideways:
			row["host"]["face"] = (int(row["host"]["face"]) + 2) % 4
		plan.climbers[i] = row


## Remember where plants on walls are while the plan has no parts to name.
static func hold(plan: BlockPlan) -> void:
	for plant in plan.plants():
		var row: Dictionary = plant["row"]
		var spot: Dictionary = plant["spot"]
		if row["host"]["kind"] != ClimberRules.WALL or spot["status"] == ClimberRules.LOST:
			continue
		var surface: Dictionary = spot["surface"]
		var at := ClimberRules.at_uv(surface, Vector2((spot["root_m"] as Vector2).x, 0.0))
		row["held"] = {"x_m": at.x, "z_m": at.z, "level": int(plan.frame_of(int(surface["host"]["sid"]))["base"]), "face": int(surface["host"]["face"])}


static func rebind(plan: BlockPlan) -> void:
	for row: Variant in plan.climbers:
		if not ClimberRules.is_usable(row) or not row.get("held") is Dictionary:
			continue
		var held: Dictionary = row["held"]
		row.erase("held")
		var dir := int(held["face"])
		var point := Vector2(float(held["x_m"]), float(held["z_m"]))
		var inside := plan.cell_at(point - Vector2(BlockPlan.DIRS[dir]) * 0.1)
		var frame := plan.frame_at(Vector3i(inside.x, int(held["level"]), inside.y), dir)
		if frame.is_empty():
			row["host"]["sid"] = 0
			continue
		var length := BlockPlan.side_length(frame, dir)
		var along := point[dir % 2] - float(frame["x"] if dir % 2 == 0 else frame["z"])
		row["host"] = ClimberRules.wall_host(int(frame["id"]), dir, length, length - along if dir < 2 else along)


# --- for the HUD --------------------------------------------------------------


static func species() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in Library.ids():
		var about := Library.info(id)
		out.append({"id": id, "label": about["label"], "needs_support": about["needs_support"], "colours": Library.colours(id)})
	return out


static func _issues(plant_at: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if plant_at["spot"]["status"] == ClimberRules.LOST:
		out.append(ClimberRules.lost_issue(plant_at["row"], label_of(str(plant_at["row"]["species"])), plant_at["spot"]["reason"]))
	return out


static func _host_label(plant_at: Dictionary) -> String:
	return str((plant_at["spot"]["surface"] as Dictionary).get("label", ""))


static func rows(plan: BlockPlan, picked: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for one in plan.plants():
		var row: Dictionary = one["row"]
		out.append({"id": int(row["id"]), "species": str(row["species"]), "label": label_of(str(row["species"])), "host_label": _host_label(one),
			"selected": int(row["id"]) == picked, "status": one["spot"]["status"], "issues": _issues(one)})
	return out


static func info(plan: BlockPlan, picked: int) -> Dictionary:
	for one in plan.plants():
		var row: Dictionary = one["row"]
		if int(row["id"]) == picked:
			return {"id": picked, "species": str(row["species"]), "label": label_of(str(row["species"])), "host_label": _host_label(one),
				"status": one["spot"]["status"], "cost_cents": ClimberRules.ROOT_CENTS if one["grows"] else 0,
				"pruned": (row.get("cuts", []) as Array).size(), "properties": _properties(row), "issues": _issues(one)}
	return {}


static func _properties(row: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var about := Library.info(StringName(str(row["species"])))
	for item: Array in PROPERTIES:
		var id: String = item[0]
		var rule: Dictionary = ClimberRules.SETTINGS[id]
		var one := {"id": id, "label": item[1], "group": "plant", "unit": item[2], "kind": &"slider", "min": rule.get("min", 0.0), "max": rule.get("max", 0.0),
			"step": rule.get("step", 0.0), "value": ClimberRules.value_of(row, id), "enabled": true, "why": "", "options": [], "default": rule["default"]}
		if id == "bloom":
			var colours := Library.colours(StringName(str(row["species"])))
			if colours.size() < 2:
				continue
			one["kind"] = &"select"
			for colour: Dictionary in colours:
				(one["options"] as Array).append(colour)
			if str(one["value"]).is_empty():
				one["value"] = colours[0]["id"]
			one["default"] = colours[0]["id"]
		elif id in ["height_m", "spread_m"] and not about.is_empty():
			# 0 is as far as the species gets.
			one["max"] = float(about["max_height_m" if id == "height_m" else "max_spread_m"])
		out.append(one)
	return out
