extends "../../../wave-0/BM0.1.evidence/probe/common.gd"
## Final gate of Wave 3: a house with garage and shed through its whole life, in the real
## window and with real money. property.gd make [slope] | reload

const SLOT := &"bm35-gate"
var bills: Array[int] = []


func run() -> void:
	EventBus.transaction_posted.connect(func(cents: int, _why: String) -> void: bills.append(cents))
	match arg(1):
		"make": await _make()
		"reload": await _reload()


# --- the world as one comparable text -------------------------------------------


func _canon(value: Variant) -> String:
	if value is Dictionary:
		var rows := PackedStringArray()
		for k: Variant in value:
			rows.append(str(k) + "=" + _canon(value[k]))
		rows.sort()
		return "{%s}" % ",".join(rows)
	if value is Array:
		var items := PackedStringArray()
		for item: Variant in value:
			items.append(_canon(item))
		return "[%s]" % ",".join(items)
	return var_to_str(value)


func state() -> Dictionary:
	var rows := {}
	for one in lane.registry.get_all():
		rows[one.id] = [one.blueprint.to_dict(), one.transform, one.parcel_id, one.primary_id]
	var sites := {}
	for lot in parcels.get_parcels():
		sites[lot.id] = [lot.get_building_ids(), lot.get_protected_building_ids(), lot.is_locked(), lot.get_polygon()]
	return {
		"buildings": _canon(rows).sha256_text(), "lots": _canon(sites).sha256_text(),
		"ground": var_to_str(TerrainService.get_canvas().save_state()["heightmap"] if TerrainService.get_canvas().save_state().has("heightmap") else TerrainService.get_canvas().get_height_bytes()).sha256_text(),
		"funds": EconomyManager.get_balance_cents(),
	}


func differ(a: Dictionary, b: Dictionary) -> String:
	var out := PackedStringArray()
	for k: String in a:
		if a[k] != b[k]:
			out.append("%s %s" % [k, "" if k != "funds" else "%d -> %d" % [a[k], b[k]]])
	return ", ".join(out)


func same(a: Dictionary, what: String) -> void:
	var now := state()
	check(a == now, "%s%s" % [what, "" if a == now else "  DIFFERS: " + differ(a, now)])


## One change: one step, one bill of exactly `price`, exact undo and redo, twice.
func did(what: String, before: Dictionary, steps: int, price: int) -> void:
	var after := state()
	check(after != before, "%s: something happened" % what)
	check(CommandStack.get_undo_count() == steps + 1, "%s: one undo step (%d to %d)" % [what, steps, CommandStack.get_undo_count()])
	var expected: Array[int] = []
	if price != 0:
		expected.append(-price)
	check(bills == expected and int(before["funds"]) - int(after["funds"]) == price,
		"%s: one bill of %d cents, bills %s, balance %d -> %d" % [what, price, bills, before["funds"], after["funds"]])
	for i in 2:
		await key(KEY_Z, true)
		same(before, "%s: undo %d is exact" % [what, i + 1])
		await key(KEY_Z, true, true)
		same(after, "%s: redo %d is exact" % [what, i + 1])
	bills.clear()


# --- building things -------------------------------------------------------------


func shell(title: String, w: float, d: float, floors: int, family: StringName) -> BuildingBlueprint:
	var s := BlockSession.new()
	s.request_action(&"set_family", {"value": family, "scope": &"building"})
	s.set_mass(1, {"w": w, "d": d, "floors": floors})
	s.plan.name = title
	return s.plan.compile(StringName("gate_" + title.to_lower().replace(" ", "_")))


func accept(request: Dictionary) -> Dictionary:
	var quote := BuildingProperty.quote(request)
	if bool(quote["ok"]) and not (quote["unacknowledged"] as Array).is_empty():
		request["acknowledged"] = quote["codes"]
		request["acknowledged_revision"] = quote["issue_revision"]
		quote = BuildingProperty.quote(request)
	return quote


func fresh_part(blueprint: BuildingBlueprint, lot: ZoneParcel, along: Vector2, label: String) -> Dictionary:
	var c := lot.get_centroid() + along.rotated(turn_of(lot))
	return {"kind": &"new", "blueprint": blueprint, "anchor": c, "rotation": -turn_of(lot), "snap": false,
		"parcel_id": lot.id, "label": label}


func turn_of(lot: ZoneParcel) -> float:
	var p := lot.get_polygon()
	var long := Vector2.ZERO
	for i in p.size():
		var side := p[(i + 1) % p.size()] - p[i]
		if side.length() > long.length():
			long = side
	return fposmod(long.angle(), PI)


func estate(lot: ZoneParcel, tag: String = "") -> Dictionary:
	return {"registry": lane.registry, "terrain": TerrainService, "parts": [
		fresh_part(shell("House" + tag, 9, 7, 2, &"cottage"), lot, Vector2(-8, 0), ""),
		fresh_part(shell("Garage" + tag, 4, 6, 1, &"cottage"), lot, Vector2(2, -4), "garage"),
		fresh_part(shell("Shed" + tag, 3, 3, 1, &"cottage"), lot, Vector2(9, 4), "shed")]}


func big_lots() -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	for lot in lots():
		if bool(accept(estate(lot))["can_apply"]):
			out.append(lot)
			if out.size() == 5:
				break
	return out


func look(at: Vector3, high: float = 34.0) -> void:
	(main.get_node("%RTSCamera3D") as RTSCamera3D).set_view(at, 15.0, 55.0, high)
	await frames(50)


func ground(x: float, z: float) -> Vector3:
	return Vector3(x, TerrainService.get_height_at(x, z), z)


func ctrl_mouse(at: Vector2, down: Variant, mask: int) -> void:
	if down == null:
		var event := InputEventMouseMotion.new()
		event.position = at; event.global_position = at; event.relative = Vector2(4, 4)
		event.button_mask = mask; event.ctrl_pressed = true
		get_tree().root.push_input(event, true)
		return
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT; press.pressed = down
	press.position = at; press.global_position = at; press.button_mask = mask; press.ctrl_pressed = true
	get_tree().root.push_input(press, true)


## A bumpy hillside, so that every pad costs money and neighbouring pads touch.
func _slope(grade: float) -> void:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var size := canvas.get_resolution()
	var rect := Rect2i(0, 0, size, size)
	var values := canvas.get_height_region(rect)
	for z in size:
		for x in size:
			var at := canvas.pixel_to_world(x, z)
			values[z * size + x] = 6.0 + at.x * grade + at.y * grade * 0.6 + sin(at.x * 0.4) * 0.15
	canvas.set_height_region(rect, values)


# --- the life of a property --------------------------------------------------------


func _make() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(900_000_037)
	await add_community(Rect2(-150, 20, 300, 160), Vector2(32, 40))
	if arg(2) == "slope":
		_slope(0.05)
		await frames(30)
	var free := big_lots()
	print("INFO lots that take the property: ", free.map(func(l: ZoneParcel) -> StringName: return l.id))
	if free.size() < 4:
		check(false, "four suitable lots")
		return
	CommandStack.clear()
	bills.clear()
	var history: Array[Dictionary] = [state()]

	# Refusals first: nothing may move.
	var request := estate(free[0])
	var quote := accept(request)
	var price := int(quote["charge_cents"])
	await _refused("build", func() -> EditorCommand: return BuildingProperty.command(request), price, free[0], func() -> void: quote = accept(request))
	price = int(quote["charge_cents"])

	# Build.
	var steps := CommandStack.get_undo_count()
	bills.clear()
	history = [state()]
	check(CommandStack.commit(BuildingProperty.command(request)), "build commits: %s" % quote["reason"])
	await did("build", history[-1], steps, price)
	history.append(state())
	var ids := parcels.get_buildings_for(free[0].id)
	var house := lane.registry.get_instance(ids[0])
	check(ids.size() == 3 and house.primary_id == &"" and lane.registry.get_accessories(house.id).size() == 2, "house first, garage and shed belong to it")
	await look(house.transform.origin)
	await shot("p1_built")

	# Change garage and house together.
	var garage := lane.registry.get_accessories(house.id)[0]
	var change := {"registry": lane.registry, "terrain": TerrainService, "parcel_id": free[0].id, "parts": [
		{"kind": &"revision", "building_id": house.id, "blueprint": shell("House", 9, 7, 3, &"cottage")},
		{"kind": &"revision", "building_id": garage.id, "blueprint": shell("Garage", 4, 7, 1, &"cottage")}]}
	quote = accept(change)
	await _refused("change", func() -> EditorCommand: return BuildingProperty.command(change), int(quote["charge_cents"]), free[0], func() -> void: quote = accept(change))
	bills.clear()
	steps = CommandStack.get_undo_count()
	history[-1] = state()
	check(CommandStack.commit(BuildingProperty.command(change)), "change commits: %s" % quote["reason"])
	await did("change", history[-1], steps, int(quote["charge_cents"]))
	history.append(state())

	# Move, with the pointer.
	var target := free[1]
	var spot := target.get_centroid() + Vector2(-8, 0).rotated(turn_of(target))
	var move := {"kind": &"relocate", "building_id": house.id, "transform": Transform3D(house.transform.basis, ground(spot.x, spot.y)),
		"parcel_id": target.id, "registry": lane.registry, "terrain": TerrainService}
	quote = accept(move)
	await _refused("move", func() -> EditorCommand: return BuildingProperty.command(move), int(quote["charge_cents"]), target, func() -> void: quote = accept(move))
	history[-1] = state()
	var middle := (house.transform.origin + ground(spot.x, spot.y)) * 0.5
	await look(middle, 60.0)
	EventBus.action_requested.emit(&"relocate", house)
	await frames(4)
	var tool := ToolService.get_active_tool() as PlaceBuildingTool
	check(tool != null and tool.is_relocating(), "Relocate is armed")
	move_to(to_screen(ground(spot.x, spot.y)))
	await frames(4)
	await key(KEY_Y)
	await frames(4)
	await shot("p2_move")
	print("INFO move quote: %s | parts %d | %s" % [tool.placement.get("reason", ""), (tool.placement["quote"]["parts"] as Array).size(), tool.placement["quote"]["codes"]])
	price = int(tool.placement["quote"]["charge_cents"])
	steps = CommandStack.get_undo_count()
	bills.clear()
	await click(to_screen(ground(spot.x, spot.y)))
	await frames(4)
	check(parcels.get_buildings_for(target.id).size() == 3 and parcels.get_buildings_for(free[0].id).is_empty(), "all three moved to %s" % target.id)
	await did("move", history[-1], steps, price)
	history.append(state())
	ToolService.deactivate()

	# Copy, with Ctrl held.
	target = free[2]
	spot = target.get_centroid() + Vector2(-8, 0).rotated(turn_of(target))
	await look((house.transform.origin + ground(spot.x, spot.y)) * 0.5, 70.0)
	SelectionService.clear_selection()
	await frames(20)
	var from := to_screen(house.transform.origin + Vector3(0, 1.0, 0))
	var to := to_screen(ground(spot.x, spot.y))
	ctrl_mouse(from, null, 0)
	await frames(2)
	ctrl_mouse(from, true, 1)
	for i in 10:
		ctrl_mouse(from.lerp(to, (i + 1) / 10.0), null, 1)
		await frames(2)
	tool = ToolService.get_active_tool() as PlaceBuildingTool
	price = -1
	if tool != null:
		await key(KEY_Y)
		print("INFO copy quote: %s | parts %d | %s" % [tool.placement.get("reason", ""), (tool.placement["quote"]["parts"] as Array).size(), tool.placement["quote"]["codes"]])
		price = int(tool.placement["quote"]["charge_cents"])
	await shot("p3_copy")
	steps = CommandStack.get_undo_count()
	bills.clear()
	ctrl_mouse(to, false, 0)
	await frames(6)
	var twins := parcels.get_buildings_for(target.id)
	check(twins.size() == 3 and lane.registry.get_count() == 6, "a second property of three buildings")
	if twins.size() == 3:
		check(not twins.has(house.id) and lane.registry.get_accessories(twins[0]).all(func(a: BuildingInstance) -> bool: return a.primary_id == twins[0]), "new ids, garage and shed point at the new house")
		await did("copy", history[-1], steps, price)
		history.append(state())
	ToolService.deactivate()

	# Bulldoze a property and one shed, with the pointer.
	for which: String in ["property", "shed"]:
		var victim: BuildingInstance = lane.registry.get_instance(twins[0]) if which == "property" else lane.registry.get_accessories(house.id)[1]
		await look(victim.transform.origin, 40.0)
		var count := lane.registry.get_count()
		var gone := DemolishBuildingCommand.new(lane.registry, victim) if which == "shed" else BuildingProperty.demolish(lane.registry, victim)
		if gone is PropertyTransaction:
			await _late_failure("bulldoze", gone)
		steps = CommandStack.get_undo_count()
		history[-1] = state()
		bills.clear()
		EventBus.action_requested.emit(&"tool:demolish", null)
		await frames(4)
		var at := to_screen(victim.transform.origin)
		move_to(at)
		await frames(3)
		await shot("p4_bulldoze_" + which)
		await click(at)
		await frames(4)
		check(lane.registry.get_count() == count - (3 if which == "property" else 1), "bulldozed %s: %d to %d buildings" % [which, count, lane.registry.get_count()])
		ToolService.deactivate()
		await did("bulldoze " + which, history[-1], steps, 0)
		history.append(state())

	# The whole history back and forth.
	for i in range(history.size() - 2, -1, -1):
		check(CommandStack.undo(), "undo step %d" % i)
		same(history[i], "history %d after undo" % i)
	for i in range(1, history.size()):
		check(CommandStack.redo(), "redo step %d" % i)
		same(history[i], "history %d after redo" % i)
	# Save with the copy standing, and with undone work behind it.
	CommandStack.undo(); CommandStack.undo()
	var saved := state()
	check(SaveService.save_slot(SLOT) == OK, "saved")
	var file := FileAccess.open(out_dir + "/property_state.txt", FileAccess.WRITE)
	file.store_string(var_to_str(saved))
	file.close()


## Too little money, a lot that changed after the quote, a failure in a later part.
func _refused(what: String, make: Callable, price: int, lot: ZoneParcel, requote: Callable) -> void:
	var clean := state()
	var steps := CommandStack.get_undo_count()
	print("INFO %s costs %d cents" % [what, price])
	if price > 0:
		var funds := EconomyManager.get_balance_cents()
		var poor: EditorCommand = make.call()
		EconomyManager.balance_cents = price - 1
		check(not CommandStack.commit(poor), "%s with one cent too little is refused" % what)
		check(EconomyManager.get_balance_cents() == price - 1, "%s: no money moved" % what)
		EconomyManager.balance_cents = funds
		same(clean, "%s: too little money changes nothing" % what)
	# Somebody redraws the lot while the quote is on screen.
	var late: EditorCommand = make.call()
	var outline := lot.get_polygon()
	var centre := lot.get_centroid()
	var smaller := PackedVector2Array()
	for p in outline:
		smaller.append(centre + (p - centre) * 0.55)
	check(_redraw(lot, smaller), "%s: the lot is redrawn meanwhile" % what)
	var changed := state()
	check(not CommandStack.commit(late), "%s on a lot that changed is refused" % what)
	same(changed, "%s: the refusal changes nothing" % what)
	check(_redraw(lot, outline), "the lot is put back")
	same(clean, "%s: clean again" % what)
	requote.call()
	var command: EditorCommand = make.call()
	if command is PropertyTransaction:
		await _late_failure(what, command)
	check(CommandStack.get_undo_count() == steps, "%s: refusals leave no history" % what)


func _redraw(lot: ZoneParcel, outline: PackedVector2Array) -> bool:
	if not lot.assign_polygon(outline, 0.0):
		return false
	parcels._index_dirty = true
	parcels.touch(lot.id)
	return true


## Let every part after the first fail once, by the command's own fault switch or by
## taking the part away.
func _late_failure(what: String, command: PropertyTransaction) -> void:
	var stages := command._stages.duplicate()
	for n in range(1, stages.size()):
		var clean := state()
		var ids := Ids.snapshot()
		var revisions := [lane.registry.get_revision(), parcels.get_revision()]
		bills.clear()
		var broken := stages.duplicate()
		var honest: Callable = stages[n]
		broken[n] = func(done: Array[EditorCommand]) -> EditorCommand:
			var part: EditorCommand = honest.call(done)
			if "fault_injection" in part:
				part.set("fault_injection", &"parcel")
				return part
			return null
		command._stages.assign(broken)
		check(not CommandStack.commit(command), "%s: part %d fails" % [what, n + 1])
		same(clean, "%s: a failure in part %d leaves no trace" % [what, n + 1])
		check(bills.is_empty() and ids == Ids.snapshot() and revisions == [lane.registry.get_revision(), parcels.get_revision()],
			"%s: no bill, no id used up, no counter moved" % what)
	command._stages.assign(stages)


func _reload() -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", SLOT)
	await start_main()
	GameClock.set_speed(0)
	await frames(30)
	var wanted: Dictionary = str_to_var(FileAccess.get_file_as_string(out_dir + "/property_state.txt"))
	same(wanted, "a new process loads the same buildings, lots, ground and money")
	var primaries: Array[BuildingInstance] = []
	for one in lane.registry.get_all():
		if one.primary_id == &"":
			primaries.append(one)
	check(primaries.size() == 2 and primaries.all(func(p: BuildingInstance) -> bool: return lane.registry.get_accessories(p.id).size() == 2), "two houses with garage and shed each")
	bills.clear()
	var before := state()
	check(CommandStack.commit(BuildingProperty.demolish(lane.registry, primaries[1])), "bulldoze after the reload")
	await did("bulldoze after reload", before, 0, 0)
	await look(primaries[0].transform.origin, 60.0)
	await shot("p5_reloaded")
	# Save again: nothing may drift.
	CommandStack.undo()
	var again := SaveService.collect_save()
	check(SaveService.apply_save(again) == OK, "saved and loaded once more")
	same(before, "nothing drifts over a second save")
