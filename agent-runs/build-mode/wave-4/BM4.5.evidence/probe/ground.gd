extends "res://agent-runs/build-mode/wave-3/BM3.5.evidence/probe/property.gd"
## Final gate of Wave 4: what grows, through the whole life of a property and of painted cover.
## ground.gd life [biome] | paint [biome] | slope | builder | old

var cover: GroundCover
var plants: LandscapePlants
var gardens: Node
var eye := Vector3(0, 30, 0)
const TREES := ["oak", "maple", "copper", "blossom", "fir"]


func run() -> void:
	match arg(1):
		"life": await _life()
		"paint": await _paint()
		"builder": await _builder()


func begin(biome: String, border: String = "road") -> void:
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": biome, "border": border, "lot": Vector2(18, 28), "free": true}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	await start_main()
	GameClock.set_speed(0)
	parts()


func parts() -> void:
	plants = main.find_children("LandscapePlants", "", true, false)[0]
	cover = plants.cover
	gardens = main.find_children("LotGardens", "", true, false)[0]


func settle() -> void:
	await frames(12)
	for i in 600:
		if cover.is_settled() and plants._dirty.is_empty() and (gardens._todo as Array).is_empty() and (gardens._waiting as Array).is_empty():
			break
		await frames(1)
	await frames(12)


## Everything that grows, as text: ground cover, painted plants, gardens.
func growth() -> Dictionary:
	cover.flush(eye)
	var out := {"cover": [], "painted": [], "gardens": []}
	for key: Vector2i in cover._tiles:
		var tile := cover.get_tile_plants(key)
		for kind: StringName in tile:
			var data := tile[kind] as PackedFloat32Array
			if not data.is_empty():
				out["cover"].append("%s %s %s" % [key, kind, data.to_byte_array().hex_encode().sha256_text()])
	for key: Vector2i in plants._tiles:
		if plants._tiles[key] == null:
			continue
		for node in (plants._tiles[key] as Node).find_children("*", "MultiMeshInstance3D", true, false):
			var mesh := (node as MultiMeshInstance3D).multimesh
			out["painted"].append("%s %s %d %s" % [key, str(node.name).rstrip("0123456789@"), mesh.instance_count, mesh.buffer.to_byte_array().hex_encode().sha256_text()])
	for key: String in gardens._placed:
		var rows := PackedStringArray()
		for pose: Transform3D in gardens._placed[key]["transforms"]:
			rows.append(var_to_str(pose))
		rows.sort()
		out["gardens"].append(key + " " + "".join(rows).sha256_text())
	for kind: String in out:
		out[kind].sort()
	return out


func grown_same(a: Dictionary, b: Dictionary, what: String) -> void:
	var words := PackedStringArray()
	for kind: String in a:
		if kind == "cover":
			# Only squares near enough to be grown both times say anything.
			var here := {}
			var there := {}
			for row: String in a[kind]:
				here[row.get_slice(")", 0)] = true
			for row: String in b[kind]:
				there[row.get_slice(")", 0)] = true
			a[kind] = a[kind].filter(func(row: String) -> bool: return there.has(row.get_slice(")", 0)))
			b[kind] = b[kind].filter(func(row: String) -> bool: return here.has(row.get_slice(")", 0)))
		if a[kind] != b[kind]:
			var off := 0
			for row: String in a[kind]:
				off += 0 if row in b[kind] else 1
			words.append("%s: %d of %d rows differ" % [kind, off, a[kind].size()])
	check(words.is_empty(), "%s%s" % [what, "" if words.is_empty() else "  " + ", ".join(words)])


## No plant in a wall, on a road or a garden path, in the air or under water.
func clean(what: String) -> void:
	cover.flush(eye)
	var bad := {"in a wall": 0, "on a road": 0, "on a path": 0, "off the ground": 0, "in water": 0}
	var first := {}
	var seen := 0
	var walls: Array[Rect2] = []
	for home in lane.registry.get_all():
		walls.append(home.get_aabb().grow(-0.05))
	var lines: Array = []
	for lot: StringName in gardens._sent:
		lines.append_array(gardens._sent[lot])
	var roads := {}
	var water := TerrainService.get_canvas().get_water_level()
	for key: Vector2i in cover._tiles:
		var middle := (Vector2(key) + Vector2.ONE * 0.5) * GroundCover.TILE
		var near_walls := walls.filter(func(r: Rect2) -> bool: return r.grow(24.0).has_point(middle))
		var near_lines := lines.filter(func(l: PackedVector2Array) -> bool: return middle.distance_to(Geometry2D.get_closest_point_to_segment(middle, l[0], l[1])) < 16.0)
		var tile := cover.get_tile_plants(key)
		for kind: StringName in tile:
			var data := tile[kind] as PackedFloat32Array
			for i in range(0, data.size(), 16):
				var p := Vector2(data[i + 3], data[i + 11])
				seen += 1
				var wrong: Array[String] = []
				if near_walls.any(func(r: Rect2) -> bool: return r.has_point(p)):
					for r: Rect2 in near_walls:
						if r.has_point(p):
							print("INFO %s stands %.2f m inside a building's box" % [kind, 0.05 + minf(minf(p.x - r.position.x, r.end.x - p.x), minf(p.y - r.position.y, r.end.y - p.y))])
					wrong.append("in a wall")
				if near_lines.any(func(l: PackedVector2Array) -> bool: return p.distance_to(Geometry2D.get_closest_point_to_segment(p, l[0], l[1])) < 0.6):
					wrong.append("on a path")
				var h := TerrainService.get_height_at(p.x, p.y)
				if absf(data[i + 7] - _drawn_ground(p)) > 0.1:
					wrong.append("off the ground")
				if h < water - 0.11:
					wrong.append("in water")
				if i % 64 == 0:
					var road := RoadService.nearest_segment(p, 20.0)
					if not road.is_empty() and float(road.distance) < RoadService.get_segment(road.segment_id).get_total_width() * 0.5 - 0.1:
						wrong.append("on a road")
				for one in wrong:
					bad[one] += 1
					if not first.has(one):
						first[one] = "%s at %s, y %.2f ground %.2f" % [kind, p.snapped(Vector2.ONE * 0.01), data[i + 7], h]
	var total := 0
	for one: String in bad:
		total += bad[one]
	check(total == 0 and seen > 0, "%s: %d ground plants stand where they may %s %s" % [what, seen, "" if total == 0 else str(bad), first if total > 0 else ""])
	var trees := 0
	var hits := PackedStringArray()
	for key: String in gardens._placed:
		var kind: String = gardens._placed[key]["kind"]
		if not kind in TREES:
			continue
		for pose: Transform3D in gardens._placed[key]["transforms"]:
			trees += 1
			var p := Vector2(pose.origin.x, pose.origin.z)
			var reach: float = gardens.crown_radius(kind) * pose.basis.get_scale().x
			for r in walls:
				var gap := p.distance_to(p.clamp(r.position, r.end))
				if gap < reach:
					hits.append("%s at %s, crown %.1f, wall %.1f m" % [kind, p.snapped(Vector2.ONE * 0.1), reach, gap])
			for l: PackedVector2Array in lines:
				if p.distance_to(Geometry2D.get_closest_point_to_segment(p, l[0], l[1])) < reach:
					hits.append("%s over a walk at %s" % [kind, p.snapped(Vector2.ONE * 0.1)])
	check(hits.is_empty(), "%s: %d garden trees clear of walls and walks %s" % [what, trees, hits.slice(0, 4)])


## Commit, look, then undo and redo twice: city and growth exact each time.
func cycle(what: String, command: EditorCommand) -> bool:
	await settle()
	var s0 := state()
	var g0 := growth()
	if not CommandStack.commit(command):
		check(false, "%s commits" % what)
		return false
	await settle()
	var s1 := state()
	var g1 := growth()
	check(s1 != s0, "%s happened" % what)
	clean(what)
	var trees := _trees()
	for i in 2:
		CommandStack.undo()
		await settle()
		same(s0, "%s: undo %d, city" % [what, i + 1])
		grown_same(g0, growth(), "%s: undo %d, plants" % [what, i + 1])
		if i == 0:
			var old := _trees()
			print("INFO %s | garden trees %d before, %d after, %d stand where they stood" % [what, old.size(), trees.size(), trees.filter(func(t: String) -> bool: return t in old).size()])
		CommandStack.redo()
		await settle()
		same(s1, "%s: redo %d, city" % [what, i + 1])
		grown_same(g1, growth(), "%s: redo %d, plants" % [what, i + 1])
	return true


func _trees() -> Array:
	var out := []
	for key: String in gardens._placed:
		if gardens._placed[key]["kind"] in TREES:
			for pose: Transform3D in gardens._placed[key]["transforms"]:
				out.append("%s %s" % [gardens._placed[key]["kind"], pose.origin.snapped(Vector3.ONE * 0.1)])
	return out


func see(at: Vector3, name: String) -> void:
	var camera := main.get_node("%RTSCamera3D") as RTSCamera3D
	for node: Node in main.find_children("HUDRoot", "", true, false):
		node.visible = false
	camera.set_process(false)
	for row: Array in [["eye", Vector3(11, 1.6, -13), 1.0], ["yard", Vector3(20, 18, -24), 0.0]]:
		var from: Vector3 = at + row[1]
		from.y = maxf(from.y, TerrainService.get_height_at(from.x, from.z) + 1.5)
		camera.look_at_from_position(from, at + Vector3.UP * row[2])
		await settle()
		await shot("%s_%s" % [name, row[0]])
	camera.set_process(true)
	for node: Node in main.find_children("HUDRoot", "", true, false):
		node.visible = true


func _life() -> void:
	var biome := arg(2, "meadow")
	await begin(biome)
	await add_community(Rect2(-150, 20, 300, 160), Vector2(32, 40))
	if arg(3) == "slope":
		_slope(0.05)
		await frames(30)
	CommandStack.clear()
	var free := big_lots()
	if free.size() < 4:
		check(false, "four suitable lots, found %d" % free.size())
		return
	var c := free[0].get_centroid()
	eye = ground(c.x, c.y) + Vector3(0, 20, 0)
	await look(ground(c.x, c.y))
	await settle()
	clean("empty lots, %s" % biome)
	var start := state()
	var start_growth := growth()
	# Open a new property.
	var request := estate(free[0])
	accept(request)
	if not await cycle("build house, garage, shed", BuildingProperty.command(request)):
		return
	var house := lane.registry.get_instance(parcels.get_buildings_for(free[0].id)[0])
	var garage := lane.registry.get_accessories(house.id)[0]
	await see(house.transform.origin, "life_%s%s_1" % [biome, arg(3)])
	# A one-sided extension: the anchored wall must stay, redo must land on the same spot.
	var bigger := shell("House", 11, 7, 2, &"cottage")
	var at := house.transform
	at.origin += at.basis * Vector3(1, 0, 0)
	for with_garage: bool in [false, true]:
		var rows: Array = [{"kind": &"revision", "building_id": house.id, "anchor_transform": at, "blueprint": bigger if not with_garage else shell("House", 12, 8, 2, &"cottage")}]
		if with_garage:
			rows.append({"kind": &"revision", "building_id": garage.id, "blueprint": shell("Garage", 4, 7, 1, &"cottage")})
		var change := {"registry": lane.registry, "terrain": TerrainService, "parcel_id": free[0].id, "parts": rows}
		var quote := accept(change)
		print("INFO extension quote ", quote["reason"], " ", quote.get("codes"))
		if bool(quote["can_apply"]):
			await cycle("extension%s" % (" with garage" if with_garage else ""), BuildingProperty.command(change))
	await see(house.transform.origin, "life_%s%s_2" % [biome, arg(3)])
	# Move to the next lot, copy to a third, bulldoze.
	for step: Array in [["move", 1], ["copy", 2]]:
		var lot: ZoneParcel = free[step[1]]
		var spot := lot.get_centroid() + Vector2(-8, 0).rotated(turn_of(lot))
		var pose := Transform3D(house.transform.basis, ground(spot.x, spot.y))
		eye = pose.origin + Vector3(0, 20, 0)
		await look(pose.origin)
		var go := {}
		if step[0] == "move":
			go = {"kind": &"relocate", "building_id": house.id, "transform": pose, "parcel_id": lot.id, "registry": lane.registry, "terrain": TerrainService}
		else:
			go = BuildingProperty.copy_request({"kind": &"new", "blueprint": house.blueprint, "anchor": spot, "rotation": -turn_of(lot), "snap": false, "parcel_id": lot.id, "registry": lane.registry, "terrain": TerrainService}, house)
		var quote := accept(go)
		if bool(quote["can_apply"]):
			await cycle(step[0], BuildingProperty.command(go))
		else:
			print("INFO %s refused: %s" % [step[0], quote["reason"]])
	await cycle("demolish garage", DemolishBuildingCommand.new(lane.registry, lane.registry.get_accessories(house.id)[0]))
	await cycle("demolish property", BuildingProperty.demolish(lane.registry, house))
	while CommandStack.get_undo_count() > 0:
		if not CommandStack.undo():
			check(false, "history runs back")
			break
	await settle()
	var undrawn := 0
	var stale := 0
	for tile: Variant in cover._tiles.values():
		if tile.dirty:
			stale += 1
			for visual in tile.visuals:
				undrawn += visual.multimesh.visible_instance_count
	print("INFO squares out of range and not yet replanted: %d, plants they draw: %d" % [stale, undrawn])
	eye = ground(c.x, c.y) + Vector3(0, 20, 0)
	await look(ground(c.x, c.y))
	await settle()
	clean("everything undone")
	var end := state()
	for part: String in end:
		check(start[part] == end[part], "everything undone: %s as at the start" % part)
	grown_same(start_growth, growth(), "everything undone")


# --- painted cover ----------------------------------------------------------------


func stroke(mode: String, from: Vector2, to: Vector2) -> bool:
	var tool: TerrainTool = main.find_children("TerrainBrushTool", "", true, false)[0]
	tool.set_option(&"mode", mode)
	if not tool.begin_stroke(from):
		return false
	for i in 24:
		tool.brush.center = from.lerp(to, i / 23.0)
		tool.tick_stroke(0.05)
	return tool.commit()


func _paint() -> void:
	var biome := arg(2, "meadow")
	await begin(biome, arg(3, "road"))
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	build_on(lots()[0], cottage())
	CommandStack.clear()
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	eye = Vector3(0, 25, -30)
	await look(Vector3(0, 0, -30), 60.0)
	await settle()
	clean("untouched %s" % biome)
	var states := [[_land(), growth()]]
	var row := 0
	for mode: String in ["Woodland", "Wildflowers", "Orchard", "Evergreens", "Lake", "River", "Raise", "Clearing", "Clearing"]:
		var a := Vector2(-60 + row * 14, -70)
		if mode == "Clearing":
			a.x = -60 + (row - 7) * 14
		var done := stroke(mode, a, a + Vector2(8, 60))
		await settle()
		check(done, "%s stroke" % mode)
		clean("after %s" % mode)
		if done:
			states.append([_land(), growth()])
		row += 1
	var watched := eye
	await see(Vector3(-20, 0, -40), "paint_%s" % biome)
	eye = watched
	var camera := main.get_node("%RTSCamera3D") as RTSCamera3D
	camera.set_view(Vector3(0, 0, -20), 20.0, 50.0, 150.0)
	await settle()
	await shot("paint_%s_high" % biome)
	for way in 2:
		for i in range(states.size() - 2, -1, -1):
			check(CommandStack.undo(), "undo to %d" % i)
			await settle()
			_same_land(states[i][0], "undo to %d: terrain and paint exact" % i)
			grown_same(states[i][1], growth(), "undo to %d: plants" % i)
		for i in range(1, states.size()):
			check(CommandStack.redo(), "redo to %d" % i)
			await settle()
			_same_land(states[i][0], "redo to %d: terrain and paint exact" % i)
			grown_same(states[i][1], growth(), "redo to %d: plants" % i)
		if way == 0 and SaveService.save_slot(&"gate-paint") == OK:
			check(SaveService.load_slot(&"gate-paint") == OK, "saved and loaded")
			await frames(30)
			parts()
			await settle()
			_same_land(states[-1][0], "the loaded ground is the saved one")
			grown_same(states[-1][1], growth(), "loaded: plants")
			break


# --- the builder, by pointer ----------------------------------------------------------


func _builder() -> void:
	await begin("meadow")
	await add_community(Rect2(-150, 20, 300, 160), Vector2(32, 40))
	CommandStack.clear()
	var lot := big_lots()[0]
	var request := estate(lot)
	accept(request)
	CommandStack.commit(BuildingProperty.command(request))
	var house := lane.registry.get_instance(parcels.get_buildings_for(lot.id)[0])
	eye = house.transform.origin + Vector3(0, 20, 0)
	await look(house.transform.origin)
	await settle()
	var s0 := state()
	var g0 := growth()
	for round: String in ["cancel", "apply"]:
		var builder := lane.open_builder(house)
		await settle()
		grown_same(g0, growth(), "%s: opening the builder changes no plant" % round)
		builder.session.select_mass(1)
		builder.yaw += 0.4
		builder.distance = 34.0
		builder._aim()
		await frames(5)
		var from := handle_at(builder, 1)
		var out := handle_at(builder, 3).direction_to(from)
		move_to(from)
		await frames(2)
		button(from, MOUSE_BUTTON_LEFT, true)
		for i in 15:
			move_to(from + out * i * 5.0, MOUSE_BUTTON_MASK_LEFT, out * 5.0)
			await frames(1)
		await settle()
		check(builder._preview != null, "%s: a wall is held" % round)
		check(growth()["cover"] != g0["cover"], "%s: plants make way" % round)
		if round == "cancel":
			await key(KEY_ESCAPE)
			button(from + out * 70.0, MOUSE_BUTTON_LEFT, false)
			await settle()
			grown_same(g0, growth(), "Esc during the drag: plants")
			builder.close()
			await settle()
			same(s0, "closed without Apply: city")
			grown_same(g0, growth(), "closed without Apply: plants")
			continue
		button(from + out * 70.0, MOUSE_BUTTON_LEFT, false)
		await frames(5)
		var here := (builder._content.global_transform * Vector3.ZERO).snapped(Vector3.ONE * 0.001)
		print("INFO widths ", BlockMass.area(builder.session.plan.masses[0]), " content at ", here)
		lane._on_builder_build(builder.session)
		if builder.is_open():
			lane._on_builder_build(builder.session)
		check(not builder.is_open(), "applied")
		await settle()
		var s1 := state()
		var g1 := growth()
		var pose := house.transform
		clean("pointer extension")
		for i in 3:
			CommandStack.undo()
			await settle()
			same(s0, "pointer extension: undo %d" % (i + 1))
			grown_same(g0, growth(), "pointer extension: undo %d, plants" % (i + 1))
			CommandStack.redo()
			await settle()
			same(s1, "pointer extension: redo %d" % (i + 1))
			grown_same(g1, growth(), "pointer extension: redo %d, plants" % (i + 1))
			var now := lane.registry.get_instance(house.id).transform
			check(now == pose, "redo %d stands at %s" % [i + 1, now.origin])


## The terrain as its two triangles per square, which is what the eye sees.
func _drawn_ground(p: Vector2) -> float:
	var step := TerrainService.get_canvas().get_quad_spacing()
	var low := (p / step).floor() * step
	var f := (p - low) / step
	var a := TerrainService.get_height_at(low.x, low.y)
	var b := TerrainService.get_height_at(low.x, low.y + step)
	var c := TerrainService.get_height_at(low.x + step, low.y + step)
	var d := TerrainService.get_height_at(low.x + step, low.y)
	return a + (c - b if f.y >= f.x else d - a) * f.x + (b - a if f.y >= f.x else c - d) * f.y


func _land() -> Dictionary:
	var land := TerrainService.get_canvas().save_state().duplicate(true)
	land.erase("revision") # a stamp that only ever goes up
	return land


func _same_land(was: Dictionary, what: String) -> void:
	var now := _land()
	var words := PackedStringArray()
	for key: Variant in was:
		if var_to_str(was[key]) == var_to_str(now.get(key)):
			continue
		var word := "%s (%s)" % [key, type_string(typeof(was[key]))]
		if was[key] is PackedByteArray and now[key] is PackedByteArray and was[key].size() == now[key].size():
			var n := 0
			for i in was[key].size():
				n += 1 if was[key][i] != now[key][i] else 0
			word += " %d of %d bytes" % [n, was[key].size()]
		else:
			word += " %s -> %s" % [var_to_str(was[key]).left(60), var_to_str(now.get(key)).left(60)]
		words.append(word)
	check(words.is_empty(), "%s %s" % [what, ", ".join(words)])
