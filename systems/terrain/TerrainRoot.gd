class_name TerrainRoot
extends Node3D
## The terrain lane's scene root (contract §10). Main installs it under World when
## systems/terrain/TerrainRoot.tscn exists; this node builds the canvas, the water
## plane and the sculpt tool, then registers the facade.
##
## The lane's own node is parented to the empty %TerrainCanvas placeholder Main.tscn
## already exposes through WorldRefs, so no other lane's file is edited.
##
## Until P2.1's InteractionController exists, a small fallback bridge feeds the
## sculpt tool from raw pointer input (Build mode only). The moment a service is
## registered under &"interaction" the bridge stands down and P2.1 owns input.

const FALLBACK_MAX_DISTANCE := 4000.0

@export var config: TerrainConfig
@export var build_water := true
@export var enable_fallback_input := true

var canvas: TerrainCanvas
var water: WaterPlane
var tool: TerrainTool


func _ready() -> void:
	_hide_placeholder_ground()

	canvas = TerrainCanvas.new()
	canvas.name = "TerrainSurface"
	var initial := config.validated() if config != null else TerrainConfig.new()
	initial.district_size = GridManager.district_size
	if initial.district_size > 400:
		initial.resolution = 1025
		initial.mesh_grid = 512
		initial.chunk_count = 16
	if GridManager.lot_size == Vector2.ZERO:
		canvas.configure(initial, false)
		canvas.generate_landscape()
	else:
		canvas.configure(initial, true)
	_canvas_holder().add_child(canvas)
	TerrainService.register_canvas(canvas)
	var plants := LandscapePlants.new()
	plants.name = "LandscapePlants"
	canvas.add_child(plants)

	if build_water:
		water = WaterPlane.new()
		water.name = "WaterPlane"
		water.water_level = canvas.get_water_level()
		_canvas_holder().add_child(water)

	var map := preload("res://systems/terrain/RoadPlanMap.gd").new()
	add_child(map)
	map.setup(canvas, plants, water)

	tool = TerrainTool.new()
	tool.name = "TerrainBrushTool"
	tool.set_canvas(canvas)
	tool.planted.connect(plants.sow)
	add_child(tool)

	add_child(GroundEvents.new())
	add_child(GroundPuffs.new())

	# Deferred: the interaction lane is installed after this one in the same frame,
	# and the brush must not sit armed in a game that has a real toolbar (it made
	# the first left-drag sculpt the ground instead of moving the map).
	_activate_fallback_tool.call_deferred()


func _activate_fallback_tool() -> void:
	if not is_inside_tree() or tool == null:
		return
	if ServiceLocator.get_service(&"interaction") == null:
		ToolService.activate_tool(tool)


func _exit_tree() -> void:
	if canvas != null:
		TerrainService.unregister_canvas(canvas)


## Main.tscn's P0.2 placeholder is a flat 400 m plane at y = 0; the real terrain is
## coplanar with it and the two z-fight. Hide it, never edit the owning scene.
func _hide_placeholder_ground() -> void:
	var world := get_parent()
	if world == null:
		return
	var ground := world.get_node_or_null("Ground")
	if ground is MeshInstance3D:
		(ground as MeshInstance3D).visible = false


func _canvas_holder() -> Node3D:
	var refs := WorldRefs.current
	if refs != null and is_instance_valid(refs) and refs.terrain_canvas != null and is_instance_valid(refs.terrain_canvas):
		return refs.terrain_canvas
	return self


# --- fallback input (removed by P2.1) --------------------------------------


func _unhandled_input(event: InputEvent) -> void:
	if not enable_fallback_input or canvas == null or tool == null:
		return
	if ServiceLocator.get_service(&"interaction") != null:
		return
	if not GameState.is_authoring_mode(GameState.mode):
		return
	if ToolService.get_active_tool() != tool:
		return

	if event.is_action_pressed("ui_cancel"):
		if tool.is_armed():
			ToolService.cancel()
			_consume()
		return

	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		tool.handle_pointer(event, _ground_hit(button.position))
		_consume()
		return

	if event is InputEventMouseMotion and tool.is_armed():
		var motion := event as InputEventMouseMotion
		tool.handle_pointer(event, _ground_hit(motion.position))


func _ground_hit(screen_position: Vector2) -> Dictionary:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	if camera == null:
		return {"hit": false, "position": Vector3.ZERO, "normal": Vector3.UP}
	return TerrainService.raycast_ground(
		camera.project_ray_origin(screen_position),
		camera.project_ray_normal(screen_position),
		FALLBACK_MAX_DISTANCE
	)


func _consume() -> void:
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()
