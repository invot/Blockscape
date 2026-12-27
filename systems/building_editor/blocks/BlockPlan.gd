class_name BlockPlan
extends RefCounted
## The Block Builder's model of a building: stacked blocks on a plan grid, each with
## a paint and an optional roof of its own, plus per-face detail overrides and yard
## decor. Every window, door, awning and roof is derived from this, so a player only
## ever places blocks and the building finishes itself.
##
## compile() turns a plan into an ordinary BuildingBlueprint (walls, openings, roof
## type) so cost, lots, saves and growth keep working unchanged; the plan travels in
## `BuildingBlueprint.blocks` and BlockMeshBuilder draws it.

const VERSION := 1
const DEFAULT_CELL := 2.0
const GRID := 0.25
const MAX_LEVELS := 20
## Cell indices stay inside this range on both axes.
const MIN_INDEX := -24
const MAX_INDEX := 40
const MAX_CELLS := 3000
const MAX_DECOR := 200
const WALL_THICKNESS := 0.2
const MAX_RUN_UNITS := 12
const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Cuts := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeCuts.gd")
const Links := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinks.gd")
const Sets := preload("res://systems/building_editor/build_mode/bm6_1_b/WindowSets.gd")
const Free := preload("res://systems/building_editor/blocks/FreeOpenings.gd")
const Platforms := preload("res://systems/building_editor/build_mode/bm7_1_b/Platforms.gd")
const PlatformLayout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const PlatformGrade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")
const TrellisLayout := preload("res://systems/building_editor/build_mode/bm8_1_b/TrellisLayout.gd")
const Plants := preload("res://systems/building_editor/build_mode/bm8_1_b/PlantEdits.gd")
const DetailEdits := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailEdits.gd")
const DetailLayout := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailLayout.gd")
## What to_dict() writes itself; any other key is kept and written back (CR-093).
const KEYS: Array[String] = [
	"version", "name", "style", "paint", "accent", "roof", "roof_color", "facade", "use_tag", "xs", "zs",
	"heights", "ground_height", "story_height", "seed", "cells", "faces", "decor", "masses",
	"gen", "next_id", "family", "overrides", "cuts", "carry", "links",
	AttachmentRules.KEY, AttachmentRules.KEY_CENTS, AttachmentRules.KEY_GROUND,
	ClimberRules.KEY, ClimberRules.KEY_CENTS,
	DetailRules.KEY, DetailRules.KEY_RULES, DetailRules.KEY_CENTS,
	PlatformGrade.KEY, # Belongs to the building that stands, never to a design.
]

## 0 = front (-Z, the side that faces the street), 1 = +X, 2 = back, 3 = -X.
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const DIR_UP := 4
const NO_FACE := Vector4i(0, -1, 0, 0)
## Narrowest entrance the generator makes, in metres.
const DOOR_LEAST := 0.8

const STYLES: Array[StringName] = [&"cottage", &"townhouse", &"modern", &"shop", &"industrial"]
const ROOFS: Array[StringName] = [&"gable", &"hip", &"mansard", &"parapet", &"flat", &"terrace"]
const PITCHED: Array[StringName] = [&"gable", &"hip", &"mansard"]
## The click cycle of one wall face.
const DETAILS: Array[StringName] = [&"window", &"tall", &"arch", &"round", &"balcony", &"door", &"garden_door", &"shop", &"blank"]
const DECOR: Array[StringName] = [&"tree", &"bush", &"flowers", &"lamp", &"bench", &"fence"]
const PAINTS: Array[StringName] = [
	&"paint_white", &"paint_cream", &"paint_yellow", &"paint_orange", &"paint_red",
	&"paint_pink", &"paint_plum", &"paint_blue", &"paint_teal", &"paint_sage",
	&"paint_charcoal", &"paint_brick", &"paint_siding",
]
const ROOF_COLORS: Array[StringName] = [&"roof_red", &"roof_slate", &"roof_teal", &"roof_brown", &"roof_green"]

## Cell (x, level, z) -> {"p": paint, "r": roof or &"", "rc": roof colour or &""}
var cells: Dictionary = {}
## Face Vector4i(x, level, z, dir) -> detail id. A face without an entry is automatic.
var faces: Dictionary = {}
var decor: Array[Dictionary] = []
var name := "New building"
var style: StringName = &"cottage"
var paint: StringName = &"paint_cream"
var accent: StringName = &"paint_teal"
var roof: StringName = &"gable"
var roof_color: StringName = &"roof_red"
var facade: StringName = &"render"
var use_tag: StringName = &"residential"
## Grid lines in metres; indices past either end continue at DEFAULT_CELL.
var xs := PackedFloat64Array()
var zs := PackedFloat64Array()
var heights: Array[float] = []
var ground_height := 3.0
var story_height := 3.0
var seed_value := 1
## Draggable volumes (see BlockMass). While `massed`, they are the truth and the cells
## are derived from them by rebuild_cells(); otherwise the cells are edited directly.
var masses: Array[Dictionary] = []
var massed := false
## Generation rules (BuildDetail.RULES_*), kept as stored even when newer than this build.
var gen := 0
## The BM2.3 style the building wears; empty keeps the old `style` look.
var family: StringName = &""
## The player's own choices, narrower than the family (CR-093). Rows this build cannot
## use stay in here untouched.
var overrides: Array = []
var next_id := 0
## Extra grid lines [xs, zs] in metres that keep imported openings in bays of their own.
var cuts: Array = []
## Parts of an imported shell that blocks do not draw but must not lose: props, style_id.
var carry: Dictionary = {}
## Openings that are there because a path leads to them (CR-100), see BuildingLinks. They
## lie over the automatic details and under everything the player chose.
var links: Array = []
## Decks, porches, balconies and trellises (CR-102), and the heights of the ground round them.
var attachments: Array = []
## Climbing plants (CR-103), see PlantEdits.
var climbers: Array = []
## The player's own small details and what is generated besides (CR-104); see DetailRules.
var detail_rows: Array = []
var detail_rules: Dictionary = {}
var attachment_ground: Dictionary = {}
var grade: PlatformGrade.Cut = null ## what the builder would do to the ground; never saved
var extra: Dictionary = {}
var _linked: Dictionary = {} ## face Vector4i -> the door row shown there
var _closed: Dictionary = {} ## face Vector4i -> the row that closes its window
var _hidden: Array = []      ## [id, x, z] of decor that lies on paving
var _joined: Variant = null  ## window sets, worked out when first asked for
var _free: Variant = null    ## hand-placed openings by wall bay, see FreeOpenings.by_bay
var _owners: Dictionary = {} ## cell -> index into masses
var _looks: Dictionary = {}  ## part id -> resolved look, see BlockStyles.look()
var _placed: Dictionary = {} ## face Vector4i -> {field: overrides row}
var _covered: Dictionary = {} ## face Vector4i -> what `faces` had before a row covered it
var _shapes: Array[Dictionary] = [] ## where the attachments are, see PlatformLayout
var _shaped := true          ## false until doors, rails and price are worked out as well
var _shaper: BlockPlan = null ## what they were worked out on: this plan, or its parts
var _stood: Dictionary = {}  ## face Vector4i -> the shape that stands in front of it
var _platform_doors: Dictionary = {} ## face Vector4i -> true: an automatic door onto one
var _trellises: Variant = null ## these three are worked out when first asked for
var _surfaces: Variant = null  ## what plants can grow on, see GrowthSurfaces
var _plants: Variant = null    ## where the plants stand, see PlantEdits
var _details: DetailLayout = null ## where the small details are
var _around: DetailLayout.Surroundings = null ## what lies round the place it stands on; never saved
var _kept_openings: Dictionary = {} ## face Vector4i -> the window a detail of the player's is on


# --- masses -------------------------------------------------------------------


func mass_index(id: int) -> int:
	for i in masses.size():
		if int(masses[i]["id"]) == id:
			return i
	return -1


## The number for the next part. Taking one uses it up, so a deleted part's choices can
## never land on a new one.
func next_mass_id() -> int:
	return BuildDetail.next_part_id(next_id, _part_ids())


## Remove a part, its cut-outs and everything chosen for them.
func remove_part(id: int) -> void:
	var index := mass_index(id)
	if index < 0:
		return
	next_id = next_mass_id()
	var gone := Cuts.ids(masses[index])
	gone.append(id)
	masses.remove_at(index)
	_drop_rows_of(gone)


func _drop_rows_of(gone: Array[int]) -> void:
	overrides = overrides.filter(func(row: Variant) -> bool:
		return not BuildDetail.is_usable(row) or not int(row["sid"]) in gone)
	detail_rows = DetailRules.part_removed(detail_rows, gone)


## Fill a cut-out in again. Its number is used up, like a part's.
func remove_cut(id: int) -> bool:
	var found := Cuts.find(self, id)
	if found.is_empty():
		return false
	next_id = next_mass_id()
	Cuts.erase(found[0], id)
	_drop_rows_of([id])
	return true


## What a wall choice is measured along: a part, or a cut-out whose walls face into it.
## {id, x, z, w, d, base, floors, index: the part's, cut: bool}, or {}.
func frame_of(sid: int) -> Dictionary:
	var index := mass_index(sid)
	if index >= 0:
		return _frame(masses[index], index, false)
	for i in masses.size():
		if masses[i].has("cuts"):
			for cut in Cuts.of(masses[i]):
				if int(cut["id"]) == sid:
					return _frame(Cuts.box_of(masses[i], cut), i, true)
	return {}


static func _frame(box: Dictionary, index: int, cut: bool) -> Dictionary:
	return {"id": int(box["id"]), "x": float(box["x"]), "z": float(box["z"]), "w": float(box["w"]), "d": float(box["d"]),
		"base": int(box["base"]), "floors": int(box["floors"]), "index": index, "cut": cut}


## The frame one wall face belongs to: a wall inside a part stands in one of its cut-outs.
func frame_at(cell: Vector3i, dir: int) -> Dictionary:
	var index: int = _owners.get(cell, -1)
	if index < 0:
		return {}
	var mass := masses[index]
	if dir < 4 and mass.has("cuts"):
		var span := mass_cells(mass)
		if [cell.z != span[2], cell.x != span[1], cell.z != span[3], cell.x != span[0]][dir]:
			var beyond := rect_of(cell.x + DIRS[dir].x, cell.z + DIRS[dir].y).get_center()
			for box in Cuts.boxes(mass):
				if Cuts.holds(box, beyond, cell.y):
					return _frame(box, index, true)
	return _frame(mass, index, false)


# --- families -----------------------------------------------------------------


func rules() -> int:
	return BuildDetail.rules_for(gen)


## True for a part drawn in one of the ten families instead of an old style.
func is_styled(mass: Dictionary) -> bool:
	return gen > 0 and not mass.is_empty() and str(mass.get("family", "")) != ""


## True for a part that keeps the Wave 1 rules on a plan that has the new ones: another
## part was given a family, this one was not touched.
func is_legacy(mass: Dictionary) -> bool:
	return gen == 0 or int(mass.get("gen", BuildDetail.RULES_LATEST)) == BuildDetail.RULES_LEGACY


## What a styled part wears: every choice resolved. Empty for an old one.
func look_of(mass: Dictionary) -> Dictionary:
	if not is_styled(mass):
		return {}
	var id := int(mass["id"])
	if not _looks.has(id):
		_looks[id] = Styles.look(self, mass)
		if not detail_rules.is_empty():
			_looks[id]["slotted"] = true # The small things are drawn from their slots.
	return _looks[id]


## The hand-made choices on one wall bay: {field: row}.
func placed_at(cell: Vector3i, dir: int) -> Dictionary:
	return _placed.get(Vector4i(cell.x, cell.y, cell.z, dir), {})


## Length of one wall of a part, and where a cell's bay sits on it: [from, to] metres.
static func side_length(mass: Dictionary, dir: int) -> float:
	return float(mass["w"]) if dir % 2 == 0 else float(mass["d"])


func bay_on(mass: Dictionary, cell: Vector3i, dir: int) -> Vector2:
	var rect := rect_of(cell.x, cell.z)
	if dir % 2 == 0:
		return Vector2(rect.position.x, rect.end.x) - Vector2.ONE * float(mass["x"])
	return Vector2(rect.position.y, rect.end.y) - Vector2.ONE * float(mass["z"])


## Where a face is, in the terms an `overrides` row uses: {sid, face, storey, from, at_m}.
func place_of(cell: Vector3i, dir: int) -> Dictionary:
	var frame := frame_at(cell, dir)
	if frame.is_empty() or dir > 3:
		return {}
	var bay := bay_on(frame, cell, dir)
	var at := BuildDetail.anchor(side_length(frame, dir), (bay.x + bay.y) * 0.5)
	return {"sid": frame["id"], "face": dir, "storey": cell.y - int(frame["base"]), "from": at["from"], "at_m": at["at_m"]}


## The face an `overrides` row sits on now, or Vector4i(0, -1, 0, 0) while it is dormant.
func face_of(row: Dictionary) -> Vector4i:
	var none := Vector4i(0, -1, 0, 0)
	var mass := frame_of(int(row["sid"]))
	var dir := int(row["face"])
	if mass.is_empty() or dir < 0 or dir > 3:
		return none
	var index: int = mass["index"]
	var storey := int(row["storey"])
	if storey < 0 or storey >= int(mass["floors"]):
		return none
	var level := int(mass["base"]) + storey
	var bays: Array[Vector2] = []
	var on := wall_cells(mass, dir, level)
	for cell in on:
		bays.append(bay_on(mass, cell, dir))
	var bay := BuildDetail.bay_of(row, side_length(mass, dir), bays)
	if bay < 0 or not cells.has(on[bay]) or _owners.get(on[bay], -1) != index:
		return none
	return Vector4i(on[bay].x, level, on[bay].z, dir)


## The cells along one wall of a frame, whether they are built or not.
func wall_cells(frame: Dictionary, dir: int, level: int) -> Array[Vector3i]:
	var span := mass_cells(frame)
	if frame.get("cut", false):
		# The wall that faces `dir` into a cut-out stands just past its other side.
		if dir % 2 == 0:
			span = [span[0], span[1], span[3] + 1, span[2] - 1]
		else:
			span = [span[1] + 1, span[0] - 1, span[2], span[3]]
	var out: Array[Vector3i] = []
	for i in range(span[0], span[1] + 1) if dir % 2 == 0 else range(span[2], span[3] + 1):
		if dir % 2 == 0:
			out.append(Vector3i(i, level, span[2] if dir == 0 else span[3]))
		else:
			out.append(Vector3i(span[1] if dir == 1 else span[0], level, i))
	return out


## Put every row on the bay it belongs to now.
func _place_rows() -> void:
	_placed.clear()
	_covered.clear()
	var nearness: Dictionary = {}
	for row: Variant in overrides:
		if not BuildDetail.is_usable(row) or int(row["face"]) < 0 or int(row["face"]) > 3:
			continue
		var key := face_of(row)
		if key.y < 0:
			continue
		var cell := Vector3i(key.x, key.y, key.z)
		var mass := frame_of(int(row["sid"]))
		var bay := bay_on(mass, cell, key.w)
		var off := absf(BuildDetail.resolve(row, side_length(mass, key.w)) - (bay.x + bay.y) * 0.5)
		var field := str(row["field"])
		var slot := [key, field]
		if nearness.has(slot) and float(nearness[slot]) < off - 0.001:
			continue
		nearness[slot] = off
		if not _placed.has(key):
			_placed[key] = {}
		_placed[key][field] = row
	for key: Vector4i in _placed:
		var row: Dictionary = (_placed[key] as Dictionary).get("detail", {})
		if not row.is_empty():
			_covered[key] = faces.get(key, &"")
			faces[key] = &"blank" if row.get("state") == BuildDetail.OFF else StringName(str(row["value"]))
	_place_kept()
	place_links()


# --- links --------------------------------------------------------------------


## Put every link row on the bay it belongs to now.
func place_links() -> void:
	_linked.clear()
	_closed.clear()
	_hidden.clear()
	_joined = null
	_free = null
	for row: Variant in links:
		if not LinkRules.is_usable(row) or str(row["state"]) == LinkRules.OFF:
			continue
		var kind := str(row.get("kind", ""))
		var value: Dictionary = row.get("value", {})
		if kind == Links.CLEAR:
			if value.get("hide") is Array:
				_hidden.append_array(value["hide"])
			continue
		if not (kind in Links.DOORS or kind == Links.CLOSED):
			continue
		var key := Links.bay_of(self, row)
		if key.y < 0 or not shows_wall(Vector3i(key.x, key.y, key.z), key.w) \
				or (faces.has(key) and not bool(value.get("over", false))):
			continue
		var on := _closed if kind == Links.CLOSED else _linked
		if not on.has(key):
			on[key] = row
	place_platforms()


func set_links(rows: Array) -> void:
	links = rows
	place_links()


## The same building without anything a path made. Itself when there is nothing.
func without_links() -> BlockPlan:
	if links.is_empty():
		return self
	var data := to_dict()
	data.erase("links")
	return from_dict(data)


# --- decks, porches and balconies ---------------------------------------------


## Put every attachment where it belongs now. Call it after changing `attachments` or their ground.
func place_platforms() -> void:
	_shapes = []
	_shaped = true
	_shaper = null
	_stood.clear()
	_platform_doors.clear()
	_trellises = null
	_surfaces = null
	_plants = null
	_details = null
	if (attachments.is_empty() and climbers.is_empty() and detail_rows.is_empty() and detail_rules.is_empty()) or cells.is_empty():
		return
	_shaper = self
	if not massed:
		# Loose blocks have no walls to hang on: look at them as parts.
		var parts := BlockPlan.new()
		parts.xs = xs
		parts.zs = zs
		for key: String in ["heights", "ground_height", "story_height", "cells", "faces", "gen", "style", "paint", "roof", "roof_color",
				"accent", "seed_value", "attachments", "climbers", "detail_rows", "detail_rules", "use_tag", "decor"]:
			var value: Variant = get(key)
			parts.set(key, value.duplicate(true) if value is Array or value is Dictionary else value)
		parts.attachment_ground = attachment_ground
		parts.to_masses()
		_shaper = parts
		_shapes = parts._shapes
		_shaped = parts._shaped
		_stood = parts._stood
		_platform_doors = parts._platform_doors
		return
	_shapes = PlatformLayout.shapes(self)
	_shaped = _shapes.is_empty()
	var door := NO_FACE
	for shape in _shapes:
		if shape["status"] == AttachmentRules.LOST or shape["type"] == "awning":
			continue
		for key: Vector4i in shape["faces"]:
			_stood[key] = shape
	for shape in _shapes:
		if shape["status"] == AttachmentRules.LOST:
			continue
		if door == NO_FACE:
			door = auto_door()
		var opened := PlatformLayout.door_for(self, shape, door)
		if opened.y >= 0:
			_platform_doors[opened] = true


## Where every attachment is, without what depends on doors and ground.
func platforms_placed() -> Array[Dictionary]:
	return _shapes


## Every attachment, solved: place, floor, way down, parts, price and issues.
func platforms() -> Array[Dictionary]:
	if not _shaped:
		_shaped = true
		PlatformLayout.solve(_shaper, _shapes)
	return _shapes


## Every trellis, solved; see TrellisLayout.
func trellises() -> Array[Dictionary]:
	var on := _shaper if _shaper != null else self
	if on._trellises == null:
		on._trellises = TrellisLayout.solve(on) if on.massed else ([] as Array[Dictionary])
	return on._trellises


## Both together, in no particular order.
func attached() -> Array[Dictionary]:
	return platforms() + trellises()


## One solved attachment, or {}.
func platform(id: int) -> Dictionary:
	for shape in attached():
		if int(shape["id"]) == id:
			return shape
	return {}


## What plants can grow on, in plan metres. Not to be changed.
func surfaces() -> Array[Dictionary]:
	var on := _shaper if _shaper != null else self
	if on._surfaces == null:
		on._surfaces = GrowthSurfaces.build(on) if on.massed else ([] as Array[Dictionary])
	return on._surfaces


## Every plant with where it stands now: [{row, spot, grows}].
func plants() -> Array[Dictionary]:
	var on := _shaper if _shaper != null else self
	if on._plants == null:
		on._plants = Plants.locate(on) if not on.climbers.is_empty() else ([] as Array[Dictionary])
	return on._plants


## Every small detail with where it is now, in plan metres; see DetailLayout. Not to be changed.
func details() -> Array[Dictionary]:
	return detail_site().entries if not detail_rows.is_empty() or not detail_rules.is_empty() else ([] as Array[Dictionary])


## Those the player chose or added. Plants grow round these; the generated ones give way to plants.
func own_details() -> Array[Dictionary]:
	return detail_site().own if not detail_rows.is_empty() else ([] as Array[Dictionary])


## Tell the plan what lies round it: see Surroundings. Null where that isn't known.
func look_round(at: DetailLayout.Surroundings) -> void:
	if is_same(at, _around):
		return
	_around = at
	_details = null
	if _shaper != null:
		_shaper._details = null


func around() -> DetailLayout.Surroundings:
	return _around


## The same with what it was worked out from: slots, walls and what is in the way.
func detail_site() -> DetailLayout:
	var on := _shaper if _shaper != null else self
	if on._details == null:
		on._details = DetailLayout.new(on, _around)
	return on._details


func set_details(rows: Array, next: int = 0) -> void:
	detail_rows = rows
	next_id = maxi(next_id, next)
	_place_kept()
	place_platforms()


func set_detail_rules(value: Dictionary) -> void:
	detail_rules = value
	_looks.clear()
	place_platforms()


## A window box or shutters the player chose keep their window when the building is shuffled.
func _place_kept() -> void:
	_kept_openings.clear()
	for row: Variant in detail_rows:
		if DetailRules.is_usable(row) and row.has("opening") and row["state"] in [DetailRules.CUSTOM, DetailRules.LOCKED]:
			var key := face_of(row["slot"])
			if key.y >= 0 and StringName(str(row["opening"])) in DETAILS:
				_kept_openings[key] = StringName(str(row["opening"]))


## What stands right in front of a wall bay, or {}; see PlatformLayout.
func stood_on(cell: Vector3i, dir: int) -> Dictionary:
	return _stood.get(Vector4i(cell.x, cell.y, cell.z, dir), {})


## A deck or balcony of an upper storey hangs over this stretch of the ground floor's wall.
func hung_over(cell: Vector3i, dir: int, from: float, to: float) -> bool:
	if attachments.is_empty():
		return false
	var frame := BlockMeshBuilder.wall_frame(self, Vector2.ZERO, cell, dir)
	for shape in platforms():
		if shape["status"] == AttachmentRules.LOST or shape["type"] == "awning" or int(shape["level"]) <= cell.y:
			continue
		for i in 7:
			var at := frame * Vector3(lerpf(from, to, i / 6.0), 0.0, 0.2)
			if PlatformLayout.tier_at(shape, Vector2(at.x, at.z)) >= 0:
				return true
	return false


func attachment_cents() -> int:
	var out := 0
	for shape in attached():
		out += int(shape.get("cents", 0))
	return out


## The link that shows as a door on this wall bay, or {}.
func link_at(cell: Vector3i, dir: int) -> Dictionary:
	return _linked.get(Vector4i(cell.x, cell.y, cell.z, dir), {})


func is_decor_hidden(item: Dictionary) -> bool:
	return _hidden.any(func(row: Variant) -> bool:
		return row is Array and row.size() >= 3 and str(row[0]) == str(item["id"]) \
			and is_equal_approx(float(row[1]), float(item["x"])) and is_equal_approx(float(row[2]), float(item["z"])))


## The set of joined windows this bay belongs to, or {}; see WindowSets.
func set_at(cell: Vector3i, dir: int) -> Dictionary:
	if not massed or overrides.is_empty():
		return {}
	if _joined == null:
		_joined = Sets.find(self)
	return (_joined as Dictionary).get(Vector4i(cell.x, cell.y, cell.z, dir), {})


## The shape of the door on a bay: single, double or arch when somebody or a path chose
## one, else empty, which is the family's own.
func entry_at(cell: Vector3i, dir: int) -> StringName:
	var link := link_at(cell, dir)
	if not link.is_empty():
		return &"single" if str(link["kind"]) == "door" else StringName(str(link["kind"]))
	var own: Dictionary = placed_at(cell, dir).get("entry", {})
	return &"" if own.is_empty() or str(own["value"]) == "auto" else StringName(str(own["value"]))


## What bridges the height in front of a door: {access: level, steps or ramp, rise_m}.
func access_at(cell: Vector3i, dir: int) -> Dictionary:
	var link := link_at(cell, dir)
	var value: Dictionary = link.get("value", {})
	if link.is_empty() or (link["sources"] as Array).is_empty() or float(value.get("rise_m", 0.0)) <= Links.LEVEL:
		return {"access": &"level", "rise_m": 0.0}
	return {"access": StringName(str(value.get("access", "steps"))), "rise_m": float(value["rise_m"])}


## Columns with a block on any storey, as the shell stands on the ground.
func outer_columns() -> Dictionary:
	var shadow := columns()
	_close_pinches(shadow)
	return shadow


func outer_face(cell: Vector3i, dir: int, shadow: Dictionary) -> Vector4i:
	return _shell_face(cell, dir, shadow)


func leads_outside(cell: Vector3i, dir: int) -> bool:
	return _leads_outside(cell, dir, outer_columns())


## A repeatable number for one automatic decision about a wall bay.
func roll_at(cell: Vector3i, dir: int, salt: StringName) -> int:
	var from := roll_inputs(cell, dir)
	return BuildDetail.roll(from[0], from[1], dir, from[2], from[3], salt)


## What decides the numbers of a wall bay: [seed, part, storey, slot].
func roll_inputs(cell: Vector3i, dir: int) -> Array[int]:
	var mass := mass_of(cell)
	if mass.is_empty():
		return [seed_value, 0, cell.y, cell.x * 64 + cell.z]
	var seed_here := seed_value
	var look := look_of(mass)
	if not look.is_empty():
		seed_here = look["seed"]
	var own: Dictionary = placed_at(cell, dir).get("roll", {})
	if not own.is_empty():
		seed_here = int(own["value"])
	var slot := 0
	if dir < 4:
		var bay := bay_on(mass, cell, dir)
		slot = BuildDetail.slot_at((bay.x + bay.y) * 0.5)
	else:
		slot = cell.x * 64 + cell.z
	return [seed_here, int(mass["id"]), cell.y - int(mass["base"]), slot]


## The mass that dresses `cell`, or {} for a plan edited cell by cell.
func mass_of(cell: Vector3i) -> Dictionary:
	var index: int = _owners.get(cell, -1)
	return masses[index] if index >= 0 else {}


func in_tower(cell: Vector3i) -> bool:
	var mass := mass_of(cell)
	return not mass.is_empty() and mass["shape"] == "tower"


## A wall face that shows: nothing beside it, or only a round tower, whose own walls
## leave the corners of its square open.
func shows_wall(cell: Vector3i, dir: int) -> bool:
	if exposed(cell, dir):
		return true
	var step := DIRS[dir]
	return massed and in_tower(Vector3i(cell.x + step.x, cell.y, cell.z + step.y))


## Cell range [x0, x1, z0, z1] a mass covers on the current grid lines.
func mass_cells(mass: Dictionary) -> Array[int]:
	var area := BlockMass.area(mass)
	return [
		index_at(xs, area.position.x + 0.01), index_at(xs, area.end.x - 0.01),
		index_at(zs, area.position.y + 0.01), index_at(zs, area.end.y - 0.01),
	]


## Lay the grid through every mass edge and refill the cells from the masses.
func rebuild_cells() -> void:
	if not massed:
		return
	cells.clear()
	faces.clear()
	_owners.clear()
	_looks.clear()
	_placed.clear()
	_covered.clear()
	var x_breaks: Array = []
	var z_breaks: Array = []
	if cuts.size() == 2:
		x_breaks.append_array(cuts[0])
		z_breaks.append_array(cuts[1])
	for mass in masses:
		var area := BlockMass.area(mass)
		x_breaks.append_array([area.position.x, area.end.x])
		z_breaks.append_array([area.position.y, area.end.y])
		for box in Cuts.boxes(mass) if mass.has("cuts") else []:
			x_breaks.append_array([box["x"], float(box["x"]) + float(box["w"])])
			z_breaks.append_array([box["z"], float(box["z"]) + float(box["d"])])
	# The new rules give two walls a quarter metre apart a line each, once no part is left
	# whose automatic details still count bays the old way.
	var least := 0.5 if masses.any(is_legacy) else GRID
	var odd := gen > 0 and family != &""
	# An imported building brings its own lines; only a long new stretch is split again.
	odd = odd and cuts.is_empty()
	var pitch := 2.4 if cuts.is_empty() else 4.0
	xs = make_lines(x_breaks, pitch, least, odd)
	zs = make_lines(z_breaks, pitch, least, odd)
	for index in masses.size():
		var mass := masses[index]
		var span := mass_cells(mass)
		var look := look_of(mass)
		var wears := [StringName(mass["paint"]), StringName(mass["roof"]), StringName(mass["roof_color"])]
		if not look.is_empty():
			wears = [look["wall"], look["roof"], look["roof_finish"]]
		var open: Array[Dictionary] = []
		if mass.has("cuts") and mass["shape"] != "tower":
			open = Cuts.boxes(mass)
		for level in range(int(mass["base"]), mini(int(mass["base"]) + int(mass["floors"]), MAX_LEVELS)):
			for x in range(span[0], span[1] + 1):
				for z in range(span[2], span[3] + 1):
					var cell := Vector3i(x, level, z)
					if not open.is_empty() and _is_open(open, rect_of(x, z).get_center(), level):
						continue
					set_cell(cell, wears[0], wears[1], wears[2])
					_owners[cell] = index
	for mass in masses:
		var span := mass_cells(mass)
		for key: String in mass["faces"]:
			var parts := key.split(":")
			if parts.size() != 3:
				continue
			var dir := int(parts[0])
			var level := int(parts[1])
			var bay := int(parts[2])
			var cell := Vector3i(span[0] + bay, level, span[2] if dir == 0 else span[3])
			if dir % 2 == 1:
				cell = Vector3i(span[1] if dir == 1 else span[0], level, span[2] + bay)
			if cells.has(cell):
				faces[Vector4i(cell.x, cell.y, cell.z, dir)] = StringName(mass["faces"][key])
	_place_rows()


static func _is_open(boxes: Array[Dictionary], point: Vector2, level: int) -> bool:
	for box in boxes:
		if Cuts.holds(box, point, level):
			return true
	return false


## The key a mass stores one face's detail under: it survives resizing.
func face_key(cell: Vector3i, dir: int) -> String:
	var mass := mass_of(cell)
	if mass.is_empty():
		return ""
	var span := mass_cells(mass)
	return "%d:%d:%d" % [dir, cell.y, (cell.x - span[0]) if dir % 2 == 0 else (cell.z - span[2])]


## Forget the masses and keep the cells: cell-by-cell editing takes over.
func drop_masses() -> void:
	if massed and not attachments.is_empty():
		Platforms.hold(self)
	if massed and not climbers.is_empty():
		Plants.hold(self)
	if massed and not detail_rows.is_empty():
		DetailEdits.hold(self)
	massed = false
	masses.clear()
	_owners.clear()
	_looks.clear()
	_placed.clear()
	_covered.clear()
	_kept_openings.clear()
	links.clear()
	place_links()


## Describe the cells as as few boxes as possible, so any design can be reshaped by
## dragging. The outline and heights are kept exactly.
func to_masses() -> void:
	if massed:
		return
	var left := cells.duplicate()
	var order := left.keys()
	order.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return a.y < b.y if a.y != b.y else (a.z < b.z if a.z != b.z else a.x < b.x))
	var boxes: Array[Dictionary] = []
	var found: Array[Dictionary] = []
	var in_box: Dictionary = {} ## cell -> [mass index, x0, z0]
	# A roof only shows on an open top, so covered cells need not agree about it.
	var same := func(cell: Vector3i, like: Vector3i) -> bool:
		if not left.has(cell) or paint_of(cell) != paint_of(like):
			return false
		return has(cell + Vector3i.UP) or has(like + Vector3i.UP) \
			or (roof_of(cell) == roof_of(like) and roof_color_of(cell) == roof_color_of(like))
	for start: Vector3i in order:
		if not left.has(start):
			continue
		var end := start
		while same.call(Vector3i(end.x + 1, start.y, start.z), start):
			end.x += 1
		var grows := true
		while grows:
			for x in range(start.x, end.x + 1):
				grows = grows and same.call(Vector3i(x, start.y, end.z + 1), start)
			if grows:
				end.z += 1
		grows = true
		while grows:
			for x in range(start.x, end.x + 1):
				for z in range(start.z, end.z + 1):
					grows = grows and same.call(Vector3i(x, end.y + 1, z), start)
			if grows:
				end.y += 1
		var roofed := end
		for x in range(start.x, end.x + 1):
			for z in range(start.z, end.z + 1):
				if not has(Vector3i(x, end.y + 1, z)):
					roofed = Vector3i(x, end.y, z)
		var from := Vector2(line(xs, start.x), line(zs, start.z))
		var to := Vector2(line(xs, end.x + 1), line(zs, end.z + 1))
		var mass := BlockMass.make(Rect2(from, to - from), start.y, end.y - start.y + 1, {
			"paint": String(paint_of(start)), "roof": String(roof_of(roofed)),
			"roof_color": String(roof_color_of(roofed)), "style": String(style), "accent": String(accent),
		})
		# The exact size, even under the drag minimum: converting never moves a wall.
		mass["w"] = to.x - from.x
		mass["d"] = to.y - from.y
		mass["id"] = found.size() + 1
		for x in range(start.x, end.x + 1):
			for y in range(start.y, end.y + 1):
				for z in range(start.z, end.z + 1):
					left.erase(Vector3i(x, y, z))
					in_box[Vector3i(x, y, z)] = [found.size(), start.x, start.z]
		found.append(mass)
	var by_metres: Array[Dictionary] = []
	for key: Vector4i in faces:
		var row: Array = in_box.get(Vector3i(key.x, key.y, key.z), [])
		if row.is_empty():
			continue
		var bay: int = (key.x - int(row[1])) if key.w % 2 == 0 else (key.z - int(row[2]))
		(found[row[0]]["faces"] as Dictionary)["%d:%d:%d" % [key.w, key.y, bay]] = String(faces[key])
		var rect := rect_of(key.x, key.z)
		var mass := found[row[0]]
		var centre := rect.get_center().x - float(mass["x"]) if key.w % 2 == 0 else rect.get_center().y - float(mass["z"])
		by_metres.append(BuildDetail.make(int(mass["id"]), key.w, key.y - int(mass["base"]),
			BuildDetail.anchor(side_length(mass, key.w), centre), "detail", String(faces[key])))
	var was := [_lines_used(xs, false), _lines_used(zs, true)]
	masses = found
	massed = true
	rebuild_cells()
	if not by_metres.is_empty() and was != [xs, zs]:
		# Bay numbers mean nothing on other grid lines: these stay where they were in metres.
		for mass in masses:
			mass["faces"] = {}
		overrides.append_array(by_metres)
		rebuild_cells()
	if not attachments.is_empty():
		Platforms.rebind(self)
	if not climbers.is_empty():
		Plants.rebind(self)
	if not detail_rows.is_empty():
		DetailEdits.rebind(self)
		_place_kept()
	if not attachments.is_empty() or not climbers.is_empty() or not detail_rows.is_empty():
		place_platforms()


## The lines a plan of loose cells really stands on; an unlisted one is DEFAULT_CELL on.
func _lines_used(lines: PackedFloat64Array, across: bool) -> PackedFloat64Array:
	var first := MAX_INDEX
	var last := MIN_INDEX
	for cell: Vector3i in cells:
		var index := cell.z if across else cell.x
		first = mini(first, index)
		last = maxi(last, index + 1)
	var out := PackedFloat64Array()
	for i in range(first, last + 1):
		out.append(line(lines, i))
	return out


# --- looks --------------------------------------------------------------------


func style_of(cell: Vector3i) -> StringName:
	var mass := mass_of(cell)
	return style if mass.is_empty() else StringName(mass["style"])


## The wall surface of a block: a paint id, or "<material>|<paint>".
func wall_material_of(cell: Vector3i, dir: int = -1) -> StringName:
	var mass := mass_of(cell)
	if dir >= 0:
		var own: Dictionary = placed_at(cell, dir).get("wall", {})
		if not own.is_empty() and own.get("state") != BuildDetail.OFF:
			return StringName(str(own["value"]))
	if is_styled(mass):
		return Styles.wall(self, cell, dir, look_of(mass)) if dir >= 0 else look_of(mass)["wall"]
	var colour := paint_of(cell)
	if mass.is_empty() or mass["material"] == "paint":
		return colour
	return StringName("%s|%s" % [mass["material"], colour])


# --- grid ---------------------------------------------------------------------


static func line(lines: PackedFloat64Array, index: int) -> float:
	var count := lines.size()
	if count == 0:
		return index * DEFAULT_CELL
	if index < 0:
		return lines[0] + index * DEFAULT_CELL
	if index >= count:
		return lines[count - 1] + (index - count + 1) * DEFAULT_CELL
	return lines[index]


static func index_at(lines: PackedFloat64Array, value: float) -> int:
	var count := lines.size()
	if count == 0:
		return floori(value / DEFAULT_CELL)
	if value < lines[0]:
		return floori((value - lines[0]) / DEFAULT_CELL)
	if value >= lines[count - 1]:
		return count - 1 + floori((value - lines[count - 1]) / DEFAULT_CELL)
	for i in count - 1:
		if value < lines[i + 1]:
			return i
	return count - 1


## Grid lines through every breakpoint, with each span split into cells near `cell` m.
## Breakpoints closer than `least` share one line. `odd` prefers an odd number of cells,
## which puts a bay, and so the front door, in the middle of a wall.
static func make_lines(breaks: Array, cell: float = 2.4, least: float = 0.5, odd: bool = false) -> PackedFloat64Array:
	var sorted: Array[float] = []
	for value in breaks:
		sorted.append(snappedf(float(value), GRID))
	sorted.sort()
	var out := PackedFloat64Array()
	for i in sorted.size():
		if out.is_empty():
			out.append(sorted[i])
			continue
		var from := out[out.size() - 1]
		var span := sorted[i] - from
		if span < least - 0.001:
			continue
		var count := maxi(1, roundi(span / cell))
		if odd and count % 2 == 0:
			var up := cell / (span / (count + 1))
			count += 1 if up < span / (count - 1) / cell and span / (count + 1) >= Styles.DOOR_ROOM else (-1 if span / (count - 1) <= 3.4 else 0)
		for k in range(1, count + 1):
			var value := snappedf(from + span * k / count, GRID)
			if value - out[out.size() - 1] >= least - 0.001:
				out.append(value)
	return out


func rect_of(x: int, z: int) -> Rect2:
	var a := Vector2(line(xs, x), line(zs, z))
	return Rect2(a, Vector2(line(xs, x + 1), line(zs, z + 1)) - a)


func cell_at(point: Vector2) -> Vector2i:
	return Vector2i(index_at(xs, point.x), index_at(zs, point.y))


func level_height(level: int) -> float:
	if level < heights.size():
		return heights[level]
	return ground_height if level == 0 else story_height


## How far the whole house stands above the ground, on posts.
func lift() -> float:
	return clampf(float(extra.get("lift_m", 0.0)), 0.0, 2.4)


func level_base(level: int) -> float:
	var total := lift()
	for i in level:
		total += level_height(i)
	return total


# --- cells --------------------------------------------------------------------


func is_empty() -> bool:
	return cells.is_empty()


func has_ground() -> bool:
	return cells.keys().any(func(cell: Vector3i) -> bool: return cell.y == 0)


func has(cell: Vector3i) -> bool:
	return cells.has(cell)


static func in_range(cell: Vector3i) -> bool:
	return cell.x >= MIN_INDEX and cell.x <= MAX_INDEX and cell.z >= MIN_INDEX \
		and cell.z <= MAX_INDEX and cell.y >= 0 and cell.y < MAX_LEVELS


func set_cell(cell: Vector3i, cell_paint: StringName = &"", cell_roof: StringName = &"", cell_roof_color: StringName = &"") -> void:
	cells[cell] = {"p": cell_paint, "r": cell_roof, "rc": cell_roof_color}


## Fill cells x0..x1, z0..z1 on levels y0..y1, all inclusive.
func fill(x0: int, z0: int, x1: int, z1: int, y0: int, y1: int, cell_paint: StringName = &"") -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			for z in range(z0, z1 + 1):
				set_cell(Vector3i(x, y, z), cell_paint)


func erase_cell(cell: Vector3i) -> void:
	cells.erase(cell)
	for dir in 4:
		faces.erase(Vector4i(cell.x, cell.y, cell.z, dir))


func level_count() -> int:
	var top := 0
	for cell: Vector3i in cells:
		top = maxi(top, cell.y + 1)
	return top


func paint_of(cell: Vector3i) -> StringName:
	var row: Dictionary = cells.get(cell, {})
	var value: StringName = row.get("p", &"")
	return value if value != &"" else paint


func roof_of(cell: Vector3i) -> StringName:
	var row: Dictionary = cells.get(cell, {})
	var value: StringName = row.get("r", &"")
	return value if value != &"" else roof


func roof_color_of(cell: Vector3i) -> StringName:
	var row: Dictionary = cells.get(cell, {})
	var value: StringName = row.get("rc", &"")
	return value if value != &"" else roof_color


## Ground shadow: every (x, z) column that has a block on any level.
func columns() -> Dictionary:
	var out: Dictionary = {}
	for cell: Vector3i in cells:
		out[Vector2i(cell.x, cell.z)] = true
	return out


## True when the shadow is one 4-connected piece: one building, one footprint.
func is_connected_plan() -> bool:
	var shadow := columns()
	if shadow.is_empty():
		return true
	var start: Vector2i = shadow.keys()[0]
	var open: Array[Vector2i] = [start]
	var seen := {start: true}
	while not open.is_empty():
		var at: Vector2i = open.pop_back()
		for step in DIRS:
			var next := at + step
			if shadow.has(next) and not seen.has(next):
				seen[next] = true
				open.append(next)
	return seen.size() == shadow.size()


func exposed(cell: Vector3i, dir: int) -> bool:
	var step := DIRS[dir]
	return not cells.has(Vector3i(cell.x + step.x, cell.y, cell.z + step.y))


## Plan-space bounds of the shadow.
func bounds() -> Rect2:
	var out := Rect2()
	var first := true
	for column: Vector2i in columns():
		var rect := rect_of(column.x, column.y)
		out = rect if first else out.merge(rect)
		first = false
	return out


# --- automatic details --------------------------------------------------------


## Stable per-face number, so details never shimmer while the player builds.
func face_hash(cell: Vector3i, dir: int) -> int:
	if gen > 0 and massed and not is_legacy(mass_of(cell)):
		return roll_at(cell, dir, &"face")
	return absi(hash(Vector4i(cell.x * 7 + seed_value, cell.y * 13, cell.z * 31, dir)))


## Loaded late: WallMarks names this class.
static func WallMarks() -> GDScript:
	return load("res://systems/building_editor/build_mode/bm8_1_b/WallMarks.gd")


## The hand-placed openings on one wall bay, [{id, rect, mine}].
func free_at(cell: Vector3i, dir: int) -> Array:
	if not massed or overrides.is_empty():
		return []
	if _free == null:
		_free = Free.by_bay(self)
	return (_free as Dictionary).get(Vector4i(cell.x, cell.y, cell.z, dir), [])


func _has_free_door() -> bool:
	return Free.rows(self).any(func(row: Dictionary) -> bool:
		return int(row["storey"]) == 0 and float((row["value"] as Dictionary).get("y", 1.0)) < 0.001)


## The front door of a building nobody has given one: the most forward ground face,
## nearest the middle. Vector4i(0, -1, 0, 0) when there is no ground face, or when a
## door somebody placed does the job.
func auto_door() -> Vector4i:
	# A house built by hand gets a door only from the player or a path.
	if _has_free_door() or bool(extra.get("by_hand", false)):
		return NO_FACE
	var found := _way_in() if gen > 0 else _legacy_door()
	if found.y != 0 or _linked.is_empty():
		return found
	# A path to the front door's wall takes the door along: one front door a wall.
	var wall := frame_at(Vector3i(found.x, 0, found.z), found.w)
	var best := found
	var first := 0
	for key: Vector4i in _linked:
		var id := int(_linked[key]["id"])
		if key.y == 0 and key.w == found.w and (first == 0 or id < first) \
				and int(frame_at(Vector3i(key.x, 0, key.z), key.w).get("id", -1)) == int(wall.get("id", -2)):
			first = id
			best = key
	return best


## The Wave 1 rule, kept for old buildings: a shopfront counts as an entrance.
func _legacy_door() -> Vector4i:
	for key: Vector4i in faces:
		if faces[key] == &"door" or faces[key] == &"shop":
			if key.y == 0 and cells.has(Vector3i(key.x, 0, key.z)) and exposed(Vector3i(key.x, 0, key.z), key.w):
				return NO_FACE
	var middle := bounds().get_center().x
	var best := NO_FACE
	var score := INF
	for dir in [0, 1, 3, 2]:
		for cell: Vector3i in cells:
			if cell.y != 0 or not exposed(cell, dir):
				continue
			var rect := rect_of(cell.x, cell.z)
			var value := rect.position.y * 1000.0 + absf(rect.get_center().x - middle) + cell.x * 0.001
			if value < score:
				score = value
				best = Vector4i(cell.x, 0, cell.z, dir)
		if best.y == 0:
			return best
	return best


## A building always has a door that is drawn and can be walked through. Only a real door
## counts as one. Without it, the best bay becomes the entrance, in this order: a bay
## nobody chose anything for, one with a choice, one with a locked choice (which waits
## there until the door can go elsewhere); then the front, the sides, the back.
func _way_in() -> Vector4i:
	var on_tower := NO_FACE
	var shadow := columns()
	_close_pinches(shadow)
	for key: Vector4i in faces:
		var cell := Vector3i(key.x, key.y, key.z)
		if faces[key] != &"door" or key.y != 0 or not cells.has(cell) or not exposed(cell, key.w):
			continue
		var hole := opening_at(cell, key.w, &"door")
		if hole.is_empty() or float(hole["width"]) < 0.6 or float(hole["height"]) < 1.7 or not _leads_outside(cell, key.w, shadow):
			continue
		if not in_tower(cell):
			return NO_FACE
		# A round tower draws no hand-set bays, only the entrance.
		if _tower_front_is_free(cell, key.w) and (on_tower.y < 0 or key < on_tower):
			on_tower = key
	if on_tower.y == 0:
		return on_tower
	var middle := bounds().get_center().x
	var scores: Dictionary = {}
	for cell: Vector3i in cells:
		if cell.y != 0:
			continue
		var rect := rect_of(cell.x, cell.z)
		for rank in 4:
			var dir: int = [0, 1, 3, 2][rank]
			if not exposed(cell, dir):
				continue
			var width := rect.size.x if dir % 2 == 0 else rect.size.y
			var row: Dictionary = placed_at(cell, dir).get("detail", {})
			var tier := 0
			var aside := 1 if width < Styles.DOOR_ROOM else 0
			if row.get("state") == BuildDetail.LOCKED:
				tier = 2
			elif not _size_row(cell, dir, row).is_empty():
				aside += 2 # Imported, not chosen by hand.
			elif faces.has(Vector4i(cell.x, 0, cell.z, dir)):
				tier = 1
			if width < DOOR_LEAST + 0.1 or (in_tower(cell) and not _tower_front_is_free(cell, dir)):
				tier += 10
			scores[Vector4i(cell.x, 0, cell.z, dir)] = tier * 1.0e12 + rank * 1.0e10 + aside * 1.0e8 \
				+ rect.position.y * 1000.0 + absf(rect.get_center().x - middle) + cell.x * 0.001
	var first := NO_FACE
	while not scores.is_empty():
		var best := NO_FACE
		for key: Vector4i in scores:
			if best.y < 0 or scores[key] < scores[best]:
				best = key
		if _leads_outside(Vector3i(best.x, 0, best.z), best.w, shadow):
			return best
		if first.y < 0:
			first = best
		scores.erase(best)
	return first


## A round tower has one straight wall in the middle of each side; a neighbour may cover it.
func _tower_front_is_free(cell: Vector3i, dir: int) -> bool:
	var mass := mass_of(cell)
	var middle := side_length(mass, dir) * 0.5
	var span := mass_cells(mass)
	for i in range(span[0], span[1] + 1) if dir % 2 == 0 else range(span[2], span[3] + 1):
		var at := Vector3i(i, cell.y, cell.z) if dir % 2 == 0 else Vector3i(cell.x, cell.y, i)
		var bay := bay_on(mass, at, dir)
		if bay.x < middle + 0.45 and bay.y > middle - 0.45 and not exposed(at, dir):
			return false
	return true


## The outer wall of the ground floor in front of a face. The shell stands on everything
## above it too, so under an overhang that wall is further out. NO_FACE when another
## ground block is in the way.
func _shell_face(cell: Vector3i, dir: int, shadow: Dictionary) -> Vector4i:
	var at := Vector2i(cell.x, cell.z)
	while shadow.has(at + DIRS[dir]):
		at += DIRS[dir]
		if cells.has(Vector3i(at.x, 0, at.y)):
			return NO_FACE
	return Vector4i(at.x, 0, at.y, dir)


## Whether somebody can walk from the street to this ground face: not in a slot between
## two parts, nor in a closed courtyard.
func _leads_outside(cell: Vector3i, dir: int, shadow: Dictionary) -> bool:
	if _shell_face(cell, dir, shadow).y < 0:
		return false
	var low := Vector2i(MAX_INDEX, MAX_INDEX)
	var high := Vector2i(MIN_INDEX, MIN_INDEX)
	for other: Vector3i in cells:
		if other.y == 0:
			low = low.min(Vector2i(other.x, other.z))
			high = high.max(Vector2i(other.x, other.z))
	var room := Rect2i(low, high - low + Vector2i.ONE)
	var start := Vector2i(cell.x, cell.z) + DIRS[dir]
	var at := start
	var clear := 0.0
	while room.has_point(at) and not cells.has(Vector3i(at.x, 0, at.y)):
		var rect := rect_of(at.x, at.y)
		clear += rect.size.y if dir % 2 == 0 else rect.size.x
		at += DIRS[dir]
	if not room.has_point(at):
		return true
	if clear < 1.0:
		return false
	var open: Array[Vector2i] = [start]
	var seen := {start: true}
	while not open.is_empty():
		var here: Vector2i = open.pop_back()
		for step in DIRS:
			var next := here + step
			if not room.has_point(next):
				return true
			if not seen.has(next) and not cells.has(Vector3i(next.x, 0, next.y)):
				seen[next] = true
				open.append(next)
	return false


## The detail one exposed face shows. `door` is auto_door(), passed in so a caller
## walking every face computes it once.
func detail_at(cell: Vector3i, dir: int, door: Vector4i) -> StringName:
	var key := Vector4i(cell.x, cell.y, cell.z, dir)
	if not free_at(cell, dir).is_empty():
		return &"blank" # The player's own opening is here instead.
	if gen > 0 and key == door:
		return &"door"
	if _linked.has(key):
		return &"door"
	if faces.has(key):
		return faces[key]
	if _platform_doors.has(key):
		return &"garden_door"
	if _closed.has(key) and key != door:
		return &"blank"
	var mass := mass_of(cell)
	if is_styled(mass):
		if _kept_openings.has(key) and key != door and look_of(mass)["windows"] == &"auto":
			return _kept_openings[key]
		return Styles.detail(self, cell, dir, key == door)
	var roll := face_hash(cell, dir)
	var look := style
	if not mass.is_empty():
		if cell.y == 0 and key == door:
			return &"door"
		look = StringName(mass["style"])
		var span := mass_cells(mass)
		var bay := (cell.x - span[0]) if dir % 2 == 0 else (cell.z - span[2])
		if mass["spacing"] == "alternate" and bay % 2 == 1:
			return &"blank"
		match StringName(mass["windows"]):
			&"balcony":
				return &"balcony" if cell.y > 0 and bay % 2 == 0 else &"window"
			&"shop":
				return &"shop" if cell.y == 0 and dir == 0 else &"window"
			&"window", &"arch", &"tall", &"round", &"blank":
				return StringName(mass["windows"])
	if cell.y == 0:
		if key == door:
			return &"door"
		if look == &"shop" and dir == 0:
			return &"shop"
		if dir == 2 and roll % 3 == 0:
			return &"blank"
		return &"arch" if look == &"industrial" else &"window"
	match look:
		&"townhouse":
			if dir == 0 and cell.y == 1 and roll % 4 == 0:
				return &"balcony"
			if cell.y == 1:
				return &"arch"
		&"modern":
			if dir == 0 and roll % 3 == 0:
				return &"balcony"
			return &"tall"
		&"industrial":
			return &"window"
	if dir != 0 and roll % 9 == 0:
		return &"blank"
	return &"window"


## The hand-made detail of one bay while it is what the bay shows, or {}. A choice under
## the only possible door waits.
func detail_row(cell: Vector3i, dir: int, shown: StringName) -> Dictionary:
	var row: Dictionary = placed_at(cell, dir).get("detail", {})
	if row.is_empty() or (row.get("state") != BuildDetail.OFF and str(row["value"]) != String(shown)):
		return {}
	return row


static func same_place(a: Dictionary, b: Dictionary) -> bool:
	return int(a["sid"]) == int(b["sid"]) and int(a["face"]) == int(b["face"]) and int(a["storey"]) == int(b["storey"]) \
		and str(a.get("from")) == str(b.get("from")) and is_equal_approx(float(a.get("at_m", 0.0)), float(b.get("at_m", 0.0)))


## The exact size of an imported opening: only for the very opening it came with.
func _size_row(cell: Vector3i, dir: int, row: Dictionary) -> Dictionary:
	var size: Dictionary = placed_at(cell, dir).get("size", {})
	if row.is_empty() or size.is_empty() or not size["value"] is Array or (size["value"] as Array).size() < 3:
		return {}
	return size if same_place(row, size) else {}


## The hole one face really has: opening_for(), in the part's family and with the exact
## size and place of an imported or hand-sized opening. `at` is metres from the left end
## of the face as seen by a wall frame, only given when it is not the middle.
func opening_at(cell: Vector3i, dir: int, detail: StringName) -> Dictionary:
	var rect := rect_of(cell.x, cell.z)
	var width := rect.size.x if dir % 2 == 0 else rect.size.y
	var height := clampf(level_height(cell.y), FloorData.MIN_CEILING, FloorData.MAX_CEILING)
	var mass := mass_of(cell)
	var out: Dictionary
	if is_styled(mass):
		out = Styles.opening(self, look_of(mass), detail, width, height, cell, dir)
	else:
		out = opening_for(detail, width, height)
	if detail == &"door" and gen > 0 and float(out.get("width", 0.0)) < DOOR_LEAST and width > 0.35:
		# In a tight bay the door takes nearly all of it.
		out = {"kind": "door", "width": minf(DOOR_LEAST, width - 0.1), "height": minf(2.3, height - 0.45), "sill": 0.0}
	if detail == &"door" and not out.is_empty():
		_shape_door(out, cell, dir, width, height)
	var own := _size_row(cell, dir, detail_row(cell, dir, detail))
	if out.is_empty() or own.is_empty():
		return out
	var size: Array = own["value"]
	out["width"] = clampf(float(size[0]), 0.2, maxf(0.2, width - 0.1))
	out["height"] = clampf(float(size[1]), 0.2, height - 0.05)
	out["sill"] = 0.0 if out["kind"] == "door" else clampf(float(size[2]), 0.0, height - float(out["height"]))
	var frame := frame_of(int(own["sid"]))
	var bay := bay_on(frame, cell, dir)
	var room := float(out["width"]) * 0.5
	var along := clampf(BuildDetail.resolve(own, side_length(frame, dir)) - bay.x, room, maxf(room, width - room))
	# A wall frame runs left to right as seen from outside: against X on the back, against Z on the left.
	out["at"] = along if dir < 2 else width - along
	return out


## The door as a path or the player shaped it.
func _shape_door(out: Dictionary, cell: Vector3i, dir: int, width: float, height: float) -> void:
	var entry := entry_at(cell, dir)
	if entry == &"":
		return
	var link := link_at(cell, dir)
	var room := maxf(float(out["width"]) if width < 1.0 else 0.0, width - 0.35)
	if not link.is_empty():
		out["width"] = clampf(float(link["width_m"]), minf(DOOR_LEAST, room), room)
		var frame := frame_at(cell, dir)
		var bay := bay_on(frame, cell, dir)
		var half := float(out["width"]) * 0.5 + 0.05
		var along := clampf(Links.along(self, link) - bay.x, minf(half, width * 0.5), maxf(width - half, width * 0.5))
		if absf(along - width * 0.5) > 0.02:
			out["at"] = along if dir < 2 else width - along
	elif entry == &"single":
		out["width"] = minf(float(out["width"]), 1.15)
	else:
		out["width"] = Links.width_of(String(entry), float(out["width"]), room)
	if entry == &"arch":
		out["height"] = minf(maxf(float(out["height"]), 2.6), height - 0.35)


## Opening rect for a detail on a face `width` wide and `height` tall:
## {kind, width, height, sill}, or empty when the detail cuts no opening.
static func opening_for(detail: StringName, width: float, height: float) -> Dictionary:
	var room := width - 0.35
	if room < 0.6:
		return {}
	var spec: Array
	match detail:
		&"window":
			spec = ["window", 1.2, 1.3, 0.9]
		&"arch":
			spec = ["window", 1.1, 1.5, 0.8]
		&"tall":
			spec = ["window", 1.5, 2.1, 0.3]
		&"round":
			spec = ["window", 0.8, 0.8, 1.3]
		&"balcony":
			spec = ["window", 1.1, 2.2, 0.0]
		&"door":
			spec = ["door", 1.1, 2.3, 0.0]
		&"garden_door":
			spec = ["door", 1.5, 2.15, 0.0]
		&"shop":
			spec = ["window", width - 0.4, 2.0, 0.4]
		_:
			return {}
	var tall := minf(float(spec[2]), height - 0.2)
	var sill := clampf(float(spec[3]), 0.0, maxf(0.0, height - tall - 0.05))
	return {
		"kind": str(spec[0]),
		"width": clampf(float(spec[1]), 0.5, room),
		"height": tall,
		"sill": sill,
	}


# --- compile ------------------------------------------------------------------


## The blueprint every other system reads. Null when the plan has no blocks.
func compile(id: StringName = &"") -> BuildingBlueprint:
	if cells.is_empty():
		return null
	var blueprint := _shell(id)
	blueprint.blocks = to_dict()
	_note_cents(blueprint)
	blueprint.rebuild_slabs()
	return blueprint


## compile() without the stored copy of the plan: enough for its price and its outline, for a
## preview. Not for anything that keeps or places the building.
func compile_preview() -> BuildingBlueprint:
	if cells.is_empty():
		return null
	var blueprint := _shell(&"draft")
	# A price only counts beside its rows.
	blueprint.blocks = {AttachmentRules.KEY: attachments, ClimberRules.KEY: climbers, DetailRules.KEY: detail_rows}
	_note_cents(blueprint)
	blueprint.rebuild_slabs()
	return blueprint


func _shell(id: StringName) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = id
	blueprint.name = name
	blueprint.facade_material_id = facade
	blueprint.use_tag = use_tag
	if family != &"" and gen > 0:
		blueprint.style_id = family
	if carry.has("style_id"):
		blueprint.style_id = StringName(str(carry["style_id"]))
	for prop: Variant in carry.get("props", []):
		if prop is Dictionary:
			blueprint.props.append((prop as Dictionary).duplicate(true))
	blueprint.roof_type = roof_enum(_dominant_roof())
	var door := auto_door()
	var ground := columns()
	_close_pinches(ground)
	var recessed := _recessed_doors(door, ground)
	for level in level_count():
		var floor_data := FloorData.new()
		floor_data.floor_index = level
		floor_data.ceiling_height = clampf(level_height(level), FloorData.MIN_CEILING, FloorData.MAX_CEILING)
		var occupied: Dictionary = ground
		if level > 0:
			occupied = {}
			for cell: Vector3i in cells:
				if cell.y == level:
					occupied[Vector2i(cell.x, cell.z)] = true
		for run in wall_runs(occupied, xs, zs):
			_add_run(floor_data, level, run, door, recessed)
		blueprint.floors.append(floor_data)
	return blueprint


func _note_cents(blueprint: BuildingBlueprint) -> void:
	if not attachments.is_empty():
		blueprint.blocks[AttachmentRules.KEY_CENTS] = attachment_cents()
	if not climbers.is_empty():
		blueprint.blocks[ClimberRules.KEY_CENTS] = Plants.cents(self)
	if not detail_rows.is_empty():
		blueprint.blocks[DetailRules.KEY_CENTS] = DetailEdits.cents(self)


static func roof_enum(value: StringName) -> int:
	match value:
		&"gable":
			return BuildingBlueprint.RoofType.GABLE
		&"hip":
			return BuildingBlueprint.RoofType.HIP
		&"mansard":
			return BuildingBlueprint.RoofType.MANSARD
		&"parapet", &"terrace":
			return BuildingBlueprint.RoofType.PARAPET
	return BuildingBlueprint.RoofType.FLAT


## The roof on the highest storey: setback terraces below do not rename a building.
func _dominant_roof() -> StringName:
	var counts: Dictionary = {}
	var top := level_count() - 1
	for cell: Vector3i in cells:
		if cell.y == top:
			var kind := roof_of(cell)
			counts[kind] = int(counts.get(kind, 0)) + 1
	var best := roof
	var most := 0
	for kind in counts:
		if int(counts[kind]) > most:
			most = counts[kind]
			best = kind
	return best


## Two columns touching only at a corner would pinch the outline into a figure
## eight, which has no floor slab. The footprint walls fill one of the gaps.
static func _close_pinches(shadow: Dictionary) -> void:
	var changed := true
	while changed:
		changed = false
		for column: Vector2i in shadow.keys():
			for dx in [-1, 1]:
				var diagonal := column + Vector2i(dx, 1)
				var side := column + Vector2i(dx, 0)
				var below := column + Vector2i(0, 1)
				if shadow.has(diagonal) and not shadow.has(side) and not shadow.has(below):
					shadow[below] = true
					changed = true


## Merged, counter-clockwise boundary runs of a cell set:
## {dir, units: [Vector2i in walking order], start: Vector2, end: Vector2}
static func wall_runs(occupied: Dictionary, x_lines: PackedFloat64Array, z_lines: PackedFloat64Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for dir in 4:
		var rows: Dictionary = {}
		for column: Vector2i in occupied:
			if occupied.has(column + DIRS[dir]):
				continue
			var across := column.y if dir % 2 == 0 else column.x
			var along := column.x if dir % 2 == 0 else column.y
			if not rows.has(across):
				rows[across] = []
			(rows[across] as Array).append(along)
		var keys := rows.keys()
		keys.sort()
		for across: int in keys:
			var values: Array = rows[across]
			values.sort()
			var start := 0
			for i in values.size():
				var last: bool = i == values.size() - 1 or int(values[i + 1]) != int(values[i]) + 1 \
					or i - start + 1 >= MAX_RUN_UNITS
				if not last:
					continue
				var a := int(values[start])
				var b := int(values[i])
				start = i + 1
				var units: Array[Vector2i] = []
				for value in range(a, b + 1):
					units.append(Vector2i(value, across) if dir % 2 == 0 else Vector2i(across, value))
				var from: Vector2
				var to: Vector2
				match dir:
					0:
						from = Vector2(line(x_lines, a), line(z_lines, across))
						to = Vector2(line(x_lines, b + 1), from.y)
					1:
						from = Vector2(line(x_lines, across + 1), line(z_lines, a))
						to = Vector2(from.x, line(z_lines, b + 1))
					2:
						from = Vector2(line(x_lines, b + 1), line(z_lines, across + 1))
						to = Vector2(line(x_lines, a), from.y)
						units.reverse()
					_:
						from = Vector2(line(x_lines, across), line(z_lines, b + 1))
						to = Vector2(from.x, line(z_lines, a))
						units.reverse()
				out.append({"dir": dir, "units": units, "start": from, "end": to})
	return out


## Entrances under an overhang: {outer wall face: opening}.
func _recessed_doors(door: Vector4i, shadow: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if gen == 0 or not massed:
		return out
	for cell: Vector3i in cells:
		for dir in 4:
			if cell.y == 0 and exposed(cell, dir) and shadow.has(Vector2i(cell.x, cell.z) + DIRS[dir]) \
					and detail_at(cell, dir, door) == &"door":
				var face := _shell_face(cell, dir, shadow)
				if face.y == 0:
					out[face] = opening_at(cell, dir, &"door")
	return out


func _add_run(floor_data: FloorData, level: int, run: Dictionary, door: Vector4i, recessed: Dictionary) -> void:
	var wall := floor_data.add_wall(run["start"], run["end"], facade, WALL_THICKNESS)
	var length := wall.chord_length()
	var walked := 0.0
	var dir: int = run["dir"]
	for unit: Vector2i in run["units"]:
		var rect := rect_of(unit.x, unit.y)
		var width := rect.size.x if dir % 2 == 0 else rect.size.y
		var cell := Vector3i(unit.x, level, unit.y)
		var behind: Dictionary = recessed.get(Vector4i(cell.x, level, cell.z, dir), {})
		if not behind.is_empty() or (cells.has(cell) and exposed(cell, dir)):
			var free := free_at(cell, dir) if behind.is_empty() else []
			if not free.is_empty():
				for hole: Dictionary in free:
					if hole["mine"]:
						var cut: Rect2 = hole["rect"]
						wall.openings.append({"kind": "door" if Free.is_door(cut) else "window", "width": cut.size.x,
							"height": cut.size.y, "sill": cut.position.y, "t": clampf((walked + cut.get_center().x) / length, 0.0, 1.0)})
				walked += width
				continue
			var opening := behind
			var joined := set_at(cell, dir) if behind.is_empty() else {}
			if not joined.is_empty():
				# Each window of a set is an opening of its own, side by side.
				for hole: Dictionary in Sets.openings(joined, width):
					hole["t"] = clampf((walked + float(hole["at"])) / length, 0.0, 1.0)
					hole.erase("at")
					wall.openings.append(hole)
				walked += width
				continue
			if behind.is_empty():
				opening = opening_at(cell, dir, detail_at(cell, dir, door)) if massed \
					else opening_for(detail_at(cell, dir, door), width, floor_data.ceiling_height)
			if not opening.is_empty():
				opening["t"] = (walked + float(opening.get("at", width * 0.5))) / length
				opening.erase("at")
				wall.openings.append(opening)
		walked += width


# --- import -------------------------------------------------------------------


## A plan for a building that was not made of blocks (an older save or a design from
## the advanced editor): its floor outlines rasterised, its openings kept in place.
static func from_blueprint(blueprint: BuildingBlueprint) -> BlockPlan:
	if blueprint == null:
		return null
	if not blueprint.blocks.is_empty():
		return from_dict(blueprint.blocks)
	var plan := outline_of(blueprint)
	if plan == null:
		return null
	load("res://systems/building_editor/build_mode/bm2_2_b/ShellImport.gd").dress(plan, blueprint)
	return plan


## The outline of a shell in cells, each opening rounded to the nearest bay.
static func outline_of(blueprint: BuildingBlueprint) -> BlockPlan:
	var plan := BlockPlan.new()
	plan.name = blueprint.name
	plan.use_tag = blueprint.use_tag
	plan.facade = blueprint.facade_material_id
	match blueprint.facade_material_id:
		&"brick":
			plan.paint = &"paint_brick"
		&"timber":
			plan.paint = &"paint_siding"
		&"concrete":
			plan.paint = &"paint_white"
			plan.style = &"modern"
		_:
			plan.paint = &"paint_cream"
	if blueprint.use_tag == &"commercial":
		plan.style = &"shop"
	plan.roof = [&"flat", &"gable", &"hip", &"mansard", &"parapet"][int(blueprint.roof_type)]
	var x_breaks: Array = []
	var z_breaks: Array = []
	for level in blueprint.floors.size():
		for point in blueprint.get_floor_slab(level):
			x_breaks.append(point.x)
			z_breaks.append(point.y)
		plan.heights.append(blueprint.floors[level].ceiling_height)
	if x_breaks.is_empty():
		return null
	plan.xs = make_lines(x_breaks)
	plan.zs = make_lines(z_breaks)
	if plan.xs.size() < 2 or plan.zs.size() < 2:
		return null
	for level in mini(blueprint.floors.size(), MAX_LEVELS):
		var slab := blueprint.get_floor_slab(level)
		for x in plan.xs.size() - 1:
			for z in plan.zs.size() - 1:
				if Geometry2D.is_point_in_polygon(plan.rect_of(x, z).get_center(), slab):
					plan.set_cell(Vector3i(x, level, z))
	for cell: Vector3i in plan.cells:
		for dir in 4:
			if plan.exposed(cell, dir):
				plan.faces[Vector4i(cell.x, cell.y, cell.z, dir)] = &"blank"
	for level in mini(blueprint.floors.size(), MAX_LEVELS):
		for wall in blueprint.floors[level].walls:
			for opening in wall.openings:
				var at := wall.point_at(float(opening.get("t", 0.5)))
				var key := plan._face_near(at, level)
				if key.y < 0:
					continue
				var detail: StringName = &"window"
				if str(opening.get("kind", "")) == "door":
					detail = &"door"
				elif level == 0 and float(opening.get("width", 1.0)) > 1.7 and blueprint.use_tag == &"commercial":
					detail = &"shop"
				elif float(opening.get("height", 1.0)) > 1.8:
					detail = &"tall"
				if plan.faces.get(key, &"blank") != &"door":
					plan.faces[key] = detail
	return plan if not plan.cells.is_empty() else null


func _face_near(point: Vector2, level: int) -> Vector4i:
	var best := Vector4i(0, -1, 0, 0)
	var nearest := 1.6
	for cell: Vector3i in cells:
		if cell.y != level:
			continue
		var rect := rect_of(cell.x, cell.z)
		for dir in 4:
			if not exposed(cell, dir):
				continue
			var middle := rect.get_center() + Vector2(DIRS[dir]) * rect.size * 0.5
			var distance := middle.distance_to(point)
			if distance < nearest:
				nearest = distance
				best = Vector4i(cell.x, level, cell.z, dir)
	return best


# --- serialisation ------------------------------------------------------------


## Primitives only, sorted, so the same building always produces the same data.
func to_dict() -> Dictionary:
	var cell_keys := cells.keys()
	cell_keys.sort()
	var cell_rows: Array = []
	for cell: Vector3i in cell_keys:
		var row: Dictionary = cells[cell]
		cell_rows.append([cell.x, cell.y, cell.z, String(row["p"]), String(row["r"]), String(row["rc"])])
	var face_keys := faces.keys()
	face_keys.sort()
	var face_rows: Array = []
	for key: Vector4i in face_keys:
		# What a row of `overrides` puts here is stored once, in that row.
		var shown: StringName = _covered.get(key, faces[key])
		if shown != &"":
			face_rows.append([key.x, key.y, key.z, key.w, String(shown)])
	var decor_rows: Array = []
	for item in decor:
		decor_rows.append([String(item["id"]), float(item["x"]), float(item["z"]), int(item.get("turn", 0))])
	var out := {
		"version": VERSION, "name": name, "style": String(style), "paint": String(paint),
		"accent": String(accent), "roof": String(roof), "roof_color": String(roof_color),
		"facade": String(facade), "use_tag": String(use_tag),
		"xs": Array(xs), "zs": Array(zs), "heights": heights.duplicate(),
		"ground_height": ground_height, "story_height": story_height, "seed": seed_value,
		"cells": cell_rows, "faces": face_rows, "decor": decor_rows,
	}
	if massed:
		var rows: Array = []
		for mass in masses:
			rows.append(mass.duplicate(true))
		out["masses"] = rows
	# Optional keys: a plan that never needed one does not write it.
	if gen != 0:
		out["gen"] = gen
	if family != &"":
		out["family"] = String(family)
	if next_id > 0 and next_id > BuildDetail.next_part_id(0, _part_ids()):
		out["next_id"] = next_id
	elif not attachments.is_empty() or not climbers.is_empty() or not detail_rows.is_empty():
		# Older builds don't count these, so the number is written for them.
		out["next_id"] = next_mass_id()
	if not overrides.is_empty():
		out["overrides"] = overrides.duplicate(true)
	if not cuts.is_empty():
		out["cuts"] = cuts.duplicate(true)
	if not carry.is_empty():
		out["carry"] = carry.duplicate(true)
	if not links.is_empty():
		out["links"] = links.duplicate(true)
	if not attachments.is_empty():
		out[AttachmentRules.KEY] = attachments.duplicate(true)
		if not attachment_ground.is_empty():
			out[AttachmentRules.KEY_GROUND] = attachment_ground.duplicate()
	if not climbers.is_empty():
		out[ClimberRules.KEY] = climbers.duplicate(true)
	if not detail_rows.is_empty():
		out[DetailRules.KEY] = detail_rows.duplicate(true)
	if not detail_rules.is_empty():
		out[DetailRules.KEY_RULES] = detail_rules.duplicate(true)
	out.merge(extra.duplicate(true))
	return out


func _part_ids() -> Array[int]:
	var out: Array[int] = []
	for mass in masses:
		out.append(int(mass["id"]))
		if mass.has("cuts"):
			out.append_array(Cuts.ids(mass))
	out.append_array(AttachmentRules.ids(attachments))
	out.append_array(ClimberRules.ids(climbers))
	out.append_array(DetailRules.ids(detail_rows))
	return out


## Null for data that is not a block plan.
static func from_dict(data: Dictionary) -> BlockPlan:
	if int(data.get("version", 0)) != VERSION or not data.get("cells") is Array:
		return null
	var plan := BlockPlan.new()
	plan.name = str(data.get("name", plan.name))
	plan.style = StringName(str(data.get("style", plan.style)))
	plan.paint = StringName(str(data.get("paint", plan.paint)))
	plan.accent = StringName(str(data.get("accent", plan.accent)))
	plan.roof = StringName(str(data.get("roof", plan.roof)))
	plan.roof_color = StringName(str(data.get("roof_color", plan.roof_color)))
	plan.facade = StringName(str(data.get("facade", plan.facade)))
	plan.use_tag = StringName(str(data.get("use_tag", plan.use_tag)))
	plan.xs = PackedFloat64Array(data.get("xs", []))
	plan.zs = PackedFloat64Array(data.get("zs", []))
	for value in data.get("heights", []):
		plan.heights.append(float(value))
	plan.ground_height = float(data.get("ground_height", 3.0))
	plan.story_height = float(data.get("story_height", 3.0))
	plan.seed_value = int(data.get("seed", 1))
	plan.gen = maxi(0, int(data.get("gen", 0)))
	plan.family = StringName(str(data.get("family", "")))
	plan.next_id = int(data.get("next_id", 0))
	if data.get("overrides") is Array:
		plan.overrides = (data["overrides"] as Array).duplicate(true)
	if data.get("cuts") is Array:
		plan.cuts = (data["cuts"] as Array).duplicate(true)
	if data.get("carry") is Dictionary:
		plan.carry = (data["carry"] as Dictionary).duplicate(true)
	if data.get("links") is Array:
		plan.links = (data["links"] as Array).duplicate(true)
	if data.get(AttachmentRules.KEY) is Array:
		plan.attachments = (data[AttachmentRules.KEY] as Array).duplicate(true)
		if AttachmentRules.is_ground(data.get(AttachmentRules.KEY_GROUND)):
			plan.attachment_ground = (data[AttachmentRules.KEY_GROUND] as Dictionary).duplicate()
	if data.get(ClimberRules.KEY) is Array:
		plan.climbers = (data[ClimberRules.KEY] as Array).duplicate(true)
	if data.get(DetailRules.KEY) is Array:
		plan.detail_rows = (data[DetailRules.KEY] as Array).duplicate(true)
	plan.detail_rules = DetailRules.rules_of(data)
	plan.extra = BuildDetail.unknown_keys(data, KEYS)
	if plan.detail_rules.is_empty() and data.has(DetailRules.KEY_RULES):
		plan.extra[DetailRules.KEY_RULES] = data[DetailRules.KEY_RULES] # Of no use here, but not ours to drop.
	var rows: Array = data.get("cells", [])
	if rows.size() > MAX_CELLS:
		return null
	for row in rows:
		if not row is Array or row.size() < 6:
			return null
		var cell := Vector3i(int(row[0]), int(row[1]), int(row[2]))
		if not in_range(cell):
			return null
		plan.set_cell(cell, StringName(str(row[3])), StringName(str(row[4])), StringName(str(row[5])))
	for row in data.get("faces", []):
		if row is Array and row.size() >= 5:
			plan.faces[Vector4i(int(row[0]), int(row[1]), int(row[2]), int(row[3]))] = StringName(str(row[4]))
	for row in data.get("decor", []):
		if row is Array and row.size() >= 4 and plan.decor.size() < MAX_DECOR:
			plan.decor.append({"id": StringName(str(row[0])), "x": float(row[1]), "z": float(row[2]), "turn": int(row[3])})
	var mass_rows: Variant = data.get("masses", null)
	if mass_rows is Array and (mass_rows as Array).size() <= MAX_CELLS:
		for row in mass_rows:
			var mass := BlockMass.from_row(row)
			if mass.is_empty():
				return null
			# from_row() holds a mass to the drag minimum; a converted one may be thinner.
			mass["w"] = float(row["w"])
			mass["d"] = float(row["d"])
			plan.masses.append(mass)
		plan.massed = true
		plan.rebuild_cells()
	else:
		plan.place_platforms()
	return plan


func duplicate_plan() -> BlockPlan:
	var copy := from_dict(to_dict())
	if attachments.is_empty() and not attachment_ground.is_empty():
		copy.attachment_ground = attachment_ground.duplicate() # For the first one put on it.
	copy.look_round(_around)
	return copy
