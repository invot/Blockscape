class_name MetricJob
extends RefCounted
## One off-thread region compute. Owns its snapshot, so the main thread can keep
## mutating the district while this runs; the result is published into `result`
## and read only after WorkerThreadPool reports the task complete.
##
## The job holds no Node and no Resource pointer that the scene could free: the
## snapshot is primitives and the config is read-only tuning.

var rect := Rect2i()
var result: Dictionary = {}
var _sources: MetricSources = null
var _cell_size := MetricConfig.CELL_SIZE
var _origin := MetricConfig.WORLD_MIN
var _config: MetricConfig = null


func _init(
	sources: MetricSources,
	region: Rect2i,
	cell_size: float,
	origin: Vector2,
	config: MetricConfig
) -> void:
	_sources = sources
	rect = region
	_cell_size = cell_size
	_origin = origin
	_config = config


## Runs on a worker thread. Reads the snapshot and writes `result` only.
func run() -> void:
	if _sources == null or _config == null:
		result = {}
		return
	result = MetricModels.compute_region(_sources, rect, _cell_size, _origin, _config)
