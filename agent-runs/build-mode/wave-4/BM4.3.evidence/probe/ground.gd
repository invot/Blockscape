extends "../../../wave-0/BM0.1.evidence/probe/common.gd"
## BM4.3 in the real window. look = one cottage on a lot before, during a wall drag, after
## cancel, after Apply and undo; stage = the free design; drag = timing of six floors.

var builder: BlockBuilder
var session: BlockSession


func run() -> void:
	match arg(1):
		"look": await _look_run()
		"stage": await _stage_run()
		"drag": await _drag_run()
		"wind": await _wind_run()
		"what": await _what_run()
		"garden": await _garden_run()
		"cost": await _cost_run()
		"studio": await _studio_run()


func cover() -> GroundCover:
	return ServiceLocator.get_service(&"ground_cover") as GroundCover


func settle(field: GroundCover) -> void:
	for i in 400:
		await frames(1)
		if field.is_settled() and i > 20:
			break
	await frames(40)


## Every plant within `reach` metres of a point, in a stable text.
func plants(field: GroundCover, about: Vector2, reach: float) -> String:
	var rows := PackedStringArray()
	var low := GroundCover.tile_of(about - Vector2.ONE * reach)
	var high := GroundCover.tile_of(about + Vector2.ONE * reach)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var tile := field.get_tile_plants(Vector2i(x, z))
			var kinds := tile.keys()
			kinds.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
			for kind: StringName in kinds:
				rows.append("%d %d %s %s" % [x, z, kind, (tile[kind] as PackedFloat32Array).to_byte_array().hex_encode().sha256_text()])
	return "\n".join(rows)


func explain(a: String, b: String) -> void:
	var was := a.split("\n")
	var now := b.split("\n")
	for row in was:
		if not row in now and now.size() > 1:
			print("INFO gone ", row.left(40))
	for row in now:
		if not row in was:
			print("INFO new ", row.left(40))
	print("INFO shapes ", cover()._shapes.keys().filter(func(k: StringName) -> bool: return not "road" in String(k)))


func aim(eye: Vector3, at: Vector3) -> void:
	builder.camera.look_at_from_position(eye, at, Vector3.UP)


func ground(p: Vector2) -> Vector3:
	return Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y)


## Low over the lawn, beside the foundation, at the entrance and from above.
func views(name: String) -> void:
	var at := builder._content.global_transform if builder.is_open() else _at
	var b := _bounds
	var c := b.get_center()
	var spot := func(x: float, y: float, z: float) -> Vector3: return at * Vector3(x, y, z)
	var cam := builder.camera if builder.is_open() else main.get_node("%RTSCamera3D") as Camera3D
	var rts := main.get_node("%RTSCamera3D") as Node
	rts.set_process(false)
	for row: Array in [["grass", spot.call(b.end.x + 5.0, 0.55, b.position.y - 6.5), spot.call(c.x, 1.2, c.y)],
			["wall", spot.call(b.end.x + 2.6, 0.9, b.end.y + 2.6), spot.call(b.end.x - 0.5, 0.1, c.y)],
			["door", spot.call(c.x + 2.0, 1.6, b.position.y - 5.0), spot.call(c.x, 0.4, b.position.y)],
			["above", spot.call(b.end.x + 13.0, 17.0, b.position.y - 17.0), spot.call(c.x, 0.0, c.y)]]:
		cam.look_at_from_position(row[1], row[2], Vector3.UP)
		await settle(cover())
		await shot("%s_%s" % [name, row[0]])


var _at := Transform3D.IDENTITY
var _bounds := Rect2()


func _cottage_lot() -> BuildingInstance:
	await start_sandbox()
	await add_community(Rect2(-100, 40, 200, 120), Vector2(26, 34))
	var plan := BlockPlan.new()
	var maker := BlockSession.new()
	maker.new_building()
	maker.plan.seed_value = 7
	maker.request_action(&"set_family", {"value": &"cottage", "scope": &"building"})
	maker.set_mass(1, {"w": 9.0, "d": 8.0, "floors": 2})
	plan = maker.plan
	var house: BuildingInstance = null
	for lot in lots():
		builder = lane.open_builder(null, lot.id)
		session = builder.session
		session.plan = plan.duplicate_plan()
		await frames(5)
		# Set back from the street, so the front garden, its path and the steps show.
		var at: Transform3D = session.site["transform"]
		at.origin += at.basis * Vector3(0, 0, 7)
		at.origin.y = TerrainService.get_height_at(at.origin.x, at.origin.z)
		session.site = {"transform": at, "pivot": session.site["pivot"]}
		var built := lane._commit_on_site(session, session.blueprint(), "Build") or lane._commit_on_site(session, session.blueprint(), "Build")
		builder.close()
		if built:
			house = lane.registry.get_all()[0]
			break
	check(house != null, "a cottage stands")
	if house == null:
		return null
	await frames(30)
	bare()
	return house


## Without the zone colours lying over the grass.
func bare() -> void:
	for node: Node in main.find_children("CommunityOverlay", "", true, false):
		(node as Node3D).visible = false
	for node: Node in main.find_children("*", "GeometryInstance3D", true, false):
		var paint := (node as GeometryInstance3D).material_override as ShaderMaterial
		if paint == null and node is MeshInstance3D and (node as MeshInstance3D).mesh != null and (node as MeshInstance3D).mesh.get_surface_count() > 0:
			paint = (node as MeshInstance3D).get_active_material(0) as ShaderMaterial
		if paint != null and paint.shader != null and "zone_fill" in paint.shader.resource_path:
			(node as Node3D).visible = false


func _look_run() -> void:
	var house := await _cottage_lot()
	if house == null:
		return
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z)
	builder = lane.open_builder(house)
	session = builder.session
	await frames(10)
	_at = builder._content.global_transform
	_bounds = session.plan.bounds()
	builder.close()
	await settle(cover())
	await views("1_before")
	var before := plants(cover(), middle, 30.0)
	var heights := TerrainService.get_revision()
	var digest: PackedByteArray = TerrainService.get_canvas().get_height_bytes()

	builder = lane.open_builder(house)
	session = builder.session
	await frames(10)
	builder.yaw += 0.5
	builder.distance = 34.0
	builder._aim()
	session.select_mass(1)
	await settle(cover())
	check(plants(cover(), middle, 30.0) == before, "opening the builder changes no plant")
	var from := handle_at(builder, 1)
	var out := builder.camera.unproject_position(builder._world(Vector3(_bounds.end.x + 3.0, 1.0, _bounds.get_center().y))) / builder._stretch() + builder.global_position
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	for i in range(1, 16):
		move_to(from.lerp(out, i / 15.0), MOUSE_BUTTON_MASK_LEFT, (out - from) / 15.0)
		await frames(1)
	await settle(cover())
	check(builder._preview != null, "a wall is being dragged: %s" % builder._aim_box)
	await shot("2_drag_handles")
	check(plants(cover(), middle, 30.0) != before, "the plants under it are gone")
	await views("2_drag")
	await key(KEY_ESCAPE)
	button(out, MOUSE_BUTTON_LEFT, false)
	await settle(cover())
	check(builder._preview == null and builder.is_open(), "cancelled")
	await views("3_cancel")
	check(plants(cover(), middle, 30.0) == before, "after cancel every plant is back")
	check(TerrainService.get_revision() == heights and TerrainService.get_canvas().get_height_bytes() == digest, "the terrain was not touched")

	var area := BlockMass.area(session.plan.masses[0])
	session.set_mass(1, {"w": area.size.x + 3.0})
	await frames(5)
	lane._on_builder_build(session)
	if builder.is_open():
		lane._on_builder_build(session)
	check(not builder.is_open(), "applied")
	bare()
	await settle(cover())
	await views("4_apply")
	var after := plants(cover(), middle, 30.0)
	check(after != before, "the extension keeps its ground clear")
	CommandStack.undo()
	await settle(cover())
	cover().flush()
	var undone := plants(cover(), middle, 30.0)
	check(undone == before, "after undo every plant is back")
	explain(before, undone)
	print("INFO heights the same after undo: ", TerrainService.get_canvas().get_height_bytes() == digest)
	await views("5_undo")
	CommandStack.redo()
	await settle(cover())
	var redone := plants(cover(), middle, 30.0)
	check(redone == after, "redo is exact")
	explain(after, redone)


func _stage_run() -> void:
	await start_sandbox()
	builder = lane.open_builder()
	session = builder.session
	session.request_action(&"set_family", {"value": StringName(arg(2, "craftsman")), "scope": &"building"})
	session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 11.0, "d": 9.0, "floors": 2})
	await frames(20)
	check(not builder.is_in_district(), "the free stage")
	var lawn: GroundCover = builder._living.cover()
	await settle(lawn)
	await shot("s1_default")
	for row: Array in [["s2_grass", Vector3(13, 0.5, -9), Vector3(5, 1.2, 0)], ["s3_door", Vector3(8, 1.6, -7), Vector3(5, 0.3, 0)],
			["s4_far", Vector3(60, 45, -70), Vector3(5, 0, 5)]]:
		aim(row[1], row[2])
		await settle(lawn)
		await shot(row[0])
	print("INFO stage ", lawn.get_stats())
	builder.close()


func _drag_run() -> void:
	await start_sandbox()
	await add_community(Rect2(-100, 40, 200, 120), Vector2(30, 36))
	quiet_window()
	for row: Array in [[&"cottage", 2], [&"cottage", 6], [&"victorian", 6], [&"urban", 6]]:
		for place in ["lot", "stage"]:
			builder = lane.open_builder(null, lots()[2].id if place == "lot" else &"")
			session = builder.session
			session.new_building()
			session.request_action(&"set_family", {"value": row[0], "scope": &"building"})
			session.set_mass(1, {"w": 10.0, "d": 9.0, "floors": row[1]})
			session.select_mass(1)
			await frames(40)
			var field: GroundCover = builder._living.cover()
			var was := field.rebuilt
			await time_drag("%s %d floors, %s" % [row[0], row[1], place], builder, 60)
			print("INFO tiles redone ", field.rebuilt - was)
			builder.close()
			await frames(5)


## The clock stands still; pictures 0.8 s apart, then the district from afar.
func _wind_run() -> void:
	var house := await _cottage_lot()
	if house == null:
		return
	builder = lane.open_builder(house)
	await frames(5)
	_at = builder._content.global_transform
	_bounds = builder.session.plan.bounds()
	builder.close()
	GameClock.set_speed(0)
	(main.get_node("%RTSCamera3D") as Node).set_process(false)
	for node: Node in main.find_children("*", "CanvasLayer", true, false):
		(node as CanvasLayer).visible = false
	var cam := main.get_node("%RTSCamera3D") as Camera3D
	cam.look_at_from_position(_at * Vector3(_bounds.end.x + 5.0, 0.7, _bounds.position.y - 6.5), _at * Vector3(4, 1.6, 0), Vector3.UP)
	await settle(cover())
	for i in 6:
		await shot("w%d" % i)
		await get_tree().create_timer(0.8).timeout
	for row: Array in [["w_near", 45.0], ["w_district", 130.0], ["w_far", 260.0]]:
		cam.look_at_from_position(_at * Vector3(row[1] * 0.5, row[1] * 0.6, -row[1] * 0.7), _at.origin, Vector3.UP)
		await settle(cover())
		await shot(row[0])
	print("INFO district ", cover().get_stats())


## What lies over the lawn of one lot, and what the garden trees are made of.
func _what_run() -> void:
	var house := await _cottage_lot()
	var at := house.transform.origin
	for node: Node in main.find_children("*", "GeometryInstance3D", true, false):
		var one := node as GeometryInstance3D
		if not one.is_visible_in_tree():
			continue
		var box := one.global_transform * one.get_aabb()
		if box.size.y < 1.0 and Rect2(box.position.x, box.position.z, box.size.x, box.size.z).has_point(Vector2(at.x, at.z)):
			var paint: Material = one.material_override
			if paint == null and one is MeshInstance3D:
				paint = (one as MeshInstance3D).get_active_material(0)
			print("INFO over ", one.get_path(), " ", box, " ", (paint as ShaderMaterial).shader.resource_path if paint is ShaderMaterial else str(paint))
	for node: Node in main.find_children("*", "MultiMeshInstance3D", true, false):
		var many := node as MultiMeshInstance3D
		if "ardens" in str(many.get_path()) and many.multimesh != null and many.multimesh.mesh != null:
			var kinds := PackedStringArray()
			for i in many.multimesh.mesh.get_surface_count():
				var m := many.material_override if many.material_override != null else many.multimesh.mesh.surface_get_material(i)
				kinds.append((m as ShaderMaterial).shader.resource_path if m is ShaderMaterial else str(m))
			print("INFO garden ", many.name, " ", kinds)


## Garden plants standing inside `area` (plan metres of the open building), hidden ones left out.
func _planted(at: Transform3D, area: Rect2) -> int:
	var count := 0
	for node: Node in main.find_children("*", "MultiMeshInstance3D", true, false):
		var many := node as MultiMeshInstance3D
		if not "ardens" in str(many.get_path()) or many.multimesh == null or not many.is_visible_in_tree():
			continue
		var shown := many.multimesh.visible_instance_count
		for i in many.multimesh.instance_count if shown < 0 else shown:
			var one := many.global_transform * many.multimesh.get_instance_transform(i)
			var p := at.affine_inverse() * one.origin
			if one.basis.get_scale().length() > 0.01 and area.has_point(Vector2(p.x, p.z)):
				count += 1
	return count


## A draft grown over the garden: its plants make way, and come back on cancel.
func _garden_run() -> void:
	var house := await _cottage_lot()
	builder = lane.open_builder(house)
	session = builder.session
	await frames(20)
	var old := BlockMass.area(session.plan.masses[0])
	var grown := Rect2(old.position - Vector2(0, 6), old.size + Vector2(0, 6))
	var at := builder._content.global_transform
	var before := _planted(at, grown)
	var all := _planted(at, Rect2(-100, -100, 200, 200))
	session.set_mass(1, {"z": grown.position.y, "d": grown.size.y})
	await settle(cover())
	var at_now := builder._content.global_transform
	var left := _planted(at_now, BlockMass.area(session.plan.masses[0]).grow(-0.1))
	print("INFO garden plants under the extension before %d, now %d" % [before, left])
	check(before > 0 and left == 0, "garden plants make way")
	builder.distance = 26.0
	builder._aim()
	await frames(5)
	await shot("g_grown")
	session.undo()
	await settle(cover())
	builder.close()
	await settle(cover())
	check(_planted(at, grown) == before and _planted(at, Rect2(-100, -100, 200, 200)) == all, "and come back")


## The older studio stands on the same lawn.
func _studio_run() -> void:
	await start_sandbox()
	var maker := BlockSession.new()
	maker.new_building()
	maker.request_action(&"set_family", {"value": &"craftsman", "scope": &"building"})
	maker.set_mass(1, {"w": 11.0, "d": 9.0, "floors": 2})
	var studio := lane.open_studio(maker.blueprint())
	var lawn: GroundCover = studio.get("_living").cover()
	await settle(lawn)
	await shot("t_open")
	var cam := studio.get("studio_camera") as Camera3D
	cam.set_process(false)
	cam.look_at_from_position(Vector3(9, 1.0, -10), Vector3(0, 1.2, 0), Vector3.UP)
	await settle(lawn)
	await shot("t_low")
	print("INFO studio ", lawn.get_stats(), " walls clear ", lawn.is_cleared(Vector2.ZERO, 0.1))
	studio.call("close")
	check(not lawn.visible, "closed, the lawn rests")


## Frame time on the free stage while the camera orbits, with and without the plants.
func _cost_run() -> void:
	await start_sandbox()
	builder = lane.open_builder()
	session = builder.session
	session.request_action(&"set_family", {"value": &"cottage", "scope": &"building"})
	session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 10.0, "d": 9.0, "floors": 2})
	await frames(20)
	var lawn: GroundCover = builder._living.cover()
	await settle(lawn)
	quiet_window()
	for row: Array in [["builder distance", 16.0, 12.0], ["grass height", 11.0, 0.6]]:
		var orbit := func(t: float) -> void:
			aim(Vector3(5.0 + cos(t * 2.0) * row[1], row[2], 4.5 + sin(t * 2.0) * row[1]), Vector3(5, 1.2, 4.5))
		for on in [true, false, true, false]:
			lawn.visible = on
			await time_path("%s, plants %s" % [row[0], "on" if on else "off"], orbit, 200)
	builder.close()
