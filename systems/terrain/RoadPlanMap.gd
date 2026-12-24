extends Node3D
## A depth-tested map on the existing triangles. No second mesh or screen overlay.

const PLAN_SHADER := preload("res://systems/terrain/shaders/road_plan.gdshader")
const LABEL_LIMIT := 14

var surface := ShaderMaterial.new()
var canvas: TerrainCanvas
var concealed: Array[Node3D] = []
var cover: Array[Node3D] = []
var stamp: Array = []
var labels: Array[Label3D] = []


func setup(terrain: TerrainCanvas, plants: Node3D, water: Node3D) -> void:
	canvas = terrain
	cover.append(plants)
	if water != null:
		cover.append(water)
	surface.shader = PLAN_SHADER
	ToolService.road_plan_changed.connect(_sync)
	_sync()


func _sync() -> void:
	var state := ToolService.road_plan_snapshot()
	set_mode(state.get("active", false) and not state.get("inspecting", false), state.get("grade", false))


func set_mode(overhead: bool, grade: bool) -> void:
	surface.set_shader_parameter(&"grade_enabled", grade)
	set_process(overhead)
	visible = overhead
	if overhead == canvas.plan_overhead:
		return
	canvas.set_plan_material(surface if overhead else null)
	stamp.clear()
	if overhead:
		for node in cover:
			if node.visible:
				concealed.append(node)
				node.hide()
		_refresh()
	else:
		for node in concealed:
			node.show()
		concealed.clear()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	var water := canvas.get_water_level()
	surface.set_shader_parameter(&"water_level", water)
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	var size := get_viewport().get_visible_rect().size
	var span := camera.size
	var interval := minor_interval(span)
	surface.set_shader_parameter(&"interval", interval)
	var center := Vector2(camera.global_position.x, camera.global_position.z)
	var key := [canvas.get_revision(), canvas.relief.revision, water, interval, size,
		center.snapped(Vector2.ONE * span * 0.08), roundi(span)]
	if key == stamp:
		return
	stamp = key
	var anchors := crossings(canvas, center, span * Vector2(size.x / maxf(size.y, 1.0), 1.0), interval * 5.0)
	for i in anchors.size():
		if i == labels.size():
			var label := Label3D.new()
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.fixed_size = true
			label.font_size = 26
			label.pixel_size = 0.001
			label.outline_size = 6
			label.modulate = Color("234238")
			label.outline_modulate = Color("e7edd7")
			label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(label)
			labels.append(label)
		labels[i].position = anchors[i] + Vector3.UP * 0.025
		labels[i].text = "%s m" % str(anchors[i].y)
		labels[i].show()
	for i in range(anchors.size(), labels.size()):
		labels[i].hide()


static func minor_interval(span: float) -> float:
	return 0.5 if span < 75.0 else (1.0 if span < 260.0 else 2.0)


## Sparse transects across the view. Bisect the actual drawn surface, including
## refined path cells. The shader draws every crossing even between transects.
static func crossings(terrain: TerrainCanvas, center: Vector2, extent: Vector2, major: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var half := terrain.config.district_size * 0.5
	var water := terrain.get_water_level()
	for axis in 2:
		var along := Vector2.RIGHT if axis == 0 else Vector2.DOWN
		var across := Vector2.DOWN if axis == 0 else Vector2.RIGHT
		for lane in range(-2, 3):
			var origin := center + across * (lane * extent[1 - axis] * 0.18)
			if absf(origin[1 - axis]) > half:
				continue
			var start := maxf(-half, origin[axis] - extent[axis] * 0.46)
			var end := minf(half, origin[axis] + extent[axis] * 0.46)
			if start >= end:
				continue
			var a := across * origin[1 - axis] + along * start
			var low := terrain.get_drawn_height_at(a.x, a.y)
			for step in range(1, 49):
				var b := across * origin[1 - axis] + along * lerpf(start, end, step / 48.0)
				var high := terrain.get_drawn_height_at(b.x, b.y)
				var level := ceilf(minf(low, high) / major) * major
				if level > water and level < maxf(low, high):
					var left := a if low < high else b
					var right := b if low < high else a
					for iteration in 14:
						var p := (left + right) * 0.5
						if terrain.get_drawn_height_at(p.x, p.y) < level:
							left = p
						else:
							right = p
					var spaced := true
					for anchor in result:
						if left.distance_to(Vector2(anchor.x, anchor.z)) < extent.y * 0.16:
							spaced = false
							break
					if spaced:
						result.append(Vector3(left.x, level, left.y))
						if result.size() == LABEL_LIMIT:
							return result
				a = b
				low = high
	return result
