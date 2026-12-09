extends SceneTree
## FX3 windowed probe: mounts the real Main.tscn, switches the real overlays and
## captures the frame plus the world heatmap renderer's state. Read-only on the
## project: every file it writes is under agent-runs/followups/FX3/ (.gdignore).

const OUT_DIR := "res://agent-runs/followups/FX3/"
const CLOSE_SUFFIX := "close_"
const SAMPLE_POINTS := [
	Vector2i(800, 450), Vector2i(600, 500), Vector2i(1000, 350),
	Vector2i(400, 320), Vector2i(1200, 600), Vector2i(760, 800),
]

var _scene: Control = null
var _overlays: Node = null
var _state: Node = null
var _gs: GDScript = null


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_overlays = root.get_node_or_null("OverlayService")
	_state = root.get_node_or_null("GameState")
	_gs = load("res://core/GameState.gd") as GDScript
	if _overlays == null or _state == null or _gs == null:
		print("DRIVER: autoloads missing")
		quit(1)
		return
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		print("DRIVER: Main.tscn failed to load")
		quit(1)
		return
	_scene = packed.instantiate() as Control
	root.add_child(_scene)
	await _frames(70)
	if _opts().has("probe"):
		_probe_roads()
		quit(0)
		return
	if _opts().has("heightprobe"):
		_height_probe()
		quit(0)
		return
	# Optional closer camera: the heatmap's terrain fit and the road tint are only
	# judgeable at a readable distance, not at the 350 m default.
	if _opts().has("closeup"):
		var camera := _find(_scene, "RTSCamera3D")
		if camera != null and camera.has_method("set_view"):
			camera.call("set_view", Vector3(0.0, 0.0, 0.0), 0.0, 52.0, 120.0)
			await _frames(10)
	# An opaque 9 m block on the district: an overlay that ignores scene depth would
	# tint its face, so the capture is the occlusion evidence for the shader's rule.
	if _opts().has("block"):
		var world := _find(_scene, "World")
		var block := MeshInstance3D.new()
		block.name = "FX3Block"
		var box := BoxMesh.new()
		box.size = Vector3(9.0, 9.0, 9.0)
		block.mesh = box
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.85, 0.20, 0.35)
		block.material_override = material
		block.position = Vector3(24.0, 1.0, 6.0)
		world.add_child(block)
		await _frames(5)
	_state.call("set_mode", _gs.Mode.DATA)
	await _frames(25)

	_report("off")
	await _shot("heatmap_off")

	for id in [&"noise", &"land_value", &"traffic"]:
		_overlays.call("toggle_overlay", id)
		await _frames(50)
		_report(String(id))
		await _shot("heatmap_%s" % String(id))

	_overlays.call("set_overlay", &"traffic", false)
	await _frames(20)
	_report("off_after")
	await _shot("heatmap_off_after")
	quit(0)


## How far the road furniture stands above the raw terrain: the height the heatmap
## layer must clear, or a junction slab hides the overlay it is supposed to show.
func _probe_roads() -> void:
	var terrain := root.get_node_or_null("TerrainService")
	var world := _find(_scene, "World")
	var highest := -INF
	var lowest := INF
	var junctions := 0
	for node in _all(world):
		if not (node is MeshInstance3D):
			continue
		var mesh_node := node as MeshInstance3D
		if not String(mesh_node.name).begins_with("junction_"):
			continue
		junctions += 1
		var plan := Vector2(mesh_node.global_position.x, mesh_node.global_position.z)
		var ground := float(terrain.call("get_height_at", plan.x, plan.y))
		var clearance := mesh_node.global_position.y - ground
		highest = maxf(highest, clearance)
		lowest = minf(lowest, clearance)
		print("JUNCTION %s y=%.3f terrain=%.3f clearance=%.3f" % [
			mesh_node.name, mesh_node.global_position.y, ground, clearance,
		])
	# Every road surface vertex, against the terrain under it.
	var road_highest := -INF
	var samples := 0
	var road_root := _find(_scene, "RoadRoot")
	if road_root == null:
		road_root = world
	for node in _all(road_root):
		if not (node is MeshInstance3D):
			continue
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh == null or mesh_node.mesh.get_surface_count() == 0:
			continue
		var arrays := mesh_node.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		var step := maxi(1, int(vertices.size() / 200))
		for index in range(0, vertices.size(), step):
			var vertex := mesh_node.global_transform * vertices[index]
			var ground := float(terrain.call("get_height_at", vertex.x, vertex.z))
			road_highest = maxf(road_highest, vertex.y - ground)
			samples += 1
	print("ROADPROBE junctions=%d clearance=%s..%s surface_vertices=%d max_clearance=%.3f" % [
		junctions,
		"%.3f" % lowest if junctions > 0 else "n/a",
		"%.3f" % highest if junctions > 0 else "n/a",
		samples,
		road_highest,
	])


## The exact gap between the heatmap layer and the highest surface under it, at the
## junction and on each road: the number that decides HEIGHT_OFFSET.
func _height_probe() -> void:
	var terrain := root.get_node_or_null("TerrainService")
	var heat := _find(_scene, "HeatmapOverlay") as MeshInstance3D
	_overlays.call("set_overlay", &"noise", true)
	var arrays: Array = heat.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var probes := [Vector2(0, 0), Vector2(-20, 0), Vector2(20, 0), Vector2(0, 20), Vector2(0, -20), Vector2(-10, -10)]
	for plan in probes:
		var ground := float(terrain.call("get_height_at", plan.x, plan.y))
		var layer_top := -INF
		var nearest := Vector3.ZERO
		for vertex in vertices:
			if absf(vertex.x - plan.x) <= 2.0 and absf(vertex.z - plan.y) <= 2.0:
				if vertex.y > layer_top:
					layer_top = vertex.y
					nearest = vertex
		var highest := -INF
		var highest_node := ""
		for node in _all(_find(_scene, "World")):
			if not (node is MeshInstance3D):
				continue
			var mesh_node := node as MeshInstance3D
			if mesh_node == heat or mesh_node.mesh == null or mesh_node.mesh.get_surface_count() == 0:
				continue
			var surface: PackedVector3Array = mesh_node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var step := maxi(1, int(surface.size() / 400))
			for index in range(0, surface.size(), step):
				var world_vertex := mesh_node.global_transform * surface[index]
				if absf(world_vertex.x - plan.x) > 2.0 or absf(world_vertex.z - plan.y) > 2.0:
					continue
				if world_vertex.y > highest:
					highest = world_vertex.y
					highest_node = String(mesh_node.name)
		print("HEIGHT at %s terrain=%.3f layer=%.3f highest=%.3f (%s) gap=%.3f" % [
			str(plan), ground, layer_top, highest, highest_node, layer_top - highest,
		])


func _all(node: Node) -> Array[Node]:
	var out: Array[Node] = []
	for child in node.get_children():
		out.append(child)
		out.append_array(_all(child))
	return out


func _opts() -> Dictionary:
	var out: Dictionary = {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			out[arg.trim_prefix("--")] = "1"
	return out


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _report(label: String) -> void:
	var heat := _find(_scene, "HeatmapOverlay") as MeshInstance3D
	if heat == null:
		print("HEATMAP %s: node missing" % label)
		return
	var surfaces := 0
	var verts := 0
	var uvs := 0
	if heat.mesh != null and heat.mesh.get_surface_count() > 0:
		surfaces = heat.mesh.get_surface_count()
		var arrays: Array = heat.mesh.surface_get_arrays(0)
		verts = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		uvs = (arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size()
	print("HEATMAP %s active=%s visible=%s surfaces=%d verts=%d uvs=%d cells=%d builds=%d applies=%d build_us=%d texture=%s" % [
		label,
		String(heat.call("get_active_id")),
		str(heat.visible),
		surfaces,
		verts,
		uvs,
		int(heat.call("get_cell_count")),
		int(heat.call("get_build_count")),
		int(heat.call("get_apply_count")),
		int(heat.call("get_last_build_usec")),
		str(heat.call("get_heatmap_texture")),
	])


func _shot(short: String) -> void:
	await _frames(3)
	var texture := root.get_texture()
	if texture == null:
		print("SHOT %s: no root texture" % short)
		return
	var image := texture.get_image()
	if image == null:
		print("SHOT %s: no image" % short)
		return
	var swatches := PackedStringArray()
	for point in SAMPLE_POINTS:
		if point.x < image.get_width() and point.y < image.get_height():
			var colour := image.get_pixel(point.x, point.y)
			swatches.append("(%d,%d)=%d,%d,%d" % [
				point.x, point.y,
				int(round(colour.r * 255.0)), int(round(colour.g * 255.0)), int(round(colour.b * 255.0)),
			])
	var path := OUT_DIR + (CLOSE_SUFFIX if _opts().has("closeup") else "") + short + ".png"
	var error := image.save_png(path)
	print("SHOT %s %dx%d err=%d %s" % [path, image.get_width(), image.get_height(), error, " ".join(swatches)])


func _find(node: Node, wanted: String) -> Node:
	if node.name == wanted:
		return node
	for child in node.get_children():
		var found := _find(child, wanted)
		if found != null:
			return found
	return null
