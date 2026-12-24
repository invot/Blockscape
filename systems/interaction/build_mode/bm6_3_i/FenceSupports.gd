class_name FenceSupports
extends RefCounted
## What a fence or garden wall offers a climbing plant (CR-103): one surface for each side,
## bent and sloped like the fence. Worked out from the record; nothing here is saved.
## Row: agent-runs/build-mode/wave-8/BM8.1.interface.md, section 2, with `panels`.

const HALF_M := {&"stone": 0.18, &"brick": 0.12, &"iron": 0.02}
const HALF_BOARDS_M := 0.05
## Two bars for a tendril to take hold of, from the top and from the ground.
const RAIL_M := 0.2


## `blocked` as FenceMesh takes it: (point) -> bool, a street or a house stands there.
static func surfaces(record: Dictionary, holes: Array, blocked := Callable()) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var points: PackedVector2Array = record["points"]
	var kind := StringName(str(record["kind"]))
	var height := float(record["height_m"])
	var length := FenceShape.length(points)
	var stops := FenceShape.posts(points)
	if stops.size() < 2 or length <= 0.0 or height <= 0.0:
		return out
	var gaps: Array[Dictionary] = []
	for hole: Dictionary in holes:
		gaps.append({"kind": &"door", "from": float(hole["from_m"]), "to": float(hole["to_m"])})
	var feet := PackedVector3Array()
	var solid := FenceCatalog.is_wall(kind)
	for i in stops.size():
		var at := FenceShape.at(points, stops[i])
		feet.append(Vector3(at.x, FenceField.ground_at(at), at.y))
		if i > 0 and blocked.is_valid() and bool(blocked.call(FenceShape.at(points, (stops[i - 1] + stops[i]) * 0.5))):
			gaps.append({"kind": &"covered", "from": stops[i - 1], "to": stops[i]})
	var half := float(HALF_M.get(kind, HALF_BOARDS_M))
	for side: int in [1, -1]:
		# Seen from its own side a surface runs from left to right, so the other one starts
		# at the far end of the line.
		var back := side < 0
		if back:
			feet.reverse()
		var u := PackedFloat32Array()
		for i in stops.size():
			u.append(length - stops[stops.size() - 1 - i] if back else stops[i])
		var clear: Array[Dictionary] = []
		for gap in gaps:
			clear.append(_gap(gap["kind"], length - gap["to"] if back else gap["from"], length - gap["from"] if back else gap["to"], height))
		var panels: Array[Dictionary] = []
		for i in range(1, u.size()):
			var run := u[i] - u[i - 1]
			if run < 0.001:
				continue
			var along := (feet[i] - feet[i - 1]) / run
			var out_of := Vector3(along.x, 0.0, along.z).normalized().cross(Vector3.UP)
			if out_of.is_zero_approx():
				continue
			panels.append({"rect": Rect2(u[i - 1], 0.0, run, height),
				"frame": Transform3D(Basis(along, Vector3.UP, out_of), feet[i - 1] - along * u[i - 1] + out_of * half)})
		if panels.is_empty():
			return out
		var bars := PackedVector2Array()
		if not solid:
			for at_u in u:
				bars.append_array([Vector2(at_u, 0.0), Vector2(at_u, height)])
			for v: float in [minf(RAIL_M, height * 0.5), height - minf(RAIL_M, height * 0.5)]:
				bars.append_array([Vector2(0.0, v), Vector2(length, v)])
		var first: Transform3D = panels[0]["frame"]
		var row := {
			"key": "fence:%s:%d" % [record["id"], side], "kind": &"fence", "host": {"kind": "fence", "fence": String(record["id"]), "side": side},
			"label": FenceCatalog.title(kind), "origin": first.origin, "along": first.basis.x.normalized(), "up": Vector3.UP, "out": first.basis.z,
			"size": Vector2(length, height), "outline": PackedVector2Array([Vector2.ZERO, Vector2(length, 0.0), Vector2(length, height), Vector2(0.0, height)]),
			"clear": clear, "holes": clear.map(func(gap: Dictionary) -> PackedVector2Array: return gap["points"]),
			"supports": bars, "edges": range(0, bars.size(), 2).map(func(i: int) -> PackedVector2Array: return bars.slice(i, i + 2)),
			"cling": solid, "thickness": half * 2.0,
			"foot": PackedVector2Array([Vector2.ZERO, Vector2(length, 0.0)]), "next": [], "panels": panels,
		}
		row["stamp"] = hash([row["size"], clear, bars, solid, panels])
		out.append(row)
	return out


static func _gap(kind: StringName, from: float, to: float, height: float) -> Dictionary:
	return {"kind": kind, "points": PackedVector2Array([Vector2(from, -1.0), Vector2(to, -1.0), Vector2(to, height + 1.0), Vector2(from, height + 1.0)])}
