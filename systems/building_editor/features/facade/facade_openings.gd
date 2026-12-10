class_name FacadeOpenings
extends RefCounted
## BC3.2 — doors, windows, storefronts and service openings on a story's walls.
##
## An opening is a stored, anchored value row inside the story's `openings`
## feature bucket. This module never mutates the draft: every call returns the new
## row list, so the session applies it through its own undo entry (BC4.1).
##
## Row shape (primitives only, so it survives .tres, JSON and the save contract):
##   {
##     opening_id: String, kind: String, family: String,
##     anchor: {source, source_kind, side, t, face, offset_m,
##              witness: {start: [x, z], end: [x, z], length}},
##     width, height, sill, depth: float,
##     trim, frame, glass: String,
##     state: "placed" | "detached", outcome: String, reason: String, reason_code: String,
##   }
##
## Every geometry value is in metres and every price is integer cents. The module
## returns descriptors for the assembly, not meshes: a cut, its trim frame, a
## shallow glass plane set back from the face, the reveal returns and the analytic
## quantities. Rendering hooks land with the shared builders in BC4.2.
##
## Outcomes are explicit (DESIGN.md): a shortened, split or buried wall reports a
## named outcome and a reason. An opening is never dropped silently — a detached
## row stays in the list until the player reattaches or removes it.

const BUCKET := &"openings"

const STATE_PLACED := &"placed"
const STATE_DETACHED := &"detached"

const OUTCOME_NO_FIT := &"no_fit"

const SLOT_REVEAL := &"reveal"
const SLOT_GLASS := &"glass"
const SLOT_FRAME := &"frame"
const SLOT_TRIM := &"trim"
const SLOT_PANEL := &"panel"

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"

const CODE_OVERLAP := &"opening_overlap"
const CODE_OVERSIZED := &"opening_oversized"
const CODE_CORNER := &"opening_corner_clearance"
const CODE_BAD_SIZE := &"opening_bad_size"
const CODE_BAD_KIND := &"opening_bad_kind"
const CODE_LIMIT := &"opening_limit"
const CODE_MISSING := &"opening_missing"
const CODE_REPEAT_SKIPPED := &"opening_repeat_skipped"
const CODE_DEEP_GLASS := &"opening_deep_glass"

const EPSILON := 0.0001
const MIN_DEPTH := 0.02
const MAX_DEPTH := 0.4
const EDGE_CLEARANCE := 0.10
const MAX_OPENINGS := 256
const MAX_REPEAT := 32
const MIN_REPEAT_SPACING := 0.2
const GLASS_SEGMENT := 1.1
const MAX_GLASS_SEGMENTS := 12
const MAX_PANELS := 64
const FLAT_NORMAL_EPSILON := 0.000001


# --- reading and writing rows ------------------------------------------------


## The stored rows of one story, sanitised. A row with no id is skipped; a row
## with an unknown kind or a repaired number is kept, so the player can see it
## and remove it instead of losing it.
static func read(story: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var features: Variant = story.get("features", {})
	if not (features is Dictionary):
		return out
	var raw: Variant = (features as Dictionary).get(String(BUCKET), [])
	if not (raw is Array):
		return out
	var seen: Dictionary = {}
	for item in raw as Array:
		if not (item is Dictionary):
			continue
		var row := _sanitize_row(item as Dictionary)
		if row.is_empty():
			continue
		var opening_id := StringName(str(row["opening_id"]))
		if seen.has(opening_id):
			continue
		seen[opening_id] = true
		out.append(row)
	return out


## A copy of the story with a replaced opening row list. The caller stores the
## result; nothing is written in place.
static func with_rows(story: Dictionary, rows: Array[Dictionary]) -> Dictionary:
	var copy := story.duplicate(true)
	var features: Dictionary = {}
	if copy.get("features") is Dictionary:
		features = (copy["features"] as Dictionary).duplicate(true)
	features[String(BUCKET)] = _plain_rows(rows)
	copy["features"] = features
	return copy


static func find_row(rows: Array[Dictionary], opening_id: StringName) -> int:
	for index in rows.size():
		if StringName(str(rows[index]["opening_id"])) == opening_id:
			return index
	return -1


# --- evaluation --------------------------------------------------------------


## Validate the whole story and describe every opening. `options` accepts
## {"base_y": float, "thickness": float} and passes to the run collector.
static func evaluate(story: Dictionary, extra_runs: Array = [], options: Dictionary = {}) -> Dictionary:
	var runs := FacadeRuns.collect(story, extra_runs, options)
	return _evaluate_rows(story, runs, read(story), options)


## Hover preview: the candidate row is validated against the story without
## being stored. `valid` is false when the candidate would be refused.
static func preview(story: Dictionary, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	var options: Dictionary = request.get("options", {})
	var runs := FacadeRuns.collect(story, extra_runs, options)
	var rows := read(story)
	var candidate_result := _candidate_row(story, runs, rows, request, options)
	if not bool(candidate_result["ok"]):
		return {
			"valid": false,
			"row": {},
			"descriptor": _detached_descriptor(candidate_result.get("row", {}), candidate_result),
			"issues": candidate_result.get("issues", []),
			"reason": str(candidate_result.get("reason", "")),
			"reason_code": StringName(str(candidate_result.get("reason_code", &""))),
		}
	var row: Dictionary = candidate_result["row"]
	var probe := _with_row(rows, row)
	var evaluation := _evaluate_rows(story, runs, probe, options)
	var descriptor := _descriptor_for(evaluation, StringName(str(row["opening_id"])))
	var blocking := _blocking_issues(evaluation, StringName(str(row["opening_id"])))
	return {
		"valid": descriptor != {} and blocking.is_empty(),
		"row": row,
		"descriptor": descriptor,
		"issues": _issues_for(evaluation, StringName(str(row["opening_id"]))),
		"reason": "" if blocking.is_empty() else str(blocking[0].get("reason", "")),
		"reason_code": &"" if blocking.is_empty() else StringName(str(blocking[0].get("code", &""))),
	}


## Place one opening. Refused with a reason when the anchor is gone, the cut is
## oversized, or it overlaps an opening already on that face.
static func add(story: Dictionary, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	var options: Dictionary = request.get("options", {})
	var runs := FacadeRuns.collect(story, extra_runs, options)
	var rows := read(story)
	if rows.size() >= MAX_OPENINGS:
		return _refused(CODE_LIMIT, "This story already has %d openings." % MAX_OPENINGS, rows)
	var result := _candidate_row(story, runs, rows, request, options)
	if not bool(result["ok"]):
		return result
	var row: Dictionary = result["row"]
	var probe := _with_row(rows, row)
	var evaluation := _evaluate_rows(story, runs, probe, options)
	var blocking := _blocking_issues(evaluation, StringName(str(row["opening_id"])))
	if not blocking.is_empty():
		return {
			"ok": false,
			"rows": rows,
			"row": row,
			"issues": blocking,
			"reason": str(blocking[0].get("reason", "")),
			"reason_code": StringName(str(blocking[0].get("code", &""))),
			"descriptor": _descriptor_for(evaluation, StringName(str(row["opening_id"]))),
		}
	return {
		"ok": true,
		"rows": _derived_rows(evaluation),
		"row": row,
		"issues": _issues_for(evaluation, StringName(str(row["opening_id"]))),
		"reason": "",
		"reason_code": &"",
		"descriptor": _descriptor_for(evaluation, StringName(str(row["opening_id"]))),
		"outcome": StringName(str(_descriptor_for(evaluation, StringName(str(row["opening_id"]))).get("outcome", &""))),
	}


## Move one opening along its wall (or onto another wall through a new anchor).
## Width and height are unchanged: this is move, not resize.
static func move(story: Dictionary, opening_id: StringName, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	var options: Dictionary = request.get("options", {})
	var runs := FacadeRuns.collect(story, extra_runs, options)
	var rows := read(story)
	var index := find_row(rows, opening_id)
	if index < 0:
		return _refused(CODE_MISSING, "That opening is no longer on this story.", rows)
	var anchor_req: Dictionary = request.get("anchor", {})
	var resolved := _resolve_request(runs, story, anchor_req)
	if not bool(resolved["ok"]):
		return _refused(StringName(str(resolved.get("reason_code", &""))), str(resolved.get("reason", "")), rows)
	var row := _copy_row(rows[index])
	var run: Dictionary = resolved["run"]
	var local := float(resolved["local_t"])
	row["anchor"] = _anchor_for(resolved, run, local, StringName(str(resolved.get("face",
		FacadeRuns.FACE_OUTWARD))))
	row["state"] = STATE_PLACED
	row["outcome"] = FacadeRuns.OUTCOME_KEPT
	row["reason"] = ""
	row["reason_code"] = &""
	var probe := _copy_rows(rows)
	probe[index] = row
	var evaluation := _evaluate_rows(story, runs, probe, options)
	var blocking := _blocking_issues(evaluation, opening_id)
	if not blocking.is_empty():
		return {
			"ok": false,
			"rows": rows,
			"row": row,
			"issues": blocking,
			"reason": str(blocking[0].get("reason", "")),
			"reason_code": StringName(str(blocking[0].get("code", &""))),
		}
	return {
		"ok": true,
		"rows": _derived_rows(evaluation),
		"row": row,
		"issues": _issues_for(evaluation, opening_id),
		"reason": "",
		"reason_code": &"",
		"descriptor": _descriptor_for(evaluation, opening_id),
	}


## Repeat one opening along its run. A slot that would overlap or leave the run
## is skipped and counted, never placed on top of another opening.
static func repeat_openings(
	story: Dictionary,
	opening_id: StringName,
	request: Dictionary,
	extra_runs: Array = []
) -> Dictionary:
	var options: Dictionary = request.get("options", {})
	var runs := FacadeRuns.collect(story, extra_runs, options)
	var rows := read(story)
	var index := find_row(rows, opening_id)
	if index < 0:
		return _refused(CODE_MISSING, "That opening is no longer on this story.", rows)
	var count := int(request.get("count", 1))
	var spacing := float(request.get("spacing_m", 0.0))
	if count < 1 or count > MAX_REPEAT:
		return _refused(CODE_BAD_SIZE, "Repeat needs between 1 and %d copies." % MAX_REPEAT, rows)
	if not is_finite(spacing) or spacing < MIN_REPEAT_SPACING:
		return _refused(CODE_BAD_SIZE, "Repeat spacing must be at least %.2f m." % MIN_REPEAT_SPACING, rows)
	var source_row := rows[index]
	var resolved := FacadeRuns.resolve_anchor(runs, story, source_row["anchor"])
	if not bool(resolved["ok"]):
		return _refused(StringName(str(resolved.get("reason_code", &""))), str(resolved.get("reason", "")), rows)
	var run: Dictionary = resolved["run"]
	var base_offset := float(resolved["local_t"]) * float(run["length"])
	# Use the resolved face: a repeat must stay on the physical side the seed is on.
	var face := StringName(str(resolved.get("face", FacadeRuns.FACE_OUTWARD)))
	var probe := _copy_rows(rows)
	var added: Array[Dictionary] = []
	var skipped := 0
	var first_reason := ""
	for step in range(1, count + 1):
		var offset := base_offset + spacing * float(step)
		if offset - float(source_row["width"]) * 0.5 < -EPSILON:
			skipped += 1
			continue
		if offset + float(source_row["width"]) * 0.5 > float(run["length"]) + EPSILON:
			skipped += 1
			continue
		var candidate := _copy_row(source_row)
		candidate["opening_id"] = String(Ids.next(&"open"))
		candidate["anchor"] = FacadeRuns.anchor_from_run(run, offset, face)
		candidate["state"] = STATE_PLACED
		candidate["outcome"] = FacadeRuns.OUTCOME_KEPT
		candidate["reason"] = ""
		candidate["reason_code"] = &""
		var trial := _with_row(probe, candidate)
		var evaluation := _evaluate_rows(story, runs, trial, options)
		var blocking := _blocking_issues(evaluation, StringName(str(candidate["opening_id"])))
		if not blocking.is_empty():
			skipped += 1
			if first_reason.is_empty():
				first_reason = str(blocking[0].get("reason", ""))
			continue
		probe = trial
		added.append(_copy_row(candidate))
	var issues: Array[Dictionary] = []
	if skipped > 0:
		var reason := "%d of %d repeats were skipped" % [skipped, count]
		if not first_reason.is_empty():
			reason += ": %s" % first_reason
		issues.append(_issue(CODE_REPEAT_SKIPPED, SEVERITY_ADVISORY, reason, opening_id))
	return {
		"ok": not added.is_empty(),
		"rows": probe,
		"added": added,
		"skipped": skipped,
		"issues": issues,
		"reason": "" if not added.is_empty() else "No repeat fit along this wall.",
		"reason_code": &"" if not added.is_empty() else CODE_OVERSIZED,
	}


static func remove(story: Dictionary, opening_id: StringName) -> Dictionary:
	var rows := read(story)
	var index := find_row(rows, opening_id)
	if index < 0:
		return _refused(CODE_MISSING, "That opening is no longer on this story.", rows)
	var removed := rows[index]
	var out := _copy_rows(rows)
	out.remove_at(index)
	return {
		"ok": true,
		"rows": out,
		"removed": removed,
		"issues": [],
		"reason": "",
		"reason_code": &"",
	}


## Reattach every stored opening to the current shell. Nothing is dropped: each
## row comes back placed or detached, with a named outcome and a reason.
static func reattach(story: Dictionary, extra_runs: Array = []) -> Dictionary:
	var runs := FacadeRuns.collect(story, extra_runs, {})
	var rows := read(story)
	var out: Array[Dictionary] = []
	var outcomes: Array[Dictionary] = []
	var issues: Array[Dictionary] = []
	var changed := false
	for row in rows:
		var opening_id := StringName(str(row["opening_id"]))
		var def := FacadeCatalog.kind(StringName(str(row["kind"])))
		var resolved := FacadeRuns.resolve_anchor(runs, story, row["anchor"])
		var next := _copy_row(row)
		var outcome := StringName(str(resolved.get("outcome", FacadeRuns.OUTCOME_MISSING)))
		var reason := str(resolved.get("reason", ""))
		var code := StringName(str(resolved.get("reason_code", &"")))
		if def.is_empty():
			next["state"] = STATE_DETACHED
			next["outcome"] = FacadeRuns.OUTCOME_MISSING
			next["reason"] = "This opening type is no longer in the catalog."
			next["reason_code"] = CODE_BAD_KIND
			outcome = StringName(str(next["outcome"]))
			reason = str(next["reason"])
			code = CODE_BAD_KIND
		elif not bool(resolved["ok"]):
			next["state"] = STATE_DETACHED
			next["outcome"] = outcome
			next["reason"] = reason
			next["reason_code"] = String(code)
		else:
			var run: Dictionary = resolved["run"]
			var placement := _placement(row, def, resolved)
			if not bool(placement["ok"]):
				next["state"] = STATE_DETACHED
				next["outcome"] = OUTCOME_NO_FIT
				next["reason"] = str(placement.get("reason", ""))
				next["reason_code"] = String(placement.get("code", CODE_OVERSIZED))
				outcome = OUTCOME_NO_FIT
				reason = str(next["reason"])
				code = StringName(str(next["reason_code"]))
			else:
				var local := float(resolved["local_t"])
				next["state"] = STATE_PLACED
				next["anchor"] = _anchor_for(resolved, run, local,
					StringName(str(resolved.get("face", FacadeRuns.FACE_OUTWARD))))
				var placement_outcome := _outcome_for(row, resolved)
				next["outcome"] = placement_outcome
				next["reason"] = _outcome_reason(placement_outcome, row, resolved)
				next["reason_code"] = String(resolved.get("reason_code", &""))
				outcome = placement_outcome
				reason = str(next["reason"])
				code = StringName(str(next["reason_code"]))
		# `changed` tracks the placement, not the transient note: a second pass on
		# an unchanged shell must report a no-op.
		if next["anchor"] != row.get("anchor", {}) or next["state"] != row.get("state", ""):
			changed = true
		out.append(next)
		outcomes.append({
			"opening_id": opening_id,
			"outcome": outcome,
			"state": StringName(str(next["state"])),
			"reason": reason,
			"reason_code": code,
		})
		if StringName(str(next["state"])) == STATE_DETACHED:
			issues.append(_issue(code, SEVERITY_BLOCKING, reason, opening_id))
	return {
		"rows": out,
		"outcomes": outcomes,
		"changed": changed,
		"issues": issues,
		"blocking": not issues.is_empty(),
	}


# --- internals: candidates ----------------------------------------------------


static func _candidate_row(
	story: Dictionary,
	runs: Array[Dictionary],
	rows: Array[Dictionary],
	request: Dictionary,
	options: Dictionary
) -> Dictionary:
	var kind_id := StringName(str(request.get("kind", &"")))
	var def := FacadeCatalog.kind(kind_id)
	if def.is_empty():
		return _refused(CODE_BAD_KIND, "That opening type is not in the catalog.", rows)
	var anchor_req: Variant = request.get("anchor", {})
	if not (anchor_req is Dictionary):
		return _refused(FacadeRuns.CODE_ANCHOR_EMPTY, "An opening needs a wall anchor.", rows)
	var resolved := _resolve_request(runs, story, anchor_req)
	if not bool(resolved["ok"]):
		return _refused(StringName(str(resolved.get("reason_code", &""))), str(resolved.get("reason", "")), rows)
	var run: Dictionary = resolved["run"]
	var face := StringName(str((anchor_req as Dictionary).get("face", FacadeRuns.FACE_OUTWARD)))
	if not FacadeRuns.is_face(face):
		face = FacadeRuns.FACE_OUTWARD
	var width := _number(request, "width", float(def["width"]))
	var height := _number(request, "height", float(def["height"]))
	var sill := _number(request, "sill", float(def["sill"]))
	var depth := _number(request, "depth", float(def["depth"]))
	if is_nan(width) or is_nan(height) or is_nan(sill) or is_nan(depth):
		return _refused(CODE_BAD_SIZE, "An opening needs finite width, height, sill and depth.", rows)
	var trim := StringName(str(request.get("trim", def["trim"])))
	var frame := StringName(str(request.get("frame", def["frame"])))
	var glass := StringName(str(request.get("glass", def["glass"])))
	if not FacadeCatalog.has_trim(trim):
		trim = StringName(str(def["trim"]))
	if not FacadeCatalog.has_frame(frame):
		frame = StringName(str(def["frame"]))
	if not FacadeCatalog.has_glass(glass):
		glass = StringName(str(def["glass"]))
	var opening_id := StringName(str(request.get("opening_id", "")))
	if String(opening_id).is_empty():
		opening_id = Ids.next(&"open")
	elif find_row(rows, opening_id) >= 0:
		opening_id = Ids.next(&"open")
	var local := float(resolved["local_t"])
	var row := {
		"opening_id": String(opening_id),
		"kind": String(kind_id),
		"family": String(def["family"]),
		"anchor": _anchor_for(resolved, run, local, face),
		"width": width,
		"height": height,
		"sill": sill,
		"depth": depth,
		"trim": String(trim),
		"frame": String(frame),
		"glass": String(glass),
		"state": STATE_PLACED,
		"outcome": String(FacadeRuns.OUTCOME_KEPT),
		"reason": "",
		"reason_code": "",
	}
	return {
		"ok": true,
		"row": row,
		"rows": rows,
		"issues": [],
		"reason": "",
		"reason_code": &"",
	}


## An anchor request may name a source position directly, or name a run and an
## offset in metres (that is what a pointer pick produces).
static func _resolve_request(runs: Array[Dictionary], story: Dictionary, anchor_req: Dictionary) -> Dictionary:
	if anchor_req.has("source") and not String(anchor_req.get("source", "")).is_empty():
		return FacadeRuns.resolve_anchor(runs, story, anchor_req)
	var run_id := StringName(str(anchor_req.get("run_id", "")))
	if String(run_id).is_empty():
		return FacadeRuns.resolve_anchor(runs, story, anchor_req)
	for run in runs:
		if StringName(str(run["run_id"])) != run_id:
			continue
		var offset := float(anchor_req.get("offset_m", float(run["length"]) * 0.5))
		var face := StringName(str(anchor_req.get("face", FacadeRuns.FACE_OUTWARD)))
		var built := FacadeRuns.anchor_from_run(run, offset, face)
		return FacadeRuns.resolve_anchor(runs, story, built)
	return _refused(FacadeRuns.CODE_ANCHOR_MISSING, "That wall face is no longer on this story.", [])


static func _anchor_for(_resolved: Dictionary, run: Dictionary, local: float, face: StringName) -> Dictionary:
	return FacadeRuns.anchor_from_run(run, local * float(run["length"]), face)


# --- internals: evaluation ---------------------------------------------------


static func _evaluate_rows(
	story: Dictionary,
	runs: Array[Dictionary],
	rows: Array[Dictionary],
	options: Dictionary
) -> Dictionary:
	var entries: Array[Dictionary] = []
	var issues: Array[Dictionary] = []
	var base_y := float(options.get("base_y", 0.0))
	for row in rows:
		var opening_id := StringName(str(row["opening_id"]))
		var def := FacadeCatalog.kind(StringName(str(row["kind"])))
		var row_issues: Array[Dictionary] = []
		var resolved := FacadeRuns.resolve_anchor(runs, story, row["anchor"])
		var state := STATE_DETACHED
		var outcome := StringName(str(resolved.get("outcome", FacadeRuns.OUTCOME_MISSING)))
		var code := StringName(str(resolved.get("reason_code", &"")))
		var reason := str(resolved.get("reason", ""))
		var placement: Dictionary = {}
		if def.is_empty():
			code = CODE_BAD_KIND
			reason = "This opening type is no longer in the catalog."
		elif not bool(resolved.get("ok", false)):
			pass
		else:
			placement = _placement(row, def, resolved)
			if not bool(placement.get("ok", false)):
				code = StringName(str(placement.get("code", CODE_OVERSIZED)))
				reason = str(placement.get("reason", ""))
				outcome = OUTCOME_NO_FIT
			else:
				state = STATE_PLACED
				outcome = _outcome_for(row, resolved)
				code = StringName(str(resolved.get("reason_code", &"")))
				reason = _outcome_reason(outcome, row, resolved)
				for raw in placement.get("issues", []) as Array:
					if raw is Dictionary:
						row_issues.append((raw as Dictionary).duplicate(true))
		if state == STATE_DETACHED:
			row_issues.append(_issue(code, SEVERITY_BLOCKING, reason, opening_id))
		if StringName(str(resolved.get("advisory", &""))) == FacadeRuns.CODE_ANCHOR_BAD_WITNESS:
			row_issues.append(_issue(FacadeRuns.CODE_ANCHOR_BAD_WITNESS, SEVERITY_ADVISORY,
				"This opening's stored wall record was unreadable and was dropped.", opening_id))
		var row_out := _copy_row(row)
		row_out["state"] = state
		row_out["outcome"] = String(outcome)
		row_out["reason"] = reason
		row_out["reason_code"] = String(code)
		entries.append({
			"row": row_out,
			"source_row": row,
			"def": def,
			"resolved": resolved,
			"placement": placement,
			"state": state,
			"outcome": outcome,
			"issues": row_issues,
			"face": StringName(str(resolved.get("face", FacadeRuns.FACE_OUTWARD))),
			"base_y": base_y,
		})

	_mark_overlaps(entries)

	var descriptors: Array[Dictionary] = []
	var counts: Dictionary = {}
	var totals := _empty_totals()
	for entry in entries:
		for raw in entry["issues"] as Array:
			if raw is Dictionary:
				issues.append((raw as Dictionary).duplicate(true))
		var descriptor := _descriptor(entry)
		descriptors.append(descriptor)
		if StringName(str(descriptor["status"])) == STATE_PLACED:
			var kind_key := str(descriptor["kind"])
			counts[kind_key] = int(counts.get(kind_key, 0)) + 1
			_add_totals(totals, descriptor["quantities"] as Dictionary)
	var blocking := false
	for issue in issues:
		if StringName(str(issue.get("severity", SEVERITY_ADVISORY))) == SEVERITY_BLOCKING:
			blocking = true
			break
	var rows_out: Array[Dictionary] = []
	for entry in entries:
		rows_out.append(_copy_row(entry["row"]))
	return {
		"runs": runs,
		"rows": rows_out,
		"descriptors": descriptors,
		"issues": issues,
		"blocking": blocking,
		"counts": counts,
		"quantities": totals,
		"story_id": StringName(str(story.get("story_id", &""))),
	}


## Two openings may not share a wall position and a height band on the same face.
## A transom or a clerestory lives above another opening by design, so a shared
## position alone is not a conflict. Different faces of one wall are independent,
## and so are different walls.
static func _mark_overlaps(entries: Array[Dictionary]) -> void:
	var groups: Dictionary = {}
	for entry in entries:
		if StringName(str(entry["state"])) != STATE_PLACED:
			continue
		var run: Dictionary = entry["resolved"]["run"]
		var key := "%s|%s" % [str(run["run_id"]), str(entry["face"])]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(entry)
	for key in groups.keys():
		var group: Array = groups[key]
		if group.size() < 2:
			continue
		for i in group.size():
			var first: Dictionary = group[i]
			var a_start := float(first["placement"]["start"])
			var a_end := float(first["placement"]["end"])
			for j in range(i + 1, group.size()):
				var second: Dictionary = group[j]
				var b_start := float(second["placement"]["start"])
				var b_end := float(second["placement"]["end"])
				if not _height_bands_share(first["placement"], second["placement"]):
					continue
				var overlap := minf(a_end, b_end) - maxf(a_start, b_start)
				if overlap <= EPSILON:
					continue
				var reason := "Two openings overlap on the same wall face by %.2f m." % overlap
				_attach_issue(first, _issue(CODE_OVERLAP, SEVERITY_BLOCKING, reason,
					StringName(str(first["row"]["opening_id"]))))
				_attach_issue(second, _issue(CODE_OVERLAP, SEVERITY_BLOCKING, reason,
					StringName(str(second["row"]["opening_id"]))))


## True when two placements share part of their height range, so one would cut
## into the other. A band above a tall opening is a clear fit.
static func _height_bands_share(first: Dictionary, second: Dictionary) -> bool:
	var a_low := float(first.get("sill", 0.0))
	var a_high := a_low + float(first.get("height", 0.0))
	var b_low := float(second.get("sill", 0.0))
	var b_high := b_low + float(second.get("height", 0.0))
	return minf(a_high, b_high) - maxf(a_low, b_low) > EPSILON


static func _attach_issue(entry: Dictionary, issue: Dictionary) -> void:
	var list: Array = entry["issues"]
	for raw in list:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("code", &""))) == StringName(str(issue["code"])):
			if str((raw as Dictionary).get("target_id", "")) == str(issue.get("target_id", "")):
				return
	list.append(issue)


static func _placement(row: Dictionary, def: Dictionary, resolved: Dictionary) -> Dictionary:
	var run: Dictionary = resolved["run"]
	var length := float(run.get("length", 0.0))
	var width := float(row["width"])
	var height := float(row["height"])
	var sill := float(row["sill"])
	var depth := float(row["depth"])
	var centre := float(resolved["local_t"]) * length
	if not is_finite(width) or not is_finite(height) or not is_finite(sill) or not is_finite(depth):
		return _placement_refusal(CODE_BAD_SIZE, "This opening has an invalid size.")
	if width < float(def["min_width"]) - EPSILON or width > float(def["max_width"]) + EPSILON:
		return _placement_refusal(CODE_OVERSIZED,
			"A %s is between %.2f m and %.2f m wide." % [str(def["label"]), float(def["min_width"]), float(def["max_width"])])
	if height < float(def["min_height"]) - EPSILON or height > float(def["max_height"]) + EPSILON:
		return _placement_refusal(CODE_OVERSIZED,
			"A %s is between %.2f m and %.2f m tall." % [str(def["label"]), float(def["min_height"]), float(def["max_height"])])
	if sill < float(def["min_sill"]) - EPSILON or sill > float(def["max_sill"]) + EPSILON:
		return _placement_refusal(CODE_OVERSIZED,
			"The sill of a %s must be between %.2f m and %.2f m." % [
				str(def["label"]), float(def["min_sill"]), float(def["max_sill"])])
	if depth < MIN_DEPTH - EPSILON or depth > MAX_DEPTH + EPSILON:
		return _placement_refusal(CODE_OVERSIZED,
			"Glass depth must be between %.2f m and %.2f m." % [MIN_DEPTH, MAX_DEPTH])
	if centre - width * 0.5 < -EPSILON or centre + width * 0.5 > length + EPSILON:
		return _placement_refusal(CODE_OVERSIZED,
			"This wall face is %.2f m long; a %.2f m opening does not fit." % [length, width])
	var head_clearance := float(def.get("head_clearance", 0.05))
	if sill + height > float(run.get("height", 0.0)) - head_clearance + EPSILON:
		return _placement_refusal(CODE_OVERSIZED,
			"A %.2f m opening at %.2f m sill is taller than this %.2f m wall." % [
				height, sill, float(run.get("height", 0.0))])
	var issues: Array[Dictionary] = []
	var margin := minf(centre - width * 0.5, length - (centre + width * 0.5))
	if margin < EDGE_CLEARANCE - EPSILON:
		issues.append(_issue(CODE_CORNER, SEVERITY_ADVISORY,
			"This opening sits %.2f m from a wall end." % maxf(margin, 0.0),
			StringName(str(row["opening_id"]))))
	if depth > float(run.get("thickness", 0.0)) * 0.5 + EPSILON:
		issues.append(_issue(CODE_DEEP_GLASS, SEVERITY_ADVISORY,
			"Glass depth %.2f m reaches the far side of a %.2f m wall." % [
				depth, float(run.get("thickness", 0.0))],
			StringName(str(row["opening_id"]))))
	return {
		"ok": true,
		"centre": centre,
		"start": centre - width * 0.5,
		"end": centre + width * 0.5,
		"width": width,
		"height": height,
		"sill": sill,
		"depth": depth,
		"edge_margin": margin,
		"issues": issues,
		"reason": "",
		"code": &"",
	}


static func _placement_refusal(code: StringName, reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "code": code, "issues": [], "centre": 0.0,
		"start": 0.0, "end": 0.0, "width": 0.0, "height": 0.0, "sill": 0.0, "depth": 0.0,
		"edge_margin": 0.0}


static func _outcome_for(row: Dictionary, resolved: Dictionary) -> StringName:
	var outcome := StringName(str(resolved.get("outcome", FacadeRuns.OUTCOME_KEPT)))
	if outcome == FacadeRuns.OUTCOME_REBOUND or outcome == FacadeRuns.OUTCOME_SPLIT:
		return outcome
	var anchor_row: Dictionary = row["anchor"] if row.get("anchor") is Dictionary else {}
	var witness_row: Dictionary = anchor_row.get("witness", {}) if anchor_row.get("witness") is Dictionary else {}
	var stored_length := float(witness_row.get("length", 0.0))
	if stored_length > 0.0 and float(resolved.get("run_length", 0.0)) < stored_length - 0.01:
		return FacadeRuns.OUTCOME_SHORTENED
	# The outcome describes the opening, not the drawing order: a wall redrawn
	# end-for-end leaves it on the same spot, so that is `kept`, not `moved`.
	if absf(float((resolved["run"] as Dictionary).get("arc_bulge", 0.0))) > EPSILON:
		# The witness is a chord, so an arc keeps the offset reading instead.
		var stored_offset := float(anchor_row.get("offset_m", 0.0))
		if stored_offset > 0.0 and absf(float(resolved.get("offset_m", 0.0)) - stored_offset) > 0.005:
			return FacadeRuns.OUTCOME_MOVED
		return FacadeRuns.OUTCOME_KEPT
	var stored_world := _witness_world(witness_row, float(anchor_row.get("offset_m", 0.0)))
	var resolved_world := FacadeRuns.point_at(resolved["run"], float(resolved.get("offset_m", 0.0)))
	if stored_world != Vector2(INF, INF) and stored_world.distance_to(resolved_world) > 0.005:
		return FacadeRuns.OUTCOME_MOVED
	return FacadeRuns.OUTCOME_KEPT


static func _witness_world(witness_row: Dictionary, offset_m: float) -> Vector2:
	var start_value: Variant = witness_row.get("start", null)
	var end_value: Variant = witness_row.get("end", null)
	var start := _pair_point(start_value)
	var end := _pair_point(end_value)
	if not (start.is_finite() and end.is_finite()) or start.distance_to(end) <= EPSILON:
		return Vector2(INF, INF)
	return start + (end - start).normalized() * offset_m


static func _pair_point(value: Variant) -> Vector2:
	if value is Vector2:
		var point: Vector2 = value
		return point if point.is_finite() else Vector2(INF, INF)
	if value is Array:
		var rows: Array = value
		if rows.size() >= 2 and (rows[0] is int or rows[0] is float) and (rows[1] is int or rows[1] is float):
			return Vector2(float(rows[0]), float(rows[1]))
	return Vector2(INF, INF)


static func _outcome_reason(outcome: StringName, row: Dictionary, resolved: Dictionary) -> String:
	match outcome:
		FacadeRuns.OUTCOME_MOVED:
			return "The opening moved with its wall to %.2f m along the face." % float(resolved.get("offset_m", 0.0))
		FacadeRuns.OUTCOME_SHORTENED:
			var witness_row: Dictionary = (row["anchor"] as Dictionary).get("witness", {})
			return "The wall is shorter now: %.2f m (was %.2f m); the opening still fits." % [
				float(resolved.get("run_length", 0.0)), float(witness_row.get("length", 0.0))]
		_:
			return str(resolved.get("reason", ""))


# --- internals: descriptors --------------------------------------------------


static func _descriptor(entry: Dictionary) -> Dictionary:
	var row: Dictionary = entry["row"]
	var def: Dictionary = entry["def"]
	var state := StringName(str(entry["state"]))
	var outcome := StringName(str(entry["outcome"]))
	var issues: Array[Dictionary] = []
	for raw in entry["issues"] as Array:
		if raw is Dictionary:
			issues.append((raw as Dictionary).duplicate(true))
	var descriptor := {
		"opening_id": StringName(str(row["opening_id"])),
		"kind": StringName(str(row["kind"])),
		"family": StringName(str(row.get("family", &""))),
		"label": "" if def.is_empty() else str(def["label"]),
		"shape": "" if def.is_empty() else str(def["shape"]),
		"status": state,
		"outcome": outcome,
		"reason": str(row.get("reason", "")),
		"reason_code": StringName(str(row.get("reason_code", &""))),
		"run_id": &"",
		"face": StringName(str(entry["face"])),
		"valid": state == STATE_PLACED and not _has_blocking(issues),
		"issues": issues,
		"cut": {},
		"panels": [],
		"slots": {} if def.is_empty() else _slot_set(row, def),
		"quantities": _empty_quantities(),
	}
	if state != STATE_PLACED or def.is_empty():
		return descriptor
	var run: Dictionary = entry["resolved"]["run"]
	var placement: Dictionary = entry["placement"]
	var face := StringName(str(entry["face"]))
	var panels := _build_panels(row, def, entry["resolved"], placement, entry["base_y"], face)
	var cut := _cut_box(row, def, entry["resolved"], placement, entry["base_y"], face)
	var quantities := _quantities(row, def, placement, panels)
	descriptor["run_id"] = StringName(str(run["run_id"]))
	descriptor["cut"] = cut
	descriptor["panels"] = panels
	descriptor["quantities"] = quantities
	if def["shape"] == FacadeCatalog.SHAPE_BAY:
		descriptor["valid"] = descriptor["valid"] and float(def.get("bay_projection", 0.0)) > 0.0
	descriptor["valid"] = descriptor["valid"] and not _has_blocking_descriptor(issues)
	return descriptor


static func _cut_box(
	_row: Dictionary,
	def: Dictionary,
	resolved: Dictionary,
	placement: Dictionary,
	base_y: float,
	face: StringName
) -> Dictionary:
	var run: Dictionary = resolved["run"]
	base_y = float(run["base_y"])
	var sign := FacadeRuns.face_sign(face)
	var centre := float(placement["centre"])
	var width := float(placement["width"])
	var height := float(placement["height"])
	var sill := float(placement["sill"])
	var depth := float(placement["depth"])
	var thickness := float(run["thickness"])
	var inner := clampf(depth, MIN_DEPTH, maxf(MIN_DEPTH, thickness * 0.5 - 0.005))
	var point := FacadeRuns.point_at(run, centre)
	var tangent := FacadeRuns.tangent_at(run, centre)
	var normal := FacadeRuns.face_normal(run, centre, face)
	var start := FacadeRuns.point_at(run, maxf(centre - width * 0.5, 0.0))
	var end := FacadeRuns.point_at(run, minf(centre + width * 0.5, float(run["length"])))
	return {
		# `normal` already carries the face sign, so the cut centre sits on that
		# face of the wall either way round.
		"centre": FacadeRuns.world(point + normal * (thickness * 0.5), base_y + sill + height * 0.5),
		"start": FacadeRuns.world(start, base_y + sill),
		"end": FacadeRuns.world(end, base_y + sill),
		"width": width,
		"height": height,
		"sill": sill,
		"depth": inner,
		"wall_thickness": thickness,
		"tangent": FacadeRuns.world(tangent, 0.0),
		"normal": FacadeRuns.world(normal, 0.0),
		"arc": absf(float(run.get("arc_bulge", 0.0))) > EPSILON,
		"radius": float(run.get("radius", 0.0)),
		"shape": StringName(str(def["shape"])),
	}


static func _build_panels(
	row: Dictionary,
	def: Dictionary,
	resolved: Dictionary,
	placement: Dictionary,
	base_y: float,
	face: StringName
) -> Array[Dictionary]:
	var panels: Array[Dictionary] = []
	var run: Dictionary = resolved["run"]
	base_y = float(run["base_y"])
	var sign := FacadeRuns.face_sign(face)
	var thickness := float(run["thickness"])
	var length := float(run["length"])
	var centre := float(placement["centre"])
	var width := float(placement["width"])
	var height := float(placement["height"])
	var sill := float(placement["sill"])
	var depth := float(placement["depth"])
	var left := clampf(centre - width * 0.5, 0.0, length)
	var right := clampf(centre + width * 0.5, 0.0, length)
	var y0 := base_y + sill
	var y1 := y0 + height
	var face_lateral := sign * thickness * 0.5
	var inner := clampf(depth, MIN_DEPTH, maxf(MIN_DEPTH, thickness * 0.5 - 0.005))
	var glass_lateral := sign * (thickness * 0.5 - inner)
	var outward := FacadeRuns.face_normal(run, centre, FacadeRuns.FACE_OUTWARD) * sign
	var shape := StringName(str(def["shape"]))
	var trim_row := FacadeCatalog.trim(StringName(str(row.get("trim", def["trim"]))))
	var trim_width := float(trim_row.get("width", 0.0))
	var projection := float(trim_row.get("projection", 0.0))
	var frame_row := FacadeCatalog.frame_params(StringName(str(row.get("frame", def["frame"]))))
	var frame_width := float(frame_row.get("width", 0.07))
	var glass_slot := SLOT_GLASS
	var front_lateral := glass_lateral
	if shape == FacadeCatalog.SHAPE_BAY:
		front_lateral = face_lateral + sign * float(def.get("bay_projection", 0.0))
	elif shape == FacadeCatalog.SHAPE_ROLLUP:
		glass_slot = SLOT_PANEL

	# Reveals: the cut returns from the wall face to the glass plane.
	panels.append(_panel([
		_offset_point(run, left, face_lateral, y0),
		_offset_point(run, left, face_lateral, y1),
		_offset_point(run, left, minf(front_lateral, glass_lateral), y1),
		_offset_point(run, left, minf(front_lateral, glass_lateral), y0),
	], _normal3(FacadeRuns.tangent_at(run, left), 0.0), SLOT_REVEAL))
	panels.append(_panel([
		_offset_point(run, right, minf(front_lateral, glass_lateral), y0),
		_offset_point(run, right, minf(front_lateral, glass_lateral), y1),
		_offset_point(run, right, face_lateral, y1),
		_offset_point(run, right, face_lateral, y0),
	], _normal3(-FacadeRuns.tangent_at(run, right), 0.0), SLOT_REVEAL))
	panels.append(_panel([
		_offset_point(run, left, face_lateral, y1),
		_offset_point(run, right, face_lateral, y1),
		_offset_point(run, right, glass_lateral, y1),
		_offset_point(run, left, glass_lateral, y1),
	], Vector3.DOWN, SLOT_REVEAL))
	if sill > 0.0001:
		panels.append(_panel([
			_offset_point(run, left, glass_lateral, y0),
			_offset_point(run, right, glass_lateral, y0),
			_offset_point(run, right, face_lateral, y0),
			_offset_point(run, left, face_lateral, y0),
		], Vector3.UP, SLOT_REVEAL))

	# The glazed (or panelled) surface, segmented on a curve.
	if shape == FacadeCatalog.SHAPE_BAY:
		var inset := minf(float(def.get("bay_projection", 0.0)), width * 0.25)
		var front_left := left + inset
		var front_right := right - inset
		_append_quad_panels(panels, run, left, front_left, face_lateral, front_lateral, y0, y1,
			outward, SLOT_GLASS, 1)
		_append_quad_panels(panels, run, front_left, front_right, front_lateral, front_lateral, y0, y1,
			outward, SLOT_GLASS, _facets(run, front_right - front_left))
		_append_quad_panels(panels, run, front_right, right, front_lateral, face_lateral, y0, y1,
			outward, SLOT_GLASS, 1)
	elif shape == FacadeCatalog.SHAPE_MULLION_RUN:
		var bays := int(def.get("divisions", 0))
		if bays < 1:
			bays = maxi(1, int(round(width / 1.2)))
		var bay_width := width / float(bays)
		for bay in bays:
			var bay_left := left + bay_width * float(bay)
			var bay_right := left + bay_width * float(bay + 1)
			_append_quad_panels(panels, run, bay_left, bay_right, glass_lateral, glass_lateral,
				y0, y1, outward, glass_slot, _facets(run, bay_right - bay_left))
			if bay > 0:
				_append_quad_panels(panels, run, bay_left - frame_width * 0.5, bay_left + frame_width * 0.5,
					face_lateral, face_lateral, y0, y1, outward, SLOT_FRAME, 1)
	else:
		_append_quad_panels(panels, run, left, right, glass_lateral, glass_lateral,
			y0, y1, outward, glass_slot, _facets(run, width))

	# Sash frame: a narrow border on the glass plane.
	var frame_lateral := glass_lateral + sign * 0.004
	var frame_y0 := y0
	var frame_y1 := y1
	panels.append(_panel([
		_offset_point(run, left, frame_lateral, frame_y0),
		_offset_point(run, left, frame_lateral, frame_y1),
		_offset_point(run, left + frame_width, frame_lateral, frame_y1),
		_offset_point(run, left + frame_width, frame_lateral, frame_y0),
	], _normal3(outward, 0.0), SLOT_FRAME))
	panels.append(_panel([
		_offset_point(run, right - frame_width, frame_lateral, frame_y0),
		_offset_point(run, right - frame_width, frame_lateral, frame_y1),
		_offset_point(run, right, frame_lateral, frame_y1),
		_offset_point(run, right, frame_lateral, frame_y0),
	], _normal3(outward, 0.0), SLOT_FRAME))
	panels.append(_panel([
		_offset_point(run, left, frame_lateral, frame_y1 - frame_width),
		_offset_point(run, right, frame_lateral, frame_y1 - frame_width),
		_offset_point(run, right, frame_lateral, frame_y1),
		_offset_point(run, left, frame_lateral, frame_y1),
	], _normal3(outward, 0.0), SLOT_FRAME))
	panels.append(_panel([
		_offset_point(run, left, frame_lateral, frame_y0),
		_offset_point(run, right, frame_lateral, frame_y0),
		_offset_point(run, right, frame_lateral, frame_y0 + frame_width),
		_offset_point(run, left, frame_lateral, frame_y0 + frame_width),
	], _normal3(outward, 0.0), SLOT_FRAME))

	# Trim: the face border that survives the cut.
	if trim_width > 0.0001:
		var trim_lateral := face_lateral + sign * projection
		_append_trim_strip(panels, run, left - trim_width, left, y0 - trim_width, y1 + trim_width,
			trim_lateral, outward, trim_width)
		_append_trim_strip(panels, run, right, right + trim_width, y0 - trim_width, y1 + trim_width,
			trim_lateral, outward, trim_width)
		_append_trim_strip(panels, run, left - trim_width, right + trim_width, y1, y1 + trim_width,
			trim_lateral, outward, trim_width)
		_append_trim_strip(panels, run, left - trim_width, right + trim_width, y0 - trim_width, y0,
			trim_lateral, outward, trim_width)

	# Roll-up guide rails sit proud of the face on both jambs.
	if shape == FacadeCatalog.SHAPE_ROLLUP:
		var rail_lateral := face_lateral + sign * 0.04
		_append_trim_strip(panels, run, left - 0.1, left, y0, y1, rail_lateral, outward, 0.1)
		_append_trim_strip(panels, run, right, right + 0.1, y0, y1, rail_lateral, outward, 0.1)

	if panels.size() > MAX_PANELS:
		panels.resize(MAX_PANELS)
	return panels


static func _append_quad_panels(
	panels: Array[Dictionary],
	run: Dictionary,
	offset_a: float,
	offset_b: float,
	lateral_a: float,
	lateral_b: float,
	y0: float,
	y1: float,
	outward: Vector2,
	slot: StringName,
	segments: int
) -> void:
	var count := clampi(segments, 1, MAX_GLASS_SEGMENTS)
	for segment in count:
		var t0 := float(segment) / float(count)
		var t1 := float(segment + 1) / float(count)
		var a := lerpf(offset_a, offset_b, t0)
		var b := lerpf(offset_a, offset_b, t1)
		var la := lerpf(lateral_a, lateral_b, t0)
		var lb := lerpf(lateral_a, lateral_b, t1)
		var mid := (a + b) * 0.5
		var normal := FacadeRuns.face_normal(run, mid, FacadeRuns.FACE_OUTWARD)
		panels.append(_panel([
			_offset_point(run, a, la, y0),
			_offset_point(run, b, lb, y0),
			_offset_point(run, b, lb, y1),
			_offset_point(run, a, la, y1),
		], _normal3(normal if normal.dot(outward) >= 0.0 else -normal, 0.0), slot))


static func _append_trim_strip(
	panels: Array[Dictionary],
	run: Dictionary,
	offset_a: float,
	offset_b: float,
	y0: float,
	y1: float,
	lateral: float,
	outward: Vector2,
	width: float
) -> void:
	var count := _facets(run, offset_b - offset_a)
	for segment in count:
		var t0 := float(segment) / float(count)
		var t1 := float(segment + 1) / float(count)
		var a := lerpf(offset_a, offset_b, t0)
		var b := lerpf(offset_a, offset_b, t1)
		var mid := (a + b) * 0.5
		var normal := FacadeRuns.face_normal(run, mid, FacadeRuns.FACE_OUTWARD)
		panels.append(_panel([
			_offset_point(run, a, lateral, y0),
			_offset_point(run, b, lateral, y0),
			_offset_point(run, b, lateral, y1),
			_offset_point(run, a, lateral, y1),
		], _normal3(normal if normal.dot(outward) >= 0.0 else -normal, 0.0), SLOT_TRIM))


static func _segment_count(width: float) -> int:
	return clampi(int(ceil(maxf(width, EPSILON) / GLASS_SEGMENT)), 1, MAX_GLASS_SEGMENTS)


## A straight run needs one facet; a curve is faceted, so its glass and trim can
## follow the tangent instead of cutting a chord through the wall.
static func _facets(run: Dictionary, width: float) -> int:
	if absf(float(run.get("arc_bulge", 0.0))) <= EPSILON:
		return 1
	return _segment_count(width)


static func _offset_point(run: Dictionary, offset: float, lateral: float, y: float) -> Vector3:
	var plan := FacadeRuns.point_at(run, offset)
	var normal := FacadeRuns.face_normal(run, offset, FacadeRuns.FACE_OUTWARD)
	return Vector3(plan.x + normal.x * lateral, y, plan.y + normal.y * lateral)


static func _normal3(plan_normal: Vector2, y: float) -> Vector3:
	return Vector3(plan_normal.x, y, plan_normal.y)


static func _panel(corners: Array[Vector3], normal: Vector3, slot: StringName) -> Dictionary:
	var area := _quad_area(corners)
	var safe_normal := normal.normalized() if normal.length_squared() > FLAT_NORMAL_EPSILON else Vector3.UP
	return {
		"slot": slot,
		"corners": corners,
		"normal": safe_normal,
		"area_m2": area,
	}


static func _quad_area(corners: Array[Vector3]) -> float:
	if corners.size() < 4:
		return 0.0
	var diagonal_a := corners[2] - corners[0]
	var diagonal_b := corners[3] - corners[1]
	return 0.5 * diagonal_a.cross(diagonal_b).length()


static func _quantities(
	row: Dictionary,
	def: Dictionary,
	placement: Dictionary,
	panels: Array[Dictionary]
) -> Dictionary:
	var width := float(placement["width"])
	var height := float(placement["height"])
	var trim_row := FacadeCatalog.trim(StringName(str(row.get("trim", def["trim"]))))
	var trim_width := float(trim_row.get("width", 0.0))
	var glass_area := 0.0
	var panel_area := 0.0
	var trim_area := 0.0
	var frame_area := 0.0
	for panel in panels:
		var area := float(panel["area_m2"])
		match StringName(str(panel["slot"])):
			SLOT_GLASS:
				glass_area += area
			SLOT_PANEL:
				panel_area += area
			SLOT_TRIM:
				trim_area += area
			SLOT_FRAME:
				frame_area += area
	var perimeter := 2.0 * (width + height)
	return {
		"count": 1,
		"cut_area_m2": width * height,
		"glass_area_m2": glass_area,
		"panel_area_m2": panel_area,
		"trim_area_m2": trim_area,
		"frame_area_m2": frame_area,
		"trim_length_m": perimeter if trim_width > 0.0 else 0.0,
		"frame_length_m": perimeter,
		"width_m": width,
		"height_m": height,
		"sill_m": float(placement["sill"]),
		"unit_cents": FacadeCatalog.unit_cents(StringName(str(row["kind"]))),
		"cost_cents": FacadeCatalog.unit_cents(StringName(str(row["kind"]))),
	}


static func _empty_quantities() -> Dictionary:
	return {
		"count": 0,
		"cut_area_m2": 0.0,
		"glass_area_m2": 0.0,
		"panel_area_m2": 0.0,
		"trim_area_m2": 0.0,
		"frame_area_m2": 0.0,
		"trim_length_m": 0.0,
		"frame_length_m": 0.0,
		"width_m": 0.0,
		"height_m": 0.0,
		"sill_m": 0.0,
		"unit_cents": 0,
		"cost_cents": 0,
	}


static func _empty_totals() -> Dictionary:
	var totals := {
		"count": 0,
		"cut_area_m2": 0.0,
		"glass_area_m2": 0.0,
		"panel_area_m2": 0.0,
		"trim_area_m2": 0.0,
		"frame_area_m2": 0.0,
		"trim_length_m": 0.0,
		"frame_length_m": 0.0,
		"cost_cents": 0,
	}
	return totals


static func _add_totals(totals: Dictionary, row: Dictionary) -> void:
	totals["count"] = int(totals["count"]) + int(row.get("count", 0))
	for key in ["cut_area_m2", "glass_area_m2", "panel_area_m2", "trim_area_m2", "frame_area_m2",
			"trim_length_m", "frame_length_m"]:
		totals[key] = float(totals[key]) + float(row.get(key, 0.0))
	totals["cost_cents"] = int(totals["cost_cents"]) + int(row.get("cost_cents", 0))


static func _slot_set(row: Dictionary, def: Dictionary) -> Dictionary:
	var out: Dictionary = FacadeCatalog.slot_params(StringName(str(row["kind"])))
	out[SLOT_TRIM] = FacadeCatalog.trim_params(StringName(str(row.get("trim", def["trim"]))))
	out[SLOT_FRAME] = FacadeCatalog.frame_params(StringName(str(row.get("frame", def["frame"]))))
	out[SLOT_GLASS] = FacadeCatalog.glass_params(StringName(str(row.get("glass", def["glass"]))))
	return out


static func _detached_descriptor(row: Dictionary, result: Dictionary) -> Dictionary:
	var kind_id := StringName(str(row.get("kind", &"")))
	var def := FacadeCatalog.kind(kind_id)
	return {
		"opening_id": StringName(str(row.get("opening_id", &""))),
		"kind": kind_id,
		"family": StringName(str(row.get("family", &""))),
		"label": "" if def.is_empty() else str(def["label"]),
		"shape": "" if def.is_empty() else str(def["shape"]),
		"status": STATE_DETACHED,
		"outcome": StringName(str(result.get("outcome", FacadeRuns.OUTCOME_MISSING))),
		"reason": str(result.get("reason", "")),
		"reason_code": StringName(str(result.get("reason_code", &""))),
		"run_id": &"",
		"face": FacadeRuns.FACE_OUTWARD,
		"valid": false,
		"issues": result.get("issues", []),
		"cut": {},
		"panels": [],
		"slots": {},
		"quantities": _empty_quantities(),
	}


# --- internals: row hygiene --------------------------------------------------


static func _sanitize_row(raw: Dictionary) -> Dictionary:
	var opening_id := StringName(str(raw.get("opening_id", raw.get("id", ""))))
	if String(opening_id).is_empty():
		return {}
	var kind_id := StringName(str(raw.get("kind", "")))
	if String(kind_id).is_empty():
		kind_id = &"window"
	var def := FacadeCatalog.kind(kind_id)
	var family := StringName(str(raw.get("family", "")))
	if family.is_empty():
		family = StringName(str(def.get("family", FacadeCatalog.FAMILY_RESIDENTIAL)))
	# The anchor is kept as stored: resolve_anchor() checks every field and names
	# the bad one, so a malformed row detaches with a reason instead of being
	# silently rewritten into a different wall.
	var anchor_value: Variant = raw.get("anchor", {})
	var anchor_row: Dictionary = (anchor_value as Dictionary).duplicate(true) if anchor_value is Dictionary else {}
	if anchor_row.is_empty():
		anchor_row = FacadeRuns.anchor(&"", &"", -1, 0.5, FacadeRuns.FACE_OUTWARD)
	return {
		"opening_id": String(opening_id),
		"kind": String(kind_id),
		"family": String(family),
		"anchor": anchor_row,
		"width": _positive(raw.get("width", 0.0), float(def.get("width", 1.2))),
		"height": _positive(raw.get("height", 0.0), float(def.get("height", 1.2))),
		"sill": _positive_or_zero(raw.get("sill", 0.0), float(def.get("sill", 0.0))),
		"depth": _positive(raw.get("depth", 0.0), float(def.get("depth", 0.09))),
		"trim": String(_choice(raw.get("trim", ""), def.get("trim", FacadeCatalog.DEFAULT_TRIM),
			FacadeCatalog.TRIM_PROFILES.keys())),
		"frame": String(_choice(raw.get("frame", ""), def.get("frame", FacadeCatalog.DEFAULT_FRAME),
			FacadeCatalog.FRAME_SLOTS.keys())),
		"glass": String(_choice(raw.get("glass", ""), def.get("glass", FacadeCatalog.DEFAULT_GLASS),
			FacadeCatalog.GLASS_SLOTS.keys())),
		"state": String(STATE_PLACED if str(raw.get("state", STATE_PLACED)) == String(STATE_PLACED) else STATE_DETACHED),
		"outcome": String(str(raw.get("outcome", FacadeRuns.OUTCOME_KEPT))),
		"reason": str(raw.get("reason", "")),
		"reason_code": str(raw.get("reason_code", "")),
	}


static func _choice(value: Variant, fallback: Variant, options: Array) -> String:
	var text := str(value)
	if options.has(text) or options.has(StringName(text)):
		return text
	return str(fallback)


static func _positive(value: Variant, fallback: float) -> float:
	var number := _number_value(value)
	return number if is_finite(number) and number > 0.0 else fallback


static func _positive_or_zero(value: Variant, fallback: float) -> float:
	var number := _number_value(value)
	return number if is_finite(number) and number >= 0.0 else fallback


static func _number_value(value: Variant) -> float:
	if value is float:
		return float(value)
	if value is int:
		return float(value)
	return NAN


static func _number(source: Dictionary, key: String, fallback: float) -> float:
	if not source.has(key):
		return fallback
	var value := _number_value(source[key])
	return value if is_finite(value) else NAN


static func _plain_rows(rows: Array[Dictionary]) -> Array:
	var out: Array = []
	for row in rows:
		out.append(row.duplicate(true))
	return out


static func _copy_rows(rows: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in rows:
		out.append(_copy_row(row))
	return out


static func _copy_row(row: Dictionary) -> Dictionary:
	return row.duplicate(true)


static func _with_row(rows: Array[Dictionary], row: Dictionary) -> Array[Dictionary]:
	var out := _copy_rows(rows)
	out.append(_copy_row(row))
	return out


static func _derived_rows(evaluation: Dictionary) -> Array[Dictionary]:
	return _copy_rows(evaluation["rows"] as Array[Dictionary])


static func _issues_for(evaluation: Dictionary, opening_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in evaluation["issues"] as Array:
		if not (raw is Dictionary):
			continue
		var issue: Dictionary = raw
		if StringName(str(issue.get("target_id", &""))) == opening_id:
			out.append(issue.duplicate(true))
	return out


static func _blocking_issues(evaluation: Dictionary, opening_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for issue in _issues_for(evaluation, opening_id):
		if StringName(str(issue.get("severity", SEVERITY_ADVISORY))) == SEVERITY_BLOCKING:
			out.append(issue)
	return out


static func _descriptor_for(evaluation: Dictionary, opening_id: StringName) -> Dictionary:
	for raw in evaluation["descriptors"] as Array:
		if not (raw is Dictionary):
			continue
		if StringName(str((raw as Dictionary).get("opening_id", &""))) == opening_id:
			return (raw as Dictionary).duplicate(true)
	return {}


static func _has_blocking(issues: Array[Dictionary]) -> bool:
	for issue in issues:
		if StringName(str(issue.get("severity", SEVERITY_ADVISORY))) == SEVERITY_BLOCKING:
			return true
	return false


static func _has_blocking_descriptor(issues: Array[Dictionary]) -> bool:
	return _has_blocking(issues)


static func _issue(code: StringName, severity: StringName, reason: String, target_id: StringName) -> Dictionary:
	return {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_id": target_id,
	}


static func _refused(code: StringName, reason: String, rows: Array[Dictionary]) -> Dictionary:
	return {
		"ok": false,
		"rows": _copy_rows(rows),
		"row": {},
		"issues": [_issue(code, SEVERITY_BLOCKING, reason, &"")],
		"reason": reason,
		"reason_code": code,
	}
