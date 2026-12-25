extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/price.gd"
## same.gd <out.txt> : one line a design: price, data, every corner of the mesh, what lies on the
## lawn, growth surfaces, plants, details. Run in two checkouts and compare the files.

const GroundPlanX := preload("res://systems/building_editor/build_mode/bm4_3_b/GroundPlan.gd")
var lines := PackedStringArray()


static func digest(value: Variant) -> String:
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_MD5)
	hasher.update(var_to_bytes(value))
	return hasher.finish().hex_encode().left(12)


## With "book" one PieceBook goes through all designs, back and forth: nothing may differ.
static var book: RefCounted = null


static func mesh_of(plan: BlockPlan, middle: Vector2, ground: Array) -> String:
	var sink := BlockMeshBuilder.GroundSink.new()
	if book != null:
		sink.set("book", book)
	BlockMeshBuilder.append(plan, sink, middle)
	ground.append(sink.ground)
	var keys := sink.materials_used()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var all := []
	for key: StringName in keys:
		# -0.0 and 0.0 are the same number: written alike.
		all.append([String(key), Transform3D.IDENTITY * sink.corners_of(key), Transform3D.IDENTITY * sink.normals_of(key)])
	return digest(all)


func note(name: String, plan: BlockPlan) -> void:
	var made := plan.compile(&"x")
	var ground := []
	var row := [name, made.calculate_base_cost() if made != null else -1, digest(var_to_str(plan.to_dict())), mesh_of(plan, Vector2.ZERO, ground),
		mesh_of(plan, plan.bounds().get_center(), []), digest(var_to_str(ground)), digest(var_to_str(GroundPlanX.outlines(plan))),
		digest(var_to_str(plan.surfaces())), digest(var_to_str(plan.platforms())), digest(var_to_str(plan.trellises())),
		digest(var_to_str(plan.plants().map(func(p: Dictionary) -> Array: return [p.get("spot"), p.get("grows")]))),
		digest(var_to_str(plan.details())), digest(var_to_str(made.blocks if made != null else {}))]
	if made != null:
		row.append(digest(var_to_str(made.floors.map(func(f: FloorData) -> Array: return [f.floor_index, f.ceiling_height, f.slab_polygon if "slab_polygon" in f else null, f.walls.map(func(w: WallSegment) -> Array: return w.get_property_list().filter(func(p: Dictionary) -> bool: return p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE).map(func(p: Dictionary) -> Variant: return str(w.get(p["name"]))) )]))))
	lines.append(" ".join(row.map(func(v: Variant) -> String: return str(v))))


func run() -> void:
	if arg(2) == "book":
		book = load("res://systems/building_editor/build_mode/bm11_2_b/PieceBook.gd").new()
	for i in 400:
		note("p%d" % i, some(i))
	for row: Variant in BlueprintLibrary.list_stock():
		if row is BuildingBlueprint:
			var plan := BlockPlan.from_blueprint(row)
			if plan != null and not plan.is_empty():
				note("stock_" + str(row.id), plan)
	print("INFO designs ", lines.size())
	for one: Array in [["cottage", cottage()], ["suburban", suburban()], ["apartment", apartment()], ["complex", complex_property()]]:
		note(one[0], one[1])
	for i in 40:
		note("custom%d" % i, custom(i))
	# Everything that hangs on a building, on every family.
	var known := presets()
	for i in 240:
		var plan := some(i * 5 + (1 if i % 7 else 0))
		var preset: StringName = known[i % known.size()]
		var session := BlockSession.new()
		session.plan = plan
		session.selected = 1
		var trial := session.trial_attachment(&"add_attachment", {"preset": preset})
		if trial != null:
			plan = trial
		if i % 3 == 0:
			plan.set_detail_rules({"on": true, "density": 1.0})
		if i % 4 == 0:
			plan.attachment_ground = {}
		for species: String in (["ivy", "wisteria"] if i % 2 == 0 else []):
			var rows := plan.surfaces()
			if not rows.is_empty():
				BlockSession.Plants.plant(plan, species, rows[i % rows.size()], 0.5, [], [] as Array[int])
		note("hung%d_%s" % [i, preset], plan)
	FileAccess.open(arg(1), FileAccess.WRITE).store_string("\n".join(lines))
	print("RESULT %d lines%s" % [lines.size(), ", from the book %d, drawn %d" % [book.hits, book.misses] if book != null else ""])


func presets() -> Array:
	return BlockSession.new().get_snapshot()["attachment_presets"].map(func(p: Dictionary) -> StringName: return p["id"])
