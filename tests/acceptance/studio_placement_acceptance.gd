extends Node
## Windowed P1.4 acceptance: studio -> Save to Library -> Save & Place ->
## three shells on a sculpted slope -> undo the third.
##
## One command, NOT headless:
##   bash tests/acceptance/studio_placement_acceptance.sh
##
## The headless suite must not run this: it needs a rendering window and the live
## Main scene. scripts/test.sh only scans tests/test_*.gd at the tests root, and
## this file lives in tests/acceptance/. scripts/check.sh still parse-checks it.
##
## The run makes 43 checks, writes three screenshots under shots/, and cleans up
## its user://blueprints/acceptance_studio.tres copy before it quits.

const MAIN_SCENE := "res://scenes/Main.tscn"
const ACCEPTANCE_ID := &"acceptance_studio"
const ACCEPTANCE_NAME := "Acceptance Studio"
const LIBRARY_FILE := "acceptance_studio.tres"
const SHOT_DIR := "res://shots"
const SAVE_TO_LIBRARY := "Save to Library"
const SAVE_AND_PLACE := "Save & Place"

## Three clear 10 x 8 m sites across the deterministic slope below. They are far
## enough apart that the 1.5-pixel grading halo cannot touch a neighbour.
const SITES: Array[Vector2] = [
	Vector2(-60.0, 0.0),
	Vector2(-20.0, 0.0),
	Vector2(20.0, 0.0),
]
const TERRAIN_BASE := 3.0
const SLOPE_X := 0.035
const SLOPE_Y := 0.012
const CURVE := 0.001
const START_BALANCE := 100_000_000
const PAD_UNLEVEL_MIN := 0.02
const PAD_LEVEL_TOLERANCE := 0.01
const RESTORE_TOLERANCE := 0.0001

var _checks := 0
var _failures: Array[String] = []
var _main: Main = null
var _studio: BuildingStudio = null
var _source: BuildingBlueprint = null
var _saved: BuildingBlueprint = null
var _document: BuildingBlueprint = null


func _ready() -> void:
	_run()


func _run() -> void:
	var windowed := DisplayServer.get_name() != "headless"
	_check(windowed, "the acceptance runs in a window, not headless")
	if not windowed:
		_finish()
		return

	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	BlueprintLibrary.delete_user(ACCEPTANCE_ID)
	await get_tree().process_frame

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		_check(false, "the Main scene loads")
		_finish()
		return
	var main := packed.instantiate() as Main
	if main == null:
		_check(false, "the Main scene loads")
		_finish()
		return
	_main = main
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await get_tree().process_frame
	await get_tree().process_frame
	_check(get_tree().current_scene == main, "Main is the live scene")

	var canvas := TerrainService.get_canvas()
	_check(canvas != null, "the live terrain canvas is registered")

	var lane: BuildingRoot = null
	for node in get_tree().root.find_children("*", "BuildingRoot", true, false):
		var candidate := node as BuildingRoot
		if candidate != null and candidate.registry != null:
			lane = candidate
			break
	_check(lane != null and lane.registry != null, "the building lane and registry are live")
	if canvas == null or lane == null:
		_finish()
		return

	# --- studio -> save -----------------------------------------------------
	var hud := main.get_node_or_null("%HUD") as CanvasLayer
	var speed_before := GameClock.get_speed_index()
	_source = StockBlueprints.default_blueprint()
	_source.id = ACCEPTANCE_ID
	_source.name = ACCEPTANCE_NAME
	_studio = lane.open_studio(_source) as BuildingStudio
	var studio := _studio
	_check(studio != null and studio.is_open(), "the studio opens")
	if studio == null:
		_finish()
		return
	_document = studio.get_blueprint()
	_check(_document != null and _document != _source, "the studio edits its own duplicate")
	_check(_document != null and _document.floors.size() == 2, "the shell has two storeys")
	_check(_document != null and _document.roof_type == BuildingBlueprint.RoofType.GABLE, "the shell has a gable roof")
	_check(
		_document != null and studio.get_cost_text() == EconomyManager.format_cents(_document.calculate_base_cost()),
		"the studio counter shows the live price"
	)
	_check(GameClock.get_speed_index() == 0, "the clock pauses while the studio is open")
	_check(hud != null and not hud.visible, "the district HUD is hidden in the studio")
	if _document == null:
		_finish()
		return
	await _capture("acceptance_studio.png")

	var save_button := _find_button(studio, SAVE_TO_LIBRARY)
	if save_button != null:
		save_button.pressed.emit()
		await get_tree().process_frame
	_check(
		save_button != null and FileAccess.file_exists(BlueprintLibrary.USER_DIR.path_join(LIBRARY_FILE)),
		"Save to Library writes the .tres"
	)
	_saved = BlueprintLibrary.load_blueprint(ACCEPTANCE_ID)
	_check(_saved != null, "the saved shell loads from the library")
	_check(_saved != null and _saved.floors.size() == 2, "the saved shell keeps both storeys")
	_check(_saved != null and _saved.roof_type == BuildingBlueprint.RoofType.GABLE, "the saved shell keeps the gable roof")
	_check(
		_saved != null and _saved.calculate_base_cost() == _document.calculate_base_cost(),
		"the saved shell prices the same"
	)
	_check(studio.is_open(), "the library save keeps the studio open")

	# --- Save & Place hands off --------------------------------------------
	var place_button := _find_button(studio, SAVE_AND_PLACE)
	if place_button != null:
		place_button.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
	_check(not studio.is_open(), "Save & Place closes the studio")
	_check(GameClock.get_speed_index() == speed_before, "the clock speed is restored")
	_check(hud != null and hud.visible, "the district HUD is visible again")
	var tool := lane.place_tool
	_check(tool != null and ToolService.get_active_tool() == tool, "the place tool is active")
	if tool == null:
		_finish()
		return
	_check(tool.blueprint != null and tool.blueprint.id == ACCEPTANCE_ID, "the place tool carries the saved shell")
	_check(tool.blueprint != null and tool.blueprint.floors.size() == 2, "the handoff keeps both storeys")
	_check(tool.blueprint != null and tool.blueprint.roof_type == BuildingBlueprint.RoofType.GABLE, "the handoff keeps the gable roof")

	# --- sculpt the live terrain -------------------------------------------
	await _sculpt_slope(canvas)
	await get_tree().process_frame
	var heights: Array[float] = []
	for site in SITES:
		heights.append(TerrainService.get_height_at(site.x, site.y))
	_check(
		absf(heights[0] - heights[1]) > 0.01
			and absf(heights[1] - heights[2]) > 0.01
			and absf(heights[0] - heights[2]) > 0.01,
		"the three sites sit on a slope"
	)
	# --- three placements ---------------------------------------------------
	EconomyManager.set_balance_cents(START_BALANCE)
	var balance_before := EconomyManager.get_balance_cents()
	var quotes: Array[Dictionary] = []
	var heightmap_before_third := PackedFloat32Array()
	for index in SITES.size():
		if index == 2:
			# The first two pads are leveled; this is the exact heightmap that
			# the third command must leave unchanged after its undo.
			heightmap_before_third = _canvas_heightmap(canvas)
		var quote := _press(tool, SITES[index])
		quotes.append(quote)
		var cost: Dictionary = quote.get("cost", {})
		_check(
			_pad_span(quote) > PAD_UNLEVEL_MIN,
			"placement %d starts on an unlevel pad" % (index + 1)
		)
		_release(tool, SITES[index])
		_check(bool(quote.get("valid", false)), "placement %d is valid" % (index + 1))
		_check(_pad_is_level(quote), "placement %d levels its pad" % (index + 1))
		_check(int(cost.get("grading_cents", 0)) > 0, "placement %d quotes earthworks" % (index + 1))

	var grades: Array[int] = []
	var sum := 0
	for quote in quotes:
		var cost: Dictionary = quote.get("cost", {})
		grades.append(int(cost.get("grading_cents", 0)))
		sum += int(cost.get("total_cents", 0))
	_check(grades[0] != grades[1] and grades[1] != grades[2] and grades[0] != grades[2], "the three grading surcharges differ")
	_check(lane.registry.get_count() == 3, "the registry holds three shells")
	var balance_after := EconomyManager.get_balance_cents()
	_check(balance_before - balance_after == sum, "the treasury is charged exactly the three quotes")
	ToolService.deactivate()
	await _capture("acceptance_places.png")

	var placed := lane.registry.get_all()
	if placed.size() != 3:
		_finish()
		return
	var first_id := placed[0].id
	var second_id := placed[1].id
	var third_id := placed[2].id
	var third_total := int((quotes[2].get("cost", {}) as Dictionary).get("total_cents", 0))

	# --- undo the third -----------------------------------------------------
	var undone := CommandStack.undo()
	_check(
		undone
			and lane.registry.get_count() == 2
			and not lane.registry.has(third_id)
			and lane.registry.has(first_id)
			and lane.registry.has(second_id),
		"undo removes only the third shell"
	)
	var balance_undone := EconomyManager.get_balance_cents()
	_check(balance_undone == balance_after + third_total, "undo refunds the third charge exactly")
	var heightmap_after_undo := _canvas_heightmap(canvas)
	_check(
		_heightmaps_match(heightmap_before_third, heightmap_after_undo, RESTORE_TOLERANCE),
		"undo restores the full heightmap"
	)
	await _capture("acceptance_undo.png")

	_finish()


func _pointer_hit(site: Vector2) -> Dictionary:
	var height := TerrainService.get_height_at(site.x, site.y)
	return {
		"hit": true,
		"position": Vector3(site.x, height, site.y),
		"normal": Vector3.UP,
	}


## Refresh the ghost and return the quote; commit stays a separate release so the
## test can sample the pad before grading touches it.
func _press(tool: PlaceBuildingTool, site: Vector2) -> Dictionary:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(800.0, 450.0)
	tool.handle_pointer(press, _pointer_hit(site))
	return (tool.placement as Dictionary).duplicate(true)


func _release(tool: PlaceBuildingTool, site: Vector2) -> void:
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(800.0, 450.0)
	tool.handle_pointer(release, _pointer_hit(site))


## The full billed grading lattice from the placement quote: every point
## apply_grading() levels to target_y. A 5 x 5 inset would miss a pad broken
## between its sample points.
func _pad_heights(quote: Dictionary) -> PackedFloat32Array:
	var heights := PackedFloat32Array()
	var site: Dictionary = quote.get("site", {})
	var columns := int(site.get("columns", 0))
	var rows := int(site.get("rows", 0))
	var bounds: Rect2 = site.get("bounds", Rect2())
	if columns < 1 or rows < 1 or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return heights
	var step := SitePrepCalculator.grading_step(bounds)
	heights.resize(columns * rows)
	for row in rows:
		for column in columns:
			var point := bounds.position + Vector2(
				(float(column) + 0.5) * step,
				(float(row) + 0.5) * step
			)
			heights[row * columns + column] = TerrainService.get_height_at(point.x, point.y)
	return heights


func _pad_span(quote: Dictionary) -> float:
	var heights := _pad_heights(quote)
	if heights.size() < 9:
		return 0.0
	var minimum := INF
	var maximum := -INF
	for height in heights:
		minimum = minf(minimum, height)
		maximum = maxf(maximum, height)
	return maximum - minimum


func _pad_is_level(quote: Dictionary) -> bool:
	var heights := _pad_heights(quote)
	if heights.size() < 9:
		return false
	var target := float(quote.get("target_y", 0.0))
	for height in heights:
		if absf(height - target) > PAD_LEVEL_TOLERANCE:
			return false
	return true


## The exact stored heightmap, not an interpolation sample. apply_grading() and
## undo_grading() edit a pixel rect, so the full canvas is the honest oracle.
func _canvas_heightmap(canvas: TerrainCanvas) -> PackedFloat32Array:
	var resolution := canvas.get_resolution()
	return canvas.get_height_region(Rect2i(0, 0, resolution, resolution))


func _heightmaps_match(before: PackedFloat32Array, after: PackedFloat32Array, tolerance: float) -> bool:
	if before.size() != after.size() or before.is_empty():
		return false
	for index in before.size():
		if absf(before[index] - after[index]) > tolerance:
			return false
	return true


func _sculpt_slope(canvas: TerrainCanvas) -> void:
	var resolution := canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(resolution * resolution)
	for row in resolution:
		for column in resolution:
			var point := canvas.pixel_to_world(float(column), float(row))
			values[row * resolution + column] = (
				TERRAIN_BASE
				+ SLOPE_X * point.x
				+ SLOPE_Y * point.y
				+ CURVE * (point.x * point.x + point.y * point.y)
			)
	canvas.set_height_region(Rect2i(0, 0, resolution, resolution), values)
	canvas.flush_all()
	await get_tree().process_frame


func _capture(file_name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	if image == null:
		printerr("screenshot: the viewport has no image for ", file_name)
		return
	var path := SHOT_DIR.path_join(file_name)
	if image.save_png(path) != OK:
		printerr("screenshot: could not write ", path)


func _find_button(parent: Node, text: String) -> Button:
	for node in parent.find_children("*", "Button", true, false):
		var button := node as Button
		if button != null and button.text == text:
			return button
	return null


func _check(condition: bool, what: String) -> void:
	_checks += 1
	if condition:
		print("PASS %02d  %s" % [_checks, what])
		return
	print("FAIL %02d  %s" % [_checks, what])
	_failures.append(what)


func _finish() -> void:
	if is_instance_valid(_studio) and _studio.is_open():
		_studio.close()
	ToolService.deactivate()
	BlueprintLibrary.delete_user(ACCEPTANCE_ID)
	_source = null
	_saved = null
	_document = null
	if is_instance_valid(_main):
		if get_tree().current_scene == _main:
			get_tree().current_scene = null
		_main.queue_free()
	_studio = null
	_main = null
	# queue_free() is deferred; let the tree process it before quitting so the
	# acceptance does not leave the Main scene or its resources in ObjectDB.
	await get_tree().process_frame
	print("studio acceptance: %d checks, %d failures" % [_checks, _failures.size()])
	if not _failures.is_empty():
		for failure in _failures:
			printerr("FAIL  ", failure)
		get_tree().quit(1)
		return
	print("studio acceptance: screenshots in shots/acceptance_studio.png, acceptance_places.png, acceptance_undo.png")
	get_tree().quit(0)
