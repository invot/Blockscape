class_name SiteValidation
extends RefCounted
## Physical and access validity for a Site proposal (BC3.4).
##
## Pure over the preview value: no street query, no terrain, no treasury. Missing
## context data degrades to an advisory, never to a crash. Issues carry the stable
## code, severity, player-readable reason and target id from DESIGN.md.

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"

const CODE_NO_ITEMS := &"no_items"
const CODE_PATH_INVALID := &"path_invalid"
const CODE_PATH_TOO_SHORT := &"path_too_short"
const CODE_PATH_TOO_NARROW := &"path_too_narrow"
const CODE_PATH_SELF_INTERSECTS := &"path_self_intersects"
const CODE_PATH_FOLDED := &"path_folded"
const CODE_TURN_TOO_TIGHT := &"turn_too_tight"
const CODE_PORTAL_TOO_LOW := &"portal_too_low"
const CODE_TURNING_APRON_SHALLOW := &"turning_apron_too_shallow"
const CODE_APRON_SHALLOW := &"apron_shallow"
const CODE_ATTACHMENT_UNVERIFIED := &"attachment_unverified"
const CODE_GARAGE_NOT_ATTACHED := &"garage_not_attached"
const CODE_DRIVEWAY_DISCONNECTED := &"driveway_disconnected"
const CODE_APRON_OBSTRUCTED := &"apron_obstructed"
const CODE_PATH_OBSTRUCTED := &"path_obstructed"
const CODE_SITE_OVERLAP := &"site_overlap"
const CODE_OUTSIDE_LOT := &"outside_lot"
const CODE_CURB_UNREACHABLE := &"curb_unreachable"
const CODE_CURB_APPROACH_OBLIQUE := &"curb_approach_oblique"
const CODE_STREET_UNAVAILABLE := &"street_unavailable"
const CODE_AISLE_NARROW := &"aisle_narrow"
const CODE_LOADING_APRON_SHALLOW := &"loading_apron_too_shallow"
const CODE_LOADING_APRON_TIGHT := &"loading_apron_tight"
const CODE_ACCESS_AISLE_OBSTRUCTED := &"access_aisle_obstructed"
const CODE_ACCESS_AISLE_MISSING := &"access_aisle_missing"

const SIDE_LOAD_APRON_M := 7.5 ## DESIGN.md side-facing garage rule
const FRONT_APRON_MIN_M := 5.0
const TURN_RADIUS_M := 5.0
const MIN_PATH_WIDTH_M := 3.0
const MIN_PATH_LENGTH_M := 4.0
const MIN_LOADING_APRON_M := 10.0
const COMFORTABLE_LOADING_APRON_M := 18.0
const GARAGE_CONNECTION_TOLERANCE_M := 0.75
const HARD_PAD_OVERLAP_M2 := 0.5
const OBSTACLE_OVERLAP_M2 := 0.01
const LOT_TOLERANCE_M := 0.05
const ATTACHMENT_TOLERANCE_M := 1.0

## Paint markings are not hard pads: an accessibility hatched area may lie on
## parking pavement. It is still lot-checked and priced.
const HARD_PADS: Array[StringName] = [&"garage", &"parking", &"loading"]
const OBSTACLE_KINDS: Array[StringName] = [&"sign", &"bollard", &"wheel_stop", &"light"]


static func evaluate(
	plan: Dictionary,
	items: Array[Dictionary],
	context: Dictionary,
	curb: Dictionary
) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if items.is_empty():
		_add(issues, CODE_NO_ITEMS, SEVERITY_ADVISORY, "This site plan is empty.", &"")
		return issues

	var garages: Array[Dictionary] = []
	var paths: Array[Dictionary] = []
	var hard_pads: Array[Dictionary] = []
	var obstacles: Array[Dictionary] = []
	for entry in items:
		var kind := StringName(entry.get("kind", &""))
		match kind:
			&"garage":
				garages.append(entry)
			&"driveway", &"drive_through":
				paths.append(entry)
			&"sign", &"bollard", &"wheel_stop", &"light":
				obstacles.append(entry)
		if HARD_PADS.has(kind):
			hard_pads.append(entry)

	_check_paths(paths, issues)
	_check_garages(garages, context, issues)
	_check_loading(hard_pads, issues)
	_check_parking(hard_pads, issues)
	_check_obstacles(garages, hard_pads, obstacles, paths, issues)
	_check_overlaps(hard_pads, issues)
	_check_connections(garages, paths, issues)
	_check_curb(paths, curb, issues)
	_check_lot(items, context, issues)
	return issues


static func has_blocking(issues: Array[Dictionary]) -> bool:
	for issue in issues:
		if StringName(issue.get("severity", SEVERITY_ADVISORY)) == SEVERITY_BLOCKING:
			return true
	return false


# --- paths -------------------------------------------------------------------


static func _check_paths(paths: Array[Dictionary], issues: Array[Dictionary]) -> void:
	for entry in paths:
		var item_id := StringName(entry.get("item_id", &""))
		var world: Dictionary = entry["world"]
		var details: Dictionary = world.get("details", {})
		var path: Dictionary = details.get("path", {})
		var points := SiteGeom.as_points(path.get("points", []))
		var path_length := float(path.get("length_m", 0.0))
		var width := float(path.get("width_m", 0.0))
		if points.size() < 2:
			_add(issues, CODE_PATH_INVALID, SEVERITY_BLOCKING,
				"A path needs at least two points.", item_id)
			continue
		if path_length < MIN_PATH_LENGTH_M:
			_add(issues, CODE_PATH_TOO_SHORT, SEVERITY_BLOCKING,
				"The path is %.1f m long; it needs %.1f m." % [path_length, MIN_PATH_LENGTH_M], item_id)
		if width < MIN_PATH_WIDTH_M:
			_add(issues, CODE_PATH_TOO_NARROW, SEVERITY_BLOCKING,
				"The path is %.1f m wide; it needs %.1f m." % [width, MIN_PATH_WIDTH_M], item_id)
		if SiteSpline.self_intersects(points):
			_add(issues, CODE_PATH_SELF_INTERSECTS, SEVERITY_BLOCKING,
				"The path crosses itself.", item_id)
		if not bool(path.get("ribbon_ok", true)):
			_add(issues, CODE_PATH_FOLDED, SEVERITY_BLOCKING,
				str(path.get("ribbon_reason", "The path folds on itself.")), item_id)
		var turn_rows: Array = details.get("turns", [])
		for raw_turn in turn_rows:
			if not (raw_turn is Dictionary):
				continue
			var turn: Dictionary = raw_turn
			if bool(turn.get("ok", true)):
				continue
			_add(issues, CODE_TURN_TOO_TIGHT, SEVERITY_BLOCKING,
				"A %.0f° turn fits only a %.1f m radius; this route needs %.1f m." % [
					float(turn.get("deflection_deg", 0.0)),
					float(turn.get("radius_m", 0.0)),
					float(turn.get("required_m", 0.0)),
				], item_id)
		var portal: Dictionary = details.get("portal", {})
		if not portal.is_empty() and float(portal.get("height_m", 0.0)) < 2.4:
			_add(issues, CODE_PORTAL_TOO_LOW, SEVERITY_BLOCKING,
				"The drive-through portal is lower than 2.4 m.", item_id)


# --- garages -----------------------------------------------------------------


static func _check_garages(
	garages: Array[Dictionary],
	context: Dictionary,
	issues: Array[Dictionary]
) -> void:
	for entry in garages:
		var item_id := StringName(entry.get("item_id", &""))
		var world: Dictionary = entry["world"]
		var details: Dictionary = world.get("details", {})
		var side_load := bool(details.get("side_load", false))
		var apron_depth := float(details.get("apron_depth_m", 0.0))
		if side_load and apron_depth < SIDE_LOAD_APRON_M:
			_add(issues, CODE_TURNING_APRON_SHALLOW, SEVERITY_BLOCKING,
				"A side-load garage needs a %.1f m turning apron; this one is %.1f m." % [
					SIDE_LOAD_APRON_M, apron_depth,
				], item_id)
		elif not side_load and apron_depth < FRONT_APRON_MIN_M:
			_add(issues, CODE_APRON_SHALLOW, SEVERITY_ADVISORY,
				"The apron is only %.1f m deep; %.1f m is recommended." % [
					apron_depth, FRONT_APRON_MIN_M,
				], item_id)
		var mount := str(details.get("mount", "attached"))
		if mount != "attached":
			continue
		var shell := SiteGeom.as_points(context.get("shell", []))
		if shell.size() < 3:
			_add(issues, CODE_ATTACHMENT_UNVERIFIED, SEVERITY_ADVISORY,
				"Attachment is unchecked because no building shell was supplied.", item_id)
			continue
		var footprint: PackedVector2Array = world.get("footprint", PackedVector2Array())
		if SiteGeom.distance_between_polygons(footprint, shell) > ATTACHMENT_TOLERANCE_M:
			_add(issues, CODE_GARAGE_NOT_ATTACHED, SEVERITY_ADVISORY,
				"The attached garage does not touch the building shell.", item_id)


# --- loading and parking -----------------------------------------------------


static func _check_loading(hard_pads: Array[Dictionary], issues: Array[Dictionary]) -> void:
	for entry in hard_pads:
		if StringName(entry.get("kind", &"")) != &"loading":
			continue
		var details: Dictionary = (entry["world"] as Dictionary).get("details", {})
		var apron_depth := float(details.get("apron_depth_m", 0.0))
		var item_id := StringName(entry.get("item_id", &""))
		if apron_depth < MIN_LOADING_APRON_M:
			_add(issues, CODE_LOADING_APRON_SHALLOW, SEVERITY_BLOCKING,
				"The loading apron is %.1f m deep; a truck needs %.1f m." % [
					apron_depth, MIN_LOADING_APRON_M,
				], item_id)
		elif apron_depth < COMFORTABLE_LOADING_APRON_M:
			_add(issues, CODE_LOADING_APRON_TIGHT, SEVERITY_ADVISORY,
				"The loading apron is %.1f m deep; %.1f m gives a full turning bay." % [
					apron_depth, COMFORTABLE_LOADING_APRON_M,
				], item_id)


static func _check_parking(hard_pads: Array[Dictionary], issues: Array[Dictionary]) -> void:
	for entry in hard_pads:
		if StringName(entry.get("kind", &"")) != &"parking":
			continue
		var world: Dictionary = entry["world"]
		var details: Dictionary = world.get("details", {})
		var item_id := StringName(entry.get("item_id", &""))
		var quantities: Dictionary = world.get("quantities", {})
		var access_rows: Array = details.get("access_aisles", [])
		if int(quantities.get("accessible", 0)) > 0 and access_rows.is_empty():
			_add(issues, CODE_ACCESS_AISLE_MISSING, SEVERITY_BLOCKING,
				"%s has an accessible stall but publishes no access aisle." % _display(entry), item_id)
		var angle := int(details.get("angle_deg", 90))
		var aisle := float(details.get("aisle_m", 6.0))
		var recommended := 6.0
		match angle:
			60:
				recommended = 5.5
			45:
				recommended = 5.0
			_:
				recommended = 6.0
		if aisle + 0.01 < recommended:
			_add(issues, CODE_AISLE_NARROW, SEVERITY_ADVISORY,
				"A %.0f° row wants a %.1f m aisle; this one is %.1f m." % [
					float(angle), recommended, aisle,
				], item_id)


# --- clearance, overlap, connection ------------------------------------------


static func _check_obstacles(
	garages: Array[Dictionary],
	hard_pads: Array[Dictionary],
	obstacles: Array[Dictionary],
	paths: Array[Dictionary],
	issues: Array[Dictionary]
) -> void:
	var aprons: Array[Dictionary] = []
	for garage in garages:
		var details: Dictionary = (garage["world"] as Dictionary).get("details", {})
		aprons.append({"owner": garage, "polygon": details.get("apron", PackedVector2Array())})
	for entry in hard_pads:
		if StringName(entry.get("kind", &"")) != &"loading":
			continue
		var details: Dictionary = (entry["world"] as Dictionary).get("details", {})
		aprons.append({"owner": entry, "polygon": details.get("apron", PackedVector2Array())})
	for obstacle in obstacles:
		var obstacle_polygon: PackedVector2Array = (obstacle["world"] as Dictionary).get(
			"footprint", PackedVector2Array()
		)
		var obstacle_id := StringName(obstacle.get("item_id", &""))
		for apron_row in aprons:
			var apron_polygon: PackedVector2Array = apron_row["polygon"]
			if SiteGeom.overlap_area(obstacle_polygon, apron_polygon) > OBSTACLE_OVERLAP_M2:
				var owner: Dictionary = apron_row["owner"]
				_add(issues, CODE_APRON_OBSTRUCTED, SEVERITY_BLOCKING,
					"%s blocks the turning apron of %s." % [
						_display(obstacle), _display(owner),
					], obstacle_id)
		# An accessible access aisle is the one marked strip a wheelchair user
		# needs beside the stall: nothing may stand in it, Parking paint excepted.
		for parking in hard_pads:
			if StringName(parking.get("kind", &"")) != &"parking":
				continue
			var parking_details: Dictionary = (parking["world"] as Dictionary).get("details", {})
			var access_rows: Array = parking_details.get("access_aisles", [])
			for raw_access in access_rows:
				if not (raw_access is Dictionary):
					continue
				var access_polygon := SiteGeom.as_points((raw_access as Dictionary).get("polygon", []))
				if access_polygon.size() < 3:
					continue
				if SiteGeom.overlap_area(obstacle_polygon, access_polygon) > OBSTACLE_OVERLAP_M2:
					_add(issues, CODE_ACCESS_AISLE_OBSTRUCTED, SEVERITY_BLOCKING,
						"%s blocks the accessible aisle of %s." % [
							_display(obstacle), _display(parking),
						], obstacle_id)
		for path_entry in paths:
			var details: Dictionary = (path_entry["world"] as Dictionary).get("details", {})
			var path: Dictionary = details.get("path", {})
			var ribbon := SiteGeom.as_points(path.get("ribbon", []))
			if ribbon.size() < 3:
				continue
			if SiteGeom.overlap_area(obstacle_polygon, ribbon) > OBSTACLE_OVERLAP_M2 * 6.0:
				_add(issues, CODE_PATH_OBSTRUCTED, SEVERITY_BLOCKING,
					"%s blocks the path of %s." % [
						_display(obstacle), _display(path_entry),
					], obstacle_id)


static func _check_overlaps(hard_pads: Array[Dictionary], issues: Array[Dictionary]) -> void:
	for left in hard_pads.size():
		for right in range(left + 1, hard_pads.size()):
			var a: Dictionary = hard_pads[left]
			var b: Dictionary = hard_pads[right]
			if not _pads_overlap(a, b):
				continue
			_add(issues, CODE_SITE_OVERLAP, SEVERITY_BLOCKING,
				"%s overlaps %s." % [_display(a), _display(b)],
				StringName(a.get("item_id", &"")))


## A garage or loading apron belongs to its owner's conflict area: the body
## footprint alone misses a parking stamp parked on the turning apron.
static func _pads_overlap(a: Dictionary, b: Dictionary) -> bool:
	var a_polygons := _overlap_polygons(a)
	var b_polygons := _overlap_polygons(b)
	for a_polygon in a_polygons:
		for b_polygon in b_polygons:
			if SiteGeom.overlap_area(a_polygon, b_polygon) > HARD_PAD_OVERLAP_M2:
				return true
	return false


static func _overlap_polygons(entry: Dictionary) -> Array[PackedVector2Array]:
	var polygons: Array[PackedVector2Array] = []
	var world: Dictionary = entry["world"]
	var details: Dictionary = world.get("details", {})
	# An item that publishes its real occupied loops is judged by those, never by
	# a bounding rectangle: an angled parking row leaves its corners empty.
	var occupied: Variant = details.get("occupied", [])
	if occupied is Array and not (occupied as Array).is_empty():
		for raw in occupied as Array:
			var loop := SiteGeom.as_points(raw)
			if loop.size() >= 3:
				polygons.append(loop)
		return polygons
	var footprint := SiteGeom.as_points(world.get("footprint", []))
	if footprint.size() >= 3:
		polygons.append(footprint)
	var kind := StringName(entry.get("kind", &""))
	if kind == &"garage" or kind == &"loading":
		var apron := SiteGeom.as_points(details.get("apron", []))
		if apron.size() >= 3:
			polygons.append(apron)
	return polygons


static func _check_connections(
	garages: Array[Dictionary],
	paths: Array[Dictionary],
	issues: Array[Dictionary]
) -> void:
	if garages.is_empty() or paths.is_empty():
		return
	for garage in garages:
		var details: Dictionary = (garage["world"] as Dictionary).get("details", {})
		var apron := SiteGeom.as_points(details.get("apron", []))
		if apron.size() < 3:
			continue
		var connected := false
		for path_entry in paths:
			var path_world: Dictionary = path_entry["world"]
			var path_details: Dictionary = path_world.get("details", {})
			var path: Dictionary = path_details.get("path", {})
			var points := SiteGeom.as_points(path.get("points", []))
			if points.size() < 2:
				continue
			if SiteGeom.distance_to_polygon(points[0], apron) <= GARAGE_CONNECTION_TOLERANCE_M:
				connected = true
				break
			if SiteGeom.distance_to_polygon(points[points.size() - 1], apron) <= GARAGE_CONNECTION_TOLERANCE_M:
				connected = true
				break
		if not connected:
			_add(issues, CODE_DRIVEWAY_DISCONNECTED, SEVERITY_BLOCKING,
				"The driveway does not reach this garage apron.",
				StringName(garage.get("item_id", &"")))


# --- curb, lot ---------------------------------------------------------------


static func _check_curb(paths: Array[Dictionary], curb: Dictionary, issues: Array[Dictionary]) -> void:
	var connecting := 0
	for path_entry in paths:
		var details: Dictionary = (path_entry["world"] as Dictionary).get("details", {})
		if bool(details.get("curb_connection", false)):
			connecting += 1
	if connecting == 0:
		return
	if not bool(curb.get("supplied", false)):
		_add(issues, CODE_STREET_UNAVAILABLE, SEVERITY_ADVISORY,
			"No street snapshot was supplied, so the curb connection is unchecked.", &"")
		return
	var candidate: Dictionary = curb.get("candidate", {})
	if not bool(candidate.get("ok", false)):
		_add(issues, CODE_CURB_UNREACHABLE, SEVERITY_BLOCKING,
			str(candidate.get("reason", "The driveway cannot reach a curb.")), &"")
		return
	var apron: Dictionary = curb.get("apron", {})
	if not bool(apron.get("ok", false)):
		_add(issues, CODE_CURB_UNREACHABLE, SEVERITY_BLOCKING,
			str(apron.get("reason", "The curb apron is not usable.")), &"")
		return
	if bool(apron.get("oblique", false)):
		_add(issues, CODE_CURB_APPROACH_OBLIQUE, SEVERITY_ADVISORY,
			"The driveway meets the curb at %.0f°; a right-angle apron is easier to build." % float(
				apron.get("angle_deg", 0.0)
			), &"")


static func _check_lot(
	items: Array[Dictionary],
	context: Dictionary,
	issues: Array[Dictionary]
) -> void:
	var lot := Rect2()
	var lot_value: Variant = context.get("lot", null)
	if lot_value is Rect2:
		lot = (lot_value as Rect2).abs()
	var lot_polygon := SiteGeom.as_points(context.get("lot_polygon", []))
	if lot.size.x <= 0.0 or lot.size.y <= 0.0:
		lot = Rect2()
	if lot == Rect2() and lot_polygon.size() < 3:
		return
	for entry in items:
		var kind := StringName(entry.get("kind", &""))
		# The driveway and the curb apron may cross the frontage to reach the curb;
		# BuildingLotPolicy already judges that apron escape.
		if kind in [&"driveway", &"drive_through", &"curb_transition"]:
			continue
		var outside := false
		var pads: Array = (entry["world"] as Dictionary).get("pads", [])
		for raw_pad in pads:
			var pad: PackedVector2Array = raw_pad
			for point in pad:
				if not _in_lot(point, lot, lot_polygon):
					outside = true
					break
			if outside:
				break
		if outside:
			_add(issues, CODE_OUTSIDE_LOT, SEVERITY_BLOCKING,
				"%s sits outside the lot." % _display(entry),
				StringName(entry.get("item_id", &"")))


static func _in_lot(point: Vector2, lot: Rect2, lot_polygon: PackedVector2Array) -> bool:
	if lot != Rect2():
		var grown := lot.grow(LOT_TOLERANCE_M)
		if point.x < grown.position.x or point.y < grown.position.y:
			return false
		if point.x > grown.position.x + grown.size.x or point.y > grown.position.y + grown.size.y:
			return false
		return true
	if lot_polygon.size() < 3:
		return true
	if Geom2D.point_in_polygon(point, lot_polygon):
		return true
	return SiteGeom.distance_to_polygon(point, lot_polygon) <= LOT_TOLERANCE_M


# --- helpers -----------------------------------------------------------------


static func _display(entry: Dictionary) -> String:
	var kind := StringName(entry.get("kind", &""))
	return str(SiteCatalog.LABELS.get(kind, "Site item"))


static func _add(
	issues: Array[Dictionary],
	code: StringName,
	severity: StringName,
	reason: String,
	target_id: StringName
) -> void:
	issues.append({
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_id": target_id,
	})
