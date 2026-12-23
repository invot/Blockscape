class_name BuildingBlueprint
extends Resource
## A reusable exterior shell: floors of walls, a roof type, a facade and props.
## No interiors, no furniture, no room detection (skills/05 §1).
##
## calculate_base_cost() is a pure function of this resource. Reading a floor may
## repair a stale derived slab cache, but the priced geometry is a function of the
## walls. The studio HUD, the placement ghost and PlaceBuildingCommand all price
## the same building through it, so the number a player sees is the number the
## command charges.

enum RoofType { FLAT, GABLE, HIP, MANSARD, PARAPET }

## v2 adds the optional `authoring` section: the Building Creator's own draft
## (stories, block and component ids, reserved feature buckets). v1 files keep
## loading: a missing section is an empty Dictionary and means "legacy shell".
const SAVE_VERSION := 2
const AUTHORING_VERSION := 1
const MAX_AUTHORING_STORIES := 20
## The creator design allows 1–20 storeys (DESIGN.md), and the draft and the
## assembly already stop at 20. The blueprint bound must match, or a legitimate
## 20-storey tower assembles and quotes but cannot save: validate() and
## from_dict() both refused it as `invalid_blueprint`. A 21st floor still
## refuses. Older saves of 12 or fewer floors keep loading unchanged.
const MAX_FLOORS := MAX_AUTHORING_STORIES
const MAX_PROPS := 32
const MAX_ID_LENGTH := 64
const MATERIAL_IDS := [&"brick", &"concrete", &"render", &"timber", &"glass", &"trim"]
const ROOF_DISPLAY_NAMES := {
	RoofType.FLAT: "Flat",
	RoofType.GABLE: "Gable",
	RoofType.HIP: "Hip",
	RoofType.MANSARD: "Mansard",
	RoofType.PARAPET: "Parapet",
}

@export var id: StringName = &""
@export var name := "Untitled shell"
@export var save_version := SAVE_VERSION
@export var style_id: StringName = &"greybox"
@export var floors: Array[FloorData] = []
@export var roof_type: RoofType = RoofType.FLAT
@export var facade_material_id: StringName = &"brick"
## {prop_id: StringName, xform: [12 floats]} - awnings, HVAC, signage.
@export var props: Array[Dictionary] = []
@export var use_tag: StringName = &"residential"
## Building Creator authoring data, versioned and primitive-only so it survives
## .tres, JSON and the save contract. Empty for a legacy or hand-built shell.
## Shape: {version: int, title: String, stories: Array[Dictionary],
##         features: Dictionary, options: Dictionary}
@export var authoring: Dictionary = {}
## The Block Builder's plan (BlockPlan.to_dict()), primitives only. When present the
## building is drawn from these blocks; `floors` stays the priced and placed geometry
## compiled from them. Empty for any other shell.
@export var blocks: Dictionary = {}


## The shell price plus the runs no floor can hold: standalone walls off the
## envelope, every half wall and every fence. The Studio estimate, the placement
## ghost and PlaceBuildingCommand all read this one number.
func calculate_base_cost() -> int:
	var shell := BuildingCosts.calculate(self)
	if not has_authoring():
		return shell
	return shell + int(ExteriorAssembly.open_run_costs(authoring, facade_material_id)["total_cents"])


func storeys() -> int:
	return floors.size()


func total_height() -> float:
	var total := 0.0
	for floor in floors:
		if floor != null:
			total += floor.ceiling_height
	return total


func floor_base_y(index: int) -> float:
	var base := 0.0
	for i in mini(index, floors.size()):
		if floors[i] != null:
			base += floors[i].ceiling_height
	return base


## Floor 0's outer boundary. Empty while the shell is still open.
func compute_footprint_polygon() -> PackedVector2Array:
	if floors.is_empty() or floors[0] == null:
		return PackedVector2Array()
	return get_floor_slab(0)


## Upper floors inherit floor 0's slab unless the user gave them their own walls.
## A floor's snapshot is used only while its exact wall geometry still matches;
## the floor repairs its own stale cache here, so one read can never price or
## mesh the old loop.
func get_floor_slab(index: int) -> PackedVector2Array:
	if index < 0 or index >= floors.size() or floors[index] == null:
		return PackedVector2Array()
	var floor := floors[index]
	floor.ensure_slab_current()
	var polygon := floor.slab_polygon
	if polygon.is_empty() and index > 0 and floor.walls.is_empty():
		polygon = compute_footprint_polygon()
	return polygon.duplicate()


## Refresh every floor's slab snapshot from its own wall graph; get_floor_slab()
## supplies floor 0 for an empty upper floor.
func rebuild_slabs() -> void:
	for floor in floors:
		if floor != null:
			floor.rebuild_slab()


func footprint_area() -> float:
	return absf(BuildingCosts.polygon_area(get_floor_slab(0)))


func footprint_centroid() -> Vector2:
	var polygon := compute_footprint_polygon()
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


## Every cross product of consecutive edges has the same sign (zeros are neutral).
func is_footprint_convex() -> bool:
	var polygon := compute_footprint_polygon()
	var count := polygon.size()
	if count < 3:
		return false
	var positive := false
	var negative := false
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		var c := polygon[(i + 2) % count]
		var cross := (b - a).cross(c - b)
		if cross > 0.000001:
			positive = true
		elif cross < -0.000001:
			negative = true
		if positive and negative:
			return false
	return true


## Gable/hip/mansard need a convex footprint. The fallback is flat, never garbage
## geometry, and it never blocks the commit (docs/04 C16).
func effective_roof_type() -> RoofType:
	if roof_type == RoofType.GABLE or roof_type == RoofType.HIP or roof_type == RoofType.MANSARD:
		if not is_footprint_convex():
			return RoofType.FLAT
	return roof_type


func effective_roof_type_name() -> StringName:
	return StringName(RoofType.keys()[int(effective_roof_type())])


func roof_type_label() -> String:
	# A block design draws its roof part by part, so its outline never turns it flat.
	return roof_label_for(roof_type if not blocks.is_empty() else effective_roof_type())


## Display name for any roof enum value, including a future one.
static func roof_label_for(type: int) -> String:
	return str(ROOF_DISPLAY_NAMES.get(type, "Flat"))


## Studio option order: the RoofType enum order.
static func roof_labels() -> Array[String]:
	return [
		roof_label_for(RoofType.FLAT),
		roof_label_for(RoofType.GABLE),
		roof_label_for(RoofType.HIP),
		roof_label_for(RoofType.MANSARD),
		roof_label_for(RoofType.PARAPET),
	]


func wall_area_total() -> float:
	var total := 0.0
	for floor in floors:
		if floor != null:
			total += floor.wall_area()
	return total


func opening_count(kind_name: String = "") -> int:
	var total := 0
	for floor in floors:
		if floor != null:
			total += floor.opening_count(kind_name)
	return total


func ensure_id() -> StringName:
	if String(id).is_empty():
		id = Ids.next(&"bp")
	return id


## True when this blueprint carries the creator's authored draft. A legacy .tres
## returns false and is edited as geometry (ExteriorAssembly.snapshot_from_blueprint).
func has_authoring() -> bool:
	return not authoring.is_empty() and authoring.has("stories")


func validate() -> bool:
	if String(id).is_empty() or String(id).length() > MAX_ID_LENGTH:
		return false
	if String(id).contains("/") or String(id).contains("\\"):
		return false
	if name.strip_edges().is_empty():
		return false
	if save_version < 1 or save_version > SAVE_VERSION:
		return false
	if floors.is_empty() or floors.size() > MAX_FLOORS:
		return false
	for floor in floors:
		if floor == null or not floor.validate():
			return false
	if roof_type < RoofType.FLAT or roof_type > RoofType.PARAPET:
		return false
	if not BuildingCosts.is_known_facade(facade_material_id):
		return false
	if props.size() > MAX_PROPS:
		return false
	if not authoring.is_empty():
		var authoring_version := int(authoring.get("version", 0))
		if authoring_version < 1 or authoring_version > AUTHORING_VERSION:
			return false
		var authored_stories: Variant = authoring.get("stories", [])
		if not (authored_stories is Array) or (authored_stories as Array).is_empty():
			return false
		if (authored_stories as Array).size() > MAX_AUTHORING_STORIES:
			return false
		for raw_story in authored_stories as Array:
			if not (raw_story is Dictionary):
				return false
			if String((raw_story as Dictionary).get("story_id", "")).is_empty():
				return false
		var authoring_features: Variant = authoring.get("features", {})
		if not (authoring_features is Dictionary):
			return false
		var authoring_options: Variant = authoring.get("options", {})
		if not (authoring_options is Dictionary):
			return false
	if not blocks.is_empty() and not (blocks.get("cells") is Array):
		return false
	for prop in props:
		if not (prop is Dictionary):
			return false
		if String(prop.get("prop_id", "")).is_empty():
			return false
		var xform: Variant = prop.get("xform", [])
		if not (xform is Array) or (xform as Array).size() != 12:
			return false
		for value in xform:
			if not (value is float or value is int) or not is_finite(float(value)):
				return false
	if String(use_tag).is_empty():
		return false
	for floor in floors:
		for wall in floor.walls:
			var polygon := wall.polyline(WallSegment.ARC_SEGMENTS)
			for point in polygon:
				if not (is_finite(point.x) and is_finite(point.y)):
					return false
	return true


func get_signature() -> int:
	return str(to_dict()).hash()


func duplicate_blueprint() -> BuildingBlueprint:
	var copy := duplicate(true) as BuildingBlueprint
	if copy != null:
		copy.rebuild_slabs()
	return copy


## Primitives only: no Resources, so this survives JSON and the save contract.
func to_dict() -> Dictionary:
	var floor_list: Array[Dictionary] = []
	for floor in floors:
		if floor != null:
			floor_list.append(floor.to_dict())
	var prop_list: Array[Dictionary] = []
	for prop in props:
		prop_list.append((prop as Dictionary).duplicate(true))
	var out := {
		"save_version": save_version,
		"id": String(id),
		"name": name,
		"style_id": String(style_id),
		"roof_type": String(RoofType.keys()[roof_type]),
		"facade_material_id": String(facade_material_id),
		"use_tag": String(use_tag),
		"floors": floor_list,
		"props": prop_list,
		"authoring": authoring.duplicate(true),
	}
	# Only block buildings carry the key, so every other signature is unchanged.
	if not blocks.is_empty():
		out["blocks"] = blocks.duplicate(true)
	return out


## Empty when the blueprint does not validate, so an off-grid shell cannot leave
## the save/export boundary. from_json() is strict in the same way.
func to_json(indent: String = "  ") -> String:
	if not validate():
		return ""
	return JSON.stringify(to_dict(), indent)


## Strict import. Any malformed field refuses the whole blueprint; there is no
## half-loaded shell. Every int is cast because JSON numbers arrive as floats.
static func from_dict(data: Dictionary) -> BuildingBlueprint:
	if not data.has("floors"):
		return null
	var version := int(data.get("save_version", 0))
	if version < 1 or version > SAVE_VERSION:
		return null

	var blueprint := BuildingBlueprint.new()
	blueprint.save_version = version
	blueprint.id = StringName(str(data.get("id", "")))
	blueprint.name = str(data.get("name", ""))
	blueprint.style_id = StringName(str(data.get("style_id", "greybox")))
	blueprint.facade_material_id = StringName(str(data.get("facade_material_id", "brick")))
	blueprint.use_tag = StringName(str(data.get("use_tag", "residential")))

	var roof_text := str(data.get("roof_type", "FLAT")).to_upper()
	match roof_text:
		"FLAT":
			blueprint.roof_type = RoofType.FLAT
		"GABLE":
			blueprint.roof_type = RoofType.GABLE
		"HIP":
			blueprint.roof_type = RoofType.HIP
		"MANSARD":
			blueprint.roof_type = RoofType.MANSARD
		"PARAPET":
			blueprint.roof_type = RoofType.PARAPET
		_:
			return null

	var floors_in: Variant = data.get("floors", [])
	if not (floors_in is Array) or (floors_in as Array).is_empty():
		return null
	if (floors_in as Array).size() > MAX_FLOORS:
		return null
	for raw in floors_in:
		if not (raw is Dictionary):
			return null
		var floor_data := FloorData.from_dict(raw as Dictionary)
		if floor_data == null:
			return null
		floor_data.floor_index = blueprint.floors.size()
		blueprint.floors.append(floor_data)

	var authoring_in: Variant = data.get("authoring", {})
	if authoring_in == null:
		authoring_in = {}
	if not (authoring_in is Dictionary):
		return null
	blueprint.authoring = (authoring_in as Dictionary).duplicate(true)
	var blocks_in: Variant = data.get("blocks", {})
	if not (blocks_in is Dictionary):
		return null
	blueprint.blocks = (blocks_in as Dictionary).duplicate(true)

	var props_in: Variant = data.get("props", [])
	if not (props_in is Array):
		return null
	if (props_in as Array).size() > MAX_PROPS:
		return null
	for raw in props_in:
		if not (raw is Dictionary):
			return null
		var prop: Dictionary = (raw as Dictionary).duplicate(true)
		if String(prop.get("prop_id", "")).is_empty():
			return null
		var xform: Variant = prop.get("xform", [])
		if not (xform is Array) or (xform as Array).size() != 12:
			return null
		for value in xform:
			if not (value is float or value is int) or not is_finite(float(value)):
				return null
		blueprint.props.append(prop)

	if not blueprint.validate():
		return null
	return blueprint


## Returns null for unparseable or structurally invalid JSON.
static func from_json(text: String) -> BuildingBlueprint:
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary):
		return null
	return from_dict(parsed as Dictionary)


