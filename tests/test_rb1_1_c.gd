extends "res://tests/TestCase.gd"
## Compare contacts to triangle intersections rather than to another analytic predictor.
const Recipes := preload("res://assets/road_building/SurfaceRecipes.gd")
const Fixture := preload("res://tests/acceptance/road_building/rb1/fixtures.gd")


func test_legacy_and_authored_surfaces_after_disk_load() -> void:
	var counters := Ids.snapshot()
	var network := RoadNetwork.new()
	network.set_emissions_enabled(false)
	network.apply_state(Fixture.rows())
	var state := network.save_state()
	var game := SaveGame.new()
	game.sections = {&"roads": state}
	var path := "user://rb1_surface_%s.res" % OS.get_process_id()
	check_eq(ResourceSaver.save(game, path), OK, "save surface rows")
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check_true(loaded != null, "independent disk copy")
	if loaded:
		network.clear()
		check_eq(network.load_state(loaded.get_section(&"roads")), OK, "read saved rows")
		check_eq(network.save_state(), state, "IDs, finishes, costs and geometry")
		var walk := network.get_segment(&"private")
		check_eq(walk.lot_id, &"house_lot", "private path retains its parcel")
		check_eq(walk.profile.surface, PathSurfaces.GRAVEL, "private gravel")
		check_true(network.query_edges_in_rect(Rect2(-20, 13, 4, 5)).is_empty(), "no private frontage")
		check_eq(network.get_segment(&"walk").profile.surface, &"", "legacy walk")
		check_true(network.get_segment(&"deck").is_bridge, "preserve deck")
		var street := network.get_segment(&"frontage")
		var mesh := RoadMeshBuilder.build(street)
		var heights := StreetHeights.new(network)
		var lane := heights.height_at(Vector2(-32, 1.7))
		var curb := heights.height_at(Vector2(-32, 6.8))
		check_almost(curb - lane, 0.15, 0.001, "ordinary curb")
		for z: float in [-6.8, -4.2, -1.7, 1.7, 4.2, 6.8]:
			var point := Vector2(-32.13, z)
			var top := Fixture.visible_top(mesh, point)
			check_true(is_finite(top), "visible triangle at %s" % point)
			check_almost(top, heights.height_at(point), 0.02, "contact at %s" % point)
	network.free()
	Ids.restore(counters)


func test_taper_page_pairs_load_without_fallback() -> void:
	for pair: String in ["left", "right", "second_left", "second_right", "two_way_right"]:
		var add := Recipes.resolve("add_" + pair)
		var end := Recipes.resolve("end_" + pair)
		check_false(add.fallback or end.fallback, "real taper resources for " + pair)
		check_ne(add.source, end.source, "opposing source pages")
		check_eq(add.right, end.left, "wide port continuity")
		check_eq(add.left, end.right, "narrow port continuity")
		for row: Dictionary in [add, end]:
			check_true(row.texture is Texture2D, "imported page")
			check_eq(row.repeat_m, 0.0, "no taper tiling")
			check_true(row.texture.resource_path.begins_with("res://assets/road_building/pages/"), "portable import")


func test_loaded_producers_use_the_catalogue() -> void:
	var counters := Ids.snapshot()
	var previous := RoadService.get_network()
	var curbs := RoadService.capture_curb_state()
	var root := preload("res://systems/roads/RoadRoot.tscn").instantiate() as RoadRoot
	var network := root.get_node("RoadNetwork") as RoadNetwork
	network.set_emissions_enabled(false)
	check_eq(network.load_state(Fixture.rows()), OK, "district fixture loaded")
	get_tree_root().add_child(root)
	var layer := root.get_node("RoadMeshes")
	for key: String in ["frontage", "main", "bend", "through", "ring0", "deck", "walk", "junction_junction"]:
		var instance := layer.get_node_or_null(NodePath(key)) as MeshInstance3D
		check_true(instance != null, "real district instance " + key)
		if instance != null:
			# BM11.8: the player chose the earlier look; streets share the root's own materials.
			var selected := _surfaces(instance)
			check_true(selected.has("sidewalk" if key == "walk" else "asphalt"), "surface of %s, saw %s" % [key, selected.keys()])
			for material: Material in selected.values():
				check_true(material != null, "finish on " + key)
			if key not in ["walk", "deck"]:
				check_eq(selected.get("sidewalk"), root._ensure_sidewalk(), "paving on " + key)

	var state := network.capture_state()
	var draft := PackedVector3Array([Vector3(80, 0, -24), Vector3(115, 0, -24)])
	root.preview.show_draft(draft, root.library.get_profile(&"street"), true)
	var ghost := {}
	for child in root.preview.get_children():
		if child is MeshInstance3D and child.visible and child.mesh is ArrayMesh:
			ghost.merge(_surfaces(child))
	check_eq(ghost.get("asphalt"), root._material_for("asphalt", root.library.get_profile(&"street")), "street ghost shares the live asphalt")
	check_eq(ghost.get("sidewalk"), root._ensure_sidewalk(), "street ghost shares the live paving")
	root.preview.clear()
	check_eq(state, network.capture_state(), "ghost is read-only")
	root.free()
	RoadService.set_network(previous if is_instance_valid(previous) else null)
	if is_instance_valid(previous):
		RoadService.restore_curb_state(curbs)
	Ids.restore(counters)


func _surfaces(instance: MeshInstance3D) -> Dictionary:
	var out := {}
	for surface in instance.mesh.get_surface_count():
		out[instance.mesh.surface_get_name(surface)] = instance.get_active_material(surface)
	return out


func _materials(instance: MeshInstance3D, site := false) -> Array[String]:
	var keys: Array[String] = []
	for surface in instance.mesh.get_surface_count():
		var material := instance.get_active_material(surface)
		if material == null or not material.has_meta("recipe_key"):
			continue
		var key := String(material.get_meta("recipe_key"))
		var row := Recipes.resolve(key)
		check_false(row.fallback, "exact recipe " + key)
		if material is StandardMaterial3D:
			check_eq(material.albedo_texture, row.texture, "source binding for " + key)
		elif material is ShaderMaterial:
			var slot := "asphalt" if key == "asphalt" else "lanes"
			if site:
				slot = "page"
				check_eq(material.get_shader_parameter("bed"), Recipes.resolve("asphalt").texture, "site base")
			check_eq(material.get_shader_parameter(slot), row.texture, "shader source " + key)
			if key == "straight":
				check_eq(material.get_shader_parameter("parking"), Recipes.resolve("curbside").texture, "parking overlay")
		keys.append(key)
	return keys


func test_site_recipes_on_layout_polygons() -> void:
	var parking := MeshInstance3D.new()
	parking.mesh = SitePreview.build_mesh(Fixture.site(-34))
	check_true(parking.mesh.get_surface_count() > 0, "real parking and driveway mesh")
	var keys := _materials(parking, true)
	for key: String in ["aisle", "hatch"]:
		check_true(keys.has(key), "missing site layer " + key)
	for angle: String in ["90", "45_left", "45_right"]:
		for kind: String in ["standard", "accessible", "ev"]:
			var key := "stall_%s_%s" % [angle, kind]
			check_true(keys.has(key), "missing site recipe " + key)
	parking.free()
