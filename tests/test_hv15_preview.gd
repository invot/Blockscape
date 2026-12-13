extends "res://tests/TestCase.gd"
## HUD v2 HV1.5: planner dimension labels on pills, clamped inside the screen and never
## overlapping; lot previews as flat zone-tinted plates with one fill opacity.


func test_two_labels_on_the_same_spot_do_not_overlap() -> void:
	var accepted: Array[Rect2] = []
	var first := Rect2(100, 100, 80, 24)
	check_false(DimensionLabels.overlaps_any(first, accepted), "the first label is free")
	accepted.append(first)
	var second := Rect2(110, 104, 80, 24)
	check_true(DimensionLabels.overlaps_any(second, accepted), "a second label on the same spot collides")
	var clear := Rect2(100, 140, 80, 24)
	check_false(DimensionLabels.overlaps_any(clear, accepted), "a label below it is free")


func test_a_label_near_the_edge_is_clamped_inside() -> void:
	var screen := Vector2(1280, 720)
	var right := DimensionLabels.clamp_rect(Rect2(1250, 300, 80, 24), screen, 6.0)
	check_almost(right.end.x, 1274.0, 0.01, "pulled in from the right edge")
	var corner := DimensionLabels.clamp_rect(Rect2(-40, -10, 80, 24), screen, 6.0)
	check_eq(corner.position, Vector2(6, 6), "pulled in from the top-left corner")
	var inside := Rect2(400, 300, 80, 24)
	check_eq(DimensionLabels.clamp_rect(inside, screen, 6.0), inside, "an inside label does not move")


func test_the_dragged_label_survives_a_collision() -> void:
	var root := get_tree_root()
	if root == null:
		return
	var world := Node3D.new()
	root.add_child(world)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.global_position = Vector3(0, 60, 40)
	camera.look_at(Vector3.ZERO)
	camera.current = true
	var labels := DimensionLabels.new()
	world.add_child(labels)
	labels.set_items([
		{"text": "12.0 m", "position": Vector3(0, 0, 0)},
		{"text": "9.5 m", "position": Vector3(0.2, 0, 0.1), "dragged": true},
	])
	labels.update_view(camera)
	var shown := labels.get_active_texts()
	check_eq(shown.size(), 1, "one of two coincident labels is dropped")
	check_true(shown.has("9.5 m"), "the dragged item's label wins")
	check_eq(labels.get_resolved_rects().size(), 1, "one resolved rect")
	var pill := labels.get_pill(1)
	check_true(pill != null and pill.visible, "the shown label sits on its pill")
	check_false(labels.get_pill(0).visible, "the dropped label's pill hides with it")
	labels.set_items([
		{"text": "12.0 m", "position": Vector3(-15, 0, 0)},
		{"text": "9.5 m", "position": Vector3(15, 0, 0)},
	])
	labels.update_view(camera)
	check_eq(labels.get_active_texts().size(), 2, "labels apart both show")
	world.free()


func test_lot_fill_and_outline_come_from_one_place() -> void:
	for zone in 5:
		check_almost(OverlayLayers.lot_fill_color(zone).a, OverlayLayers.LOT_FILL_ALPHA, 0.0001, "zone %d uses the one opacity" % zone)
	check_ne(OverlayLayers.lot_fill_color(0), OverlayLayers.lot_fill_color(1), "zone categories keep their colours")
	check_true(OverlayLayers.LOT_FILL_ALPHA >= 0.5, "opaque enough to hide the ground blotches")
	var lot := {
		"key": &"b/lot_0", "kind": &"lot", "zone": 1,
		"polygon": PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 20), Vector2(0, 20)]),
		"frontage_edge": &"e1", "depth_m": 20.0, "garage": &"front",
	}
	var result := {
		"lots": [lot],
		"street_graph": {"edges": [{"key": &"e1", "points": PackedVector2Array([Vector2(-5, -3), Vector2(15, -3)])}]},
	}
	var flat := func(_x: float, _z: float) -> float: return 0.0
	var layers := OverlayLayers.build(result, {}, flat)
	var fill_colour := Color()
	for surface in layers[&"lots"]:
		var colours: PackedColorArray = (surface as Dictionary).get("colors", PackedColorArray())
		if not colours.is_empty():
			fill_colour = colours[0]
	check_eq(fill_colour, OverlayLayers.lot_fill_color(1), "the lot fill is the zone tint")
	var ticks := 0
	for surface in layers[&"lines"]:
		var colours: PackedColorArray = (surface as Dictionary).get("colors", PackedColorArray())
		if not colours.is_empty() and colours[0] == OverlayLayers.FRONTAGE_TICK:
			ticks += 1
			var vertices: PackedVector3Array = (surface as Dictionary)["vertices"]
			check_almost(vertices[0].z, 0.0, 0.01, "the tick starts on the frontage side")
	check_eq(ticks, 1, "one frontage tick per lot")
	# The outline comes from the same module as the fill: one `LOT_LINE` surface per lot,
	# closed over the same polygon (two vertices per edge), and not the fill's own colour.
	var outlines := 0
	var outline_vertices := 0
	for surface in layers[&"lines"]:
		var colours: PackedColorArray = (surface as Dictionary).get("colors", PackedColorArray())
		if colours.is_empty() or colours[0] != OverlayLayers.LOT_LINE:
			continue
		outlines += 1
		outline_vertices += (surface as Dictionary)["vertices"].size()
	check_eq(outlines, 1, "one lot outline surface")
	check_eq(outline_vertices, 8, "the outline is one closed loop over the four-edge lot")
	check_ne(OverlayLayers.LOT_LINE, OverlayLayers.lot_fill_color(1), "the outline does not merge into the fill")
	# A second lot in another zone takes the same outline, and keeps its own fill tint: the
	# outline rule is not tied to one zone, and the fill still follows the zone category.
	var other := lot.duplicate()
	other["key"] = &"b/lot_1"
	other["zone"] = 3
	var two_lots := result.duplicate(true)
	two_lots["lots"] = [lot, other]
	var both := OverlayLayers.build(two_lots, {}, flat)
	var both_outlines := 0
	for surface in both[&"lines"]:
		var colours: PackedColorArray = (surface as Dictionary).get("colors", PackedColorArray())
		if not colours.is_empty() and colours[0] == OverlayLayers.LOT_LINE:
			both_outlines += 1
	var both_fills: Array[Color] = []
	for surface in both[&"lots"]:
		var colours: PackedColorArray = (surface as Dictionary).get("colors", PackedColorArray())
		if not colours.is_empty():
			both_fills.append(colours[0])
	check_eq(both_outlines, 2, "both zones take the one outline")
	check_true(both_fills.has(OverlayLayers.lot_fill_color(1)) and both_fills.has(OverlayLayers.lot_fill_color(3)), "each zone keeps its own fill tint")
