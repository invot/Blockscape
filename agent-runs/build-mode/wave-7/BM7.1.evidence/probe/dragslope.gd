extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/speed.gd"
const GP := BlockBuilder.GroundPlan
var held := [null]
func run() -> void:
	percent = 100
	await start_sandbox(true)
	quiet_window()
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	var spots := lots()
	for one: Array in [["flat", 0.0, 2], ["back higher 5 %", -0.05, 2], ["back higher 12 %", -0.12, 2]]:
		var lot: ZoneParcel = spots.pop_front()
		if one[1] != 0.0:
			slope(one[1], lot)
		await frames(20)
		home_id = build_on(lot, styled([[Rect2(0, 0, 12, 8), 0, 2, {}]])).id
		open(lot.id)
		await frames(60)
		await view(PI + 0.4, 0.5, 26.0, Vector3(6, 1, 8))
		session.request_action(&"set_attachment_tool", {"preset": &"porch_wrap"})
		await frames(3)
		await click(at_plan(Vector3(6.4, 1.5, 8)))
		await frames(12)
		print("INFO ", one[0], " porches ", session.plan.attachments.size(), " cut ", session.plan.grade != null and not session.plan.grade.is_flat(), " ", issues_of(session.selected_attachment))
		await pull_depth()
		var took := {}
		for round in 2:
			for i in 16:
				var other := session.plan.duplicate_plan()
				other.attachments[0]["depth_m"] = 1.5 + i * 0.25
				other.place_platforms()
				var earth: RefCounted = session._earth
				var G := BlockSession.PlatformGrade
				var parts := [["new", func() -> void: earth._last = null], ["wanted", func() -> void: earth._wanted(other)], ["cut", func() -> void: held[0] = earth.cut(other)],
					["steps", func() -> void: held[0].steps(other)], ["lay", func() -> void: G.lay(other, earth, BlockSession.PlatformSite.area_of(other).grow(1.0))],
					["solve", func() -> void: other.platforms()], ["grid", func() -> void: held[0].ground_key = []; earth.grid(held[0], BlockSession.PlatformSite.area_of(other).grow(1.0), other.attachment_ground)], ["living", func() -> void: var ps: Array[PackedVector2Array] = []; ps.append_array(held[0].lowered()); ps.append_array(BlockMeshBuilder.ground_pieces(other)); builder._living.lay(&"open", GP.outlines(other, ps), builder._content.global_transform)], ["issues", func() -> void: G.issues_of(other, held[0])], ["show", func() -> void: builder._earth.show(held[0])], ["mesh", func() -> void: BlockMeshBuilder.build(other, Vector2.ZERO)]]
				for one_part: Array in parts:
					var clock2 := Time.get_ticks_usec()
					(one_part[1] as Callable).call()
					var name2 := "%s%d" % [one_part[0], round]
					took[name2] = float(took.get(name2, 0.0)) + (Time.get_ticks_usec() - clock2) / 16000.0
		for name2: String in took:
			print("RESULT   %s %.2f" % [name2, took[name2]])
		var plan := session.plan.duplicate_plan()
		session._level(plan)
		var pieces: Array[PackedVector2Array] = []
		BlockMeshBuilder.build_on_ground(plan, pieces)
		var at := builder._content.global_transform
		pieces.append_array(plan.grade.lowered())
		print("INFO pieces ", pieces.size())
		var fewer := pieces.slice(1)
		var flip := [false]
		for part: Array in [["level", func() -> void: session._level(plan)], ["show", func() -> void: builder._earth.show(null); builder._earth.show(plan.grade)], ["lowered", func() -> void: plan.grade.lowered() if plan.grade != null else null],
				["place", func() -> void: plan.place_platforms(); plan.platforms()], ["compile", func() -> void: plan.compile(&"draft")],
				["duplicate", func() -> void: session.plan.duplicate_plan()],
				["outlines", func() -> void: GP.outlines(plan, pieces)], ["clear", func() -> void: GP.clearance(GP.placed(GP.outlines(plan, pieces), at))],
				["living", func() -> void: flip[0] = not flip[0]; builder._living.lay(&"open", GP.outlines(plan, pieces if flip[0] else fewer), at)],
				["mesh", func() -> void: BlockMeshBuilder.build(plan, Vector2.ZERO)]]:
			var clock := Time.get_ticks_usec()
			for i in 20:
				(part[1] as Callable).call()
			print("RESULT %s %s %.2f ms" % [one[0], part[0], (Time.get_ticks_usec() - clock) / 20000.0])
		await leave()
	print("RESULT finished")

func pull_depth() -> void:
	var from := Vector2.ZERO
	var way := Vector2.ZERO
	for handle: Dictionary in builder._handles:
		if handle.get("edit") == "depth":
			from = at_plan(handle["at"])
			way = (at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y)) - from).normalized()
	move_to(from)
	await drawn(3)
	button(from, MOUSE_BUTTON_LEFT, true)
	var out := []
	for i in 60:
		var was := builder._preview_key
		var earth: Variant = session._earth
		var cut: Variant = session._cut
		var started := Time.get_ticks_usec()
		move_to(from + way * (absf(fmod(i * 4.0, 160.0) - 80.0) + 4.0), MOUSE_BUTTON_MASK_LEFT)
		var handled := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		if builder._preview_key != was:
			out.append("%.0f%s%s" % [(handled - started) / 1000.0, "E" if session._earth != earth else "", "c" if session._cut != cut else ""])
	button(from + way * 20.0, MOUSE_BUTTON_LEFT, false)
	await drawn(3)
	print("RESULT moves ", " ".join(out))
