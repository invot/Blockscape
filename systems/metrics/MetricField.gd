class_name MetricField
extends RefCounted
## One square scalar field: a PackedFloat32Array plus the metadata needed to map
## world XZ to a cell and back. Index order is row-major, z outer then x, which is
## also the order a heatmap image is written in.
##
## The field never decides when it is stale; MetricsService owns the dirty rect.

var id: StringName = &""
var width := 0
var height := 0
var cell_size := MetricConfig.CELL_SIZE
var origin := MetricConfig.WORLD_MIN
var values := PackedFloat32Array()


func setup(
	p_id: StringName,
	p_width: int,
	p_height: int,
	p_cell_size: float,
	p_origin: Vector2,
	fill_value: float
) -> void:
	id = p_id
	width = maxi(p_width, 0)
	height = maxi(p_height, 0)
	cell_size = maxf(p_cell_size, 0.001)
	origin = p_origin
	values.resize(width * height)
	values.fill(fill_value)


func is_ready() -> bool:
	return width > 0 and height > 0 and values.size() == width * height


## Bilinear sample at a world XZ. Outside the district clamps to the edge cell, so
## a building on the boundary gets a real value instead of a zero.
func sample(xz: Vector2) -> float:
	if not is_ready():
		return 0.0
	var gx := (xz.x - origin.x) / cell_size - 0.5
	var gz := (xz.y - origin.y) / cell_size - 0.5
	var x0 := clampi(floori(gx), 0, width - 1)
	var z0 := clampi(floori(gz), 0, height - 1)
	var x1 := mini(x0 + 1, width - 1)
	var z1 := mini(z0 + 1, height - 1)
	var tx := clampf(gx - float(x0), 0.0, 1.0)
	var tz := clampf(gz - float(z0), 0.0, 1.0)
	var v00 := values[z0 * width + x0]
	var v10 := values[z0 * width + x1]
	var v01 := values[z1 * width + x0]
	var v11 := values[z1 * width + x1]
	return lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), tz)


## Copy a computed region back into the field. `region` must be width x height of
## the rect, row-major. Called on the main thread only.
func write_region(rect: Rect2i, region: PackedFloat32Array) -> void:
	if not is_ready() or rect.size.x <= 0 or rect.size.y <= 0:
		return
	# A dirty rect can outlive the field it was built for (a resize, a reload). Refuse
	# the whole write instead of indexing past values[] partway through the rows.
	var end_x := rect.position.x + rect.size.x
	var end_y := rect.position.y + rect.size.y
	if rect.position.x < 0 or rect.position.y < 0 or end_x > width or end_y > height:
		push_warning("MetricField.write_region('%s'): rect %s is not inside the %d x %d field." % [
			String(id), str(rect), width, height
		])
		return
	if region.size() != rect.size.x * rect.size.y:
		push_warning("MetricField.write_region('%s'): %d values for %d cells." % [
			String(id), region.size(), rect.size.x * rect.size.y
		])
		return
	for local_z in rect.size.y:
		var target_row := (rect.position.y + local_z) * width + rect.position.x
		var source_row := local_z * rect.size.x
		for local_x in rect.size.x:
			values[target_row + local_x] = region[source_row + local_x]
