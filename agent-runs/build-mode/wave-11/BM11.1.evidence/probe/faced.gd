extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## May a street that houses face be bulldozed? Asks the rule for every street of a small town and works out
## independently which lots would be left without one, then clicks with the bulldozer on one of each kind.
## Runs in S/w10 too: the RESULT lines must be the same. faced.gd <tag>

const NEAR_M := 3.5 ## a side of the lot this close to the edge of a street counts as facing it; a back avenue 2.8 m off does too


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(900_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for lot in lots().slice(0, 14):
		build_on(lot, custom(lane.registry.get_count()))
	var network := RoadService.get_network()
	# One house at a dead end of its own, on a drawn lot: its only street.
	var single := network.plan_placement(&"", ground(-60, -100), ground(-60, -40), RoadProfileLibrary.new(false).get_profile(&"street"), false, 0.0)
	check(single["ok"] and CommandStack.commit(RoadCommand.new(network, single)), "a street on its own %s" % single.get("reason", ""))
	var area := parcels.add_community(PackedVector2Array([Vector2(-56, -100), Vector2(-10, -100), Vector2(-10, -40), Vector2(-56, -40)]), "Alone")
	var edge: float = -60 + network.get_segments()[-1].get_total_width() * 0.5
	var lot := ZoneParcel.new()
	lot.id = &"parcel_alone"
	lot.community_id = area
	lot.assign_polygon(PackedVector2Array([Vector2(edge, -85), Vector2(edge + 26, -85), Vector2(edge + 26, -60), Vector2(edge, -60)]), 0.0)
	check(CommandStack.commit(ZoneCommand.create(parcels, lot)), "a lot of its own")
	print("INFO the house alone: ", build_on(parcels.get_parcel(&"parcel_alone"), custom(3)) != null, " ", _last_refusal())
	await frames(30)
	var kinds := {}
	for segment in network.get_segments():
		if segment.is_private():
			continue
		var said := RoadClearance.removal_problem(network, segment)
		var faced: Array[StringName] = []
		var left: Array[StringName] = []
		for home in lane.registry.get_all():
			var own := parcels.get_parcel(home.parcel_id)
			if own == null or not _fronts(own.get_polygon(), segment):
				continue
			faced.append(own.id)
			if not network.get_segments().any(func(other: RoadSegment) -> bool: return other != segment and not other.is_private() and _fronts(own.get_polygon(), other)):
				left.append(own.id)
		var line := segment.get_plan_polyline()
		print("RESULT street %s to %s | faced by %d built lots, %d have no other | %s" % [line[0].round(), line[-1].round(), faced.size(), left.size(), "may go" if said.is_empty() else said.get_slice(".", 0)])
		if left.size() > 0 and said.is_empty():
			check(false, "a street goes although %s have no other" % [left])
			for id in left:
				var own := parcels.get_parcel(id)
				var near := []
				for other in network.get_segments():
					if other != segment and not other.is_private():
						var gap := INF
						var plan := other.get_plan_polyline()
						for i in own.get_polygon().size():
							for j in plan.size() - 1:
								var pair := Geometry2D.get_closest_points_between_segments(own.get_polygon()[i], own.get_polygon()[(i + 1) % own.get_polygon().size()], plan[j], plan[j + 1])
								gap = minf(gap, pair[0].distance_to(pair[1]) - other.get_total_width() * 0.5)
						if gap < 14.0:
							near.append("%s to %s, %.1f m off" % [plan[0].round(), plan[-1].round(), gap])
				print("INFO   %s %s front %s: other streets near: %s" % [id, ZoneGeom.bounds(own.get_polygon()), own.frontage_dir.snappedf(0.01), near])
		kinds["%s, %s" % ["faced" if faced.size() > 0 else "not faced", "goes" if said.is_empty() else "stays"]] = segment.id
	GameState.set_mode(GameState.Mode.BUILD)
	await frames(20)
	EventBus.action_requested.emit(&"tool:demolish", null)
	await frames(10)
	var rig: RTSCamera3D = main.get_node("%RTSCamera3D")
	for kind: String in kinds:
		var segment := network.get_segment(kinds[kind])
		if segment == null:
			continue
		var mid := segment.sample_point(segment.get_length() * 0.55)
		rig.set_view(mid, 25.0, 55.0, 70.0)
		await frames(25)
		var pixel := to_screen(mid)
		move_to(pixel - Vector2(6, 4))
		await frames(3)
		move_to(pixel)
		await frames(10)
		await shot("%s_faced_%s" % [arg(1, "now"), kind.validate_filename().replace(" ", "_").replace(",", "")])
		var money := EconomyManager.get_balance_cents()
		var had := network.get_segment_count()
		var steps := CommandStack.get_undo_count()
		await click(pixel)
		await frames(12)
		var gone := network.get_segment(kinds[kind]) == null
		print("RESULT click | %s | gone %s, roads %d to %d, undo steps %d" % [kind, gone, had, network.get_segment_count(), CommandStack.get_undo_count() - steps])
		check(gone == kind.ends_with("goes"), "the click does what the rule says")
		if CommandStack.get_undo_count() > steps:
			CommandStack.undo()
			await frames(10)
			check(network.get_segment_count() == had and EconomyManager.get_balance_cents() == money, "undone to the cent")


func _last_refusal() -> int:
	return _refusals


func _fronts(polygon: PackedVector2Array, segment: RoadSegment) -> bool:
	var line := segment.get_plan_polyline()
	var reach := segment.get_total_width() * 0.5 + NEAR_M
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var touching := 0
		for k in 11: # a side lies along the street, a corner alone does not
			var p := a.lerp(b, k / 10.0)
			for j in line.size() - 1:
				if Geometry2D.get_closest_point_to_segment(p, line[j], line[j + 1]).distance_to(p) < reach:
					touching += 1
					break
		if touching >= 5:
			return true
	return false


func ground(x: float, z: float) -> Vector3:
	return Vector3(x, TerrainService.get_height_at(x, z), z)
