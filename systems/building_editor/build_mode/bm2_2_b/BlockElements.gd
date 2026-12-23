extends RefCounted
## Build mode BM2.2: everything the generator puts on a building, each with an anchor
## that survives resizing, shuffling, undo and reload. An id names the part, the wall,
## the storey and the metres from the end the thing follows, never a grid index, so
## it is the same element after a neighbour adds a grid line. Pure function of the plan.

const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const PLACES := {"start": "start", "end": "end", "center": "center"}


## Rows {id, kind, sid, face, storey, from, at_m, value, state}, in a fixed order.
static func list(plan: BlockPlan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not plan.massed:
		return out
	var door := plan.auto_door()
	for mass in plan.masses:
		var sid := int(mass["id"])
		var look := plan.look_of(mass)
		var states: Dictionary = look.get("states", {})
		out.append(_part(sid, "roof", BuildDetail.FACE_ROOF, look.get("roof", StringName(mass["roof"])), str(states.get(&"roof", "auto"))))
		if int(mass["base"]) == 0:
			out.append(_part(sid, "foundation", BuildDetail.FACE_PART, look.get("foundation", &"stone"), str(states.get(&"foundation", "auto"))))
		if look.get("drainage", false):
			for i in 2:
				var drain := _part(sid, "drain", BuildDetail.FACE_PART, i, str(states.get(&"drainage", "auto")))
				drain["id"] = "%s/%d" % [drain["id"], i]
				out.append(drain)
		var span := plan.mass_cells(mass)
		for dir in 4:
			for level in range(int(mass["base"]), int(mass["base"]) + int(mass["floors"])):
				for i in range(span[0], span[1] + 1) if dir % 2 == 0 else range(span[2], span[3] + 1):
					var cell := Vector3i(i, level, span[2] if dir == 0 else span[3])
					if dir % 2 == 1:
						cell = Vector3i(span[1] if dir == 1 else span[0], level, i)
					if not plan.has(cell) or not is_same(plan.mass_of(cell), mass) or not plan.shows_wall(cell, dir):
						continue
					var detail := plan.detail_at(cell, dir, door)
					if plan.opening_at(cell, dir, detail).is_empty():
						continue
					var place := plan.place_of(cell, dir)
					var own := plan.detail_row(cell, dir, detail)
					if not own.is_empty():
						# A choice keeps the place it was made at, whatever bay holds it now.
						place["from"] = str(own.get("from", BuildDetail.FROM_START))
						place["at_m"] = float(own.get("at_m", 0.0))
					var row := {"kind": &"entrance" if detail == &"door" else &"opening", "sid": sid, "face": dir,
						"storey": place["storey"], "from": place["from"], "at_m": place["at_m"], "value": detail,
						"state": str(own.get("state", "auto"))}
					row["id"] = "s%d/f%d/l%d/%s%+.3f/%s" % [sid, dir, row["storey"], PLACES[row["from"]], row["at_m"],
						"entrance" if detail == &"door" else "window"]
					out.append(row)
	return out


static func _part(sid: int, kind: String, face: int, value: Variant, state: String) -> Dictionary:
	return {"id": "s%d/%s" % [sid, kind], "kind": StringName(kind), "sid": sid, "face": face, "storey": 0,
		"from": "start", "at_m": 0.0, "value": value, "state": state}
