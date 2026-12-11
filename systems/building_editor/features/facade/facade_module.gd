class_name FacadeModule
extends RefCounted
## BC3.2 — the one entry point for the Openings and Finishes catalog tabs.
##
## BC4.1 (Studio wiring), BC4.2 (assembly) and BC4.5 (catalog UI) call this
## module and nothing below it. It composes the three parts of the feature:
##
##   FacadeCatalog  — ids, labels, limits, named slots, representative PBR
##   FacadeRuns     — wall-face runs and the stable anchor resolver
##   FacadeOpenings — placements, validation, cut/trim/glass descriptors
##   FacadeFinishes — face/perimeter/story paint scope and net areas
##
## Nothing here owns input, saves or the treasury. Every edit returns a new row
## list; the session stores it under its own undo entry. Money is integer cents
## and `facade_cents` is a component subtotal, never a whole-building quote.
##
## Feature functions take draft/context values and return normalized data,
## derived preview geometry and issues (docs/building-creator/DESIGN.md).

const VERSION := 1

const TAB_OPENINGS := &"openings"
const TAB_FINISHES := &"finishes"
const TAB_IDS: Array[StringName] = [TAB_OPENINGS, TAB_FINISHES]
## The paint pick that keeps every finish in its own colours.
const PAINT_NATURAL := PaintPalette.NATURAL


# --- catalog -----------------------------------------------------------------


static func catalog() -> Dictionary:
	return FacadeCatalog.catalog()


static func tool_rows(tab_id: StringName) -> Array[Dictionary]:
	return FacadeCatalog.tool_rows(tab_id)


static func kind_descriptors() -> Array[Dictionary]:
	return FacadeCatalog.kinds()


static func finish_descriptors() -> Array[Dictionary]:
	return FacadeCatalog.finishes()


static func has_tab(tab_id: StringName) -> bool:
	return TAB_IDS.has(tab_id)


## The named paint colours the Finishes tab offers (PaintPalette.snapshot()).
static func paint_palette() -> Dictionary:
	return PaintPalette.snapshot()


static func has_paint_color(color_id: StringName) -> bool:
	return PaintPalette.has_color(color_id)


static func paint_selection(color_id: StringName) -> Dictionary:
	return PaintPalette.selection(color_id)


# --- evaluation --------------------------------------------------------------


## Validate and describe the whole facade of one story. `story` is a story row as
## ExteriorDraft publishes it (story_id, height, blocks, components, features).
## `extra_runs` carries curves supplied by BC3.5 or a fixture:
##   [{source_id, a, b, bulge, height, thickness}]
## `options` accepts {"facade": String, "finish": String, "base_y": float,
## "thickness": float}. The argument order matches the other facade entry
## points: story, extra runs, options.
static func evaluate(story: Dictionary, extra_runs: Array = [], options: Dictionary = {}) -> Dictionary:
	var openings := FacadeOpenings.evaluate(story, extra_runs, options)
	var finishes := FacadeFinishes.resolve(story, extra_runs, options, openings)
	var issues: Array[Dictionary] = []
	for raw in openings["issues"] as Array:
		if raw is Dictionary:
			var issue: Dictionary = (raw as Dictionary).duplicate(true)
			issue["tab"] = String(TAB_OPENINGS)
			issues.append(issue)
	for raw in finishes["issues"] as Array:
		if raw is Dictionary:
			var issue: Dictionary = (raw as Dictionary).duplicate(true)
			issue["tab"] = String(TAB_FINISHES)
			issues.append(issue)
	var blocking := bool(openings["blocking"]) or bool(finishes["blocking"])
	var facade_cents := int((openings["quantities"] as Dictionary).get("cost_cents", 0))
	facade_cents += int(finishes.get("cost_cents", 0))
	return {
		"version": VERSION,
		"story_id": StringName(str(story.get("story_id", &""))),
		"tab_ids": TAB_IDS.duplicate(),
		"runs": openings["runs"],
		"openings": openings,
		"finishes": finishes,
		"issues": issues,
		"blocking": blocking,
		"facade_cents": facade_cents,
		"quantities": {
			"openings": openings["quantities"],
			"finishes": finishes["quantities"],
		},
	}


## A short HUD summary: counts, net areas and the integer-cent subtotal.
static func summarize(result: Dictionary) -> Dictionary:
	var openings: Dictionary = result.get("openings", {})
	var finishes: Dictionary = result.get("finishes", {})
	var quantities: Dictionary = openings.get("quantities", {})
	var descriptors: Array = openings.get("descriptors", [])
	var detached := 0
	for raw in descriptors:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("status", &""))) == FacadeOpenings.STATE_DETACHED:
			detached += 1
	var painted_area := 0.0
	for raw in finishes.get("quantities", []) as Array:
		if raw is Dictionary:
			painted_area += float((raw as Dictionary).get("area_m2", 0.0))
	return {
		"openings": int(quantities.get("count", 0)),
		"detached": detached,
		"paint_records": (finishes.get("rows", []) as Array).size(),
		"cut_area_m2": float(quantities.get("cut_area_m2", 0.0)),
		"glass_area_m2": float(quantities.get("glass_area_m2", 0.0)),
		"painted_area_m2": painted_area,
		"facade_cents": int(result.get("facade_cents", 0)),
	}


## Context-panel rows for one opening descriptor. Strings only: the panel never
## does domain maths, and the HUD receives display values (skills/01 §7).
static func describe_rows(descriptor: Dictionary) -> Array[Dictionary]:
	if descriptor.is_empty():
		return []
	var rows: Array[Dictionary] = []
	var label := str(descriptor.get("label", ""))
	if label.is_empty():
		label = "Opening"
	rows.append({"label": "Type", "value": label, "tone": 0})
	var cut: Dictionary = descriptor.get("cut", {})
	if cut.is_empty():
		rows.append({"label": "Size", "value": "Not placed", "tone": 2})
	else:
		rows.append({
			"label": "Size",
			"value": "%.2f × %.2f m" % [float(cut.get("width", 0.0)), float(cut.get("height", 0.0))],
			"tone": 0,
		})
		if float(cut.get("sill", 0.0)) > 0.0:
			rows.append({"label": "Sill", "value": "%.2f m" % float(cut.get("sill", 0.0)), "tone": 0})
	var placed := StringName(str(descriptor.get("status", &""))) == FacadeOpenings.STATE_PLACED
	var reason := str(descriptor.get("reason", "")).strip_edges()
	var tone := 1
	if not placed:
		tone = 3
	elif not bool(descriptor.get("valid", false)):
		tone = 3
	elif not reason.is_empty():
		tone = 2
	var fit_text := "Placed"
	if not placed:
		fit_text = "Detached"
	elif not bool(descriptor.get("valid", false)):
		fit_text = "Blocked"
	elif not reason.is_empty():
		fit_text = reason
	rows.append({"label": "Fit", "value": fit_text, "tone": tone})
	var quantities: Dictionary = descriptor.get("quantities", {})
	var cents := int(quantities.get("cost_cents", 0))
	if cents > 0:
		rows.append({"label": "Price", "value": money_text(cents), "tone": 0})
	return rows


## "$2,100.00" for integer cents. Display divides once, here; no caller does
## float money (skills/01 §8).
static func money_text(cents: int) -> String:
	var negative := cents < 0
	var value := absi(cents)
	var dollars := value / 100
	var remainder := value % 100
	var grouped := ""
	var digits := str(dollars)
	while digits.length() > 3:
		grouped = "," + digits.substr(digits.length() - 3) + grouped
		digits = digits.substr(0, digits.length() - 3)
	grouped = digits + grouped
	return "%s$%s.%02d" % ["-" if negative else "", grouped, remainder]


# --- previews ----------------------------------------------------------------


static func preview_opening(story: Dictionary, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	return FacadeOpenings.preview(story, request, extra_runs)


static func preview_paint(story: Dictionary, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	return FacadeFinishes.preview(story, request, extra_runs)


# --- edit passthroughs -------------------------------------------------------


## Each of these returns {ok, rows, ...}. The caller stores `rows` in the story's
## feature bucket through its own intent, so one edit is one undo entry.
static func add_opening(story: Dictionary, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	return FacadeOpenings.add(story, request, extra_runs)


static func move_opening(
	story: Dictionary,
	opening_id: StringName,
	request: Dictionary,
	extra_runs: Array = []
) -> Dictionary:
	return FacadeOpenings.move(story, opening_id, request, extra_runs)


static func repeat_opening(
	story: Dictionary,
	opening_id: StringName,
	request: Dictionary,
	extra_runs: Array = []
) -> Dictionary:
	return FacadeOpenings.repeat_openings(story, opening_id, request, extra_runs)


static func remove_opening(story: Dictionary, opening_id: StringName) -> Dictionary:
	return FacadeOpenings.remove(story, opening_id)


static func reattach_openings(story: Dictionary, extra_runs: Array = []) -> Dictionary:
	return FacadeOpenings.reattach(story, extra_runs)


static func paint(story: Dictionary, request: Dictionary, extra_runs: Array = []) -> Dictionary:
	return FacadeFinishes.paint(story, request, extra_runs)


static func remove_paint(story: Dictionary, paint_id: StringName) -> Dictionary:
	return FacadeFinishes.remove(story, paint_id)


static func with_openings(story: Dictionary, rows: Array[Dictionary]) -> Dictionary:
	return FacadeOpenings.with_rows(story, rows)


static func with_finishes(story: Dictionary, rows: Array[Dictionary]) -> Dictionary:
	return FacadeFinishes.with_rows(story, rows)
