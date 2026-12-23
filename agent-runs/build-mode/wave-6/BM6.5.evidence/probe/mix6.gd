extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/ground.gd"
## Wave 6: BM5.5's mix.gd with every path edit wrapped in LinkedEdit, as the game does. mix.gd <seed> [steps] : paths, streets, properties, terrain, undo and redo in a
## random order. After every step the world is compared with the one remembered for that
## place in the history, and what was rebuilt in part with a full build.

var network: RoadNetwork
var root: RoadRoot
var dice := RandomNumberGenerator.new()
var history: Array[Dictionary] = []
var trail: Array[String] = []
var faults := 0


func run() -> void:
	dice.seed = int(arg(1, "1"))
	await begin("meadow")
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(900_000_000_0)
	await add_community(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	_slope(0.04)
	await frames(60)
	network = RoadService.get_network()
	root = main.find_children("*", "RoadRoot", true, false)[0]
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: _last_notice = str(n.get("text", "")))
	CommandStack.clear()
	await calm()
	history = [world()]
	await audit("start")
	var steps := int(arg(2, "60"))
	var done := {}
	for i in steps:
		var kind := await step()
		done[kind] = int(done.get(kind, 0)) + 1
		if i % 4 == 3:
			await audit("step %d %s" % [i, trail.slice(-4)])
	print("INFO did ", done)
	# The whole way back, and forward again.
	while CommandStack.get_undo_count() > 0:
		if not CommandStack.undo():
			check(false, "undo refused at %d: %s" % [CommandStack.get_undo_count(), _last_notice])
			break
		await match_history("back")
	await audit("all undone")
	while CommandStack.get_redo_count() > 0:
		if not CommandStack.redo():
			check(false, "redo refused at %d: %s" % [CommandStack.get_undo_count(), _last_notice])
			break
		await match_history("forward")
	await audit("all redone")
	# A save in the middle of it all.
	var before := world()
	check(SaveService.save_slot(&"gate-mix") == OK and SaveService.load_slot(&"gate-mix") == OK, "saved and loaded")
	await frames(60)
	parts()
	network = RoadService.get_network()
	root = main.find_children("*", "RoadRoot", true, false)[0]
	await calm()
	compare(before, world(), "after the reload")
	await audit("reloaded")
	print("RESULT mix seed %s: %d faults" % [arg(1, "1"), faults])

var _last_notice := ""


func fault(what: String) -> void:
	faults += 1
	check(false, what)


func calm() -> void:
	await frames(4)
	for i in 900:
		if not root._paths.is_busy() and not TerrainService.get_canvas().has_dirty_chunks() and not root._rebuild_queued and not root._curb_rebuild_queued:
			break
		await frames(1)
	await frames(2)


func world() -> Dictionary:
	var out := state()
	var walk := PackedFloat32Array()
	for z in range(-100, 180, 4):
		for x in range(-110, 111, 4):
			walk.append(snappedf(TerrainService.get_surface_height_at(x + 0.3, z + 0.7), 0.0005))
			walk.append(snappedf(TerrainService.get_drawn_height_at(x + 0.3, z + 0.7), 0.0005))
	out["walk"] = walk
	out["graph"] = network.capture_state().duplicate(true)
	out["curbs"] = _canon(RoadService.capture_curb_state())
	if OS.has_environment("LOTS"):
		var rows := {}
		for lot in parcels.get_parcels():
			rows[lot.id] = [lot.get_building_ids(), lot.get_protected_building_ids(), lot.is_locked()]
		out["_lots"] = rows
	return out


func compare(want: Dictionary, got: Dictionary, what: String) -> void:
	var words := PackedStringArray()
	for k: String in want:
		if k == "walk":
			var worst := 0.0
			var off := 0
			var place := 0
			for i in want[k].size():
				var d := absf(want[k][i] - got[k][i])
				if d > 0.0011:
					off += 1
				if d > worst:
					worst = d
					place = i
			if off > 0:
				words.append("walk: %d places, worst %.4f at %s" % [off, worst, Vector2(-110 + (place / 2 % 56) * 4 + 0.3, -100 + (place / 2 / 56) * 4 + 0.7)])
		elif k == "graph":
			if _canon(want[k]) != _canon(got[k]):
				words.append("graph")
		elif k == "_lots":
			for id in want[k]:
				if faults < 2 and got[k].get(id) != want[k][id]:
					print("INFO lot ", id, " want ", want[k][id], " got ", got[k].get(id))
		elif want[k] != got[k]:
			words.append("%s %s" % [k, "" if k != "funds" else "%d -> %d" % [want[k], got[k]]])
	if not words.is_empty():
		fault("%s: %s" % [what, "; ".join(words)])


func match_history(what: String) -> void:
	await calm()
	homes("%s to %d" % [what, CommandStack.get_undo_count()])
	compare(history[CommandStack.get_undo_count()], world(), "%s to %d %s" % [what, CommandStack.get_undo_count(), trail.slice(-3)])


func spot() -> Vector2:
	return Vector2(dice.randf_range(-85, 85), dice.randf_range(-70, 160))


func step() -> String:
	var kind: String = ["path", "path", "path", "path", "path", "path", "cross", "cross", "cross", "replace", "erase", "edit", "edit", "road", "unroad", "house", "raze", "land", "undo", "redo", "poor", "move", "move", "house", "replace"][dice.randi() % 25]
	var command: EditorCommand = null
	var price := -1
	var surfaced := network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile != null and s.profile.is_surfaced())
	match kind:
		"path", "cross", "poor":
			var a := spot()
			var way := Vector2.from_angle(dice.randf() * TAU)
			if kind == "cross" and not surfaced.is_empty():
				var other: RoadSegment = surfaced[dice.randi() % surfaced.size()]
				var m := other.sample_point(other.get_length() * dice.randf())
				way = Vector2(-way.y, way.x)
				a = Vector2(m.x, m.z) - way * dice.randf_range(3, 12)
			var grips := PackedVector2Array([a])
			for i in dice.randi_range(1, 4):
				way = way.rotated(dice.randf_range(-0.9, 0.9))
				grips.append(grips[-1] + way * dice.randf_range(3, 14))
			var widths := PackedFloat32Array()
			for g in grips:
				widths.append(dice.randf_range(0.6, 4.0))
			var surface := PathSurfaces.IDS[dice.randi() % 7]
			var edges: Array = PathSurfaces.row(surface)["edges"]
			var plan := PathPlan.stroke(network, {"grips": grips, "widths": widths, "curved": dice.randf() < 0.7, "surface": surface, "edge": edges[dice.randi() % edges.size()]})
			if not plan["ok"]:
				return "path refused: " + str(plan["reason"]).left(40)
			command = LinkedEdit.wrap(RoadCommand.new(network, plan))
			price = -command.cost_cents
			if kind == "poor":
				var was := world()
				var ids := Ids.snapshot()
				EconomyManager.balance_cents = price - 1
				if CommandStack.commit(command):
					fault("built with one cent too little")
				EconomyManager.balance_cents = was["funds"]
				if ids != Ids.snapshot():
					fault("a refusal used ids up")
				compare(was, world(), "refused for money")
				return kind
		"replace":
			if surfaced.is_empty():
				return "none"
			if OS.has_environment("SAFE"): # without the known fault: a boardwalk or stronger surface replaced by a weaker one
				return "replace left out"
			var other: RoadSegment = surfaced[dice.randi() % surfaced.size()]
			var plan := PathPlan.replace(network, other.path_id, PathSurfaces.IDS[dice.randi() % 7], &"")
			if not plan["ok"]:
				return "replace refused"
			command = LinkedEdit.wrap(RoadCommand.new(network, plan))
			price = -command.cost_cents
		"edit":
			if surfaced.is_empty():
				return "none"
			var other: RoadSegment = surfaced[dice.randi() % surfaced.size()]
			var grips := PackedVector2Array()
			var widths := PackedFloat32Array()
			for index in PathShape.handles_of(other):
				var p := other.control_points[index]
				grips.append(Vector2(p.x, p.z) + Vector2(dice.randf_range(-3, 3), dice.randf_range(-3, 3)))
				widths.append(dice.randf_range(0.6, 5.0))
			var plan := PathPlan.stroke(network, {"grips": grips, "widths": widths, "curved": other.is_curve, "surface": other.profile.surface, "edge": other.profile.edge, "piece": other.id})
			if not plan["ok"]:
				return "edit refused"
			command = LinkedEdit.wrap(RoadCommand.new(network, plan))
			price = -command.cost_cents
		"erase":
			if surfaced.is_empty():
				return "none"
			command = LinkedEdit.wrap(RemoveRoadCommand.new(network, surfaced[dice.randi() % surfaced.size()].id))
			price = -command.cost_cents
		"road":
			var a := spot()
			var b := a + Vector2.from_angle(dice.randf() * TAU) * dice.randf_range(20, 70)
			var profile := RoadProfileLibrary.new(false).get_profile([&"street", &"alley", &"lane", &"walkway", &"avenue"][dice.randi() % 5])
			var plan := network.plan_placement(&"", ground(a.x, a.y), ground(b.x, b.y), profile, dice.randf() < 0.4, dice.randf_range(-8, 8))
			if not plan["ok"] or not RoadClearance.plan_problem(plan, network).is_empty():
				return "road refused"
			command = LinkedEdit.wrap(RoadCommand.new(network, plan))
			price = -command.cost_cents
		"unroad":
			var roads := network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile != null and not s.profile.is_surfaced())
			var victim: RoadSegment = roads[dice.randi() % roads.size()]
			if not RoadClearance.removal_problem(network, victim).is_empty():
				return "unroad refused"
			command = LinkedEdit.wrap(RemoveRoadCommand.new(network, victim.id))
			price = -command.cost_cents
		"house":
			var free := lots()
			if free.is_empty():
				return "none"
			var count := CommandStack.get_undo_count()
			var home := build_on(free[dice.randi() % free.size()], custom(dice.randi() % 40) if dice.randf() < 0.7 else suburban())
			if home == null:
				return "house refused"
			await note("house %s" % home.parcel_id, count)
			return kind
		"raze":
			var homes := lane.registry.get_all()
			if homes.is_empty():
				return "none"
			command = BuildingProperty.demolish(lane.registry, homes[dice.randi() % homes.size()])
		"move":
			var homes := lane.registry.get_all()
			var free := lots()
			if homes.is_empty() or free.is_empty():
				return "none"
			var home: BuildingInstance = homes[dice.randi() % homes.size()]
			var target: ZoneParcel = free[dice.randi() % free.size()]
			var c := target.get_centroid()
			var move := {"kind": &"relocate", "building_id": home.id, "transform": Transform3D(home.transform.basis, ground(c.x, c.y)), "parcel_id": target.id, "from_parcel_id": home.parcel_id, "registry": lane.registry, "terrain": TerrainService}
			if not bool(accept(move)["can_apply"]):
				return "move refused"
			command = BuildingProperty.command(move)
		"land":
			var a := spot()
			var count := CommandStack.get_undo_count()
			if not stroke(["Raise", "Lower", "Smooth", "Flatten", "Lake"][dice.randi() % 5], a, a + Vector2(dice.randf_range(-20, 20), dice.randf_range(-20, 20))):
				return "land refused"
			await note("land at %s" % a.round(), count)
			return kind
		"undo", "redo":
			for i in dice.randi_range(1, 5):
				if (CommandStack.get_undo_count() if kind == "undo" else CommandStack.get_redo_count()) == 0:
					break
				if not (CommandStack.undo() if kind == "undo" else CommandStack.redo()):
					fault("%s refused: %s after %s" % [kind, _last_notice, trail.slice(-5)])
					break
				await match_history(kind)
			return kind
	var funds := EconomyManager.get_balance_cents()
	var count := CommandStack.get_undo_count()
	if not CommandStack.commit(command):
		var where := _last_notice
		if world()["funds"] != funds:
			fault("a refusal cost money")
		if command is RoadCommand:
			var p: Dictionary = command.plan
			print("INFO LATE %s path %s stops %s length %s revision %s/%s draft %s" % [kind, p.has("path"), p.get("stops", p.get("crossings")), p.get("length_m"), p.get("source_revision"), network.get_revision(), p.get("draft")])
			for stop: Dictionary in p.get("stops", []):
				if stop.has("host"):
					var h := network.get_segment(stop["host"])
					print("INFO    host ", stop["host"], " ", h.profile.profile_id, " length ", h.get_length(), " nodes ", h.control_points[0], h.control_points[-1], " again ", PathPlan.stroke(network, {"grips": p.get("grips", PackedVector2Array()), "widths": PackedFloat32Array(), "surface": &"brick"}).get("reason"))
		return "%s refused late (%s)" % [kind, where]
	if price >= 0 and funds - EconomyManager.get_balance_cents() != price:
		fault("%s charged %d, quoted %d" % [kind, funds - EconomyManager.get_balance_cents(), price])
	await note(kind, count)
	return kind


## LOTS=1: which lots know which building.
func homes(when: String) -> void:
	if OS.has_environment("LOTS"):
		print("INFO at %s: %s" % [when, ", ".join(lane.registry.get_all().map(func(b: BuildingInstance) -> String: return "%s in %s: %s" % [b.id, b.parcel_id, parcels.get_parcels_for_building(b.id).map(func(l: ZoneParcel) -> StringName: return l.id)]))])


func note(what: String, count: int) -> void:
	trail.append(what)
	await calm()
	homes("%d %s" % [count + 1, what])
	if OS.has_environment("TRACE"):
		print("INFO %d %s | paths %s" % [count, what, network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile != null and s.profile.is_path()).map(func(s: RoadSegment) -> String: return "%s:%s:%s" % [s.id, s.profile.surface, s.path_id])])
		await audit("trace %d %s" % [count, what])
	if CommandStack.get_undo_count() != count + 1:
		fault("%s: %d undo entries instead of one" % [what, CommandStack.get_undo_count() - count])
	history.resize(count + 1)
	history.append(world())


# --- in part against in full -----------------------------------------------------


## Every mesh below a node, as a count per print: corners to 0.1 mm, triangles exact.
func mesh_marks(under: Node) -> Dictionary:
	var out := {}
	for node in under.find_children("*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh
		if mesh == null or node.is_queued_for_deletion():
			continue
		for i in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(i)
			var sum := PackedInt32Array()
			for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				var p := ((node as MeshInstance3D).transform * v).snapped(Vector3.ONE * 0.002)
				sum.append_array([roundi(p.x * 500), roundi(p.y * 500), roundi(p.z * 500)])
			var box := (node as MeshInstance3D).transform * mesh.get_aabb()
			var key := [node.name.rstrip("0123456789@") if under is PathMeshes else "", i, sum.size(), hash(sum)]
			out[key] = [int(out.get(key, [0])[0]) + 1, box.get_center().snapped(Vector3.ONE)]
	for node in under.find_children("*", "MultiMeshInstance3D", true, false):
		var multi := (node as MultiMeshInstance3D).multimesh
		var key := [multi.mesh.get_aabb().size.snapped(Vector3.ONE * 0.01) if multi.mesh != null else Vector3.ZERO, "multi", multi.instance_count, hash([multi.buffer, (node as Node3D).transform])]
		out[key] = [int(out.get(key, [0])[0]) + 1, multi.get_aabb().get_center().snapped(Vector3.ONE)]
	return out


func same_prints(live: Dictionary, full: Dictionary, what: String) -> void:
	var extra := live.keys().filter(func(k: Array) -> bool: return not full.has(k) or full[k][0] != live[k][0])
	var missing := full.keys().filter(func(k: Array) -> bool: return not live.has(k) or full[k][0] != live[k][0])
	if not extra.is_empty() or not missing.is_empty():
		fault("%s: %d of %d meshes differ; only in part %s, only in full %s" % [what, maxi(extra.size(), missing.size()), full.size(),
			extra.slice(0, 2).map(func(k: Array) -> String: return "%s@%s" % [k.slice(0, 3), live[k][1]]), missing.slice(0, 2).map(func(k: Array) -> String: return "%s@%s" % [k.slice(0, 3), full[k][1]])])


func audit(when: String) -> void:
	await calm()
	# paths
	var fresh := PathRibbons.new()
	fresh.setup(network)
	var whole := GridManager.get_bounds().grow(200)
	var a := {}
	var b := {}
	for row in root.ribbons.get_ribbons(whole):
		a["%s %s" % [row["piece_id"], (row["points"][0] as Vector2).snapped(Vector2.ONE * 0.01)]] = row
	for row in fresh.get_ribbons(whole):
		b["%s %s" % [row["piece_id"], (row["points"][0] as Vector2).snapped(Vector2.ONE * 0.01)]] = row
	var wrong := []
	for k: String in b:
		if not a.has(k) or a[k]["print"] != b[k]["print"]:
			var most := 0.0
			if a.has(k) and a[k]["offsets"].size() == b[k]["offsets"].size():
				for i in b[k]["offsets"].size():
					most = maxf(most, absf(a[k]["offsets"][i] - b[k]["offsets"][i]))
				for i in mini(a[k]["level_y"].size(), b[k]["level_y"].size()):
					most = maxf(most, absf(a[k]["level_y"][i] - b[k]["level_y"][i]))
				if most < 0.0005 and a[k]["points"] == b[k]["points"] and a[k]["half_widths"] == b[k]["half_widths"]:
					continue
			wrong.append("%s %s %.4f" % [k, b[k]["surface"], most])
			if a.has(k) and wrong.size() < 4:
				var seg := network.get_segment(b[k]["piece_id"])
				print("INFO   points ", b[k]["points"].size(), " meets ", a[k]["meets"], b[k]["meets"], " nodes ", seg.start_node_id, network.get_road_node(seg.start_node_id).segment_ids, seg.end_node_id, network.get_road_node(seg.end_node_id).segment_ids)
				print("INFO   live ", a[k]["offsets"].slice(0, 6), " .. ", a[k]["offsets"].slice(-6), " full ", b[k]["offsets"].slice(0, 6), " .. ", b[k]["offsets"].slice(-6))
	for k: String in a:
		if not b.has(k):
			wrong.append("only live: %s %s" % [k, a[k]["surface"]])
	if not wrong.is_empty():
		fault("%s: ribbons: %d of %d differ from a full build %s" % [when, wrong.size(), b.size(), wrong.slice(0, 4)])
	var meshes := PathMeshes.new()
	add_child(meshes)
	meshes.setup(fresh)
	meshes.finish()
	same_prints(mesh_marks(root._paths), mesh_marks(meshes), "%s: path meshes" % when)
	meshes.free()
	fresh.close()
	# streets
	var live := mesh_marks(root.meshes)
	var cars := root._aprons.duplicate()
	root._rebuild()
	same_prints(live, mesh_marks(root.meshes), "%s: streets" % when)
	if cars != root._aprons:
		fault("%s: aprons differ" % when)
	# ground
	var canvas := TerrainService.get_canvas()
	var off := []
	for z in canvas.config.chunk_count:
		for x in canvas.config.chunk_count:
			var now := canvas.get_chunk_node(x, z).mesh
			var full := TerrainMeshBuilder.build_chunk(canvas, x, z)
			if now.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] != full.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				off.append(Vector2i(x, z))
	if not off.is_empty():
		fault("%s: ground chunks out of date: %s" % [when, off])
	# community tint
	var overlay: CommunityOverlay = main.find_children("*", "CommunityOverlay", true, false)[0]
	var other := CommunityOverlay.new()
	other.manager = overlay.manager
	add_child(other)
	other._process(0.0)
	var same := overlay._fills.size() == other._fills.size()
	if same:
		for i in overlay._fills.size():
			same = same and overlay._fills[i]["tiles"].size() == other._fills[i]["tiles"].size()
			for key: Vector2i in overlay._fills[i]["tiles"]:
				same = same and other._fills[i]["tiles"].has(key) and (overlay._fills[i]["tiles"][key]["mesh"] as ArrayMesh).surface_get_arrays(0) == (other._fills[i]["tiles"][key]["mesh"] as ArrayMesh).surface_get_arrays(0)
	if not same:
		fault("%s: community tint differs from a full cut" % when)
	other.free()
