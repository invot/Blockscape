class_name MetricsService
extends Node
## Civic metric fields over the district: noise, pollution, traffic, safety,
## education and land value, on a 100 x 100 grid of 4 m cells.
## Contract §5c: sample_noise / sample_pollution / sample_safety /
## sample_education / sample_land_value, get_field, get_cell_size,
## get_revision, recompute_dirty, plus the sentiment feed for Wave 4.
##
## Recompute is dirty-rect driven. A change marks a cell rect; the service owns a
## 5 Hz beat and an off-thread path for a large rect, so a road edit does not
## stall the frame. `recompute_dirty()` is synchronous so a caller (or a test)
## sees fresh values when it returns; the 5 Hz beat uses the asynchronous path.
##
## Sources are read through the facades (`RoadService`) and `ServiceLocator`
## (`&"parcels"`, `&"buildings"`). Every one of them is optional: a district with
## no roads, no parcels and no buildings is a quiet field, not an error.
##
## Two inputs do not arrive as world signals. `BuildingRegistry.move()` and
## `restore(announce = false)` change a building silently, so the frozen command
## stack signals mark the field for a building command instead (B1/B2). Lane V
## publishes live congestion through `set_congestion()` (CR-028); the pollution
## model uses it when present and the static class proxy when not.

const SERVICE_KEY := &"metrics"
## 5 Hz maximum: the trigger-driven path recomputes at most this often.
const RECOMPUTE_INTERVAL_SECONDS := 0.2
## A road edit arrives as a burst (split + N segments); wait for the burst.
const ROAD_DEBOUNCE_SECONDS := 0.25
## Above this many dirty cells the region goes to WorkerThreadPool.
const THREAD_MIN_CELLS := 256
## A change can alter its own neighbourhood (lighting, industry, catchment) and,
## through traffic load, any road it feeds. Both are marked.
const INFLUENCE_PAD_M := 140.0
## A curved segment is handed to the models as a polyline at this step, so a
## bowed road is scored along its arc; a straight segment stays one chord.
const ROAD_SAMPLE_M := 8.0
## Commands that move or restore a building with no world signal (B1/B2).
const BUILDING_COMMANDS := [&"place_building", &"demolish_building", &"relocate_building"]
## A republished congestion value this close to the last one cannot move a field
## value a player can see, so it is not worth a dirty mark.
const CONGESTION_EPSILON := 0.002

@export var config: MetricConfig = null
@export var enable_threads := true

var _fields: Dictionary = {} ## StringName -> MetricField
var _dirty := Rect2i()
var _revision := 0
var _since_last_recompute := 0.0
var _road_pending := false
var _road_wait := 0.0
var _sentiment: Dictionary = {} ## int -> {"mean": float, "count": int}
var _known_building_bounds: Dictionary = {} ## StringName -> Rect2
var _known_parcel_bounds: Dictionary = {} ## StringName -> Rect2
var _congestion: Dictionary = {} ## StringName -> float saturation (CR-028)
var _job: MetricJob = null
var _job_task := -1


func _ready() -> void:
	GridManager.district_changed.connect(_build_fields)
	if config == null:
		config = MetricConfig.new()
	_build_fields()
	ServiceLocator.register(SERVICE_KEY, self)
	EventBus.parcel_changed.connect(_on_parcel_changed)
	EventBus.parcel_removed.connect(_on_parcel_removed)
	EventBus.building_placed.connect(_on_building_changed)
	EventBus.building_removed.connect(_on_building_changed)
	EventBus.road_network_changed.connect(_on_road_network_changed)
	# A relocate, or the undo/redo of any building command, can change a building
	# with no world signal.
	EventBus.command_committed.connect(_on_command_committed)
	EventBus.command_undone.connect(_on_building_reversed)
	EventBus.command_redone.connect(_on_building_reversed)
	# Nothing is measured yet, so the whole grid is stale. _process fills it.
	_mark_full()
	set_process(true)


func _exit_tree() -> void:
	set_process(false)
	_forget(EventBus.parcel_changed, _on_parcel_changed)
	_forget(EventBus.parcel_removed, _on_parcel_removed)
	_forget(EventBus.building_placed, _on_building_changed)
	_forget(EventBus.building_removed, _on_building_changed)
	_forget(EventBus.road_network_changed, _on_road_network_changed)
	_forget(EventBus.command_committed, _on_command_committed)
	_forget(EventBus.command_undone, _on_building_reversed)
	_forget(EventBus.command_redone, _on_building_reversed)
	# A running task must be joined before this node and its config can go away.
	_join_pending()
	ServiceLocator.unregister(SERVICE_KEY, self)


func _forget(source: Signal, target: Callable) -> void:
	if source.is_connected(target):
		source.disconnect(target)


# --- contract §5c -----------------------------------------------------------

func sample_noise(xz: Vector2) -> float:
	return _sample(MetricConfig.NOISE, xz)


func sample_pollution(xz: Vector2) -> float:
	return _sample(MetricConfig.POLLUTION, xz)


func sample_safety(xz: Vector2) -> float:
	return _sample(MetricConfig.SAFETY, xz)


func sample_education(xz: Vector2) -> float:
	return _sample(MetricConfig.EDUCATION, xz)


func sample_land_value(xz: Vector2) -> float:
	return _sample(MetricConfig.LAND_VALUE, xz)


## The live field, row-major (z outer, x inner). Do not mutate: it is the service
## storage. An unknown id returns an empty array rather than null.
func get_field(id: StringName) -> PackedFloat32Array:
	var field := _field(id)
	if field == null:
		return PackedFloat32Array()
	return field.values


func get_cell_size() -> float:
	return float(GridManager.district_size) / MetricConfig.FIELD_SIZE


func get_revision() -> int:
	return _revision


## Apply every dirty cell now. Synchronous by design: the caller that asks for a
## recompute gets current values. The 5 Hz beat in _process uses the off-thread
## path instead, so a large road edit does not stall a frame.
func recompute_dirty() -> void:
	_collect_if_done()
	if _job != null:
		_join_pending()
	if not _dirty.has_area():
		_since_last_recompute = 0.0
		return
	var rect := _take_dirty()
	if enable_threads and _cell_count(rect) >= THREAD_MIN_CELLS:
		_dispatch(rect)
		_join_pending()
	else:
		var sources := _build_sources()
		_apply_result(rect, MetricModels.compute_region(
			sources, rect, get_cell_size(), GridManager.get_bounds().position, config
		))
	_since_last_recompute = 0.0


func set_sentiment(parcel_index: int, mean: float, count: int) -> void:
	if parcel_index < 0:
		return
	_sentiment[parcel_index] = {
		"mean": clampf(mean, 0.0, 100.0),
		"count": maxi(count, 0),
	}


func get_sentiment(parcel_index: int) -> Dictionary:
	var entry: Variant = _sentiment.get(parcel_index)
	if entry == null:
		return {"mean": 0.0, "count": 0}
	var row: Dictionary = entry
	return {"mean": float(row.get("mean", 0.0)), "count": int(row.get("count", 0))}


# --- congestion feed (CR-028) ------------------------------------------------

## Lane V publishes one road segment's saturation (vehicles per hour over
## capacity, 0..inf) at 1 Hz and on every road rebuild. The pollution model folds
## it into its road term; a segment with no published value keeps the static
## class + lane + km/h + building-count proxy, so a district with no mobility
## service still scores. Additive, per CR-028.
func set_congestion(segment_id: StringName, saturation: float) -> void:
	if segment_id == &"":
		return
	var clamped := maxf(saturation, 0.0)
	var previous: float = float(_congestion.get(segment_id, -1.0))
	_congestion[segment_id] = clamped
	if absf(previous - clamped) < CONGESTION_EPSILON:
		return
	_mark_segment(segment_id)


## Mark only the cells a segment can pollute. A segment that left the graph
## marks everything: the field is stale in a place the service cannot locate.
func _mark_segment(segment_id: StringName) -> void:
	if config == null:
		return # _ready marks the whole field before the first recompute.
	var segment := RoadService.get_segment(segment_id)
	if segment == null:
		_mark_full()
		return
	var box := segment.get_aabb()
	var plan_box := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
	_merge_dirty(_cell_rect(
		plan_box, maxf(config.road_pollution_radius_m, config.traffic_radius_m)
	))


# --- 5 Hz beat and off-thread path -----------------------------------------

func _process(delta: float) -> void:
	if _road_pending:
		_road_wait -= delta
		if _road_wait <= 0.0:
			_road_pending = false
			_mark_full()
	_collect_if_done()
	_since_last_recompute += delta
	if _since_last_recompute + 0.000001 < RECOMPUTE_INTERVAL_SECONDS:
		return
	if _job == null and not _dirty.has_area():
		return
	_since_last_recompute = 0.0
	_pump_async()


## Never blocks: dispatches a task or starts collecting one that finished.
func _pump_async() -> void:
	if _job != null:
		return
	if not _dirty.has_area():
		return
	var rect := _take_dirty()
	if enable_threads and _cell_count(rect) >= THREAD_MIN_CELLS:
		_dispatch(rect)
		return
	var sources := _build_sources()
	_apply_result(rect, MetricModels.compute_region(
		sources, rect, get_cell_size(), GridManager.get_bounds().position, config
	))


func _dispatch(rect: Rect2i) -> void:
	var sources := _build_sources()
	_job = MetricJob.new(sources, rect, get_cell_size(), GridManager.get_bounds().position, config)
	_job_task = WorkerThreadPool.add_task(_job.run, false, "metrics recompute")
	if _job_task < 0:
		# No pool slot: never leave a half-started job wedging the beat.
		var result := MetricModels.compute_region(
			sources, rect, get_cell_size(), GridManager.get_bounds().position, config
		)
		_job = null
		_job_task = -1
		_apply_result(rect, result)


func _collect_if_done() -> bool:
	if _job == null or _job_task < 0:
		return false
	if not WorkerThreadPool.is_task_completed(_job_task):
		return false
	_join_pending()
	return true


func _join_pending() -> void:
	if _job == null or _job_task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_job_task)
	var rect := _job.rect
	var result := _job.result
	_job = null
	_job_task = -1
	_apply_result(rect, result)


func _apply_result(rect: Rect2i, result: Dictionary) -> void:
	if result.is_empty() or rect.size.x <= 0 or rect.size.y <= 0:
		return
	for raw_id in MetricConfig.METRIC_IDS:
		var id: StringName = raw_id
		var field := _field(id)
		if field == null:
			continue
		var values: PackedFloat32Array = result.get(id, PackedFloat32Array())
		field.write_region(rect, values)
	_revision += 1


# --- dirty tracking ----------------------------------------------------------

func _on_parcel_changed(parcel_id: StringName) -> void:
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("get_parcel"):
		_mark_full()
		return
	var parcel: Variant = parcels.call("get_parcel", parcel_id)
	if parcel == null:
		_mark_full()
		return
	var bounds := _bounds_of_polygon(_polygon_of(parcel))
	if bounds.size.x > 0.0 or bounds.size.y > 0.0:
		_known_parcel_bounds[parcel_id] = bounds
	_mark_rect(bounds, INFLUENCE_PAD_M)


func _on_parcel_removed(parcel_id: StringName) -> void:
	if _known_parcel_bounds.has(parcel_id):
		var bounds: Rect2 = _known_parcel_bounds[parcel_id]
		_known_parcel_bounds.erase(parcel_id)
		_mark_rect(bounds, INFLUENCE_PAD_M)
		return
	_mark_full()


func _on_building_changed(instance_id: StringName) -> void:
	var buildings := ServiceLocator.get_service(&"buildings")
	if buildings != null and buildings.has_method("get_instance"):
		var instance: Variant = buildings.call("get_instance", instance_id)
		if instance != null and instance.has_method("get_aabb"):
			var bounds: Rect2 = instance.call("get_aabb")
			_known_building_bounds[instance_id] = bounds
			_mark_building_change(bounds)
			return
	if _known_building_bounds.has(instance_id):
		var known: Rect2 = _known_building_bounds[instance_id]
		_known_building_bounds.erase(instance_id)
		_mark_building_change(known)
		return
	_mark_full()


func _on_road_network_changed() -> void:
	_road_pending = true
	_road_wait = ROAD_DEBOUNCE_SECONDS


## B1: `BuildingRegistry.move()` changes a building with no signal, so a relocate
## is invisible to the world triggers and the frozen command stack signal is the
## only announcement. A placement and a demolition already emit `building_placed` /
## `building_removed`, so only a relocate needs this one: a full mark for every
## commit would duplicate the neighbourhood mark on the commonest edit.
func _on_command_committed(cmd: EditorCommand) -> void:
	if cmd == null:
		return
	if cmd.command_name == &"relocate_building":
		_mark_full()


## B2: an undo or a redo can restore a building with `restore(announce = false)`
## — a demolition undo, or the blockers an undone placement puts back — so every
## building command marks the whole field; the 5 Hz beat coalesces it.
func _on_building_reversed(cmd: EditorCommand) -> void:
	if cmd == null:
		return
	if BUILDING_COMMANDS.has(cmd.command_name):
		_mark_full()


## A building changes its own neighbourhood and the roads it feeds: both are
## marked, so a road 40 m away that gained volume refreshes its whole falloff.
func _mark_building_change(bounds: Rect2) -> void:
	_merge_dirty(_cell_rect(bounds, INFLUENCE_PAD_M))
	var centre := bounds.get_center()
	for raw in RoadService.get_segments():
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null or segment.profile.is_path():
			continue
		# The AABB covers the control points, so a curved road near the building is
		# found even when its chord is far away.
		var box := segment.get_aabb()
		var plan_box := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		if not plan_box.grow(config.traffic_search_m + 10.0).has_point(centre):
			continue
		_merge_dirty(_cell_rect(plan_box.grow(config.noise_radius_m), 4.0))


func _mark_rect(world: Rect2, grow: float) -> void:
	_merge_dirty(_cell_rect(world, grow))


func _mark_full() -> void:
	_merge_dirty(Rect2i(0, 0, MetricConfig.FIELD_SIZE, MetricConfig.FIELD_SIZE))


func _merge_dirty(rect: Rect2i) -> void:
	if not rect.has_area():
		return
	_dirty = rect if not _dirty.has_area() else _union(_dirty, rect)


func _take_dirty() -> Rect2i:
	var rect := _dirty
	_dirty = Rect2i()
	return rect


func _cell_rect(world: Rect2, grow: float) -> Rect2i:
	var grown := world.grow(maxf(grow, 0.0))
	var min_cell := Vector2i(
		floori((grown.position.x - GridManager.get_bounds().position.x) / get_cell_size()),
		floori((grown.position.y - GridManager.get_bounds().position.y) / get_cell_size())
	)
	var max_cell := Vector2i(
		floori((grown.position.x + grown.size.x - GridManager.get_bounds().position.x) / get_cell_size()),
		floori((grown.position.y + grown.size.y - GridManager.get_bounds().position.y) / get_cell_size())
	)
	var raw := Rect2i(min_cell, max_cell - min_cell + Vector2i.ONE)
	var min_x := maxi(raw.position.x, 0)
	var min_z := maxi(raw.position.y, 0)
	var max_x := mini(raw.position.x + raw.size.x, MetricConfig.FIELD_SIZE)
	var max_z := mini(raw.position.y + raw.size.y, MetricConfig.FIELD_SIZE)
	if max_x <= min_x or max_z <= min_z:
		return Rect2i()
	return Rect2i(min_x, min_z, max_x - min_x, max_z - min_z)


static func _union(a: Rect2i, b: Rect2i) -> Rect2i:
	if not a.has_area():
		return b
	if not b.has_area():
		return a
	var min_point := Vector2i(
		mini(a.position.x, b.position.x),
		mini(a.position.y, b.position.y)
	)
	var max_point := Vector2i(
		maxi(a.position.x + a.size.x, b.position.x + b.size.x),
		maxi(a.position.y + a.size.y, b.position.y + b.size.y)
	)
	return Rect2i(min_point, max_point - min_point)


static func _cell_count(rect: Rect2i) -> int:
	return maxi(rect.size.x, 0) * maxi(rect.size.y, 0)


# --- sources -----------------------------------------------------------------

## Snapshot every source the models read. Node queries happen here, on the main
## thread; the returned object holds only primitives and is safe on a worker.
func _build_sources() -> MetricSources:
	var sources := MetricSources.new()

	var building_points := PackedVector2Array()
	var served_points := PackedVector2Array()
	var registry := ServiceLocator.get_service(&"buildings")
	if registry != null and registry.has_method("get_all"):
		var rows: Variant = registry.call("get_all")
		if rows is Array:
			for raw in rows:
				var instance: Object = raw
				if instance == null or not is_instance_valid(instance):
					continue
				var bounds := _building_bounds(instance)
				var point := bounds.get_center()
				if bounds.size.x <= 0.0 and bounds.size.y <= 0.0:
					continue
				building_points.append(point)
				var id: StringName = _instance_id(instance)
				if id != &"":
					_known_building_bounds[id] = bounds
				# An accessory stands there, but it is no home, shop or factory of its
				# own and brings no traffic (CR-094).
				if BuildingLotPolicy.is_accessory(instance):
					continue
				served_points.append(point)
				match _classify_building(instance):
					&"industrial":
						sources.industry_points.append(point)
						sources.industry_strength.append(1.0)
					&"school":
						sources.school_points.append(point)
					&"library":
						sources.library_points.append(point)
					&"commercial":
						sources.commercial_points.append(point)

	if not building_points.is_empty():
		sources.building_points = building_points

	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("get_parcels"):
		var rows: Variant = parcels.call("get_parcels")
		if rows is Array:
			for raw in rows:
				var parcel: Object = raw
				if parcel == null or not is_instance_valid(parcel):
					continue
				var polygon: PackedVector2Array = _polygon_of(parcel)
				if polygon.size() < 3:
					continue
				var point := Vector2.ZERO
				if parcel.has_method("get_centroid"):
					point = parcel.call("get_centroid")
				else:
					point = _bounds_of_polygon(polygon).get_center()
				var area := 0.0
				if parcel.has_method("get_area"):
					area = float(parcel.call("get_area"))
				var zone := int(parcel.get("zone"))
				match zone:
					ZoneParcel.Zone.INDUSTRIAL:
						sources.industry_points.append(point)
						sources.industry_strength.append(clampf(0.55 + area / 4000.0, 0.55, 1.5))
					ZoneParcel.Zone.PARK:
						sources.park_points.append(point)
						sources.park_strength.append(clampf(0.55 + area / 6000.0, 0.55, 1.4))
					ZoneParcel.Zone.COMMERCIAL:
						sources.commercial_points.append(point)
				var id: StringName = StringName(str(parcel.get("id")))
				if id != &"":
					_known_parcel_bounds[id] = _bounds_of_polygon(polygon)

	for raw in RoadService.get_segments():
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null or segment.profile.is_path():
			continue
		var points := PackedVector2Array([
			_plan(segment.get_start_position()),
			_plan(segment.get_end_position()),
		])
		if segment.is_curve or segment.control_points.size() > 2:
			var sampled := segment.get_plan_polyline(ROAD_SAMPLE_M)
			if sampled.size() >= 2:
				points = sampled
		var lanes := maxi(segment.profile.lane_fwd + segment.profile.lane_back, 1)
		var served := _count_near(served_points, points, config.traffic_search_m)
		var class_load := clampf(
			config.traffic_base_load
			+ config.traffic_load_per_lane * float(lanes)
			+ config.traffic_load_per_kph * segment.speed_limit_kph,
			0.0,
			1.0
		)
		var load := clampf(
			class_load + config.traffic_load_per_building * float(served), 0.0, 1.0
		)
		var level := (
			config.road_db_base
			+ config.road_db_per_kph * segment.speed_limit_kph
			+ config.road_db_per_lane * float(lanes)
			+ config.road_volume_bonus_db * load
		)
		sources.roads.append({
			"points": points,
			"half_width": segment.profile.get_total_width() * 0.5,
			"sidewalk": segment.profile.get_sidewalk_width(),
			"level_db": level,
			"load": load,
			# -1 means "no live value": the pollution model falls back to `load`.
			"congestion": float(_congestion.get(segment.id, -1.0)),
		})

	return sources


func _classify_building(instance: Object) -> StringName:
	var tag := ""
	var name_text := ""
	var blueprint: Variant = instance.get("blueprint")
	if blueprint != null:
		tag = str(blueprint.get("use_tag")).to_lower()
		name_text = str(blueprint.get("name")).to_lower()
	var blueprint_id := str(instance.get("blueprint_id")).to_lower()
	if tag.contains("school") or name_text.contains("school") or blueprint_id.contains("school"):
		return &"school"
	if tag.contains("library") or name_text.contains("library") or blueprint_id.contains("library"):
		return &"library"
	if tag.contains("industrial") or name_text.contains("factory") or name_text.contains("industry"):
		return &"industrial"
	if tag == "commercial" or tag.contains("retail") or tag.contains("shop"):
		return &"commercial"
	return &"civic" if tag == "civic" else &"other"


func _instance_id(instance: Object) -> StringName:
	return StringName(str(instance.get("id")))


func _building_bounds(instance: Object) -> Rect2:
	if instance.has_method("get_aabb"):
		return instance.call("get_aabb")
	return Rect2()


## Buildings within `radius` of the road's plan polyline. The served count is a
## volume proxy, not a geometric truth.
static func _count_near(
	buildings: PackedVector2Array, road_points: PackedVector2Array, radius: float
) -> int:
	if road_points.size() < 2:
		return 0
	var limit := radius * radius
	var count := 0
	for building in buildings:
		var best := INF
		for index in road_points.size() - 1:
			var closest := Geometry2D.get_closest_point_to_segment(
				building, road_points[index], road_points[index + 1]
			)
			var squared := building.distance_squared_to(closest)
			if squared < best:
				best = squared
		if best <= limit:
			count += 1
	return count


static func _plan(position: Vector3) -> Vector2:
	return Vector2(position.x, position.z)


static func _polygon_of(source: Object) -> PackedVector2Array:
	if source.has_method("get_polygon"):
		var polygon: Variant = source.call("get_polygon")
		if polygon is PackedVector2Array:
			return polygon
	return PackedVector2Array()


static func _bounds_of_polygon(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var min_point := polygon[0]
	var max_point := polygon[0]
	for point in polygon:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)


# --- fields ------------------------------------------------------------------

func _build_fields() -> void:
	for raw_id in MetricConfig.METRIC_IDS:
		var id: StringName = raw_id
		var field := MetricField.new()
		field.setup(
			id,
			MetricConfig.FIELD_SIZE,
			MetricConfig.FIELD_SIZE,
			get_cell_size(),
			GridManager.get_bounds().position,
			_initial_value(id)
		)
		_fields[id] = field


## The value a field holds until the first recompute. It follows the tuned
## config, so a scenario that changes the quiet floor does not read a stale 34.
func _initial_value(id: StringName) -> float:
	if config == null:
		return MetricConfig.neutral_value(id)
	match id:
		MetricConfig.NOISE:
			return config.ambient_db
		MetricConfig.POLLUTION:
			return config.base_pollution
		MetricConfig.SAFETY:
			return config.base_safety
		MetricConfig.EDUCATION:
			return config.education_base
		MetricConfig.LAND_VALUE:
			return 50.0
	return 0.0


func _field(id: StringName) -> MetricField:
	var field: Variant = _fields.get(id)
	if field == null:
		return null
	return field as MetricField


func _sample(id: StringName, xz: Vector2) -> float:
	var field := _field(id)
	if field == null or not field.is_ready():
		return MetricConfig.neutral_value(id)
	return field.sample(xz)
