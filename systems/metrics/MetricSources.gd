class_name MetricSources
extends RefCounted
## An immutable snapshot of everything the metric models read: roads, industry,
## schools, libraries, parks and developed buildings. It is built on the main
## thread and then read by a WorkerThreadPool task, so it must never hold a Node
## or an Object that could be freed mid-recompute.
##
## Road row: {points: PackedVector2Array, half_width: float, sidewalk: float,
##            level_db: float, load: float}. `points` is the segment's plan
## polyline, so a curved road is scored along its arc and not its chord.
## `load` is the 0..1 volume proxy.

var roads: Array[Dictionary] = []
var industry_points := PackedVector2Array()
var industry_strength := PackedFloat32Array()
var school_points := PackedVector2Array()
var library_points := PackedVector2Array()
var park_points := PackedVector2Array()
var park_strength := PackedFloat32Array()
var building_points := PackedVector2Array()
var commercial_points := PackedVector2Array()
