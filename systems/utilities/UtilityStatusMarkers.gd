class_name UtilityStatusMarkers
extends MultiMeshInstance3D
## UX1.5 world marker: one small billboard badge above every building whose lot
## lacks power, water or sewage. One MultiMesh holds every badge, rebuilt only on
## a utility network change, a building change or a parcel change — never per
## frame. The node hides itself when the camera is higher than HIDE_ELEVATION so
## the icons do not clutter the zoomed-out view.
##
## Reads buildings and parcels duck-typed through ServiceLocator, like the rest
## of the lane: a missing service means no badges, never an error.

const SERVICE_KEY := &"utilities"
const SHADER_PATH := "res://systems/utilities/utility_marker.gdshader"
## The only Tabler water icon shipped under assets/icons; tinted as a warning badge.
const ICON_PATH := "res://assets/icons/tabler/ti-droplet.svg"
const HIDE_ELEVATION := 250.0
const MARKER_LIFT := 3.5
const MARKER_SIZE := 4.0
const MARKER_COLOR := Color(0.82, 0.29, 0.36, 1.0)

var service: UtilityService = null

var _unserved: Array[StringName] = []
## Parallel to _unserved: the badge transform of each marked building. Kept
## beside the MultiMesh because the headless rendering server discards buffer
## writes, and the tests read the same truth the viewport draws.
var _transforms: Array[Transform3D] = []
var _camera_hidden := false
var _refresh_queued := false


func _ready() -> void:
	_ensure_multimesh()
	if not EventBus.building_placed.is_connected(_on_world_changed):
		EventBus.building_placed.connect(_on_world_changed)
	if not EventBus.building_removed.is_connected(_on_world_changed):
		EventBus.building_removed.connect(_on_world_changed)
	if not EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.connect(_on_parcel_changed)
	refresh_now()


func _exit_tree() -> void:
	if service != null and is_instance_valid(service) and service.network_changed.is_connected(refresh_now):
		service.network_changed.disconnect(refresh_now)
	if EventBus.building_placed.is_connected(_on_world_changed):
		EventBus.building_placed.disconnect(_on_world_changed)
	if EventBus.building_removed.is_connected(_on_world_changed):
		EventBus.building_removed.disconnect(_on_world_changed)
	if EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.disconnect(_on_parcel_changed)


func set_service(value: UtilityService) -> void:
	if service != null and is_instance_valid(service) and service.network_changed.is_connected(refresh_now):
		service.network_changed.disconnect(refresh_now)
	service = value
	if service != null and is_instance_valid(service) and not service.network_changed.is_connected(refresh_now):
		service.network_changed.connect(refresh_now)
	refresh_now()


## Building ids that currently show a badge, in registry order.
func get_marked_ids() -> Array[StringName]:
	return _unserved.duplicate()


## Badge transforms, parallel to get_marked_ids().
func get_marker_transforms() -> Array[Transform3D]:
	return _transforms.duplicate()


func get_marker_count() -> int:
	if multimesh == null:
		return 0
	return multimesh.visible_instance_count


## Rebuild the badge set from live building and utility state. Cheap enough to call
## on every network change: one pass over buildings, no scene nodes per badge.
func refresh_now() -> void:
	_ensure_multimesh()
	_unserved.clear()
	_transforms.clear()
	var transforms: Array[Transform3D] = []
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if service != null and is_instance_valid(service) and buildings != null and buildings.has_method("get_all"):
		var raw: Variant = buildings.call("get_all")
		if raw is Array:
			for item in (raw as Array):
				if not (item is Object) or not is_instance_valid(item):
					continue
				var building := item as Object
				# One badge per property: the service belongs to the lot, so the main
				# building speaks for its garage and shed (CR-094).
				if BuildingLotPolicy.is_accessory(building):
					continue
				var parcel_id := UtilityService.resolve_building_parcel_id(building)
				var status: Variant = service.get_parcel_status(parcel_id)
				if not (status is Dictionary):
					continue
				if not _lacks_service(status as Dictionary):
					continue
				var raw_id: Variant = building.get("id")
				_unserved.append(StringName(str(raw_id)) if raw_id != null else &"")
				transforms.append(Transform3D(Basis.IDENTITY, _marker_position(building)))
	_transforms = transforms.duplicate()
	_apply_transforms(transforms)


func _process(_delta: float) -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	var elevation := 0.0
	if camera != null:
		# The district camera exposes its zoom elevation; a plain camera falls back
		# to its eye height.
		if camera.has_method("get_elevation"):
			elevation = float(camera.call("get_elevation"))
		else:
			elevation = camera.global_position.y
	var hide := camera != null and elevation > HIDE_ELEVATION
	if hide != _camera_hidden:
		_camera_hidden = hide
		_apply_visibility()


func _apply_transforms(transforms: Array[Transform3D]) -> void:
	var count := transforms.size()
	if count > multimesh.instance_count:
		multimesh.instance_count = count
	multimesh.visible_instance_count = count
	for index in count:
		multimesh.set_instance_transform(index, transforms[index])
	_apply_visibility()


func _apply_visibility() -> void:
	visible = not _camera_hidden and multimesh.visible_instance_count > 0


func _lacks_service(status: Dictionary) -> bool:
	for raw_service in ["power", "water", "sewage"]:
		if not bool(status.get(StringName(raw_service), false)):
			return true
	return false


func _marker_position(building: Object) -> Vector3:
	var origin := Vector3.ZERO
	var raw_transform: Variant = building.get("transform")
	if raw_transform is Transform3D:
		origin = (raw_transform as Transform3D).origin
	var height := 0.0
	var raw_blueprint: Variant = building.get("blueprint")
	if raw_blueprint is Object and is_instance_valid(raw_blueprint) and (raw_blueprint as Object).has_method("total_height"):
		height = float((raw_blueprint as Object).call("total_height"))
	return origin + Vector3(0.0, height + MARKER_LIFT, 0.0)


func _on_world_changed(_id: StringName) -> void:
	_refresh_soon()


func _on_parcel_changed(_parcel_id: StringName) -> void:
	_refresh_soon()


## Now, and once more when the change has settled: an undo announces the building before its
## lot is linked again, and a badge can only be decided with both.
func _refresh_soon() -> void:
	refresh_now()
	if not _refresh_queued:
		_refresh_queued = true
		_refresh_settled.call_deferred()


func _refresh_settled() -> void:
	_refresh_queued = false
	refresh_now()


func _ensure_multimesh() -> void:
	if multimesh != null:
		return
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	var quad := QuadMesh.new()
	quad.size = Vector2(MARKER_SIZE, MARKER_SIZE)
	quad.material = _make_material()
	multimesh.mesh = quad
	multimesh.instance_count = 0
	multimesh.visible_instance_count = 0


func _make_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	if ResourceLoader.exists(SHADER_PATH):
		var shader := load(SHADER_PATH) as Shader
		if shader != null:
			material.shader = shader
	if ResourceLoader.exists(ICON_PATH):
		var icon := load(ICON_PATH) as Texture2D
		if icon != null:
			material.set_shader_parameter("icon_texture", icon)
	material.set_shader_parameter("tint", MARKER_COLOR)
	return material
