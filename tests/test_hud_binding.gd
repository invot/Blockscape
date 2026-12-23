extends "res://tests/TestCase.gd"
## P1.5 — HUD binding (lane H).
##
## What this file guards, in the prompt pack's order:
##   1. the flyout is data (FlyoutContent) per mode, with no system preload and the
##      ADR-018 community shape;
##   2. vitals read EconomyManager/GameClock and the five meters animate, never snap;
##   3. the minimap draws parcels, road centrelines, contours and the frustum from a
##      null-safe snapshot, refreshes at 12 Hz and pans the camera on drag;
##   4. the inspector is generic (three tones, two actions) and clamps to the screen;
##   5. every config intent lands in the one ConfigSheet with all four control kinds.

const VIEWPORT := Vector2(1280, 720)
const HUD_SCENE := "res://ui/HUDRoot.tscn"

var _hud: HUDRoot = null
var _seen_actions: Array[StringName] = []
var _camera_moves: Array[Vector2] = []


# --- fakes ------------------------------------------------------------------

class FakeParcel:
	extends RefCounted
	var zone: StringName
	var polygon: PackedVector2Array

	func _init(zone_id: StringName, outline: PackedVector2Array) -> void:
		zone = zone_id
		polygon = outline


class FakeProfile:
	extends RefCounted
	var profile_id := &"avenue"
	var display_name := "Avenue"


class FakeRoadSegment:
	extends RefCounted
	var profile: Variant = null
	var control_points := PackedVector3Array()


class FakeParcelService:
	extends RefCounted
	var parcels: Array = []

	func get_parcels() -> Array:
		return parcels


class FakeRegistry:
	extends RefCounted
	var types: Array[StringName] = []

	func get_types() -> Array[StringName]:
		return types

	func get_instance_count() -> int:
		return 3


class FakeCentroidInspectable:
	extends RefCounted

	func get_inspect_rows() -> Array:
		return []

	func get_centroid() -> Vector2:
		return Vector2(12, -8)


class FakeInspectNode:
	extends Node3D

	func get_inspect_rows() -> Array:
		return [{"label": "Node", "value": "here"}]


class FakePlacedInspectable:
	extends RefCounted
	var transform := Transform3D(Basis.IDENTITY, Vector3(3, 4, 5))

	func get_inspect_rows() -> Array:
		return []


class FakeInspectable:
	extends RefCounted
	var schema: Dictionary = {}

	func get_inspect_title() -> String:
		return "Corner shop"

	func get_inspect_kind() -> StringName:
		return &"building"

	func get_inspect_rows() -> Array:
		return [
			{"label": "Value", "value": "§ 12,000", "tone": 1},
			{"label": "Zoning", "value": "Commercial", "tone": 2},
			{"label": "Overcrowded", "value": "Yes", "tone": 3},
		]

	func get_inspect_actions() -> Array:
		var actions: Array = [
			{"id": &"upgrade", "label": "Upgrade"},
			{"id": &"demolish", "label": "Demolish"},
		]
		if not schema.is_empty():
			(actions[0] as Dictionary)["schema"] = schema
		return actions


class FakeCamera:
	extends Camera3D
	var focus := Vector3.ZERO
	var yaw := 30.0
	var pitch := -45.0
	var elevation := 50.0

	func set_view(value: Vector3, _new_yaw: float, _new_pitch: float, _new_elevation: float) -> void:
		focus = value

	func get_focus() -> Vector3:
		return focus

	func get_yaw_degrees() -> float:
		return yaw

	func get_pitch_degrees() -> float:
		return pitch

	func get_elevation() -> float:
		return elevation


class FakeEconomyService:
	extends RefCounted
	signal insolvency_started(report: Dictionary)
	var report: Dictionary = {}
	var loans: Array = []

	func get_last_report() -> Dictionary:
		return report

	func get_current_report() -> Dictionary:
		return report

	func get_loan_options() -> Array:
		return loans


class FakeScenarioDef:
	extends RefCounted
	var id := &"riverside"
	var name := "Riverside Renewal"
	var stub := false


class FakeScenarioService:
	extends RefCounted

	func get_active_def() -> Object:
		return FakeScenarioDef.new()

	func get_catalog() -> Array:
		return [FakeScenarioDef.new()]

	func get_objective_count() -> int:
		return 2

	func get_completed_count() -> int:
		return 1

	func get_objective_rows() -> Array:
		return [
			{"label": "Plant 12 trees", "progress": 0.5, "completed": false},
			{"label": "Open the park", "progress": 1.0, "completed": true},
		]

	func is_scenario_complete() -> bool:
		return false

	func start_scenario(scenario_id: StringName) -> bool:
		return scenario_id == &"riverside"

	func start_sandbox(_infinite: bool, _generated: bool) -> bool:
		return true


# --- 1. flyout content is data ---------------------------------------------

func test_build_flyout_lists_the_build_tools_from_data() -> void:
	var context := {
		"road_profiles": [{"id": &"local", "segments": 3}, {"id": &"arterial", "segments": 1}],
		"road_segment_count": 4,
		"building_count": 7,
		"building_types": [&"house_small", &"shop"],
		"parcel_count": 0,
		"zones": [],
		"population": 12,
	}
	var tabs := FlyoutContent.tabs_for(&"build", context)
	# Roads and Detailing moved to Landscape mode (user decision 2026-12-10).
	check_eq(tabs.size(), 1, "build has one Tools tab")
	if tabs.is_empty():
		return
	var tools: Array = tabs[0]["rows"] as Array
	check_eq(tools.size(), 6, "four tiles and two stats")
	var ids: Array[StringName] = []
	for row in tools:
		if row is Dictionary and (row as Dictionary).has("id"):
			ids.append(StringName(str((row as Dictionary)["id"])))
	for wanted in [&"buildings", &"studio", &"bulldoze", &"lots"]:
		check_true(ids.has(wanted), "build tools include %s" % wanted)
	check_false(ids.has(&"lots_tool"), "the Lots tile moved to Community > Communities (HV0.1)")
	for moved in [&"roads", &"detailing"]:
		check_false(ids.has(moved), "%s is in Landscape, not Build" % moved)
	var studio_tile: Dictionary = {}
	for row in tools:
		if row is Dictionary and StringName(str((row as Dictionary).get("id", ""))) == &"studio":
			studio_tile = row
	check_eq(
		StringName(str(studio_tile.get("action", ""))),
		FlyoutContent.launch_action_id(&"edit_shell"),
		"the Studio tile launches the builder"
	)
	var moved_lots: Dictionary = {}
	for tab in FlyoutContent.tabs_for(&"community", context):
		if StringName(str((tab as Dictionary).get("id", &""))) != &"communities":
			continue
		for row in (tab as Dictionary).get("rows", []) as Array:
			if row is Dictionary and StringName(str((row as Dictionary).get("id", ""))) == &"lots_tool":
				moved_lots = row
	check_eq(
		StringName(str(moved_lots.get("action", ""))),
		&"tool:parcel",
		"the Lots tile lives in Community > Communities and arms the tool"
	)
	check_false(moved_lots.has("schema"), "and opens no sheet of its own")
	check_eq(FlyoutContent.tool_action_id(&"parcel"), &"tool:parcel", "the id is derivable from the tool's own id")
	var bulldoze: Dictionary = {}
	for row in tools:
		if row is Dictionary and StringName(str((row as Dictionary).get("id", ""))) == &"bulldoze":
			bulldoze = row
	check_eq(StringName(str(bulldoze.get("action", ""))), &"tool:demolish", "the Bulldoze tile arms the demolish tool")
	var roads_row: Dictionary = tools[0] as Dictionary
	check_eq(StringName(str(roads_row.get("id", ""))), &"buildings", "first tile is Buildings")
	check_eq(
		(roads_row.get("schema", {}) as Dictionary).get("fields", []).size(),
		3,
		"the Buildings tile carries its schema"
	)
	var building_kinds: Array = ((roads_row["schema"] as Dictionary)["fields"] as Array)[0]["options"]
	check_eq(building_kinds.size(), 2, "the Buildings chips come from the registry's type ids")
	check_eq(StringName(str((building_kinds[0] as Dictionary)["id"])), &"house_small", "first registry type")
	check_eq(StringName(str((building_kinds[1] as Dictionary)["id"])), &"shop", "second registry type")

	# The pure builder must work with no autoload data at all: an empty context is
	# every value a missing Wave-1 service produces.
	var empty := FlyoutContent.tabs_for(&"build", {})
	check_eq((empty[0]["rows"] as Array).size(), 6, "an empty context still builds six rows")
	var no_community := FlyoutContent.tabs_for(&"build", {"community_count": 0})
	check_eq(
		StringName(str(((no_community[0]["rows"] as Array)[0] as Dictionary).get("kind", ""))),
		&"note",
		"with no community the Build drawer says where lots may go"
	)

	var source := FileAccess.get_file_as_string("res://ui/flyout/flyout_content.gd")
	check_false(source.contains("preload("), "flyout content preloads nothing")
	check_false(source.contains("res://systems/"), "flyout content imports no system")

	var defaults := FlyoutContent.tabs_for(&"build", {})
	var default_kinds: Array = (((defaults[0]["rows"] as Array)[0] as Dictionary)["schema"] as Dictionary)["fields"][0]["options"]
	check_eq(default_kinds.size(), 4, "an empty registry falls back to the four stock types")


func test_the_community_sheet_lots_tile_asks_for_the_tool() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var flyout := hud.get_flyout()
	# HV0.1: the Lots tile is a Community > Communities row. Show that tab alone, so
	# the finder does not depend on which tab the drawer activates first.
	var communities: Array = []
	for tab in FlyoutContent.tabs_for(&"community", FlyoutContent.current_context()):
		if StringName(str((tab as Dictionary).get("id", &""))) == &"communities":
			communities.append(tab)
	flyout.open_with(&"community")
	flyout.set_tabs(communities)
	var tile := _find_of_type(flyout, "ToolTile", &"lots_tool")
	check_true(tile != null, "the Community > Communities sheet has a Lots tile")
	if tile == null:
		_free_hud()
		return
	_seen_actions.clear()
	EventBus.action_requested.connect(_record_action)
	var lots_tile := tile as ToolTile
	check_eq(lots_tile.tooltip_text, "Draw, select and erase parcels", "the tile explains itself on hover")
	lots_tile.pressed.emit(lots_tile.id)
	var expected: Array[StringName] = [&"tool:parcel"]
	check_eq(_seen_actions, expected, "pressing it asks the owning lane for the Lots tool")
	check_false(flyout.is_open(), "and the sheet closes so the pointer has the world")
	EventBus.action_requested.disconnect(_record_action)
	_free_hud()


func test_the_build_sheet_studio_tile_requests_the_builder() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var flyout := hud.get_flyout()
	flyout.open_with(&"build")
	# Build > Build your own, once a lot exists.
	flyout.set_tree(FlyoutContent.tree_for(&"build", {"community_count": 1, "parcel_count": 1}))
	flyout.select_tab(&"design")
	var tile := _find_of_type(flyout, "ToolTile", &"studio") as ToolTile
	check_true(tile != null, "the Build sheet has a Studio tile")
	if tile == null:
		_free_hud()
		return
	_seen_actions.clear()
	EventBus.action_requested.connect(_record_action)
	check_eq(tile.tooltip_text, "Place blocks and watch windows, doors and roofs appear", "the tile explains itself on hover")
	tile.pressed.emit(tile.id)
	var expected: Array[StringName] = [&"edit_shell"]
	check_eq(_seen_actions, expected, "pressing it asks for the builder")
	check_false(flyout.is_open(), "and the sheet closes so the studio is visible")
	EventBus.action_requested.disconnect(_record_action)
	_free_hud()


## BC6.3 fix (F2): the Community row and the approved action must work before the
## Studio has ever opened. HUDRoot owns exactly one mount.
func test_hudroot_mounts_the_pool_host_before_any_studio() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var host := BuildingPoolHost.find_registered()
	check_true(host != null, "HUDRoot mounts the Allowed Pool host")
	if host == null:
		_free_hud()
		return
	check_false(host.is_open(), "the pool starts closed and inert")
	EventBus.action_requested.emit(&"building_pool", null)
	check_true(host.is_open(), "the approved action opens it without a Studio session")
	host.close_pool()
	check_false(host.is_open(), "and it closes again")
	_free_hud()
	check_true(BuildingPoolHost.find_registered() == null, "freeing the HUD releases the pool host")


func test_community_flyout_is_parcel_derived_and_adr_018() -> void:
	var zones: Array = [
		{"id": &"commercial", "count": 2, "area_m2": 1432.0},
		{"id": &"residential", "count": 5, "area_m2": 9876.0},
	]
	var context := {
		"zones": zones,
		"parcel_count": 7,
		"population": 84,
		"road_profiles": [],
		"road_segment_count": 0,
		"building_count": 0,
	}
	var tabs := FlyoutContent.tabs_for(&"community", context)
	# Terraform moved to Landscape; Communities is the zoning tab (2026-12-10).
	check_eq(tabs.size(), 3, "community has District, Communities and Zones")
	var district: Array = tabs[0]["rows"] as Array
	check_eq(district.size(), 6, "two stats, three policy cards and the Allowed pool")
	var community_ids: Array[StringName] = []
	for row in tabs[1]["rows"] as Array:
		community_ids.append(StringName(str((row as Dictionary).get("id", ""))))
	check_true(community_ids.has(&"community_zone"), "the Communities tab zones a community")
	var text := JSON.stringify(district + (tabs[2]["rows"] as Array))
	for forbidden in ["Subdivision", "Shopping", "Amenit"]:
		check_false(text.contains(forbidden), "ADR-018 keeps %s out of community" % forbidden)
	var titles: Array[String] = []
	for row in district:
		titles.append(String((row as Dictionary).get("title", (row as Dictionary).get("label", ""))))
	for wanted in ["Finances", "Local laws", "HOA rules", "Allowed pool"]:
		check_true(titles.has(wanted), "community offers %s" % wanted)
	check_false(titles.has("Terraform"), "Terraform lives in Landscape now")
	# BC6.3 fix (F1): the row must carry the approved action, not a lookalike id.
	var pool_row: Dictionary = {}
	for row in district:
		if StringName(str((row as Dictionary).get("id", ""))) == &"building_pool":
			pool_row = row as Dictionary
	check_true(not pool_row.is_empty(), "the district tab has an Allowed pool row")
	check_eq(
		StringName(str(pool_row.get("action", ""))),
		FlyoutContent.launch_action_id(&"building_pool"),
		"the row launches the approved building_pool action"
	)

	var grouped: Array = tabs[2]["rows"] as Array
	check_eq(grouped.size(), 2, "one row per parcel zone")
	check_true(
		String((grouped[0] as Dictionary).get("value", "")).contains("1,432"),
		"zone areas use the one grouping rule"
	)

	var empty := FlyoutContent.tabs_for(&"community", {"zones": []})
	check_eq((empty[2]["rows"] as Array).size(), 1, "no parcels means one note row")
	check_eq(
		StringName(str(((empty[2]["rows"] as Array)[0] as Dictionary).get("kind", ""))),
		&"note",
		"the empty zones tab explains itself"
	)


func test_data_flyout_waits_for_wave_3() -> void:
	# UX2.5 handoff: a provider-less overlay is absent (no disabled "No data yet"
	# tile, no Wave-3/0.2 note); when none is live the tab carries one empty note.
	var disabled := FlyoutContent.tabs_for(&"data", {
		"overlays": [
			{"id": &"noise", "label": "Noise", "icon": &"ti-wave-sine", "available": false, "active": false},
		]
	})
	var rows: Array = disabled[0]["rows"]
	check_eq(rows.size(), 1, "no dead tile for an overlay without a provider")
	check_eq(StringName(str((rows[0] as Dictionary).get("kind", ""))), &"note", "one empty note row")
	check_eq(str((rows[0] as Dictionary).get("text", "")), "No overlays yet.", "the UX2.5 empty note")
	var empty := FlyoutContent.tabs_for(&"data", {"overlays": []})
	check_eq((empty[0]["rows"] as Array).size(), 1, "no overlays means one note row")
	check_eq(
		str((((empty[0]["rows"] as Array)[0]) as Dictionary).get("text", "")),
		"No overlays yet.", "an empty list shows the same note"
	)

	var enabled := FlyoutContent.tabs_for(&"data", {
		"overlays": [
			{"id": &"noise", "label": "Noise", "icon": &"ti-wave-sine", "available": false, "active": false},
			{"id": &"pollution", "label": "Pollution", "icon": &"ti-leaf", "available": true, "active": false},
		]
	})
	var live_rows: Array = enabled[0]["rows"]
	check_eq(live_rows.size(), 1, "an absent overlay is skipped and no note is added beside a live one")
	check_eq(StringName(str((live_rows[0] as Dictionary).get("id", ""))), &"pollution", "the live overlay is the only tile")
	check_true(bool((live_rows[0] as Dictionary).get("enabled", false)), "a provider enables its toggle")


# --- overlays: pollution reaches the world heatmap (FX5) --------------------

## FX5/F3b: lane M registers a `pollution` provider and F3's world layer draws it,
## but the HUD catalogue had no row, so no player path could switch it on. This test
## walks the whole path a click takes: catalogue row -> Data picker chip -> the real
## metrics provider -> the real world heatmap mesh -> the legend and the Data tile.
func test_the_data_picker_switches_pollution_on_the_world_heatmap() -> void:
	_reset_core()
	_clear_overlays()

	var spec := OverlayCatalog.spec(&"pollution")
	check_false(spec.is_empty(), "the catalogue has a pollution row")
	check_eq(String(spec.get("label", "")), "Pollution", "with the metric's own name")
	check_eq(StringName(spec.get("icon", &"")), &"ti-leaf", "and a glyph that exists")
	check_true(
		ResourceLoader.exists(Icons.ICON_DIR + "ti-leaf.svg"), "the leaf glyph is in the icon atlas"
	)
	check_eq(StringName(spec.get("group", &"")), OverlayCatalog.GROUP_INFO, "it groups with the metrics")
	check_true(OverlayCatalog.picker_ids().has(&"pollution"), "so the picker offers it")

	var packed := load("res://systems/metrics/MetricsRoot.tscn") as PackedScene
	check_true(packed != null, "the metrics lane root loads")
	if packed == null:
		return
	var lane_root := packed.instantiate() as MetricsRoot
	check_true(lane_root != null, "and instantiates as the lane root")
	if lane_root == null:
		return
	var root := get_tree_root()
	# The scene registers `&"metrics"` in _ready; keep what was there so this suite
	# cannot replace another fixture (ServiceLocator warns on a replacement).
	var previous_metrics := ServiceLocator.get_service(&"metrics")
	root.add_child(lane_root)
	check_true(OverlayService.has_provider(&"pollution"), "the lane registers a pollution provider")
	var provider := OverlayService.get_provider(&"pollution")
	check_true(provider != null, "the provider is reachable through the service")
	if provider == null:
		_release_metrics_root(lane_root, previous_metrics)
		return
	check_eq(String(provider.call("get_overlay_label")), "Pollution", "and calls itself Pollution")
	var renderer := lane_root.get_heatmap_overlay()
	check_true(renderer != null, "lane M's world heatmap layer is installed")
	if renderer == null:
		_release_metrics_root(lane_root, previous_metrics)
		return
	check_true(renderer.mesh == null, "it draws nothing before an overlay is on")

	# HUD v2: Data left the mode order, so no mode opens the top-right picker any more.
	# Wave 1's View panel owns it; until then the HUD carries the widget and a probe
	# drives it directly.
	GameState.set_mode(GameState.Mode.COMMUNITY)
	var hud := _make_hud()
	if hud == null:
		_release_metrics_root(lane_root, previous_metrics)
		return
	var picker := hud.get_overlay_picker()
	check_true(picker != null, "the HUD carries the overlay picker")
	if picker != null:
		picker.visible = true
	if picker == null:
		_free_hud()
		_release_metrics_root(lane_root, previous_metrics)
		return
	var chip := picker.get_chip(&"pollution")
	check_true(chip != null, "the panel has a pollution chip")
	if chip == null:
		_free_hud()
		_release_metrics_root(lane_root, previous_metrics)
		return
	check_false(chip.disabled, "the live provider enables the chip")
	check_eq(chip.text, "Pollution", "and the chip names the field")

	# One more info chip than before: the docked panel sizes to its own minimum, so
	# check the taller panel still stops above the bottom bar at the acceptance size.
	hud.layout_for_size(VIEWPORT)
	var picker_rect := picker.get_global_rect()
	var bar_rect := hud.get_bottom_bar().get_global_rect()
	check_true(
		picker_rect.end.y <= bar_rect.position.y + 0.01,
		"the taller picker clears the bottom bar (picker ends %.0f, bar starts %.0f)"
		% [picker_rect.end.y, bar_rect.position.y]
	)

	chip.button_pressed = true
	check_true(OverlayService.is_active(&"pollution"), "the chip switches pollution on")
	check_eq(renderer.get_active_id(), &"pollution", "the world layer follows the click")
	var heatmap := OverlayService.get_heatmap(&"pollution")
	check_true(heatmap != null, "the live provider answers a heatmap")
	check_eq(renderer.get_heatmap_texture(), heatmap, "the world layer samples that heatmap")
	check_true(renderer.mesh != null, "the district gets a mesh")
	if heatmap != null:
		check_eq(
			renderer.get_cell_count(),
			heatmap.get_width() * heatmap.get_height(),
			"one mesh cell per heatmap texel"
		)
		var middle_x := heatmap.get_width() >> 1
		var middle_y := heatmap.get_height() >> 1
		check_true(renderer.is_cell_drawn(middle_x, middle_y), "the middle of the district is painted")
		check_almost(
			renderer.get_cell_colour(middle_x, middle_y).a,
			WorldHeatmapOverlay.HEATMAP_ALPHA,
			0.001,
			"at the layer's 0.45 alpha"
		)
	check_eq(hud.get_overlay_legend().get_legend_text(), "Pollution", "the map legend names it")

	var tabs := FlyoutContent.data_tabs({"overlays": FlyoutContent.overlay_states()})
	var pollution_row: Dictionary = {}
	var rows: Array = (tabs[0] as Dictionary).get("rows", []) as Array
	for raw_row in rows:
		if raw_row is Dictionary and StringName(str((raw_row as Dictionary).get("id", ""))) == &"pollution":
			pollution_row = raw_row
	check_false(pollution_row.is_empty(), "the Data sheet lists pollution")
	check_true(bool(pollution_row.get("enabled", false)), "enabled while its provider is live")
	check_eq(StringName(pollution_row.get("icon", &"")), &"ti-leaf", "with the leaf icon")
	check_eq(
		StringName(str(pollution_row.get("action", ""))),
		FlyoutContent.overlay_action_id(&"pollution"),
		"and the tile toggles the overlay"
	)

	# The Data tile is the other player path: one press and the world clears.
	hud.get_flyout().action_requested.emit(FlyoutContent.overlay_action_id(&"pollution"))
	check_false(OverlayService.is_active(&"pollution"), "the Data tile switches it off again")
	check_true(renderer.mesh == null, "and the world layer clears")
	check_eq(renderer.get_active_id(), &"", "with no overlay reported as drawn")

	GameState.set_mode(GameState.Mode.COMMUNITY)
	_free_hud()
	_release_metrics_root(lane_root, previous_metrics)
	_clear_overlays()


func test_settings_flyout_has_the_game_cards_and_game_actions() -> void:
	var tabs := FlyoutContent.tabs_for(&"settings", {})
	check_eq(tabs.size(), 4, "settings is Game plus three music tabs")
	var rows: Array = tabs[0]["rows"] as Array
	check_eq(rows.size(), 5, "Graphics, Sound, Music volume, Difficulty, Game")
	check_eq(String((rows[0] as Dictionary).get("title", "")), "Graphics", "first card")
	check_eq(String((rows[2] as Dictionary).get("title", "")), "Music volume", "volume card")
	var actions: Array = (rows[4] as Dictionary).get("actions", []) as Array
	check_eq(actions.size(), 4, "Save, Load, Quit to menu, Quit to desktop")
	var ids: Array[StringName] = []
	for action in actions:
		ids.append(StringName(str((action as Dictionary).get("id", ""))))
	for wanted in [&"save", &"load", &"quit_menu", &"quit_desktop"]:
		check_true(ids.has(wanted), "Game card offers %s" % wanted)


func test_world_read_groups_zones_and_reads_geometry() -> void:
	var square := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)
	])
	var big := PackedVector2Array([
		Vector2(0, 0), Vector2(20, 0), Vector2(20, 10), Vector2(0, 10)
	])
	var parcels: Array = [
		FakeParcel.new(&"residential", square),
		FakeParcel.new(&"residential", big),
		FakeParcel.new(&"commercial", square),
	]
	var groups := WorldRead.zone_groupings(parcels)
	check_eq(groups.size(), 2, "two zones")
	check_eq(StringName(str(groups[0].get("id", ""))), &"commercial", "groups sort by zone id")
	check_eq(int(groups[0].get("count", 0)), 1, "one commercial parcel")
	check_almost(float(groups[1].get("area_m2", 0.0)), 300.0, 0.01, "residential area sums")
	check_eq(int(groups[1].get("count", 0)), 2, "two residential parcels")
	check_eq(WorldRead.to_point(Vector3(4, 9, -3)), Vector2(4, -3), "XZ projection drops Y")
	check_eq(
		WorldRead.segment_polyline({"a": Vector2(-5, 0), "b": Vector2(5, 0)}),
		PackedVector2Array([Vector2(-5, 0), Vector2(5, 0)]),
		"a chord is a two-point centreline"
	)


func test_real_parcels_bind_zones_and_registry_types() -> void:
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.unregister(&"buildings")
	var commercial := ZoneParcel.new()
	commercial.id = &"lot_c"
	commercial.zone = ZoneParcel.Zone.COMMERCIAL
	commercial.assign_polygon(PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)
	]))
	var park := ZoneParcel.new()
	park.id = &"lot_p"
	park.zone = ZoneParcel.Zone.PARK
	park.assign_polygon(PackedVector2Array([
		Vector2(20, 0), Vector2(40, 0), Vector2(40, 10), Vector2(20, 10)
	]))
	var service := FakeParcelService.new()
	service.parcels = [commercial, park]
	ServiceLocator.register(&"parcels", service)
	var registry := FakeRegistry.new()
	registry.types = [&"house_small", &"shop"]
	ServiceLocator.register(&"buildings", registry)

	check_eq(WorldRead.parcel_zone(commercial), &"commercial", "the int enum maps to its zone id")
	check_eq(WorldRead.parcel_zone(park), &"park", "park parcels keep park")
	check_eq(WorldRead.zone_id_for_index(ZoneParcel.Zone.INDUSTRIAL), &"industrial", "enum order matches")
	check_eq(WorldRead.zone_id_for_index(99), &"unzoned", "an out-of-range enum is unzoned")
	check_eq(WorldRead.building_types(), registry.types, "registry type ids reach the HUD")

	var context := FlyoutContent.current_context()
	var zone_rows: Array = FlyoutContent.tabs_for(&"community", context)[2]["rows"] as Array
	check_eq(zone_rows.size(), 2, "two real zone groupings")
	var labels: Array[String] = []
	for row in zone_rows:
		labels.append(String((row as Dictionary).get("label", "")))
	check_true(labels.has("Commercial"), "commercial is named, not numbered")
	check_true(labels.has("Park"), "park is named")
	for label in labels:
		check_false(label.is_valid_int(), "no enum index leaks into the UI: %s" % label)

	var build_rows: Array = FlyoutContent.tabs_for(&"build", context)[0]["rows"] as Array
	var kinds: Array = ((build_rows[1] as Dictionary)["schema"] as Dictionary)["fields"][0]["options"]
	check_eq(kinds.size(), 2, "the Buildings tile follows the registry")

	var snapshot := MiniMapSnapshot.gather(Rect2(-200, -200, 400, 400))
	check_eq(snapshot.get_parcel_count(), 2, "both real parcels reach the minimap")
	if snapshot.get_parcel_count() == 2:
		var commercial_color: Color = snapshot.parcels[0]["color"]
		check_eq(StringName(str(snapshot.parcels[0]["zone"])), &"commercial", "snapshot keeps the zone")
		check_almost(commercial_color.a, 0.7, 0.001, "minimap parcels stay translucent")
		check_eq(
			commercial_color.to_html(false),
			WorldRead.zone_color(&"commercial").to_html(false),
			"the minimap uses the zone colour"
		)
		check_ne(commercial_color, snapshot.parcels[1]["color"], "two zones are two colours")

	var root := get_tree_root()
	if root != null:
		var view := MiniMapView.new()
		root.add_child(view)
		view.size = Vector2(76, 76)
		view.refresh_world()
		check_eq(view.get_snapshot().get_parcel_count(), 2, "the view reads the registered service")
		check_eq(view.build_render_model(Vector2(76, 76)).parcels.size(), 2, "both parcels draw")
		view.free()

	ServiceLocator.unregister(&"parcels", service)
	ServiceLocator.unregister(&"buildings", registry)


func test_inspector_anchor_shapes() -> void:
	var centroid := FakeCentroidInspectable.new()
	check_eq(InspectorCard.world_anchor_for(centroid), Vector3(12, 0, -8), "a centroid becomes a world point")
	var placed := FakePlacedInspectable.new()
	check_eq(InspectorCard.world_anchor_for(placed), Vector3(3, 4, 5), "a transform origin anchors a building")
	var parcel := ZoneParcel.new()
	parcel.assign_polygon(PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)
	]))
	check_eq(InspectorCard.world_anchor_for(parcel), Vector3(5, 0, 5), "a parcel anchors at its centroid")
	check_eq(InspectorCard.world_anchor_for(RefCounted.new()), Vector3.INF, "no shape means no anchor")


func test_hud_format_groups_counts() -> void:
	check_eq(HudFormat.format_grouped(0), "0", "zero")
	check_eq(HudFormat.format_grouped(999), "999", "below a thousand")
	check_eq(HudFormat.format_grouped(1000), "1,000", "one thousand")
	check_eq(HudFormat.format_grouped(1234), "1,234", "grouped")
	check_eq(HudFormat.format_grouped(1_234_567), "1,234,567", "two groups")
	check_eq(HudFormat.format_grouped(-1234), "-1,234", "negative keeps its sign")


# --- 2. minimap -------------------------------------------------------------

func test_road_segments_bind_profiles_and_centrelines() -> void:
	var segment := FakeRoadSegment.new()
	var avenue := FakeProfile.new()
	segment.profile = avenue
	segment.control_points = PackedVector3Array([
		Vector3(-20, 0, 0), Vector3(0, 0, 10), Vector3(20, 0, 0)
	])
	check_eq(
		WorldRead.segment_polyline(segment),
		PackedVector2Array([Vector2(-20, 0), Vector2(0, 10), Vector2(20, 0)]),
		"control_points become a plan centreline"
	)
	var grouped := WorldRead.group_road_profiles([segment, segment])
	check_eq(grouped.size(), 1, "both segments share one profile")
	check_eq(StringName(str(grouped[0]["id"])), &"avenue", "RoadProfile.profile_id is the group id")
	check_eq(String(grouped[0]["label"]), "Avenue", "RoadProfile.display_name is the label")
	check_eq(int(grouped[0]["segments"]), 2, "segment count")

	var snapshot := MiniMapSnapshot.build(
		Rect2(-200, -200, 400, 400), [], [segment, segment], PackedVector2Array()
	)
	check_eq(snapshot.get_road_count(), 4, "two three-point segments make four chords")
	var model := MiniMapRenderModel.build(
		snapshot, Rect2(-200, -200, 400, 400), Vector2(76, 76), PackedVector2Array()
	)
	check_eq(model.road_line_count(), 4, "the centreline layer draws")

	var catalog: Array = [
		{"id": &"street", "label": "Street"},
		{"id": &"avenue", "label": "Avenue"},
	]
	# Roads are picked from Landscape's thumbnail grid now (2026-12-10): one row
	# per type and width, each arming the road tool with that cross-section.
	var picker: Array = [
		{"id": &"street", "type": "Street", "width_label": "Standard", "profile": {}},
		{"id": &"avenue", "type": "Avenue", "width_label": "Standard", "profile": {}},
	]
	var tabs := FlyoutContent.tabs_for(&"landscape", {
		"road_picker": picker,
		"road_picked": &"avenue",
		"road_segment_count": 2,
	})
	var road_rows: Array = tabs[0]["rows"] as Array
	check_eq(road_rows.size(), 2, "one thumbnail per picker variant")
	check_eq(StringName(str((road_rows[1] as Dictionary).get("kind", ""))), &"road_thumb", "the rows are thumbnails")
	check_eq(String((road_rows[1] as Dictionary).get("label", "")), "Avenue Standard", "the thumbnail names type and width")
	check_eq(
		StringName(str((road_rows[1] as Dictionary).get("action", ""))),
		StringName(FlyoutContent.ROAD_PICK_PREFIX + "avenue"),
		"a thumbnail asks for its variant"
	)
	check_true(bool((road_rows[1] as Dictionary).get("active", false)), "the picked variant is highlighted")
	check_false(bool((road_rows[0] as Dictionary).get("active", true)), "the others are not")

	# The shared road-profile sheet still offers the whole catalogue.
	var schema: Dictionary = ConfigSchemas.road_profile(&"avenue", catalog)
	var profile_field: Dictionary = (schema["fields"] as Array)[0]
	var options: Array = profile_field["options"] as Array
	check_eq(options.size(), catalog.size(), "the whole library catalogue is offered")
	var option_ids: Array[StringName] = []
	for option in options:
		option_ids.append(StringName(str((option as Dictionary)["id"])))
	check_true(option_ids.has(&"avenue"), "the used profile is one of them")
	check_true(option_ids.has(&"street"), "an unused profile can still be chosen")
	var selected: Array[StringName] = [&"avenue"]
	check_eq(profile_field["value"], selected, "the clicked profile is pre-selected")

	# With no library at all the sheet still opens, just without profile chips.
	var bare := ConfigSchemas.road_profile()
	check_eq((bare["fields"] as Array).size(), 2, "no catalogue offers no profile chips")
	check_eq(
		StringName(str(((bare["fields"] as Array)[0] as Dictionary)["id"])),
		&"lane_width",
		"the rest of the sheet stays"
	)
	check_eq((ConfigSchemas.for_id(&"road_profile")["fields"] as Array).size(), 2, "the id fallback stays chip-less")
	check_eq(
		(ConfigSchemas.for_id(&"road_profile", "Road profile", catalog)["fields"] as Array).size(),
		3,
		"the id fallback offers chips when its caller has the catalogue"
	)

	# A used profile whose library entry is gone is still selectable.
	var gone := ConfigSchemas.road_profile(&"removed", catalog)
	var gone_field: Dictionary = (gone["fields"] as Array)[0]
	check_eq(
		StringName(str(((gone_field["options"] as Array)[0] as Dictionary)["id"])),
		&"removed",
		"a profile missing from the catalogue is prepended"
	)
	var gone_selected: Array[StringName] = [&"removed"]
	check_eq(gone_field["value"], gone_selected, "and stays selected")

	var stock := ConfigSchemas.road_profile(&"", catalog)
	var stock_field: Dictionary = (stock["fields"] as Array)[0]
	check_eq(
		StringName(str(((stock_field["options"] as Array)[0] as Dictionary)["id"])),
		&"street",
		"the first library profile is the default"
	)
	var stock_selected: Array[StringName] = [&"street"]
	check_eq(stock_field["value"], stock_selected, "street is the default profile")

	# The catalogue is the only source: a custom-only library offers exactly that
	# chip, so no stock id list can hide behind the schema.
	var custom := ConfigSchemas.road_profile(&"", [{"id": &"festival", "label": "Festival Avenue"}])
	var custom_options: Array = ((custom["fields"] as Array)[0] as Dictionary)["options"] as Array
	check_eq(custom_options.size(), 1, "no stock ids are appended to the catalogue")
	check_eq(StringName(str((custom_options[0] as Dictionary)["id"])), &"festival", "the custom id survives")
	check_eq(
		String((custom_options[0] as Dictionary)["label"]), "Festival Avenue", "the library's name is the chip"
	)


func test_road_profile_catalog_comes_from_the_live_library() -> void:
	# A custom profile flows through the pure reader untouched: the catalogue is the
	# library's own list, not a filtered stock set.
	var custom := FakeProfile.new()
	custom.profile_id = &"festival"
	custom.display_name = "Festival Avenue"
	var catalog := WorldRead.profile_catalog_from([custom, FakeProfile.new()])
	check_eq(catalog.size(), 2, "both profiles are catalogued")
	check_eq(StringName(str(catalog[0]["id"])), &"festival", "library order is kept")
	check_eq(String(catalog[0]["label"]), "Festival Avenue", "the profile's display_name is the label")
	check_eq(String(catalog[1]["label"]), "Avenue", "a built-in keeps its own name")
	check_eq(WorldRead.profile_catalog_from({}).size(), 0, "a dictionary is no catalogue")
	check_eq(WorldRead.profile_catalog_from(null).size(), 0, "no library means no entries")
	check_eq(
		WorldRead.profile_catalog_from([FakeProfile.new(), FakeProfile.new()]).size(),
		1,
		"a duplicated profile id is catalogued once"
	)
	var no_id := FakeProfile.new()
	no_id.profile_id = &""
	check_eq(WorldRead.profile_catalog_from([no_id]).size(), 0, "an entry without a profile id is skipped")

	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return

	# The real lane root owns the real library: the HUD finds it from the facade's
	# network, and the labels are the library's, not a copy kept in ui/.
	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	check_true(packed != null, "the road lane root loads")
	if packed == null:
		return
	var road_root := packed.instantiate()
	root.add_child(road_root)
	var library := WorldRead.road_profile_library()
	check_true(library != null, "the library is reachable from the network")
	var listed: Variant = WorldRead.read_member(library, ["get_profiles"])
	check_true(listed is Array, "the library lists its profiles")
	# user://profiles/ legitimately adds profiles on a developer's machine, so the
	# expected size comes from the library, never from a literal: this test must not
	# depend on who has saved what.
	var expected: int = (listed as Array).size() if listed is Array else 0
	check_true(expected >= 6, "the six built-in profiles are loaded")
	var live := WorldRead.road_profile_catalog()
	check_eq(live.size(), expected, "every library profile reaches the HUD")
	var labels := {}
	for entry in live:
		labels[StringName(str(entry["id"]))] = String(entry["label"])
	var builtin_names := {
		&"street": "Street",
		&"avenue": "Avenue",
		&"boulevard": "Boulevard",
		&"lane": "Rural Lane",
		&"walkway": "Pedestrian Path",
		&"bike": "Bike Path",
	}
	for id in builtin_names:
		check_eq(String(labels.get(id, "")), String(builtin_names[id]), "%s carries its library name" % id)

	var context := FlyoutContent.current_context()
	check_eq(
		(context["road_profile_catalog"] as Array).size(), expected, "the live context carries the catalogue"
	)
	# Thirteen since CP2.3 appended the Alley variant to the library's picker rows.
	check_eq((context["road_picker"] as Array).size(), 13, "the live context carries the thirteen road thumbnails")
	var schema: Dictionary = ConfigSchemas.road_profile(&"", context["road_profile_catalog"] as Array)
	var options: Array = (schema["fields"] as Array)[0]["options"]
	check_eq(options.size(), expected, "the Roads sheet offers the whole library")
	var option_labels: Array[String] = []
	for option in options:
		option_labels.append(String((option as Dictionary)["label"]))
	check_true(option_labels.has("Rural Lane"), "a chip carries the library's name")
	check_true(option_labels.has("Boulevard"), "and an unused profile is still offered")

	# The last hop: the live catalogue mounts as real chips in the one sheet.
	var sheet := ConfigSheet.new()
	root.add_child(sheet)
	sheet.setup(schema)
	check_eq(sheet.get_kind(&"profile"), &"chips", "the catalogue mounts as chips")
	var first: Array[StringName] = [StringName(str((options[0] as Dictionary)["id"]))]
	check_eq(sheet.get_values()[&"profile"], first, "the first library profile is selected")
	sheet.free()

	# A schema-less intent still gets the live catalogue through the HUD's fallback.
	_reset_core()
	var hud := _make_hud()
	if hud != null:
		hud.get_flyout().config_requested.emit(&"road_profile", "Road profile", {})
		var modal := hud.get_modal_host()
		check_true(modal.is_open(), "a schema-less road-profile intent opens the sheet")
		var live_sheet := modal.get_config_sheet()
		check_true(live_sheet != null, "the sheet is mounted")
		if live_sheet != null:
			check_eq(live_sheet.get_field_count(), 3, "the fallback still offers every library profile")
		modal.close()
		_free_hud()

	road_root.free()
	check_true(WorldRead.road_profile_library() == null, "freeing the lane root drops the library")


func test_minimap_snapshot_and_render_model() -> void:
	var parcel := FakeParcel.new(&"residential", PackedVector2Array([
		Vector2(-200, -200), Vector2(200, -200), Vector2(200, 200), Vector2(-200, 200)
	]))
	var snapshot := MiniMapSnapshot.build(
		Rect2(-200, -200, 400, 400),
		[parcel],
		[{"a": Vector2(-200, 0), "b": Vector2(200, 0)}],
		PackedVector2Array([Vector2(-100, -100), Vector2(0, -100)])
	)
	check_eq(snapshot.get_parcel_count(), 1, "one parcel")
	check_eq(snapshot.get_road_count(), 1, "one road chord")
	check_eq(snapshot.get_contour_segment_count(), 1, "one contour segment")
	check_almost(float((snapshot.parcels[0]["color"] as Color).a), 0.7, 0.001, "parcels are translucent")
	check_false(snapshot.is_empty(), "the snapshot is not empty")

	var model := MiniMapRenderModel.build(
		snapshot,
		Rect2(-200, -200, 400, 400),
		Vector2(76, 76),
		PackedVector2Array([
			Vector2(-100, -100), Vector2(100, -100), Vector2(100, 100), Vector2(-100, 100)
		])
	)
	check_eq(model.parcels.size(), 1, "one mapped parcel")
	check_eq(model.road_line_count(), 1, "one mapped road")
	check_eq(model.contour_line_count(), 1, "one mapped contour")
	check_true(model.has_camera, "a four-point quad is a camera")
	check_eq(model.frustum.size(), 1, "the frustum clips to the minimap")
	check_true(model.grid.size() > 0, "the grid always draws")
	check_eq(MiniMapRenderModel.map_point(snapshot.bounds, Rect2(6, 6, 64, 64), Vector2(-200, -200)), Vector2(6, 6), "top-left")
	check_eq(MiniMapRenderModel.map_point(snapshot.bounds, Rect2(6, 6, 64, 64), Vector2(200, 200)), Vector2(70, 70), "bottom-right")
	check_eq(
		MiniMapRenderModel.map_point(snapshot.bounds, Rect2(6, 6, 64, 64), Vector2(300, -300)),
		Vector2(70, 6),
		"out-of-bounds geometry clamps inside the map"
	)

	var empty := MiniMapRenderModel.build(
		MiniMapSnapshot.new(), Rect2(-200, -200, 400, 400), Vector2(76, 76), PackedVector2Array()
	)
	check_true(empty.parcels.is_empty() and empty.roads.is_empty(), "an empty snapshot maps nothing")
	check_false(empty.has_camera, "three or fewer frustum points draw no quad")


func test_minimap_contours_from_a_ramp_grid() -> void:
	var bounds := Rect2(0, 0, 20, 20)
	var ramp := PackedFloat32Array([0.0, 5.0, 10.0, 5.0, 10.0, 15.0, 10.0, 15.0, 20.0])
	var segments := MiniMapSnapshot.contours_from_grid(ramp, 3, 3, bounds, 10.0, 5.0)
	check_true(segments.size() > 0, "a ramp produces contours")
	check_eq(segments.size() % 2, 0, "contours are segment pairs")
	for point in segments:
		check_true(bounds.grow(0.01).has_point(point), "every contour point stays on the map")

	var flat := PackedFloat32Array([3.0, 3.0, 3.0, 3.0, 3.0, 3.0, 3.0, 3.0, 3.0])
	check_eq(
		MiniMapSnapshot.contours_from_grid(flat, 3, 3, bounds, 10.0, 5.0).size(),
		0,
		"a flat district has no contours"
	)
	check_eq(MiniMapSnapshot.contours_from_grid(ramp, 1, 1, bounds, 10.0, 5.0).size(), 0, "a 1x1 grid is guarded")


func test_minimap_without_services_draws_only_the_grid() -> void:
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.unregister(&"buildings")
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	WorldRefs.current = null
	var view := MiniMapView.new()
	root.add_child(view)
	view.size = Vector2(76, 76)
	view.refresh_world()

	var snapshot := view.get_snapshot()
	check_eq(snapshot.get_parcel_count(), 0, "no parcels service means no parcels")
	check_eq(snapshot.get_road_count(), 0, "the RoadService stub has no segments")
	check_true(view.get_frustum().is_empty(), "no camera means no frustum")

	var model := view.build_render_model(Vector2(76, 76))
	check_true(model.grid.size() > 0, "the empty grid still draws")
	check_true(model.parcels.is_empty(), "nothing pretends to be a parcel")

	var before := view.get_refresh_count()
	view.advance(0.04)
	check_eq(view.get_refresh_count(), before, "less than a 12 Hz period does not refresh")
	view.advance(0.05)
	check_eq(view.get_refresh_count(), before + 1, "two partial periods make one 12 Hz refresh")
	for i in 12:
		view.advance(1.0 / 12.0 + 0.0001)
	check_eq(view.get_refresh_count(), before + 13, "the view refreshes twelve times a second")
	view.free()


func test_minimap_drag_pans_the_camera() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var camera := FakeCamera.new()
	var refs := WorldRefs.new()
	refs.camera = camera
	WorldRefs.current = refs

	var view := MiniMapView.new()
	root.add_child(view)
	view.size = Vector2(76, 76)
	view.refresh_world()
	_camera_moves.clear()
	view.camera_moved.connect(_record_camera_move)

	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(70, 70)
	view._gui_input(press)
	check_almost(camera.focus.x, 200.0, 0.5, "dragging bottom-right focuses the district corner")
	check_almost(camera.focus.z, 200.0, 0.5, "XZ order is preserved")
	check_eq(camera.focus.y, 0.0, "the focus stays on the world plane")
	check_eq(_camera_moves.size(), 1, "the view reports the move")

	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.position = Vector2(6, 6)
	view._gui_input(drag)
	check_almost(camera.focus.x, -200.0, 0.5, "dragging top-left pans the other way")
	check_almost(camera.focus.z, -200.0, 0.5, "both axes pan")
	check_eq(_camera_moves.size(), 2, "a drag emits per motion")

	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(6, 6)
	view._gui_input(release)
	drag.position = Vector2(38, 38)
	view._gui_input(drag)
	check_eq(_camera_moves.size(), 2, "a released drag is ignored")
	check_eq(view.world_point_at(Vector2(38, 38)).round(), Vector2.ZERO, "the centre maps to the world origin")

	# A release outside the 76 px control never reaches _gui_input; _input must end
	# the drag or the next bare motion would pan the camera.
	view._gui_input(press)
	check_eq(_camera_moves.size(), 3, "pressing again starts a drag")
	view._input(release)
	drag.position = Vector2(20, 20)
	view._gui_input(drag)
	check_eq(_camera_moves.size(), 3, "a release outside the control latches the drag off")

	WorldRefs.current = null
	view.free()
	refs.free()
	camera.free()


# --- 3. vitals --------------------------------------------------------------

func test_vitals_meters_animate_over_220_ms() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var vitals := VitalsModule.new()
	# This test drives set_vitals() itself; the live service feed stays out of it.
	vitals.auto_feed = false
	root.add_child(vitals)
	var meters := vitals.get_meters()
	check_eq(meters.size(), 5, "five meters")
	check_almost(meters[0].value, 0.0, 0.0001, "a meter starts empty, never a made-up value")
	check_false(vitals.is_animating(), "nothing animates before set_vitals")

	vitals.set_vitals([1.0, 1.0, 1.0, 1.0, 1.0])
	check_almost(meters[0].value, 0.0, 0.0001, "set_vitals never snaps on the call")
	check_true(vitals.is_animating(), "set_vitals starts the 220 ms animation")
	vitals.advance_meters(0.11)
	check_true(meters[0].value > 0.0, "half-way is above the start")
	check_lt(meters[0].value, 1.0, "half-way is below the target")
	check_almost(vitals.get_targets()[0], 1.0, 0.0001, "the target is remembered")
	vitals.advance_meters(0.2)
	check_almost(meters[0].value, 1.0, 0.0001, "220 ms lands exactly on the target")
	check_false(vitals.is_animating(), "the animation ends")

	vitals.free()
	# HUD v2: the treasury and the clock moved to MoneyPanel, which keeps the 10 Hz poll.
	var money := MoneyPanel.new()
	root.add_child(money)
	money.advance(0.34)
	check_true(money.get_refresh_count() >= 3, "the money panel polls at 10 Hz")
	check_eq(MoneyPanel.day_number(1, 1, 1), 1, "the district starts on day 1")
	check_eq(MoneyPanel.day_number(4, 3, 2), 424, "day numbers are absolute across years")
	money.free()


func test_minimap_frustum_and_hud_anchor_project_a_live_camera() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var sub := SubViewport.new()
	sub.size = Vector2i(1280, 720)
	root.add_child(sub)
	var camera := Camera3D.new()
	sub.add_child(camera)
	camera.position = Vector3(0, 100, 0)
	camera.rotation_degrees = Vector3(-90, 0, 0)
	var refs := WorldRefs.new()
	refs.camera = camera
	refs.world_viewport = sub
	WorldRefs.current = refs

	var view := MiniMapView.new()
	root.add_child(view)
	view.size = Vector2(76, 76)
	view.refresh_world()
	var quad := view.get_frustum()
	check_eq(quad.size(), 4, "a downward camera projects four corners onto Y = 0")
	if quad.size() == 4:
		var center := Vector2.ZERO
		for point in quad:
			check_true(is_finite(point.x) and is_finite(point.y), "every frustum point is finite")
			center += point
		center *= 0.25
		check_almost(center.x, 0.0, 1.0, "the quad centres under the camera")
		check_almost(center.y, 0.0, 1.0, "on the world plane")

	camera.rotation_degrees = Vector3(90, 0, 0)
	view.refresh_world()
	check_true(view.get_frustum().is_empty(), "a camera looking away drops the whole quad")
	camera.rotation_degrees = Vector3(-90, 0, 0)
	view.free()

	_reset_core()
	var hud := _make_hud()
	if hud == null:
		WorldRefs.current = null
		refs.free()
		sub.free()
		return
	# The world viewport must match the HUD's actual size for the 1:1 projection;
	# the headless window is not the 1280 x 720 acceptance layout.
	sub.size = Vector2i(int(hud.size.x), int(hud.size.y))
	var node := FakeInspectNode.new()
	root.add_child(node)
	node.global_position = Vector3.ZERO
	SelectionService.set_selection(node)
	var card := hud.get_inspector()
	check_true(card != null and card.is_showing(), "a Node3D inspectable shows the card")
	if card != null:
		check_almost(
			card.position.x,
			hud.size.x * 0.5 + InspectorCard.ANCHOR_OFFSET.x,
			3.0,
			"the card lands right of the projected centre"
		)
		check_almost(
			card.position.y,
			hud.size.y * 0.5 + InspectorCard.ANCHOR_OFFSET.y,
			3.0,
			"and below it"
		)
	SelectionService.clear_selection()
	node.free()
	_free_hud()
	WorldRefs.current = null
	refs.free()
	sub.free()


# --- 4. inspector -----------------------------------------------------------

func test_inspector_tones_actions_and_screen_clamping() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	var target := FakeInspectable.new()
	_seen_actions.clear()
	EventBus.action_requested.connect(_record_action)
	check_true(card.show_target(target), "an object with get_inspect_rows is inspectable")
	check_eq(card.get_title_text(), "Corner shop", "title comes from the target")
	check_eq(card.get_badge_text(), "BUILDING", "kind badge is derived")
	check_eq(card.get_row_count(), 3, "three rows")
	check_eq(card.get_row_tone_color(0), Tokens.GREEN_500, "tone 1 is good")
	check_eq(card.get_row_tone_color(1), Tokens.GOLD_500, "tone 2 is warning")
	check_eq(card.get_row_tone_color(2), Tokens.RED_500, "tone 3 is bad")
	# P2.3 adds the two building defaults (Edit Shell in Builder, Relocate) after the
	# target's own actions; the first two indexes stay the target's.
	var actions := card.get_action_buttons()
	check_eq(actions.size(), 4, "the target's two actions plus the two building defaults")
	actions[0].pressed.emit()
	var expected_actions: Array[StringName] = [&"upgrade"]
	check_eq(_seen_actions, expected_actions, "an action leaves through EventBus")

	card.layout_near(VIEWPORT, Vector2(120, 90))
	check_almost(card.position.x, 120.0 + InspectorCard.ANCHOR_OFFSET.x, 0.01, "anchored right of the selection")
	check_almost(card.position.y, 90.0 + InspectorCard.ANCHOR_OFFSET.y, 0.01, "anchored below the selection")

	card.layout_near(VIEWPORT, Vector2(5000, 5000))
	check_true(card.position.x + card.size.x <= VIEWPORT.x - InspectorCard.SCREEN_MARGIN + 0.01, "clamped on the right")
	check_true(card.position.y + card.size.y <= VIEWPORT.y - InspectorCard.SCREEN_MARGIN + 0.01, "clamped at the bottom")
	check_true(card.position.x >= InspectorCard.SCREEN_MARGIN, "never off the left edge")
	check_true(card.position.y >= InspectorCard.SCREEN_MARGIN, "never off the top edge")

	card.layout_near(VIEWPORT, Vector2(-5000, -5000))
	check_almost(card.position.x, InspectorCard.SCREEN_MARGIN, 0.01, "negative anchors clamp to the margin")
	check_almost(card.position.y, InspectorCard.SCREEN_MARGIN, 0.01, "negative anchors clamp on Y")

	card.hide_card()
	check_false(card.is_showing(), "hiding clears the target")
	EventBus.action_requested.disconnect(_record_action)
	card.free()


func test_inspector_sheets_only_open_for_schema_actions() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var target := FakeInspectable.new()
	target.schema = ConfigSchemas.buildings()
	SelectionService.set_selection(target)
	var card := hud.get_inspector()
	# P2.3: the two building defaults follow the target's own two actions. The buttons
	# are looked up by id, never by index: a count guard made the rest of this test
	# dead once already, and an index would do it again when a default is added.
	check_true(card != null and card.get_action_buttons().size() == 4, "four actions on a building card")
	var plain: Button = null
	var schema_action: Button = null
	if card != null:
		plain = card.get_action_button(&"demolish")
		schema_action = card.get_action_button(&"upgrade")
	check_true(plain != null and schema_action != null, "both target actions render")
	if plain == null or schema_action == null:
		_free_hud()
		return
	var modal := hud.get_modal_host()
	_seen_actions.clear()
	EventBus.action_requested.connect(_record_action)

	plain.pressed.emit()
	var after_plain: Array[StringName] = [&"demolish"]
	check_eq(_seen_actions, after_plain, "a plain action still reaches EventBus")
	check_false(modal.is_open(), "a plain action never opens the config sheet")

	schema_action.pressed.emit()
	var after_both: Array[StringName] = [&"demolish", &"upgrade"]
	check_eq(_seen_actions, after_both, "the schema action also reaches EventBus")
	check_true(modal.is_open(), "only the schema action opens the sheet")
	check_eq(modal.get_modal_id(), &"config_sheet", "the one sheet hosts it")
	check_eq(modal.get_config_id(), &"upgrade", "the sheet keeps the action id")
	check_eq(modal.get_title_text(), "Corner shop", "and the target title")
	modal.close()

	EventBus.action_requested.disconnect(_record_action)
	SelectionService.clear_selection()
	_free_hud()


func test_inspector_follows_the_hud_selection() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var target := FakeInspectable.new()
	SelectionService.set_selection(target)
	var card := hud.get_inspector()
	check_true(card != null, "the HUD owns one inspector")
	if card == null:
		_free_hud()
		return
	check_true(card.is_showing(), "selecting an inspectable shows the card")
	check_true(card.get_target() == target, "the card follows SelectionService")
	check_true(card.position.x >= InspectorCard.SCREEN_MARGIN, "the card is on screen")
	check_true(card.position.x + card.size.x <= VIEWPORT.x, "and fully inside it")
	SelectionService.clear_selection()
	check_false(card.is_showing(), "clearing the selection hides the card")
	_free_hud()


# --- 5. one config sheet ----------------------------------------------------

func test_config_sheet_renders_all_four_control_kinds() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var sheet := ConfigSheet.new()
	root.add_child(sheet)
	sheet.setup(ConfigSchemas.generic("Probe"))
	check_eq(sheet.get_field_count(), 4, "four fields")
	check_eq(sheet.get_kind(&"mode"), &"chips", "single chips")
	check_eq(sheet.get_kind(&"tags"), &"chips", "multi chips")
	check_eq(sheet.get_kind(&"amount"), &"slider", "slider")
	check_eq(sheet.get_kind(&"band"), &"range", "dual range")
	check_true(sheet.get_control(&"mode") is ChipGroup, "single chips are one ChipGroup")
	check_true(sheet.get_control(&"amount") is HSlider, "slider is an HSlider")
	check_true(sheet.get_control(&"band") is DualRangeControl, "range is a DualRangeControl")

	var values := sheet.get_values()
	var single_default: Array[StringName] = [&"standard"]
	var multi_default: Array[StringName] = []
	check_eq(values[&"mode"], single_default, "single default")
	check_eq(values[&"tags"], multi_default, "multi starts empty")
	check_almost(float(values[&"amount"]), 5.0, 0.001, "slider default")
	check_eq(values[&"band"], Vector2(3, 7), "range default is a Vector2(lo, hi)")

	(sheet.get_control(&"mode") as ChipGroup).select(&"custom")
	var single_custom: Array[StringName] = [&"custom"]
	check_eq(sheet.get_values()[&"mode"], single_custom, "single chips replace")
	(sheet.get_control(&"tags") as ChipGroup).select(&"quiet")
	var multi_quiet: Array[StringName] = [&"quiet"]
	check_eq(sheet.get_values()[&"tags"], multi_quiet, "multi chips append")
	(sheet.get_control(&"amount") as HSlider).value = 8.0
	check_almost(float(sheet.get_values()[&"amount"]), 8.0, 0.001, "the slider reports its value")
	(sheet.get_control(&"band") as DualRangeControl).set_range(9.0, 7.0)
	check_eq(sheet.get_values()[&"band"], Vector2(7, 9), "a reversed range is ordered")
	check_eq(sheet.get_value_text(&"band"), "7 – 9", "the range readout follows the handles")
	sheet.free()

	var control := DualRangeControl.new()
	root.add_child(control)
	control.min_value = 0.0
	control.max_value = 10.0
	control.step = 0.5
	control.set_range(9.0, 7.0)
	check_eq(Vector2(control.lo, control.hi), Vector2(7, 9), "lo never starts above hi")
	control.lo = 100.0
	check_eq(control.lo, control.hi, "lo clamps to hi")
	control.hi = -5.0
	check_eq(control.hi, control.lo, "hi clamps to lo")
	control.set_range(-3.0, 50.0)
	check_eq(Vector2(control.lo, control.hi), Vector2(0, 10), "out-of-bounds ranges clamp to min/max")
	control.free()


func test_every_config_entry_point_uses_the_one_sheet() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var modal := hud.get_modal_host()
	check_eq(_collect_of_type(hud, "ModalHost").size(), 1, "one modal host")

	# A tool tile opens it.
	# Roads left Build for Landscape's thumbnail picker (2026-12-10); the Lot rules
	# tile is Build's schema-bearing tile now.
	# HUD v2 (HV2.1): Lot rules lives in Community > Lots.
	hud.get_flyout().open_with(&"community")
	hud.get_flyout().set_tree(FlyoutContent.tree_for(&"community", {"community_count": 1, "parcel_count": 1}))
	hud.get_flyout().select_tab(&"lots")
	var lots := _find_of_type(hud.get_flyout(), "ToolTile", "lots")
	check_true(lots != null, "the Lot rules tile exists")
	if lots != null:
		(lots as ToolTile).activate()
		check_eq(modal.get_modal_id(), &"config_sheet", "a tool tile opens the shared sheet")
		var sheet := modal.get_config_sheet()
		check_true(sheet != null, "the sheet is mounted")
		if sheet != null:
			check_true(sheet.get_field_count() >= 2, "the lot schema renders")
			check_eq(sheet.get_kind(&"frontage"), &"range", "the sheet keeps its range control")
		modal.close()

	# The Money panel's Budget button opens it (HUD v2: Finances left the drawer).
	var budget := hud.get_money_panel().get_budget_button()
	check_true(budget != null, "the Budget button exists")
	if budget != null:
		budget.pressed.emit()
		check_eq(modal.get_modal_id(), &"config_sheet", "the Budget button opens the same sheet")
		check_eq(modal.get_title_text(), "Budget", "the sheet keeps its title")
		modal.close()

	# A schema-bearing inspector action opens it.
	var target := FakeInspectable.new()
	target.schema = ConfigSchemas.buildings()
	SelectionService.set_selection(target)
	var card := hud.get_inspector()
	check_true(
		card != null and card.get_action_buttons().size() == 4,
		"the inspectable shows its two actions and the two building defaults"
	)
	if card != null and not card.get_action_buttons().is_empty():
		card.get_action_buttons()[0].pressed.emit()
		check_eq(modal.get_modal_id(), &"config_sheet", "an inspector action opens the same sheet")
		check_eq(modal.get_title_text(), "Corner shop", "the sheet keeps the target title")
		modal.close()
	SelectionService.clear_selection()
	_free_hud()


func test_config_done_reports_its_values() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	hud.get_flyout().open_with(&"community")
	hud.get_flyout().set_tree(FlyoutContent.tree_for(&"community", {"community_count": 1, "parcel_count": 1}))
	hud.get_flyout().select_tab(&"lots")
	var lots := _find_of_type(hud.get_flyout(), "ToolTile", &"lots")
	check_true(lots != null, "the Lot rules tile exists")
	if lots == null:
		_free_hud()
		return
	(lots as ToolTile).activate()
	var modal := hud.get_modal_host()
	var sheet := modal.get_config_sheet()
	check_true(sheet != null, "the sheet is open")
	if sheet == null:
		_free_hud()
		return
	var applied: Array = []
	var handler := func(config_id: StringName, values: Dictionary) -> void:
		applied.append({"id": config_id, "values": values})
	modal.config_applied.connect(handler)
	(sheet.get_control(&"lot_size") as HSlider).value = 400.0
	(modal.get_action_buttons()[0] as Button).pressed.emit()
	check_eq(applied.size(), 1, "Done reports the sheet values once")
	if applied.size() == 1:
		var report: Dictionary = applied[0]
		check_eq(StringName(str(report["id"])), &"lots", "the report keeps the intent id")
		check_almost(float((report["values"] as Dictionary)[&"lot_size"]), 400.0, 0.001, "the edited value travels")
	modal.config_applied.disconnect(handler)
	check_false(modal.is_open(), "Done closes the sheet")
	_free_hud()


func test_settings_save_load_quit_answer_with_a_toast() -> void:
	_reset_core()
	# UX1.1: Settings > Game Save writes a named slot (the current slot, or the next
	# free slot when there is none or the current slot is the autosave) and posts
	# "Saved to <label>". Keep any save files the test can write and put them back
	# when the test is done.
	var autosave := SaveSlots.path_for(SaveSlots.DEFAULT_SLOT)
	var had_autosave := FileAccess.file_exists(autosave)
	var autosave_backup := FileAccess.get_file_as_bytes(autosave) if had_autosave else PackedByteArray()
	var target := _save_target()
	var target_slot: StringName = target["slot"]
	var hud := _make_hud()
	if hud == null:
		return
	var flyout := hud.get_flyout()
	flyout.open_with(&"settings")
	var save := flyout.get_action_button(&"save")
	var load_button := flyout.get_action_button(&"load")
	var quit_menu := flyout.get_action_button(&"quit_menu")
	check_true(save != null and load_button != null and quit_menu != null, "all three buttons render")
	if save == null or load_button == null or quit_menu == null:
		_free_hud()
		return
	save.pressed.emit()
	check_eq(SaveService.get_current_slot(), target_slot, "Save writes a named slot, not the autosave")
	var saved_notice := "Saved to %s" % _saved_slot_label(target_slot)
	check_eq(hud.get_toast_stack().get_messages(), [saved_notice], "Save posts the saved slot label")
	# Quit before Load: a load restores GameState's mode, which re-renders the drawer
	# for that mode and frees the settings card that is on screen.
	quit_menu.pressed.emit()
	load_button.pressed.emit()
	check_eq(
		hud.get_toast_stack().get_messages(),
		[saved_notice, HUDRoot.QUIT_HEADLESS_TEXT, "Game loaded"],
		"Quit answers, and Load round-trips the save, without killing the process"
	)
	_restore_save_target(target)
	if had_autosave:
		var file := FileAccess.open(autosave, FileAccess.WRITE)
		if file != null:
			file.store_buffer(autosave_backup)
			file.close()
	else:
		SaveSlots.delete_slot(SaveSlots.DEFAULT_SLOT)
	_free_hud()


func test_save_card_writes_a_named_slot_without_the_action_signal() -> void:
	_reset_core()
	# UX1.1: the Save card writes a named slot itself (current slot, or next free)
	# and does not emit on EventBus.action_requested, so SaveService's bus listener
	# cannot write the autosave. Keep any save files the test can write and put
	# them back when the test is done.
	var autosave := SaveSlots.path_for(SaveSlots.DEFAULT_SLOT)
	var had_autosave := FileAccess.file_exists(autosave)
	var autosave_backup := FileAccess.get_file_as_bytes(autosave) if had_autosave else PackedByteArray()
	var target := _save_target()
	var target_slot: StringName = target["slot"]
	var hud := _make_hud()
	if hud == null:
		return
	var flyout := hud.get_flyout()
	flyout.open_with(&"settings")
	var save_card := flyout.get_action_button(&"save")
	check_true(save_card != null, "the Save card renders")
	if save_card == null:
		_free_hud()
		return
	_seen_actions.clear()
	EventBus.action_requested.connect(_record_action)
	save_card.pressed.emit()
	EventBus.action_requested.disconnect(_record_action)
	check_true(_seen_actions.is_empty(), "the Save card writes a named slot without asking on EventBus.action_requested")
	check_eq(SaveService.get_current_slot(), target_slot, "the Save card writes the named slot")
	check_eq(
		hud.get_toast_stack().get_messages(),
		["Saved to %s" % _saved_slot_label(target_slot)],
		"the save notice names the slot label"
	)
	# A kept direct call would still announce itself on the bus, so the source must
	# stay clean too: the HUD never calls the legacy autosave or load entry points.
	var hud_source := FileAccess.get_file_as_string("res://ui/HUDRoot.gd")
	check_false(hud_source.contains("SaveService.save_to"), "the HUD never calls save_to() directly")
	check_false(hud_source.contains("SaveService.load_from"), "the HUD never calls load_from() directly")
	_restore_save_target(target)
	if had_autosave:
		var file := FileAccess.open(autosave, FileAccess.WRITE)
		if file != null:
			file.store_buffer(autosave_backup)
			file.close()
	else:
		SaveSlots.delete_slot(SaveSlots.DEFAULT_SLOT)
	_free_hud()


func test_flyout_refreshes_when_the_world_changes() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	var flyout := hud.get_flyout()
	check_eq(flyout.get_title_text(), "Terrain", "terrain drawer")
	check_true(flyout.select_tab(&"shape"), "Terrain has Shape")
	flyout.set_search_query("terrain")
	var before := flyout.get_row_count()
	var visible_before := flyout.get_visible_row_count()
	check_true(visible_before >= 1, "the search matches the terrain brush")
	EventBus.road_network_changed.emit()
	check_true(flyout.is_open(), "a world change keeps the drawer open")
	check_eq(flyout.get_row_count(), before, "rebuilding from the same data is stable")
	check_eq(flyout.get_active_tab_id(), &"shape", "the active category is preserved")
	check_eq(flyout.get_search_text(), "terrain", "the search query is preserved")
	check_eq(flyout.get_visible_row_count(), visible_before, "the filtered rows stay filtered")
	_free_hud()


# --- wave 5 lane surfaces (CR-042, CR-044) ----------------------------------

## CR-042: the card is mounted by the HUD, the Data sheet has the one player path to
## it, and the card centres itself whenever the economy lane opens it.
func test_economy_report_is_reachable_from_the_data_sheet() -> void:
	_reset_core()
	ServiceLocator.unregister(&"economy")
	var service := FakeEconomyService.new()
	service.report = {
		"label": "January 2027",
		"revenue_lines": [{"id": &"tax", "label": "Property tax", "cents": 200_000}],
		"expense_lines": [{"id": &"upkeep", "label": "Upkeep", "cents": 76_600}],
		"revenue_cents": 200_000,
		"expense_cents": 76_600,
		"net_cents": 123_400,
		"opening_balance_cents": 1_000_000,
		"closing_balance_cents": 1_123_400,
		"insolvent": false,
		"deficit_days": 0,
		"service_level": 1.0,
	}
	ServiceLocator.register(&"economy", service)
	var hud := _make_hud()
	check_true(hud != null, "the HUD builds with an economy service present")
	if hud == null:
		ServiceLocator.unregister(&"economy", service)
		return
	var card := hud.get_economy_card()
	check_true(card != null, "the report card is mounted")
	if card == null:
		ServiceLocator.unregister(&"economy", service)
		_free_hud()
		return
	check_false(card.visible, "the card starts out of sight")

	# HUD v2: the report opens from the Money panel's treasury figure (Data left).
	var tile := hud.get_money_panel().get_treasury_button()
	check_true(tile != null, "the treasury figure is a button")
	if tile != null:
		_seen_actions.clear()
		EventBus.action_requested.connect(_record_action)
		tile.pressed.emit()
		EventBus.action_requested.disconnect(_record_action)
		var wanted: Array[StringName] = [&"economy_report"]
		check_eq(_seen_actions, wanted, "the click asks the economy lane on EventBus")
		check_true(card.visible, "the mounted card answers the request")
		check_eq(
			String(card.call("get_title_text")), "Monthly Financial Report", "the card has its title"
		)
		check_eq(
			String(card.call("get_net_text")),
			HudFormat.format_money(123_400),
			"the card renders the service report"
		)
		check_almost(
			card.position.x + card.size.x * 0.5,
			hud.size.x * 0.5,
			2.0,
			"the card lands centred in the HUD"
		)
		check_almost(
			card.position.y + card.size.y * 0.5,
			hud.size.y * 0.5,
			2.0,
			"on both axes"
		)
		card.call("hide_card")

	# The economy lane's own auto-open (CR-042): the soft fail shows the card with
	# the loan offers, with no player action and no HUD call.
	service.loans = [{
		"label": "Emergency bond",
		"principal_cents": 500_000,
		"repay_total_cents": 560_000,
	}]
	var soft_fail := service.report.duplicate(true)
	soft_fail["insolvent"] = true
	soft_fail["deficit_days"] = 30
	soft_fail["net_cents"] = -123_400
	service.insolvency_started.emit(soft_fail)
	check_true(card.visible, "the service's soft fail opens the mounted card")
	check_eq(int(card.call("get_loan_button_count")), 1, "with one button per loan offer")
	check_almost(
		card.position.x + card.size.x * 0.5,
		hud.size.x * 0.5,
		2.0,
		"and the card centres itself on the HUD"
	)
	card.call("hide_card")
	ServiceLocator.unregister(&"economy", service)
	_free_hud()


## CR-044: the scenario panel is mounted in the shipped HUD, and a trimmed build
## without either Wave-5 scene keeps the rest of the chrome.
func test_wave_five_lane_surfaces_mount_and_missing_scenes_fall_back() -> void:
	_reset_core()
	ServiceLocator.unregister(&"scenarios")
	ServiceLocator.unregister(&"economy")
	var service := FakeScenarioService.new()
	ServiceLocator.register(&"scenarios", service)
	var hud := _make_hud()
	if hud == null:
		ServiceLocator.unregister(&"scenarios", service)
		return
	var panel := hud.get_scenario_hud()
	check_true(panel != null, "the scenario HUD is mounted")
	if panel != null:
		panel.call("refresh")
		check_true(bool(panel.call("is_panel_visible")), "the objectives panel shows with a service")
		check_eq(
			String(panel.call("get_title_text")), "Riverside Renewal", "the panel names the scenario"
		)
		check_eq(
			String(panel.call("get_summary_text")), "1 / 2 goals complete", "and its progress"
		)
		panel.call("open_picker")
		check_true(bool(panel.call("is_picker_open")), "the picker opens")
		var ids: Array = panel.call("get_picker_scenario_ids")
		check_eq(ids.size(), 1, "the catalogue reaches the picker")
		if ids.size() == 1:
			check_eq(StringName(str(ids[0])), &"riverside", "with its real id")
		check_true(
			bool(panel.call("start_scenario_from_picker", &"riverside")), "a scenario starts from the picker"
		)
		check_false(bool(panel.call("is_picker_open")), "and the picker closes")
	ServiceLocator.unregister(&"scenarios", service)
	_free_hud()

	# A trimmed build without either scene: every other panel still builds.
	var root := get_tree_root()
	var packed := load(HUD_SCENE) as PackedScene
	check_true(root != null and packed != null, "the HUD scene loads")
	if root == null or packed == null:
		return
	var trimmed := packed.instantiate() as HUDRoot
	trimmed.economy_card_path = "res://ui/economy/Missing.tscn"
	trimmed.scenario_hud_path = "res://ui/scenario/Missing.tscn"
	root.add_child(trimmed)
	check_true(trimmed.get_economy_card() == null, "a missing report scene leaves no card")
	check_true(trimmed.get_scenario_hud() == null, "a missing scenario scene leaves no panel")
	check_true(trimmed.get_view_panel() != null, "the rest of the HUD still builds")
	trimmed.free()


## CR-047: lane H owns the P5.3 display/audio hooks now, so the lane that uses them
## pins them: the HUD holds one settings node and the Graphics sheet writes to it.
func test_hud_owns_the_display_and_audio_hooks() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var settings := hud.get_settings()
	check_true(settings != null, "the HUD owns a GameSettings node")
	check_true(hud.get_audio_hooks() != null, "and the audio hooks")
	if settings == null:
		_free_hud()
		return
	check_true(settings.get_parent() == hud, "the settings node lives in the HUD")
	var rows: Array = (
		FlyoutContent.tabs_for(&"settings", FlyoutContent.current_context())[0]["rows"] as Array
	)
	check_eq(
		StringName(str((rows[0] as Dictionary).get("id", ""))),
		&"display_settings",
		"Graphics opens a sheet"
	)
	var flyout := hud.get_flyout()
	var modal := hud.get_modal_host()
	flyout.open_with(&"settings")
	flyout.config_requested.emit(
		&"display_settings", "Graphics", (rows[0] as Dictionary).get("schema", {})
	)
	check_true(modal.is_open(), "the Graphics row opens the one sheet")
	var sheet := modal.get_config_sheet()
	check_true(sheet != null, "the sheet renders the display schema")
	if sheet == null:
		modal.close()
		_free_hud()
		return
	check_eq(sheet.get_field_count(), 5, "scale, shadows, AA, draw distance and v-sync")
	(sheet.get_control(&"shadows") as ChipGroup).select(&"low")
	(modal.get_action_buttons()[0] as Button).pressed.emit()
	check_eq(String(settings.get_shadows()), "low", "Done reaches the HUD's settings node")
	check_false(modal.is_open(), "and the sheet closes")
	_free_hud()


# --- one z-order (FX2/F2) ---------------------------------------------------

## FX2/F2: the tool options bar drew over the scenario picker and the monthly report.
## Lane I mounts the two bars a frame after this HUD is built, and child order decided
## the layer, so a bar added last drew on top of every surface added before it.
## HUDRoot now owns one band table: world < tool bars < chrome < modal surfaces <
## toasts. This mounts the bars exactly as lane I does (after _ready) and checks that
## every modal surface sorts above them.
func test_every_modal_surface_sorts_above_the_tool_bars() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var bar := Control.new()
	bar.name = "ToolOptionsBar"
	hud.add_child(bar)
	var cursor := Control.new()
	cursor.name = "CursorToolbar"
	hud.add_child(cursor)
	check_eq(bar.z_index, HUDRoot.Z_TOOL_BAR, "a bar mounted after _ready takes the tool-bar band")
	check_eq(cursor.z_index, HUDRoot.Z_TOOL_BAR, "the cursor toolbar shares that band")
	check_true(HUDRoot.Z_TOOL_BAR > HUDRoot.Z_HUD_CHROME, "the bars draw over the chrome")
	check_true(HUDRoot.Z_MODAL_SURFACE > HUDRoot.Z_TOOL_BAR, "the modal band is above the bars")

	# The band table owns the child order too: Godot picks GUI input by tree order and
	# ignores z_index (CanvasItem docs), so a bar left after the cards would still eat
	# their clicks even while it draws under them.
	hud.apply_layer_order()
	check_true(bar.get_index() > hud.get_bottom_bar().get_index(), "the bar sorts after the chrome")
	check_true(
		bar.get_index() < hud.get_modal_host().get_index(), "and before the modal host in tree order"
	)

	var surfaces := {
		&"InspectorCard": hud.get_inspector(),
		&"OverlayPicker": hud.get_overlay_picker(),
		&"ScenarioHud": hud.get_scenario_hud(),
		&"MonthlyReportCard": hud.get_economy_card(),
	}
	for key in surfaces:
		var surface := surfaces[key] as Control
		check_true(surface != null, "%s is mounted in the shipped HUD" % key)
		if surface == null:
			continue
		check_eq(surface.z_index, HUDRoot.Z_MODAL_SURFACE, "%s takes the modal band" % key)
		check_true(surface.z_index > bar.z_index, "%s draws above the tool bar" % key)
		check_true(surface.z_index > cursor.z_index, "%s draws above the cursor toolbar" % key)
		check_true(surface.get_index() > bar.get_index(), "%s takes clicks before the tool bar" % key)

	# The one sheet that pauses the game sits above every card, in both orders.
	var sheet := hud.get_modal_host()
	check_eq(sheet.z_index, HUDRoot.Z_MODAL_SHEET, "the modal host takes the sheet band")
	check_true(sheet.z_index > HUDRoot.Z_MODAL_SURFACE, "above every card")
	check_true(sheet.get_index() > bar.get_index(), "and after the bars in tree order")

	# The picker and the completion modal are children of ScenarioHud and draw inside
	# its band, so the panel's own z is the guarantee for both of them.
	var scenario := hud.get_scenario_hud()
	if scenario != null:
		check_true(
			scenario.get_node_or_null(^"ScenarioPicker") != null, "the picker is inside the scenario HUD"
		)
		check_true(
			scenario.get_node_or_null(^"ScenarioCompletion") != null, "so is the completion modal"
		)
		check_true(scenario.z_index > bar.z_index, "and both draw above the options bar")

	var toasts := hud.get_toast_stack()
	check_eq(toasts.z_index, HUDRoot.Z_TOAST, "the toasts take the top band")
	check_true(toasts.z_index > HUDRoot.Z_MODAL_SHEET, "a toast draws above the sheet")
	check_true(toasts.get_index() > sheet.get_index(), "and is last in tree order")
	check_true(hud.get_bottom_bar().z_index < bar.z_index, "the docked chrome stays under the bars")
	check_true(hud.get_flyout().z_index < bar.z_index, "so does the drawer")

	# A surface mounted late takes its own band too: the table runs on
	# child_entered_tree, not once at build time. The citizen card is the last card
	# HUDRoot mounts (on the first citizen selection), so it is the live example.
	var late := Control.new()
	late.name = "CitizenCard"
	hud.add_child(late)
	check_eq(late.z_index, HUDRoot.Z_MODAL_SURFACE, "a card mounted late takes the modal band")
	hud.apply_layer_order()
	check_true(late.get_index() > bar.get_index(), "and its clicks sort above the bars")
	check_true(late.get_index() < sheet.get_index(), "but under the modal sheet")
	late.free()
	bar.free()
	cursor.free()
	_free_hud()


## FX2/F6: the report's secondary labels must stay readable on the pearl glass over a
## bright district. FU5 sampled the glass inside the card at (162,177,158); TEXT_500
## on that glass is about 2.3:1, under the 4.5:1 floor for body text.
func test_the_monthly_report_secondary_text_clears_the_contrast_floor() -> void:
	var root := get_tree_root()
	var packed := load("res://ui/economy/MonthlyReportCard.tscn") as PackedScene
	check_true(root != null and packed != null, "the report card scene loads")
	if root == null or packed == null:
		return
	var card := packed.instantiate() as MonthlyReportCard
	check_true(card != null, "the card instantiates with its script")
	if card == null:
		return
	root.add_child(card)
	card.show_report({
		"label": "January · Year 1",
		"revenue_lines": [],
		"expense_lines": [],
		"revenue_cents": 0,
		"expense_cents": 0,
		"net_cents": 0,
		"opening_balance_cents": 0,
		"closing_balance_cents": 0,
		"insolvent": false,
		"deficit_days": 0,
	})
	var glass := Color8(162, 177, 158)  # FU5's sample inside the card's glass
	var labels := card.get_secondary_labels()
	check_eq(labels.size(), 5, "subtitle, two headers and two empty-state lines")
	for label in labels:
		var ratio := _contrast_ratio(label.get_theme_color("font_color"), glass)
		var name := label.text.substr(0, 24)
		check_true(ratio >= 4.5, "%s clears 4.5:1 on the glass (%.2f)" % [name, ratio])
		# Sub-12 px type never reaches its full ink as rendered: FU5 measured the 10 px
		# header at 3.55:1 while its colour measured 4.5:1, so small type needs headroom.
		if label.get_theme_font_size("font_size") < Tokens.FS_CAPTION:
			check_true(ratio >= 5.5, "small type %s keeps anti-aliasing headroom (%.2f)" % [name, ratio])
	card.free()


# --- architecture -----------------------------------------------------------

func test_ui_layer_imports_no_system_or_data() -> void:
	var scripts: Array[String] = []
	_collect_scripts("res://ui", scripts)
	check_true(scripts.size() >= 30, "the ui scan finds the new P1.5 modules")
	for path in scripts:
		var text := FileAccess.get_file_as_string(path)
		check_false(text.contains("res://systems/"), "%s imports a system" % path)
		check_false(text.contains("res://data/"), "%s imports a data resource" % path)


# --- helpers ----------------------------------------------------------------

func _record_action(action_id: StringName, _target: Object) -> void:
	_seen_actions.append(action_id)


## UX1.1: the named slot Settings > Game Save writes (the current slot, or the next
## free slot when there is none or the current slot is the autosave), with a backup
## of any existing file so the test can restore the player's save folder.
func _save_target() -> Dictionary:
	var slot := SaveService.get_current_slot()
	if slot == &"" or slot == SaveService.AUTOSAVE_SLOT:
		slot = SaveService.next_free_slot()
	var path := SaveSlots.path_for(slot)
	var existed := FileAccess.file_exists(path)
	var backup := FileAccess.get_file_as_bytes(path) if existed else PackedByteArray()
	return {"slot": slot, "path": path, "existed": existed, "backup": backup}


func _restore_save_target(target: Dictionary) -> void:
	var slot: StringName = target.get("slot", &"")
	if bool(target.get("existed", false)):
		var file := FileAccess.open(str(target.get("path", "")), FileAccess.WRITE)
		if file != null:
			var backup: PackedByteArray = target.get("backup", PackedByteArray())
			file.store_buffer(backup)
			file.close()
	else:
		SaveSlots.delete_slot(slot)


## The notice label the HUD derives for a saved slot: the row label when it is not
## empty or the slot id, else "your game".
func _saved_slot_label(slot: StringName) -> String:
	for raw in SaveService.list_slots():
		var row: Dictionary = raw
		if StringName(str(row.get("slot", ""))) == slot:
			var label := str(row.get("label", "")).strip_edges()
			if not label.is_empty() and label != String(slot):
				return label
			break
	return "your game"


func _record_camera_move(world_point: Vector2) -> void:
	_camera_moves.append(world_point)


## WCAG 2.x relative luminance of an sRGB colour, for the contrast check above.
func _relative_luminance(color: Color) -> float:
	var linear := PackedFloat32Array()
	for raw in [color.r, color.g, color.b]:
		var value := float(raw)
		linear.append(value / 12.92 if value <= 0.03928 else pow((value + 0.055) / 1.055, 2.4))
	return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


func _contrast_ratio(a: Color, b: Color) -> float:
	var first := _relative_luminance(a)
	var second := _relative_luminance(b)
	return (maxf(first, second) + 0.05) / (minf(first, second) + 0.05)


## Every id this catalogue knows: a provider left by another suite would otherwise
## light a chip this test expects to be dark.
func _clear_overlays() -> void:
	for raw_id in OverlayCatalog.picker_ids():
		var id := StringName(raw_id)
		OverlayService.set_overlay(id, false)
		OverlayService.unregister_provider(id)


## Drop lane M's root and put back the `&"metrics"` registration it replaced.
func _release_metrics_root(lane_root: Node, previous: Object) -> void:
	if lane_root != null and is_instance_valid(lane_root):
		lane_root.free()
	if previous != null and is_instance_valid(previous):
		ServiceLocator.register(&"metrics", previous)


func _reset_core() -> void:
	_free_hud()
	SelectionService.clear_selection()
	SelectionService.clear_hover()
	CommandStack.clear()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameState.set_population(0)
	GameClock.reset(1)
	GridManager.reset()
	EconomyManager.reset()


func _make_hud() -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load(HUD_SCENE) as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as HUDRoot
	root.add_child(hud)
	hud.layout_for_size(VIEWPORT)
	_hud = hud
	return hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.free()
	_hud = null
	# HUDRoot owns one pool host under the scene root; unregister it before the next
	# test mounts its own.
	var pool := BuildingPoolHost.find_registered()
	if pool != null and is_instance_valid(pool):
		ServiceLocator.unregister(BuildingPoolHost.SERVICE_KEY, pool)
		if not pool.is_queued_for_deletion():
			pool.free()


func _collect_of_type(root: Node, type_name: String) -> Array:
	var found: Array = []
	for child in root.get_children():
		if _matches_type(child, type_name):
			found.append(child)
		found.append_array(_collect_of_type(child, type_name))
	return found


func _find_of_type(root: Node, type_name: String, id: StringName) -> Node:
	for node in _collect_of_type(root, type_name):
		var tile := node as ToolTile
		if tile != null and tile.id == id:
			return tile
	return null


func _matches_type(node: Node, type_name: String) -> bool:
	if node.is_class(type_name):
		return true
	var script := node.get_script() as Script
	while script != null:
		if String(script.get_global_name()) == type_name:
			return true
		script = script.get_base_script()
	return false


func _collect_scripts(directory_path: String, out: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		return
	for file_name in directory.get_files():
		if file_name.ends_with(".gd"):
			out.append(directory_path.path_join(file_name))
	for folder in directory.get_directories():
		_collect_scripts(directory_path.path_join(folder), out)
