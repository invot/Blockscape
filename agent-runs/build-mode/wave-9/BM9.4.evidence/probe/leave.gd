extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/round.gd"
## A house with a bench of the player's in front: dragged in the builder and relocated in the city
## until the bench would leave the lot. leave.gd <UI scale>


func lines(words: Array) -> Array:
	var out := []
	for l: Label in get_tree().root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and words.any(func(w: String) -> bool: return w in l.text.to_lower()):
			out.append(l.text)
	return out


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	EconomyManager.set_balance_cents(50_000_000)
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 9, 7), 0, 2, {}]], &"cottage")).id
	open(lot.id)
	await frames(90)
	await view(0.3, 0.6, 26.0, Vector3(4.5, 0, -2))
	session.request_action(&"set_detail_tool", {"item": "bench"})
	await click(at_plan(Vector3(7.0, 0.05, -2.2)))
	key(KEY_ESCAPE)
	await frames(10)
	check(session.plan.detail_rows.size() == 1, "a bench on the lawn")
	await press(hud._primary, "Apply")
	await frames(60)
	# Dragged by its body toward the street in the builder.
	open(lot.id)
	await frames(90)
	await view(0.3, 0.6, 26.0, Vector3(4.5, 0, -2))
	await click(at_plan(Vector3(2.0, 4.2, 0)))
	await frames(20)
	var was: Transform3D = home().transform
	var a := at_plan(Vector3(2.0, 0.6, 0))
	var b := at_plan(Vector3(2.0, 0.6, -3.0))
	var start: Rect2 = session.plan.bounds()
	move_to(a)
	button(a, MOUSE_BUTTON_LEFT, true)
	for i in 20:
		move_to(a.lerp(b, (i + 1) / 20.0), MOUSE_BUTTON_MASK_LEFT, (b - a) / 20.0)
		await frames(2)
	await frames(15)
	print("INFO while dragging: said %s" % [lines(["lot line", "past"])])
	await shot("leave_drag_%d" % percent)
	button(b, MOUSE_BUTTON_LEFT, false)
	await frames(30)
	print("INFO dragged: bounds %s to %s | said %s | apply disabled %s" % [start, session.plan.bounds(), lines(["lot line", "past"]), hud._primary.disabled])
	await shot("leave_dragged_%d" % percent)
	if hud._primary.disabled == false:
		await press(hud._primary, "Apply")
		await frames(60)
	var row: Dictionary = lane.registry._details.get_details(home_id).filter(func(e: Dictionary) -> bool: return e["item"] == "bench")[0] if not lane.registry._details.get_details(home_id).filter(func(e: Dictionary) -> bool: return e["item"] == "bench").is_empty() else {}
	print("INFO the house moved %s, masses %s" % [home().transform.origin - was.origin, session.plan.masses.map(func(m: Dictionary) -> Vector2: return Vector2(m["x"], m["z"]))])
	print("INFO bench in the city ", row.get("status"), " ", row.get("problem"))
	await leave()
	check(_bench_past(lot) <= 0.03, "in the city the bench is inside the lot: %.2f m past" % _bench_past(lot))

	# Relocated.
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	var o := home().transform.origin
	var way := Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y)
	await far_look(o + Vector3(0, 1.0, 0), lot.frontage_dir.angle() + 0.6, 26.0, 14.0)
	for metres: float in [3.0, 0.5]:
		check(lane.relocate(home()), "relocating")
		var to := camera.unproject_position(o + way * metres)
		move_to(to)
		await frames(40)
		print("INFO relocate %.1f m, said %s" % [metres, lines(["lot line", "past", "lot"])])
		await shot("leave_relocate_%d_%d" % [int(metres * 10), percent])
		var before: Vector3 = home().transform.origin
		await click(to)
		await frames(60)
		print("INFO relocate %.1f m: moved %.2f m, bench %.2f m past the lot | said %s" % [metres, home().transform.origin.distance_to(before), _bench_past(lot), lines(["lot line", "past"])])
		await shot("leave_relocated_%d_%d" % [int(metres * 10), percent])
		check(_bench_past(lot) <= 0.03, "the bench is still inside")
		ToolService.deactivate()
		await frames(20)
	print("RESULT leave %d faults %d" % [percent, faults])


func _bench_past(lot: ZoneParcel) -> float:
	var out := 0.0
	var bench := preload("res://assets/build-mode/decoration/decor_library.gd").mesh(&"bench", 0)
	for shown: MultiMeshInstance3D in lane.registry._details.find_children("*", "MultiMeshInstance3D", true, false):
		if shown.multimesh.mesh == bench and shown.visibility_range_begin <= 0.0:
			for i in shown.multimesh.instance_count:
				for v: Vector3 in bench.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					var p := shown.global_transform * shown.multimesh.get_instance_transform(i) * v
					if not Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), lot.polygon):
						out = maxf(out, absf(lot.distance_to_boundary(Vector2(p.x, p.z))))
	return out
