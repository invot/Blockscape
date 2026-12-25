extends "res://tests/TestCase.gd"

const Traffic := preload("res://systems/roads/RoadTraffic.gd")


func test_paint_frames_the_travel_lanes() -> void:
	var profile := RoadProfile.new()
	var paint := profile.get_marking_bands()
	check_eq(paint.size(), 2, "residential street keeps its open centre")
	check_almost(paint[0].b, -profile.lane_width, 0.001, "left parking edge")
	check_almost(paint[1].a, profile.lane_width, 0.001, "right parking edge")
	profile.parking_l = RoadProfile.Parking.NONE
	profile.sidewalk_r = 1.0
	paint = profile.get_marking_bands()
	var span := profile.get_asphalt_span()
	check_almost(paint[0].a, span[0] + 0.1, 0.001, "plain curb keeps edge stripe")
	check_almost(paint[1].a, span[1] - RoadProfile.PARALLEL_PARKING_WIDTH, 0.001, "one-sided parking")


func test_bays_clear_crosswalks_and_driveways() -> void:
	var slots := RoadMeshBuilder.parking_centres(4.0, 42.0, [], 1)
	check_eq(slots.size(), 5, "five complete bays between two setbacks")
	check_almost(slots[0], 12.6, 0.001, "centred after junction trim")
	check_almost(slots[-1], 37.4, 0.001, "same clearance at other end")
	var cuts := [{"side": 1, "start_m": 27.0, "end_m": 29.0}]
	var free := RoadMeshBuilder.parking_centres(4.0, 42.0, cuts, 1)
	check_eq(free.size(), 3, "both bays overlapping driveway are skipped")
	check_eq(free[2], slots[4], "remaining spaces stay aligned")
	check_eq(RoadMeshBuilder.parking_centres(4.0, 42.0, cuts, -1), slots, "opposite curb unchanged")
	check_true(RoadMeshBuilder.parking_centres(0, 16, [], 1).is_empty(), "no partial bay on short street")


func test_parked_cars_align_with_painted_bays() -> void:
	var net := RoadNetwork.new()
	var a := net.add_node(Vector3.ZERO)
	var b := net.add_node(Vector3(70, 0, 0))
	var segment := net.add_segment(a.id, b.id, RoadProfile.new())
	var aprons := {a.id: 8.1, b.id: 6.1}
	var traffic := Traffic.new()
	check_true(traffic._park(segment, aprons, 20) > 0, "parallel parking is occupied")
	var road := RoadMeshBuilder.build(segment, 8.0, 6.0)
	var marks := RoadMeshBuilder.surface_index(road, "markings")
	var vertices: PackedVector3Array = road.surface_get_arrays(marks)[Mesh.ARRAY_VERTEX]
	for car: MeshInstance3D in traffic.get_children():
		check_almost(absf(car.position.z), 4.6, 0.001, "centred across the parking strip")
		for direction in [-1, 1]:
			var boundary: float = car.position.x + direction * RoadMeshBuilder.BAY_LENGTH_M * 0.5
			var found := false
			for v in vertices:
				if signf(v.z) == signf(car.position.z) and absf(v.z) > 4 and absf(v.x - boundary) < 0.07:
					found = true
					break
			check_true(found, "painted tick at each end of the occupied bay")
	traffic.free()
	net.free()

