extends Node
## Terrain facade — contract §5. Delegates to the registered TerrainCanvas; with no
## canvas in the tree it answers the analytic Y = 0 plane, which is what tests and
## pre-P1.1 waves rely on.
##
## Never awaits: this is called from input every frame. A missing canvas is the
## normal early-wave state, not an error.

const STUB_HEIGHT := 0.0
const MARCH_STEP := 2.0
const MAX_MARCH_STEPS := 2048
const BISECTION_STEPS := 10
const DISTRICT_HALF := TerrainConfig.DISTRICT_SIZE * 0.5

var _canvas: TerrainCanvas = null
var _revision: int = 0
var _pending_rect := Rect2()
var _pending := false


func _ready() -> void:
	set_process(false)


## TerrainRoot calls this once its canvas is built. Connecting here (not in the
## canvas) keeps the revision counter in the facade every cache keys off.
func register_canvas(canvas: TerrainCanvas) -> void:
	if canvas == null or not is_instance_valid(canvas):
		return
	if _canvas == canvas:
		return
	if _canvas != null and is_instance_valid(_canvas) and _canvas.heights_changed.is_connected(_on_heights_changed):
		_canvas.heights_changed.disconnect(_on_heights_changed)
	_canvas = canvas
	_revision = maxi(_revision, canvas.get_revision())
	if not canvas.heights_changed.is_connected(_on_heights_changed):
		canvas.heights_changed.connect(_on_heights_changed)
	_pending_rect = GridManager.get_bounds()
	_pending = true
	set_process(true)


func unregister_canvas(canvas: TerrainCanvas) -> void:
	if _canvas != canvas:
		return
	if _canvas != null and is_instance_valid(_canvas) and _canvas.heights_changed.is_connected(_on_heights_changed):
		_canvas.heights_changed.disconnect(_on_heights_changed)
	_canvas = null
	_revision = 0
	_pending = false
	_pending_rect = Rect2()
	set_process(false)


func get_canvas() -> TerrainCanvas:
	if _canvas != null and not is_instance_valid(_canvas):
		_canvas = null
	return _canvas


func is_ready() -> bool:
	return get_canvas() != null


func get_height_at(x: float, z: float) -> float:
	var canvas := get_canvas()
	if canvas == null:
		return STUB_HEIGHT
	return canvas.get_height_at(x, z)


## The triangle on screen, dips below paths included (CR-095). Up to 22 mm from get_height_at.
func get_drawn_height_at(x: float, z: float) -> float:
	var canvas := get_canvas()
	return canvas.get_drawn_height_at(x, z) if canvas != null else STUB_HEIGHT


## Where feet stand (CR-095): the top of a path, a sidewalk or a street, the bottom of a worn
## path, else the drawn ground.
func get_surface_height_at(x: float, z: float) -> float:
	var canvas := get_canvas()
	return canvas.get_surface_height_at(x, z) if canvas != null else STUB_HEIGHT


## Rises with every change of the painted ground cover, load and undo included (CR-095).
func get_cover_revision() -> int:
	var canvas := get_canvas()
	return canvas.get_cover_revision() if canvas != null else 0


func get_normal_at(x: float, z: float) -> Vector3:
	var canvas := get_canvas()
	if canvas == null:
		return Vector3.UP
	return canvas.get_normal_at(x, z)


func road_plan_sample(point: Vector2) -> Dictionary:
	var canvas := get_canvas()
	return canvas.plan_sample(point, _revision) if canvas != null else {}


func _pick_height(canvas: TerrainCanvas, point: Vector3) -> float:
	if canvas.plan_overhead:
		return canvas.get_drawn_height_at(point.x, point.z)
	return canvas.get_height_at(point.x, point.z)


## Marches the heightmap against the ray, bisecting the crossing. Submerged ground
## still hits (skills/02 §5): water is decoration, not collision.
func raycast_ground(origin: Vector3, direction: Vector3, max_distance: float = 2000.0) -> Dictionary:
	var canvas := get_canvas()
	if canvas == null:
		return _raycast_plane(origin, direction, max_distance)
	if direction.length_squared() <= 0.0000001:
		return {"hit": false, "position": origin, "normal": Vector3.UP}

	var dir := direction.normalized()
	# Starting below the surface (or inside a hill): the origin is the hit.
	var start_height := _pick_height(canvas, origin)
	if _in_district(origin) and origin.y <= start_height:
		return {
			"hit": true,
			"position": Vector3(origin.x, start_height, origin.z),
			"normal": _ground_normal(canvas, Vector3(origin.x, start_height, origin.z)),
		}

	var distance := 0.0
	var steps := 0
	while distance < max_distance and steps < MAX_MARCH_STEPS:
		steps += 1
		var next := minf(distance + MARCH_STEP, max_distance)
		var point := origin + dir * next
		if _in_district(point):
			var height := _pick_height(canvas, point)
			if point.y <= height:
				var low := distance
				var high := next
				for _i in BISECTION_STEPS:
					var middle := (low + high) * 0.5
					var probe := origin + dir * middle
					if probe.y - _pick_height(canvas, probe) <= 0.0:
						high = middle
					else:
						low = middle
				var hit := origin + dir * high
				hit.y = _pick_height(canvas, hit)
				return {
					"hit": true,
					"position": hit,
					"normal": _ground_normal(canvas, hit),
				}
		distance = next
	return _beyond_district(canvas, origin, dir)


## A ray that ran off the district still misses, but says where it was heading: `beyond` is
## that point at the height of the nearest district edge, so a drag can carry on past the map.
func _beyond_district(canvas: TerrainCanvas, origin: Vector3, direction: Vector3) -> Dictionary:
	var miss := {"hit": false, "position": origin, "normal": Vector3.UP}
	if direction.y >= -0.000001:
		return miss
	var flat := origin - direction * (origin.y / direction.y)
	var edge := GridManager.clamp_to_bounds(Vector2(flat.x, flat.z))
	var distance := (canvas.get_height_at(edge.x, edge.y) - origin.y) / direction.y
	if distance > 0.0:
		miss["beyond"] = origin + direction * distance
	return miss


## Row-major samples starting at rect.position, inclusive of both far edges.
## 4 × 4 at 1 m -> 5 × 5 = 25 samples (contract §5).
func sample_height_grid(rect: Rect2, step: float) -> PackedFloat32Array:
	if step <= 0.0:
		push_error("TerrainService.sample_height_grid(): step must be > 0.")
		return PackedFloat32Array()
	var canvas := get_canvas()
	if canvas != null:
		return canvas.sample_grid(rect, step)
	var columns := int(floor(maxf(rect.size.x, 0.0) / step)) + 1
	var rows := int(floor(maxf(rect.size.y, 0.0) / step)) + 1
	var samples := PackedFloat32Array()
	samples.resize(columns * rows)
	samples.fill(STUB_HEIGHT)
	return samples


## Bumps on every canvas edit; caches (minimap, metrics, shadow LOD) key off it.
func get_revision() -> int:
	return _revision


func _on_heights_changed(rect: Rect2) -> void:
	_revision += 1
	if _pending:
		_pending_rect = _pending_rect.merge(rect)
	else:
		_pending_rect = rect
		_pending = true
	set_process(true)


## One terrain_edited per frame at most: a 30 Hz stroke must not wake every
## downstream consumer 30 times a second.
func _process(_delta: float) -> void:
	if not _pending:
		set_process(false)
		return
	_pending = false
	var rect := _pending_rect
	_pending_rect = Rect2()
	EventBus.terrain_edited.emit(rect)


func _raycast_plane(origin: Vector3, direction: Vector3, max_distance: float) -> Dictionary:
	var miss := {"hit": false, "position": origin, "normal": Vector3.UP}
	if absf(direction.y) <= 0.000001:
		return miss
	var distance := -origin.y / direction.y
	if distance < 0.0 or distance > max_distance:
		return miss
	return {"hit": true, "position": origin + direction * distance, "normal": Vector3.UP}


## Water is decoration, not cover: submerged ground reports an upward normal so
## placement and selection stay stable under the surface (skills/02 §5).
func _ground_normal(canvas: TerrainCanvas, point: Vector3) -> Vector3:
	if point.y <= canvas.get_water_level():
		return Vector3.UP
	return canvas.get_normal_at(point.x, point.z)


## CR-012: level a building pad and hand back an opaque undo token.
##
## Lane B bills a site on SitePrepCalculator's grading lattice, the same step
## BuildingSitePrep sampled (0.5 m, scaled only for an oversized site). Every
## heightmap pixel that feeds one of those billed samples is set to the stored
## target, so each billed sample reads exactly target_y after the call and
## moved_volume() over the same lattice equals the billed grading_volume(). The
## one-pixel halo this needs outside the footprint is deliberate: without it,
## edge samples would interpolate with unlevelled ground and the terrain would
## move less than the bill. The target is narrowed to the heightmap's float32
## storage, so the stored pad height is the billed height. The token is the
## pre-edit FORMAT_RF byte snapshot plus its pixel rect, so undo_grading()
## restores the halo exactly. Returns null when there is no canvas, no footprint,
## or every billed sample already sits at target_y.
func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
	var canvas := get_canvas()
	if canvas == null or footprint.size() < 3:
		return null
	var bounds := SitePrepCalculator.bounds_of(footprint)
	var step := SitePrepCalculator.grading_step(bounds)
	var columns := SitePrepCalculator.lattice_columns(bounds, step)
	var rows := SitePrepCalculator.lattice_rows(bounds, step)
	var last := canvas.get_resolution() - 1
	var corner_a := canvas.world_to_pixel(bounds.position.x, bounds.position.y)
	var corner_b := canvas.world_to_pixel(bounds.end.x, bounds.end.y)
	var x0 := clampi(int(floor(minf(corner_a.x, corner_b.x))) - 1, 0, last)
	var x1 := clampi(int(ceil(maxf(corner_a.x, corner_b.x))) + 1, 0, last)
	var z0 := clampi(int(floor(minf(corner_a.y, corner_b.y))) - 1, 0, last)
	var z1 := clampi(int(ceil(maxf(corner_a.y, corner_b.y))) + 1, 0, last)
	var rect := Rect2i(x0, z0, maxi(1, x1 - x0 + 1), maxi(1, z1 - z0 + 1))
	var level := SitePrepCalculator.storage_height(
		clampf(target_y, canvas.get_min_height(), canvas.get_max_height())
	)
	var values := canvas.get_height_region(rect)
	if values.is_empty():
		return null

	var mark := PackedByteArray()
	mark.resize(values.size())
	var moving := false
	for row in rows:
		for column in columns:
			var point := bounds.position + Vector2(
				(float(column) + 0.5) * step,
				(float(row) + 0.5) * step
			)
			if not Geometry2D.is_point_in_polygon(point, footprint):
				continue
			if canvas.get_height_at(point.x, point.y) != level:
				moving = true
			var pixel := canvas.world_to_pixel(point.x, point.y)
			var px := int(floor(pixel.x))
			var pz := int(floor(pixel.y))
			for dz in 2:
				for dx in 2:
					var local_x := clampi(px + dx, 0, last) - x0
					var local_z := clampi(pz + dz, 0, last) - z0
					if local_x < 0 or local_x >= rect.size.x or local_z < 0 or local_z >= rect.size.y:
						continue
					mark[local_z * rect.size.x + local_x] = 1
	if not moving:
		return null

	var before := canvas.get_region_bytes(rect)
	if before.is_empty():
		return null
	var changed := 0
	for index in values.size():
		if mark[index] == 0 or values[index] == level:
			continue
		values[index] = level
		changed += 1
	if changed == 0:
		return null
	canvas.set_height_region(rect, values)
	return {"canvas": canvas, "rect": rect, "before": before}


## Restore the heights a matching apply_grading() token captured. Ignores tokens
## that belong to a canvas that is no longer registered (world reloaded).
func undo_grading(token: Variant) -> void:
	if not (token is Dictionary):
		return
	var data: Dictionary = token
	var canvas: Variant = data.get("canvas")
	if not (canvas is TerrainCanvas) or canvas != get_canvas():
		return
	var rect: Variant = data.get("rect")
	var before: Variant = data.get("before")
	if not (rect is Rect2i) or not (before is PackedByteArray):
		return
	(canvas as TerrainCanvas).set_region_bytes(rect, before)


## Community site grading: a copy of the stored heights over `bounds` (clipped to the
## map) with the pixel lattice that holds them. Pixel (column, row) of the patch sits at
## `origin + Vector2(column, row) * spacing`. `{}` without a canvas or when `bounds`
## misses the map.
func read_height_patch(bounds: Rect2) -> Dictionary:
	var canvas := get_canvas()
	if canvas == null or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return {}
	var last := canvas.get_resolution() - 1
	var corner_a := canvas.world_to_pixel(bounds.position.x, bounds.position.y)
	var corner_b := canvas.world_to_pixel(bounds.end.x, bounds.end.y)
	var x0 := clampi(int(floor(corner_a.x)), 0, last)
	var z0 := clampi(int(floor(corner_a.y)), 0, last)
	var x1 := clampi(int(ceil(corner_b.x)), 0, last)
	var z1 := clampi(int(ceil(corner_b.y)), 0, last)
	if x1 <= x0 or z1 <= z0:
		return {}
	var rect := Rect2i(x0, z0, x1 - x0 + 1, z1 - z0 + 1)
	var heights := canvas.get_height_region(rect)
	if heights.is_empty():
		return {}
	return {
		"rect": rect,
		"origin": canvas.pixel_to_world(float(x0), float(z0)),
		"spacing": canvas.get_pixel_spacing(),
		"width": rect.size.x,
		"height": rect.size.y,
		"heights": heights,
		"min_height": canvas.get_min_height(),
		"max_height": canvas.get_max_height(),
		"water_level": canvas.get_water_level(),
	}


## Write `heights` (one value per pixel of a read_height_patch() patch) back to the map.
## Returns an undo token `{canvas, rect, before, after}` holding the stored values on both
## sides of the write, or null when there is no canvas or nothing changed.
func write_height_patch(patch: Dictionary, heights: PackedFloat32Array) -> Variant:
	var canvas := get_canvas()
	var rect: Variant = patch.get("rect")
	if canvas == null or not (rect is Rect2i):
		return null
	var area: Rect2i = rect
	if heights.size() != area.size.x * area.size.y:
		return null
	var before := canvas.get_height_region(area)
	if before.is_empty():
		return null
	canvas.set_height_region(area, heights)
	var after := canvas.get_height_region(area)
	if after == before:
		return null
	return {"canvas": canvas, "rect": area, "before": before, "after": after}


## Undo a write_height_patch() token. Only pixels that still hold what the token wrote go
## back, so a terrain edit made over the same ground afterwards survives the undo. Returns
## how many pixels were restored.
func undo_height_patch(token: Variant) -> int:
	return _swap_height_patch(token, "after", "before")


## Redo a write_height_patch() token, again only where the ground still holds what the
## undo left. Returns how many pixels were written.
func redo_height_patch(token: Variant) -> int:
	return _swap_height_patch(token, "before", "after")


func _swap_height_patch(token: Variant, expect_key: String, write_key: String) -> int:
	if not (token is Dictionary):
		return 0
	var data: Dictionary = token
	var canvas: Variant = data.get("canvas")
	if not (canvas is TerrainCanvas) or canvas != get_canvas():
		return 0
	var rect: Variant = data.get("rect")
	var expect: Variant = data.get(expect_key)
	var write: Variant = data.get(write_key)
	if not (rect is Rect2i) or not (expect is PackedFloat32Array) or not (write is PackedFloat32Array):
		return 0
	var live := (canvas as TerrainCanvas).get_height_region(rect)
	var wanted: PackedFloat32Array = expect
	var target: PackedFloat32Array = write
	if live.size() != wanted.size() or live.size() != target.size():
		return 0
	var changed := 0
	for index in live.size():
		if live[index] == wanted[index] and live[index] != target[index]:
			live[index] = target[index]
			changed += 1
	if changed > 0:
		(canvas as TerrainCanvas).set_height_region(rect, live)
	return changed


func _in_district(point: Vector3) -> bool:
	return GridManager.is_in_bounds(Vector2(point.x, point.z))
