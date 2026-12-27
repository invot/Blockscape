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
## Metres of ground known round a building while something is dragged over it.
const LAWN := 8.0
const TOOLS: Array[StringName] = [&"select", &"box", &"l", &"u", &"tower", &"garden", &"build", &"paint", &"details", &"cut", &"attach", &"climber", &"prune", &"detail", &"window", &"erase"]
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
	&"window": "Click a wall for a window, or drag to size it. Down to the floor it is a door. Right-click removes.",
	&"erase": "Click anything to take it away.",
	&"select": "Drag dots to pull walls, roof or house. Drag a window to move it; its green dot repeats it. Middle-drag turns the view.",
	&"box": "Drag the walls on the ground, then pull them up and pull a roof out of the top.",
	&"l": "Drag or click to drop an L-shaped wing. Each arm stays adjustable. Esc cancels.",
	&"u": "Drag or click to drop a U-shaped block. Each arm stays adjustable. Esc cancels.",
	&"tower": "Drag or click to drop a round tower. Esc cancels.",
	&"build": "Click to add, right-click to remove. Drag the ground for a footprint, a roof up for storeys, a wall to push or pull. Middle-drag turns the view, right-drag moves it.",
	&"paint": "Click or drag over walls to paint them. Click a roof to give that section the chosen roof and colour.",
	&"details": "Click a wall to change it: window, tall window, arch, porthole, balcony, door, shopfront, plain. Right-click steps back.",
	&"cut": "Drag along a wall to cut a recess, or over a roof for a courtyard or a setback. Drag the dots of a cut-out to change it. Esc cancels.",
	&"attach": "Drag out the floor beside a wall, or click for the usual size. Shift gives finer steps. Esc or right-click leaves.",
	&"climber": "Point at a wall, a trellis or a post and click to plant. The plant grows round doors and windows. Esc or right-click leaves.",
	&"prune": "Hold and draw over a plant to change it. One stroke is one step. Esc or right-click leaves.",
	&"detail": "Point at the ground, a deck or a wall and click to put it there. R turns it. Esc or right-click leaves.",
	&"garden": "Click the ground to plant. Right-click removes. R turns the next one.",
}

const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const Handles := preload("res://systems/building_editor/build_mode/bm3_1_b/PartHandles.gd")
const ModelExport := preload("res://systems/building_editor/blocks/ModelExport.gd")
const Free := preload("res://systems/building_editor/blocks/FreeOpenings.gd")
const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Splitter := preload("res://systems/building_editor/build_mode/bm2_2_b/PartSplitter.gd")
const Cuts := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeCuts.gd")
const Edits := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeEdits.gd")
const Detached := preload("res://systems/building_editor/build_mode/bm3_1_b/DetachedParts.gd")
const Openings := preload("res://systems/building_editor/build_mode/bm6_1_b/OpeningChoices.gd")
const SessionLinks := preload("res://systems/building_editor/build_mode/bm6_1_b/SessionLinks.gd")
const LinkWorld := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const Platforms := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEdits.gd")
const Plants := preload("res://systems/building_editor/build_mode/bm8_1_b/PlantEdits.gd")
const Details := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailEdits.gd")
const PlatformHandles := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformHandles.gd")
const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
const PlatformGrade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")
const GroundPlan := preload("res://systems/building_editor/build_mode/bm4_3_b/GroundPlan.gd")
const MAX_COPIES := 8
const PLACES: Array[StringName] = [&"extension", &"accessory"]

var plan := BlockPlan.new()
var tool: StringName = &"select"
## The selected mass's id, 0 when nothing is selected.
var selected := 0
## Parts selected along with `selected`. selection() has the whole list.
var also_selected: Array[int] = []
## The selected cut-out's id, 0 when none is. Its part is `selected` then.
var selected_cut := 0
## A deck, porch or balcony that is selected instead of a part, or 0.
var selected_attachment := 0
## The preset the attach tool draws.
var attachment_tool: StringName = &"porch_covered"
## A climbing plant that is selected instead of anything else, or 0.
var selected_climber := 0
## Set by the builder screen: houses start as bare walls and nothing is added for the player.
var hand_built := false
## A hand-placed window or door that is selected, or 0.
var selected_opening := 0
## What the climber tool plants, and what the pruning tool does.
var climber_tool: StringName = &"clematis"
## The selected small detail: the name of its slot while it is automatic, its number once it
## has a row, 0 for none. See DetailEdits.
var selected_detail: Variant = 0
var _detail_slot: Dictionary = {}
## What the Detail tool places, and how it is turned.
var detail_tool: StringName = &"pot_round"
var detail_turn := 0.0
var prune_mode: StringName = &"cut"
var prune_radius := 0.25
var _ground_place: Variant = null ## where the plan's ground was taken
var _lawn: Dictionary = {}        ## ground wider round the building, for a drag that leaves the plan's: {place, area, ground}
var _ground_area := Rect2()       ## what is known to be level, which leaves no grid
var _earth: PlatformGrade.Place = null ## the ground round this building without its platforms
var _earth_key: Array = []
var _cut: PlatformGrade.Cut = null ## the latest one, so the next move of a drag finds it again
var _standing_key: Array = []     ## [blueprint that stands, its PlatformGrade.shape_key()]
var _around: Array = []           ## what lay round this lot's buildings lately, see surroundings()
var _pad: Array = []              ## [what it was made from, the house's own pad in the world]
## The shape and cut tools stay armed after a drop.
var repeat := false
## What a shape tool makes on the ground: one of PLACES.
var place_as: StringName = &"extension"
## The other buildings of this lot. Everything above and below is about the active one.
var lot_parts := Detached.new()
## Storeys a new cut-out takes; 0 decides from where it starts.
var cut_floors := 0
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
## The doors that follow paths, and what else reacts to the surroundings (BM6.1).
var linking := SessionLinks.new()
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

## How the latest step came about: accepted, undone or redone. The view takes it with take_step().
var step: StringName = &""
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _redo_kept: Array[Dictionary] = []
var _unsettled := false
var _emitting := false ## listeners of plan_changed are running, `changed` follows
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
## The history entry the session opened with, and undo stops at.
var _opened: Dictionary = {}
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
	fresh.set_detail_rules(DetailRules.rules())
	_keep_spot(fresh)
	plan = fresh
	surface = {}
	selected = 1
	_next_design(&"")
	_place_on_site()
	_emit_plan()


## `dressed` gives a design that never had them generated details, as a new building has.
func load_blueprint(blueprint: BuildingBlueprint, keep_id: bool = false, dressed: bool = false) -> bool:
	var loaded := BlockPlan.from_blueprint(blueprint)
	if loaded == null:
		say("That design can't be opened as blocks.", &"error")
		return false
	loaded.name = blueprint.name
	loaded.to_masses()
	Platforms.adopt(loaded, blueprint)
	if dressed and loaded.detail_rules.is_empty() and not blueprint.blocks.has(DetailRules.KEY_RULES):
		loaded.set_detail_rules(DetailRules.rules())
	_replace_plan(loaded, blueprint.id if keep_id else &"")
	return true


## Another design takes the canvas, as one undo step.
func _replace_plan(loaded: BlockPlan, id: StringName, part: int = 0) -> void:
	_announce_replacing()
	_remember()
	# Every design opens as draggable parts, whatever it was built with.
	loaded.to_masses()
	_keep_spot(loaded)
	plan = loaded
	surface = {}
	selected = part if plan.mass_index(part) >= 0 else _biggest_part()
	_next_design(id)
	_place_on_site()
	_emit_plan()
	frame_requested.emit()


## A garage is swapped where it stands; only a main building gets the lot's own spot.
func _keep_spot(fresh: BlockPlan) -> void:
	if lot_parts.active == Detached.MAIN or not fresh.massed or plan.is_empty():
		return
	var by := (plan.bounds().get_center() - fresh.bounds().get_center()).snapped(Vector2.ONE * BlockMass.STEP)
	Edits.shift(fresh, _ids_of(fresh), by)
	fresh.attachments = AttachmentRules.shifted(fresh.attachments, by)
	fresh.detail_rows = DetailRules.shifted(fresh.detail_rows, by)
	for item in fresh.decor:
		item["x"] = float(item["x"]) + by.x
		item["z"] = float(item["z"]) + by.y
	fresh.rebuild_cells()


static func _ids_of(of_plan: BlockPlan) -> Array[int]:
	var out: Array[int] = []
	for mass in of_plan.masses:
		out.append(int(mass["id"]))
	return out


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
	if not load_blueprint(blueprint, mine, not mine and not detailed):
		return false
	if mine:
		_library_ids[_design] = id
		if kind == &"blocks":
			_saved_plans[_design] = _design_dict()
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
	if payload.get("accessories") is Array:
		select_structure(Detached.MAIN)
	_replace_plan(loaded, &"", int(payload.get("selected", 0)))
	_adopt_library(payload)
	if payload.get("accessories") is Array:
		lot_parts.others = lot_parts.from_rows(payload["accessories"], _design_for)
		_sync_dirty()
		plan_changed.emit()
		changed.emit()
	draft_book.adopted(self, id)
	return true


## The design in the library this block copy was made from while nothing in it has
## changed, so Fine-tune opens the original and not the copy. Null otherwise.
func untouched_original() -> BuildingBlueprint:
	var from: Dictionary = _authored.get(_design, {})
	if from.is_empty() or from["plan"] != plan.to_dict():
		return null
	return BlueprintLibrary.load_blueprint(from["id"])


## The design as the library and other systems read it. Null while there are no blocks.
## What only a path made stays behind: a copy elsewhere has other paths.
func blueprint() -> BuildingBlueprint:
	var stripped := LinkRules.strip(plan.links)
	if stripped == plan.links and plan.attachment_ground.is_empty():
		return site_blueprint()
	if design_id == &"":
		design_id = BlueprintLibrary.fresh_id()
	return BlockPlan.from_dict(_design_dict()).compile(design_id)


## The building as it is built here, with the doors its paths lead to.
func site_blueprint() -> BuildingBlueprint:
	if design_id == &"":
		design_id = BlueprintLibrary.fresh_id()
	return plan.compile(design_id)


## The plan as the library keeps it.
func _design_dict() -> Dictionary:
	var out := plan.to_dict()
	if out.has("links"):
		out["links"] = LinkRules.strip(out["links"])
		if (out["links"] as Array).is_empty():
			out.erase("links")
	# Another place has other ground.
	out.erase(AttachmentRules.KEY_GROUND)
	return out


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
	lot_parts.settle(plan.to_dict())
	dirty = false


func has_changes() -> bool:
	return dirty


func _sync_dirty() -> void:
	dirty = lot_parts.any_changed(plan.to_dict())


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
	_saved_plans[_design] = _design_dict()
	changed.emit()


func saved_state() -> StringName:
	if library_id() == &"":
		return &"unsaved"
	return &"saved" if _saved_plans.get(_design, {}) == _design_dict() else &"changed"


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
	elif _touches_authored():
		reason = "This building was made in the detailed editor, so blocks can't replace it. Save keeps a copy."
	elif not lot_parts.others.is_empty():
		reason = _why_not_together()
	if reason.is_empty() and not plan.attachments.is_empty():
		reason = Platforms.blocking_reason(plan)
	return {"ok": reason.is_empty(), "reason": reason}


func _touches_authored() -> bool:
	if mode != &"edit":
		return false
	for key in lot_parts.keys():
		var now: Dictionary = plan.to_dict() if key == lot_parts.active else lot_parts.record(key)["plan"]
		var kind: StringName = source_kind if key == Detached.MAIN else lot_parts.kinds.get(key, &"")
		if kind == &"authored" and (lot_parts.is_alone() or lot_parts.is_changed(key, now)):
			return true
	return false


## What keeps the other buildings of the lot from being built along.
func _why_not_together() -> String:
	if site.is_empty() and mode != &"edit":
		return "A detached building needs a lot. Choose Build on a lot first, or remove it."
	for row in lot_parts.others:
		var other := blueprint_of(row["key"])
		if other == null or not other.validate():
			return "%s: %s" % [row["plan"].get("name", "Building"), "Add a block first." if other == null else _why_invalid(other)]
	return ""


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
	# "plan" is always the main building, so an older build still opens that.
	var main := from
	for row: Dictionary in from["others"]:
		if row["key"] == Detached.MAIN:
			main = row
	out.merge({
		"format": PAYLOAD_FORMAT, "plan": main["plan"], "selected": main["selected"],
		"mode": String(mode), "instance_id": String(instance_id), "lot_id": String(lot_id),
		"library_id": String(_library_ids.get(main["design"], &"")),
	}, true)
	out.erase("accessories")
	out.erase("active")
	if not lot_parts.instances.is_empty() or not (from["others"] as Array).is_empty():
		out["accessories"] = lot_parts.to_rows(from, func(design: int) -> StringName: return _library_ids.get(design, &""))
		out["active"] = from["key"]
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
	select_structure(Detached.MAIN)
	var others := lot_parts.others
	if payload.get("accessories") is Array:
		others = lot_parts.from_rows(payload["accessories"], _design_for)
	var same := others.map(func(row: Dictionary) -> Array: return [row["key"], row["plan"]]) \
		== lot_parts.others.map(func(row: Dictionary) -> Array: return [row["key"], row["plan"]])
	if same and found.to_dict() == plan.to_dict():
		return true
	found.to_masses()
	_remember()
	plan = found
	selected = int(payload.get("selected", 0))
	if mode != &"edit":
		_next_design(&"")
		lot_parts.baselines = {}
	_adopt_library(payload)
	if not same:
		lot_parts.others = others
	_emit_plan()
	select_structure(int(payload.get("active", Detached.MAIN)))
	if mode != &"edit":
		_clear_history()
	recovery = {"state": &"restored", "text": "Your unfinished changes are back. Undo shows the building as it stands."
		if mode == &"edit" else "Your unfinished design is back."}
	changed.emit()
	return true


## A design number for stored work, tied to the file it saved to.
func _design_for(library: StringName) -> int:
	_designs += 1
	_design_ids[_designs] = &""
	if library != &"" and FileAccess.file_exists(BlueprintLibrary.user_path(library)):
		_library_ids[_designs] = library
		var stored := BlueprintLibrary.load_blueprint(library)
		if stored != null:
			_saved_plans[_designs] = stored.blocks
	return _designs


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
		select_structure(Detached.MAIN)
		_start_over()
		lot_parts.others = [] as Array[Dictionary]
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
	if not site_provider.is_valid() or lot_parts.active != Detached.MAIN:
		return
	var shown := plan.compile(&"site")
	if shown != null:
		site = site_provider.call(shown)


## Where `compiled` (this plan's blueprint) would stand: every block the player did
## not touch stays where it is on the ground. Identity without a site.
func site_transform(compiled: BuildingBlueprint) -> Transform3D:
	return _stands_at(site, compiled)


static func _stands_at(on: Dictionary, compiled: BuildingBlueprint) -> Transform3D:
	if on.is_empty() or compiled == null:
		return Transform3D.IDENTITY
	var at: Transform3D = on["transform"]
	var shift: Vector2 = compiled.footprint_centroid() - (on["pivot"] as Vector2)
	at.origin += at.basis * Vector3(shift.x, 0.0, shift.y)
	return at


func set_site_status(status: Dictionary) -> void:
	if status == site_status:
		return
	site_status = status
	if not _emitting: # Else it goes out with the step.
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
	if before["design"] == _design and is_same(before["others"], lot_parts.others) and before["plan"] == plan.to_dict():
		_undo.pop_back()
		_redo = _redo_kept
	else:
		if _undo.size() > MAX_HISTORY:
			_undo.pop_front()
		step = &"accepted"
		step_made.emit()
	_redo_kept = []


## Neither runs inside a drag: the drag is not a step yet.
func undo() -> bool:
	if _undo.is_empty() or _stroke_open:
		return false
	_redo.append(_entry())
	step = &"undone"
	_step_to(_undo.pop_back())
	return true


func redo() -> bool:
	if _redo.is_empty() or _stroke_open:
		return false
	_undo.append(_entry())
	step = &"redone"
	_step_to(_redo.pop_back())
	return true


## The latest step, once.
func take_step() -> StringName:
	var made := step
	step = &""
	return made


func _entry() -> Dictionary:
	return {"plan": plan.to_dict(), "design": _design, "site": site, "selected": selected, "cut": selected_cut, "attachment": selected_attachment, "climber": selected_climber,
		"detail": [selected_detail, _detail_slot], "key": lot_parts.active, "frame": lot_parts.frame, "others": lot_parts.others, "main_site": lot_parts.main_site}


func _step_to(entry: Dictionary) -> void:
	_take(entry)
	recovery = NO_RECOVERY
	step_made.emit()
	_emit_plan()


func _take(entry: Dictionary) -> void:
	plan = BlockPlan.from_dict(entry["plan"])
	_design = entry["design"]
	selected = entry["selected"]
	selected_cut = entry.get("cut", 0)
	selected_attachment = entry.get("attachment", 0)
	selected_climber = entry.get("climber", 0)
	selected_detail = entry["detail"][0]
	_detail_slot = entry["detail"][1]
	if entry["key"] != lot_parts.active:
		# Another building of the lot: nothing of the one on screen carries over.
		surface = {}
		if lot_parts.active == Detached.MAIN:
			lot_parts.main_site = site
		site = lot_parts.main_site if entry["key"] == Detached.MAIN else entry["site"]
	lot_parts.active = entry["key"]
	lot_parts.frame = entry["frame"]
	lot_parts.others = entry["others"]
	if not lot_parts.main_site.is_empty() and not (entry["main_site"] as Dictionary).is_empty():
		lot_parts.main_site = entry["main_site"]
	# A step taken on an earlier site keeps to the one the session is on now.
	if not site.is_empty() and not (entry["site"] as Dictionary).is_empty():
		site = entry["site"]


## What lies round a building of this lot. One object for as long as nothing there changes.
func surroundings(at: Transform3D) -> Details.Layout.Surroundings:
	var line := _lot_polygon()
	var bounds := plan.bounds()
	for point in line:
		var there := at.affine_inverse() * Vector3(point.x, 0.0, point.y)
		bounds = bounds.expand(Vector2(there.x, there.z))
	var area := Details.Layout.Surroundings.flat_of(at) * bounds.grow(LAWN)
	var now := Details.Layout.Surroundings.of(at, line, area)
	for known in _around:
		if known.stamp == now.stamp and known.lot == now.lot:
			return known
	_around.append(now)
	if _around.size() > 8:
		_around.pop_front()
	return now


func _look_round() -> void:
	plan.look_round(surroundings(_plan_place()) if not site.is_empty() and not standalone and not plan.is_empty() else null)


func _emit_plan() -> void:
	_look_round()
	if plan.mass_index(selected) < 0:
		selected = 0
	var held := Cuts.find(plan, selected_cut) if selected_cut != 0 else []
	if held.is_empty() or int(held[0]["id"]) != selected:
		selected_cut = 0
	also_selected = also_selected.filter(func(id: int) -> bool: return id != selected and plan.mass_index(id) >= 0)
	if not surface.is_empty() and Choices.surface_info(plan, surface).is_empty():
		surface = {}
	_previewing = false
	if not plan.massed:
		plan.place_platforms()
	if selected_attachment != 0 and AttachmentRules.find(plan.attachments, selected_attachment).is_empty():
		selected_attachment = 0
	if selected_climber != 0 and ClimberRules.find(plan.climbers, selected_climber).is_empty():
		selected_climber = 0
	if not Details.is_none(selected_detail):
		_note_detail(Details.followed(plan, selected_detail, _detail_slot))
	if _links_apply():
		if _unsettled:
			_take_ground()
			linking.relink(plan, _plan_place(), _lot_ids())
		else:
			linking.look(plan, _plan_place())
			_level(plan)
	_sync_dirty()
	_settle()
	_emitting = true
	plan_changed.emit()
	_emitting = false
	changed.emit()


# --- links (BM6.1) ------------------------------------------------------------


func _links_apply() -> bool:
	return not site.is_empty() and not standalone and plan.massed and not plan.is_empty()


## The ground under the decks and porches belongs to the plan: posts and steps then end in
## the same place in the preview, in the city and after loading.
func _take_ground() -> void:
	if _level(plan):
		_ground_place = _plan_place()
		return
	if plan.attachments.is_empty():
		plan.attachment_ground = {}
		return
	var at := _plan_place()
	var here: bool = _ground_place == null or (_ground_place as Transform3D).is_equal_approx(at)
	var area := PlatformSite.area_of(plan).grow(PlatformSite.NEAR)
	var known := _ground_area.encloses(area) if plan.attachment_ground.is_empty() else PlatformSite.covers(plan.attachment_ground, area)
	if not here or not known or is_same(plan.attachment_ground, _lawn.get("ground")):
		area = PlatformSite.area_of(plan).grow(PlatformSite.MARGIN)
		PlatformSite.sample(plan, at)
		_ground_area = area if plan.attachment_ground.is_empty() else Rect2()
	_ground_place = at


## A trial shows its posts and steps where they will end: on the ground under the pointer too.
func _ground_trial(trial: BlockPlan) -> void:
	if not _links_apply() or _level(trial) or trial.attachments.is_empty():
		return
	var at := _plan_place()
	var here: bool = _ground_place != null and (_ground_place as Transform3D).is_equal_approx(at)
	var area := PlatformSite.area_of(trial).grow(PlatformSite.NEAR)
	if here and (_ground_area.encloses(area) if trial.attachment_ground.is_empty() else PlatformSite.covers(trial.attachment_ground, area)):
		return
	if _lawn.is_empty() or _lawn["place"] != at or not (_lawn["area"] as Rect2).encloses(area):
		area = area.grow(LAWN)
		_lawn = {"place": at, "area": area, "ground": PlatformSite.ground_of(area, at)}
	trial.attachment_ground = _lawn["ground"]
	trial.place_platforms()


## Lay the plan on the ground as Apply would leave it, levelled under its platforms. False
## when the ground stays as it is: a standing building whose platforms and outline are the
## same, or nothing to level.
func _level(on: BlockPlan) -> bool:
	on.grade = null
	if not PlatformGrade.can_cut(TerrainService):
		return false
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var standing := registry.get_instance(active_instance()) if registry != null and active_instance() != &"" else null
	var before := standing.blueprint if standing != null else null
	var record := PlatformGrade.record_of(before)
	if on.attachments.is_empty() and record.is_empty():
		return false
	var shape := PlatformGrade.shape_key(on)
	if before != null:
		if _standing_key.is_empty() or _standing_key[0] != before:
			_standing_key = [before, PlatformGrade.shape_key(BlockPlan.from_dict(before.blocks))]
		if _standing_key[1] == shape and PlatformSite.knows(before.blocks.get(AttachmentRules.KEY_GROUND, {}), on, before):
			# Changed and changed back: it stands where it stood.
			var stood: Variant = before.blocks.get(AttachmentRules.KEY_GROUND, {})
			if _cut != null and stood is Dictionary and on.attachment_ground != stood:
				on.attachment_ground = (stood as Dictionary).duplicate(true)
				on.place_platforms()
			return false
	var at := _plan_place()
	var pad := [at, shape.slice(1)]
	if _pad.is_empty() or _pad[0] != pad:
		var walls := GroundPlan.placed(GroundPlan.walls(on), at)
		var whole := SiteGeom.union(walls)
		_pad = [pad, whole[0] if whole.size() == 1 else PackedVector2Array()]
	var area := PlatformSite.area_of(on).grow(PlatformSite.NEAR)
	var room := PlatformGrade.room_for(on, area)
	var key := [pad, TerrainService.get_revision(), RoadService.get_revision(), registry.get_revision() if registry != null else 0, before]
	if _earth == null or _earth_key != key or not _earth.knows(room):
		_earth_key = key
		_earth = PlatformGrade.Place.new(TerrainService, at, room.grow(LAWN), {"footprint": _pad[1], "pad_y": at.origin.y,
			"record": record, "lot": _lot_polygon(), "ignore": [active_instance()]})
	if on.attachments.is_empty():
		on.grade = _earth.cut(on)
		on.attachment_ground = {}
		return true
	on.grade = PlatformGrade.lay(on, _earth, area)
	_cut = on.grade
	for issue in PlatformGrade.issues_of(on, on.grade):
		var issues: Array = on.platform(issue["target"])["issues"]
		issues.assign(issues.filter(func(other: Dictionary) -> bool: return other["code"] not in [&"ground_above", &"ground_cut"]))
		issues.append(issue)
	return true


## Plan metres to the world.
func _plan_place() -> Transform3D:
	return LinkWorld.place(site["transform"], site["pivot"])


## The standing buildings of this lot that are open here too: they may have moved.
func _lot_ids() -> Array:
	var out: Array = lot_parts.instances.values()
	out.append(instance_id)
	return out


## The builder shows this session now. A standing building keeps what it has; a new one
## gets its doors where the lot's paths already lead.
func open_links() -> void:
	linking.forget()
	_ground_place = null
	_ground_area = Rect2()
	_lawn = {}
	_earth = null
	_cut = null
	_standing_key = []
	_pad = []
	_around = []
	_look_round()
	if not _links_apply():
		return
	if mode == &"edit":
		linking.open(plan, _plan_place(), _lot_ids())
		return
	var clean := not dirty
	plan.attachment_ground = {}
	_take_ground()
	linking.relink(plan, _plan_place(), _lot_ids())
	if clean:
		mark_clean()


## The doors that follow paths and the suggestions, as BM6.5's view rows.
func link_rows() -> Array[Dictionary]:
	return linking.rows(plan, _plan_place(), active_instance()) if _links_apply() else [] as Array[Dictionary]


func _link_action(link_id: int, verb: StringName, value: Variant) -> bool:
	if verb == LinkRules.ACCEPT:
		value = linking.offer(link_id)
	var trial := _trial()
	var done := BlockPlan.Links.act(trial, trial.links, link_id, verb, value)
	if not done["ok"]:
		say(done["reason"], &"warning")
		return false
	trial.set_links(done["rows"])
	return commit_trial(trial)


func _opening_action(action: StringName, payload: Dictionary) -> bool:
	var why: Array = []
	var trial := _trial()
	if not Openings.apply(trial, action, payload, surface, why):
		trial = null
	return commit_trial(trial, -1, why)


# --- the lot's other buildings --------------------------------------------------


func main_plan() -> Dictionary:
	return plan.to_dict() if lot_parts.active == Detached.MAIN else lot_parts.record(Detached.MAIN)["plan"]


## A garage that already stands beside the opened house. Call before mark_opened().
func open_accessory(blueprint: BuildingBlueprint, id: StringName, at: Dictionary) -> bool:
	var loaded := BlockPlan.from_blueprint(blueprint)
	if loaded == null:
		return false
	loaded.name = blueprint.name
	loaded.to_masses()
	_designs += 1
	_design_ids[_designs] = blueprint.id
	lot_parts.add_standing(loaded.to_dict(), _designs, id, at, BlueprintLibrary.shell_kind(blueprint))
	changed.emit()
	return true


## The building on screen as the city knows it; empty when it does not stand yet.
func active_instance() -> StringName:
	return instance_id if lot_parts.active == Detached.MAIN else lot_parts.instances.get(lot_parts.active, &"")


func blueprint_of(key: int) -> BuildingBlueprint:
	if key == lot_parts.active:
		return site_blueprint()
	var design: int = lot_parts.record(key).get("design", 0)
	if _design_ids.get(design, &"") == &"":
		_design_ids[design] = BlueprintLibrary.fresh_id()
	return lot_parts.blueprint_of(key, _design_ids[design])


## Every building of the lot for the one who builds them, main building first:
## {key, name, instance_id, blueprint, transform, site, changed}.
func structures() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var shown := plan.to_dict()
	for key in lot_parts.keys():
		var row := lot_parts.record(key)
		var data: Dictionary = shown if key == lot_parts.active else row["plan"]
		var compiled := blueprint_of(key)
		var on := site if key == lot_parts.active else lot_parts.site_of(key, _plan_of(row), site)
		out.append({"key": key, "name": str(data.get("name", "")), "blueprint": compiled, "site": on,
			"instance_id": instance_id if key == Detached.MAIN else lot_parts.instances.get(key, &""),
			"transform": _stands_at(on, compiled), "changed": lot_parts.is_changed(key, data)})
	return out


static func _plan_of(row: Dictionary) -> BlockPlan:
	return BlockPlan.from_dict(row["plan"])


## Work on another building of the lot. Not an undo step: nothing is changed by looking.
func select_structure(key: int) -> bool:
	var row := lot_parts.record(key)
	if row.is_empty():
		return false
	end_stroke()
	clear_preview()
	_activate(row, lot_parts.without(key) + ([_shelved()] as Array[Dictionary]))
	_emit_plan()
	return true


## The active building as a record.
func _shelved() -> Dictionary:
	return {"key": lot_parts.active, "frame": lot_parts.frame, "plan": plan.to_dict(), "design": _design, "selected": selected}


func _activate(row: Dictionary, others: Array[Dictionary]) -> void:
	var next := _plan_of(row)
	var on := lot_parts.site_of(row["key"], next, site, row["frame"])
	if lot_parts.active == Detached.MAIN:
		lot_parts.main_site = site
	lot_parts.active = row["key"]
	lot_parts.frame = row["frame"]
	lot_parts.others = others
	site = on
	plan = next
	_design = row["design"]
	selected = int(row["selected"])
	also_selected = []
	selected_cut = 0
	surface = {}


func can_add_accessory() -> String:
	if site.is_empty():
		return "A detached building needs a lot. Choose Build on a lot first."
	if lot_parts.others.size() + 1 >= Detached.MOST:
		return "That is as many buildings as one lot can hold."
	return ""


## The plan of a new detached building over `area` of the ground, in the metres of the
## building on screen.
func trial_accessory(kind: StringName, area: Rect2, step: float = BlockMass.STEP, title: String = "Garage") -> BlockPlan:
	var least := BlockMass.MIN_SIZE if kind in [&"box", &"tower"] else 6.0
	var made := Detached.make(plan, snap_area(area, step, least), title, kind)
	var family := plan.family if plan.family != &"" else Styles.from_style(plan.style)
	Choices.set_family(made, family, {"scope": &"building", "part": 1, "surface": {}})
	return null if made.is_empty() or not made.is_connected_plan() else made


## Put a new building on the lot and go on with that one, as one undo step.
func add_accessory(made: BlockPlan) -> bool:
	var why := can_add_accessory()
	if made == null or not why.is_empty():
		say(why if not why.is_empty() else "That spot can't hold a building.", &"warning")
		return false
	_remember()
	lot_parts.next += 1
	_designs += 1
	_design_ids[_designs] = &""
	var row := {"key": lot_parts.next, "frame": lot_parts.frame, "plan": made.to_dict(), "design": _designs, "selected": 1}
	_activate(row, lot_parts.others + ([_shelved()] as Array[Dictionary]))
	_emit_plan()
	return true


## A garage, shed or studio on free ground beside the building.
func _add_beside(kind: StringName) -> bool:
	if not Detached.SIZE.has(kind):
		return false
	var boxes := neighbour_boxes()
	for mass in plan.masses:
		boxes.append(BlockMass.area(mass))
	var spot := Detached.free_spot(Detached.SIZE[kind], plan.bounds(), boxes, _lot_outline())
	return add_accessory(trial_accessory(&"box", spot, BlockMass.STEP, Detached.LABELS[kind]))


## The lot in this plan's metres, or empty when there is none.
func _lot_outline() -> PackedVector2Array:
	var out := PackedVector2Array()
	if site.is_empty():
		return out
	var back := Detached.placement(site).affine_inverse()
	for point in _lot_polygon():
		var local := back * Vector3(point.x, 0.0, point.y)
		out.append(Vector2(local.x, local.z))
	return Geom2D.to_ccw(out) if not out.is_empty() else out


func _lot_polygon() -> PackedVector2Array:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	if parcels == null or site.is_empty():
		return PackedVector2Array()
	var lot := parcels.get_parcel(lot_id)
	if lot == null and instance_id != &"":
		var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
		var standing := registry.get_instance(instance_id) if registry != null else null
		lot = parcels.get_parcel(standing.parcel_id) if standing != null else null
	return lot.get_polygon() if lot != null else PackedVector2Array()


## The outlines of the lot's other buildings in this plan's metres.
func neighbour_boxes() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var back := Detached.placement(site).affine_inverse()
	for row in lot_parts.others:
		var other := _plan_of(row)
		var to := back * Detached.placement(lot_parts.site_of(row["key"], other, site))
		for mass in other.masses:
			var area := BlockMass.area(mass)
			var box := Rect2()
			for corner: Vector2 in [area.position, area.end, Vector2(area.position.x, area.end.y), Vector2(area.end.x, area.position.y)]:
				var at := to * Vector3(corner.x, 0.0, corner.y)
				box = Rect2(Vector2(at.x, at.z), Vector2.ZERO) if box == Rect2() else box.expand(Vector2(at.x, at.z))
			out.append(box)
	return out


## Take a detached building away. The main building stays: it is what the lot is for.
func remove_structure(key: int) -> bool:
	if key == Detached.MAIN or not key in lot_parts.keys():
		if key == Detached.MAIN:
			say("The main building stays. Bulldoze it in the district to clear the lot.", &"warning")
		return false
	end_stroke()
	clear_preview()
	_remember()
	if key == lot_parts.active:
		_activate(lot_parts.record(Detached.MAIN), lot_parts.without(Detached.MAIN))
	else:
		lot_parts.others = lot_parts.without(key)
	_emit_plan()
	return true


func _structure_rows(compiled: BuildingBlueprint) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var problems: Dictionary = site_status.get("structures", {})
	for key in lot_parts.keys():
		var shell := compiled if key == lot_parts.active else blueprint_of(key)
		var why := str(problems.get(key, ""))
		if shell == null or not shell.validate():
			why = "Add a block first." if shell == null else _why_invalid(shell)
		out.append({"key": key, "name": plan.name if key == lot_parts.active else str(lot_parts.record(key)["plan"].get("name", "")),
			"active": key == lot_parts.active, "role": &"primary" if key == Detached.MAIN else &"accessory",
			"ok": why.is_empty(), "reason": why})
	return out


# --- masses -------------------------------------------------------------------
# Every change is first built as a trial plan, so the view can show exactly what a
# drag will do before it is committed.


func selected_mass() -> Dictionary:
	var index := plan.mass_index(selected)
	return plan.masses[index] if index >= 0 else {}


## Select one part, or with `add` put it in or take it out of the selection.
func select_mass(id: int, add: bool = false) -> void:
	var next := id if plan.mass_index(id) >= 0 else 0
	if add:
		var chosen := selection()
		if next == 0:
			return
		var whole := Edits.with_groups(plan, [next] as Array[int])
		if next in chosen:
			chosen = chosen.filter(func(other: int) -> bool: return not other in whole)
		else:
			chosen.append(next)
		_select_parts(chosen)
		changed.emit()
		return
	if next == selected and also_selected.is_empty() and selected_cut == 0 and selected_attachment == 0 and selected_climber == 0 and Details.is_none(selected_detail):
		return
	_select_parts([next] as Array[int])
	changed.emit()


func _select_parts(ids: Array[int]) -> void:
	selected_opening = 0
	selected = ids[0] if not ids.is_empty() else 0
	also_selected = ids.slice(1)
	selected_cut = 0
	selected_attachment = 0
	selected_climber = 0
	_note_detail(0)


## Select a deck, porch or balcony instead of a part; 0 selects nothing.
func select_attachment(id: int) -> void:
	var next := id if not AttachmentRules.find(plan.attachments, id).is_empty() else 0
	if next == selected_attachment and selected_climber == 0 and Details.is_none(selected_detail):
		return
	_select_parts([] as Array[int])
	selected_attachment = next
	changed.emit()


## Select a climbing plant instead of a part; 0 selects nothing.
func select_climber(id: int) -> void:
	var next := id if not ClimberRules.find(plan.climbers, id).is_empty() else 0
	if next == selected_climber and Details.is_none(selected_detail):
		return
	_select_parts([] as Array[int])
	selected_climber = next
	changed.emit()


## Select a small detail by the name of its slot or its number; 0 or "" selects nothing.
func select_detail(id: Variant) -> void:
	var entry: Dictionary = plan.detail_site().find(Details.id_of(id))
	var next: Variant = entry.get("id", 0)
	if typeof(next) == typeof(selected_detail) and next == selected_detail:
		return
	_select_parts([] as Array[int])
	_note_detail(next)
	changed.emit()


func _note_detail(id: Variant) -> void:
	selected_detail = id
	var entry: Dictionary = plan.detail_site().find(id) if not Details.is_none(id) else {}
	_detail_slot = entry.get("slot", {})


## The plan with one action on a detail done, or null. `made` gets the id it has then.
func trial_detail(action: StringName, payload: Dictionary, why: Array = [], made: Array = []) -> BlockPlan:
	var trial := _trial()
	return _checked(trial, why) if Details.apply(trial, action, payload, selected_detail, surface, why, made) else null


## The plan with an item put where a pointer is, or a detail moved there; see DetailLayout.host_under().
func trial_detail_at(id: Variant, item: String, hit: Dictionary, turn: float, why: Array = [], made: Array = []) -> BlockPlan:
	var trial := _trial()
	return _checked(trial, why) if Details.put(trial, id, item, hit, turn, why, made) else null


func commit_detail(trial: BlockPlan, id: Variant, why: Array = []) -> bool:
	return commit_trial(trial, 0, why, [], -1, -1, -1, id)


## What an action would change, before it is done: {count, labels}, with `ids` for details. Changes nothing.
func affected(action: StringName, payload: Dictionary = {}) -> Dictionary:
	var none := {"count": 0, "labels": [] as Array[String], "ids": []}
	if action in Details.ACTIONS:
		var trial := trial_detail(action, payload)
		return Details.difference(plan, trial) if trial != null else none
	if action != &"choose":
		return none
	var trial := _styled_trial(action, payload)
	var fields: Array = (payload["values"] as Dictionary).keys() if payload.get("values") is Dictionary else [payload.get("field", "")]
	return none if trial == null else Choices.Matching.difference(plan, trial, fields).merged(none)


## The plan with one plant action done, or null. `made` gets its id.
func trial_climber(action: StringName, payload: Dictionary, why: Array = [], made: Array[int] = []) -> BlockPlan:
	var trial := _trial()
	return _checked(trial, why) if Plants.apply(trial, action, payload, selected_climber, selected_attachment, surface, why, made) else null


## The plan with a plant rooted `along` metres from the left end of the surface with this key.
func trial_plant(species: StringName, key: String, along: float, why: Array = [], made: Array[int] = []) -> BlockPlan:
	var trial := _trial()
	return _checked(trial, why) if Plants.plant(trial, String(species), GrowthSurfaces.find(trial.surfaces(), key), along, why, made) else null


## A copy of the plan for a pruning stroke, see prune().
func begin_prune() -> BlockPlan:
	return _trial()


## Prune one plant of such a copy with the chosen brush. False when nothing changed.
func prune(trial: BlockPlan, id: int, at: Vector2) -> bool:
	return Plants.prune(trial, id, at, prune_radius, prune_mode == &"grow")


func commit_prune(trial: BlockPlan, id: int) -> bool:
	trial.place_platforms()
	var why: Array = []
	return commit_climber(_checked(trial, why), id, why)


func commit_climber(trial: BlockPlan, id: int, why: Array = []) -> bool:
	return commit_trial(trial, 0, why, [], -1, -1, id)


## The player's fences near a place, [[a, b], ..] in plan metres.
func fences_near(point: Vector3, reach: float) -> Array:
	var out: Array = []
	var field := ServiceLocator.get_service(&"fences")
	if site.is_empty() or field == null or not field.has_method(&"get_fences"):
		return out
	var at := _plan_place()
	var there := at * point
	var back := at.affine_inverse()
	for fence: Dictionary in field.call(&"get_fences", Rect2(there.x, there.z, 0.0, 0.0).grow(reach)):
		var points: PackedVector2Array = fence["points"]
		for i in points.size() - 1:
			var a := back * Vector3(points[i].x, 0.0, points[i].y)
			var b := back * Vector3(points[i + 1].x, 0.0, points[i + 1].y)
			out.append([Vector2(a.x, a.z), Vector2(b.x, b.z)])
	return out


## The plan with one attachment action done, or null. `made` gets its id.
func trial_attachment(action: StringName, payload: Dictionary, why: Array = [], made: Array[int] = []) -> BlockPlan:
	var trial := _trial()
	return _checked(trial, why) if Platforms.apply(trial, action, payload, selected_attachment, surface, selected, why, made) else null


## The plan with a new one drawn over `area`, or dropped where `hit` is when that is empty.
func trial_attach(preset: StringName, hit: Dictionary, area: Rect2, why: Array = [], made: Array[int] = []) -> BlockPlan:
	var trial := _trial()
	return _checked(trial, why) if Platforms.add(trial, preset, hit, area, why, made) else null


## The plan with a grab point of one dragged, see PlatformHandles.apply().
func trial_platform(op: Dictionary, why: Array = []) -> BlockPlan:
	var trial := _trial()
	var drag := op.duplicate()
	drag["shape"] = plan.platform(int(op["id"]))
	return _checked(trial, why) if PlatformHandles.apply(trial, drag, why) else null


func commit_attachment(trial: BlockPlan, id: int, why: Array = []) -> bool:
	return commit_trial(trial, 0, why, [], -1, id)


## Every part an action moves, copies, mirrors or removes; the first is `selected`.
func selection() -> Array[int]:
	var ids: Array[int] = [selected]
	ids.append_array(also_selected)
	return Edits.with_groups(plan, ids)


## The whole selection as data, for a gesture that may be taken back.
func kept_selection() -> Dictionary:
	return {"part": selected, "also": also_selected.duplicate(), "cut": selected_cut,
		"attachment": selected_attachment, "climber": selected_climber, "detail": selected_detail}


func keep_selection(kept: Dictionary) -> void:
	if kept == kept_selection():
		return
	selected = kept["part"]
	also_selected.assign(kept["also"])
	selected_cut = kept["cut"]
	selected_attachment = kept.get("attachment", 0)
	selected_climber = kept.get("climber", 0)
	_note_detail(kept.get("detail", 0))
	changed.emit()


func select_cut(id: int) -> void:
	var found := Cuts.find(plan, id)
	if not found.is_empty():
		_select_parts([int(found[0]["id"])] as Array[int])
	selected_cut = 0 if found.is_empty() else id
	changed.emit()


## The selected cut-out in plan metres, or {}.
func cut_box() -> Dictionary:
	var found := Cuts.find(plan, selected_cut) if selected_cut != 0 else []
	return {} if found.is_empty() else Cuts.box_of(found[0], found[1])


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
	var trial: BlockPlan = null
	if not _stroke_open and action in Choices.ACTIONS:
		trial = _styled_trial(action, payload)
	elif not _stroke_open and action in Platforms.PREVIEWS:
		trial = trial_attachment(action, payload)
	elif not _stroke_open and action in Plants.PREVIEWS:
		trial = trial_climber(action, payload)
	elif not _stroke_open and action in Details.PREVIEWS:
		trial = trial_detail(action, payload)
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
		if hand_built:
			# Bare walls, open at the top: the player pulls the rest out of them.
			mass["windows"] = "blank"
			mass["roof"] = "flat"
			if trial.is_styled(mass):
				var target := {"scope": &"part", "part": int(mass["id"]), "surface": {}}
				Choices.choose(trial, &"windows", "blank", BuildDetail.CUSTOM, target)
				Choices.choose(trial, &"roof", "flat", BuildDetail.CUSTOM, target)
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
	var before := mass.duplicate()
	for key: String in values:
		mass[key] = values[key]
	BlockMass.limit_floors(mass)
	Cuts.follow(before, mass)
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
			"trim", "accent", "windows", "spacing", "roof", "pitch", "overhang", "gables":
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


## The plan with these parts moved by `by`, or with copies of them there. On the ground
## they slide back until they touch the rest.
func trial_move(ids: Array[int], by: Vector2, copying: bool = false, why: Array = [], made: Array[int] = []) -> BlockPlan:
	var trial := _trial()
	var moving := ids
	if copying:
		moving = Edits.copy(trial, ids)
		made.assign(moving)
	Edits.shift(trial, moving, by)
	Edits.shift(trial, moving, Edits.slide_home(trial, moving))
	return _grown(trial, copying, why)


## A copy that ends up inside the building adds nothing.
func _grown(trial: BlockPlan, copying: bool, why: Array) -> BlockPlan:
	var checked := _checked(trial, why)
	if checked != null and copying and _volume(checked) <= _volume(plan) + 0.01:
		why.append(Edits.TAKEN)
		return null
	return checked


static func _volume(of_plan: BlockPlan) -> float:
	var out := 0.0
	for cell: Vector3i in of_plan.cells:
		out += of_plan.rect_of(cell.x, cell.z).get_area()
	return out


## The selection flipped in place, or with `copying` a flipped twin across the middle of
## the rest of the building. On the ground the twin slides up to the walls it faces.
func trial_mirror(ids: Array[int], sideways: bool, copying: bool = false, why: Array = [], made: Array[int] = []) -> BlockPlan:
	var trial := _trial()
	var moving := ids
	var across := Edits.bounds_of(trial, ids)
	if copying:
		var rest: Array[int] = []
		for mass in plan.masses:
			if not int(mass["id"]) in ids:
				rest.append(int(mass["id"]))
		across = plan.bounds() if rest.is_empty() else Edits.bounds_of(plan, rest)
		moving = Edits.copy(trial, ids)
		made.assign(moving)
	Edits.mirror(trial, moving, sideways, across.get_center().x if sideways else across.get_center().y)
	if copying:
		Edits.shift(trial, moving, Edits.slide_home(trial, moving))
	return _grown(trial, copying, why)


func trial_row(ids: Array[int], count: int, dir: int, why: Array = [], made: Array[int] = []) -> BlockPlan:
	var trial := _trial()
	made.assign(Edits.row_of(trial, ids, count, dir))
	return _grown(trial, true, why)


## The plan with `area` cut out of storeys base..base+floors, or null. `made` gets the id.
func trial_carve(area: Rect2, base: int, floors: int, why: Array = [], made: Array[int] = [], roof: StringName = &"terrace") -> BlockPlan:
	var trial := _trial()
	var id := Edits.carve(trial, area, base, floors, roof, true)
	made.assign([id])
	if id == 0:
		why.append(Edits.NOTHING_TO_CUT)
		return null
	return _cut_checked(trial, true, why)


func trial_cut(id: int, values: Dictionary, why: Array = [], neat: bool = false) -> BlockPlan:
	var trial := _trial()
	return _cut_checked(trial, false, why) if Edits.set_cut(trial, id, values, neat) else null


## A cut-out has to take something away and leave a building that can be built.
func _cut_checked(trial: BlockPlan, fresh: bool, why: Array) -> BlockPlan:
	var checked := _checked(trial, why)
	if checked == null:
		return null
	if fresh and _volume(checked) >= _volume(plan) - 0.01:
		why.append(Edits.NOTHING_TO_CUT)
		return null
	var compiled := checked.compile(&"draft")
	if compiled == null or not compiled.validate():
		why.append(_why_invalid(compiled) if compiled != null else Edits.NOTHING_TO_CUT)
		return null
	return checked


func _checked(trial: BlockPlan, why: Array) -> BlockPlan:
	for mass in trial.masses:
		BlockMass.limit_floors(mass)
		var problem := Cuts.problem(mass) if mass.has("cuts") else ""
		if not problem.is_empty():
			# Data that already came like this must not block every other edit.
			var index := plan.mass_index(int(mass["id"]))
			if index < 0 or Cuts.problem(plan.masses[index]).is_empty():
				why.append(problem)
				return null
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
	_ground_trial(trial)
	return trial


## Make a trial the real plan, as one undo step. `reason` explains a refusal.
## `select` and `cut` say what is selected afterwards; -1 keeps it.
func commit_trial(trial: BlockPlan, select: int = -1, reason: Array = [], also: Array[int] = [], cut: int = -1, attachment: int = -1, climber: int = -1, detail: Variant = null) -> bool:
	if trial == null:
		if not reason.is_empty():
			say(str(reason[0]), &"warning")
		return false
	if _is_plan(trial):
		return false
	_remember()
	plan = trial
	if select >= 0:
		_select_parts([select] as Array[int])
		also_selected = also.duplicate()
	if cut >= 0:
		selected_cut = cut
	if attachment >= 0:
		selected_attachment = attachment
	if climber >= 0:
		selected_climber = climber
	if detail != null:
		_note_detail(detail)
	_emit_plan()
	return true


# --- hand-placed windows and doors ---------------------------------------------


## A window in one of a tower's fixed places; a zero size takes it away.
func set_tower_opening(sid: int, storey: int, facet: int, size: Vector2, sill: float) -> bool:
	if size.x <= 0.0 and Free.tower_row(plan, sid, storey, facet).is_empty():
		return false
	var trial := _trial()
	Free.set_tower(trial, sid, storey, facet, size, sill)
	trial.rebuild_cells()
	return commit_trial(trial)


func select_opening(id: int) -> void:
	var row := Free.find(plan, id)
	_select_parts([])
	if row.is_empty():
		changed.emit()
		return
	# Its part is the selected one, so the panel and Delete know what is meant.
	var part := int(row["sid"])
	if plan.mass_index(part) >= 0:
		_select_parts([part] as Array[int])
	selected_opening = id
	changed.emit()


## The plan as a held gesture would leave it; `want` is OpeningTool's.
func opening_trial(op: StringName, id: int, want: Dictionary) -> BlockPlan:
	var trial := _trial()
	if op == &"repeat":
		for copy: Array in want["copies"]:
			Free.add(trial, copy[0], copy[1])
	elif want["ok"]:
		if op == &"new":
			Free.add(trial, want["on"], want["rect"])
		else:
			Free.set_rect(trial, id, want["on"], want["rect"])
	trial.rebuild_cells()
	return trial


## Add openings, [[wall, rect]], as one undo step. Ones that would overlap are left out.
func add_openings(list: Array) -> bool:
	var trial := _trial()
	var last := 0
	for entry: Array in list:
		trial.rebuild_cells()
		if Free.fits(entry[0], entry[1], Free.obstacles(trial, entry[0])):
			last = Free.add(trial, entry[0], entry[1])
	if last == 0:
		say("No room for it there.", &"warning")
		return false
	trial.rebuild_cells()
	if not commit_trial(trial):
		return false
	select_opening(last)
	return true


func set_opening(id: int, on: Dictionary, rect: Rect2) -> bool:
	if Free.find(plan, id).is_empty() or not Free.fits(on, rect, Free.obstacles(plan, on, id)):
		return false
	var trial := _trial()
	Free.set_rect(trial, id, on, rect)
	trial.rebuild_cells()
	var done := commit_trial(trial)
	select_opening(id)
	return done


func remove_opening(id: int) -> bool:
	if Free.find(plan, id).is_empty():
		return false
	var trial := _trial()
	Free.remove(trial, id)
	trial.rebuild_cells()
	selected_opening = 0
	return commit_trial(trial)


## The builder is opening. An untouched starter house becomes a bare one.
func build_by_hand() -> void:
	hand_built = true
	if mode == &"new" and not dirty and design_id == &"" and plan.masses.size() == 1 and not plan.extra.has("by_hand") \
			and plan.overrides.all(func(row: Variant) -> bool: return str(row.get("field", "")) != Free.FIELD):
		_make_bare(plan)
		_clear_history()
		_emit_plan()
		mark_clean()


static func _make_bare(of_plan: BlockPlan) -> void:
	of_plan.extra["by_hand"] = true
	of_plan.set_detail_rules({})
	for mass in of_plan.masses:
		var target := {"scope": &"part", "part": int(mass["id"]), "surface": {}}
		mass["windows"] = "blank"
		mass["roof"] = "flat"
		if of_plan.is_styled(mass):
			Choices.choose(of_plan, &"windows", "blank", BuildDetail.CUSTOM, target)
			Choices.choose(of_plan, &"roof", "flat", BuildDetail.CUSTOM, target)
	of_plan.rebuild_cells()


## The whole house on posts, `lift_m` above the ground.
func trial_lift(lift_m: float) -> BlockPlan:
	var trial := _trial()
	if lift_m > 0.05:
		trial.extra["lift_m"] = lift_m
	else:
		trial.extra.erase("lift_m")
	trial.rebuild_cells()
	return trial


## Gable, hip, flat, in turn.
func next_roof_shape(id: int) -> bool:
	var index := plan.mass_index(id)
	if index < 0:
		return false
	var now := Handles.roof_kind(plan, plan.masses[index])
	var order: Array[StringName] = [&"gable", &"hip", &"flat"]
	return set_mass(id, {"roof": String(order[(order.find(now) + 1) % order.size()])})


func add_mass(kind: StringName, area: Rect2, base: int = 0, step: float = BlockMass.STEP) -> bool:
	var why: Array = []
	var trial := trial_add(kind, area, base, why, step)
	return commit_trial(trial, trial.masses[-1]["id"] if trial != null else -1, why)


func set_mass(id: int, values: Dictionary) -> bool:
	var why: Array = []
	return commit_trial(trial_mass(id, values, why), -1, why)


func remove_mass(id: int) -> bool:
	return remove_parts([id] as Array[int])


func remove_parts(ids: Array[int]) -> bool:
	var why: Array = []
	if ids.size() == 1:
		return commit_trial(trial_remove(ids[0], why), 0, why)
	var trial := _trial()
	if ids.size() >= trial.masses.size():
		say("That is the whole building. Leave at least one part.", &"warning")
		return false
	for id in ids:
		trial.remove_part(id)
	return commit_trial(_checked(trial, why), 0, why)


## A copy of the part beside itself.
func duplicate_mass(id: int) -> bool:
	if plan.mass_index(id) < 0:
		return false
	var why: Array = []
	var made: Array[int] = []
	return _commit_made(trial_row([id] as Array[int], 1, 1, why, made), why, made)


## Commit a trial that made new parts, and select what it made.
func _commit_made(trial: BlockPlan, why: Array, made: Array[int]) -> bool:
	return commit_trial(trial, made[0] if not made.is_empty() else -1, why, made.slice(1))


func carve(area: Rect2, base: int, floors: int) -> bool:
	var why: Array = []
	var made: Array[int] = []
	var trial := trial_carve(area, base, floors, why, made)
	var part := int(Cuts.find(trial, made[0])[0]["id"]) if trial != null else -1
	return commit_trial(trial, part, why, [], made[0])


func set_cut(id: int, values: Dictionary) -> bool:
	var why: Array = []
	return commit_trial(trial_cut(id, values, why), -1, why)


func remove_cut(id: int) -> bool:
	var trial := _trial()
	var why: Array = []
	return trial.remove_cut(id) and commit_trial(_checked(trial, why), -1, why)


## Why an action on the selection is not on offer: {action: reason}, empty when it is.
func can_do() -> Dictionary:
	var ids := selection()
	var none := "Select a part first." if ids.is_empty() else ""
	var joined := none
	var apart := none
	var gone := none
	if not ids.is_empty():
		if ids.size() < 2:
			joined = "Shift-click another part first."
		elif is_grouped(ids):
			joined = "These parts are one group already."
		if not ids.any(func(id: int) -> bool: return Edits.group_of(plan.masses[plan.mass_index(id)]) > 0):
			apart = "These parts are not grouped."
		if selected_cut == 0 and ids.size() >= plan.masses.size():
			gone = "That is the whole building. Leave at least one part."
	return {&"group": joined, &"ungroup": apart, &"mirror": none, &"duplicate_mass": none, &"remove": gone,
		&"add_accessory": can_add_accessory()}


func is_grouped(ids: Array[int]) -> bool:
	if ids.size() < 2:
		return false
	var group := Edits.group_of(plan.masses[plan.mass_index(ids[0])])
	return group > 0 and ids.all(func(id: int) -> bool: return Edits.group_of(plan.masses[plan.mass_index(id)]) == group)


## Metres of what is selected, for the exact size fields.
func selected_area() -> Dictionary:
	var box := cut_box()
	var from := box if not box.is_empty() else selected_mass()
	if from.is_empty():
		return {}
	var base := int(from["base"])
	return {"x": float(from["x"]), "z": float(from["z"]), "w": float(from["w"]), "d": float(from["d"]),
		"height": plan.level_base(base + int(from["floors"])) - plan.level_base(base)}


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
		if not (cell.y > 0 and next == &"shop") and not (cell.y == 0 and next == &"balcony") \
				and not (cell.y > 0 and next == &"garden_door" and not BlockPlan.Sets.can_step_out(plan, Vector4i(cell.x, cell.y, cell.z, dir))):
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
	while (cell.y > 0 and next in [&"shop", &"garden_door"]) or (cell.y == 0 and next == &"balcony"):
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
	if _links_apply():
		var there := _plan_place() * Vector3(point.x, 0.0, point.y)
		if LinkWorld.is_paved(Vector2(there.x, there.z)):
			say("This spot is paved. Choose one beside it.", &"warning")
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
	if action in Openings.ACTIONS:
		return not _stroke_muted and _opening_action(action, payload)
	if action in Platforms.ACTIONS:
		return not _stroke_muted and _attachment_action(action, payload)
	if action in Plants.ACTIONS:
		return not _stroke_muted and _climber_action(action, payload)
	if action in Details.ACTIONS:
		return not _stroke_muted and _detail_action(action, payload)
	if action == &"link":
		return _link_action(int(payload.get("link_id", 0)), StringName(str(payload.get("verb", ""))), payload.get("value"))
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
		&"set_attachment_tool":
			var preset := StringName(str(payload.get("preset", payload.get("value", ""))))
			if not Platforms.has_preset(preset):
				return false
			attachment_tool = preset
			tool = &"attach"
			plan.to_masses()
		&"select_attachment":
			select_attachment(int(payload.get("value", payload.get("id", 0))))
			return true
		&"set_climber_tool":
			var species := StringName(str(payload.get("species", payload.get("value", climber_tool))))
			if not Plants.Library.has(species):
				return false
			climber_tool = species
			tool = &"climber"
			plan.to_masses()
		&"set_prune_tool":
			var wanted := StringName(str(payload.get("mode", prune_mode)))
			if not wanted in [&"cut", &"grow"]:
				return false
			prune_mode = wanted
			prune_radius = clampf(float(payload.get("radius_m", prune_radius)), 0.05, 2.0)
			tool = &"prune"
			plan.to_masses()
		&"select_climber":
			select_climber(int(payload.get("value", payload.get("id", 0))))
			return true
		&"set_detail_tool":
			var item := str(payload.get("item", payload.get("value", detail_tool)))
			if not Details.Catalog.has(item) or Details.Catalog.item(item)["mount"] == &"shutter":
				return false
			detail_tool = StringName(item)
			detail_turn = 0.0
			tool = &"detail"
			plan.to_masses()
		&"select_detail":
			select_detail(payload.get("value", payload.get("id", 0)))
			return true
		&"begin_stroke":
			# A slider being dragged is one undo step, not hundreds.
			begin_stroke()
			return true
		&"end_stroke":
			end_stroke()
			return true
		&"select_mass":
			select_mass(int(payload.get("value", 0)), bool(payload.get("add", false)))
			return true
		&"select_cut":
			select_cut(int(payload.get("value", 0)))
			return true
		&"set_area":
			return _set_area(payload)
		&"set_cut":
			return selected_cut != 0 and not _stroke_muted and set_cut(selected_cut, _on_wall(_cut_values(payload)))
		&"group", &"ungroup":
			return _group(action == &"group")
		&"mirror":
			return _mirror(str(payload.get("axis", "x")) != "z", bool(payload.get("copy", false)))
		&"move_by":
			return _move_by(Vector2(float(payload.get("x", 0.0)), float(payload.get("z", 0.0))).snapped(Vector2.ONE * FINE_STEP))
		&"set_repeat":
			repeat = bool(payload.get("value", not repeat))
		&"set_place_as":
			if not value in PLACES:
				return false
			place_as = value
		&"add_accessory":
			return _add_beside(value if value != &"" else &"garage")
		&"select_structure":
			return select_structure(int(payload.get("value", 0)))
		&"remove_structure":
			return remove_structure(int(payload.get("value", 0)))
		&"set_cut_floors":
			cut_floors = clampi(int(payload.get("value", 0)), 0, BlockPlan.MAX_LEVELS)
		&"set_mass":
			# {"key": mass field, "value": new value} on the selected part.
			var key := str(payload.get("key", ""))
			if _stroke_muted or selected_mass().is_empty() or not (key in BlockMass.LOOK_KEYS or key in ["floors", "overhang"]):
				return false
			var raw: Variant = payload.get("value")
			match key:
				"pitch":
					raw = clampf(float(raw), BlockMass.PITCH_MIN, BlockMass.PITCH_MAX)
				"overhang":
					if overhang_of(selected_mass()) < 0.0:
						say("This roof has no eaves to pull out.", &"warning")
						return false
					raw = clampf(float(raw), 0.0, Styles.OVERHANG_MAX)
				"gables":
					raw = clampi(int(raw), BlockMass.GABLES_AUTO, 15)
				"floors":
					raw = clampi(int(raw), 1, BlockPlan.MAX_LEVELS - int(selected_mass()["base"]))
				_:
					raw = str(raw)
			return set_mass(selected, {key: raw})
		&"export_model":
			var path := ModelExport.save(plan)
			say("Saved for 3D printing: %s" % ProjectSettings.globalize_path(path) if path != "" else "The model could not be saved.",
				&"info" if path != "" else &"error")
			return path != ""
		&"remove_mass":
			if selected_opening != 0:
				return remove_opening(selected_opening)
			if not Details.is_none(selected_detail):
				return _detail_action(&"remove_detail", {})
			if selected_climber != 0:
				return _climber_action(&"remove_climber", {})
			if selected_attachment != 0:
				return _attachment_action(&"remove_attachment", {})
			if selected_cut != 0:
				return remove_cut(selected_cut)
			return not selection().is_empty() and remove_parts(selection())
		&"duplicate_mass":
			if not Details.is_none(selected_detail):
				return _detail_action(&"duplicate_detail", {})
			return _duplicate(clampi(int(payload.get("count", 1)), 1, MAX_COPIES), clampi(int(payload.get("dir", 1)), 0, 3))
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


func _attachment_action(action: StringName, payload: Dictionary) -> bool:
	var why: Array = []
	var made: Array[int] = []
	var trial := trial_attachment(action, payload, why, made)
	# One that is changed by its number, or many at once, leave the selection alone.
	var about: bool = action in [&"add_attachment", &"remove_attachment"] or int(payload.get("id", selected_attachment)) == selected_attachment
	if trial == null or payload.has("ids") or not about:
		return commit_trial(trial, -1, why)
	return commit_attachment(trial, made[0], why)


func _climber_action(action: StringName, payload: Dictionary) -> bool:
	var why: Array = []
	var made: Array[int] = []
	var trial := trial_climber(action, payload, why, made)
	# One changed by its number, and one added to what is selected, leave the selection alone.
	if action == &"add_climber" or trial == null or int(payload.get("id", selected_climber)) != selected_climber:
		return commit_trial(trial, -1, why)
	return commit_climber(trial, made[0], why)


func _detail_action(action: StringName, payload: Dictionary) -> bool:
	var why: Array = []
	var made: Array = []
	var trial := trial_detail(action, payload, why, made)
	# What concerns the whole building, many at once or another one leaves the selection alone.
	var mine: bool = action == &"add_detail" or not payload.has("id") or Details.same(plan, payload["id"], selected_detail)
	if trial == null or made.is_empty() or not mine or payload.has("ids"):
		return commit_trial(trial, -1, why)
	return commit_detail(trial, made[0], why)


## False, with the reason, when `can_do()` does not offer an action.
func _offered(action: StringName) -> bool:
	var reason := str(can_do().get(action, ""))
	if not reason.is_empty():
		say(reason, &"warning")
	return reason.is_empty()


func _group(joining: bool) -> bool:
	if not _offered(&"group" if joining else &"ungroup"):
		return false
	var ids := selection()
	var trial := _trial()
	if joining:
		Edits.group(trial, ids)
	else:
		Edits.ungroup(trial, ids)
	trial.rebuild_cells()
	return commit_trial(trial, ids[0], [], ids.slice(1))


func _mirror(sideways: bool, copying: bool) -> bool:
	if not _offered(&"mirror"):
		return false
	var why: Array = []
	var made: Array[int] = []
	var trial := trial_mirror(selection(), sideways, copying, why, made)
	return _commit_made(trial, why, made) if copying else commit_trial(trial, -1, why)


func _duplicate(count: int, dir: int) -> bool:
	if not _offered(&"duplicate_mass"):
		return false
	var why: Array = []
	var made: Array[int] = []
	return _commit_made(trial_row(selection(), count, dir, why, made), why, made)


func _move_by(by: Vector2) -> bool:
	var box := cut_box()
	if not box.is_empty():
		return set_cut(selected_cut, {"x": float(box["x"]) + by.x, "z": float(box["z"]) + by.y})
	var why: Array = []
	return not selection().is_empty() and commit_trial(trial_move(selection(), by, false, why), -1, why)


## Exact numbers for the part or cut-out; the front left corner stays unless it is named.
func _set_area(payload: Dictionary) -> bool:
	if selected_cut != 0:
		return not _stroke_muted and set_cut(selected_cut, _on_wall(_cut_values(payload)))
	var mass := selected_mass()
	if mass.is_empty() or _stroke_muted:
		return false
	var values: Dictionary = {}
	for key: String in ["x", "z", "w", "d"]:
		if payload.has(key):
			values[key] = snappedf(float(payload[key]), FINE_STEP)
	for key: String in ["w", "d"]:
		if values.has(key) and (values[key] < BlockMass.MIN_SIZE or values[key] > BlockMass.MAX_SIZE):
			say("A part is %.0f to %.0f m each way." % [BlockMass.MIN_SIZE, BlockMass.MAX_SIZE], &"warning")
			return false
	if payload.has("floors"):
		values["floors"] = clampi(int(payload["floors"]), 1, BlockPlan.MAX_LEVELS - int(mass["base"]))
	return set_mass(selected, values)


## A new width or depth without a place: an edge that lies on the back or right wall stays
## there and the free edge moves. Any other cut-out keeps its front left corner.
func _on_wall(values: Dictionary) -> Dictionary:
	var found := Cuts.find(plan, selected_cut)
	if found.is_empty():
		return values
	var room := BlockMass.area(found[0])
	var box := Cuts.box_of(found[0], found[1])
	for row: Array in [["x", "w", room.position.x, room.end.x], ["z", "d", room.position.y, room.end.y]]:
		var from := float(box[row[0]])
		var end := from + float(box[row[1]])
		if values.has(row[1]) and not values.has(row[0]) and absf(end - float(row[3])) < 0.01 and from > float(row[2]) + 0.01:
			values[row[0]] = end - float(values[row[1]])
	return values


static func _cut_values(payload: Dictionary) -> Dictionary:
	var values: Dictionary = {}
	for key: String in ["x", "z", "w", "d"]:
		if payload.has(key):
			values[key] = snappedf(float(payload[key]), FINE_STEP)
	for key: String in ["base", "floors"]:
		if payload.has(key):
			values[key] = int(payload[key])
	if StringName(str(payload.get("roof", ""))) in Cuts.ROOFS:
		values["roof"] = str(payload["roof"])
	return values


## How far the eaves of a part reach out, or -1 when its roof has none to pull.
func overhang_of(mass: Dictionary) -> float:
	if mass.is_empty() or not plan.is_styled(mass) or not Styles.has_eaves(mass, plan.look_of(mass)):
		return -1.0
	return float(plan.look_of(mass)["overhang"])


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
	var chosen := selection()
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
		"selection": chosen, "grouped": is_grouped(chosen), "area": selected_area(), "cut": cut_box(), "cuts": Cuts.count(plan),
		"overhang": overhang_of(selected_mass()), "overhang_min": 0.0, "overhang_max": Styles.OVERHANG_MAX,
		"repeat": repeat, "cut_floors": cut_floors, "can": can_do(),
		"place_as": place_as, "structures": _structure_rows(compiled),
		"links": link_rows(), "opening": Openings.info(plan, surface),
		"attachment_presets": Platforms.presets(), "attachment_tool": attachment_tool,
		"attachments": Platforms.rows(plan, selected_attachment), "attachment": Platforms.info(plan, selected_attachment),
		"climber_species": Plants.species(), "climber_tool": climber_tool, "prune": {"mode": prune_mode, "radius_m": prune_radius},
		"climbers": Plants.rows(plan, selected_climber), "climber": Plants.info(plan, selected_climber),
		"detail_rules": Details.rules_info(plan), "details": Details.rows(plan, selected_detail), "detail": Details.info(plan, selected_detail),
		"detail_items": Details.shop(), "detail_tool": detail_tool,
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
