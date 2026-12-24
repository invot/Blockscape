extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## BM8.1 acceptance with the mouse: vine on a porch trellis, ivy on a wall, a garden trellis;
## the porch grows, a window goes, pruning, another lattice, undo, Apply, save, load.

func arm(preset: StringName) -> void:
	session.request_action(&"set_attachment_tool", {"preset": preset})
	await frames(5)


func grown() -> void:
	for i in 200:
		await frames(2)
		if not ClimberView.ensure().is_busy():
			break


func plants_under(node: Node) -> int:
	var holder := node.get_node_or_null(ClimberView.HOLDER)
	return holder.get_child_count() if holder != null else 0


func state(text: String) -> void:
	print("INFO %s: %s" % [text, session.plan.plants().map(func(p: Dictionary) -> String: return "%s %s %s %s" % [p["row"]["species"], p["spot"]["key"], p["spot"]["status"], p["spot"]["root_m"]])])


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(90)
	check(session.request_action(&"add_attachment", {"preset": &"porch_covered"}), "a porch")
	var porch := session.selected_attachment
	session.request_action(&"set_attachment", {"key": "cover", "value": "pergola"})
	var shape := session.plan.platform(porch)
	print("INFO porch ", shape["rects"], shape["y"], shape["eaves"], shape["access"].get("area"))
	await view(0.45, 0.35, 16.0, Vector3(5, 1.5, 0))

	# A trellis on the porch, by a click on its floor near the front edge.
	var rect: Rect2 = shape["rects"][0]
	await arm(&"trellis_wall")
	var side := Vector3(rect.position.x + 0.9, float(shape["y"]), rect.position.y + 0.25)
	move_to(at_plan(side))
	await frames(20)
	print("INFO aim ", builder._aim_box.get("why"), hud._gesture)
	await shot("1_aim_porch")
	await click(at_plan(side))
	await frames(20)
	var on_porch := session.selected_attachment
	check(on_porch != porch and session.plan.platform(on_porch).get("type") == "trellis", "a trellis by a click on the porch")
	check(session.plan.platform(on_porch)["kind"] == AttachmentRules.ATTACHMENT, "held by the porch")
	key(KEY_ESCAPE)
	await frames(5)

	# One in the garden, then every grip.
	await arm(&"trellis_arch")
	await click(at_plan(Vector3(-2.5, 0, 0)))
	await frames(20)
	var free := session.selected_attachment
	check(free != on_porch and session.plan.platform(free).get("kind") == AttachmentRules.GROUND, "one on open ground")
	key(KEY_ESCAPE)
	await frames(5)
	await view(0.2, 0.35, 14.0, Vector3(-2.5, 1.0, 0))
	for edit: String in ["start", "end", "height", "turn"]:
		await grip(free, edit)
	var at := at_plan((session.plan.platform(free)["frame"] as Transform3D) * Vector3(1.0, 1.0, 0))
	var was := session.plan.to_dict()
	await drag(at, at + Vector2(70, 30))
	check(session.plan.to_dict() != was, "it is dragged over the lawn")
	await shot("2_garden")

	# The vine on the porch trellis and ivy on the side wall.
	await view(0.3, 0.3, 14.0, Vector3(4, 1.5, -1))
	session.request_action(&"set_climber_tool", {"species": "clematis"})
	await frames(5)
	shape = session.plan.platform(on_porch)
	move_to(at_plan((shape["frame"] as Transform3D) * Vector3(0.6, 1.2, 0)))
	await grown()
	print("INFO gesture ", hud._gesture)
	await shot("3_aim_vine")
	await click(at_plan((shape["frame"] as Transform3D) * Vector3(0.6, 1.2, 0)))
	await frames(10)
	check(session.plan.climbers.size() == 1 and session.plan.plants()[0]["spot"]["key"] == "trellis:%d" % on_porch, "a vine on the porch trellis")
	await view(-1.45, 0.3, 16.0, Vector3(0, 2, 3))
	var wall := GrowthSurfaces.find(session.plan.surfaces(), "wall:1:3")
	var bare := GrowthSurfaces.at(wall, Vector2((wall["size"] as Vector2).x * 0.5, 2.9))
	await click(at_plan(bare))
	await frames(5)
	check(session.plan.climbers.size() == 1, "no clematis on a wall: %s" % hud._gesture.get("reason", ""))
	session.request_action(&"set_climber_tool", {"species": "ivy"})
	await click(at_plan(bare))
	await grown()
	check(session.plan.climbers.size() == 2, "ivy on the wall")
	key(KEY_ESCAPE)
	await frames(10)
	state("planted")
	await shot("4_ivy")
	check(plants_under(builder._model) == 2, "both are drawn")

	# A window goes; the ivy may use its place.
	var stamp: int = wall["stamp"]
	var bay := Vector3i(-1, 0, 0)
	for cell: Vector3i in session.plan.cells.keys():
		if cell.y == 0 and session.plan.shows_wall(cell, 3) and session.plan.detail_at(cell, 3, session.plan.auto_door()) != &"blank":
			bay = cell
	check(session._choose_at(bay, 3, &"detail", &"blank"), "a window less")
	await grown()
	check(GrowthSurfaces.find(session.plan.surfaces(), "wall:1:3")["stamp"] != stamp, "the wall is another support")
	await shot("5_window_gone")

	# The porch gets deeper.
	session.request_action(&"set_attachment", {"id": porch, "key": "depth_m", "value": 3.4})
	await grown()
	state("deeper porch")
	check(session.plan.plants()[0]["spot"]["status"] == ClimberRules.OK, "the vine goes along")
	await view(0.3, 0.3, 14.0, Vector3(4, 1.5, -1))
	await shot("6_deeper")

	# Prune with a stroke of the mouse.
	await view(-1.45, 0.3, 12.0, Vector3(0, 2, 3))
	session.request_action(&"set_prune_tool", {"mode": "cut", "radius_m": 0.4})
	wall = GrowthSurfaces.find(session.plan.surfaces(), "wall:1:3")
	var root: Vector2 = session.plan.plants()[1]["spot"]["root_m"]
	var before := session.plan.to_dict()
	await drag(at_plan(GrowthSurfaces.at(wall, root + Vector2(-0.8, 1.6))), at_plan(GrowthSurfaces.at(wall, root + Vector2(0.8, 1.6))), "7_prune")
	await grown()
	print("INFO cuts ", session.plan.climbers[1].get("cuts"))
	check((session.plan.climbers[1].get("cuts", []) as Array).size() > 2, "one stroke, some marks")
	key(KEY_Z, true)
	await frames(10)
	check(session.plan.to_dict() == before, "one Ctrl+Z")
	key(KEY_Y, true)
	await frames(10)
	key(KEY_ESCAPE)
	await frames(5)

	# Another lattice, and back.
	before = session.plan.to_dict()
	session.request_action(&"set_attachment", {"id": on_porch, "values": {"pattern": "diagonal", "height_m": 1.2}})
	await grown()
	await view(0.3, 0.3, 14.0, Vector3(4, 1.5, -1))
	state("lower lattice")
	await shot("8_low_lattice")
	key(KEY_Z, true)
	await frames(10)
	check(session.plan.to_dict() == before, "undone")

	# A plant and a trellis are picked by clicking them.
	session.select_mass(0)
	await grown()
	shape = session.plan.platform(on_porch)
	await click(at_plan((shape["frame"] as Transform3D) * Vector3(0.6, 0.8, 0)))
	check(session.selected_climber != 0, "a click picks the plant")
	await shot("9_picked")
	await click(at_plan((shape["frame"] as Transform3D) * Vector3(0.6, 0.8, 0)))
	check(session.selected_attachment == on_porch, "the next one the trellis behind")

	# Apply, reload.
	var quote := session.plan.compile(&"draft")
	var cents := funds()
	print("INFO shell ", quote.calculate_base_cost(), " plants ", quote.blocks.get("climber_cents"), " site ", session.site_status)
	await click(hud._primary.get_global_rect().get_center())
	await frames(60)
	print("INFO paid ", cents - funds())
	var built: Dictionary = home().blueprint.blocks.duplicate(true)
	check((built.get("climbers", []) as Array).size() == 2, "applied")
	await leave()
	await grown()
	var node: Node3D = lane.registry._planted.get(home_id, {}).get("node")
	check(node != null and plants_under(node) == 2, "the city shows both plants")
	var middle := home().transform.origin
	await far_look(middle + Vector3.UP * 2.0, front, 17.0, 7.0)
	await drawn()
	await shot("10_city")
	check(SaveService.save_slot(&"bm81") == OK and SaveService.load_slot(&"bm81") == OK, "saved and loaded")
	await frames(90)
	await grown()
	check(home() != null and home().blueprint.blocks == built, "the same after loading")
	node = lane.registry._planted.get(home_id, {}).get("node")
	check(node != null and plants_under(node) == 2, "with its plants")
	await far_look(middle + Vector3.UP * 2.0, front, 17.0, 7.0)
	await drawn()
	await shot("11_loaded")
	open(lot.id)
	await frames(90)
	await grown()
	check(session.plan.climbers.size() == 2 and plants_under(builder._model) == 2, "and in the builder")
	node = lane.registry._planted.get(home_id, {}).get("node")
	check(node == null, "drawn once, not twice")
	state("loaded")
	print("RESULT faults ", faults)


func grip(id: int, edit: String) -> void:
	session.select_attachment(id)
	await frames(10)
	for handle: Dictionary in builder._handles.duplicate():
		if handle.get("edit") != edit:
			continue
		var from := at_plan(handle["at"])
		var way := Vector2(0, -50)
		if edit != "height":
			way = (at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y)) - from).normalized() * 50.0
		var before := session.plan.to_dict()
		await drag(from, from + way)
		check(session.plan.to_dict() != before, "grip %s works" % edit)
		var shape := session.plan.platform(id)
		print("INFO %s size %s out %s" % [edit, shape["size"], shape["out"]])
		return
	check(false, "there is a grip %s" % edit)
