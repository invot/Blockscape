class_name DemolishTool
extends ToolBase
## The Bulldoze tool (skills/11 §9, `&"demolish"`). It never removes anything itself: it
## picks what is under the cursor and asks for it through
## EventBus.action_requested(&"demolish", target). The lane that owns the target answers
## with its own undoable command (RemoveRoadCommand, DemolishBuildingCommand,
## ZoneCommand.erase), so lane I imports no other lane's script.
##
## Pick priority follows skills/11: a building over a road over a lot. Click removes the
## highlighted thing; dragging keeps removing whatever the cursor crosses, one undo step each.

const TOOL_ID := &"demolish"
const DEMOLISH_ACTION := &"demolish"
const ROAD_PICK_RADIUS_M := 40.0
const HIGHLIGHT_COLOR := Color(0.92, 0.22, 0.18, 0.42)
const HIGHLIGHT_LIFT_M := 0.25
const ROAD_HIGHLIGHT_STEP_M := 1.0

## Optional, for tests: (xz: Vector2) -> Object. Defaults to the live services.
var picker: Callable = Callable()

var _overlay: MeshInstance3D = null
var _material: StandardMaterial3D = null
var _hovered: Object = null
var _dragging := false


func _init(p_overlay: MeshInstance3D = null) -> void:
	tool_id = TOOL_ID
	display_name = "Bulldoze"
	icon_name = &"ti-bulldozer"
	_overlay = p_overlay


func activate() -> void:
	_dragging = false
	_set_hovered(null)


func deactivate() -> void:
	_dragging = false
	_set_hovered(null)


func cancel() -> void:
	_dragging = false
	_set_hovered(null)


func is_armed() -> bool:
	return _dragging


func get_hovered() -> Object:
	return _hovered


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	var hit := bool(ground_hit.get("hit", false))
	var target: Object = null
	if hit:
		var point: Vector3 = ground_hit.get("position", Vector3.ZERO)
		target = pick(Vector2(point.x, point.z))
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			_dragging = true
			_set_hovered(target)
			if target != null:
				demolish(target)
				_set_hovered(_repick(ground_hit))
			return true
		_dragging = false
		return true
	if event is InputEventMouseMotion:
		if _dragging and target != null:
			demolish(target)
			target = _repick(ground_hit)
		_set_hovered(target)
		return _dragging
	return false


## The thing a click at `xz` would remove: a building, else a road, else a lot, else null.
func pick(xz: Vector2) -> Object:
	if picker.is_valid():
		return picker.call(xz)
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings != null and buildings.has_method(&"query_at"):
		var building: Object = buildings.call(&"query_at", xz)
		if building != null:
			return building
	var road := _road_at(xz)
	if road != null:
		return road
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method(&"parcel_at"):
		var parcel: Object = parcels.call(&"parcel_at", xz)
		if parcel != null:
			return parcel
	return null


## Ask the owning lane to remove `target`. Returns false for null.
func demolish(target: Object) -> bool:
	if target == null:
		return false
	EventBus.action_requested.emit(DEMOLISH_ACTION, target)
	return true


func _repick(ground_hit: Dictionary) -> Object:
	if not bool(ground_hit.get("hit", false)):
		return null
	var point: Vector3 = ground_hit.get("position", Vector3.ZERO)
	return pick(Vector2(point.x, point.z))


## A road counts as hit only inside its full cross-section, sidewalks included.
func _road_at(xz: Vector2) -> RoadSegment:
	if not RoadService.is_ready():
		return null
	var nearest := RoadService.nearest_segment(xz, ROAD_PICK_RADIUS_M)
	if nearest.is_empty():
		return null
	var segment := RoadService.get_segment(nearest.get("segment_id", &""))
	if segment == null or segment.profile == null:
		return null
	if float(nearest.get("distance", INF)) > segment.profile.get_total_width() * 0.5:
		return null
	return segment


func _set_hovered(target: Object) -> void:
	_hovered = target
	_draw_highlight()


# --- highlight ----------------------------------------------------------------

func _draw_highlight() -> void:
	if _overlay == null or not is_instance_valid(_overlay):
		return
	var mesh := ImmediateMesh.new()
	_overlay.mesh = mesh
	if _hovered == null:
		return
	var triangles := PackedVector3Array()
	if _hovered is BuildingInstance:
		var building := _hovered as BuildingInstance
		triangles = _flat_polygon(building.get_footprint_world(), building.get_base_y())
	elif _hovered is RoadSegment:
		triangles = _road_strip(_hovered as RoadSegment)
	elif _hovered is ZoneParcel:
		triangles = _flat_polygon((_hovered as ZoneParcel).get_polygon(), NAN)
	if triangles.is_empty():
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _ensure_material())
	for vertex in triangles:
		mesh.surface_add_vertex(vertex)
	mesh.surface_end()


## Polygon at a fixed height, or draped on the terrain per vertex when `y` is NAN.
func _flat_polygon(polygon: PackedVector2Array, y: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	if polygon.size() < 3:
		return out
	var indices := Geometry2D.triangulate_polygon(polygon)
	for index in indices:
		var p := polygon[index]
		var height := y if not is_nan(y) else TerrainService.get_height_at(p.x, p.y)
		out.append(Vector3(p.x, height + HIGHLIGHT_LIFT_M, p.y))
	return out


func _road_strip(segment: RoadSegment) -> PackedVector3Array:
	var out := PackedVector3Array()
	var length := segment.get_length()
	if length <= 0.01 or segment.profile == null:
		return out
	var half := segment.profile.get_total_width() * 0.5
	var count := maxi(2, int(ceil(length / ROAD_HIGHLIGHT_STEP_M)) + 1)
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for i in count:
		var distance := length * float(i) / float(count - 1)
		var point := segment.sample_point(distance)
		var side := segment.sample_tangent(distance).cross(Vector3.UP)
		if side.length_squared() <= 0.000001:
			side = Vector3.RIGHT
		side = side.normalized() * half
		var a := point - side
		var b := point + side
		a.y = maxf(point.y, TerrainService.get_height_at(a.x, a.z)) + HIGHLIGHT_LIFT_M
		b.y = maxf(point.y, TerrainService.get_height_at(b.x, b.z)) + HIGHLIGHT_LIFT_M
		left.append(a)
		right.append(b)
	for i in count - 1:
		out.append_array([left[i], right[i], right[i + 1], left[i], right[i + 1], left[i + 1]])
	return out


func _ensure_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.albedo_color = HIGHLIGHT_COLOR
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		# Always readable: the highlight is drawn over the road or building it names.
		_material.no_depth_test = true
		_material.render_priority = 10
	return _material
