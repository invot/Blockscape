extends "res://agent-runs/build-mode/wave-6/BM6.5.evidence/probe/crowded.gd"
## What the fences cost after a change, with 223 fences and 300 houses. near.gd 300 why
## Medians of `ROUNDS`: the fence field's own share of a frame, away from fences and beside one.

const ROUNDS := 15


func why(homes: Array[BuildingInstance]) -> void:
	var map := TerrainService.get_canvas().protection
	var plain: Array[float] = []
	for i in ROUNDS:
		var from := Time.get_ticks_usec()
		map.update()
		plain.append((Time.get_ticks_usec() - from) / 1000.0)
	print("RESULT fences %d | protection.update() with nothing changed p50 %.2f ms" % [fences.get_fences().size(), pct(plain, 0.5)])
	fences.set_process(false)
	var free := lots().filter(func(lot: ZoneParcel) -> bool: return fences._ids_near(Rect2(lot.get_centroid(), Vector2.ZERO).grow(9)).is_empty())
	print("INFO vacant lots away from fences ", free.size())
	for where: String in ["away", "beside", "through"]:
		var own: Array[float] = []
		var drawn_ms: Array[float] = []
		for round in ROUNDS:
			var home: BuildingInstance = homes[20 + round * 3] # inside its fence
			var a := Vector2(home.transform.origin.x, home.transform.origin.z)
			var plan := {}
			if where == "away":
				if round >= free.size():
					break
				a = free[round].get_centroid() - Vector2(3, 0)
				plan = PathPlan.stroke(network, {"grips": PackedVector2Array([a, a + Vector2(6, 0)]), "width": 1.2, "curved": false, "surface": &"brick", "edge": &""})
			else:
				var ring: PackedVector2Array = home.get_footprint_world()
				var n: Vector2 = (ring[1] - ring[0]).normalized().orthogonal()
				n = n if n.dot((ring[0] + ring[1]) * 0.5 - a) > 0 else -n
				var foot := ring[0].lerp(ring[1], 0.4)
				plan = PathPlan.stroke(network, {"grips": PackedVector2Array([foot + n * (2.6 if where == "beside" else 14.0), foot + n * 0.05]), "width": 1.2, "curved": false, "surface": &"brick", "edge": &""})
			if not plan["ok"]:
				if round == 0:
					print("INFO no path %s: %s" % [where, plan["reason"]])
				continue
			for act: Callable in [func() -> void: CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, plan))), CommandStack.undo, CommandStack.redo, CommandStack.undo]:
				act.call()
				await frames(3) # the plants and gardens have looked
				var from := Time.get_ticks_usec()
				fences._process(0.0)
				own.append((Time.get_ticks_usec() - from) / 1000.0)
				fences.set_process(false)
				await calm()
		print("RESULT %s: fences after a change p50 %.2f p95 %.2f max %.2f ms, %d changes" % [where, pct(own, 0.5), pct(own, 0.95), pct(own, 1.0), own.size()])
	fences.set_process(true)
	# One quick eraser move of 60 and of 600 pixels across the district, looking only.
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	camera.set_view(ground(0, 0), 20.0, 60.0, 55.0)
	await frames(30)
	var eraser: DemolishTool = main.find_children("*", "DemolishTool", true, false)[0]
	for what: StringName in [&"fences", &"all"]:
		for pixels: int in [60, 600]:
			var spent: Array[float] = []
			for round in ROUNDS:
				eraser.what = what
				var hits: Array[Dictionary] = []
				for x: float in [400.0, 400.0 + pixels]:
					var hit := TerrainService.raycast_ground(camera.project_ray_origin(Vector2(x, 300 + round * 10)), camera.project_ray_normal(Vector2(x, 300 + round * 10)))
					hit["screen"] = Vector2(x, 300 + round * 10)
					hits.append(hit)
				var from := Time.get_ticks_usec()
				var seen := 0
				var steps := ceili(pixels / DemolishTool.SWEEP_PX)
				for i in steps:
					var at := (hits[0]["screen"] as Vector2).lerp(hits[1]["screen"], float(i) / steps)
					var hit := TerrainService.raycast_ground(camera.project_ray_origin(at), camera.project_ray_normal(at))
					hit["screen"] = at
					seen += int(eraser._pick_from(hit) != null)
				spent.append((Time.get_ticks_usec() - from) / 1000.0)
			print("RESULT eraser %s, %d px in one move: looking p50 %.1f max %.1f ms" % [what, pixels, pct(spent, 0.5), pct(spent, 1.0)])
	eraser.what = &"all"
	print("RESULT near done")
