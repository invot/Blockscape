class_name RoadInspectTarget
extends Resource
## Selection adapter for a road (contract §7, skills/11 §3). `RoadSegment` is lane R's
## data and does not implement the duck-typed inspect contract, so SelectionService
## rejects it; this read-only wrapper implements the contract and delegates every
## row to the segment's own data. CR-020 asks lane R to implement the contract on
## RoadSegment itself; when that lands, `InteractionController.pick()` can return the
## segment and this adapter can be retired without a call-site change.
##
## The wrapper is a Resource on purpose: it survives a frame, it is stored by
## SelectionService, and it holds the segment by reference only for display. It is
## never saved.

const KIND := &"road"

var segment: RoadSegment = null


static func wrap(segment_value: RoadSegment) -> RoadInspectTarget:
	if segment_value == null:
		return null
	var target := RoadInspectTarget.new()
	target.segment = segment_value
	return target


func get_segment_id() -> StringName:
	return segment.id if segment != null else &""


func is_valid() -> bool:
	return segment != null and String(segment.id) != ""


# --- Inspectable contract §7 ------------------------------------------------

func get_inspect_kind() -> StringName:
	return KIND


func get_inspect_title() -> String:
	var profile := _profile()
	if profile == null:
		return "Road"
	var label := str(profile.get("display_name"))
	return label if not label.is_empty() else "Road"


func get_inspect_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if segment == null:
		return rows
	var profile := _profile()
	rows.append({"label": "Length", "value": "%.1f m" % segment.get_length(), "tone": 0})
	rows.append({"label": "Width", "value": "%.1f m" % _width(), "tone": 0})
	if profile != null:
		var kind := int(profile.get("kind")) if profile.get("kind") is int else 0
		rows.append({"label": "Type", "value": _kind_name(kind), "tone": 0})
		var lanes := _lane_count(profile)
		if lanes > 0:
			rows.append({"label": "Lanes", "value": str(lanes), "tone": 0})
	rows.append({
		"label": "Surface",
		"value": EconomyManager.format_cents(_price()),
		"tone": 0,
	})
	return rows


## No actions: bulldozing is the Demolish tool's job, and an action id this lane
## cannot honour would render a dead button.
func get_inspect_actions() -> Array[Dictionary]:
	return []


func get_world_anchor() -> Vector3:
	if segment == null:
		return Vector3.ZERO
	var middle := segment.sample_point(segment.get_length() * 0.5)
	return middle


# --- helpers ----------------------------------------------------------------

func _profile() -> Resource:
	return segment.profile if segment != null else null


func _width() -> float:
	var profile := _profile()
	if profile == null:
		return 0.0
	return float(profile.call("get_total_width"))


func _lane_count(profile: Resource) -> int:
	var lanes := 0
	for field in ["lane_fwd", "lane_back"]:
		var value: Variant = profile.get(field)
		if value is int or value is float:
			lanes += int(value)
	return lanes


func _price() -> int:
	var profile := _profile()
	if profile == null:
		return 0
	var per_meter: Variant = profile.get("cost_per_meter_cents")
	if not (per_meter is int or per_meter is float):
		return 0
	return int(round(float(per_meter) * segment.get_length()))


func _kind_name(kind: int) -> String:
	match kind:
		1:
			return "Walkway"
		2:
			return "Bike path"
	return "Street"
