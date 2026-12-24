class_name CoverMeshes
extends RefCounted
## BM4.1: light meshes for the ground cover, built once from the species name. Blades are
## real geometry: no cutout textures, so nothing shimmers. Vertex layout: COLOR as in
## ground_cover.gdshader, CUSTOM0 as in BM4.5's wind contract (stem, branch, leaf metres; phase).

## Metres from which the light version is drawn.
const FAR := 12.0
const WITH_FAR := [&"turf", &"grass", &"tuft", &"clover"]
const GROUND := 1.0 ## COLOR.a: takes the colour of the soil below
const OWN := 0.0

static var _built: Dictionary = {}

var _tool := SurfaceTool.new()
var _rng := RandomNumberGenerator.new()
var _height := 0.1
var _lean := 0.05
var _nod := 0.0


static func mesh(species: StringName) -> ArrayMesh:
	if not _built.has(species):
		_built[species] = new()._make(species)
	return _built[species]


## The light version of a species, or the species itself where there is none.
static func far_mesh(species: StringName) -> ArrayMesh:
	return mesh(StringName("%s_far" % species) if species in WITH_FAR else species)


static func triangles(species: StringName) -> int:
	return mesh(species).surface_get_array_index_len(0) / 3


func _make(species: StringName) -> ArrayMesh:
	_rng.seed = hash(species)
	_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tool.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_HALF)
	match species:
		&"turf": # mown lawn: wide, low and even
			_wind(0.085, 0.025)
			_blades(20, 0.25, Vector2(0.045, 0.095), 0.013, 0.4)
		&"grass": # ordinary ground
			_wind(0.17, 0.05)
			_blades(18, 0.24, Vector2(0.07, 0.19), 0.013, 0.5)
		# From FAR on a blade is thinner than a pixel: fewer, wider ones of one triangle.
		&"turf_far":
			_wind(0.085, 0.025)
			_blades(9, 0.25, Vector2(0.05, 0.095), 0.026, 0.4, true)
		&"grass_far":
			_wind(0.17, 0.05)
			_blades(8, 0.24, Vector2(0.09, 0.19), 0.027, 0.5, true)
		&"tuft_far":
			_wind(0.32, 0.11)
			_blades(6, 0.09, Vector2(0.20, 0.34), 0.030, 0.55, true)
		&"clover_far":
			_wind(0.09, 0.012)
			for i in 5:
				_far_leaf()
			_bloom(_spot(0.13), 0.10, 0.018, 3, Color("e9e2dc"), Color("c9b6bd"), 0.4)
		&"tuft": # a denser clump standing above the rest
			_wind(0.32, 0.11)
			_blades(14, 0.09, Vector2(0.18, 0.34), 0.013, 0.55)
		&"tall":
			_wind(0.55, 0.20, 0.03)
			_blades(11, 0.08, Vector2(0.32, 0.58), 0.012, 0.42)
		&"seed":
			_wind(0.68, 0.24, 0.045)
			_blades(6, 0.07, Vector2(0.22, 0.42), 0.011, 0.4)
			for i in 4:
				_seed_head(i)
		&"clover":
			_wind(0.09, 0.012)
			for i in 9:
				_clover_leaf()
			for i in 2:
				_bloom(_spot(0.13), 0.10, 0.013, 5, Color("e9e2dc"), Color("c9b6bd"), 0.4)
		&"daisy":
			_wind(0.15, 0.035, 0.01)
			_blades(4, 0.08, Vector2(0.04, 0.09), 0.012, 0.6)
			for i in 3:
				_bloom(_spot(0.11), _rng.randf_range(0.09, 0.15), 0.024, 8, Color("f4f1e6"), Color("e2b13a"), 0.1)
		&"bloom_blue", &"bloom_gold", &"bloom_red":
			_wind(0.36, 0.11, 0.03)
			_blades(6, 0.08, Vector2(0.12, 0.26), 0.012, 0.5)
			var petals := {&"bloom_blue": Color("6f79c4"), &"bloom_gold": Color("e6b93f"), &"bloom_red": Color("cc5644")}
			for i in 4:
				_bloom(_spot(0.10), _rng.randf_range(0.20, 0.36), 0.028, 6, petals[species], Color("5d4a2b"), 0.35)
		&"weed": # a flat rosette of broad leaves with a yellow flower
			_wind(0.20, 0.03)
			for i in 9:
				_leaf(i * 2.4, _rng.randf_range(0.09, 0.16), 0.035, 0.22, Color("55703a"))
			_bloom(Vector3.ZERO, 0.17, 0.026, 8, Color("e8c13c"), Color("c9912a"), 0.1)
		&"fern":
			_wind(0.20, 0.035, 0.014)
			for i in 8:
				_frond(i * TAU / 8.0 + _rng.randf_range(-0.25, 0.25), _rng.randf_range(0.30, 0.44))
		&"shrub":
			_wind(0.75, 0.05, 0.012)
			for i in 90:
				_twig_leaf()
		&"pebble":
			_stone(Vector3.ZERO, Vector3(0.10, 0.055, 0.08))
			_stone(Vector3(0.14, 0, 0.05), Vector3(0.055, 0.03, 0.05))
		&"stone":
			_stone(Vector3.ZERO, Vector3(0.27, 0.17, 0.21))
			_stone(Vector3(0.27, 0, 0.13), Vector3(0.10, 0.06, 0.09))
	_tool.index()
	return _tool.commit()


## Metres at the tip in a full gust: `lean` downwind, `nod` slowly from side to side, each stem
## in its own time. Lawn grass has no nod: there the gust itself is what one sees.
func _wind(height: float, lean: float, nod := 0.0) -> void:
	_height = height
	_lean = lean
	_nod = nod


func _vertex(at: Vector3, normal: Vector3, tint: Color, phase: float, flutter := 0.0) -> void:
	var up := clampf(at.y / _height, 0.0, 1.2)
	_tool.set_color(tint)
	_tool.set_normal(normal)
	_tool.set_custom(0, Color(_lean * up * up, _nod * up * up, flutter * up, phase))
	_tool.add_vertex(at)


static func _own(tint: Color, brightness := 1.0) -> Color:
	var c := tint.srgb_to_linear() * brightness
	c.a = OWN
	return c


func _spot(reach: float) -> Vector3:
	var p := Vector2.from_angle(_rng.randf() * TAU) * reach * sqrt(_rng.randf())
	return Vector3(p.x, 0, p.y)


## Blades of two pieces that curve outwards: three triangles each.
func _blades(count: int, reach: float, heights: Vector2, width: float, curl: float, single := false) -> void:
	for i in count:
		var root := _spot(reach)
		var out := Vector2.from_angle(_rng.randf() * TAU)
		if root.length() > reach * 0.35:
			out = (out * 0.6 + Vector2(root.x, root.z).normalized()).normalized()
		var h := _rng.randf_range(heights.x, heights.y)
		var bend := Vector3(out.x, 0, out.y) * h * curl * _rng.randf_range(0.5, 1.2)
		var side := Vector3(-out.y, 0, out.x).rotated(Vector3.UP, _rng.randf_range(-0.7, 0.7)) * width * 0.5
		var phase := _rng.randf()
		var tone := _rng.randf_range(0.88, 1.12)
		var mid := root + Vector3.UP * h * 0.55 + bend * 0.32
		var tip := root + Vector3.UP * h + bend
		var foot := root + Vector3.DOWN * 0.05
		var face := side.cross(tip - root).normalized()
		var low := Color(0.62, 0.62, 0.62, GROUND)
		var middle := Color(tone, tone, tone, GROUND)
		var high := Color(1.28 * tone, 1.26 * tone, 1.12 * tone, GROUND)
		if single:
			for corner: Array in [[foot - side, low], [foot + side, low], [tip, high]]:
				_vertex(corner[0], face, corner[1], phase, 0.004)
			continue
		for corner: Array in [[foot - side, low], [foot + side, low], [mid + side * 0.8, middle],
				[foot - side, low], [mid + side * 0.8, middle], [mid - side * 0.8, middle],
				[mid - side * 0.8, middle], [mid + side * 0.8, middle], [tip, high]]:
			_vertex(corner[0], face, corner[1], phase, 0.004)


func _stem(root: Vector3, tip: Vector3, width: float, tint: Color, phase: float) -> void:
	var side := (tip - root).cross(Vector3(0.3, 0, 1)).normalized() * width * 0.5
	for p: Vector3 in [root - side, root + side, tip]:
		_vertex(p, Vector3.UP, tint, phase)


func _seed_head(i: int) -> void:
	var root := _spot(0.06)
	var out := Vector2.from_angle(i * 1.9 + _rng.randf())
	var h := _rng.randf_range(0.48, 0.68)
	var tip := root + Vector3(out.x * 0.13, h, out.y * 0.13)
	var phase := _rng.randf()
	_stem(root + Vector3.DOWN * 0.05, tip, 0.010, _own(Color("8c8a55")), phase)
	var tone := _own(Color("c3ad72"))
	var along := (tip - root).normalized()
	for turn in 2:
		var side := along.cross(Vector3(cos(turn * 1.6), 0, sin(turn * 1.6))).normalized() * 0.014
		var base := tip - along * 0.11
		var belly := tip - along * 0.065
		for p: Vector3 in [base, belly + side, belly - side, belly - side, belly + side, tip + along * 0.02]:
			_vertex(p, side.cross(along).normalized(), tone, phase, 0.004)


func _clover_leaf() -> void:
	var root := _spot(0.15)
	var h := _rng.randf_range(0.035, 0.075)
	var phase := _rng.randf()
	var tint := _own(Color("4f7a3c"), _rng.randf_range(0.85, 1.15))
	var pale := _own(Color("5d8a48"))
	var spin := _rng.randf() * TAU
	for k in 3:
		var a := spin + k * TAU / 3.0
		var centre := root + Vector3.UP * h
		var left := centre + Vector3(cos(a - 0.62), 0.22, sin(a - 0.62)) * 0.024
		var right := centre + Vector3(cos(a + 0.62), 0.22, sin(a + 0.62)) * 0.024
		var end := centre + Vector3(cos(a), 0.12, sin(a)) * 0.031
		for corner: Array in [[left, tint], [end, tint], [centre, tint], [right, pale], [centre, pale], [end, pale]]:
			_vertex(corner[0], Vector3.UP, corner[1], phase)


func _far_leaf() -> void:
	var centre := _spot(0.15) + Vector3.UP * 0.055
	var spin := _rng.randf() * TAU
	var tint := _own(Color("4f7a3c"), _rng.randf_range(0.85, 1.15))
	for k in 3:
		var a := spin + k * TAU / 3.0
		_vertex(centre + Vector3(cos(a), 0.1, sin(a)) * 0.036, Vector3.UP, tint, 0.0)


## A stem with a flat or cupped flower head of `petals` triangles.
func _bloom(root: Vector3, h: float, size: float, petals: int, tint: Color, eye: Color, cup: float) -> void:
	var out := _spot(0.05)
	var top := root + Vector3.UP * h + out
	var phase := _rng.randf()
	_stem(root + Vector3.DOWN * 0.03, top, 0.007, _own(Color("4d6a35")), phase)
	var outer := _own(tint, _rng.randf_range(0.9, 1.08))
	var inner := _own(eye)
	var spin := _rng.randf() * TAU
	var tilt := Basis(Vector3(1, 0, 0), _rng.randf_range(-0.35, 0.35))
	for k in petals:
		var a := spin + k * TAU / petals
		var half := PI / petals * 0.92
		var left := tilt * (Vector3(cos(a - half), cup, sin(a - half)) * size)
		var right := tilt * (Vector3(cos(a + half), cup, sin(a + half)) * size)
		_vertex(top, Vector3.UP, outer, phase, 0.003)
		_vertex(top + left, Vector3.UP, outer, phase, 0.003)
		_vertex(top + right, Vector3.UP, outer, phase, 0.003)
	for k in 3: # the eye, a hair above the petals
		var a := spin + k * TAU / 3.0
		_vertex(top + tilt * (Vector3(cos(a), cup + 0.35, sin(a)) * size * 0.42), Vector3.UP, inner, phase, 0.003)


func _leaf(angle: float, length: float, width: float, rise: float, tint: Color) -> void:
	var out := Vector3(cos(angle), 0, sin(angle))
	var side := Vector3(-out.z, 0, out.x) * width * 0.5
	var mid := out * length * 0.55 + Vector3.UP * length * (rise + 0.12)
	var tip := out * length + Vector3.UP * length * rise
	var tone := _own(tint, _rng.randf_range(0.85, 1.15))
	var dark := _own(tint, 0.6)
	var phase := _rng.randf()
	for corner: Array in [[Vector3.DOWN * 0.02, dark], [mid - side, tone], [mid + side, tone],
			[mid - side, tone], [tip, tone], [mid + side, tone]]:
		_vertex(corner[0], Vector3.UP, corner[1], phase)


## An arching frond: a narrow spine with leaflets getting shorter towards the tip.
func _frond(angle: float, length: float) -> void:
	var out := Vector3(cos(angle), 0, sin(angle))
	var side := Vector3(-out.z, 0, out.x)
	var phase := _rng.randf()
	var tint := Color("4c7a3a")
	var arch := func(t: float) -> Vector3:
		return out * length * t + Vector3.UP * length * (1.25 * t - 0.95 * t * t)
	for k in 7:
		var t := 0.16 + k * 0.13
		var at: Vector3 = arch.call(t)
		var next: Vector3 = arch.call(minf(t + 0.11, 1.0))
		var reach := length * 0.30 * (1.05 - t)
		var tone := _own(tint, 0.65 + 0.55 * t)
		for s: float in [-1.0, 1.0]:
			_vertex(at, Vector3.UP, tone, phase, 0.006)
			_vertex(next, Vector3.UP, tone, phase, 0.006)
			_vertex(at.lerp(next, 1.2) + side * s * reach - Vector3.UP * reach * 0.2, Vector3.UP, tone * 1.1, phase, 0.006)


func _twig_leaf() -> void:
	var dir := Vector3(_rng.randfn(), absf(_rng.randfn()) * 0.9 + 0.12, _rng.randfn()).normalized()
	var centre := dir * Vector3(0.40, 0.62, 0.40) * _rng.randf_range(0.55, 1.0)
	var a := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized() * 0.085
	var b := a.cross(dir).normalized() * 0.05
	var tone := _own(Color("55783a"), 0.5 + 0.75 * clampf(centre.y / 0.62, 0.0, 1.0))
	var phase := _rng.randf()
	for p: Vector3 in [centre - a, centre + b, centre - b, centre - b, centre + b, centre + a]:
		_vertex(p, dir, tone, phase, 0.012)


## A faceted, half-buried stone.
func _stone(at: Vector3, size: Vector3) -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 7
	ball.rings = 3
	var arrays := ball.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, order.size(), 3):
		var face: Array[Vector3] = []
		for k in 3:
			var p := points[order[i + k]]
			p *= 1.0 + 0.16 * sin(p.x * 5.1 + p.z * 7.7 + size.x * 40.0)
			face.append(at + p * size + Vector3.UP * size.y * 0.35)
		var normal := (face[2] - face[0]).cross(face[1] - face[0])
		if normal.length_squared() < 0.0000001:
			continue
		normal = normal.normalized()
		var tone := _own(Color("8d877b"), 0.75 + 0.35 * normal.y)
		for p in face:
			_tool.set_color(tone)
			_tool.set_normal(normal)
			_tool.set_custom(0, Color(0, 0, 0, 0))
			_tool.add_vertex(p)
