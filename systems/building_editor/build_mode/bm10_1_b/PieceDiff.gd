extends RefCounted
## Build mode BM10.1: which pieces of a building one step changed. Compares two collectors with
## marked pieces (BlockSink.mark). Pure: draws nothing and changes nothing.

const RISE := &"rise"     ## a new storey or part grows from its foot
const SETTLE := &"settle" ## it was on show already, under the pointer: it only comes to rest
const ROOF := &"roof"     ## moves with what it rests on, or is lifted and set down
const FIT := &"fit"       ## frames and glass go into their opening
const SLIDE := &"slide"   ## a whole part went elsewhere
const FADE := &"fade"     ## the old finish over the new one
const SINK := &"sink"     ## a storey or part that is gone goes the way it came
const HOLD := &"hold"     ## gone behind something that is only just growing
const NEAR := 0.01


## What one design looks like, to compare the next one with. `key`: which building of the lot.
static func record(plan: BlockPlan, sink: RefCounted, key: int, design: int) -> Dictionary:
	var parts := {}
	for mass in plan.masses:
		parts[BlockMeshBuilder.owner_of(mass)] = {"at": Vector3(float(mass["x"]), plan.level_base(int(mass["base"])), float(mass["z"])),
			"size": Vector2(float(mass["w"]), float(mass["d"])), "top": plan.level_base(int(mass["base"]) + int(mass["floors"]))}
	return {"sink": sink, "parts": parts, "key": key, "design": design, "rest": [plan.climbers.duplicate(true), [plan.detail_rows.duplicate(true), plan.detail_rules.duplicate(true)]]}


## [{mark, slices: {material: [from, to]}}]
static func pieces(sink: RefCounted) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var used: Array = sink.materials_used()
	for i in sink.marks.size():
		var mark: Dictionary = sink.marks[i]
		var next: Dictionary = sink.marks[i + 1]["from"] if i + 1 < sink.marks.size() else {}
		var slices := {}
		for material: StringName in used if next.is_empty() else next.keys():
			var from := int((mark["from"] as Dictionary).get(material, 0))
			var to: int = next[material] if next.has(material) else sink.corners_of(material).size()
			if to > from:
				slices[material] = [from, to]
		if not slices.is_empty():
			out.append({"mark": mark, "slices": slices})
	return out


static func _place(mark: Dictionary) -> Array:
	var frame: Transform3D = mark["frame"]
	return [mark["kind"], Vector3i((frame.origin * 100.0).round()), Vector3i((frame.basis.z * 100.0).round())]


static func _corners(sink: RefCounted, piece: Dictionary, material: StringName) -> PackedVector3Array:
	var slice: Array = piece["slices"][material]
	return sink.corners_of(material).slice(slice[0], slice[1])


## {moving, leaving: [{motion, owner, pivot, height, by, normal, take: {material: [[from, to], ..]}}],
## verb, material, box: AABB, share}. `moving` and `take` point into the new collector, `leaving` into the old.
## `held`: the change was on show before it was made.
static func between(old: Dictionary, now: Dictionary, held: bool) -> Dictionary:
	var before := pieces(old["sink"])
	var after := pieces(now["sink"])
	var by_place := {}
	var roofs := {}
	for i in before.size():
		var mark: Dictionary = before[i]["mark"]
		by_place[_place(mark)] = i
		if mark["kind"] == &"roof":
			roofs[mark["owner"]] = i
	var found := {"moving": {}, "leaving": {}, "tally": {}, "box": AABB(), "corners": 0}
	var matched := {}
	for piece in after:
		var mark: Dictionary = piece["mark"]
		var place := _place(mark)
		var was := int(by_place.get(place, -1))
		if was < 0 or matched.has(was):
			was = int(roofs.get(mark["owner"], -1)) if mark["kind"] == &"roof" else -1
			if matched.has(was):
				was = -1
			if was >= 0:
				matched[was] = true
				_moved_roof(found, old, now, before[was], piece, held)
				continue
			_new_piece(found, old, now, piece, held)
			continue
		matched[was] = true
		_same_place(found, old, now, before[was], piece, held)
	for i in before.size():
		if not matched.has(i):
			_gone(found, old, now, before[i], held)
	return _summed(found, old, now)


static func _info(record_: Dictionary, owner: String) -> Dictionary:
	return (record_["parts"] as Dictionary).get(owner, {})


## 0 the same, 1 only moved, 2 anything else.
static func _change(old: Dictionary, now: Dictionary) -> int:
	if old == now:
		return 0
	var a: Vector3 = old["at"]
	var b: Vector3 = now["at"]
	return 1 if old["size"] == now["size"] and is_equal_approx(a.y, b.y) and is_equal_approx(float(old["top"]), float(now["top"])) else 2


static func _add(found: Dictionary, list: String, motion: StringName, piece: Dictionary, more: Dictionary = {}, only: Array = [], quiet: bool = false) -> void:
	var mark: Dictionary = piece["mark"]
	var frame: Transform3D = mark["frame"]
	var key := [motion, mark["owner"] if motion != FIT and motion != FADE else "", more.get("normal", Vector3.ZERO), more.get("by", Vector3.ZERO)]
	var groups: Dictionary = found[list]
	if not groups.has(key):
		groups[key] = {"motion": motion, "owner": mark["owner"], "pivot": frame.origin.y, "top": more.get("top", frame.origin.y),
			"by": Vector3.ZERO, "normal": Vector3.ZERO, "take": {}}
		groups[key].merge(more, true)
	var group: Dictionary = groups[key]
	if mark["kind"] != &"roof":
		group["pivot"] = minf(group["pivot"], frame.origin.y)
	var count := 0
	for material: StringName in piece["slices"] if only.is_empty() else only:
		var slice: Array = piece["slices"][material]
		if not group["take"].has(material):
			group["take"][material] = []
		group["take"][material].append(slice)
		count += int(slice[1]) - int(slice[0])
	if quiet:
		return
	found["box"] = (found["box"] as AABB).expand(frame.origin) if found["corners"] > 0 else AABB(frame.origin, Vector3.ZERO)
	found["corners"] += count
	var word: StringName = mark["wall"]
	if word == &"" or not motion in [RISE, SETTLE, SLIDE, SINK]:
		word = only[0] if not only.is_empty() else _most(piece["slices"])
	_count(found, more.get("verb", &"build"), word, count)


static func _count(found: Dictionary, verb: StringName, material: StringName, count: int) -> void:
	var tally: Dictionary = found["tally"]
	var row: Dictionary = tally.get(verb, {})
	row[material] = int(row.get(material, 0)) + count
	tally[verb] = row


static func _most(slices: Dictionary) -> StringName:
	var best: StringName = &""
	var most := 0
	for material: StringName in slices:
		var count := int(slices[material][1]) - int(slices[material][0])
		if count > most:
			most = count
			best = material
	return best


static func _verb_for(kind: StringName, fallback: StringName) -> StringName:
	return {&"platform": &"deck", &"decor": &"plant", &"roof": &"roof"}.get(kind, fallback)


static func _new_piece(found: Dictionary, old: Dictionary, now: Dictionary, piece: Dictionary, held: bool) -> void:
	var mark: Dictionary = piece["mark"]
	var kind: StringName = mark["kind"]
	var foot: float = (mark["frame"] as Transform3D).origin.y
	if kind == &"ground" or kind == &"floor":
		return
	var was := _info(old, mark["owner"])
	var here := _info(now, mark["owner"])
	if here.is_empty(): # a deck, a trellis or something in the garden
		_add(found, "moving", SETTLE if held else RISE, piece, {"top": foot + 1.0, "verb": _verb_for(kind, &"add")})
		return
	var top: float = here["top"]
	if was.is_empty():
		if kind == &"roof":
			_add(found, "moving", ROOF, piece, {"by": Vector3(0, held_lift(held, foot - (here["at"] as Vector3).y), 0), "verb": &"add"})
		else:
			_add(found, "moving", SETTLE if held else RISE, piece, {"top": top, "verb": &"add"})
		return
	match _change(was, here):
		0:
			return # It was there all along, behind what is gone now.
		1:
			_slide(found, was, here, piece, held)
		_:
			var taller := top > float(was["top"]) + NEAR
			var verb: StringName = &"raise" if taller else (&"lower" if top < float(was["top"]) - NEAR else &"move")
			if kind == &"roof":
				_add(found, "moving", ROOF, piece, {"by": Vector3(0, held_lift(true, 0.0), 0), "verb": verb})
			else:
				_add(found, "moving", RISE if taller and not held and foot >= float(was["top"]) - NEAR else SETTLE, piece, {"top": top, "verb": verb})


## Where a roof comes from: above, or up with the walls under it.
static func held_lift(held: bool, tall: float) -> float:
	return 0.28 if held else -tall


static func _slide(found: Dictionary, was: Dictionary, here: Dictionary, piece: Dictionary, held: bool) -> void:
	if held:
		_add(found, "moving", ROOF if piece["mark"]["kind"] == &"roof" else SETTLE, piece,
			{"top": here["top"], "by": Vector3(0, held_lift(true, 0.0), 0) if piece["mark"]["kind"] == &"roof" else Vector3.ZERO, "verb": &"move"})
		return
	_add(found, "moving", SLIDE, piece, {"by": (was["at"] as Vector3) - (here["at"] as Vector3), "verb": &"move"})


static func _moved_roof(found: Dictionary, old: Dictionary, now: Dictionary, from: Dictionary, piece: Dictionary, held: bool) -> void:
	var was := _info(old, piece["mark"]["owner"])
	var here := _info(now, piece["mark"]["owner"])
	if not was.is_empty() and not here.is_empty() and _change(was, here) == 1:
		_slide(found, was, here, piece, held)
		return
	var up := (piece["mark"]["frame"] as Transform3D).origin.y - (from["mark"]["frame"] as Transform3D).origin.y
	var tall := absf(up) > NEAR
	_add(found, "moving", ROOF, piece, {"by": Vector3(0, held_lift(held or not tall, up), 0),
		"verb": (&"raise" if up > 0.0 else &"lower") if tall else &"move"})


static func _same_place(found: Dictionary, old: Dictionary, now: Dictionary, from: Dictionary, piece: Dictionary, held: bool) -> void:
	var gone := {} # what the old piece had and the new one has not
	for material: StringName in from["slices"]:
		gone[material] = _corners(old["sink"], from, material)
	var fresh: Array = []
	var corners := {}
	for material: StringName in piece["slices"]:
		corners[material] = _corners(now["sink"], piece, material)
		if gone.has(material) and gone[material] == corners[material]:
			gone.erase(material)
		else:
			fresh.append(material)
	if fresh.is_empty() and gone.is_empty():
		return
	var kind: StringName = piece["mark"]["kind"]
	for material: StringName in fresh.duplicate():
		for other: StringName in gone:
			if gone[other] == corners[material]:
				gone.erase(other)
				fresh.erase(material)
				_count(found, &"paint", material, corners[material].size())
				_add(found, "leaving", FADE, from, {}, [other], true)
				found["box"] = (found["box"] as AABB).expand(piece["mark"]["frame"].origin) if found["corners"] > 0 else AABB(piece["mark"]["frame"].origin, Vector3.ZERO)
				found["corners"] += corners[material].size()
				break
	if fresh.is_empty() and gone.is_empty():
		return
	if kind == &"wall" or kind == &"under":
		fresh.erase(piece["mark"]["wall"])
		if not fresh.is_empty():
			var out: Vector3 = (piece["mark"]["frame"] as Transform3D).basis.z.normalized().snappedf(0.001)
			_add(found, "moving", FIT, piece, {"normal": out, "by": out * (0.05 if held else 0.16), "verb": &"window"}, fresh)
		elif not gone.is_empty():
			_count(found, &"window", piece["mark"]["wall"], 6)
			found["corners"] += 6
	elif kind == &"roof":
		_add(found, "moving", ROOF, piece, {"by": Vector3(0, held_lift(true, 0.0), 0), "verb": &"roof"})
	elif kind != &"ground" and kind != &"floor":
		_add(found, "moving", SETTLE, piece, {"top": (piece["mark"]["frame"] as Transform3D).origin.y + 1.0, "verb": _verb_for(kind, &"move")})


static func _gone(found: Dictionary, old: Dictionary, now: Dictionary, piece: Dictionary, held: bool) -> void:
	var mark: Dictionary = piece["mark"]
	var kind: StringName = mark["kind"]
	if kind == &"ground" or kind == &"floor":
		return
	var foot: float = (mark["frame"] as Transform3D).origin.y
	var was := _info(old, mark["owner"])
	var here := _info(now, mark["owner"])
	var verb: StringName = &"remove"
	if not here.is_empty():
		var change := _change(was, here)
		if change == 0:
			if not held:
				_add(found, "leaving", HOLD, piece, {}, [], true)
			return
		if change == 1 or kind == &"roof" or foot < float(here["top"]) - NEAR:
			return
		verb = &"lower"
	var top: float = was["top"] if not was.is_empty() else foot + 1.0
	var more := {"top": top, "verb": verb}
	if kind == &"roof":
		more["by"] = Vector3(0, -(foot - (was["at"] as Vector3).y), 0) if not was.is_empty() else Vector3.ZERO
	if held:
		_count(found, verb, mark["wall"], 6)
		found["corners"] += 6
		return
	_add(found, "leaving", SINK, piece, more)


static func _summed(found: Dictionary, old: Dictionary, now: Dictionary) -> Dictionary:
	var verb: StringName = &""
	var tally: Dictionary = found["tally"]
	# The word for the whole step: a raised house also moves its roof and changes a window.
	for word: StringName in [&"add", &"remove", &"raise", &"lower", &"deck", &"move", &"roof", &"plant", &"window", &"paint"]:
		if tally.has(word):
			verb = word
			break
	var material: StringName = &""
	if verb != &"":
		var most := 0
		for word: StringName in tally[verb]:
			if int(tally[verb][word]) > most and word != &"":
				most = tally[verb][word]
				material = word
	elif old["rest"][0] != now["rest"][0]:
		verb = &"plant" if (now["rest"][0] as Array).size() >= (old["rest"][0] as Array).size() else &"prune"
		material = &"ivy"
	elif old["rest"][1] != now["rest"][1]:
		verb = &"detail"
	var all := 0
	for word: StringName in now["sink"].materials_used():
		all += now["sink"].corners_of(word).size()
	return {"moving": found["moving"].values(), "leaving": found["leaving"].values(), "verb": verb, "material": material,
		"box": found["box"], "share": clampf(sqrt(float(found["corners"]) / maxf(all, 1.0)), 0.15, 1.0) if verb != &"" else 0.0}
