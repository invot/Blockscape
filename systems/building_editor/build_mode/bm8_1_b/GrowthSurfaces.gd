class_name GrowthSurfaces
extends RefCounted
## Build mode BM8.1: what a climbing plant can grow on at a building of blocks: walls,
## trellises, posts and pergolas, each laid out flat with its openings left out. Worked out
## from the plan alone, so a preview, the finished building and a loaded one agree.
##
## Row (BM8.1.interface.md, section 2): {key, kind, host, label, origin, along, up, out, size,
## outline, clear: [{kind, points}], supports, cling, thickness, foot, next: [{key, from, to}],
## stamp, panels, holes, edges}. u runs from left to right as seen from in front, v up.

const Marks := preload("res://systems/building_editor/build_mode/bm8_1_b/WallMarks.gd")
const Trellis := preload("res://systems/building_editor/build_mode/bm8_1_b/TrellisLayout.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Site := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")

## A post shorter than this is a foot under a floor, not a support.
const POST_LEAST := 1.0
const POST_WIDTH := 0.16
const EAVES := 0.15
const DETAIL_REACH := 0.2 ## leaves stand out this far
const SLATS_UP := 0.32 ## of a pergola, above its eaves
const SLAT_SPACING := 0.45
const WALL_NAMES: Array[String] = ["Front wall", "Side wall", "Back wall", "Side wall"]


# --- reading ------------------------------------------------------------------


## Those of an open plan, in plan metres.
static func of_plan(plan: BlockPlan) -> Array[Dictionary]:
	return plan.surfaces()


## Those of a building that stands at `transform`, in the metres of the world. With the
## identity they are in the space of its mesh.
static func rows(blueprint: BuildingBlueprint, transform: Transform3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if blueprint == null or blueprint.blocks.is_empty():
		return out
	var plan := BlockPlan.from_dict(blueprint.blocks)
	return moved(plan.surfaces(), Site.place(transform, blueprint.footprint_centroid())) if plan != null else out


## Copies of the rows somewhere else.
static func moved(from: Array[Dictionary], at: Transform3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in from:
		var copy := row.duplicate()
		copy["origin"] = at * (row["origin"] as Vector3)
		for key: String in ["along", "up", "out"]:
			copy[key] = at.basis * (row[key] as Vector3)
		var panels: Array = []
		for panel: Dictionary in row["panels"]:
			panels.append({"rect": panel["rect"], "frame": at * (panel["frame"] as Transform3D)})
		copy["panels"] = panels
		out.append(copy)
	return out


static func find(from: Array, key: String) -> Dictionary:
	for row: Dictionary in from:
		if str(row["key"]) == key:
			return row
	return {}


static func at(surface: Dictionary, uv: Vector2, off: float = 0.0) -> Vector3:
	return ClimberRules.at_uv(surface, uv, off)


static func uv_of(surface: Dictionary, point: Vector3) -> Vector2:
	var best := Vector2.ZERO
	var nearest := INF
	for panel: Dictionary in ClimberRules.panels_of(surface):
		var there := (panel["frame"] as Transform3D).affine_inverse() * point
		var rect: Rect2 = panel["rect"]
		var uv := Vector2(there.x, there.y)
		var away := uv.distance_squared_to(uv.clamp(rect.position, rect.end)) + there.z * there.z
		if away < nearest:
			nearest = away
			best = uv
	return best


## On the surface and `radius` clear of its edge and of every opening.
static func is_clear(surface: Dictionary, uv: Vector2, radius: float = 0.0) -> bool:
	if not ClimberRules.is_clear(surface, uv):
		return false
	if radius <= 0.0:
		return true
	var around: Array = [surface["outline"]]
	around.append_array(surface["holes"])
	for points: PackedVector2Array in around:
		for i in points.size():
			if uv.distance_to(Geometry2D.get_closest_point_to_segment(uv, points[i], points[(i + 1) % points.size()])) < radius:
				return false
	return true


## The surface nearest to a point: {key, uv, distance} or {}.
static func nearest(from: Array, point: Vector3, reach: float) -> Dictionary:
	var best := {}
	var least := reach
	for row: Dictionary in from:
		var uv := uv_of(row, point).clamp(Vector2.ZERO, row["size"])
		var away := at(row, uv).distance_to(point)
		if away < least:
			least = away
			best = {"key": row["key"], "uv": uv, "distance": away}
	return best


# --- making them --------------------------------------------------------------


## Only for BlockPlan.surfaces(), which keeps them. `plan` is made of parts.
static func build(plan: BlockPlan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var door := plan.auto_door()
	var parts := Marks.parts_of(plan)
	for mass in plan.masses:
		if mass["shape"] == "tower":
			continue
		var frames: Array[Dictionary] = [plan.frame_of(int(mass["id"]))]
		if mass.has("cuts"):
			for id in BlockPlan.Cuts.ids(mass):
				frames.append(plan.frame_of(id))
		for frame in frames:
			for dir in 4:
				_wall(out, plan, frame, dir, door, parts)
	for shape in plan.trellises():
		if shape["status"] != AttachmentRules.LOST:
			_trellis(out, shape)
	for shape in plan.platforms():
		if shape["status"] != AttachmentRules.LOST:
			_posts(out, shape)
			_cover(out, shape)
	return out


static func _row(key: String, kind: StringName, host: Dictionary, label: String, frame: Transform3D, size: Vector2, more: Dictionary) -> Dictionary:
	var out := {"key": key, "kind": kind, "host": host, "label": label, "origin": frame.origin, "along": frame.basis.x, "up": frame.basis.y,
		"out": frame.basis.z, "size": size, "outline": Layout.corners_of(Rect2(Vector2.ZERO, size)), "clear": [], "supports": PackedVector2Array(),
		"cling": false, "thickness": 0.0, "foot": PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0)]), "next": [],
		"panels": [{"rect": Rect2(Vector2.ZERO, size), "frame": frame}]}
	out.merge(more, true)
	var holes: Array[PackedVector2Array] = []
	for gap: Dictionary in out["clear"]:
		holes.append(gap["points"])
	out["holes"] = holes
	var edges: Array[PackedVector2Array] = []
	var supports: PackedVector2Array = out["supports"]
	for i in range(0, supports.size() - 1, 2):
		edges.append(PackedVector2Array([supports[i], supports[i + 1]]))
	out["edges"] = edges
	out["stamp"] = hash([size.snapped(Vector2.ONE * 0.001), _text(out["outline"]), holes.map(_text), _text(supports), _text(out["foot"]), out["next"]])
	return out


## The same places give the same text, whatever the last bits of a float are.
static func _text(points: PackedVector2Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for point in points:
		out.append(roundi(point.x * 1000.0))
		out.append(roundi(point.y * 1000.0))
	return out


static func _wall(out: Array[Dictionary], plan: BlockPlan, frame: Dictionary, dir: int, door: Vector4i, parts: Array) -> void:
	var length := BlockPlan.side_length(frame, dir)
	var level := int(frame["base"])
	var base := plan.level_base(level)
	var tall := plan.level_base(level + int(frame["floors"])) - base - EAVES
	if length < 0.3 or tall < 0.5:
		return
	var floors := Marks.floors(plan, frame, dir, parts)
	var marks := Marks.of_wall(plan, frame, dir, floors, door)
	var hidden := 0.0
	for mark in marks:
		if mark["kind"] == &"covered":
			hidden += (mark["rect"] as Rect2).get_area()
	if hidden > length * tall * 0.98:
		return
	var clear: Array[Dictionary] = []
	for mark in marks:
		var rect: Rect2 = mark["rect"]
		if mark["kind"] == &"floor" and _stands_on(rect.end.y, base):
			rect = Rect2(rect.position.x, base - 0.1, rect.size.x, rect.end.y - base + 0.1) # Nothing grows under it.
		rect = Rect2(length - rect.end.x if dir < 2 else rect.position.x, rect.position.y - base, rect.size.x, rect.size.y)
		clear.append({"kind": mark["kind"], "points": Layout.corners_of(rect)})
	var axis := dir % 2
	var line := Layout.Rules.wall_line(frame, dir)
	var start := float(frame["x"] if axis == 0 else frame["z"])
	for entry in plan.own_details():
		for box: AABB in entry["boxes"]:
			# What the player put on this wall or right in front of it. What is generated gives way to plants.
			var near := (box.position.z if axis == 0 else box.position.x) - line
			var far := (box.end.z if axis == 0 else box.end.x) - line
			var from := (box.position.x if axis == 0 else box.position.z) - start
			var to := (box.end.x if axis == 0 else box.end.z) - start
			if minf(near * Layout.way_of(dir), far * Layout.way_of(dir)) < DETAIL_REACH and maxf(near * Layout.way_of(dir), far * Layout.way_of(dir)) > 0.0 \
					and to > 0.0 and from < length and box.end.y > base and box.position.y < base + tall:
				var rect := Rect2(length - to if dir < 2 else from, box.position.y - base, to - from, box.size.y).grow(0.04)
				clear.append({"kind": &"detail", "points": Layout.corners_of(rect)})
	# The ground or floor in front of it, with a step at the ends of each floor.
	var stops: Array[float] = []
	for i in maxi(1, ceili(length)) + 1:
		stops.append(minf(float(i), length))
	for floor in floors:
		if _stands_on(floor["y"], base):
			for end: float in [floor["from"], floor["to"]]:
				stops.append_array([maxf(end - 0.01, 0.0), minf(end + 0.01, length)])
	stops.sort()
	var foot := PackedVector2Array()
	for stop in stops:
		var y := base
		if level == 0:
			var beside := line + Layout.way_of(dir) * 0.2
			y = Layout.ground_at(plan, Vector2(start + stop, beside) if axis == 0 else Vector2(beside, start + stop))
		for floor in floors:
			if stop >= float(floor["from"]) and stop <= float(floor["to"]) and _stands_on(floor["y"], base):
				y = maxf(y, floor["y"])
		foot.append(Vector2(length - stop if dir < 2 else stop, y - base))
	if dir < 2:
		foot.reverse()
	var way := Vector3(BlockPlan.DIRS[dir].x, 0.0, BlockPlan.DIRS[dir].y)
	var along := Vector3.UP.cross(way)
	var from := start + (length if dir < 2 else 0.0)
	var origin := Vector3(from, base, line) if axis == 0 else Vector3(line, base, from)
	out.append(_row("wall:%d:%d" % [frame["id"], dir], &"wall", {"kind": ClimberRules.WALL, "sid": int(frame["id"]), "face": dir},
		"Recess wall" if frame["cut"] else WALL_NAMES[dir], Transform3D(Basis(along, Vector3.UP, way), origin), Vector2(length, tall),
		{"clear": clear, "cling": true, "foot": foot}))


## Whether a floor is the one a ground floor plant grows from.
static func _stands_on(y: float, base: float) -> bool:
	return y > base - 1.5 and y < base + 1.2


static func _trellis(out: Array[Dictionary], shape: Dictionary) -> void:
	var size: Vector2 = shape["size"]
	var supports: PackedVector2Array = (shape["laths"] as PackedVector2Array).duplicate()
	supports.append_array(shape["bars"])
	var next: Array = []
	if int(shape["next"]) != 0:
		next.append({"key": "cover:%d" % shape["next"], "from": Vector2(0, size.y), "to": size})
	var ground := float(shape["ground"])
	out.append(_row("trellis:%d" % shape["id"], &"trellis", {"kind": ClimberRules.ATTACHMENT, "sid": int(shape["id"])}, shape["label"], shape["frame"], size,
		{"outline": shape["outline"], "clear": shape["holes"], "supports": supports, "thickness": Trellis.POST + 0.03,
			"foot": PackedVector2Array([Vector2(0, ground), Vector2(size.x, ground)]), "next": next}))


## A post as its four sides side by side, the one that faces out first.
static func _posts(out: Array[Dictionary], shape: Dictionary) -> void:
	var posts: Array = shape["posts"]
	for n in posts.size():
		var post: Dictionary = posts[n]
		var tall := float(post["top"]) - float(post["foot"])
		if tall < POST_LEAST:
			continue
		var way := Vector3(BlockPlan.DIRS[shape["dir"]].x, 0.0, BlockPlan.DIRS[shape["dir"]].y)
		var middle := Vector3(post["at"].x, post["foot"], post["at"].y)
		var panels: Array = []
		var supports := PackedVector2Array()
		for i in 4:
			var along := Vector3.UP.cross(way)
			var corner := middle + (way - along) * POST_WIDTH * 0.5
			panels.append({"rect": Rect2(POST_WIDTH * i, 0.0, POST_WIDTH, tall),
				"frame": Transform3D(Basis(along, Vector3.UP, way), corner - along * POST_WIDTH * i)})
			var u := POST_WIDTH * (i + 0.5)
			supports.append_array([Vector2(u, 0), Vector2(u, tall)])
			way = along
		for i in range(1, int(tall / 0.4)):
			supports.append_array([Vector2(0, i * 0.4), Vector2(POST_WIDTH * 4.0, i * 0.4)])
		var next: Array = []
		if _has_pergola(shape) and float(post["top"]) > float(shape["eaves"]) - 0.3:
			next.append({"key": "cover:%d" % shape["id"], "from": Vector2(0, tall), "to": Vector2(POST_WIDTH, tall)})
		out.append(_row("post:%d:%d" % [shape["id"], n], &"post", {"kind": ClimberRules.ATTACHMENT, "sid": int(shape["id"]), "n": n},
			"%s post" % shape["label"], panels[0]["frame"], Vector2(POST_WIDTH * 4.0, tall), {"panels": panels, "supports": supports, "next": next}))


static func _has_pergola(shape: Dictionary) -> bool:
	return shape.has("eaves") and str(Layout.Rules.param(shape["row"], "cover")) == "pergola"


## The slats of a pergola from above: v runs from the front towards the house.
static func _cover(out: Array[Dictionary], shape: Dictionary) -> void:
	if not _has_pergola(shape) or (shape["rects"] as Array).is_empty():
		return
	var dir: int = shape["dir"]
	var rect: Rect2 = shape["rects"][0]
	var size := rect.size if dir % 2 == 0 else Vector2(rect.size.y, rect.size.x)
	var way := Vector2(BlockPlan.DIRS[dir])
	var inward := Vector3(-way.x, 0.0, -way.y)
	var along := inward.cross(Vector3.UP)
	var front := rect.get_center() + way * size.y * 0.5
	var y := float(shape["eaves"]) + SLATS_UP
	var supports := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(0, size.y), size])
	var count := maxi(1, roundi(size.x / SLAT_SPACING))
	for i in count:
		var u := size.x * (i + 0.5) / count
		supports.append_array([Vector2(u, 0), Vector2(u, size.y)])
	out.append(_row("cover:%d" % shape["id"], &"cover", {"kind": "cover", "sid": int(shape["id"])}, "Pergola",
		Transform3D(Basis(along, inward, Vector3.UP), Vector3(front.x, y, front.y) - along * size.x * 0.5), size, {"supports": supports, "thickness": 0.14}))
