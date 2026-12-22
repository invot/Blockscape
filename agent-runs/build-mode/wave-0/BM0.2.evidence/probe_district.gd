extends RefCounted
## Read-only for user data: an in-memory district, nothing saved under user://.

const FIX := "res://tests/fixtures/building_creator/"


func run(root: Node) -> void:
	CommandStack.clear()
	GridManager.reset()
	EconomyManager.reset()
	EconomyManager.set_balance_cents(50_000_000)
	var host := Node3D.new()
	root.add_child(host)
	var lane := BuildingRoot.new()
	host.add_child(lane)
	for name in ["legacy_shell_v1", "linked_tower_v2"]:
		_apply_untouched(lane, name)
	_second_building(lane)
	_curves()


func _desc(i: BuildingInstance) -> String:
	var b := i.blueprint
	var openings := 0
	for f in b.floors:
		for w in f.walls:
			openings += w.openings.size()
	return "rev=%d authoring=%s blocks=%s style=%s props=%d openings=%d cents=%d pos=%s" % [
		i.revision, b.has_authoring(), not b.blocks.is_empty(), b.style_id, b.props.size(), openings, b.calculate_base_cost(), i.transform.origin]


func _apply_untouched(lane: BuildingRoot, name: String) -> void:
	print("== live district: open ", name, " in Block Builder, press Apply without editing")
	var inst := BuildingInstance.new()
	inst.id = StringName("bld_" + name)
	inst.blueprint = ResourceLoader.load(FIX + name + ".tres", "", ResourceLoader.CACHE_MODE_IGNORE) as BuildingBlueprint
	inst.blueprint_id = inst.blueprint.id
	inst.transform = Transform3D(Basis.IDENTITY, Vector3(12.0 if name.begins_with("legacy") else 60.0, 0.0, 8.0))
	print("  add ", lane.registry.add(inst))
	print("  before ", _desc(inst))
	var s := BlockSession.new()
	s.load_blueprint(inst.blueprint, true)
	s.mode = &"edit"
	s.instance_id = inst.id
	s.dirty = false
	var funds := EconomyManager.get_balance_cents()
	var messages: Array = []
	s.message_posted.connect(func(t: String) -> void: messages.append(t))
	var ok: bool = lane.call("_commit_on_site", s, s.blueprint(), "Apply")
	if not ok:
		ok = lane.call("_commit_on_site", s, s.blueprint(), "Apply")
	print("  apply ok=", ok, " charged=", funds - EconomyManager.get_balance_cents(), " messages=", messages)
	print("  after  ", _desc(lane.registry.get_instance(inst.id)))
	var state := lane.registry.save_state()
	var row: Dictionary = {}
	for r in state["instances"]:
		if r["id"] == String(inst.id):
			row = r
	var back := BuildingInstance.from_dict(row)
	print("  save->load ", _desc(back))
	print("  undo ", CommandStack.undo(), " ", _desc(lane.registry.get_instance(inst.id)))


func _second_building(lane: BuildingRoot) -> void:
	print("== second building on one lot, communities enforced")
	var lots := ParcelManager.new()
	lane.add_child(lots)
	var lot := ZoneParcel.new()
	lot.id = &"lot_bm02"
	lot.assign_polygon(ZoneGeom.rect_polygon(Rect2(100, 100, 30, 30)))
	lots.insert_parcel_at(0, lot)
	lots.add_community(ZoneGeom.rect_polygon(Rect2(80, 80, 80, 80)), "bm02")
	lots.enforce_communities = true
	var a := _box(&"bld_primary", Vector3(108, 0, 108))
	var b := _box(&"bld_shed", Vector3(122, 0, 122))
	a.parcel_id = lot.id
	b.parcel_id = lot.id
	var ok := lane.registry.accepts_instance(a, lot.id)
	print("  accepts_site=", lots.accepts_site(lot), " primary=", ok)
	if ok:
		lane.registry.add(a)
		lot.assign_building(a.id)
		print("  detached second building accepted=", lane.registry.accepts_instance(b, lot.id))


func _box(id: StringName, at: Vector3) -> BuildingInstance:
	var plan := BlockPlan.new()
	plan.fill(0, 0, 1, 1, 0, 0)
	var i := BuildingInstance.new()
	i.id = id
	i.blueprint = plan.compile(StringName("bp_" + String(id)))
	i.blueprint_id = i.blueprint.id
	i.transform = Transform3D(Basis.IDENTITY, at)
	return i


func _curves() -> void:
	print("== diagonal and arc walls imported as blocks")
	var bp := BuildingBlueprint.new()
	bp.id = &"bp_bm02_curve"
	var fl := FloorData.new()
	var pts := [Vector2(0, 0), Vector2(8, 0), Vector2(8, 6), Vector2(4, 10), Vector2(0, 6)]
	for i in pts.size():
		fl.add_wall(pts[i], pts[(i + 1) % pts.size()], &"brick", 0.2)
	fl.walls[0].kind = WallSegment.Kind.ARC
	fl.walls[0].arc_bulge = -0.2
	fl.rebuild_slab()
	bp.floors.append(fl)
	var plan := BlockPlan.from_blueprint(bp)
	if plan == null:
		print("  refused")
		return
	plan.to_masses()
	var out := plan.compile(bp.id)
	print("  walls ", fl.walls.size(), " -> ", out.floors[0].walls.size(), " area %.2f -> %.2f" % [bp.footprint_area(), out.footprint_area()], " parts=", plan.masses.size(), " cents ", bp.calculate_base_cost(), " -> ", out.calculate_base_cost())
