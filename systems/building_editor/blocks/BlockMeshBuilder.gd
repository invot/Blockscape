class_name BlockMeshBuilder
extends RefCounted
## Draws a BlockPlan. The player only places blocks; everything that makes the
## building look finished is derived here: framed windows, shutters and flower
## boxes, doors with canopies, shopfronts, balconies, plinths and cornices, porches
## on posts and arches under floating blocks, roofs that resolve any shape, and the
## yard decor.
##
## Deterministic: the same plan always produces the same mesh.

const Sink := preload("res://systems/building_editor/blocks/BlockSink.gd")
const GroundSink := preload("res://systems/building_editor/build_mode/bm4_3_b/GroundSink.gd")
## Parts in one of the ten families are drawn by these; everything below is the look of
## buildings from before them and does not change.
const Styled := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledMesher.gd")
const StyledRoofs := preload("res://systems/building_editor/build_mode/bm2_2_b/StyledRoofs.gd")

const Platforms := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformMesher.gd")
const Openings := preload("res://systems/building_editor/build_mode/bm6_1_b/OpeningMesher.gd")

const ShadowMesh := preload("res://systems/building_editor/build_mode/bm11_2_b/ShadowMesh.gd")
const OVERHANG := 0.35
const PITCH := 0.78
const MAX_RISE := 3.4
const PARAPET_HEIGHT := 0.55


## Mesh centred on `origin` (plan space), as the district expects a building mesh.
static func build(plan: BlockPlan, origin: Vector2, materials: Dictionary = {}) -> ArrayMesh:
	var sink := Sink.new()
	append(plan, sink, origin)
	var mesh := sink.commit(materials if not materials.is_empty() else BuildingMaterials.all())
	ShadowMesh.note(sink, mesh)
	return mesh


## The same mesh; `ground` receives what lies on the lawn beside the walls, see GroundSink.
## `keep` gets the collector itself, with its pieces marked. `book` (PieceBook) lends the pieces
## that are as they were; the mesh is the same with or without it.
static func build_on_ground(plan: BlockPlan, ground: Array[PackedVector2Array], keep: Array = [], book: RefCounted = null) -> ArrayMesh:
	var sink := GroundSink.new()
	sink.book = book
	if not keep.is_empty():
		sink.recording = true
		keep[0] = sink
	append(plan, sink, Vector2.ZERO)
	ground.assign(sink.ground)
	ground.append_array(Platforms.ground_pieces(plan))
	return sink.commit(BuildingMaterials.all())


## Only the pieces that build_on_ground() notes, without the rest of the building.
static func ground_pieces(plan: BlockPlan) -> Array[PackedVector2Array]:
	var sink := GroundSink.new()
	var door := plan.auto_door()
	var own := [plan.style, plan.accent]
	var towers: Dictionary = {}
	for cell: Vector3i in plan.cells:
		if cell.y > 0:
			continue
		var mass := plan.mass_of(cell)
		if plan.in_tower(cell):
			towers[int(mass["id"])] = mass
			continue
		for dir in 4:
			if plan.shows_wall(cell, dir) and plan.detail_at(cell, dir, door) in [&"door", &"garden_door"]:
				_wear(plan, mass, own)
				if plan.is_styled(mass):
					Styled.cell_walls(plan, sink, Vector2.ZERO, cell, door)
				else:
					_cell_walls(plan, sink, Vector2.ZERO, cell, door)
				break
	if door.y == 0 and towers.has(int(plan.mass_of(Vector3i(door.x, 0, door.z)).get("id", 0))):
		var mass := plan.mass_of(Vector3i(door.x, 0, door.z))
		_wear(plan, mass, own)
		_tower(plan, sink, Vector2.ZERO, _worn(plan, mass), door)
	_wear(plan, {}, own)
	_decor(plan, sink, Vector2.ZERO)
	sink.ground.append_array(Platforms.ground_pieces(plan))
	return sink.ground


static func append(plan: BlockPlan, sink: RefCounted, origin: Vector2) -> void:
	if plan == null:
		return
	var door := plan.auto_door()
	var keys := plan.cells.keys()
	keys.sort()
	# Each block is drawn in its own mass's look; the plan's is put back afterwards.
	var own := [plan.style, plan.accent]
	var worn: Variant = null
	for cell: Vector3i in keys:
		if plan.in_tower(cell):
			continue
		var mass := plan.mass_of(cell)
		if worn == null or not is_same(worn, mass):
			_wear(plan, mass, own)
			worn = mass
		if plan.is_styled(mass):
			Styled.cell_walls(plan, sink, origin, cell, door)
		else:
			_cell_walls(plan, sink, origin, cell, door)
		if cell.y > 0 and not plan.has(cell + Vector3i.DOWN):
			if sink.recording:
				var under := plan.rect_of(cell.x, cell.z).position - origin
				sink.mark(&"under", owner_of(plan.mass_of(cell)), Transform3D(Basis.IDENTITY, Vector3(under.x, plan.level_base(cell.y), under.y)))
			_underside(plan, sink, origin, cell)
	for mass in plan.masses:
		if mass["shape"] == "tower":
			_wear(plan, mass, own)
			_tower(plan, sink, origin, _worn(plan, mass), door)
	_wear(plan, {}, own)
	if plan.massed:
		_mass_roofs(plan, sink, origin, own)
		_wear(plan, {}, own)
	else:
		_roofs(plan, sink, origin)
	if plan.lift() > 0.05:
		_stilts(plan, sink, origin)
	Platforms.append(plan, sink, origin)
	_decor(plan, sink, origin)


## A raised house stands on timber posts under its floor, with stone steps up to every door.
static func _stilts(plan: BlockPlan, sink: RefCounted, origin: Vector2) -> void:
	var up := plan.lift()
	for mass in plan.masses:
		if int(mass["base"]) != 0:
			continue
		var area := BlockMass.area(mass)
		area.position -= origin
		var floor_at := Transform3D(Basis.IDENTITY, Vector3(area.get_center().x, up - 0.1, area.get_center().y))
		sink.box(floor_at, Vector3.ZERO, Vector3(area.size.x + 0.1, 0.2, area.size.y + 0.1), &"timber", true)
		var across := maxi(1, ceili(area.size.x / 3.0))
		var along := maxi(1, ceili(area.size.y / 3.0))
		for i in across + 1:
			for j in along + 1:
				if i > 0 and i < across and j > 0 and j < along:
					continue
				var at := area.position + Vector2(0.15, 0.15) + (area.size - Vector2(0.3, 0.3)) * Vector2(float(i) / across, float(j) / along)
				sink.box(Transform3D(Basis.IDENTITY, Vector3(at.x, up * 0.5, at.y)), Vector3.ZERO, Vector3(0.22, up, 0.22), &"timber", true)
	var door := plan.auto_door()
	var steps := maxi(1, ceili(up / 0.19))
	for cell: Vector3i in plan.cells:
		if cell.y != 0 or plan.in_tower(cell):
			continue
		for dir in 4:
			if not plan.exposed(cell, dir):
				continue
			var doors: Array[Vector2] = [] # [middle along the bay, width]
			for hole: Dictionary in plan.free_at(cell, dir):
				var rect: Rect2 = hole["rect"]
				if hole["mine"] and BlockPlan.Free.is_door(rect):
					doors.append(Vector2(rect.get_center().x, rect.size.x))
			if doors.is_empty() and plan.detail_at(cell, dir, door) in [&"door", &"garden_door"]:
				doors.append(Vector2(face_width(plan, cell, dir) * 0.5, 1.2))
			var frame := wall_frame(plan, origin, cell, dir)
			for entry in doors:
				for i in steps:
					var top := up - up * float(i + 1) / (steps + 1)
					sink.box(frame, Vector3(entry.x, top * 0.5 - up, 0.15 + 0.28 * i), Vector3(entry.y + 0.3, top, 0.3), &"stone")


## The part a piece belongs to, for sinks that note pieces.
static func owner_of(mass: Dictionary) -> String:
	return "m%d" % int(mass.get("id", 0))


static func _mark_roof(plan: BlockPlan, sink: RefCounted, origin: Vector2, mass: Dictionary, level: int) -> void:
	if sink.recording:
		sink.mark(&"roof", owner_of(mass), Transform3D(Basis.IDENTITY,
			Vector3(float(mass["x"]) - origin.x, plan.level_base(level + 1), float(mass["z"]) - origin.y)))


# --- walls --------------------------------------------------------------------


## Wall frame of one face: +X along the wall, +Y up, +Z out; origin at the foot.
static func wall_frame(plan: BlockPlan, origin: Vector2, cell: Vector3i, dir: int) -> Transform3D:
	var r := plan.rect_of(cell.x, cell.z)
	var start: Vector2
	var right: Vector3
	match dir:
		0:
			start = r.position
			right = Vector3.RIGHT
		1:
			start = Vector2(r.end.x, r.position.y)
			right = Vector3(0, 0, 1)
		2:
			start = r.end
			right = Vector3.LEFT
		_:
			start = Vector2(r.position.x, r.end.y)
			right = Vector3(0, 0, -1)
	var out := right.cross(Vector3.DOWN)
	return Transform3D(Basis(right, Vector3.UP, out),
		Vector3(start.x - origin.x, plan.level_base(cell.y), start.y - origin.y))


## A part's own row, or for one in a family the same row with its resolved look filled in.
static func _worn(plan: BlockPlan, mass: Dictionary) -> Dictionary:
	if not plan.is_styled(mass):
		return mass
	var look := plan.look_of(mass)
	var out := mass.duplicate(true)
	out.merge({"paint": look["wall"], "material": "paint", "trim": look["trim"], "accent": look["accent"],
		"style": BlockPlan.Styles.to_style(look["family"]), "roof": look["roof"], "roof_color": look["roof_finish"],
		"pitch": look["pitch"], "windows": look["windows"], "faces": mass["faces"]}, true)
	return out


static func _wear(plan: BlockPlan, mass: Dictionary, own: Array) -> void:
	if plan.is_styled(mass):
		mass = _worn(plan, mass)
	plan.style = own[0] if mass.is_empty() else StringName(mass["style"])
	plan.accent = own[1] if mass.is_empty() else StringName(mass["accent"])
	plan.set_meta(&"trim", &"" if mass.is_empty() else StringName(mass["trim"]))


static func face_width(plan: BlockPlan, cell: Vector3i, dir: int) -> float:
	var r := plan.rect_of(cell.x, cell.z)
	return r.size.x if dir % 2 == 0 else r.size.y


static func _trim_of(plan: BlockPlan) -> StringName:
	var chosen: StringName = plan.get_meta(&"trim", &"")
	if chosen != &"":
		return chosen
	return &"trim" if plan.style == &"modern" or plan.style == &"industrial" else &"paint_white"


static func _cell_walls(plan: BlockPlan, sink: RefCounted, origin: Vector2, cell: Vector3i, door: Vector4i) -> void:
	var height := plan.level_height(cell.y)
	var paint := plan.wall_material_of(cell)
	var trim := _trim_of(plan)
	for dir in 4:
		if not plan.shows_wall(cell, dir):
			continue
		var frame := wall_frame(plan, origin, cell, dir)
		var width := face_width(plan, cell, dir)
		if sink.recording:
			sink.mark(&"wall", owner_of(plan.mass_of(cell)), frame, plan.wall_material_of(cell, dir))
		var detail := plan.detail_at(cell, dir, door)
		var joined := plan.set_at(cell, dir)
		var free := plan.free_at(cell, dir)
		var key := []
		if sink.book != null and free.is_empty() and joined.is_empty() and not detail in [&"door", &"garden_door"]:
			# Everything the rest of this bay reads.
			key = [&"old", frame.origin, dir, cell.y, width, height, detail, plan.wall_material_of(cell, dir), paint, trim, plan.style, plan.accent,
				plan.face_hash(cell, dir), plan.has(cell + Vector3i.UP), plan.has(cell + Vector3i.DOWN) and plan.exposed(cell + Vector3i.DOWN, dir),
				plan.exposed(cell, (dir + 1) % 4), plan.stood_on(cell, dir).is_empty(), plan.detail_rules.is_empty()]
			if sink.book.take(sink, key):
				continue
		if free.is_empty():
			sink.face(frame, 0.0, width, 0.0, height, 0.0, plan.wall_material_of(cell, dir))
		var link := plan.link_at(cell, dir)
		var gap := Vector2.ZERO # what the plinth leaves open, when it isn't the usual door
		if not free.is_empty():
			var holes: Array[Rect2] = []
			for hole: Dictionary in free:
				var rect: Rect2 = hole["rect"]
				holes.append(rect)
				if BlockPlan.Free.is_door(rect):
					gap = Vector2(clampf(rect.position.x, 0.0, width), clampf(rect.end.x, 0.0, width))
				if not hole["mine"]:
					continue
				var u := rect.get_center().x
				if BlockPlan.Free.is_door(rect):
					_door(plan, sink, frame, u, rect.size.x, rect.size.y, cell.y, true)
				else:
					_pane(sink, frame, u, rect.position.y, rect.size.x, rect.size.y, &"glazing", trim,
						maxi(1, roundi(rect.size.x / 0.55)), maxi(1, roundi(rect.size.y / 0.65)))
					sink.box(frame, Vector3(u, rect.position.y - 0.07, 0.11), Vector3(rect.size.x + 0.2, 0.1, 0.22), &"limestone")
			# The old looks draw their glass over the wall, so the face is only opened for doors.
			Styled.wall_round(sink, frame, width, height, holes, plan.wall_material_of(cell, dir))
		elif not joined.is_empty():
			if detail == &"garden_door":
				var cut := Openings.Sets.slice(joined, width)
				gap = Vector2(cut.position.x, cut.end.x)
			if int(joined["index"]) == 0:
				_joined(plan, sink, frame, joined, cell, dir)
		elif detail == &"door" and (not link.is_empty() or plan.entry_at(cell, dir) != &""):
			var hole := plan.opening_at(cell, dir, detail)
			var at := float(hole.get("at", width * 0.5))
			gap = Vector2(at - float(hole["width"]) * 0.5 - 0.1, at + float(hole["width"]) * 0.5 + 0.1)
			var bare := not plan.stood_on(cell, dir).is_empty()
			_door(plan, sink, frame, at, hole["width"], hole["height"], cell.y, bare)
			if not bare:
				Openings.approach(sink, frame, at, float(hole["width"]) + 0.55, 0.62, 0.14, plan.access_at(cell, dir), &"stone", trim)
		elif detail == &"garden_door":
			var hole := BlockPlan.opening_for(detail, width, height)
			if not hole.is_empty():
				gap = Vector2(width - float(hole["width"]), width + float(hole["width"])) * 0.5
				Openings.plain_garden_door(plan, sink, frame, Rect2((width - float(hole["width"])) * 0.5, 0.0, hole["width"], hole["height"]), 1, cell, dir, trim)
		else:
			_detail(plan, sink, frame, cell, dir, detail, width, height)
		# Plinth at the ground, broken for the door.
		if cell.y == 0:
			if gap != Vector2.ZERO:
				for piece: Vector2 in [Vector2(0.0, gap.x), Vector2(gap.y, width)]:
					if piece.y - piece.x > 0.05:
						sink.box(frame, Vector3((piece.x + piece.y) * 0.5, 0.22, 0.03), Vector3(piece.y - piece.x, 0.44, 0.06), &"stone")
			elif detail == &"door":
				sink.box(frame, Vector3(width * 0.12, 0.22, 0.03), Vector3(width * 0.24, 0.44, 0.06), &"stone")
				sink.box(frame, Vector3(width * 0.88, 0.22, 0.03), Vector3(width * 0.24, 0.44, 0.06), &"stone")
			elif detail != &"shop":
				sink.box(frame, Vector3(width * 0.5, 0.22, 0.03), Vector3(width, 0.44, 0.06), &"stone")
		# A string course between storeys.
		elif plan.style != &"modern" and plan.has(cell + Vector3i.DOWN) and plan.exposed(cell + Vector3i.DOWN, dir):
			sink.box(frame, Vector3(width * 0.5, 0.05, 0.035), Vector3(width, 0.12, 0.09), trim)
		# Cornice under the eaves.
		if not plan.has(cell + Vector3i.UP):
			sink.box(frame, Vector3(width * 0.5, height - 0.08, 0.05), Vector3(width + 0.06, 0.16, 0.12), trim)
		# Corner posts where two open faces meet.
		var next := (dir + 1) % 4
		if plan.exposed(cell, next) and plan.style != &"modern":
			var quoin: StringName = &"limestone" if paint == &"paint_brick" or String(paint).begins_with("brick|") else trim
			sink.box(frame, Vector3(width - 0.02, height * 0.5, 0.0), Vector3(0.16, height, 0.16), quoin, true)
		if not key.is_empty():
			sink.book.done(sink, key)


## A set of joined windows on a part in an old look, drawn once for all its bays.
static func _joined(plan: BlockPlan, sink: RefCounted, frame: Transform3D, joined: Dictionary, cell: Vector3i, dir: int) -> void:
	var hole := Rect2(joined["from"], joined["sill"], joined["all"], joined["height"])
	var count := (joined["keys"] as Array).size()
	var trim := _trim_of(plan)
	if joined["detail"] == &"garden_door":
		Openings.plain_garden_door(plan, sink, frame, hole, count, cell, dir, trim)
		return
	for i in count:
		var pane := Openings.unit(hole, count, i)
		_pane(sink, frame, pane.get_center().x, pane.position.y, pane.size.x, pane.size.y, &"glazing", trim, 2, 2 if joined["detail"] == &"window" else 3)
	sink.box(frame, Vector3(hole.get_center().x, hole.end.y + 0.13, 0.07), Vector3(hole.size.x + 0.3, 0.14, 0.14), trim)
	sink.box(frame, Vector3(hole.get_center().x, hole.position.y - 0.07, 0.11), Vector3(hole.size.x + 0.28, 0.1, 0.22), &"limestone")


static func _detail(
	plan: BlockPlan, sink: RefCounted, frame: Transform3D, cell: Vector3i, dir: int,
	detail: StringName, width: float, height: float
) -> void:
	var opening := BlockPlan.opening_for(detail, width, height)
	if opening.is_empty():
		return
	var u := width * 0.5
	var w: float = opening["width"]
	var h: float = opening["height"]
	var sill: float = opening["sill"]
	var roll := plan.face_hash(cell, dir)
	var glass: StringName = &"window_warm" if roll % 7 == 3 else &"glazing"
	match detail:
		&"window":
			_window(plan, sink, frame, u, sill, w, h, glass, roll, cell.y)
		&"arch":
			_arch_window(plan, sink, frame, u, sill, w, h, glass)
		&"tall":
			_tall_window(plan, sink, frame, u, sill, w, h, glass)
		&"round":
			_round_window(plan, sink, frame, u, sill + h * 0.5, w * 0.5, glass)
		&"balcony":
			_balcony(plan, sink, frame, u, w, h, width, roll, not plan.stood_on(cell, dir).is_empty())
		&"door":
			_door(plan, sink, frame, u, w, h, cell.y, not plan.stood_on(cell, dir).is_empty())
		&"shop":
			_shop(plan, sink, frame, width, height, roll)


static func _pane(sink: RefCounted, frame: Transform3D, u: float, sill: float, w: float, h: float,
		glass: StringName, trim: StringName, columns: int, rows: int) -> void:
	sink.face(frame, u - w * 0.5, u + w * 0.5, sill, sill + h, 0.02, glass)
	for side: float in [-1.0, 1.0]:
		sink.box(frame, Vector3(u + side * w * 0.5, sill + h * 0.5, 0.05), Vector3(0.1, h + 0.1, 0.1), trim)
	for side in 2:
		sink.box(frame, Vector3(u, sill + h * side, 0.05), Vector3(w + 0.1, 0.1, 0.1), trim)
	for i in range(1, columns):
		sink.box(frame, Vector3(u - w * 0.5 + w * i / columns, sill + h * 0.5, 0.035), Vector3(0.055, h, 0.05), trim)
	for i in range(1, rows):
		sink.box(frame, Vector3(u, sill + h * i / rows, 0.035), Vector3(w, 0.055, 0.05), trim)


static func _window(plan: BlockPlan, sink: RefCounted, frame: Transform3D, u: float, sill: float,
		w: float, h: float, glass: StringName, roll: int, level: int) -> void:
	var trim := _trim_of(plan)
	match plan.style:
		&"modern":
			_pane(sink, frame, u, sill, w, h, glass, trim, 2, 1)
			sink.box(frame, Vector3(u, sill + h + 0.14, 0.09), Vector3(w + 0.3, 0.07, 0.2), trim)
		&"industrial":
			_pane(sink, frame, u, sill, w, h, glass, trim, 3, 3)
		_:
			_pane(sink, frame, u, sill, w, h, glass, trim, 2, 2)
			sink.box(frame, Vector3(u, sill + h + 0.13, 0.07), Vector3(w + 0.3, 0.14, 0.14), &"limestone" if plan.style == &"townhouse" else trim)
	sink.box(frame, Vector3(u, sill - 0.07, 0.11), Vector3(w + 0.28, 0.1, 0.22), &"limestone")
	if not plan.detail_rules.is_empty():
		return # DetailRules decides about shutters and flower boxes.
	if plan.style == &"cottage" or plan.style == &"shop":
		var room := face_room(u, w)
		if room > 0.3:
			var leaf := minf(0.34, room - 0.04)
			for side: float in [-1.0, 1.0]:
				var at := u + side * (w * 0.5 + 0.07 + leaf * 0.5)
				sink.box(frame, Vector3(at, sill + h * 0.5, 0.045), Vector3(leaf, h + 0.06, 0.07), plan.accent)
				for slat in 3:
					sink.box(frame, Vector3(at, sill + h * (0.22 + 0.28 * slat), 0.085), Vector3(leaf - 0.08, 0.04, 0.02), trim)
		if roll % 5 < 2:
			add_flower_box(sink, frame, u, sill - 0.2, w, roll)
	elif level > 0 and plan.style == &"townhouse" and roll % 6 == 0:
		add_flower_box(sink, frame, u, sill - 0.2, w, roll)


## Free wall on each side of a window of width `w` centred at `u` on a face 2u wide.
static func face_room(u: float, w: float) -> float:
	return u - w * 0.5 - 0.12


static func add_flower_box(sink: RefCounted, frame: Transform3D, u: float, y: float, w: float, roll: int) -> void:
	sink.box(frame, Vector3(u, y, 0.14), Vector3(w + 0.1, 0.18, 0.24), &"timber")
	var bloom: StringName = &"flower_pink" if roll % 2 == 0 else &"flower_yellow"
	var count := 5
	for i in count:
		var at := u - w * 0.5 + w * (i + 0.5) / count
		sink.blob(frame * Vector3(at, y + 0.13, 0.15), Vector3(0.12, 0.1, 0.1), &"leaf", i * 1.7)
		if i % 2 == roll % 2:
			sink.blob(frame * Vector3(at + 0.02, y + 0.21, 0.2), Vector3.ONE * 0.065, bloom, i)


## A half disc of glass with a stone ring, sitting on `y`.
static func add_fan(sink: RefCounted, frame: Transform3D, u: float, y: float, radius: float,
		glass: StringName, ring: StringName) -> void:
	const STEPS := 8
	var normal := frame.basis.z
	for i in STEPS:
		var a := PI * i / STEPS
		var b := PI * (i + 1) / STEPS
		var p := Vector3(cos(a), sin(a), 0)
		var q := Vector3(cos(b), sin(b), 0)
		var centre := Vector3(u, y, 0.02)
		sink.tri(frame * centre, frame * (centre + p * radius), frame * (centre + q * radius), normal, glass)
		var lift := Vector3(0, 0, 0.09)
		var outer := radius + 0.16
		sink.quad(frame * (centre + p * radius + lift), frame * (centre + p * outer + lift),
			frame * (centre + q * outer + lift), frame * (centre + q * radius + lift), normal, ring)
		sink.quad(frame * (centre + p * outer), frame * (centre + q * outer),
			frame * (centre + q * outer + lift), frame * (centre + p * outer + lift),
			frame.basis * ((p + q) * 0.5), ring)


static func _arch_window(plan: BlockPlan, sink: RefCounted, frame: Transform3D, u: float, sill: float,
		w: float, h: float, glass: StringName) -> void:
	var trim := _trim_of(plan)
	var spring := h - w * 0.5
	if spring < 0.4:
		_pane(sink, frame, u, sill, w, h, glass, trim, 2, 2)
		return
	_pane(sink, frame, u, sill, w, spring, glass, trim, 2, 2)
	add_fan(sink, frame, u, sill + spring, w * 0.5, glass, &"limestone" if plan.style != &"industrial" else &"paint_brick")
	sink.box(frame, Vector3(u, sill + spring + w * 0.25, 0.045), Vector3(0.055, w * 0.5, 0.05), trim)
	sink.box(frame, Vector3(u, sill - 0.07, 0.11), Vector3(w + 0.28, 0.1, 0.22), &"limestone")
	sink.box(frame, Vector3(u, sill + h + 0.14, 0.08), Vector3(0.22, 0.3, 0.14), &"limestone")


static func _tall_window(plan: BlockPlan, sink: RefCounted, frame: Transform3D, u: float, sill: float,
		w: float, h: float, glass: StringName) -> void:
	var trim := _trim_of(plan)
	_pane(sink, frame, u, sill, w, h, glass, trim, 2, 1 if plan.style == &"modern" else 3)
	sink.box(frame, Vector3(u, sill - 0.07, 0.09), Vector3(w + 0.24, 0.1, 0.18), trim)


static func _round_window(plan: BlockPlan, sink: RefCounted, frame: Transform3D, u: float, y: float,
		radius: float, glass: StringName) -> void:
	var trim := _trim_of(plan)
	add_fan(sink, frame, u, y, radius, glass, trim)
	# The lower half is the same fan hung upside down.
	var flip := frame * Transform3D(Basis.from_scale(Vector3(1, -1, 1)), Vector3(0, y * 2.0, 0))
	add_fan(sink, flip, u, y, radius, glass, trim)
	sink.box(frame, Vector3(u, y, 0.045), Vector3(0.05, radius * 2.0, 0.05), trim)
	sink.box(frame, Vector3(u, y, 0.045), Vector3(radius * 2.0, 0.05, 0.05), trim)


static func _balcony(plan: BlockPlan, sink: RefCounted, frame: Transform3D, u: float, w: float, h: float,
		width: float, roll: int, bare: bool = false) -> void:
	var trim := _trim_of(plan)
	_pane(sink, frame, u, 0.04, w, h, &"glazing", trim, 2, 1)
	if bare:
		return # A bigger one stands here.
	var span := width - 0.24
	var rail: StringName = &"trim"
	sink.box(frame, Vector3(u, -0.02, 0.42), Vector3(span, 0.14, 0.86), &"limestone")
	for side: float in [-1.0, 1.0]:
		sink.box(frame, Vector3(u + side * (span * 0.5 - 0.15), -0.22, 0.14), Vector3(0.12, 0.28, 0.28), &"limestone")
		sink.box(frame, Vector3(u + side * (span * 0.5 - 0.03), 0.95, 0.43), Vector3(0.05, 0.05, 0.84), rail)
	sink.box(frame, Vector3(u, 0.97, 0.83), Vector3(span, 0.07, 0.07), rail, true)
	var posts := maxi(4, int(span / 0.24))
	for i in posts + 1:
		var at := u - span * 0.5 + 0.03 + (span - 0.06) * i / posts
		sink.box(frame, Vector3(at, 0.5, 0.83), Vector3(0.035, 0.92, 0.035), rail, true)
	if roll % 2 == 0 and plan.detail_rules.is_empty():
		var pot := u - span * 0.5 + 0.28
		sink.box(frame, Vector3(pot, 0.2, 0.62), Vector3(0.24, 0.3, 0.24), &"terracotta", true)
		sink.blob(frame * Vector3(pot, 0.5, 0.62), Vector3(0.22, 0.24, 0.22), &"leaf")


## Striped fabric canopy from `top` at the wall down and out to `reach`.
static func add_awning(plan: BlockPlan, sink: RefCounted, frame: Transform3D, u0: float, u1: float,
		top: float, reach: float) -> void:
	var stripes := maxi(3, roundi((u1 - u0) / 0.28))
	var normal := (frame.basis.z * 0.45 + Vector3.UP).normalized()
	var drop := reach * 0.42
	for i in stripes:
		var a := u0 + (u1 - u0) * i / stripes
		var b := u0 + (u1 - u0) * (i + 1) / stripes
		var material: StringName = plan.accent if i % 2 == 0 else &"cream"
		var p := frame * Vector3(a, top, 0.02)
		var q := frame * Vector3(b, top, 0.02)
		var r := frame * Vector3(b, top - drop, reach)
		var s := frame * Vector3(a, top - drop, reach)
		sink.quad(p, q, r, s, normal, material)
		sink.quad(p, q, r, s, -normal, material)
		sink.face(frame, a, b, top - drop - 0.14, top - drop, reach, material)


static func _door(plan: BlockPlan, sink: RefCounted, frame: Transform3D, u: float, w: float, h: float, level: int, bare: bool = false) -> void:
	var trim := _trim_of(plan)
	sink.face(frame, u - w * 0.5, u + w * 0.5, 0.0, h, 0.025, plan.accent)
	for side: float in [-1.0, 1.0]:
		sink.box(frame, Vector3(u + side * (w * 0.5 + 0.06), h * 0.5, 0.06), Vector3(0.14, h, 0.14), trim)
	sink.box(frame, Vector3(u, h + 0.06, 0.06), Vector3(w + 0.26, 0.14, 0.14), trim)
	# Upper light and two sunk panels.
	sink.face(frame, u - w * 0.3, u + w * 0.3, h * 0.62, h * 0.86, 0.035, &"window_warm")
	sink.box(frame, Vector3(u, h * 0.74, 0.045), Vector3(0.04, h * 0.24, 0.03), trim)
	for i in 2:
		sink.box(frame, Vector3(u, h * (0.16 + 0.24 * i), 0.035), Vector3(w * 0.62, h * 0.17, 0.025), plan.accent)
	sink.box(frame, Vector3(u + w * 0.34, h * 0.47, 0.07), Vector3(0.07, 0.07, 0.07), &"bronze")
	if level == 0 and not bare:
		sink.box(frame, Vector3(u, 0.07, 0.3), Vector3(w + 0.55, 0.14, 0.62), &"stone")
		sink.box(frame, Vector3(u, 0.03, 0.72), Vector3(w + 0.25, 0.06, 0.28), &"stone")
		for side: float in ([-1.0, 1.0] if plan.detail_rules.is_empty() else []):
			var pot := u + side * (w * 0.5 + 0.34)
			sink.box(frame, Vector3(pot, 0.2, 0.2), Vector3(0.28, 0.38, 0.28), &"terracotta")
			sink.blob(frame * Vector3(pot, 0.58, 0.22), Vector3(0.2, 0.27, 0.2), &"leaf", side)
	if plan.detail_rules.is_empty():
		# A lantern beside the door.
		var lamp := u + w * 0.5 + 0.27
		sink.box(frame, Vector3(lamp, h * 0.86, 0.1), Vector3(0.13, 0.2, 0.13), &"lamp_glow")
		sink.box(frame, Vector3(lamp, h * 0.86 + 0.14, 0.1), Vector3(0.19, 0.07, 0.19), &"trim")
	if bare:
		return
	match plan.style:
		&"cottage":
			var rise := 0.36
			var half := w * 0.5 + 0.28
			var eave := h + 0.22
			var apex := eave + rise
			for side: float in [-1.0, 1.0]:
				var a := frame * Vector3(u + side * half, eave, 0.0)
				var b := frame * Vector3(u, apex, 0.0)
				var c := frame * Vector3(u, apex, 0.62)
				var d := frame * Vector3(u + side * half, eave, 0.62)
				var normal := (frame.basis.x * side * rise + Vector3.UP * half).normalized()
				sink.quad(a, b, c, d, normal, plan.roof_color)
				sink.quad(a, b, c, d, -normal, &"timber")
				sink.box(frame, Vector3(u + side * (half - 0.12), eave - 0.18, 0.18), Vector3(0.08, 0.32, 0.36), trim)
			sink.tri(frame * Vector3(u - half, eave, 0.56), frame * Vector3(u + half, eave, 0.56),
				frame * Vector3(u, apex, 0.56), frame.basis.z, trim)
		&"townhouse":
			add_fan(sink, frame, u, h + 0.13, w * 0.5, &"window_warm", &"limestone")
		&"modern":
			sink.box(frame, Vector3(u, h + 0.3, 0.36), Vector3(w + 0.8, 0.1, 0.74), trim)
		&"shop":
			add_awning(plan, sink, frame, u - w * 0.5 - 0.25, u + w * 0.5 + 0.25, h + 0.42, 0.7)
		_:
			sink.box(frame, Vector3(u, h + 0.24, 0.3), Vector3(w + 0.55, 0.08, 0.6), &"zinc")


static func _shop(plan: BlockPlan, sink: RefCounted, frame: Transform3D, width: float, height: float, roll: int) -> void:
	var trim := _trim_of(plan)
	var u := width * 0.5
	var w := width - 0.4
	var top := minf(2.4, height - 0.55)
	sink.box(frame, Vector3(u, 0.24, 0.05), Vector3(width - 0.12, 0.48, 0.1), plan.accent)
	_pane(sink, frame, u, 0.5, w, top - 0.5, &"window_warm" if roll % 3 == 0 else &"glazing", trim,
		maxi(2, roundi(w / 0.75)), 1)
	sink.box(frame, Vector3(u, top - 0.34, 0.06), Vector3(w, 0.06, 0.05), trim)
	for side: float in [-1.0, 1.0]:
		sink.box(frame, Vector3(u + side * (u - 0.1), (top + 0.1) * 0.5, 0.06), Vector3(0.18, top + 0.1, 0.12), plan.accent)
	# Fascia board with simple lettering blocks.
	var fascia := minf(top + 0.3, height - 0.22)
	sink.box(frame, Vector3(u, fascia, 0.07), Vector3(width - 0.08, 0.36, 0.14), plan.accent)
	var letters := 4 + roll % 3
	for i in letters:
		var at := u + (i - (letters - 1) * 0.5) * 0.2
		sink.box(frame, Vector3(at, fascia, 0.15), Vector3(0.11, 0.12 + 0.05 * ((roll >> i) & 1), 0.02), &"cream")
	add_awning(plan, sink, frame, 0.14, width - 0.14, top + 0.08, 0.85)


# --- porches and arches --------------------------------------------------------


## Top of the highest block below `cell` in its column, or the ground.
static func _support_height(plan: BlockPlan, x: int, z: int, below: int) -> float:
	for y in range(below - 1, -1, -1):
		if plan.has(Vector3i(x, y, z)):
			return plan.level_base(y + 1)
	return 0.0


## A block with nothing under it gets a soffit, posts and arches.
static func _underside(plan: BlockPlan, sink: RefCounted, origin: Vector2, cell: Vector3i) -> void:
	var r := plan.rect_of(cell.x, cell.z)
	var base := plan.level_base(cell.y)
	var a := Vector3(r.position.x - origin.x, base, r.position.y - origin.y)
	var b := a + Vector3(r.size.x, 0, 0)
	var c := a + Vector3(r.size.x, 0, r.size.y)
	var d := a + Vector3(0, 0, r.size.y)
	var trim := _trim_of(plan)
	sink.quad(a, b, c, d, Vector3.DOWN, trim)
	var lower := cell.y - 1
	for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
		var step := Vector2i(corner.x * 2 - 1, corner.y * 2 - 1)
		var wall_here := false
		# A corner that touches a block on the storey below already stands on a wall.
		for offset: Vector2i in [Vector2i(step.x, 0), Vector2i(0, step.y), step]:
			if plan.has(Vector3i(cell.x + offset.x, lower, cell.z + offset.y)):
				wall_here = true
		# Neighbouring floating blocks share a corner: only one of them draws the post.
		for offset: Vector2i in [Vector2i(step.x, 0), Vector2i(0, step.y), step]:
			var other := Vector3i(cell.x + offset.x, cell.y, cell.z + offset.y)
			if plan.has(other) and not plan.has(other + Vector3i.DOWN) and other < cell:
				wall_here = true
		if wall_here:
			continue
		var foot := _support_height(plan, cell.x, cell.z, cell.y)
		var x := r.position.x - origin.x + corner.x * r.size.x - step.x * 0.11
		var z := r.position.y - origin.y + corner.y * r.size.y - step.y * 0.11
		var post := Transform3D(Basis.IDENTITY, Vector3(x, foot, z))
		var tall := base - foot
		sink.box(post, Vector3(0, tall * 0.5, 0), Vector3(0.18, tall, 0.18), trim, true)
		sink.box(post, Vector3(0, 0.12, 0), Vector3(0.3, 0.24, 0.3), &"stone", true)
		sink.box(post, Vector3(0, tall - 0.08, 0), Vector3(0.28, 0.16, 0.28), trim, true)
	for dir in 4:
		var offset := BlockPlan.DIRS[dir]
		if not plan.exposed(cell, dir) or plan.has(Vector3i(cell.x + offset.x, lower, cell.z + offset.y)):
			continue
		var frame := wall_frame(plan, origin, cell, dir)
		var width := face_width(plan, cell, dir)
		var drop := minf(0.75, width * 0.4)
		const STEPS := 10
		var paint := plan.wall_material_of(cell)
		for i in STEPS:
			var t0 := float(i) / STEPS * 2.0 - 1.0
			var t1 := float(i + 1) / STEPS * 2.0 - 1.0
			var u0 := width * float(i) / STEPS
			var u1 := width * float(i + 1) / STEPS
			var y0 := -drop * (1.0 - sqrt(maxf(0.0, 1.0 - t0 * t0)))
			var y1 := -drop * (1.0 - sqrt(maxf(0.0, 1.0 - t1 * t1)))
			var p := frame * Vector3(u0, y0, 0.0)
			var q := frame * Vector3(u1, y1, 0.0)
			var s := frame * Vector3(u1, 0.0, 0.0)
			var t := frame * Vector3(u0, 0.0, 0.0)
			sink.quad(p, q, s, t, frame.basis.z, paint)
			sink.quad(p, q, s, t, -frame.basis.z, paint)
			var deep := frame.basis.z * -0.18
			sink.quad(p, q, q + deep, p + deep, Vector3.DOWN, trim)


# --- roofs --------------------------------------------------------------------


static func _roofs(plan: BlockPlan, sink: RefCounted, origin: Vector2) -> void:
	var groups: Dictionary = {}
	var keys := plan.cells.keys()
	keys.sort()
	for cell: Vector3i in keys:
		if plan.has(cell + Vector3i.UP):
			continue
		var key := "%02d|%s|%s" % [cell.y, plan.roof_of(cell), plan.roof_color_of(cell)]
		if not groups.has(key):
			groups[key] = {"level": cell.y, "kind": plan.roof_of(cell), "color": plan.roof_color_of(cell), "set": {}}
		groups[key]["set"][Vector2i(cell.x, cell.z)] = true
	for key in groups:
		var group: Dictionary = groups[key]
		if group["kind"] in BlockPlan.PITCHED:
			var rects := maximal_rects(group["set"])
			var largest := 0
			for rect in rects:
				largest = maxi(largest, rect.get_area())
			var dressed := false
			for rect in rects:
				var main: bool = not dressed and rect.get_area() == largest
				dressed = dressed or main
				_pitched(plan, sink, origin, rect, group, main)
		else:
			_level_roof(plan, sink, origin, group)


## One roof per mass over whatever part of its top is open, so each keeps its own
## shape, pitch and gable faces; overlapping roofs resolve L and T joins.
static func _mass_roofs(plan: BlockPlan, sink: RefCounted, origin: Vector2, own: Array) -> void:
	for mass in plan.masses:
		if mass["shape"] == "tower":
			continue
		if mass.has("cuts"):
			_wear(plan, mass, own)
			if sink.recording:
				sink.mark(&"floor", owner_of(mass), Transform3D(Basis.IDENTITY, Vector3(float(mass["x"]), -1.0, float(mass["z"]))))
			_cut_floors(plan, sink, origin, mass)
		var level := mini(int(mass["base"]) + int(mass["floors"]), BlockPlan.MAX_LEVELS) - 1
		var span := plan.mass_cells(mass)
		var members: Dictionary = {}
		for x in range(span[0], span[1] + 1):
			for z in range(span[2], span[3] + 1):
				var cell := Vector3i(x, level, z)
				if plan.has(cell) and not plan.has(cell + Vector3i.UP):
					members[Vector2i(x, z)] = true
		if members.is_empty():
			continue
		_wear(plan, mass, own)
		_mark_roof(plan, sink, origin, mass, level)
		if plan.is_styled(mass):
			StyledRoofs.roof(plan, sink, origin, mass, level, members)
			continue
		var group := {
			"level": level, "kind": StringName(mass["roof"]), "color": StringName(mass["roof_color"]),
			"set": members, "pitch": tan(deg_to_rad(float(mass["pitch"]))), "gables": int(mass["gables"]),
		}
		if group["kind"] in BlockPlan.PITCHED:
			var rects := maximal_rects(members)
			var largest := 0
			for rect in rects:
				largest = maxi(largest, rect.get_area())
			var dressed := false
			for rect in rects:
				var main: bool = not dressed and rect.get_area() == largest
				dressed = dressed or main
				_pitched(plan, sink, origin, rect, group, main)
		else:
			_level_roof(plan, sink, origin, group)


## The floors that setbacks open to the sky: a terrace unless something else was chosen.
static func _cut_floors(plan: BlockPlan, sink: RefCounted, origin: Vector2, mass: Dictionary) -> void:
	var groups: Dictionary = {}
	for box in BlockPlan.Cuts.boxes(mass):
		var level := int(box["base"]) - 1
		if level < int(mass["base"]):
			continue
		var key := [level, box["roof"]]
		var span := plan.mass_cells(box)
		for x in range(span[0], span[1] + 1):
			for z in range(span[2], span[3] + 1):
				var cell := Vector3i(x, level, z)
				if plan.has(cell) and not plan.has(cell + Vector3i.UP) and is_same(plan.mass_of(cell), mass):
					if not groups.has(key):
						groups[key] = {}
					groups[key][Vector2i(x, z)] = true
	for key: Array in groups:
		if not plan.is_styled(mass):
			_level_roof(plan, sink, origin, {"level": key[0], "kind": key[1], "color": StringName(mass["roof_color"]), "set": groups[key]})
			continue
		var look := plan.look_of(mass)
		var was := [look["roof"], look["drainage"]]
		look["roof"] = key[1]
		look["drainage"] = false # The pipes of the main roof do.
		StyledRoofs.roof(plan, sink, origin, mass, key[0], groups[key])
		look["roof"] = was[0]
		look["drainage"] = was[1]


## Every rectangle of cells that fits the set and cannot grow. Overlapping pitched
## roofs over them resolve any shape, L and T included.
static func maximal_rects(cells: Dictionary) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	var keys := cells.keys()
	keys.sort()
	for start: Vector2i in keys:
		var width := 1000
		var z := start.y
		while cells.has(Vector2i(start.x, z)):
			var run := 1
			while run < width and cells.has(Vector2i(start.x + run, z)):
				run += 1
			width = mini(width, run)
			var rect := Rect2i(start.x, start.y, width, z - start.y + 1)
			if not _can_grow(cells, rect):
				out.append(rect)
			z += 1
	return out


static func _can_grow(cells: Dictionary, rect: Rect2i) -> bool:
	for grown: Rect2i in [
		rect.grow_side(SIDE_LEFT, 1), rect.grow_side(SIDE_RIGHT, 1),
		rect.grow_side(SIDE_TOP, 1), rect.grow_side(SIDE_BOTTOM, 1),
	]:
		var full := true
		for x in range(grown.position.x, grown.end.x):
			for z in range(grown.position.y, grown.end.y):
				if not cells.has(Vector2i(x, z)):
					full = false
					break
			if not full:
				break
		if full:
			return true
	return false


## What lies beyond one side of a roof rectangle: {open, abut, covered}.
static func roof_side(plan: BlockPlan, rect: Rect2i, dir: int, level: int, group: Dictionary) -> Dictionary:
	var outside: Array[Vector2i] = []
	if dir % 2 == 0:
		var z := rect.position.y - 1 if dir == 0 else rect.end.y
		for x in range(rect.position.x, rect.end.x):
			outside.append(Vector2i(x, z))
	else:
		var x := rect.end.x if dir == 1 else rect.position.x - 1
		for z in range(rect.position.y, rect.end.y):
			outside.append(Vector2i(x, z))
	var used := 0
	var covered := 0
	for column in outside:
		if plan.has(Vector3i(column.x, level, column.y)):
			used += 1
		if group.has(column):
			covered += 1
	return {
		"open": used == 0,
		"abut": used == outside.size() and covered == 0,
		"covered": covered == outside.size(),
	}


## A roof plane in courses: each row lifts slightly at its lower edge, so tiles
## catch the light. `a`-`b` is the eave, `d`-`c` the top, in matching order.
static func _slope(sink: RefCounted, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: StringName) -> void:
	var normal := (b - a).cross(d - a)
	if normal.length_squared() < 0.000001:
		normal = (c - a).cross(d - a)
	if normal.y < 0.0:
		normal = -normal
	normal = normal.normalized()
	var rows := clampi(roundi(((d - a).length() + (c - b).length()) * 0.5 / 0.42), 1, 14)
	for i in rows:
		var t0 := float(i) / rows
		var t1 := float(i + 1) / rows
		var lift := normal * 0.045
		var p := a.lerp(d, t0) + lift
		var q := b.lerp(c, t0) + lift
		var r := b.lerp(c, t1)
		var s := a.lerp(d, t1)
		sink.quad(p, q, r, s, normal, color)
		sink.quad(p - lift, q - lift, q, p, (a - d).normalized() + normal * 0.2, color)
	sink.quad(a, b, c, d, -normal, &"timber")


## A board from `a` to `b`, `thick` deep, hanging below the line.
static func add_board(sink: RefCounted, a: Vector3, b: Vector3, thick: float, material: StringName) -> void:
	var along := b - a
	if along.length() < 0.01:
		return
	var x := along.normalized()
	var side := x.cross(Vector3.UP).normalized()
	if side.length() < 0.5:
		return
	var frame := Transform3D(Basis(x, side.cross(x), side), (a + b) * 0.5)
	sink.box(frame, Vector3(0, -thick * 0.5, 0), Vector3(along.length(), thick, 0.09), material, true)


static func _pitched(plan: BlockPlan, sink: RefCounted, origin: Vector2, rect: Rect2i, group: Dictionary, main: bool) -> void:
	var level: int = group["level"]
	var kind: StringName = group["kind"]
	var color: StringName = group["color"]
	var members: Dictionary = group["set"]
	var x0 := BlockPlan.line(plan.xs, rect.position.x) - origin.x
	var x1 := BlockPlan.line(plan.xs, rect.end.x) - origin.x
	var z0 := BlockPlan.line(plan.zs, rect.position.y) - origin.y
	var z1 := BlockPlan.line(plan.zs, rect.end.y) - origin.y
	var y := plan.level_base(level + 1)
	var slope: float = group.get("pitch", PITCH)
	var gables: int = group.get("gables", BlockMass.GABLES_AUTO)
	var along_x := (x1 - x0) >= (z1 - z0)
	if gables >= 0:
		# The ridge runs between the faces the player gave gables to.
		var front_back := gables & 5 != 0
		var sides_too := gables & 10 != 0
		if front_back != sides_too:
			along_x = sides_too
	var a0 := x0 if along_x else z0
	var a1 := x1 if along_x else z1
	var b0 := z0 if along_x else x0
	var b1 := z1 if along_x else x1
	var point := func(a: float, b: float, h: float) -> Vector3:
		return Vector3(a, h, b) if along_x else Vector3(b, h, a)
	var dirs := [3, 1, 0, 2] if along_x else [0, 2, 3, 1]  # a-min, a-max, b-min, b-max
	var sides: Array[Dictionary] = []
	for dir: int in dirs:
		sides.append(roof_side(plan, rect, dir, level, members))
	var over: Array[float] = []
	for side in sides:
		over.append(OVERHANG if side["open"] else 0.0)
	var half := (b1 - b0) * 0.5
	var mid := (b0 + b1) * 0.5
	var trim := _trim_of(plan)
	var end_paint := plan.wall_material_of(Vector3i(rect.position.x, level, rect.position.y))

	# One long side against a taller wall: a lean-to rising into it.
	if kind != &"mansard" and gables < 0 and sides[2]["abut"] != sides[3]["abut"]:
		var high_is_b1: bool = sides[3]["abut"]
		var low := b0 if high_is_b1 else b1
		var high := b1 if high_is_b1 else b0
		var out := -1.0 if high_is_b1 else 1.0
		var reach: float = over[2] if high_is_b1 else over[3]
		var rise := minf((b1 - b0) * slope * 0.6, 2.4 * maxf(1.0, slope / PITCH))
		var drop := reach * rise / (b1 - b0)
		var e0: Vector3 = point.call(a0 - over[0], low + out * reach, y - drop)
		var e1: Vector3 = point.call(a1 + over[1], low + out * reach, y - drop)
		var t1: Vector3 = point.call(a1 + over[1], high, y + rise)
		var t0: Vector3 = point.call(a0 - over[0], high, y + rise)
		_slope(sink, e0, e1, t1, t0, color)
		add_board(sink, e0, e1, 0.14, trim)
		for i in 2:
			if sides[i]["abut"] or sides[i]["covered"]:
				continue
			var a := a0 if i == 0 else a1
			var normal: Vector3 = point.call(-1.0 if i == 0 else 1.0, 0.0, 0.0)
			sink.tri(point.call(a, low, y), point.call(a, high, y), point.call(a, high, y + rise), normal, end_paint)
		return

	if kind == &"mansard":
		var step := minf(0.55, half * 0.45)
		var knee := y + 1.35
		var crown := knee + minf((half - step) * 0.35, 0.8)
		var lip := 0.18
		var outer_a0: float = a0 - (lip if over[0] > 0.0 else 0.0)
		var outer_a1: float = a1 + (lip if over[1] > 0.0 else 0.0)
		var outer_b0: float = b0 - (lip if over[2] > 0.0 else 0.0)
		var outer_b1: float = b1 + (lip if over[3] > 0.0 else 0.0)
		var lower := [
			point.call(outer_a0, outer_b0, y), point.call(outer_a1, outer_b0, y),
			point.call(outer_a1, outer_b1, y), point.call(outer_a0, outer_b1, y),
		]
		var upper := [
			point.call(a0 + step, b0 + step, knee), point.call(a1 - step, b0 + step, knee),
			point.call(a1 - step, b1 - step, knee), point.call(a0 + step, b1 - step, knee),
		]
		for i in 4:
			_slope(sink, lower[i], lower[(i + 1) % 4], upper[(i + 1) % 4], upper[i], color)
			add_board(sink, lower[i], lower[(i + 1) % 4], 0.12, trim)
			add_board(sink, upper[i] + Vector3.UP * 0.08, upper[(i + 1) % 4] + Vector3.UP * 0.08, 0.1, &"zinc")
		add_hip(sink, point, a0 + step, a1 - step, b0 + step, b1 - step, knee, crown, color)
		if main:
			# Dormers along the front slope, one to a bay.
			var bays := maxi(1, floori((a1 - a0) / 2.4))
			for i in bays:
				var at := a0 + (a1 - a0) * (i + 0.5) / bays
				_dormer(plan, sink, point, at, b0, y + 0.25, color, -1.0)
		return

	var rise := minf(half * slope, MAX_RISE * maxf(1.0, slope / PITCH))
	var run := rise / slope  # distance from each eave to the top line
	# Each end of the ridge is either a gable wall or hipped down to the eaves.
	var gabled: Array[bool] = []
	for i in 2:
		gabled.append(kind != &"hip" and (gables < 0 or gables & (1 << dirs[i]) != 0))
	var top := y + rise
	var from := a0 - over[0]
	var to := a1 + over[1]
	var inset := minf(run, (a1 - a0) * 0.5)
	if not gabled[0] or not gabled[1]:
		top = y + minf(rise, inset * slope)
		run = (top - y) / slope
	var near := b0 + run
	var far := b1 - run
	var lean := float(plan.mass_of(Vector3i(rect.position.x, level, rect.position.y)).get("lean", 0.0)) * (b1 - b0) * 0.3
	near = clampf(near + lean, b0, b1)
	far = clampf(far + lean, b0, b1)
	var ridge0 := from if gabled[0] else a0 + inset
	var ridge1 := to if gabled[1] else a1 - inset
	var e0: Vector3 = point.call(from, b0 - over[2], y - over[2] * slope)
	var e1: Vector3 = point.call(to, b0 - over[2], y - over[2] * slope)
	var e2: Vector3 = point.call(to, b1 + over[3], y - over[3] * slope)
	var e3: Vector3 = point.call(from, b1 + over[3], y - over[3] * slope)
	var r0: Vector3 = point.call(ridge0, near, top)
	var r1: Vector3 = point.call(ridge1, near, top)
	var r2: Vector3 = point.call(ridge1, far, top)
	var r3: Vector3 = point.call(ridge0, far, top)
	_slope(sink, e0, e1, r1, r0, color)
	_slope(sink, e2, e3, r3, r2, color)
	add_board(sink, e0, e1, 0.14, trim)
	add_board(sink, e3, e2, 0.14, trim)
	if far - near > 0.05 and ridge1 - ridge0 > 0.05:
		sink.quad(r0, r1, r2, r3, Vector3.UP, color)
	add_board(sink, r0 + Vector3.UP * 0.13, r1 + Vector3.UP * 0.13, 0.14, color)
	if far - near > 0.05:
		add_board(sink, r3 + Vector3.UP * 0.13, r2 + Vector3.UP * 0.13, 0.14, color)
	for i in 2:
		if not gabled[i]:
			var low_near := e0 if i == 0 else e2
			var low_far := e3 if i == 0 else e1
			var high_near := r0 if i == 0 else r2
			var high_far := r3 if i == 0 else r1
			_slope(sink, low_far, low_near, high_near, high_far, color)
			add_board(sink, low_far, low_near, 0.12, trim)
			add_board(sink, low_near + Vector3.UP * 0.08, high_near + Vector3.UP * 0.1, 0.1, color)
			add_board(sink, low_far + Vector3.UP * 0.08, high_far + Vector3.UP * 0.1, 0.1, color)
			continue
		if sides[i]["abut"] or sides[i]["covered"]:
			continue
		var a := a0 if i == 0 else a1
		var edge := from if i == 0 else to
		var normal: Vector3 = point.call(-1.0 if i == 0 else 1.0, 0.0, 0.0)
		var left: Vector3 = point.call(a, b0, y)
		var right: Vector3 = point.call(a, b1, y)
		var upper_right: Vector3 = point.call(a, far, top)
		var upper_left: Vector3 = point.call(a, near, top)
		sink.tri(left, right, upper_right, normal, end_paint)
		sink.tri(left, upper_right, upper_left, normal, end_paint)
		# Barge boards along the rake and a loft window in a tall gable.
		add_board(sink, point.call(edge, b0 - over[2], y - over[2] * slope + 0.06), point.call(edge, near, top + 0.06), 0.15, trim)
		add_board(sink, point.call(edge, far, top + 0.06), point.call(edge, b1 + over[3], y - over[3] * slope + 0.06), 0.15, trim)
		if top - y > 1.5:
			var frame := Transform3D(Basis(normal.cross(Vector3.UP), Vector3.UP, normal),
				point.call(a, mid, y))
			_round_window(plan, sink, frame, 0.0, (top - y) * 0.38, 0.3, &"window_warm")

	if main and (plan.style == &"cottage" or plan.style == &"townhouse") and rect.get_area() >= 4:
		var at := lerpf(a0, a1, 0.22 if (plan.seed_value % 2) == 0 else 0.78)
		var across := mid + half * 0.42
		var surface := y + minf(top - y, (b1 - across) * slope)
		var chimney := Transform3D(Basis.IDENTITY, point.call(at, across, surface - 0.3))
		sink.box(chimney, Vector3(0, 0.75, 0), Vector3(0.55, 1.5, 0.55), &"paint_brick", true)
		sink.box(chimney, Vector3(0, 1.55, 0), Vector3(0.72, 0.14, 0.72), &"limestone", true)
		for side: float in [-0.13, 0.13]:
			sink.box(chimney, Vector3(side, 1.76, 0), Vector3(0.17, 0.28, 0.17), &"terracotta", true)


static func add_hip(sink: RefCounted, point: Callable, a0: float, a1: float, b0: float, b1: float,
		low: float, high: float, color: StringName) -> void:
	var half := minf((a1 - a0) * 0.5, (b1 - b0) * 0.5)
	if half <= 0.05 or high - low < 0.02:
		sink.quad(point.call(a0, b0, low), point.call(a1, b0, low), point.call(a1, b1, low),
			point.call(a0, b1, low), Vector3.UP, color)
		return
	var lower := [
		point.call(a0, b0, low), point.call(a1, b0, low), point.call(a1, b1, low), point.call(a0, b1, low),
	]
	var upper := [
		point.call(a0 + half, b0 + half, high), point.call(a1 - half, b0 + half, high),
		point.call(a1 - half, b1 - half, high), point.call(a0 + half, b1 - half, high),
	]
	for i in 4:
		_slope(sink, lower[i], lower[(i + 1) % 4], upper[(i + 1) % 4], upper[i], color)
	sink.quad(upper[0], upper[1], upper[2], upper[3], Vector3.UP, color)


## A little gabled window standing on a roof slope that faces -b (`face` = -1).
static func _dormer(plan: BlockPlan, sink: RefCounted, point: Callable, a: float, b: float, y: float,
		color: StringName, facing: float) -> void:
	var out: Vector3 = point.call(0.0, facing, 0.0)
	var frame := Transform3D(Basis(out.cross(Vector3.UP), Vector3.UP, out), point.call(a, b, y))
	var trim := _trim_of(plan)
	sink.box(frame, Vector3(0, 0.55, -0.35), Vector3(1.0, 1.1, 0.8), trim)
	sink.face(frame, -0.32, 0.32, 0.18, 0.92, 0.06, &"glazing")
	sink.box(frame, Vector3(0, 0.55, 0.075), Vector3(0.05, 0.76, 0.03), trim)
	sink.box(frame, Vector3(0, 0.14, 0.1), Vector3(0.82, 0.07, 0.12), trim)
	for side: float in [-1.0, 1.0]:
		var p := frame * Vector3(side * 0.62, 1.06, 0.14)
		var q := frame * Vector3(0, 1.45, 0.14)
		var r := frame * Vector3(0, 1.45, -0.85)
		var s := frame * Vector3(side * 0.62, 1.06, -0.85)
		var normal := (frame.basis.x * side * 0.4 + Vector3.UP * 0.62).normalized()
		sink.quad(p, q, r, s, normal, color)
		sink.quad(p, q, r, s, -normal, &"timber")
	sink.tri(frame * Vector3(-0.55, 1.09, 0.06), frame * Vector3(0.55, 1.09, 0.06),
		frame * Vector3(0, 1.42, 0.06), out, trim)


## Parapet, flat and terrace roofs: a deck per cell and an edge on open sides.
static func _level_roof(plan: BlockPlan, sink: RefCounted, origin: Vector2, group: Dictionary) -> void:
	var level: int = group["level"]
	var kind: StringName = group["kind"]
	var members: Dictionary = group["set"]
	var y := plan.level_base(level + 1)
	var trim := _trim_of(plan)
	var deck: StringName = &"timber" if kind == &"terrace" else &"roof"
	for column: Vector2i in members:
		var cell := Vector3i(column.x, level, column.y)
		var r := plan.rect_of(column.x, column.y)
		var a := Vector3(r.position.x - origin.x, y + 0.02, r.position.y - origin.y)
		sink.quad(a, a + Vector3(r.size.x, 0, 0), a + Vector3(r.size.x, 0, r.size.y),
			a + Vector3(0, 0, r.size.y), Vector3.UP, deck)
		for dir in 4:
			var offset := BlockPlan.DIRS[dir]
			if members.has(column + offset):
				continue
			# Where two masses meet on this level there is no edge either.
			if plan.massed and plan.has(Vector3i(column.x + offset.x, level, column.y + offset.y)):
				continue
			# A taller wall needs no edge.
			if plan.has(Vector3i(column.x + offset.x, level + 1, column.y + offset.y)):
				continue
			var frame := wall_frame(plan, origin, cell, dir)
			var height := plan.level_height(level)
			var width := face_width(plan, cell, dir)
			match kind:
				&"parapet":
					sink.box(frame, Vector3(width * 0.5, height + PARAPET_HEIGHT * 0.5, -0.07),
						Vector3(width, PARAPET_HEIGHT, 0.2), plan.wall_material_of(cell), true)
					sink.box(frame, Vector3(width * 0.5, height + PARAPET_HEIGHT + 0.05, -0.05),
						Vector3(width + 0.08, 0.1, 0.32), &"limestone", true)
				&"terrace":
					sink.box(frame, Vector3(width * 0.5, height + 0.95, -0.08), Vector3(width, 0.07, 0.07), &"trim", true)
					var posts := maxi(3, int(width / 0.28))
					for i in posts + 1:
						sink.box(frame, Vector3(width * i / posts, height + 0.48, -0.08), Vector3(0.035, 0.92, 0.035), &"trim", true)
				_:
					sink.box(frame, Vector3(width * 0.5, height + 0.05, -0.02), Vector3(width + 0.1, 0.18, 0.22), trim, true)
		var roll := plan.face_hash(cell, BlockPlan.DIR_UP)
		var centre := Vector3(r.get_center().x - origin.x, y, r.get_center().y - origin.y)
		var at := Transform3D(Basis.IDENTITY, centre)
		if kind == &"terrace":
			match roll % 4:
				0:
					sink.box(at, Vector3(0, 0.22, 0), Vector3(0.9, 0.4, 0.45), &"terracotta", true)
					for i in 3:
						sink.blob(centre + Vector3(-0.3 + 0.3 * i, 0.55, 0), Vector3(0.24, 0.22, 0.22), &"leaf", i * 1.3)
				1:
					sink.box(at, Vector3(0, 1.0, 0), Vector3(0.06, 2.0, 0.06), &"trim", true)
					sink.box(at, Vector3(0, 0.62, 0), Vector3(0.7, 0.07, 0.7), &"paint_white", true)
					for i in 8:
						var p := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 8.0)
						var q := Vector3.RIGHT.rotated(Vector3.UP, TAU * (i + 1) / 8.0)
						var apex := centre + Vector3.UP * 2.25
						var shade: StringName = plan.accent if i % 2 == 0 else &"cream"
						sink.tri(apex, apex + p * 0.95 - Vector3.UP * 0.35, apex + q * 0.95 - Vector3.UP * 0.35,
							(p + q) * 0.3 + Vector3.UP, shade)
						sink.tri(apex, apex + p * 0.95 - Vector3.UP * 0.35, apex + q * 0.95 - Vector3.UP * 0.35,
							Vector3.DOWN, shade)
		elif roll % 5 == 0 and plan.style != &"cottage":
			sink.box(at, Vector3(0, 0.36, 0), Vector3(0.9, 0.7, 0.75), &"limestone", true)
			for i in 3:
				sink.box(at, Vector3(0, 0.2 + i * 0.18, -0.39), Vector3(0.76, 0.07, 0.04), &"trim", true)


# --- towers -------------------------------------------------------------------


## The eight corners of a tower standing in `area`.
static func tower_corners(area: Rect2) -> PackedVector2Array:
	var cut := area.size * 0.2929
	return PackedVector2Array([
		Vector2(area.position.x + cut.x, area.position.y), Vector2(area.end.x - cut.x, area.position.y),
		Vector2(area.end.x, area.position.y + cut.y), Vector2(area.end.x, area.end.y - cut.y),
		Vector2(area.end.x - cut.x, area.end.y), Vector2(area.position.x + cut.x, area.end.y),
		Vector2(area.position.x, area.end.y - cut.y), Vector2(area.position.x, area.position.y + cut.y),
	])


## An eight-sided tower inside the mass's footprint, with a spire unless its roof is level.
static func _tower(plan: BlockPlan, sink: RefCounted, origin: Vector2, mass: Dictionary, door: Vector4i) -> void:
	var area := BlockMass.area(mass)
	area.position -= origin
	var corners := tower_corners(area)
	var base := int(mass["base"])
	var levels := mini(int(mass["floors"]), BlockPlan.MAX_LEVELS - base)
	var span := plan.mass_cells(mass)
	var has_door: bool = door.y == 0 and base == 0 \
		and int(plan.mass_of(Vector3i(door.x, 0, door.z)).get("id", 0)) == int(mass["id"])
	var paint := StringName(mass["paint"])
	if mass["material"] != "paint":
		paint = StringName("%s|%s" % [mass["material"], mass["paint"]])
	var trim := _trim_of(plan)
	var windows := StringName(mass["windows"])
	for step in levels:
		var level := base + step
		var floor_y := plan.level_base(level)
		var height := plan.level_height(level)
		for facet in 8:
			var a := corners[facet]
			var b := corners[(facet + 1) % 8]
			var width := a.distance_to(b)
			var right := Vector3(b.x - a.x, 0.0, b.y - a.y) / width
			var frame := Transform3D(Basis(right, Vector3.UP, right.cross(Vector3.DOWN)), Vector3(a.x, floor_y, a.y))
			if sink.recording:
				sink.mark(&"wall", owner_of(mass), frame, paint)
			sink.face(frame, 0.0, width, 0.0, height, 0.0, paint)
			var detail: StringName = &"blank"
			if facet % 2 == 0:
				detail = &"window" if windows in [&"auto", &"shop", &"balcony"] else windows
			if has_door and level == 0 and facet == door.w * 2:
				detail = &"door"
			var cell := Vector3i(span[0] + facet, level, span[2])
			var own := BlockPlan.Free.tower_row(plan, int(mass["id"]), step, facet)
			if not own.is_empty():
				var value: Dictionary = own["value"]
				var w := minf(float(value["w"]), width - 0.16)
				var h := minf(float(value["h"]), height - float(value["y"]) - 0.15)
				if float(value["y"]) < 0.001:
					detail = &"door"
					_door(plan, sink, frame, width * 0.5, w, h, level, level > 0)
				else:
					detail = &"window"
					_pane(sink, frame, width * 0.5, value["y"], w, h, &"glazing", trim, maxi(1, roundi(w / 0.55)), maxi(1, roundi(h / 0.65)))
					sink.box(frame, Vector3(width * 0.5, float(value["y"]) - 0.07, 0.11), Vector3(w + 0.16, 0.1, 0.2), &"limestone")
			elif detail == &"door" and plan.gen > 0 and BlockPlan.opening_for(detail, width, height).is_empty():
				# The straight wall of a slim tower is just wide enough for a door.
				_door(plan, sink, frame, width * 0.5, width - 0.12, minf(2.3, height - 0.2), 0)
			else:
				_detail(plan, sink, frame, cell, door.w if detail == &"door" else 1, detail, width, height)
			if level == 0 and detail != &"door":
				sink.box(frame, Vector3(width * 0.5, 0.22, 0.03), Vector3(width, 0.44, 0.06), &"stone")
			if step == levels - 1:
				sink.box(frame, Vector3(width * 0.5, height - 0.08, 0.05), Vector3(width + 0.06, 0.16, 0.12), trim)
	var eave := plan.level_base(base + levels)
	_mark_roof(plan, sink, origin, mass, base + levels - 1)
	var middle := area.get_center()
	var kind := StringName(mass["roof"])
	var colour := StringName(mass["roof_color"])
	if kind in BlockPlan.PITCHED:
		var radius := minf(area.size.x, area.size.y) * 0.5
		var apex := Vector3(middle.x, eave + radius * tan(deg_to_rad(float(mass["pitch"]))) * 1.7, middle.y)
		for facet in 8:
			var a := corners[facet] + (corners[facet] - middle).normalized() * OVERHANG
			var b := corners[(facet + 1) % 8] + (corners[(facet + 1) % 8] - middle).normalized() * OVERHANG
			var low_a := Vector3(a.x, eave - 0.12, a.y)
			var low_b := Vector3(b.x, eave - 0.12, b.y)
			_slope(sink, low_a, low_b, apex, apex, colour)
			add_board(sink, low_a, low_b, 0.12, trim)
		sink.box(Transform3D(Basis.IDENTITY, apex), Vector3(0, 0.25, 0), Vector3(0.1, 0.7, 0.1), &"trim", true)
		return
	for facet in 8:
		var a := corners[facet]
		var b := corners[(facet + 1) % 8]
		sink.tri(Vector3(middle.x, eave + 0.02, middle.y), Vector3(a.x, eave + 0.02, a.y),
			Vector3(b.x, eave + 0.02, b.y), Vector3.UP, &"roof")
		var width := a.distance_to(b)
		var right := Vector3(b.x - a.x, 0.0, b.y - a.y) / width
		var frame := Transform3D(Basis(right, Vector3.UP, right.cross(Vector3.DOWN)), Vector3(a.x, eave, a.y))
		var tall := PARAPET_HEIGHT if kind != &"flat" else 0.18
		sink.box(frame, Vector3(width * 0.5, tall * 0.5, -0.07), Vector3(width, tall, 0.2),
			paint if kind == &"parapet" else trim, true)


# --- decor --------------------------------------------------------------------


static func _decor(plan: BlockPlan, sink: RefCounted, origin: Vector2) -> void:
	for i in plan.decor.size():
		var item := plan.decor[i]
		if plan.is_decor_hidden(item):
			continue
		var at := Vector3(float(item["x"]) - origin.x, 0.0, float(item["z"]) - origin.y)
		var turn := int(item.get("turn", 0)) * PI * 0.5
		var frame := Transform3D(Basis(Vector3.UP, turn), at)
		if sink.recording:
			sink.mark(&"decor", "d%s,%s" % [item["x"], item["z"]], frame)
		var key := [&"decor", item["id"], float(item["x"]), float(item["z"]), turn, origin]
		if sink.book != null and sink.book.take(sink, key):
			continue
		var roll := absi(hash(Vector2(float(item["x"]), float(item["z"]))))
		match item["id"]:
			&"tree":
				var tall := 1.5 + (roll % 5) * 0.14
				sink.box(frame, Vector3(0, tall * 0.5, 0), Vector3(0.22, tall, 0.22), &"bark", true)
				sink.blob(at + Vector3(0, tall + 0.6, 0), Vector3(1.0, 0.95, 1.0), &"leaf", roll % 7)
				sink.blob(at + Vector3(0.45, tall + 0.3, 0.2), Vector3(0.65, 0.6, 0.65), &"leaf_dark", roll % 5)
				sink.blob(at + Vector3(-0.3, tall + 1.15, -0.2), Vector3(0.6, 0.55, 0.6), &"leaf", roll % 3)
			&"bush":
				sink.blob(at + Vector3(0, 0.36, 0), Vector3(0.55, 0.45, 0.55), &"leaf_dark", roll % 7)
				sink.blob(at + Vector3(0.35, 0.24, 0.18), Vector3(0.34, 0.3, 0.34), &"leaf", roll % 5)
			&"flowers":
				sink.box(frame, Vector3(0, 0.09, 0), Vector3(1.1, 0.18, 0.6), &"stone", true)
				for k in 8:
					var spot := frame * Vector3(-0.4 + 0.27 * (k % 4), 0.24, -0.13 + 0.26 * (k / 4))
					sink.blob(spot, Vector3(0.14, 0.11, 0.14), &"leaf", k)
					var bloom: StringName = [&"flower_pink", &"flower_yellow", &"paint_white"][(k + roll) % 3]
					sink.blob(spot + Vector3(0, 0.12, 0), Vector3.ONE * 0.08, bloom, k)
			&"lamp":
				sink.box(frame, Vector3(0, 0.12, 0), Vector3(0.3, 0.24, 0.3), &"trim", true)
				sink.box(frame, Vector3(0, 1.35, 0), Vector3(0.09, 2.5, 0.09), &"trim", true)
				sink.box(frame, Vector3(0, 2.75, 0), Vector3(0.28, 0.36, 0.28), &"lamp_glow", true)
				sink.box(frame, Vector3(0, 2.98, 0), Vector3(0.42, 0.1, 0.42), &"trim", true)
			&"bench":
				for k in 3:
					sink.box(frame, Vector3(0, 0.46, -0.16 + 0.16 * k), Vector3(1.3, 0.06, 0.13), &"timber", true)
				for k in 2:
					sink.box(frame, Vector3(0, 0.68 + 0.17 * k, 0.27), Vector3(1.3, 0.12, 0.05), &"timber", true)
				for side: float in [-0.55, 0.55]:
					sink.box(frame, Vector3(side, 0.23, 0), Vector3(0.08, 0.46, 0.42), &"trim", true)
					sink.box(frame, Vector3(side, 0.68, 0.27), Vector3(0.08, 0.44, 0.06), &"trim", true)
			&"fence":
				for k in 2:
					sink.box(frame, Vector3(0, 0.38 + 0.32 * k, 0), Vector3(2.0, 0.07, 0.05), &"paint_white", true)
				for k in 9:
					sink.box(frame, Vector3(-0.96 + 0.24 * k, 0.45, 0.03), Vector3(0.09, 0.9, 0.04), &"paint_white", true)
		if sink.book != null:
			sink.book.done(sink, key)
