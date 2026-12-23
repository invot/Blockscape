extends "../../../wave-0/BM0.1.evidence/probe/common.gd"
## BM3.1 in the real window, with synthetic mouse and keys through the root window:
## make   = house, wing, garage, recessed entry, rooftop setback, lot fit, apply, undo, redo, save
## reload = a new process loads that save, opens the garage, changes it and applies
## roofs  = pitch and overhang handles, courtyard, tower on top, copies
## bash <evidence>/probe/scenario.sh <scratch dir> make|reload|roofs

const SLOT := &"bm31-property"
var builder: BlockBuilder
var session: BlockSession


func run() -> void:
	match arg(1):
		"make": await _make()
		"reload": await _reload()
		"roofs": await _roofs()


func _open(lot: StringName, family: StringName) -> void:
	builder = lane.open_builder(null, lot)
	session = builder.session
	await frames(20)
	session.request_action(&"set_family", {"value": family, "scope": &"building"})
	await frames(6)


## A lot away from corners and turning circles, where a 10 x 8 m house and a garage fit.
func _good_lot() -> StringName:
	for lot in lots():
		var trial := BlockSession.new()
		trial.lot_id = lot.id
		trial.set_mass(1, {"w": 16.0, "d": 10.0})
		trial.site = BlockLotSite.for_lot(trial.blueprint(), lot.id, lane.registry)
		if trial.site.is_empty():
			continue
		var shown := BlockLotSite.status(LiveLotQuote.compute(BlockLotSite.request(trial, trial.blueprint(), lane.registry)))
		if shown["status"] != &"blocked":
			print("INFO lot %s: %s %s" % [lot.id, shown["status"], shown["text"]])
			return lot.id
	return lots()[0].id


## Front left corner of a rectangle that keeps the most room to the lot line.
func _room_for(size: Vector2) -> Vector2:
	var lot := session._lot_outline()
	var best := Vector2.ZERO
	for margin in [6.0, 5.0, 4.0, 3.0, 2.0, 1.0]:
		for x in range(-30, 31):
			for z in range(-40, 41):
				if ParcelManager.contains_outline(lot, Geom2D.to_ccw(ZoneGeom.rect_polygon(Rect2(Vector2(x, z), size).grow(margin)))):
					print("INFO room of %.0f m around it at %s; lot %s" % [margin, Vector2(x, z), lot])
					return Vector2(x, z)
	return best


## `yaw` 0 faces the front of the building, however its lot is turned.
func _look(yaw: float, pitch: float, distance: float) -> void:
	builder.frame_building()
	var front := builder._content.global_transform.basis * Vector3(sin(yaw), 0, -cos(yaw))
	builder.yaw = atan2(front.x, -front.z)
	builder.pitch = pitch
	builder.distance = distance
	builder._aim()
	builder._update_hover()
	await frames(4)


## Window pixel of a point in the metres of the building on screen.
func _px(at: Vector3) -> Vector2:
	return builder.camera.unproject_position(builder._world(at)) / builder._stretch() + builder.global_position


func _drag(from: Vector2, to: Vector2, name: String = "") -> void:
	move_to(from)
	await frames(3)
	button(from, MOUSE_BUTTON_LEFT, true)
	for i in range(1, 11):
		move_to(from.lerp(to, i / 10.0), MOUSE_BUTTON_MASK_LEFT, (to - from) / 10.0)
		await frames(1)
	if name != "":
		await shot(name)
	button(to, MOUSE_BUTTON_LEFT, false)
	await frames(5)


## Pull a grab dot of the selection by metres along `way`.
func _pull(kind: StringName, dir: int, way: Vector3, name: String = "") -> bool:
	for handle: Dictionary in builder._handles:
		if handle["kind"] == kind and (dir < 0 or int(handle["dir"]) == dir):
			var from := _px(handle["at"])
			var got := builder._handle_at(from - builder.global_position, builder._pick_at(from - builder.global_position))
			if got.get("key", &"") != handle["key"]:
				print("INFO aimed at %s at %s, the pointer finds %s" % [handle["key"], from, got.get("key", "nothing")])
			await _drag(from, _px((handle["at"] as Vector3) + way), name)
			return true
	print("INFO no handle %s %d among %s" % [kind, dir, builder._handles.map(func(h: Dictionary) -> StringName: return h["key"])])
	return false


func _tool(value: StringName) -> void:
	session.request_action(&"set_tool", {"value": value})
	await frames(2)


func _steps() -> int:
	return session._undo.size()


func _area() -> String:
	var a := session.selected_area()
	return "%.2f x %.2f m, %.2f high" % [a.get("w", 0), a.get("d", 0), a.get("height", 0)]


func _digest() -> String:
	var rows := PackedStringArray()
	for one in lane.registry.get_all():
		rows.append("%s|%s|%s|%s|%s" % [one.id, one.primary_id, one.parcel_id, one.transform, one.blueprint.calculate_base_cost()])
	return "\n".join(rows)


func _make() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(200_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(28, 36))
	await _open(_good_lot(), &"urban")
	await _look(0.6, 0.62, 38.0)

	# House: size by a side and a corner dot, storeys by the top dot.
	var n := _steps()
	session.select_mass(1)
	await frames(6)
	var was := _area()
	check(await _pull(&"side", 1, Vector3(2, 0, 0)), "a side dot is there")
	print("INFO after the side pull: %s, steps %d to %d" % [_area(), n, _steps()])
	check(_steps() == n + 1 and _area() != was, "wall pull: %s to %s, one step" % [was, _area()])
	was = _area()
	await _pull(&"corner", -1, Vector3(-1, 0, -1), "m1_corner")
	check(_steps() == n + 2 and _area() != was, "corner pull: %s to %s, one step" % [was, _area()])
	var level: float = session.plan.level_height(1)
	was = _area()
	await _look(0.6, 0.62, 38.0)
	await _pull(&"top", -1, Vector3(0, level, 0))
	check(_area() != was, "top pull: %s to %s" % [was, _area()])
	var at := _room_for(Vector2(14, 17))
	session.set_mass(1, {"x": at.x, "z": at.y, "w": 10.0, "d": 8.0, "floors": 3})
	await frames(4)

	await frames(10)
	print("INFO house on the lot: ", session.site_status.get("text", ""))

	# Wing, drawn on the ground against the right wall.
	var house := BlockMass.area(session.plan.masses[0])
	await _look(-0.5, 0.75, 42.0)
	await _tool(&"box")
	n = _steps()
	await _drag(_px(Vector3(house.end.x + 0.1, 0, house.position.y + 1.5)), _px(Vector3(house.end.x + 4.0, 0, house.end.y - 1.0)), "m2_wing_drag")
	check(_steps() == n + 1 and session.plan.masses.size() == 2 and session.plan.is_connected_plan(), "the wing joins as one step")

	# Garage: the same tool, but a building of its own.
	session.request_action(&"set_place_as", {"value": &"accessory"})
	await _tool(&"box")
	n = _steps()
	var parts := session.plan.masses.size()
	await _look(2.6, 0.95, 50.0)
	var spot := Vector3(house.position.x, 0, house.end.y + 3.0)
	await _drag(_px(spot), _px(spot + Vector3(6, 0, 6)), "m3_garage_drag")
	check(session.lot_parts.keys().size() == 2 and _steps() == n + 1, "the garage is a building of its own, one step")
	check((session.main_plan()["masses"] as Array).size() == parts, "the house got no wing from it")
	await frames(10)
	print("INFO with the garage: ", session.site_status.get("text", ""))
	session.request_action(&"set_place_as", {"value": &"extension"})
	await _tool(&"select")
	await _look(2.2, 0.75, 50.0)
	await shot("m4_garage_selected")

	# Back to the house by clicking it, then to the garage by clicking that.
	var garage := session.plan.bounds()
	await click(_px(Vector3(house.position.x + 2.0, 7.5, house.end.y)))
	check(session.lot_parts.active == 1, "a click on the house selects it")
	await click(_px(Vector3(garage.get_center().x, 1.5, garage.end.y)))
	check(session.lot_parts.active == 2, "a click on the garage selects it")
	n = _steps()
	session.select_mass(1)
	await frames(4)
	was = _area()
	await _pull(&"side", 1, Vector3(1, 0, 0))
	check(_steps() == n + 1 and _area() != was, "garage pull: %s to %s" % [was, _area()])
	session.request_action(&"select_structure", {"value": 1})
	await frames(5)

	# Recessed entry: a drag on the front wall.
	await _look(0.0, 0.3, 30.0)
	await _tool(&"cut")
	n = _steps()
	var front := house.position.y
	await _drag(_px(Vector3(house.position.x + 3.0, 0.4, front)), _px(Vector3(house.position.x + 6.0, 2.2, front)), "m5_recess_drag")
	check(_steps() == n + 1 and session.get_snapshot()["cuts"] == 1, "a recess in the front wall, one step")
	print("INFO recess ", session.cut_box())
	await _tool(&"select")
	n = _steps()
	was = str(session.cut_box())
	await _look(0.45, 0.5, 32.0)
	await _pull(&"side", 2, Vector3(0, 0, 0.75))
	check(_steps() == n + 1 and str(session.cut_box()) != was, "the recess is made deeper by its dot: %s" % session.cut_box())

	# Rooftop setback: a drag on the roof along the front.
	await _look(0.4, 0.95, 36.0)
	await _tool(&"cut")
	n = _steps()
	var top: float = session.plan.level_base(int(session.plan.masses[0]["base"]) + int(session.plan.masses[0]["floors"]))
	await _drag(_px(Vector3(house.position.x + 0.3, top, front + 0.3)), _px(Vector3(house.end.x - 0.3, top, front + 2.5)), "m6_setback_drag")
	check(_steps() == n + 1 and session.get_snapshot()["cuts"] == 2, "a rooftop setback, one step")
	check(is_equal_approx(float(session.cut_box()["z"]), front) and int(session.cut_box()["floors"]) == 1, "it runs to the front edge")
	print("INFO setback ", session.cut_box())
	await _tool(&"select")
	await _look(0.5, 0.55, 44.0)
	await shot("m7_all_parts")
	check(session.blueprint().validate(), "the house is valid")
	check(not session.plan.auto_door().x == -999 and session.blueprint().floors[0].walls.any(func(w: WallSegment) -> bool: return not w.openings.is_empty()), "it has openings on the ground floor")

	# Lot fit: a garage pushed off the lot is refused and says why.
	session.select_structure(2)
	n = _steps()
	session.request_action(&"move_by", {"x": 0.0, "z": 20.0})
	await frames(12)
	var rows: Array = session.get_snapshot()["structures"]
	check(not bool(rows[1]["ok"]) and bool(rows[0]["ok"]), "off the lot: only the garage is marked (%s)" % rows[1]["reason"])
	check(not session.build_status(session.blueprint())["ok"] or session.site_status["status"] == &"blocked", "Build is refused: %s" % session.site_status["text"])
	await shot("m8_off_the_lot")
	await key(KEY_Z, true)
	await frames(12)
	check(_steps() == n and bool((session.get_snapshot()["structures"] as Array)[1]["ok"]), "Ctrl+Z puts it back")
	print("INFO status ", session.site_status.get("text", ""), " | ", session.site_status.get("charge_cents", 0))

	var funds := EconomyManager.get_balance_cents()
	var quoted := int(session.site_status.get("charge_cents", 0))
	await key(KEY_ENTER)
	if builder.is_open():
		await key(KEY_ENTER)
	await frames(20)
	check(not builder.is_open() and lane.registry.get_count() == 2, "built: %d buildings" % lane.registry.get_count())
	check(funds - EconomyManager.get_balance_cents() == quoted, "charged what it showed: %d cents" % quoted)
	var stood := _digest()
	await _district("m9_built")
	await key(KEY_Z, true)
	await frames(6)
	check(lane.registry.get_count() == 0 and EconomyManager.get_balance_cents() == funds, "one Ctrl+Z takes both back and refunds")
	await key(KEY_Z, true, true)
	await frames(6)
	check(_digest() == stood, "redo is exact")
	check(SaveService.save_slot(SLOT) == OK, "saved")
	FileAccess.open(out_dir + "/digest.txt", FileAccess.WRITE).store_string(_digest())


func _district(name: String) -> void:
	var at: Vector3 = lane.registry.get_all()[0].transform.origin
	rts_path(at, 32.0, 24.0, 0.0).call(0.0)
	await frames(30)
	await shot(name)


func _reload() -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", SLOT)
	await start_main()
	await frames(30)
	GameClock.set_speed(0)
	check(_digest() == FileAccess.get_file_as_string(out_dir + "/digest.txt"), "after a restart both buildings are the same")
	await _district("r1_reloaded")
	var house: BuildingInstance = lane.registry.get_all()[0]
	var garage := lane.registry.get_accessories(house.id)[0]
	EventBus.action_requested.emit(&"edit_shell", garage)
	await frames(25)
	builder = lane.get_builder()
	session = builder.session
	check(session.instance_id == house.id and session.active_instance() == garage.id, "Edit on the garage opens the house's session with the garage on screen")
	check(session.get_snapshot()["at_baseline"], "nothing changed yet")
	await shot("r2_garage_open")
	var kept := house.blueprint.to_dict()
	session.select_mass(1)
	await frames(4)
	await _look(0.5, 0.6, 40.0)
	await _pull(&"side", 0, Vector3(0, 0, -1))
	await key(KEY_ENTER)
	if builder.is_open():
		await key(KEY_ENTER)
	await frames(10)
	check(not builder.is_open(), "applied: %s" % session.site_status.get("text", ""))
	check(house.blueprint.to_dict() == kept, "the house is untouched")
	await _district("r3_garage_changed")
	await key(KEY_Z, true)
	check(_digest() == FileAccess.get_file_as_string(out_dir + "/digest.txt"), "undo gives the saved lot back")


func _roofs() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = true
	await add_community(Rect2(-120, 40, 240, 140), Vector2(28, 36))
	await _open(_good_lot(), &"cottage")
	session.set_mass(1, {"w": 10.0, "d": 8.0, "floors": 2})
	session.select_mass(1)
	await _look(0.6, 0.4, 32.0)
	var before: Dictionary = session.get_snapshot()
	await _pull(&"pitch", -1, Vector3(0, 1.2, 0), "o1_pitch_drag")
	var after: Dictionary = session.get_snapshot()
	check(session.selected_mass().get("pitch") != before.get("selected", {}).get("pitch", -1), "pitch handle: %s" % session.selected_mass().get("pitch"))
	await _pull(&"eave", -1, Vector3(0, 0, 0) + _out_of(&"eave") * 0.5, "o2_overhang_drag")
	check(float(session.get_snapshot()["overhang"]) > float(after["overhang"]) + 0.1, "overhang handle: %.2f to %.2f m" % [after["overhang"], session.get_snapshot()["overhang"]])
	await _look(0.6, 0.5, 34.0)
	await shot("o3_roof")

	session.request_action(&"set_family", {"value": &"brick", "scope": &"building"})
	session.set_mass(1, {"w": 16.0, "d": 16.0, "floors": 2, "roof": "flat"})
	await _look(0.6, 1.0, 46.0)
	await _tool(&"cut")
	var top: float = session.plan.level_base(2)
	var c := BlockMass.area(session.plan.masses[0]).get_center()
	var n := _steps()
	session.request_action(&"set_cut_floors", {"value": 2})
	await _drag(_px(Vector3(c.x - 3, top, c.y - 3)), _px(Vector3(c.x + 3, top, c.y + 3)), "o4_courtyard_drag")
	check(_steps() == n + 1 and session.get_snapshot()["cuts"] == 1, "a courtyard, one step: %s" % session.cut_box())
	await _tool(&"select")
	await _tool(&"tower")
	n = _steps()
	var parts := session.plan.masses.size()
	await _drag(_px(Vector3(c.x - 8, top, c.y - 8)), _px(Vector3(c.x - 3.5, top, c.y - 3.5)))
	check(_steps() == n + 1 and session.plan.masses.size() == parts + 1, "a tower on the roof")
	await _tool(&"select")
	await _look(0.6, 0.8, 50.0)
	await shot("o5_courtyard_tower")
	builder.close()


func _out_of(kind: StringName) -> Vector3:
	for handle: Dictionary in builder._handles:
		if handle["kind"] == kind:
			var out: Vector2 = handle["out"]
			return Vector3(out.x, 0, out.y)
	return Vector3.ZERO
