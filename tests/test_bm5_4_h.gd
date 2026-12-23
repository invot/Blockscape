extends "res://tests/TestCase.gd"
## BM5.4 (lane H): the shared path choices, their binding to PathSurfaces and the path
## tool's published actions (fixtures for the tool), the sliced minimap, the tips'
## Reduce motion switch.



class FakePaths:
	extends RefCounted
	var rows: Array[Dictionary] = []

	func get_ribbons(_area: Rect2) -> Array[Dictionary]:
		return rows


class FakeSession:
	extends RefCounted
	signal changed()
	signal message_posted(text: String)
	var message_level: StringName = &"info"
	var actions: Array[StringName] = []
	var hud: BlockBuilderHud
	var closes := true

	func get_snapshot() -> Dictionary:
		return {"tool": &"select", "name": "Cottage", "mode": &"new", "primary_label": "Build it",
			"can_build": true, "selected": {}, "selection": [] as Array[int], "styles": [], "roofs": [],
			"windows": [], "materials": [], "paints": [], "roof_colors": [], "decor_items": [], "cut": {}, "can": {}}

	func request_action(action: StringName, _payload: Dictionary = {}) -> bool:
		actions.append(action)
		if action == &"close" and closes:
			hud.unbind_session()
		return true

	func list_designs() -> Array[Dictionary]:
		return []


class FakeParcel:
	extends RefCounted
	var id: StringName
	var zone: StringName = &"residential"
	var polygon: PackedVector2Array

	func _init(i: int) -> void:
		id = StringName("lot_%d" % i)
		var at := Vector2(-180 + (i % 20) * 18, -180 + (i / 20) * 18)
		polygon = PackedVector2Array([at, at + Vector2(14, 0), at + Vector2(14, 14), at + Vector2(0, 14)])


class FakeParcels:
	extends RefCounted
	var parcels: Array = []

	func get_parcels() -> Array:
		return parcels


var _sent: Array[StringName] = []
var _toasts: Array[String] = []


func _on_action(id: StringName, _target: Object) -> void:
	_sent.append(id)


func _on_toast(_severity: int, message: String) -> void:
	_toasts.append(message)


func _ids(rows: Array) -> Array:
	return rows.map(func(row: Dictionary) -> Variant: return row.get("id"))


func _category(tree: Array, id: StringName) -> Dictionary:
	for category: Dictionary in tree:
		if category["id"] == id:
			return category
	return {}


func test_the_choices_come_from_path_surfaces() -> void:
	var choices := BuilderPathChoices.choices(true)
	check_eq(choices.size(), PathSurfaces.IDS.size() + 3, "seven surfaces and three modes")
	for i in PathSurfaces.IDS.size():
		var surface: StringName = PathSurfaces.IDS[i]
		var row := choices[i]
		check_eq(row["action"], StringName("path_pick:" + String(surface)), "BM5.1's pick action")
		check_eq(row["label"], PathSurfaces.label(surface), "the surface's own name")
		var price := HudFormat.format_money(int(PathSurfaces.row(surface)["cents_per_m2"]))
		check_true(str(row["description"]).contains(price + " per m²"), "price from PathSurfaces")
		check_true(str(row["description"]).contains("%.1f m wide" % float(PathSurfaces.row(surface)["width_m"])), "width in metres")
		check_eq(BuilderPathChoices.surface_of(row["id"]), surface, "the tile names its surface")
	check_eq(choices.slice(7).map(func(row: Dictionary) -> Variant: return row["action"]),
		[&"path_edit", &"path_replace", &"path_erase"], "BM5.1's mode actions")
	for row in BuilderPathChoices.choices(false).slice(7):
		check_eq(row.get("blocked", ""), BuilderPathChoices.NO_PATHS, "a mode with nothing to act on says why")


func test_build_and_terrain_show_one_list() -> void:
	var context := {"community_count": 1, "parcel_count": 4, "path_count": 2, "path_picked": &"brick", "path_mode": 0}
	var build := _category(FlyoutContent.tree_for(&"build", context), &"paths")
	var terrain := _category(FlyoutContent.tree_for(&"landscape", context), &"paths")
	check_eq(build.get("label"), "Paths", "Build has the category")
	check_eq(_ids(build["items"]), _ids(terrain["items"]), "the same choices in both")
	var labels: Array = []
	for row: Dictionary in terrain["items"]:
		if row.get("kind") == &"tile":
			check_false(labels.has(row["label"]), "no label twice: %s" % row["label"])
			check_ne(row["label"], terrain["label"], "a tile does not repeat its category")
			labels.append(row["label"])
			check_eq(bool(row.get("active", false)), row["id"] == &"path:brick", "the picked surface reads as on")
	var none := {"community_count": 0, "parcel_count": 0}
	check_false(bool(_category(FlyoutContent.tree_for(&"build", none), &"paths")["enabled"]), "Build waits for lots")
	check_true(bool(_category(FlyoutContent.tree_for(&"landscape", none), &"paths")["enabled"]), "Terrain never does")
	var off := _category(FlyoutContent.tree_for(&"landscape", {"path_tool": false}), &"paths")
	check_eq([off["enabled"], off["disabled_reason"]], [false, BuilderPathChoices.NO_TOOL], "a disabled category says why")


func test_a_choice_arms_the_tool_or_says_why_not() -> void:
	_sent.clear()
	_toasts.clear()
	EventBus.action_requested.connect(_on_action)
	EventBus.toast.connect(_on_toast)
	var previous: Object = ServiceLocator.get_service(&"path_surfaces")
	ServiceLocator.unregister(&"path_surfaces")
	check_false(BuilderPathChoices.send(&"path_pick:dirt"), "no path lane, nothing armed")
	var paths := FakePaths.new()
	ServiceLocator.register(&"path_surfaces", paths)
	check_false(BuilderPathChoices.send(&"path_erase"), "nothing to erase")
	check_eq(_toasts, [BuilderPathChoices.NO_TOOL, BuilderPathChoices.NO_PATHS], "both refusals are sentences")
	paths.rows = [{"path_id": &"path_1"}, {"path_id": &"path_1"}]
	check_eq(BuilderPathChoices.path_count(), 1, "pieces of one path count once")
	check_true(BuilderPathChoices.send(&"path_erase"), "now it acts")
	check_true(BuilderPathChoices.send(&"path_pick:gravel"), "a surface arms Draw")
	check_eq(_sent, [&"path_erase", &"path_pick:gravel"], "only the published actions")
	EventBus.action_requested.disconnect(_on_action)
	EventBus.toast.disconnect(_on_toast)
	ServiceLocator.unregister(&"path_surfaces", paths)
	if previous != null:
		ServiceLocator.register(&"path_surfaces", previous)


func test_the_builder_closes_the_design_before_arming() -> void:
	_sent.clear()
	EventBus.action_requested.connect(_on_action)
	var previous: Object = ServiceLocator.get_service(&"path_surfaces")
	ServiceLocator.unregister(&"path_surfaces")
	var paths := FakePaths.new()
	ServiceLocator.register(&"path_surfaces", paths)
	var hud := BlockBuilderHud.new()
	get_tree_root().add_child(hud)
	var session := FakeSession.new()
	session.hud = hud
	session.closes = false
	check_true(hud.bind_session(session), "bound")
	hud.call("_choose_path", &"path_erase")
	check_eq(session.actions, [] as Array[StringName], "a choice that cannot act leaves the design open")
	hud.call("_choose_path", &"path_pick:brick")
	check_eq(session.actions, [&"close"] as Array[StringName], "it asks to close")
	check_true(_sent.is_empty(), "a refused close arms nothing")
	session.closes = true
	hud.call("_choose_path", &"path_pick:brick")
	check_eq(_sent, [&"path_pick:brick"], "the closed design arms the same tool as Terrain")
	get_tree_root().remove_child(hud)
	hud.free()
	EventBus.action_requested.disconnect(_on_action)
	ServiceLocator.unregister(&"path_surfaces", paths)
	if previous != null:
		ServiceLocator.register(&"path_surfaces", previous)


func test_every_surface_has_its_own_picture() -> void:
	var seen: Array[PackedByteArray] = []
	for surface: StringName in PathSurfaces.IDS:
		var data := BuilderPathChoices.swatch(surface).get_image().get_data()
		check_false(seen.has(data), "%s looks different" % surface)
		seen.append(data)


func test_the_sliced_minimap_paints_what_a_full_read_paints() -> void:
	var previous: Object = ServiceLocator.get_service(&"parcels")
	ServiceLocator.unregister(&"parcels")
	var parcels := FakeParcels.new()
	for i in 400:
		parcels.parcels.append(FakeParcel.new(i))
	var view := MiniMapView.new()
	get_tree_root().add_child(view)
	view.size = Vector2(140, 140)
	view.refresh_world()
	ServiceLocator.register(&"parcels", parcels)
	for i in 200:
		view.advance(1.0 / 60.0)
	var painted: Object = view.get("_painted")
	check_eq(view.get_snapshot().get_parcel_count(), 400, "the slices read every lot")
	var whole := MiniMapView.Painter.new(view.get_snapshot(), view.get_bounds(), view.size, view.get("_layers"))
	whole.step(9223372036854775807)
	check_eq(painted.get("points"), whole.points, "and paint the same triangles")
	check_eq(painted.get("indices"), whole.indices, "in the same order")
	var redraws := view.get_redraw_count()
	for i in 60:
		view.advance(1.0 / 60.0)
	check_eq(view.get_redraw_count(), redraws, "an unchanged district requests no redraw")
	get_tree_root().remove_child(view)
	view.free()
	ServiceLocator.unregister(&"parcels", parcels)
	if previous != null:
		ServiceLocator.register(&"parcels", previous)


func test_roads_and_contours_keep_their_shape() -> void:
	var straight := PackedVector2Array()
	var curve := PackedVector2Array()
	for i in 401:
		straight.append(Vector2(i * 0.5, 3.0))
		curve.append(Vector2.from_angle(PI * i / 400.0) * 60.0)
	check_eq(MiniMapSnapshot.simplify(straight).size(), 2, "a straight road is one chord")
	var kept := MiniMapSnapshot.simplify(curve)
	check_true(kept.size() > 8 and kept.size() < 100, "a curve keeps enough of its points")
	var worst := 0.0
	for point in curve:
		var best := INF
		for i in kept.size() - 1:
			best = minf(best, point.distance_to(Geometry2D.get_closest_point_to_segment(point, kept[i], kept[i + 1])))
		worst = maxf(worst, best)
	check_lt(worst, 0.3, "within a tenth of a map pixel")
	var samples := PackedFloat32Array()
	for i in 41 * 41:
		samples.append(float(i % 41) * 0.5 + float(i / 41) * 0.3)
	var bounds := Rect2(-200, -200, 400, 400)
	var job := MiniMapSnapshot.ContourJob.new(samples, 41, 41, bounds, 10.0, 5.0)
	while not job.step(Time.get_ticks_usec() + 100):
		pass
	check_eq(job.segments, MiniMapSnapshot.contours_from_grid(samples, 41, 41, bounds, 10.0, 5.0), "sliced contours match")


func test_tips_follow_the_reduce_motion_switch() -> void:
	var previous: Object = ServiceLocator.get_service(&"environment")
	ServiceLocator.unregister(&"environment")
	var environment := EnvironmentService.new()
	ServiceLocator.register(&"environment", environment)
	var tips: Control = (load("res://ui/community/planner_tips.gd") as GDScript).new()
	get_tree_root().add_child(tips)
	var was := bool(tips.call("is_reduced_motion"))
	environment.set_reduced_motion(not was)
	check_eq(tips.call("is_reduced_motion"), not was, "the switch reaches a tip that is up")
	environment.set_reduced_motion(was)
	check_eq(tips.call("is_reduced_motion"), was, "and back")
	get_tree_root().remove_child(tips)
	tips.free()
	ServiceLocator.unregister(&"environment", environment)
	environment.free()
	if previous != null:
		ServiceLocator.register(&"environment", previous)
