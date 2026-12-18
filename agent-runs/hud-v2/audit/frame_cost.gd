extends SceneTree
## HV1.5 frame-cost probe (paperwork measurement, not a gate).
##
## Measures the preview work the HUD does on every frame of a plan, on the same fixture and the
## same window size on two trees, so the "before" and "after" numbers are comparable:
##   * `DimensionLabels.set_items()` + `DimensionLabels.update_view(camera)` (the labels), and
##   * `OverlayLayers.build()` (the lot plates and ticks).
##
##   "$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
##       -s res://agent-runs/hud-v2/audit/frame_cost.gd
##
## Prints `HV15COST` lines with the average, median and p95 microseconds per frame.
## The script only uses calls that exist at e0f17e5 and at HEAD, so the same file runs on both.

const LABELS_PATH := "res://systems/community/preview/DimensionLabels.gd"
const LAYERS_PATH := "res://systems/community/preview/OverlayLayers.gd"
const FRAMES := 300
const WARMUP := 30
const WINDOW := Vector2i(1600, 900)
const COLUMNS := 20
const ROWS := 20
const LABELS := 60

var _labels: Node3D = null
var _camera: Camera3D = null
var _items: Array = []
var _result: Dictionary = {}
var _flat := Callable()
var _labels_us: Array[int] = []
var _overlay_us: Array[int] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var labels_script := load(LABELS_PATH) as GDScript
	var layers := load(LAYERS_PATH) as GDScript
	if labels_script == null or layers == null:
		printerr("HV15COST FAIL: a preview script did not load")
		quit(1)
		return
	root.size = WINDOW
	_flat = func(_x: float, _z: float) -> float: return 0.0
	var world := Node3D.new()
	root.add_child(world)
	_camera = Camera3D.new()
	world.add_child(_camera)
	_camera.global_position = Vector3(100.0, 150.0, 200.0)
	_camera.look_at(Vector3(100.0, 0.0, 100.0))
	_camera.current = true
	_labels = labels_script.new() as Node3D
	world.add_child(_labels)
	_build_fixture()
	_labels.call("set_items", _items)
	_labels.call("update_view", _camera)

	for _index in WARMUP:
		_step(layers)
	for _index in FRAMES:
		var t0 := Time.get_ticks_usec()
		_labels.call("set_items", _items)
		var t1 := Time.get_ticks_usec()
		_labels.call("update_view", _camera)
		var t2 := Time.get_ticks_usec()
		layers.call("build", _result, {}, _flat)
		var t3 := Time.get_ticks_usec()
		_labels_us.append((t1 - t0) + (t2 - t1))
		_overlay_us.append(t3 - t2)

	var labels := _stats(_labels_us)
	var overlay := _stats(_overlay_us)
	print("HV15COST window=%dx%d frames=%d labels=%d lots=%d" % [
		WINDOW.x, WINDOW.y, FRAMES, _items.size(), (_result["lots"] as Array).size(),
	])
	print("HV15COST labels  avg_us=%.1f median_us=%.1f p95_us=%.1f" % labels)
	print("HV15COST overlay avg_us=%.1f median_us=%.1f p95_us=%.1f" % overlay)
	print("HV15COST total   avg_us=%.1f median_us=%.1f p95_us=%.1f" % [
		labels[0] + overlay[0], labels[1] + overlay[1], labels[2] + overlay[2],
	])
	print("HV15COST OK")
	quit(0)


func _step(layers: GDScript) -> void:
	_labels.call("set_items", _items)
	_labels.call("update_view", _camera)
	layers.call("build", _result, {}, _flat)


## A 20 x 20 lot grid on one plan, 60 dimension labels, one frontage edge per row.
func _build_fixture() -> void:
	var lots: Array = []
	var edges: Array = []
	var items: Array = []
	for row in ROWS:
		var z := float(row) * 15.0
		edges.append({
			"key": StringName("e_%d" % row),
			"points": PackedVector2Array([Vector2(-4.0, z - 2.0), Vector2(204.0, z - 2.0)]),
		})
		for col in COLUMNS:
			var x := float(col) * 10.0
			lots.append({
				"key": StringName("block_0/lot_%d_%d" % [row, col]),
				"kind": &"lot",
				"zone": col % 5,
				"polygon": PackedVector2Array([
					Vector2(x, z), Vector2(x + 8.0, z), Vector2(x + 8.0, z + 12.0), Vector2(x, z + 12.0),
				]),
				"frontage_edge": StringName("e_%d" % row),
				"depth_m": 12.0,
				"garage": &"front",
			})
			if items.size() < LABELS:
				items.append({
					"text": "%.1f m" % (8.0 + float(col) * 0.1),
					"position": Vector3(x + 4.0, 0.2, z + 6.0),
				})
	_items = items
	_result = {"lots": lots, "street_graph": {"edges": edges}}


## [avg, median, p95] in microseconds.
func _stats(samples: Array[int]) -> Array[float]:
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0
	for value in sorted:
		total += value
	var count := sorted.size()
	return [
		float(total) / float(count),
		float(sorted[count / 2]),
		float(sorted[mini(int(float(count) * 0.95), count - 1)]),
	]
