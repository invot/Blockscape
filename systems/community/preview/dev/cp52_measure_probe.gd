extends SceneTree
## CP5.2 diagnostic probe (not a gate, not shipped evidence).
##
## Measures every overlay layer's world AABB against the plan geometry it came from, so a
## guide that draws at the wrong footprint shows up as a number instead of a screenshot guess.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://systems/community/preview/dev/cp52_measure_probe.gd
##
## The file is loaded by path: a `-s` script is compiled before the autoload globals exist.

const OVERLAY_PATH := "res://systems/community/preview/PlanOverlay.gd"

var _overlay_script: GDScript = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_overlay_script = load(OVERLAY_PATH) as GDScript
	if _overlay_script == null:
		printerr("MEASURE FAIL: PlanOverlay did not compile")
		quit(1)
		return
	var boundary := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0),
	])
	var lot := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(15.0, 0.0), Vector2(15.0, 30.0), Vector2(0.0, 30.0),
	])
	var result := {
		"boundary": boundary,
		"edge_rows": [
			{"start": Vector2(0.0, 0.0), "end": Vector2(100.0, 0.0), "bulge_h": 0.0},
		],
		"street_graph": {"nodes": [], "edges": []},
		"blocks": [{"key": &"block_0", "polygon": boundary}],
		"lots": [{"key": &"lot_0", "kind": &"lot", "polygon": lot, "pinned": false}],
		"zones": [],
		"entries": [],
		"issues": [],
	}
	var overlay: Node3D = _overlay_script.new()
	root.add_child(overlay)
	overlay.call("set_result", result, {})
	for layer in overlay.call("get_layer_names"):
		var mesh: ArrayMesh = overlay.call("get_layer_mesh", layer)
		var box := AABB()
		var first := true
		if mesh != null:
			for surface in mesh.get_surface_count():
				var arrays := mesh.surface_get_arrays(surface)
				var vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
				if not (vertices is PackedVector3Array):
					continue
				for point in vertices as PackedVector3Array:
					if first:
						box = AABB(point, Vector3.ZERO)
						first = false
					else:
						box = box.expand(point)
		print("MEASURE %-9s min=(%.2f,%.2f) max=(%.2f,%.2f)" % [
			String(layer), box.position.x, box.position.z, box.end.x, box.end.z,
		])
	var count := int(overlay.call("get_label_pool_size")) if overlay.has_method("get_label_pool_size") else -1
	print("MEASURE label_pool=%d" % count)
	print("MEASURE OK")
	overlay.queue_free()
	quit(0)
