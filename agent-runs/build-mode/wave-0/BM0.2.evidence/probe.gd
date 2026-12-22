extends RefCounted
## Read-only losses probe: nothing is written under user://.

const FIX := "res://tests/fixtures/building_creator/"


func run(_root: Node) -> void:
	_cottage()
	_tower()
	_grid_drift()
	_tools_drop()
	_imports()
	_stock()
	_studio_on_blocks()


func _sum(bp: BuildingBlueprint) -> Dictionary:
	if bp == null:
		return {"null": true}
	var walls := 0
	var openings := 0
	var mats := {}
	for f in bp.floors:
		for w in f.walls:
			walls += 1
			openings += w.openings.size()
			mats[String(w.material_id)] = true
	return {"id": String(bp.id), "storeys": bp.storeys(), "walls": walls, "openings": openings,
		"mats": mats.keys(), "roof": bp.roof_type, "facade": String(bp.facade_material_id),
		"style_id": String(bp.style_id), "props": bp.props.size(), "authoring": bp.has_authoring(),
		"blocks": not bp.blocks.is_empty(), "cents": bp.calculate_base_cost()}


func _faces(plan: BlockPlan) -> Array:
	var out: Array = []
	for k: Vector4i in plan.faces:
		var r := plan.rect_of(k.x, k.z)
		var mid: Vector2 = r.get_center() + Vector2(BlockPlan.DIRS[k.w]) * r.size * 0.5
		out.append("dir%d L%d at(%.2f,%.2f)=%s" % [k.w, k.y, mid.x, mid.y, plan.faces[k]])
	out.sort()
	return out


func _mass_view(plan: BlockPlan) -> Array:
	var out: Array = []
	for m in plan.masses:
		out.append("id%d %s %.1f,%.1f %.1fx%.1f base%d fl%d %s/%s/%s pitch%d gables%d %s faces%s" % [
			m["id"], m["shape"], m["x"], m["z"], m["w"], m["d"], m["base"], m["floors"], m["style"],
			m["material"], m["windows"], int(m["pitch"]), m["gables"], m["spacing"], m["faces"]])
	return out


func _roundtrip(label: String, bp: BuildingBlueprint) -> void:
	var d := BuildingBlueprint.from_dict(bp.to_dict())
	var path := OS.get_environment("BM_TMP") + "/" + label + ".tres"
	var err := ResourceSaver.save(bp, path)
	var r := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as BuildingBlueprint
	print("  roundtrip dict_blocks_equal=", d != null and d.blocks == bp.blocks,
		" tres_err=", err, " tres_blocks_equal=", r != null and r.blocks == bp.blocks,
		" tres_cost_equal=", r != null and r.calculate_base_cost() == bp.calculate_base_cost())


func _fresh() -> BlockSession:
	var s := BlockSession.new()
	s.new_building()
	s.plan.seed_value = 7
	return s


func _front_cell(s: BlockSession, level: int, bay: int) -> Vector3i:
	var span := s.plan.mass_cells(s.plan.masses[0])
	return Vector3i(span[0] + bay, level, span[2])


func _cottage() -> void:
	print("== cottage (starter 6x6, seed 7)")
	var s := _fresh()
	s.cycle_face(_front_cell(s, 0, 0), 0)
	print("  before ", _sum(s.blueprint()))
	print("  faces  ", _faces(s.plan), " mass ", s.plan.masses[0]["faces"])
	s.set_mass(1, {"w": 10.0})
	print("  w6->10 ", _faces(s.plan), " openings ", _sum(s.blueprint()).openings)
	s.undo()
	print("  undo   ", _faces(s.plan), " selected=", s.selected)
	s.set_mass(1, {"w": 2.0})
	print("  w6->2  ", _faces(s.plan), " stored ", s.plan.masses[0]["faces"])
	_roundtrip("cottage", s.blueprint())


func _tower() -> void:
	print("== tower: 8x8 x6 storeys, one front window on L3 bay 2 set to next detail")
	var s := _fresh()
	s.set_mass(1, {"w": 7.5, "d": 7.5, "floors": 6})
	var cell := _front_cell(s, 3, 2)
	print("  edited cell ", cell, " ok=", s.cycle_face(cell, 0))
	print("  base ", _faces(s.plan))
	for step in [["width 7.5->12 (drag right wall)", {"w": 12.0}],
			["width grows left (x 0->-4.5, w 12)", {"x": -4.5, "w": 12.0}],
			["floors 6->3", {"floors": 3}], ["floors back 6", {"floors": 6}],
			["mass base 0->1", {"base": 1}]]:
		var t := s.trial_mass(1, step[1])
		if step[0].begins_with("mass base"):
			print("  ", step[0], ": ", "refused" if t == null else str(_faces(t)))
			continue
		s.commit_trial(t)
		print("  ", step[0], ": ", _faces(s.plan), " stored ", s.plan.masses[0]["faces"])
	_roundtrip("tower", s.blueprint())


func _grid_drift() -> void:
	print("== neighbour part inserts a grid line under an edited face")
	var s := _fresh()
	s.set_mass(1, {"w": 12.0, "d": 6.0})
	s.cycle_face(_front_cell(s, 0, 3), 0)
	print("  before ", _faces(s.plan), " xs=", s.plan.xs)
	s.add_mass(&"box", Rect2(1.0, 6.0, 3.0, 4.0))
	print("  after  ", _faces(s.plan), " xs=", s.plan.xs, " parts=", s.plan.masses.size())


func _tools_drop() -> void:
	print("== cell tool on a dressed plan, then Select (drop_masses -> to_masses)")
	var s := _fresh()
	s.set_mass(1, {"w": 8.0, "d": 8.0, "floors": 2})
	s.add_mass(&"tower", Rect2(8.0, 0.0, 5.0, 5.0))
	s.set_mass(1, {"material": "brick", "windows": "arch", "spacing": "alternate", "pitch": 55.0, "gables": 5, "style": "townhouse", "trim": "paint_red"})
	print("  before ", _mass_view(s.plan), " ", _sum(s.blueprint()))
	var door_before := s.plan.auto_door()
	s.request_action(&"set_tool", {"value": &"paint"})
	s.request_action(&"set_paint", {"value": &"paint_blue"})
	print("  paint one wall ", s.paint_at(_front_cell(s, 0, 0), 0))
	print("  dropped massed=", s.plan.massed, " parts=", s.plan.masses.size(), " ", _sum(s.blueprint()))
	var undo_depth := s._undo.size()
	s.request_action(&"set_tool", {"value": &"select"})
	print("  after Select: undo_entries_added=", s._undo.size() - undo_depth, " selected=", s.selected, " ", _mass_view(s.plan))
	print("  ", _sum(s.blueprint()), " door ", door_before, " -> ", s.plan.auto_door())


func _imports() -> void:
	print("== imported designs opened in the block builder, no edit")
	for name in ["legacy_shell_v1", "linked_tower_v2"]:
		var src := ResourceLoader.load(FIX + name + ".tres", "", ResourceLoader.CACHE_MODE_IGNORE) as BuildingBlueprint
		if src == null:
			print("  ", name, " did not load")
			continue
		_compare(name, src)
	print("== hand-built L with arc, thick wall, prop, authoring")
	var bp := BuildingBlueprint.new()
	bp.id = &"bp_bm02_import"
	bp.style_id = &"custom_style"
	var fl := FloorData.new()
	fl.ceiling_height = 4.0
	var pts := [Vector2(0, 0), Vector2(9, 0), Vector2(9, 4), Vector2(4, 4), Vector2(4, 9), Vector2(0, 9)]
	for i in pts.size():
		fl.add_wall(pts[i], pts[(i + 1) % pts.size()], &"timber", 0.4)
	fl.walls[0].openings.append({"t": 0.12, "kind": "window", "width": 0.6, "height": 0.6, "sill": 1.9})
	fl.walls[2].openings.append({"t": 0.5, "kind": "door", "width": 2.4, "height": 2.6, "sill": 0.0})
	fl.rebuild_slab()
	bp.floors.append(fl)
	bp.props.append({"prop_id": "awning", "xform": [1, 0, 0, 0, 1, 0, 0, 0, 1, 2, 3, 0]})
	_compare("hand_L", bp)


func _openings(bp: BuildingBlueprint) -> Array:
	var out: Array = []
	for i in bp.floors.size():
		for w in bp.floors[i].walls:
			for o in w.openings:
				var at := w.point_at(float(o.get("t", 0.5)))
				out.append("L%d (%.2f,%.2f) %s %.2fx%.2f sill%.2f" % [i, at.x, at.y, o.get("kind"), o.get("width"), o.get("height"), o.get("sill")])
	out.sort()
	return out


func _compare(label: String, src: BuildingBlueprint) -> void:
	var s := BlockSession.new()
	if not s.load_blueprint(src, true):
		print("  ", label, " refused by block builder: ", _sum(src))
		return
	var out := s.blueprint()
	print("  ", label, "\n    source ", _sum(src), "\n    block  ", _sum(out))
	print("    footprint_area ", "%.2f -> %.2f" % [src.footprint_area(), out.footprint_area()], " dirty=", s.dirty)
	if src.authoring.has("features"):
		print("    source authoring features ", (src.authoring["features"] as Dictionary).keys())
		for st in src.authoring.get("stories", []):
			print("      story ", st.get("story_id"), " features ", (st.get("features", {}) as Dictionary).keys(), " components ", (st.get("components", []) as Array).size())
	var a := _openings(src)
	var b := _openings(out)
	var kept := 0
	for line in a:
		if line in b:
			kept += 1
	print("    openings identical ", kept, "/", a.size())
	if label == "hand_L":
		print("    src ", a, "\n    out ", b)


func _stock() -> void:
	print("== every stock design: open in block builder (to_masses), compare with its plan")
	var total := 0
	var changed: Array = []
	for d in BlueprintLibrary.list_stock():
		var plan := BlockPlan.from_blueprint(d)
		if plan == null:
			continue
		total += 1
		var a := plan.compile(d.id)
		var n_faces := plan.faces.size()
		var roof_before := _openings(a)
		plan.to_masses()
		var b := plan.compile(d.id)
		if _openings(b) != roof_before or a.calculate_base_cost() != b.calculate_base_cost() or plan.faces.size() != n_faces:
			changed.append("%s faces %d->%d openings %d->%d cents %d->%d" % [d.id, n_faces, plan.faces.size(), roof_before.size(), _openings(b).size(), a.calculate_base_cost(), b.calculate_base_cost()])
	print("  changed ", changed.size(), "/", total)
	for line in changed:
		print("    ", line)


func _studio_on_blocks() -> void:
	print("== detailed Studio on a block design")
	var s := _fresh()
	var src := s.plan.compile(&"bp_bm02_studio")
	var st := BuildingStudio.StudioSession.new(src)
	print("  open       ", _sum(st.blueprint), " legacy_exact=", st.legacy_exact)
	st.roof_type = BuildingBlueprint.RoofType.FLAT
	st.call("_reproject")
	print("  roof->flat ", _sum(st.blueprint), " plan_roof_still=", st.blueprint.blocks.get("roof"), " massroof=", (st.blueprint.blocks.get("masses", [{}])[0] as Dictionary).get("roof"))
	var story: StringName = st.draft.get_story_ids()[0]
	print("  add block  ", st.draft.add_block(story, Rect2(6, 0, 3, 3)))
	st.call("_reproject")
	print("  geom edit  ", _sum(st.blueprint))
