class_name BC64Fixtures
extends RefCounted
## BC6.4 — versioned cross-system fixtures for the Building Creator.
##
## Data only: no assertion lives here. Every loader checks the version it knows,
## so a stale asset fails loudly instead of silently changing a scenario.
##
## The clean crystal:
##   * two Resource assets under this folder — a Wave 1 legacy shell (`save_version
##     1`, no `authoring`) and a BC4.2 linked tower (`save_version 2`, linked
##     stories). They are loaded, never rewritten.
##   * one sloped terrain fixture that levels a pad and returns an undo token.
##   * four parcels: a slope lot, a free lot, an east lot and a protected lot that
##     already holds the legacy shell as a manual placement.
##   * one street/curb fixture, resolved through the real CR-057 RoadService.
##   * three variant rows and two colorway rows for the BC4.3 template endpoints.
##
## The tower, parcel, terrain, curb and variant rows are all version 1. The two
## `.tres` assets carry the blueprint's own save version, which is the versioned
## shape the save format already reads.

const FIXTURE_VERSION := 1

const LEGACY_PATH := "res://tests/fixtures/building_creator/legacy_shell_v1.tres"
const TOWER_PATH := "res://tests/fixtures/building_creator/linked_tower_v2.tres"
const LEGACY_SAVE_VERSION := 1
const TOWER_SAVE_VERSION := 2

const LEGACY_LOT_ID := &"lot_bc64_protected"
const SLOPE_LOT_ID := &"lot_bc64_slope"
const FREE_LOT_ID := &"lot_bc64_free"
const EAST_LOT_ID := &"lot_bc64_east"
const LEGACY_BUILDING_ID := &"bld_fixture_legacy"

const TERRAIN_GRADIENT := 0.06
const LOT_SIZE := 34.0
const PROTECTED_LOT_SIZE := 30.0
const LEGACY_ORIGIN := Vector3(-65.0, 0.0, -5.0)


## A piece of ground with a linear east-west slope. `apply_grading()` levels one
## pad and returns the token `undo_grading()` restores, which is the facade
## LiveLotQuote.terrain_ready() requires. Every pad is kept, because a real
## terrain keeps each lot's graded platform: a single remembered rect would make
## a second site's grading look like new earthworks on the first.
class FixtureTerrain extends Node:
	var fixture_version := FIXTURE_VERSION
	var gradient := TERRAIN_GRADIENT
	## Older pads first; a later pad over the same ground wins.
	var pads: Array[Dictionary] = []
	var applied: Array[Dictionary] = []
	var undone: Array[Dictionary] = []


	func get_height_at(x: float, z: float) -> float:
		var point := Vector2(x, z)
		for index in range(pads.size() - 1, -1, -1):
			var pad: Dictionary = pads[index]
			if (pad["rect"] as Rect2).has_point(point):
				return float(pad["y"])
		return x * gradient


	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		applied.append({"footprint": footprint.duplicate(), "target_y": target_y})
		var token := {"pads": pads.duplicate(true)}
		pads.append({"rect": _bounds(footprint), "y": target_y})
		return token


	func undo_grading(token: Variant) -> void:
		undone.append({})
		if not (token is Dictionary):
			return
		var value: Dictionary = token
		var saved: Variant = value.get("pads", [])
		pads.clear()
		if saved is Array:
			for raw in saved as Array:
				if raw is Dictionary:
					pads.append((raw as Dictionary).duplicate(true))


	## The observable ground state: what a player sees, not how many calls ran.
	func content_snapshot() -> Dictionary:
		var rows: Array = []
		for pad in pads:
			var rect: Rect2 = pad["rect"]
			rows.append({
				"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
				"y": float(pad["y"]),
			})
		return {"pads": rows}


	## The call counters, kept separate so a failed apply can prove it rolled back
	## without pretending it never touched the ground.
	func call_snapshot() -> Dictionary:
		return {"applied": applied.size(), "undone": undone.size()}


	static func _bounds(points: PackedVector2Array) -> Rect2:
		if points.is_empty():
			return Rect2()
		var low := points[0]
		var high := points[0]
		for point in points:
			low.x = minf(low.x, point.x)
			low.y = minf(low.y, point.y)
			high.x = maxf(high.x, point.x)
			high.y = maxf(high.y, point.y)
		return Rect2(low, high - low)


static func terrain_profile() -> Dictionary:
	return {"fixture_version": FIXTURE_VERSION, "gradient": TERRAIN_GRADIENT, "base_y": 0.0}


## A fresh terrain node. The caller adds it to the tree.
static func make_terrain() -> FixtureTerrain:
	var terrain := FixtureTerrain.new()
	terrain.name = "BC64FixtureTerrain"
	var profile := terrain_profile()
	terrain.gradient = float(profile["gradient"])
	return terrain


static func _rect(x: float, z: float, width: float, depth: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + depth),
		Vector2(x, z + depth),
	])


## Four lots on one slope. The protected lot already holds the legacy shell, so
## the district reads as a city where a manual placement locked its parcel.
static func parcel_rows() -> Array[Dictionary]:
	return [
		{
			"fixture_version": FIXTURE_VERSION,
			"id": SLOPE_LOT_ID,
			"polygon": _rect(-17.0, -17.0, LOT_SIZE, LOT_SIZE),
			"zone": 0,
			"protected": false,
		},
		{
			"fixture_version": FIXTURE_VERSION,
			"id": FREE_LOT_ID,
			"polygon": _rect(40.0, 40.0, LOT_SIZE, LOT_SIZE),
			"zone": 0,
			"protected": false,
		},
		{
			"fixture_version": FIXTURE_VERSION,
			"id": EAST_LOT_ID,
			"polygon": _rect(90.0, -17.0, LOT_SIZE, LOT_SIZE),
			"zone": 0,
			"protected": false,
		},
		{
			"fixture_version": FIXTURE_VERSION,
			"id": LEGACY_LOT_ID,
			"polygon": _rect(-80.0, -20.0, PROTECTED_LOT_SIZE, PROTECTED_LOT_SIZE),
			"zone": 0,
			"protected": true,
			"building_id": LEGACY_BUILDING_ID,
		},
	]


## Register the fixture city. Returns {ok, reason_code, reason, parcel_ids,
## protected_building_id}; a refused version or a bad polygon stops before half a
## city exists.
static func apply_city(registry: BuildingRegistry, parcels: ParcelManager) -> Dictionary:
	if registry == null or parcels == null:
		return refusal(&"missing_manager", "The fixture city needs a building registry and a parcel manager.")
	var legacy := legacy_shell()
	if legacy == null:
		return refusal(&"fixture_missing", "The legacy shell asset is missing or is not save_version 1.")
	var report := {
		"ok": false,
		"reason_code": &"",
		"reason": "",
		"parcel_ids": [],
		"protected_building_id": &"",
	}
	for raw in parcel_rows():
		var row: Dictionary = raw
		if int(row.get("fixture_version", 0)) != FIXTURE_VERSION:
			return refusal(&"fixture_version", "Unknown parcel fixture version.")
		var parcel := ZoneParcel.new()
		parcel.id = StringName(str(row.get("id", "")))
		parcel.zone = int(row.get("zone", 0)) as ZoneParcel.Zone
		var polygon: Variant = row.get("polygon", PackedVector2Array())
		if not (polygon is PackedVector2Array):
			return refusal(&"bad_parcel", "The fixture parcel '%s' has no polygon." % parcel.id)
		if not parcel.assign_polygon(polygon as PackedVector2Array, 0.0):
			return refusal(&"bad_parcel", "The fixture parcel '%s' refused its polygon." % parcel.id)
		if parcels.get_parcel(parcel.id) != null:
			return refusal(&"bad_parcel", "The fixture parcel '%s' is registered twice." % parcel.id)
		if not parcels.add_parcel(parcel):
			return refusal(&"bad_parcel", "The fixture parcel '%s' could not be added." % parcel.id)
		(report["parcel_ids"] as Array).append(parcel.id)

	var instance := BuildingInstance.new()
	instance.id = LEGACY_BUILDING_ID
	instance.blueprint = legacy
	instance.blueprint_id = legacy.id
	instance.parcel_id = LEGACY_LOT_ID
	instance.revision = 1
	instance.transform = Transform3D(Basis.IDENTITY, LEGACY_ORIGIN)
	if not registry.add(instance):
		return refusal(&"bad_building", "The fixture legacy shell could not be placed.")
	if not parcels.assign_building(LEGACY_LOT_ID, LEGACY_BUILDING_ID, true):
		return refusal(&"bad_parcel", "The fixture protected lot refused its building.")
	report["ok"] = true
	report["protected_building_id"] = LEGACY_BUILDING_ID
	return report


## The Wave 1 asset, re-read and copied so a test edit cannot fuel the cache.
## Null when the file is missing, is not a blueprint, or is not version 1.
static func legacy_shell() -> BuildingBlueprint:
	var resource: Resource = ResourceLoader.load(LEGACY_PATH)
	var blueprint := resource as BuildingBlueprint
	if blueprint == null or blueprint.save_version != LEGACY_SAVE_VERSION:
		return null
	if blueprint.has_authoring():
		return null
	return blueprint.duplicate_blueprint()


## The BC4.2 linked tower asset. Null when the file is missing or is not the
## current save version with authored stories.
static func linked_tower() -> BuildingBlueprint:
	var resource: Resource = ResourceLoader.load(TOWER_PATH)
	var blueprint := resource as BuildingBlueprint
	if blueprint == null or blueprint.save_version != TOWER_SAVE_VERSION:
		return null
	if not blueprint.has_authoring():
		return null
	return blueprint.duplicate_blueprint()


## The draft that produced `linked_tower_v2.tres`; kept here so the asset and its
## source data cannot drift apart. Story ids are minted from the process counter,
## so a caller compares shape, not ids.
static func tower_draft(blueprint_id: StringName) -> Dictionary:
	var draft := ExteriorDraft.new()
	draft.set_title("BC6.4 linked tower fixture")
	draft.add_block(draft.get_active_story_id(), Rect2(-6.0, -4.0, 12.0, 8.0))
	for _index in 3:
		var ids := draft.get_story_ids()
		draft.duplicate_story(StringName(str(ids[ids.size() - 1])))
	var captured := draft.capture()
	# Duplicate Story inserts a new storey but does not link it. A linked tower
	# names the lowest storey's id on every member (MassingStack: one stack id).
	var stories: Array = captured.stories
	var stack_id := str((stories[0] as Dictionary).get("story_id", ""))
	for raw in stories:
		(raw as Dictionary)["stack_id"] = stack_id
	return {
		"title": captured.title,
		"stories": stories,
		"features": captured.features,
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(blueprint_id),
		},
	}


## Three variants: the shared flat shell, a render gable and a timber hip.
static func template_variants() -> Array[Dictionary]:
	return [
		{"name": "Brick flat", "roof": &"FLAT", "facade": &"brick", "layout": &"shared"},
		{"name": "Render gable", "roof": &"GABLE", "facade": &"render", "layout": &"shared"},
		{"name": "Timber hip", "roof": &"HIP", "facade": &"timber", "layout": &"shared"},
	]


## Two colorways that remap named material slots only.
static func template_colorways() -> Array[Dictionary]:
	return [
		{"name": "Slate", "slots": {"wall_field": "masonry_block", "trim": "masonry_block"}},
		{"name": "Sandstone", "slots": {"wall_base": "masonry_brick"}},
	]


## One street and two non-overlapping curb cuts on it. The street runs along
## z = 25: every fixture lot is within the 30 m access distance, every building
## footprint is clear of the road band, and a lot boundary edit still keeps a
## visible gap to the curb. A street through a lot would be a real road-body
## blocker, and a street out of range would add an access advisory to a scenario
## that does not test access.
static func curb_fixture() -> Dictionary:
	return {
		"fixture_version": FIXTURE_VERSION,
		"profile": &"street",
		"start": Vector3(0.0, 0.0, 25.0),
		"end": Vector3(140.0, 0.0, 25.0),
		"s": 20.0,
		"other_s": 55.0,
		"width_m": 4.0,
		"plan_id": &"curb_bc64",
		"other_plan_id": &"curb_bc64_other",
	}


## Rebuild both `.tres` assets from the data in this file. Run once when the
## fixture shape changes; the suite only loads the assets. Returns a report so a
## failed write is visible, never silent.
static func write_fixture_assets() -> Dictionary:
	var legacy := _legacy_blueprint()
	if not legacy.validate():
		return {"ok": false, "reason": "the legacy fixture does not validate"}
	var legacy_error := ResourceSaver.save(legacy, LEGACY_PATH)
	var assembled := ExteriorAssembly.assemble(tower_draft(&"fixture_linked_tower_v2"))
	var tower: BuildingBlueprint = assembled.get("blueprint", null)
	if tower == null:
		return {
			"ok": false,
			"reason": "the tower fixture did not assemble: %s" % ExteriorAssembly.first_blocking_reason(assembled),
			"legacy_error": legacy_error,
		}
	tower.name = "Fixture Linked Tower v2"
	tower.save_version = BuildingBlueprint.SAVE_VERSION
	var tower_error := ResourceSaver.save(tower, TOWER_PATH)
	return {
		"ok": legacy_error == OK and tower_error == OK,
		"reason": "",
		"legacy_error": legacy_error,
		"tower_error": tower_error,
		"tower_stories": tower.storeys(),
		"tower_height_m": tower.total_height(),
	}


## The hand-built Wave 1 shell the legacy asset stores: two floors, a door and
## four windows, no `authoring` key at all.
static func _legacy_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"fixture_legacy_shell_v1"
	blueprint.name = "Fixture Legacy Shell v1"
	blueprint.save_version = LEGACY_SAVE_VERSION
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	for storey in 2:
		var floor := FloorData.new()
		floor.floor_index = storey
		floor.ceiling_height = 3.2
		floor.rect_walls(Rect2(0.0, 0.0, 10.0, 8.0), &"brick", 0.2)
		var south := floor.walls[0] as WallSegment
		var east := floor.walls[1] as WallSegment
		if storey == 0:
			south.openings.append({"kind": "door", "t": 0.5, "width": 1.0, "height": 2.1, "sill": 0.0})
			south.openings.append({"kind": "window", "t": 0.18, "width": 1.4, "height": 1.2, "sill": 1.0})
			south.openings.append({"kind": "window", "t": 0.82, "width": 1.4, "height": 1.2, "sill": 1.0})
		else:
			south.openings.append({"kind": "window", "t": 0.3, "width": 1.4, "height": 1.2, "sill": 1.0})
			south.openings.append({"kind": "window", "t": 0.7, "width": 1.4, "height": 1.2, "sill": 1.0})
		east.openings.append({"kind": "window", "t": 0.5, "width": 1.2, "height": 1.2, "sill": 1.0})
		floor.rebuild_slab()
		blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


static func refusal(code: StringName, reason: String) -> Dictionary:
	return {
		"ok": false,
		"reason_code": code,
		"reason": reason,
		"parcel_ids": [],
		"protected_building_id": &"",
	}
