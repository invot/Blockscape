class_name DistrictBuildingGrowthPolicy
extends RefCounted
## Deterministic, schedule-independent growth policy for the Allowed Building Pool
## (BC5.3, lane Z). BC6.2 calls plan() from its own bounded cadence; this class reads
## no clock, owns no node and emits nothing.
##
## One call to plan():
##   1. resolves every enabled pool entry to candidate designs (supplied candidate
##      rows or the BC4.3 library facade),
##   2. skips protected and occupied parcels,
##   3. places each candidate inside the setback-inset of the lot, trying rotations,
##   4. judges the placed shell and its site work through
##      BuildingLotPolicy.evaluate_for_growth() - strict, no acknowledgements,
##   5. ranks the survivors with a seeded stable order plus a variation penalty for
##      designs already chosen on the three nearest lots,
##   6. returns one readable step per lot.
##
## Determinism: the same seed, pool, lots and used designs produce the same steps in
## the same order, on every run and every process. No Dictionary iteration order is
## read; every list used as a decision input is sorted or ordered by insertion.
##
## No mutation: plan() reads parcels and returns geometry. It never assigns a
## building, changes a lock, spends cents or touches the treasury.
##
## Candidate sources (context keys):
##   "candidates"  Array[Dictionary] - supplied geometry rows (tests, previews).
##                 A row: {key, template_id, variant_id, colorway_id, family,
##                 use_tag, height_m, footprint, hardscape, site_polygons,
##                 selected_variant_id, side_access, turning_depth_m,
##                 apron_width_m, blueprint, shell_cents}.
##                 "footprint" is a local plan polygon; it is re-centred on its
##                 centroid here. "hardscape" is one local site polygon in the
##                 same space; it moves with the footprint. "site_polygons" is
##                 the multi-piece form (a driveway plus a yard, for example).
##                 "selected_variant_id" is the template's chosen variant, needed
##                 to honour a colourway pin on this path.
##
## Rendered body. When a row carries a blueprint, the plan outline is the body
## the bake draws: every floor slab, every massing platform and the resolved
## selected variant's attachments, hulled and grown by BODY_MARGIN_M. Floor 0
## alone is not enough (a plaza or an upper wing can sit outside it), so a lot
## that fits only floor 0 is refused for a design whose body is larger.
## The blueprint's own site work is added to the site polygons and must stay
## inside the lot, like any other hardscape.
##   "library"     Array[Dictionary] from BlueprintLibrary.list_templates(), or an
##                 Object with list_templates(). Optional when a candidate array
##                 is supplied.
##   "resolver"    Object with resolve_template(template_id, variant_id,
##                 colorway_id) -> Dictionary (BlueprintLibrary is the approved
##                 facade). A missing resolver with no supplied candidates is a
##                 readable idle plan, never an error.
##
## Other context keys (all optional):
##   seed          int, defaults to pool.get_seed()
##   rules         Dictionary over default_growth_rules()
##   roads         CR-010 edge rows; omit to skip the access checks
##   neighbors     BuildingLotPolicy neighbour rows; self is always ignored
##   candidate_options  {template_id: {side_access, turning_depth_m,
##                      apron_width_m, hardscape, family}} for library candidates
##   rotations_deg  Array[float], default [0, 90, 180, 270]
##   used_designs   {parcel_id: key} or {parcel_id: {key, family}} from earlier
##                  runs; merged with this run's choices as it goes
##   stale_parcel_ids  parcel ids whose revision changed since the caller snapshot
##   limit          int > 0 caps the number of chosen placements

const TURNING_DEPTH_M := 7.5
const DEFAULT_APRON_WIDTH_M := 3.0
const DEFAULT_SETBACK_M := 3.0
const MAX_NEARBY_LOTS := 3
const EXACT_DESIGN_PENALTY := 3
const FAMILY_PENALTY := 1
const DESIGN_KEY_SEPARATOR := ":"
const MIN_FOOTPRINT_AREA_M2 := 1.0
const CONTAINMENT_TOLERANCE_M2 := 0.1
const BOUNDS_TOLERANCE_M := 0.05
const EPSILON := 0.000001
const RAY_LENGTH_M := 1000.0
const MAX_ENTRY_COMBINATIONS := 24
## The plan outline is grown by this much past the authored body pieces. It covers
## the wall face (half the shell thickness), trim and parapet caps, so a strict fit
## never relies on the wall centreline.
const BODY_MARGIN_M := 0.35

const STATUS_PLANNED := &"planned"
const STATUS_IDLE := &"idle"
const STATUS_REFUSED := &"refused"

const IDLE_NONE := &""
const IDLE_EMPTY_POOL := &"empty_pool"
const IDLE_PROVIDER_MISSING := &"provider_missing"
const IDLE_ALL_IDS_STALE := &"all_ids_stale"
const IDLE_NO_CANDIDATES := &"no_candidates"
const IDLE_NO_LOTS := &"no_lots"
const IDLE_NO_VACANT_LOTS := &"no_vacant_lots"

const FALLBACK_NONE := &"none"
const FALLBACK_REPEAT := &"repeat_designs"
const FALLBACK_IDLE := &"idle"
const FALLBACK_REFUSED := &"stable_refusal"

const REASON_CHOSEN := &"chosen"
const REASON_PROTECTED := &"protected"
const REASON_OCCUPIED := &"occupied"
const REASON_STALE_TARGET := &"stale_target"
const REASON_NO_CANDIDATE := &"no_candidate"
const REASON_NO_FIT := &"no_fit"
const REASON_SETBACK := &"setback"
const REASON_TURNING_CLEARANCE := &"turning_clearance"
const REASON_HARDSCAPE_FIT := &"hardscape_fit"

const STALE_TEMPLATE := &"template_missing"
const STALE_VARIANT := &"variant_missing"
const STALE_COLORWAY := &"colorway_missing"

const CODE_TURNING_CLEARANCE := &"turning_clearance"
const CODE_HARDSCAPE_FIT := &"hardscape_fit"
const CODE_NO_FIT := &"no_fit"

const CONTEXT_CANDIDATES := "candidates"
const CONTEXT_LIBRARY := "library"
const CONTEXT_RESOLVER := "resolver"
const CONTEXT_SEED := "seed"
const CONTEXT_RULES := "rules"
const CONTEXT_ROADS := "roads"
const CONTEXT_NEIGHBORS := "neighbors"
const CONTEXT_OPTIONS := "candidate_options"
const CONTEXT_ROTATIONS := "rotations_deg"
const CONTEXT_USED := "used_designs"
const CONTEXT_STALE_PARCELS := "stale_parcel_ids"
const CONTEXT_LIMIT := "limit"
const CONTEXT_ALL_PARCELS := "all_parcels"
## Zone ids whose empty lots are left for the player.
const CONTEXT_OFF_ZONES := "auto_fill_off_zones"


## The draft specification's side-facing garage turning apron. One definition, so
## a UI hint, a test and BC6.2 quote the same number.
static func required_turning_depth_m() -> float:
	return TURNING_DEPTH_M


## Strict growth rules: the zone policy's defaults plus a 3 m street setback. A
## caller's `rules` dictionary merges over this.
static func default_growth_rules() -> Dictionary:
	var rules := BuildingLotPolicy.default_rules()
	rules[BuildingLotPolicy.RULE_SETBACK_M] = DEFAULT_SETBACK_M
	return rules


## Stable design identity. Every comparison and every save key uses this string.
static func design_key(
	template_id: StringName,
	variant_id: StringName,
	colorway_id: StringName
) -> String:
	return "%s:%s:%s" % [String(template_id), String(variant_id), String(colorway_id)]


## The variation family of a design key: everything before the first separator, i.e.
## the template id. A colourway change stays in the same family.
static func design_family(key: String) -> String:
	var separator := key.find(DESIGN_KEY_SEPARATOR)
	if separator <= 0:
		return key
	return key.substr(0, separator)


# --- candidate data ---------------------------------------------------------

## Canonical candidate row, or {} when it has no usable geometry. Accepts supplied
## rows and the rows this class builds from a resolved library design. A row with a
## blueprint and no footprint derives the footprint from floor 0.
static func normalize_candidate(raw: Dictionary) -> Dictionary:
	var template_id := StringName(str(raw.get("template_id", "")).strip_edges())
	if String(template_id).is_empty():
		return {}
	var variant_id := StringName(str(raw.get("variant_id", "")).strip_edges())
	var colorway_id := StringName(str(raw.get("colorway_id", "")).strip_edges())

	var blueprint: BuildingBlueprint = null
	var blueprint_value: Variant = raw.get("blueprint", null)
	if blueprint_value is BuildingBlueprint:
		blueprint = blueprint_value as BuildingBlueprint

	var supplied_footprint := PackedVector2Array()
	var footprint_value: Variant = raw.get("footprint", PackedVector2Array())
	if footprint_value is PackedVector2Array:
		supplied_footprint = footprint_value
	# The rendered body, not floor 0. A supplied outline stays part of the union
	# so a caller's own geometry is never made smaller.
	var body_parts: Array[PackedVector2Array] = []
	if blueprint != null:
		body_parts = body_polygons(blueprint)
		if supplied_footprint.size() >= 3 and Geom2D.is_simple(supplied_footprint):
			body_parts.append(supplied_footprint)
	var footprint := PackedVector2Array()
	if not body_parts.is_empty():
		footprint = _envelope_hull(body_parts)
	elif supplied_footprint.size() >= 3:
		footprint = supplied_footprint
	if footprint.size() < 3 and blueprint != null:
		footprint = blueprint.compute_footprint_polygon()
	if footprint.size() < 3 or not Geom2D.is_simple(footprint):
		return {}
	if _area(footprint) < MIN_FOOTPRINT_AREA_M2:
		return {}
	footprint = Geom2D.to_ccw(footprint)

	# Local space is the footprint centroid at the origin. Everything else (hardscape,
	# apron, rotation, anchor) shares that space, so one shift keeps them together.
	var centroid := ZoneGeom.centroid(footprint)
	var local_footprint := PackedVector2Array()
	for point in footprint:
		local_footprint.append(point - centroid)

	# Site work: the caller's hardscape, any multi-piece rows, and the blueprint's
	# own site plan (driveway, yard). Every piece moves with the body and must stay
	# inside the lot, while the body itself must stay inside the setback.
	var site_polygons: Array[PackedVector2Array] = []
	var hardscape_value: Variant = raw.get("hardscape", PackedVector2Array())
	if hardscape_value is PackedVector2Array and (hardscape_value as PackedVector2Array).size() >= 3:
		_append_site_polygon(site_polygons, hardscape_value as PackedVector2Array, centroid)
	var site_rows: Variant = raw.get("site_polygons", [])
	if site_rows is Array:
		for raw_site in site_rows as Array:
			if raw_site is PackedVector2Array:
				_append_site_polygon(site_polygons, raw_site as PackedVector2Array, centroid)
	if blueprint != null:
		for site_polygon in site_polygons_from_blueprint(blueprint):
			_append_site_polygon(site_polygons, site_polygon, centroid)
	var hardscape := _combined_area(site_polygons)

	var use_tag := StringName(str(raw.get("use_tag", "")))
	if use_tag == &"" and blueprint != null:
		use_tag = blueprint.use_tag
	var height := float(raw.get("height_m", 0.0))
	if height <= 0.0 and blueprint != null:
		height = blueprint.total_height()
	var key := str(raw.get("key", ""))
	if key.is_empty():
		key = design_key(template_id, variant_id, colorway_id)
	var family := StringName(str(raw.get("family", "")))
	if String(family).is_empty():
		family = StringName(design_family(key))

	var side_access := bool(raw.get("side_access", false))
	var turning := float(raw.get("turning_depth_m", TURNING_DEPTH_M if side_access else 0.0))
	if side_access:
		# The 7.5 m apron is the rule, not a suggestion: candidate or option data can
		# never lower it, so a strict filter cannot be overridden through its input.
		turning = maxf(turning, TURNING_DEPTH_M)
	var apron_width := float(raw.get("apron_width_m", DEFAULT_APRON_WIDTH_M))

	return {
		"key": key,
		"template_id": template_id,
		"variant_id": variant_id,
		"colorway_id": colorway_id,
		"family": family,
		"use_tag": use_tag,
		"height_m": height,
		"footprint": local_footprint,
		"hardscape": hardscape,
		"site_polygons": site_polygons,
		"selected_variant_id": _selected_variant_id(raw, blueprint),
		"side_access": side_access,
		"turning_depth_m": turning,
		"apron_width_m": apron_width,
		"shell_cents": int(raw.get("shell_cents", 0)),
		"blueprint": blueprint,
		"source": StringName(str(raw.get("source", &"supplied"))),
	}


## The allowed subset of `candidates`, in input order, one row per design key.
## `selected_variants` maps a template or blueprint id to the template's selected
## variant; a row's own `selected_variant_id` wins over it. A colourway pin is
## variant-scoped on this path too, so two variants that share a colourway cannot
## both pass the pin.
static func allowed_candidates(
	pool: DistrictBuildingPool,
	candidates: Array[Dictionary],
	selected_variants: Dictionary = {}
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if pool == null or pool.is_empty():
		return out
	for candidate in candidates:
		var key := str(candidate.get("key", ""))
		if key.is_empty() or _has_design_key(out, key):
			continue
		var selected := _selected_variant_for(candidate, selected_variants)
		if DistrictBuildingPool.all_allows_design(
			pool,
			StringName(str(candidate.get("template_id", ""))),
			StringName(str(candidate.get("variant_id", ""))),
			StringName(str(candidate.get("colorway_id", ""))),
			selected
		):
			out.append(candidate)
	return out


## The rendered body pieces of one blueprint, in plan space: every floor slab,
## every massing platform slab and the resolved selected variant's attachment
## anchors. Empty for a null blueprint. Public so BC6.1/BC6.2 can quote the same
## outline the plan uses.
static func body_polygons(blueprint: BuildingBlueprint) -> Array[PackedVector2Array]:
	var pieces: Array[PackedVector2Array] = []
	if blueprint == null:
		return pieces
	var slabs: Array[PackedVector2Array] = []
	for index in blueprint.floors.size():
		var slab := blueprint.get_floor_slab(index)
		if slab.size() >= 3 and Geom2D.is_simple(slab) and _area(slab) > MIN_FOOTPRINT_AREA_M2:
			var ccw := Geom2D.to_ccw(slab)
			slabs.append(ccw)
			pieces.append(ccw)
	var features := _features_of(blueprint)
	var massing_value: Variant = features.get("massing", null)
	if massing_value is Dictionary:
		var evaluated := MassingPlan.evaluate(massing_value as Dictionary)
		var platform_rows: Variant = evaluated.get("platforms", [])
		if platform_rows is Array:
			for raw_platform in platform_rows as Array:
				if not (raw_platform is Dictionary):
					continue
				var part_rows: Variant = (raw_platform as Dictionary).get("parts", [])
				if not (part_rows is Array):
					continue
				for raw_part in part_rows as Array:
					if not (raw_part is Dictionary):
						continue
					var part: Dictionary = raw_part
					if StringName(str(part.get("kind", ""))) != &"slab":
						continue
					var polygon_value: Variant = part.get("polygon", null)
					if not (polygon_value is PackedVector2Array):
						continue
					var polygon: PackedVector2Array = polygon_value
					if polygon.size() >= 3 and Geom2D.is_simple(polygon) and _area(polygon) > MIN_FOOTPRINT_AREA_M2:
						pieces.append(Geom2D.to_ccw(polygon))
	# Details and variant attachments (porches with stairs, awnings, balconies)
	# are rendered in the body groups and can reach well past the slab.
	for attachment in _selected_attachments(blueprint):
		var box := _detail_box(attachment, slabs)
		if box.size() >= 3:
			pieces.append(box)
	for detail in _detail_rows(blueprint):
		var box := _detail_box(detail, slabs)
		if box.size() >= 3:
			pieces.append(box)
	return pieces


## The one plan outline growth places: the convex hull of the body pieces, grown by
## BODY_MARGIN_M. A hull is conservative (an L-shaped body fits as its bounding
## body), so a strict fit can only refuse, never accept a body outside the lot.
static func body_envelope(blueprint: BuildingBlueprint) -> PackedVector2Array:
	return _envelope_hull(body_polygons(blueprint))


## The blueprint's own site work in plan space: one loop per merged pad from
## SitePlan.preview(). Empty when the blueprint has no site items.
static func site_polygons_from_blueprint(blueprint: BuildingBlueprint) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if blueprint == null:
		return out
	var features := _features_of(blueprint)
	var site_value: Variant = features.get("site", null)
	if site_value == null:
		return out
	if site_value is Array and (site_value as Array).is_empty():
		return out
	var plan := _site_plan_value(site_value)
	if plan.is_empty():
		return out
	var preview := SitePlan.preview(plan, {"shell": blueprint.compute_footprint_polygon()})
	var loops: Variant = preview.get("footprint", [])
	if not (loops is Array):
		return out
	for raw_loop in loops as Array:
		if not (raw_loop is PackedVector2Array):
			continue
		var polygon: PackedVector2Array = raw_loop
		if polygon.size() >= 3 and Geom2D.is_simple(polygon) and _area(polygon) > MIN_FOOTPRINT_AREA_M2:
			out.append(Geom2D.to_ccw(polygon))
	return out


## Enabled pins that no candidate satisfies. One row per stale entry:
## {entry_id, template_id, variant_id, colorway_id, reason_code}. A disabled entry
## is not stale: it is deliberately off. A colourway pin is judged against each
## row's selected variant, the same rule allowed_candidates() uses.
static func stale_entries(pool: DistrictBuildingPool, candidates: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if pool == null:
		return out
	for entry in pool.get_entries():
		if not bool(entry.get(DistrictBuildingPool.KEY_ENABLED, true)):
			continue
		var allowed := false
		for candidate in candidates:
			if DistrictBuildingPool.entry_allows_design(
				entry,
				StringName(str(candidate.get("template_id", ""))),
				StringName(str(candidate.get("variant_id", ""))),
				StringName(str(candidate.get("colorway_id", ""))),
				StringName(str(candidate.get("selected_variant_id", "")))
			):
				allowed = true
				break
		if allowed:
			continue
		out.append({
			"entry_id": str(entry.get(DistrictBuildingPool.KEY_ID, "")),
			"template_id": str(entry.get(DistrictBuildingPool.KEY_TEMPLATE, "")),
			"variant_id": str(entry.get(DistrictBuildingPool.KEY_VARIANT, "")),
			"colorway_id": str(entry.get(DistrictBuildingPool.KEY_COLORWAY, "")),
			"reason_code": String(_stale_reason(entry, candidates)),
		})
	return out


# --- ranking ----------------------------------------------------------------

## Ranked candidate rows for one lot. First row is the best eligible design; rows
## that failed stay in the list with `eligible: false` for a readable refusal.
## Each row: {key, candidate, eligible, penalty, order, placement, strict, reason}.
static func rank(
	pool: DistrictBuildingPool,
	parcel: ZoneParcel,
	candidates: Array[Dictionary],
	context: Dictionary = {}
) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if parcel == null:
		return rows
	var seed := _seed_from(pool, context)
	var rules := _rules_from(context)
	var used := _used_designs(context)
	var all_parcels := _parcels_from(context)
	var nearby := _nearby_designs(parcel, all_parcels, used)
	var policy: Dictionary = context.get("community_policies", {}).get(parcel.community_id, {})
	for candidate in candidates:
		if not policy.is_empty():
			if not BuildingLotPolicy.zone_allows_use(parcel.zone, candidate.get("use_tag", &"")):
				continue
			var source_id := str(candidate.get("template_id", ""))
			if source_id.begins_with("stock_") and candidate.get("use_tag") == &"commercial":
				if source_id.contains("office") != (policy.get("use") == &"office"):
					continue
		var placement := _place(candidate, parcel, rules, context)
		var strict: Dictionary
		if bool(placement.get("ok", false)):
			strict = _strict_result(parcel, candidate, placement, context, rules, [])
		else:
			var refusal := StringName(str(placement.get("reason", REASON_NO_FIT)))
			strict = _result_from_issues(parcel, [_growth_issue(refusal, parcel)], refusal)
		rows.append({
			"key": str(candidate.get("key", "")),
			"candidate": candidate,
			"eligible": bool(strict.get("eligible", false)),
			"penalty": _variation_penalty(candidate, nearby),
			"order": _stable_order(seed, parcel.id, str(candidate.get("key", ""))),
			"placement": placement,
			"strict": strict,
			"reason": StringName(str(strict.get("reason", ""))),
		})
	rows.sort_custom(_row_before)
	return rows


# --- plan -------------------------------------------------------------------

## The schedule-independent growth plan. Pure: no clock, no node, no mutation.
## Returns:
##   ok, status, seed, pool_size, resolved, chosen, vacant,
##   idle_reason, fallback, stale_entries, steps
## A step is {parcel_id, parcel_revision, reason, ranked, design_key, template_id,
## variant_id, colorway_id, rotation_deg, anchor, height_m, use_tag,
## footprint_area_m2 (the body envelope area, not floor 0), shell_polygons,
## site_polygon, site_polygons, apron_polygon, blueprint, strict}.
static func plan(
	pool: DistrictBuildingPool,
	parcels: Array[ZoneParcel],
	context: Dictionary = {}
) -> Dictionary:
	var seed := _seed_from(pool, context)
	var result := {
		"ok": false,
		"status": STATUS_IDLE,
		"seed": seed,
		"pool_size": 0 if pool == null else pool.get_count(),
		"resolved": 0,
		"chosen": 0,
		"vacant": 0,
		"idle_reason": IDLE_NONE,
		"fallback": FALLBACK_NONE,
		"stale_entries": [],
		"steps": [],
	}
	if pool == null or pool.is_empty():
		result["idle_reason"] = IDLE_EMPTY_POOL
		result["fallback"] = FALLBACK_IDLE
		return result

	var resolved := _resolve_candidates(pool, context)
	var candidates: Array[Dictionary] = []
	var stale_rows: Array[Dictionary] = []
	var stale_raw: Variant = resolved.get("stale_entries", [])
	if stale_raw is Array:
		for row in stale_raw as Array:
			if row is Dictionary:
				stale_rows.append(row as Dictionary)
	result["stale_entries"] = stale_rows
	if not bool(resolved.get("ok", false)):
		result["idle_reason"] = StringName(str(resolved.get("reason_code", IDLE_PROVIDER_MISSING)))
		result["fallback"] = FALLBACK_IDLE
		return result
	var resolved_raw: Variant = resolved.get("candidates", [])
	if resolved_raw is Array:
		for row in resolved_raw as Array:
			if row is Dictionary:
				candidates.append(row as Dictionary)
	result["resolved"] = candidates.size()
	if candidates.is_empty():
		# An empty allowed set with stale pins is "the templates are gone". An empty
		# set with no stale pin (a disabled pool, or a source with no designs) is
		# just "nothing to build", and BC6.2 reports it differently.
		result["idle_reason"] = IDLE_ALL_IDS_STALE if not stale_rows.is_empty() else IDLE_NO_CANDIDATES
		result["fallback"] = FALLBACK_IDLE
		return result
	if parcels.is_empty():
		result["idle_reason"] = IDLE_NO_LOTS
		result["fallback"] = FALLBACK_IDLE
		return result

	var rules := _rules_from(context)
	var used := _used_designs(context)
	var stale_targets := _string_name_array(context.get(CONTEXT_STALE_PARCELS, []))
	var limit := maxi(int(context.get(CONTEXT_LIMIT, 0)), 0)
	var lot_order := _ordered_lots(parcels, seed)
	var revisions: Variant = context.get("parcel_revisions", null)
	var steps: Array[Dictionary] = []
	var chosen := 0
	var vacant := 0

	for parcel in lot_order:
		var step := _base_step(parcel)
		if parcel == null:
			steps.append(step)
			continue
		if revisions is Dictionary and (revisions as Dictionary).has(parcel.id):
			step["parcel_revision"] = int((revisions as Dictionary)[parcel.id])
		var policy: Dictionary = context.get("community_policies", {}).get(parcel.community_id, {})
		var zone_off: bool = (context.get(CONTEXT_OFF_ZONES, []) as Array).has(int(parcel.zone))
		if zone_off or not policy.get("auto", true):
			step["reason"] = REASON_PROTECTED
			steps.append(step)
			continue
		step["reason"] = _lot_refusal(parcel, stale_targets)
		if step["reason"] == REASON_PROTECTED or step["reason"] == REASON_OCCUPIED or step["reason"] == REASON_STALE_TARGET:
			steps.append(step)
			continue
		vacant += 1

		var rank_context := context.duplicate()
		rank_context[CONTEXT_ALL_PARCELS] = parcels
		rank_context[CONTEXT_USED] = used
		rank_context[CONTEXT_SEED] = seed
		var ranked := rank(pool, parcel, candidates, rank_context)
		step["ranked"] = ranked.size()
		if ranked.is_empty():
			step["reason"] = REASON_NO_CANDIDATE
			steps.append(step)
			continue
		var best: Dictionary = ranked[0]
		step["strict"] = best.get("strict", {})
		if not bool(best.get("eligible", false)):
			step["reason"] = _step_refusal(StringName(str(best.get("reason", ""))))
			steps.append(step)
			continue

		var placement: Dictionary = best.get("placement", {})
		var candidate: Dictionary = best.get("candidate", {})
		var key := str(best.get("key", ""))
		step["reason"] = REASON_CHOSEN
		step["design_key"] = key
		step["template_id"] = candidate.get("template_id", &"")
		step["variant_id"] = candidate.get("variant_id", &"")
		step["colorway_id"] = candidate.get("colorway_id", &"")
		step["family"] = candidate.get("family", &"")
		step["rotation_deg"] = float(placement.get("rotation_deg", 0.0))
		step["anchor"] = placement.get("anchor", Vector2.ZERO)
		step["height_m"] = float(candidate.get("height_m", 0.0))
		step["use_tag"] = candidate.get("use_tag", &"")
		step["footprint_area_m2"] = float(placement.get("footprint_area_m2", 0.0))
		step["apron_depth_m"] = float(placement.get("apron_depth_m", 0.0))
		step["shell_polygons"] = [placement.get("shell", PackedVector2Array())]
		step["site_polygon"] = placement.get("site", PackedVector2Array())
		step["site_polygons"] = placement.get("site_polygons", [])
		step["apron_polygon"] = placement.get("apron", PackedVector2Array())
		step["blueprint"] = candidate.get("blueprint", null)
		step["shell_cents"] = int(candidate.get("shell_cents", 0))
		steps.append(step)
		used[parcel.id] = {"key": key, "family": str(candidate.get("family", ""))}
		chosen += 1
		if limit > 0 and chosen >= limit:
			break

	result["steps"] = steps
	result["chosen"] = chosen
	result["vacant"] = vacant
	result["ok"] = chosen > 0
	if chosen > 0:
		result["status"] = STATUS_PLANNED
		result["fallback"] = FALLBACK_REPEAT if candidates.size() < vacant else FALLBACK_NONE
	elif vacant == 0:
		result["status"] = STATUS_IDLE
		result["idle_reason"] = IDLE_NO_VACANT_LOTS
		result["fallback"] = FALLBACK_IDLE
	else:
		result["status"] = STATUS_REFUSED
		result["fallback"] = FALLBACK_REFUSED
	return result


## Convenience for BC6.2: read the district's pool, seed and lots in one call.
static func plan_for_district(manager: ParcelManager, context: Dictionary = {}) -> Dictionary:
	if manager == null:
		return plan(null, [], context)
	var effective := context.duplicate()
	if not effective.has(CONTEXT_SEED):
		effective[CONTEXT_SEED] = manager.get_growth_seed()
	effective[CONTEXT_OFF_ZONES] = manager.get_auto_fill_off_zones()
	return plan(manager.get_building_pool(), manager.get_parcels(), effective)


# --- placement --------------------------------------------------------------

static func _place(
	candidate: Dictionary,
	parcel: ZoneParcel,
	rules: Dictionary,
	context: Dictionary
) -> Dictionary:
	# A planned lot knows its street, so its door faces that street whenever the design
	# fits that way round. The other angles are only for a design that does not.
	if not context.has(CONTEXT_ROTATIONS) and parcel.is_community_lot():
		var facing := LotAccessOrientation.orient(parcel, candidate.get("blueprint", null))
		if bool(facing.get("ok", false)):
			var facing_context := context.duplicate()
			facing_context[CONTEXT_ROTATIONS] = [float(facing["rotation_deg"])]
			var placed := _place(candidate, parcel, rules, facing_context)
			if bool(placed.get("ok", false)):
				return placed
	var parcel_polygon := parcel.get_polygon()
	var setback := maxf(float(rules.get(BuildingLotPolicy.RULE_SETBACK_M, 0.0)), 0.0)
	var buildable := _inset(parcel_polygon, setback)
	if buildable.size() < 3:
		return _placement_failure(REASON_SETBACK, 0.0)
	var rotations := _rotations(context)
	var footprint: PackedVector2Array = candidate.get("footprint", PackedVector2Array())
	var side_access := bool(candidate.get("side_access", false))
	var site_areas := _candidate_site_areas(candidate)
	var best: Dictionary = {}
	var saw_fit := false
	var saw_hardscape_failure := false
	var best_turning := 0.0

	for rotation_index in rotations.size():
		var angle: float = rotations[rotation_index]
		var rotated := _rotate(footprint, angle)
		var anchors := _placement_anchors(buildable, _bounds(rotated))
		for anchor_index in anchors.size():
			var anchor: Vector2 = anchors[anchor_index]
			var shell := _translate(rotated, anchor)
			if not _contained(shell, buildable):
				continue
			saw_fit = true
			var clearance := _clearance(shell, buildable)
			var apron := PackedVector2Array()
			var apron_depth := 0.0
			if side_access:
				var turn := _best_apron(candidate, angle, anchor, parcel_polygon)
				apron_depth = float(turn.get("depth_m", 0.0))
				best_turning = maxf(best_turning, apron_depth)
				if not bool(turn.get("ok", false)):
					continue
				apron = turn.get("polygon", PackedVector2Array())
			var site_pieces: Array[PackedVector2Array] = []
			var site_fits := true
			for area in site_areas:
				var piece := _translate(_rotate(area, angle), anchor)
				if not _contained(piece, parcel_polygon):
					site_fits = false
					break
				site_pieces.append(piece)
			if not site_fits:
				saw_hardscape_failure = true
				continue
			var site := _combined_area(site_pieces)
			if site.is_empty() and not apron.is_empty():
				site = apron
			var score := [clearance, apron_depth, -float(rotation_index), -float(anchor_index)]
			if best.is_empty() or _score_better(score, best.get("score", [])):
				best = {
					"ok": true,
					"reason": &"",
					"score": score,
					"shell": shell,
					"site": site,
					"site_polygons": site_pieces,
					"apron": apron,
					"rotation_deg": angle,
					"anchor": anchor,
					"footprint_area_m2": _area(shell),
					"clearance_m": clearance,
					"apron_depth_m": apron_depth,
				}
	if not best.is_empty():
		return best

	var required := maxf(float(candidate.get("turning_depth_m", 0.0)), 0.0)
	if side_access:
		required = maxf(required, TURNING_DEPTH_M)
	if side_access and saw_fit and best_turning + EPSILON < required:
		return _placement_failure(REASON_TURNING_CLEARANCE, best_turning)
	if saw_hardscape_failure:
		return _placement_failure(REASON_HARDSCAPE_FIT, best_turning)
	if setback > EPSILON:
		return _placement_failure(REASON_SETBACK, best_turning)
	return _placement_failure(REASON_NO_FIT, best_turning)


## Every side of the footprint's AABB is a candidate garage side. The apron is the
## required depth deep, cut to the face width, and it must lie inside the lot (site
## work may cross the setback strip; it may not leave the lot).
static func _best_apron(
	candidate: Dictionary,
	angle: float,
	anchor: Vector2,
	parcel_polygon: PackedVector2Array
) -> Dictionary:
	var footprint: PackedVector2Array = candidate.get("footprint", PackedVector2Array())
	if footprint.size() < 3:
		return {"ok": false, "depth_m": 0.0, "polygon": PackedVector2Array()}
	var box := _bounds(footprint)
	var center := box.get_center()
	var required := maxf(float(candidate.get("turning_depth_m", TURNING_DEPTH_M)), TURNING_DEPTH_M)
	var apron_width := maxf(float(candidate.get("apron_width_m", DEFAULT_APRON_WIDTH_M)), 0.5)
	var sides := [
		{"mid": Vector2(box.end.x, center.y), "dir": Vector2(1.0, 0.0), "face": box.size.y},
		{"mid": Vector2(box.position.x, center.y), "dir": Vector2(-1.0, 0.0), "face": box.size.y},
		{"mid": Vector2(center.x, box.end.y), "dir": Vector2(0.0, 1.0), "face": box.size.x},
		{"mid": Vector2(center.x, box.position.y), "dir": Vector2(0.0, -1.0), "face": box.size.x},
	]
	var best := {"ok": false, "depth_m": 0.0, "polygon": PackedVector2Array()}
	for side in sides:
		var face: float = side["face"]
		if face <= EPSILON or required <= EPSILON:
			continue
		var width := minf(apron_width, face)
		var local_mid: Vector2 = side["mid"]
		var local_dir: Vector2 = side["dir"]
		var along := Vector2(-local_dir.y, local_dir.x)
		var inner_a := local_mid + along * (width * 0.5)
		var inner_b := local_mid - along * (width * 0.5)
		var outer_a := inner_a + local_dir * required
		var outer_b := inner_b + local_dir * required
		var local_polygon := PackedVector2Array([inner_a, inner_b, outer_b, outer_a])
		var world_polygon := _translate(_rotate(local_polygon, angle), anchor)
		var world_mid := _transform_point(local_mid, angle, anchor)
		var world_dir := _rotate_point(local_dir, angle)
		var depth := _ray_exit_distance(world_mid, world_dir, parcel_polygon)
		if depth + EPSILON < required:
			if depth > float(best["depth_m"]):
				best["depth_m"] = depth
			continue
		if not _contained(world_polygon, parcel_polygon):
			if depth > float(best["depth_m"]):
				best["depth_m"] = depth
			continue
		if depth > float(best["depth_m"]) or not bool(best["ok"]):
			best = {"ok": true, "depth_m": depth, "polygon": world_polygon}
	return best


## Anchor positions to try for one rotation: centre, the four corner pairings and
## every buildable vertex against every footprint-bound corner. Deterministic order.
static func _placement_anchors(
	buildable: PackedVector2Array,
	rotated_bounds: Rect2
) -> PackedVector2Array:
	var out := PackedVector2Array()
	var seen: Dictionary = {}
	var box := _bounds(buildable)
	var footprint_corners: Array[Vector2] = [
		rotated_bounds.position,
		Vector2(rotated_bounds.end.x, rotated_bounds.position.y),
		rotated_bounds.end,
		Vector2(rotated_bounds.position.x, rotated_bounds.end.y),
	]
	var buildable_corners: Array[Vector2] = [
		box.position,
		Vector2(box.end.x, box.position.y),
		box.end,
		Vector2(box.position.x, box.end.y),
	]
	_append_anchor(out, seen, box.get_center() - rotated_bounds.get_center())
	for target in buildable_corners:
		for corner in footprint_corners:
			_append_anchor(out, seen, target - corner)
	for vertex in buildable:
		for corner in footprint_corners:
			_append_anchor(out, seen, vertex - corner)
	return out


static func _append_anchor(out: PackedVector2Array, seen: Dictionary, value: Vector2) -> void:
	var key := "%d:%d" % [roundi(value.x * 100.0), roundi(value.y * 100.0)]
	if seen.has(key):
		return
	seen[key] = true
	out.append(value)


# --- strict evaluation ------------------------------------------------------

static func _strict_result(
	parcel: ZoneParcel,
	candidate: Dictionary,
	placement: Dictionary,
	context: Dictionary,
	rules: Dictionary,
	extra_issues: Array
) -> Dictionary:
	var shell: PackedVector2Array = placement.get("shell", PackedVector2Array())
	var site: PackedVector2Array = placement.get("site", PackedVector2Array())
	var request := {
		BuildingLotPolicy.KEY_RULES: rules,
		BuildingLotPolicy.KEY_USE_TAG: candidate.get("use_tag", &""),
		BuildingLotPolicy.KEY_HEIGHT_M: float(candidate.get("height_m", 0.0)),
		BuildingLotPolicy.KEY_IGNORE_IDS: [parcel.id],
	}
	if context.has(CONTEXT_ROADS):
		request[BuildingLotPolicy.KEY_ROADS] = context.get(CONTEXT_ROADS)
	if context.has(CONTEXT_NEIGHBORS):
		request[BuildingLotPolicy.KEY_NEIGHBORS] = context.get(CONTEXT_NEIGHBORS)
	# Deliberately never forwards an acknowledgement: growth has no overrides.
	var lot := BuildingLotPolicy.evaluate_for_growth([shell], site, parcel, request)
	var issues: Array = []
	var lot_issues: Variant = lot.get("issues", [])
	if lot_issues is Array:
		for issue in lot_issues as Array:
			issues.append(issue)
	issues.append_array(extra_issues)
	return _result_from_issues(parcel, issues, &"")


static func _result_from_issues(parcel: ZoneParcel, issues: Array, fallback_reason: StringName) -> Dictionary:
	var codes: Array[StringName] = []
	var blocking := 0
	var first_reason := ""
	for raw in issues:
		if not (raw is Dictionary):
			continue
		var issue: Dictionary = raw
		var code := StringName(str(issue.get("code", "")))
		if not codes.has(code):
			codes.append(code)
		if first_reason.is_empty():
			first_reason = str(issue.get("reason", ""))
		if StringName(str(issue.get("severity", BuildingLotPolicy.SEVERITY_ADVISORY))) == BuildingLotPolicy.SEVERITY_BLOCKING:
			blocking += 1
	var eligible := issues.is_empty()
	var reason := fallback_reason
	if not codes.is_empty():
		reason = codes[0]
	return {
		"eligible": eligible,
		"strict_eligible": eligible,
		"ok": blocking == 0,
		"issues": issues,
		"codes": codes,
		"reason": reason,
		"reason_text": first_reason,
		"target": parcel.id if parcel != null else &"",
	}


static func _growth_issue(code: StringName, parcel: ZoneParcel) -> Dictionary:
	var target := parcel.id if parcel != null else &""
	match code:
		REASON_TURNING_CLEARANCE, CODE_TURNING_CLEARANCE:
			return BuildingLotPolicy.make_issue(
				CODE_TURNING_CLEARANCE,
				BuildingLotPolicy.SEVERITY_ADVISORY,
				"A side-facing garage needs a %.1f m turning apron." % TURNING_DEPTH_M,
				target,
				&"site"
			)
		REASON_HARDSCAPE_FIT, CODE_HARDSCAPE_FIT:
			return BuildingLotPolicy.make_issue(
				CODE_HARDSCAPE_FIT,
				BuildingLotPolicy.SEVERITY_ADVISORY,
				"The hardscape does not fit inside the lot.",
				target,
				&"site"
			)
		REASON_SETBACK:
			return BuildingLotPolicy.make_issue(
				BuildingLotPolicy.CODE_SETBACK_OVERHANG,
				BuildingLotPolicy.SEVERITY_ADVISORY,
				"The building cannot fit inside the setback.",
				target,
				&"parcel"
			)
	return BuildingLotPolicy.make_issue(
		CODE_NO_FIT,
		BuildingLotPolicy.SEVERITY_ADVISORY,
		"The building does not fit on this lot.",
		target,
		&"parcel"
	)


# --- ranking helpers --------------------------------------------------------

static func _nearby_designs(
	parcel: ZoneParcel,
	all_parcels: Array[ZoneParcel],
	used: Dictionary
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if parcel == null or all_parcels.is_empty():
		return out
	var target := parcel.get_centroid()
	var rows: Array[Dictionary] = []
	for other in all_parcels:
		if other == null or other.id == parcel.id or not used.has(other.id):
			continue
		rows.append({
			"distance": target.distance_to(other.get_centroid()),
			"id": String(other.id),
			"record": _design_record(used[other.id]),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["distance"]), float(b["distance"])):
			return float(a["distance"]) < float(b["distance"])
		return str(a["id"]) < str(b["id"])
	)
	for index in mini(MAX_NEARBY_LOTS, rows.size()):
		var record: Dictionary = rows[index]["record"]
		if not str(record.get("key", "")).is_empty():
			out.append(record)
	return out


static func _variation_penalty(candidate: Dictionary, nearby: Array[Dictionary]) -> int:
	var penalty := 0
	var key := str(candidate.get("key", ""))
	var family := str(candidate.get("family", ""))
	for record in nearby:
		if str(record.get("key", "")) == key:
			penalty += EXACT_DESIGN_PENALTY
		elif not family.is_empty() and str(record.get("family", "")) == family:
			penalty += FAMILY_PENALTY
	return penalty


static func _row_before(a: Dictionary, b: Dictionary) -> bool:
	if bool(a.get("eligible", false)) != bool(b.get("eligible", false)):
		return bool(a.get("eligible", false))
	var penalty_a := int(a.get("penalty", 0))
	var penalty_b := int(b.get("penalty", 0))
	if penalty_a != penalty_b:
		return penalty_a < penalty_b
	var order_a := int(a.get("order", 0))
	var order_b := int(b.get("order", 0))
	if order_a != order_b:
		return order_a < order_b
	return str(a.get("key", "")) < str(b.get("key", ""))


## FNV-1a over "seed|parcel|design". Stable across processes and platforms.
static func _stable_order(seed: int, parcel_id: StringName, key: String) -> int:
	var text := "%d|%s|%s" % [seed, String(parcel_id), key]
	var value := 2166136261
	for index in text.length():
		value = value ^ text.unicode_at(index)
		value = (value * 16777619) & 0xffffffff
	return value


static func _ordered_lots(parcels: Array[ZoneParcel], seed: int) -> Array[ZoneParcel]:
	var rows: Array[Dictionary] = []
	for parcel in parcels:
		if parcel == null:
			continue
		rows.append({
			"parcel": parcel,
			"order": _stable_order(seed, parcel.id, "lot"),
			"id": String(parcel.id),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var order_a := int(a["order"])
		var order_b := int(b["order"])
		if order_a != order_b:
			return order_a < order_b
		return str(a["id"]) < str(b["id"])
	)
	var out: Array[ZoneParcel] = []
	for row in rows:
		out.append(row["parcel"] as ZoneParcel)
	return out


# --- resolution -------------------------------------------------------------

static func _resolve_candidates(pool: DistrictBuildingPool, context: Dictionary) -> Dictionary:
	var supplied: Variant = context.get(CONTEXT_CANDIDATES, null)
	if supplied is Array:
		# A caller may supply rows without a blueprint (a preview, a test). The
		# library row is still the authority on which variant is selected, so a
		# colourway pin can be variant-scoped on this path too.
		var selected_variants := _selected_variant_map(_library_rows(context.get(CONTEXT_LIBRARY, null)))
		var normalized: Array[Dictionary] = []
		for raw in supplied as Array:
			if not (raw is Dictionary):
				continue
			var candidate := normalize_candidate(raw as Dictionary)
			if candidate.is_empty():
				continue
			_apply_selected_variant(candidate, selected_variants)
			if not _has_design_key(normalized, str(candidate["key"])):
				normalized.append(candidate)
		var allowed := allowed_candidates(pool, normalized, selected_variants)
		return {
			"ok": true,
			"reason_code": &"",
			"candidates": allowed,
			"stale_entries": stale_entries(pool, normalized),
		}

	var resolver: Variant = context.get(CONTEXT_RESOLVER, null)
	var library: Variant = context.get(CONTEXT_LIBRARY, null)
	if resolver == null and library == null:
		return {
			"ok": false,
			"reason_code": IDLE_PROVIDER_MISSING,
			"candidates": [],
			"stale_entries": [],
		}
	var rows := _library_rows(library)
	var out: Array[Dictionary] = []
	for entry in pool.get_entries():
		if not bool(entry.get(DistrictBuildingPool.KEY_ENABLED, true)):
			continue
		var requests := _entry_requests(entry, rows)
		for request in requests:
			var resolved := _call_resolver(resolver, request)
			var candidate := _candidate_from_resolved(resolved, request, context)
			if not candidate.is_empty() and not _has_design_key(out, str(candidate["key"])):
				out.append(candidate)
	return {
		"ok": true,
		"reason_code": &"",
		"candidates": out,
		"stale_entries": stale_entries(pool, out),
	}


static func _entry_requests(entry: Dictionary, rows: Array) -> Array[Dictionary]:
	var template := str(entry.get(DistrictBuildingPool.KEY_TEMPLATE, ""))
	var pinned_variant := str(entry.get(DistrictBuildingPool.KEY_VARIANT, ""))
	var pinned_colorway := str(entry.get(DistrictBuildingPool.KEY_COLORWAY, ""))
	var row: Dictionary = {}
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var candidate_row: Dictionary = raw
		if (
			str(candidate_row.get("template_id", "")) == template
			or str(candidate_row.get("blueprint_id", "")) == template
		):
			row = candidate_row
			break
	if row.is_empty():
		return [{"template_id": template, "variant_id": pinned_variant, "colorway_id": pinned_colorway}]

	var variants: Array[String] = []
	if not pinned_variant.is_empty():
		variants.append(pinned_variant)
	else:
		if not pinned_colorway.is_empty():
			# A colourway pins the template's chosen variant, not every variant.
			var selected_value: Variant = row.get("selected", {})
			var selected: Dictionary = selected_value if selected_value is Dictionary else {}
			var selected_variant := str(selected.get("variant_id", ""))
			variants.append(selected_variant)
		else:
			var variant_rows: Variant = row.get("variants", [])
			if variant_rows is Array:
				for raw_variant in variant_rows as Array:
					if raw_variant is Dictionary:
						var variant_id := str((raw_variant as Dictionary).get("variant_id", ""))
						if not variant_id.is_empty():
							variants.append(variant_id)
		if variants.is_empty():
			variants.append("")

	var colorways: Array[String] = []
	if not pinned_colorway.is_empty():
		colorways.append(pinned_colorway)
	else:
		var colorway_rows: Variant = row.get("colorways", [])
		if colorway_rows is Array:
			for raw_colorway in colorway_rows as Array:
				if raw_colorway is Dictionary:
					var colorway_id := str((raw_colorway as Dictionary).get("colorway_id", ""))
					if not colorway_id.is_empty():
						colorways.append(colorway_id)
		if colorways.is_empty():
			colorways.append("")

	var out: Array[Dictionary] = []
	for variant in variants:
		for colorway in colorways:
			out.append({"template_id": template, "variant_id": variant, "colorway_id": colorway})
			if out.size() >= MAX_ENTRY_COMBINATIONS:
				return out
	return out


static func _call_resolver(resolver: Variant, request: Dictionary) -> Dictionary:
	if resolver == null or not (resolver is Object) or not (resolver as Object).has_method("resolve_template"):
		return {}
	var result: Variant = (resolver as Object).call(
		"resolve_template",
		StringName(str(request.get("template_id", ""))),
		StringName(str(request.get("variant_id", ""))),
		StringName(str(request.get("colorway_id", "")))
	)
	if result is Dictionary:
		return result
	return {}


static func _candidate_from_resolved(
	resolved: Dictionary,
	request: Dictionary,
	context: Dictionary
) -> Dictionary:
	if resolved.is_empty() or not bool(resolved.get("ok", false)):
		return {}
	var blueprint_value: Variant = resolved.get("blueprint", null)
	if not (blueprint_value is BuildingBlueprint):
		return {}
	var blueprint := blueprint_value as BuildingBlueprint
	var template_id := StringName(str(resolved.get("template_id", request.get("template_id", ""))))
	var variant_id := StringName(str(resolved.get("variant_id", request.get("variant_id", ""))))
	var colorway_id := StringName(str(resolved.get("colorway_id", request.get("colorway_id", ""))))
	var row := {
		"key": design_key(template_id, variant_id, colorway_id),
		"template_id": template_id,
		"variant_id": variant_id,
		"colorway_id": colorway_id,
		"use_tag": blueprint.use_tag,
		"height_m": blueprint.total_height(),
		"footprint": blueprint.compute_footprint_polygon(),
		"shell_cents": int(resolved.get("shell_cents", 0)),
		"blueprint": blueprint,
		"source": &"library",
	}
	_apply_candidate_options(row, context)
	return normalize_candidate(row)


static func _apply_candidate_options(row: Dictionary, context: Dictionary) -> void:
	var options_value: Variant = context.get(CONTEXT_OPTIONS, null)
	if not (options_value is Dictionary):
		return
	var options: Dictionary = options_value
	var table_value: Variant = options.get(str(row.get("template_id", "")), null)
	if not (table_value is Dictionary):
		return
	var table: Dictionary = table_value
	for key in ["side_access", "turning_depth_m", "apron_width_m", "hardscape", "family", "use_tag", "height_m"]:
		if table.has(key):
			row[key] = table[key]


static func _library_rows(library: Variant) -> Array:
	if library is Array:
		return library as Array
	if library is Object and (library as Object).has_method("list_templates"):
		var result: Variant = (library as Object).call("list_templates")
		if result is Array:
			return result as Array
	return []


static func _stale_reason(entry: Dictionary, candidates: Array[Dictionary]) -> StringName:
	var template := str(entry.get(DistrictBuildingPool.KEY_TEMPLATE, ""))
	var variant := str(entry.get(DistrictBuildingPool.KEY_VARIANT, ""))
	var colorway := str(entry.get(DistrictBuildingPool.KEY_COLORWAY, ""))
	var template_seen := false
	var variant_seen := false
	var variant_present := false
	var selected_seen := false
	for candidate in candidates:
		if str(candidate.get("template_id", "")) != template:
			continue
		template_seen = true
		var candidate_variant := str(candidate.get("variant_id", ""))
		if not variant.is_empty():
			if candidate_variant == variant:
				variant_present = true
				if colorway.is_empty() or str(candidate.get("colorway_id", "")) == colorway:
					variant_seen = true
					break
			continue
		if colorway.is_empty():
			# Template-wide pin: any variant satisfies it.
			variant_seen = true
			break
		# Colourway pin: only the template's selected variant counts.
		var selected := str(candidate.get("selected_variant_id", ""))
		if selected.is_empty() or selected != candidate_variant:
			continue
		selected_seen = true
		if str(candidate.get("colorway_id", "")) == colorway:
			variant_seen = true
			break
	if not template_seen:
		return STALE_TEMPLATE
	if not variant_seen:
		if not variant.is_empty() and not variant_present:
			return STALE_VARIANT
		if not colorway.is_empty() and not selected_seen and variant.is_empty():
			return STALE_VARIANT
		return STALE_COLORWAY
	return STALE_COLORWAY


# --- small helpers ----------------------------------------------------------

static func _lot_refusal(parcel: ZoneParcel, stale_targets: Array[StringName]) -> StringName:
	if stale_targets.has(parcel.id):
		return REASON_STALE_TARGET
	if parcel.is_locked() or not parcel.get_protected_building_ids().is_empty():
		return REASON_PROTECTED
	if not parcel.get_building_ids().is_empty():
		return REASON_OCCUPIED
	return &""


static func _step_refusal(reason: StringName) -> StringName:
	match reason:
		REASON_TURNING_CLEARANCE, REASON_HARDSCAPE_FIT, REASON_SETBACK:
			return reason
		BuildingLotPolicy.CODE_SETBACK_OVERHANG:
			return REASON_SETBACK
	return REASON_NO_FIT


static func _base_step(parcel: ZoneParcel) -> Dictionary:
	return {
		"parcel_id": parcel.id if parcel != null else &"",
		"parcel_revision": -1,
		"reason": REASON_NO_CANDIDATE,
		"ranked": 0,
		"design_key": "",
		"template_id": &"",
		"variant_id": &"",
		"colorway_id": &"",
		"family": &"",
		"rotation_deg": 0.0,
		"anchor": Vector2.ZERO,
		"height_m": 0.0,
		"use_tag": &"",
		"footprint_area_m2": 0.0,
		"apron_depth_m": 0.0,
		"shell_cents": 0,
		"shell_polygons": [],
		"site_polygon": PackedVector2Array(),
		"site_polygons": [],
		"apron_polygon": PackedVector2Array(),
		"blueprint": null,
		"strict": {},
	}


static func _placement_failure(reason: StringName, turning_depth: float) -> Dictionary:
	return {
		"ok": false,
		"reason": reason,
		"shell": PackedVector2Array(),
		"site": PackedVector2Array(),
		"site_polygons": [],
		"apron": PackedVector2Array(),
		"rotation_deg": 0.0,
		"anchor": Vector2.ZERO,
		"footprint_area_m2": 0.0,
		"clearance_m": 0.0,
		"apron_depth_m": turning_depth,
	}


static func _seed_from(pool: DistrictBuildingPool, context: Dictionary) -> int:
	if context.has(CONTEXT_SEED):
		return int(context.get(CONTEXT_SEED))
	return 0 if pool == null else pool.get_seed()


static func _rules_from(context: Dictionary) -> Dictionary:
	var rules := default_growth_rules()
	var supplied: Variant = context.get(CONTEXT_RULES, null)
	if supplied is Dictionary:
		for key in (supplied as Dictionary).keys():
			rules[str(key)] = (supplied as Dictionary)[key]
	return rules


static func _rotations(context: Dictionary) -> Array[float]:
	var out: Array[float] = []
	var supplied: Variant = context.get(CONTEXT_ROTATIONS, null)
	if supplied is Array:
		for value in supplied as Array:
			if value is float or value is int:
				var angle := fposmod(float(value), 360.0)
				if not out.has(angle):
					out.append(angle)
	if out.is_empty():
		out.assign([0.0, 90.0, 180.0, 270.0])
	return out


static func _used_designs(context: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var supplied: Variant = context.get(CONTEXT_USED, null)
	if supplied is Dictionary:
		for key in (supplied as Dictionary).keys():
			out[StringName(str(key))] = (supplied as Dictionary)[key]
	return out


static func _parcels_from(context: Dictionary) -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	var supplied: Variant = context.get(CONTEXT_ALL_PARCELS, null)
	if supplied is Array:
		for value in supplied as Array:
			if value is ZoneParcel:
				out.append(value as ZoneParcel)
	return out


static func _string_name_array(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if value is Array:
		for entry in value as Array:
			out.append(StringName(str(entry)))
	return out


static func _design_record(value: Variant) -> Dictionary:
	if value is Dictionary:
		var row: Dictionary = value
		var key := str(row.get("key", ""))
		var family := str(row.get("family", ""))
		if family.is_empty():
			family = design_family(key)
		return {"key": key, "family": family}
	var text := str(value)
	return {"key": text, "family": design_family(text)}


static func _has_design_key(rows: Array[Dictionary], key: String) -> bool:
	for row in rows:
		if str(row.get("key", "")) == key:
			return true
	return false


static func _features_of(blueprint: BuildingBlueprint) -> Dictionary:
	if blueprint == null or not blueprint.has_authoring():
		return {}
	var features_value: Variant = blueprint.authoring.get("features", {})
	return features_value if features_value is Dictionary else {}


## The template's selected variant, from the row first, then the blueprint's own
## template record. Empty when neither knows one.
static func _selected_variant_id(raw: Dictionary, blueprint: BuildingBlueprint) -> StringName:
	var explicit := StringName(str(raw.get("selected_variant_id", "")).strip_edges())
	if not String(explicit).is_empty():
		return explicit
	if blueprint == null:
		return &""
	var record := TemplateSchema.read(blueprint)
	var selected_value: Variant = record.get("selected", {})
	if not (selected_value is Dictionary):
		return &""
	return StringName(str((selected_value as Dictionary).get("variant_id", "")))


## The library row is the authority on the template's selected variant. A
## resolved variant blueprint stamps the *requested* variant into its record, so
## reading the blueprint first would let a colourway pin keep selecting it. The
## row's own key and then the blueprint record are fallbacks for a caller with no
## library row.
static func _selected_variant_for(row: Dictionary, selected_variants: Dictionary) -> StringName:
	var template := str(row.get("template_id", ""))
	if selected_variants.has(template):
		return StringName(str(selected_variants[template]))
	var own := str(row.get("selected_variant_id", ""))
	if not own.is_empty():
		return StringName(own)
	return &""


static func _selected_variant_map(rows: Array) -> Dictionary:
	var out: Dictionary = {}
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var selected_value: Variant = row.get("selected", {})
		if not (selected_value is Dictionary):
			continue
		var variant := str((selected_value as Dictionary).get("variant_id", ""))
		if variant.is_empty():
			continue
		for key in ["template_id", "blueprint_id"]:
			var id := str(row.get(key, ""))
			if not id.is_empty():
				out[id] = variant
	return out


static func _apply_selected_variant(row: Dictionary, selected_variants: Dictionary) -> void:
	var selected := _selected_variant_for(row, selected_variants)
	if not String(selected).is_empty():
		row["selected_variant_id"] = selected


## A hull grown by BODY_MARGIN_M. An offset failure returns the un-grown hull: a
## conservative outline is still a safe one.
static func _envelope_hull(pieces: Array[PackedVector2Array]) -> PackedVector2Array:
	var points := PackedVector2Array()
	for piece in pieces:
		points.append_array(piece)
	if points.size() < 3:
		return PackedVector2Array()
	var hull := Geometry2D.convex_hull(points)
	if hull.size() < 3:
		return PackedVector2Array()
	hull = Geom2D.to_ccw(hull)
	var expanded := PackedVector2Array()
	var best_area := 0.0
	for raw_piece in Geometry2D.offset_polygon(hull, BODY_MARGIN_M):
		var piece: PackedVector2Array = raw_piece
		var area := _area(piece)
		if area > best_area and Geom2D.is_simple(piece):
			best_area = area
			expanded = piece
	if expanded.is_empty():
		return hull
	return Geom2D.to_ccw(expanded)


## The site bucket in any form the bake accepts: a plan dictionary, a one-element
## array holding the plan, or the older bare array of item rows.
static func _site_plan_value(value: Variant) -> Dictionary:
	if value is Dictionary:
		return SitePlan.from_feature(value)
	if value is Array:
		var rows: Array = value
		if not rows.is_empty() and rows[0] is Dictionary and (rows[0] as Dictionary).has("items"):
			return SitePlan.from_feature(rows[0])
		return SitePlan.normalize({"items": rows})
	return {}


## One site polygon shifted into the candidate's local space (envelope centroid at
## the origin), with a cheap validity check.
static func _append_site_polygon(out: Array[PackedVector2Array], polygon: PackedVector2Array, origin: Vector2) -> void:
	if polygon.size() < 3 or not Geom2D.is_simple(polygon) or _area(polygon) <= EPSILON:
		return
	var shifted := PackedVector2Array()
	for point in polygon:
		shifted.append(point - origin)
	out.append(Geom2D.to_ccw(shifted))


static func _candidate_site_areas(candidate: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var rows: Variant = candidate.get("site_polygons", [])
	if rows is Array:
		for raw in rows as Array:
			if raw is PackedVector2Array and (raw as PackedVector2Array).size() >= 3:
				out.append(raw as PackedVector2Array)
	if out.is_empty():
		var hardscape: PackedVector2Array = candidate.get("hardscape", PackedVector2Array())
		if hardscape.size() >= 3:
			out.append(hardscape)
	return out


## One polygon for the single-polygon site field of the lot policy and the step
## record: the piece itself, a merged loop when the pieces touch, or the largest
## piece when they stay apart. Never a hull across a gap: a hull can cross a
## concave lot's notch and refuse a valid plan. `_place()` has already checked
## every piece against the lot, and `site_polygons` keeps the exact list.
static func _combined_area(polygons: Array[PackedVector2Array]) -> PackedVector2Array:
	if polygons.is_empty():
		return PackedVector2Array()
	if polygons.size() == 1:
		return polygons[0]
	var merged := SiteGeom.union(polygons)
	if merged.size() == 1:
		return merged[0]
	var largest := PackedVector2Array()
	var best_area := 0.0
	for piece in merged:
		var area := _area(piece)
		if area > best_area:
			best_area = area
			largest = piece
	return largest


## The resolved variant's attachments (balconies, awnings) sit on the facade and
## can protrude past the slab. The selected variant is the one the bake draws.
static func _selected_attachments(blueprint: BuildingBlueprint) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if blueprint == null:
		return out
	var record := TemplateSchema.read(blueprint)
	var selected_value: Variant = record.get("selected", {})
	if not (selected_value is Dictionary):
		return out
	var selected_variant := str((selected_value as Dictionary).get("variant_id", ""))
	if selected_variant.is_empty():
		return out
	var variants: Variant = record.get("variants", [])
	if not (variants is Array):
		return out
	for raw_variant in variants as Array:
		if not (raw_variant is Dictionary):
			continue
		var variant: Dictionary = raw_variant
		if str(variant.get("variant_id", "")) != selected_variant:
			continue
		var attachments: Variant = variant.get("attachments", [])
		if attachments is Array:
			for raw_attachment in attachments as Array:
				if raw_attachment is Dictionary:
					out.append(raw_attachment as Dictionary)
		break
	return out


## One detail row as a plan box: its width along the host wall and its projected
## reach away from it. A stair or ramp adds the solver's own run (0.28 m tread per
## 0.18 m riser, or a 1:12 ramp, plus the 0.9 m landing), so the porch stair in the
## shipped terrace is inside the envelope. With no host edge, a square around the
## anchor is the conservative fallback.
static func _detail_box(row: Dictionary, slabs: Array[PackedVector2Array]) -> PackedVector2Array:
	var anchor_value: Variant = row.get("anchor", {})
	if not (anchor_value is Dictionary):
		return PackedVector2Array()
	var point_value: Variant = (anchor_value as Dictionary).get("point", null)
	var point := Vector2.ZERO
	if point_value is Array and (point_value as Array).size() >= 2:
		point = Vector2(float((point_value as Array)[0]), float((point_value as Array)[1]))
	elif point_value is Vector2:
		point = point_value as Vector2
	else:
		return PackedVector2Array()
	var size_value: Variant = row.get("size", {})
	var size_row: Dictionary = size_value if size_value is Dictionary else {}
	var params_value: Variant = row.get("params", {})
	var params: Dictionary = params_value if params_value is Dictionary else {}
	var width := maxf(float(params.get("width", size_row.get("width", 0.5))), 0.5)
	var depth := maxf(float(params.get("depth", size_row.get("depth", 0.2))), 0.2)
	var rise := absf(float(row.get("elevation_offset", params.get("elevation_offset", 0.0))))
	var connection := str(params.get("connection", &""))
	var reach := depth
	if connection == "stair":
		var steps := maxi(1, ceili(rise / 0.18 - 0.000001))
		reach += float(steps) * 0.28 + 0.9
	elif connection == "ramp":
		reach += rise * 12.0 + 0.9
	var edge := _host_edge(point, slabs)
	if edge.is_empty():
		var side := maxf(width, reach)
		var half := side * 0.5
		return Geom2D.to_ccw(PackedVector2Array([
			point + Vector2(-half, -half),
			point + Vector2(half, -half),
			point + Vector2(half, half),
			point + Vector2(-half, half),
		]))
	var host: Vector2 = edge["point"]
	var direction: Vector2 = edge["dir"]
	var along := Vector2(-direction.y, direction.x)
	var half_width := width * 0.5
	return Geom2D.to_ccw(PackedVector2Array([
		host - along * half_width,
		host + along * half_width,
		host + along * half_width + direction * reach,
		host - along * half_width + direction * reach,
	]))


## The nearest slab edge under a detail anchor, with the CCW polygon's outward
## normal. Empty when the anchor is farther than 0.75 m from every edge.
static func _host_edge(point: Vector2, slabs: Array[PackedVector2Array]) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := 0.75
	for slab in slabs:
		for index in slab.size():
			var a := slab[index]
			var b := slab[(index + 1) % slab.size()]
			var span := b - a
			if span.length_squared() <= EPSILON:
				continue
			var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
			var distance := point.distance_to(closest)
			if distance > best_distance:
				continue
			# CCW polygon: the interior is to the left, so (dy, -dx) points out.
			var direction := Vector2(span.y, -span.x).normalized()
			best = {"point": closest, "dir": direction}
			best_distance = distance
	return best


## Every authored detail row on every story (porches, stairs, awnings, rails).
static func _detail_rows(blueprint: BuildingBlueprint) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if blueprint == null or not blueprint.has_authoring():
		return out
	var stories_value: Variant = blueprint.authoring.get("stories", [])
	if not (stories_value is Array):
		return out
	for raw_story in stories_value as Array:
		if not (raw_story is Dictionary):
			continue
		var features_value: Variant = (raw_story as Dictionary).get("features", {})
		if not (features_value is Dictionary):
			continue
		var rows: Variant = (features_value as Dictionary).get("details", [])
		if not (rows is Array):
			continue
		for raw in rows as Array:
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


## A − B is empty, measured by area with a small tolerance. Coincident boundaries
## are legal: a building flush with its setback line still fits.
static func _contained(inner: PackedVector2Array, outer: PackedVector2Array) -> bool:
	if inner.size() < 3 or outer.size() < 3:
		return false
	if not _bounds(outer).grow(BOUNDS_TOLERANCE_M).encloses(_bounds(inner)):
		return false
	var covered := 0.0
	for raw_piece in Geometry2D.intersect_polygons(Geom2D.to_ccw(inner), Geom2D.to_ccw(outer)):
		var piece: PackedVector2Array = raw_piece
		covered += maxf(0.0, Geom2D.signed_area(piece))
	return _area(inner) - covered <= CONTAINMENT_TOLERANCE_M2


static func _inset(polygon: PackedVector2Array, amount: float) -> PackedVector2Array:
	if polygon.size() < 3:
		return PackedVector2Array()
	if amount <= EPSILON:
		return Geom2D.to_ccw(polygon)
	var best := PackedVector2Array()
	var best_area := 0.0
	for raw_piece in Geometry2D.offset_polygon(Geom2D.to_ccw(polygon), -amount):
		var piece: PackedVector2Array = raw_piece
		var piece_area := Geom2D.signed_area(piece)
		if piece_area > best_area:
			best_area = piece_area
			best = Geom2D.to_ccw(piece)
	return best


static func _clearance(shell: PackedVector2Array, buildable: PackedVector2Array) -> float:
	var best := INF
	for point in shell:
		best = minf(best, _distance_to_polygon(point, buildable))
	return 0.0 if best == INF else best


static func _distance_to_polygon(point: Vector2, polygon: PackedVector2Array) -> float:
	var best := INF
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		if a.is_equal_approx(b):
			continue
		best = minf(best, point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)))
	return best


## Distance from a point inside `polygon` to the boundary along `direction`.
static func _ray_exit_distance(point: Vector2, direction: Vector2, polygon: PackedVector2Array) -> float:
	var dir := direction.normalized()
	if dir.is_zero_approx() or polygon.size() < 3:
		return 0.0
	var far := point + dir * RAY_LENGTH_M
	# 0 is the honest answer for "no boundary in this direction": an outside or
	# malformed face must not read as unlimited turning room.
	var best := 0.0
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var hit: Variant = Geometry2D.segment_intersects_segment(point, far, a, b)
		if not (hit is Vector2):
			continue
		var distance := point.distance_to(hit as Vector2)
		if distance <= EPSILON:
			# The face sits on the boundary: the outward depth is zero, not infinity.
			return 0.0
		if distance > best:
			best = distance
	return best


static func _score_better(left: Array, right: Array) -> bool:
	if right.is_empty():
		return true
	for index in mini(left.size(), right.size()):
		if float(left[index]) > float(right[index]) + EPSILON:
			return true
		if float(left[index]) < float(right[index]) - EPSILON:
			return false
	return false


static func _rotate(polygon: PackedVector2Array, degrees: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var radians := deg_to_rad(degrees)
	var cos_value := cos(radians)
	var sin_value := sin(radians)
	for point in polygon:
		out.append(Vector2(
			point.x * cos_value - point.y * sin_value,
			point.x * sin_value + point.y * cos_value
		))
	return out


static func _rotate_point(point: Vector2, degrees: float) -> Vector2:
	var radians := deg_to_rad(degrees)
	var cos_value := cos(radians)
	var sin_value := sin(radians)
	return Vector2(
		point.x * cos_value - point.y * sin_value,
		point.x * sin_value + point.y * cos_value
	)


static func _transform_point(point: Vector2, degrees: float, anchor: Vector2) -> Vector2:
	return _rotate_point(point, degrees) + anchor


static func _translate(polygon: PackedVector2Array, offset: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in polygon:
		out.append(point + offset)
	return out


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var min_point := polygon[0]
	var max_point := polygon[0]
	for point in polygon:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)


static func _area(polygon: PackedVector2Array) -> float:
	return absf(Geom2D.signed_area(polygon))
