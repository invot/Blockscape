extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM7.1 in the window: porch, deck and balcony on a slope, drawn with the mouse; finishes,
## a bigger house, another opening, undo, building and loading. Args: a tag for the pictures, and
## `back` for ground that falls away behind the house instead of towards the street.

const Handles := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformHandles.gd")
var builder: BlockBuilder
var session: BlockSession
var tag := "a"
var front := 0.0
var last_reason := ""


func run() -> void:
	tag = arg(1, "a")
	await start_sandbox(true)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var lot := lots()[2]
	slope(lot)
	await frames(60)
	var plan := house()
	var home := build_on(lot, plan)
	check(home != null, "a house stands")
	if home == null:
		return
	var id := home.id
	open(id, lot.id)
	await frames(90)
	await view(0.55, 0.42, 25.0)
	await shot(tag + "_0_house")

	# A porch drawn from the left end of the front past its right corner and back.
	await drag_out(&"porch_wrap", Vector3(1, 0, 0), Vector3(12.0, 0, -2.0), "porch")
	var porch := session.selected_attachment
	check(porch != 0, "the porch is there")
	await shot(tag + "_1_porch")
	# The deck behind the house, from the garden.
	await view(PI + 0.6, 0.45, 25.0)
	await drag_out(&"deck_raised", Vector3(2, 0, 7), Vector3(8, 0, 11), "deck")
	var deck := session.selected_attachment
	await shot(tag + "_2_deck")
	# The balcony by a click upstairs.
	session.request_action(&"set_attachment_tool", {"preset": &"balcony_plain"})
	await click(at_plan(Vector3(5, 4.6, 7)))
	await frames(20)
	var balcony := session.selected_attachment
	check(balcony != deck and session.plan.platform(balcony).get("type") == "balcony", "the balcony is there")
	await shot(tag + "_3_balcony")
	key(KEY_ESCAPE)
	await frames(5)
	for one: int in [porch, deck, balcony]:
		say(one)

	# A grab point of the deck.
	session.select_attachment(deck)
	await frames(20)
	var was := float(session.plan.platform(deck)["depth"])
	await pull("depth", 40.0)
	check(float(session.plan.platform(deck)["depth"]) != was, "deck %.2f -> %.2f m deep" % [was, session.plan.platform(deck)["depth"]])
	session.undo()
	await frames(5)
	check(is_equal_approx(float(session.plan.platform(deck)["depth"]), was), "one undo")

	# Far past the lot line: said while dragging, and nothing to build.
	session.select_attachment(porch)
	await view(0.55, 0.42, 25.0)
	last_reason = ""
	await pull("depth", 330.0)
	check(last_reason.contains("past the lot line"), "said while dragging: %s" % last_reason)
	await frames(30)
	check(session.site_status.get("status") == &"blocked", "status: %s" % session.site_status.get("text", ""))
	session.undo()
	await frames(20)
	await view(PI + 0.6, 0.45, 25.0)

	# Finishes, each for itself.
	session.request_action(&"set_attachment_finish", {"id": porch, "slot": "post", "value": "bx_board_painted:paint_blue"})
	session.request_action(&"set_attachment_finish", {"id": porch, "slot": "floor", "value": "bx_composite"})
	session.request_action(&"set_attachment_finish", {"id": deck, "slot": "rail", "value": "bx_metal_painted"})
	session.request_action(&"set_attachment", {"id": balcony, "key": "rail_infill", "value": "glass"})
	await frames(20)
	await shot(tag + "_4_finishes_back")
	await view(0.55, 0.42, 25.0)
	await shot(tag + "_5_finishes_front")
	print("INFO finishes ", session.plan.attachments.map(func(row: Dictionary) -> Dictionary: return row["finishes"]))

	# The house grows, a window moves.
	var before := session.plan.to_dict()
	check(session.set_mass(1, {"w": 13.0}), "a wider house")
	await frames(20)
	await shot(tag + "_6_wider")
	for one: int in [porch, deck, balcony]:
		say(one)
	var door := session.plan.auto_door()
	session.select_surface(Vector3i(door.x + 1, 0, door.z), door.w)
	check(session.request_action(&"choose", {"field": &"detail", "value": &"door", "scope": &"surface"}), "another opening")
	await frames(20)
	await shot(tag + "_7_opening")
	while session.plan.to_dict() != before and session.undo():
		await frames(2)
	check(session.plan.to_dict() == before, "undone")

	# Build it and look at it in the city.
	await frames(10)
	var cents := EconomyManager.get_balance_cents()
	print("INFO before building ", session.site_status)
	if session.site_status.get("status") == &"blocked":
		# Steps to a lower lawn stick out past the line: refused, then a porch 1.25 m deep fits.
		session.request_action(&"build")
		await frames(20)
		check(lane.registry.get_instance(id).blueprint.blocks.get("attachments", []).is_empty(), "refused while it does not fit")
		session.select_attachment(porch)
		session.request_action(&"set_attachment", {"key": "depth_m", "value": 1.25})
		await frames(30)
		print("INFO after making it shallower ", session.site_status)
	check(session.request_action(&"build"), "apply")
	await frames(60)
	print("INFO paid ", cents - EconomyManager.get_balance_cents(), " open ", builder.visible)
	var stands := lane.registry.get_instance(id)
	check(stands.blueprint.blocks.get("attachments", []).size() == 3, "applied")
	var there := stands.blueprint.blocks.duplicate(true)
	if builder.visible:
		session.request_action(&"close")
		await frames(60)
	await look(stands, 0.55)
	await shot(tag + "_8_city_front")
	await look(stands, PI + 0.6)
	await shot(tag + "_9_city_back")
	check(SaveService.save_slot(&"bm71") == OK, "saved")
	check(SaveService.load_slot(&"bm71") == OK, "loaded")
	await frames(60)
	stands = lane.registry.get_instance(id)
	check(stands != null and stands.blueprint.blocks == there, "the same house after loading")
	await look(stands, PI + 0.6)
	await shot(tag + "_10_loaded")


## 0.12 m a metre along the lot, towards the street or away from it, level on the lot's middle.
func slope(lot: ZoneParcel) -> void:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var middle := lot.get_centroid()
	var up := lot.frontage_dir.normalized() * (0.12 if arg(2) == "back" else -0.12)
	print("INFO lot ", middle, " faces ", lot.frontage_dir)
	var size := canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(size * size)
	for i in values.size():
		var at := canvas.pixel_to_world(i % size, i / size)
		values[i] = canvas.get_height_at(at.x, at.y) + clampf(up.dot(at - middle), -2.5, 2.5)
	canvas.set_height_region(Rect2i(0, 0, size, size), values)
	canvas.flush_all()


func house() -> BlockPlan:
	var plan := design("House on the slope", [[Rect2(0, 0, 10, 7), 0, 2, {}]])
	BlockSession.Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
	plan.rebuild_cells()
	return plan


func open(id: StringName, lot: StringName) -> void:
	builder = lane.open_builder(lane.registry.get_instance(id), lot)
	session = builder.session
	front = builder.yaw - 0.6


func view(yaw: float, pitch: float, away: float) -> void:
	builder.yaw = front + yaw
	builder.pitch = pitch
	builder.distance = away

	builder._aim()
	await frames(15)


## Plan metres to the window.
func at_plan(point: Vector3) -> Vector2:
	return builder.camera.unproject_position(builder._world(point)) / builder._stretch() + builder.global_position


func drag_out(preset: StringName, from: Vector3, to: Vector3, name: String) -> void:
	check(session.request_action(&"set_attachment_tool", {"preset": preset}), "%s armed" % name)
	var a := at_plan(from)
	var b := at_plan(to)
	move_to(a)
	await frames(10)
	await shot("%s_%s_hover" % [tag, name])
	button(a, MOUSE_BUTTON_LEFT, true)
	for i in 12:
		move_to(a.lerp(b, (i + 1) / 12.0), MOUSE_BUTTON_MASK_LEFT, (b - a) / 12.0)
		await frames(2)
	await frames(10)
	await shot("%s_%s_drag" % [tag, name])
	button(b, MOUSE_BUTTON_LEFT, false)
	await frames(20)


func pull(edit: String, pixels: float) -> void:
	for handle: Dictionary in builder._handles:
		if handle.get("edit") != edit:
			continue
		var from := at_plan(handle["at"])
		var way := (at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y)) - from).normalized()
		move_to(from)
		await frames(3)
		button(from, MOUSE_BUTTON_LEFT, true)
		for i in 10:
			move_to(from + way * pixels * (i + 1) / 10.0, MOUSE_BUTTON_MASK_LEFT, way * pixels / 10.0)
			await frames(2)
		last_reason = str(session.gesture.get("reason", ""))
		await shot("%s_pull_%s_%d" % [tag, edit, pixels])
		button(from + way * pixels, MOUSE_BUTTON_LEFT, false)
		await frames(10)
		return
	check(false, "no grab point " + edit)


func say(id: int) -> void:
	var shape := session.plan.platform(id)
	print("INFO %s %s %.2f..%.2f depth %.2f wraps %s y %.2f doors %d posts %s access %s issues %s cents %d" % [shape["label"], shape["status"], shape["from"], shape["to"],
		shape["depth"], shape["wraps"], shape["y"], shape["doors"].size(), shape["posts"].map(func(p: Dictionary) -> float: return snappedf(p["foot"], 0.01)),
		[shape["access"].get("kind"), shape["access"].get("steps"), shape["access"].get("rise_m")], shape["issues"].map(func(i: Dictionary) -> String: return i["reason"]), shape["cents"]])


func look(home: BuildingInstance, yaw: float) -> void:
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	camera.set_process(false)
	camera.set_physics_process(false)
	var middle := home.transform.origin + Vector3(0, 2, 0)
	camera.global_position = middle + Vector3(sin(front + yaw) * 16.0, 9.0, -cos(front + yaw) * 16.0)
	camera.look_at(middle)
	await frames(30)
