extends SceneTree
## CP2.2 windowed evidence probe (not a gate).
##
## Builds a small world (ground, one existing road strip, sun), evaluates a fixture plan,
## and draws it with `PlanOverlay` - the same layer meshes the game uses. Captures the plan
## from straight above and from a 30 degree camera so a human can check that the blueprint
## reads over terrain and roads and does not z-fight.
##
##   "$(bash scripts/godot.sh)" --path . -s res://systems/community/preview/dev/planner_overlay_probe.gd
##
## Writes PNGs to agent-runs/community-planner/wave-2/evidence/. Frees everything it creates.

const OUT_DIR := "res://agent-runs/community-planner/wave-2/evidence"
const PLAN_ORIGIN := Vector3(75, 0, 100)
## A `-s` script is compiled before the autoload globals exist, so this file must not name
## `PlanOverlay` (it references `TerrainService`). Load it once a frame is running, exactly
## as `ui/community/dev/planner_hud_probe.gd` does.
const OVERLAY_PATH := "res://systems/community/preview/PlanOverlay.gd"
## CP2.1's session is loaded by path for the same reason; it is optional, so the probe
## still produces evidence if that task is mid-write.
const SESSION_PATH := "res://systems/community/CommunityPlannerSession.gd"

var _overlay_script: GDScript = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_overlay_script = load(OVERLAY_PATH) as GDScript
	if _overlay_script == null:
		printerr("PROBE FAIL: %s did not compile" % OVERLAY_PATH)
		quit(1)
		return
	_add_watchdog()
	print("PROBE start")
	await process_frame
	print("PROBE first frame")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var world := Node3D.new()
	world.name = "ProbeWorld"
	root.add_child(world)
	_add_environment(world)
	_add_ground(world)
	_add_existing_road(world)

	print("PROBE world built")
	var overlay: Node3D = _overlay_script.new()
	overlay.name = "PlanOverlay"
	world.add_child(overlay)
	var plan := _fixture_plan()
	var result := _evaluate_through_session(plan)
	if result.is_empty():
		print("PROBE session unavailable; evaluating the fixture directly")
		result = PlanEvaluator.evaluate(_fixture_snapshot())
	print("PROBE evaluated")
	overlay.set_result(result, {"selection": {"key": _first_lot_key(result)}})
	print("PROBE overlay built")
	var counts: Dictionary = result.get("counts", {})
	print("PROBE plan: lots=%d blocks=%d street_m=%.1f quote_cents=%d issues=%d" % [
		int(counts.get("lots", 0)), int(counts.get("blocks", 0)),
		float(counts.get("street_m", 0.0)),
		int((result.get("quote", {}) as Dictionary).get("total_cents", 0)),
		(result.get("issues", []) as Array).size(),
	])

	var camera := Camera3D.new()
	camera.name = "ProbeCamera"
	camera.fov = 45.0
	world.add_child(camera)
	camera.current = true

	# 1. straight down, orthographic: the blueprint layer by layer
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 210.0
	camera.position = PLAN_ORIGIN + Vector3(0.0, 260.0, 0.0)
	camera.look_at(PLAN_ORIGIN, Vector3(0.0, 0.0, -1.0))
	await _capture("cp22_overlay_top.png")

	# 2. 30 degrees: the same plan seen the way a player usually sees it
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.position = PLAN_ORIGIN + Vector3(0.0, 150.0 * sin(deg_to_rad(30.0)), 150.0 * cos(deg_to_rad(30.0)))
	camera.look_at(PLAN_ORIGIN, Vector3.UP)
	await _capture("cp22_overlay_30deg.png")

	print("PROBE OK")
	world.queue_free()
	quit(0)


## Any failure inside `_run` stops the coroutine before `quit()`, which would leave a
## window rendering forever. The timer keeps a bad run bounded and visible.
func _add_watchdog() -> void:
	var watchdog := Timer.new()
	watchdog.wait_time = 40.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		printerr("PROBE TIMEOUT")
		quit(2)
	)
	root.add_child(watchdog)
	watchdog.start()


func _capture(file_name: String) -> void:
	print("PROBE capture ", file_name)
	for _frame in 8:
		await process_frame
	var image := root.get_viewport().get_texture().get_image()
	print("PROBE image %dx%d" % [image.get_width(), image.get_height()])
	var path := OUT_DIR.path_join(file_name)
	var error := image.save_png(ProjectSettings.globalize_path(path))
	print("PROBE shot %s %dx%d err=%d" % [path, image.get_width(), image.get_height(), error])


func _add_environment(parent: Node3D) -> void:
	var holder := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.68, 0.82)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.76, 0.81, 0.90)
	environment.ambient_light_energy = 0.9
	holder.environment = environment
	parent.add_child(holder)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 1.1
	parent.add_child(sun)


func _add_ground(parent: Node3D) -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(420, 420)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.47, 0.38)
	ground.material_override = material
	ground.position = PLAN_ORIGIN - Vector3(0.0, 0.0, 0.0)
	parent.add_child(ground)


## A dark strip at y = 0.002, where a real road mesh sits: the overlay is lifted 0.08 m, so
## this is the z-fighting check the prompt asks for.
func _add_existing_road(parent: Node3D) -> void:
	var road := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(150, 12)
	road.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.17, 0.18, 0.20)
	road.material_override = material
	road.position = Vector3(75.0, 0.002, 100.0)
	parent.add_child(road)


## The prompt's windowed check: load the fixture through the session's `load_plan`, then
## evaluate through its pipeline. Returns {} when CP2.1 is not usable, so the probe falls
## back to the direct evaluator instead of failing the evidence run.
func _evaluate_through_session(plan: CommunityPlan) -> Dictionary:
	var script := load(SESSION_PATH) as GDScript
	if script == null:
		return {}
	var session: RefCounted = script.new()
	session.call("setup")
	if not bool(session.call("load_plan", plan.to_snapshot())):
		print("PROBE session refused the fixture: %s" % str(session.call("get_last_refusal")))
		session.call("teardown")
		return {}
	# The pipeline is created on activation, not in setup() (CP2.1).
	session.call("set_active", true)
	var snapshot: Dictionary = session.call("build_preview_snapshot")
	print("PROBE session snapshot: revision=%d profile_table=%s terrain_grid=%s world=%s" % [
		int(snapshot.get("revision", 0)), snapshot.has("profile_table"),
		snapshot.has("terrain_grid"), snapshot.has("world"),
	])
	var result: Variant = session.call("evaluate_preview_now")
	session.call("teardown")
	if result is Dictionary:
		return result as Dictionary
	return {}


func _fixture_plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"plan_probe"
	plan.name = "CP2.2 probe"
	var edges := [
		_edge(Vector2(0, 25), Vector2(150, 25)),
		_edge(Vector2(150, 25), Vector2(150, 175), 6.0),
		_edge(Vector2(150, 175), Vector2(0, 175)),
		_edge(Vector2(0, 175), Vector2(0, 25)),
	]
	plan.edges.assign(edges)
	var south := EntryNode.new()
	south.id = &"entry_south"
	south.edge_index = 0
	south.t_along_edge = 0.28
	south.mode = EntryNode.Mode.ROAD
	var north := EntryNode.new()
	north.id = &"entry_north"
	north.edge_index = 2
	north.t_along_edge = 0.72
	north.mode = EntryNode.Mode.ROAD
	var bike := EntryNode.new()
	bike.id = &"entry_bike"
	bike.edge_index = 3
	bike.t_along_edge = 0.5
	bike.mode = EntryNode.Mode.BIKE
	plan.entries.assign([south, north, bike])
	plan.params = PlanParams.from_dict({
		"lot_width_m": 15.2, "rear_alleys": true, "greenway": true,
	})
	var park := CustomZonePlan.new()
	park.key = &"zone_park"
	park.category = CustomZonePlan.Category.PARK
	park.edges.assign([
		_edge(Vector2(95, 95), Vector2(130, 95)),
		_edge(Vector2(130, 95), Vector2(130, 130)),
		_edge(Vector2(130, 130), Vector2(95, 130)),
		_edge(Vector2(95, 130), Vector2(95, 95)),
	])
	park.params = CustomZonePlan.default_params(CustomZonePlan.Category.PARK)
	plan.zones.assign([park])
	return plan


func _fixture_snapshot() -> Dictionary:
	var snapshot := _fixture_plan().to_snapshot()
	snapshot["revision"] = 1
	return snapshot


func _edge(start: Vector2, end: Vector2, bulge := 0.0) -> CommunityEdge:
	var edge := CommunityEdge.new()
	edge.start = start
	edge.end = end
	edge.bulge_h = bulge
	return edge


func _first_lot_key(result: Dictionary) -> StringName:
	for raw in (result.get("lots", []) as Array):
		return StringName(str((raw as Dictionary).get("key", &"")))
	return &""
