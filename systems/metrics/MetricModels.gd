class_name MetricModels
extends RefCounted
## Pure scalar-field maths for the civic metrics. No nodes, no services, no scene
## tree: the same code runs inline on the main thread and inside a
## WorkerThreadPool task, so the off-thread path cannot drift from the inline one.
##
## Every metric is a field over the 4 m grid:
##   noise      dB(A), road class + traffic volume + industry, inverse-distance
##   pollution  AQI 0..100, industry + road congestion (lane V's live saturation
##              when published, otherwise the static class/volume proxy)
##   traffic    congestion index 0..100, the UtilityBar's Traffic overlay
##   safety     0..100, lighting density + park sightlines + response proxy
##   education  0..100, school catchment + library coverage
##   land value 0..100, weighted blend, read by buildings through sample_land_value
##
## Sources are scattered into a region buffer rather than gathered per cell: a
## road touches ~900 cells once, not 10,000 cells each scanning every road.

const LN10 := 2.302585092994046
const MAX_DB := 120
const FAR_DISTANCE := 1.0e9


## Working buffers for one region. A nested class so the mutable arrays live on
## one object; packed arrays passed as bare arguments are copy-on-write and a
## helper's writes would be lost.
class Buffers:
	extends RefCounted

	var width := 0
	var height := 0
	var noise_power := PackedFloat32Array()
	var pollution := PackedFloat32Array()
	var traffic := PackedFloat32Array()
	var road_distance := PackedFloat32Array()
	var safety := PackedFloat32Array()
	var school := PackedFloat32Array()
	var library := PackedFloat32Array()
	var commercial := PackedFloat32Array()


## Compute one cell rect. Returns
## {width, height, noise, pollution, traffic, safety, education, land_value}.
static func compute_region(
	sources: MetricSources,
	rect: Rect2i,
	cell_size: float,
	origin: Vector2,
	config: MetricConfig
) -> Dictionary:
	var width := maxi(rect.size.x, 0)
	var height := maxi(rect.size.y, 0)
	if width == 0 or height == 0 or config == null or sources == null:
		return _empty_result()
	if cell_size <= 0.0:
		return _empty_result()

	var count := width * height
	var buffers := Buffers.new()
	buffers.width = width
	buffers.height = height
	buffers.noise_power.resize(count)
	buffers.noise_power.fill(_db_to_power(config.ambient_db))
	buffers.pollution.resize(count)
	buffers.pollution.fill(config.base_pollution)
	buffers.traffic.resize(count)
	buffers.road_distance.resize(count)
	buffers.road_distance.fill(FAR_DISTANCE)
	buffers.safety.resize(count)
	buffers.safety.fill(config.base_safety)
	buffers.school.resize(count)
	buffers.library.resize(count)
	buffers.commercial.resize(count)

	var power_by_db := PackedFloat32Array()
	power_by_db.resize(MAX_DB + 1)
	for decibel in power_by_db.size():
		power_by_db[decibel] = _db_to_power(float(decibel))
	# Industry can reach further than a road: size the table for the longer radius,
	# or a retuned scenario clamps far industry noise to the last road entry (B4).
	var attenuation := _attenuation_table(
		config.noise_reference_m,
		maxf(config.noise_radius_m, config.industrial_noise_radius_m)
	)

	for raw_road in sources.roads:
		_scatter_road(buffers, raw_road, rect, cell_size, origin, config, attenuation, power_by_db)
	for index in sources.industry_points.size():
		_scatter_industry(
			buffers,
			sources.industry_points[index],
			sources.industry_strength[index] if index < sources.industry_strength.size() else 1.0,
			rect,
			cell_size,
			origin,
			config,
			attenuation,
			power_by_db
		)
	for index in sources.school_points.size():
		_scatter_coverage(
			buffers.school, sources.school_points[index], rect, cell_size, origin,
			config.school_radius_m, config.school_full_radius_ratio
		)
	for index in sources.library_points.size():
		_scatter_coverage(
			buffers.library, sources.library_points[index], rect, cell_size, origin,
			config.library_radius_m, config.library_full_radius_ratio
		)
	for index in sources.park_points.size():
		_scatter_park(
			buffers,
			sources.park_points[index],
			sources.park_strength[index] if index < sources.park_strength.size() else 1.0,
			rect,
			cell_size,
			origin,
			config
		)
	for index in sources.building_points.size():
		_scatter_building(buffers, sources.building_points[index], rect, cell_size, origin, config)
	for index in sources.commercial_points.size():
		_scatter_commercial(buffers, sources.commercial_points[index], rect, cell_size, origin, config)

	return _finalize(buffers, config)


# --- source scatter ----------------------------------------------------------

static func _scatter_road(
	buffers: Buffers,
	road: Dictionary,
	rect: Rect2i,
	cell_size: float,
	origin: Vector2,
	config: MetricConfig,
	attenuation: PackedFloat32Array,
	power_by_db: PackedFloat32Array
) -> void:
	var points: PackedVector2Array = road.get("points", PackedVector2Array())
	if points.size() < 2:
		return
	var half_width: float = float(road.get("half_width", 0.0))
	var level_db: float = float(road.get("level_db", config.ambient_db))
	var load: float = clampf(float(road.get("load", 0.0)), 0.0, 1.0)
	# CR-028: -1 when lane V has published no saturation for this segment.
	var live_congestion: float = float(road.get("congestion", -1.0))
	var pollution_load := load
	if live_congestion >= 0.0:
		pollution_load = clampf(live_congestion, 0.0, 1.0)
	var sidewalk: float = float(road.get("sidewalk", 0.0))
	var radius := maxf(config.noise_radius_m, config.traffic_radius_m)
	radius = maxf(radius, config.road_pollution_radius_m)
	radius = maxf(radius, config.road_lighting_radius_m)
	var min_world := points[0]
	var max_world := points[0]
	for point in points:
		min_world.x = minf(min_world.x, point.x)
		min_world.y = minf(min_world.y, point.y)
		max_world.x = maxf(max_world.x, point.x)
		max_world.y = maxf(max_world.y, point.y)
	var bounds := _source_bounds(rect, min_world, max_world, radius, cell_size, origin)
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var has_light := sidewalk > 0.5
	for cell_z in range(bounds.position.y, bounds.position.y + bounds.size.y):
		var row := (cell_z - rect.position.y) * buffers.width
		for cell_x in range(bounds.position.x, bounds.position.x + bounds.size.x):
			var point := _cell_point(origin, cell_size, cell_x, cell_z)
			# Distance to the real polyline, not the chord: a bowed road would
			# otherwise be scored as a straight line through empty lots.
			var best_squared := INF
			for index in points.size() - 1:
				var closest := Geometry2D.get_closest_point_to_segment(
					point, points[index], points[index + 1]
				)
				var squared := point.distance_squared_to(closest)
				if squared < best_squared:
					best_squared = squared
			var free := maxf(sqrt(best_squared) - half_width, 0.0)
			var index := row + (cell_x - rect.position.x)
			if free < buffers.road_distance[index]:
				buffers.road_distance[index] = free
			if free < config.noise_radius_m:
				var decibel := level_db + _attenuation_at(attenuation, free)
				var bucket := clampi(int(round(decibel)), 0, MAX_DB)
				buffers.noise_power[index] += power_by_db[bucket]
			if free < config.traffic_radius_m:
				var congestion := load * (1.0 - free / config.traffic_radius_m)
				if congestion > buffers.traffic[index]:
					buffers.traffic[index] = congestion
			if free < config.road_pollution_radius_m:
				buffers.pollution[index] += (
					config.road_pollution_aqi
					* pollution_load
					* (1.0 - free / config.road_pollution_radius_m)
				)
			if has_light and free < config.road_lighting_radius_m:
				buffers.safety[index] += (
					config.road_lighting * (1.0 - free / config.road_lighting_radius_m)
				)


static func _scatter_industry(
	buffers: Buffers,
	point: Vector2,
	strength: float,
	rect: Rect2i,
	cell_size: float,
	origin: Vector2,
	config: MetricConfig,
	attenuation: PackedFloat32Array,
	power_by_db: PackedFloat32Array
) -> void:
	var radius := maxf(config.industry_pollution_radius_m, config.industrial_noise_radius_m)
	var bounds := _source_bounds(rect, point, point, radius, cell_size, origin)
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var weight := clampf(strength, 0.25, 1.5)
	for cell_z in range(bounds.position.y, bounds.position.y + bounds.size.y):
		var row := (cell_z - rect.position.y) * buffers.width
		for cell_x in range(bounds.position.x, bounds.position.x + bounds.size.x):
			var distance := _cell_point(origin, cell_size, cell_x, cell_z).distance_to(point)
			var index := row + (cell_x - rect.position.x)
			if distance < config.industry_pollution_radius_m:
				var fade := 1.0 - distance / config.industry_pollution_radius_m
				buffers.pollution[index] += config.industry_pollution_aqi * weight * fade
				buffers.safety[index] -= 5.0 * weight * fade
			if distance < config.industrial_noise_radius_m:
				var decibel := config.industrial_noise_db + _attenuation_at(attenuation, distance)
				var bucket := clampi(int(round(decibel)), 0, MAX_DB)
				buffers.noise_power[index] += power_by_db[bucket]


static func _scatter_coverage(
	target: PackedFloat32Array,
	point: Vector2,
	rect: Rect2i,
	cell_size: float,
	origin: Vector2,
	radius: float,
	full_ratio: float
) -> void:
	var bounds := _source_bounds(rect, point, point, radius, cell_size, origin)
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var full := radius * clampf(full_ratio, 0.0, 1.0)
	for cell_z in range(bounds.position.y, bounds.position.y + bounds.size.y):
		var row := (cell_z - rect.position.y) * rect.size.x
		for cell_x in range(bounds.position.x, bounds.position.x + bounds.size.x):
			var distance := _cell_point(origin, cell_size, cell_x, cell_z).distance_to(point)
			if distance >= radius:
				continue
			var coverage := 1.0 if distance <= full else 1.0 - smoothstep(full, radius, distance)
			var index := row + (cell_x - rect.position.x)
			if coverage > target[index]:
				target[index] = coverage


static func _scatter_park(
	buffers: Buffers,
	point: Vector2,
	strength: float,
	rect: Rect2i,
	cell_size: float,
	origin: Vector2,
	config: MetricConfig
) -> void:
	var radius := config.park_radius_m
	var bounds := _source_bounds(rect, point, point, radius, cell_size, origin)
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var weight := clampf(strength, 0.25, 1.5)
	for cell_z in range(bounds.position.y, bounds.position.y + bounds.size.y):
		var row := (cell_z - rect.position.y) * buffers.width
		for cell_x in range(bounds.position.x, bounds.position.x + bounds.size.x):
			var distance := _cell_point(origin, cell_size, cell_x, cell_z).distance_to(point)
			if distance >= radius:
				continue
			buffers.safety[row + (cell_x - rect.position.x)] += (
				config.park_safety * weight * (1.0 - distance / radius)
			)


static func _scatter_building(
	buffers: Buffers,
	point: Vector2,
	rect: Rect2i,
	cell_size: float,
	origin: Vector2,
	config: MetricConfig
) -> void:
	var radius := config.building_lighting_radius_m
	var bounds := _source_bounds(rect, point, point, radius, cell_size, origin)
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	for cell_z in range(bounds.position.y, bounds.position.y + bounds.size.y):
		var row := (cell_z - rect.position.y) * buffers.width
		for cell_x in range(bounds.position.x, bounds.position.x + bounds.size.x):
			var distance := _cell_point(origin, cell_size, cell_x, cell_z).distance_to(point)
			if distance >= radius:
				continue
			buffers.safety[row + (cell_x - rect.position.x)] += (
				config.building_lighting * (1.0 - distance / radius)
			)


static func _scatter_commercial(
	buffers: Buffers,
	point: Vector2,
	rect: Rect2i,
	cell_size: float,
	origin: Vector2,
	config: MetricConfig
) -> void:
	var radius := config.commercial_radius_m
	var bounds := _source_bounds(rect, point, point, radius, cell_size, origin)
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	for cell_z in range(bounds.position.y, bounds.position.y + bounds.size.y):
		var row := (cell_z - rect.position.y) * buffers.width
		for cell_x in range(bounds.position.x, bounds.position.x + bounds.size.x):
			var distance := _cell_point(origin, cell_size, cell_x, cell_z).distance_to(point)
			if distance >= radius:
				continue
			var index := row + (cell_x - rect.position.x)
			buffers.commercial[index] = maxf(buffers.commercial[index], 1.0 - distance / radius)


# --- final combine -----------------------------------------------------------

static func _finalize(buffers: Buffers, config: MetricConfig) -> Dictionary:
	var count := buffers.width * buffers.height
	var noise := PackedFloat32Array()
	noise.resize(count)
	var pollution := PackedFloat32Array()
	pollution.resize(count)
	var traffic := PackedFloat32Array()
	traffic.resize(count)
	var safety := PackedFloat32Array()
	safety.resize(count)
	var education := PackedFloat32Array()
	education.resize(count)
	var land_value := PackedFloat32Array()
	land_value.resize(count)

	var weight_total := (
		maxf(config.value_weight_noise, 0.0)
		+ maxf(config.value_weight_pollution, 0.0)
		+ maxf(config.value_weight_safety, 0.0)
		+ maxf(config.value_weight_education, 0.0)
		+ maxf(config.value_weight_access, 0.0)
	)
	if weight_total <= 0.0001:
		weight_total = 1.0
	var noise_span := maxf(config.land_value_bad_db - config.land_value_good_db, 1.0)
	var access_span := maxf(
		config.response_distance_zero_m - config.response_distance_full_m, 1.0
	)

	for index in count:
		var noise_db := 10.0 * log(buffers.noise_power[index]) / LN10
		var aqi := clampf(buffers.pollution[index], 0.0, 100.0)
		var congestion := clampf(buffers.traffic[index] * 100.0, 0.0, 100.0)
		var distance := buffers.road_distance[index]
		var access := 0.0
		var response := 0.0
		if distance < FAR_DISTANCE * 0.5:
			access = clampf(
				1.0 - (distance - config.response_distance_full_m) / access_span, 0.0, 1.0
			)
			response = access
		var safety_score := buffers.safety[index]
		safety_score -= config.response_penalty * (1.0 - response)
		safety_score = clampf(safety_score, 0.0, 100.0)
		var education_score := clampf(
			config.education_base
			+ config.school_education * buffers.school[index]
			+ config.library_education * buffers.library[index],
			0.0,
			100.0
		)
		var noise_score := clampf(
			(config.land_value_bad_db - noise_db) / noise_span * 100.0, 0.0, 100.0
		)
		var blend := (
			maxf(config.value_weight_noise, 0.0) * noise_score
			+ maxf(config.value_weight_pollution, 0.0) * (100.0 - aqi)
			+ maxf(config.value_weight_safety, 0.0) * safety_score
			+ maxf(config.value_weight_education, 0.0) * education_score
			+ maxf(config.value_weight_access, 0.0) * access * 100.0
		)
		blend = blend / weight_total
		blend += config.commercial_value_bonus * buffers.commercial[index]

		noise[index] = noise_db
		pollution[index] = aqi
		traffic[index] = congestion
		safety[index] = safety_score
		education[index] = education_score
		land_value[index] = clampf(blend, 0.0, 100.0)

	return {
		"width": buffers.width,
		"height": buffers.height,
		MetricConfig.NOISE: noise,
		MetricConfig.POLLUTION: pollution,
		MetricConfig.TRAFFIC: traffic,
		MetricConfig.SAFETY: safety,
		MetricConfig.EDUCATION: education,
		MetricConfig.LAND_VALUE: land_value,
	}


# --- helpers -----------------------------------------------------------------

## Cell centre in plan space. One definition keeps every scatter on the same
## half-cell offset.
static func _cell_point(origin: Vector2, cell_size: float, cell_x: int, cell_z: int) -> Vector2:
	return origin + Vector2(
		(float(cell_x) + 0.5) * cell_size,
		(float(cell_z) + 0.5) * cell_size
	)


## Cell rect (clamped to `rect`) that a point or segment can touch within `radius`.
static func _source_bounds(
	rect: Rect2i,
	start: Vector2,
	end: Vector2,
	radius: float,
	cell_size: float,
	origin: Vector2
) -> Rect2i:
	var min_world := Vector2(minf(start.x, end.x), minf(start.y, end.y)) - Vector2(radius, radius)
	var max_world := Vector2(maxf(start.x, end.x), maxf(start.y, end.y)) + Vector2(radius, radius)
	var min_x := maxi(rect.position.x, floori((min_world.x - origin.x) / cell_size))
	var max_x := mini(rect.position.x + rect.size.x, floori((max_world.x - origin.x) / cell_size) + 1)
	var min_z := maxi(rect.position.y, floori((min_world.y - origin.y) / cell_size))
	var max_z := mini(rect.position.y + rect.size.y, floori((max_world.y - origin.y) / cell_size) + 1)
	return Rect2i(Vector2i(min_x, min_z), Vector2i(maxi(max_x - min_x, 0), maxi(max_z - min_z, 0)))


## Level loss at an integer metre distance, quoted against `reference_m`.
static func _attenuation_table(reference_m: float, radius: float) -> PackedFloat32Array:
	var reference := maxf(reference_m, 0.5)
	var size := maxi(int(ceil(radius)) + 2, 2)
	var table := PackedFloat32Array()
	table.resize(size)
	for metre in size:
		# At or inside the reference distance the level is the quoted class level;
		# beyond it, inverse-square-ish spreading (-6 dB per doubling).
		table[metre] = -20.0 * log(maxf(float(metre), reference) / reference) / LN10
	return table


static func _attenuation_at(table: PackedFloat32Array, distance: float) -> float:
	if table.is_empty():
		return 0.0
	return table[clampi(int(floor(distance)), 0, table.size() - 1)]


static func _db_to_power(decibel: float) -> float:
	return pow(10.0, decibel * 0.1)


static func _empty_result() -> Dictionary:
	return {
		"width": 0,
		"height": 0,
		MetricConfig.NOISE: PackedFloat32Array(),
		MetricConfig.POLLUTION: PackedFloat32Array(),
		MetricConfig.TRAFFIC: PackedFloat32Array(),
		MetricConfig.SAFETY: PackedFloat32Array(),
		MetricConfig.EDUCATION: PackedFloat32Array(),
		MetricConfig.LAND_VALUE: PackedFloat32Array(),
	}
