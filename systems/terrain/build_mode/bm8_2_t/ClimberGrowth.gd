class_name ClimberGrowth
extends RefCounted
## BM8.2: how a climbing plant covers a surface. Pure functions over plain data, safe on a
## worker thread. Interface: agent-runs/build-mode/wave-8/BM8.2.interface.md.
##
## Everything is worked out in the flat metres of the host (u along, v up, out away from it),
## so a host that moves or turns carries the very same plant. The plant is a tree of cheapest
## ways from its root over a jittered net of places that starts at the root: places and costs
## come from the seed alone, so a new window, a wider trellis or a cut changes only the
## stems that have to find another way.

const CELL := 0.3
const JITTER := 0.34
## Air between a stem and the edge of an opening, metres.
const STEM_GAP := 0.07
## This close to the root nothing can be cut, or the plant would be gone for good.
const STUMP := 0.25
## Clusters sit this much closer than the spacing of the species, and this loose round the stem.
const LUSH := 0.5
const LOOSE := 0.26
const FAR := 1.0e9
const STEPS: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, 0),
	Vector2i(-1, 0), Vector2i(1, -1), Vector2i(-1, -1), Vector2i(0, -1)]
## Costs are sorted into steps this fine.
const BUCKET := 0.02
## Floats per leaf cluster, bloom or tip: u, v, out, turn, size, tone, side, age.
const STRIDE := 8

## Clusters that carry a flower, ends that hang free and the like come with the species of
## BM8.3. These numbers are only for a species this build does not know.
const HABIT := {"needs_support": false, "max_height_m": 5.0, "max_spread_m": 3.0, "spacing_m": 0.18,
	"flower_share": 0.3, "hang_share": 0.1, "stem_radius": 0.01, "reach": 0.18, "hang_m": 0.5}
const Library := preload("res://assets/build-mode/climbers/climber_library.gd")


static func habit(species: String) -> Dictionary:
	var out := HABIT.duplicate()
	var info: Dictionary = Library.info(StringName(species))
	if info.is_empty():
		return out
	for key: String in ["needs_support", "max_height_m", "max_spread_m", "spacing_m", "flower_share", "hang_share", "stem_radius"]:
		if info.has(key):
			out[key] = info[key]
	var size: Vector3 = Library.size(StringName(species), &"leaf")
	out["reach"] = maxf(size.x, size.y) * 0.62
	out["hang_m"] = maxf(Library.size(StringName(species), &"hang").y, 0.1)
	return out


## The whole plant: skeleton and foliage. Keep the skeleton and call dress() again while only
## maturity or density change.
static func grow(plant: Dictionary, sheet: Dictionary) -> Dictionary:
	return dress(skeleton(plant, sheet), plant)


# --- the stems -------------------------------------------------------------------


## The full-grown stems within the wished coverage.
## {status, root, spots: PackedVector2Array, cells, parent: PackedInt32Array, birth, gap, sheet, cuts, kind}
## status: ok; no_host; no_support (a bare wall, and the plant can't hold on by itself);
## blocked (the root stands in an opening or off the surface).
## `kind` comes from habit(); on a worker thread it has to be handed over.
static func skeleton(plant: Dictionary, sheet: Dictionary, kind: Dictionary = {}) -> Dictionary:
	if kind.is_empty():
		kind = habit(String(plant.get("species", "")))
	var root: Vector2 = plant.get("root_m", Vector2.ZERO)
	var out := {"status": "blocked", "root": root, "spots": PackedVector2Array(), "cells": [] as Array[Vector2i], "parent": PackedInt32Array(),
		"birth": PackedFloat32Array(), "gap": PackedFloat32Array(), 
		"sheet": sheet, "cuts": [], "kind": kind}
	if (sheet.get("panels", []) as Array).is_empty():
		out["status"] = "no_host"
		return out
	var seed_value := int(plant.get("seed", 1))
	if bool(kind["needs_support"]) and bool(sheet["cling"]):
		out["status"] = "no_support"
		return out
	if ClimberSurface.gap(sheet, root + Vector2(0, 0.1)) <= 0.0:
		return out
	var lean := clampf(float(plant.get("direction", 0.0)), -1.0, 1.0)
	var tall: float = kind["max_height_m"]
	var wished := float(plant.get("height_m", 0.0))
	if wished > 0.0:
		tall = minf(tall, wished)
	# Its width goes to the side it leans to.
	var wide: float = kind["max_spread_m"]
	var asked := float(plant.get("spread_m", 0.0))
	if asked > 0.0:
		wide = minf(wide, asked)
	var to_start := maxf(wide * 0.5 * (1.0 - lean), 0.45)
	var to_end := maxf(wide * 0.5 * (1.0 + lean), 0.45)
	var box := (sheet["box"] as Rect2).intersection(Rect2(root.x - to_start, root.y - tall, to_start + to_end, tall * 2.0))
	if not box.has_area():
		return out
	# The ground can lie below the support: a single stem goes up to it.
	var foot: PackedVector2Array = sheet["foot"]
	var bottom := box.position.y
	var post := box.size.x < CELL * 1.5
	var net := box.expand(root)
	var from := Vector2i(floori((net.position.x - root.x) / CELL), floori((net.position.y - root.y) / CELL))
	var to := Vector2i(ceili((net.end.x - root.x) / CELL), ceili((net.end.y - root.y) / CELL))
	var side := to.x - from.x + 1
	var count := side * (to.y - from.y + 1)
	var battens := _by_cell(sheet["battens"], root)

	# The places. Cell (0, 0) is the root itself.
	var spots := PackedVector2Array()
	spots.resize(count)
	var gaps := PackedFloat32Array()
	gaps.resize(count) # below 0: not a place
	for index in count:
		var cell := Vector2i(index % side, index / side) + from
		var at := root
		if cell != Vector2i.ZERO:
			at += (Vector2(cell) + Vector2(_random(seed_value, cell, 1) - 0.5, _random(seed_value, cell, 2) - 0.5) * 2.0 * JITTER) * CELL
			if cell.x == 0 and cell.y > 0 and root.y + cell.y * CELL < bottom:
				at.x = root.x
			elif battens.has(cell):
				at = _to_batten(battens[cell], at)
			if post and cell.x == 0:
				at.x = clampf(at.x, box.position.x + box.size.x * 0.2, box.end.x - box.size.x * 0.2)
		spots[index] = at
		var gap := ClimberSurface.gap(sheet, at)
		var fits := cell == Vector2i.ZERO or (gap > STEM_GAP and box.has_point(at) and ClimberSurface.holds(sheet, at) \
			and (foot.is_empty() or at.y >= ClimberSurface.foot_at(sheet, at.x) - 0.02)) \
			or (cell.x == 0 and cell.y > 0 and at.y < bottom and gap > 0.0)
		gaps[index] = gap if fits else -1.0

	var start := -from.y * side - from.x
	var way := _spread(spots, gaps, {}, side, start, from, seed_value, lean, sheet)
	var cost: PackedFloat32Array = way["cost"]
	var order: PackedInt32Array = way["order"]
	var share := clampf(float(plant.get("coverage", 1.0)), 0.02, 1.0)
	var kept := clampi(ceili(order.size() * share), 1, order.size())
	var limit := maxf(cost[order[kept - 1]], 0.001)

	# A cut leaves everything alone that still finds a way round it.
	var cuts := _cuts(plant.get("pruned", []), root)
	if not cuts.is_empty():
		var cut := {}
		var wanted := {}
		for i in kept:
			wanted[order[i]] = true
		for index in count:
			if gaps[index] >= 0.0 and index != start and _is_cut(cuts, spots[index], root):
				cut[index] = true
		way = _spread(spots, gaps, cut, side, start, from, seed_value, lean, sheet, cuts, wanted)
		cost = way["cost"]
		order = way["order"]
		kept = order.size()

	var parents: PackedInt32Array = way["parent"]
	var place := {}
	var near := PackedVector2Array()
	var cells: Array[Vector2i] = []
	var parent := PackedInt32Array()
	var birth := PackedFloat32Array()
	var gap_of := PackedFloat32Array()
	for i in kept:
		var index := order[i]
		place[index] = i
		near.append(spots[index])
		cells.append(Vector2i(index % side, index / side) + from)
		parent.append(place[parents[index]] if i > 0 else -1)
		# A detour comes late, yet everything has come by full maturity.
		birth.append(minf(cost[index] / limit, 1.0) * 0.94)
		gap_of.append(gaps[index])
	out["status"] = "ok"
	out["spots"] = near
	out["cells"] = cells
	out["parent"] = parent
	out["birth"] = birth
	out["gap"] = gap_of
	out["cuts"] = cuts
	return out


## Cheapest ways from the root. `only` limits the places to a set.
static func _spread(spots: PackedVector2Array, gaps: PackedFloat32Array, cut: Dictionary, side: int, start: int,
		from: Vector2i, seed_value: int, lean: float, sheet: Dictionary, cuts: Array = [], only: Dictionary = {}) -> Dictionary:
	var count := spots.size()
	var cost := PackedFloat32Array()
	cost.resize(count)
	cost.fill(FAR)
	var parent := PackedInt32Array()
	parent.resize(count)
	parent.fill(-1)
	var done := PackedByteArray()
	done.resize(count)
	var order := PackedInt32Array()
	var buckets := {0: PackedInt32Array([start])}
	var last := 0
	cost[start] = 0.0
	var wish := Vector2(lean, 1.0 - 0.55 * absf(lean)).normalized()
	var rows := count / side
	var at := 0
	while at <= last:
		if not buckets.has(at):
			at += 1
			continue
		var here: PackedInt32Array = buckets[at]
		buckets.erase(at)
		for index in here:
			if done[index] != 0:
				continue
			done[index] = 1
			order.append(index)
			var x := index % side
			var y := index / side
			var a := spots[index]
			for s in 8:
				var step := STEPS[s]
				var nx := x + step.x
				var ny := y + step.y
				if nx < 0 or ny < 0 or nx >= side or ny >= rows:
					continue
				var next := ny * side + nx
				if done[next] != 0 or gaps[next] < 0.0 or cut.has(next) or (not only.is_empty() and not only.has(next)):
					continue
				var b := spots[next]
				var way := b - a
				var length := way.length()
				if length < 0.02:
					continue
				# The same number for both directions of a connection.
				var low := Vector2i(mini(x, nx), mini(y, ny)) + from
				var salt := 3 + absi(step.x) + 2 * absi(step.y) + (4 if step.x * step.y < 0 else 0)
				# One diagonal in each square of the net, so that no two stems cross.
				if step.x != 0 and step.y != 0 and (_random(seed_value, low, 9) < 0.5) != (step.x * step.y > 0):
					continue
				var luck := _random(seed_value, low, salt)
				var turn := way.dot(wish) / length
				var price := length * (0.45 + 1.5 * luck * luck) * (1.55 - 0.55 * turn)
				if way.y < -0.04:
					price *= 1.7 # climbers climb
				var total := cost[index] + price
				if total >= cost[next]:
					continue
				if minf(gaps[index], gaps[next]) < CELL * 1.6 and _crosses(sheet, a, b, 0.0 if index == start else STEM_GAP * 0.5):
					continue
				if not cuts.is_empty() and _is_cut(cuts, (a + b) * 0.5, spots[start]):
					continue
				cost[next] = total
				parent[next] = index
				var slot := maxi(int(total / BUCKET), at + 1)
				if not buckets.has(slot):
					buckets[slot] = PackedInt32Array()
				buckets[slot].append(next)
				last = maxi(last, slot)
		at += 1
	return {"cost": cost, "parent": parent, "order": order}


static func _cuts(pruned: Variant, root: Vector2) -> Array:
	var out := []
	if pruned is Array:
		for row: Variant in pruned:
			if row is Dictionary and float(row.get("r", 0.0)) > 0.0:
				out.append(Vector3(root.x + float(row.get("x", 0.0)), root.y + float(row.get("y", 0.0)), float(row["r"])))
	return out


static func _is_cut(cuts: Array, at: Vector2, root: Vector2) -> bool:
	if at.distance_squared_to(root) < STUMP * STUMP:
		return false
	for cut: Vector3 in cuts:
		if at.distance_squared_to(Vector2(cut.x, cut.y)) < cut.z * cut.z:
			return true
	return false


static func _crosses(sheet: Dictionary, a: Vector2, b: Vector2, air: float) -> bool:
	for t: float in [0.25, 0.5, 0.75]:
		if ClimberSurface.gap(sheet, a.lerp(b, t)) <= air:
			return true
	return false


## Which battens pass near each cell of the net.
static func _by_cell(battens: Array, root: Vector2) -> Dictionary:
	var out := {}
	for n in battens.size():
		var bar: PackedVector2Array = battens[n]
		var steps := maxi(ceili(bar[0].distance_to(bar[1]) / (CELL * 0.5)), 1)
		var last := Vector2i(1 << 30, 0)
		for i in steps + 1:
			var cell := Vector2i(((bar[0].lerp(bar[1], float(i) / steps) - root) / CELL).round())
			if cell == last:
				continue
			last = cell
			for step: Vector2i in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if not out.has(cell + step):
					out[cell + step] = {}
				out[cell + step][n] = bar
	return out


## Stems hold on to the battens, unless the next one is out of reach.
static func _to_batten(near: Dictionary, at: Vector2) -> Vector2:
	var best := CELL * CELL * 0.5
	var found := at
	for bar: PackedVector2Array in near.values():
		var point := Geometry2D.get_closest_point_to_segment(at, bar[0], bar[1])
		var away := at.distance_squared_to(point)
		if away < best:
			best = away
			found = point
	return found


## 0 to 1, the same on every machine and in every version of the engine.
static func _random(seed_value: int, cell: Vector2i, salt: int) -> float:
	var x := (cell.x * 374761393) ^ (cell.y * 668265263) ^ (salt * 1274126177) ^ (seed_value * 1103515245)
	x &= 0xFFFFFFFF
	x = ((x ^ (x >> 15)) * 2246822519) & 0xFFFFFFFF
	x = ((x ^ (x >> 13)) * 3266489917) & 0xFFFFFFFF
	x ^= x >> 16
	return float(x & 0xFFFFFF) / 16777216.0


# --- what is on them ---------------------------------------------------------------


## The visible plant at its maturity.
## {status, stems: [{points: PackedVector3Array (u, v, out), girths: PackedFloat32Array}],
##  leaves, blooms, tips: PackedFloat32Array of STRIDE, bounds: Rect2, places: int}
static func dress(bones: Dictionary, plant: Dictionary) -> Dictionary:
	var out := {"status": bones["status"], "stems": [], "leaves": PackedFloat32Array(), "blooms": PackedFloat32Array(),
		"tips": PackedFloat32Array(), "bounds": Rect2(bones["root"], Vector2.ZERO), "places": 0}
	var spots: PackedVector2Array = bones["spots"]
	if spots.is_empty():
		return out
	var cells: Array[Vector2i] = bones["cells"]
	var parent: PackedInt32Array = bones["parent"]
	var birth: PackedFloat32Array = bones["birth"]
	var gaps: PackedFloat32Array = bones["gap"]
	var sheet: Dictionary = bones["sheet"]
	var cuts: Array = bones["cuts"]
	var kind: Dictionary = bones["kind"]
	var seed_value := int(plant.get("seed", 1))
	var age := clampf(float(plant.get("maturity", 1.0)), 0.0, 1.0)
	var density := clampf(float(plant.get("density", 0.6)), 0.0, 1.0)
	var reach: float = kind["reach"]
	var root: Vector2 = bones["root"]
	var time := 0.04 + 0.96 * age

	# How much hangs on each place, which says how thick its stem is.
	var load := PackedInt32Array()
	load.resize(spots.size())
	var heavy := PackedInt32Array() # the child that goes on with the stem
	heavy.resize(spots.size())
	heavy.fill(-1)
	var tip_at := PackedVector2Array(spots) # the last stretch is only partly there
	var seen := 0
	for i in range(spots.size() - 1, 0, -1):
		var p := parent[i]
		if birth[p] >= time:
			continue
		seen += 1
		load[i] += 1
		load[p] += load[i]
		if birth[i] > time:
			tip_at[i] = spots[p].lerp(spots[i], (time - birth[p]) / (birth[i] - birth[p]))
		if heavy[p] < 0 or load[i] > load[heavy[p]]:
			heavy[p] = i
	out["places"] = seen

	var old := 0.55 + 0.45 * age
	var bounds := Rect2(root, Vector2.ZERO)
	for i in spots.size():
		if (i > 0 and load[i] == 0) or (i > 0 and heavy[parent[i]] == i):
			continue
		# A new stem: from the root, or a side shoot from its parent.
		var points := PackedVector3Array()
		var girths := PackedFloat32Array()
		var at := i
		if i > 0:
			points.append(_stem_point(sheet, spots[parent[i]], cells[parent[i]], seed_value))
			girths.append(_girth(load[i], old))
		while at >= 0:
			points.append(_stem_point(sheet, tip_at[at], cells[at], seed_value) if at > 0 else Vector3(root.x, root.y - 0.06, 0.04))
			girths.append(_girth(load[at], old))
			if at == 0:
				points.append(_stem_point(sheet, root, Vector2i.ZERO, seed_value))
				girths.append(girths[0])
			at = heavy[at]
		if points.size() > 1:
			out["stems"].append({"points": points, "girths": girths})

	var leaves := PackedFloat32Array()
	var blooms := PackedFloat32Array()
	var tips := PackedFloat32Array()
	for i in range(1, spots.size()):
		if load[i] == 0:
			continue
		var p := parent[i]
		var cell := cells[i]
		var panel := ClimberSurface.panel_at(sheet, spots[i])
		var open: bool = panel["open"]
		var near_hole := minf(gaps[p], gaps[i]) < reach + CELL * 1.5
		var each := clampi(roundi(spots[p].distance_to(spots[i]) / (float(kind["spacing_m"]) * LUSH)), 2, 5)
		for n in each:
			var part := (n + 1.0) / each
			var born := lerpf(birth[p], birth[i], part)
			if born > time:
				continue
			var years := (time - born) / 0.16 # 1 = full size
			var luck := _random(seed_value, cell, 20 + n)
			if luck > 0.30 + 0.70 * density:
				continue
			var at := spots[p].lerp(spots[i], part) + Vector2(_random(seed_value, cell, 30 + n) - 0.5, _random(seed_value, cell, 40 + n) - 0.5) * LOOSE
			var room := ClimberSurface.gap(sheet, at) if near_hole else FAR
			for cut: Vector3 in cuts:
				room = minf(room, maxf(at.distance_to(Vector2(cut.x, cut.y)) - cut.z * 0.9, 0.0) + 0.05)
			var size := lerpf(0.88, 1.35, _random(seed_value, cell, 50 + n)) * lerpf(0.45, 1.0, smoothstep(0.0, 1.0, years)) * lerpf(0.85, 1.05, density)
			size = minf(size, room / reach)
			if size < 0.3:
				continue
			var back := open and _random(seed_value, cell, 60 + n) < 0.42
			var turn := (_random(seed_value, cell, 70 + n) - 0.5) * 1.5
			leaves.append_array(PackedFloat32Array([at.x, at.y, lerpf(0.0, 0.05, _random(seed_value, cell, 80 + n)),
				turn, size, _random(seed_value, cell, 90 + n), -1.0 if back else 1.0, clampf(years, 0.0, 1.0)]))
			bounds = bounds.expand(at)
			var showy := _random(seed_value, cell, 100 + n)
			if showy < float(kind["flower_share"]) * (0.35 + 0.65 * density) and age > 0.3 and years > 0.55:
				blooms.append_array(PackedFloat32Array([at.x, at.y, 0.05, (showy * 57.0 - floorf(showy * 57.0) - 0.5) * 1.2,
					minf(lerpf(0.75, 1.15, luck) * smoothstep(0.3, 0.7, age), room / reach), luck, -1.0 if back else 1.0, clampf(years - 0.55, 0.0, 1.0)]))
		# Ends swing free. Never over an opening: its light and its view stay clear.
		if (heavy[i] < 0 or load[i] == 1) and birth[i] <= time and _random(seed_value, cell, 120) < float(kind["hang_share"]) * (4.0 if panel["level"] else 2.5):
			var length := float(kind["hang_m"]) * lerpf(0.45, 1.0, _random(seed_value, cell, 121)) * clampf((time - birth[i]) / 0.25, 0.0, 1.0)
			length = minf(length, spots[i].y - root.y - 0.1)
			while length > 0.12 and (_blocks(sheet, spots[i], length) or _is_cut(cuts, spots[i] - Vector2(0, length), root)):
				length -= 0.08
			if length > 0.12:
				tips.append_array(PackedFloat32Array([spots[i].x, spots[i].y, 0.03 if open else 0.07, (_random(seed_value, cell, 122) - 0.5) * 0.8,
					length, _random(seed_value, cell, 123), -1.0 if open and _random(seed_value, cell, 124) < 0.4 else 1.0, 1.0]))
	out["leaves"] = leaves
	out["blooms"] = blooms
	out["tips"] = tips
	out["bounds"] = bounds
	return out


static func _blocks(sheet: Dictionary, at: Vector2, length: float) -> bool:
	for t: float in [0.0, 0.35, 0.7, 1.0]:
		if ClimberSurface.gap(sheet, at - Vector2(0, length * t)) < 0.1:
			return true
	return false


## Thickness in the units of the stem meshes: 1 a young shoot, about 2.5 an old base.
static func _girth(carried: int, old: float) -> float:
	return clampf(2.7 * old * pow(maxf(carried, 1.0) / 260.0, 0.3), 0.4, 2.7)


## Between battens a stem winds from front to back; a wall it hugs.
static func _stem_point(sheet: Dictionary, at: Vector2, cell: Vector2i, seed_value: int) -> Vector3:
	var luck := _random(seed_value, cell, 130)
	var panel := ClimberSurface.panel_at(sheet, at)
	if not panel.get("open", false):
		return Vector3(at.x, at.y, 0.012 + 0.02 * luck)
	return Vector3(at.x, at.y, 0.015 if luck < 0.6 else -float(panel["thickness"]) - 0.015)
