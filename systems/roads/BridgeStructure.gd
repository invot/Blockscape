class_name BridgeStructure
extends RefCounted
## The deck follows the road graph. The two edge frames and piers follow the
## trimmed road samples, even when junctions cut a long section off either end.
## Style indices are saved. Append new designs to preserve existing districts.

enum Style { STEEL, TIMBER, TRESTLE, STONE, CONCRETE, VIADUCT, GARDEN }
const LABELS := ["Steel rail", "Timber", "Wood trestle", "Stone arch", "Concrete", "Pier viaduct", "Red garden"]
const FRAME := ["45616a", "884c2f", "693c29", "a69983", "939da2", "798992", "b52d29"]
const TRIM := ["9bafb2", "dfa365", "c28449", "e4d7bd", "d9dcd6", "dbe1da", "efb44e"]
const UV := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]


class PaintedSurface extends MeshSurface:
	var colors := PackedColorArray()

	func paint(tint: Color) -> void:
		while colors.size() < vertices.size():
			colors.append(tint)

	func to_arrays() -> Array:
		var arrays := super.to_arrays()
		arrays[Mesh.ARRAY_COLOR] = colors
		return arrays


static func style_index(value: Variant) -> int:
	return int(value) if value is int and value >= 0 and value < LABELS.size() else Style.STEEL


static func is_wood(style: int) -> bool:
	return style in [Style.TIMBER, Style.TRESTLE, Style.GARDEN]


static func rise(style: int, span: float) -> float:
	match style:
		Style.STONE, Style.GARDEN:
			return minf(5.0, span * 0.083)
		Style.CONCRETE, Style.VIADUCT:
			return minf(1.25, span * 0.022)
		Style.TIMBER, Style.TRESTLE:
			return minf(2.1, span * 0.04)
	return minf(3.5, span * 0.06)


static func build(points: PackedVector3Array, rights: PackedVector3Array, width: float, ground: Callable, style := Style.STEEL) -> MeshSurface:
	var surface := PaintedSurface.new()
	var last := points.size() - 1
	var half := width * 0.5
	var frame := Color(FRAME[style])
	var trim := Color(TRIM[style])
	var length := points[0].distance_to(points[-1])
	var pitch := 10.0 if style == Style.TRESTLE else 23.0 if style == Style.VIADUCT else 16.0
	# Wide junction aprons can trim a viaduct below its usual pier spacing.
	var spans := maxi(2 if style == Style.VIADUCT and length >= 6.0 else 1, ceili(length / pitch))
	var solid := style in [Style.CONCRETE, Style.STONE]
	var timber := is_wood(style)
	for side: float in [-1.0, 1.0]:
		var prev := Vector3.ZERO
		var bays := maxi(1, roundi(length / (1.65 if style == Style.TIMBER else 2.4)))
		for i in range(bays + 1):
			var index := roundi(float(i * last) / bays)
			var p := points[index] + rights[index] * ((half - 0.12) * side)
			var pillar := i == 0 or i == bays or (style == Style.GARDEN and i % 3 == 0)
			var thickness := 0.3 if pillar else 0.17 if timber else 0.12
			var height := 1.58 if pillar and timber else 1.23
			if not solid or pillar:
				_beam(surface, p - Vector3.UP * 0.32, p + Vector3.UP * height, thickness, thickness)
				surface.paint(frame)
				if pillar:
					var cap := p + Vector3.UP * height
					_beam(surface, cap, cap + Vector3.UP * 0.11, 0.39, 0.39)
					surface.paint(trim)
			if i > 0:
				var top := Vector3.UP * 1.18
				var low := Vector3.UP * 0.38
				if solid:
					_beam(surface, prev + low, p + low, 0.35, 1.42)
				else:
					_beam(surface, prev + low, p + low, 0.14, 0.16)
					if style == Style.TRESTLE:
						_beam(surface, prev + low, p + top, 0.12, 0.14)
						_beam(surface, prev + top, p + low, 0.12, 0.14)
					elif style != Style.VIADUCT:
						_beam(surface, prev + Vector3.UP * 0.74, p + Vector3.UP * 0.74, 0.10, 0.10)
				_beam(surface, prev - Vector3.UP * 0.21, p - Vector3.UP * 0.21, 0.39, 0.52)
				surface.paint(frame)
				_beam(surface, prev + top, p + top, 0.41 if solid else 0.22, 0.18)
				surface.paint(trim if style != Style.GARDEN else Color("e04b32"))
			prev = p
		if style == Style.STONE:
			_arch(surface, points, rights, half, side, spans, trim, frame)
	for i in range(1, points.size()):
		var a := points[i - 1] - Vector3.UP * 0.22
		var b := points[i] - Vector3.UP * 0.22
		var right := rights[i] * half
		surface.add_quad([a - right, a + right, b + right, b - right], Vector3.DOWN, UV, UV)
	surface.paint(frame.darkened(0.25))
	for k in range(1, spans):
		var index := roundi(float(k * last) / spans)
		var center := points[index] - Vector3.UP * 0.52
		var offset := rights[index] * half * 0.88
		_beam(surface, center - offset, center + offset, 1.0, 0.65)
		surface.paint(trim)
		var single := style == Style.VIADUCT or style == Style.STONE
		for sign_value: float in ([0.0] if single else [-1.0, 1.0]):
			var top := center + sign_value * offset * 0.75
			var base := top
			base.y = float(ground.call(top.x, top.z)) - 0.4 if ground.is_valid() else -2.0
			if base.y >= top.y:
				continue
			if single:
				_beam(surface, base - offset * 0.42, base + offset * 0.42, 1.45, 0.5)
				_beam(surface, base.lerp(top, 0.5) - offset * 0.31, base.lerp(top, 0.5) + offset * 0.31, 1.22, top.y - base.y)
				for sign_dir: float in [-1.0, 1.0]:
					_beam(surface, top + sign_dir * offset * 0.87, top.lerp(base, 0.48), 0.85, 0.6)
			else:
				var post := 0.42 if timber else 0.75
				_beam(surface, base, top, post, post)
				if style == Style.TRESTLE:
					_beam(surface, base, center - sign_value * offset * 0.75, 0.27, 0.27)
			surface.paint(frame)
	return surface


## Fill the two spandrels with voussoirs, leaving the channel open below.
static func _arch(surface: PaintedSurface, points: PackedVector3Array, rights: PackedVector3Array,
	half: float, side: float, spans: int, trim: Color, frame: Color) -> void:
	var last := points.size() - 1
	var depth := minf(2.3, points[0].distance_to(points[-1]) * 0.13 / spans)
	var prev_top := Vector3.ZERO
	var prev_base := Vector3.ZERO
	for i in points.size():
		var t := fposmod(float(i * spans) / last, 1.0)
		var top := points[i] + rights[i] * ((half - 0.13) * side)
		var base := top - Vector3.UP * (0.48 + depth * pow(2.0 * t - 1.0, 2))
		if i > 0:
			surface.add_quad([prev_top, top, base, prev_base], rights[i] * side, UV, UV)
			surface.paint(frame.lightened(0.08 if i % 3 else 0.0))
			_beam(surface, prev_base, base, 0.44, 0.32)
			surface.paint(trim.darkened(0.13 if i % 2 else 0.0))
		prev_top = top
		prev_base = base


static func _beam(surface: MeshSurface, a: Vector3, b: Vector3, width: float, height: float) -> void:
	var axis := a.direction_to(b)
	var right := axis.cross(Vector3.UP).normalized() if absf(axis.y) < 0.99 else Vector3.RIGHT
	var up := right.cross(axis).normalized()
	var x := right * width * 0.5
	var y := up * height * 0.5
	var corners := [-x - y, x - y, x + y, -x + y]
	var normals := [-up, right, up, -right]
	for i in 4:
		var u: Vector3 = corners[i]
		var v: Vector3 = corners[(i + 1) % 4]
		surface.add_quad([a + u, a + v, b + v, b + u], normals[i], UV, UV)
	surface.add_quad([a - x - y, a + x - y, a + x + y, a - x + y], -axis, UV, UV)
	surface.add_quad([b - x - y, b + x - y, b + x + y, b - x + y], axis, UV, UV)
