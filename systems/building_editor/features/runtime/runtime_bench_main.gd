class_name RuntimeBenchMain
extends Node
## BC5.4 — the measured scene behind runtime_bench.gd. Built in a Node so the
## script is compiled at run time, when the project autoloads exist.
##
## One grounded 20-storey tower design with linked storeys, rails and two windows
## per storey, placed 12 times on a ring. Both paths render the same scene with the
## same camera: the existing one-mesh-per-building path, then the baked district.
## The script prints one JSON line and writes two screenshots for the wave report.

const STORIES := 20
const INSTANCES := 64
const RING_RADIUS := 150.0
const WARMUP_FRAMES := 24
const SAMPLE_FRAMES := 180
const LOD_CULL := 200.0
const WINDOW_SIZE := Vector2i(1280, 720)
const SHOT_DIR := "res://agent-runs/building-creator/wave-5"

var _tree: SceneTree = null


func run(tree: SceneTree) -> int:
	_tree = tree
	DisplayServer.window_set_size(WINDOW_SIZE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	tree.root.size = WINDOW_SIZE

	var draft := _tower_draft()
	var assembly := ExteriorAssembly.assemble(draft)
	var blueprint: BuildingBlueprint = assembly.get("blueprint", null)
	if blueprint == null:
		push_error("runtime_bench: the tower fixture did not assemble")
		return 1

	var world := _make_world()
	tree.root.add_child(world)
	await tree.process_frame

	var unbaked := _mount_unbaked(world, blueprint)
	var unbaked_stats: Dictionary = await _measure()
	_screenshot("BC5.4.unbaked.png")
	_dispose(unbaked)
	await tree.process_frame

	# Fair comparison: no distance culling on either side.
	var cache := RuntimeBakeCache.new()
	var bake_options := {"detail_cull": 0.0}
	var baked_asset := cache.get_asset(blueprint, bake_options, assembly)
	var district := RuntimeBakeDistrict.new()
	district.name = "BakedDistrict"
	district.setup(cache, bake_options)
	var entries: Array = []
	for index in INSTANCES:
		var angle := TAU * float(index) / float(INSTANCES)
		entries.append({
			"id": StringName("bld_bc54_bench_%d" % index),
			"blueprint": blueprint,
			"transform": Transform3D(Basis(), Vector3(cos(angle) * RING_RADIUS, 0.0, sin(angle) * RING_RADIUS)),
			"revision": 0,
		})
	district.set_entries(entries)
	var cold_rebuild_ms := float(district.stats().get("rebuild_ms", 0.0))
	# A registry edit calls rebuild() again with a warm cache: measure that too.
	district.rebuild()
	var warm_rebuild_ms := float(district.stats().get("rebuild_ms", 0.0))
	world.add_child(district)
	await tree.process_frame
	var baked_stats: Dictionary = await _measure()
	var district_stats := district.stats()
	_screenshot("BC5.4.baked.png")

	# The same scene with engine LOD on: facade and detail batches stop at
	# LOD_CULL metres, the shell never does. Same geometry, fewer far draws.
	_dispose(district)
	await tree.process_frame
	var lod_cache := RuntimeBakeCache.new()
	var lod_options := {"detail_cull": LOD_CULL}
	var lod_asset := lod_cache.get_asset(blueprint, lod_options, assembly)
	var lod_district := RuntimeBakeDistrict.new()
	lod_district.name = "BakedDistrictLod"
	lod_district.setup(lod_cache, lod_options)
	lod_district.set_entries(entries)
	world.add_child(lod_district)
	await tree.process_frame
	var lod_stats: Dictionary = await _measure()
	var lod_district_stats := lod_district.stats()

	var identity := RuntimeBake.variant_identity(blueprint)
	var reordered := BuildingBlueprint.from_dict(_scrambled(blueprint.to_dict()))
	var report := {
		"engine": Engine.get_version_info().get("string", ""),
		"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method")),
		"cpu": OS.get_processor_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"gpu_api": RenderingServer.get_video_adapter_api_version(),
		"window": "%dx%d" % [WINDOW_SIZE.x, WINDOW_SIZE.y],
		"vsync": "disabled",
		"max_fps": Engine.max_fps,
		"stories": STORIES,
		"instances": INSTANCES,
		"camera": "position (30, 210, 480), target (0, 25, 0), fov 70; every copy in view",
		"warmup_frames": WARMUP_FRAMES,
		"sample_frames": SAMPLE_FRAMES,
		"asset": baked_asset.stats(),
		"district": district_stats,
		"district_rebuild_ms": {"cold": cold_rebuild_ms, "warm": warm_rebuild_ms},
		"lod_asset": lod_asset.stats(),
		"lod_district": lod_district_stats,
		"cache": cache.stats(),
		"unbaked": unbaked_stats,
		"baked": baked_stats,
		"baked_lod": lod_stats,
		"lod_cull_m": LOD_CULL,
		"variant": {
			"template_id": String(identity["template_id"]),
			"variant_id": String(identity["variant_id"]),
			"colorway_id": String(identity["colorway_id"]),
		},
		"reload_probe": {
			"old_signature_equal": reordered != null and reordered.get_signature() == blueprint.get_signature(),
			"canonical_key_equal": reordered != null and RuntimeBake.key_for(reordered) == RuntimeBake.key_for(blueprint),
			"canonical_key": RuntimeBake.key_for(blueprint),
		},
		"fps_target_met_unbaked": float(unbaked_stats.get("fps", 0.0)) >= 60.0,
		"fps_target_met_baked": float(baked_stats.get("fps", 0.0)) >= 60.0,
		"fps_target_met_baked_lod": float(lod_stats.get("fps", 0.0)) >= 60.0,
	}
	print("BC5.4_BENCH " + JSON.stringify(report))
	_dispose(lod_district)
	_dispose(world)
	await tree.process_frame
	return 0


# --- scene -------------------------------------------------------------------


func _make_world() -> Node3D:
	var world := Node3D.new()
	world.name = "BenchWorld"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.42, 0.58, 0.74)
	sky_material.sky_horizon_color = Color(0.74, 0.78, 0.82)
	sky_material.ground_horizon_color = Color(0.6, 0.62, 0.62)
	sky_material.ground_bottom_color = Color(0.32, 0.34, 0.35)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.8
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	world.add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	world.add_child(sun)
	var camera := Camera3D.new()
	camera.name = "BenchCamera"
	camera.fov = 70.0
	camera.far = 1400.0
	world.add_child(camera)
	camera.look_at_from_position(
		Vector3(30.0, 210.0, 480.0), Vector3(0.0, 25.0, 0.0), Vector3.UP
	)
	camera.current = true
	return world


## The existing supported path: one merged ArrayMesh per building, one
## MeshInstance3D per copy — what BuildingRegistry._create_display does today.
func _mount_unbaked(world: Node3D, blueprint: BuildingBlueprint) -> Node3D:
	var holder := Node3D.new()
	holder.name = "UnbakedBuildings"
	var mesh := BuildingShellBuilder.build_mesh(blueprint)
	for index in INSTANCES:
		var angle := TAU * float(index) / float(INSTANCES)
		var node := MeshInstance3D.new()
		node.name = "Unbaked_%d" % index
		node.mesh = mesh
		node.position = Vector3(cos(angle) * RING_RADIUS, 0.0, sin(angle) * RING_RADIUS)
		holder.add_child(node)
	world.add_child(holder)
	return holder


# --- measurement --------------------------------------------------------------


func _measure() -> Dictionary:
	for _frame in WARMUP_FRAMES:
		await _tree.process_frame
	var frame_ms: Array[float] = []
	var draw_calls: Array[int] = []
	var objects: Array[int] = []
	for _frame in SAMPLE_FRAMES:
		var started := Time.get_ticks_usec()
		await _tree.process_frame
		var elapsed := float(Time.get_ticks_usec() - started) / 1000.0
		frame_ms.append(elapsed)
		draw_calls.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		objects.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))
	if frame_ms.is_empty():
		return {"frames": 0, "avg_ms": 0.0, "p95_ms": 0.0, "fps": 0.0, "draw_calls": 0, "objects": 0}
	var total := 0.0
	for value in frame_ms:
		total += value
	frame_ms.sort()
	var average := total / float(frame_ms.size())
	var p95: float = frame_ms[mini(int(float(frame_ms.size()) * 0.95), frame_ms.size() - 1)]
	var draws := 0
	for value in draw_calls:
		draws += value
	var object_count := 0
	for value in objects:
		object_count += value
	return {
		"frames": frame_ms.size(),
		"avg_ms": snappedf(average, 0.001),
		"p95_ms": snappedf(p95, 0.001),
		"fps": snappedf(1000.0 / maxf(average, 0.001), 0.1),
		"draw_calls": int(round(float(draws) / float(draw_calls.size()))),
		"objects": int(round(float(object_count) / float(objects.size()))),
	}


func _screenshot(file_name: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	var image := _tree.root.get_texture().get_image()
	if image == null:
		return
	image.save_png(SHOT_DIR.path_join(file_name))


# --- fixture ------------------------------------------------------------------


func _window_row(index: int, t: float) -> Dictionary:
	return {
		"opening_id": "open_%d_%d" % [index, roundi(t * 100.0)],
		"kind": "window",
		"family": "residential",
		"anchor": {
			"source": "block_main",
			"source_kind": "block",
			"side": 2,
			"t": t,
			"face": "outward",
			"offset_m": 0.0,
			"witness": {"start": [-6.0, 5.0], "end": [6.0, 5.0], "length": 12.0},
		},
		"width": 1.6,
		"height": 1.3,
		"sill": 0.95,
		"depth": 0.09,
		"trim": "trim_flat_90",
		"frame": "frame_timber",
		"glass": "glass_clear",
		"state": "placed",
		"outcome": "kept",
		"reason": "",
		"reason_code": "",
	}


func _rail_row(index: int) -> Dictionary:
	var placement := ExteriorDetails.make_placement(
		&"rail", StringName("story_%02d" % index), &"slab", Vector2(0.0, 5.0)
	)
	if placement == null:
		return {}
	placement.width = 4.0
	return placement.to_dict()


func _tower_draft() -> Dictionary:
	var stories: Array = []
	for index in STORIES:
		var features: Dictionary = {
			"openings": [_window_row(index, 0.3), _window_row(index, 0.7)],
		}
		var rail := _rail_row(index)
		if not rail.is_empty():
			features["details"] = [rail]
		var story := {
			"story_id": "story_%02d" % index,
			"height": 3.0,
			"blocks": [{"block_id": "block_main", "rect": Rect2(-6.0, -5.0, 12.0, 10.0)}],
			"components": [],
			"features": features,
		}
		if index > 0:
			story["stack_id"] = "story_00"
		stories.append(story)
	return {
		"title": "BC5.4 grounded tower",
		"stories": stories,
		"features": {},
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": "bp_bc54_bench_tower",
		},
	}


func _scrambled(value: Variant) -> Variant:
	if value is Dictionary:
		var source: Dictionary = value
		var keys: Array = source.keys()
		keys.sort()
		keys.reverse()
		var out := {}
		for key in keys:
			out[key] = _scrambled(source[key])
		return out
	if value is Array:
		var rows: Array = []
		for row in value as Array:
			rows.append(_scrambled(row))
		return rows
	return value


func _dispose(node: Node) -> void:
	if node == null:
		return
	node.free()
