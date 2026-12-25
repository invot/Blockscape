extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/price.gd"
## bench.gd: the parts of one preview without a window: fastest ms of 31.

const GroundPlanX := preload("res://systems/building_editor/build_mode/bm4_3_b/GroundPlan.gd")


func med(what: Callable, count: int = 31) -> float:
	var times: Array[float] = []
	for i in count:
		var t := Time.get_ticks_usec()
		what.call(i)
		times.append((Time.get_ticks_usec() - t) / 1000.0)
	return times.min()


func hang(plan: BlockPlan, preset: StringName) -> BlockPlan:
	var session := BlockSession.new()
	session.plan = plan
	session.selected = 1
	return session.trial_attachment(&"add_attachment", {"preset": preset})


func styled(floors: int) -> BlockPlan:
	var plan := design("B", [[Rect2(0, 0, 12, 8), 0, floors, {}]])
	Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
	plan.rebuild_cells()
	return plan


func run() -> void:
	for one: Array in [["2 floors", styled(2)], ["6 floors", styled(6)], ["porch", hang(styled(2), &"porch_covered")], ["wrap", hang(styled(2), &"porch_wrap")],
			["cottage", cottage()], ["apartment", apartment()], ["mixed", complex_property()]]:
		var plan: BlockPlan = one[1]
		var made := []
		if ResourceLoader.exists("res://systems/building_editor/build_mode/bm11_2_b/PieceBook.gd"):
			var book: RefCounted = load("res://systems/building_editor/build_mode/bm11_2_b/PieceBook.gd").new()
			print("INFO again with the book %.2f" % med(func(_i: int) -> void:
				var sink := BlockMeshBuilder.GroundSink.new()
				sink.set("book", book)
				BlockMeshBuilder.append(plan, sink, Vector2.ZERO)))
		print("RESULT %-10s append %.2f | commit %.2f | copy %.2f | compile %.2f | solve %.2f | outlines %.2f | surfaces %.2f | tris %d" % [one[0],
			med(func(_i: int) -> void:
				var sink := BlockMeshBuilder.GroundSink.new()
				BlockMeshBuilder.append(plan, sink, Vector2.ZERO)
				made.append(sink)),
			med(func(i: int) -> void: made[i].commit(BuildingMaterials.all())),
			med(func(_i: int) -> void: plan.duplicate_plan()),
			med(func(_i: int) -> void: plan.compile(&"draft").calculate_base_cost()),
			med(func(_i: int) -> void:
				plan.place_platforms()
				plan.platforms()),
			med(func(_i: int) -> void: GroundPlanX.outlines(plan, [] as Array[PackedVector2Array])),
			med(func(_i: int) -> void:
				plan.place_platforms()
				plan.surfaces(), 11),
			made[0].triangle_count()])
