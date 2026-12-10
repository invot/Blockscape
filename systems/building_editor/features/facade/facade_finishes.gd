class_name FacadeFinishes
extends RefCounted
## BC3.2 — wall finishes and paint scopes for one story.
##
## A paint row is an anchored value record in the story's `finishes` bucket:
##   {paint_id, slot, finish_id, scope, anchor, face}
## Scope is the DESIGN.md set: `face` paints one face of one wall run,
## `perimeter` paints every outward face of the shell, `story` paints both faces
## of every run on the story. Precedence is face > perimeter > story; a later row
## wins a tie. Painting therefore changes exactly the faces the scope names and
## nothing else, which is the whole point of the scope control.
##
## A face scope is anchored like an opening, so a wall resize carries its paint.
## An anchor that no longer resolves is reported as a blocking paint issue and is
## never dropped.
##
## Named palette slots come from FacadeCatalog. A colorway remaps slot names; it
## never changes geometry. Areas are net of the openings that cut the face, and
## every price is an integer number of cents.

const BUCKET := &"finishes"

const SCOPE_FACE := &"face"
const SCOPE_PERIMETER := &"perimeter"
const SCOPE_STORY := &"story"
const SCOPES: Array[StringName] = [SCOPE_FACE, SCOPE_PERIMETER, SCOPE_STORY]

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"

const CODE_BAD_SLOT := &"paint_bad_slot"
const CODE_BAD_FINISH := &"paint_bad_finish"
const CODE_BAD_SCOPE := &"paint_bad_scope"
const CODE_FACE_MISSING := &"paint_face_missing"
const CODE_LIMIT := &"paint_limit"
const CODE_MISSING := &"paint_missing"

const MAX_PAINTS := 256
const SOURCE_BASE := &"base"
const SOURCE_STORY := &"story"
const SOURCE_PERIMETER := &"perimeter"
const SOURCE_FACE := &"face"
const FACE_OUTWARD := &"outward"
const FACE_INWARD := &"inward"


# --- rows --------------------------------------------------------------------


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
		var paint_id := StringName(str(row["paint_id"]))
		if seen.has(paint_id):
			continue
		seen[paint_id] = true
		out.append(row)
	return out


static func with_rows(story: Dictionary, rows: Array[Dictionary]) -> Dictionary:
	var copy := story.duplicate(true)
	var features: Dictionary = {}
	if copy.get("features") is Dictionary:
		features = (copy["features"] as Dictionary).duplicate(true)
	features[String(BUCKET)] = _plain_rows(rows)
	copy["features"] = features
	return copy


## Paint one slot over one scope. A face scope needs an anchor that resolves to a
## wall face; a perimeter or story scope needs no anchor.
static func paint(story: Dictionary, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	var rows := read(story)
	if rows.size() >= MAX_PAINTS:
		return _refused(CODE_LIMIT, "This story already has %d finish records." % MAX_PAINTS, rows)
	var slot := StringName(str(request.get("slot", FacadeCatalog.SLOT_WALL_FIELD)))
	if not FacadeCatalog.is_paint_slot(slot):
		return _refused(CODE_BAD_SLOT,
			"Paint one of the wall slots: %s." % _slot_text(), rows)
	var finish_id := StringName(str(request.get("finish_id", "")))
	if not FacadeCatalog.has_finish(finish_id):
		return _refused(CODE_BAD_FINISH, "That finish is not in the catalog.", rows)
	if not FacadeCatalog.has_finish_slot(finish_id, slot):
		return _refused(CODE_BAD_SLOT, "This finish has no %s slot." % str(slot), rows)
	var scope := StringName(str(request.get("scope", SCOPE_FACE)))
	if not SCOPES.has(scope):
		return _refused(CODE_BAD_SCOPE,
			"Paint scope is face, perimeter or story.", rows)
	var options: Dictionary = request.get("options", {})
	var runs := FacadeRuns.collect(story, extra_runs, options)
	var face := StringName(str(request.get("face", FACE_OUTWARD)))
	if not FacadeRuns.is_face(face):
		face = FACE_OUTWARD
	var anchor_row: Dictionary = {}
	if scope == SCOPE_FACE:
		var anchor_req: Variant = request.get("anchor", {})
		if not (anchor_req is Dictionary):
			return _refused(CODE_FACE_MISSING, "A face paint needs a wall face.", rows)
		var resolved := _resolve_face(runs, story, anchor_req)
		if not bool(resolved["ok"]):
			# A face paint either names a wall face or it does not; the paint
			# reason code stays stable whatever the anchor resolver said.
			return _refused(CODE_FACE_MISSING,
				str(resolved.get("reason", "That wall face is gone.")), rows)
		face = StringName(str((anchor_req as Dictionary).get("face", face)))
		if not FacadeRuns.is_face(face):
			face = FACE_OUTWARD
		anchor_row = _anchor_for(resolved, face)
	var row := {
		"paint_id": String(Ids.next(&"paint")),
		"slot": String(slot),
		"finish_id": String(finish_id),
		"scope": String(scope),
		"anchor": anchor_row,
		"face": String(face),
	}
	var out := _copy_rows(rows)
	out.append(row)
	return {
		"ok": true,
		"rows": out,
		"row": row,
		"issues": [],
		"reason": "",
		"reason_code": &"",
	}


static func remove(story: Dictionary, paint_id: StringName) -> Dictionary:
	var rows := read(story)
	for index in rows.size():
		if StringName(str(rows[index]["paint_id"])) != paint_id:
			continue
		var removed := rows[index]
		var out := _copy_rows(rows)
		out.remove_at(index)
		return {"ok": true, "rows": out, "removed": removed, "issues": [], "reason": "", "reason_code": &""}
	return _refused(CODE_MISSING, "That finish record is no longer on this story.", rows)


# --- resolution --------------------------------------------------------------


## Resolve every paint row to per-run, per-face, per-slot finish ids, then to
## areas and integer-cent totals. `openings` is the FacadeOpenings.evaluate()
## result when the caller already has it; otherwise it is computed here so the
## painted area is always net of the cuts.
static func resolve(
	story: Dictionary,
	extra_runs: Array = [],
	options: Dictionary = {},
	openings: Dictionary = {}
) -> Dictionary:
	var runs := FacadeRuns.collect(story, extra_runs, options)
	var base_finish := base_finish_id(options)
	var rows := read(story)
	var assignments: Dictionary = {}
	var sources: Dictionary = {}
	var issues: Array[Dictionary] = []
	for run in runs:
		var run_id := str(run["run_id"])
		var face_slots := {
			String(FACE_OUTWARD): _base_slots(base_finish),
			String(FACE_INWARD): _base_slots(base_finish),
		}
		assignments[run_id] = face_slots

	for row in rows:
		var paint_id := StringName(str(row["paint_id"]))
		var slot := StringName(str(row["slot"]))
		var finish_id := StringName(str(row["finish_id"]))
		var scope := StringName(str(row["scope"]))
		if not FacadeCatalog.is_paint_slot(slot):
			issues.append(_issue(CODE_BAD_SLOT, SEVERITY_BLOCKING,
				"Finish record %s paints an unknown slot." % paint_id, paint_id))
			continue
		if not FacadeCatalog.has_finish(finish_id):
			issues.append(_issue(CODE_BAD_FINISH, SEVERITY_BLOCKING,
				"Finish record %s names a finish that is not in the catalog." % paint_id, paint_id))
			continue
		if not SCOPES.has(scope):
			issues.append(_issue(CODE_BAD_SCOPE, SEVERITY_BLOCKING,
				"Finish record %s has an unknown scope." % paint_id, paint_id))
			continue
		var precedence := _precedence(scope)
		var targets: Array[Dictionary] = []
		if scope == SCOPE_FACE:
			var resolved := FacadeRuns.resolve_anchor(runs, story, row["anchor"])
			if not bool(resolved["ok"]):
				issues.append(_issue(CODE_FACE_MISSING, SEVERITY_BLOCKING,
					"Finish record %s lost its wall face: %s" % [paint_id, str(resolved.get("reason", ""))],
					paint_id))
				continue
			targets.append({
				"run_id": str((resolved["run"] as Dictionary)["run_id"]),
				"face": StringName(str(row["face"])),
			})
		elif scope == SCOPE_PERIMETER:
			for run in runs:
				if bool(run["courtyard"]):
					continue
				targets.append({"run_id": str(run["run_id"]), "face": FACE_OUTWARD})
		else:
			for run in runs:
				targets.append({"run_id": str(run["run_id"]), "face": FACE_OUTWARD})
				targets.append({"run_id": str(run["run_id"]), "face": FACE_INWARD})
		for target in targets:
			var run_id := str(target["run_id"])
			var face := StringName(str(target["face"]))
			if not assignments.has(run_id):
				continue
			var key := "%s|%s|%s" % [run_id, str(face), str(slot)]
			var current := int(sources.get(key, -1))
			if precedence < current:
				continue
			((assignments[run_id] as Dictionary)[String(face)] as Dictionary)[String(slot)] = String(finish_id)
			sources[key] = precedence

	if openings.is_empty():
		openings = FacadeOpenings.evaluate(story, extra_runs, options)
	var deductions: Dictionary = {}
	for raw in openings.get("descriptors", []) as Array:
		if not (raw is Dictionary):
			continue
		var descriptor: Dictionary = raw
		if StringName(str(descriptor.get("status", &""))) != FacadeOpenings.STATE_PLACED:
			continue
		# One opening is a through-cut: the hole takes area from both faces of the
		# wall, so the deduction is keyed by the run, not by the anchored face.
		var key := str(descriptor.get("run_id", ""))
		if key.is_empty():
			continue
		var quantities: Dictionary = descriptor.get("quantities", {})
		deductions[key] = float(deductions.get(key, 0.0)) + float(quantities.get("cut_area_m2", 0.0))

	var faces: Array[Dictionary] = []
	var quantities: Dictionary = {}
	for run in runs:
		var run_id := str(run["run_id"])
		var gross := float(run["length"]) * float(run["height"])
		var face_slots: Dictionary = assignments[run_id]
		for face_key in [FACE_OUTWARD, FACE_INWARD]:
			var slots: Dictionary = face_slots[String(face_key)]
			var cut := float(deductions.get(run_id, 0.0))
			for slot_key in slots.keys():
				var slot := StringName(str(slot_key))
				var finish_id := StringName(str(slots[slot_key]))
				var area := maxf(0.0, gross - cut)
				var band := FacadeCatalog.slot_band(slot)
				if band > 0.0:
					area = float(run["length"]) * minf(band, float(run["height"]))
				var source := _source_name(int(sources.get(
					"%s|%s|%s" % [run_id, str(face_key), str(slot_key)], -1)))
				faces.append({
					"run_id": StringName(run_id),
					"wall": StringName(str(run["source_id"])),
					"side": int(run["side"]),
					"face": StringName(str(face_key)),
					"slot": StringName(str(slot_key)),
					"finish_id": finish_id,
					"source": source,
					"gross_area_m2": gross,
					"area_m2": area,
				})
				# The shell price already covers the plain wall. This invoice is the
				# upgrade: only a slot a paint row set is billed, on its own area.
				if source == SOURCE_BASE:
					continue
				var quantity_key := "%s|%s" % [str(finish_id), str(slot)]
				quantities[quantity_key] = float(quantities.get(quantity_key, 0.0)) + area

	var quantity_rows: Array[Dictionary] = []
	for key in quantities.keys():
		var parts := str(key).split("|")
		if parts.size() < 2:
			continue
		var finish_row := FacadeCatalog.finish(StringName(parts[0]))
		var area := float(quantities[key])
		var unit := int(finish_row.get("unit_cents_per_m2", 0))
		quantity_rows.append({
			"finish_id": StringName(parts[0]),
			"slot": StringName(parts[1]),
			"area_m2": area,
			"base_material": StringName(str(finish_row.get("base_material", &"concrete"))),
			"unit_cents_per_m2": unit,
			"cost_cents": int(roundf(area * float(unit))),
		})
	quantity_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if str(a["finish_id"]) != str(b["finish_id"]):
			return str(a["finish_id"]) < str(b["finish_id"])
		return str(a["slot"]) < str(b["slot"]))

	var blocking := false
	for issue in issues:
		if StringName(str(issue["severity"])) == SEVERITY_BLOCKING:
			blocking = true
			break
	var cost_cents := 0
	for row in quantity_rows:
		cost_cents += int(row["cost_cents"])
	return {
		"rows": _copy_rows(rows),
		"runs": runs,
		"assignments": assignments,
		"faces": faces,
		"quantities": quantity_rows,
		"issues": issues,
		"blocking": blocking,
		"base_finish": base_finish,
		"palette": palette(story),
		"cost_cents": cost_cents,
	}


## The current colorway: the last valid finish named for each slot.
static func palette(story: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for row in read(story):
		var slot := StringName(str(row["slot"]))
		var finish_id := StringName(str(row["finish_id"]))
		if not FacadeCatalog.is_paint_slot(slot) or not FacadeCatalog.has_finish(finish_id):
			continue
		out[String(slot)] = String(finish_id)
	return out


## Hover preview: the faces the request would change, without storing it.
static func preview(story: Dictionary, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	var before := resolve(story, extra_runs)
	var painted := paint(story, request, extra_runs)
	if not bool(painted["ok"]):
		return {
			"ok": false,
			"changed": [],
			"rows": before["rows"],
			"reason": str(painted.get("reason", "")),
			"reason_code": StringName(str(painted.get("reason_code", &""))),
			"issues": painted.get("issues", []),
		}
	var after_story := with_rows(story, painted["rows"] as Array[Dictionary])
	var after := resolve(after_story, extra_runs)
	var changed: Array[Dictionary] = []
	var before_assignments: Dictionary = before["assignments"]
	var after_assignments: Dictionary = after["assignments"]
	for run_id in after_assignments.keys():
		for face_key in [String(FACE_OUTWARD), String(FACE_INWARD)]:
			var before_slots: Dictionary = (before_assignments.get(run_id, {}) as Dictionary).get(face_key, {})
			var after_slots: Dictionary = (after_assignments[run_id] as Dictionary).get(face_key, {})
			for slot_key in after_slots.keys():
				var before_id := str(before_slots.get(slot_key, ""))
				var after_id := str(after_slots[slot_key])
				if before_id == after_id:
					continue
				changed.append({
					"run_id": StringName(run_id),
					"face": StringName(face_key),
					"slot": StringName(str(slot_key)),
					"from": StringName(before_id),
					"to": StringName(after_id),
				})
	return {
		"ok": true,
		"changed": changed,
		"rows": painted["rows"],
		"reason": "",
		"reason_code": &"",
		"issues": [],
	}


static func base_finish_id(options: Dictionary) -> StringName:
	var explicit := StringName(str(options.get("finish", "")))
	if FacadeCatalog.has_finish(explicit):
		return explicit
	var facade_id := StringName(str(options.get("facade", &"brick")))
	return FacadeCatalog.finish_for_base(facade_id)


# --- internals ---------------------------------------------------------------


static func _base_slots(finish_id: StringName) -> Dictionary:
	var out: Dictionary = {}
	for slot in FacadeCatalog.PAINT_SLOTS:
		out[String(slot)] = String(finish_id)
	return out


static func _precedence(scope: StringName) -> int:
	match scope:
		SCOPE_FACE:
			return 2
		SCOPE_PERIMETER:
			return 1
		_:
			return 0


static func _source_name(precedence: int) -> StringName:
	match precedence:
		2:
			return SOURCE_FACE
		1:
			return SOURCE_PERIMETER
		0:
			return SOURCE_STORY
		_:
			return SOURCE_BASE


static func _resolve_face(runs: Array[Dictionary], story: Dictionary, anchor_req: Dictionary) -> Dictionary:
	if anchor_req.has("source") and not String(anchor_req.get("source", "")).is_empty():
		return FacadeRuns.resolve_anchor(runs, story, anchor_req)
	var run_id := StringName(str(anchor_req.get("run_id", "")))
	if String(run_id).is_empty():
		return FacadeRuns.resolve_anchor(runs, story, anchor_req)
	for run in runs:
		if StringName(str(run["run_id"])) != run_id:
			continue
		var offset := float(anchor_req.get("offset_m", float(run["length"]) * 0.5))
		var face := StringName(str(anchor_req.get("face", FACE_OUTWARD)))
		return FacadeRuns.resolve_anchor(runs, story, FacadeRuns.anchor_from_run(run, offset, face))
	return {"ok": false, "reason": "That wall face is no longer on this story.",
		"reason_code": FacadeRuns.CODE_ANCHOR_MISSING}


static func _anchor_for(resolved: Dictionary, face: StringName) -> Dictionary:
	var run: Dictionary = resolved["run"]
	var source := StringName(str(run["source_id"]))
	var side := int(run["side"])
	var local := float(resolved["local_t"])
	var range := FacadeRuns.source_range(run, source, side)
	var t := local if range.x < 0.0 else range.x + local * (range.y - range.x)
	return FacadeRuns.anchor(source, StringName(str(run["source_kind"])), side, t, face, run,
		local * float(run["length"]))


static func _sanitize_row(raw: Dictionary) -> Dictionary:
	var paint_id := StringName(str(raw.get("paint_id", raw.get("id", ""))))
	if String(paint_id).is_empty():
		return {}
	var anchor_value: Variant = raw.get("anchor", {})
	var anchor_row: Dictionary = (anchor_value as Dictionary).duplicate(true) if anchor_value is Dictionary else {}
	var face := StringName(str(raw.get("face", FACE_OUTWARD)))
	if not FacadeRuns.is_face(face):
		face = FACE_OUTWARD
	return {
		"paint_id": String(paint_id),
		"slot": str(raw.get("slot", FacadeCatalog.SLOT_WALL_FIELD)),
		"finish_id": str(raw.get("finish_id", "")),
		"scope": str(raw.get("scope", SCOPE_STORY)),
		"anchor": anchor_row,
		"face": String(face),
	}


static func _slot_text() -> String:
	var parts := PackedStringArray()
	for slot in FacadeCatalog.PAINT_SLOTS:
		parts.append(String(slot))
	return ", ".join(parts)


static func _plain_rows(rows: Array[Dictionary]) -> Array:
	var out: Array = []
	for row in rows:
		out.append(row.duplicate(true))
	return out


static func _copy_rows(rows: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in rows:
		out.append(row.duplicate(true))
	return out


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
