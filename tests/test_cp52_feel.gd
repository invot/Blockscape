extends "res://tests/TestCase.gd"
## CP5.2 - snapping guides, dimensions, magnetism and motion.
##
## Seams under test: `AlignmentGuides` (pure plan-space guides and magnetism), `GuideMesh`
## (dashed terrain-following lines), `DimensionLabels` (the 64-label `Label3D` pool),
## `PlanMotion` (the 150 ms grow/fade window) and `PlanOverlay`'s CP5.2 additions.
##
## The finding this file locks down (wave-3 INTEGRATION.report.md note 1): a guide must span
## the plan, never a multiple of it, and must not sink under a terrain crest. Both are measured
## here rather than eyeballed.

const SNAP_M := 1.5


# --- fixtures ---------------------------------------------------------------


func _lot(key: StringName, polygon: PackedVector2Array) -> Dictionary:
	return {
		"key": key, "kind": &"lot", "polygon": polygon, "pinned": false,
		"frontage_edge": &"street_0", "depth_m": 20.0,
	}


func _result(revision: int = 1) -> Dictionary:
	var boundary := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0),
	])
	var lots: Array[Dictionary] = [
		_lot(&"lot_a", PackedVector2Array([
			Vector2(70.0, 70.0), Vector2(90.0, 70.0), Vector2(90.0, 95.0), Vector2(70.0, 95.0),
		])),
		_lot(&"lot_b", PackedVector2Array([
			Vector2(40.0, 70.0), Vector2(60.0, 70.0), Vector2(60.0, 95.0), Vector2(40.0, 95.0),
		])),
	]
	return {
		"version": 1,
		"revision": revision,
		"boundary": boundary,
		"edge_rows": [
			{"key": &"south", "start": Vector2(0.0, 0.0), "end": Vector2(100.0, 0.0), "bulge_h": 0.0},
			{"key": &"east", "start": Vector2(100.0, 0.0), "end": Vector2(100.0, 100.0), "bulge_h": 0.0},
			{"key": &"north", "start": Vector2(100.0, 100.0), "end": Vector2(0.0, 100.0), "bulge_h": 0.0},
			{"key": &"west", "start": Vector2(0.0, 100.0), "end": Vector2(0.0, 0.0), "bulge_h": 6.0},
		],
		"street_graph": {
			"nodes": [
				{"key": &"n0", "pos": Vector2(20.0, 50.0), "kind": &"junction"},
				{"key": &"n1", "pos": Vector2(80.0, 50.0), "kind": &"junction"},
			],
			"edges": [{
				"key": &"street_0", "a": &"n0", "b": &"n1", "class": &"local",
				"points": PackedVector2Array([Vector2(20.0, 50.0), Vector2(80.0, 50.0)]),
				"half_width": 7.0,
			}],
		},
		"blocks": [{"key": &"block_0", "polygon": boundary}],
		"lots": lots,
		"zones": [],
		"entries": [],
		"issues": [],
	}


func _reference(result: Dictionary) -> Dictionary:
	return AlignmentGuides.context(result)


func _height_flat(_x: float, _z: float) -> float:
	return 0.0


## A 5 m crest across the plan: the line a two-point chord would cut straight through.
func _height_crest(x: float, _z: float) -> float:
	return 5.0 * sin(PI * clampf(x / 100.0, 0.0, 1.0))


# --- guides and magnetism ---------------------------------------------------


func test_parallel_guide_snaps_onto_a_boundary_edge() -> void:
	var reference := _reference(_result())
	var built := AlignmentGuides.build({"point": Vector2(50.0, 0.9)}, reference)
	var snapped: Vector2 = built["point"]
	check_true(bool(built["snapped"]), "a point 0.9 m from the south edge snaps")
	check_almost(snapped.y, 0.0, 0.001, "the point lands exactly on the edge line")
	check_almost(snapped.x, 50.0, 0.001, "the along-edge coordinate is untouched")
	var guides: Array = built["guides"]
	check_eq(guides.size(), 1, "one alignment guide is published")
	check_eq(StringName(str(guides[0].get("kind", &""))), AlignmentGuides.KIND_PARALLEL, "the guide is parallel")
	check_almost(float(guides[0].get("distance_m", 99.0)), 0.9, 0.001, "the guide reports its 0.9 m reach")
	check_lt(float(guides[0].get("distance_m", 99.0)), SNAP_M, "the magnetism stayed inside 1.5 m")


func test_perpendicular_guide_squares_to_a_street() -> void:
	var reference := _reference(_result())
	var built := AlignmentGuides.build({"point": Vector2(50.9, 30.0)}, reference)
	var snapped: Vector2 = built["point"]
	var guides: Array = built["guides"]
	check_eq(guides.size(), 1, "one perpendicular guide is published")
	if guides.size() == 1:
		check_eq(
			StringName(str(guides[0].get("kind", &""))),
			AlignmentGuides.KIND_PERPENDICULAR,
			"the guide is perpendicular to the street"
		)
		check_almost(float(guides[0].get("distance_m", 99.0)), 0.9, 0.001, "0.9 m from the street's midpoint line")
	check_almost(snapped.x, 50.0, 0.001, "the point squares up to the street midpoint")
	check_almost(snapped.y, 30.0, 0.001, "the point keeps its distance from the street")


func test_equal_spacing_snaps_to_the_midline_between_lot_lines() -> void:
	# Two lot lines across the same garden, 4 m apart; the drag is 2.1 m from one and 1.9 m
	# from the other, so neither line's own magnetism is inside 1.5 m.
	var reference := {
		"segments": [
			{"a": Vector2(0.0, 0.0), "b": Vector2(10.0, 0.0), "kind": &"lot_line", "target_key": &"lot_a"},
			{"a": Vector2(0.0, 4.0), "b": Vector2(10.0, 4.0), "kind": &"lot_line", "target_key": &"lot_b"},
		],
		"bounds": Rect2(0.0, 0.0, 100.0, 100.0),
	}
	var built := AlignmentGuides.build({"point": Vector2(5.0, 2.1)}, reference)
	check_eq(
		StringName(str((built["guides"] as Array)[0].get("kind", &""))),
		AlignmentGuides.KIND_EQUAL_SPACING,
		"the midpoint between two equal gaps is an equal-spacing guide"
	)
	check_almost((built["point"] as Vector2).y, 2.0, 0.001, "the point sits on the midline")


func test_shift_suspends_guides_and_magnetism() -> void:
	var reference := _reference(_result())
	var built := AlignmentGuides.build({"point": Vector2(50.0, 0.9)}, reference, {"suspend": true})
	check_eq((built["guides"] as Array).size(), 0, "Shift publishes no guides")
	check_almost((built["point"] as Vector2).y, 0.9, 0.0001, "Shift leaves the raw point alone")
	check_false(bool(built["snapped"]), "Shift is not a snap")


func test_guides_are_clipped_to_the_plan_footprint() -> void:
	var reference := _reference(_result())
	var built := AlignmentGuides.build({"point": Vector2(50.0, 0.9)}, reference)
	var guide: Dictionary = (built["guides"] as Array)[0]
	var a: Vector2 = guide["a"]
	var b: Vector2 = guide["b"]
	var bounds: Rect2 = reference["bounds"]
	var limit := bounds.grow(AlignmentGuides.GUIDE_MARGIN_M + 0.01)
	check_true(limit.has_point(a), "guide start %s stays inside the plan + margin" % a)
	check_true(limit.has_point(b), "guide end %s stays inside the plan + margin" % b)
	check_lt(a.distance_to(b), bounds.size.length() + 1.0, "the guide is at most the plan's own span, not a multiple of it")


func test_drag_point_reads_every_module_hover_spelling() -> void:
	check_eq(AlignmentGuides.drag_point({"position": Vector2(1, 2)})["point"], Vector2(1, 2), "lot line position")
	check_eq(AlignmentGuides.drag_point({"pointer": Vector2(3, 4)})["point"], Vector2(3, 4), "area pointer")
	check_eq(AlignmentGuides.drag_point({"point": Vector2(5, 6)})["point"], Vector2(5, 6), "explicit point")
	check_true(AlignmentGuides.drag_point({"key": &"x"}).is_empty(), "a hover with no point publishes none")


func test_cursor_hint_per_handle() -> void:
	check_eq(AlignmentGuides.cursor_for({"handle": &"node"}), AlignmentGuides.CURSOR_GRAB, "a node grabs")
	check_eq(AlignmentGuides.cursor_for({"handle": &"dividier"}), AlignmentGuides.CURSOR_GRAB, "an unknown handle still grabs")
	check_eq(AlignmentGuides.cursor_for({"handle": &"insert_vertex"}), AlignmentGuides.CURSOR_INSERT, "an edge inserts")
	check_eq(AlignmentGuides.cursor_for({"handle": &"drag_arc"}), AlignmentGuides.CURSOR_CURVE, "an arc handle curves")
	check_eq(AlignmentGuides.cursor_for({"handle": &"node", "refused": true}), AlignmentGuides.CURSOR_REFUSE, "a refusal wins")
	check_eq(AlignmentGuides.cursor_for({}), &"", "nothing hovered, no cursor")


# --- terrain-following guide mesh -------------------------------------------


func test_guide_mesh_follows_terrain_over_a_crest() -> void:
	var guide := {
		"kind": &"parallel", "a": Vector2(0.0, 50.0), "b": Vector2(100.0, 50.0),
		"target_key": &"south", "distance_m": 0.0,
	}
	var built := GuideMesh.build([guide], Callable(self, "_height_crest"))
	var vertices: PackedVector3Array = built["vertices"]
	check_true(vertices.size() > 20, "the dashed guide is sampled, not a single chord (%d vertices)" % vertices.size())
	var buried := 0
	for point in vertices:
		if point.y < _height_crest(point.x, point.z) + GuideMesh.LIFT_M - 0.01:
			buried += 1
	check_eq(buried, 0, "no guide vertex sinks under the crest")
	var sag := GuideMesh.naive_sag_m(Vector2(0.0, 50.0), Vector2(100.0, 50.0), Callable(self, "_height_crest"))
	check_true(sag > 1.0, "a straight chord would have sunk %.2f m under the terrain" % sag)


func test_guide_mesh_is_a_dashed_line() -> void:
	var guide := {
		"kind": &"parallel", "a": Vector2(0.0, 50.0), "b": Vector2(20.0, 50.0),
		"target_key": &"south", "distance_m": 0.0,
	}
	var built := GuideMesh.build([guide], Callable(self, "_height_flat"))
	var vertices: PackedVector3Array = built["vertices"]
	var dashes := vertices.size() / 2
	check_lt(float(dashes * (GuideMesh.DASH_M + GuideMesh.GAP_M)), 20.0 + 1.0, "dashes and gaps fit the 20 m guide")
	check_lt(float(dashes), 20.0 / GuideMesh.DASH_M + 1.0, "the guide is dashed, not solid")


# --- dimension labels -------------------------------------------------------


func test_label_pool_never_exceeds_64() -> void:
	var labels := DimensionLabels.new()
	labels.ensure_pool()
	var rows: Array = []
	for index in 300:
		rows.append({"text": "%.1f m" % float(index), "position": Vector3(index, 0.5, 0.0)})
	labels.set_items(rows)
	check_eq(labels.get_pool_size(), DimensionLabels.POOL_SIZE, "the pool is exactly 64 labels")
	check_eq(labels.get_pool_size(), 64, "the prompt's ceiling is 64")
	check_eq(labels.get_active_texts().size(), 64, "300 rows fill 64 labels, never more")
	check_eq(labels.get_active_texts()[0], "0.0 m", "the first label holds its row")
	labels.free()


func test_lot_line_drag_shows_both_lot_widths() -> void:
	var hover := {
		"key": &"lot_a", "kind": &"lot_line", "handle": &"divider",
		"position": Vector2(70.0, 70.0),
		"guides": [
			{"kind": &"width_label", "position": Vector2(65.0, 72.0), "text": "12.0 m", "width_m": 12.0, "target": &"lot_a"},
			{"kind": &"width_label", "position": Vector2(80.0, 72.0), "text": "8.5 m", "width_m": 8.5, "target": &"lot_b"},
		],
	}
	var items := AlignmentGuides.dimension_items(_result(), hover)
	check_eq(items.size(), 2, "both neighbour widths publish a label")
	check_eq(str(items[0]["text"]), "12.0 m", "the west lot width is its text")
	check_eq(str(items[1]["text"]), "8.5 m", "the east lot width is its text")
	check_eq(items[0]["point"], Vector2(65.0, 72.0), "the label sits where the module put it")


func test_street_and_area_dimensions_carry_length_angle_and_radius() -> void:
	var result := _result()
	var street := AlignmentGuides.dimension_items(result, {"kind": &"edge", "key": &"street_0"})
	check_eq(street.size(), 1, "a street edge publishes one dimension")
	check_true(str(street[0]["text"]).begins_with("60.0 m"), "the street shows its 60 m length (%s)" % str(street[0]["text"]))
	check_true(str(street[0]["text"]).contains("0°"), "the street shows its bearing")
	var area := AlignmentGuides.dimension_items(result, {"kind": &"edge", "key": &"edge_3"})
	check_eq(area.size(), 1, "an area edge publishes one dimension")
	check_true(str(area[0]["text"]).contains("R"), "a curved boundary edge shows its radius (%s)" % str(area[0]["text"]))


func test_label_text_scale_follows_the_camera_distance() -> void:
	var near := DimensionLabels.scaled_pixel_size(40.0)
	var far := DimensionLabels.scaled_pixel_size(260.0)
	check_lt(near, far, "a far label gets a bigger pixel size, so it reads at the same screen size")
	check_true(near > 0.0, "a label always has a visible size")
	var labels := DimensionLabels.new()
	labels.ensure_pool()
	var first := labels.get_child(0) as Label3D
	check_eq(first.billboard, BaseMaterial3D.BILLBOARD_ENABLED, "labels are billboards")
	labels.free()


# --- motion and nudge -------------------------------------------------------


func _motion_results() -> Array[Dictionary]:
	var changed := PackedVector2Array([
		Vector2(70.0, 60.0), Vector2(90.0, 60.0), Vector2(90.0, 95.0), Vector2(70.0, 95.0),
	])
	var previous := {"lots": [_lot(&"lot_a", PackedVector2Array([
		Vector2(70.0, 70.0), Vector2(90.0, 70.0), Vector2(90.0, 95.0), Vector2(70.0, 95.0),
	]))]}
	var current := {"lots": [
		_lot(&"lot_a", changed),
		_lot(&"lot_b", PackedVector2Array([
			Vector2(40.0, 70.0), Vector2(60.0, 70.0), Vector2(60.0, 95.0), Vector2(40.0, 95.0),
		])),
	]}
	return [previous, current]


func test_motion_completes_within_150_ms() -> void:
	var pair := _motion_results()
	var motion := PlanMotion.new()
	motion.set_reduced_motion(false)
	motion.begin(pair[0], pair[1])
	check_true(motion.is_animating(), "a changed lot starts the grow window")
	check_eq(motion.get_grown_keys().size(), 2, "the reshaped lot and the new lot grow")
	check_lt(motion.get_progress(&"lot_a"), 0.01, "a grown lot starts at its frontage")
	var elapsed := 0.0
	while motion.is_animating() and elapsed < 1.0:
		motion.advance(0.016)
		elapsed += 0.016
	check_false(motion.is_animating(), "the window closes")
	check_lt(elapsed, PlanMotion.DURATION_S + 0.017, "the window closed within 150 ms + one tick (%.3f s)" % elapsed)
	check_almost(motion.get_progress(&"lot_a"), 1.0, 0.0001, "the changed lot finishes fully grown")
	check_almost(motion.fade_alpha(&"lot_a"), 1.0, 0.0001, "a grown lot keeps its alpha")


func test_reduced_motion_skips_the_window() -> void:
	var pair := _motion_results()
	var motion := PlanMotion.new()
	motion.set_reduced_motion(true)
	motion.begin(pair[0], pair[1])
	check_true(motion.is_reduced_motion(), "reduced motion is on")
	check_false(motion.is_animating(), "nothing animates under reduced motion")
	check_almost(motion.get_progress(&"lot_a"), 1.0, 0.0001, "the changed lot is already grown")
	check_almost(motion.get_elapsed(), PlanMotion.DURATION_S, 0.0001, "the window is marked complete")


func test_removed_lots_fade() -> void:
	var current := {
		"lots": [_lot(&"lot_a", PackedVector2Array([
			Vector2(70.0, 70.0), Vector2(90.0, 70.0), Vector2(90.0, 95.0), Vector2(70.0, 95.0),
		]))],
	}
	var previous := {
		"lots": [
			_lot(&"lot_a", PackedVector2Array([
				Vector2(70.0, 70.0), Vector2(90.0, 70.0), Vector2(90.0, 95.0), Vector2(70.0, 95.0),
			])),
			_lot(&"lot_b", PackedVector2Array([
				Vector2(40.0, 70.0), Vector2(60.0, 70.0), Vector2(60.0, 95.0), Vector2(40.0, 95.0),
			])),
		],
	}
	var motion := PlanMotion.new()
	motion.set_reduced_motion(false)
	motion.begin(previous, current)
	check_eq(motion.get_removed_keys().size(), 1, "the removed lot is tracked")
	if motion.get_removed_keys().size() == 1:
		check_eq(motion.get_removed_keys()[0], &"lot_b", "the removed lot is the right one")
	check_lt(motion.fade_alpha(&"lot_b"), 1.0, "the removed lot fades")
	motion.advance(PlanMotion.DURATION_S)
	check_almost(motion.fade_alpha(&"lot_b"), 0.0, 0.0001, "the fade ends at zero")


func test_refusal_nudge_decays_back_to_zero() -> void:
	var overlay := PlanOverlay.new()
	overlay.nudge(Vector2.RIGHT)
	check_true(overlay.is_nudging(), "a refusal starts the nudge")
	overlay.tick(0.09)
	var peak := overlay.get_nudge_offset()
	check_true(peak.x > 0.05, "the handle visibly moves (%.3f m)" % peak.x)
	overlay.tick(0.2)
	check_false(overlay.is_nudging(), "the nudge ends")
	check_eq(overlay.get_nudge_offset(), Vector2.ZERO, "the handle returns exactly to its place")
	overlay.free()


# --- overlay wiring ---------------------------------------------------------


func test_overlay_keeps_its_seven_plan_layers() -> void:
	var overlay := PlanOverlay.new()
	overlay.set_result(_result())
	check_eq(overlay.get_layer_names().size(), 7, "the CP2.2 plan layers are unchanged")
	check_true(overlay.get_layer_mesh(&"boundary").get_surface_count() >= 1, "the boundary still draws")
	check_true(overlay.get_layer_mesh(&"lots").get_surface_count() >= 1, "the lots still draw")
	overlay.free()


func test_overlay_draws_guides_inside_the_plan_footprint() -> void:
	var overlay := PlanOverlay.new()
	overlay.set_result(_result(), {"hover": {"kind": &"lot_line", "key": &"lot_a", "position": Vector2(70.0, 0.9)}})
	check_true(overlay.get_guide_vertex_count() > 0, "the hover draws world guide vertices")
	var footprint := overlay.get_guide_footprint()
	var limit := Rect2(Vector2.ZERO, Vector2(100.0, 100.0)).grow(AlignmentGuides.GUIDE_MARGIN_M + 0.01)
	check_true(limit.encloses(footprint), "the guide footprint %s stays over the plan" % footprint)
	overlay.free()


func test_overlay_ignores_an_out_of_order_revision() -> void:
	var overlay := PlanOverlay.new()
	overlay.set_result(_result(5))
	overlay.set_result(_result(4))
	check_eq(int(overlay.get_result().get("revision", -1)), 5, "a stale delivery never replaces the newest plan")
	overlay.set_result(_result(6))
	check_eq(int(overlay.get_result().get("revision", -1)), 6, "a newer delivery is drawn")
	overlay.free()


func test_overlay_feeds_the_label_pool_from_the_hover() -> void:
	var overlay := PlanOverlay.new()
	var hover := {
		"kind": &"lot_line", "key": &"lot_a", "position": Vector2(70.0, 70.0),
		"guides": [
			{"kind": &"width_label", "position": Vector2(65.0, 72.0), "text": "12.0 m"},
			{"kind": &"width_label", "position": Vector2(80.0, 72.0), "text": "8.5 m"},
		],
	}
	overlay.set_result(_result(), {"hover": hover})
	# Held, not drawn: a current camera left by an earlier suite may conceal one of the
	# two for this frame (HV1.5 de-overlap); the hover still has to feed both.
	var texts := overlay.get_label_pool().get_held_texts()
	check_true(texts.has("12.0 m"), "the pool shows the west width")
	check_true(texts.has("8.5 m"), "the pool shows the east width")
	check_lt(float(overlay.get_label_pool().get_pool_size()), 65.0, "the pool stayed under the ceiling")
	overlay.free()


## Advisory (skills/08 §7): the drag path must not allocate nodes per frame. 300 simulated
## drag frames over one overlay are compared by object count; a warning records a regression
## without making the gate machine-dependent.
func test_drag_path_allocations_stay_flat_over_300_frames() -> void:
	var overlay := PlanOverlay.new()
	overlay.set_result(_result())
	var before := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	for index in 300:
		var angle := TAU * float(index) / 300.0
		overlay.set_drag({
			"hover": {
				"kind": &"lot_line", "key": &"lot_a",
				"position": Vector2(50.0 + cos(angle) * 2.0, 0.9 + sin(angle) * 0.4),
			},
		})
	var after := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var growth := after - before
	if growth > 8:
		push_warning("CP5.2 PERF: drag path grew %d objects over 300 frames" % growth)
	check_lt(float(growth), 64.0, "the drag path allocates no node per frame (grew %d)" % growth)
	check_true(overlay.get_guide_vertex_count() > 0, "the last drag frame still draws the guide")
	overlay.free()


# --- follow-up: the gesture itself is magnetic ------------------------------------------------


## The four-method ctx a step module needs, nothing else.
class SnapCtx extends RefCounted:
	var preview_result: Dictionary = {}

	func get_preview_result() -> Dictionary:
		return preview_result


func test_module_drag_point_is_magnetic_and_shift_suspends() -> void:
	var ctx := SnapCtx.new()
	var module := LotEditModule.new()
	module.activate(ctx)
	var raw := module.snapped_drag_point(Vector2(50.0, 0.9), false)
	check_almost((raw["point"] as Vector2).y, 0.9, 0.0001, "no preview result means no magnetism")
	check_eq((raw["guides"] as Array).size(), 0, "and no guides")
	ctx.preview_result = _result()
	var magnetic := module.snapped_drag_point(Vector2(50.0, 0.9), false)
	check_true(bool(magnetic["snapped"]), "a 0.9 m approach is magnetised")
	check_almost((magnetic["point"] as Vector2).y, 0.0, 0.001, "the drag point lands on the boundary line")
	check_eq((magnetic["guides"] as Array).size(), 1, "the drag publishes its guide")
	var suspended := module.snapped_drag_point(Vector2(50.0, 0.9), true)
	check_almost((suspended["point"] as Vector2).y, 0.9, 0.0001, "Shift hands back the raw drag point")
	check_eq((suspended["guides"] as Array).size(), 0, "Shift publishes no guide")
	module.deactivate()


func test_overlay_nudges_once_per_refused_gesture() -> void:
	var overlay := PlanOverlay.new()
	var hover := {
		"kind": &"lot_line", "key": &"lot_a", "position": Vector2(70.0, 70.0),
		"refused": true, "reason": "minimum width",
	}
	overlay.set_result(_result(), {"hover": hover})
	check_true(overlay.is_nudging(), "a refused gesture nudges the handle")
	overlay.tick(0.2)
	check_false(overlay.is_nudging(), "the nudge ends")
	overlay.set_drag({"hover": hover})
	check_false(overlay.is_nudging(), "the same refusal does not shake again")
	hover["reason"] = "another cause"
	overlay.set_drag({"hover": hover})
	check_true(overlay.is_nudging(), "a new refusal nudges again")
	overlay.tick(0.2)
	var hint_only := {"kind": &"lot_line", "key": &"lot_a", "cursor_hint": "The lot line stops at the minimum width."}
	overlay.set_drag({"hover": hint_only})
	check_true(overlay.is_nudging(), "a refusal cursor alone also nudges")
	overlay.free()


# --- review-fix: bounded hover fingerprint, no idle rebuild, live preference ---------------


class StubOverlay extends Node3D:
	var updates := 0

	func set_drag(_snapshot: Dictionary) -> void:
		updates += 1


## Five guide rows: the old count-only digest could not tell them apart once they moved.
func _five_guide_hover() -> Dictionary:
	var guides: Array = []
	for index in 5:
		var y := float(index) * 4.0
		guides.append(PackedVector2Array([Vector2(10.0, y), Vector2(90.0, y)]))
	return {
		"kind": &"lot_line", "key": &"lot_a", "handle": &"divider", "cursor_hint": "Drag",
		"guides": guides, "position": Vector2(50.0, 10.0),
	}


func test_hover_fingerprint_follows_guide_geometry_above_four_rows() -> void:
	var hover := _five_guide_hover()
	var base := CommunityRoot.hover_fingerprint(hover)
	check_eq(CommunityRoot.hover_fingerprint(hover.duplicate(true)), base, "an identical hover fingerprints the same")
	var moved := _five_guide_hover()
	var rows: Array = moved["guides"]
	var last: PackedVector2Array = rows[rows.size() - 1]
	rows[rows.size() - 1] = PackedVector2Array([last[0], last[1] + Vector2(0.0, 2.0)])
	check_ne(CommunityRoot.hover_fingerprint(moved), base, "the fifth guide moving its endpoint changes the fingerprint")
	var moved_mid := _five_guide_hover()
	var mid_rows: Array = moved_mid["guides"]
	var mid: PackedVector2Array = mid_rows[2]
	mid_rows[2] = PackedVector2Array([mid[0], mid[1] + Vector2(0.0, 2.0)])
	check_ne(CommunityRoot.hover_fingerprint(moved_mid), base, "a middle guide moving changes it too")


func test_sync_hover_once_forwards_a_change_and_idles_flat() -> void:
	var root: Node3D = (load("res://systems/community/CommunityRoot.gd") as GDScript).new()
	var stub := StubOverlay.new()
	root.set("_overlay", stub)
	var hover := _five_guide_hover()
	check_true(bool(root.call("sync_hover_once", hover)), "the first hover is forwarded")
	check_false(bool(root.call("sync_hover_once", hover.duplicate(true))), "an identical hover is dropped")
	check_false(bool(root.call("sync_hover_once", hover)), "and stays dropped")
	check_eq(stub.updates, 1, "one set_drag for one hover")
	var moved := _five_guide_hover()
	var rows: Array = moved["guides"]
	var last: PackedVector2Array = rows[4]
	rows[4] = PackedVector2Array([last[0], last[1] + Vector2(0.0, 1.5)])
	check_true(bool(root.call("sync_hover_once", moved)), "a moved fifth guide is forwarded")
	check_eq(stub.updates, 2, "the overlay sees the new geometry")
	root.free()
	stub.free()


func test_overlay_rebuilds_once_per_forwarded_hover_only() -> void:
	var overlay := PlanOverlay.new()
	overlay.set_result(_result(), {})
	var root: Node3D = (load("res://systems/community/CommunityRoot.gd") as GDScript).new()
	root.set("_overlay", overlay)
	var base := overlay.get_guide_build_count()
	check_true(bool(root.call("sync_hover_once", _five_guide_hover())), "a new hover is forwarded")
	var first := overlay.get_guide_build_count()
	check_eq(first, base + 1, "one guide rebuild per forwarded hover")
	for _index in 5:
		root.call("sync_hover_once", _five_guide_hover())
	check_eq(overlay.get_guide_build_count(), first, "an idle pointer rebuilds nothing")
	root.free()
	overlay.free()


func test_live_overlay_adopts_the_current_reduced_motion_preference() -> void:
	var previous: Variant = ProjectSettings.get_setting(PlanMotion.SETTING_PATH, false)
	ProjectSettings.set_setting(PlanMotion.SETTING_PATH, false)
	var overlay := PlanOverlay.new()
	overlay.set_result(_result(), {})
	overlay.set_reduced_motion(false)
	var before := PlanMotion.read_reduced_motion()
	ProjectSettings.set_setting(PlanMotion.SETTING_PATH, not before)
	var now := PlanMotion.read_reduced_motion()
	overlay.tick(0.016)
	check_eq(overlay.is_reducing_motion(), now, "the live overlay follows the preference as it is now")
	var motion := PlanMotion.new()
	ProjectSettings.set_setting(PlanMotion.SETTING_PATH, not motion.is_reduced_motion())
	var expected := PlanMotion.read_reduced_motion()
	motion.sync_preference()
	check_eq(motion.is_reduced_motion(), expected, "sync_preference adopts the current read, not the construction-time one")
	overlay.free()
	ProjectSettings.set_setting(PlanMotion.SETTING_PATH, previous)


func test_reduced_motion_project_setting_is_read() -> void:
	var previous: Variant = ProjectSettings.get_setting(PlanMotion.SETTING_PATH, false)
	ProjectSettings.set_setting(PlanMotion.SETTING_PATH, true)
	var on := PlanMotion.new()
	check_true(on.is_reduced_motion(), "the accessibility setting turns the motion window off")
	ProjectSettings.set_setting(PlanMotion.SETTING_PATH, false)
	var off := PlanMotion.new()
	check_false(off.is_reduced_motion(), "and it is off when the setting is false")
	ProjectSettings.set_setting(PlanMotion.SETTING_PATH, previous)
