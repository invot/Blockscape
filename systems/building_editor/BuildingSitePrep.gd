class_name BuildingSitePrep
extends RefCounted
## Site preparation for placement: sample the terrain on SitePrepCalculator's
## grading lattice (0.5 m, scaled only for an oversized site), let lane T's
## calculator decide the pad height and the cut/fill, and bill at TerrainConfig's
## single rate.
##
## This file is the only place the building lane reads terrain for costing, so the
## ghost, the options total and the command charge the same number. Slope is a
## separate, equally pure check. The target is narrowed to the heightmap's float32
## storage first, so the billed pad height is exactly the height apply_grading()
## stores.

const MAX_SLOPE_RATIO := 0.25 ## 25 % under the footprint, per skills/05 §6


## -> {ok, heights, cell_area, bounds, columns, rows, min_height, max_height,
##     target_y, relief, slope_ratio}. `terrain` may be null (flat site).
static func sample_site(terrain: Node, footprint: PackedVector2Array) -> Dictionary:
	var site := {
		"ok": false,
		"heights": PackedFloat32Array(),
		"cell_area": 0.0,
		"bounds": Rect2(),
		"columns": 0,
		"rows": 0,
		"min_height": 0.0,
		"max_height": 0.0,
		"target_y": 0.0,
		"relief": 0.0,
		"slope_ratio": 0.0,
	}
	if footprint.size() < 3:
		return site
	var bounds := SitePrepCalculator.bounds_of(footprint)
	if bounds.size.x <= 0.01 or bounds.size.y <= 0.01:
		return site

	var step := SitePrepCalculator.grading_step(bounds)
	var columns := SitePrepCalculator.lattice_columns(bounds, step)
	var rows := SitePrepCalculator.lattice_rows(bounds, step)
	var heights := PackedFloat32Array()
	heights.resize(columns * rows)

	var min_height := INF
	var max_height := -INF
	for row in rows:
		for column in columns:
			var point := bounds.position + Vector2(
				(float(column) + 0.5) * step,
				(float(row) + 0.5) * step
			)
			var height := 0.0
			if terrain != null and terrain.has_method("get_height_at"):
				height = float(terrain.get_height_at(point.x, point.y))
			heights[row * columns + column] = height
			min_height = minf(min_height, height)
			max_height = maxf(max_height, height)
	if min_height == INF:
		return site

	var cell_area := step * step
	# The heightmap stores float32; bill the height the pad can actually hold.
	var target := SitePrepCalculator.storage_height(
		SitePrepCalculator.mean_target_height(heights, footprint, cell_area)
	)
	var span := maxf(0.001, minf(bounds.size.x, bounds.size.y))
	site["ok"] = true
	site["heights"] = heights
	site["cell_area"] = cell_area
	site["bounds"] = bounds
	site["columns"] = columns
	site["rows"] = rows
	site["min_height"] = min_height
	site["max_height"] = max_height
	site["target_y"] = target
	site["relief"] = max_height - min_height
	site["slope_ratio"] = (max_height - min_height) / span
	return site


## Earthworks bill for grading `footprint` to the site's target height.
static func grading_fee_cents(site: Dictionary, footprint: PackedVector2Array) -> int:
	if not bool(site.get("ok", false)):
		return 0
	var heights: PackedFloat32Array = site.get("heights", PackedFloat32Array())
	var volume := SitePrepCalculator.grading_volume(
		heights,
		footprint,
		float(site.get("target_y", 0.0)),
		float(site.get("cell_area", 0.0))
	)
	return SitePrepCalculator.grading_fee_cents(volume)


## Demolition bill for buildings this placement replaces.
static func demolition_surcharge_cents(
	footprint: PackedVector2Array,
	replaced: Array[BuildingInstance]
) -> int:
	if replaced.is_empty():
		return 0
	var blockers: Array[Dictionary] = []
	for instance in replaced:
		blockers.append({"footprint": instance.get_footprint_world()})
	return SitePrepCalculator.demolition_surcharge_cents(footprint, blockers)


static func slope_ok(site: Dictionary) -> bool:
	return float(site.get("slope_ratio", 0.0)) <= MAX_SLOPE_RATIO


## The complete site bill for a proposal: grading on the live terrain, demolition
## of anything it replaces, and an optional caller-supplied road/site delta.
##
## The delta seam is duck-typed so BC5.2 can wire the road adapter without this
## lane importing it (CurbSitePlanAdapter implements it over CR-057):
##   is_stale() -> bool                      the plan no longer matches the road
##   get_quote() -> Dictionary               {items: [{id, label, cents}],
##                                            total_cents: int, revision: int}
##   apply() -> bool / revert() -> bool      executed only by the command
##   is_ready() -> bool                      optional: the plan was prepared ok
##   get_reason() -> String / get_code() -> StringName   optional refusal text
## get_quote() must be side-effect free; the quote path calls it on every preview.
## Result keys: grading_cents, demolition_cents, delta_cents, delta_items,
## site_cents, stale, revision, plan_ready, refusal, refusal_code.
static func site_costs(
	terrain: Node,
	footprint: PackedVector2Array,
	replaced: Array[BuildingInstance],
	site_plan: Object = null
) -> Dictionary:
	var site := sample_site(terrain, footprint)
	var grading := grading_fee_cents(site, footprint)
	var demolition := demolition_surcharge_cents(footprint, replaced)
	var delta_items: Array[Dictionary] = []
	var delta_cents := 0
	var stale := false
	var plan_revision := 0
	var plan_ready := true
	var refusal := ""
	var refusal_code: StringName = &""
	if site_plan != null and is_instance_valid(site_plan):
		if site_plan.has_method("is_stale") and bool(site_plan.call("is_stale")):
			stale = true
		if site_plan.has_method("is_ready") and not bool(site_plan.call("is_ready")):
			plan_ready = false
		if site_plan.has_method("get_reason"):
			refusal = str(site_plan.call("get_reason"))
		if site_plan.has_method("get_code"):
			refusal_code = StringName(str(site_plan.call("get_code")))
		if site_plan.has_method("get_quote"):
			var raw: Variant = site_plan.call("get_quote")
			if raw is Dictionary:
				var plan: Dictionary = raw
				plan_revision = int(plan.get("revision", 0))
				for row in plan.get("items", []) as Array:
					if not (row is Dictionary):
						continue
					var item: Dictionary = row
					var cents := int(item.get("cents", 0))
					if cents == 0:
						continue
					delta_items.append({
						"id": StringName(str(item.get("id", &"site_delta"))),
						"label": str(item.get("label", "Site work")),
						"cents": cents,
					})
				if not plan.has("total_cents"):
					for item in delta_items:
						delta_cents += int(item.get("cents", 0))
				else:
					delta_cents = int(plan.get("total_cents", 0))
	return {
		"grading_cents": grading,
		"demolition_cents": demolition,
		"delta_cents": delta_cents,
		"delta_items": delta_items,
		"site_cents": grading + demolition + delta_cents,
		"stale": stale,
		"revision": plan_revision,
		"plan_ready": plan_ready,
		"refusal": refusal,
		"refusal_code": refusal_code,
	}
