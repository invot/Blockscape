extends "res://tests/TestCase.gd"
## UX2.4 — A useful minimap (lane H).
##
## What this file guards:
##   1. the render model carries every district kind: bounds, roads by width class,
##      community outlines, lots in the active palette's zone colours, buildings and
##      the camera view footprint;
##   2. a palette change (setting_changed for access/palette) updates the colours;
##   3. a click at a map point calls the camera with the matching world point, a drag
##      keeps moving it, and events outside the map rect are ignored;
##   4. a frame where nothing changed requests no redraw.

const BOUNDS := Rect2(-200.0, -200.0, 400.0, 400.0)
const VIEW_SIZE := Vector2(140.0, 140.0)
const SETTINGS_PATH := "user://test_ux24_minimap_settings.cfg"


class FakeParcel:
	extends RefCounted
	var id: StringName = &""
	var zone: StringName = &"residential"
	var polygon := PackedVector2Array()

	func _init(parcel_id: StringName, zone_id: StringName, outline: PackedVector2Array) -> void:
		id = parcel_id
		zone = zone_id
		polygon = outline


class FakeParcelService:
	extends RefCounted
	var parcels: Array = []
	var communities: Array = []

	func get_parcels() -> Array:
		return parcels

	func get_communities() -> Array:
		return communities


class FakeBuildingRegistry:
	extends RefCounted
	var buildings: Array = []

	func get_all() -> Array:
		return buildings


class FakeCamera:
	extends Camera3D
	var points: Array[Vector3] = []

	func frame_position(point: Vector3, _radius: float = 20.0) -> void:
		points.append(point)


func _rect(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)
	])


func _clear_services() -> void:
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.unregister(&"buildings")
	SelectionService.clear_hover()
	SelectionService.clear_selection()
	WorldRefs.current = null


func test_render_model_contains_each_district_kind_with_palette_colours() -> void:
	var lots: Array = [
		FakeParcel.new(&"lot_r", &"residential", _rect(-40, -40, 30, 20)),
		FakeParcel.new(&"lot_c", &"commercial", _rect(10, -40, 30, 20)),
	]
	var roads: Array = [
		{"a": Vector2(-200, 0), "b": Vector2(200, 0), "width_class": 2},
		{"a": Vector2(0, -200), "b": Vector2(0, 200), "width_class": 0},
	]
	var communities: Array = [
		{"id": &"c1", "name": "North", "polygon": _rect(-80, -80, 70, 70)},
		{"id": &"c2", "name": "South", "polygon": _rect(10, 10, 70, 70)},
	]
	var buildings: Array = [
		{"id": &"b1", "center": Vector2(-20, -30), "polygon": _rect(-25, -35, 10, 10)},
		{"id": &"b2", "center": Vector2(20, 25), "polygon": PackedVector2Array()},
	]
	var frustum := PackedVector2Array([
		Vector2(-100, -100), Vector2(100, -100), Vector2(100, 100), Vector2(-100, 100)
	])
	var snapshot := MiniMapSnapshot.build(
		BOUNDS,
		lots,
		roads,
		PackedVector2Array(),
		{"palette": &"standard", "communities": communities, "buildings": buildings}
	)
	check_eq(snapshot.get_parcel_count(), 2, "two lots in the snapshot")
	check_eq(snapshot.get_road_count(), 2, "two road chords in the snapshot")
	check_eq(snapshot.get_community_count(), 2, "two communities in the snapshot")
	check_eq(snapshot.get_building_count(), 2, "two buildings in the snapshot")
	check_eq(int(snapshot.roads[0].get("width_class", -1)), 2, "wide road keeps its class")
	check_eq(int(snapshot.roads[1].get("width_class", -1)), 0, "narrow road keeps its class")

	var model := MiniMapRenderModel.build(snapshot, BOUNDS, VIEW_SIZE, frustum)
	check_eq(model.district_bounds.size(), 4, "the district bounds outline is mapped")
	check_true(model.has_layer(MiniMapRenderModel.LAYER_PARCELS), "lots draw")
	check_eq(model.parcels.size(), 2, "both lots are mapped")
	check_true(model.has_layer(MiniMapRenderModel.LAYER_COMMUNITIES), "community outlines draw")
	check_eq(model.communities.size(), 2, "both community outlines are mapped")
	check_true(model.has_layer(MiniMapRenderModel.LAYER_ROADS), "roads draw")
	check_eq(model.road_line_count(), 2, "both road chords are mapped")
	check_eq(model.road_class_count(2), 1, "one wide road chord")
	check_eq(model.road_class_count(0), 1, "one narrow road chord")
	check_true(
		MiniMapRenderModel.road_width_px(2) > MiniMapRenderModel.road_width_px(0),
		"wide roads draw thicker than narrow roads"
	)
	check_true(model.has_layer(MiniMapRenderModel.LAYER_BUILDINGS), "buildings draw")
	check_eq(model.buildings.size(), 2, "both buildings are mapped")
	check_true(model.has_camera, "the camera view rectangle is a quad")
	check_eq(model.frustum.size(), 1, "the camera footprint is outlined")

	var standard := GameSettings.palette_colors(&"standard")
	var residential: Color = model.parcels[0]["color"]
	var commercial: Color = model.parcels[1]["color"]
	check_almost(residential.a, 0.7, 0.001, "lots stay translucent")
	check_eq(
		residential.to_html(false),
		(standard[&"residential"] as Color).to_html(false),
		"residential lot uses the active palette colour"
	)
	check_eq(
		commercial.to_html(false),
		(standard[&"commercial"] as Color).to_html(false),
		"commercial lot uses the active palette colour"
	)


func test_a_palette_change_updates_the_map_colours() -> void:
	_clear_services()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var service := FakeParcelService.new()
	service.parcels = [FakeParcel.new(&"lot_p", &"residential", _rect(-30, -30, 20, 20))]
	ServiceLocator.register(&"parcels", service)
	var previous_settings := GameSettings.current
	GameSettings.current = null

	var view := MiniMapView.new()
	root.add_child(view)
	view.size = VIEW_SIZE
	view.refresh_world()
	var standard_residential: Color = GameSettings.palette_colors(&"standard")[&"residential"]
	var deuteranopia_residential: Color = GameSettings.palette_colors(&"deuteranopia")[&"residential"]
	check_eq(
		(view.get_snapshot().parcels[0]["color"] as Color).to_html(false),
		standard_residential.to_html(false),
		"the map starts with the standard palette"
	)

	# The real settings seam: set_value saves and emits setting_changed.
	var settings := GameSettings.new()
	settings.settings_path = SETTINGS_PATH
	root.add_child(settings)
	check_true(settings.set_value(&"access/palette", &"deuteranopia"), "the palette setting changes")
	check_eq(view.get_palette(), &"deuteranopia", "the view follows setting_changed")
	var model := view.build_render_model(VIEW_SIZE)
	var updated: Color = model.parcels[0]["color"]
	check_almost(updated.a, 0.7, 0.001, "coloured lots stay translucent")
	check_eq(
		updated.to_html(false),
		deuteranopia_residential.to_html(false),
		"the lot colour follows the active palette"
	)
	check_ne(
		updated.to_html(false),
		standard_residential.to_html(false),
		"the new palette colour is different from the old one"
	)

	# A raw setting_changed also reaches the view when no GameSettings exists.
	root.remove_child(settings)
	settings.free()
	GameSettings.current = null
	EventBus.setting_changed.emit(&"access/palette", &"protanopia")
	var protanopia_residential: Color = GameSettings.palette_colors(&"protanopia")[&"residential"]
	check_eq(view.get_palette(), &"protanopia", "a raw palette signal updates the view")
	model = view.build_render_model(VIEW_SIZE)
	check_eq(
		(model.parcels[0]["color"] as Color).to_html(false),
		protanopia_residential.to_html(false),
		"the map redraws with the signalled palette"
	)

	EventBus.setting_changed.emit(&"access/palette", &"standard")
	GameSettings.current = previous_settings
	view.free()
	ServiceLocator.unregister(&"parcels", service)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))


func test_click_moves_the_camera_and_outside_events_are_ignored() -> void:
	_clear_services()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var camera := FakeCamera.new()
	root.add_child(camera)
	camera.make_current()
	var view := MiniMapView.new()
	root.add_child(view)
	view.size = VIEW_SIZE
	view.refresh_world()
	check_eq(view.tooltip_text, "Map: click to move the view", "the map says what a click does")

	var inner := Rect2(Vector2.ZERO, VIEW_SIZE).grow(-MiniMapView.INSET)
	var world_target := Vector2(100.0, -100.0)
	var pixel := MiniMapRenderModel.map_point(view.get_bounds(), inner, world_target)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pixel
	view._gui_input(press)
	check_eq(camera.points.size(), 1, "a left click calls the camera")
	if camera.points.size() == 1:
		check_almost(camera.points[0].x, world_target.x, 0.5, "click maps to the matching world X")
		check_almost(camera.points[0].z, world_target.y, 0.5, "click maps to the matching world Z")
		check_almost(camera.points[0].y, 0.0, 0.001, "the camera target stays on the ground plane")

	var drag_pixel := MiniMapRenderModel.map_point(view.get_bounds(), inner, Vector2(-80.0, 60.0))
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.position = drag_pixel
	view._gui_input(drag)
	check_eq(camera.points.size(), 2, "dragging keeps moving the camera")
	if camera.points.size() == 2:
		check_almost(camera.points[1].x, -80.0, 0.5, "the drag moves the focus X")
		check_almost(camera.points[1].z, 60.0, 0.5, "the drag moves the focus Z")

	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = drag_pixel
	view._gui_input(release)
	var after_release := InputEventMouseMotion.new()
	after_release.position = pixel
	view._gui_input(after_release)
	check_eq(camera.points.size(), 2, "a released drag no longer moves the camera")

	# Events outside the map's own rect are not consumed and move nothing.
	var outside := InputEventMouseButton.new()
	outside.button_index = MOUSE_BUTTON_LEFT
	outside.pressed = true
	outside.position = Vector2(VIEW_SIZE.x + 20.0, 10.0)
	view._gui_input(outside)
	check_eq(camera.points.size(), 2, "a press outside the map rect is ignored")
	var right_click := InputEventMouseButton.new()
	right_click.button_index = MOUSE_BUTTON_RIGHT
	right_click.pressed = true
	right_click.position = pixel
	view._gui_input(right_click)
	check_eq(camera.points.size(), 2, "a right click never moves the camera")

	camera.make_current()
	view.free()
	camera.free()


func test_no_redraw_is_requested_when_nothing_changed() -> void:
	_clear_services()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var service := FakeParcelService.new()
	service.parcels = [FakeParcel.new(&"lot_s", &"park", _rect(-20, -20, 20, 20))]
	ServiceLocator.register(&"parcels", service)
	var previous_settings := GameSettings.current
	GameSettings.current = null

	var view := MiniMapView.new()
	root.add_child(view)
	view.size = VIEW_SIZE
	view.refresh_world()
	var redraws_before := view.get_redraw_count()
	var refresh_before := view.get_refresh_count()
	for i in 4:
		view.advance(1.0 / MiniMapView.REFRESH_HZ + 0.001)
	view.refresh_world()
	view.refresh_world()
	check_eq(view.get_refresh_count(), refresh_before + 4, "the 12 Hz refresh still steps")
	check_eq(
		view.get_redraw_count(),
		redraws_before,
		"a frame where nothing changed requests no redraw"
	)

	# A real change does request a redraw.
	EventBus.setting_changed.emit(&"access/palette", &"tritanopia")
	check_true(
		view.get_redraw_count() > redraws_before,
		"a palette change requests a redraw"
	)
	EventBus.setting_changed.emit(&"access/palette", &"standard")
	GameSettings.current = previous_settings
	view.free()
	ServiceLocator.unregister(&"parcels", service)
