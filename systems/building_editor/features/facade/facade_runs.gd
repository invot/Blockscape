class_name FacadeRuns
extends RefCounted
## BC3.2 — the wall-face runs an opening or a finish can attach to, and the
## anchor resolver that keeps an attachment stable while the shell changes.
##
## A run is one buildable wall face of one story, as pure value data:
##   {
##     run_id: StringName,          preview key, derived from the source edge
##     source_id: StringName,       the block, wall component or curve that owns it
##     source_kind: StringName,     "block" | "wall" | "curve"
##     side: int,                   block side 0..3 (south, east, north, west) or -1
##     t0: float, t1: float,        the source-relative range this run covers
##     start: Vector2, end: Vector2, length: float,
##     direction: Vector2, normal: Vector2,      plan units, outward normal
##     arc_bulge: float, radius: float,          0 and 0 for a straight run
##     height: float, thickness: float, base_y: float,
##     loop_kind: StringName, component: int,
##     sources: Array[Dictionary],  every source edge that covers the span
##     exterior: bool, courtyard: bool, open_wall: bool,
##   }
##
## Runs come from three places, in this order: the compiled exterior spans of a
## story (blocks and full walls that close an outline), the full-wall components
## that are still open, and explicit arc rows a caller supplies (BC3.5 curves or
## a fixture). Half walls and fences never produce a run: they are too low and
## are exterior detail, not facade.
##
## An anchor is source-relative, never geometry-relative:
##   {source, source_kind, side, t, face, offset_m, witness}
## `t` is the fraction of the source edge, so a resize that keeps the wall valid
## carries the opening with it. `offset_m` and `witness` are the recorded run
## geometry at placement: they let a reattachment recognise a rebuilt wall whose
## source id changed, and report a shortened run instead of silently moving an
## opening.
##
## resolve_anchor() never guesses silently. It answers with one of the published
## outcomes: kept, moved, split, shortened, rebound, buried, missing. Only the
## first five are placeable; the last two are always explained in words.

const BACKEND_VERSION := 1

const SOURCE_BLOCK := &"block"
const SOURCE_WALL := &"wall"
const SOURCE_CURVE := &"curve"

const FACE_OUTWARD := &"outward"
const FACE_INWARD := &"inward"
const FACES: Array[StringName] = [FACE_OUTWARD, FACE_INWARD]

const OUTCOME_KEPT := &"kept"
const OUTCOME_MOVED := &"moved"
const OUTCOME_SPLIT := &"split"
const OUTCOME_SHORTENED := &"shortened"
const OUTCOME_REBOUND := &"rebound"
const OUTCOME_BURIED := &"buried"
const OUTCOME_MISSING := &"missing"

const CODE_ANCHOR_MISSING := &"anchor_missing"
const CODE_ANCHOR_BURIED := &"anchor_buried"
const CODE_ANCHOR_SPLIT := &"anchor_split"
const CODE_ANCHOR_EMPTY := &"anchor_empty"

const EPSILON := 0.0001
const T_EPSILON := 0.0005
const MIN_RUN := 0.2
const DEFAULT_HEIGHT := 2.8
const MIN_HEIGHT := 0.5
const MAX_HEIGHT := 12.0
const DEFAULT_THICKNESS := 0.2
const MIN_THICKNESS := 0.02
const MAX_THICKNESS := 1.0
const WITNESS_TOLERANCE := 0.02


# --- collection --------------------------------------------------------------


## Every run of one story, exterior spans first, then open full walls, then the
## caller's extra runs. Deterministic for the same input, whatever the source
## order. `options` accepts {"base_y": float, "thickness": float, "height": float}.
static func collect(story: Dictionary, extra_runs: Array = [], options: Dictionary = {}) -> Array[Dictionary]:
	var runs: Array[Dictionary] = []
	var story_height := clampf(float(story.get("height", options.get("height", DEFAULT_HEIGHT))),
		MIN_HEIGHT, MAX_HEIGHT)
	var base_y := float(options.get("base_y", 0.0))
	var thickness := clampf(float(options.get("thickness", DEFAULT_THICKNESS)),
		MIN_THICKNESS, MAX_THICKNESS)

	var compiled := ExteriorShapeKernel.compile(ExteriorAssembly.story_sources(story))
	for raw_span in compiled["spans"] as Array:
		if not (raw_span is Dictionary):
			continue
		var span: Dictionary = raw_span
		var length := float(span.get("length", 0.0))
		if length < MIN_RUN:
			continue
		var raw_sources: Variant = span.get("sources", [])
		if not (raw_sources is Array) or (raw_sources as Array).is_empty():
			continue
		var sources: Array[Dictionary] = []
		for raw_source in raw_sources as Array:
			if raw_source is Dictionary:
				sources.append((raw_source as Dictionary).duplicate(true))
		if sources.is_empty():
			continue
		var primary: Dictionary = sources[0]
		var loop_kind := StringName(str(span.get("loop_kind", &"exterior")))
		var run := _make_run(
			StringName(str(primary.get("id", ""))),
			StringName(str(primary.get("kind", SOURCE_WALL))),
			int(primary.get("side", -1)),
			float(primary.get("t0", 0.0)),
			float(primary.get("t1", 1.0)),
			span["start"],
			span["end"],
			0.0,
			story_height,
			thickness,
			base_y
		)
		run["loop_kind"] = loop_kind
		run["component"] = int(span.get("component", 0))
		run["sources"] = sources
		run["exterior"] = true
		run["courtyard"] = loop_kind == &"courtyard"
		run["open_wall"] = false
		runs.append(run)

	var summary: Dictionary = compiled.get("source_summary", {})
	var raw_components: Variant = story.get("components", [])
	if raw_components is Array:
		for raw in raw_components as Array:
			if not (raw is Dictionary):
				continue
			var component: Dictionary = raw
			if StringName(str(component.get("kind", &""))) != SOURCE_WALL:
				continue
			var component_id := StringName(str(component.get("component_id", "")))
			if String(component_id).is_empty():
				continue
			var entry: Dictionary = summary.get(component_id, {})
			var a_value: Variant = component.get("a", null)
			var b_value: Variant = component.get("b", null)
			if not (a_value is Vector2) or not (b_value is Vector2):
				continue
			var a: Vector2 = a_value
			var b: Vector2 = b_value
			var bulge := absf(float(component.get("bulge", component.get("arc_bulge", 0.0))))
			if bulge > EPSILON:
				# A bulged run is a curve: the footprint compiler only sees its
				# chord, so it is a surface run, never an envelope source.
				if bool(entry.get("on_envelope", false)):
					continue
			elif bool(entry.get("on_envelope", false)):
				# Already covered by a compiled span.
				continue
			var open_run := _make_run(
				component_id,
				SOURCE_WALL,
				-1,
				0.0,
				1.0,
				a,
				b,
				bulge,
				clampf(float(component.get("height", story_height)), MIN_HEIGHT, MAX_HEIGHT),
				clampf(float(component.get("thickness", thickness)), MIN_THICKNESS, MAX_THICKNESS),
				base_y
			)
			open_run["open_wall"] = true
			open_run["sources"] = [{"id": String(component_id), "kind": String(SOURCE_WALL), "side": -1, "t0": 0.0, "t1": 1.0}]
			runs.append(open_run)

	for raw in extra_runs:
		if not (raw is Dictionary):
			continue
		var extra: Dictionary = raw
		var a_value: Variant = extra.get("a", extra.get("start", null))
		var b_value: Variant = extra.get("b", extra.get("end", null))
		if not (a_value is Vector2) or not (b_value is Vector2):
			continue
		var a: Vector2 = a_value
		var b: Vector2 = b_value
		var source_id := StringName(str(extra.get("source_id", extra.get("curve_id", extra.get("id", SOURCE_CURVE)))))
		var bulge := float(extra.get("bulge", extra.get("arc_bulge", 0.0)))
		var extra_run := _make_run(
			source_id,
			StringName(str(extra.get("source_kind", SOURCE_CURVE))),
			-1,
			0.0,
			1.0,
			a,
			b,
			bulge,
			clampf(float(extra.get("height", story_height)), MIN_HEIGHT, MAX_HEIGHT),
			clampf(float(extra.get("thickness", thickness)), MIN_THICKNESS, MAX_THICKNESS),
			base_y + float(extra.get("base_y", 0.0))
		)
		var run_id := StringName(str(extra.get("run_id", "")))
		if not String(run_id).is_empty():
			extra_run["run_id"] = run_id
		extra_run["open_wall"] = true
		extra_run["sources"] = [{"id": String(source_id), "kind": String(extra_run["source_kind"]), "side": -1, "t0": 0.0, "t1": 1.0}]
		runs.append(extra_run)

	_make_run_ids_unique(runs)
	runs.sort_custom(_sort_runs)
	return runs


static func run_by_id(runs: Array[Dictionary], run_id: StringName) -> Dictionary:
	for run in runs:
		if StringName(str(run["run_id"])) == run_id:
			return run.duplicate(true)
	return {}


## Runs whose source is a half wall or a fence never exist, so a first-wave shell
## still answers with the walls it does have.
static func is_facade_kind(kind: StringName) -> bool:
	return kind == SOURCE_BLOCK or kind == SOURCE_WALL or kind == SOURCE_CURVE


# --- run geometry ------------------------------------------------------------


static func point_at(run: Dictionary, offset_m: float) -> Vector2:
	var length := float(run.get("length", 0.0))
	var start: Vector2 = run.get("start", Vector2.ZERO)
	var end: Vector2 = run.get("end", Vector2.ZERO)
	var bulge := float(run.get("arc_bulge", 0.0))
	if length <= EPSILON:
		return start
	var offset := clampf(offset_m, 0.0, length)
	if absf(bulge) <= EPSILON:
		var direction := (end - start) / maxf(start.distance_to(end), EPSILON)
		return start + direction * offset
	var frame := _arc_frame(start, end, bulge)
	if not bool(frame["arc"]):
		return start.lerp(end, offset / length)
	return _arc_point(frame, offset / length)


static func tangent_at(run: Dictionary, offset_m: float) -> Vector2:
	var length := float(run.get("length", 0.0))
	var start: Vector2 = run.get("start", Vector2.ZERO)
	var end: Vector2 = run.get("end", Vector2.ZERO)
	var bulge := float(run.get("arc_bulge", 0.0))
	if length <= EPSILON:
		return Vector2.RIGHT
	if absf(bulge) <= EPSILON:
		var delta := end - start
		return delta.normalized() if delta.length_squared() > EPSILON else Vector2.RIGHT
	var frame := _arc_frame(start, end, bulge)
	if not bool(frame["arc"]):
		return (end - start).normalized()
	var t := clampf(offset_m / length, 0.0, 1.0)
	var angle := float(frame["start_angle"]) + float(frame["sign"]) * float(frame["sweep"]) * t
	var unit := Vector2(-sin(angle), cos(angle))
	return unit * signf(float(frame["sign"]))


## Plan-space normal of one face. Outward follows the exterior loop (right-hand
## of the run direction), inward is the opposite.
static func face_normal(run: Dictionary, offset_m: float, face: StringName = FACE_OUTWARD) -> Vector2:
	var tangent := tangent_at(run, offset_m)
	var outward := Vector2(tangent.y, -tangent.x)
	return outward if face != FACE_INWARD else -outward


static func face_sign(face: StringName) -> float:
	return -1.0 if face == FACE_INWARD else 1.0


static func is_face(face: StringName) -> bool:
	return FACES.has(face)


## Arc part of a run at a fractional position, for a segmented preview.
static func arc_point(run: Dictionary, t: float) -> Vector2:
	var length := float(run.get("length", 0.0))
	return point_at(run, clampf(t, 0.0, 1.0) * length)


# --- anchors -----------------------------------------------------------------


## A fresh anchor for a source position. `run` is optional: with it, the anchor
## records the run geometry as its witness and the offset at placement.
static func anchor(
	source: StringName,
	source_kind: StringName,
	side: int,
	t: float,
	face: StringName,
	run: Dictionary = {},
	offset_m: float = 0.0
) -> Dictionary:
	var row := {
		"source": String(source),
		"source_kind": String(source_kind),
		"side": side,
		"t": clampf(t, 0.0, 1.0),
		"face": String(face if is_face(face) else FACE_OUTWARD),
		"offset_m": maxf(offset_m, 0.0),
		"witness": {},
	}
	if not run.is_empty():
		row["witness"] = witness(run)
	return row


## An anchor for a position on a known run, by offset in metres. This is the
## path a pointer uses: a pick returns a run and an offset, never a source
## fraction the UI would have to know about.
static func anchor_from_run(run: Dictionary, offset_m: float, face: StringName) -> Dictionary:
	var source := StringName(str(run.get("source_id", "")))
	var side := int(run.get("side", -1))
	var length := maxf(float(run.get("length", 0.0)), EPSILON)
	var local := clampf(offset_m / length, 0.0, 1.0)
	var range := source_range(run, source, side)
	var t := local
	if range.x >= 0.0:
		t = range.x + local * (range.y - range.x)
	return anchor(source, StringName(str(run.get("source_kind", SOURCE_WALL))), side, t, face, run, offset_m)


static func witness(run: Dictionary) -> Dictionary:
	var start: Vector2 = run.get("start", Vector2.ZERO)
	var end: Vector2 = run.get("end", Vector2.ZERO)
	return {
		"start": [start.x, start.y],
		"end": [end.x, end.y],
		"length": float(run.get("length", 0.0)),
	}


## The current anchor for a placement, with the witness refreshed.
static func refreshed_anchor(row: Dictionary, run: Dictionary, offset_m: float) -> Dictionary:
	var source := StringName(str(row.get("source", "")))
	var source_kind := StringName(str(row.get("source_kind", SOURCE_WALL)))
	var side := int(row.get("side", -1))
	var t := float(row.get("t", 0.5))
	var range := source_range(run, source, side)
	if range.x >= 0.0:
		t = clampf(t, range.x, range.y)
	return anchor(source, source_kind, side, t, StringName(str(row.get("face", FACE_OUTWARD))), run, offset_m)


## The source-relative range one run covers for an edge. x < 0 when the run does
## not carry that source.
static func source_range(run: Dictionary, source: StringName, side: int) -> Vector2:
	var raw_sources: Variant = run.get("sources", [])
	if raw_sources is Array:
		for raw in raw_sources as Array:
			if not (raw is Dictionary):
				continue
			var entry: Dictionary = raw
			if StringName(str(entry.get("id", ""))) != source:
				continue
			if int(entry.get("side", -1)) != side:
				continue
			var t0 := float(entry.get("t0", 0.0))
			var t1 := float(entry.get("t1", 1.0))
			return Vector2(minf(t0, t1), maxf(t0, t1))
	return Vector2(-1.0, -1.0)


## Resolve an anchor to a run. Never silent: an unplaceable anchor returns a
## published outcome, a stable reason code and a player-readable reason.
static func resolve_anchor(runs: Array[Dictionary], story: Dictionary, anchor_row: Dictionary) -> Dictionary:
	var source := StringName(str(anchor_row.get("source", "")))
	var side := int(anchor_row.get("side", -1))
	var t := float(anchor_row.get("t", 0.5))
	if String(source).is_empty():
		return _result(false, OUTCOME_MISSING, CODE_ANCHOR_EMPTY,
			"This opening is not attached to a wall.", {})
	if not is_finite(t):
		return _result(false, OUTCOME_MISSING, CODE_ANCHOR_EMPTY,
			"This opening has an invalid wall position.", {})
	t = clampf(t, 0.0, 1.0)

	var same_source: Array[Dictionary] = []
	var side_runs: Array[Dictionary] = []
	for run in runs:
		if not _run_has_source(run, source):
			continue
		same_source.append(run)
		if source_range(run, source, side).x >= 0.0:
			side_runs.append(run)

	if not side_runs.is_empty():
		for run in side_runs:
			var range := source_range(run, source, side)
			if t < range.x - T_EPSILON or t > range.y + T_EPSILON:
				continue
			var span := maxf(range.y - range.x, T_EPSILON)
			var local := clampf((t - range.x) / span, 0.0, 1.0)
			var outcome := OUTCOME_KEPT
			var reason := ""
			var code := &""
			if range.x > T_EPSILON or range.y < 1.0 - T_EPSILON:
				outcome = OUTCOME_SPLIT
				reason = "The wall is split here; this opening stays on the remaining face."
				code = CODE_ANCHOR_SPLIT
			return _result(true, outcome, code, reason, run, local, t)
		# The face is still there, but this position fell into the gap a crossing
		# block or wall cut out of it.
		return _result(false, OUTCOME_SPLIT, CODE_ANCHOR_SPLIT,
			"The wall is split here; this opening's centre is no longer on a wall face.", {})

	# No run carries the face: the source is either buried or gone.
	var rebound := _rebound(runs, anchor_row, source)
	if not rebound.is_empty():
		return rebound
	if not same_source.is_empty() or source_exists(story, source):
		return _result(false, OUTCOME_BURIED, CODE_ANCHOR_BURIED,
			"The wall face that held this opening is buried or no longer exterior.", {})
	return _result(false, OUTCOME_MISSING, CODE_ANCHOR_MISSING,
		"The wall that held this opening was removed.", {})


## True when the source edge still exists somewhere in the story's draft data.
static func source_exists(story: Dictionary, source: StringName) -> bool:
	if String(source).is_empty():
		return false
	var raw_blocks: Variant = story.get("blocks", [])
	if raw_blocks is Array:
		for raw in raw_blocks as Array:
			if raw is Dictionary and StringName(str((raw as Dictionary).get("block_id", ""))) == source:
				return true
	var raw_components: Variant = story.get("components", [])
	if raw_components is Array:
		for raw in raw_components as Array:
			if raw is Dictionary and StringName(str((raw as Dictionary).get("component_id", ""))) == source:
				return true
	var features: Variant = story.get("features", {})
	if features is Dictionary:
		var curves: Variant = (features as Dictionary).get("curves", [])
		if curves is Array:
			for raw in curves as Array:
				if not (raw is Dictionary):
					continue
				var row: Dictionary = raw
				for key in ["curve_id", "source_id", "id"]:
					if StringName(str(row.get(key, ""))) == source:
						return true
	return false


# --- helpers -----------------------------------------------------------------


static func world(point: Vector2, y: float) -> Vector3:
	return Vector3(point.x, y, point.y)


static func _make_run(
	source_id: StringName,
	source_kind: StringName,
	side: int,
	t0: float,
	t1: float,
	a: Vector2,
	b: Vector2,
	bulge: float,
	height: float,
	thickness: float,
	base_y: float
) -> Dictionary:
	var frame := _arc_frame(a, b, bulge)
	var is_arc := bool(frame["arc"])
	var length := float(frame["length"]) if is_arc else a.distance_to(b)
	var run := {
		"run_id": StringName("%s|%d|%.4f" % [String(source_id), side, minf(t0, t1)]),
		"source_id": source_id,
		"source_kind": source_kind,
		"side": side,
		"t0": minf(t0, t1),
		"t1": maxf(t0, t1),
		"start": a,
		"end": b,
		"length": length,
		"direction": (b - a).normalized() if a.distance_to(b) > EPSILON else Vector2.RIGHT,
		"normal": Vector2.ZERO,
		"arc_bulge": float(bulge) if is_arc else 0.0,
		"radius": float(frame["radius"]) if is_arc else 0.0,
		"height": clampf(height, MIN_HEIGHT, MAX_HEIGHT),
		"thickness": clampf(thickness, MIN_THICKNESS, MAX_THICKNESS),
		"base_y": base_y,
		"loop_kind": &"exterior",
		"component": -1,
		"sources": [],
		"exterior": true,
		"courtyard": false,
		"open_wall": false,
	}
	if is_arc:
		run["direction"] = tangent_at(run, 0.0)
	var direction: Vector2 = run["direction"]
	run["normal"] = Vector2(direction.y, -direction.x)
	return run


## Circle through both ends with the given sagitta/chord ratio. Mirrors
## WallSegment's analytic arc so a curve prices and fits the same everywhere.
static func _arc_frame(a: Vector2, b: Vector2, bulge: float) -> Dictionary:
	var chord := a.distance_to(b)
	var amount := absf(bulge)
	if chord <= EPSILON or amount <= EPSILON:
		return {"arc": false, "length": chord, "radius": 0.0, "sweep": 0.0, "sign": 0.0}
	var radius := chord * (1.0 + 4.0 * amount * amount) / (8.0 * amount)
	if radius <= EPSILON:
		return {"arc": false, "length": chord, "radius": 0.0, "sweep": 0.0, "sign": 0.0}
	var sweep := 2.0 * asin(clampf(chord / (2.0 * radius), 0.0, 1.0))
	var direction := (b - a) / chord
	var left := Vector2(-direction.y, direction.x)
	var towards_apex := left if bulge > 0.0 else -left
	var sagitta := amount * chord
	var centre := (a + b) * 0.5 - towards_apex * (radius - sagitta)
	return {
		"arc": true,
		"length": radius * sweep,
		"radius": radius,
		"sweep": sweep,
		"sign": -signf(bulge),
		"centre": centre,
		"start_angle": (a - centre).angle(),
	}


static func _arc_point(frame: Dictionary, t: float) -> Vector2:
	var radius := float(frame["radius"])
	var angle := float(frame["start_angle"]) + float(frame["sign"]) * float(frame["sweep"]) * clampf(t, 0.0, 1.0)
	var centre: Vector2 = frame["centre"]
	return centre + Vector2(cos(angle), sin(angle)) * radius


static func _run_has_source(run: Dictionary, source: StringName) -> bool:
	var raw_sources: Variant = run.get("sources", [])
	if raw_sources is Array:
		for raw in raw_sources as Array:
			if raw is Dictionary and StringName(str((raw as Dictionary).get("id", ""))) == source:
				return true
	return StringName(str(run.get("source_id", ""))) == source


## Match a rebuilt run by its recorded geometry. Deterministic: the first match
## in the canonical run order wins.
static func _rebound(runs: Array[Dictionary], anchor_row: Dictionary, source: StringName) -> Dictionary:
	var raw: Variant = anchor_row.get("witness", {})
	if not (raw is Dictionary) or (raw as Dictionary).is_empty():
		return {}
	var witness_row: Dictionary = raw
	var stored_start := _witness_point(witness_row.get("start", null))
	var stored_end := _witness_point(witness_row.get("end", null))
	if not (stored_start.is_finite() and stored_end.is_finite()):
		return {}
	var offset := maxf(float(anchor_row.get("offset_m", 0.0)), 0.0)
	for run in runs:
		var a: Vector2 = run.get("start", Vector2.ZERO)
		var b: Vector2 = run.get("end", Vector2.ZERO)
		var direct := a.distance_to(stored_start) <= WITNESS_TOLERANCE and b.distance_to(stored_end) <= WITNESS_TOLERANCE
		var flipped := a.distance_to(stored_end) <= WITNESS_TOLERANCE and b.distance_to(stored_start) <= WITNESS_TOLERANCE
		if not direct and not flipped:
			continue
		var length := float(run.get("length", 0.0))
		if length <= EPSILON:
			continue
		var local := clampf(offset / length, 0.0, 1.0)
		var range := source_range(run, StringName(str(run.get("source_id", ""))), int(run.get("side", -1)))
		var resolved_t := local if range.x < 0.0 else range.x + local * (range.y - range.x)
		return _result(true, OUTCOME_REBOUND, &"",
			"The wall was rebuilt; this opening is reattached to the new face.",
			run, local, resolved_t)
	return {}


## A stored [x, z] pair. Vector2(INF, INF) means "no usable point"; callers
## check is_finite() rather than comparing against null.
static func _witness_point(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array:
		var rows: Array = value
		if rows.size() >= 2:
			var x := _as_float(rows[0])
			var y := _as_float(rows[1])
			if is_finite(x) and is_finite(y):
				return Vector2(x, y)
	return Vector2(INF, INF)


static func _as_float(value: Variant) -> float:
	if value is float:
		return float(value)
	if value is int:
		return float(value)
	return NAN


static func _result(
	ok: bool,
	outcome: StringName,
	code: StringName,
	reason: String,
	run: Dictionary,
	local_t: float = 0.0,
	source_t: float = 0.0
) -> Dictionary:
	return {
		"ok": ok,
		"outcome": outcome,
		"reason_code": code,
		"reason": reason,
		"run": run,
		"local_t": clampf(local_t, 0.0, 1.0),
		"source_t": clampf(source_t, 0.0, 1.0),
		"offset_m": clampf(local_t, 0.0, 1.0) * float(run.get("length", 0.0)),
		"run_length": float(run.get("length", 0.0)),
	}


static func _make_run_ids_unique(runs: Array[Dictionary]) -> void:
	var seen: Dictionary = {}
	for run in runs:
		var run_id := StringName(str(run["run_id"]))
		if not seen.has(run_id):
			seen[run_id] = 1
			continue
		var index := int(seen[run_id]) + 1
		seen[run_id] = index
		run["run_id"] = StringName("%s|%d" % [String(run_id), index])


static func _sort_runs(a: Dictionary, b: Dictionary) -> bool:
	var kind_a := 0 if StringName(str(a.get("loop_kind", &"exterior"))) == &"exterior" else 1
	var kind_b := 0 if StringName(str(b.get("loop_kind", &"exterior"))) == &"exterior" else 1
	if kind_a != kind_b:
		return kind_a < kind_b
	var component_a := int(a.get("component", -1))
	var component_b := int(b.get("component", -1))
	if component_a != component_b:
		return component_a < component_b
	var start_a: Vector2 = a.get("start", Vector2.ZERO)
	var start_b: Vector2 = b.get("start", Vector2.ZERO)
	if absf(start_a.x - start_b.x) > EPSILON:
		return start_a.x < start_b.x
	if absf(start_a.y - start_b.y) > EPSILON:
		return start_a.y < start_b.y
	return String(a.get("run_id", "")).naturalnocasecmp_to(String(b.get("run_id", ""))) < 0
