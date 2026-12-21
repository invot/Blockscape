class_name OverlayLayers
extends RefCounted
## CP2.2 - the blueprint overlay's geometry (DESIGN.md §2.7, §7).
##
## One pure builder produces, for each of the seven layers, a small list of mesh-array
## dictionaries. `PlanOverlay` turns each list into ONE `ArrayMesh` per layer, so a plan with
## 600 lots is seven MeshInstance3D nodes, never one node per lot.
##
## The height function is passed in as a Callable, so this file never touches a service:
## the overlay supplies `TerrainService.get_height_at() + 0.08` on the main thread, and a test
## supplies a constant. When the Callable is `TerrainDrape.callable()`, fills and lines follow the
## rendered terrain mesh instead of spanning flat between lifted corners, so a bump inside a lot
## no longer swallows part of its plate. Every triangle-bearing surface is corrected with
## `Geom2D.upward_indices()`, so the blueprint is visible from above with back-face culling on.
##
## Visual language (DESIGN §2.7): translucent boundary and zone fills, outlines, hatched gaps,
## a darker alley ribbon, entry markers by mode, pin glyphs, a garage tick on each lot's access
## side, and issue rings whose shape says blocking (hexagon) or advisory (square).

const LAYER_ORDER: Array[StringName] = [
	&"boundary", &"streets", &"lots", &"lines", &"handles", &"issues", &"guides",
]

const BOUNDARY_FILL := Color(0.35, 0.62, 0.95, 0.13)
const BOUNDARY_LINE := Color(0.55, 0.80, 1.0, 0.95)
const ZONE_FILL_ALPHA := 0.10
const LOT_FILL := Color(0.55, 0.80, 0.95, 0.20)
const GAP_FILL := Color(0.95, 0.78, 0.35, 0.14)
const COMMONS_FILL := Color(0.62, 0.90, 0.62, 0.16)
const PATH_FILL := Color(0.45, 0.80, 0.60, 0.38)
const ALLEY_FILL := Color(0.28, 0.32, 0.40, 0.60)
const STREET_FILL := Color(0.60, 0.67, 0.78, 0.44)
const COLLECTOR_FILL := Color(0.52, 0.64, 0.86, 0.48)
const EXISTING_FILL := Color(0.44, 0.46, 0.52, 0.32)
## HV1.5 (PROPOSAL §4 item 5): a lot reads as one flat, zone-tinted plate. One opacity
## for every lot fill, high enough to hide the ground texture's blotches, a crisp light
## outline, and one small tick on the frontage side.
const LOT_FILL_ALPHA := 0.62
const LOT_LINE := Color(0.97, 0.99, 1.0, 0.92)
const FRONTAGE_TICK := Color(0.06, 0.16, 0.28, 0.85)
const FRONTAGE_TICK_M := 1.6
## UX3.2: zone tints follow `GameSettings.palette_colors()` for the active
## `access/palette` (PLAN §3.3), read duck-typed from the live settings node so the
## preview never imports ui/ or lane Z. Order mirrors `ZoneParcel.Zone`.
const PALETTE_SETTING := &"access/palette"
const DEFAULT_PALETTE := &"standard"
const PALETTE_ZONE_KEYS: Array[StringName] = [
	&"residential", &"commercial", &"civic", &"", &"park",
]
## The frozen palette key set has no colour for industrial, so that one zone keeps its
## standard tint under every palette (UX2.4 note O3; reported as an open gap).
const INDUSTRIAL_COLOR := Color("d8a13a")
## Used only when no live GameSettings node exists (bare headless tests, early boot).
## The standard literals match `GameSettings.PALETTE_STANDARD`.
const FALLBACK_STANDARD := {
	&"residential": Color("a9c6e8"),
	&"commercial": Color("e8d3a0"),
	&"civic": Color("c9d4e0"),
	&"park": Color("b7dcb9"),
}
## Role codes tagged on built surfaces so `PlanOverlay` can rewrite vertex colours in
## place on a palette switch without re-triangulating: a lot fill is its zone index, a
## zone wash is `PALETTE_ROLE_WASH + zone`, and `-1` marks a fixed colour.
const PALETTE_ROLE_FIXED := -1
const PALETTE_ROLE_WASH := 64
const BLOCK_LINE := Color(0.55, 0.72, 0.90, 0.40)
const HANDLE_COLOR := Color(1.0, 1.0, 1.0, 0.90)
const ROAD_ENTRY := Color(0.95, 0.85, 0.35, 1.0)
const BIKE_ENTRY := Color(0.45, 0.90, 0.65, 1.0)
const WALK_ENTRY := Color(0.70, 0.80, 1.0, 1.0)
const PIN_COLOR := Color(1.0, 0.62, 0.25, 1.0)
const BLOCKING_COLOR := Color(1.0, 0.32, 0.30, 1.0)
const ADVISORY_COLOR := Color(1.0, 0.72, 0.25, 1.0)
const GARAGE_COLOR := Color(0.95, 0.62, 0.35, 0.95)
const GUIDE_COLOR := Color(0.80, 0.95, 1.0, 0.70)
const HIGHLIGHT_COLOR := Color(1.0, 0.95, 0.45, 1.0)


## `result` is `PlanEvaluator.evaluate()`'s output, `highlights` is the session snapshot's
## hover/selection, `height_at` returns the surface height (terrain + lift) for a plan point.
## Returns `{layer_name: [surface_dictionary, ...]}` for every entry in `LAYER_ORDER`.
static func build(result: Dictionary, highlights: Dictionary, height_at: Callable, palette: StringName = &"") -> Dictionary:
	var layers: Dictionary = {}
	for layer_name in LAYER_ORDER:
		var bucket: Array[Dictionary] = []
		layers[layer_name] = bucket

	var boundary := _polyline(result.get("boundary", PackedVector2Array()))
	var graph := _dict(result.get("street_graph", {}))
	var lots := _rows(result.get("lots", []))
	var zones := _rows(result.get("zones", []))
	var blocks := _rows(result.get("blocks", []))
	var entries := _rows(result.get("entries", []))
	var issues := _rows(result.get("issues", []))
	var nodes := _rows(graph.get("nodes", []))
	var edges := _rows(graph.get("edges", []))
	var points_by_key := _edge_points(graph)
	var highlight_keys := _highlight_keys(highlights)
	var zone_colors := resolved_palette(palette if palette != &"" else active_palette())

	# boundary
	_add(layers[&"boundary"], _fill(boundary, BOUNDARY_FILL, height_at))
	_add(layers[&"boundary"], _lines(boundary, BOUNDARY_LINE, height_at, true))

	# streets: one ribbon per street edge, alley edges darker, existing roads muted
	for edge in edges:
		var points := _polyline(edge.get("points", PackedVector2Array()))
		if points.size() < 2:
			continue
		var half_width := maxf(float(edge.get("half_width", 3.0)), 0.5)
		var ribbon := BlockExtractor.band_polygon(points, half_width)
		_add(layers[&"streets"], _fill(ribbon, _edge_color(edge), height_at))

	# lots: zone fills under them, then each item by kind, with hatched gaps
	for zone in zones:
		var zone_index := int(zone.get("zone", 0))
		var wash := _fill(
			_polyline(zone.get("polygon", PackedVector2Array())),
			_zone_fill_color(zone_index, zone_colors), height_at
		)
		_tag_role(wash, wash_role(zone_index))
		_add(layers[&"lots"], wash)
	for lot in lots:
		var polygon := _polyline(lot.get("polygon", PackedVector2Array()))
		var kind := StringName(str(lot.get("kind", &"lot")))
		match kind:
			&"gap":
				_add(layers[&"lots"], _fill(polygon, GAP_FILL, height_at))
				_add(layers[&"lots"], _hatch(polygon, 3.0, GAP_FILL, height_at))
			&"commons":
				_add(layers[&"lots"], _fill(polygon, COMMONS_FILL, height_at))
			&"path":
				_add(layers[&"lots"], _fill(polygon, PATH_FILL, height_at))
			_:
				var lot_index := int(lot.get("zone", 0))
				var lot_surface := _fill(
					polygon, _lot_fill_color(lot_index, zone_colors), height_at
				)
				_tag_role(lot_surface, lot_role(lot_index))
				_add(layers[&"lots"], lot_surface)

	# lines: block and lot outlines, a garage tick per lot, hover/selection highlights
	for block in blocks:
		_add(layers[&"lines"], _lines(_polyline(block.get("polygon", PackedVector2Array())), BLOCK_LINE, height_at, true))
	for lot in lots:
		var polygon := _polyline(lot.get("polygon", PackedVector2Array()))
		_add(layers[&"lines"], _lines(polygon, LOT_LINE, height_at, true))
		var tick := _garage_tick(lot, points_by_key, height_at)
		if not tick.is_empty():
			_add(layers[&"lines"], tick)
		if StringName(str(lot.get("kind", &"lot"))) == &"lot":
			var front := _frontage_tick(lot, points_by_key, height_at)
			if not front.is_empty():
				_add(layers[&"lines"], front)
		if highlight_keys.has(StringName(str(lot.get("key", &"")))):
			_add(layers[&"lines"], _lines(polygon, HIGHLIGHT_COLOR, height_at, true))
	for key in highlight_keys:
		if points_by_key.has(key):
			_add(layers[&"lines"], _lines(points_by_key[key] as PackedVector2Array, HIGHLIGHT_COLOR, height_at, false))

	# handles: node glyphs, entry markers by mode, pin glyphs (`ShapeHandles` draws the boundary's)
	for node in nodes:
		if StringName(str(node.get("kind", &""))) == &"entry":
			continue
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if pos is Vector2:
			_add(layers[&"handles"], _quad(pos as Vector2, Vector2(0.8, 0.8), HANDLE_COLOR, height_at, PI * 0.25))
	for entry in entries:
		var pos: Variant = entry.get("pos", Vector2.ZERO)
		if not (pos is Vector2):
			continue
		match StringName(str(entry.get("mode", &"road"))):
			&"road":
				_add(layers[&"handles"], _triangle(pos as Vector2, 2.0, ROAD_ENTRY, height_at, 0.0))
			&"bike":
				_add(layers[&"handles"], _quad(pos as Vector2, Vector2(1.0, 1.0), BIKE_ENTRY, height_at, 0.0))
			_:
				_add(layers[&"handles"], _quad(pos as Vector2, Vector2(1.2, 1.2), WALK_ENTRY, height_at, PI * 0.25))
	for lot in lots:
		if bool(lot.get("pinned", false)):
			_add(layers[&"handles"], _triangle(_centroid(_polyline(lot.get("polygon", PackedVector2Array()))), 1.4, PIN_COLOR, height_at, 0.0))

	# issues: hexagon ring = blocking, square ring = advisory
	var positions := _issue_positions(nodes, lots, blocks, boundary)
	for issue in issues:
		var target := StringName(str(issue.get("target_key", &"")))
		var centre: Vector2 = positions.get(target, _centroid(boundary))
		var blocking := StringName(str(issue.get("severity", &"advisory"))) == &"blocking"
		_add(layers[&"issues"], _ring(
			centre, 4.0, 0.8, BLOCKING_COLOR if blocking else ADVISORY_COLOR,
			height_at, 6 if blocking else 4
		))

	# guides: arc-apex stems and the chord they bulge from (`edge_rows` is the boundary)
	_append_guides(layers[&"guides"], result.get("edge_rows", []), height_at)

	return layers


## CP5.2 motion: the changed lots' fills and outlines, scaled from their frontage (`scales[key]
## .y` runs 0..1, `.x` is 1). `PlanOverlay` calls this while `PlanMotion` is animating and
## writes the answer into its own reused motion mesh; the static layers exclude those keys, so
## nothing is drawn twice and the finished frame is the plain result.
static func motion_lots(
	lots: Array[Dictionary], scales: Dictionary, origins: Dictionary, height_at: Callable
) -> Dictionary:
	var fills: Array[Dictionary] = []
	var outlines: Array[Dictionary] = []
	for lot in lots:
		var key := StringName(str(lot.get("key", &"")))
		if not scales.has(key):
			continue
		var polygon := _polyline(lot.get("polygon", PackedVector2Array()))
		if polygon.size() < 3:
			continue
		var scale: Variant = scales[key]
		var factor := 1.0
		if scale is Vector2:
			factor = clampf((scale as Vector2).y, 0.0, 1.0)
		var origin: Variant = origins.get(key, _centroid(polygon))
		var anchor: Vector2 = origin if origin is Vector2 else _centroid(polygon)
		var grown := PackedVector2Array()
		for point in polygon:
			grown.append(anchor + (point - anchor) * Vector2(1.0, factor))
		_add(fills, _fill(grown, LOT_FILL, height_at))
		_add(outlines, _lines(grown, LOT_LINE, height_at, true))
	return {"fills": fills, "outlines": outlines}


# --- layer assembly ------------------------------------------------------------------------

static func _append_guides(bucket: Array, edge_rows: Array, height_at: Callable) -> void:
	for raw in edge_rows:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var start: Variant = edge.get("start", Vector2.ZERO)
		var end: Variant = edge.get("end", Vector2.ZERO)
		if not (start is Vector2) or not (end is Vector2):
			continue
		var a: Vector2 = start
		var b: Vector2 = end
		var chord_mid := (a + b) * 0.5
		# One guide tick per boundary edge: the dimension line's grab point.
		_add(bucket, _quad(chord_mid, Vector2(0.7, 0.7), GUIDE_COLOR, height_at, PI * 0.25))
		var bulge := float(edge.get("bulge_h", 0.0))
		if absf(bulge) <= 0.01:
			continue
		var apex := ArcEdgeMath.apex(a, b, float(edge.get("curve_t", 0.5)), bulge, ArcEdgeMath.right_of_travel(a, b))
		_add(bucket, _lines(PackedVector2Array([chord_mid, apex]), GUIDE_COLOR, height_at, false))
		_add(bucket, _quad(apex, Vector2(0.9, 0.9), GUIDE_COLOR, height_at, PI * 0.25))


static func _add(bucket: Array, surface: Dictionary) -> void:
	if surface.is_empty():
		return
	var vertices: Variant = surface.get("vertices", PackedVector3Array())
	if vertices is PackedVector3Array and (vertices as PackedVector3Array).is_empty():
		return
	bucket.append(surface)


# --- geometry helpers ----------------------------------------------------------------------

static func _arrays(primitive: int) -> Dictionary:
	return {
		"vertices": PackedVector3Array(),
		"colors": PackedColorArray(),
		"indices": PackedInt32Array(),
		"primitive": primitive,
	}


static func _lift(point: Vector2, height_at: Callable) -> Vector3:
	var height := 0.0
	if height_at.is_valid():
		height = float(height_at.call(point.x, point.y))
	return Vector3(point.x, height, point.y)


static func _fill(polygon: PackedVector2Array, color: Color, height_at: Callable) -> Dictionary:
	var out := _arrays(Mesh.PRIMITIVE_TRIANGLES)
	if polygon.size() < 3:
		return out
	var ccw := Geom2D.to_ccw(polygon)
	var drape := _drape_of(height_at)
	if drape != null:
		# A resampled outline (the boundary carries a point per metre) triangulates into
		# slivers that the drape would cut into thousands of pieces; straight runs add no
		# shape, and the drape puts back only the detail the ground needs.
		ccw = _without_collinear(ccw)
	var triangles := Geom2D.triangulate(ccw)
	if triangles.is_empty():
		return out
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	if drape != null:
		# Follow the ground: flat pieces stay whole, bends are subdivided (cached per polygon).
		var draped: Array = drape.drape_fill(ccw, triangles)
		vertices = draped[0]
		colors.resize(vertices.size())
		colors.fill(color)
		out["vertices"] = vertices
		out["colors"] = colors
		out["indices"] = Geom2D.upward_indices(vertices, draped[1])
		return out
	for point in ccw:
		vertices.append(_lift(point, height_at))
		colors.append(color)
	out["vertices"] = vertices
	out["colors"] = colors
	out["indices"] = Geom2D.upward_indices(vertices, triangles)
	return out


## `polygon` without the points that lie on a straight run between their neighbours.
static func _without_collinear(polygon: PackedVector2Array) -> PackedVector2Array:
	if polygon.size() <= 3:
		return polygon
	var out := PackedVector2Array()
	var count := polygon.size()
	for index in count:
		var previous := out[out.size() - 1] if not out.is_empty() else polygon[count - 1]
		var point := polygon[index]
		var following := polygon[(index + 1) % count]
		var a := point - previous
		var b := following - point
		if absf(a.cross(b)) <= 0.000001 * maxf(a.length() * b.length(), 0.000001) and a.dot(b) > 0.0:
			continue
		out.append(point)
	return out if out.size() >= 3 else polygon


## The `TerrainDrape` behind `height_at`, when the overlay passed `TerrainDrape.callable()`.
static func _drape_of(height_at: Callable) -> TerrainDrape:
	if not height_at.is_valid():
		return null
	return height_at.get_object() as TerrainDrape


## One line segment as LINES vertex pairs, draped over the ground when a drape is given.
static func _append_segment(a: Vector2, b: Vector2, color: Color, height_at: Callable, drape: TerrainDrape, vertices: PackedVector3Array, colors: PackedColorArray) -> void:
	if drape == null:
		vertices.append(_lift(a, height_at))
		vertices.append(_lift(b, height_at))
		colors.append(color)
		colors.append(color)
		return
	var points := drape.drape_segment(a, b)
	for index in points.size() - 1:
		vertices.append(points[index])
		vertices.append(points[index + 1])
		colors.append(color)
		colors.append(color)


static func _lines(points: PackedVector2Array, color: Color, height_at: Callable, closed: bool) -> Dictionary:
	var out := _arrays(Mesh.PRIMITIVE_LINES)
	if points.size() < 2:
		return out
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var count := points.size() if closed else points.size() - 1
	var drape := _drape_of(height_at)
	for index in count:
		var a := points[index]
		var b := points[(index + 1) % points.size()]
		if a.distance_squared_to(b) <= 0.000001:
			continue
		_append_segment(a, b, color, height_at, drape, vertices, colors)
	out["vertices"] = vertices
	out["colors"] = colors
	return out


static func _quad(centre: Vector2, half_size: Vector2, color: Color, height_at: Callable, angle: float) -> Dictionary:
	var out := _arrays(Mesh.PRIMITIVE_TRIANGLES)
	var offsets: Array[Vector2] = [
		Vector2(-half_size.x, -half_size.y),
		Vector2(half_size.x, -half_size.y),
		Vector2(half_size.x, half_size.y),
		Vector2(-half_size.x, half_size.y),
	]
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for offset in offsets:
		vertices.append(_lift(centre + offset.rotated(angle), height_at))
		colors.append(color)
	out["vertices"] = vertices
	out["colors"] = colors
	out["indices"] = Geom2D.upward_indices(vertices, PackedInt32Array([0, 1, 2, 0, 2, 3]))
	return out


static func _triangle(centre: Vector2, size: float, color: Color, height_at: Callable, angle: float) -> Dictionary:
	var out := _arrays(Mesh.PRIMITIVE_TRIANGLES)
	var offsets: Array[Vector2] = [
		Vector2(0.0, -size),
		Vector2(size * 0.87, size * 0.5),
		Vector2(-size * 0.87, size * 0.5),
	]
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for offset in offsets:
		vertices.append(_lift(centre + offset.rotated(angle), height_at))
		colors.append(color)
	out["vertices"] = vertices
	out["colors"] = colors
	out["indices"] = Geom2D.upward_indices(vertices, PackedInt32Array([0, 1, 2]))
	return out


static func _ring(centre: Vector2, radius: float, width: float, color: Color, height_at: Callable, segments: int) -> Dictionary:
	var out := _arrays(Mesh.PRIMITIVE_TRIANGLES)
	var steps := maxi(segments, 3)
	var inner := maxf(radius - width * 0.5, 0.1)
	var outer := radius + width * 0.5
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for step in steps + 1:
		var angle := TAU * float(step) / float(steps)
		var direction := Vector2(cos(angle), sin(angle))
		vertices.append(_lift(centre + direction * inner, height_at))
		vertices.append(_lift(centre + direction * outer, height_at))
		colors.append(color)
		colors.append(color)
	for step in steps:
		var base := step * 2
		var next := ((step + 1) % steps) * 2
		indices.append_array(PackedInt32Array([base, next, base + 1, base + 1, next, next + 1]))
	out["vertices"] = vertices
	out["colors"] = colors
	out["indices"] = Geom2D.upward_indices(vertices, indices)
	return out


static func _hatch(polygon: PackedVector2Array, spacing: float, color: Color, height_at: Callable) -> Dictionary:
	var out := _arrays(Mesh.PRIMITIVE_LINES)
	if polygon.size() < 3 or spacing <= 0.0:
		return out
	var ccw := Geom2D.to_ccw(polygon)
	var bounds := _bounds(ccw)
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var drape := _drape_of(height_at)
	var z := bounds.position.y
	while z <= bounds.end.y:
		var probe := PackedVector2Array([
			Vector2(bounds.position.x - 1.0, z), Vector2(bounds.end.x + 1.0, z),
		])
		var pieces := Geometry2D.intersect_polyline_with_polygon(probe, ccw)
		for piece in pieces:
			for index in maxi(piece.size() - 1, 0):
				_append_segment(piece[index], piece[index + 1], color, height_at, drape, vertices, colors)
		z += spacing
	out["vertices"] = vertices
	out["colors"] = colors
	return out


# --- lookups -------------------------------------------------------------------------------

## The active `access/palette` value, read without importing ui/.
static func active_palette() -> StringName:
	var settings := _settings_probe()
	if settings != null:
		return _palette_id(settings.call("get_value", PALETTE_SETTING))
	return DEFAULT_PALETTE


## The HUD's live GameSettings node, found duck-typed in the scene tree. Null in bare
## headless tests, where the standard literals are the fallback.
static func _settings_probe() -> Object:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	for node in tree.root.find_children("GameSettings", "", true, false):
		if node.has_method("palette_colors") and node.has_method("get_value"):
			return node
	for node in tree.root.find_children("*", "", true, false):
		if node.has_method("palette_colors") and node.has_method("get_value"):
			return node
	return null


static func _palette_id(value: Variant) -> StringName:
	if value is StringName:
		return value as StringName
	if value is String:
		return StringName(value)
	return DEFAULT_PALETTE


## `GameSettings.palette_colors()` through the live settings node; the standard literals
## are the fallback when no settings node exists.
static func resolved_palette(palette: StringName) -> Dictionary:
	var settings := _settings_probe()
	if settings != null:
		var value: Variant = settings.call("palette_colors", palette)
		if value is Dictionary and (value as Dictionary).has(&"residential"):
			return value as Dictionary
	return FALLBACK_STANDARD.duplicate()


## The opaque zone tint for `zone` under `palette` (empty = active palette).
static func zone_color_for(zone: int, palette: StringName = &"") -> Color:
	var colors := resolved_palette(palette if palette != &"" else active_palette())
	return _zone_color_in(zone, colors)


static func _zone_color_in(zone: int, colors: Dictionary) -> Color:
	var index := clampi(zone, 0, PALETTE_ZONE_KEYS.size() - 1)
	var key: StringName = PALETTE_ZONE_KEYS[index]
	if key == &"":
		return INDUSTRIAL_COLOR
	var colour: Variant = colors.get(key)
	return colour if colour is Color else INDUSTRIAL_COLOR


## HV1.5: a lot is one flat zone-tinted plate at `LOT_FILL_ALPHA`.
static func _lot_fill_color(zone: int, colors: Dictionary) -> Color:
	var colour := _zone_color_in(zone, colors)
	colour.a = LOT_FILL_ALPHA
	return colour


static func _zone_fill_color(zone: int, colors: Dictionary) -> Color:
	var colour := _zone_color_in(zone, colors)
	colour.a = ZONE_FILL_ALPHA
	return colour


## The palette role of a lot fill for `zone` (a vertex-colour tag, not a colour).
static func lot_role(zone: int) -> int:
	return clampi(zone, 0, PALETTE_ZONE_KEYS.size() - 1)


## The palette role of a zone-layer wash for `zone`.
static func wash_role(zone: int) -> int:
	return PALETTE_ROLE_WASH + clampi(zone, 0, PALETTE_ZONE_KEYS.size() - 1)


## The colour a tagged vertex takes under `colors`: a lot fill at `LOT_FILL_ALPHA`
## or a zone wash at `ZONE_FILL_ALPHA`. Fixed vertices are ignored by the caller.
static func role_color(role: int, colors: Dictionary) -> Color:
	if role >= PALETTE_ROLE_WASH:
		return _zone_fill_color(role - PALETTE_ROLE_WASH, colors)
	return _lot_fill_color(role, colors)


static func _tag_role(surface: Dictionary, role: int) -> void:
	if not surface.is_empty():
		surface["palette_role"] = role


## The one place a lot's fill colour is decided: the palette's zone colour at
## `LOT_FILL_ALPHA`. `palette` empty = the active palette.
static func lot_fill_color(zone: int, palette: StringName = &"") -> Color:
	var colors := resolved_palette(palette if palette != &"" else active_palette())
	return _lot_fill_color(zone, colors)


## A short inward tick at the midpoint of the lot side that faces its frontage street.
static func _frontage_tick(lot: Dictionary, points_by_key: Dictionary, height_at: Callable) -> Dictionary:
	var polygon := Geom2D.to_ccw(_polyline(lot.get("polygon", PackedVector2Array())))
	if polygon.size() < 3:
		return {}
	var front_key := StringName(str(lot.get("frontage_edge", &"")))
	var target := _centroid(polygon)
	if points_by_key.has(front_key):
		var front_points := points_by_key[front_key] as PackedVector2Array
		if front_points.size() >= 2:
			target = _midpoint_of(front_points)
	var best := -1
	var best_distance := INF
	for index in polygon.size():
		var mid := polygon[index].lerp(polygon[(index + 1) % polygon.size()], 0.5)
		var distance := _distance_to_polyline(mid, points_by_key.get(front_key, PackedVector2Array()) as PackedVector2Array, target)
		if distance < best_distance:
			best_distance = distance
			best = index
	if best < 0:
		return {}
	var a := polygon[best]
	var b := polygon[(best + 1) % polygon.size()]
	var mid := a.lerp(b, 0.5)
	var inward := (_centroid(polygon) - mid)
	if inward.length_squared() <= 0.0001:
		return {}
	var tip := mid + inward.normalized() * FRONTAGE_TICK_M
	return _lines(PackedVector2Array([mid, tip]), FRONTAGE_TICK, height_at, false)


static func _distance_to_polyline(point: Vector2, line: PackedVector2Array, fallback: Vector2) -> float:
	if line.size() < 2:
		return point.distance_to(fallback)
	var best := INF
	for index in line.size() - 1:
		var closest := Geometry2D.get_closest_point_to_segment(point, line[index], line[index + 1])
		best = minf(best, point.distance_to(closest))
	return best


static func _garage_tick(lot: Dictionary, points_by_key: Dictionary, height_at: Callable) -> Dictionary:
	var polygon := _polyline(lot.get("polygon", PackedVector2Array()))
	if polygon.size() < 3:
		return {}
	var centroid := _centroid(polygon)
	var front_key := StringName(str(lot.get("frontage_edge", &"")))
	var front_points := PackedVector2Array()
	if points_by_key.has(front_key):
		front_points = points_by_key[front_key] as PackedVector2Array
	var inward := centroid - _midpoint_of(front_points) if front_points.size() >= 2 else Vector2(0.0, -1.0)
	if inward.length_squared() <= 0.01:
		inward = Vector2(0.0, -1.0)
	inward = inward.normalized()
	var depth := maxf(float(lot.get("depth_m", 20.0)), 6.0)
	var offset := maxf(depth * 0.5 - 1.5, 1.0)
	var garage := StringName(str(lot.get("garage", &"front")))
	var centre := centroid + inward * offset if garage != &"front" else centroid - inward * offset
	return _quad(centre, Vector2(1.3, 0.35), GARAGE_COLOR, height_at, inward.angle())


static func _edge_color(edge: Dictionary) -> Color:
	var edge_class := StringName(str(edge.get("class", &"local")))
	var source := StringName(str(edge.get("source", &"generated")))
	if source == &"existing" or edge_class == &"existing":
		return EXISTING_FILL
	match edge_class:
		&"alley":
			return ALLEY_FILL
		&"collector":
			return COLLECTOR_FILL
		&"bike", &"walk":
			return PATH_FILL
	return STREET_FILL


static func _issue_positions(
	nodes: Array[Dictionary],
	lots: Array[Dictionary],
	blocks: Array[Dictionary],
	boundary: PackedVector2Array
) -> Dictionary:
	var out: Dictionary = {}
	for node in nodes:
		var pos: Variant = node.get("pos", null)
		if pos is Vector2:
			out[StringName(str(node.get("key", &"")))] = pos as Vector2
	for lot in lots:
		out[StringName(str(lot.get("key", &"")))] = _centroid(_polyline(lot.get("polygon", PackedVector2Array())))
	for block in blocks:
		out[StringName(str(block.get("key", &"")))] = _centroid(_polyline(block.get("polygon", PackedVector2Array())))
	out[&""] = _centroid(boundary)
	return out


static func _edge_points(graph: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for edge in _rows(graph.get("edges", [])):
		var points := _polyline(edge.get("points", PackedVector2Array()))
		if points.size() >= 2:
			out[StringName(str(edge.get("key", &"")))] = points
	return out


static func _highlight_keys(highlights: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in [&"selection", &"hover", &"selection_key", &"hover_key"]:
		var value: Variant = highlights.get(key, null)
		if value is Dictionary:
			var row: Dictionary = value
			var inner: Variant = row.get("key", null)
			if inner is StringName or inner is String:
				var name := StringName(str(inner))
				if name != &"":
					out[name] = true
		elif value is StringName or value is String:
			var name := StringName(str(value))
			if name != &"":
				out[name] = true
	return out


static func _midpoint_of(points: PackedVector2Array) -> Vector2:
	if points.size() < 2:
		return Vector2.ZERO
	var total := 0.0
	for index in points.size() - 1:
		total += points[index].distance_to(points[index + 1])
	var target := total * 0.5
	var travelled := 0.0
	for index in points.size() - 1:
		var span := points[index].distance_to(points[index + 1])
		if travelled + span >= target:
			var fraction := 0.0 if span <= 0.000001 else (target - travelled) / span
			return points[index].lerp(points[index + 1], fraction)
		travelled += span
	return points[points.size() - 1]


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var rect := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		rect = rect.expand(point)
	return rect


static func _rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in (value as Array):
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _polyline(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value as PackedVector2Array
	var out := PackedVector2Array()
	if value is Array:
		for raw in (value as Array):
			if raw is Vector2:
				out.append(raw as Vector2)
	return out
