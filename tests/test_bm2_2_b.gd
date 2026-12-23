extends TestCase
## BM2.2: the ten style families, what the player locks and shuffles in them, and the
## ways into blocks from the other editors.

const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Elements := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockElements.gd")
const SIZES := {"minimum": [2.0, 2.0, 1], "house": [9.0, 7.0, 2], "tall": [10.0, 9.0, 6]}


func _session(family: StringName = &"cottage", w: float = 9.0, d: float = 7.0, floors: int = 2) -> BlockSession:
	var session := BlockSession.new()
	session.new_building()
	session.plan.seed_value = 7
	session.request_action(&"set_family", {"value": family, "scope": &"building"})
	session.set_mass(1, {"w": w, "d": d, "floors": floors})
	return session


func _front(session: BlockSession, level: int, x: float) -> Vector3i:
	var column := session.plan.cell_at(Vector2(x, 0.1))
	return Vector3i(column.x, level, column.y)


func _digest(mesh: ArrayMesh) -> String:
	var parts := PackedStringArray()
	for i in mesh.get_surface_count():
		var points: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		parts.append(points.to_byte_array().hex_encode().sha256_text())
	parts.sort()
	return "".join(parts).sha256_text()


## Every wall with its openings inside it and clear of each other.
func _check_openings(shell: BuildingBlueprint, label: String) -> void:
	var doors := 0
	for level in shell.floors.size():
		var floor_data := shell.floors[level]
		for wall in floor_data.walls:
			var spans: Array[Vector2] = []
			for opening in wall.openings:
				spans.append(wall.opening_span(opening))
				if opening["kind"] == "door" and level == 0:
					doors += 1
					check_true(float(opening["width"]) >= 0.8 and float(opening["height"]) >= 1.9, "%s: the door can be walked through" % label)
				check_true(float(opening["sill"]) + float(opening["height"]) <= floor_data.ceiling_height, "%s: under the ceiling" % label)
			spans.sort()
			for i in spans.size():
				check_true(spans[i].x >= -0.001 and spans[i].y <= wall.chord_length() + 0.001, "%s: inside its wall" % label)
				if i > 0:
					check_true(spans[i].x >= spans[i - 1].y, "%s: openings do not overlap" % label)
	check_true(doors >= 1, "%s: there is a way in" % label)


# --- the first box ------------------------------------------------------------


func test_every_family_finishes_every_size() -> void:
	check_eq(Styles.ids().size(), 10, "ten families")
	var seen: Dictionary = {}
	for family in Styles.ids():
		for size_name: String in SIZES:
			var size: Array = SIZES[size_name]
			var label := "%s %s" % [family, size_name]
			var session := _session(family, size[0], size[1], size[2])
			var shell := session.blueprint()
			check_true(shell != null and shell.validate(), "%s compiles" % label)
			check_eq(shell.style_id, family, "%s says what it is" % label)
			_check_openings(shell, label)
			var look := session.plan.look_of(session.plan.masses[0])
			var expects_roof: bool = look["roof"] in BlockPlan.PITCHED
			var mesh := BuildingShellBuilder.build_mesh(shell)
			var top := mesh.get_aabb().end.y
			check_true(top > session.plan.level_base(size[2]) + (0.25 if expects_roof else 0.1), "%s has a roof" % label)
			for surface in mesh.get_surface_count():
				check_true(mesh.surface_get_material(surface) != null, "%s: every surface has a material" % label)
			check_eq(_digest(mesh), _digest(BlockMeshBuilder.build(session.plan, shell.footprint_centroid())),
				"%s: what is placed is what was previewed" % label)
			var tris := 0
			for surface in mesh.get_surface_count():
				tris += mesh.surface_get_array_len(surface) / 3
			check_true(tris < 25000, "%s stays light (%d)" % [label, tris])
			if size_name == "house":
				seen[_digest(mesh)] = true
	check_eq(seen.size(), 10, "no two families build the same house")


func test_porch_houses_have_their_porch() -> void:
	for family: StringName in [&"craftsman", &"victorian", &"civic"]:
		var session := _session(family)
		var front := BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_aabb().position.z
		check_true(front < -1.2, "%s: something to stand under at the door (%.2f)" % [family, front])
		check_true(session.request_action(&"choose", {"field": "entrance", "value": &"plain"}), "%s: a plain door" % family)
		check_true(BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_aabb().position.z > front + 0.3, "%s: takes it away" % family)


func test_a_tall_volume_gets_no_cottage_roof() -> void:
	for family in Styles.ids():
		var tall := _session(family, 10.0, 9.0, 6)
		var roof: StringName = tall.plan.look_of(tall.plan.masses[0])["roof"]
		check_ne(roof, &"gable", "%s is not a gable on six floors" % family)


func test_narrow_fronts_drop_the_small_things_first() -> void:
	for family in Styles.ids():
		var slim := _session(family, 2.5, 6.0, 1)
		var wide := _session(family, 10.0, 6.0, 1)
		var slim_mesh := BlockMeshBuilder.build(slim.plan, Vector2.ZERO).get_aabb()
		check_true(slim_mesh.size.x < 2.5 + 2.6, "%s: nothing sticks far out of a narrow house (%.2f)" % [family, slim_mesh.size.x])
		check_true(wide.blueprint().opening_count() > slim.blueprint().opening_count(), "%s: more wall, more windows" % family)


func test_a_missing_family_material_falls_back() -> void:
	for id: StringName in Styles.Manifest.MATERIALS:
		check_true(BuildingMaterials.surface(id) != null, "%s can be drawn" % id)
		check_true(BuildingMaterials.get_material(Styles.Manifest.material_fallback(id)) != null, "%s has a plain stand-in" % id)
	check_true(BuildingMaterials.surface(&"bm_not_there") != null, "an unknown id is never a hole in the wall")


# --- choices ------------------------------------------------------------------


func test_a_locked_window_stays_through_everything() -> void:
	var session := _session(&"cottage", 12.0, 7.0, 3)
	var cell := _front(session, 1, 10.5)
	session.select_surface(cell, 0)
	session.request_action(&"set_scope", {"value": &"surface"})
	check_true(session.request_action(&"choose", {"field": "detail", "value": &"round"}), "a round window")
	check_true(session.request_action(&"lock", {"field": "detail"}), "locked")
	var id := str(_locked(session)["id"])
	var shows := func(why: String) -> void:
		var row := _locked(session)
		check_eq(str(row.get("id", "")), id, "%s: it is the same element" % why)
		check_eq(row.get("value"), &"round", "%s: and still round" % why)
	session.set_mass(1, {"w": 15.0})
	shows.call("the right wall moved")
	session.set_mass(1, {"x": -2.0, "w": 17.0})
	shows.call("the left wall moved")
	check_true(session.add_mass(&"box", Rect2(15.0, 1.0, 5.0, 5.0)), "a neighbour")
	shows.call("a neighbour was added")
	session.select_mass(1)
	session.request_action(&"set_scope", {"value": &"building"})
	check_true(session.request_action(&"shuffle"), "shuffled")
	shows.call("shuffled")
	check_true(session.request_action(&"set_family", {"value": &"brick"}), "another family")
	shows.call("another family")
	session.request_action(&"choose", {"field": "wall", "value": &"paint_red"})
	check_true(session.request_action(&"restore_automatic"), "restored")
	shows.call("Restore automatic for the building")
	var before := session.plan.to_dict()
	session.set_mass(1, {"floors": 6})
	session.set_mass(1, {"floors": 1})
	check_true(_locked(session).is_empty(), "without a second floor it waits")
	session.set_mass(1, {"floors": 6})
	shows.call("six floors, one and six again")
	for i in 3:
		check_true(session.undo(), "undo")
	check_eq(session.plan.to_dict(), before, "undo is exact")
	shows.call("undone")
	var again := BlockPlan.from_dict(bytes_to_var(var_to_bytes(session.blueprint().blocks)))
	check_eq(again.to_dict(), session.plan.to_dict(), "reload is exact")
	check_eq(Elements.list(again), Elements.list(session.plan), "with every element where it was")


func _locked(session: BlockSession) -> Dictionary:
	for row in Elements.list(session.plan):
		if row["state"] == BuildDetail.LOCKED and int(row["face"]) >= 0 and int(row["face"]) < 4:
			return row
	return {}


func test_resizing_leaves_the_other_end_alone() -> void:
	var session := _session(&"victorian", 12.0, 7.0, 2)
	var before: Array[Dictionary] = []
	before.assign(Elements.list(session.plan).filter(func(row: Dictionary) -> bool: return row["face"] == 1))
	session.set_mass(1, {"w": 14.5})
	var after: Array[Dictionary] = []
	after.assign(Elements.list(session.plan).filter(func(row: Dictionary) -> bool: return row["face"] == 1))
	check_eq(after, before, "the side wall did not change with the front")


func test_elements_have_unique_anchors() -> void:
	for family in Styles.ids():
		var session := _session(family, 12.0, 8.0, 3)
		session.add_mass(&"l", Rect2(12.0, 0.0, 8.0, 8.0))
		var ids: Dictionary = {}
		for row in Elements.list(session.plan):
			check_false(ids.has(row["id"]), "%s: %s is used once" % [family, row["id"]])
			ids[row["id"]] = true


func test_shuffle_changes_only_the_automatic() -> void:
	var session := _session(&"suburban", 12.0, 8.0, 2)
	session.request_action(&"choose", {"field": "wall", "value": &"paint_blue"})
	var look := session.plan.look_of(session.plan.masses[0])
	check_eq(look["wall"], &"paint_blue", "a wall colour by hand")
	var shapes: Dictionary = {}
	for i in 6:
		check_true(session.request_action(&"shuffle"), "shuffle %d" % i)
		check_eq(session.plan.look_of(session.plan.masses[0])["wall"], &"paint_blue", "the colour stays")
		shapes[_digest(BlockMeshBuilder.build(session.plan, Vector2.ZERO))] = true
	check_true(shapes.size() >= 3, "and the house does vary (%d)" % shapes.size())


func test_restore_and_unlock_give_back_what_was_there() -> void:
	var session := _session(&"craftsman")
	var clean := session.plan.to_dict()
	session.request_action(&"choose", {"field": "drainage", "value": false, "state": "off"})
	check_false(session.plan.look_of(session.plan.masses[0])["drainage"], "no gutters")
	check_eq(session.get_snapshot()["counts"]["custom"], 1, "one choice is counted")
	check_true(session.request_action(&"restore_automatic"), "restored")
	check_eq(session.plan.to_dict(), clean, "to the letter")
	check_true(session.request_action(&"lock"), "lock everything")
	var locked := session.plan.look_of(session.plan.masses[0])
	session.request_action(&"shuffle")
	var after := session.plan.look_of(session.plan.masses[0])
	for field in Styles.PART_FIELDS:
		check_eq(after[field], locked[field], "a locked %s does not move" % field)
	session.undo()
	check_true(session.request_action(&"unlock"), "unlock")
	check_eq(session.plan.to_dict(), clean, "an automatic value is automatic again")


func test_match_leaves_a_locked_part_alone() -> void:
	var session := _session(&"brick")
	session.add_mass(&"box", Rect2(9.0, 0.0, 5.0, 5.0))
	session.select_mass(2)
	session.request_action(&"choose", {"scope": &"part", "field": "wall", "value": &"paint_red"})
	session.request_action(&"lock", {"scope": &"part", "field": "wall"})
	session.select_mass(1)
	session.request_action(&"choose", {"scope": &"part", "field": "wall", "value": &"paint_white"})
	session.request_action(&"choose", {"scope": &"part", "field": "trim", "value": &"paint_teal"})
	check_true(session.request_action(&"match_selection", {"scope": &"part"}), "matched")
	var wing := session.plan.look_of(session.plan.masses[1])
	check_eq(wing["trim"], &"paint_teal", "the trim matches")
	check_eq(wing["wall"], &"paint_red", "the locked wall does not")


func test_a_preview_changes_nothing() -> void:
	var session := _session()
	var before := session.plan.to_dict()
	var shown: Array = []
	session.preview_changed.connect(func(plan: BlockPlan) -> void: shown.append(plan))
	check_true(session.preview_action(&"set_family", {"value": &"urban"}), "a preview")
	check_eq(session.plan.to_dict(), before, "the design is as it was")
	check_eq((shown[0] as BlockPlan).family, &"urban", "the view gets the other look")
	session.clear_preview()
	check_eq(shown.back(), null, "and lets it go")
	check_false(session.preview_action(&"set_family", {"value": &"cottage"}), "nothing to preview")
	for id in Styles.ids():
		check_true(session.family_mesh(id).get_surface_count() > 0, "%s has a sample" % id)


## BM2.4's finding: at the opening distance the dots cover much of a small house.
func test_a_click_through_a_handle_picks_the_wall_behind_it() -> void:
	var tree := get_tree_root()
	if tree == null:
		return
	var builder := BlockBuilder.new()
	tree.add_child(builder)
	builder.size = Vector2(1600, 900)
	var session := _session(&"cottage", 6.0, 6.0, 2)
	builder.open(session)
	session.select_mass(1)
	var dot := Vector2(-1, -1)
	for handle: Dictionary in builder._handles:
		var at := builder.camera.unproject_position(builder._world(handle["at"])) / builder._stretch()
		if handle["kind"] == &"side" and int(handle["dir"]) == 0:
			dot = at
	check_true(not builder._handle_at(dot).is_empty(), "the pointer is on the front dot")
	var before := session.plan.to_dict()
	_click(builder, dot)
	check_true(session.surface.is_empty(), "outside surface scope a dot is only a dot")
	session.request_action(&"set_scope", {"value": &"surface"})
	_click(builder, dot)
	check_false(session.surface.is_empty(), "in surface scope the click picks what is behind it")
	check_eq(session.plan.to_dict(), before, "and changes nothing")
	_press(builder, dot, true)
	check_eq(builder._drag["mode"], &"resize", "a press on the dot can still become a drag")
	var picked := session.surface.duplicate()
	var motion := InputEventMouseMotion.new()
	motion.position = dot + (dot - builder.size * 0.5).normalized() * 160.0
	builder._mouse = motion.position
	builder._on_motion(motion)
	_press(builder, motion.position, false)
	check_ne(float(session.plan.masses[0]["d"]), 6.0, "a drag of the same dot resizes")
	check_eq(session.surface.get("face"), picked.get("face"), "and picks no other surface")
	builder.close()
	builder.free()


func _click(builder: BlockBuilder, at: Vector2) -> void:
	_press(builder, at, true)
	_press(builder, at, false)


func _press(builder: BlockBuilder, at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	builder._mouse = at
	builder._on_button(event)


func test_the_snapshot_describes_each_scope() -> void:
	var session := _session(&"civic")
	var snapshot := session.get_snapshot()
	check_eq(snapshot["family"], &"civic", "the family")
	check_eq((snapshot["families"] as Array).size(), 10, "ten to choose from")
	check_true((snapshot["choices"] as Array).size() >= 12, "choices for the building")
	for row: Dictionary in snapshot["choices"]:
		if row["kind"] in ["choice", "material"]:
			check_true((row["options"] as Array).any(func(option: Dictionary) -> bool: return option["id"] == StringName(str(row["value"]))),
				"%s offers what it shows" % row["field"])
	session.select_surface(_front(session, 1, 1.0), 0)
	session.request_action(&"set_scope", {"value": &"surface"})
	snapshot = session.get_snapshot()
	check_eq(snapshot["surface"]["label"], "Front wall, floor 2", "the bay is named")
	check_eq((snapshot["choices"] as Array)[0]["field"], "detail", "and its opening offered")


# --- older designs ------------------------------------------------------------


func test_choosing_a_family_for_an_old_design_keeps_hand_made_windows() -> void:
	var plan := BlockPlan.new()
	plan.fill(0, 0, 3, 2, 0, 1)
	plan.faces[Vector4i(3, 1, 0, 0)] = &"round"
	var session := BlockSession.new()
	session.load_blueprint(plan.compile(&"bp_old"))
	check_eq(session.plan.gen, 0, "opened with the old rules")
	check_eq(session.get_snapshot()["choices"], [], "nothing of the new look is claimed")
	check_true(session.request_action(&"set_family", {"value": &"cottage", "scope": &"building"}), "a family")
	check_eq(session.plan.detail_at(_front(session, 1, 7.0), 0, session.plan.auto_door()), &"round", "the round window is still there")
	check_true(session.undo(), "undo")
	check_eq(session.plan.gen, 0, "the old look is back")


func test_the_roof_label_says_what_is_drawn() -> void:
	var session := _session(&"cottage")
	session.add_mass(&"box", Rect2(0.0, 7.0, 4.0, 4.0))
	check_eq(session.blueprint().roof_type_label(), "Gable", "an L of gables is not flat")


# --- other editors ------------------------------------------------------------


func _shell() -> BuildingBlueprint:
	var source := BuildingBlueprint.new()
	source.id = &"bp_bm22_shell"
	source.name = "Old shop"
	source.facade_material_id = &"timber"
	source.style_id = &"corner"
	source.roof_type = BuildingBlueprint.RoofType.HIP
	source.props.append({"prop_id": "tree", "x": 1.0, "z": 2.0})
	var floor_data := FloorData.new()
	floor_data.ceiling_height = 3.2
	var corners := [Vector2(0, 0), Vector2(10, 0), Vector2(10, 8), Vector2(0, 8)]
	for i in 4:
		floor_data.add_wall(corners[i], corners[(i + 1) % 4], &"timber", 0.2)
	floor_data.walls[0].openings.append({"t": 0.108, "kind": "window", "width": 0.6, "height": 0.6, "sill": 1.9})
	floor_data.walls[0].openings.append({"t": 0.22, "kind": "window", "width": 0.6, "height": 1.2, "sill": 0.9})
	floor_data.walls[0].openings.append({"t": 0.65, "kind": "door", "width": 2.4, "height": 2.6, "sill": 0.0})
	floor_data.walls[2].openings.append({"t": 0.3, "kind": "window", "width": 1.8, "height": 1.0, "sill": 1.0})
	floor_data.rebuild_slab()
	source.floors.append(floor_data)
	return source


## Audit finding R2.
func test_an_imported_shell_keeps_its_openings() -> void:
	var source := _shell()
	var session := BlockSession.new()
	check_true(session.load_blueprint(source), "it opens")
	var out := session.blueprint()
	check_eq(_openings(out), _openings(source), "every opening is where and as large as it was")
	check_eq(out.style_id, &"corner", "its style id")
	check_eq(out.facade_material_id, &"timber", "its walls")
	check_eq(out.props, source.props, "and its props")
	check_eq(out.roof_type, source.roof_type, "under the same roof")
	var again := BlockPlan.from_dict(out.blocks).compile(&"again")
	check_eq(_openings(again), _openings(source), "after a reload too")
	session.set_mass(1, {"w": 13.0})
	check_eq(_openings(session.blueprint()).size(), 4, "a longer wall gains no windows by itself")


func _openings(shell: BuildingBlueprint) -> Array:
	var out: Array = []
	for level in shell.floors.size():
		for wall in shell.floors[level].walls:
			for opening in wall.openings:
				var at := wall.point_at(float(opening["t"]))
				out.append("%d %s %.2f %.2f %.2f %.2f %.2f" % [level, opening["kind"], at.x, at.y, opening["width"], opening["height"], opening["sill"]])
	out.sort()
	return out


## Audit finding R4.
func test_the_studio_and_the_blocks_agree() -> void:
	var tree := get_tree_root()
	if tree == null:
		return
	var source := _session(&"suburban").blueprint()
	source.id = &"bp_bm22_studio"
	var studio := (load("res://systems/building_editor/BuildingStudio.tscn") as PackedScene).instantiate() as BuildingStudio
	tree.add_child(studio)
	studio.open(source)
	var session: Object = studio.get("_session")
	check_true(session.call("set_roof", BuildingBlueprint.RoofType.FLAT), "a flat roof in the Studio")
	var shell := studio.get_blueprint()
	check_eq(shell.roof_type, BuildingBlueprint.RoofType.FLAT, "the shell is flat")
	var plan := BlockPlan.from_dict(shell.blocks)
	check_true(plan != null, "it is still a block design")
	if plan != null:
		check_eq(plan.compile(&"x").roof_type, BuildingBlueprint.RoofType.FLAT, "and so is what is drawn")
		check_eq(plan.look_of(plan.masses[0])["roof"], &"flat", "in its family")
	check_true(session.call("set_roof", source.roof_type), "back again")
	check_eq(studio.get_blueprint().blocks, source.blocks, "is exactly the design that was opened")
	studio.free()


func test_the_creator_designs_can_be_reshaped() -> void:
	for id: StringName in BlockTemplates.CREATOR:
		var shell := BlueprintLibrary.load_blueprint(id)
		check_true(shell.has_authoring(), "%s has its detailed record" % id)
		check_eq(BlueprintLibrary.shell_kind(shell), &"blocks", "%s stands in blocks" % id)
		var session := BlockSession.new()
		session.mode = &"edit"
		check_true(session.load_blueprint(shell, true), "%s opens" % id)
		session.mark_opened(shell)
		var mass := session.selected_mass()
		check_true(session.set_mass(int(mass["id"]), {"d": float(mass["d"]) + 1.0}), "%s can be pulled larger" % id)
		check_true(session.build_status(session.blueprint())["ok"], "%s can be applied" % id)
		var edited := shell.duplicate_blueprint()
		edited.authoring["touched"] = true
		check_eq(BlueprintLibrary.shell_kind(edited), &"authored", "%s with somebody's own detail is not rebuilt" % id)
	check_true(BlueprintLibrary.load_blueprint(&"stock_terrace_porch").has_authoring(), "the library copy is whole")


## Applying never takes the detailed record off a building that has one of its own.
func test_apply_is_refused_on_a_detailed_building() -> void:
	var source := load("res://tests/fixtures/building_creator/linked_tower_v2.tres") as BuildingBlueprint
	check_true(source.has_authoring(), "the fixture is detailed")
	var session := BlockSession.new()
	session.mode = &"edit"
	session.load_blueprint(source, true)
	session.mark_opened(source)
	session.set_mass(int(session.selected_mass()["id"]), {"floors": 1})
	check_false(session.build_status(session.blueprint())["ok"], "blocks do not replace it")


# --- cell tools on parts (audit finding R7) -----------------------------------


func test_cell_tools_keep_the_parts() -> void:
	var session := _session(&"brick", 12.0, 7.0, 2)
	session.add_mass(&"box", Rect2(12.0, 0.0, 5.0, 5.0))
	session.set_mass(2, {"windows": "arch", "spacing": "alternate"})
	var wing := session.plan.look_of(session.plan.masses[1])
	session.plan.paint = &"paint_blue"
	var corner := _front(session, 1, 0.5)
	check_true(session.paint_at(corner, 0), "one bay painted")
	check_eq(session.plan.masses.size(), 2, "still two parts")
	check_eq(session.plan.wall_material_of(corner, 0), &"paint_blue", "in the colour")
	var far := _front(session, 1, 11.0)
	check_true(session.cycle_detail(far, 0), "one window stepped")
	var shown := session.plan.detail_at(far, 0, session.plan.auto_door())
	check_eq(session.remove_cells([corner]), 1, "one block taken out")
	check_true(session.plan.massed, "the building is still made of parts")
	check_eq(session.plan.look_of(session.plan.masses[session.plan.mass_index(2)]), wing, "the wing did not notice")
	check_eq(session.plan.detail_at(_front(session, 1, 11.0), 0, session.plan.auto_door()), shown, "nor did the stepped window")
	check_true(session.undo(), "one undo")
	check_eq(session.plan.masses.size(), 2, "puts it back")


# --- the way in ---------------------------------------------------------------


## Doors a player sees and can use: in the shell, and drawn in the same place.
func _doors(plan: BlockPlan) -> int:
	var shell := plan.compile(&"bp_bm22_doors")
	var out := 0
	for wall in shell.floors[0].walls:
		for opening in wall.openings:
			if opening["kind"] == "door" and float(opening["width"]) >= 0.6 and float(opening["height"]) >= 1.7 and is_zero_approx(opening["sill"]):
				out += 1
	var drawn := Elements.list(plan).filter(func(row: Dictionary) -> bool: return row["kind"] == &"entrance" and row["storey"] == 0)
	return mini(out, drawn.size())


func _choose_all_ground(session: BlockSession, detail: StringName, state: String) -> void:
	session.request_action(&"set_scope", {"value": &"surface"})
	for cell: Vector3i in session.plan.cells.keys():
		for dir in 4:
			if cell.y == 0 and session.plan.shows_wall(cell, dir):
				session.select_surface(cell, dir)
				session.request_action(&"choose", {"field": "detail", "value": detail, "state": state})


## Gate defect 1: shopfronts draw no door, and a door without room is no door.
func test_every_building_keeps_a_door() -> void:
	for family in Styles.ids():
		for size: Array in [[2.0, 2.0, 1], [3.0, 7.0, 2], [9.0, 7.0, 2]]:
			for state: String in [BuildDetail.CUSTOM, BuildDetail.LOCKED]:
				var session := _session(family, size[0], size[1], size[2])
				_choose_all_ground(session, &"shop", state)
				check_true(_doors(session.plan) > 0, "%s %s: shop windows all round (%s) leave a door" % [family, size, state])
				check_true(session.build_status(session.blueprint())["reason"] != "Add a block first.", "%s: no false reason" % family)
	var session := _session(&"commercial", 12.0, 8.0, 2)
	var door := session.plan.auto_door()
	session.request_action(&"set_scope", {"value": &"surface"})
	session.select_surface(Vector3i(door.x + 1, 0, door.z), 0)
	check_true(session.request_action(&"lock"), "a locked shop window")
	check_eq(session.plan.auto_door(), door, "does not move the door")
	session.select_surface(Vector3i(door.x, 0, door.z), 0)
	session.request_action(&"choose", {"field": "detail", "value": &"shop"})
	check_ne(session.plan.auto_door(), door, "a shop window in place of the door moves it")
	check_true(_doors(session.plan) > 0, "but there is one")


func test_a_door_that_lost_its_room_is_replaced() -> void:
	for id: StringName in BlockTemplates.CREATOR:
		for less: float in [1.0, 2.0, 2.5, 3.0, 4.0]:
			var session := BlockSession.new()
			session.load_design(id)
			var mass := session.selected_mass()
			session.set_mass(int(mass["id"]), {"w": maxf(2.0, float(mass["w"]) - less)})
			check_true(_doors(session.plan) > 0, "%s %.1f m narrower has a door" % [id, less])
			check_true(session.blueprint().validate(), "%s %.1f m narrower can be built" % [id, less])


func test_the_door_leads_outside() -> void:
	# A closed courtyard, every outer wall locked: the free bays inside are no way in.
	var session := _session(&"brick", 12.0, 3.0, 1)
	for area: Rect2 in [Rect2(0, 3, 3, 9), Rect2(9, 3, 3, 9), Rect2(3, 9, 6, 3)]:
		check_true(session.add_mass(&"box", area), "a wing")
	session.request_action(&"set_scope", {"value": &"surface"})
	var bounds := session.plan.bounds()
	for cell: Vector3i in session.plan.cells.keys():
		var rect := session.plan.rect_of(cell.x, cell.z)
		for dir in 4:
			var outer := [rect.position.y == bounds.position.y, rect.end.x == bounds.end.x, rect.end.y == bounds.end.y, rect.position.x == bounds.position.x]
			if outer[dir]:
				session.select_surface(cell, dir)
				session.request_action(&"choose", {"field": "detail", "value": &"window", "state": BuildDetail.LOCKED})
	var door := session.plan.auto_door()
	var next := Vector2i(door.x, door.z) + BlockPlan.DIRS[door.w]
	check_false(bounds.has_point(session.plan.rect_of(next.x, next.y).get_center()), "the door faces away from the courtyard")
	check_true(_doors(session.plan) > 0, "and it is drawn")
	# A round tower by itself, as slim as it gets.
	var tower := _session(&"cottage", 2.0, 2.0, 2)
	var plan := tower.plan.duplicate_plan()
	plan.masses[0]["shape"] = "tower"
	plan.rebuild_cells()
	var mesh := BlockMeshBuilder.build(plan, Vector2.ZERO)
	var steps := 0
	for i in mesh.get_surface_count():
		for point: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			steps += int(point.y < 0.2 and point.z < -0.5)
	check_true(steps > 0, "a slim tower draws its door and the steps to it")


## Gate defect 2: an imported size belongs to the opening it came with.
func test_an_imported_size_goes_with_its_opening() -> void:
	for id: StringName in BlockTemplates.CREATOR:
		var session := BlockSession.new()
		session.load_design(id)
		var box := session.plan.bounds()
		session.add_mass(&"box", Rect2(box.end.x, box.position.y, 4.0, 5.0))
		check_true(session.request_action(&"restore_automatic", {"scope": &"building"}), "%s: restored" % id)
		check_true(session.blueprint().validate(), "%s with a wing can be built" % id)
		check_true(_doors(session.plan) > 0, "%s has a door" % id)
		var left := session.plan.overrides.filter(func(row: Dictionary) -> bool: return row["field"] == "size")
		check_eq(left, [], "%s: no size is left without its opening" % id)
	# A stored plan that still has such a leftover draws the automatic opening.
	var shell := BlockSession.new()
	shell.load_blueprint(_shell())
	var plan := shell.plan
	plan.overrides = plan.overrides.filter(func(row: Dictionary) -> bool: return row["field"] != "detail")
	plan.rebuild_cells()
	check_true(plan.compile(&"bp_bm22_left").floors[0].validate(), "a leftover size breaks nothing")
	check_true(_doors(plan) > 0, "and there is a door")


func test_a_refusal_names_the_cause() -> void:
	var session := _session()
	var shell := session.blueprint()
	check_eq(session.build_status(null)["reason"], "Add a block first.", "nothing there")
	for wall in shell.floors[1].walls:
		for opening in wall.openings:
			opening["sill"] = 9.0
	var why: String = session.build_status(shell)["reason"]
	check_true(why.contains("front wall, floor 2"), "it says where: %s" % why)
	shell.name = " "
	check_true((session.build_status(shell)["reason"] as String).contains("name"), "a name is missing")


func test_a_door_under_an_overhang_reaches_the_shell() -> void:
	var session := _session(&"urban", 6.0, 6.0, 1)
	check_true(session.add_mass(&"box", Rect2(-2.0, -2.0, 10.0, 10.0), 1), "a larger floor on top")
	check_true(_doors(session.plan) > 0, "the shell has the door too")
	check_true(session.blueprint().validate(), "and can be built")
	check_false(session.remove_mass(1), "the ground floor cannot be taken away from under it")
	check_true(session.plan.has_ground(), "so it never floats")


# --- old designs under new rules ----------------------------------------------


func _old_pair() -> BlockSession:
	var old := BlockPlan.new()
	old.massed = true
	for row: Array in [[1, Rect2(0, 0, 8, 6)], [2, Rect2(0.25, 6, 5, 4)]]:
		var mass := BlockMass.make(row[1], 0, 2)
		mass["id"] = row[0]
		old.masses.append(mass)
	old.masses[0]["faces"] = {"0:1:2": "round", "1:1:0": "arch"}
	old.rebuild_cells()
	var session := BlockSession.new()
	session.load_blueprint(old.compile(&"bp_bm22_pair"))
	return session


## What every bay of part 1 shows, by its middle in metres. The entrance is left out.
func _bays(plan: BlockPlan) -> Dictionary:
	var out: Dictionary = {}
	for cell: Vector3i in plan.cells:
		for dir in 4:
			if int(plan.mass_of(cell)["id"]) == 1 and plan.shows_wall(cell, dir):
				var middle := plan.rect_of(cell.x, cell.z).get_center()
				var shown := plan.detail_at(cell, dir, plan.auto_door())
				if shown != &"door":
					out["%d %d %.2f" % [dir, cell.y, middle.x if dir % 2 == 0 else middle.y]] = [shown, plan.face_hash(cell, dir)]
	return out


func _place_of_detail(plan: BlockPlan, detail: StringName) -> float:
	for key: Vector4i in plan.faces:
		if plan.faces[key] == detail:
			var middle := plan.rect_of(key.x, key.z).get_center()
			return middle.x if key.w % 2 == 0 else middle.y
	return -99.0


## Gate defect 3.
func test_hand_set_windows_of_every_part_stay_when_the_rules_change() -> void:
	for step: Array in [[&"shuffle", {"scope": &"building"}], [&"set_family", {"value": &"civic", "scope": &"part"}],
			[&"set_family", {"value": &"civic", "scope": &"building"}], [&"match_selection", {"scope": &"part"}]]:
		var session := _old_pair()
		session.select_mass(2)
		var before := session.plan.to_dict()
		var was := [_place_of_detail(session.plan, &"round"), _place_of_detail(session.plan, &"arch")]
		session.request_action(step[0], step[1])
		check_true(absf(_place_of_detail(session.plan, &"round") - was[0]) < 0.7, "%s: the round window stays" % str(step))
		check_true(absf(_place_of_detail(session.plan, &"arch") - was[1]) < 0.7, "%s: the arch stays" % str(step))
		if session.plan.to_dict() != before:
			session.undo()
		check_eq(session.plan.to_dict(), before, "%s: undo is exact" % str(step))
	# A neighbour that adds a grid line moves nobody's window either.
	var session := _old_pair()
	var was := _place_of_detail(session.plan, &"round")
	check_true(session.add_mass(&"box", Rect2(1.0, -3.0, 3.0, 3.0)), "a neighbour in front")
	check_true(absf(_place_of_detail(session.plan, &"round") - was) < 1.3, "the round window stays beside it")


func test_a_family_for_one_part_leaves_the_others_as_they_were() -> void:
	var session := _old_pair()
	session.select_mass(2)
	var before := _bays(session.plan)
	check_true(session.request_action(&"set_family", {"value": &"victorian", "scope": &"part"}), "one part")
	check_eq(_bays(session.plan), before, "the other keeps every detail")
	check_eq(_bays(BlockPlan.from_dict(bytes_to_var(var_to_bytes(session.plan.to_dict())))), before, "after a reload too")
	check_true(session.request_action(&"shuffle", {"scope": &"building"}), "a shuffle")
	check_false(session.plan.masses.any(session.plan.is_legacy), "brings the new rules to all of it")


## Gate defect 4.
func test_no_edit_goes_past_twenty_storeys() -> void:
	for base in [0, 12]:
		var session := _session(&"urban", 8.0, 8.0, 20)
		check_true(session.add_mass(&"tower", Rect2(8.0, 0.0, 4.0, 4.0)), "a tower beside 20 storeys")
		session.set_mass(2, {"base": base, "floors": 40})
		var mass := session.plan.masses[1]
		check_eq(int(mass["base"]) + int(mass["floors"]), BlockPlan.MAX_LEVELS, "stops at the limit")
		check_eq(BlockPlan.from_dict(session.plan.to_dict()).to_dict(), session.plan.to_dict(), "and reloads unchanged")


# --- drafts -------------------------------------------------------------------


func test_work_equal_to_what_stands_is_no_draft() -> void:
	var session := _session()
	session.mode = &"edit"
	session.mark_opened(session.blueprint())
	check_true(session.get_snapshot()["at_baseline"], "as it stands")
	session.set_mass(1, {"floors": 3})
	check_false(session.get_snapshot()["at_baseline"], "changed")
	session.undo()
	check_true(session.get_snapshot()["at_baseline"], "and undone")
