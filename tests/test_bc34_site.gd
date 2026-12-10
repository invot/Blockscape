extends "res://tests/TestCase.gd"
## BC3.4 — Site: garages, access, parking and hardscape.
##
## The fixtures are value data only: a caller-supplied frontage edge, a lot rect,
## a building shell, and site items. Every preview is pure, so the suite also
## proves that preview, propose and cancel never mutate their inputs.

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"


# --- fixtures ----------------------------------------------------------------


func _street() -> Dictionary:
	return {
		"edges": [{
			"segment_id": &"seg_front",
			"a": Vector2(-40.0, 30.0),
			"b": Vector2(40.0, 30.0),
			"side": -1,
			"half_width": 5.0,
			"sidewalk_width": 2.0,
		}],
	}


func _lot() -> Rect2:
	return Rect2(-40.0, -26.0, 80.0, 62.0)


func _shell() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-10.0, -12.0),
		Vector2(10.0, -12.0),
		Vector2(10.0, -4.0),
		Vector2(-10.0, -4.0),
	])


## The side-load garage's back wall is on the west; the shell meets it there.
func _side_shell() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-18.0, -8.0),
		Vector2(-3.35, -8.0),
		Vector2(-3.35, 8.0),
		Vector2(-18.0, 8.0),
	])


func _garage_item(item_id: StringName = &"site_garage", overrides: Dictionary = {}) -> Dictionary:
	var controls := {
		"mount": "attached",
		"bays": 3,
		"service_bay": true,
		"side_load": true,
		"apron_depth_m": 7.5,
		"turning_radius_m": 6.0,
	}
	for key in overrides.keys():
		controls[key] = overrides[key]
	return SiteCatalog.make_item(&"garage", Vector2(0.0, 0.0), 0.0, {
		"item_id": item_id,
		"controls": controls,
	})


func _driveway_item() -> Dictionary:
	return SiteCatalog.make_item(&"driveway", Vector2.ZERO, 0.0, {
		"item_id": &"site_drive",
		"points": PackedVector2Array([
			Vector2(-20.0, 27.5),
			Vector2(-20.0, 10.0),
			Vector2(7.0, 10.0),
			Vector2(7.0, 3.0),
		]),
		"controls": {"width_m": 4.0},
	})


func _parking_item(
	item_id: StringName = &"site_parking",
	position: Vector2 = Vector2(0.0, -18.0),
	angle: int = 90,
	stalls: int = 6,
	accessible: int = 1,
	aisle: float = 6.0
) -> Dictionary:
	return SiteCatalog.make_item(&"parking", position, 0.0, {
		"item_id": item_id,
		"controls": {
			"angle": str(angle),
			"stalls": stalls,
			"accessible": accessible,
			"stall_width_m": 2.7,
			"stall_depth_m": 5.4,
			"aisle_m": aisle,
		},
	})


func _fixture(kind: StringName, item_id: StringName, position: Vector2, controls: Dictionary = {}) -> Dictionary:
	return SiteCatalog.make_item(kind, position, 0.0, {
		"item_id": item_id,
		"controls": controls,
	})


func _side_load_plan() -> Dictionary:
	return _plan_with([
		_garage_item(),
		_driveway_item(),
		_parking_item(),
		_fixture(&"bollard", &"site_bollard", Vector2(12.0, 12.0)),
		_fixture(&"sign", &"site_sign", Vector2(14.0, 2.0)),
		_fixture(&"light", &"site_light", Vector2(-20.0, -2.0)),
		_fixture(&"wheel_stop", &"site_stop", Vector2(0.0, -13.0)),
	])


func _side_load_context() -> Dictionary:
	return {
		"street": _street(),
		"lot": _lot(),
		"shell": _side_shell(),
	}


func _plan_with(items: Array) -> Dictionary:
	return SitePlan.normalize({"title": "BC3.4 site test", "items": items})


# --- helpers -----------------------------------------------------------------


func _preview(plan: Dictionary, context: Dictionary = {}) -> Dictionary:
	return SitePlan.preview(plan, context)


func _item(preview: Dictionary, item_id: StringName) -> Dictionary:
	var items: Array = preview["items"]
	for raw in items:
		var entry: Dictionary = raw
		if StringName(entry["item_id"]) == item_id:
			return entry
	return {}


func _codes(preview: Dictionary) -> Array[StringName]:
	return _codes_of(preview["issues"])


func _codes_of(issues: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if not (issues is Array):
		return out
	var rows: Array = issues
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		out.append(StringName(str(row.get("code", ""))))
	return out


func _has_code(preview: Dictionary, code: StringName) -> bool:
	return _codes(preview).has(code)


func _severity(preview: Dictionary, code: StringName) -> StringName:
	var issues: Array = preview["issues"]
	for raw in issues:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row.get("code", ""))) == code:
			return StringName(str(row.get("severity", "")))
	return &""


func _count_code(preview: Dictionary, code: StringName) -> int:
	var count := 0
	for found in _codes(preview):
		if found == code:
			count += 1
	return count


func _control(controls: Array, id: StringName) -> Dictionary:
	for raw in controls:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row.get("id", ""))) == id:
			return row
	return {}


func _points_close(a: PackedVector2Array, b: PackedVector2Array, tolerance: float) -> bool:
	if a.size() != b.size():
		return false
	for index in a.size():
		if a[index].distance_to(b[index]) > tolerance:
			return false
	return true


## Same polygon, possibly a different start vertex. A recomputed axis-aligned
## footprint (a parking stamp) is the same shape with a different vertex order.
func _polygons_match(a: PackedVector2Array, b: PackedVector2Array, tolerance: float) -> bool:
	if absf(SiteGeom.area(a) - SiteGeom.area(b)) > tolerance * 10.0:
		return false
	if not _loops_cover([b], a, tolerance):
		return false
	if not _loops_cover([a], b, tolerance):
		return false
	return true


func _loop_points(loops: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for raw in loops:
		if raw is PackedVector2Array:
			points.append_array(raw as PackedVector2Array)
	return points


func _loops_area(loops: Array) -> float:
	var total := 0.0
	for raw in loops:
		if raw is PackedVector2Array:
			total += SiteGeom.area(raw as PackedVector2Array)
	return total


func _loops_cover(loops: Array, points: PackedVector2Array, tolerance: float) -> bool:
	if loops.is_empty():
		return points.is_empty()
	for point in points:
		var best := INF
		for raw in loops:
			if raw is PackedVector2Array:
				best = minf(best, SiteGeom.distance_to_polygon(point, raw as PackedVector2Array))
		if best > tolerance:
			return false
	return true


func _transform_loops(loops: Array, rotation: float, translation: Vector2) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var value := SiteGeom.xform(rotation, translation)
	for raw in loops:
		if raw is PackedVector2Array:
			out.append(SiteGeom.transform_points(raw as PackedVector2Array, value))
	return out


func _local_matches(a: Dictionary, b: Dictionary, tolerance: float) -> bool:
	var a_local: Dictionary = a["local"]
	var b_local: Dictionary = b["local"]
	var a_footprint := SiteGeom.as_points(a_local.get("footprint", []))
	var b_footprint := SiteGeom.as_points(b_local.get("footprint", []))
	if not _points_close(a_footprint, b_footprint, tolerance):
		return false
	var a_pads: Array = a_local.get("pads", [])
	var b_pads: Array = b_local.get("pads", [])
	if a_pads.size() != b_pads.size():
		return false
	for index in a_pads.size():
		var a_pad: PackedVector2Array = a_pads[index]
		var b_pad: PackedVector2Array = b_pads[index]
		if not _points_close(a_pad, b_pad, tolerance):
			return false
	var a_markers: Array = a_local.get("markers", [])
	var b_markers: Array = b_local.get("markers", [])
	if a_markers.size() != b_markers.size():
		return false
	for index in a_markers.size():
		var a_marker: Dictionary = a_markers[index]
		var b_marker: Dictionary = b_markers[index]
		var a_position: Vector3 = a_marker.get("position", Vector3.ZERO)
		var b_position: Vector3 = b_marker.get("position", Vector3.ZERO)
		var a_flat := Vector2(a_position.x, a_position.z)
		var b_flat := Vector2(b_position.x, b_position.z)
		if a_flat.distance_to(b_flat) > tolerance:
			return false
	return true


func _assert_primitive(value: Variant, path: String) -> void:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME:
			return
		TYPE_ARRAY:
			var rows: Array = value
			for index in rows.size():
				_assert_primitive(rows[index], "%s[%d]" % [path, index])
			return
		TYPE_DICTIONARY:
			var source: Dictionary = value
			for key in source.keys():
				_assert_primitive(key, path + ".<key>")
				_assert_primitive(source[key], "%s.%s" % [path, str(key)])
			return
		_:
			check_true(false, "%s must be primitive, got type %d" % [path, typeof(value)])


# --- catalog -----------------------------------------------------------------


func test_catalog_descriptors_cover_the_site_family() -> void:
	check_eq(SiteCatalog.catalog_rows().size(), 11, "eleven site families")
	check_eq(SiteCatalog.ITEM_KINDS.size(), 11, "eleven stable kind ids")
	for kind in SiteCatalog.ITEM_KINDS:
		var descriptor := SiteCatalog.descriptor(kind)
		check_eq(StringName(descriptor["id"]), kind, "descriptor id matches its kind")
		check_false(str(descriptor["label"]).is_empty(), "descriptor has a player label")
		check_false(str(descriptor["hint"]).is_empty(), "descriptor has a hint")
		check_eq(StringName(descriptor["target"]), &"lot_ground", "site work targets the lot ground")
		var controls: Array = descriptor["controls"]
		check_true(controls.size() >= 3, "descriptor has controls")
		for raw in controls:
			var row: Dictionary = raw
			check_false(str(row["id"]).is_empty(), "control has an id")
			check_false(str(row["label"]).is_empty(), "control has a label")
			var control_kind := StringName(row["kind"])
			check_true(
				[&"select", &"slider", &"stepper", &"toggle", &"button"].has(control_kind),
				"control kind is known"
			)
			if control_kind == &"select":
				var options: PackedStringArray = row["options"]
				check_true(options.size() >= 2, "select control offers choices")
		var defaults: Dictionary = descriptor["defaults"]
		check_eq(defaults.size(), controls.size(), "every control has a default")

	var bays := _control(SiteCatalog.controls_for(&"garage"), &"bays")
	check_eq(int(bays["min"]), 1, "garage bays start at 1")
	check_eq(int(bays["max"]), 4, "garage bays stop at 4")
	var service := _control(SiteCatalog.controls_for(&"garage"), &"service_bay")
	check_eq(StringName(service["kind"]), &"toggle", "service bay is a toggle")
	var angle := _control(SiteCatalog.controls_for(&"parking"), &"angle")
	var angles: PackedStringArray = angle["options"]
	check_eq(angles.size(), 3, "three parking angles")
	for expected in ["45", "60", "90"]:
		check_true(angles.has(expected), "parking offers %s degrees" % expected)
	var snapshot := SiteCatalog.snapshot_catalog()
	check_true(snapshot.has(&"site"), "snapshot uses the site tab id")
	var rows := CreatorCatalog.entries_for(snapshot, &"site")
	check_eq(rows.size(), 11, "the HUD catalog normaliser accepts every site row")


# --- garage ------------------------------------------------------------------


func test_garage_bays_service_bay_and_materials() -> void:
	var garage := _garage_item(&"g1", {
		"mount": "detached",
		"bays": 4,
		"service_bay": true,
		"material": "brick",
		"side_load": false,
	})
	var preview := _preview(_plan_with([garage]))
	check_eq(preview["items"].size(), 1, "one garage item")
	var entry := _item(preview, &"g1")
	var world: Dictionary = entry["local"]
	var details: Dictionary = world["details"]
	var dimensions: Dictionary = details["dimensions"]
	check_eq(int(details["doors"].size()), 5, "four vehicle doors and one service door")
	check_almost(float(dimensions["width_m"]), 16.3, 0.001, "4 x 3.2 m bays plus a 3 m service bay and walls")
	check_almost(float(dimensions["depth_m"]), 6.7, 0.001, "bay depth plus two walls")
	check_eq(str(details["mount"]), "detached", "mount is stored")
	check_eq(str(details["material"]), "brick", "garage wall material is stored")
	var doors: Array = details["doors"]
	var service_doors := 0
	for raw in doors:
		var door: Dictionary = raw
		if StringName(door["kind"]) == &"service":
			service_doors += 1
	check_eq(service_doors, 1, "exactly one service door")
	var quantities: Dictionary = world["quantities"]
	check_almost(float(quantities["shell_m2"]), 16.3 * 6.7, 0.001, "shell area")
	check_eq(int(quantities["doors"]), 4, "four vehicle doors in the quantity")
	check_eq(int(quantities["service_doors"]), 1, "one service door in the quantity")
	check_almost(SiteGeom.area(SiteGeom.as_points(world["footprint"])), 16.3 * 6.7, 0.001,
		"footprint area")

	var attached_preview := _preview(_plan_with([_garage_item(&"g2", {
		"bays": 4,
		"service_bay": true,
		"side_load": false,
	})]))
	var attached_entry := _item(attached_preview, &"g2")
	var detached_total := int((preview["cost"] as Dictionary)["total_cents"])
	var attached_total := int((attached_preview["cost"] as Dictionary)["total_cents"])
	check_true(detached_total > attached_total, "a detached garage costs more than an attached one")
	var attached_local: Dictionary = attached_entry["local"]
	var attached_details: Dictionary = attached_local["details"]
	check_eq(str(attached_details["mount"]), "attached", "attached mount is stored")


func test_garage_front_apron_and_turning_template() -> void:
	var garage := _garage_item(&"front", {
		"side_load": false,
		"apron_depth_m": 6.0,
		"turning_radius_m": 7.0,
	})
	var preview := _preview(_plan_with([garage]))
	var entry := _item(preview, &"front")
	var local: Dictionary = entry["local"]
	var details: Dictionary = local["details"]
	check_almost(float(details["apron_depth_m"]), 6.0, 0.001, "front apron depth")
	var apron := SiteGeom.as_points(details["apron"])
	check_almost(SiteGeom.area(apron), 13.1 * 6.0, 0.001, "apron area")
	var template: Dictionary = details["turn_template"]
	check_almost(float(template["radius_m"]), 3.0, 0.001,
		"the template is clamped to half the apron depth")
	check_true(SiteGeom.as_points(template["polygon"]).size() >= 12, "turn template has a polygon")
	var attachment: Dictionary = details["attachment"]
	check_eq(SiteGeom.as_points(attachment.get("edge", [])).size(), 2, "attached garage has a wall edge")


# --- the acceptance fixture --------------------------------------------------


func test_side_load_garage_with_turning_apron_fixture() -> void:
	var plan := _side_load_plan()
	var context := _side_load_context()
	var preview := _preview(plan, context)
	check_false(bool(preview["blocking"]), "the side-load fixture has no blocking issue")
	check_false(_has_code(preview, &"turn_too_tight"), "the fixture turns are valid")
	var curb: Dictionary = preview["curb"]
	check_true(bool(curb["ok"]), "the driveway reaches the supplied frontage")
	var candidate: Dictionary = curb["candidate"]
	check_eq(StringName(candidate["segment_id"]), &"seg_front", "curb candidate names the edge")
	check_almost(float(candidate["distance_m"]), 2.5, 0.001, "curb is 2.5 m from the driveway start")
	var apron: Dictionary = curb["apron"]
	check_true(bool(apron["ok"]), "the curb apron is generated")
	check_almost(float(apron["area_m2"]), 10.0, 0.01, "a 4 m wide, 2.5 m long apron")
	check_false(bool(apron["oblique"]), "the apron meets the curb square")

	var garage := _item(preview, &"site_garage")
	var local: Dictionary = garage["local"]
	var details: Dictionary = local["details"]
	check_true(bool(details["side_load"]), "the garage is side-load")
	check_eq(StringName(details["door_face"]), &"side", "the door face is the side face")
	check_almost(float(details["frame_rotation"]), -PI * 0.5, 0.001, "the side-load frame turns 90 degrees")
	check_almost(float(details["apron_depth_m"]), 7.5, 0.001, "the side-load apron is 7.5 m")
	var apron_polygon := SiteGeom.as_points(details["apron"])
	check_almost(SiteGeom.area(apron_polygon), 13.1 * 7.5, 0.001, "turning apron area")
	var garage_bounds := SiteGeom.bounds(SiteGeom.as_points(local["footprint"]))
	check_almost(garage_bounds.size.x, 6.7, 0.01, "the side-load body is 6.7 m across")
	check_almost(garage_bounds.size.y, 13.1, 0.01, "the side-load body is 13.1 m along the door face")
	var apron_bounds := SiteGeom.bounds(apron_polygon)
	check_almost(apron_bounds.position.x, 3.35, 0.01, "the side apron starts on the side face")
	check_almost(apron_bounds.size.x, 7.5, 0.01, "the side apron is 7.5 m deep")
	check_almost(apron_bounds.size.y, 13.1, 0.01, "the side apron runs along the long side")
	var doors: Array = details["doors"]
	check_true(doors.size() > 0, "the garage has doors")
	for raw_door in doors:
		var door: Dictionary = raw_door
		var door_center: Vector2 = door["center"]
		check_almost(door_center.x, 3.35, 0.01, "every door is on the side face")
	var template: Dictionary = details["turn_template"]
	var template_center: Vector2 = template["center"]
	check_almost(template_center.x, 7.1, 0.01, "the turn template sits in the side apron")
	var driveway := _item(preview, &"site_drive")
	var drive_local: Dictionary = driveway["local"]
	var drive_details: Dictionary = drive_local["details"]
	var path: Dictionary = drive_details["path"]
	var path_points := SiteGeom.as_points(path["points"])
	check_eq(path_points.size(), 4, "the driveway keeps four knots")
	check_true(
		SiteGeom.distance_to_polygon(path_points[path_points.size() - 1], apron_polygon) <= 0.75,
		"the driveway ends inside the turning apron"
	)
	var turn_rows: Array = drive_details["turns"]
	check_eq(turn_rows.size(), 2, "two turns on the side-load approach")
	for raw_turn in turn_rows:
		var turn: Dictionary = raw_turn
		check_true(bool(turn["ok"]), "each side-load approach turn is valid")
		check_true(float(turn["radius_m"]) >= 5.0, "each turn clears the driveway minimum")

	var quantities: Dictionary = preview["quantities"]
	check_true(float(quantities.get("paving_total_m2", 0.0)) > 200.0,
		"paving quantities include driveway and apron")
	var cost: Dictionary = preview["cost"]
	check_true(int(cost["total_cents"]) > 0, "the fixture has a price")
	check_true(SiteGeom.total_area(preview["footprint"]) > 0.0, "the fixture has a world footprint")
	check_true(SiteGeom.as_points(preview["footprint"][0]).size() >= 3, "the footprint is a loop")
	var spacing_ok := true
	var path_points_again := SiteGeom.as_points(path["centerline"])
	for index in range(1, path_points_again.size()):
		if path_points_again[index].distance_to(path_points_again[index - 1]) > 1.2:
			spacing_ok = false
	check_true(spacing_ok, "lot-local path geometry is evenly sampled")


func test_side_load_garage_is_blocked_without_a_full_apron() -> void:
	var garage := _garage_item(&"shallow", {
		"side_load": true,
		"apron_depth_m": 5.0,
	})
	var preview := _preview(_plan_with([garage]))
	check_true(_has_code(preview, &"turning_apron_too_shallow"), "a 5 m side-load apron is refused")
	check_eq(_severity(preview, &"turning_apron_too_shallow"), SEVERITY_BLOCKING, "that refusal is blocking")
	check_true(bool(preview["blocking"]), "the plan is blocking")


# --- drive-through -----------------------------------------------------------


func test_drive_through_tight_turn_is_invalid() -> void:
	var tight := SiteCatalog.make_item(&"drive_through", Vector2.ZERO, 0.0, {
		"item_id": &"tight",
		"points": PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(0.0, 6.0),
			Vector2(3.0, 6.0),
			Vector2(3.0, 12.0),
		]),
		"controls": {"width_m": 4.5, "min_turn_radius_m": 6.0},
	})
	var preview := _preview(_plan_with([tight]))
	check_true(_has_code(preview, &"turn_too_tight"), "a 3 m fillet at 90 degrees is refused")
	var entry := _item(preview, &"tight")
	var details: Dictionary = (entry["local"] as Dictionary)["details"]
	var turns: Array = details["turns"]
	check_eq(turns.size(), 2, "two 90 degree corners")
	for raw in turns:
		var turn: Dictionary = raw
		check_false(bool(turn["ok"]), "each corner is too tight")
		check_almost(float(turn["radius_m"]), 3.0, 0.01, "the shorter 3 m leg sets the radius")
		check_almost(float(turn["required_m"]), 6.0, 0.01, "the route requires 6 m")
	var tight_local: Dictionary = entry["local"]
	var tight_details: Dictionary = tight_local["details"]
	var tight_path: Dictionary = tight_details["path"]
	check_almost(SiteSpline.min_turn_radius(SiteGeom.as_points(tight_path["points"])), 3.0, 0.01,
		"the spline reports the same minimum radius")

	var relaxed := SiteCatalog.make_item(&"drive_through", Vector2.ZERO, 0.0, {
		"item_id": &"relaxed",
		"points": PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(0.0, 14.0),
			Vector2(10.0, 14.0),
			Vector2(10.0, 26.0),
		]),
		"controls": {"width_m": 4.5, "min_turn_radius_m": 6.0},
	})
	var relaxed_preview := _preview(_plan_with([relaxed]))
	check_false(_has_code(relaxed_preview, &"turn_too_tight"), "10 m legs make the route valid")
	var relaxed_entry := _item(relaxed_preview, &"relaxed")
	var relaxed_details: Dictionary = (relaxed_entry["local"] as Dictionary)["details"]
	var relaxed_turns: Array = relaxed_details["turns"]
	check_eq(relaxed_turns.size(), 2, "two valid corners")
	for raw in relaxed_turns:
		var turn: Dictionary = raw
		check_true(bool(turn["ok"]), "each valid corner passes")


# --- curb and apron ----------------------------------------------------------


func test_curb_candidate_and_apron_geometry() -> void:
	var street := _street()
	var candidate := SiteStreet.curb_candidate(street, Vector2(0.0, 26.0))
	check_true(bool(candidate["ok"]), "a point 4 m inside the lot reaches the curb")
	check_eq(StringName(candidate["segment_id"]), &"seg_front", "nearest edge id")
	check_almost(float(candidate["distance_m"]), 4.0, 0.001, "4 m to the curb line")
	var curb_point: Vector2 = candidate["curb_point"]
	check_almost(curb_point.y, 30.0, 0.001, "the curb point is on the frontage")
	var lot_normal: Vector2 = candidate["lot_normal"]
	check_almost(lot_normal.y, -1.0, 0.001, "the lot is on the -Y side of this edge")
	check_true(bool(candidate["on_lot_side"]), "the reference is on the lot side")

	var apron := SiteStreet.apron(candidate, Vector2(0.0, 26.0), Vector2(0.0, -1.0), 4.0)
	check_true(bool(apron["ok"]), "the apron is built")
	check_almost(float(apron["area_m2"]), 16.0, 0.01, "4 m wide by 4 m deep")
	check_almost(float(apron["angle_deg"]), 0.0, 0.01, "a square approach is 0 degrees")
	check_false(bool(apron["oblique"]), "a square approach is not oblique")

	var unreachable := SiteStreet.curb_candidate(street, Vector2(0.0, 0.0))
	check_false(bool(unreachable["ok"]), "30 m from the curb is out of reach")
	check_true(str(unreachable["reason"]).contains("reach"), "the reason names the reach")
	var road_side := SiteStreet.curb_candidate(street, Vector2(0.0, 32.0))
	check_false(bool(road_side["ok"]), "a point on the road side is refused")
	check_true(str(road_side["reason"]).contains("road side"), "the reason names the road side")
	var no_street := SiteStreet.curb_candidate(null, Vector2(0.0, 26.0))
	check_false(bool(no_street["supplied"]), "null means no street snapshot")
	var empty_street := SiteStreet.curb_candidate({"edges": []}, Vector2(0.0, 26.0))
	check_true(bool(empty_street["supplied"]), "an empty snapshot is still supplied")
	check_false(bool(empty_street["ok"]), "an empty snapshot offers no curb")
	var array_form := SiteStreet.curb_candidate(street["edges"], Vector2(0.0, 26.0))
	check_true(bool(array_form["ok"]), "a bare edge array is accepted")

	var narrow := SiteStreet.apron(candidate, Vector2(0.0, 26.0), Vector2(0.0, -1.0), 2.0)
	check_true(bool(narrow["ok"]), "a narrow driveway still gets an apron")
	check_almost(float(narrow["width_m"]), 3.5, 0.001, "the apron enforces its minimum width")
	check_almost(float(narrow["area_m2"]), 14.0, 0.01, "3.5 m wide by 4 m deep")

	var overrun_lot := SiteStreet.curb_candidate(street, Vector2(39.0, 26.0))
	var overrun := SiteStreet.apron(overrun_lot, Vector2(39.0, 26.0), Vector2(0.0, -1.0), 4.0)
	check_false(bool(overrun["ok"]), "an apron cannot run past the end of its edge")
	check_true(str(overrun["reason"]).contains("remaining curb edge"), "the reason names the edge overrun")

	var oblique_apron := SiteStreet.apron(candidate, Vector2(0.0, 26.0), Vector2(0.9, -0.4359), 4.0)
	check_true(bool(oblique_apron["ok"]), "an angled approach still makes a valid apron")
	check_true(bool(oblique_apron["oblique"]), "an approach over 60 degrees is flagged")


func test_curb_connection_is_blocking_only_with_a_street_snapshot() -> void:
	var plan := _plan_with([_driveway_item()])
	var with_street := _preview(plan, {"street": _street(), "lot": _lot()})
	check_false(_has_code(with_street, &"curb_unreachable"), "the fixture driveway reaches the frontage")
	var without_street := _preview(plan, {"lot": _lot()})
	check_true(_has_code(without_street, &"street_unavailable"), "a blank lot reports an unchecked curb")
	check_eq(_severity(without_street, &"street_unavailable"), SEVERITY_ADVISORY, "it is only an advisory")
	check_false(bool(without_street["blocking"]), "no street does not block a Studio plan")

	var far := SiteCatalog.make_item(&"driveway", Vector2.ZERO, 0.0, {
		"item_id": &"far",
		"points": PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.0, 10.0)]),
	})
	var far_preview := _preview(_plan_with([far]), {"street": _street(), "lot": _lot()})
	check_true(_has_code(far_preview, &"curb_unreachable"), "a driveway far from the curb is blocked")
	check_eq(_severity(far_preview, &"curb_unreachable"), SEVERITY_BLOCKING, "that is blocking")


# --- parking -----------------------------------------------------------------


func test_parking_stamps_at_45_60_and_90_degrees() -> void:
	var expected_front := {45: 2.7 / sin(deg_to_rad(45.0)), 60: 2.7 / sin(deg_to_rad(60.0)), 90: 2.7}
	var expected_access := {
		45: 1.5 / sin(deg_to_rad(45.0)),
		60: 1.5 / sin(deg_to_rad(60.0)),
		90: 1.5,
	}
	var items: Array = []
	var x_positions := {45: 0.0, 60: 30.0, 90: 60.0}
	for angle in [45, 60, 90]:
		items.append(_parking_item(
			StringName("park_%d" % angle),
			Vector2(float(x_positions[angle]), 0.0),
			angle,
			5,
			1
		))
	var preview := _preview(_plan_with(items))
	check_false(bool(preview["blocking"]), "all three stamps are valid")
	for angle in [45, 60, 90]:
		var entry := _item(preview, StringName("park_%d" % angle))
		var local: Dictionary = entry["local"]
		var details: Dictionary = local["details"]
		check_eq(int(details["angle_deg"]), angle, "stamp keeps its angle")
		var stalls: Array = details["stalls"]
		check_eq(stalls.size(), 5, "five stalls at %d degrees" % angle)
		var first: Dictionary = stalls[0]
		var polygon: PackedVector2Array = first["polygon"]
		check_almost(SiteGeom.area(polygon), 2.7 * 5.4, 0.001, "a stall keeps its area")
		check_almost(float(first["front_length_m"]), float(expected_front[angle]), 0.001,
			"front advance follows the angle")
		if angle == 90:
			check_almost(polygon[0].y, 0.0, 0.001, "90 degree front edge is on the aisle")
			check_almost(polygon[2].y, 5.4, 0.001, "90 degree rear edge is deep")
			check_almost(polygon[0].x, polygon[1].x - 2.7, 0.001, "90 degree stall width")
		else:
			check_true(absf(polygon[0].y - polygon[2].y) > 0.1, "an angled stall leans into the lot")
		var access: Array = details["access_aisles"]
		check_eq(access.size(), 1, "one accessible access aisle")
		var access_row: Dictionary = access[0]
		check_almost(SiteGeom.area(access_row["polygon"]), 1.5 * 5.4, 0.001, "access aisle area")
		var aisle: PackedVector2Array = details["aisle"]
		var row_width := float(details["row_width_m"])
		check_almost(SiteGeom.area(aisle), row_width * 6.0, 0.001, "aisle spans the row")
		check_almost(row_width, 5.0 * float(expected_front[angle]) + float(expected_access[angle]), 0.001,
			"row width includes the access aisle")
	var quantities: Dictionary = preview["quantities"]
	check_eq(int(quantities["stalls"]), 15, "fifteen stalls across the three stamps")
	check_eq(int(quantities["accessible"]), 3, "three accessible stalls")
	var cost: Dictionary = preview["cost"]
	var lines: Array = cost["items"]
	var parking_line := {}
	for raw in lines:
		var row: Dictionary = raw
		if StringName(row["id"]) == &"parking":
			parking_line = row
	check_false(parking_line.is_empty(), "the quote has a parking line")
	check_true(int(parking_line["cents"]) > 0, "parking is priced")


func test_narrow_parking_aisle_is_an_advisory() -> void:
	var item := _parking_item(&"narrow", Vector2.ZERO, 90, 4, 0, 5.0)
	var preview := _preview(_plan_with([item]))
	check_true(_has_code(preview, &"aisle_narrow"), "a 5 m aisle at 90 degrees is narrow")
	check_eq(_severity(preview, &"aisle_narrow"), SEVERITY_ADVISORY, "the aisle is advice, not a block")
	check_false(bool(preview["blocking"]), "a narrow aisle does not block")


# --- loading and markings ----------------------------------------------------


func test_loading_apron_and_dock_doors() -> void:
	var loading := SiteCatalog.make_item(&"loading", Vector2.ZERO, 0.0, {
		"item_id": &"dock",
		"controls": {"docks": 2, "dock_width_m": 3.5, "apron_depth_m": 18.0},
	})
	var preview := _preview(_plan_with([loading]))
	var entry := _item(preview, &"dock")
	var local: Dictionary = entry["local"]
	var details: Dictionary = local["details"]
	check_eq(int(details["doors"].size()), 2, "two dock doors")
	var apron := SiteGeom.as_points(details["apron"])
	check_almost(SiteGeom.area(apron), 12.0 * 18.0, 0.01, "12 m by 18 m apron")
	check_almost(SiteGeom.area(SiteGeom.as_points(details["platform"])), 12.0 * 1.5, 0.01,
		"platform strip")
	var quantities: Dictionary = local["quantities"]
	check_almost(float(quantities["paving_m2"]), 216.0 + 18.0, 0.01, "apron and platform paving")
	check_eq(int(quantities["docks"]), 2, "two docks")
	var cost: Dictionary = preview["cost"]
	var rows: Array = cost["items"]
	var loading_cents := 0
	var dock_cents := 0
	for raw in rows:
		var row: Dictionary = raw
		if StringName(row["id"]) == &"loading":
			loading_cents = int(row["cents"])
		elif StringName(row["id"]) == &"dock_doors":
			dock_cents = int(row["cents"])
	check_true(loading_cents > 0, "loading paving is priced")
	check_true(dock_cents > 0, "dock doors are priced")

	var shallow := SiteCatalog.make_item(&"loading", Vector2.ZERO, 0.0, {
		"item_id": &"shallow_dock",
		"controls": {"apron_depth_m": 8.0},
	})
	var shallow_preview := _preview(_plan_with([shallow]))
	check_true(_has_code(shallow_preview, &"loading_apron_too_shallow"), "an 8 m truck apron is refused")
	check_eq(_severity(shallow_preview, &"loading_apron_too_shallow"), SEVERITY_BLOCKING,
		"a too-shallow dock apron blocks")


func test_accessibility_marking_and_stripes() -> void:
	var marking := _fixture(&"accessibility", &"access", Vector2.ZERO, {
		"length_m": 5.4,
		"width_m": 1.5,
		"stripes": 6,
	})
	var preview := _preview(_plan_with([marking]))
	var entry := _item(preview, &"access")
	var local: Dictionary = entry["local"]
	var details: Dictionary = local["details"]
	check_eq(int(details["stripes"].size()), 6, "six hatch lines")
	check_almost(SiteGeom.area(SiteGeom.as_points(local["footprint"])), 8.1, 0.001, "marking area")
	var quantities: Dictionary = local["quantities"]
	check_almost(float(quantities["marking_m2"]), 8.1, 0.001, "marking quantity")
	var cost: Dictionary = preview["cost"]
	var rows: Array = cost["items"]
	var marking_cents := 0
	for raw in rows:
		var row: Dictionary = raw
		if StringName(row["id"]) == &"markings":
			marking_cents = int(row["cents"])
	check_true(marking_cents > 0, "the marking is priced")


# --- fixtures ----------------------------------------------------------------


func test_signs_bollards_wheel_stops_and_lights() -> void:
	var items: Array = [
		_fixture(&"sign", &"sign", Vector2(12.0, 3.0), {"sign_kind": "loading", "height_m": 2.4}),
		_fixture(&"bollard", &"bollard", Vector2(-4.0, 12.0), {"radius_m": 0.12, "height_m": 0.9}),
		_fixture(&"wheel_stop", &"stop", Vector2(0.0, -13.0)),
		_fixture(&"light", &"light", Vector2(14.0, -6.0), {"height_m": 6.0, "spread_m": 9.0}),
	]
	var preview := _preview(_plan_with(items))
	check_false(bool(preview["blocking"]), "the four fixture kinds are valid")
	var sign := _item(preview, &"sign")
	var sign_markers: Array = (sign["local"] as Dictionary)["markers"]
	check_eq(sign_markers.size(), 1, "a sign has one marker")
	var sign_marker: Dictionary = sign_markers[0]
	check_eq(StringName(sign_marker["shape"]), &"sign", "sign marker shape")
	check_almost(float(sign_marker["height_m"]), 2.4, 0.001, "sign height is stored")
	check_eq(str(sign_marker["sign_kind"]), "loading", "sign kind is stored")
	var sign_position: Vector3 = sign_marker["position"]
	check_almost(sign_position.x, 12.0, 0.001, "sign marker X")
	check_almost(sign_position.z, 3.0, 0.001, "sign marker Z")

	var bollard := _item(preview, &"bollard")
	var bollard_area := SiteGeom.area(SiteGeom.as_points((bollard["local"] as Dictionary)["footprint"]))
	check_true(bollard_area > 0.02 and bollard_area < 0.06, "a bollard has a small round footprint")
	var bollard_markers: Array = (bollard["local"] as Dictionary)["markers"]
	var bollard_marker: Dictionary = bollard_markers[0]
	check_eq(StringName(bollard_marker["shape"]), &"cylinder", "bollard marker is a cylinder")

	var stop := _item(preview, &"stop")
	check_almost(SiteGeom.area(SiteGeom.as_points((stop["local"] as Dictionary)["footprint"])), 0.27, 0.001,
		"wheel stop area")

	var light := _item(preview, &"light")
	var light_details: Dictionary = (light["local"] as Dictionary)["details"]
	var coverage := SiteGeom.as_points(light_details["coverage"])
	check_true(SiteGeom.area(coverage) > 250.0, "a 9 m light covers about 254 m2")
	var light_markers: Array = (light["local"] as Dictionary)["markers"]
	var light_marker: Dictionary = light_markers[0]
	check_almost(float(light_marker["spread_m"]), 9.0, 0.001, "light coverage is stored")

	var cost: Dictionary = preview["cost"]
	var rows: Array = cost["items"]
	var counts := {}
	for raw in rows:
		var row: Dictionary = raw
		counts[StringName(row["id"])] = int(row["quantity"])
	check_eq(int(counts.get(&"signs", 0)), 1, "one sign priced")
	check_eq(int(counts.get(&"bollards", 0)), 1, "one bollard priced")
	check_eq(int(counts.get(&"wheel_stops", 0)), 1, "one wheel stop priced")
	check_eq(int(counts.get(&"lights", 0)), 1, "one light priced")

	var rotated := SiteCatalog.make_item(&"bollard", Vector2(-4.0, 12.0), 1.2, {
		"item_id": &"bollard_rotated",
	})
	var rotated_preview := _preview(_plan_with([rotated]))
	var rotated_entry := _item(rotated_preview, &"bollard_rotated")
	var rotated_local: Dictionary = rotated_entry["local"]
	var rotated_area := SiteGeom.area(SiteGeom.as_points(rotated_local["footprint"]))
	check_almost(rotated_area, bollard_area, 0.001, "a round bollard footprint is rotation invariant")


# --- transform ---------------------------------------------------------------


func test_rotate_and_translate_preserve_local_preview_and_footprint() -> void:
	var plan := _plan_with([
		_garage_item(&"garage_t", {"side_load": true}),
		_driveway_item(),
		_parking_item(&"parking_t", Vector2(0.0, -18.0)),
		_fixture(&"bollard", &"bollard_t", Vector2(12.0, 12.0)),
	])
	var base := _preview(plan)
	check_false(bool(base["blocking"]), "the transform fixture is valid")

	var rotated_plan := SitePlan.rotate(plan, PI * 0.5)
	var rotated := _preview(rotated_plan)
	check_almost(float(rotated["rotation"]), PI * 0.5, 0.0001, "the plan rotation is stored")
	check_eq((rotated["items"] as Array).size(), (base["items"] as Array).size(), "same item count")
	var base_items: Array = base["items"]
	var rotated_items: Array = rotated["items"]
	for index in base_items.size():
		var base_entry: Dictionary = base_items[index]
		var rotated_entry: Dictionary = rotated_items[index]
		check_eq(StringName(rotated_entry["item_id"]), StringName(base_entry["item_id"]), "item order is stable")
		check_true(_local_matches(base_entry, rotated_entry, 0.0001), "local preview is unchanged by a plan rotation")
		check_eq((base_entry["local"] as Dictionary)["quantities"],
			(rotated_entry["local"] as Dictionary)["quantities"], "local quantities are unchanged")
		var base_world: Dictionary = base_entry["world"]
		var rotated_world: Dictionary = rotated_entry["world"]
		var base_footprint := SiteGeom.as_points(base_world["footprint"])
		var expected := SiteGeom.transform_points(base_footprint, SiteGeom.xform(PI * 0.5, Vector2.ZERO))
		var actual := SiteGeom.as_points(rotated_world["footprint"])
		check_true(_polygons_match(actual, expected, 0.001),
			"world footprint is rotated for %s" % base_entry["kind"])

	check_almost(float(rotated["footprint_area_m2"]), float(base["footprint_area_m2"]), 0.01,
		"rotation preserves the footprint area")
	var rotated_expected := _transform_loops(base["footprint"], PI * 0.5, Vector2.ZERO)
	var rotated_points := _loop_points(rotated_expected)
	var rotated_points_actual := _loop_points(rotated["footprint"])
	check_true(_loops_cover(rotated["footprint"], rotated_points, 0.001),
		"every rotated footprint vertex is inside the new footprint")
	check_true(_loops_cover(rotated_expected, rotated_points_actual, 0.001),
		"every new footprint vertex is inside the rotated footprint")
	check_true(_points_close(
		_loop_points(base["local_footprint"]),
		_loop_points(rotated["local_footprint"]),
		0.0001
	), "the local footprint is unchanged by a plan rotation")

	var translated_plan := SitePlan.translate(plan, Vector2(10.0, -5.0))
	var translated := _preview(translated_plan)
	check_almost(float(translated["footprint_area_m2"]), float(base["footprint_area_m2"]), 0.01,
		"translation preserves the footprint area")
	var translated_items: Array = translated["items"]
	for index in base_items.size():
		var base_entry: Dictionary = base_items[index]
		var translated_entry: Dictionary = translated_items[index]
		check_true(_local_matches(base_entry, translated_entry, 0.0001),
			"local preview is unchanged by a plan translation")
		var base_world: Dictionary = base_entry["world"]
		var translated_world: Dictionary = translated_entry["world"]
		var expected := SiteGeom.transform_points(
			SiteGeom.as_points(base_world["footprint"]),
			SiteGeom.xform(0.0, Vector2(10.0, -5.0))
		)
		check_true(_points_close(
			SiteGeom.as_points(translated_world["footprint"]),
			expected,
			0.0001
		), "world footprint is translated for %s" % base_entry["kind"])
	check_almost(float((translated["footprint_bounds"] as Rect2).position.x),
		float((base["footprint_bounds"] as Rect2).position.x) + 10.0, 0.01, "bounds move in X")
	check_almost(float((translated["footprint_bounds"] as Rect2).position.y),
		float((base["footprint_bounds"] as Rect2).position.y) - 5.0, 0.01, "bounds move in Y")

	var item_rotated := _garage_item(&"garage_t", {"side_load": true})
	item_rotated["rotation"] = 0.6
	var item_plan := _plan_with([item_rotated])
	var item_preview := _preview(item_plan)
	var item_entry := _item(item_preview, &"garage_t")
	var item_world: Dictionary = item_entry["world"]
	var item_expected := SiteGeom.transform_points(
		SiteGeom.as_points((_item(base, &"garage_t")["world"] as Dictionary)["footprint"]),
		SiteGeom.xform(0.6, Vector2.ZERO)
	)
	check_true(_polygons_match(
		SiteGeom.as_points(item_world["footprint"]),
		item_expected,
		0.001
	), "rotating an item rotates its world footprint")


# --- purity and cancel -------------------------------------------------------


func test_preview_and_cancel_are_pure_operations() -> void:
	var base_plan := _plan_with([_garage_item(&"purity_garage")])
	var base_hash := SitePlan.fingerprint(base_plan)
	var context := _side_load_context()
	var context_hash := hash_of(context)
	var first := _preview(base_plan, context)
	check_eq(SitePlan.fingerprint(base_plan), base_hash, "preview does not mutate its plan")
	check_eq(hash_of(context), context_hash, "preview does not mutate its context")
	var second := _preview(base_plan, context)
	check_almost(float(second["footprint_area_m2"]), float(first["footprint_area_m2"]), 0.0001,
		"two previews of one plan agree")
	check_eq(int((second["cost"] as Dictionary)["total_cents"]),
		int((first["cost"] as Dictionary)["total_cents"]), "two previews price the same")

	var proposal := SitePlan.propose(base_plan, _driveway_item(), context)
	check_eq(SitePlan.fingerprint(base_plan), base_hash, "propose does not mutate its base")
	var proposal_base_hash := SitePlan.fingerprint(proposal["base"])
	var proposal_plan_hash := SitePlan.fingerprint(proposal["plan"])
	var base_item_count := int((proposal["base"] as Dictionary)["items"].size())
	var proposed_item_count := int((proposal["plan"] as Dictionary)["items"].size())
	check_eq(proposed_item_count, base_item_count + 1, "propose adds one item")
	check_eq(int((proposal["preview"] as Dictionary)["items"].size()), proposed_item_count,
		"the proposal preview shows the pending item")

	var cancelled := SitePlan.cancel(proposal)
	check_true(bool(cancelled["cancelled"]), "cancel reports that it cancelled")
	check_eq(SitePlan.fingerprint(cancelled["plan"]), proposal_base_hash, "cancel returns the base plan")
	check_eq(int((cancelled["plan"] as Dictionary)["items"].size()), base_item_count,
		"cancel drops the pending item")
	check_eq(int((cancelled["preview"] as Dictionary)["items"].size()), base_item_count,
		"cancel previews the base plan")
	check_eq(SitePlan.fingerprint(proposal["base"]), proposal_base_hash,
		"cancel does not mutate the proposal base")
	check_eq(SitePlan.fingerprint(proposal["plan"]), proposal_plan_hash,
		"cancel does not mutate the pending plan")
	check_eq(hash_of(proposal["context"]), context_hash, "cancel does not mutate the context")
	cancelled["plan"]["title"] = "changed after cancel"
	check_ne(str((proposal["base"] as Dictionary)["title"]), "changed after cancel",
		"the cancelled plan is detached from the proposal")


func test_empty_plan_is_a_clean_value() -> void:
	var plan := SitePlan.blank()
	var preview := SitePlan.preview(plan)
	check_eq((preview["items"] as Array).size(), 0, "a blank plan has no items")
	check_eq(int((preview["cost"] as Dictionary)["total_cents"]), 0, "a blank plan costs nothing")
	check_almost(float(preview["footprint_area_m2"]), 0.0, 0.0001, "a blank plan has no footprint")
	check_false(bool(preview["blocking"]), "empty is not blocking")
	check_true(_has_code(preview, &"no_items"), "empty is an advisory")
	check_eq(int(SitePlan.preview(plan)["version"]), 1, "the plan schema is versioned")


# --- persistence -------------------------------------------------------------


func _full_plan() -> Dictionary:
	var items: Array = [
		_garage_item(&"all_garage"),
		SiteCatalog.make_item(&"driveway", Vector2.ZERO, 0.3, {
			"item_id": &"all_drive",
			"points": PackedVector2Array([Vector2(0.0, 20.0), Vector2(0.0, 8.0), Vector2(8.0, 8.0)]),
		}),
		SiteCatalog.make_item(&"drive_through", Vector2(40.0, 0.0), 0.0, {
			"item_id": &"all_through",
			"points": PackedVector2Array([Vector2(40.0, 0.0), Vector2(40.0, 12.0)]),
		}),
		_parking_item(&"all_parking", Vector2(0.0, -18.0), 60, 4, 1),
		SiteCatalog.make_item(&"loading", Vector2(60.0, 0.0), 0.0, {"item_id": &"all_loading"}),
		_fixture(&"accessibility", &"all_access", Vector2(80.0, 0.0)),
		_fixture(&"sign", &"all_sign", Vector2(0.0, 10.0)),
		_fixture(&"bollard", &"all_bollard", Vector2(0.0, 12.0)),
		_fixture(&"wheel_stop", &"all_stop", Vector2(0.0, 14.0)),
		_fixture(&"light", &"all_light", Vector2(10.0, 10.0)),
		SiteCatalog.make_item(&"curb_transition", Vector2(20.0, 10.0), 0.0, {
			"item_id": &"all_curb",
		}),
	]
	return SitePlan.normalize({
		"version": 1,
		"title": "All site families",
		"origin": Vector2(3.0, -4.0),
		"rotation": 0.7,
		"items": items,
	})


func test_serialization_round_trip_and_feature_bucket() -> void:
	var plan := _full_plan()
	var encoded := SitePlan.to_dict(plan)
	_assert_primitive(encoded, "site")
	check_eq(int(encoded["version"]), 1, "the site schema version")
	check_eq((encoded["items"] as Array).size(), 11, "all eleven families round-trip")
	var restored := SitePlan.from_dict(encoded)
	check_eq(SitePlan.fingerprint(restored), SitePlan.fingerprint(plan), "to_dict/from_dict is lossless")
	var json_value: Variant = JSON.parse_string(JSON.stringify(encoded))
	check_true(json_value is Dictionary, "the site payload is JSON-safe")
	var from_json := SitePlan.from_dict(json_value)
	check_eq(SitePlan.fingerprint(from_json), SitePlan.fingerprint(plan),
		"a JSON round trip keeps integers, ids and points")

	var bucket := SitePlan.to_feature(plan)
	check_eq(bucket.size(), 1, "the draft site bucket holds one plan row")
	var from_bucket := SitePlan.from_feature(bucket)
	check_eq(SitePlan.fingerprint(from_bucket), SitePlan.fingerprint(plan),
		"the draft feature bucket round-trips")
	check_eq((SitePlan.from_feature("bad")["items"] as Array).size(), 0, "a bad bucket is blank")
	check_eq((SitePlan.from_dict({"version": 99, "items": "nope"})["items"] as Array).size(), 0,
		"an unknown payload is ignored")

	var skipped := SitePlan.from_dict({
		"items": [
			{"kind": "not_a_site_item", "item_id": "bad"},
			{"kind": "garage", "item_id": "keep", "controls": {"bogus": 5, "bays": 2}},
			"not a row",
		],
	})
	var skipped_items: Array = skipped["items"]
	check_eq(skipped_items.size(), 1, "unknown rows and kinds are skipped")
	var kept: Dictionary = skipped_items[0]
	check_eq(StringName(kept["item_id"]), &"keep", "the valid row keeps its id")
	var kept_controls: Dictionary = kept["controls"]
	check_false(kept_controls.has(&"bogus"), "unknown controls are dropped")
	check_eq(int(kept_controls["bays"]), 2, "known controls survive")


# --- validation --------------------------------------------------------------


func test_validation_blocks_physical_conflicts() -> void:
	var far_drive := SiteCatalog.make_item(&"driveway", Vector2.ZERO, 0.0, {
		"item_id": &"far_drive",
		"points": PackedVector2Array([Vector2(30.0, 20.0), Vector2(30.0, 10.0)]),
	})
	var disconnected := _preview(_plan_with([_garage_item(&"garage_d"), far_drive]), {"lot": _lot()})
	check_true(_has_code(disconnected, &"driveway_disconnected"), "a driveway away from the apron is blocked")
	check_eq(_severity(disconnected, &"driveway_disconnected"), SEVERITY_BLOCKING, "that is blocking")

	var outside := _preview(_plan_with([_garage_item(&"garage_o")]), {"lot": Rect2(20.0, 20.0, 10.0, 10.0)})
	check_true(_has_code(outside, &"outside_lot"), "a garage outside the lot is blocked")
	check_eq(_severity(outside, &"outside_lot"), SEVERITY_BLOCKING, "that is blocking")

	var obstacle_plan := _plan_with([
		_garage_item(&"garage_b", {"side_load": false}),
		_fixture(&"bollard", &"apron_bollard", Vector2(0.0, 7.0)),
	])
	var obstructed := _preview(obstacle_plan)
	check_true(_has_code(obstructed, &"apron_obstructed"), "a bollard in the turning apron is blocked")
	check_eq(_severity(obstructed, &"apron_obstructed"), SEVERITY_BLOCKING, "that is blocking")

	var overlap_plan := _plan_with([
		_garage_item(&"garage_x"),
		_parking_item(&"parking_x", Vector2(0.0, 3.0)),
	])
	var overlap := _preview(overlap_plan)
	check_true(_has_code(overlap, &"site_overlap"), "parking over a garage is blocked")
	check_eq(_severity(overlap, &"site_overlap"), SEVERITY_BLOCKING, "that is blocking")

	var attached_without_shell := _preview(_plan_with([_garage_item(&"garage_a")]), {"lot": _lot()})
	check_true(_has_code(attached_without_shell, &"attachment_unverified"),
		"an attached garage without a shell is an advisory")
	check_eq(_severity(attached_without_shell, &"attachment_unverified"), SEVERITY_ADVISORY,
		"the attachment check never blocks a Studio plan")


# --- path math ---------------------------------------------------------------


func test_spline_path_geometry_and_editing() -> void:
	var points := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.0, 10.0), Vector2(10.0, 10.0)])
	var samples := SiteSpline.sample(points, 1.0)
	check_eq(samples[0], Vector2(0.0, 0.0), "the first sample is the first knot")
	check_eq(samples[samples.size() - 1], Vector2(10.0, 10.0), "the last sample is the last knot")
	var even := true
	for index in range(1, samples.size()):
		if samples[index].distance_to(samples[index - 1]) > 1.2:
			even = false
	check_true(even, "samples follow the baked arc length")
	var directions := SiteSpline.tangents(samples)
	check_eq(directions.size(), samples.size(), "one tangent per sample")
	for direction in directions:
		check_almost(direction.length(), 1.0, 0.001, "tangents are unit length")

	var ribbon := SiteSpline.ribbon(points, 4.0, 0.5)
	check_true(bool(ribbon["ok"]), "a 4 m ribbon on a 10 m corner is simple")
	var ribbon_polygon: PackedVector2Array = ribbon["polygon"]
	check_true(SiteGeom.area(ribbon_polygon) > 70.0 and SiteGeom.area(ribbon_polygon) < 95.0,
		"ribbon area is about length times width")
	check_true(Geom2D.is_simple(ribbon_polygon), "the ribbon is a simple loop")

	var turns := SiteSpline.turns(points, 5.0)
	check_eq(turns.size(), 1, "one corner")
	var turn: Dictionary = turns[0]
	check_almost(float(turn["deflection_deg"]), 90.0, 0.01, "the corner turns 90 degrees")
	check_almost(float(turn["radius_m"]), 10.0, 0.01, "10 m legs fit a 10 m fillet")
	check_true(bool(turn["ok"]), "the corner clears 5 m")
	var straight := SiteSpline.turns(PackedVector2Array([Vector2(0.0, 0.0), Vector2(10.0, 0.0), Vector2(20.0, 0.0)]))
	check_eq(straight.size(), 1, "a straight knot is still a row")
	check_true(float((straight[0] as Dictionary)["radius_m"]) == INF, "a straight knot has infinite radius")

	check_true(SiteSpline.self_intersects(PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(10.0, 10.0), Vector2(10.0, 0.0), Vector2(0.0, 10.0),
	])), "a bow-tie crosses itself")
	check_false(SiteSpline.self_intersects(points), "a simple L does not cross")

	var moved := SiteSpline.move_point(points, 1, Vector2(0.0, 12.0))
	check_eq(moved.size(), 3, "move keeps the count")
	check_eq(moved[1], Vector2(0.0, 12.0), "move changes the knot")
	check_eq(points[1], Vector2(0.0, 10.0), "move does not mutate the source")
	var inserted := SiteSpline.insert_point(points, 1, Vector2(0.0, 5.0))
	check_eq(inserted.size(), 4, "insert adds a knot")
	check_eq(inserted[1], Vector2(0.0, 5.0), "insert lands at the index")
	var removed := SiteSpline.remove_point(inserted, 1)
	check_eq(removed.size(), 3, "remove drops a knot")
	var two := PackedVector2Array([Vector2.ZERO, Vector2(5.0, 0.0)])
	check_eq(SiteSpline.remove_point(two, 0).size(), 2, "a path always keeps two knots")
	check_almost(SiteSpline.shortest_leg(points), 10.0, 0.001, "the shortest leg")
	var start_tangent := SiteSpline.end_tangent(points, true)
	check_almost(start_tangent.y, 1.0, 0.001, "the start tangent points into the path")
	var end_tangent := SiteSpline.end_tangent(points, false)
	check_almost(end_tangent.x, -1.0, 0.001, "the end tangent points back into the path")


# --- cost --------------------------------------------------------------------


func test_cost_quantities_are_integer_cents() -> void:
	var preview := _preview(_side_load_plan(), _side_load_context())
	var cost: Dictionary = preview["cost"]
	var total: Variant = cost["total_cents"]
	check_eq(typeof(total), TYPE_INT, "the total is an integer number of cents")
	var rows: Array = cost["items"]
	var summed := 0
	for raw in rows:
		var row: Dictionary = raw
		check_eq(typeof(row["cents"]), TYPE_INT, "a cost line is integer cents")
		check_true(float(row["quantity"]) >= 0.0, "a cost line has a non-negative quantity")
		summed += int(row["cents"])
	check_eq(summed, int(total), "the lines sum to the total")
	check_true(int(total) > 0, "the fixture has a positive price")

	var attached := _preview(_plan_with([_garage_item(&"cost_a", {"bays": 2, "service_bay": false})]))
	var detached := _preview(_plan_with([_garage_item(&"cost_d", {
		"bays": 2,
		"service_bay": false,
		"mount": "detached",
	})]))
	check_true(int((detached["cost"] as Dictionary)["total_cents"]) >
		int((attached["cost"] as Dictionary)["total_cents"]),
		"the detached premium is applied")
	var quantities: Dictionary = preview["quantities"]
	check_true(quantities.size() > 4, "the preview aggregates quantities")
	check_true(float(quantities.get("shell_m2", 0.0)) > 0.0, "shell quantity is present")
	check_false(quantities.has("cents"), "quantities never carry money")


# --- overlap and curb edge cases ---------------------------------------------


func test_accessibility_marking_over_parking_is_not_an_overlap() -> void:
	var parking := _parking_item(&"paint_park", Vector2.ZERO, 90, 3, 1)
	var parking_preview := _preview(_plan_with([parking]))
	var parking_entry := _item(parking_preview, &"paint_park")
	var parking_details: Dictionary = (parking_entry["local"] as Dictionary)["details"]
	var access_rows: Array = parking_details["access_aisles"]
	check_true(access_rows.size() > 0, "the stamp has an access aisle")
	var access_polygon := SiteGeom.as_points((access_rows[0] as Dictionary)["polygon"])
	var access_bounds := SiteGeom.bounds(access_polygon)
	var marking := _fixture(&"accessibility", &"paint_mark", Vector2(
		access_bounds.position.x + 0.75,
		access_bounds.position.y
	), {"length_m": 5.4, "width_m": 1.5})
	var preview := _preview(_plan_with([parking, marking]))
	check_false(_has_code(preview, &"site_overlap"),
		"paint on the access aisle is not a hard-pad overlap")
	check_false(bool(preview["blocking"]), "the marking over the access aisle is valid")


func test_curb_selection_prefers_a_valid_endpoint() -> void:
	var drive := SiteCatalog.make_item(&"driveway", Vector2.ZERO, 0.0, {
		"item_id": &"valid_far",
		"points": PackedVector2Array([
			Vector2(0.0, 31.0),
			Vector2(5.0, 20.0),
			Vector2(5.0, 25.0),
		]),
		"controls": {"width_m": 4.0},
	})
	var preview := _preview(_plan_with([drive]), {"street": _street(), "lot": _lot()})
	var curb: Dictionary = preview["curb"]
	check_true(bool(curb["ok"]), "a valid farther endpoint is chosen")
	check_false(bool(curb["at_start"]), "the selection skips the road-side start")
	var candidate: Dictionary = curb["candidate"]
	check_true(bool(candidate["on_lot_side"]), "the chosen endpoint is on the lot side")
	check_almost(float(candidate["distance_m"]), 5.0, 0.01, "the chosen curb is 5 m away")
	var apron: Dictionary = curb["apron"]
	check_true(bool(apron["ok"]), "the chosen endpoint gets an apron")
	check_almost(float(apron["area_m2"]), 20.0, 0.01, "a 4 m wide, 5 m long apron")
	check_false(_has_code(preview, &"curb_unreachable"), "the valid far end clears the curb check")


func test_parking_on_a_garage_apron_is_an_overlap() -> void:
	var plan := _plan_with([
		_garage_item(&"apron_garage", {"side_load": false}),
		_parking_item(&"apron_park", Vector2(0.0, 12.0), 90, 3, 0),
	])
	var preview := _preview(plan, {"lot": _lot()})
	check_true(_has_code(preview, &"site_overlap"), "parking on the turning apron is an overlap")
	check_eq(_severity(preview, &"site_overlap"), SEVERITY_BLOCKING, "that overlap is blocking")


# --- preview mesh ------------------------------------------------------------


func test_preview_mesh_winding_matches_godot_front_faces() -> void:
	var mesh := SitePreview.build_mesh(_preview(_side_load_plan(), _side_load_context()))
	check_true(mesh.get_surface_count() > 0, "the fixture preview builds surfaces")
	var up_triangles := 0
	var wall_triangles := 0
	for surface in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var face := (c - a).cross(b - a)
			var normal := normals[indices[i]]
			check_true(face.dot(normal) > 0.0, "every triangle faces its stored normal")
			if normal.y > 0.9:
				up_triangles += 1
				check_true(Geom2D.faces_up(a, b, c), "an up-facing surface is visible from above")
			elif absf(normal.y) < 0.1:
				wall_triangles += 1
	check_true(up_triangles > 0, "the preview has up-facing pads and roofs")
	check_true(wall_triangles > 0, "the preview has vertical garage walls")


# --- wave 3 fix pass: real parking polygons and the access aisle --------------


func test_angled_row_publishes_its_real_occupied_polygons() -> void:
	var row := _parking_item(&"angled_row", Vector2.ZERO, 45, 4, 1)
	var preview := _preview(_plan_with([row]))
	var entry := _item(preview, &"angled_row")
	var local: Dictionary = entry["local"]
	var details: Dictionary = local["details"]
	var occupied: Array = details["occupied"]
	check_eq(occupied.size(), 6, "four stalls, one access aisle and the drive aisle")
	var occupied_area := 0.0
	for raw_loop in occupied:
		occupied_area += SiteGeom.area(SiteGeom.as_points(raw_loop))
	var footprint := SiteGeom.as_points(local["footprint"])
	check_almost(SiteGeom.area(footprint), occupied_area, 0.02,
		"the footprint is the union of the real pavement")
	var proxy := SiteGeom.bounds(_loop_points(occupied))
	check_true(proxy.get_area() - SiteGeom.area(footprint) > 5.0,
		"a rectangular proxy would overstate the angled row")
	var probe := PackedVector2Array([
		Vector2(proxy.position.x, 1.8),
		Vector2(proxy.position.x + 0.4, 1.8),
		Vector2(proxy.position.x + 0.4, 2.2),
		Vector2(proxy.position.x, 2.2),
	])
	check_true(SiteGeom.overlap_area(probe, SiteGeom.rect_polygon(proxy)) > 0.1,
		"the probe sits inside the old rectangular proxy")
	for raw_loop in occupied:
		check_almost(SiteGeom.overlap_area(probe, SiteGeom.as_points(raw_loop)), 0.0, 0.0001,
			"the probe does not touch the real pavement")

	# The validator reads the real loops, not the bounding rectangle.
	var real := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var fake_parking := {
		"item_id": &"fake_park",
		"kind": &"parking",
		"world": {
			"footprint": PackedVector2Array([
				Vector2(0, 0), Vector2(20, 0), Vector2(20, 10), Vector2(0, 10),
			]),
			"pads": [real],
			"details": {"occupied": [real], "aisle_m": 6.0, "angle_deg": 45},
			"quantities": {"accessible": 0},
		},
	}
	var fake_garage := {
		"item_id": &"fake_garage",
		"kind": &"garage",
		"world": {
			"footprint": PackedVector2Array([
				Vector2(12, 0), Vector2(20, 0), Vector2(20, 6), Vector2(12, 6),
			]),
			"pads": [],
			"details": {"apron_depth_m": 7.5, "mount": "detached"},
			"quantities": {},
		},
	}
	var issues := SiteValidation.evaluate(SitePlan.blank(), [fake_parking, fake_garage], {}, {})
	check_false(_codes_of(issues).has(&"site_overlap"),
		"a corner inside the bounding proxy is not an overlap")
	fake_parking["world"]["details"]["occupied"] = [PackedVector2Array([
		Vector2(12, 1), Vector2(18, 1), Vector2(18, 5), Vector2(12, 5),
	])]
	issues = SiteValidation.evaluate(SitePlan.blank(), [fake_parking, fake_garage], {}, {})
	check_true(_codes_of(issues).has(&"site_overlap"),
		"the real occupied loop is what the overlap test reads")


func test_accessible_aisle_must_stay_obstruction_free() -> void:
	var row := _parking_item(&"aisle_row", Vector2.ZERO, 90, 2, 1)
	var seed := _preview(_plan_with([row]))
	var entry := _item(seed, &"aisle_row")
	var details: Dictionary = (entry["local"] as Dictionary)["details"]
	var access_rows: Array = details["access_aisles"]
	check_eq(access_rows.size(), 1, "the row publishes its access aisle")
	var access := SiteGeom.as_points((access_rows[0] as Dictionary)["polygon"])
	var blocked := _preview(_plan_with([row, _fixture(&"bollard", &"aisle_block",
		SiteGeom.centroid(access))]))
	check_true(_has_code(blocked, &"access_aisle_obstructed"),
		"a bollard in the accessible aisle is refused")
	check_eq(_severity(blocked, &"access_aisle_obstructed"), SEVERITY_BLOCKING,
		"the obstruction blocks the commit")
	check_true(bool(blocked["blocking"]), "the blocked plan does not pass")

	var stalls: Array = details["stalls"]
	var stall_polygon := SiteGeom.as_points((stalls[1] as Dictionary)["polygon"])
	var clear := _preview(_plan_with([row, _fixture(&"bollard", &"stall_pin",
		SiteGeom.centroid(stall_polygon))]))
	check_false(_has_code(clear, &"access_aisle_obstructed"),
		"a bollard in a normal stall is not in the access aisle")


func test_normalized_plan_is_detached_and_quote_cents_are_stable() -> void:
	var plan := SitePlan.normalize({
		"title": "detach",
		"items": [
			_garage_item(&"detach_garage", {"side_load": false}),
			_parking_item(&"detach_park", Vector2(0, 12), 45, 4, 1),
		],
	})
	var copy := SitePlan.normalize(plan)
	var source_item: Dictionary = (plan["items"] as Array)[0]
	source_item["controls"]["bays"] = 1
	source_item["position"] = Vector2(9, 9)
	(source_item["points"] as PackedVector2Array).append(Vector2(1, 1))
	var copy_item: Dictionary = (copy["items"] as Array)[0]
	check_eq(int(copy_item["controls"]["bays"]), 3, "normalize detaches the control values")
	check_true((copy_item["position"] as Vector2) == Vector2.ZERO, "normalize detaches the position")
	check_true((copy_item["points"] as PackedVector2Array).is_empty(), "normalize detaches the points")
	copy_item["controls"]["bays"] = 2
	check_eq(int(source_item["controls"]["bays"]), 1, "the normalized copy does not write back")

	var project := SitePlan.normalize({
		"title": "quote",
		"items": [
			_garage_item(&"quote_garage", {"side_load": false}),
			_parking_item(&"quote_park", Vector2(0, 12), 45, 4, 1),
			_driveway_item(),
		],
	})
	var base := int(_preview(project, {"lot": _lot()})["cost"]["total_cents"])
	check_true(base > 0, "the fixture quotes money")
	check_eq(int(_preview(project, {"lot": _lot()})["cost"]["total_cents"]), base,
		"a repeated quote is identical")
	var round_trip := SitePlan.from_dict(SitePlan.to_dict(project))
	check_eq(int(_preview(round_trip, {"lot": _lot()})["cost"]["total_cents"]), base,
		"a serialized plan quotes the same cents")
	check_eq(SitePlan.fingerprint(round_trip), SitePlan.fingerprint(project),
		"the round trip keeps the whole plan value")
	var moved := SitePlan.translate(project, Vector2(6, -4))
	check_eq(int(_preview(moved, {"lot": _lot()})["cost"]["total_cents"]), base,
		"a translated plan quotes the same cents")
	var turned := SitePlan.rotate(project, TAU)
	check_eq(int(_preview(turned, {"lot": _lot()})["cost"]["total_cents"]), base,
		"a full turn quotes the same cents")
