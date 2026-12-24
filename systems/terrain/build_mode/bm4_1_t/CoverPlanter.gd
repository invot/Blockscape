class_name CoverPlanter
extends RefCounted
## BM4.1: which plants stand in one tile of ground cover. Pure functions of their input, safe
## on a worker thread. grow() answers "what grows here" from the seed, the ground and the
## paint alone; thin() then leaves out what construction covers. A plant is therefore never
## moved or redrawn by a building, and taking the building away brings it back exactly.

const TILE := 16.0
## One candidate per cell, anywhere inside it.
const CELLS := 46
const CELL := TILE / CELLS
## Floats per plant in a MultiMesh buffer: transform, then rank, brightness, dryness, unused.
const STRIDE := 16
## The fine clearance raster.
const RASTER := 64
const RASTER_CELL := TILE / RASTER
## Bend weights fall to 0 at the root, and the roots stand this far in the soil.
const SINK := 0.012

const MIX := TerrainBrush.Mix


## Species -> PackedFloat32Array, in order of rank. `site` (see GroundCover.site_for):
## key, seed, bounds, water, shore, biome, lattice, lattice_side, lattice_origin, step, level,
## paint, paint_rect, paint_scale, paint_half, lawns.
static func grow(site: Dictionary) -> Dictionary:
	var out := {}
	var key: Vector2i = site["key"]
	var origin := Vector2(key) * TILE
	var bounds: Rect2 = site["bounds"]
	if not bounds.intersects(Rect2(origin, Vector2.ONE * TILE)):
		return out
	var seed_value: int = site["seed"]
	var soil := _noise(seed_value + 11, 1.0 / 46.0) # damp hollows and dry rises
	var clump := _noise(seed_value + 12, 1.0 / 2.6) # tufts keep together
	var clover := _noise(seed_value + 13, 1.0 / 7.0)
	var bloom := _noise(seed_value + 14, 1.0 / 11.0)
	var water: float = site["water"]
	var biome: String = site["biome"]
	var dry_land := 0.32 if biome == "prairie" else -0.10 if biome == "highlands" else 0.0
	var paint: PackedByteArray = site["paint"]
	var paint_rect: Rect2i = site["paint_rect"]
	var lawns := _lawn_raster(site["lawns"], origin)
	var rng := RandomNumberGenerator.new()

	# Rank is the plant's place in a shuffled order of the cells: thinning by rank leaves an
	# even lawn, and the buffers come out sorted.
	var order := PackedInt32Array(range(CELLS * CELLS))
	rng.seed = hash([seed_value, key])
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := order[i]
		order[i] = order[j]
		order[j] = swap

	for place in order.size():
		var cell := Vector2i(order[place] % CELLS, order[place] / CELLS)
		rng.seed = hash([seed_value, key * CELLS + cell])
		var p := origin + (Vector2(cell) + Vector2(rng.randf(), rng.randf())) * CELL
		# Draw every random number before any test, so that no plant depends on its neighbours.
		var roll := rng.randf()
		var second := rng.randf()
		var yaw := rng.randf() * TAU
		var size := rng.randf_range(0.78, 1.24)
		var brightness := rng.randf()
		if not bounds.has_point(p):
			continue
		var ground := height_and_slope(site, p)
		var above := ground.x - water
		if above < -0.03 or ground.y < 0.78:
			continue
		# As in the terrain shader: earth shows from 0.94, bare rock from 0.78.
		var steep := 1.0 - smoothstep(0.80, 0.95, ground.y)
		var damp := soil.get_noise_2dv(p) * 1.3 + 0.55 * _near_water(site["shore"], (p - origin) / TILE) * (1.0 - smoothstep(0.1, 2.2, above)) - dry_land
		var tight := clump.get_noise_2dv(p)

		var sand := 0.0
		var bare := 0.0
		var mix_id := 0
		var strength := 0.0
		if not paint.is_empty():
			var pixel := Vector2i(((p + Vector2.ONE * float(site["paint_half"])) * float(site["paint_scale"])).round()) - paint_rect.position
			pixel = pixel.clamp(Vector2i.ZERO, paint_rect.size - Vector2i.ONE)
			var at := (pixel.y * paint_rect.size.x + pixel.x) * 4
			sand = paint[at] / 255.0
			bare = maxf(paint[at + 1], paint[at + 2]) / 255.0
			mix_id = paint[at + 3] >> 5
			strength = float(paint[at + 3] & 31) / 31.0
		if second < bare * 1.25:
			continue
		var mown := not lawns.is_empty() and lawns[_raster_index(p - origin)] != 0

		var species := _species(roll, tight, damp, steep, clover.get_noise_2dv(p), bloom.get_noise_2dv(p), mown)
		if mix_id == MIX.WOODLAND or mix_id == MIX.EVERGREENS:
			species = _under_trees(species, roll, strength)
		elif mix_id == MIX.FLOWERS and not mown and roll < 0.17 * strength:
			species = [&"bloom_blue", &"daisy", &"bloom_red", &"bloom_gold", &"tuft"][int(second * 4.99)]
		elif mix_id == MIX.GARDEN and roll < 0.24 * strength:
			# One kind to a drift. A denser bed only adds plants.
			species = [&"bloom_blue", &"daisy", &"bloom_gold", &"bloom_red"][clampi(int((clover.get_noise_2dv(p * 2.2) + second * 0.3) * 4.0 + 1.4), 0, 3)]
		if sand > 0.0 and second < sand * 1.1:
			# Dunes keep a few dry clumps and stones, far apart.
			if roll < 0.022:
				species = &"seed" if roll < 0.006 else &"tuft" if roll < 0.016 else &"pebble"
				damp = -0.8
			else:
				continue
		# Steep ground: thinner, with stones.
		if steep > 0.0 and second < steep * 0.85:
			if roll > 0.05 * steep:
				continue
			species = &"stone" if roll < 0.012 * steep else &"pebble"
		if species == &"":
			continue

		var rank := float(place) / float(order.size())
		if species in [&"shrub", &"stone", &"fern"]:
			rank *= 0.35 # large enough to be missed from further away
		elif species in [&"bloom_blue", &"bloom_gold", &"bloom_red", &"tall", &"seed"]:
			rank *= 0.7
		if species == &"grass" or species == &"tuft":
			size *= 1.0 + 0.35 * tight + 0.22 * clampf(damp, -0.5, 1.0)
		var dryness := clampf(0.20 - damp * 0.65 + (brightness - 0.5) * 0.3, 0.0, 1.0)
		if mown:
			dryness *= 0.35
		if not out.has(species):
			out[species] = PackedFloat32Array()
		var c := cos(yaw) * size
		var s := sin(yaw) * size
		out[species].append_array(PackedFloat32Array([
			c, 0.0, s, p.x, 0.0, size, 0.0, ground.x - SINK, -s, 0.0, c, p.y,
			rank, brightness, dryness, second]))
	return out


## The parts of `plants` that construction leaves standing. Without shapes in this tile the
## input itself comes back.
static func thin(plants: Dictionary, shapes: Array[Dictionary], key: Vector2i) -> Dictionary:
	if shapes.is_empty() or plants.is_empty():
		return plants
	var origin := Vector2(key) * TILE
	var covered := raster(shapes, origin)
	var out := {}
	for species: StringName in plants:
		var from: PackedFloat32Array = plants[species]
		var kept := PackedFloat32Array()
		for at in range(0, from.size(), STRIDE):
			var value := covered[_raster_index(Vector2(from[at + 3], from[at + 11]) - origin)]
			if value == 0:
				kept.append_array(from.slice(at, at + STRIDE))
				continue
			var share := value / 255.0
			# Large plants need the whole fringe; small ones stay right up to the wall.
			if value == 255 or species == &"shrub" or fposmod(from[at + 15] * 7.31, 1.0) < share:
				continue
			var plant := from.slice(at, at + STRIDE)
			var short := 1.0 - 0.5 * share
			for i: int in [0, 2, 5, 8, 10]:
				plant[i] *= short
			kept.append_array(plant)
		if not kept.is_empty():
			out[species] = kept
	return out


static func _species(roll: float, tight: float, damp: float, steep: float, clover: float, bloom: float, mown: bool) -> StringName:
	if mown:
		if clover > 0.30 and roll < 0.42:
			return &"clover"
		if roll < 0.004 + 0.022 * maxf(bloom, 0.0):
			return &"daisy"
		return &"weed" if roll > 0.9975 else &"turf"
	if roll < 0.0006:
		return &"shrub"
	if roll < 0.0016:
		return &"stone" if steep > 0.0 or damp < 0.0 else &"weed"
	if roll < 0.0036:
		return &"pebble" if damp < 0.1 else &"fern" if damp > 0.45 else &"weed"
	if clover > 0.28 and damp > -0.15 and roll < 0.32:
		return &"clover"
	if bloom > 0.22:
		var share := (bloom - 0.22) * 0.09
		if roll < 0.0036 + share:
			return &"daisy" if bloom < 0.38 else &"bloom_gold" if damp < 0.1 else &"bloom_blue"
	if tight > 0.16:
		if damp < -0.22 and roll > 0.94:
			return &"seed"
		if roll > 0.86:
			return &"tall" if tight > 0.42 and damp > -0.1 else &"tuft"
	return &"grass"


## Shade: less grass, more fern, and nothing tall.
static func _under_trees(species: StringName, roll: float, strength: float) -> StringName:
	if roll < 0.030 * strength:
		return &"fern"
	if species in [&"stone", &"pebble"]:
		return species
	return &"" if fposmod(roll * 13.7, 1.0) < 0.55 * strength else &"grass"


## x: height of the ground as it is drawn, y: upward part of its normal. The terrain mesh is
## flat between its corners, so this follows its two triangles rather than the heightmap.
static func height_and_slope(site: Dictionary, p: Vector2) -> Vector2:
	var lattice: PackedFloat32Array = site["lattice"]
	if lattice.is_empty():
		return Vector2(site["level"], 1.0)
	var step: float = site["step"]
	var side: int = site["lattice_side"]
	var at := (p - (site["lattice_origin"] as Vector2)) / step
	var x := clampi(int(at.x), 0, side - 2)
	var z := clampi(int(at.y), 0, side - 2)
	var f := at - Vector2(x, z)
	var i := z * side + x
	var a := lattice[i]
	var b := lattice[i + side]
	var c := lattice[i + side + 1]
	var d := lattice[i + 1]
	var dx := c - b if f.y >= f.x else d - a
	var dz := b - a if f.y >= f.x else c - d
	return Vector2(a + dx * f.x + dz * f.y, step / sqrt(step * step + dx * dx + dz * dz))


## 0 to 1 from the four corners of the tile. A flat district lies at the height of its water
## without having any, so height alone says nothing.
static func _near_water(shore: PackedFloat32Array, f: Vector2) -> float:
	return lerpf(lerpf(shore[0], shore[1], f.x), lerpf(shore[2], shore[3], f.x), f.y)


static func _noise(seed_value: int, frequency: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.seed = seed_value
	noise.frequency = frequency
	return noise


static func _raster_index(local: Vector2) -> int:
	return clampi(int(local.y / RASTER_CELL), 0, RASTER - 1) * RASTER + clampi(int(local.x / RASTER_CELL), 0, RASTER - 1)


static func _lawn_raster(lawns: Array, origin: Vector2) -> PackedByteArray:
	if lawns.is_empty():
		return PackedByteArray()
	var rows: Array[Dictionary] = []
	for outline: PackedVector2Array in lawns:
		rows.append({"rings": [[outline, 255]]})
	return raster(rows, origin)


## Coverage 0 to 255 per raster cell; the strongest shape wins, whatever the order. A row is
## {"rings": [[outline, value], ...]} or {"line", "bands": [[reach, value], ...]}.
static func raster(rows: Array[Dictionary], origin: Vector2) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(RASTER * RASTER)
	for row in rows:
		for ring: Array in row.get("rings", []):
			var outline: PackedVector2Array = ring[0]
			for y in RASTER:
				var cuts := ProtectionMap.crossings(outline, origin.y + (y + 0.5) * RASTER_CELL)
				for i in range(0, cuts.size() - 1, 2):
					_span(out, y, cuts[i] - origin.x, cuts[i + 1] - origin.x, ring[1])
		var line: PackedVector2Array = row.get("line", PackedVector2Array())
		for band: Array in row.get("bands", []):
			var reach: float = band[0]
			var area := Rect2(origin, Vector2.ONE * TILE).grow(reach)
			for i in line.size() - 1:
				var a := line[i]
				var b := line[i + 1]
				if not area.intersects(Rect2(a, Vector2.ZERO).expand(b), true):
					continue
				for y in RASTER:
					var span := ProtectionMap.capsule_span(a, b, reach, origin.y + (y + 0.5) * RASTER_CELL)
					if span.x <= span.y:
						_span(out, y, span.x - origin.x, span.y - origin.x, band[1])
	return out


static func _span(out: PackedByteArray, y: int, from: float, to: float, value: int) -> void:
	for x in range(maxi(0, roundi(from / RASTER_CELL)), mini(RASTER, roundi(to / RASTER_CELL))):
		var i := y * RASTER + x
		if out[i] < value:
			out[i] = value
