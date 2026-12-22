class_name BlockSession
extends RefCounted
## One Block Builder editing session: the plan, its undo history and every change a
## player can make. The 3D view calls the block methods; the HUD only reads
## get_snapshot() and sends request_action(). Works headless.

signal changed()          ## anything the HUD shows
signal plan_changed()     ## the building itself; the view rebuilds its mesh
signal message_posted(text: String)
signal close_requested()
signal save_requested()
signal build_requested()
signal advanced_requested()   ## open this design in the detailed Studio
signal frame_requested()      ## look at the whole building again

## The toolbar's tools; `build`, `paint` and `details` edit block by block.
const TOOLS: Array[StringName] = [&"select", &"box", &"l", &"u", &"tower", &"garden", &"build", &"paint", &"details"]
## Drag sizes a plain click drops, in metres.
const DROP_SIZE := {&"box": Vector2(8, 6), &"l": Vector2(10, 9), &"u": Vector2(12, 9), &"tower": Vector2(5, 5)}
const MAX_HISTORY := 120
const HINTS := {
	&"select": "Click a part, then drag its dots to resize or raise it, or drag the part to move it. Click a selected wall or roof to change it. Right-drag turns the view.",
	&"box": "Drag on the ground to size a house block, or just click. Drop one on a roof to add a storey there. Esc cancels.",
	&"l": "Drag or click to drop an L-shaped wing. Each arm stays adjustable. Esc cancels.",
	&"u": "Drag or click to drop a U-shaped block. Each arm stays adjustable. Esc cancels.",
	&"tower": "Drag or click to drop a round tower. Esc cancels.",
	&"build": "Click to add, right-click to remove. Drag the ground for a footprint, a roof up for storeys, a wall to push or pull. Right-drag turns the view.",
	&"paint": "Click or drag over walls to paint them. Click a roof to give that section the chosen roof and colour.",
	&"details": "Click a wall to change it: window, tall window, arch, porthole, balcony, door, shopfront, plain. Right-click steps back.",
	&"garden": "Click the ground to plant. Right-click removes. R turns the next one.",
}

var plan := BlockPlan.new()
var tool: StringName = &"select"
## The selected mass's id, 0 when nothing is selected.
var selected := 0
var decor_id: StringName = &"tree"
var decor_turn := 0
## "new" places a fresh building; "edit" reshapes one already standing.
var mode: StringName = &"new"
var design_id: StringName = &""
var dirty := false
## The placed building this session reshapes ("edit" mode), and the lot a new one
## was asked for. Both empty for a free-standing design.
var instance_id: StringName = &""
var lot_id: StringName = &""
## True from the title screen's Builder: there is no district to build into.
var standalone := false
var templates_open := false
## Where the plan sits in the district when it is built on a lot or a standing
## building: {"transform": Transform3D, "pivot": Vector2}. The pivot is the plan
## point that lands on the transform's origin. Empty on the separate stage.
var site: Dictionary = {}
## Called with a freshly loaded design (BuildingBlueprint) and returns its site, so
## a template lands where the game would put it. Unset on the separate stage.
var site_provider := Callable()
## What building this here would mean right now, filled by the owner of the city:
## {"charge_cents": int, "status": &"ok" | &"warning" | &"blocked", "text": String}.
var site_status: Dictionary = {}

var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _stroke_open := false
var _stroke_saved := false


func _init() -> void:
	new_building()
	dirty = false
	_undo.clear()


# --- documents ----------------------------------------------------------------


## A small starter cottage, so the canvas is never empty.
func new_building() -> void:
	_remember()
	var fresh := BlockPlan.new()
	var house := BlockMass.make(Rect2(0, 0, 6, 6))
	house["id"] = 1
	fresh.masses.append(house)
	fresh.massed = true
	fresh.rebuild_cells()
	fresh.seed_value = randi() % 997 + 1
	plan = fresh
	selected = 1
	design_id = &""
	_place_on_site()
	_emit_plan()
	frame_requested.emit()


func load_blueprint(blueprint: BuildingBlueprint, keep_id: bool = false) -> bool:
	var loaded := BlockPlan.from_blueprint(blueprint)
	if loaded == null:
		message_posted.emit("That design can't be opened as blocks.")
		return false
	_remember()
	# Every design opens as draggable parts, whatever it was built with.
	loaded.to_masses()
	plan = loaded
	selected = 0
	var biggest := 0.0
	for mass in loaded.masses:
		var volume := BlockMass.area(mass).get_area() * int(mass["floors"])
		if volume > biggest:
			biggest = volume
			selected = int(mass["id"])
	plan.name = blueprint.name
	design_id = blueprint.id if keep_id else &""
	_place_on_site()
	_emit_plan()
	frame_requested.emit()
	return true


func load_design(id: StringName) -> bool:
	var blueprint := BlueprintLibrary.load_blueprint(id)
	if blueprint == null:
		return false
	# A stock design is copied; the player's own design is updated in place.
	return load_blueprint(blueprint, not BlueprintLibrary.is_stock_only(id) and FileAccess.file_exists(BlueprintLibrary.user_path(id)))


## The building as every other system reads it. Null while there are no blocks.
func blueprint() -> BuildingBlueprint:
	while design_id == &"":
		# The counter restarts with the game; never write over an earlier save.
		var id := Ids.next(&"bp")
		if not FileAccess.file_exists(BlueprintLibrary.user_path(id)):
			design_id = id
	return plan.compile(design_id)


# --- site ---------------------------------------------------------------------


func _place_on_site() -> void:
	if not site_provider.is_valid():
		return
	var shown := plan.compile(&"site")
	if shown != null:
		site = site_provider.call(shown)


## Where `compiled` (this plan's blueprint) would stand: every block the player did
## not touch stays where it is on the ground. Identity without a site.
func site_transform(compiled: BuildingBlueprint) -> Transform3D:
	if site.is_empty() or compiled == null:
		return Transform3D.IDENTITY
	var at: Transform3D = site["transform"]
	var shift: Vector2 = compiled.footprint_centroid() - (site["pivot"] as Vector2)
	at.origin += at.basis * Vector3(shift.x, 0.0, shift.y)
	return at


func set_site_status(status: Dictionary) -> void:
	if status == site_status:
		return
	site_status = status
	changed.emit()


# --- history ------------------------------------------------------------------


## Everything between these two calls is one undo step (a drag is one gesture).
func begin_stroke() -> void:
	_stroke_open = true
	_stroke_saved = false


func end_stroke() -> void:
	_stroke_open = false


func _remember() -> void:
	if _stroke_open and _stroke_saved:
		return
	_stroke_saved = true
	_undo.append(_entry())
	if _undo.size() > MAX_HISTORY:
		_undo.pop_front()
	_redo.clear()
	dirty = true


func undo() -> bool:
	if _undo.is_empty():
		return false
	_redo.append(_entry())
	_restore(_undo.pop_back())
	return true


func redo() -> bool:
	if _redo.is_empty():
		return false
	_undo.append(_entry())
	_restore(_redo.pop_back())
	return true


func _entry() -> Dictionary:
	return {"plan": plan.to_dict(), "id": design_id, "site": site}


func _restore(entry: Dictionary) -> void:
	plan = BlockPlan.from_dict(entry["plan"])
	design_id = entry["id"]
	# A step taken on an earlier site keeps to the one the session is on now.
	if not site.is_empty() and not (entry["site"] as Dictionary).is_empty():
		site = entry["site"]
	dirty = true
	_emit_plan()


func _emit_plan() -> void:
	if plan.mass_index(selected) < 0:
		selected = 0
	plan_changed.emit()
	changed.emit()


# --- masses -------------------------------------------------------------------
# Every change is first built as a trial plan, so the view can show exactly what a
# drag will do before it is committed.


func selected_mass() -> Dictionary:
	var index := plan.mass_index(selected)
	return plan.masses[index] if index >= 0 else {}


func select_mass(id: int) -> void:
	var next := id if plan.mass_index(id) >= 0 else 0
	if next == selected:
		return
	selected = next
	changed.emit()


func _trial() -> BlockPlan:
	var copy := plan.duplicate_plan()
	copy.to_masses()
	return copy


## The plan with `kind` dropped over `area` from storey `base` up, or null (with
## `why` filled) when it cannot go there. A part dropped away from the building
## slides up to it.
func trial_add(kind: StringName, area: Rect2, base: int = 0, why: Array = []) -> BlockPlan:
	if not kind in BlockMass.KINDS:
		return null
	var trial := _trial()
	var rect := BlockMass.snap_area(area, BlockMass.MIN_SIZE if kind in [&"box", &"tower"] else 6.0)
	var others: Array[Rect2] = []
	for mass in trial.masses:
		others.append(BlockMass.area(mass))
	if not others.is_empty() and base == 0:
		rect.position += BlockMass.gap_to(rect, others)
	var look := {"style": String(trial.style), "accent": String(trial.accent), "paint": String(trial.paint),
		"roof": String(trial.roof), "roof_color": String(trial.roof_color)}
	# A new part matches the one it joins.
	var like := selected_mass()
	if like.is_empty() and not trial.masses.is_empty():
		like = trial.masses[0]
	for key in BlockMass.LOOK_KEYS:
		if like.has(key):
			look[key] = like[key]
	for part in BlockMass.parts(&"box" if kind == &"tower" else kind, rect):
		var mass := BlockMass.make(part, base, 1, look)
		mass["id"] = trial.next_mass_id()
		if kind == &"tower":
			mass["shape"] = "tower"
			mass["floors"] = maxi(2, trial.level_count() + 1 - base)
			mass["roof"] = "hip"
			mass["pitch"] = 45.0
		trial.masses.append(mass)
	var built := trial.cells.size() if kind != &"tower" else -1
	var checked := _checked(trial, why)
	if checked != null and built >= 0 and checked.cells.size() == built:
		why.append("That space is already built.")
		return null
	return checked


## The plan with mass `id` given new values (any BlockMass field), or null.
func trial_mass(id: int, values: Dictionary, why: Array = []) -> BlockPlan:
	var trial := _trial()
	var index := trial.mass_index(id)
	if index < 0:
		return null
	var mass := trial.masses[index]
	for key: String in values:
		mass[key] = values[key]
	return _checked(trial, why)


func trial_remove(id: int, why: Array = []) -> BlockPlan:
	var trial := _trial()
	var index := trial.mass_index(id)
	if index < 0:
		return null
	if trial.masses.size() == 1:
		why.append("That is the last part. Drop another one first.")
		return null
	trial.masses.remove_at(index)
	return _checked(trial, why)


func _checked(trial: BlockPlan, why: Array) -> BlockPlan:
	trial.rebuild_cells()
	for mass in trial.masses:
		var span := trial.mass_cells(mass)
		if span[0] < BlockPlan.MIN_INDEX or span[2] < BlockPlan.MIN_INDEX \
				or span[1] > BlockPlan.MAX_INDEX or span[3] > BlockPlan.MAX_INDEX:
			why.append("That is as far as one building can go.")
			return null
	if trial.cells.size() > BlockPlan.MAX_CELLS:
		why.append("That is as big as one building can get.")
		return null
	if not trial.is_connected_plan():
		why.append("The parts have to touch to make one building.")
		return null
	return trial


## Make a trial the real plan, as one undo step. `reason` explains a refusal.
func commit_trial(trial: BlockPlan, select: int = -1, reason: Array = []) -> bool:
	if trial == null:
		if not reason.is_empty():
			message_posted.emit(str(reason[0]))
		return false
	if trial.to_dict() == plan.to_dict():
		return false
	_remember()
	plan = trial
	if select >= 0:
		selected = select
	_emit_plan()
	return true


func add_mass(kind: StringName, area: Rect2, base: int = 0) -> bool:
	var why: Array = []
	var trial := trial_add(kind, area, base, why)
	return commit_trial(trial, trial.masses[-1]["id"] if trial != null else -1, why)


func set_mass(id: int, values: Dictionary) -> bool:
	var why: Array = []
	return commit_trial(trial_mass(id, values, why), -1, why)


func remove_mass(id: int) -> bool:
	var why: Array = []
	return commit_trial(trial_remove(id, why), 0, why)


## A copy of the part beside itself.
func duplicate_mass(id: int) -> bool:
	var index := plan.mass_index(id)
	if index < 0:
		return false
	var why: Array = []
	var trial := _trial()
	var copy := trial.masses[index].duplicate(true)
	copy["id"] = trial.next_mass_id()
	copy["x"] = float(copy["x"]) + float(copy["w"])
	trial.masses.append(copy)
	return commit_trial(_checked(trial, why), int(copy["id"]), why)


## Step one wall face of a mass through the window choices.
func cycle_face(cell: Vector3i, dir: int, step: int = 1) -> bool:
	if not plan.massed or dir > 3 or not plan.has(cell) or not plan.shows_wall(cell, dir):
		return false
	var current := plan.detail_at(cell, dir, plan.auto_door())
	var index := BlockPlan.DETAILS.find(current)
	var next := current
	while true:
		index = posmod(index + step, BlockPlan.DETAILS.size())
		next = BlockPlan.DETAILS[index]
		# Doors and shopfronts belong on the ground; balconies above it.
		if not (cell.y > 0 and next == &"shop") and not (cell.y == 0 and next == &"balcony"):
			break
	var why: Array = []
	var trial := _trial()
	var mass := trial.mass_of(cell)
	if mass.is_empty():
		return false
	(mass["faces"] as Dictionary)[trial.face_key(cell, dir)] = String(next)
	return commit_trial(_checked(trial, why), -1, why)


## Dress every part like the selected one (roof shape and colours included).
func apply_look_to_all() -> bool:
	var source := selected_mass()
	if source.is_empty():
		return false
	var why: Array = []
	var trial := _trial()
	for mass in trial.masses:
		for key in BlockMass.LOOK_KEYS:
			mass[key] = source[key]
		if int(mass["id"]) != selected:
			mass["faces"] = {}
	return commit_trial(_checked(trial, why), -1, why)


# --- blocks -------------------------------------------------------------------


## The cells from `wanted` that can be added. The result keeps one connected
## footprint, so a block away from the building is left out.
func addable(wanted: Array) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var shadow := plan.columns()
	var pending: Array[Vector3i] = []
	for cell: Vector3i in wanted:
		if BlockPlan.in_range(cell) and not plan.has(cell):
			pending.append(cell)
	var grew := true
	while grew and not pending.is_empty():
		grew = false
		for cell in pending.duplicate():
			var column := Vector2i(cell.x, cell.z)
			var touches := shadow.is_empty() or shadow.has(column)
			for step in BlockPlan.DIRS:
				touches = touches or shadow.has(column + step)
			if touches:
				shadow[column] = true
				out.append(cell)
				pending.erase(cell)
				grew = true
	if plan.cells.size() + out.size() > BlockPlan.MAX_CELLS:
		out.clear()
	return out


func add_cells(wanted: Array) -> int:
	var cells := addable(wanted)
	if cells.is_empty():
		if not wanted.is_empty() and not plan.has(wanted[0]):
			message_posted.emit("Start next to the building." if BlockPlan.in_range(wanted[0])
				else "That is as far as one building can go.")
		return 0
	_remember()
	plan.drop_masses()
	for cell in cells:
		plan.set_cell(cell, plan.paint)
	_emit_plan()
	return cells.size()


## False, with a message, when removing these would split the building in two.
func can_remove(wanted: Array) -> bool:
	var trial := BlockPlan.new()
	trial.cells = plan.cells.duplicate()
	for cell: Vector3i in wanted:
		trial.cells.erase(cell)
	return trial.is_connected_plan()


func remove_cells(wanted: Array) -> int:
	var cells: Array[Vector3i] = []
	for cell: Vector3i in wanted:
		if plan.has(cell):
			cells.append(cell)
	if cells.is_empty():
		return 0
	if not can_remove(cells):
		message_posted.emit("That block holds the building together.")
		return 0
	_remember()
	plan.drop_masses()
	for cell in cells:
		plan.erase_cell(cell)
	_emit_plan()
	return cells.size()


## Every cell of the ground rectangle between two columns.
func rect_cells(a: Vector2i, b: Vector2i, level: int = 0) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
		for z in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
			out.append(Vector3i(x, level, z))
	return out


## Dragging a wall: the whole wall, every storey of it, moves `steps` cells out
## (positive) or in (negative). Returns {add: [], remove: []} without applying.
func push_change(cell: Vector3i, dir: int, steps: int) -> Dictionary:
	var add: Array[Vector3i] = []
	var remove: Array[Vector3i] = []
	var columns: Array[Vector3i] = []
	for at in wall_stretch(cell, dir):
		for level in plan.level_count():
			var other := Vector3i(at.x, level, at.z)
			if plan.has(other) and plan.exposed(other, dir):
				columns.append(other)
	var step := Vector3i(BlockPlan.DIRS[dir].x, 0, BlockPlan.DIRS[dir].y) if dir < 4 else Vector3i.ZERO
	for at in columns:
		for k in range(1, steps + 1):
			var grown := at + step * k
			if not plan.has(grown) and BlockPlan.in_range(grown) and not grown in add:
				add.append(grown)
		for k in -steps:
			var cut := at - step * k
			if plan.has(cut) and not cut in remove:
				remove.append(cut)
	return {"add": add, "remove": remove}


## Dragging a roof: the section under it gains or loses `steps` storeys.
func raise_change(cell: Vector3i, steps: int) -> Dictionary:
	var add: Array[Vector3i] = []
	var remove: Array[Vector3i] = []
	for at in roof_section(cell):
		for k in range(1, steps + 1):
			var grown := at + Vector3i.UP * k
			if BlockPlan.in_range(grown) and not plan.has(grown):
				add.append(grown)
		for k in -steps:
			var cut := at + Vector3i.DOWN * k
			if plan.has(cut):
				remove.append(cut)
	return {"add": add, "remove": remove}


## One gesture's worth of blocks, as one undo step.
func apply_change(change: Dictionary) -> int:
	var add: Array = change.get("add", [])
	var remove: Array = change.get("remove", [])
	if not remove.is_empty():
		return remove_cells(remove)
	return add_cells(add) if not add.is_empty() else 0


## Take the colour already on a block (Alt-click).
func pick_paint(cell: Vector3i) -> void:
	if plan.has(cell):
		plan.paint = plan.paint_of(cell)
		changed.emit()


## Paint a wall (dir 0..3) or dress a roof (DIR_UP) with the current choices.
func paint_at(cell: Vector3i, dir: int) -> bool:
	if not plan.has(cell):
		return false
	var row: Dictionary = plan.cells[cell]
	var next := row.duplicate()
	if dir == BlockPlan.DIR_UP:
		next["r"] = plan.roof
		next["rc"] = plan.roof_color
	else:
		next["p"] = plan.paint
	if next == row:
		return false
	_remember()
	plan.drop_masses()
	if dir == BlockPlan.DIR_UP:
		# The whole flat section at this height, so a roof changes as one piece.
		for other in roof_section(cell):
			var changed_row: Dictionary = (plan.cells[other] as Dictionary).duplicate()
			changed_row["r"] = plan.roof
			changed_row["rc"] = plan.roof_color
			plan.cells[other] = changed_row
	else:
		plan.cells[cell] = next
	_emit_plan()
	return true


## The top blocks joined to this one at the same height.
func roof_section(cell: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if not plan.has(cell) or plan.has(cell + Vector3i.UP):
		return out
	var open: Array[Vector3i] = [cell]
	var seen := {cell: true}
	while not open.is_empty():
		var at: Vector3i = open.pop_back()
		out.append(at)
		for step in BlockPlan.DIRS:
			var next := at + Vector3i(step.x, 0, step.y)
			if not seen.has(next) and plan.has(next) and not plan.has(next + Vector3i.UP):
				seen[next] = true
				open.append(next)
	return out


## The straight stretch of wall through this face, on this storey.
func wall_stretch(cell: Vector3i, dir: int) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if dir > 3 or not plan.has(cell) or not plan.exposed(cell, dir):
		return out
	var along := Vector3i(1, 0, 0) if dir % 2 == 0 else Vector3i(0, 0, 1)
	out.append(cell)
	for sign_value in [-1, 1]:
		var next: Vector3i = cell + along * sign_value
		while plan.has(next) and plan.exposed(next, dir):
			out.append(next)
			next += along * sign_value
	return out


func cycle_detail(cell: Vector3i, dir: int, step: int = 1) -> bool:
	if dir > 3 or not plan.has(cell) or not plan.exposed(cell, dir):
		return false
	var current := plan.detail_at(cell, dir, plan.auto_door())
	var index := BlockPlan.DETAILS.find(current)
	var next := BlockPlan.DETAILS[posmod(index + step, BlockPlan.DETAILS.size())]
	# Doors and shopfronts belong on the ground; balconies above it.
	while (cell.y > 0 and next == &"shop") or (cell.y == 0 and next == &"balcony"):
		index += step
		next = BlockPlan.DETAILS[posmod(index + step, BlockPlan.DETAILS.size())]
	_remember()
	plan.drop_masses()
	plan.faces[Vector4i(cell.x, cell.y, cell.z, dir)] = next
	_emit_plan()
	return true


# --- yard ---------------------------------------------------------------------


func add_decor(point: Vector2) -> bool:
	if plan.decor.size() >= BlockPlan.MAX_DECOR:
		return false
	var cell := plan.cell_at(point)
	if plan.has(Vector3i(cell.x, 0, cell.y)):
		return false
	_remember()
	var snap := 0.25
	plan.decor.append({"id": decor_id, "x": snappedf(point.x, snap), "z": snappedf(point.y, snap), "turn": decor_turn})
	_emit_plan()
	return true


func decor_near(point: Vector2, reach: float = 1.0) -> int:
	var best := -1
	var nearest := reach
	for i in plan.decor.size():
		var distance := point.distance_to(Vector2(plan.decor[i]["x"], plan.decor[i]["z"]))
		if distance <= nearest:
			nearest = distance
			best = i
	return best


func remove_decor(index: int) -> bool:
	if index < 0 or index >= plan.decor.size():
		return false
	_remember()
	plan.decor.remove_at(index)
	_emit_plan()
	return true


# --- HUD surface --------------------------------------------------------------


func request_action(action: StringName, payload: Dictionary = {}) -> bool:
	var value := StringName(str(payload.get("value", "")))
	match action:
		&"set_tool":
			if not value in TOOLS:
				return false
			tool = value
			if not value in [&"build", &"paint", &"details", &"garden"]:
				plan.to_masses()
		&"begin_stroke":
			# A slider being dragged is one undo step, not hundreds.
			begin_stroke()
			return true
		&"end_stroke":
			end_stroke()
			return true
		&"select_mass":
			select_mass(int(payload.get("value", 0)))
			return true
		&"set_mass":
			# {"key": mass field, "value": new value} on the selected part.
			var key := str(payload.get("key", ""))
			if selected_mass().is_empty() or not (key in BlockMass.LOOK_KEYS or key == "floors"):
				return false
			var raw: Variant = payload.get("value")
			match key:
				"pitch":
					raw = clampf(float(raw), BlockMass.PITCH_MIN, BlockMass.PITCH_MAX)
				"gables":
					raw = clampi(int(raw), BlockMass.GABLES_AUTO, 15)
				"floors":
					raw = clampi(int(raw), 1, BlockPlan.MAX_LEVELS - int(selected_mass()["base"]))
				_:
					raw = str(raw)
			return set_mass(selected, {key: raw})
		&"remove_mass":
			return remove_mass(selected)
		&"duplicate_mass":
			return duplicate_mass(selected)
		&"apply_look_to_all":
			return apply_look_to_all()
		&"cycle_roof":
			return request_action(&"set_roof", {"value": BlockPlan.ROOFS[
				(BlockPlan.ROOFS.find(plan.roof) + 1) % BlockPlan.ROOFS.size()]})
		&"rotate_decor":
			decor_turn = (decor_turn + 1) % 4
		&"toggle_templates":
			templates_open = not templates_open
		&"frame":
			frame_requested.emit()
			return true
		&"advanced":
			advanced_requested.emit()
			return true
		&"set_paint":
			if not value in BlockPlan.PAINTS:
				return false
			# Picking a colour with nothing to paint means "new blocks in this colour".
			plan.paint = value
			dirty = true
		&"paint_all":
			_remember()
			plan.drop_masses()
			for cell: Vector3i in plan.cells:
				(plan.cells[cell] as Dictionary)["p"] = plan.paint
			_emit_plan()
			return true
		&"set_accent":
			if not value in BlockPlan.PAINTS:
				return false
			_remember()
			plan.accent = value
			_each_mass("accent", String(value))
			_emit_plan()
			return true
		&"set_style":
			if not value in BlockPlan.STYLES:
				return false
			_remember()
			plan.style = value
			_each_mass("style", String(value))
			_emit_plan()
			return true
		&"set_roof":
			if not value in BlockPlan.ROOFS:
				return false
			_remember()
			plan.roof = value
			_each_mass("roof", String(value))
			# The buttons set the whole building; the Paint tool sets one section.
			if tool != &"paint" and not plan.massed:
				for cell: Vector3i in plan.cells:
					(plan.cells[cell] as Dictionary)["r"] = &""
			_emit_plan()
			return true
		&"set_roof_color":
			if not value in BlockPlan.ROOF_COLORS:
				return false
			_remember()
			plan.roof_color = value
			_each_mass("roof_color", String(value))
			if tool != &"paint" and not plan.massed:
				for cell: Vector3i in plan.cells:
					(plan.cells[cell] as Dictionary)["rc"] = &""
			_emit_plan()
			return true
		&"set_use":
			if not value in [&"residential", &"commercial", &"civic", &"industrial"]:
				return false
			_remember()
			plan.use_tag = value
			_emit_plan()
			return true
		&"set_decor":
			if not value in BlockPlan.DECOR:
				return false
			decor_id = value
			tool = &"garden"
		&"shuffle":
			# A new roll of the automatic details; hand-set faces stay.
			_remember()
			plan.seed_value = plan.seed_value % 997 + 1
			_emit_plan()
			return true
		&"rename":
			var text := str(payload.get("value", "")).strip_edges().left(48)
			if text.is_empty() or text == plan.name:
				return false
			_remember()
			plan.name = text
		&"new_building":
			templates_open = false
			new_building()
			return true
		&"load_design":
			templates_open = false
			return load_design(value)
		&"undo":
			return undo()
		&"redo":
			return redo()
		&"save":
			save_requested.emit()
			return true
		&"build":
			build_requested.emit()
			return true
		&"close":
			close_requested.emit()
			return true
		_:
			return false
	changed.emit()
	return true


func _each_mass(key: String, value: Variant) -> void:
	for mass in plan.masses:
		mass[key] = value
	plan.rebuild_cells()


func get_snapshot() -> Dictionary:
	var compiled := plan.compile(design_id if design_id != &"" else &"draft")
	var size := plan.bounds().size
	var primary := "Build it" if site.is_empty() else "Build here"
	if mode == &"edit":
		primary = "Apply changes"
	elif standalone:
		primary = ""
	return {
		"primary_label": primary, "templates_open": templates_open,
		"site_status": site_status,
		"paints": _swatches(BlockPlan.PAINTS), "roof_colors": _swatches(BlockPlan.ROOF_COLORS),
		"styles": BlockPlan.STYLES, "roofs": BlockPlan.ROOFS, "decor_items": BlockPlan.DECOR,
		"tool": tool, "paint": plan.paint, "accent": plan.accent, "style": plan.style,
		"roof": plan.roof, "roof_color": plan.roof_color, "use": plan.use_tag, "decor": decor_id,
		"name": plan.name, "mode": mode, "hint": HINTS[tool],
		"cost_cents": compiled.calculate_base_cost() if compiled != null else 0,
		"blocks": plan.cells.size(), "floors": plan.level_count(), "size": size,
		"can_undo": not _undo.is_empty(), "can_redo": not _redo.is_empty(),
		"selected": selected_mass().duplicate(true), "parts": plan.masses.size(),
		"windows": BlockMass.WINDOWS, "spacings": BlockMass.SPACINGS, "materials": BlockMass.MATERIALS,
		"pitch_min": BlockMass.PITCH_MIN, "pitch_max": BlockMass.PITCH_MAX,
		"can_build": compiled != null and compiled.validate(), "dirty": dirty,
	}


static func _swatches(ids: Array[StringName]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in ids:
		out.append({"id": id, "color": BuildingMaterials.ALBEDO.get(id, Color.WHITE)})
	return out


## A design as a mesh centred on the origin, for the shelf's little pictures.
func preview_mesh(id: StringName) -> ArrayMesh:
	var source := BlueprintLibrary.load_blueprint(id)
	var shown := BlockPlan.from_blueprint(source)
	if shown == null or shown.is_empty():
		return null
	return BlockMeshBuilder.build(shown, shown.bounds().get_center())


## The template shelf: every catalog design and the player's own.
func list_designs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for design in BlueprintLibrary.list_all():
		var mine := FileAccess.file_exists(BlueprintLibrary.user_path(design.id))
		out.append({
			"id": design.id, "name": design.name,
			"group": "My designs" if mine else String(design.use_tag).capitalize(),
			"floors": design.storeys(),
		})
	# Homes first: they are what a district needs most.
	var order := ["Residential", "Commercial", "Mixed Use", "Civic", "Industrial", "My designs"]
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		var left := order.find(x["group"])
		var right := order.find(y["group"])
		if left != right:
			return left < right
		return int(x["floors"]) < int(y["floors"]))
	return out
