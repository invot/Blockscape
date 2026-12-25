class_name SiteLayout
extends RefCounted
## Plan geometry for one Site item (BC3.4).
##
## Every function is pure: it reads a normalised item value and a transform and
## returns new polygons, line strips, markers and quantities. The same item is
## built twice per preview, once with the item transform (local preview) and once
## with the plan transform composed on top (world preview), so a rotated proposal
## keeps an identical local preview and a correctly transformed footprint.

const GARAGE_WALL_M := 0.25
const GARAGE_HEIGHT_M := 3.1
const SERVICE_BAY_WIDTH_M := 3.0
const SERVICE_DOOR_WIDTH_M := 2.4
const SERVICE_DOOR_HEIGHT_M := 2.2
const ACCESS_AISLE_M := 1.5
const DOCK_PLATFORM_DEPTH_M := 1.5
const DOCK_FACE_HEIGHT_M := 1.2
const POST_RADIUS_M := 0.1
const LIGHT_RADIUS_M := 0.15
const TURN_TEMPLATE_SEGMENTS := 24
const MIN_TURN_RADIUS_DRIVEWAY_M := 5.0


static func empty_geometry() -> Dictionary:
	var pads: Array[PackedVector2Array] = []
	var lines: Array[PackedVector2Array] = []
	var markers: Array[Dictionary] = []
	return {
		"kind": &"",
		"footprint": PackedVector2Array(),
		"pads": pads,
		"lines": lines,
		"markers": markers,
		"details": {},
		"quantities": {},
	}


static func build(item: Dictionary, value: Dictionary, _context: Dictionary = {}) -> Dictionary:
	var kind := StringName(item.get("kind", &""))
	var result := {}
	match kind:
		&"garage":
			result = _garage(item, value)
		&"driveway", &"drive_through":
			result = _path(item, value)
		&"parking":
			result = _parking(item, value)
		&"loading":
			result = _loading(item, value)
		&"accessibility":
			result = _accessibility(item, value)
		&"sign":
			result = _sign(item, value)
		&"bollard":
			result = _bollard(item, value)
		&"wheel_stop":
			result = _wheel_stop(item, value)
		&"light":
			result = _light(item, value)
		&"curb_transition":
			result = _curb_transition(item, value)
		_:
			return empty_geometry()
	if result.is_empty():
		return empty_geometry()
	result["kind"] = kind
	return result


# --- garage ------------------------------------------------------------------


static func _garage(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var bays := clampi(int(controls.get("bays", 2)), 1, 4)
	var service := bool(controls.get("service_bay", false))
	var bay_width := float(controls.get("bay_width_m", 3.2))
	var bay_depth := float(controls.get("bay_depth_m", 6.2))
	var service_width := SERVICE_BAY_WIDTH_M if service else 0.0
	var inner_width := float(bays) * bay_width + service_width
	var total_width := inner_width + GARAGE_WALL_M * 2.0
	var depth := bay_depth + GARAGE_WALL_M * 2.0
	var half_width := total_width * 0.5
	var half_depth := depth * 0.5
	var apron_depth := float(controls.get("apron_depth_m", 7.5))
	var turning_radius := float(controls.get("turning_radius_m", 6.0))
	var door_width := maxf(float(controls.get("door_width_m", 2.8)), 1.0)
	var door_height := maxf(float(controls.get("door_height_m", 2.4)), 1.0)
	var mount := str(controls.get("mount", "attached"))
	var side_load := bool(controls.get("side_load", false))
	# A side-load garage turns the frame 90°: the door face, apron and turning
	# template move to the long side; the body keeps its width and depth.
	var frame_rotation := -PI * 0.5 if side_load else 0.0
	var frame := SiteGeom.compose(value, SiteGeom.xform(frame_rotation, Vector2.ZERO))

	var footprint := SiteGeom.rect_xf(Rect2(-half_width, -half_depth, total_width, depth), frame)
	var apron := SiteGeom.rect_xf(Rect2(-half_width, half_depth, total_width, apron_depth), frame)
	var bays_out: Array = []
	var doors: Array = []
	var cursor := -inner_width * 0.5
	for index in bays:
		var clear_width := maxf(minf(door_width, bay_width - 0.3), 1.0)
		var center := Vector2(cursor + bay_width * 0.5, half_depth)
		var door := _garage_door(index, center, clear_width, door_height, false, frame)
		bays_out.append({
			"index": index,
			"rect": SiteGeom.rect_xf(Rect2(cursor, -bay_depth * 0.5, bay_width, bay_depth), frame),
			"door": door,
			"service": false,
		})
		doors.append(door)
		cursor += bay_width
	if service:
		var service_center := Vector2(cursor + service_width * 0.5, half_depth)
		var service_door := _garage_door(
			bays,
			service_center,
			minf(SERVICE_DOOR_WIDTH_M, service_width - 0.3),
			SERVICE_DOOR_HEIGHT_M,
			true,
			frame
		)
		bays_out.append({
			"index": bays,
			"rect": SiteGeom.rect_xf(Rect2(cursor, -bay_depth * 0.5, service_width, bay_depth), frame),
			"door": service_door,
			"service": true,
		})
		doors.append(service_door)

	var turn_center_local := Vector2(0.0, half_depth + apron_depth * 0.5)
	var template_radius := minf(turning_radius, apron_depth * 0.5)
	var turn_template := {
		"center": _point(frame, turn_center_local),
		"radius_m": template_radius,
		"polygon": SiteGeom.circle_xf(turn_center_local, template_radius, frame, TURN_TEMPLATE_SEGMENTS),
	}
	var attachment := {}
	if mount == "attached":
		attachment = {
			"edge": PackedVector2Array([
				_point(frame, Vector2(-half_width, -half_depth)),
				_point(frame, Vector2(half_width, -half_depth)),
			]),
			"mount": mount,
		}

	var pads: Array[PackedVector2Array] = [footprint, apron]
	var lines: Array[PackedVector2Array] = []
	var markers: Array[Dictionary] = []
	lines.append(PackedVector2Array([
		_point(frame, Vector2(-half_width, -half_depth)),
		_point(frame, Vector2(half_width, -half_depth)),
		_point(frame, Vector2(half_width, half_depth)),
		_point(frame, Vector2(-half_width, half_depth)),
		_point(frame, Vector2(-half_width, -half_depth)),
	]))
	var details := {
		"apron": apron,
		"bays": bays_out,
		"doors": doors,
		"turn_template": turn_template,
		"attachment": attachment,
		"mount": mount,
		"side_load": side_load,
		"door_face": &"side" if side_load else &"front",
		"frame_rotation": frame_rotation,
		"apron_depth_m": apron_depth,
		"turning_radius_m": turning_radius,
		"door_height_m": door_height,
		"material": str(controls.get("material", "concrete")),
		"dimensions": {
			"width_m": total_width,
			"depth_m": depth,
			"inner_width_m": inner_width,
			"bay_width_m": bay_width,
			"bay_depth_m": bay_depth,
			"apron_m2": total_width * apron_depth,
		},
	}
	var quantities := {
		"shell_m2": total_width * depth,
		"apron_m2": total_width * apron_depth,
		"paving_total_m2": total_width * apron_depth,
		"doors": bays,
		"service_doors": 1 if service else 0,
		"bays": bays,
		"footprint_m2": total_width * depth + total_width * apron_depth,
	}
	return {
		"footprint": footprint,
		"pads": pads,
		"lines": lines,
		"markers": markers,
		"details": details,
		"quantities": quantities,
	}


static func _garage_door(
	index: int,
	center: Vector2,
	width: float,
	height: float,
	service: bool,
	value: Dictionary
) -> Dictionary:
	return {
		"index": index,
		"kind": &"service" if service else &"vehicle",
		"center": _point(value, center),
		"width_m": width,
		"height_m": height,
		"opening": SiteGeom.rect_xf(
			Rect2(center.x - width * 0.5, center.y - 0.05, width, 0.1),
			value
		),
	}


# --- driveway and drive-through ---------------------------------------------


static func _path(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var kind := StringName(item.get("kind", &"driveway"))
	var points := SiteGeom.transform_points(SiteGeom.as_points(item.get("points", PackedVector2Array())), value)
	var width := maxf(float(controls.get("width_m", 4.0)), 0.5)
	var required := MIN_TURN_RADIUS_DRIVEWAY_M
	if kind == &"drive_through":
		required = maxf(float(controls.get("min_turn_radius_m", 6.0)), 1.0)
	var ribbon := SiteSpline.ribbon(points, width)
	var turns := SiteSpline.turns(points, required)
	var path_length := float(ribbon["length_m"])
	var pads: Array[PackedVector2Array] = []
	var footprint := PackedVector2Array()
	if ribbon["ok"]:
		footprint = ribbon["polygon"]
		pads.append(footprint)
	var lines: Array[PackedVector2Array] = []
	if points.size() >= 2:
		lines.append(points)
	var markers: Array[Dictionary] = []
	var portal := {}
	if kind == &"drive_through" and points.size() >= 2:
		var portal_width := float(controls.get("portal_width_m", width))
		var portal_height := float(controls.get("portal_height_m", 3.2))
		var center := _sample_midpoint(points)
		var tangent := _direction_at_midpoint(points)
		var normal := Vector2(-tangent.y, tangent.x)
		var half := portal_width * 0.5
		var portal_polygon := Geom2D.to_ccw(PackedVector2Array([
			center - normal * half - tangent * 0.2,
			center + normal * half - tangent * 0.2,
			center + normal * half + tangent * 0.2,
			center - normal * half + tangent * 0.2,
		]))
		portal = {
			"center": center,
			"tangent": tangent,
			"width_m": portal_width,
			"height_m": portal_height,
			"polygon": portal_polygon,
		}
		markers.append({
			"kind": &"portal",
			"shape": &"portal",
			"position": Vector3(center.x, 0.0, center.y),
			"rotation": atan2(tangent.y, tangent.x),
			"width_m": portal_width,
			"height_m": portal_height,
		})
	var tight := 0
	for turn in turns:
		if not bool(turn["ok"]):
			tight += 1
	var quantities := {
		"paving_m2": path_length * width,
		"paving_total_m2": path_length * width,
		"length_m": path_length,
		"width_m": width,
		"turns": turns.size(),
		"tight_turns": tight,
	}
	return {
		"footprint": footprint,
		"pads": pads,
		"lines": lines,
		"markers": markers,
		"details": {
			"path": {
				"points": points,
				"centerline": ribbon["centerline"],
				"ribbon": ribbon["polygon"],
				"ribbon_ok": bool(ribbon["ok"]),
				"ribbon_reason": str(ribbon["reason"]),
				"length_m": path_length,
				"width_m": width,
			},
			"turns": turns,
			"min_turn_radius_m": required,
			"portal": portal,
			"curb_connection": bool(controls.get("curb_connection", kind == &"drive_through")),
			"material": str(controls.get("material", "concrete")),
		},
		"quantities": quantities,
	}


static func _sample_midpoint(points: PackedVector2Array) -> Vector2:
	var samples := SiteSpline.sample(points, SiteSpline.SAMPLE_SPACING)
	if samples.is_empty():
		return points[0] if not points.is_empty() else Vector2.ZERO
	return samples[int(samples.size() / 2.0)]


static func _direction_at_midpoint(points: PackedVector2Array) -> Vector2:
	var samples := SiteSpline.sample(points, SiteSpline.SAMPLE_SPACING)
	if samples.size() < 2:
		return SiteSpline.end_tangent(points, true)
	var middle := int(samples.size() / 2.0)
	var direction := samples[mini(middle + 1, samples.size() - 1)] - samples[maxi(middle - 1, 0)]
	if direction.length_squared() <= 0.0000000001:
		return SiteSpline.end_tangent(points, true)
	return direction.normalized()


# --- parking -----------------------------------------------------------------


static func _parking(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var angle_deg := int(str(controls.get("angle", "90")))
	if not [45, 60, 90].has(angle_deg):
		angle_deg = 90
	var alpha := deg_to_rad(float(angle_deg))
	var stalls := clampi(int(controls.get("stalls", 6)), 1, 40)
	var accessible := clampi(int(controls.get("accessible", 0)), 0, stalls)
	var stall_width := maxf(float(controls.get("stall_width_m", 2.7)), 1.5)
	var stall_depth := maxf(float(controls.get("stall_depth_m", 5.4)), 2.0)
	var aisle := maxf(float(controls.get("aisle_m", 6.0)), 1.0)
	var advance := stall_width / maxf(sin(alpha), 0.2)
	var access_advance := ACCESS_AISLE_M / maxf(sin(alpha), 0.2)
	var electric := clampi(int(controls.get("ev", 0)), 0, stalls)
	var hand := -1.0 if str(controls.get("hand", "left")) == "right" else 1.0
	var depth_direction := Vector2(hand * cos(alpha), sin(alpha)) * stall_depth
	var total_width := 0.0
	for index in stalls:
		total_width += advance
		if index < accessible:
			total_width += access_advance

	var cursor := -total_width * 0.5
	var stall_rows: Array = []
	var access_aisles: Array = []
	var pads: Array[PackedVector2Array] = []
	var lines: Array[PackedVector2Array] = []
	var division_lines: Array[PackedVector2Array] = []
	for index in stalls:
		var front_a := Vector2(cursor, 0.0)
		var front_b := Vector2(cursor + advance, 0.0)
		var back_a := front_a + depth_direction
		var back_b := front_b + depth_direction
		var polygon := SiteGeom.transform_polygon(
			PackedVector2Array([front_a, front_b, back_b, back_a]),
			value
		)
		pads.append(polygon)
		var is_accessible := index < accessible
		var stall_row := {
			"index": index,
			"accessible": is_accessible,
			"ev": index >= stalls - electric,
			"polygon": polygon,
			"front": PackedVector2Array([_point(value, front_a), _point(value, front_b)]),
			"centre": _point(value, (front_a + back_a + back_b + front_b) * 0.25),
			"front_length_m": advance,
			"depth_m": stall_depth,
		}
		stall_rows.append(stall_row)
		division_lines.append(PackedVector2Array([_point(value, front_a), _point(value, back_a)]))
		if is_accessible:
			var access_a := front_b
			var access_b := front_b + Vector2(access_advance, 0.0)
			var access_polygon := SiteGeom.transform_polygon(PackedVector2Array([
				access_a,
				access_b,
				access_b + depth_direction,
				access_a + depth_direction,
			]), value)
			access_aisles.append({
				"index": index,
				"polygon": access_polygon,
				"width_m": ACCESS_AISLE_M,
			})
			pads.append(access_polygon)
			division_lines.append(PackedVector2Array([_point(value, access_b), _point(value, access_b + depth_direction)]))
		cursor += advance
		if is_accessible:
			cursor += access_advance

	var last_back := Vector2(cursor, 0.0) + depth_direction
	division_lines.append(PackedVector2Array([_point(value, Vector2(cursor, 0.0)), _point(value, last_back)]))
	lines.append_array(division_lines)
	lines.append(PackedVector2Array([
		_point(value, Vector2(-total_width * 0.5, 0.0)),
		_point(value, Vector2(total_width * 0.5, 0.0)),
	]))

	var aisle_polygon := SiteGeom.rect_xf(
		Rect2(-total_width * 0.5, -aisle, total_width, aisle),
		value
	)
	pads.append(aisle_polygon)
	# The occupied area is the pavement the row really covers: every stall, each
	# accessible access aisle and the drive aisle. A rectangular bounding proxy
	# overstates an angled row at its corners, so the footprint is the union of
	# those polygons and the exact loops are published for overlap tests.
	var occupied: Array[PackedVector2Array] = []
	for pad in pads:
		occupied.append(pad)
	var footprint := PackedVector2Array()
	for loop in SiteGeom.union(occupied):
		if footprint.is_empty() or SiteGeom.area(loop) > SiteGeom.area(footprint):
			footprint = loop
	if footprint.is_empty():
		var all_points := PackedVector2Array()
		for pad in pads:
			all_points.append_array(pad)
		footprint = SiteGeom.rect_polygon(SiteGeom.bounds(all_points))
	var quantities := {
		"parking_m2": float(stalls) * stall_width * stall_depth,
		"access_m2": float(accessible) * ACCESS_AISLE_M * stall_depth,
		"aisle_m2": total_width * aisle,
		"paving_total_m2": float(stalls) * stall_width * stall_depth
			+ float(accessible) * ACCESS_AISLE_M * stall_depth + total_width * aisle,
		"stalls": stalls,
		"accessible": accessible,
		"angle_deg": angle_deg,
	}
	return {
		"footprint": footprint,
		"pads": pads,
		"lines": lines,
		"markers": [],
		"details": {
			"stalls": stall_rows,
			"access_aisles": access_aisles,
			"occupied": occupied,
			"aisle": aisle_polygon,
			"aisle_m": aisle,
			"angle_deg": angle_deg,
			"row_width_m": total_width,
			"stall_width_m": stall_width,
			"stall_depth_m": stall_depth,
			"markings": lines,
			"material": str(controls.get("material", "concrete")),
		},
		"quantities": quantities,
	}


# --- loading -----------------------------------------------------------------


static func _loading(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var docks := clampi(int(controls.get("docks", 1)), 1, 4)
	var dock_width := maxf(float(controls.get("dock_width_m", 3.5)), 1.5)
	var apron_depth := maxf(float(controls.get("apron_depth_m", 18.0)), 1.0)
	var dock_height := maxf(float(controls.get("dock_height_m", 1.2)), 0.3)
	var apron_width := maxf(float(docks) * dock_width + 4.0, 12.0)
	var apron := SiteGeom.rect_xf(Rect2(-apron_width * 0.5, 0.0, apron_width, apron_depth), value)
	var platform := SiteGeom.rect_xf(
		Rect2(-apron_width * 0.5, -DOCK_PLATFORM_DEPTH_M, apron_width, DOCK_PLATFORM_DEPTH_M),
		value
	)
	var doors: Array = []
	var start := -float(docks) * dock_width * 0.5
	for index in docks:
		var center := Vector2(start + dock_width * (float(index) + 0.5), 0.0)
		doors.append({
			"index": index,
			"center": _point(value, center),
			"width_m": dock_width,
			"height_m": dock_height,
			"opening": SiteGeom.rect_xf(
				Rect2(center.x - dock_width * 0.5, -0.05, dock_width, 0.1),
				value
			),
		})
	var dock_face := PackedVector2Array([
		_point(value, Vector2(-apron_width * 0.5, 0.0)),
		_point(value, Vector2(apron_width * 0.5, 0.0)),
	])
	var pads: Array[PackedVector2Array] = [apron, platform]
	var apron_area := SiteGeom.area(apron)
	var platform_area := SiteGeom.area(platform)
	var quantities := {
		"apron_m2": apron_area,
		"platform_m2": platform_area,
		"paving_m2": apron_area + platform_area,
		"paving_total_m2": apron_area + platform_area,
		"docks": docks,
		"apron_depth_m": apron_depth,
	}
	return {
		"footprint": apron,
		"pads": pads,
		"lines": [dock_face],
		"markers": [],
		"details": {
			"apron": apron,
			"platform": platform,
			"dock_face": dock_face,
			"doors": doors,
			"apron_depth_m": apron_depth,
			"dock_height_m": dock_height,
			"material": str(controls.get("material", "concrete")),
			"dimensions": {"apron_width_m": apron_width, "apron_depth_m": apron_depth},
		},
		"quantities": quantities,
	}


# --- accessibility marking ---------------------------------------------------


static func _accessibility(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var marking_length := maxf(float(controls.get("length_m", 5.4)), 1.0)
	var marking_width := maxf(float(controls.get("width_m", 1.5)), 0.6)
	var stripes := clampi(int(controls.get("stripes", 6)), 0, 12)
	var marking := SiteGeom.rect_xf(
		Rect2(-marking_width * 0.5, 0.0, marking_width, marking_length),
		value
	)
	var lines: Array[PackedVector2Array] = []
	for index in stripes:
		var row := marking_length * float(index + 1) / float(stripes + 1)
		lines.append(PackedVector2Array([
			_point(value, Vector2(-marking_width * 0.5, row)),
			_point(value, Vector2(marking_width * 0.5, row)),
		]))
	var pads: Array[PackedVector2Array] = [marking]
	return {
		"footprint": marking,
		"pads": pads,
		"lines": lines,
		"markers": [],
		"details": {
			"stripes": lines,
			"width_m": marking_width,
			"length_m": marking_length,
			"material": str(controls.get("material", "trim")),
		},
		"quantities": {
			"marking_m2": marking_width * marking_length,
			"paving_total_m2": marking_width * marking_length,
			"stripes": stripes,
		},
	}


# --- fixtures ----------------------------------------------------------------


static func _sign(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var height := maxf(float(controls.get("height_m", 2.1)), 1.0)
	var width := maxf(float(controls.get("width_m", 0.6)), 0.2)
	var footprint := SiteGeom.circle_xf(Vector2.ZERO, POST_RADIUS_M, value, 8)
	var markers: Array[Dictionary] = [{
		"kind": &"sign",
		"shape": &"sign",
		"position": _vector3(value, Vector2.ZERO),
		"rotation": SiteGeom.rotation_of(value),
		"width_m": width,
		"height_m": height,
		"sign_kind": str(controls.get("sign_kind", "parking")),
	}]
	return {
		"footprint": footprint,
		"pads": [footprint],
		"lines": [],
		"markers": markers,
		"details": {
			"sign_kind": str(controls.get("sign_kind", "parking")),
			"height_m": height,
			"width_m": width,
			"material": str(controls.get("material", "trim")),
		},
		"quantities": {"signs": 1},
	}


static func _bollard(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var radius := maxf(float(controls.get("radius_m", 0.12)), 0.05)
	var height := maxf(float(controls.get("height_m", 0.9)), 0.2)
	var footprint := SiteGeom.circle_xf(Vector2.ZERO, radius, value, 8)
	var markers: Array[Dictionary] = [{
		"kind": &"bollard",
		"shape": &"cylinder",
		"position": _vector3(value, Vector2.ZERO),
		"rotation": SiteGeom.rotation_of(value),
		"radius_m": radius,
		"height_m": height,
	}]
	return {
		"footprint": footprint,
		"pads": [footprint],
		"lines": [],
		"markers": markers,
		"details": {"radius_m": radius, "height_m": height},
		"quantities": {"bollards": 1},
	}


static func _wheel_stop(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var stop_length := maxf(float(controls.get("length_m", 1.8)), 0.4)
	var stop_depth := maxf(float(controls.get("depth_m", 0.15)), 0.05)
	var footprint := SiteGeom.rect_xf(
		Rect2(-stop_length * 0.5, -stop_depth * 0.5, stop_length, stop_depth),
		value
	)
	var markers: Array[Dictionary] = [{
		"kind": &"wheel_stop",
		"shape": &"box",
		"position": _vector3(value, Vector2.ZERO),
		"rotation": SiteGeom.rotation_of(value),
		"size": Vector3(stop_length, 0.1, stop_depth),
	}]
	return {
		"footprint": footprint,
		"pads": [footprint],
		"lines": [],
		"markers": markers,
		"details": {"length_m": stop_length, "depth_m": stop_depth},
		"quantities": {"wheel_stops": 1},
	}


static func _light(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var height := maxf(float(controls.get("height_m", 6.0)), 1.0)
	var spread := maxf(float(controls.get("spread_m", 9.0)), 1.0)
	var footprint := SiteGeom.circle_xf(Vector2.ZERO, LIGHT_RADIUS_M, value, 8)
	var coverage := SiteGeom.circle_xf(Vector2.ZERO, spread, value, 24)
	var markers: Array[Dictionary] = [{
		"kind": &"light",
		"shape": &"cylinder",
		"position": _vector3(value, Vector2.ZERO),
		"rotation": SiteGeom.rotation_of(value),
		"radius_m": LIGHT_RADIUS_M,
		"height_m": height,
		"spread_m": spread,
	}]
	return {
		"footprint": footprint,
		"pads": [footprint],
		"lines": [],
		"markers": markers,
		"details": {"height_m": height, "spread_m": spread, "coverage": coverage},
		"quantities": {"lights": 1},
	}


static func _curb_transition(item: Dictionary, value: Dictionary) -> Dictionary:
	var controls: Dictionary = item["controls"]
	var width := maxf(float(controls.get("width_m", 4.0)), 1.0)
	var flare := maxf(float(controls.get("flare_m", 2.0)), 0.0)
	var footprint := SiteGeom.transform_polygon(PackedVector2Array([
		Vector2(-width * 0.5, 0.0),
		Vector2(width * 0.5, 0.0),
		Vector2(width * 0.5 + flare, flare),
		Vector2(-width * 0.5 - flare, flare),
	]), value)
	return {
		"footprint": footprint,
		"pads": [footprint],
		"lines": [PackedVector2Array([
			_point(value, Vector2(-width * 0.5, 0.0)),
			_point(value, Vector2(width * 0.5, 0.0)),
		])],
		"markers": [],
		"details": {
			"width_m": width,
			"flare_m": flare,
			"curb_edge": PackedVector2Array([
				_point(value, Vector2(-width * 0.5, 0.0)),
				_point(value, Vector2(width * 0.5, 0.0)),
			]),
			"material": str(controls.get("material", "concrete")),
		},
		"quantities": {
			"curb_cut_m": width,
			"curb_cuts": 1,
			"paving_m2": SiteGeom.area(footprint),
			"paving_total_m2": SiteGeom.area(footprint),
		},
	}


# --- transform helpers -------------------------------------------------------


static func _point(value: Dictionary, point: Vector2) -> Vector2:
	return point.rotated(SiteGeom.rotation_of(value)) + SiteGeom.translation_of(value)


static func _vector3(value: Dictionary, point: Vector2) -> Vector3:
	var transformed := _point(value, point)
	return Vector3(transformed.x, 0.0, transformed.y)
