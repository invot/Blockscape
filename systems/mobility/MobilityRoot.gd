class_name MobilityRoot
extends Node3D
## Lane V root. Main installs this scene when the file exists (contract §10,
## CR-026); it owns the three graphs, registers MobilityService as &"mobility" and
## the &"traffic" overlay, and rebuilds on EventBus.road_network_changed.
##
## Rebuilds are coalesced into one per frame: a road edit that emits several
## signals (a split emits one, a load emits one) must not rebuild the A* three
## times. The rebuild cost is measured and warned about over REBUILD_BUDGET_USEC;
## it is never fatal, because a wall-clock budget is machine-dependent
## (skills/08 §7).
##
## Metrics feed: P3.2 owns &"metrics" and its frozen surface has no congestion
## setter, so this publishes through ServiceLocator only when the service answers
## set_congestion(segment_id, saturation) — the additive seam filed as CR-028. No
## import of the metrics lane anywhere in this file.

const SERVICE_KEY := &"mobility"
const METRICS_KEY := &"metrics"
const CONGESTION_METHOD := &"set_congestion"
## The windowed acceptance's ceiling for one rebuild.
const REBUILD_BUDGET_USEC := 16_000
## Publish congestion to metrics at 1 Hz, not every 10 Hz traffic step.
const METRICS_PUBLISH_TICKS := 20

var _sidewalk := SidewalkGraph.new()
var _lanes := LaneGraph.new()
var _traffic := TrafficSim.new()
var _overlay := TrafficOverlayProvider.new()
var _service: MobilityService = null
var _displaced_overlay: Object = null
var _rebuild_queued := false
var _ticks := 0
var _last_rebuild_usec := 0


func _ready() -> void:
	_service = MobilityService.new()
	_service.name = "MobilityService"
	add_child(_service)
	_service.setup(_sidewalk, _lanes, _traffic)
	_service.set_refresh(_rebuild_waiting)
	ServiceLocator.register(SERVICE_KEY, _service)
	_claim_overlay_id()
	EventBus.road_network_changed.connect(_on_roads_changed)
	EventBus.sim_tick.connect(_on_sim_tick)
	_rebuild()


func _exit_tree() -> void:
	if EventBus.road_network_changed.is_connected(_on_roads_changed):
		EventBus.road_network_changed.disconnect(_on_roads_changed)
	if EventBus.sim_tick.is_connected(_on_sim_tick):
		EventBus.sim_tick.disconnect(_on_sim_tick)
	# Only drop a registration that is still ours: lane M's root and every test fake
	# use the same guard, so a later provider survives an earlier root's teardown.
	if OverlayService.get_provider(TrafficOverlayProvider.OVERLAY_ID) == _overlay:
		OverlayService.unregister_provider(TrafficOverlayProvider.OVERLAY_ID)
		_hand_back_overlay()
	ServiceLocator.unregister(SERVICE_KEY, _service)


## Mobility owns the &"traffic" overlay id (CR-032): lane M's metric root registers
## the same id from MetricConfig.overlay_specs(), so the slot is claimed explicitly
## instead of left to Main's install order. Replacing is deliberate; the displaced
## provider is remembered and handed back on teardown.
func _claim_overlay_id() -> void:
	var existing: Object = OverlayService.get_provider(TrafficOverlayProvider.OVERLAY_ID)
	if existing != null and existing != _overlay:
		_displaced_overlay = existing
		OverlayService.unregister_provider(TrafficOverlayProvider.OVERLAY_ID)
	OverlayService.register_provider(TrafficOverlayProvider.OVERLAY_ID, _overlay)


## Give the id back to the provider this root displaced (lane M's metric overlay,
## usually), so a scene reload does not leave the chip with no provider at all.
func _hand_back_overlay() -> void:
	var previous := _displaced_overlay
	_displaced_overlay = null
	if previous == null or not is_instance_valid(previous):
		return
	OverlayService.register_provider(TrafficOverlayProvider.OVERLAY_ID, previous)


# --- public surface ---------------------------------------------------------

func get_service() -> MobilityService:
	return _service


func get_sidewalk_graph() -> SidewalkGraph:
	return _sidewalk


func get_lane_graph() -> LaneGraph:
	return _lanes


func get_traffic() -> TrafficSim:
	return _traffic


func get_overlay() -> TrafficOverlayProvider:
	return _overlay


func get_last_rebuild_usec() -> int:
	return _last_rebuild_usec


## Rebuild now. Public so a test (or a scripted acceptance) can force the pass the
## signal would have queued.
func rebuild_now() -> void:
	_rebuild()


# --- signal handlers --------------------------------------------------------

## A road edit can emit several times in one frame. Coalesce to one rebuild.
func _on_roads_changed() -> void:
	if _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild_deferred.call_deferred()


func _rebuild_deferred() -> void:
	_rebuild_waiting()


## The rebuild a road edit asked for, if nobody did it yet.
func _rebuild_waiting() -> void:
	if not _rebuild_queued:
		return
	_rebuild_queued = false
	_rebuild()


## 20 Hz from GameClock; TrafficSim keeps its own 10 Hz divisor.
func _on_sim_tick(_tick: int) -> void:
	_traffic.advance_tick()
	_ticks += 1
	if _ticks % METRICS_PUBLISH_TICKS == 0:
		_publish_metrics()


# --- rebuild ----------------------------------------------------------------

func _rebuild() -> void:
	var started := Time.get_ticks_usec()
	var nodes := RoadService.get_nodes()
	var segments := RoadService.get_segments()
	_sidewalk.build(nodes, segments)
	_lanes.build(nodes, segments)
	_traffic.setup(_lanes)
	var records: Dictionary = {}
	for node in nodes:
		if node != null and not node.junction.is_empty():
			records[node.id] = node.junction.duplicate(true)
	_traffic.set_junction_records(records)
	_overlay.setup(_traffic, segments)
	_last_rebuild_usec = Time.get_ticks_usec() - started
	if _service != null:
		_service.set_last_rebuild_usec(_last_rebuild_usec)
	if _last_rebuild_usec > REBUILD_BUDGET_USEC:
		push_warning(
			"PERF mobility rebuild: %d us > %d us budget (%d segments)"
			% [_last_rebuild_usec, REBUILD_BUDGET_USEC, segments.size()]
		)
	_publish_metrics()


## Duck-typed, null-safe metrics feed. P3.2 ships no congestion method today, so a
## service without it is skipped silently — the lane must work with or without it.
## A lane-less ribbon (WALKWAY/BIKE) carries no motor traffic: publishing 0 for it
## would read as "free-flowing road" to the pollution model (P3.3 fix B5).
func _publish_metrics() -> void:
	var metrics: Object = ServiceLocator.get_service(METRICS_KEY)
	if metrics == null or not metrics.has_method(CONGESTION_METHOD):
		return
	for segment in RoadService.get_segments():
		if segment == null or segment.profile == null or segment.profile.is_path():
			continue
		metrics.call(CONGESTION_METHOD, segment.id, _traffic.get_saturation(segment.id))
