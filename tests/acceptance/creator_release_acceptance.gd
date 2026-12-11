extends Node
## Windowed BC7.1 release acceptance: the four DESIGN.md release scenarios on the
## integrated tree, started the way a player starts the game.
##
## One command, NOT headless:
##   bash tests/acceptance/creator_release_acceptance.sh [WIDTHxHEIGHT]
##
## The run opens the real title screen, presses Sandbox, and plays in the district
## Main builds from it (community rule on, edge avenue, live lane roots):
##
##   1. First build   HUD Build > Studio tile, an L from two mouse-drawn blocks, a
##                    standalone wall, half wall and fence, a window, a mouse resize,
##                    a roof and a finish with undo/redo, Save to Library, reload,
##                    Save & Place on a sloped community lot.
##   2. Complex build a 20-storey stepped mixed-use tower: a 4.5 m lobby, linked
##                    middle floors, a detached top layer, a curved storefront, a
##                    split-level podium with stairs, a balcony and a skybridge,
##                    parking and loading. Isolation, visibility and mouse picking at
##                    the ground, middle and top story; city vs Studio bounds; the
##                    district save/load.
##   3. Live lots     an occupied sloped lot: block resize and a lot line in one
##                    quote with the treasury and city untouched; an override; one
##                    apply, one undo, one redo (ledger, parcel, identity, lock,
##                    grading); a cancelled second edit; an obstructed line, a line
##                    outside the community, a stale quote and an unaffordable apply.
##   4. Templates     shared and custom opening variants and two colorways, reopened
##                    and switched from Templates; an exact manual variant/colorway;
##                    pool and design through save/load; identical-seed strict
##                    growth twice from one save, respecting manual locks.
##
## Every check prints PASS/FAIL. Screenshots and the metric lines go to
## shots/bc71_release/. The exit code is non-zero on any failed check. User-library
## files this run writes are deleted before it quits.

const TITLE_SCENE := "res://scenes/TitleScreen.tscn"
const SHOT_DIR := "res://shots/bc71_release"
const PLANE_Y := 0.0
const START_BALANCE := 2_000_000_000

const STORE_TEMPLATE := &"tmpl_corner_storefront"
const STORE_VARIANT := &"var_store_render"
const TERRACE_TEMPLATE := &"tmpl_terrace_porch"

## Terrain: a plane tilted along x and z, gentle enough that every lot is buildable.
const TERRAIN_BASE := 3.0
const SLOPE_X := 0.02
const SLOPE_Z := 0.008

## District layout in plan metres (x, z). The street runs along z = 0.
const STREET_FROM := Vector3(-170.0, 0.0, 0.0)
const STREET_TO := Vector3(170.0, 0.0, 0.0)
const COMMUNITY := Rect2(-180.0, -120.0, 360.0, 240.0)
const LOT_FIRST := Rect2(-160.0, 12.0, 34.0, 34.0)
const LOT_TOWER := Rect2(-115.0, 12.0, 64.0, 64.0)
const LOT_LIVE := Rect2(-30.0, 12.0, 40.0, 40.0)
const LOT_NEIGHBOUR := Rect2(10.0, 12.0, 30.0, 40.0)
const LOT_MANUAL := Rect2(60.0, 12.0, 34.0, 34.0)
const LOT_GROW_A := Rect2(-160.0, -56.0, 40.0, 40.0)
const LOT_GROW_B := Rect2(-110.0, -56.0, 40.0, 40.0)
const LOT_LOCKED := Rect2(-60.0, -56.0, 40.0, 40.0)

var _checks := 0
var _failures: Array[String] = []
var _main: Node = null
var _lane: BuildingRoot = null
var _parcels: ParcelManager = null
var _canvas: TerrainCanvas = null
var _studio: BuildingStudio = null
var _session: BuildingStudio.StudioSession = null
var _view_input: StudioViewInput = null
var _camera: StudioCamera = null
var _host: Control = null
var _written_ids: Array[StringName] = []
var _template_ids: Array[StringName] = []


func _ready() -> void:
	_run()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("release acceptance: needs a window")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	await _frames(1)
	if not await _boot_from_title():
		await _finish()
		return
	_prepare_district()
	await _frames(4)
	await _scenario_first_build()
	await _close_studio()
	await _scenario_complex_build()
	await _close_studio()
	await _scenario_live_lots()
	await _close_studio()
	await _scenario_templates_and_growth()
	await _close_studio()
	await _finish()


# --- 0. title screen -> Sandbox ----------------------------------------------


func _boot_from_title() -> bool:
	print("== boot: title screen -> Sandbox")
	var packed := load(TITLE_SCENE) as PackedScene
	_check(packed != null, "the title screen loads")
	if packed == null:
		return false
	var title := packed.instantiate()
	get_tree().root.add_child(title)
	# The driver stays a plain child of root: the scene change frees the title only.
	get_tree().current_scene = title
	await _frames(6)
	var sandbox: Button = title.call("get_button", &"sandbox") as Button
	_check(sandbox != null and sandbox.visible, "the title screen shows a Sandbox button")
	if sandbox == null:
		return false
	sandbox.pressed.emit()
	for _attempt in 120:
		await _frames(1)
		var current := get_tree().current_scene
		if current != null and current != title and current is Main:
			break
	_main = get_tree().current_scene
	_check(_main is Main, "Sandbox starts the district scene")
	if not (_main is Main):
		return false
	await _frames(20)
	for node in _main.find_children("*", "BuildingRoot", true, false):
		if node is BuildingRoot and (node as BuildingRoot).registry != null:
			_lane = node as BuildingRoot
			break
	_parcels = ServiceLocator.get_service(&"parcels") as ParcelManager
	_canvas = TerrainService.get_canvas()
	_check(_lane != null, "the building lane is live")
	_check(_parcels != null, "the lot manager is live")
	_check(_canvas != null, "the terrain canvas is live")
	_check(_parcels != null and _parcels.enforce_communities, "Sandbox enforces lots inside communities")
	_check((_main as Main).hud.visible, "the district HUD is visible")
	_check(_lane != null and _lane.registry.get_bake_district() != null,
		"the district view mounts the runtime bake")
	var window := get_window()
	print("RELEASE ENV window=%dx%d renderer=%s adapter=%s" % [
		window.size.x, window.size.y, RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name()])
	return _lane != null and _parcels != null and _canvas != null


func _prepare_district() -> void:
	EconomyManager.set_balance_cents(START_BALANCE)
	_sculpt_slope()
	var community := _parcels.add_community(_rect_poly(COMMUNITY), "Release community")
	_check(not String(community).is_empty(), "the release community is zoned")
	var network := RoadService.get_network()
	_check(network != null, "the live road network is mounted")
	if network != null:
		var a := network.add_node(STREET_FROM)
		var b := network.add_node(STREET_TO)
		var profile := RoadProfileLibrary.new(false).get_profile(&"street")
		_check(profile != null and network.add_segment(a.id, b.id, profile) != null,
			"a street runs along the lots")
	CommandStack.clear()


# --- 1. first build ------------------------------------------------------------


func _scenario_first_build() -> void:
	print("== scenario 1: first build")
	var hud := _hud_root()
	_check(hud != null, "the HUD root is live")
	if hud != null:
		if GameState.mode != GameState.Mode.BUILD or not hud.get_flyout().is_open():
			hud.get_mode_switcher().activate(GameState.Mode.BUILD)
		await _frames(8)
	_check(GameState.mode == GameState.Mode.BUILD, "the Build mode button switches to Build")
	var tile := _find_studio_tile()
	_check(tile != null, "the Build sheet shows the Studio tile")
	if tile != null:
		await _click_control(tile)
	else:
		EventBus.action_requested.emit(&"edit_shell", null)
	await _frames(6)
	if not _bind_studio():
		return
	_check(not (_main as Main).hud.visible or _studio.is_open(), "the Studio takes over the screen")
	var story := _session.active_story_id()
	_check(_session.draft.get_blocks(story).is_empty(), "the Studio opens blank")

	# Two blocks make an L. The second starts at its free corner, as a player would.
	await _select_tool(&"block")
	await _drag(Vector2(0, 0), Vector2(8, 4))
	await _drag(Vector2(0, 8), Vector2(4, 4))
	var blocks := _session.draft.get_blocks(story)
	_check(blocks.size() == 2, "two mouse drags make two blocks")
	var compiled := ExteriorShapeKernel.compile(ExteriorAssembly.story_sources(_session.draft.get_story(story)))
	var loops: Array = compiled.get("exterior_loops", [])
	_check(not loops.is_empty() and (loops[0] as PackedVector2Array).size() == 6,
		"the two blocks compile to one L outline")
	# A standalone wall completes the yard section; a half wall and a fence join it.
	await _select_tool(&"wall")
	await _drag(Vector2(8, 4), Vector2(8, 8))
	await _select_tool(&"half_wall")
	await _drag(Vector2(4, 8), Vector2(8, 8))
	await _select_tool(&"fence")
	await _drag(Vector2(0, 10), Vector2(8, 10))
	var kinds: Array[StringName] = []
	for row in _session.draft.get_components(story):
		kinds.append(StringName(row.get("kind", &"")))
	_check(kinds.has(&"wall") and kinds.has(&"half_wall") and kinds.has(&"fence"),
		"a wall, a half wall and a fence share the story")

	# A window on the long north face, then a mouse resize of that block.
	_check(_session.select_tool(&"window"), "the window tool selects")
	_check(_session.begin_gesture(Vector2(4, 0), {}) and _session.end_gesture(),
		"a window lands on the north face")
	_check(_bucket(story, "openings").size() == 1, "the window is stored")
	await _select_tool(&"block")
	await _drag(Vector2(8, 2), Vector2(10, 2))
	var block_a := _block_at(story, Vector2(1, 1))
	_check(_rect_of(block_a) == Rect2(0, 0, 10, 4), "the mouse resize widens the block to 10 m")
	var openings := _bucket(story, "openings")
	_check(openings.size() == 1 and str((openings[0] as Dictionary).get("state", "placed")) == "placed",
		"the window survives the resize")

	# Roof and finish, each one undo entry, then undo/redo.
	_check(_session.select_tool(RoofProfileCatalog.PROFILE_GABLE), "the gable roof tool selects")
	var undo_before := _session.history.get_undo_count()
	var roofed := _session.begin_gesture(Vector2(0, 0), {})
	_session.update_gesture(Vector2(10, 4))
	roofed = _session.end_gesture() and roofed
	_check(roofed and _session.history.get_undo_count() == undo_before + 1, "a gable roof covers the main block")
	var finish_id := _wall_field_finish()
	_check(_session.request_editor_action(&"set_property", {"property": &"finish", "value": finish_id}),
		"a finish swatch arms the paint tool")
	var painted := _session.begin_gesture(Vector2(4, 0), {}) and _session.end_gesture()
	_check(painted and _bucket(story, "finishes").size() == 1, "the finish paints the north face")
	var before_undo := _session.value()
	_check(_session.history.undo(), "undo removes the finish")
	_check(_bucket(story, "finishes").is_empty(), "the finish is gone after undo")
	_check(_session.history.redo(), "redo puts the finish back")
	_check(_bucket(story, "finishes").size() == 1 and str(_session.value()) == str(before_undo),
		"redo restores the exact draft")
	_check(_roof_count() == 1, "the roof is still there")
	await _capture("01-first-build-studio.png")

	# Save to Library through the visible button, then reload from the library.
	var save_button := _find_button(_studio, "Save to Library")
	_check(save_button != null, "the Studio shows Save to Library")
	var saved_id := &""
	if save_button != null:
		save_button.pressed.emit()
		await _frames(3)
		saved_id = _session.blueprint.id
		_written_ids.append(saved_id)
	var stored := BlueprintLibrary.load_blueprint(saved_id)
	_check(stored != null, "the first build reloads from the library")
	if stored == null:
		return
	var estimate := _studio.get_cost_text()
	await _close_studio()
	_lane.open_studio(stored)
	await _frames(4)
	if not _bind_studio():
		return
	story = _session.active_story_id()
	_check(_session.draft.get_blocks(story).size() == 2, "the reopened design has its two blocks")
	_check(_session.draft.get_components(story).size() == 3, "and its three runs")
	_check(_bucket(story, "openings").size() == 1 and _bucket(story, "finishes").size() == 1,
		"and its window and finish")
	_check(_roof_count() == 1, "and its roof")
	_check(_studio.get_cost_text() == estimate, "at the same price")

	# Save & Place, then place it on a sloped community lot with the place tool.
	var lot := _add_lot(&"rel_first_lot", LOT_FIRST, ZoneParcel.Zone.RESIDENTIAL)
	_check(lot != null, "the first-build lot is drawn inside the community")
	var place_button := _find_button(_studio, "Save & Place")
	_check(place_button != null, "the Studio shows Save & Place")
	if place_button == null or lot == null:
		return
	place_button.pressed.emit()
	await _frames(3)
	_check(not _studio.is_open(), "Save & Place returns to the district")
	var tool := _lane.place_tool
	_check(tool != null and ToolService.get_active_tool() == tool, "the place tool is armed")
	if tool == null:
		return
	var site := LOT_FIRST.get_center()
	var span := absf(_height(site + Vector2(-5, 0)) - _height(site + Vector2(5, 0)))
	_check(span > 0.05, "the lot is on a slope (%.2f m over 10 m)" % span)
	var count := _lane.registry.get_count()
	var balance := EconomyManager.get_balance_cents()
	var quote := _place_press(tool, site)
	_place_release(tool, site)
	var cost: Dictionary = quote.get("cost", {})
	_check(bool(quote.get("valid", false)), "the placement is valid: %s" % str(quote.get("reason", "")))
	_check(_lane.registry.get_count() == count + 1, "the design is placed in the city")
	_check(balance - EconomyManager.get_balance_cents() == int(cost.get("total_cents", -1)),
		"the treasury is charged exactly the quote")
	_check(int(cost.get("grading_cents", 0)) > 0, "the slope is graded and billed")
	ToolService.deactivate()
	_aim(Vector3(site.x, _height(site), site.y), 30.0, 50.0, 60.0)
	await _frames(6)
	await _capture("02-first-build-placed.png")


# --- 2. complex build ----------------------------------------------------------


func _scenario_complex_build() -> void:
	print("== scenario 2: complex build")
	_lane.open_studio(null)
	await _frames(4)
	if not _bind_studio():
		return
	_check(_session.set_lot(&"lot_200x250"), "a large lot is chosen for the site work")
	# Ground podium 24 x 12: four floors, then the lobby alone raised to 4.5 m.
	var ground := _session.active_story_id()
	_check(_draw(&"block", Vector2(0, 0), Vector2(24, 12)), "the podium block is drawn")
	for _i in 3:
		_session.select_story_by_index(_session.draft.get_story_count() - 1)
		_session.duplicate_story()
	_check(_session.draft.get_story_count() == 4, "the podium is four storeys")
	_check(_feature(&"set_story_height", {"story_id": ground, "height": 4.5, "propagate": false}),
		"the lobby is 4.5 m tall: %s" % _refusal())
	var upper_height := float(_session.draft.get_story(StringName(str(_session.draft.get_story_ids()[1]))).get("height", 0.0))
	_check(absf(upper_height - 4.5) > 0.01, "the floors above keep their own height (%.2f m)" % upper_height)
	# Curved storefront on the lobby: a bowed wall in front of the podium, glazed.
	_check(_session.select_story_by_index(0), "the lobby is active")
	_check(_session.select_tool(MassingCatalog.TOOL_ARC), "the arc tool selects")
	var arced := _session.begin_gesture(Vector2(4, 12), {})
	_session.update_gesture(Vector2(20, 12))
	_check(arced and _session.end_gesture(), "a curved storefront wall is drawn: %s" % _refusal())
	var curves: Array = _session.features.plan()[MassingPlan.BUCKET_CURVES]
	_check(curves.size() == 1, "the curve is in the plan")
	if curves.size() == 1:
		var curve: Dictionary = curves[0]
		_check(absf(float(curve.get("height", 0.0)) - 4.5) < 0.001, "the curve is as tall as the lobby")
		var apex := MassingCurve.handle_point(curve, MassingCurve.HANDLE_BULGE)
		_check(_session.select_tool(&"storefront"), "the storefront tool selects")
		var glazed := _session.begin_gesture(apex, {}) and _session.end_gesture()
		_check(glazed, "storefront glazing lands on the curve: %s" % _refusal())
	# Split-level podium: a raised pad beside the lobby with stairs to it.
	_check(_session.select_tool(MassingCatalog.TOOL_PLATFORM), "the split-level tool selects")
	var padded := _session.begin_gesture(Vector2(24, 0), {})
	_session.update_gesture(Vector2(32, 8))
	_check(padded and _session.end_gesture(), "a split-level pad is drawn: %s" % _refusal())
	var platforms: Array = _session.features.plan()[MassingPlan.BUCKET_PLATFORMS]
	_check(platforms.size() == 1, "the pad is in the plan")
	if platforms.size() == 1:
		var platform_id := StringName(str((platforms[0] as Dictionary).get("platform_id", "")))
		_check(_feature(&"set_level_offset", {"platform_id": platform_id, "offset": 1.2}),
			"the pad steps 1.2 m up: %s" % _refusal())
	_check(_session.select_tool(MassingCatalog.TOOL_ACCESS), "the access tool selects")
	var stairs := _session.begin_gesture(Vector2(28, 8), {}) and _session.end_gesture()
	_check(stairs, "stairs reach the pad edge: %s" % _refusal())
	_check((_session.features.plan()[MassingPlan.BUCKET_ACCESS] as Array).size() >= 1, "the access is in the plan")

	# A two-tower shaft from the podium top to 20 storeys.
	_check(_session.select_story_by_index(3), "the podium top is active")
	_session.duplicate_story()
	var shaft := _session.active_story_id()
	_check(_set_blocks(shaft, [Rect2(0, 0, 10, 12), Rect2(14, 0, 10, 12)]), "the shaft splits into two towers")
	while _session.draft.get_story_count() < 20:
		if not _session.duplicate_story():
			break
	_check(_session.draft.get_story_count() == 20, "the tower reaches 20 storeys")
	_check(not _session.duplicate_story(), "a 21st storey is refused")
	var ids := _session.draft.get_story_ids()
	# Step the top four storeys back to two 8 x 10 towers.
	for index in range(16, 20):
		_set_blocks(StringName(str(ids[index])), [Rect2(1, 1, 8, 10), Rect2(15, 1, 8, 10)])
	_check(_rect_of(_session.draft.get_blocks(StringName(str(ids[19])))[0]) == Rect2(1, 1, 8, 10),
		"the top storeys step back")
	# Link the middle floors as one stack, then detach the top of it as its own layer.
	_check(_feature(&"link_stack", {"story_id": StringName(str(ids[4])), "count": 12}),
		"twelve middle floors link: %s" % _refusal())
	_check(_feature(&"detach_story", {"story_id": StringName(str(ids[15]))}),
		"one layer detaches from the stack: %s" % _refusal())
	var linked := 0
	for row in _session.get_editor_snapshot()["stories"] as Array:
		if bool((row as Dictionary).get("linked", false)):
			linked += 1
	_check(linked == 11, "the snapshot reports eleven linked floors (%d)" % linked)
	# A balcony on a middle floor and a skybridge between the towers.
	_check(_session.select_story_by_index(10), "the middle storey is active")
	_check(_session.select_tool(&"balcony"), "the balcony tool selects")
	var balcony := _session.begin_gesture(Vector2(5, 12), {}) and _session.end_gesture()
	_check(balcony, "a balcony lands on the middle storey: %s" % _refusal())
	_check(_session.select_tool(&"bridge"), "the skybridge tool selects")
	var bridged := _session.begin_gesture(Vector2(10, 6), {})
	_session.update_gesture(Vector2(14, 6))
	bridged = _session.end_gesture() and bridged
	_check(bridged, "a skybridge spans the towers: %s" % _refusal())
	# Site: parking and a loading bay.
	_check(_session.select_story_by_index(0), "the ground storey is active again")
	for kind in [&"parking", &"loading"]:
		_check(_session.select_tool(kind), "the %s tool selects" % kind)
		var origin := Vector2(-14, 2) if kind == &"parking" else Vector2(2, -30)
		var placed := _session.begin_gesture(origin, {})
		_session.update_gesture(origin + Vector2(10, 8))
		_check(placed and _session.end_gesture(), "%s is laid out: %s" % [kind, _refusal()])
	_check(_session.can_save(), "the tower is saveable: %s" % _session.blocking_reason())
	var blueprint := _session.blueprint
	_check(blueprint != null and blueprint.storeys() == 20, "the assembled shell has 20 floors")

	# Isolation, visibility and mouse picking at the ground, middle and top storey.
	for index in [0, 10, 19]:
		await _probe_story(index)
	_session.set_isolated(false)
	await _frames(2)
	_view_input.frame_rect(Rect2(-16, -4, 52, 36))
	await _frames(4)
	await _capture("03-tower-studio.png")
	var studio_bounds := _model_bounds()

	# Save, place through a live lot, save/reload the district and compare.
	_check(_session.save_to_library(), "the tower saves to the library")
	var tower_id := _session.blueprint.id
	_written_ids.append(tower_id)
	await _close_studio()
	var lot := _add_lot(&"rel_tower_lot", LOT_TOWER, ZoneParcel.Zone.COMMERCIAL)
	_check(lot != null, "the tower lot is drawn")
	if lot == null:
		return
	var context := _lane.open_live_lot(lot)
	_check(context != null, "the empty tower lot opens live")
	if context == null:
		return
	_check(context.session.open_library_blueprint(tower_id), "the saved tower opens on the lot")
	_ack(context)
	_check(context.can_apply(), "the tower quote can apply: %s" % _quote_reason(context))
	var applied := context.apply_lot({"quote_revision": int(context.quote.get("revision", 0))})
	_check(applied, "the tower is built")
	var tower_building := context.building_id
	await _close_studio()
	var slot := &"bc71_release_tower"
	_check(SaveService.save_slot(slot) == OK, "the district saves")
	_check(SaveService.load_slot(slot) == OK, "the district reloads")
	await _frames(4)
	var reloaded := _lane.registry.get_instance(tower_building)
	_check(reloaded != null and reloaded.blueprint != null and reloaded.blueprint.storeys() == 20,
		"the reloaded city keeps the 20-storey tower")
	if reloaded == null:
		return
	var district := _lane.registry.get_bake_district()
	var asset := _asset_for(district, reloaded.blueprint.id)
	_check(asset != null, "the tower is drawn by the baked district")
	if asset != null:
		var city_bounds := asset.local_bounds()
		for group_id in asset.group_order:
			var group_mesh := asset.get_group_mesh(group_id)
			print("RELEASE GROUP %s %s" % [group_id, group_mesh.get_aabb() if group_mesh != null else AABB()])
		var roof_mesh := asset.get_group_mesh(&"roofs")
		var roof_box := roof_mesh.get_aabb() if roof_mesh != null else AABB()
		print("RELEASE BOUNDS studio=%s city=%s city_roofs=%s" % [studio_bounds, city_bounds, roof_box])
		_check(absf(city_bounds.size.y - studio_bounds.size.y) < 0.75,
			"the city and Studio heights match (%.2f vs %.2f m)" % [city_bounds.size.y, studio_bounds.size.y])
		_check(absf(roof_box.size.x - studio_bounds.size.x) < 0.5
			and absf(roof_box.size.z - studio_bounds.size.z) < 0.5
			and absf(roof_box.end.y - studio_bounds.end.y) < 0.75,
			"the city roof sits on the Studio footprint at the Studio height")
	var center := LOT_TOWER.get_center()
	_aim(Vector3(center.x, 30.0, center.y), 35.0, 30.0, 150.0)
	await _frames(8)
	await _capture("04-tower-city.png")
	await _metrics("tower-city")
	_lane.open_studio(reloaded.blueprint)
	await _frames(4)
	if _bind_studio():
		_check(_session.draft.get_story_count() == 20, "the reloaded tower reopens with 20 storeys")
		_view_input.frame_rect(Rect2(-16, -4, 52, 36))
		await _frames(4)
		await _capture("05-tower-studio-reloaded.png")


func _probe_story(index: int) -> void:
	_check(_session.select_story_by_index(index), "storey %d is active" % (index + 1))
	_session.set_isolated(true)
	await _frames(3)
	var shown := 0
	var others_hidden := true
	for child_index in _studio.model_root.get_child_count():
		var node := _studio.model_root.get_child(child_index) as MeshInstance3D
		if node == null or node.name == "RoofMesh":
			continue
		if child_index == index:
			shown += 1 if node.visible else 0
		elif node.visible:
			others_hidden = false
	if shown != 1 or not others_hidden:
		var names: Array = []
		for child in _studio.model_root.get_children():
			names.append("%s:%s" % [child.name, str((child as Node3D).visible)])
		print("RELEASE isolation storey=%d nodes=%s" % [index + 1, str(names)])
	_check(shown == 1 and others_hidden, "isolation shows only storey %d" % (index + 1))
	_session.set_isolated(false)
	await _frames(2)
	var dimmed := true
	for child_index in _studio.model_root.get_child_count():
		var node := _studio.model_root.get_child(child_index) as MeshInstance3D
		if node == null or node.name == "RoofMesh" or child_index == index:
			continue
		if not node.visible or node.transparency <= 0.0:
			dimmed = false
	_check(dimmed, "the other storeys stay visible but dimmed around storey %d" % (index + 1))
	# Mouse pick on the active storey plane.
	await _select_tool(&"select")
	_check(_session.request_editor_action(&"frame_view"), "Frame view frames storey %d" % (index + 1))
	await _frames(3)
	var story := _session.active_story_id()
	var target := _rect_of(_session.draft.get_blocks(story)[0]).get_center()
	var pixel := _screen_at(target, _session.story_base_y())
	print("RELEASE pick storey=%d story=%s base_y=%.2f pixel=%s window=%s" % [
		index + 1, story, _session.story_base_y(), pixel, get_window().size])
	await _click(target, _session.story_base_y())
	var selection: Dictionary = _session.draft.get_selection()
	_check(StringName(str(selection.get("story_id", ""))) == story
		and StringName(str(selection.get("kind", ""))) == &"block",
		"a mouse click picks the block on storey %d (%s)" % [index + 1, str(selection)])


# --- 3. live buildings and lots ----------------------------------------------


func _scenario_live_lots() -> void:
	print("== scenario 3: live buildings and lots")
	# Residential zoning under a storefront: the quote raises an overridable warning.
	var lot := _add_lot(&"rel_live_lot", LOT_LIVE, ZoneParcel.Zone.RESIDENTIAL)
	var neighbour := _add_lot(&"rel_neighbour_lot", LOT_NEIGHBOUR, ZoneParcel.Zone.COMMERCIAL)
	_check(lot != null and neighbour != null, "the live lot and its neighbour are drawn")
	if lot == null or neighbour == null:
		return
	var center := LOT_LIVE.get_center()
	_check(absf(_height(center + Vector2(-15, 0)) - _height(center + Vector2(15, 0))) > 0.3,
		"the live lot is sloped")
	# Occupy both lots.
	var first := _lane.open_live_lot(lot)
	_check(first != null and first.session.open_template(STORE_TEMPLATE), "the live lot stages a storefront")
	if first == null:
		return
	_ack(first)
	_check(first.apply_lot({"quote_revision": int(first.quote.get("revision", 0))}), "the storefront is built")
	var building_id := first.building_id
	await _close_studio()
	var other := _lane.open_live_lot(neighbour)
	if other != null and other.session.open_template(TERRACE_TEMPLATE):
		_ack(other)
		other.apply_lot({"quote_revision": int(other.quote.get("revision", 0))})
	await _close_studio()
	_check(not neighbour.get_building_ids().is_empty(), "the neighbour lot is occupied")
	var building := _lane.registry.get_instance(building_id)
	_check(building != null and building.parcel_id == lot.id and lot.is_locked(),
		"the occupied lot is manually protected")
	if building == null:
		return

	# One edit: resize the building's block and grow the lot line.
	var city_before := _city_state(lot.id, building_id)
	var balance := EconomyManager.get_balance_cents()
	var undo_count := CommandStack.get_undo_count()
	var context := _lane.open_live_lot(building)
	_check(context != null and context.kind == LiveLotQuote.KIND_REVISION, "the occupied lot opens as a revision")
	if context == null:
		return
	var first_charge := int(context.quote.get("charge_cents", 0))
	var story := context.session.active_story_id()
	var blocks := context.session.draft.get_blocks(story)
	var resized := false
	if not blocks.is_empty():
		var rect := _rect_of(blocks[0])
		resized = context.session.request_editor_action(&"set_property", {
			"property": &"block_rect", "story_id": story,
			"object_id": StringName(str(blocks[0].get("block_id", ""))),
			"value": Rect2(rect.position, rect.size + Vector2(2.0, 0.0)),
		})
	_check(resized, "the building's block is resized in the draft")
	var quote_after_resize := int(context.quote.get("charge_cents", 0))
	_check(quote_after_resize != first_charge, "the quote follows the resize (%d -> %d)" % [first_charge, quote_after_resize])
	var grown := Rect2(LOT_LIVE.position, LOT_LIVE.size + Vector2(0.0, 8.0))
	_check(context.set_boundary(_rect_poly(grown)), "the lot line is staged")
	_check(not (context.quote.get("boundary", {}) as Dictionary).is_empty(), "the quote carries the lot line")
	_check(EconomyManager.get_balance_cents() == balance, "staging spends nothing")
	_check(str(_city_state(lot.id, building_id)) == str(city_before), "staging changes no city geometry")
	_check(CommandStack.get_undo_count() == undo_count, "staging adds no undo entry")
	var codes: Array = context.quote.get("codes", [])
	print("RELEASE live codes before override: %s can_apply=%s" % [str(codes), str(context.can_apply())])
	var overridden := false
	if not context.can_apply() and bool(context.quote.get("ok", false)):
		overridden = context.acknowledge_advisories({"quote_revision": int(context.quote.get("revision", 0))})
	_check(not codes.is_empty(), "the edit raises a rule warning (%s)" % str(codes))
	_check(overridden, "the player explicitly overrides the warning")
	_check(context.can_apply(), "the edit can apply: %s" % _quote_reason(context))
	var charge := int(context.quote.get("charge_cents", 0))
	var target_y := float(context.quote.get("target_y", 0.0))
	_check(context.apply_lot({"quote_revision": int(context.quote.get("revision", 0))}), "the edit applies once")
	await _close_studio()
	var after := _city_state(lot.id, building_id)
	_check(EconomyManager.get_balance_cents() == balance - charge, "the ledger moved by the exact quote")
	_check(CommandStack.get_undo_count() == undo_count + 1, "the edit is one city undo entry")
	_check(_lane.registry.has(building_id), "the building keeps its identity")
	_check(ZoneGeom.area(_parcels.get_parcel(lot.id).get_polygon()) > ZoneGeom.area(_rect_poly(LOT_LIVE)),
		"the lot line moved")
	_check(_parcels.is_parcel_locked(lot.id), "the lot stays protected")
	var pad := absf(_height(center) - target_y)
	_check(pad < 0.05, "the pad is graded to the quoted level (%.3f m)" % pad)
	_check(CommandStack.undo(), "one undo")
	_check(str(_city_state(lot.id, building_id)) == str(city_before), "undo restores lot, building, lock and grading")
	_check(EconomyManager.get_balance_cents() == balance, "undo refunds the exact charge")
	_check(CommandStack.redo(), "one redo")
	_check(str(_city_state(lot.id, building_id)) == str(after), "redo restores the applied state exactly")
	_check(EconomyManager.get_balance_cents() == balance - charge, "redo charges the same amount")
	_aim(Vector3(center.x, _height(center), center.y), 30.0, 50.0, 80.0)
	await _frames(6)
	await _capture("06-live-lot-applied.png")

	# A second edit is cancelled.
	building = _lane.registry.get_instance(building_id)
	var cancel_state := _city_state(lot.id, building_id)
	var cancel_balance := EconomyManager.get_balance_cents()
	var cancel_undo := CommandStack.get_undo_count()
	var second := _lane.open_live_lot(building)
	if second != null:
		second.session.set_roof(BuildingBlueprint.RoofType.GABLE)
		second.close()
	await _close_studio()
	_check(str(_city_state(lot.id, building_id)) == str(cancel_state)
		and EconomyManager.get_balance_cents() == cancel_balance
		and CommandStack.get_undo_count() == cancel_undo,
		"a cancelled second edit changes nothing")

	# Obstructed, outside-community, stale and unaffordable.
	var blocked := _lane.open_live_lot(building)
	_check(blocked != null, "the lot reopens for the failure cases")
	if blocked == null:
		return
	var into_neighbour := Rect2(LOT_LIVE.position, LOT_LIVE.size + Vector2(25.0, 0.0))
	blocked.set_boundary(_rect_poly(into_neighbour))
	_check(not blocked.can_apply(), "a lot line over the neighbour's building is refused: %s" % _quote_reason(blocked))
	var outside := Rect2(LOT_LIVE.position, LOT_LIVE.size + Vector2(0.0, 200.0))
	blocked.set_boundary(_rect_poly(outside))
	_check(not blocked.can_apply(), "a lot line past the community edge is refused: %s" % _quote_reason(blocked))
	blocked.set_boundary(_parcels.get_parcel(lot.id).get_polygon())
	blocked.session.set_roof(BuildingBlueprint.RoofType.HIP)
	_ack(blocked)
	var shown := int(blocked.quote.get("revision", 0))
	_check(blocked.can_apply(), "a plain roof change can apply: %s" % _quote_reason(blocked))
	_parcels.touch(lot.id)
	_check(bool(blocked.quote.get("stale", false)) and not blocked.can_apply(),
		"an outside lot change marks the open quote stale")
	_check(not blocked.apply_lot({"quote_revision": shown}), "the stale quote cannot apply")
	_ack(blocked)
	var reviewed := blocked.quote.duplicate(true)
	var real_balance := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(maxi(int(reviewed.get("charge_cents", 1)) - 1, 0))
	var poor_balance := EconomyManager.get_balance_cents()
	var poor_undo := CommandStack.get_undo_count()
	_check(not blocked.apply_lot({"quote_revision": int(reviewed.get("revision", 0))}),
		"an unaffordable apply is refused")
	_check(EconomyManager.get_balance_cents() == poor_balance and CommandStack.get_undo_count() == poor_undo,
		"the refusal spends nothing and adds no history")
	EconomyManager.set_balance_cents(real_balance)
	blocked.close()
	await _close_studio()


# --- 4. templates and growth -------------------------------------------------


func _scenario_templates_and_growth() -> void:
	print("== scenario 4: templates and growth")
	_lane.open_studio(null)
	await _frames(4)
	if not _bind_studio():
		return
	_check(_session.request_editor_action(&"open_template", {"template_id": STORE_TEMPLATE}),
		"Templates opens the storefront")
	_check(_session.select_variant(STORE_VARIANT, &"cw_store_metal"), "the render variant in metal")
	_check(_session.get_opening_layout() == &"shared", "it uses the shared openings")
	_check(_session.save_template(), "the template saves as a player copy")
	var template_id := _session.get_template_id()
	_template_ids.append(template_id)
	_written_ids.append(_session.blueprint.id)
	var shared_variant := _session.get_variant_id()
	_check(_session.duplicate_variant("Release custom"), "a variant is duplicated")
	var custom_variant := _session.get_variant_id()
	_check(_session.set_opening_layout(&"custom"), "the copy takes custom openings")
	_check(_session.select_colorway(&"cw_store_brick"), "the custom variant takes a second colorway")
	_check(_session.save_template(), "the custom variant saves")
	_written_ids.append(_session.blueprint.id)
	template_id = _session.get_template_id()
	if not _template_ids.has(template_id):
		_template_ids.append(template_id)
	var record := _session.get_template_record()
	var layouts: Array[String] = []
	for raw in record.get("variants", []) as Array:
		layouts.append(str((raw as Dictionary).get("layout", "")))
	_check(layouts.has("shared") and layouts.has("custom"), "the record keeps shared and custom variants")
	_check((record.get("colorways", []) as Array).size() >= 2, "the record keeps two or more colorways")
	await _close_studio()

	# Reopen from Templates and switch.
	_lane.open_studio(null)
	await _frames(4)
	if not _bind_studio():
		return
	_check(_session.request_editor_action(&"open_template", {
		"template_id": template_id, "variant_id": custom_variant, "colorway_id": &"cw_store_brick"}),
		"Templates reopens the custom variant")
	_check(_session.get_variant_id() == custom_variant and _session.get_opening_layout() == &"custom",
		"with its custom openings")
	_check(_session.request_editor_action(&"select_variant", {
		"variant_id": shared_variant, "colorway_id": &"cw_store_metal"}), "Templates switches variants")
	_check(_session.get_variant_id() == shared_variant and _session.get_colorway_id() == &"cw_store_metal",
		"to the shared variant in metal")
	await _close_studio()

	# Place the custom variant/colorway manually.
	var manual := _add_lot(&"rel_manual_lot", LOT_MANUAL, ZoneParcel.Zone.COMMERCIAL)
	_check(manual != null, "the manual lot is drawn")
	if manual == null:
		return
	var context := _lane.open_live_lot(manual)
	_check(context != null and context.session.open_template(template_id, custom_variant, &"cw_store_brick"),
		"the exact custom variant opens on the lot")
	if context == null:
		return
	_ack(context)
	_check(context.apply_lot({"quote_revision": int(context.quote.get("revision", 0))}), "it is built")
	var manual_id := context.building_id
	await _close_studio()

	# Growth lots, a locked empty lot, and the pool.
	var grow_a := _add_lot(&"rel_grow_a", LOT_GROW_A, ZoneParcel.Zone.COMMERCIAL)
	var grow_b := _add_lot(&"rel_grow_b", LOT_GROW_B, ZoneParcel.Zone.RESIDENTIAL)
	var locked := _add_lot(&"rel_locked", LOT_LOCKED, ZoneParcel.Zone.COMMERCIAL)
	_check(grow_a != null and grow_b != null and locked != null, "growth lots are drawn")
	if locked != null:
		_check(_parcels.set_parcel_locked(locked.id, true), "one empty lot is manually locked")
	var pool := DistrictBuildingPool.new()
	pool.set_seed(9091)
	pool.add_entry(STORE_TEMPLATE)
	pool.add_entry(TERRACE_TEMPLATE)
	pool.add_entry(template_id, shared_variant, &"cw_store_metal")
	_parcels.set_building_pool(pool)
	_parcels.set_growth_seed(9091)
	var slot := &"bc71_release_growth"
	_check(SaveService.save_slot(slot) == OK, "the district saves before growth")
	_check(SaveService.load_slot(slot) == OK, "and reloads")
	await _frames(4)
	var placed := _lane.registry.get_instance(manual_id)
	_check(placed != null, "the manual building survives save/load")
	if placed != null:
		var identity := RuntimeBake.variant_identity(placed.blueprint)
		_check(StringName(str(identity.get("variant_id", ""))) == custom_variant
			and StringName(str(identity.get("colorway_id", ""))) == &"cw_store_brick",
			"with its exact variant and colorway (%s)" % str(identity))
	_check(_parcels.is_parcel_locked(&"rel_manual_lot"), "and its lot protection")
	var restored_pool := _parcels.get_building_pool()
	_check(restored_pool != null and restored_pool.get_count() == 3 and restored_pool.get_seed() == 9091,
		"the pool and its seed survive save/load")
	_check(_parcels.get_growth_seed() == 9091, "the growth seed survives save/load")

	var first_run := _grow_once()
	_check(SaveService.load_slot(slot) == OK, "the same district reloads")
	await _frames(4)
	var second_run := _grow_once()
	print("RELEASE growth run1=%s" % str(first_run))
	print("RELEASE growth run2=%s" % str(second_run))
	_check(int(first_run.get("placed", 0)) >= 1, "strict growth places on the vacant lots")
	_check(str(first_run.get("choices", [])) == str(second_run.get("choices", [])),
		"identical seeds choose the same candidates")
	_check(not bool(first_run.get("locked_built", true)) and not bool(second_run.get("locked_built", true)),
		"growth leaves the locked lot empty")
	_check(not bool(first_run.get("manual_changed", true)), "growth leaves the manual building alone")
	var center := (LOT_GROW_A.get_center() + LOT_LOCKED.get_center()) * 0.5
	_aim(Vector3(center.x, 5.0, center.y), 20.0, 45.0, 140.0)
	await _frames(8)
	await _capture("07-strict-growth.png")
	await _metrics("growth-city")


func _grow_once() -> Dictionary:
	var root: ParcelRoot = null
	for node in _main.find_children("*", "ParcelRoot", true, false):
		if node is ParcelRoot:
			root = node
			break
	if root == null or root.growth == null:
		_check(false, "the growth runner is mounted")
		return {}
	var manual_state := _manual_state()
	var summary := root.growth.run_cycle(true)
	var choices: Array = []
	for raw in summary.get("requests", []) as Array:
		var request: Dictionary = raw
		choices.append([str(request.get("parcel_id", "")), str(request.get("template_id", "")),
			str(request.get("variant_id", "")), str(request.get("colorway_id", ""))])
	var locked_lot := _parcels.get_parcel(&"rel_locked")
	return {
		"placed": int(summary.get("placed", 0)),
		"status": str(summary.get("status", "")),
		"reason": str(summary.get("reason", "")),
		"choices": choices,
		"locked_built": locked_lot != null and not locked_lot.get_building_ids().is_empty(),
		"manual_changed": _manual_state() != manual_state,
	}


## The manual lot's buildings, their transforms and designs, as one string.
func _manual_state() -> String:
	var rows: Array = []
	for building_id in _parcels.get_buildings_for(&"rel_manual_lot"):
		var building := _lane.registry.get_instance(building_id)
		rows.append([str(building_id), str(building.transform) if building != null else "",
			building.blueprint.to_json() if building != null and building.blueprint != null else ""])
	return str(rows)


# --- studio helpers ------------------------------------------------------------


func _bind_studio() -> bool:
	_studio = _lane.get_studio() as BuildingStudio
	_check(_studio != null and _studio.is_open(), "the Studio is open")
	if _studio == null or not _studio.is_open():
		return false
	_session = _studio.get_session()
	_view_input = _studio.get_node_or_null("StudioViewInput") as StudioViewInput
	_camera = _studio.studio_camera
	_host = _studio.view
	return _session != null and _view_input != null and _camera != null


func _close_studio() -> void:
	ToolService.deactivate()
	var studio := _lane.get_studio() if _lane != null else null
	if studio != null and studio.has_method("is_open") and bool(studio.call("is_open")):
		studio.call("close")
	await _frames(3)
	_studio = null
	_session = null


func _hud_root() -> HUDRoot:
	var hud: Node = (_main as Main).hud
	if hud is HUDRoot:
		return hud as HUDRoot
	for node in hud.find_children("*", "HUDRoot", true, false):
		return node as HUDRoot
	return null


func _find_studio_tile() -> ToolTile:
	var hud: Node = (_main as Main).hud
	for node in hud.find_children("*", "ToolTile", true, false):
		var tile := node as ToolTile
		if tile != null and tile.id == &"studio" and tile.is_visible_in_tree():
			return tile
	return null


## A real left click at the centre of a HUD control, in window pixels.
func _click_control(control: Control) -> void:
	var canvas_pos := control.get_global_transform_with_canvas() * (control.size * 0.5)
	var pixel := get_tree().root.get_final_transform() * canvas_pos
	await _motion(Vector2.ZERO, pixel, 0)
	await _button(pixel, true, MOUSE_BUTTON_MASK_LEFT)
	await _button(pixel, false, 0)


func _find_button(parent: Node, text: String) -> Button:
	for node in parent.find_children("*", "Button", true, false):
		var button := node as Button
		if button != null and button.text == text:
			return button
	return null


func _select_tool(tool_id: StringName) -> void:
	_session.request_editor_action(&"select_tool", {"tool_id": tool_id})
	await _frames(1)


func _draw(tool_id: StringName, a: Vector2, b: Vector2) -> bool:
	if not _session.select_tool(tool_id):
		return false
	if not _session.begin_gesture(a, {}):
		return false
	_session.update_gesture(b)
	return _session.end_gesture()


func _feature(op: StringName, payload: Dictionary) -> bool:
	var merged := payload.duplicate()
	merged["op"] = op
	return _session.request_editor_action(&"feature_action", merged)


func _refusal() -> String:
	if _session == null:
		return ""
	return _session.features.get_refusal()


## Replace a storey's blocks through the inspector's block_rect intent, adding a
## second block when the plan needs one. True when the storey has exactly `rects`.
func _set_blocks(story_id: StringName, rects: Array) -> bool:
	var blocks := _session.draft.get_blocks(story_id)
	for index in rects.size():
		var rect: Rect2 = rects[index]
		if index < blocks.size():
			_session.request_editor_action(&"set_property", {
				"property": &"block_rect", "story_id": story_id,
				"object_id": StringName(str(blocks[index].get("block_id", ""))), "value": rect,
			})
		else:
			_session.request_editor_action(&"add_block", {"story_id": story_id, "rect": rect})
	var now := _session.draft.get_blocks(story_id)
	if now.size() != rects.size():
		return false
	for index in rects.size():
		if _rect_of(now[index]) != rects[index]:
			return false
	return true


func _bucket(story_id: StringName, bucket: String) -> Array:
	var features: Variant = _session.draft.get_story(story_id).get("features", {})
	if not (features is Dictionary):
		return []
	var rows: Variant = (features as Dictionary).get(bucket, [])
	return rows if rows is Array else []


func _roof_count() -> int:
	var count := 0
	for story_id in _session.draft.get_story_ids():
		count += _bucket(StringName(str(story_id)), "roofs").size()
	var draft_roofs: Variant = _session.draft.get_draft_features().get(&"roofs", [])
	if draft_roofs is Array:
		count += (draft_roofs as Array).size()
	return count


func _block_at(story_id: StringName, point: Vector2) -> Dictionary:
	for block in _session.draft.get_blocks(story_id):
		if _rect_of(block).has_point(point):
			return block
	return {}


func _rect_of(block: Dictionary) -> Rect2:
	return block.get("rect", Rect2())


func _wall_field_finish() -> StringName:
	for raw in FacadeCatalog.finishes():
		var finish_id := StringName(str((raw as Dictionary).get("id", "")))
		if not String(finish_id).is_empty() and FacadeCatalog.has_finish_slot(finish_id, &"wall_field"):
			return finish_id
	return &""


func _model_bounds() -> AABB:
	var merged := AABB()
	var first := true
	for child in _studio.model_root.get_children():
		var node := child as MeshInstance3D
		if node == null or node.mesh == null:
			continue
		var box := node.transform * node.mesh.get_aabb()
		merged = box if first else merged.merge(box)
		first = false
	return merged


func _asset_for(district: RuntimeBakeDistrict, blueprint_id: StringName) -> RuntimeAsset:
	if district == null:
		return null
	for asset in district.get_assets():
		if asset != null and asset.blueprint_id == blueprint_id:
			return asset
	return null


# --- district helpers ----------------------------------------------------------


func _add_lot(id: StringName, rect: Rect2, zone: int) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = id
	parcel.zone = zone as ZoneParcel.Zone
	if not parcel.assign_polygon(_rect_poly(rect), 0.0):
		return null
	if not _parcels.is_inside_communities(parcel.get_polygon()):
		return null
	if not _parcels.add_parcel(parcel):
		return null
	return _parcels.get_parcel(id)


func _rect_poly(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y),
	])


func _ack(context: StudioLotContext) -> void:
	if context != null and not context.can_apply() and bool(context.quote.get("ok", false)):
		context.acknowledge_advisories({"quote_revision": int(context.quote.get("revision", 0))})


func _quote_reason(context: StudioLotContext) -> String:
	if context == null:
		return "no context"
	return "%s %s" % [str(context.quote.get("reason", "")), str(context.quote.get("codes", []))]


func _city_state(parcel_id: StringName, building_id: StringName) -> Dictionary:
	var parcel := _parcels.get_parcel(parcel_id)
	var building := _lane.registry.get_instance(building_id)
	var state := {
		"polygon": parcel.get_polygon() if parcel != null else PackedVector2Array(),
		"lot_ids": parcel.get_building_ids() if parcel != null else [],
		"locked": _parcels.is_parcel_locked(parcel_id),
		"exists": building != null,
		"transform": building.transform if building != null else Transform3D(),
		"blueprint": building.blueprint.to_json() if building != null and building.blueprint != null else "",
	}
	var probe := LOT_LIVE.get_center()
	state["ground"] = snappedf(_height(probe), 0.001)
	state["ground_corner"] = snappedf(_height(LOT_LIVE.position + Vector2(3, 3)), 0.001)
	return state


func _height(point: Vector2) -> float:
	return TerrainService.get_height_at(point.x, point.y)


func _sculpt_slope() -> void:
	var resolution := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(resolution * resolution)
	for row in resolution:
		for column in resolution:
			var point := _canvas.pixel_to_world(float(column), float(row))
			values[row * resolution + column] = TERRAIN_BASE + SLOPE_X * point.x + SLOPE_Z * point.y
	_canvas.set_height_region(Rect2i(0, 0, resolution, resolution), values)
	_canvas.flush_all()


func _place_press(tool: PlaceBuildingTool, site: Vector2) -> Dictionary:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	tool.handle_pointer(press, _pointer_hit(site))
	return (tool.placement as Dictionary).duplicate(true)


func _place_release(tool: PlaceBuildingTool, site: Vector2) -> void:
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	tool.handle_pointer(release, _pointer_hit(site))


func _pointer_hit(site: Vector2) -> Dictionary:
	return {"hit": true, "position": Vector3(site.x, _height(site), site.y), "normal": Vector3.UP}


func _aim(center: Vector3, yaw: float, pitch: float, distance: float) -> void:
	var world_viewport := WorldRefs.current.world_viewport if WorldRefs.current != null else null
	if world_viewport == null:
		return
	var camera := world_viewport.get_camera_3d() as RTSCamera3D
	if camera != null:
		camera.set_view(center, yaw, pitch, distance)


func _metrics(label: String) -> void:
	await RenderingServer.frame_post_draw
	var draw_calls := int(RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var primitives := int(RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	# Frame time over 30 quiet frames, after the scene has settled.
	var start := Time.get_ticks_usec()
	await _frames(30)
	var frame_ms := float(Time.get_ticks_usec() - start) / 30000.0
	var size := get_window().size
	var district := _lane.registry.get_bake_district()
	print("RELEASE METRIC %s viewport=%dx%d draw_calls=%d primitives=%d frame_ms=%.2f buildings=%d bake=%s" % [
		label, size.x, size.y, draw_calls, primitives, frame_ms, _lane.registry.get_count(),
		str(district.stats() if district != null else {})])


# --- mouse helpers -------------------------------------------------------------


func _click(plan: Vector2, plane_y: float = PLANE_Y) -> void:
	var pixel := _screen_at(plan, plane_y)
	await _motion(Vector2.ZERO, pixel, 0)
	await _button(pixel, true, MOUSE_BUTTON_MASK_LEFT)
	await _button(pixel, false, 0)


func _drag(from_plan: Vector2, to_plan: Vector2) -> void:
	var from_px := _screen_at(from_plan)
	var to_px := _screen_at(to_plan)
	await _motion(Vector2.ZERO, from_px, 0)
	await _button(from_px, true, MOUSE_BUTTON_MASK_LEFT)
	var middle := from_px.lerp(to_px, 0.5)
	await _motion(middle - from_px, middle, MOUSE_BUTTON_MASK_LEFT)
	await _motion(to_px - middle, to_px, MOUSE_BUTTON_MASK_LEFT)
	await _button(to_px, false, 0)


func _motion(relative: Vector2, position: Vector2, mask: int) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	motion.relative = relative
	motion.button_mask = mask
	Input.parse_input_event(motion)
	await _frames(1)


func _button(position: Vector2, pressed: bool, mask: int) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = pressed
	click.position = position
	click.global_position = position
	click.button_mask = mask
	click.factor = 1.0
	Input.parse_input_event(click)
	await _frames(1)


## Plan metres on a storey plane -> window pixels, through the Studio camera, the
## view host and the root stretch transform.
func _screen_at(plan: Vector2, plane_y: float = PLANE_Y) -> Vector2:
	var viewport_pos := _camera.unproject_position(Vector3(plan.x, plane_y, plan.y))
	var host_pos := _view_input.viewport_to_host(viewport_pos)
	var canvas_pos := _host.get_global_transform_with_canvas() * host_pos
	return get_tree().root.get_final_transform() * canvas_pos


# --- reporting -----------------------------------------------------------------


func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	if image == null:
		_check(false, "the viewport has an image for %s" % file_name)
		return
	var path := ProjectSettings.globalize_path(SHOT_DIR.path_join(file_name))
	_check(image.save_png(path) == OK, "saved %s" % file_name)


func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame


func _check(condition: bool, what: String) -> void:
	_checks += 1
	print("%s %03d  %s" % ["PASS" if condition else "FAIL", _checks, what])
	if not condition:
		_failures.append(what)


func _finish() -> void:
	if _lane != null:
		await _close_studio()
	for blueprint_id in _written_ids:
		BlueprintLibrary.delete_user(blueprint_id)
	for slot in [&"bc71_release_tower", &"bc71_release_growth"]:
		var path := "user://saves/%s.res" % String(slot)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if is_instance_valid(_main):
		if get_tree().current_scene == _main:
			get_tree().current_scene = null
		_main.queue_free()
	await _frames(3)
	print("release acceptance: %d checks, %d failures" % [_checks, _failures.size()])
	for failure in _failures:
		printerr("FAIL  ", failure)
	get_tree().quit(0 if _failures.is_empty() else 1)
