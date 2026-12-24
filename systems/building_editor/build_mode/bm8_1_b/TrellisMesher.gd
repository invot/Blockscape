extends RefCounted
## Build mode BM8.1: draws a solved trellis into the block mesher's collector: laths in two
## layers, a frame in front of them and posts behind.

const Layout := preload("res://systems/building_editor/build_mode/bm8_1_b/TrellisLayout.gd")
## Metres the lattice reaches behind its surface.
const THICK := 0.03


static func append(plan: BlockPlan, sink: RefCounted, origin: Vector2) -> void:
	for shape in plan.trellises():
		if shape["status"] != AttachmentRules.LOST:
			if sink.recording:
				sink.mark(&"platform", "p%d" % int((shape["row"] as Dictionary)["id"]), shape["frame"])
			draw(shape, sink, origin)


static func draw(shape: Dictionary, sink: RefCounted, origin: Vector2) -> void:
	var at := Transform3D(Basis.IDENTITY, Vector3(-origin.x, 0.0, -origin.y)) * (shape["frame"] as Transform3D)
	var row: Dictionary = shape["row"]
	var laths := Layout.Rules.finish(row, &"infill")
	var frame := Layout.Rules.finish(row, &"post")
	var lines: PackedVector2Array = shape["laths"]
	for i in range(0, lines.size(), 2):
		# Those that lean or lie the other way are nailed on behind.
		var way := lines[i + 1] - lines[i]
		var behind := absf(way.x) > absf(way.y) + 0.001 or (absf(absf(way.x) - absf(way.y)) < 0.01 and way.x * way.y < 0.0)
		_stick(sink, at, lines[i], lines[i + 1], Layout.LATH, 0.012, -0.018 if behind else -0.006, laths, 0.0)
	lines = shape["bars"]
	for i in range(0, lines.size(), 2):
		_stick(sink, at, lines[i], lines[i + 1], Layout.BAR, THICK, -THICK * 0.5, frame, Layout.BAR)
	for post: Dictionary in shape["posts"]:
		var tall := float(post["top"]) - float(post["foot"])
		if Layout.Rules.param(row, "top") == "arch":
			tall = _under(shape, post["u"]) - float(post["foot"])
		sink.box(at, Vector3(post["u"], float(post["foot"]) + tall * 0.5, -THICK - Layout.POST * 0.5), Vector3(Layout.POST, tall, Layout.POST), frame, true)


static func _stick(sink: RefCounted, at: Transform3D, a: Vector2, b: Vector2, wide: float, thick: float, off: float, key: StringName, more: float) -> void:
	var way := (b - a).normalized()
	var middle := (a + b) * 0.5
	var turn := Basis(Vector3(way.x, way.y, 0), Vector3(-way.y, way.x, 0), Vector3(0, 0, 1))
	sink.box(at * Transform3D(turn, Vector3(middle.x, middle.y, off)), Vector3.ZERO, Vector3(a.distance_to(b) + more, wide, thick), key, true)


## How high the outline is over a post.
static func _under(shape: Dictionary, u: float) -> float:
	var out := 0.0
	var size: Vector2 = shape["size"]
	for piece in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([Vector2(u, 0.01), Vector2(u, size.y + 0.1)]), shape["outline"]):
		out = maxf(out, maxf(piece[0].y, piece[-1].y))
	return out
