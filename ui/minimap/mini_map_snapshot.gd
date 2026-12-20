class_name MiniMapSnapshot
extends RefCounted
## World-space data for one minimap frame (P1.5 item 3, skill 07 §7; UX2.4).
##
## Everything here is in metres, not pixels: the view maps it with its own
## rectangle, so the snapshot is testable without a Control or a draw pass.
## Null services produce an empty snapshot — never an error.
##
## UX2.4 adds the district content a useful map needs: communities, buildings
## and a road width class per chord. Lot colours come from the active palette
## (`GameSettings.palette_colors`), so a colour-blind palette reaches the map.

const CONTOUR_INTERVAL := 5.0
const CONTOUR_STEP := 10.0
## Zone keys the PLAN §3.3 palette table has colours for.
const PALETTE_ZONE_KEYS: Array[StringName] = [&"residential", &"commercial", &"civic", &"park"]
## Road width classes, narrow to wide: 0 = path/alley, 1 = lane/street, 2 = avenue/boulevard.
const ROAD_WIDTH_CLASSES := 3
const ROAD_CLASS_THRESHOLDS: Array[float] = [6.0, 12.0]

var bounds := Rect2()
## {"id": StringName, "polygon": PackedVector2Array, "color": Color, "zone": StringName}
var parcels: Array[Dictionary] = []
## {"a": Vector2, "b": Vector2, "width_class": int}
var roads: Array[Dictionary] = []
## {"id": StringName, "name": String, "polygon": PackedVector2Array}
var communities: Array[Dictionary] = []
## {"id": StringName, "center": Vector2, "polygon": PackedVector2Array}
var buildings: Array[Dictionary] = []
var contours := PackedVector2Array()  ## segment pairs, world space
var frustum := PackedVector2Array()  ## camera quad on Y = 0, world space
## The palette the lot colours were built with.
var palette: StringName = &"standard"
## Set by the view from SelectionService; the render model turns these into outlines.
var hovered_id := &""
var selected_id := &""


## Read the live district through the services/facades the HUD is allowed to use.
static func gather(
	bounds_rect: Rect2,
	cached_contours: PackedVector2Array = PackedVector2Array(),
	palette_id: StringName = &""
) -> MiniMapSnapshot:
	var extra := {
		"palette": palette_id if palette_id != &"" else active_palette(),
		"communities": _live_communities(),
		"buildings": _live_buildings(),
	}
	return build(bounds_rect, WorldRead.parcels(), WorldRead.road_segments(), cached_contours, extra)


## Explicit form, for tests and for a caller that already has the arrays.
## `extra` keys (all optional): "palette": StringName, "communities": Array,
## "buildings": Array.
static func build(
	bounds_rect: Rect2,
	parcel_list: Array,
	segments: Array,
	contour_segments: PackedVector2Array = PackedVector2Array(),
	extra: Dictionary = {}
) -> MiniMapSnapshot:
	var snapshot := MiniMapSnapshot.new()
	snapshot.bounds = bounds_rect
	var palette_id := _palette_from(extra.get("palette", &""))
	snapshot.palette = palette_id
	for parcel in parcel_list:
		var polygon := WorldRead.parcel_polygon(parcel)
		if polygon.size() < 3:
			continue
		var zone := WorldRead.parcel_zone(parcel)
		var color := palette_color_for(zone, palette_id)
		color.a = 0.7
		snapshot.parcels.append({
			"id": WorldRead.parcel_id(parcel),
			"polygon": polygon,
			"color": color,
			"zone": zone,
		})
	for segment in segments:
		var line := WorldRead.segment_polyline(segment)
		var width_class := road_width_class(segment)
		for i in range(0, line.size() - 1):
			snapshot.roads.append({
				"a": line[i],
				"b": line[i + 1],
				"width_class": width_class,
			})
	var community_rows: Variant = extra.get("communities", [])
	if community_rows is Array:
		for raw in community_rows as Array:
			var entry := _community_entry(raw)
			if not entry.is_empty():
				snapshot.communities.append(entry)
	var building_rows: Variant = extra.get("buildings", [])
	if building_rows is Array:
		for raw in building_rows as Array:
			var entry := _building_entry(raw)
			if not entry.is_empty():
				snapshot.buildings.append(entry)
	snapshot.contours = contour_segments
	return snapshot


func is_empty() -> bool:
	return (
		parcels.is_empty()
		and roads.is_empty()
		and communities.is_empty()
		and buildings.is_empty()
		and contours.is_empty()
		and frustum.is_empty()
	)


func get_parcel_count() -> int:
	return parcels.size()


func get_road_count() -> int:
	return roads.size()


func get_community_count() -> int:
	return communities.size()


func get_building_count() -> int:
	return buildings.size()


func get_contour_segment_count() -> int:
	return contours.size() / 2


## The snapshot entry for a parcel id, or {} when that lot is not on the map.
func parcel_entry(parcel_id: StringName) -> Dictionary:
	if parcel_id == &"":
		return {}
	for entry in parcels:
		if StringName(entry.get("id", &"")) == parcel_id:
			return entry
	return {}


func get_parcel_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in parcels:
		var parcel_id := StringName(entry.get("id", &""))
		if parcel_id != &"":
			out.append(parcel_id)
	return out


# --- palette ------------------------------------------------------------------

## The palette currently selected in the live settings, or the default when no
## GameSettings instance exists (tests, headless runs).
static func active_palette() -> StringName:
	var settings: Variant = GameSettings.current
	if settings != null and is_instance_valid(settings as Object):
		var obj := settings as Object
		if obj.has_method("get_value"):
			var value: Variant = obj.call("get_value", &"access/palette")
			if value is StringName and StringName(value) != &"":
				return value as StringName
			if value is String and not String(value).is_empty():
				return StringName(value)
	return GameSettings.DEFAULT_PALETTE


static func _palette_from(value: Variant) -> StringName:
	if value is StringName and StringName(value) != &"":
		return value as StringName
	if value is String and not String(value).is_empty():
		return StringName(value)
	return active_palette()


## The lot colour for a zone under a palette (PLAN §3.3). Zones the palette does
## not list (industrial, mixed, utility) keep the standard zone colour.
static func palette_color_for(zone: StringName, palette_id: StringName = &"") -> Color:
	var active := _palette_from(palette_id)
	var colors := GameSettings.palette_colors(active)
	var key := String(zone).to_lower()
	for palette_key in PALETTE_ZONE_KEYS:
		if key.contains(String(palette_key)):
			var value: Variant = colors.get(palette_key)
			if value is Color:
				return value as Color
	if key.contains("green"):
		var park: Variant = colors.get(&"park")
		if park is Color:
			return park as Color
	return WorldRead.zone_color(zone)


# --- road width ---------------------------------------------------------------

static func road_width_class(segment: Variant) -> int:
	if segment is Dictionary:
		var row := segment as Dictionary
		if row.has("width_class"):
			return clampi(int(row["width_class"]), 0, ROAD_WIDTH_CLASSES - 1)
	return class_for_width(_road_width(segment))


static func class_for_width(width: float) -> int:
	if width <= 0.0:
		return 1
	if width <= ROAD_CLASS_THRESHOLDS[0]:
		return 0
	if width <= ROAD_CLASS_THRESHOLDS[1]:
		return 1
	return 2


static func _road_width(segment: Variant) -> float:
	if segment == null:
		return 0.0
	if segment is Dictionary:
		var row := segment as Dictionary
		for key in ["width_m", "width", "total_width"]:
			var value: Variant = row.get(key)
			if value is float or value is int:
				return float(value)
		var profile_value: Variant = row.get("profile")
		if profile_value is Object and is_instance_valid(profile_value as Object):
			return _profile_width(profile_value)
		return 0.0
	var direct: Variant = WorldRead.read_member(segment, ["get_total_width"])
	if direct is float or direct is int:
		return float(direct)
	var profile: Variant = WorldRead.read_member(segment, ["profile", "get_profile"])
	if profile is Object and is_instance_valid(profile as Object):
		return _profile_width(profile)
	return 0.0


static func _profile_width(profile: Variant) -> float:
	if profile == null or not (profile is Object) or not is_instance_valid(profile as Object):
		return 0.0
	var obj := profile as Object
	var width: Variant = WorldRead.read_member(obj, ["get_total_width"])
	if width is float or width is int:
		return float(width)
	var stored: Variant = WorldRead.read_property(obj, ["total_width", "width", "width_m"])
	if stored is float or stored is int:
		return float(stored)
	return 0.0


# --- live service readers -----------------------------------------------------

static func _live_communities() -> Array:
	var manager: Object = ServiceLocator.get_service(&"parcels")
	if manager == null or not manager.has_method("get_communities"):
		return []
	var value: Variant = manager.call("get_communities")
	if value is Array:
		return value as Array
	return []


static func _live_buildings() -> Array:
	var registry: Object = WorldRead.buildings()
	if registry == null:
		return []
	var value: Variant = WorldRead.read_member(
		registry, ["get_all", "get_instances", "get_buildings", "instances"]
	)
	if value is Array:
		return value as Array
	if value is Dictionary:
		return (value as Dictionary).values()
	return []


static func _community_entry(raw: Variant) -> Dictionary:
	if raw == null:
		return {}
	var id := &""
	var community_name := ""
	var polygon_value: Variant = null
	if raw is Dictionary:
		var row := raw as Dictionary
		id = StringName(str(row.get("id", &"")))
		community_name = str(row.get("name", ""))
		if row.has("polygon"):
			polygon_value = row["polygon"]
		else:
			polygon_value = row.get("outline")
	elif raw is Object and is_instance_valid(raw as Object):
		var obj := raw as Object
		id = StringName(str(WorldRead.read_member(obj, ["id", "get_id"])))
		var name_value: Variant = WorldRead.read_member(obj, ["name", "get_name"])
		if name_value != null:
			community_name = str(name_value)
		polygon_value = WorldRead.read_member(
			obj, ["polygon", "get_polygon", "get_outline", "get_points"]
		)
	var polygon := WorldRead.to_polyline(polygon_value)
	if polygon.size() < 3:
		return {}
	return {"id": id, "name": community_name, "polygon": polygon}


static func _building_entry(raw: Variant) -> Dictionary:
	if raw == null:
		return {}
	var id := &""
	var center := Vector2.INF
	var polygon := PackedVector2Array()
	if raw is Dictionary:
		var row := raw as Dictionary
		id = StringName(str(row.get("id", &"")))
		polygon = WorldRead.to_polyline(row.get("polygon", row.get("footprint", PackedVector2Array())))
		center = WorldRead.to_point(row.get("center", row.get("position", Vector2.INF)))
		if center == Vector2.INF:
			var xform: Variant = row.get("transform")
			if xform is Transform3D:
				center = Vector2((xform as Transform3D).origin.x, (xform as Transform3D).origin.z)
	elif raw is Object and is_instance_valid(raw as Object):
		var obj := raw as Object
		id = StringName(str(WorldRead.read_member(obj, ["id", "get_id"])))
		var xform_value: Variant = WorldRead.read_property(obj, ["transform", "global_transform"])
		if xform_value is Transform3D:
			var xform := xform_value as Transform3D
			center = Vector2(xform.origin.x, xform.origin.z)
		var footprint: Variant = WorldRead.read_member(
			obj, ["get_footprint_world", "get_local_footprint", "footprint", "polygon", "get_polygon"]
		)
		polygon = WorldRead.to_polyline(footprint)
	if center == Vector2.INF:
		if polygon.size() >= 3:
			center = _centroid(polygon)
		elif raw is Object and is_instance_valid(raw as Object):
			var box: Variant = WorldRead.read_member(raw as Object, ["get_aabb"])
			if box is Rect2:
				center = (box as Rect2).get_center()
	if center == Vector2.INF:
		return {}
	return {"id": id, "center": center, "polygon": polygon}


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	if polygon.is_empty():
		return Vector2.ZERO
	return sum / float(polygon.size())


# --- terrain contours -------------------------------------------------------

## 5 m contours from TerrainService's 10 m height grid, cached by the caller on
## TerrainService.get_revision(). A flat district returns no levels, so nothing is
## drawn and nothing is logged.
static func contours_from_terrain(
	bounds_rect: Rect2, step: float = CONTOUR_STEP, interval: float = CONTOUR_INTERVAL
) -> PackedVector2Array:
	if step <= 0.0 or interval <= 0.0:
		return PackedVector2Array()
	if not is_instance_valid(TerrainService) or not TerrainService.has_method("sample_height_grid"):
		return PackedVector2Array()
	var samples := TerrainService.sample_height_grid(bounds_rect, step)
	var columns := int(floor(maxf(bounds_rect.size.x, 0.0) / step)) + 1
	var rows := int(floor(maxf(bounds_rect.size.y, 0.0) / step)) + 1
	if samples.size() < columns * rows:
		return PackedVector2Array()
	return contours_from_grid(samples, columns, rows, bounds_rect, step, interval)


## Marching squares over a row-major grid, emitting segment pairs in world space.
## Cells with four crossings (a saddle) pair their edge hits in edge order; the
## minimap is 76 px wide and the ambiguity is below one pixel.
static func contours_from_grid(
	samples: PackedFloat32Array,
	columns: int,
	rows: int,
	bounds_rect: Rect2,
	step: float,
	interval: float
) -> PackedVector2Array:
	var out := PackedVector2Array()
	if columns < 2 or rows < 2 or samples.size() < columns * rows:
		return out
	var minimum := INF
	var maximum := -INF
	for i in columns * rows:
		minimum = minf(minimum, samples[i])
		maximum = maxf(maximum, samples[i])
	if maximum - minimum < 0.001:
		return out

	var levels: Array[float] = []
	var level := ceilf(minimum / interval) * interval
	while level < maximum - 0.0001:
		if level > minimum + 0.0001:
			levels.append(level)
		level += interval

	for height in levels:
		for row in rows - 1:
			for column in columns - 1:
				var index := row * columns + column
				var h00 := samples[index]
				var h10 := samples[index + 1]
				var h01 := samples[index + columns]
				var h11 := samples[index + columns + 1]
				var p00 := bounds_rect.position + Vector2(column * step, row * step)
				var p10 := p00 + Vector2(step, 0.0)
				var p01 := p00 + Vector2(0.0, step)
				var p11 := p00 + Vector2(step, step)

				var hits: Array[Vector2] = []
				var hit := _edge_crossing(h00, h10, p00, p10, height)
				if hit != Vector2.INF:
					hits.append(hit)
				hit = _edge_crossing(h10, h11, p10, p11, height)
				if hit != Vector2.INF:
					hits.append(hit)
				hit = _edge_crossing(h11, h01, p11, p01, height)
				if hit != Vector2.INF:
					hits.append(hit)
				hit = _edge_crossing(h01, h00, p01, p00, height)
				if hit != Vector2.INF:
					hits.append(hit)

				if hits.size() == 2:
					out.append(hits[0])
					out.append(hits[1])
				elif hits.size() == 4:
					out.append(hits[0])
					out.append(hits[1])
					out.append(hits[2])
					out.append(hits[3])
	return out


static func _edge_crossing(
	h_a: float, h_b: float, p_a: Vector2, p_b: Vector2, level: float
) -> Vector2:
	var above_a := h_a > level
	var above_b := h_b > level
	if above_a == above_b:
		return Vector2.INF
	var t := (level - h_a) / (h_b - h_a)
	return p_a.lerp(p_b, clampf(t, 0.0, 1.0))
