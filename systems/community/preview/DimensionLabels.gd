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

const POOL_SIZE := 64
const FONT_SIZE := 40
## Metres per font pixel per metre of camera distance: at `FONT_SIZE` 40 this keeps a label
## near 34 screen pixels from 40 m to the 350 m camera limit.
const BASE_PIXEL_SIZE := 0.0012
const MIN_PIXEL_SIZE := 0.006
const MAX_PIXEL_SIZE := 0.35
const LABEL_COLOR := Color(0.96, 0.99, 1.0, 1.0)
const OUTLINE_COLOR := Color(0.03, 0.09, 0.17, 0.92)

var _labels: Array[Label3D] = []
var _active := 0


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
	for _index in POOL_SIZE:
		var label := Label3D.new()
		label.font_size = FONT_SIZE
		label.pixel_size = BASE_PIXEL_SIZE
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = LABEL_COLOR
		label.outline_modulate = OUTLINE_COLOR
		label.outline_size = 10
		label.no_depth_test = false
		label.render_priority = 8
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.visible = false
		label.text = ""
		add_child(label)
		_labels.append(label)
	_active = 0


## `items` is `[{text: String, position: Vector3}]`. Every row past `POOL_SIZE` is dropped,
## never allocated.
func set_items(items: Array) -> void:
	ensure_pool()
	var count := mini(items.size(), POOL_SIZE)
	for index in POOL_SIZE:
		var label := _labels[index]
		if index >= count:
			label.visible = false
			label.text = ""
			continue
		var raw: Variant = items[index]
		if not (raw is Dictionary):
			label.visible = false
			label.text = ""
			continue
		var row: Dictionary = raw
		label.text = str(row.get("text", ""))
		var position: Variant = row.get("position", Vector3.ZERO)
		label.position = position if position is Vector3 else Vector3.ZERO
		label.visible = label.text != ""
	_active = count


## Billboarded and distance-scaled: call once per frame with the world camera.
func update_view(camera: Camera3D) -> void:
	if camera == null:
		return
	for index in POOL_SIZE:
		var label := _labels[index]
		if not label.visible:
			continue
		var distance := camera.global_position.distance_to(label.global_position)
		label.pixel_size = scaled_pixel_size(distance)


static func scaled_pixel_size(distance: float) -> float:
	return clampf(maxf(distance, 0.0) * BASE_PIXEL_SIZE, MIN_PIXEL_SIZE, MAX_PIXEL_SIZE)


func clear() -> void:
	for label in _labels:
		label.visible = false
		label.text = ""
	_active = 0


func get_pool_size() -> int:
	return _labels.size()


func get_active_texts() -> PackedStringArray:
	var out := PackedStringArray()
	for label in _labels:
		if label.visible and label.text != "":
			out.append(label.text)
	return out


func get_active_count() -> int:
	return _active
