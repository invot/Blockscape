class_name PlaceBuildingTool
extends ToolBase
## The authoring tool. Pointer motion runs BuildingPlacer, a click commits one
## PlaceBuildingCommand, dragging rotates, R / comma / period step the angle.
## Everything the options bar needs comes from get_option_specs(); the UI types
## nothing (contract §6, ADR-014).

const TOOL_ID := &"place_building"
const ICON := &"ti-building"
const ROTATION_STEP_DEG := 45.0
const FINE_STEP_DEG := 15.0
const DRAG_THRESHOLD_PX := 6.0
const DRAG_DEGREES_PER_PIXEL := 0.4

var blueprint: BuildingBlueprint = null
var placer: BuildingPlacer = null
var registry: BuildingRegistry = null
var world: Node3D = null
var rotation_rad := 0.0
var placement: Dictionary = {}
var ghost: BuildingGhost = null
## Set while this tool is moving an existing building (the inspector's Relocate
## action). The placer then ignores that instance's own footprint, and commit()
## runs RelocateBuildingCommand instead of placing a second copy.
var relocating_id: StringName = &""

var _snap_enabled := true
var _replace_existing := false
var _pressed := false
var _dragging := false
var _press_x := 0.0
var _last_hit: Dictionary = {}


func _init(
	p_blueprint: BuildingBlueprint = null,
	p_registry: BuildingRegistry = null,
	p_world: Node3D = null
) -> void:
	tool_id = TOOL_ID
	display_name = "Place Building"
	icon_name = ICON
	blueprint = p_blueprint if p_blueprint != null else StockBlueprints.default_blueprint()
	registry = p_registry if p_registry != null else ServiceLocator.get_service(&"buildings")
	world = p_world
	placer = BuildingPlacer.new(registry)


func activate() -> void:
	if world == null or not is_instance_valid(world):
		return
	if ghost == null or not is_instance_valid(ghost):
		ghost = BuildingGhost.new()
		ghost.name = "PlaceBuildingGhost"
		ghost.setup(world, blueprint, registry)


func deactivate() -> void:
	cancel()
	relocating_id = &""
	if ghost != null and is_instance_valid(ghost):
		ghost.queue_free()
	ghost = null


## Arm the tool for one move instead of a new placement: the same shell and the
## instance's current rotation, with nothing destroyed until commit(). Called by
## BuildingRoot before ToolService.activate_tool().
func begin_relocate(instance: BuildingInstance) -> bool:
	if instance == null or instance.blueprint == null:
		return false
	blueprint = instance.blueprint
	rotation_rad = instance.transform.basis.get_euler().y
	relocating_id = instance.id
	placement = {}
	_pressed = false
	_dragging = false
	if ghost != null and is_instance_valid(ghost):
		ghost.set_blueprint(blueprint)
		ghost.clear()
	return true


func is_relocating() -> bool:
	return relocating_id != &""


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	var hit := _resolve_hit(event, ground_hit)
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			_pressed = true
			_dragging = false
			_press_x = button.position.x
			_refresh(hit)
			return true
		if _pressed:
			_pressed = false
			var was_dragging := _dragging
			_dragging = false
			_refresh(hit)
			if not was_dragging:
				commit()
			return true
		return false
	if event is InputEventMouseMotion:
		if _pressed:
			var motion := event as InputEventMouseMotion
			if absf(motion.position.x - _press_x) >= DRAG_THRESHOLD_PX:
				_dragging = true
			if _dragging:
				rotation_rad = wrapf(
					rotation_rad + deg_to_rad(motion.relative.x * DRAG_DEGREES_PER_PIXEL),
					-PI,
					PI
				)
		_refresh(hit)
		return not placement.is_empty()
	return false


## Step 1 of the placement pipeline: the caller may hand in a ground hit (P2.1);
## without one, project the pointer through the world camera and raycast the
## terrain here, so the tool is drivable on its own.
func _resolve_hit(event: InputEvent, ground_hit: Dictionary) -> Dictionary:
	if ground_hit.has("hit"):
		return ground_hit
	if not (event is InputEventMouse):
		return {"hit": false}
	var refs := WorldRefs.current
	if refs == null or refs.world_viewport == null or not is_instance_valid(refs.world_viewport):
		return {"hit": false}
	var camera := refs.world_viewport.get_camera_3d()
	if camera == null:
		return {"hit": false}
	var mouse := event as InputEventMouse
	return TerrainService.raycast_ground(
		camera.project_ray_origin(mouse.position),
		camera.project_ray_normal(mouse.position)
	)


func get_option_specs() -> Array[ToolOption]:
	var snap := ToolOption.new()
	snap.id = &"snap_mode"
	snap.label = "Snap"
	snap.kind = ToolOption.Kind.SELECT
	snap.options = PackedStringArray(["Snap to grid", "Freeform"])
	snap.value = "Snap to grid" if _snap_enabled else "Freeform"

	var rotation := ToolOption.new()
	rotation.id = &"rotation"
	rotation.label = "Rotation"
	rotation.kind = ToolOption.Kind.SLIDER
	rotation.min_value = -180.0
	rotation.max_value = 180.0
	rotation.step = 15.0
	rotation.unit = "°"
	rotation.value = rad_to_deg(rotation_rad)

	var replace := ToolOption.new()
	replace.id = &"replace_existing"
	replace.label = "Replace existing"
	replace.kind = ToolOption.Kind.TOGGLE
	replace.value = _replace_existing

	return [snap, rotation, replace]


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"snap_mode":
			_snap_enabled = str(value) == "Snap to grid"
		&"rotation":
			rotation_rad = deg_to_rad(clampf(float(value), -180.0, 180.0))
		&"replace_existing":
			_replace_existing = bool(value)
		_:
			return
	if not _last_hit.is_empty():
		_refresh(_last_hit)


func get_cost_preview() -> Dictionary:
	var cost: Dictionary = placement.get("cost", {}) if not placement.is_empty() else {}
	var base := int(cost.get("base_cents", blueprint.calculate_base_cost() if blueprint != null else 0))
	var grading := int(cost.get("grading_cents", 0))
	var demolition := int(cost.get("demolition_cents", 0))
	var items: Array[Dictionary] = []
	# A move keeps the shell it already owns: the destination is all that costs.
	if relocating_id != &"":
		base = 0
	else:
		items.append({"label": "Shell", "cents": base})
	if grading != 0:
		items.append({"label": "Site grading", "cents": grading})
	if demolition != 0:
		items.append({"label": "Demolition", "cents": demolition})
	return {"items": items, "total_cents": base + grading + demolition}


func commit() -> bool:
	if placement.is_empty() or not bool(placement.get("valid", false)):
		EventBus.toast.emit(1, str(placement.get("reason", "Cannot place this building here.")))
		return false
	if blueprint == null or registry == null:
		return false
	if relocating_id != &"":
		return _commit_relocate()

	var instance := BuildingInstance.new()
	instance.id = Ids.next(&"bld")
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	var xform: Transform3D = placement.get("transform", Transform3D.IDENTITY)
	instance.transform = xform
	instance.variation_seed = _seed_for(xform.origin)

	var command := PlaceBuildingCommand.new(registry, instance, placement)
	return CommandStack.commit(command)


func cancel() -> void:
	placement = {}
	_pressed = false
	_dragging = false
	if ghost != null and is_instance_valid(ghost):
		ghost.clear()


## One move per arming: the command is pushed, then the tool leaves. A tool left
## armed with the same blueprint would place a duplicate on the next click.
func _commit_relocate() -> bool:
	var instance := registry.get_instance(relocating_id)
	if instance == null:
		EventBus.toast.emit(1, "That building is no longer there.")
		_finish_relocate()
		return false
	var command := RelocateBuildingCommand.new(registry, instance, placement)
	if not CommandStack.commit(command):
		return false
	_finish_relocate()
	return true


func _finish_relocate() -> void:
	relocating_id = &""
	placement = {}
	ToolService.deactivate()


func is_armed() -> bool:
	return _dragging


func _handle_key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo:
		return false
	match event.physical_keycode:
		KEY_R:
			rotation_rad = GridManager.snap_angle(rotation_rad + deg_to_rad(ROTATION_STEP_DEG))
		KEY_COMMA:
			rotation_rad = wrapf(rotation_rad - deg_to_rad(FINE_STEP_DEG), -PI, PI)
		KEY_PERIOD:
			rotation_rad = wrapf(rotation_rad + deg_to_rad(FINE_STEP_DEG), -PI, PI)
		KEY_ENTER, KEY_KP_ENTER:
			return commit()
		_:
			return false
	if not _last_hit.is_empty():
		_refresh(_last_hit)
	return true


func _refresh(ground_hit: Dictionary) -> void:
	_last_hit = ground_hit
	if blueprint == null or not bool(ground_hit.get("hit", false)):
		placement = {}
		if ghost != null and is_instance_valid(ghost):
			ghost.clear()
		return
	var position: Vector3 = ground_hit.get("position", Vector3.ZERO)
	placement = placer.compute(
		blueprint,
		Vector2(position.x, position.z),
		rotation_rad,
		_snap_enabled,
		_replace_existing,
		relocating_id
	)
	if ghost != null and is_instance_valid(ghost):
		ghost.update(placement)


func _seed_for(origin: Vector3) -> int:
	return absi(int(origin.x * 1000.0)) * 31 + absi(int(origin.z * 1000.0)) * 17
