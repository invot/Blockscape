extends RefCounted
## Draws the stems, leaf and flower clusters and hanging sections of the climbers
## (BM8.3), in real metres. Frames: stem runs +y from 0 to 1; clusters leave the
## stem at the origin with +z out of the support and +y up; hanging sections drop
## along -y. Deterministic. Use climber_library.gd, not this file.

const Writer := preload("res://assets/build_mode/bm4_2_a/plant_writer.gd")

## Right half of a leaf from stalk to tip: x in leaf lengths, y along the leaf.
const OUTLINES := {
	&"ivy": [Vector2(0.14, 0.1), Vector2(0.48, 0.14), Vector2(0.24, 0.42), Vector2(0.46, 0.64), Vector2(0.17, 0.66)],
	&"leaflet": [Vector2(0.27, 0.18), Vector2(0.34, 0.45), Vector2(0.2, 0.74)],
	&"serrate": [Vector2(0.3, 0.25), Vector2(0.22, 0.46), Vector2(0.32, 0.62)],
	&"lance": [Vector2(0.26, 0.24), Vector2(0.22, 0.66)],
	&"oval": [Vector2(0.28, 0.16), Vector2(0.4, 0.45), Vector2(0.3, 0.78)],
	&"grape": [Vector2(0.16, -0.06), Vector2(0.52, 0.1), Vector2(0.34, 0.34), Vector2(0.62, 0.52), Vector2(0.24, 0.6), Vector2(0.3, 0.82)],
}
const FOLIAGE := 1.0
const FIXED := 0.5
const BLOOM := 0.0

var w: RefCounted
var lod := 0
var _rng := RandomNumberGenerator.new()
var _sway := 0.0
var _flutter := 0.0


func _init(seed_text: String, level: int) -> void:
	w = Writer.new()
	lod = level
	_rng.seed = hash(seed_text)


func _r(a: float, b: float) -> float:
	return _rng.randf_range(a, b)


## Weights grow with the distance from where the piece is held.
func _weight(p: Vector3, phase: float) -> Color:
	var far := clampf(p.length() / 0.25, 0.0, 2.0)
	return Color(0.0, _sway * far, _flutter * minf(far, 1.0), phase)


## One triangle, wound so its front faces `normal`.
func _tri(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, ca: Color, cb: Color, cc: Color, phase: float) -> void:
	var i: int = w.vertex(a, normal, ca, _weight(a, phase))
	var j: int = w.vertex(b, normal, cb, _weight(b, phase))
	var k: int = w.vertex(c, normal, cc, _weight(c, phase))
	if (b - a).cross(c - a).dot(normal) > 0.0:
		w.tri(i, k, j)
	else:
		w.tri(i, j, k)


## A thin flat stalk or tendril segment.
func _stalk(a: Vector3, b: Vector3, width: float, tint: Color, phase: float) -> void:
	var side := (b - a).cross(Vector3.BACK)
	side = side.normalized() if side.length_squared() > 0.000001 else Vector3.RIGHT
	_tri(a - side * width, a + side * width, b, Vector3.BACK, tint, tint, tint, phase)


## A leaf blade starting at `base`, pointing along `axis`, facing `normal`.
func _leaf(base: Vector3, axis: Vector3, normal: Vector3, length: float, outline: StringName,
		tint: Color, rib: Color, phase: float) -> void:
	axis = axis.normalized()
	normal = (normal - axis * normal.dot(axis)).normalized()
	var side := axis.cross(normal).normalized()
	var at := func(x: float, y: float) -> Vector3:
		return base + axis * y * length + side * x * length + normal * absf(x) * length * 0.3
	if lod == 1 and outline != &"grape":
		var wide := 0.42 if outline == &"ivy" else 0.34
		var mid_left: Vector3 = at.call(-wide, 0.4)
		var mid_right: Vector3 = at.call(wide, 0.4)
		var tip: Vector3 = at.call(0.0, 1.05)
		_tri(base, mid_right, tip, normal, tint, tint, rib, phase)
		_tri(base, tip, mid_left, normal, tint, rib, tint, phase)
		return
	var half: Array = [Vector2(0.3, 0.02), Vector2(0.5, 0.45)] if lod == 1 else OUTLINES[outline]
	var ring: Array[Vector3] = [at.call(0.0, 0.08)]
	for p: Vector2 in half:
		ring.append(at.call(p.x, p.y))
	ring.append(at.call(0.0, 1.0))
	for i in range(half.size() - 1, -1, -1):
		ring.append(at.call(-half[i].x, half[i].y))
	if lod == 1:
		for i in range(1, ring.size() - 1):
			_tri(ring[0], ring[i], ring[i + 1], normal, rib, tint, tint, phase)
		return
	var hub: Vector3 = at.call(0.0, 0.36)
	for i in ring.size():
		_tri(hub, ring[i], ring[(i + 1) % ring.size()], normal, rib, tint, tint, phase)


func _shade(tint: Color, by: float) -> Color:
	var out := tint.lightened(by) if by > 0.0 else tint.darkened(-by)
	out.a = tint.a
	return out


## Woody stem of one metre. Ends sit on the axis so pieces chain; it never moves.
func stem(radius: float, bark: Color, twist: bool, thorns: bool, variant: int) -> void:
	_sway = 0.0
	_flutter = 0.0
	var strands := 2 if twist else 1
	var sides := 3 if lod == 1 or twist else 5
	var segments := 1 if lod == 1 else 3
	var tint := Color(bark, FIXED)
	for strand in strands:
		var rings: Array = []
		for s in segments + 1:
			var t := float(s) / segments
			var centre := Vector3(0, t, 0)
			if twist and lod == 0:
				var a := TAU * t + PI * strand + variant
				centre += Vector3(cos(a) - cos(PI * strand + variant), 0, sin(a) - sin(PI * strand + variant)) * radius * 0.55
			elif twist:
				centre.x += radius * 0.45 * (1 - 2 * strand)
			else:
				centre += Vector3(1, 0, 0.4) * sin(t * TAU * (1 + variant)) * radius * 0.7
			var ring: Array[int] = []
			for k in sides:
				var a := TAU * k / sides
				var out := Vector3(cos(a), 0, sin(a))
				ring.append(w.vertex(centre + out * radius * (0.68 if twist else 1.0), out,
					_shade(tint, 0.1 if (k + s) % 2 else -0.12), Color(0, 0, 0, 0)))
			rings.append(ring)
		for s in segments:
			for k in sides:
				var a: int = rings[s][k]
				var b: int = rings[s][(k + 1) % sides]
				var c: int = rings[s + 1][k]
				var d: int = rings[s + 1][(k + 1) % sides]
				w.tri(a, b, c)
				w.tri(b, d, c)
	if thorns and lod == 0:
		for i in 3:
			var y := 0.2 + i * 0.3 + variant * 0.07
			var a := i * 2.3 + variant
			var out := Vector3(cos(a), 0, sin(a))
			_tri(Vector3(0, y - 0.012, 0) + out * radius, Vector3(0, y + 0.012, 0) + out * radius,
				Vector3(0, y - 0.016, 0) + out * (radius + 0.014), out.cross(Vector3.UP), tint, tint,
				Color(bark.lightened(0.25), FIXED), 0.0)


## A leaf cluster. `shape` is a row of climber_library.LEAVES.
func leaves(shape: Dictionary, stage: int) -> void:
	_sway = 0.012
	_flutter = 0.006
	var count: int = shape.count[stage]
	var size: float = shape.length * [0.68, 0.86, 1.0][stage]
	var spread: Vector2 = shape.spread * [0.6, 0.82, 1.0][stage]
	var young := [0.2, 0.08, 0.0][stage] as float
	var green := _shade(Color(shape.green, FOLIAGE), young)
	var rib := _shade(Color(shape.rib, FOLIAGE), young * 0.5)
	for i in count:
		# A sunflower spiral covers the cluster evenly at every stage.
		var turn := i * 2.39996 + _r(-0.3, 0.3)
		var far := sqrt((i + 0.5) / count)
		var centre := Vector3(cos(turn) * far * spread.x * 0.5, sin(turn) * far * spread.y * 0.5,
			0.025 + _r(0.0, 0.045) + (1.0 - far) * 0.025)
		var swing := _r(-0.8, 0.8) + cos(turn) * 0.45
		var axis := Vector3(sin(swing), -cos(swing), _r(0.0, 0.35))
		var normal := Vector3(_r(-0.35, 0.35), _r(0.15, 0.75), 1.0)
		var tint := _shade(green, _r(-0.16, 0.12))
		var phase := _rng.randf()
		match shape.form:
			&"single":
				var base := centre - axis.normalized() * size * 0.4
				_stalk(Vector3.ZERO, base, 0.0022, Color(shape.stalk, FIXED), phase)
				_leaf(base, axis, normal, size, shape.outline, tint, rib, phase)
			&"trefoil":
				var base := centre - axis.normalized() * size * 0.35
				_stalk(Vector3.ZERO, base, 0.002, Color(shape.stalk, FIXED), phase)
				for k in [-1, 0, 1]:
					_leaf(base, axis.rotated(Vector3.BACK, k * 1.15), normal, size * (1.0 if k == 0 else 0.82),
						shape.outline, tint, rib, phase)
			&"pinnate":
				var length: float = shape.rachis * [0.7, 0.85, 1.0][stage]
				var down := axis.normalized()
				var base := centre - down * length * 0.5
				var tip := base + down * length
				var across := down.cross(Vector3.BACK).normalized()
				_stalk(Vector3.ZERO, base, 0.0025, Color(shape.stalk, FIXED), phase)
				_stalk(base, tip, 0.0025, Color(shape.stalk, FIXED), phase)
				var pairs: int = shape.pairs - (1 if lod == 1 else 0)
				for p in pairs:
					var at := base.lerp(tip, (p + 0.35) / (pairs + 0.3))
					for side in [-1.0, 1.0]:
						_leaf(at, across * side + down * 0.55 + Vector3.BACK * 0.1, normal, size, shape.outline, tint, rib, phase)
				_leaf(tip - down * size * 0.15, down, normal, size, shape.outline, _shade(tint, 0.08), rib, phase)
			&"pairs":
				var down := axis.normalized()
				var across := down.cross(Vector3.BACK).normalized()
				_stalk(Vector3.ZERO, centre, 0.002, Color(shape.stalk, FIXED), phase)
				for side in [-1.0, 1.0]:
					_leaf(centre, across * side + down * 0.35, normal, size, shape.outline, _shade(tint, side * 0.04), rib, phase)
	if shape.get("tendrils", false) and lod == 0 and stage < 3:
		for t in 2:
			var at := Vector3((t * 2 - 1) * spread.x * 0.28, spread.y * 0.3, 0.03)
			_stalk(Vector3.ZERO, at, 0.0016, Color(shape.stalk, FIXED), 0.3 * t)
			for i in 6:
				var a := i * 1.5
				var next := at + Vector3((t * 2 - 1) * (0.012 + cos(a) * 0.022), 0.012 + sin(a) * 0.022, 0.004)
				_stalk(at, next, 0.0016, Color(shape.stalk, FIXED), 0.3 * t)
				at = next


## One petal: hub, two shoulders and a tip.
func _petal(hub: Vector3, out: Vector3, side: Vector3, normal: Vector3, length: float, width: float, rise: float,
		low: float, high: float, phase: float) -> void:
	var left := hub + out * length * 0.62 - side * width + normal * rise * 0.6
	var right := hub + out * length * 0.62 + side * width + normal * rise * 0.6
	var tip := hub + out * length + normal * rise
	var a := Color(low, low, low, BLOOM)
	var b := Color(high, high, high, BLOOM)
	if lod == 1:
		_tri(hub, left, right, normal, a, b, b, phase)
		_tri(left, tip, right, normal, b, b, b, phase)
		return
	_tri(hub, left, tip, normal, a, b, b, phase)
	_tri(hub, tip, right, normal, a, b, b, phase)


## Eight faces: buds, hearts, berries (six at the far level).
func _gem(at: Vector3, size: Vector3, tint: Color, phase: float) -> void:
	var sides := 4 if lod == 0 else 3
	var ring: Array[Vector3] = []
	for i in sides:
		var a := TAU * i / sides + 0.4
		ring.append(at + Vector3(cos(a), 0, sin(a)) * Vector3(size.x, 0, size.z))
	var top := at + Vector3.UP * size.y
	var low := at + Vector3.DOWN * size.y
	var light := _shade(tint, 0.14) if tint.a > 0.25 else Color(minf(tint.r * 1.2, 1.0), minf(tint.r * 1.2, 1.0), minf(tint.r * 1.2, 1.0), BLOOM)
	var dark := _shade(tint, -0.22)
	for i in sides:
		var a := ring[i]
		var b := ring[(i + 1) % sides]
		var out := ((a + b) * 0.5 - at).normalized()
		_tri(a, b, top, (out + Vector3.UP * 0.6).normalized(), tint, tint, light, phase)
		_tri(b, a, low, (out + Vector3.DOWN * 0.6).normalized(), tint, tint, dark, phase)


func _face(at: Vector3, normal: Vector3, turn: float) -> Array[Vector3]:
	var side := normal.cross(Vector3.UP)
	side = side.normalized() if side.length_squared() > 0.001 else Vector3.RIGHT
	var up := side.cross(normal).normalized()
	return [side * cos(turn) + up * sin(turn), up * cos(turn) - side * sin(turn)]


func _spot(i: int, count: int, spread: float) -> Vector3:
	var turn := i * 2.39996 + 0.7
	var far := sqrt((i + 0.4) / count) if count > 1 else 0.0
	return Vector3(cos(turn) * far * spread, sin(turn) * far * spread + 0.02, 0.085 + _r(-0.012, 0.025))


## A flower cluster: stage 0 buds, stage 1 open.
func flowers(form: StringName, stage: int) -> void:
	_sway = 0.012
	_flutter = 0.004
	var sepal := Color("5d7a36", FOLIAGE)
	var count: int = {&"star": 3, &"rosette": 3, &"tubes": 3, &"pea": 3}[form]
	for i in count:
		var at := _spot(i, count, 0.11)
		var normal := Vector3(_r(-0.4, 0.4), _r(-0.1, 0.5), 1.0).normalized()
		var phase := _rng.randf()
		_stalk(Vector3.ZERO, at - normal * 0.012, 0.0022, Color("5d7a36", FIXED), phase)
		if stage == 0:
			var long: float = {&"star": 0.022, &"rosette": 0.02, &"tubes": 0.016, &"pea": 0.012}[form]
			_gem(at, Vector3(long * 0.55, long, long * 0.55), Color(0.82, 0.82, 0.82, BLOOM), phase)
			for k in 3:
				var axes := _face(at, normal, TAU * k / 3 + phase)
				_tri(at - normal * 0.008, at + axes[0] * long * 0.6, at + axes[1] * long * 0.3 + normal * 0.004,
					normal, sepal, sepal, sepal, phase)
			continue
		match form:
			&"star":
				var radius := _r(0.052, 0.066)
				for k in 6:
					var axes := _face(at, normal, TAU * k / 6 + phase)
					_petal(at, axes[0], axes[1], normal, radius, radius * 0.3, radius * 0.1, 0.72, 0.98 - 0.08 * (k % 2), phase)
				_gem(at + normal * 0.008, Vector3(0.011, 0.008, 0.011), Color("f1e6a4", FIXED), phase)
			&"rosette":
				var radius := _r(0.04, 0.05)
				var rings := [[5, 1.0, 0.18, 0.98], [5, 0.72, 0.42, 0.86], [4, 0.45, 0.7, 0.68]] if lod == 0 \
					else [[5, 1.0, 0.25, 0.95], [3, 0.55, 0.6, 0.75]]
				for r in rings.size():
					var ring: Array = rings[r]
					for k in int(ring[0]):
						var axes := _face(at, normal, TAU * k / ring[0] + r * 0.63 + phase)
						_petal(at + normal * r * 0.004, axes[0], axes[1], normal, radius * ring[1], radius * ring[1] * 0.52,
							radius * ring[1] * ring[2], ring[3] * 0.68, ring[3], phase)
				_gem(at + normal * 0.012, Vector3.ONE * 0.008, Color(0.6, 0.6, 0.6, BLOOM), phase)
			&"tubes":
				var tubes := 6 if lod == 0 else 4
				for k in tubes:
					var axes := _face(at, normal, TAU * k / tubes + phase)
					var out: Vector3 = (axes[0] * 0.8 + normal * 0.7).normalized()
					var end := at + out * 0.05
					var side: Vector3 = axes[1] * (0.0065 if lod == 0 else 0.011)
					var deep := Color(0.72, 0.72, 0.72, BLOOM)
					var pale := Color(1, 1, 1, BLOOM)
					_tri(at - side * 0.5, at + side * 0.5, end + side, normal, deep, deep, pale, phase)
					_tri(at - side * 0.5, end + side, end - side, normal, deep, pale, pale, phase)
					_petal(end, axes[0], axes[1], normal, 0.032, 0.016, 0.012, 0.9, 1.0, phase)
					if lod == 0:
						_stalk(end, end + out * 0.022 + axes[1] * 0.006, 0.0007, Color("f6e9b0", FIXED), phase)
			&"pea":
				for k in (5 if lod == 0 else 3):
					var spot := at + Vector3(_r(-0.025, 0.025), -k * 0.014, _r(-0.01, 0.01))
					var axes := _face(spot, normal, PI * 0.5)
					_petal(spot, axes[0], axes[1], normal, 0.022, 0.014, 0.006, 0.8, 1.0, phase)
					_petal(spot, -axes[0], axes[1], normal, 0.014, 0.008, 0.006, 0.6, 0.75, phase)


## A strand of leaves hanging from the origin.
func strand(shape: Dictionary, variant: int) -> void:
	_sway = 0.022
	_flutter = 0.007
	var length: float = [0.42, 0.62][variant]
	var size: float = shape.length * (0.9 if shape.form == &"single" else 1.0)
	var bend := _r(-0.04, 0.04)
	var point := func(t: float) -> Vector3:
		return Vector3(bend * t + sin(t * 7.0 + variant) * 0.022 * t, -length * t, 0.035 + sin(t * PI) * 0.035)
	var stalk := Color(shape.stalk, FIXED)
	var last := Vector3.ZERO
	for i in 5:
		var next: Vector3 = point.call((i + 1) / 5.0)
		_stalk(last, next, 0.004 - i * 0.0005, stalk, variant * 0.4)
		last = next
	var steps := 7 + variant * 3
	if shape.form == &"pinnate" or shape.form == &"trefoil":
		steps = 5 + variant * 2
	for i in steps:
		var t := (i + 0.6) / steps
		var at: Vector3 = point.call(t)
		var side := 1.0 if i % 2 else -1.0
		var axis := Vector3(side * _r(0.5, 1.0), -_r(0.5, 1.0), _r(0.0, 0.25))
		var normal := Vector3(_r(-0.3, 0.3), _r(0.2, 0.6), 1.0)
		var tint := _shade(Color(shape.green, FOLIAGE), _r(-0.1, 0.14) + t * 0.1)
		var rib := Color(shape.rib, FOLIAGE)
		var scale := 1.0 - 0.35 * t
		var phase := _rng.randf()
		if shape.form == &"pinnate" or shape.form == &"trefoil":
			for k in [-1, 0, 1]:
				_leaf(at, axis.rotated(Vector3.BACK, k * 0.9), normal, size * scale * (1.0 if k == 0 else 0.8),
					shape.outline, tint, rib, phase)
		else:
			_leaf(at, axis, normal, size * scale, shape.outline, tint, rib, phase)


## A wisteria raceme: florets thinning to a point.
func raceme(variant: int) -> void:
	_sway = 0.02
	_flutter = 0.004
	var length: float = [0.36, 0.52][variant]
	var stalk := Color("6f7f3c", FIXED)
	_stalk(Vector3.ZERO, Vector3(0, -length * 0.5, 0.075), 0.004, stalk, 0.0)
	_stalk(Vector3(0, -length * 0.5, 0.075), Vector3(0, -length, 0.07), 0.002, stalk, 0.0)
	var count := (48 + variant * 14) if lod == 0 else (20 + variant * 4)
	for i in count:
		var t := (i + 0.5) / count
		var turn := i * 2.39996
		var wide := 0.062 * (1.0 - t * 0.82)
		var at := Vector3(cos(turn) * wide, -0.035 - t * (length - 0.035), 0.075 + sin(turn) * wide * 0.7)
		var size := (0.028 - 0.016 * t) * (1.0 if lod == 0 else 1.55)
		var high := lerpf(1.0, 0.68, t)
		var normal := Vector3(cos(turn) * 0.7, 0.2, 1.0).normalized()
		var axes := _face(at, normal, -PI * 0.5 + cos(turn) * 0.6)
		var phase := fposmod(i * 0.137, 1.0)
		var pale := Color(high, high, high, BLOOM)
		var deep := Color(high * 0.66, high * 0.66, high * 0.66, BLOOM)
		# The broad standard petal above the darker keel.
		_tri(at - axes[1] * size, at + axes[1] * size, at - axes[0] * size * 0.8, normal, pale, pale, pale, phase)
		_tri(at - axes[1] * size * 0.6, at + axes[0] * size * 1.1, at + axes[1] * size * 0.6, normal, deep, deep, deep, phase)


## A bunch of grapes, broad at the shoulder.
func grapes(variant: int) -> void:
	_sway = 0.008
	_flutter = 0.0
	var length: float = [0.22, 0.29][variant]
	var stalk := Color("7a6a3c", FIXED)
	_stalk(Vector3.ZERO, Vector3(0, -0.07, 0.075), 0.0045, stalk, 0.0)
	var rows := [4, 7, 7, 5, 3, 1] if lod == 0 else [3, 4, 3, 1]
	var berry := (0.02 + variant * 0.0015) * (1.0 if lod == 0 else 1.5)
	for r in rows.size():
		var t := float(r) / (rows.size() - 1)
		var wide := 0.066 * (1.0 - t * t * 0.85)
		for k in int(rows[r]):
			var turn: float = TAU * k / rows[r] + r * 0.9
			var out := 0.0 if rows[r] == 1 else wide
			if rows[r] >= 7 and k == 0:
				out = 0.0
			var at := Vector3(cos(turn) * out, -0.07 - t * (length - 0.07), 0.075 + sin(turn) * out * 0.7)
			var shade := _r(0.72, 1.0)
			_gem(at, Vector3(berry, berry * 1.1, berry), Color(shade, shade, shade, BLOOM), 0.0)
