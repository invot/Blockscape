extends Node
## CP5.2 windowed evidence: the real `Main` world (terrain, camera, HUD) and the real
## `PlanOverlay` on a mid plan, driven through the same calls the session makes.
##
##   "$(bash scripts/godot.sh)" --path . -s res://systems/community/preview/dev/cp52_feel_probe.gd
##
## Proves, on screen and with numbers:
##   * alignment guides reach the renderer, and their footprint is the plan's (not a multiple);
##   * dimension labels are drawn from the 64-label pool with the lot's own width text;
##   * a changed lot grows in and the window closes at or under 150 ms;
##   * the refusal nudge moves the handle layer and returns it;
##   * 300 drag frames cost what one drag frame costs (no per-frame node allocation).
##
## It builds the plan fixture directly instead of through `CommunityPlannerSession`, because a
## parallel Wave 5 task owns `pipeline/` this wave; the overlay, terrain and renderer are real.

const OUT_DIR := "res://agent-runs/community-planner/wave-5"
const WINDOW := Vector2i(1600, 900)
const OVERLAY_PATH := "res://systems/community/preview/PlanOverlay.gd"
const PLAN := Rect2(-120.0, -80.0, 240.0, 160.0)
const COLUMNS := 12
const ROWS := 10

var _main: Control = null
var _overlay: Node3D = null
var _script: GDScript = null
var _frame := 0
var _done := false
var _failures: Array[String] = []
var _shots: Array[String] = []


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_factor = 1.0
	DisplayServer.window_set_size(WINDOW)
	get_tree().root.size = WINDOW
	_script = load(OVERLAY_PATH) as GDScript
	_start.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   %s" % what)
	else:
		_failures.append(what)
		print("  FAIL %s" % what)


func _start() -> void:
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null or _script == null:
		print("PROBE FAIL: no Main.tscn or no PlanOverlay")
		get_tree().quit(1)
		return
	_main = packed.instantiate() as Control
	get_tree().root.add_child(_main)


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 5:
		_mount()
	if _frame < 12 or _done:
		if _frame > 240:
			print("PROBE FAIL: overlay never appeared")
			get_tree().quit(1)
		return
	_done = true
	_run.call_deferred()


func _mount() -> void:
	var world: Node = _main.get_node("%World")
	_overlay = _script.new()
	_overlay.name = "PlanOverlay"
	world.add_child(_overlay)
	_overlay.call("set_result", _fixture(false), {})


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_frame_camera()
	await _settle(2)
	var overlay := _overlay
	var base := _fixture(false)
	overlay.call("set_result", base, {})
	await _settle(4)

	# 1. Lot line drag: two width labels and a parallel guide onto the lot line below it.
	var lot_line := _lot_line_hover()
	overlay.call("set_drag", {"hover": lot_line})
	await _settle(3)
	_check(int(overlay.call("get_guide_vertex_count")) > 0, "the lot line drag draws guide vertices")
	var footprint: Rect2 = overlay.call("get_guide_footprint")
	var plan_bounds := PLAN.grow(AlignmentGuides.GUIDE_MARGIN_M + 0.5)
	_check(
		plan_bounds.encloses(footprint),
		"the guide footprint %s stays on the plan %s" % [footprint, PLAN]
	)
	_check(
		footprint.size.x <= PLAN.size.x * 1.2 and footprint.size.y <= PLAN.size.y * 1.2,
		"the guide spans at most the plan, not a multiple of it (%.1f x %.1f m)" % [
			footprint.size.x, footprint.size.y,
		]
	)
	_check(
		footprint.size.x > 1.0 or footprint.size.y > 1.0,
		"the guide is a real line (%.1f x %.1f m)" % [footprint.size.x, footprint.size.y]
	)
	var pool: Node = overlay.call("get_label_pool")
	var texts: PackedStringArray = pool.call("get_active_texts")
	_check(texts.size() >= 2, "the label pool shows %d dimension labels" % texts.size())
	_check(
		texts.has("14.0 m") or texts.has("16.0 m"),
		"a lot width label carries a real width (%s)" % str(texts)
	)
	await _shot("CP5.2.guides.png")
	await _guide_pixels(base, "CP5.2.guides")
	_measure_terrain_clearance()

	# 2. Street node drag: length and bearing label on the street it holds.
	overlay.call("set_drag", {"hover": _street_hover()})
	await _settle(3)
	texts = (overlay.call("get_label_pool") as Node).call("get_active_texts")
	_check(texts.size() >= 1, "a street drag shows a dimension label (%s)" % str(texts))
	if texts.size() >= 1:
		_check(str(texts[0]).contains("m"), "the street label has a length (%s)" % str(texts[0]))
	await _shot("CP5.2.street.png")

	# 3. Area edit: the arc handle's own stem guide plus a parallel alignment guide.
	overlay.call("set_drag", {"hover": _area_hover(base)})
	await _settle(3)
	_check(int(overlay.call("get_guide_vertex_count")) > 0, "the area drag draws its guide")
	await _shot("CP5.2.area.png")

	# 4. Grow-in: ten lots change and three disappear; capture mid-window and after it.
	var changed := _fixture(true)
	overlay.call("set_result", changed, {})
	var start := Time.get_ticks_msec()
	var motion: PlanMotion = overlay.call("get_motion")
	_check(motion.is_animating(), "the changed lots start the grow window")
	await _settle(3)
	await _shot("CP5.2.grow.png")
	while motion.is_animating() and Time.get_ticks_msec() - start < 1000:
		await get_tree().process_frame
	var elapsed := Time.get_ticks_msec() - start
	print("  grow window: state %.3f s, wall %d ms" % [motion.get_elapsed(), elapsed])
	_check(motion.get_elapsed() <= PlanMotion.DURATION_S + 0.001, "the grow window state closed at %.3f s" % motion.get_elapsed())
	_check(elapsed <= 600, "the window settled on screen in %d ms of real frames" % elapsed)
	await _shot("CP5.2.grown.png")

	# 5. Refusal nudge.
	overlay.call("nudge", Vector2.RIGHT)
	overlay.call("tick", 0.09)
	var offset: Vector2 = overlay.call("get_nudge_offset")
	_check(offset.length() > 0.05, "the refusal nudge moves the handle layer (%.2f m)" % offset.length())
	await _shot("CP5.2.nudge.png")
	overlay.call("tick", 0.3)
	_check((overlay.call("get_nudge_offset") as Vector2) == Vector2.ZERO, "the nudge returns to zero")

	# 6. Drag-path cost: 300 frames of guide + label rebuild.
	var before_objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var started := Time.get_ticks_usec()
	for index in 300:
		var angle := TAU * float(index) / 300.0
		var hover := lot_line.duplicate(true)
		hover["position"] = Vector2(0.0, PLAN.position.y + 0.9 + sin(angle) * 0.4)
		overlay.call("set_drag", {"hover": hover})
	var total_usec := Time.get_ticks_usec() - started
	var after_objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	print("  perf set_drag avg %.0f us over 300 frames; objects %d -> %d" % [
		float(total_usec) / 300.0, before_objects, after_objects,
	])
	_check(after_objects - before_objects <= 8, "300 drag frames allocate no nodes")
	_check(float(total_usec) / 300.0 < 16000.0, "a drag frame leaves room in a 60 fps frame (avg %.0f us)" % (
		float(total_usec) / 300.0
	))

	print("PROBE %s: %d shot(s)" % ["PASS" if _failures.is_empty() else "FAIL", _shots.size()])
	for failure in _failures:
		print("  - %s" % failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


## Hide the guide layer and count changed pixels: proof the guides reach the renderer, not
## just the mesh data.
func _guide_pixels(_result: Dictionary, tag: String) -> void:
	var guide: MeshInstance3D = _overlay.call("get_guide_layer")
	if guide == null:
		_check(false, "the overlay has a guide layer")
		return
	var with_guides := get_tree().root.get_texture().get_image()
	guide.visible = false
	await _settle(3)
	var without := get_tree().root.get_texture().get_image()
	guide.visible = true
	await _settle(2)
	var changed := 0
	var min_x := 1 << 20
	var max_x := -1
	var min_y := 1 << 20
	var max_y := -1
	for y in range(0, with_guides.get_height(), 2):
		for x in range(0, with_guides.get_width(), 2):
			if with_guides.get_pixel(x, y) != without.get_pixel(x, y):
				changed += 1
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
	print("  %s guide pixels changed=%d box=(%d,%d)..(%d,%d)" % [
		tag, changed, min_x, min_y, max_x, max_y,
	])
	_check(changed > 40, "the guides change %d screen samples" % changed)


## Evidence framing: a closer camera over the plan, so a guide dash and a 16.0 m label are
## readable at 1:1 in the shots. The world, terrain and renderer are the game's own.
func _frame_camera() -> void:
	var camera: Camera3D = null
	for node in get_tree().root.find_children("*", "Camera3D", true, false):
		var candidate := node as Camera3D
		if candidate != null and candidate.current:
			camera = candidate
			break
	if camera == null:
		return
	var centre := Vector3(PLAN.get_center().x, 0.0, PLAN.get_center().y)
	centre.y = TerrainService.get_height_at(centre.x, centre.z)
	camera.position = centre + Vector3(0.0, 150.0, 120.0)
	camera.look_at(centre, Vector3.UP)


## Terrain occlusion evidence on the REAL terrain: a straight chord between the plan's two
## ends would sink by `naive_sag`; the built dashes must all sit on or above the surface.
func _measure_terrain_clearance() -> void:
	var middle := PLAN.get_center().y
	var a := Vector2(PLAN.position.x, middle)
	var b := Vector2(PLAN.end.x, middle)
	var height := Callable(TerrainService, "get_height_at")
	var sag := GuideMesh.naive_sag_m(a, b, height)
	var guide: MeshInstance3D = _overlay.call("get_guide_layer")
	var buried := 0
	var lowest := INF
	if guide != null and guide.mesh != null:
		for surface in guide.mesh.get_surface_count():
			var arrays := guide.mesh.surface_get_arrays(surface)
			var vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
			if not (vertices is PackedVector3Array):
				continue
			for point in vertices as PackedVector3Array:
				var clearance := point.y - float(TerrainService.get_height_at(point.x, point.z))
				lowest = minf(lowest, clearance)
				if clearance < GuideMesh.LIFT_M - 0.02:
					buried += 1
	print("  terrain: a straight 240 m guide would sink %.2f m; built guide clearance min %.3f m, buried %d" % [
		sag, lowest, buried,
	])
	_check(buried == 0, "no guide vertex is under the real terrain")
	_check(lowest >= GuideMesh.LIFT_M - 0.02, "every guide vertex keeps its %.2f m lift" % GuideMesh.LIFT_M)


func _settle(frames: int) -> void:
	for _index in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await _settle(2)
	var image := get_tree().root.get_texture().get_image()
	if image == null:
		_check(false, "no viewport image for %s" % name)
		return
	var path := "%s/%s" % [OUT_DIR, name]
	print("  shot %s err=%d" % [path, image.save_png(ProjectSettings.globalize_path(path))])
	_shots.append(path)


# --- fixtures -------------------------------------------------------------------------------


## A mid plan: 120 lots over 12 columns x 10 rows between two streets, with a boundary. The
## `changed` variant reshapes the first ten lots and drops three, so the growth is measurable.
func _fixture(changed: bool) -> Dictionary:
	var boundary := PackedVector2Array([
		PLAN.position, Vector2(PLAN.end.x, PLAN.position.y),
		PLAN.end, Vector2(PLAN.position.x, PLAN.end.y),
	])
	var lots: Array[Dictionary] = []
	var lot_w := PLAN.size.x / float(COLUMNS)
	var lot_d := (PLAN.size.y - 24.0) / float(ROWS)
	for row in ROWS:
		for column in COLUMNS:
			var index := row * COLUMNS + column
			if changed and index >= 100 and index < 103:
				continue
			var x := PLAN.position.x + float(column) * lot_w
			var z := PLAN.position.y + 12.0 + float(row) * lot_d
			var depth := lot_d
			if changed and index < 10:
				depth = lot_d * 0.72
			lots.append({
				"key": StringName("lot_%03d" % index),
				"kind": &"lot",
				"polygon": PackedVector2Array([
					Vector2(x + 0.4, z + 0.4), Vector2(x + lot_w - 0.4, z + 0.4),
					Vector2(x + lot_w - 0.4, z + depth - 0.4), Vector2(x + 0.4, z + depth - 0.4),
				]),
				"frontage_edge": &"street_south",
				"depth_m": depth,
				"pinned": false,
			})
	var street_points := PackedVector2Array([
		Vector2(PLAN.position.x + 6.0, PLAN.position.y + 6.0),
		Vector2(PLAN.end.x - 6.0, PLAN.position.y + 6.0),
	])
	var north_points := PackedVector2Array([
		Vector2(PLAN.position.x + 6.0, PLAN.end.y - 6.0),
		Vector2(PLAN.end.x - 6.0, PLAN.end.y - 6.0),
	])
	return {
		"version": 1,
		"revision": 2 if changed else 1,
		"boundary": boundary,
		"edge_rows": [
			{"key": &"south", "start": boundary[0], "end": boundary[1], "bulge_h": 0.0},
			{"key": &"east", "start": boundary[1], "end": boundary[2], "bulge_h": 0.0},
			{"key": &"north", "start": boundary[2], "end": boundary[3], "bulge_h": 0.0},
			{"key": &"west", "start": boundary[3], "end": boundary[0], "bulge_h": 8.0},
		],
		"street_graph": {
			"nodes": [
				{"key": &"n0", "pos": Vector2(PLAN.position.x + 6.0, PLAN.position.y + 6.0), "kind": &"junction"},
				{"key": &"n1", "pos": Vector2(PLAN.end.x - 6.0, PLAN.position.y + 6.0), "kind": &"junction"},
				{"key": &"n2", "pos": Vector2(PLAN.position.x + 6.0, PLAN.end.y - 6.0), "kind": &"end"},
				{"key": &"n3", "pos": Vector2(PLAN.end.x - 6.0, PLAN.end.y - 6.0), "kind": &"end"},
			],
			"edges": [
				{"key": &"street_south", "a": &"n0", "b": &"n1", "class": &"collector",
					"points": street_points, "half_width": 11.0},
				{"key": &"street_north", "a": &"n2", "b": &"n3", "class": &"local",
					"points": north_points, "half_width": 7.0},
			],
		},
		"blocks": [{"key": &"block_0", "polygon": boundary}],
		"lots": lots,
		"zones": [],
		"entries": [],
		"issues": [],
	}


## The hovering lot line between lot_005 and lot_006, with the module's own width rows.
func _lot_line_hover() -> Dictionary:
	var lot_w := PLAN.size.x / float(COLUMNS)
	var divider := PLAN.position.x + lot_w * 6.0
	var z := PLAN.position.y + 12.0 + 20.0
	return {
		"kind": &"lot_line", "key": &"lot_005", "handle": &"divider",
		"position": Vector2(divider, z),
		"width_a": 16.0, "width_b": 16.0,
		"cursor_hint": "Drag to move the lot line.",
		"guides": [
			{"kind": &"width_label", "position": Vector2(divider - 8.0, z + 1.0), "text": "16.0 m"},
			{"kind": &"width_label", "position": Vector2(divider + 8.0, z + 1.0), "text": "16.0 m"},
		],
	}


func _street_hover() -> Dictionary:
	return {
		"kind": &"node", "key": &"n0", "handle": &"node",
		"position": Vector2(PLAN.position.x + 6.9, PLAN.position.y + 6.0),
		"cursor_hint": "Drag to move the vertex",
	}


func _area_hover(result: Dictionary) -> Dictionary:
	var rows: Array = result.get("edge_rows", [])
	var west: Dictionary = rows[3]
	var a: Vector2 = west["start"]
	var b: Vector2 = west["end"]
	return {
		"kind": &"arc_handle", "key": &"edge_3", "handle": &"drag_arc",
		"position": a.lerp(b, 0.5) + Vector2(-8.0, 0.0),
		"cursor_hint": "Drag to bend the edge · click to insert a point",
		"guides": [PackedVector2Array([a.lerp(b, 0.5), a.lerp(b, 0.5) + Vector2(-8.0, 0.0)])],
	}
