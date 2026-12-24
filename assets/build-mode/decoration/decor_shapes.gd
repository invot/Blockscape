extends RefCounted
## BM9.2: draws every decoration item in real metres, in the frames of the interface file.
## Level 1 keeps the silhouette. Deterministic. Use decor_library.gd, not this file.

const Mesher := preload("res://assets/build-mode/decoration/decor_mesher.gd")
const Climbers := preload("res://assets/build-mode/climbers/climber_library.gd")

const LEAF := Color("4f7d3a")
const LEAF_DARK := Color("3c6130")
const SOIL := Color("4a3426")
const TIMBER := Color("a97847")
const STONE := Color("b9b4aa")
const DARK := Color("2e3033")
const GLASS := Color("bcd9e0")
const LAMP := Color("ffd9a0")
const CHALK := Color("e9e6da")
const SLATE := Color("2c3532")
const CARD := Color("b08a5e")
const PRODUCE: Array = [Color("c8402f"), Color("e09b2d"), Color("77a137")]
## Seven segments: top, upper right, lower right, bottom, lower left, upper left, middle.
const DIGITS := {
	"0": 0b0111111, "1": 0b0000110, "2": 0b1011011, "3": 0b1001111, "4": 0b1100110,
	"5": 0b1101101, "6": 0b1111101, "7": 0b0000111, "8": 0b1111111, "9": 0b1101111,
	"A": 0b1110111, "B": 0b1111100, "C": 0b0111001, "-": 0b1000000,
}

var m: RefCounted = Mesher.new()
var lod := 0
var _rng := RandomNumberGenerator.new()


static func build(id: StringName, level: int, text: String) -> ArrayMesh:
	var shapes := new()
	shapes.lod = level
	shapes._rng.seed = hash(String(id))
	if id == &"house_number":
		shapes._house_number(text)
	else:
		shapes.call("_" + String(id))
	return shapes.m.commit()


func _sides(near: int) -> int:
	return near if lod == 0 else 4 if near <= 8 else 8


## A clump of foliage filling the box centre +- radii: a core, leaf clusters and blooms.
func _bush(centre: Vector3, radii: Vector3, blooms: int, clusters := 5) -> void:
	var within := AABB(centre - radii, radii * 2.0)
	m.paint(0, LEAF_DARK if lod == 0 else LEAF, 0.85)
	m.ball(centre, radii if lod == 1 else radii * Vector3(0.82, 0.82, 0.82), 1 if lod == 1 else 2)
	if lod == 0:
		# The six tips keep the clump exactly as wide as declared.
		for axis in 3:
			for side: float in [-1.0, 1.0]:
				var out := Vector3.ZERO
				out[axis] = side
				var across := Vector3.ZERO
				across[(axis + 1) % 3] = 0.18 * radii[(axis + 1) % 3]
				m.paint(0, LEAF, 0.85)
				m.tri(centre + out * radii, centre + out * radii * 0.6 + across, centre + out * radii * 0.6 - across, out)
		var leaf := Climbers.mesh(&"honeysuckle", &"leaf", 1, 0, 1)
		var size := clampf(radii.x * 4.0, 0.5, 1.2)
		for i in clusters:
			var turn := TAU * i / clusters
			var lift := _rng.randf_range(-0.2, 0.7)
			var basis := Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, -lift)
			m.paint(0, LEAF.lightened(_rng.randf_range(0.0, 0.18)), 0.85)
			m.add_mesh(leaf, Transform3D(basis.scaled_local(Vector3.ONE * size),
				centre + basis.z * radii.x * 0.55), within)
	for i in (blooms if lod == 0 else mini(blooms, 2)):
		var turn := TAU * i / maxi(blooms, 1) + 0.5
		var lift := _rng.randf_range(0.1, 1.0)
		var out := Vector3(cos(turn) * cos(lift), sin(lift), sin(turn) * cos(lift))
		var dot := minf(minf(radii.x, radii.z) * 0.2, 0.045) * (1.0 if lod == 0 else 1.6)
		m.paint(2, Color.WHITE, 0.6)
		m.ball(centre + out * (radii - Vector3.ONE * dot), Vector3.ONE * dot, 1)


func _pot(base: Vector3, rim: float, height: float) -> void:
	m.paint(1, Color.WHITE, 0.65)
	if lod == 1:
		m.round_part(base, rim * 0.7, rim, height, 8)
		return
	m.round_part(base, rim * 0.68, rim * 0.9, height * 0.84, _sides(12), false, true)
	m.round_part(base + Vector3(0, height * 0.84, 0), rim, rim, height * 0.16, _sides(12), false, true)
	m.paint(0, SOIL, 0.95)
	m.round_part(base + Vector3(0, height * 0.9, 0), rim, rim, 0.01, _sides(12))


func _pot_round() -> void:
	_pot(Vector3.ZERO, 0.19, 0.3)
	_bush(Vector3(0, 0.42, 0), Vector3(0.21, 0.18, 0.21), 7)


func _pot_tall() -> void:
	m.paint(1, Color.WHITE, 0.5)
	m.round_part(Vector3.ZERO, 0.13, 0.18, 0.58, _sides(12), false, true)
	m.round_part(Vector3(0, 0.58, 0), 0.2, 0.2, 0.05, _sides(12), false, true)
	m.paint(0, SOIL, 0.95)
	m.round_part(Vector3(0, 0.6, 0), 0.19, 0.19, 0.01, _sides(12))
	_bush(Vector3(0, 0.83, 0), Vector3(0.19, 0.22, 0.19), 6)


func _pot_cluster() -> void:
	_pot(Vector3(-0.235, 0, -0.035), 0.19, 0.34)
	_bush(Vector3(-0.235, 0.45, -0.035), Vector3(0.19, 0.15, 0.19), 3, 1)
	_pot(Vector3(0.165, 0, -0.065), 0.16, 0.26)
	_bush(Vector3(0.165, 0.36, -0.065), Vector3(0.16, 0.14, 0.16), 3, 1)
	_pot(Vector3(0.305, 0, 0.105), 0.12, 0.18)
	_bush(Vector3(0.305, 0.25, 0.105), Vector3(0.12, 0.09, 0.12), 1, 1)


func _row_of_bushes(width: float, y: float, z: float, radius_y: float, radius_z: float, count: int) -> void:
	var step := width / count
	for i in count:
		_bush(Vector3(-width * 0.5 + step * (i + 0.5), y, z), Vector3(step * 0.5, radius_y, radius_z), 3, 3)


func _planter_box() -> void:
	m.paint(1, Color.WHITE, 0.7)
	m.span(Vector3(-0.47, 0.04, -0.15), Vector3(0.47, 0.38, 0.15))
	for x: float in [-0.47, 0.47] if lod == 0 else []:
		for z: float in [-0.15, 0.15]:
			m.box(Vector3(x, 0.21, z), Vector3(0.06, 0.42, 0.05))
	m.span(Vector3(-0.5, 0.36, -0.175), Vector3(0.5, 0.41, 0.175))
	m.paint(0, SOIL, 0.95)
	m.span(Vector3(-0.46, 0.4, -0.14), Vector3(0.46, 0.415, 0.14))
	_row_of_bushes(0.96, 0.52, 0.0, 0.13, 0.15, 3)


func _planter_trough() -> void:
	m.paint(1, Color.WHITE, 0.4, 0.55)
	m.span(Vector3(-0.7, 0.06, -0.225), Vector3(0.7, 0.52, 0.225))
	m.paint(0, DARK, 0.6, 0.3)
	m.span(Vector3(-0.66, 0.0, -0.19), Vector3(0.66, 0.06, 0.19))
	m.paint(0, SOIL, 0.95)
	m.span(Vector3(-0.67, 0.52, -0.2), Vector3(0.67, 0.53, 0.2))
	_row_of_bushes(1.34, 0.65, 0.0, 0.15, 0.2, 4)


func _window_box() -> void:
	m.paint(1, Color.WHITE, 0.7)
	m.span(Vector3(-0.47, -0.2, 0.01), Vector3(0.47, -0.03, 0.19))
	m.span(Vector3(-0.5, -0.04, 0.0), Vector3(0.5, 0.0, 0.21))
	m.paint(0, DARK, 0.5, 0.4)
	for x: float in [-0.35, 0.35]:
		m.bar(Vector3(x, -0.2, 0.18), Vector3(x, -0.18, 0.012), 0.022)
	_row_of_bushes(0.96, 0.08, 0.11, 0.11, 0.11, 3)
	if lod == 0:
		var trail := Climbers.mesh(&"ivy", &"hang", 0, 0, 1)
		m.paint(0, LEAF, 0.85)
		for x: float in [-0.3, 0.06, 0.34]:
			m.add_mesh(trail, Transform3D(Basis.from_scale(Vector3(0.7, 0.3, 0.7)), Vector3(x, 0.0, 0.215)),
				AABB(Vector3(-0.5, -0.19, 0.0), Vector3(1.0, 0.19, 0.24)))
	m.paint(0, LEAF, 0.85)
	m.span(Vector3(-0.02, -0.19, 0.225), Vector3(0.02, -0.04, 0.24))


func _hanging_basket() -> void:
	m.paint(1, Color.WHITE, 0.45, 0.6)
	m.span(Vector3(-0.04, -0.05, 0.0), Vector3(0.04, 0.05, 0.015))
	m.bar(Vector3(0, 0.0, 0.0), Vector3(0, 0.0, 0.3), 0.025)
	if lod == 0:
		m.bar(Vector3(0, -0.14, 0.01), Vector3(0, -0.005, 0.2), 0.016)
		for i in 3:
			var turn := TAU * i / 3 + 0.5
			m.bar(Vector3(0, 0, 0.29), Vector3(cos(turn) * 0.15, -0.34, 0.29 + sin(turn) * 0.15), 0.008)
	m.paint(0, Color("6b4a2f"), 0.95)
	m.round_part(Vector3(0, -0.5, 0.29), 0.07, 0.17, 0.16, _sides(12), true, true)
	_bush(Vector3(0, -0.33, 0.29), Vector3(0.21, 0.14, 0.21), 7)
	m.paint(0, LEAF, 0.85)
	m.tri(Vector3(-0.05, -0.45, 0.45), Vector3(0.05, -0.45, 0.45), Vector3(0, -0.65, 0.45), Vector3.BACK)


func _shutter_louvre() -> void:
	m.paint(1, Color.WHITE, 0.6)
	for x: float in [0.0, 0.39]:
		m.span(Vector3(x, 0.0, 0.0), Vector3(x + 0.06, 1.2, 0.045))
	for y: float in [0.0, 0.57, 1.12]:
		m.span(Vector3(0.06, y, 0.0), Vector3(0.39, y + 0.08, 0.045))
	m.paint(1, Color(0.82, 0.82, 0.82), 0.6)
	if lod == 1:
		m.span(Vector3(0.06, 0.08, 0.005), Vector3(0.39, 1.12, 0.02))
		return
	var slats := 12
	for i in slats:
		var y := 0.11 + 0.98 * i / slats
		if absf(y - 0.6) < 0.05:
			continue
		m.box_at(Transform3D(Basis(Vector3.RIGHT, 0.55), Vector3(0.225, y + 0.02, 0.022)), Vector3(0.33, 0.065, 0.012))
	m.paint(0, DARK, 0.5, 0.5)
	m.span(Vector3(0.03, 0.55, 0.04), Vector3(0.07, 0.65, 0.05))


func _shutter_board() -> void:
	m.paint(1, Color.WHITE, 0.7)
	for i in 3:
		m.span(Vector3(0.152 * i, 0.0, 0.0), Vector3(0.152 * i + 0.146, 1.2, 0.03))
	m.paint(1, Color(0.85, 0.85, 0.85), 0.7)
	for y: float in [0.16, 0.96]:
		m.span(Vector3(0.02, y, 0.03), Vector3(0.43, y + 0.09, 0.042))
	m.paint(2, Color.WHITE, 0.5, 0.5)
	for y: float in [0.19, 0.99]:
		m.span(Vector3(0.0, y, 0.042), Vector3(0.3, y + 0.03, 0.05))


func _back_plate(width: float, low: float, high: float) -> void:
	m.paint(1, Color.WHITE, 0.45, 0.55)
	m.span(Vector3(-width * 0.5, low, 0.0), Vector3(width * 0.5, high, 0.02))


func _light_lantern() -> void:
	_back_plate(0.1, -0.12, 0.12)
	m.bar(Vector3(0, 0.02, 0.01), Vector3(0, 0.16, 0.15), 0.022)
	m.round_part(Vector3(0, 0.1, 0.15), 0.11, 0.02, 0.11, _sides(8), true, true)
	m.round_part(Vector3(0, -0.21, 0.15), 0.035, 0.07, 0.04, _sides(8), true, true)
	m.paint(0, LAMP, 0.2, 0.0, 0.5)
	m.round_part(Vector3(0, -0.17, 0.15), 0.062, 0.085, 0.27, _sides(8), false, false)
	if lod == 0:
		m.paint(1, Color.WHITE, 0.45, 0.55)
		for i in 4:
			var turn := TAU * i / 4
			var out := Vector3(cos(turn), 0, sin(turn))
			m.bar(Vector3(0, -0.17, 0.15) + out * 0.062, Vector3(0, 0.1, 0.15) + out * 0.087, 0.012)


func _light_globe() -> void:
	_back_plate(0.14, -0.07, 0.07)
	m.bar(Vector3(0, 0.0, 0.01), Vector3(0, 0.0, 0.17), 0.03)
	m.round_part(Vector3(0, -0.02, 0.17), 0.055, 0.04, 0.05, _sides(8), true, true)
	m.paint(0, LAMP, 0.25, 0.0, 0.55)
	m.ball(Vector3(0, -0.06 - 0.11 + 0.14, 0.17), Vector3(0.11, 0.14, 0.11), 3 if lod == 0 else 1)
	m.paint(1, Color.WHITE, 0.45, 0.55)
	m.round_part(Vector3(0, 0.1, 0.17), 0.06, 0.01, 0.07, _sides(8), true, true)


func _light_gooseneck() -> void:
	_back_plate(0.11, -0.08, 0.08)
	var path: Array[Vector3] = [Vector3(0, 0, 0.01), Vector3(0, 0.14, 0.12), Vector3(0, 0.18, 0.28), Vector3(0, 0.12, 0.41)]
	for i in path.size() - 1:
		m.bar(path[i], path[i + 1], 0.024)
	m.paint(2, Color.WHITE, 0.4, 0.4)
	m.round_part(Vector3(0, -0.04, 0.41), 0.17, 0.05, 0.16, _sides(12), true, false)
	m.paint(0, LAMP, 0.2, 0.0, 0.6)
	m.round_part(Vector3(0, -0.045, 0.41), 0.1, 0.1, 0.02, _sides(8), false, true)
	m.paint(1, Color.WHITE, 0.45, 0.55)
	m.span(Vector3(-0.02, -0.18, 0.0), Vector3(0.02, -0.08, 0.015))


func _light_bollard() -> void:
	m.paint(1, Color.WHITE, 0.45, 0.55)
	m.round_part(Vector3.ZERO, 0.09, 0.075, 0.08, _sides(12), true)
	m.round_part(Vector3(0, 0.08, 0), 0.055, 0.055, 0.6, _sides(12), false)
	m.round_part(Vector3(0, 0.79, 0), 0.09, 0.05, 0.06, _sides(12), true, true)
	m.paint(0, LAMP, 0.2, 0.0, 0.55)
	m.round_part(Vector3(0, 0.68, 0), 0.06, 0.06, 0.11, _sides(12), false)


func _mailbox_post() -> void:
	m.paint(0, TIMBER, 0.8)
	m.span(Vector3(-0.05, 0.0, -0.06), Vector3(0.05, 0.9, 0.04))
	m.paint(1, Color.WHITE, 0.45, 0.35)
	m.span(Vector3(-0.12, 0.9, -0.23), Vector3(0.12, 1.08, 0.21))
	m.round_at(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 1.08, -0.23)), 0.12, 0.12, 0.44, _sides(12), true, true)
	m.paint(0, DARK, 0.5, 0.4)
	m.span(Vector3(-0.015, 1.06, 0.21), Vector3(0.015, 1.09, 0.23))
	m.paint(2, Color.WHITE, 0.5, 0.2)
	m.span(Vector3(0.12, 0.98, -0.05), Vector3(0.14, 1.22, -0.02))
	m.span(Vector3(0.12, 1.14, -0.02), Vector3(0.14, 1.22, 0.08))
	m.paint(1, Color.WHITE, 0.45, 0.35)
	m.span(Vector3(-0.14, 0.92, -0.1), Vector3(-0.12, 0.98, 0.0))


func _mailbox_wall() -> void:
	m.paint(1, Color.WHITE, 0.45, 0.35)
	m.span(Vector3(-0.18, -0.22, 0.0), Vector3(0.18, 0.18, 0.12))
	m.box_at(Transform3D(Basis(Vector3.RIGHT, 0.0), Vector3(0, 0.2, 0.065)), Vector3(0.38, 0.04, 0.13))
	m.paint(2, Color.WHITE, 0.35, 0.8)
	m.span(Vector3(-0.12, 0.08, 0.12), Vector3(0.12, 0.11, 0.14))
	m.span(Vector3(-0.07, -0.13, 0.12), Vector3(0.07, -0.05, 0.128))


func _mailbox_bank() -> void:
	m.paint(1, Color.WHITE, 0.45, 0.6)
	m.span(Vector3(-0.5, -0.35, 0.0), Vector3(0.5, 0.35, 0.13))
	for column in 4:
		for row in 3 if lod == 0 else 1:
			var x := -0.475 + column * 0.24
			var y := -0.325 + row * 0.22
			m.paint(2, Color.WHITE, 0.5, 0.2)
			m.span(Vector3(x, y, 0.13), Vector3(x + 0.23, y + (0.21 if lod == 0 else 0.65), 0.145))
			if lod == 0:
				m.paint(0, DARK, 0.4, 0.5)
				m.span(Vector3(x + 0.05, y + 0.14, 0.145), Vector3(x + 0.18, y + 0.16, 0.16))


static func number_text(text: String) -> String:
	var out := ""
	for letter in text.to_upper():
		if DIGITS.has(letter) and out.length() < 4:
			out += letter
	return out if not out.is_empty() else "12"


func _house_number(text: String) -> void:
	var digits := number_text(text)
	var width := 0.12 + 0.11 * digits.length()
	m.paint(1, Color.WHITE, 0.5, 0.1)
	m.span(Vector3(-width * 0.5, -0.1, 0.0), Vector3(width * 0.5, 0.1, 0.02))
	m.paint(2, Color.WHITE, 0.35, 0.6)
	var x := -0.055 * digits.length() + 0.055
	for letter in digits:
		var bits: int = DIGITS[letter]
		# [centre x, centre y, width, height] of each segment.
		var bars := [[0.0, 0.058, 0.07, 0.016], [0.028, 0.029, 0.016, 0.07], [0.028, -0.029, 0.016, 0.07],
			[0.0, -0.058, 0.07, 0.016], [-0.028, -0.029, 0.016, 0.07], [-0.028, 0.029, 0.016, 0.07], [0.0, 0.0, 0.07, 0.016]]
		for i in 7:
			if bits & (1 << i):
				m.box(Vector3(x + bars[i][0], bars[i][1], 0.025), Vector3(bars[i][2], bars[i][3], 0.01))
		x += 0.11


func _bench() -> void:
	m.paint(1, Color.WHITE, 0.7)
	if lod == 1:
		m.span(Vector3(-0.7, 0.42, -0.13), Vector3(0.7, 0.46, 0.28 - 0.005))
		m.span(Vector3(-0.7, 0.6, -0.245), Vector3(0.7, 0.86, -0.215))
		m.paint(2, Color.WHITE, 0.45, 0.6)
		for x: float in [-0.64, 0.64]:
			m.span(Vector3(x - 0.025, 0.0, 0.18), Vector3(x + 0.025, 0.42, 0.23))
			m.span(Vector3(x - 0.025, 0.0, -0.265), Vector3(x + 0.025, 0.6, -0.215))
		return
	for i in 3:
		var z := -0.13 + i * 0.145
		m.span(Vector3(-0.7, 0.43, z), Vector3(0.7, 0.46, z + 0.12))
	for y: float in [0.6, 0.75]:
		m.span(Vector3(-0.7, y, -0.245), Vector3(0.7, y + 0.11, -0.215))
	m.paint(2, Color.WHITE, 0.45, 0.6)
	for x: float in [-0.64, 0.64]:
		m.bar(Vector3(x, 0.02, 0.22), Vector3(x, 0.44, 0.19), 0.045)
		m.bar(Vector3(x, 0.02, -0.21), Vector3(x, 0.84, -0.253), 0.044)
		m.span(Vector3(x - 0.03, 0.0, -0.275), Vector3(x + 0.03, 0.03, 0.275))
		m.span(Vector3(x - 0.035, 0.6, -0.22), Vector3(x + 0.035, 0.635, 0.24))
		m.bar(Vector3(x, 0.44, 0.19), Vector3(x, 0.61, 0.2), 0.035)


func _chair_bistro() -> void:
	m.paint(2, Color.WHITE, 0.6, 0.1)
	m.round_part(Vector3(0, 0.44, 0.02), 0.2, 0.2, 0.03, _sides(12), true, true)
	m.paint(1, Color.WHITE, 0.4, 0.65)
	if lod == 1:
		for x: float in [-0.17, 0.17]:
			m.span(Vector3(x - 0.012, 0.0, 0.14), Vector3(x + 0.012, 0.44, 0.165))
			m.span(Vector3(x - 0.012, 0.0, -0.18), Vector3(x + 0.012, 0.88, -0.155))
		m.paint(2, Color.WHITE, 0.6, 0.1)
		m.span(Vector3(-0.16, 0.7, -0.18), Vector3(0.16, 0.86, -0.155))
		return
	for x: float in [-1.0, 1.0]:
		m.bar(Vector3(x * 0.208, 0.005, 0.228), Vector3(x * 0.13, 0.45, 0.13), 0.022)
		m.bar(Vector3(x * 0.208, 0.005, -0.228), Vector3(x * 0.15, 0.45, -0.11), 0.022)
		m.bar(Vector3(x * 0.15, 0.45, -0.11), Vector3(x * 0.16, 0.78, -0.19), 0.022)
		m.bar(Vector3(x * 0.16, 0.78, -0.19), Vector3(x * 0.07, 0.87, -0.205), 0.022)
		m.span(Vector3(x * 0.2 - 0.02, 0.0, 0.215), Vector3(x * 0.2 + 0.02, 0.012, 0.24))
		m.span(Vector3(x * 0.2 - 0.02, 0.0, -0.24), Vector3(x * 0.2 + 0.02, 0.012, -0.215))
	m.span(Vector3(-0.072, 0.86, -0.216), Vector3(0.072, 0.88, -0.194))
	m.paint(2, Color.WHITE, 0.6, 0.1)
	m.span(Vector3(-0.15, 0.67, -0.178), Vector3(0.15, 0.73, -0.162))


func _chair_slat() -> void:
	m.paint(1, Color.WHITE, 0.7)
	for i in 4:
		var z := -0.19 + i * 0.11
		m.span(Vector3(-0.22, 0.44, z), Vector3(0.22, 0.465, z + 0.09))
	for y: float in [0.62, 0.77]:
		m.span(Vector3(-0.22, y, -0.235), Vector3(0.22, y + 0.09, -0.21))
	m.paint(2, Color.WHITE, 0.45, 0.6)
	for x: float in [-0.215, 0.215]:
		m.span(Vector3(x - 0.015, 0.0, 0.22), Vector3(x + 0.015, 0.45, 0.25))
		m.span(Vector3(x - 0.015, 0.0, -0.25), Vector3(x + 0.015, 0.86, -0.22))
		m.span(Vector3(x - 0.015, 0.41, -0.22), Vector3(x + 0.015, 0.44, 0.22))


func _table_round() -> void:
	m.paint(1, Color.WHITE, 0.45, 0.2)
	m.round_part(Vector3(0, 0.72, 0), 0.35, 0.35, 0.03, _sides(16) if lod == 0 else 8, true, true)
	m.paint(2, Color.WHITE, 0.45, 0.6)
	m.round_part(Vector3(0, 0.03, 0), 0.03, 0.03, 0.69, _sides(8), false)
	m.round_part(Vector3.ZERO, 0.24, 0.1, 0.04, _sides(12), true)


func _table_square() -> void:
	m.paint(1, Color.WHITE, 0.7)
	for i in 5:
		var z := -0.35 + i * 0.142
		m.span(Vector3(-0.35, 0.72, z), Vector3(0.35, 0.75, z + 0.132))
	m.paint(2, Color.WHITE, 0.45, 0.6)
	for x: float in [-0.29, 0.29]:
		for z: float in [-0.29, 0.29]:
			m.span(Vector3(x - 0.02, 0.0, z - 0.02), Vector3(x + 0.02, 0.72, z + 0.02))
	m.span(Vector3(-0.31, 0.68, -0.31), Vector3(0.31, 0.72, 0.31))


func _parasol() -> void:
	m.paint(2, Color.WHITE, 0.4, 0.6)
	m.round_part(Vector3.ZERO, 0.25, 0.2, 0.06, _sides(12), true)
	m.round_part(Vector3(0, 0.06, 0), 0.025, 0.025, 2.28, _sides(8), false)
	m.round_part(Vector3(0, 2.34, 0), 0.04, 0.001, 0.06, _sides(8), false, true)
	m.paint(1, Color.WHITE, 0.95)
	m.round_part(Vector3(0, 1.98, 0), 0.95, 0.04, 0.38, 12 if lod == 0 else 8, false)
	m.paint(1, Color(0.86, 0.86, 0.86), 0.95)
	m.round_part(Vector3(0, 1.88, 0), 0.95, 0.95, 0.1, 12 if lod == 0 else 8, false)


func _menu_lines(frame: Transform3D, width: float, top: float, rows: int) -> void:
	if lod == 1:
		return
	m.paint(0, CHALK, 0.9)
	m.box_at(frame * Transform3D(Basis.IDENTITY, Vector3(0, top, 0)), Vector3(width * 0.7, 0.05, 0.006))
	for i in rows:
		var y := top - 0.11 - i * 0.08
		var long := width * (0.45 + 0.08 * (i % 2))
		m.box_at(frame * Transform3D(Basis.IDENTITY, Vector3(-width * 0.32 + long * 0.5, y, 0)), Vector3(long, 0.018, 0.006))
		m.box_at(frame * Transform3D(Basis.IDENTITY, Vector3(width * 0.3, y, 0)), Vector3(width * 0.1, 0.018, 0.006))


func _menu_aframe() -> void:
	for side: float in [-1.0, 1.0]:
		var basis := Basis(Vector3.RIGHT, -side * 0.27)
		var frame := Transform3D(basis, Vector3(0, 0.475, side * 0.135))
		m.paint(1, Color.WHITE, 0.7)
		for x: float in [-0.275, 0.275]:
			m.box_at(frame * Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)), Vector3(0.05, 0.975, 0.03))
		for y: float in [-0.31, 0.43]:
			m.box_at(frame * Transform3D(Basis.IDENTITY, Vector3(0, y, 0)), Vector3(0.5, 0.08, 0.028))
		m.paint(0, SLATE, 0.9)
		m.box_at(frame * Transform3D(Basis.IDENTITY, Vector3(0, 0.06, 0)), Vector3(0.5, 0.66, 0.016))
		var front := frame * Transform3D(Basis(Vector3.UP, 0.0 if side > 0.0 else PI), Vector3(0, 0, side * 0.012))
		_menu_lines(front, 0.5, 0.31, 6)


func _menu_wall() -> void:
	m.paint(0, SLATE, 0.9)
	m.span(Vector3(-0.24, -0.34, 0.0), Vector3(0.24, 0.34, 0.025))
	m.paint(1, Color.WHITE, 0.7)
	for x: float in [-0.275, 0.235]:
		m.span(Vector3(x, -0.375, 0.0), Vector3(x + 0.04, 0.375, 0.05))
	for y: float in [-0.375, 0.335]:
		m.span(Vector3(-0.235, y, 0.0), Vector3(0.235, y + 0.04, 0.05))
	_menu_lines(Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.028)), 0.46, 0.26, 6)


func _display_stand() -> void:
	m.paint(1, Color.WHITE, 0.75)
	for x: float in [-0.57, 0.57]:
		for z: float in [-0.32, 0.32]:
			m.span(Vector3(x - 0.03, 0.0, z - 0.03), Vector3(x + 0.03, 0.55 if z > 0 else 0.78, z + 0.03))
	var slope := Transform3D(Basis(Vector3.RIGHT, 0.3), Vector3(0, 0.66, 0))
	m.box_at(slope, Vector3(1.18, 0.04, 0.66))
	for i in 3:
		var x := -0.39 + i * 0.39
		m.paint(0, TIMBER, 0.85)
		for side: float in [-0.175, 0.175] if lod == 0 else []:
			m.box_at(slope * Transform3D(Basis.IDENTITY, Vector3(x + side, 0.085, 0)), Vector3(0.02, 0.13, 0.6))
		for side: float in [-0.3, 0.3] if lod == 0 else []:
			m.box_at(slope * Transform3D(Basis.IDENTITY, Vector3(x, 0.085, side)), Vector3(0.33, 0.13, 0.02))
		m.paint(0, PRODUCE[i], 0.55)
		if lod == 1:
			m.box_at(slope * Transform3D(Basis.IDENTITY, Vector3(x, 0.1, 0)), Vector3(0.3, 0.08, 0.56))
			continue
		for column in 2:
			for row in 4:
				m.ball((slope * Vector3(x - 0.07 + column * 0.14, 0.11, -0.21 + row * 0.14)), Vector3.ONE * 0.068, 1)
	m.paint(2, Color.WHITE, 0.8)
	m.span(Vector3(-0.6, 0.38, 0.33), Vector3(0.6, 0.54, 0.35))
	if lod == 1:
		return
	m.paint(1, Color.WHITE, 0.75)
	m.span(Vector3(-0.05, 0.93, -0.35), Vector3(0.05, 0.95, -0.33))
	m.bar(Vector3(0, 0.7, -0.34), Vector3(0, 0.93, -0.34), 0.02)


func _display_rack() -> void:
	m.paint(1, Color.WHITE, 0.4, 0.6)
	for x: float in [-0.435, 0.435]:
		for z: float in [-0.21, 0.21]:
			m.span(Vector3(x - 0.015, 0.0, z - 0.015), Vector3(x + 0.015, 1.4, z + 0.015))
	for i in 3:
		var y := 0.18 + i * 0.46
		m.paint(1, Color.WHITE, 0.4, 0.6)
		m.span(Vector3(-0.45, y, -0.225), Vector3(0.45, y + 0.03, 0.225))
		if lod == 1:
			m.paint(2, Color.WHITE, 0.75)
			m.span(Vector3(-0.4, y + 0.03, -0.14), Vector3(0.4, y + 0.24, 0.14))
			continue
		var x := -0.4
		var item := 0
		while x < 0.3:
			var wide := 0.14 + 0.05 * ((item + i) % 3)
			var high := 0.18 + 0.05 * ((item + i * 2) % 3)
			if (item + i) % 2 == 0:
				m.paint(2, Color.WHITE, 0.75)
			else:
				m.paint(0, CARD if item % 2 == 0 else CHALK, 0.85)
			m.span(Vector3(x, y + 0.03, -0.14), Vector3(minf(x + wide, 0.41), y + 0.03 + high, 0.14))
			x += wide + 0.03
			item += 1


func _sign_fascia() -> void:
	m.paint(1, Color.WHITE, 0.55)
	m.span(Vector3(-1.17, -0.2, 0.0), Vector3(1.17, 0.2, 0.05))
	m.paint(2, Color.WHITE, 0.4, 0.4)
	for y: float in [-0.225, 0.185]:
		m.span(Vector3(-1.2, y, 0.0), Vector3(1.2, y + 0.04, 0.08))
	for x: float in [-1.2, 1.16]:
		m.span(Vector3(x, -0.185, 0.0), Vector3(x + 0.04, 0.185, 0.08))
	m.box_at(Transform3D(Basis(Vector3.BACK, PI * 0.25), Vector3(0, 0, 0.055)), Vector3(0.18, 0.18, 0.012))
	for x: float in [-0.68, 0.68]:
		m.span(Vector3(x - 0.38, -0.02, 0.05), Vector3(x + 0.38, 0.02, 0.062))


func _sign_blade() -> void:
	m.paint(0, DARK, 0.45, 0.6)
	m.span(Vector3(-0.04, 0.12, 0.0), Vector3(0.04, 0.275, 0.02))
	m.bar(Vector3(0, 0.25, 0.01), Vector3(0, 0.25, 0.73), 0.025)
	for z: float in [0.22, 0.62]:
		m.bar(Vector3(0, 0.26, z), Vector3(0, 0.14, z), 0.012)
	m.paint(1, Color.WHITE, 0.6)
	m.span(Vector3(-0.025, -0.275, 0.09), Vector3(0.025, 0.14, 0.75))
	m.paint(2, Color.WHITE, 0.45, 0.3)
	for x: float in [-0.04, 0.025]:
		m.round_at(Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(x, -0.045, 0.42)), 0.13, 0.13, 0.015, _sides(16) if lod == 0 else 8, true, true)


func _sign_plaque() -> void:
	m.paint(1, Color.WHITE, 0.3, 0.75)
	m.span(Vector3(-0.3, -0.2, 0.0), Vector3(0.3, 0.2, 0.022))
	m.paint(2, Color.WHITE, 0.5, 0.2)
	m.span(Vector3(-0.22, 0.05, 0.022), Vector3(0.22, 0.1, 0.03))
	for y: float in [-0.03, -0.09]:
		m.span(Vector3(-0.17, y, 0.022), Vector3(0.17, y + 0.022, 0.03))
	for x: float in [-0.265, 0.265]:
		for y: float in [-0.165, 0.165]:
			m.box(Vector3(x, y, 0.026), Vector3(0.022, 0.022, 0.008))


func _canopy_glass() -> void:
	var slope := Transform3D(Basis(Vector3.RIGHT, 0.09), Vector3(0, -0.02, 0.55))
	m.paint(1, Color.WHITE, 0.35, 0.7)
	for x: float in [-1.18, -0.4, 0.4, 1.18] if lod == 0 else [-1.18, 1.18]:
		m.box_at(slope * Transform3D(Basis.IDENTITY, Vector3(x, -0.025, 0)), Vector3(0.04, 0.05, 1.1))
	m.box_at(slope * Transform3D(Basis.IDENTITY, Vector3(0, -0.025, 0.535)), Vector3(2.4, 0.06, 0.04))
	m.span(Vector3(-1.2, -0.03, 0.0), Vector3(1.2, 0.08, 0.03))
	for x: float in [-1.0, 1.0] if lod == 0 else []:
		m.bar(Vector3(x, 0.24, 0.02), Vector3(x, -0.06, 0.9), 0.022)
		m.span(Vector3(x - 0.05, 0.17, 0.0), Vector3(x + 0.05, 0.25, 0.015))
		m.span(Vector3(x - 0.03, -0.25, 0.0), Vector3(x + 0.03, -0.02, 0.015))
	m.paint(0, GLASS, 0.05, 0.55)
	if lod == 1:
		m.box_at(slope * Transform3D(Basis.IDENTITY, Vector3(0, 0.006, 0)), Vector3(2.32, 0.012, 1.06))
		return
	for x: float in [-0.79, 0.0, 0.79]:
		m.box_at(slope * Transform3D(Basis.IDENTITY, Vector3(x, 0.006, 0)), Vector3(0.74, 0.012, 1.06))


func _canopy_slab() -> void:
	m.paint(1, Color.WHITE, 0.65)
	m.span(Vector3(-1.2, -0.08, 0.0), Vector3(1.2, 0.1, 1.2))
	m.paint(2, Color.WHITE, 0.4, 0.4)
	m.span(Vector3(-1.2, 0.1, 1.14), Vector3(1.2, 0.15, 1.2))
	m.span(Vector3(-1.19, -0.11, 1.13), Vector3(1.19, -0.08, 1.19))
	m.paint(0, LAMP, 0.3, 0.0, 0.5)
	for x: float in [-0.7, 0.0, 0.7]:
		m.span(Vector3(x - 0.08, -0.09, 0.55), Vector3(x + 0.08, -0.08, 0.71))
	m.paint(0, DARK, 0.5, 0.5)
	m.span(Vector3(-0.3, -0.15, 0.0), Vector3(0.3, -0.08, 0.04))
	m.span(Vector3(-0.02, 0.1, 0.0), Vector3(0.02, 0.15, 0.03))


func _vent_wall() -> void:
	m.paint(0, DARK, 0.8)
	m.span(Vector3(-0.22, -0.17, 0.0), Vector3(0.22, 0.17, 0.02))
	m.paint(1, Color.WHITE, 0.4, 0.65)
	for x: float in [-0.25, 0.22]:
		m.span(Vector3(x, -0.2, 0.0), Vector3(x + 0.03, 0.2, 0.06))
	for y: float in [-0.2, 0.17]:
		m.span(Vector3(-0.22, y, 0.0), Vector3(0.22, y + 0.03, 0.06))
	var blades := 6 if lod == 0 else 3
	for i in blades:
		var y := -0.145 + 0.29 * i / (blades - 1)
		m.box_at(Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(0, y, 0.062)), Vector3(0.45, 0.06, 0.012))
	m.span(Vector3(-0.02, -0.02, 0.07), Vector3(0.02, 0.02, 0.1))


func _vent_roof() -> void:
	m.paint(1, Color.WHITE, 0.4, 0.65)
	m.span(Vector3(-0.24, 0.0, -0.24), Vector3(0.24, 0.05, 0.24))
	m.round_part(Vector3(0, 0.05, 0), 0.16, 0.16, 0.27, _sides(12), false)
	m.round_part(Vector3(0, 0.37, 0), 0.3, 0.1, 0.14, _sides(16) if lod == 0 else 8, true, true)
	m.round_part(Vector3(0, 0.51, 0), 0.05, 0.02, 0.04, _sides(8), true)
	m.paint(0, DARK, 0.6, 0.4)
	m.round_part(Vector3(0, 0.3, 0), 0.19, 0.19, 0.07, _sides(12), false)


func _ac_unit() -> void:
	m.paint(1, Color.WHITE, 0.5, 0.2)
	m.span(Vector3(-0.425, -0.29, 0.04), Vector3(0.425, 0.31, 0.32))
	m.paint(0, DARK, 0.6, 0.3)
	for x: float in [-0.32, 0.32]:
		m.span(Vector3(x - 0.02, -0.31, 0.0), Vector3(x + 0.02, -0.29, 0.3))
	var fan := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.12, 0.01, 0.318))
	m.round_at(fan, 0.23, 0.23, 0.008, _sides(16) if lod == 0 else 8, true)
	m.paint(1, Color(0.8, 0.8, 0.8), 0.5, 0.2)
	if lod == 0:
		for i in 4:
			m.box_at(Transform3D(Basis(Vector3.BACK, PI * i / 4.0), Vector3(-0.12, 0.01, 0.333)), Vector3(0.47, 0.012, 0.008))
		for i in 6:
			m.span(Vector3(0.18, -0.2 + i * 0.08, 0.32), Vector3(0.38, -0.175 + i * 0.08, 0.34))
	else:
		m.span(Vector3(0.18, -0.2, 0.32), Vector3(0.38, 0.22, 0.34))


func _meter_box() -> void:
	m.paint(1, Color.WHITE, 0.45, 0.4)
	m.span(Vector3(-0.21, -0.28, 0.0), Vector3(0.21, 0.31, 0.15))
	m.span(Vector3(-0.225, 0.31, 0.0), Vector3(0.225, 0.325, 0.17))
	m.paint(2, Color.WHITE, 0.6, 0.1)
	m.span(Vector3(-0.08, 0.02, 0.15), Vector3(0.08, 0.18, 0.165))
	m.paint(0, GLASS, 0.05, 0.4)
	m.span(Vector3(-0.055, 0.06, 0.165), Vector3(0.055, 0.14, 0.18))
	m.paint(0, DARK, 0.5, 0.5)
	for x: float in [-0.11, 0.11]:
		m.round_part(Vector3(x, -0.325, 0.07), 0.022, 0.022, 0.06, _sides(8), false, true)


func _downpipe() -> void:
	m.paint(1, Color.WHITE, 0.4, 0.55)
	m.round_part(Vector3(0, 0.12, 0.07), 0.045, 0.045, 2.72, _sides(8), false)
	m.span(Vector3(-0.08, 2.84, 0.0), Vector3(0.08, 3.0, 0.13))
	m.bar(Vector3(0, 0.14, 0.07), Vector3(0, 0.035, 0.108), 0.07)
	m.span(Vector3(-0.035, 0.0, 0.05), Vector3(0.035, 0.03, 0.14))
	for y: float in [0.5, 1.5, 2.5]:
		m.span(Vector3(-0.065, y, 0.0), Vector3(0.065, y + 0.035, 0.12))


func _bins() -> void:
	for side: float in [-1.0, 1.0]:
		var x := side * 0.34
		var slot := 1 if side < 0.0 else 2
		m.paint(slot, Color.WHITE, 0.55)
		m.span(Vector3(x - 0.28, 0.08, -0.3), Vector3(x + 0.28, 0.98, 0.28))
		m.paint(slot, Color(0.82, 0.82, 0.82), 0.55)
		m.span(Vector3(x - 0.31, 0.98, -0.33), Vector3(x + 0.31, 1.07, 0.35))
		if lod == 1:
			m.paint(0, DARK, 0.7)
			m.span(Vector3(x - 0.27, 0.0, -0.3), Vector3(x + 0.27, 0.08, 0.26))
			continue
		m.paint(0, DARK, 0.7)
		m.bar(Vector3(x - 0.2, 1.085, -0.335), Vector3(x + 0.2, 1.085, -0.335), 0.03)
		for wheel: float in [-0.25, 0.19]:
			m.round_at(Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(x + wheel, 0.09, -0.25)), 0.09, 0.09, 0.06, _sides(8), true, true)
		m.span(Vector3(x - 0.24, 0.0, 0.2), Vector3(x + 0.24, 0.08, 0.26))


func _pallet_stack() -> void:
	m.paint(1, Color.WHITE, 0.9)
	for level in 5:
		var y := level * 0.15
		if lod == 1:
			m.span(Vector3(-0.6, y + 0.03, -0.4), Vector3(0.6, y + 0.15, 0.4))
			continue
		for x: float in [-0.56, 0.0, 0.56]:
			m.span(Vector3(x - 0.04, y, -0.4), Vector3(x + 0.04, y + 0.11, 0.4))
		for i in 4:
			var z := -0.4 + i * 0.228
			m.span(Vector3(-0.6, y + 0.11, z), Vector3(0.6, y + 0.15, z + 0.116))


func _drum() -> void:
	m.paint(1, Color.WHITE, 0.45, 0.45)
	m.round_part(Vector3.ZERO, 0.28, 0.28, 0.9, _sides(16) if lod == 0 else 8, false, true)
	m.paint(1, Color(0.78, 0.78, 0.78), 0.45, 0.45)
	for y: float in [0.0, 0.28, 0.6, 0.86]:
		m.round_part(Vector3(0, y, 0), 0.3, 0.3, 0.035, _sides(16) if lod == 0 else 8, false)
	m.round_part(Vector3(0, 0.86, 0), 0.28, 0.28, 0.01, _sides(16) if lod == 0 else 8, true)
