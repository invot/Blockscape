class_name RoadBaselineFixture
extends RefCounted
## A stable, non-player street scene. Coordinates are in metres, X east, Z south.
## Keep the input rows independent of the current network serializer.

const BALANCE := 12_345_678
const WEST := &"west"
const EAST := &"east"


static func district() -> SaveGame:
	var game := SaveGame.new()
	game.district_name = "Mill approach"
	game.provider_versions = {&"roads": 1, &"economy": 1}
	var roads := {"nodes": [], "segments": []}
	var points := {
		"west": Vector3(-60, 0, 0), "junction": Vector3.ZERO, "east": Vector3(60, 0, 0),
		"rise": Vector3(12, 2, -50), "bank": Vector3(55, 2, -50),
		"gate": Vector3(-60, 0, 30), "garden": Vector3(60, 0, 30),
	}
	for id: String in points:
		var point: Vector3 = points[id]
		roads.nodes.append({"id": id, "pos": [point.x, point.y, point.z]})
	# Freeze pre-workshop profile keys. Never call the current serializer for input.
	var profiles := {
		&"street": {"id": "street", "parking_l": 1, "parking_r": 1},
		&"lane": {"id": "lane", "parking_r": 1, "lane_width": 3.0,
			"sidewalk_l": 0.0, "sidewalk_r": 0.0},
		&"walkway": {"id": "walkway", "kind": 1, "lane_fwd": 0, "lane_back": 0,
			"sidewalk_l": 1.6, "sidewalk_r": 1.6},
	}
	for link: Array in [
		["frontage", "west", "junction", &"street"],
		["main", "junction", "east", &"street"],
		["slope", "junction", "rise", &"lane"],
		["deck", "rise", "bank", &"lane"],
		["walk", "gate", "garden", &"walkway"],
	]:
		var row := {
			"id": link[0], "a": link[1], "b": link[2],
			"points": PackedVector3Array([points[link[1]], points[link[2]]]),
			"profile": profiles[link[3]],
		}
		if link[0] == "deck":
			row["bridge"] = true
		roads.segments.append(row)
	game.sections = {&"roads": roads, &"economy": {"balance_cents": BALANCE}}
	return game


static func occupied_lot() -> ZoneParcel:
	var lot := ZoneParcel.new()
	lot.id = &"house_lot"
	lot.assign_polygon(PackedVector2Array([
		Vector2(-42, 8), Vector2(-20, 8), Vector2(-20, 25), Vector2(-42, 25),
	]))
	lot.assign_building(&"cottage", true)
	return lot


static func route(network: RoadNetwork) -> Array[StringName]:
	var graph := LaneGraph.new()
	graph.build(network.get_nodes(), network.get_segments())
	return graph.find_route(WEST, EAST)


## A 15 x 14 grid plus nine eastern spurs. Build fixture rows in one batch
## so the benchmark excludes the cost of 400 incremental UV recalculations.
static func benchmark() -> Dictionary:
	var rows := {"nodes": [], "segments": []}
	var profile := RoadProfileLibrary.new(false).get_profile(&"street").to_dict()
	for z in 14:
		for x in 15:
			var id := z * 15 + x
			var p := Vector3((x - 7) * 24, 0, (z - 7) * 24)
			rows.nodes.append({"id": str(id), "pos": [p.x, p.y, p.z]})
			if x > 0:
				_link(rows, id - 1, id, p - Vector3.RIGHT * 24, p, profile)
			if z > 0:
				_link(rows, id - 15, id, p - Vector3.BACK * 24, p, profile)
			if x == 14 and z < 9:
				var tip := p + Vector3.RIGHT * 24
				rows.nodes.append({"id": str(210 + z), "pos": [tip.x, tip.y, tip.z]})
				_link(rows, id, 210 + z, p, tip, profile)
	var net := RoadNetwork.new()
	net.set_emissions_enabled(false)
	net.apply_state(rows)
	var segments := net.get_segments()
	var nodes := net.get_nodes()
	var graph := LaneGraph.new()
	var begin := Time.get_ticks_usec()
	graph.build(nodes, segments)
	var built := Time.get_ticks_usec()
	var served := 0
	for i in 20:
		if not graph.find_route(StringName(str(i)), StringName(str(218-i))).is_empty():
			served += 1
	var routed := Time.get_ticks_usec()
	var surfaces := 0
	for segment in segments:
		var mesh := RoadMeshBuilder.build(segment)
		if mesh != null and mesh.get_surface_count() > 0:
			surfaces += 1
	var meshed := Time.get_ticks_usec()
	net.free()
	return {"segments": segments.size(), "edges": graph.get_edge_count(), "routes": served,
		"build_us": built - begin, "route_us": routed - built, "surfaces": surfaces,
		"mesh_us": meshed - routed}


static func _link(rows: Dictionary, a: int, b: int, start: Vector3, end: Vector3, profile: Dictionary) -> void:
	rows.segments.append({
		"id": "%d-%d" % [a, b], "a": str(a), "b": str(b),
		"points": PackedVector3Array([start, end]), "profile": profile,
	})
