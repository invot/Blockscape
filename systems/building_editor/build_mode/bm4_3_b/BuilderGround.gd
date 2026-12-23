extends RefCounted
## Build mode BM4.3: the living ground under an open draft. On a real lot it lays the
## draft's outlines over the district's own ground cover, so nothing is planted twice.
## On the separate stage it grows a lawn of the same plants. Derived, never saved.

const GroundPlan := preload("res://systems/building_editor/build_mode/bm4_3_b/GroundPlan.gd")
const Standing := preload("res://systems/building_editor/build_mode/bm4_3_b/StandingGround.gd")
const LAWN_OWNER := &"stage"
const WALK_OWNER := &"builder:walk"
## Planted square of the stage, in metres.
const LAWN := Rect2(-48, -48, 96, 96)

var _lawn: GroundCover = null
var _in_district := false
var _open := false
var _bound := false
var _walk := PackedVector2Array()
var _held: Dictionary = {} ## owner -> true


## Grow or show the lawn in a stage of its own. `ground` is the plane under it.
func open_stage(world: Node, ground: MeshInstance3D) -> void:
	close()
	_open = true
	_in_district = false
	var paint := ground.material_override as ShaderMaterial if ground != null else null
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	if not _bound and paint != null and wind != null:
		wind.bind(paint)
		_bound = true
	if _lawn == null:
		_lawn = GroundCover.new()
		_lawn.configure_preview(LAWN, 0.0)
		world.add_child(_lawn)
		var whole: Array[PackedVector2Array] = [GroundPlan.corners(LAWN)]
		_lawn.set_lawns(LAWN_OWNER, whole)
	_lawn.visible = true
	if paint != null:
		var colors := TerrainCanvas.biome_colors(GridManager.biome)
		for key: StringName in [&"grass_color", &"dry_grass_color", &"lush_grass_color"]:
			# Null is the shader's own default, the meadow.
			paint.set_shader_parameter(key, colors.get(key))


func open_district() -> void:
	close()
	_open = true
	_in_district = true


func cover() -> Object:
	if not _open:
		return null
	return Standing.cover_service() if _in_district else _lawn


## Everything one building of the draft covers, drawn at `at`. Empty takes it away.
func lay(slot: StringName, outlines: Array[PackedVector2Array], at: Transform3D) -> void:
	var there := cover()
	var owner := StringName("builder:%s" % slot)
	if there == null:
		return
	if outlines.is_empty():
		lift(slot)
		return
	_held[owner] = true
	there.call("set_clearance", owner, GroundPlan.clearance(GroundPlan.placed(outlines, at)))


## The way to the street from the draft's front door, worn into the lawn. Empty takes it away.
func lay_walk(line: PackedVector2Array, at: Transform3D) -> void:
	var there := cover()
	if there == null or line == _walk:
		return
	_walk = line
	if line.is_empty():
		there.call("clear_paths", WALK_OWNER)
		return
	var lines: Array[PackedVector2Array] = [line]
	var ribbons: Array[Dictionary] = [{"points": GroundPlan.placed(lines, at)[0], "half_width": 0.66, "feather": 0.2, "wear": 1.0}]
	there.call("set_paths", WALK_OWNER, ribbons)


func lift(slot: StringName) -> void:
	var owner := StringName("builder:%s" % slot)
	var there := cover()
	if _held.erase(owner) and there != null:
		there.call("clear_clearance", owner)


## The ground as it was before the draft: exactly the same plants.
func close() -> void:
	var there := cover()
	if there != null:
		for owner: StringName in _held:
			there.call("clear_clearance", owner)
		if not _walk.is_empty():
			there.call("clear_paths", WALK_OWNER)
	_held.clear()
	_walk = PackedVector2Array()
	_open = false
	if _lawn != null:
		_lawn.visible = false
