extends "res://tests/TestCase.gd"
## UX3.2 - colour-blind zone tints in the world and the planner preview.
##
## Zone tints come from `GameSettings.palette_colors()` for the active `access/palette`
## (PLAN §3.3). The world overlay (`ZoneOverlayMesh`) and the planner preview
## (`OverlayLayers` / `PlanOverlay`) read the live settings node duck-typed and follow
## `EventBus.setting_changed`, recolouring live without new nodes or new geometry.

const SETTINGS_TAG := "ux32_settings"
const PALETTES: Array[StringName] = [&"standard", &"deuteranopia", &"protanopia", &"tritanopia"]


class CountingOverlay extends ZoneOverlayMesh:
	var rebuilds := 0

	func rebuild_now() -> void:
		rebuilds += 1
		super.rebuild_now()


func _settings() -> GameSettings:
	var path := session_dir(SETTINGS_TAG) + "/ux32.cfg"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var settings := GameSettings.new()
	settings.settings_path = path
	settings.name = "GameSettings"
	get_tree_root().add_child(settings)
	settings.load_settings()
	return settings


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _remove_settings_file() -> void:
	var path := session_dir(SETTINGS_TAG) + "/ux32.cfg"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z), Vector2(x + width, z), Vector2(x + width, z + height), Vector2(x, z + height),
	])


func _parcel(points: PackedVector2Array, zone_value: int, parcel_id: String) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(parcel_id)
	parcel.zone = zone_value as ZoneParcel.Zone
	parcel.assign_polygon(points, 0.0)
	return parcel


func _manager() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), int(ZoneParcel.Zone.RESIDENTIAL), "lot_res"))
	manager.add_parcel(_parcel(_rect(30, 0, 20, 20), int(ZoneParcel.Zone.COMMERCIAL), "lot_com"))
	manager.add_parcel(_parcel(_rect(60, 0, 20, 20), int(ZoneParcel.Zone.CIVIC), "lot_civ"))
	manager.add_parcel(_parcel(_rect(90, 0, 20, 20), int(ZoneParcel.Zone.PARK), "lot_park"))
	return manager


func _preview_result() -> Dictionary:
	var lot_res := {
		"key": &"b/lot_0", "kind": &"lot", "zone": int(ZoneParcel.Zone.RESIDENTIAL),
		"polygon": _rect(0, 10, 20, 20), "frontage_edge": &"e1", "depth_m": 20.0, "garage": &"front",
	}
	var lot_com := {
		"key": &"b/lot_1", "kind": &"lot", "zone": int(ZoneParcel.Zone.COMMERCIAL),
		"polygon": _rect(30, 10, 20, 20), "frontage_edge": &"e1", "depth_m": 20.0, "garage": &"front",
	}
	return {
		"version": 1,
		"revision": 1,
		"boundary": _rect(0, 0, 100, 100),
		"edge_rows": [
			{"key": &"south", "start": Vector2(0, 0), "end": Vector2(100, 0), "bulge_h": 0.0},
		],
		"street_graph": {
			"nodes": [],
			"edges": [{
				"key": &"e1", "class": &"local",
				"points": PackedVector2Array([Vector2(-5, 5), Vector2(120, 5)]),
				"half_width": 3.0,
			}],
		},
		"blocks": [],
		"lots": [lot_res, lot_com],
		"zones": [
			{"zone": int(ZoneParcel.Zone.RESIDENTIAL), "polygon": _rect(0, 60, 20, 20)},
			{"zone": int(ZoneParcel.Zone.COMMERCIAL), "polygon": _rect(25, 60, 20, 20)},
			{"zone": int(ZoneParcel.Zone.CIVIC), "polygon": _rect(50, 60, 20, 20)},
			{"zone": int(ZoneParcel.Zone.PARK), "polygon": _rect(75, 60, 20, 20)},
		],
		"entries": [],
		"issues": [],
	}


func _same_rgb(got: Color, want: Color) -> bool:
	return absf(got.r - want.r) <= 0.01 and absf(got.g - want.g) <= 0.01 \
		and absf(got.b - want.b) <= 0.01


func _has_colour(colors: PackedColorArray, want: Color) -> bool:
	for colour in colors:
		if _same_rgb(colour, want) and absf(colour.a - want.a) <= 0.02:
			return true
	return false


func _fill_colors(mesh: ArrayMesh) -> PackedColorArray:
	var out := PackedColorArray()
	if mesh == null:
		return out
	for surface in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var colours: Variant = arrays[Mesh.ARRAY_COLOR]
		if colours is PackedColorArray:
			out.append_array(colours as PackedColorArray)
	return out


func _mesh_has_colour(mesh: ArrayMesh, want: Color) -> bool:
	if mesh == null:
		return false
	for surface in mesh.get_surface_count():
		var colours: Variant = mesh.surface_get_arrays(surface)[Mesh.ARRAY_COLOR]
		if colours is PackedColorArray and _has_colour(colours as PackedColorArray, want):
			return true
	return false


func _node_count(root: Node) -> int:
	var total := 1
	for child in root.get_children():
		total += _node_count(child)
	return total


func test_every_palette_tints_world_lots_and_preview() -> void:
	var settings := _settings()
	var manager := _manager()
	var overlay := ZoneOverlayMesh.new()
	overlay.manager = manager
	get_tree_root().add_child(overlay)
	var plan := PlanOverlay.new()
	get_tree_root().add_child(plan)
	plan.set_result(_preview_result())
	var flat := func(_x: float, _z: float) -> float: return 0.0

	for palette in PALETTES:
		check_true(settings.set_value(&"access/palette", palette), "%s can be selected" % String(palette))
		var expected := GameSettings.palette_colors(palette)
		var res: Color = expected[&"residential"]
		var com: Color = expected[&"commercial"]
		var civ: Color = expected[&"civic"]
		var park: Color = expected[&"park"]

		check_eq(overlay.get_palette(), palette, "%s reaches the world overlay" % String(palette))
		check_true(_same_rgb(overlay.get_zone_color(int(ZoneParcel.Zone.RESIDENTIAL)), res), "world residential colour matches palette_colors for %s" % String(palette))
		check_true(_same_rgb(overlay.get_zone_color(int(ZoneParcel.Zone.COMMERCIAL)), com), "world commercial colour matches palette_colors for %s" % String(palette))
		check_true(_same_rgb(overlay.get_zone_color(int(ZoneParcel.Zone.CIVIC)), civ), "world civic colour matches palette_colors for %s" % String(palette))
		check_true(_same_rgb(overlay.get_zone_color(int(ZoneParcel.Zone.PARK)), park), "world park colour matches palette_colors for %s" % String(palette))
		var world_colors := _fill_colors(overlay.mesh)
		check_true(_has_colour(world_colors, Color(res, ZoneOverlayMesh.BASE_ALPHA)), "world residential lot fill matches palette_colors for %s" % String(palette))
		check_true(_has_colour(world_colors, Color(com, ZoneOverlayMesh.BASE_ALPHA)), "world commercial lot fill matches palette_colors for %s" % String(palette))
		check_true(_has_colour(world_colors, Color(civ, ZoneOverlayMesh.BASE_ALPHA)), "world civic lot fill matches palette_colors for %s" % String(palette))
		check_true(_has_colour(world_colors, Color(park, ZoneOverlayMesh.BASE_ALPHA)), "world park lot fill matches palette_colors for %s" % String(palette))

		check_true(_same_rgb(OverlayLayers.zone_color_for(int(ZoneParcel.Zone.RESIDENTIAL), palette), res), "preview residential tint matches palette_colors for %s" % String(palette))
		var lot_fill := OverlayLayers.lot_fill_color(int(ZoneParcel.Zone.RESIDENTIAL), palette)
		var com_fill := OverlayLayers.lot_fill_color(int(ZoneParcel.Zone.COMMERCIAL), palette)
		check_true(_same_rgb(lot_fill, res), "preview residential lot colour matches palette_colors for %s" % String(palette))
		check_true(_same_rgb(com_fill, com), "preview commercial lot colour matches palette_colors for %s" % String(palette))
		check_almost(lot_fill.a, OverlayLayers.LOT_FILL_ALPHA, 0.0001, "preview keeps the HV1.5 lot fill opacity")
		var layers := OverlayLayers.build(_preview_result(), {}, flat, palette)
		var preview_colors := PackedColorArray()
		for surface in layers[&"lots"]:
			preview_colors.append_array((surface as Dictionary).get("colors", PackedColorArray()) as PackedColorArray)
		check_true(_has_colour(preview_colors, lot_fill), "built preview residential fill matches palette_colors for %s" % String(palette))
		check_true(_has_colour(preview_colors, com_fill), "built preview commercial fill matches palette_colors for %s" % String(palette))
		var wash_res := Color(res, OverlayLayers.ZONE_FILL_ALPHA)
		var wash_com := Color(com, OverlayLayers.ZONE_FILL_ALPHA)
		var wash_civ := Color(civ, OverlayLayers.ZONE_FILL_ALPHA)
		var wash_park := Color(park, OverlayLayers.ZONE_FILL_ALPHA)
		check_true(_has_colour(preview_colors, wash_res), "built preview residential zone wash matches palette_colors for %s" % String(palette))
		check_true(_has_colour(preview_colors, wash_com), "built preview commercial zone wash matches palette_colors for %s" % String(palette))
		check_true(_has_colour(preview_colors, wash_civ), "built preview civic zone wash matches palette_colors for %s" % String(palette))
		check_true(_has_colour(preview_colors, wash_park), "built preview park zone wash matches palette_colors for %s" % String(palette))

		check_eq(plan.get_palette(), palette, "PlanOverlay follows %s" % String(palette))
		var lots_mesh := plan.get_layer_mesh(&"lots")
		check_true(_mesh_has_colour(lots_mesh, lot_fill), "PlanOverlay lots layer shows the residential tint for %s" % String(palette))
		check_true(_mesh_has_colour(lots_mesh, com_fill), "PlanOverlay lots layer shows the commercial tint for %s" % String(palette))
		check_true(_mesh_has_colour(lots_mesh, wash_res), "PlanOverlay lots layer shows the residential zone wash for %s" % String(palette))
		check_true(_mesh_has_colour(lots_mesh, wash_com), "PlanOverlay lots layer shows the commercial zone wash for %s" % String(palette))
		check_true(_mesh_has_colour(lots_mesh, wash_civ), "PlanOverlay lots layer shows the civic zone wash for %s" % String(palette))
		check_true(_mesh_has_colour(lots_mesh, wash_park), "PlanOverlay lots layer shows the park zone wash for %s" % String(palette))
		check_true(_mesh_has_colour(plan.get_layer_mesh(&"lines"), OverlayLayers.LOT_LINE), "crisp lot outline kept for %s" % String(palette))
		check_true(OverlayLayers.LOT_FILL_ALPHA >= 0.5, "flat lot fill stays readable over grass")

	_dispose(plan)
	_dispose(overlay)
	_dispose(manager)
	_dispose(settings)
	_remove_settings_file()


func test_setting_changed_recolours_without_new_nodes() -> void:
	var settings := _settings()
	check_true(settings.set_value(&"access/palette", &"standard"), "starts on standard")
	var manager := _manager()
	var overlay := ZoneOverlayMesh.new()
	overlay.manager = manager
	get_tree_root().add_child(overlay)
	var plan := PlanOverlay.new()
	get_tree_root().add_child(plan)
	plan.set_result(_preview_result())

	var root := get_tree_root()
	var nodes_before := _node_count(root)
	var geometry_before := overlay.get_geometry_builds()
	var plan_geometry_before := plan.get_geometry_builds()
	var world_mesh_before := overlay.mesh
	var layer_meshes: Dictionary = {}
	var layer_nodes: Array[Node] = []
	for layer_name in plan.get_layer_names():
		layer_meshes[layer_name] = plan.get_layer_mesh(layer_name)
		layer_nodes.append(plan.get_layer_instance(layer_name))
	var standard := GameSettings.palette_colors(&"standard")
	var deuteranopia := GameSettings.palette_colors(&"deuteranopia")
	var tritanopia := GameSettings.palette_colors(&"tritanopia")
	check_true(_same_rgb(overlay.get_zone_color(int(ZoneParcel.Zone.RESIDENTIAL)), standard[&"residential"]), "starts on standard residential")

	# A direct setting_changed event is enough to recolour both surfaces.
	EventBus.setting_changed.emit(&"access/palette", &"deuteranopia")
	check_eq(overlay.get_palette(), &"deuteranopia", "world overlay follows the event")
	check_eq(plan.get_palette(), &"deuteranopia", "preview follows the event")
	check_true(_same_rgb(overlay.get_zone_color(int(ZoneParcel.Zone.RESIDENTIAL)), deuteranopia[&"residential"]), "world residential lot recolours on the event")
	check_true(_same_rgb(overlay.get_zone_color(int(ZoneParcel.Zone.COMMERCIAL)), deuteranopia[&"commercial"]), "world commercial lot recolours on the event")
	check_true(_has_colour(_fill_colors(overlay.mesh), Color(deuteranopia[&"residential"], ZoneOverlayMesh.BASE_ALPHA)), "world mesh vertex colours follow the event")
	check_true(_mesh_has_colour(plan.get_layer_mesh(&"lots"), OverlayLayers.lot_fill_color(int(ZoneParcel.Zone.RESIDENTIAL), &"deuteranopia")), "preview mesh recolours on the event")
	check_true(_mesh_has_colour(plan.get_layer_mesh(&"lots"), Color(deuteranopia[&"residential"], OverlayLayers.ZONE_FILL_ALPHA)), "preview zone wash recolours on the event")
	check_eq(overlay.get_geometry_builds(), geometry_before, "world recolour reuses the cached geometry (no re-triangulation or terrain sampling)")
	check_eq(plan.get_geometry_builds(), plan_geometry_before, "preview recolour rewrites colours in place (no geometry rebuild)")
	check_eq(_node_count(root), nodes_before, "no node is created by the recolour")
	check_true(overlay.mesh == world_mesh_before, "the world recolour keeps its live ArrayMesh resource")
	for layer_name in plan.get_layer_names():
		check_true(plan.get_layer_mesh(layer_name) == layer_meshes[layer_name], "preview keeps its '%s' ArrayMesh" % String(layer_name))
		check_true(plan.get_layer_instance(layer_name) == layer_nodes[plan.get_layer_names().find(layer_name)], "preview keeps its '%s' node" % String(layer_name))

	# The real settings path emits the same signal.
	check_true(settings.set_value(&"access/palette", &"tritanopia"), "select tritanopia")
	check_eq(overlay.get_palette(), &"tritanopia", "world overlay follows the setting")
	check_eq(plan.get_palette(), &"tritanopia", "preview follows the setting")
	check_true(_has_colour(_fill_colors(overlay.mesh), Color(tritanopia[&"residential"], ZoneOverlayMesh.BASE_ALPHA)), "world mesh shows tritanopia residential")
	var tritanopia_lots := plan.get_layer_mesh(&"lots")
	check_true(_mesh_has_colour(tritanopia_lots, OverlayLayers.lot_fill_color(int(ZoneParcel.Zone.RESIDENTIAL), &"tritanopia")), "preview mesh shows tritanopia residential")
	check_true(_mesh_has_colour(tritanopia_lots, Color(tritanopia[&"residential"], OverlayLayers.ZONE_FILL_ALPHA)), "preview mesh shows the tritanopia residential zone wash")
	check_true(_mesh_has_colour(tritanopia_lots, Color(tritanopia[&"commercial"], OverlayLayers.ZONE_FILL_ALPHA)), "preview mesh shows the tritanopia commercial zone wash")
	check_true(_mesh_has_colour(tritanopia_lots, Color(tritanopia[&"civic"], OverlayLayers.ZONE_FILL_ALPHA)), "preview mesh shows the tritanopia civic zone wash")
	check_true(_mesh_has_colour(tritanopia_lots, Color(tritanopia[&"park"], OverlayLayers.ZONE_FILL_ALPHA)), "preview mesh shows the tritanopia park zone wash")
	check_eq(overlay.get_geometry_builds(), geometry_before, "second recolour still rebuilds no geometry")
	check_eq(plan.get_geometry_builds(), plan_geometry_before, "second preview recolour rebuilds no geometry")
	check_eq(_node_count(root), nodes_before, "second recolour adds no node")

	# An unrelated setting must not touch the zone colours or rebuild.
	var rebuilds_before := overlay.get_geometry_builds()
	EventBus.setting_changed.emit(&"game/show_tips", false)
	check_eq(overlay.get_palette(), &"tritanopia", "an unrelated setting leaves the palette alone")
	check_eq(overlay.get_geometry_builds(), rebuilds_before, "an unrelated setting rebuilds no geometry")
	check_eq(plan.get_geometry_builds(), plan_geometry_before, "an unrelated setting rebuilds no preview geometry")

	_dispose(plan)
	_dispose(overlay)
	_dispose(manager)
	_dispose(settings)
	_remove_settings_file()
