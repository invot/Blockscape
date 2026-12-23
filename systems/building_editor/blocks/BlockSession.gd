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
signal frame_selection_requested()   ## look at the selected part
signal step_made()            ## one more step, undo or redo is final: the draft is behind
signal replacing()            ## unsaved work is about to be replaced by another design
signal discard_requested(id: StringName)   ## forget a stored draft; empty = this one
signal preview_changed(plan: BlockPlan)   ## show this instead of the plan; null ends it
signal gesture_changed(gesture: Dictionary)   ## the live drag, cheap enough for every motion

## The toolbar's tools; `build`, `paint` and `details` edit block by block.
const TOOLS: Array[StringName] = [&"select", &"box", &"l", &"u", &"tower", &"garden", &"build", &"paint", &"details"]
## Drag sizes a plain click drops, in metres.
const DROP_SIZE := {&"box": Vector2(8, 6), &"l": Vector2(10, 9), &"u": Vector2(12, 9), &"tower": Vector2(5, 5)}
const MAX_HISTORY := 120
## What the finest drag snaps to while Shift lifts the half-metre grid: walls live on
## the quarter metre (WallSegment.STRUCTURAL_GRID).
const FINE_STEP := 0.25
## Shelf ids of unfinished work start with this; the rest is the draft's subject.
const DRAFT_PREFIX := "draft:"
const PAYLOAD_FORMAT := 1
const HINTS := {
	&"select": "Click a part, then drag its dots to resize or raise it, or drag the part to move it. Click a selected wall or roof to change it. Middle-drag turns the view, right-drag moves it.",
	&"box": "Drag on the ground to size a house block, or just click. Drop one on a roof to add a storey there. Esc cancels.",
	&"l": "Drag or click to drop an L-shaped wing. Each arm stays adjustable. Esc cancels.",
	&"u": "Drag or click to drop a U-shaped block. Each arm stays adjustable. Esc cancels.",
	&"tower": "Drag or click to drop a round tower. Esc cancels.",
	&"build": "Click to add, right-click to remove. Drag the ground for a footprint, a roof up for storeys, a wall to push or pull. Middle-drag turns the view, right-drag moves it.",
	&"paint": "Click or drag over walls to paint them. Click a roof to give that section the chosen roof and colour.",
	&"details": "Click a wall to change it: window, tall window, arch, porthole, balcony, door, shopfront, plain. Right-click steps back.",
	&"garden": "Click the ground to plant. Right-click removes. R turns the next one.",
}

const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Splitter := preload("res://systems/building_editor/build_mode/bm2_2_b/PartSplitter.gd")

var plan := BlockPlan.new()
var tool: StringName = &"select"
## The selected mass's id, 0 when nothing is selected.
var selected := 0
## What a style action applies to: one of BlockChoices.SCOPES.
var scope: StringName = &"building"
## The wall bay or roof last clicked, as BlockPlan.place_of() gives it, so it stays with
## its part through any edit. Empty when nothing was.
var surface: Dictionary = {}
var decor_id: StringName = &"tree"
var decor_turn := 0
## "new" places a fresh building; "edit" reshapes one already standing.
var mode: StringName = &"new"
## The id this design compiles under. Undo returns to an earlier design's own id.
var design_id: StringName:
	get:
		return _design_ids.get(_design, &"")
	set(value):
		_design_ids[_design] = value
## Differs from what it was opened with, or from what was last built.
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
## Where the standing building came from (BlueprintLibrary.shell_kind()); empty for a
## new one. An authored shell is never replaced by blocks (CR-090).
var source_kind: StringName = &""
## The player accepted that applying, or saving, rebuilds a shell not made of blocks.
var apply_rebuild_accepted := false
var save_rebuild_accepted := false
## {"state": &"none" | &"restored" | &"stale", "text": String}
var recovery: Dictionary = NO_RECOVERY
## The live gesture the view publishes; see gesture_changed.
var gesture: Dictionary = {}
var snap_m := BlockMass.STEP
## How serious the last message is: &"info", &"success", &"warning" or &"error".
var message_level: StringName = &"info"

## Kept by BlockDraftBook: where this session's unfinished work is stored.
var draft_book: BlockDraftBook = null
var draft_scope := ""
var draft_subject := ""
var draft_digest := ""
var draft_state: StringName = &"none"
var draft_stored := false
## The payload as last read or written; keys this build does not know are written back.
var draft_payload: Dictionary = {}

const NO_RECOVERY := {"state": &"none", "text": ""}

var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _redo_kept: Array[Dictionary] = []
var _unsettled := false
var _stroke_open := false
var _stroke_saved := false
## A slider's stroke was taken back while it is still held: it changes nothing more.
var _stroke_muted := false
## Which design the plan belongs to. Its compile id and library file are looked up by
## this key, so undo across a template change finds the right ones again.
var _design := 0
var _designs := 0
var _design_ids: Dictionary = {}
var _library_ids: Dictionary = {}   ## design key -> the file in My designs it saves to
var _saved_plans: Dictionary = {}   ## design key -> the plan that file holds
var _authored: Dictionary = {}      ## design key -> {"id", "plan"} of a detailed design
## The history entry the session opened with, and the plan `dirty` compares against.
var _opened: Dictionary = {}
var _baseline: Dictionary = {}
var _previewing := false
static var _family_meshes: Dictionary = {}


func _init() -> void:
	new_building()
	mark_clean()
	_clear_history()


# --- documents ----------------------------------------------------------------


## A small starter cottage, so the canvas is never empty.
func new_building() -> void:
	_announce_replacing()
	_start_over()
	frame_requested.emit()


func _start_over() -> void:
	_remember()
	var fresh := BlockPlan.new()
	var house := BlockMass.make(Rect2(0, 0, 6, 6))
	house["id"] = 1
	fresh.masses.append(house)
	fresh.massed = true
	fresh.seed_value = randi() % 997 + 1
	fresh.rebuild_cells()
	Choices.set_family(fresh, Styles.DEFAULT, {"scope": &"building", "part": 1, "surface": {}})
	plan = fresh
	surface = {}
	selected = 1
	_next_design(&"")
	_place_on_site()
	_emit_plan()


func load_blueprint(blueprint: BuildingBlueprint, keep_id: bool = false) -> bool:
	var loaded := BlockPlan.from_blueprint(blueprint)
	if loaded == null:
		say("That design can't be opened as blocks.", &"error")
		return false
	loaded.name = blueprint.name
	_replace_plan(loaded, blueprint.id if keep_id else &"")
	return true


## Another design takes the canvas, as one undo step.
func _replace_plan(loaded: BlockPlan, id: StringName, part: int = 0) -> void:
	_announce_replacing()
	_remember()
	# Every design opens as draggable parts, whatever it was built with.
	loaded.to_masses()
	plan = loaded
	surface = {}
	selected = part if plan.mass_index(part) >= 0 else _biggest_part()
	_next_design(id)
	_place_on_site()
	_emit_plan()
	frame_requested.emit()


func _biggest_part() -> int:
	var found := 0
	var biggest := 0.0
	for mass in plan.masses:
		var volume := BlockMass.area(mass).get_area() * int(mass["floors"])
		if volume > biggest:
			biggest = volume
			found = int(mass["id"])
	return found


func _next_design(id: StringName) -> void:
	_designs += 1
	_design = _designs
	design_id = id


func _announce_replacing() -> void:
	if dirty and saved_state() != &"saved":
		replacing.emit()


func load_design(id: StringName) -> bool:
	if String(id).begins_with(DRAFT_PREFIX):
		return _load_draft(id)
	var blueprint := BlueprintLibrary.load_blueprint(id)
	if blueprint == null:
		return false
	var kind := BlueprintLibrary.shell_kind(blueprint)
	# A stock or detailed design is copied; the player's own blocks are updated in place.
	var detailed := blueprint.has_authoring()
	var mine := FileAccess.file_exists(BlueprintLibrary.user_path(id)) and not detailed
	if not load_blueprint(blueprint, mine):
		return false
	if mine:
		_library_ids[_design] = id
		if kind == &"blocks":
			_saved_plans[_design] = plan.to_dict()
	if detailed:
		_authored[_design] = {"id": id, "plan": plan.to_dict()}
		say("This is a block copy. The detailed design stays as it is.")
	return true


## Work found on the shelf: a design replaced before it was saved, or a draft whose
## building or lot is gone. It always opens as a design of its own.
func _load_draft(id: StringName) -> bool:
	var payload := draft_book.shelf_payload(self, id) if draft_book != null else {}
	var loaded := plan_in(payload)
	if loaded == null:
		say("That draft can't be opened.", &"error")
		return false
	_replace_plan(loaded, &"", int(payload.get("selected", 0)))
	_adopt_library(payload)
	draft_book.adopted(self, id)
	return true


## The design in the library this block copy was made from while nothing in it has
## changed, so Fine-tune opens the original and not the copy. Null otherwise.
func untouched_original() -> BuildingBlueprint:
	var from: Dictionary = _authored.get(_design, {})
	if from.is_empty() or from["plan"] != plan.to_dict():
		return null
	return BlueprintLibrary.load_blueprint(from["id"])


## The building as every other system reads it. Null while there are no blocks.
func blueprint() -> BuildingBlueprint:
	if design_id == &"":
		design_id = BlueprintLibrary.fresh_id()
	return plan.compile(design_id)


# --- saved, draft and applied -------------------------------------------------


func say(text: String, level: StringName = &"info") -> void:
	message_level = level
	message_posted.emit(text)


## The standing building has just been loaded: this is what "no changes" means, and
## undo stops here.
func mark_opened(source: BuildingBlueprint) -> void:
	source_kind = BlueprintLibrary.shell_kind(source)
	mark_clean()
	_clear_history()
	_opened = _entry()


## The plan as it is now has been built, or is the untouched start of a new design.
func mark_clean() -> void:
	_baseline = plan.to_dict()
	dirty = false


func has_changes() -> bool:
	return dirty


func _sync_dirty() -> void:
	dirty = _baseline.is_empty() or _baseline != plan.to_dict()


func _clear_history() -> void:
	_undo.clear()
	_redo.clear()
	_redo_kept.clear()
	_unsettled = false


## The My designs file this design saves to, or empty when it has none yet.
func library_id() -> StringName:
	return _library_ids.get(_design, &"")


func note_saved(id: StringName) -> void:
	_library_ids[_design] = id
	_saved_plans[_design] = plan.to_dict()
	changed.emit()


func saved_state() -> StringName:
	if library_id() == &"":
		return &"unsaved"
	return &"saved" if _saved_plans.get(_design, {}) == plan.to_dict() else &"changed"


func applied_state() -> StringName:
	if mode != &"edit":
		return &"new"
	return &"changed" if dirty else &"same"


## Whether Build or Apply is on offer: {"ok": bool, "reason": String}. Enter and the
## button share this one rule.
func build_status(compiled: BuildingBlueprint) -> Dictionary:
	var reason := ""
	if standalone:
		reason = "There is no district here to build in. Save keeps this design."
	elif compiled == null:
		reason = "Add a block first."
	elif not compiled.validate():
		reason = _why_invalid(compiled)
	elif mode == &"edit" and not dirty:
		reason = "Nothing has changed yet."
	elif mode == &"edit" and source_kind == &"authored":
		reason = "This building was made in the detailed editor, so blocks can't replace it. Save keeps a copy."
	return {"ok": reason.is_empty(), "reason": reason}


## What stops a building that has blocks, in the player's words.
static func _why_invalid(compiled: BuildingBlueprint) -> String:
	if compiled.name.strip_edges().is_empty():
		return "Give the building a name first."
	for floor_data in compiled.floors:
		if floor_data.walls.size() > FloorData.MAX_WALLS:
			return "Floor %d has too many separate walls. Join or remove some parts." % (floor_data.floor_index + 1)
		for wall in floor_data.walls:
			if wall.validate():
				continue
			var bare := wall.duplicate_wall()
			bare.openings.clear()
			if bare.validate():
				var out := (wall.end_pt - wall.start_pt).orthogonal()
				var dir := (0 if out.y < 0.0 else 2) if absf(out.y) > absf(out.x) else (1 if out.x > 0.0 else 3)
				return "A door or window does not fit in the %s, floor %d. Choose another one there." % [
					Choices.FACES[dir].to_lower(), floor_data.floor_index + 1]
			return "A wall on floor %d is too short or too high. Change the size of that part." % (floor_data.floor_index + 1)
	return "This building has a part that cannot be built. Undo the last change."


## Everything needed to pick this up again, in plain data (CR-091). A drag that is
## still held counts from where it began.
func to_payload() -> Dictionary:
	var from := _entry()
	if _stroke_open and _stroke_saved:
		from = _undo.back()
	var out := draft_payload.duplicate(true)
	out.merge({
		"format": PAYLOAD_FORMAT, "plan": from["plan"], "selected": from["selected"],
		"mode": String(mode), "instance_id": String(instance_id), "lot_id": String(lot_id),
		"library_id": String(_library_ids.get(from["design"], &"")),
	}, true)
	return out


## The plan inside a stored payload, or null when this build cannot read it.
static func plan_in(payload: Dictionary) -> BlockPlan:
	var data: Variant = payload.get("plan")
	if int(payload.get("format", 0)) != PAYLOAD_FORMAT or not data is Dictionary:
		return null
	var found := BlockPlan.from_dict(data)
	return null if found == null or found.is_empty() else found


## Take up stored work. On a standing building it is one undo step away from what
## stands there; a new design just continues.
func resume(payload: Dictionary) -> bool:
	var found := plan_in(payload)
	if found == null:
		return false
	draft_payload = payload.duplicate(true)
	draft_stored = true
	if found.to_dict() == plan.to_dict():
		return true
	found.to_masses()
	_remember()
	plan = found
	selected = int(payload.get("selected", 0))
	if mode != &"edit":
		_next_design(&"")
		_baseline = {}
	_adopt_library(payload)
	_emit_plan()
	if mode != &"edit":
		_clear_history()
	recovery = {"state": &"restored", "text": "Your unfinished changes are back. Undo shows the building as it stands."
		if mode == &"edit" else "Your unfinished design is back."}
	changed.emit()
	return true


func _adopt_library(payload: Dictionary) -> void:
	var id := StringName(str(payload.get("library_id", "")))
	if id == &"" or not FileAccess.file_exists(BlueprintLibrary.user_path(id)):
		return
	_library_ids[_design] = id
	if mode != &"edit":
		design_id = id
	var stored := BlueprintLibrary.load_blueprint(id)
	if stored != null:
		_saved_plans[_design] = stored.blocks


## Back to the standing building, or to a fresh starter house, as one step.
func discard_changes() -> void:
	if not _opened.is_empty():
		_remember()
		_take(_opened)
		_emit_plan()
	else:
		_start_over()
		mark_clean()
	recovery = NO_RECOVERY
	discard_requested.emit(&"")
	changed.emit()
	frame_requested.emit()


func set_gesture(next: Dictionary) -> void:
	if next == gesture:
		return
	gesture = next
	gesture_changed.emit(gesture)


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
	end_stroke()
	_stroke_open = true
	_stroke_saved = false


func end_stroke() -> void:
	_stroke_muted = false
	if not _stroke_open:
		return
	_stroke_open = false
	if _unsettled:
		_settle()
		changed.emit()


func is_stroke_open() -> bool:
	return _stroke_open


## Put everything back to where the stroke began, as if it never happened.
func cancel_stroke() -> void:
	if not _stroke_open:
		return
	_stroke_open = false
	_stroke_muted = true
	if not _unsettled:
		return
	_unsettled = false
	_take(_undo.pop_back())
	_redo = _redo_kept
	_redo_kept = []
	_emit_plan()


## Every change calls this first. _emit_plan() (or _settle()) then closes the step.
func _remember() -> void:
	if _stroke_open and _stroke_saved:
		return
	_stroke_saved = true
	_redo_kept = _redo
	_redo = []
	_undo.append(_entry())
	_unsettled = true
	recovery = NO_RECOVERY


## A step that changed nothing leaves no trace; any other one is now final.
func _settle() -> void:
	if not _unsettled or _stroke_open:
		return
	_unsettled = false
	var before: Dictionary = _undo.back()
	if before["design"] == _design and before["plan"] == plan.to_dict():
		_undo.pop_back()
		_redo = _redo_kept
	else:
		if _undo.size() > MAX_HISTORY:
			_undo.pop_front()
		step_made.emit()
	_redo_kept = []


## Neither runs inside a drag: the drag is not a step yet.
func undo() -> bool:
	if _undo.is_empty() or _stroke_open:
		return false
	_redo.append(_entry())
	_step_to(_undo.pop_back())
	return true


func redo() -> bool:
	if _redo.is_empty() or _stroke_open:
		return false
	_undo.append(_entry())
	_step_to(_redo.pop_back())
	return true


func _entry() -> Dictionary:
	return {"plan": plan.to_dict(), "design": _design, "site": site, "selected": selected}


func _step_to(entry: Dictionary) -> void:
	_take(entry)
	recovery = NO_RECOVERY
	step_made.emit()
	_emit_plan()


func _take(entry: Dictionary) -> void:
	plan = BlockPlan.from_dict(entry["plan"])
	_design = entry["design"]
	selected = entry["selected"]
	# A step taken on an earlier site keeps to the one the session is on now.
	if not site.is_empty() and not (entry["site"] as Dictionary).is_empty():
		site = entry["site"]


func _emit_plan() -> void:
	if plan.mass_index(selected) < 0:
		selected = 0
	if not surface.is_empty() and Choices.surface_info(plan, surface).is_empty():
		surface = {}
	_previewing = false
	_sync_dirty()
	_settle()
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


## Remember the wall bay or roof under a click: what the surface scope works on.
func select_surface(cell: Vector3i, dir: int) -> void:
	var mass := plan.mass_of(cell)
	var next: Dictionary = {}
	if not mass.is_empty():
		next = {"sid": int(mass["id"]), "face": BuildDetail.FACE_ROOF} if dir == BlockPlan.DIR_UP else plan.place_of(cell, dir)
	if next == surface:
		return
	surface = next
	changed.emit()


## What a style action would apply to. The part scope follows the selected part.
func _target(payload: Dictionary) -> Dictionary:
	var wanted := StringName(str(payload.get("scope", scope)))
	return {"scope": wanted if wanted in Choices.SCOPES else &"building", "part": selected, "surface": surface}


## Do one style action on a copy. Null when it would change nothing.
func _styled_trial(action: StringName, payload: Dictionary) -> BlockPlan:
	var trial := plan.duplicate_plan()
	if trial == null or not Choices.apply(trial, action, payload, _target(payload)):
		return null
	return null if _is_plan(trial) else trial


## True when `trial` is the plan as it is, give or take how old hand-set bays are stored.
func _is_plan(trial: BlockPlan) -> bool:
	var data := trial.to_dict()
	return data == plan.to_dict() or (plan.massed and data == _trial().to_dict())


## Show what a style action would do, without doing it. clear_preview() takes it back.
func preview_action(action: StringName, payload: Dictionary = {}) -> bool:
	var trial := _styled_trial(action, payload) if action in Choices.ACTIONS and not _stroke_open else null
	if trial == null:
		clear_preview()
		return false
	_previewing = true
	preview_changed.emit(trial)
	return true


func clear_preview() -> void:
	if _previewing:
		_previewing = false
		preview_changed.emit(null)


## A finished sample house of one family, front to -Z, for a style card.
func family_mesh(id: StringName) -> ArrayMesh:
	if not id in Styles.ids():
		return null
	if not _family_meshes.has(id):
		var sample := BlockPlan.new()
		var house := BlockMass.make(Rect2(0, 0, 6.5, 5.5), 0, 2)
		house["id"] = 1
		sample.masses.append(house)
		sample.massed = true
		sample.seed_value = 7
		sample.rebuild_cells()
		Choices.set_family(sample, id, {"scope": &"building", "part": 1, "surface": {}})
		_family_meshes[id] = BlockMeshBuilder.build(sample, sample.bounds().get_center())
	return _family_meshes[id]


func _trial() -> BlockPlan:
	var copy := plan.duplicate_plan()
	copy.to_masses()
	# Bays may be about to move: old hand-set ones get a place in metres first.
	Choices.convert_all(copy)
	return copy


## `rect` on the grid of a drag: half metres, or finer while Shift is held.
static func snap_area(rect: Rect2, step: float, least: float = BlockMass.MIN_SIZE) -> Rect2:
	if is_equal_approx(step, BlockMass.STEP):
		return BlockMass.snap_area(rect, least)
	return Rect2(rect.position.snapped(Vector2.ONE * step),
		rect.size.snapped(Vector2.ONE * step).clamp(Vector2.ONE * least, Vector2.ONE * BlockMass.MAX_SIZE))


## The plan with `kind` dropped over `area` from storey `base` up, or null (with
## `why` filled) when it cannot go there. A part dropped away from the building
## slides up to it.
func trial_add(kind: StringName, area: Rect2, base: int = 0, why: Array = [], step: float = BlockMass.STEP) -> BlockPlan:
	if not kind in BlockMass.KINDS:
		return null
	var trial := _trial()
	var rect := snap_area(area, step, BlockMass.MIN_SIZE if kind in [&"box", &"tower"] else 6.0)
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
	var family := str(like.get("family", trial.family))
	for part in BlockMass.parts(&"box" if kind == &"tower" else kind, rect):
		var mass := BlockMass.make(part, base, 1, look)
		mass["id"] = trial.next_mass_id()
		if family != "":
			mass["family"] = family
		if not like.is_empty():
			_copy_part_rows(trial, int(like["id"]), int(mass["id"]))
		if kind == &"tower":
			mass["shape"] = "tower"
			mass["floors"] = maxi(2, trial.level_count() + 1 - base) # _checked() keeps the limit.
			mass["roof"] = "hip"
			mass["pitch"] = 45.0
			if trial.is_styled(mass):
				# A tower is crowned whatever the family gives a box of that size.
				Choices.set_part(trial, int(mass["id"]), "roof", "hip", BuildDetail.CUSTOM)
				Choices.set_part(trial, int(mass["id"]), "pitch", 45.0, BuildDetail.CUSTOM)
		trial.masses.append(mass)
	var built := trial.cells.size() if kind != &"tower" else -1
	var checked := _checked(trial, why)
	if checked != null and built >= 0 and checked.cells.size() == built:
		why.append("That space is already built.")
		return null
	return checked


## A new part matches the one it joins, down to what was chosen for that by hand.
static func _copy_part_rows(trial: BlockPlan, from: int, to: int, all: bool = false) -> void:
	for row: Variant in trial.overrides.duplicate():
		if BuildDetail.is_usable(row) and int(row["sid"]) == from and (all or int(row["face"]) == BuildDetail.FACE_PART):
			var copy: Dictionary = (row as Dictionary).duplicate(true)
			copy["sid"] = to
			trial.overrides.append(copy)


## The plan with mass `id` given new values (any BlockMass field), or null.
func trial_mass(id: int, values: Dictionary, why: Array = []) -> BlockPlan:
	var trial := _trial()
	var index := trial.mass_index(id)
	if index < 0:
		return null
	var mass := trial.masses[index]
	for key: String in values:
		mass[key] = values[key]
	if trial.is_styled(mass):
		_choose_look(trial, mass, values)
	return _checked(trial, why)


## The Wave 1 look fields on a part that wears a family: the same thing as a choice.
static func _choose_look(trial: BlockPlan, mass: Dictionary, values: Dictionary) -> void:
	var target := {"scope": &"part", "part": int(mass["id"]), "surface": {}}
	for key: String in values:
		var field := StringName(key)
		var value: Variant = values[key]
		match key:
			"paint", "material":
				field = &"wall"
				value = mass["paint"] if mass["material"] == "paint" else "%s|%s" % [mass["material"], mass["paint"]]
			"roof_color":
				field = &"roof_finish"
			"style":
				Choices.set_family(trial, Styles.from_style(StringName(str(value))), target)
				continue
			"trim", "accent", "windows", "spacing", "roof", "pitch", "gables":
				pass
			_:
				continue
		Choices.choose(trial, field, value, BuildDetail.CUSTOM, target)


func trial_remove(id: int, why: Array = []) -> BlockPlan:
	var trial := _trial()
	var index := trial.mass_index(id)
	if index < 0:
		return null
	if trial.masses.size() == 1:
		why.append("That is the last part. Drop another one first.")
		return null
	trial.remove_part(id)
	return _checked(trial, why)


func _checked(trial: BlockPlan, why: Array) -> BlockPlan:
	for mass in trial.masses:
		BlockMass.limit_floors(mass)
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
	if plan.has_ground() and not trial.has_ground():
		why.append("The building needs something on the ground floor.")
		return null
	if not trial.is_connected_plan():
		why.append("The parts have to touch to make one building.")
		return null
	return trial


## Make a trial the real plan, as one undo step. `reason` explains a refusal.
func commit_trial(trial: BlockPlan, select: int = -1, reason: Array = []) -> bool:
	if trial == null:
		if not reason.is_empty():
			say(str(reason[0]), &"warning")
		return false
	if _is_plan(trial):
		return false
	_remember()
	plan = trial
	if select >= 0:
		selected = select
	_emit_plan()
	return true


func add_mass(kind: StringName, area: Rect2, base: int = 0, step: float = BlockMass.STEP) -> bool:
	var why: Array = []
	var trial := trial_add(kind, area, base, why, step)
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
	_copy_part_rows(trial, id, int(copy["id"]), true)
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
	return _choose_at(cell, dir, &"detail", next)


## One wall bay gets one hand-made choice, as one undo step.
func _choose_at(cell: Vector3i, dir: int, field: StringName, value: Variant) -> bool:
	var trial := _trial()
	var mass := trial.mass_of(cell)
	if mass.is_empty():
		return false
	var target := {"scope": &"surface", "part": 0, "surface": trial.place_of(cell, dir)}
	if not Choices.choose(trial, field, value, BuildDetail.CUSTOM, target):
		return false
	var why: Array = []
	if not commit_trial(_checked(trial, why), -1, why):
		return false
	if field == &"detail":
		_say_if_door_stays(plan.face_of(target["surface"]), StringName(str(value)))
	return true


## Taking away the last place for a door leaves the door: say so instead of looking broken.
func _say_if_door_stays(key: Vector4i, wanted: StringName) -> void:
	if key.y == 0 and wanted != &"door" and plan.detail_at(Vector3i(key.x, 0, key.z), key.w, plan.auto_door()) == &"door":
		say("A building needs a door, and this is the best place left. Put one somewhere else first.", &"warning")


## Dress every part like the selected one (roof shape and colours included).
func apply_look_to_all() -> bool:
	if selected_mass().is_empty():
		return false
	return commit_trial(_styled_trial(&"match_selection", {"scope": &"part"}))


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
	if plan.massed:
		return _edit_parts(addable(wanted), true)
	var cells := addable(wanted)
	if cells.is_empty():
		if not wanted.is_empty() and not plan.has(wanted[0]):
			say("Start next to the building." if BlockPlan.in_range(wanted[0])
				else "That is as far as one building can go.", &"warning")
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
	return trial.is_connected_plan() and (trial.has_ground() or trial.is_empty() or not plan.has_ground())


func remove_cells(wanted: Array) -> int:
	var cells: Array[Vector3i] = []
	for cell: Vector3i in wanted:
		if plan.has(cell):
			cells.append(cell)
	if cells.is_empty():
		return 0
	if not can_remove(cells):
		say("That block holds the building together.", &"warning")
		return 0
	if plan.massed:
		return _edit_parts(cells, false)
	_remember()
	plan.drop_masses()
	for cell in cells:
		plan.erase_cell(cell)
	_emit_plan()
	return cells.size()


## Add or take away blocks of a building made of parts, which stays one: untouched parts
## keep everything, a cut part is split, and hand-made choices stay where they were.
func _edit_parts(cells: Array[Vector3i], adding: bool) -> int:
	if cells.is_empty():
		return 0
	var trial := _trial()
	if not Splitter.apply(trial, cells, adding, selected):
		say("A round tower can only change as a whole.", &"warning")
		return 0
	var why: Array = []
	return cells.size() if commit_trial(_checked(trial, why), -1, why) else 0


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
		_remember()
		plan.paint = plan.paint_of(cell)
		_sync_dirty()
		_settle()
		changed.emit()


## Paint a wall (dir 0..3) or dress a roof (DIR_UP) with the current choices.
func paint_at(cell: Vector3i, dir: int) -> bool:
	if not plan.has(cell):
		return false
	if plan.massed:
		if dir != BlockPlan.DIR_UP:
			return plan.shows_wall(cell, dir) and _choose_at(cell, dir, &"wall", plan.paint)
		return set_mass(int(plan.mass_of(cell)["id"]), {"roof": String(plan.roof), "roof_color": String(plan.roof_color)})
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
	if plan.massed:
		return cycle_face(cell, dir, step)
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
	clear_preview()
	if action in Choices.ACTIONS:
		if _stroke_muted or not commit_trial(_styled_trial(action, payload)):
			return false
		if action == &"choose" and str(payload.get("field", "")) == "detail" and _target(payload)["scope"] == &"surface":
			_say_if_door_stays(plan.face_of(surface) if not surface.is_empty() else BlockPlan.NO_FACE, value)
		return true
	# The Wave 1 buttons on a building that wears a family choose the same things.
	if plan.massed and plan.is_styled(plan.masses[0] if not plan.masses.is_empty() else {}):
		match action:
			&"set_style" when value in BlockPlan.STYLES:
				return request_action(&"set_family", {"value": Styles.from_style(value), "scope": &"building"})
			&"set_accent" when value in BlockPlan.PAINTS:
				return request_action(&"choose", {"field": &"accent", "value": value, "scope": &"building"})
			&"set_roof" when value in BlockPlan.ROOFS:
				return request_action(&"choose", {"field": &"roof", "value": value, "scope": &"building"})
			&"set_roof_color" when value in BlockPlan.ROOF_COLORS:
				return request_action(&"choose", {"field": &"roof_finish", "value": value, "scope": &"building"})
	match action:
		&"set_scope":
			if not value in Choices.SCOPES:
				return false
			scope = value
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
			if _stroke_muted or selected_mass().is_empty() or not (key in BlockMass.LOOK_KEYS or key == "floors"):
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
		&"frame_selection":
			frame_selection_requested.emit()
			return true
		&"discard_draft":
			var id := StringName(str(payload.get("value", "")))
			if id != &"":
				discard_requested.emit(id)
			else:
				discard_changes()
			return true
		&"dismiss_recovery":
			recovery = NO_RECOVERY
		&"advanced":
			advanced_requested.emit()
			return true
		&"set_paint":
			if not value in BlockPlan.PAINTS:
				return false
			# Picking a colour with nothing to paint means "new blocks in this colour".
			_remember()
			plan.paint = value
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
			var status := build_status(plan.compile(&"draft"))
			if not status["ok"]:
				say(status["reason"], &"warning")
				return false
			build_requested.emit()
			return true
		&"close":
			close_requested.emit()
			return true
		_:
			return false
	_sync_dirty()
	_settle()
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
	var status := build_status(compiled)
	var target := _target({})
	var part := selected_mass().duplicate(true)
	if plan.is_styled(selected_mass()):
		# The Wave 1 fields show what the part really wears.
		var look := plan.look_of(selected_mass())
		part.merge({"roof": String(look["roof"]), "pitch": look["pitch"], "gables": look["gables"], "windows": String(look["windows"]),
			"spacing": String(look["spacing"]), "trim": String(look["trim"]), "accent": String(look["accent"]),
			"roof_color": String(look["roof_finish"])}, true)
	return {
		"scope": scope, "families": _families(), "family": Choices.family_of(plan, target),
		"choices": Choices.choice_rows(plan, target), "surface": Choices.surface_info(plan, surface),
		"counts": Choices.counts(plan, target), "at_baseline": not dirty,
		"primary_label": primary, "templates_open": templates_open,
		"site_status": site_status,
		"paints": _swatches(BlockPlan.PAINTS), "roof_colors": _swatches(BlockPlan.ROOF_COLORS),
		"styles": BlockPlan.STYLES, "roofs": BlockPlan.ROOFS, "decor_items": BlockPlan.DECOR,
		"tool": tool, "paint": plan.paint, "accent": plan.accent, "style": plan.style,
		"roof": plan.roof, "roof_color": plan.roof_color, "use": plan.use_tag, "decor": decor_id,
		"name": plan.name, "mode": mode, "hint": HINTS[tool],
		"cost_cents": compiled.calculate_base_cost() if compiled != null else 0,
		"blocks": plan.cells.size(), "floors": plan.level_count(), "size": size,
		"can_undo": not _undo.is_empty() and not _stroke_open,
		"can_redo": not _redo.is_empty() and not _stroke_open,
		"selected": part, "parts": plan.masses.size(),
		"windows": BlockMass.WINDOWS, "spacings": BlockMass.SPACINGS, "materials": BlockMass.MATERIALS,
		"pitch_min": BlockMass.PITCH_MIN, "pitch_max": BlockMass.PITCH_MAX,
		"can_build": status["ok"], "build_reason": status["reason"], "dirty": dirty,
		"applied_state": applied_state(), "saved_state": saved_state(), "draft_state": draft_state,
		"recovery": recovery, "can_discard": dirty or draft_stored, "source_kind": source_kind,
		"can_fine_tune": compiled != null and (mode != &"edit" or not dirty or source_kind == &"authored"),
		"snap_m": snap_m, "selected_id": selected,
	}


static func _families() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in Styles.ids():
		out.append({"id": id, "label": Styles.Manifest.label(id)})
	return out


static func _swatches(ids: Array[StringName]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in ids:
		out.append({"id": id, "color": BuildingMaterials.ALBEDO.get(id, Color.WHITE)})
	return out


## A design as a mesh centred on the origin, for the shelf's little pictures.
func preview_mesh(id: StringName) -> ArrayMesh:
	var shown: BlockPlan = null
	if String(id).begins_with(DRAFT_PREFIX):
		shown = plan_in(draft_book.shelf_payload(self, id)) if draft_book != null else null
	else:
		shown = BlockPlan.from_blueprint(BlueprintLibrary.load_blueprint(id))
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
	if draft_book != null:
		out.append_array(draft_book.shelf_rows(self))
	# Unfinished work, then homes: they are what a district needs most.
	var order := ["Unfinished", "Residential", "Commercial", "Mixed Use", "Civic", "Industrial", "My designs"]
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		var left := order.find(x["group"])
		var right := order.find(y["group"])
		if left != right:
			return left < right
		return int(x["floors"]) < int(y["floors"]))
	return out
