extends RefCounted
## Build mode BM7.2: the pieces of porches, decks and balconies at metre scale: infill,
## skirts, posts, brackets and cap rails. Preload this file; it has no class_name.
##
## `sink` is anything with add_quad(a, b, c, d, normal, material) that corrects the winding
## (DetailSurfaceSet). `frame` puts the piece: +x along the run, +y up, +z outward.

const Finishes := preload("res://assets/build-mode/exteriors/exterior_finishes.gd")

const INFILLS: Array[StringName] = [&"balusters", &"cable", &"glass", &"iron", &"lattice", &"boards", &"brick"]
const SKIRTS: Array[StringName] = [&"lattice", &"boards", &"brick"]
const POSTS: Array[StringName] = [&"square", &"chamfer", &"round", &"iron"]
const BRACKETS: Array[StringName] = [&"knee", &"curve", &"scroll"]

const BALUSTER_PITCH := 0.12
const PICKET_PITCH := 0.11
const CABLE_PITCH := 0.09
const BOARD_PITCH := 0.152
const PANE_M := 1.2

## style: [label, ids that suit it; the first is the default]
const STYLES := {
	&"balusters": ["Balusters", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_oak", &"bx_metal_painted"]],
	&"cable": ["Cables", [&"bx_metal_steel", &"bx_metal_painted"]],
	&"glass": ["Glass", [&"bx_glass", &"bx_glass_frosted"]],
	&"iron": ["Wrought iron", [&"bx_iron", &"bx_metal_painted"]],
	&"lattice": ["Lattice", [&"bx_lattice"]],
	&"boards": ["Boards", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_weathered", &"bx_composite"]],
	&"brick": ["Brick", [&"bx_brick", &"bx_deck_stone"]],
	&"square": ["Square", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_oak", &"bx_brick"]],
	&"chamfer": ["Chamfered", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_oak"]],
	&"round": ["Round", [&"bx_board_painted", &"bx_metal_painted", &"bx_board_oak"]],
	&"knee": ["Knee brace", [&"bx_board_painted", &"bx_board_cedar", &"bx_board_oak"]],
	&"curve": ["Curved", [&"bx_board_painted", &"bx_board_cedar", &"bx_metal_painted"]],
	&"scroll": ["Scroll", [&"bx_iron", &"bx_metal_painted"]],
}


static func label(style: StringName) -> String:
	return str(STYLES[style][0]) if STYLES.has(style) else ""


static func materials(style: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if STYLES.has(style):
		out.assign(STYLES[style][1])
	return out


static func default_key(style: StringName) -> StringName:
	var offered := materials(style)
	if offered.is_empty():
		return &"bx_board_painted"
	var upright := style in [&"boards", &"square", &"chamfer", &"round", &"balusters"] \
		and String(offered[0]).begins_with("bx_board_")
	return Finishes.key(offered[0], upright)


## Between the floor (y = 0) and the rail (y = height). Unknown styles draw balusters.
static func infill(sink: Variant, frame: Transform3D, length: float, height: float,
		style: StringName, key: StringName) -> void:
	if length <= 0.01 or height <= 0.05:
		return
	match style:
		&"cable":
			var rows := maxi(1, ceili((height - 0.1) / CABLE_PITCH))
			for i in rows:
				var y := 0.08 + (height - 0.1) * i / rows
				_box(sink, frame, Vector3(length * 0.5, y, 0.0), Vector3(length, 0.008, 0.008), key)
		&"glass":
			var panes := maxi(1, ceili(length / PANE_M))
			var wide := length / panes
			for i in panes:
				_box(sink, frame, Vector3(wide * (i + 0.5), (height + 0.03) * 0.5, 0.0),
					Vector3(wide - 0.03, height - 0.09, 0.012), key)
		&"iron":
			for y: float in [0.09, height - 0.13]:
				_box(sink, frame, Vector3(length * 0.5, y, 0.0), Vector3(length, 0.022, 0.012), key)
			var count := maxi(1, ceili(length / PICKET_PITCH) - 1)
			for i in count:
				var x := length * (i + 1) / (count + 1)
				_box(sink, frame, Vector3(x, height * 0.5, 0.0), Vector3(0.014, height, 0.014), key)
				_box(sink, frame * Transform3D(Basis(Vector3.BACK, PI * 0.25), Vector3(x, height * 0.55, 0.0)),
					Vector3.ZERO, Vector3(0.04, 0.04, 0.012), key)
		&"lattice":
			_box(sink, frame, Vector3(length * 0.5, height * 0.5, 0.0), Vector3(length, height, 0.016), key)
		&"boards":
			_boards(sink, frame, length, 0.0, height, key)
		&"brick":
			_box(sink, frame, Vector3(length * 0.5, height * 0.5, 0.0), Vector3(length, height, 0.2), key)
		_:
			var count := maxi(1, ceili(length / BALUSTER_PITCH) - 1)
			for i in count:
				_box(sink, frame, Vector3(length * (i + 1) / (count + 1), height * 0.5, 0.0),
					Vector3(0.035, height, 0.035), key)
			_box(sink, frame, Vector3(length * 0.5, 0.08, 0.0), Vector3(length, 0.045, 0.05), key)


## Closes the space under a floor: from y = 0 down to -height.
static func skirt(sink: Variant, frame: Transform3D, length: float, height: float,
		style: StringName, key: StringName) -> void:
	if length <= 0.01 or height <= 0.02:
		return
	match style:
		&"boards":
			_boards(sink, frame, length, -height, height, key)
		&"brick":
			_box(sink, frame, Vector3(length * 0.5, -height * 0.5, -0.06), Vector3(length, height, 0.12), key)
		_:
			_box(sink, frame, Vector3(length * 0.5, -height * 0.5, -0.02), Vector3(length, height, 0.016), key)


## Centred on the frame's origin, from y = 0 to height. Unknown styles draw square.
static func post(sink: Variant, frame: Transform3D, height: float, style: StringName,
		key: StringName, size := 0.12) -> void:
	if height <= 0.02 or size <= 0.01:
		return
	match style:
		&"round":
			_column(sink, frame, height, size * 0.5, 16, 0.0, key)
		&"chamfer":
			_column(sink, frame, height, size * 0.54, 8, PI / 8.0, key)
		&"iron":
			_box(sink, frame, Vector3(0, height * 0.5, 0), Vector3(size * 0.5, height, size * 0.5), key)
			for y: float in [0.04, 0.16, height - 0.16, height - 0.04]:
				_box(sink, frame, Vector3(0, y, 0), Vector3(size * 0.85, 0.05, size * 0.85), key)
		_:
			_box(sink, frame, Vector3(0, height * 0.5, 0), Vector3(size, height, size), key)
	if style != &"iron" and height > 0.5:
		_box(sink, frame, Vector3(0, 0.07, 0), Vector3(size * 1.3, 0.14, size * 1.3), key)
		_box(sink, frame, Vector3(0, height - 0.04, 0), Vector3(size * 1.3, 0.08, size * 1.3), key)


## Under a beam: the origin is on the post face at the top; the bracket reaches +x and down.
static func bracket(sink: Variant, frame: Transform3D, reach: float, style: StringName, key: StringName) -> void:
	if reach <= 0.05:
		return
	var thick := 0.025 if style == &"scroll" else 0.06
	_box(sink, frame, Vector3(reach * 0.5, -thick * 0.5, 0), Vector3(reach, thick, thick), key)
	_box(sink, frame, Vector3(thick * 0.5, -reach * 0.5, 0), Vector3(thick, reach, thick), key)
	match style:
		&"curve", &"scroll":
			# A quarter circle from the foot of the post plate out to the end of the arm.
			_arc(sink, frame, Vector2(reach, -reach), reach - thick, PI * 0.5, PI, thick * 0.8, key)
			if style == &"scroll":
				_arc(sink, frame, Vector2(reach * 0.26, -reach * 0.26), reach * 0.16, 0.0, TAU, thick * 0.6, key)
		_:
			var a := Vector2(thick * 0.5, -reach * 0.8)
			var b := Vector2(reach * 0.8, -thick * 0.5)
			_beam(sink, frame, a, b, thick * 0.85, key)


## A cap rail with its top at y = 0; `size` is (width, thickness).
static func rail(sink: Variant, frame: Transform3D, length: float, key: StringName,
		size := Vector2(0.09, 0.05)) -> void:
	if length > 0.01:
		_box(sink, frame, Vector3(length * 0.5, -size.y * 0.5, 0), Vector3(length, size.y, size.x), key)


static func _boards(sink: Variant, frame: Transform3D, length: float, base: float, height: float,
		key: StringName) -> void:
	var count := maxi(1, roundi(length / BOARD_PITCH))
	var pitch := length / count
	for i in count:
		_box(sink, frame, Vector3(pitch * (i + 0.5), base + height * 0.5, -0.012),
			Vector3(pitch - 0.012, height, 0.022), key)


static func _arc(sink: Variant, frame: Transform3D, centre: Vector2, radius: float, from: float, to: float,
		thick: float, key: StringName) -> void:
	var steps := maxi(4, ceili((to - from) / TAU * 20.0))
	for i in steps:
		var a := centre + Vector2.from_angle(lerpf(from, to, float(i) / steps)) * radius
		var b := centre + Vector2.from_angle(lerpf(from, to, float(i + 1) / steps)) * radius
		_beam(sink, frame, a, b, thick, key)


## A square bar in the frame's XY plane.
static func _beam(sink: Variant, frame: Transform3D, a: Vector2, b: Vector2, thick: float, key: StringName) -> void:
	var mid := (a + b) * 0.5
	_box(sink, frame * Transform3D(Basis(Vector3.BACK, (b - a).angle()), Vector3(mid.x, mid.y, 0)),
		Vector3.ZERO, Vector3(a.distance_to(b) + thick * 0.3, thick, thick), key)


static func _box(sink: Variant, frame: Transform3D, centre: Vector3, size: Vector3, key: StringName) -> void:
	var h := size * 0.5
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = h[(axis + 1) % 3]
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = h[(axis + 2) % 3]
			var c := centre + n * h[axis]
			sink.add_quad(frame * (c - u - v), frame * (c + u - v), frame * (c + u + v),
				frame * (c - u + v), (frame.basis * n).normalized(), key)


static func _column(sink: Variant, frame: Transform3D, height: float, radius: float, sides: int,
		turn: float, key: StringName) -> void:
	var up := Vector3(0, height, 0)
	for i in sides:
		var a := turn + TAU * i / sides
		var b := turn + TAU * (i + 1) / sides
		var p := Vector3(cos(a), 0, sin(a)) * radius
		var q := Vector3(cos(b), 0, sin(b)) * radius
		var n := (frame.basis * (p + q)).normalized()
		sink.add_quad(frame * p, frame * q, frame * (q + up), frame * (p + up), n, key)
		for cap: float in [0.0, 1.0]:
			var centre := up * cap
			var normal := (frame.basis * Vector3(0, cap * 2.0 - 1.0, 0)).normalized()
			sink.add_quad(frame * centre, frame * (p + centre), frame * (q + centre), frame * centre, normal, key)
