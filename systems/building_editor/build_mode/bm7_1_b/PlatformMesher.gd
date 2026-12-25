extends RefCounted
## Build mode BM7.1: draws the solved parts of decks, porches and balconies into the block
## mesher's collector. Boards, rails and posts come from the exterior kit (BM7.2), sloped
## pieces from DetailsMesh.

const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Trellis := preload("res://systems/building_editor/build_mode/bm8_1_b/TrellisMesher.gd")
const Kit := Layout.Rules.Kit
const Finishes := Layout.Rules.Finishes
const Grade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")
## The old lawn lies over the ground and over the tint communities have (CommunityOverlay.FILL_LIFT).
const BANK_LIFT := 0.032
## Styles of rails and skirts whose boards stand.
const UPRIGHT: Array[StringName] = [&"balusters", &"boards"]


## Passes the kit's and DetailsMesh's faces on to a BlockSink.
class Relay:
	extends DetailSurfaceSet
	var sink: RefCounted

	func add_triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, material_id: StringName) -> void:
		sink.tri(a, b, c, normal, material_id)

	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, material_id: StringName) -> void:
		sink.quad(a, b, c, d, normal, material_id)


static func append(plan: BlockPlan, sink: RefCounted, origin: Vector2) -> void:
	for shape in plan.platforms():
		if sink.recording:
			var rects: Array = shape["rects"]
			var spot: Vector2 = (rects[0] as Rect2).position if not rects.is_empty() else Vector2.ZERO
			sink.mark(&"platform", "p%d" % int(shape["id"]), Transform3D(Basis.IDENTITY, Vector3(spot.x, 0.0, spot.y)))
		if sink.book == null:
			draw(shape, sink, origin)
			continue
		# A solved platform says all there is to draw.
		var key := [&"platform", shape, origin]
		if not sink.book.take(sink, key):
			draw(shape, sink, origin)
			sink.book.done(sink, key)
	Trellis.append(plan, sink, origin)
	if sink.recording:
		sink.mark(&"ground", "bank", Transform3D.IDENTITY)
	_bank(plan, sink, origin)


## The old ground behind a high cut: planted earth with a stone edge towards the floor.
static func _bank(plan: BlockPlan, sink: RefCounted, origin: Vector2) -> void:
	var rows: Variant = plan.attachment_ground.get(Grade.BANK)
	if not rows is Array:
		return
	var by := Vector3(-origin.x, 0.0, -origin.y)
	for row: Array in rows:
		var points := PackedVector3Array()
		for i in 4:
			var corner := Vector2(row[0], row[1]) + Grade.CORNERS[i] * Grade.BANK_CELL
			points.append(Vector3(corner.x, float(row[2 + i]) + BANK_LIFT, corner.y) + by)
		sink.quad(points[0], points[1], points[2], points[3], (points[2] - points[0]).cross(points[1] - points[3]).normalized().abs(), BuildingMaterials.LAWN)
	for edge in Grade.bank_edges(plan):
		var a: Vector2 = edge["a"]
		var b: Vector2 = edge["b"]
		var top := maxf(edge["top_a"], edge["top_b"]) + 0.05
		var low: float = edge["low"] - 0.15
		# A corner stone at both ends keeps the edge closed where it turns.
		var room := Rect2(a, Vector2.ZERO).expand(b).grow(0.08)
		sink.box(Transform3D(Basis.IDENTITY, by), Vector3(room.get_center().x, (top + low) * 0.5, room.get_center().y),
			Vector3(room.size.x, top - low, room.size.y), &"bx_deck_stone", true)


## The same boards with the grain standing up: a post cut from them shows no joints across.
static func upright(key: StringName) -> StringName:
	if not String(key).begins_with("bx_board_") and not String(key).begins_with("bx_composite"):
		return key
	var parts := Finishes.parse(key)
	return Finishes.key(parts["id"], true, parts["tint"])


static func draw(shape: Dictionary, sink: RefCounted, origin: Vector2) -> void:
	var by := Vector3(-origin.x, 0.0, -origin.y)
	var at := Transform3D(Basis.IDENTITY, by)
	var relay := Relay.new()
	relay.sink = sink
	for part: Dictionary in shape.get("parts", []):
		match part["kind"]:
			&"box":
				var size: Vector3 = part["size"]
				sink.box(at, part["at"], size, upright(part["key"]) if size.y > maxf(size.x, size.z) * 2.0 else part["key"], true)
			&"poly":
				var points: PackedVector3Array = part["points"]
				for i in range(1, points.size() - 1):
					sink.tri(points[0] + by, points[i] + by, points[i + 1] + by, part["normal"], part["key"])
			&"infill":
				Kit.infill(relay, at * (part["frame"] as Transform3D), part["length"], part["height"], part["style"], upright(part["key"]) if part["style"] in UPRIGHT else part["key"])
			&"skirt":
				Kit.skirt(relay, at * (part["frame"] as Transform3D), part["length"], part["height"], part["style"],
					upright(part["key"]) if part["style"] in UPRIGHT else part["key"])
			&"post":
				var frame := at * (part["frame"] as Transform3D)
				if part["style"] == &"rail":
					# Newels have no base or cap of their own.
					sink.box(frame, Vector3(0, float(part["height"]) * 0.5, 0), Vector3(part["size"], part["height"], part["size"]), upright(part["key"]), true)
				else:
					Kit.post(relay, frame, part["height"], part["style"], upright(part["key"]), part["size"])
			&"bracket":
				Kit.bracket(relay, at * (part["frame"] as Transform3D), part["reach"], part["style"], part["key"])
			&"rail":
				Kit.rail(relay, at * (part["frame"] as Transform3D), part["length"], part["key"])
			&"sloped_slab":
				var moved := PackedVector3Array()
				for corner: Vector3 in part["corners"]:
					moved.append(corner + by)
				DetailsMesh.add_part(relay, {"kind": &"sloped_slab", "corners": moved, "thickness": part["thickness"], "material": part["material"]})
			&"sloped_beam":
				DetailsMesh.add_part(relay, {"kind": &"sloped_beam", "a": (part["a"] as Vector3) + by, "b": (part["b"] as Vector3) + by,
					"thickness": part["thickness"], "height": part["height"], "material": part["material"]})


## What lies on the lawn, in plan metres: low floors, steps and ramps.
static func ground_pieces(plan: BlockPlan) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for shape in plan.platforms():
		if shape["status"] == AttachmentRules.LOST or shape["type"] == "awning":
			continue
		for piece in Layout.pieces(shape):
			var rect: Rect2 = piece["rect"]
			var low: float = Layout.tier_y(shape, piece["tier"]) - Layout.THICK
			if int(shape["level"]) == 0 and low - Layout.ground_at(plan, rect.get_center()) < 0.9:
				out.append(Layout.corners_of(rect))
		var access: Dictionary = shape["access"]
		if access.has("area"):
			out.append(Layout.corners_of(access["area"]))
	var bank: Variant = plan.attachment_ground.get(Grade.BANK)
	if bank is Array:
		# Neighbours in a row become one strip: whoever keeps the grass away counts pieces.
		var strip := Rect2()
		for row: Array in bank:
			var cell := Rect2(row[0], row[1], Grade.BANK_CELL, Grade.BANK_CELL)
			if strip.has_area() and is_equal_approx(strip.position.y, cell.position.y) and is_equal_approx(strip.end.x, cell.position.x):
				strip = strip.merge(cell)
				continue
			if strip.has_area():
				out.append(Layout.corners_of(strip))
			strip = cell
		if strip.has_area():
			out.append(Layout.corners_of(strip))
	return out
