class_name AgentTickJob
extends RefCounted
## One Tier A step wrapped for WorkerThreadPool, the same shape as MetricJob.
## It writes only `table` (the back buffer) and reads only `anchors` (an immutable
## snapshot), so it needs no lock and no Node access (skills/00 §4).
##
## The no-lock argument, stated: the step writes the `state`, `route_*`, `plan_*`
## and `distance_m` columns and no identity column (id, household, home/work, age,
## income, alive, jitter, sentiment). The main thread owns those, and it hands them
## to the back buffer only when no task is running (AgentTable.adopt_columns_from
## in SimService._after_step). Packed arrays are copy-on-write, so a main-thread
## write during a step splits its buffer instead of touching the worker's.

var table: AgentTable
var anchors: ParcelAnchors
var minute_of_day: int
var step_seconds: float


func _init(
	back_table: AgentTable,
	parcel_anchors: ParcelAnchors,
	step_minute: int,
	game_seconds: float
) -> void:
	table = back_table
	anchors = parcel_anchors
	minute_of_day = step_minute
	step_seconds = game_seconds


func run() -> void:
	AgentSimulation.step_table(table, anchors, minute_of_day, step_seconds)
