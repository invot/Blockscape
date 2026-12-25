extends "res://agent-runs/build-mode/wave-3/BM3.5.evidence/probe/property.gd"
## A deck added over a standing garden path and fence, in the running game. deck.gd


func run() -> void:
	await start_sandbox(false)
	await add_community(Rect2(-150, 20, 300, 160), Vector2(32, 40))
	EconomyManager.set_balance_cents(900_000_037)
	var lot := big_lots()[0]
	var c := lot.get_centroid()
	var turn := turn_of(lot)
	var plan := BlockPlan.new()
	plan.massed = true
	var mass := BlockMass.make(Rect2(Vector2.ZERO, Vector2(8, 6)), 0, 2)
	mass["id"] = 1
	plan.masses.append(mass)
	plan.rebuild_cells()
	var session := BlockSession.new()
	session.plan = plan
	session.selected = 1
	var bare := session.site_blueprint()
	check(session.request_action(&"add_attachment", {"preset": &"deck_raised"}), "a deck is designed")
	var decked := session.site_blueprint()
	var request := {"kind": &"new", "blueprint": bare, "anchor": c, "rotation": 0.0, "snap": false, "parcel_id": lot.id, "registry": lane.registry, "terrain": TerrainService}
	accept(request)
	check(CommandStack.commit(BuildingProperty.command(request)), "a house: %s" % BuildingProperty.quote(request)["reason"])
	var home := lane.registry.get_instance(parcels.get_buildings_for(lot.id)[0])
	# Where the deck will lie.
	var with := PlatformWays.rows(decked, home.transform)
	var box := Rect2(with[0]["floors"][0]["outline"][0], Vector2.ZERO)
	for point: Vector2 in with[0]["floors"][0]["outline"]:
		box = box.expand(point)
	var m := box.get_center()
	var network: RoadNetwork = RoadService.get_network()
	var path := PathPlan.stroke(network, {"grips": PackedVector2Array([m - Vector2(9, 0.8), m + Vector2(9, -0.8)]), "surface": &"brick", "width": 1.4, "curved": false})
	check(path["ok"] and CommandStack.commit(RoadCommand.new(network, path)), "a path: %s" % path.get("reason", ""))
	var fences: FenceField = ServiceLocator.get_service(&"fences")
	check(CommandStack.commit(fences.build_fence(&"picket", 1.0, PackedVector2Array([m + Vector2(-9, 0.8), m + Vector2(9, 0.8)]))), "a fence")
	await _see(m, home, "before")
	var saved := [fences.save_state(), network.save_state()]
	var change := {"kind": &"revision", "building_id": home.id, "blueprint": decked, "registry": lane.registry, "terrain": TerrainService, "parcel_id": lot.id}
	accept(change)
	check(CommandStack.commit(BuildingProperty.command(change)), "the deck is built: %s" % BuildingProperty.quote(change)["reason"])
	await _see(m, home, "deck")
	var ribbons: PathRibbons = ServiceLocator.get_service(&"path_surfaces")
	check(ribbons.get_path_surface_at(m + Vector2(0.6, -0.8)).is_empty(), "no path under it")
	check([fences.save_state(), network.save_state()] == saved, "fence and path are kept as they were drawn")
	CommandStack.undo()
	await _see(m, home, "undone")
	check(not ribbons.get_path_surface_at(m + Vector2(0.6, -0.8)).is_empty(), "the path is back")


func _see(m: Vector2, home: BuildingInstance, tag: String) -> void:
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	camera.set_process(false)
	camera.set_physics_process(false)
	var out := (m - Vector2(home.transform.origin.x, home.transform.origin.z)).normalized()
	var at := ground(m.x, m.y)
	camera.global_position = at + Vector3(out.x * 9 + out.y * 6, 6.5, out.y * 9 - out.x * 6)
	camera.look_at(at)
	await frames(60)
	(main.get_node("%WorldViewport") as SubViewport).get_texture().get_image().save_jpg("%s/deck_%s.jpg" % [OS.get_environment("BM_OUT"), tag], 0.85)
