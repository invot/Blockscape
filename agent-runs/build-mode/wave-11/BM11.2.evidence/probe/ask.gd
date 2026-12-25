extends "bench.gd"
## ask.gd: what drawing asks of a plan, call by call, for all bays that show.

const Styled := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledMesher.gd")


func run() -> void:
	for one: Array in [["2 floors", styled(2)], ["6 floors", styled(6)], ["wrap", hang(styled(2), &"porch_wrap")], ["apartment", apartment()], ["mixed", complex_property()]]:
		var plan: BlockPlan = one[1]
		plan.platforms()
		var door := plan.auto_door()
		var bays := []
		for cell: Vector3i in plan.cells:
			for dir in 4:
				if plan.shows_wall(cell, dir) and not plan.in_tower(cell):
					bays.append([cell, dir])
		var text := "%s, %d bays: auto_door %.2f" % [one[0], bays.size(), med(func(_i: int) -> void: plan.auto_door())]
		var tests := {
			"shows": func(c: Vector3i, d: int) -> void: plan.shows_wall(c, d),
			"detail": func(c: Vector3i, d: int) -> void: plan.detail_at(c, d, door),
			"opening": func(c: Vector3i, d: int) -> void: plan.opening_at(c, d, &"window"),
			"wall": func(c: Vector3i, d: int) -> void: plan.wall_material_of(c, d),
			"runs": func(c: Vector3i, d: int) -> void: Styled.run_continues(plan, c, d, 1),
			"roll": func(c: Vector3i, d: int) -> void: plan.roll_at(c, d, &"glass"),
			"frame": func(c: Vector3i, d: int) -> void: BlockMeshBuilder.wall_frame(plan, Vector2.ZERO, c, d),
			"stood": func(c: Vector3i, d: int) -> void: plan.stood_on(c, d),
			"wear": func(c: Vector3i, _d: int) -> void: BlockMeshBuilder._wear(plan, plan.mass_of(c), [plan.style, plan.accent]),
			"nothing": func(_c: Vector3i, _d: int) -> void: pass,
		}
		for word: String in tests:
			var call: Callable = tests[word]
			text += " | %s %.2f" % [word, med(func(_i: int) -> void:
				for bay: Array in bays:
					call.call(bay[0], bay[1]))]
		var sink := BlockMeshBuilder.GroundSink.new()
		var own := [plan.style, plan.accent]
		text += " || walls %.2f roofs %.2f platforms %.2f decor %.2f" % [
			med(func(_i: int) -> void:
				var s := BlockMeshBuilder.GroundSink.new()
				for cell: Vector3i in plan.cells:
					if plan.in_tower(cell):
						continue
					BlockMeshBuilder._wear(plan, plan.mass_of(cell), own)
					if plan.is_styled(plan.mass_of(cell)):
						Styled.cell_walls(plan, s, Vector2.ZERO, cell, door)
					else:
						BlockMeshBuilder._cell_walls(plan, s, Vector2.ZERO, cell, door)),
			med(func(_i: int) -> void: BlockMeshBuilder._mass_roofs(plan, BlockMeshBuilder.GroundSink.new(), Vector2.ZERO, own)),
			med(func(_i: int) -> void: BlockMeshBuilder.Platforms.append(plan, BlockMeshBuilder.GroundSink.new(), Vector2.ZERO)),
			med(func(_i: int) -> void: BlockMeshBuilder._decor(plan, BlockMeshBuilder.GroundSink.new(), Vector2.ZERO))]
		print("RESULT ", text)
