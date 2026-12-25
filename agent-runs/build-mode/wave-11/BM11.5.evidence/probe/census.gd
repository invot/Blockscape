extends "res://agent-runs/build-mode/wave-7/BM6.2b.evidence/probe/people.gd"
## BM11.5: census.gd <scenario id> | district [porches]: asks MobilityService for the walk from
## every lot to another, and lets the game's own crowd run for a while at the highest speed.


func run() -> void:
	rng.seed = 5
	if arg(1) == "district":
		await district(300)
	else:
		LaunchOptions.request(LaunchOptions.Kind.SCENARIO, StringName(arg(1)))
		await start_main()
		await frames(60)
	var mobility: MobilityService = ServiceLocator.get_service(&"mobility")
	var spots := PackedVector2Array()
	for lot: ZoneParcel in parcels.get_parcels():
		spots.append(lot.get_centroid())
	if spots.is_empty():
		print("RESULT %s: starts without lots" % arg(1))
		return
	var count := {}
	var shown := 0
	var began := Time.get_ticks_usec()
	mobility.get_walk_route(spots[0], spots[1 % spots.size()])
	var first := (Time.get_ticks_usec() - began) / 1000.0
	began = Time.get_ticks_usec()
	for i in spots.size():
		var to := spots[(i + 7) % spots.size()]
		var route := mobility.get_walk_route(spots[i], to)
		count[route["blocked"]] = int(count.get(route["blocked"], 0)) + 1
		var old := mobility.get_route_length(spots[i], to)
		if route["blocked"] != &"" and shown < 6:
			shown += 1
			print("INFO %s from %s to %s, on the street network %.0f m" % [route["blocked"], spots[i], to, old])
	print("RESULT %s: %d lots, %d houses, answers %s, first question %.1f ms, the others %.2f ms each" % [arg(1), spots.size(), lane.registry.get_count(), count, first, (Time.get_ticks_usec() - began) / 1000.0 / spots.size()])
	crowd = main.find_children("*", "CrowdRenderer", true, false)[0]
	GameClock.set_speed(3)
	var until := Time.get_ticks_msec() + 25000
	var most := 0
	while Time.get_ticks_msec() < until:
		await frames(30)
		var them := crowd._slots
		var standing := 0
		for slot in them.high_water:
			if them.agent_index[slot] >= 0 and them._mode[slot] == CrowdProjection.WAITING and not them._unsettled.has(slot) and them.position[slot].distance_to(them.target[slot]) > 1.0:
				standing += 1
		most = maxi(most, standing)
	print("RESULT %s: people drawn %d, most who waited at once %d" % [arg(1), crowd.get_active_count(), most])
