class_name DimensionLabels
extends Node3D
## CP5.2 - the pooled dimension labels (DESIGN.md §2.6).
##
## Exactly `POOL_SIZE` `Label3D` nodes are created once and reused for the whole session; a
## drag with 300 labels in it can never push the node count past 64. The pool is billboarded
## and its `pixel_size` grows with the camera distance, so a label reads the same on screen at
## 30 m and at 300 m without the HUD scaling anything.
##
## `PlanOverlay` owns one of these and feeds it `AlignmentGuides.dimension_items()`.
##
## HUD v2 (HV1.5, PROPOSAL §4 item 4): every label sits on a pearl backing pill, stays
## inside the viewport (clamped, never cut off), and labels never overlap: `update_view()`
## resolves them in screen space every frame in priority order (the item rows' order,
## which starts with the dragged/hovered item, and `dragged: true` first of all) and hides
## the lower-priority label instead of stacking it.

const POOL_SIZE := 64
const FONT_SIZE := 40
## Metres per font pixel per metre of camera distance: at `FONT_SIZE` 40 this keeps a label
## near 15 screen pixels from 40 m to the 350 m camera limit.
const BASE_PIXEL_SIZE := 0.00055
const MIN_PIXEL_SIZE := 0.006
const MAX_PIXEL_SIZE := 0.35
## Ink on pearl (skills/07 TEXT_900 on PEARL_50), with a faint pearl outline.
const LABEL_COLOR := Color(0.059, 0.161, 0.278, 1.0)
const OUTLINE_COLOR := Color(0.973, 0.980, 0.992, 0.9)
const PILL_SHADER := preload("res://systems/community/preview/label_pill.gdshader")
## Pill padding around the text, as a fraction of the label's height.
const PILL_PAD := 0.35
## Screen-space margin a clamped label keeps from the viewport edge, in pixels.
const SCREEN_MARGIN := 6.0

var _labels: Array[Label3D] = []
var _pills: Array[MeshInstance3D] = []
var _active := 0
## Item order per pool slot: lower draws first and wins a collision.
var _priority: Array[int] = []
## World anchor per slot before any clamp, so a clamp never drifts frame to frame.
var _anchors: Array[Vector3] = []
## Screen rects of the labels shown after the last resolution (tests, debug).
var _resolved: Array[Rect2] = []


func _ready() -> void:
	ensure_pool()


## Idempotent, and callable before the node is in the tree (`PlanOverlay` builds itself in a
## test that never adds it to a scene).
func ensure_pool() -> void:
	if _labels.size() == POOL_SIZE:
		return
	for label in _labels:
		if is_instance_valid(label):
			label.queue_free()
	_labels.clear()
	_pills.clear()
	_priority.clear()
	_anchors.clear()
	for _index in POOL_SIZE:
		var label := Label3D.new()
		label.font_size = FONT_SIZE
		label.pixel_size = BASE_PIXEL_SIZE
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = LABEL_COLOR
		label.outline_modulate = OUTLINE_COLOR
		label.outline_size = 4
		label.no_depth_test = true
		label.render_priority = 8
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.visible = false
		label.text = ""
		add_child(label)
		_labels.append(label)
		var pill := MeshInstance3D.new()
		pill.name = "Pill"
		var quad := QuadMesh.new()
		quad.size = Vector2(1.0, 0.4)
		pill.mesh = quad
		var material := ShaderMaterial.new()
		material.shader = PILL_SHADER
		material.render_priority = 7
		pill.material_override = material
		pill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pill.visible = false
		label.add_child(pill)
		_pills.append(pill)
		_priority.append(0)
		_anchors.append(Vector3.ZERO)
	_active = 0


## `items` is `[{text: String, position: Vector3}]`. Every row past `POOL_SIZE` is dropped,
## never allocated.
func set_items(items: Array) -> void:
	ensure_pool()
	var count := mini(items.size(), POOL_SIZE)
	for index in POOL_SIZE:
		var label := _labels[index]
		if index >= count:
			_hide(index)
			continue
		var raw: Variant = items[index]
		if not (raw is Dictionary):
			_hide(index)
			continue
		var row: Dictionary = raw
		label.text = str(row.get("text", ""))
		var position: Variant = row.get("position", Vector3.ZERO)
		label.position = position if position is Vector3 else Vector3.ZERO
		_anchors[index] = label.position
		_priority[index] = -1 if bool(row.get("dragged", false)) else index
		label.visible = label.text != ""
		_fit_pill(index)
	_active = count


## Billboarded and distance-scaled, then clamped into the viewport and de-overlapped in
## screen space: call once per frame with the world camera.
func update_view(camera: Camera3D) -> void:
	if camera == null or not camera.is_inside_tree() or not is_inside_tree():
		return
	var viewport := camera.get_viewport()
	var screen := viewport.get_visible_rect().size if viewport != null else Vector2.ZERO
	var order: Array[int] = []
	for index in POOL_SIZE:
		var label := _labels[index]
		if label.text == "":
			continue
		# Re-anchor before measuring, so last frame's clamp is not compounded.
		label.position = _anchors[index]
		label.visible = true
		var distance := camera.global_position.distance_to(label.global_position)
		label.pixel_size = scaled_pixel_size(distance)
		_fit_pill(index)
		order.append(index)
	order.sort_custom(func(a: int, b: int) -> bool: return _priority[a] < _priority[b])
	_resolved.clear()
	if screen.x <= 0.0 or screen.y <= 0.0:
		return
	for index in order:
		var label := _labels[index]
		# Behind the camera the label is not drawn anyway; it keeps its slot and is
		# left out of the screen-space resolution.
		if camera.is_position_behind(label.global_position):
			continue
		var rect := _screen_rect(camera, label)
		var clamped := clamp_rect(rect, screen, SCREEN_MARGIN)
		if clamped.position != rect.position:
			var depth := (label.global_position - camera.global_position).dot(-camera.global_transform.basis.z)
			if depth > 0.0:
				label.global_position = camera.project_position(clamped.get_center(), depth)
		if overlaps_any(clamped, _resolved):
			_conceal(index)
			continue
		_resolved.append(clamped)


## Shift `rect` so it lies inside `screen` with `margin`; a rect larger than the screen
## keeps its top-left corner on the margin.
static func clamp_rect(rect: Rect2, screen: Vector2, margin: float) -> Rect2:
	var out := rect
	var max_x := screen.x - margin - rect.size.x
	var max_y := screen.y - margin - rect.size.y
	out.position.x = clampf(rect.position.x, margin, maxf(margin, max_x))
	out.position.y = clampf(rect.position.y, margin, maxf(margin, max_y))
	return out


static func overlaps_any(rect: Rect2, others: Array[Rect2]) -> bool:
	for other in others:
		if rect.intersects(other):
			return true
	return false


## The label's text extent in its local units. The Label3D mesh is built a frame late
## (and not at all headless), so the font metrics are the floor: digits run about 0.55
## of the font height wide.
static func text_extent(label: Label3D) -> Vector2:
	var height := float(label.font_size) * label.pixel_size
	var estimate := Vector2(float(label.text.length()) * height * 0.55, height)
	var aabb := label.get_aabb()
	return Vector2(maxf(aabb.size.x, estimate.x), maxf(aabb.size.y, estimate.y))


## The label's on-screen rect, from its projected centre and its world extent.
func _screen_rect(camera: Camera3D, label: Label3D) -> Rect2:
	var centre := camera.unproject_position(label.global_position)
	var extent := text_extent(label)
	var up := camera.global_transform.basis.y
	var right := camera.global_transform.basis.x
	var pad := extent.y * PILL_PAD
	var top := camera.unproject_position(label.global_position + up * (extent.y * 0.5 + pad))
	var side := camera.unproject_position(label.global_position + right * (extent.x * 0.5 + pad))
	var half := Vector2(absf(side.x - centre.x), absf(top.y - centre.y))
	return Rect2(centre - half, half * 2.0)


## Size the slot's pill to the label's text extent (the label's own local units).
func _fit_pill(index: int) -> void:
	var label := _labels[index]
	var pill := _pills[index]
	if label.text == "" or not label.visible:
		pill.visible = false
		return
	var extent := text_extent(label)
	var pad := extent.y * PILL_PAD
	var size := Vector2(extent.x + pad * 2.0, extent.y + pad)
	if size.x <= 0.0 or size.y <= 0.0:
		pill.visible = false
		return
	(pill.mesh as QuadMesh).size = size
	(pill.material_override as ShaderMaterial).set_shader_parameter("aspect", size.x / size.y)
	pill.position = Vector3(0.0, 0.0, -0.01)
	pill.visible = true


func _hide(index: int) -> void:
	_labels[index].visible = false
	_labels[index].text = ""
	_pills[index].visible = false


## Hidden for this frame only: the text stays, so the next frame can show it again.
func _conceal(index: int) -> void:
	_labels[index].visible = false
	_pills[index].visible = false


func get_resolved_rects() -> Array[Rect2]:
	return _resolved.duplicate()


func get_pill(index: int) -> MeshInstance3D:
	ensure_pool()
	return _pills[index] if index >= 0 and index < _pills.size() else null


static func scaled_pixel_size(distance: float) -> float:
	return clampf(maxf(distance, 0.0) * BASE_PIXEL_SIZE, MIN_PIXEL_SIZE, MAX_PIXEL_SIZE)


func clear() -> void:
	for index in _labels.size():
		_hide(index)
	_active = 0


func get_pool_size() -> int:
	return _labels.size()


func get_active_texts() -> PackedStringArray:
	var out := PackedStringArray()
	for label in _labels:
		if label.visible and label.text != "":
			out.append(label.text)
	return out


## Every text the pool holds, shown or concealed this frame by the de-overlap pass.
func get_held_texts() -> PackedStringArray:
	var out := PackedStringArray()
	for label in _labels:
		if label.text != "":
			out.append(label.text)
	return out


func get_active_count() -> int:
	return _active
