extends "res://tests/TestCase.gd"
## BC5.3 - district building pool and deterministic candidate ranking.
##
## The checklist from the prompt, one test each:
##   * pool entries pin template-wide, variant and colorway choices and survive save/load;
##   * allowed ids filter the candidate set and stale ids are reported, never used;
##   * strict rules reject a lot even when the caller passes acknowledgements;
##   * the 7.5 m side-access turning apron fails below the threshold;
##   * repeat seeds reproduce an identical rank; nearby designs change the order;
##   * a singleton candidate still places, and an empty or stale pool is a stable idle;
##   * protected and occupied parcels are untouched;
##   * the shipped designs use their rendered body and site envelope (BC5 fix).
## Most geometry is synthetic and axis-aligned so every expected number is exact.
## The last tests load the three shipped `.tres` templates by explicit path; the
## creator-folder catalog scan stays a BC6.1 handoff.

const SEED := 4242
const NO_SETBACK := {"setback_m": 0.0}
const SHIPPED_TEMPLATE_DIR := "res://assets/blueprints/creator"
const RECT_TOLERANCE := 0.01

var _ids_before: Dictionary = {}


## The approved BC4.3 facade is a static class, so a test passes an object with the
## same method. This is the BC6.2 late-bound provider shape, exactly.
class FakeTemplateLibrary extends RefCounted:
	var designs: Dictionary = {} ## "template:variant:colorway" -> BuildingBlueprint

	func resolve_template(
		template_id: StringName,
		variant_id: StringName,
		colorway_id: StringName
	) -> Dictionary:
		var key := "%s:%s:%s" % [String(template_id), String(variant_id), String(colorway_id)]
		if not designs.has(key):
			return {"ok": false, "reason_code": &"template_missing", "blueprint": null}
		return {
			"ok": true,
			"blueprint": designs[key],
			"template_id": template_id,
			"variant_id": variant_id,
			"colorway_id": colorway_id,
			"shell_cents": 1_250_000,
		}


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	_ids_before = Ids.snapshot()
	CommandStack.clear()
	GridManager.reset()


func _finish(managers: Array = []) -> void:
	for node in managers:
		if node is Node:
			_dispose(node as Node)
	Ids.restore(_ids_before)


func _make_manager() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _parcel(
	manager: ParcelManager,
	polygon: PackedVector2Array,
	zone_value: int = 0,
	parcel_id: String = "lot_a"
) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(parcel_id)
	parcel.zone = zone_value as ZoneParcel.Zone
	if not parcel.assign_polygon(polygon, 0.0):
		return null
	if not manager.add_parcel(parcel):
		return null
	return parcel


## A pool with (template, variant, colorway) triples. Empty strings mean "any".
func _pool(entries: Array, seed: int = SEED) -> DistrictBuildingPool:
	var pool := DistrictBuildingPool.new()
	pool.set_seed(seed)
	for row in entries:
		var triple: Array = row
		var result := pool.add_entry(
			StringName(str(triple[0])),
			StringName(str(triple[1])) if triple.size() > 1 else &"",
			StringName(str(triple[2])) if triple.size() > 2 else &""
		)
		if not bool(result.get("ok", false)):
			push_error("test pool entry refused: %s" % str(result))
	return pool


func _candidate(
	tid: String,
	vid: String,
	cid: String,
	width: float,
	depth: float,
	extra: Dictionary = {}
) -> Dictionary:
	var half_width := width * 0.5
	var half_depth := depth * 0.5
	var footprint := PackedVector2Array([
		Vector2(-half_width, -half_depth),
		Vector2(half_width, -half_depth),
		Vector2(half_width, half_depth),
		Vector2(-half_width, half_depth),
	])
	var row := {
		"key": DistrictBuildingGrowthPolicy.design_key(StringName(tid), StringName(vid), StringName(cid)),
		"template_id": StringName(tid),
		"variant_id": StringName(vid),
		"colorway_id": StringName(cid),
		"family": StringName(tid),
		"use_tag": &"residential",
		"height_m": 8.0,
		"footprint": footprint,
	}
	for key in extra.keys():
		row[key] = extra[key]
	return row


func _context(candidates: Array, rules: Dictionary = NO_SETBACK, extra: Dictionary = {}) -> Dictionary:
	var context := {"seed": SEED, "candidates": candidates, "rules": rules}
	for key in extra.keys():
		context[key] = extra[key]
	return context


func _step_for(plan: Dictionary, parcel_id: String) -> Dictionary:
	var wanted := StringName(parcel_id)
	var steps: Variant = plan.get("steps", [])
	if steps is Array:
		for step in steps as Array:
			if step is Dictionary and StringName(str((step as Dictionary).get("parcel_id", ""))) == wanted:
				return step as Dictionary
	return {}


func _chosen_keys(plan: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var steps: Variant = plan.get("steps", [])
	if steps is Array:
		for step in steps as Array:
			if step is Dictionary and StringName(str((step as Dictionary).get("reason", ""))) == DistrictBuildingGrowthPolicy.REASON_CHOSEN:
				out.append(str((step as Dictionary).get("design_key", "")))
	return out


func _stale_codes(plan: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var rows: Variant = plan.get("stale_entries", [])
	if rows is Array:
		for row in rows as Array:
			if row is Dictionary:
				out.append(str((row as Dictionary).get("reason_code", "")))
	out.sort()
	return out


func _codes(strict: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var rows: Variant = strict.get("codes", [])
	if rows is Array:
		for code in rows as Array:
			out.append(str(code))
	out.sort()
	return out


# --- pool persistence -------------------------------------------------------

func test_pool_persists_template_variant_and_colorway_pins() -> void:
	_begin()
	var manager := _make_manager()
	var pool := manager.get_building_pool()
	var template_result := pool.add_entry(&"tmpl_a")
	var variant_result := pool.add_entry(&"tmpl_a", &"var_2")
	var colorway_result := pool.add_entry(&"tmpl_b", &"", &"cw_1")
	check_true(bool(template_result.get("ok", false)), "template-wide pin accepted")
	check_true(bool(variant_result.get("ok", false)), "variant pin accepted")
	check_true(bool(colorway_result.get("ok", false)), "colorway pin accepted")
	check_eq(pool.get_count(), 3, "three pins")
	var template_entry_id := StringName(str((template_result.get("entry", {}) as Dictionary).get("id", "")))
	var variant_entry_id := StringName(str((variant_result.get("entry", {}) as Dictionary).get("id", "")))
	var colorway_entry_id := StringName(str((colorway_result.get("entry", {}) as Dictionary).get("id", "")))
	check_false(bool(pool.add_entry(&"tmpl_a", &"var_2").get("ok", false)), "a duplicate pin is refused")
	check_false(bool(pool.add_entry(&"").get("ok", false)), "an empty template id is refused")
	manager.set_growth_seed(20261210)

	var state := manager.save_state()
	check_eq(int(state.get("save_version", 0)), 2, "the parcel section stays v2")
	check_true(state.has("district_pool"), "the section carries the pool")
	var pool_state: Variant = state.get("district_pool", {})
	check_true(pool_state is Dictionary, "the pool is a dictionary")
	if pool_state is Dictionary:
		check_eq(int((pool_state as Dictionary).get("version", 0)), 1, "the pool has its own version")
		check_eq(int((pool_state as Dictionary).get("seed", 0)), 20261210, "the seed is in the pool")

	var loaded := _make_manager()
	check_eq(loaded.load_state(state), OK, "load accepts the section")
	var restored := loaded.get_building_pool()
	check_eq(restored.get_count(), 3, "three pins restored")
	check_eq(restored.get_seed(), 20261210, "the growth seed survives")
	check_true(DistrictBuildingPool.entry_allows(restored.get_entry(template_entry_id), &"tmpl_a", &"var_9", &"cw_9"), "template-wide allows another variant")
	check_true(DistrictBuildingPool.entry_allows(restored.get_entry(variant_entry_id), &"tmpl_a", &"var_2", &"cw_9"), "variant pin allows any colorway")
	check_false(DistrictBuildingPool.entry_allows(restored.get_entry(variant_entry_id), &"tmpl_a", &"var_3", &"cw_9"), "variant pin excludes other variants")
	check_true(DistrictBuildingPool.entry_allows(restored.get_entry(colorway_entry_id), &"tmpl_b", &"var_1", &"cw_1"), "the raw id rule allows any variant with the colourway")
	check_false(DistrictBuildingPool.entry_allows(restored.get_entry(colorway_entry_id), &"tmpl_b", &"var_1", &"cw_2"), "colorway pin excludes other colorways")
	check_eq(loaded.save_state(), state, "save -> load -> save is unchanged")

	# A Wave 4 section: no pool key. The pool is empty, not broken.
	var legacy := {"save_version": 2, "parcels": []}
	check_eq(loaded.load_state(legacy), OK, "a section without a pool loads")
	check_true(loaded.get_building_pool().is_empty(), "an old save means an empty pool")
	check_eq(loaded.get_growth_seed(), 0, "and no seed")
	check_false(loaded.save_state().has("district_pool"), "an empty pool writes no key")

	# A hand-edited pool: a newer version, a non-array row, a bad row and a good row.
	var hand_edited := {
		"save_version": 2,
		"parcels": [],
		"district_pool": {
			"version": 9,
			"seed": 7,
			"entries": [42, {"template_id": ""}, {"id": "pool_x", "template_id": "tmpl_c"}],
		},
	}
	check_eq(loaded.load_state(hand_edited), OK, "a malformed pool does not fail the load")
	check_eq(loaded.get_building_pool().get_count(), 1, "only the valid row loads")
	check_eq(loaded.get_growth_seed(), 7, "the seed still loads")
	var restored_row := loaded.get_building_pool().get_entry(&"pool_x")
	check_eq(str(restored_row.get("scope", "")), "template", "a template row derives its scope")
	_finish([manager, loaded])


func test_the_library_facade_resolves_variants_and_colorways() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	var library := FakeTemplateLibrary.new()
	library.designs["tmpl_lib:var_1:cw_1"] = _blueprint(10.0, 10.0)
	library.designs["tmpl_lib:var_2:cw_1"] = _blueprint(12.0, 8.0)
	var row := {
		"template_id": "tmpl_lib",
		"variants": [{"variant_id": "var_1"}, {"variant_id": "var_2"}],
		"colorways": [{"colorway_id": "cw_1"}],
		"selected": {"variant_id": "var_1", "colorway_id": "cw_1"},
	}
	var plan := DistrictBuildingGrowthPolicy.plan(
		_pool([["tmpl_lib", "", ""]]),
		manager.get_parcels(),
		{"seed": SEED, "rules": NO_SETBACK, "library": [row], "resolver": library}
	)
	check_eq(plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "the facade resolves a library design")
	check_eq(int(plan["resolved"]), 2, "a template-wide pin expands to both variants")
	check_eq(_stale_codes(plan).size(), 0, "no pin is stale")
	var step := _step_for(plan, "lot_a")
	check_true(step.get("blueprint", null) is BuildingBlueprint, "the resolved blueprint rides the step")
	check_eq(int(step.get("shell_cents", 0)), 1_250_000, "the integer-cent shell price rides the step")
	check_true(str(step.get("design_key", "")).begins_with("tmpl_lib:var_"), "the chosen design is a library variant")
	_finish([manager])


func test_parcel_manager_exposes_the_pool_and_seed() -> void:
	_begin()
	var manager := _make_manager()
	check_true(manager.get_building_pool() != null, "a manager always has a pool object")
	check_true(manager.get_building_pool().is_empty(), "it starts empty")
	manager.set_growth_seed(-99)
	check_eq(manager.get_growth_seed(), -99, "a negative seed is kept verbatim")
	var replacement := DistrictBuildingPool.new()
	replacement.set_seed(5)
	var added := replacement.add_entry(&"tmpl_z")
	var entry_id := StringName(str((added.get("entry", {}) as Dictionary).get("id", "")))
	manager.set_building_pool(replacement)
	check_eq(manager.get_building_pool(), replacement, "the district keeps the supplied object")
	check_true(replacement.set_entry_enabled(entry_id, false), "an entry can be disabled")
	check_false(DistrictBuildingPool.all_allows(replacement, &"tmpl_z", &"var_1", &"cw_1"), "a disabled entry allows nothing")
	check_true(replacement.remove_entry(entry_id), "an entry can be removed")
	check_false(replacement.remove_entry(entry_id), "removing it twice is refused")
	check_true(replacement.is_empty(), "the pool is empty again")
	manager.set_building_pool(null)
	check_true(manager.get_building_pool().is_empty(), "null empties the pool")
	check_eq(manager.get_growth_seed(), 0, "and clears the seed")
	_finish([manager])


# --- allowed ids ------------------------------------------------------------

func test_allowed_ids_filter_the_candidate_set() -> void:
	_begin()
	var first := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0)
	var second := _candidate("tmpl_a", "var_2", "cw_1", 10.0, 10.0)
	var other := _candidate("tmpl_b", "var_1", "cw_1", 10.0, 10.0)
	var candidates: Array[Dictionary] = []
	for raw in [first, second, other]:
		var normalized := DistrictBuildingGrowthPolicy.normalize_candidate(raw as Dictionary)
		check_false(normalized.is_empty(), "a supplied candidate normalises")
		candidates.append(normalized)

	var variant_pool := _pool([["tmpl_a", "var_2", ""]])
	var allowed := DistrictBuildingGrowthPolicy.allowed_candidates(variant_pool, candidates)
	check_eq(allowed.size(), 1, "a variant pin allows one design")
	if allowed.size() == 1:
		check_eq(str(allowed[0]["key"]), "tmpl_a:var_2:cw_1", "and it is the pinned variant")

	var template_pool := _pool([["tmpl_a", "", ""]])
	check_eq(DistrictBuildingGrowthPolicy.allowed_candidates(template_pool, candidates).size(), 2, "a template pin allows both variants")

	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	var plan := DistrictBuildingGrowthPolicy.plan(variant_pool, manager.get_parcels(), _context([first, second, other]))
	check_eq(plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "the pool can place")
	check_eq(_chosen_keys(plan), ["tmpl_a:var_2:cw_1"], "only the allowed id is chosen")
	_finish([manager])


# --- strict policy ----------------------------------------------------------

func test_strict_rules_never_accept_an_acknowledged_case() -> void:
	_begin()
	var manager := _make_manager()
	# A commercial lot cannot take a residential shell, and the shell is over height.
	_parcel(manager, _rect(0, 0, 40, 30), int(ZoneParcel.Zone.COMMERCIAL), "lot_a")
	var candidate := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0)
	var context := _context(
		[candidate],
		{"setback_m": 0.0, "max_height_m": 5.0},
		{"acknowledged": [&"zone_mismatch", &"height_limit"]}
	)
	var plan := DistrictBuildingGrowthPolicy.plan(_pool([["tmpl_a", "", ""]]), manager.get_parcels(), context)
	var step := _step_for(plan, "lot_a")
	check_eq(plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED, "the strict lot is refused")
	check_eq(step.get("reason", &""), DistrictBuildingGrowthPolicy.REASON_NO_FIT, "the step says no fit")
	var strict: Dictionary = step.get("strict", {})
	check_false(bool(strict.get("eligible", true)), "the candidate is not eligible")
	var codes := _codes(strict)
	check_true(codes.has("zone_mismatch"), "the zone mismatch is reported")
	check_true(codes.has("height_limit"), "the height limit is reported")
	check_true(str(strict.get("reason_text", "")).length() > 0, "a player-readable reason is attached")

	# The same evidence through the policy directly: growth erases acknowledgements.
	var shell := PackedVector2Array([
		Vector2(5, 5), Vector2(15, 5), Vector2(15, 15), Vector2(5, 15),
	])
	var policy_result := BuildingLotPolicy.evaluate_for_growth(
		[shell],
		PackedVector2Array(),
		manager.get_parcel(&"lot_a"),
		{"use_tag": &"residential", "height_m": 8.0, "road_half_width_m": 3.0, "acknowledged": [&"zone_mismatch", &"height_limit"]}
	)
	check_false(bool(policy_result.get("eligible", true)), "evaluate_for_growth ignores the acknowledgements")
	_finish([manager])


func test_setback_shrinks_the_buildable_lot() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	var deep := _candidate("tmpl_a", "var_1", "cw_1", 18.0, 18.0)
	var pool := _pool([["tmpl_a", "", ""]])

	var strict_plan := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([deep], {"setback_m": 3.0}))
	var strict_step := _step_for(strict_plan, "lot_a")
	check_eq(strict_step.get("reason", &""), DistrictBuildingGrowthPolicy.REASON_SETBACK, "an 18 m shell cannot fit the 3 m setback")
	check_eq(strict_plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED, "the lot is refused")

	var open_plan := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([deep]))
	check_eq(open_plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "without the setback it fits")

	var shallow := _candidate("tmpl_a", "var_2", "cw_1", 12.0, 12.0)
	var fit_plan := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([shallow], {"setback_m": 3.0}))
	check_eq(fit_plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "a 12 m shell fits the same setback")
	_finish([manager])


# --- side access and hardscape ---------------------------------------------

func test_side_access_needs_the_seven_point_five_metre_turning_apron() -> void:
	_begin()
	check_almost(DistrictBuildingGrowthPolicy.required_turning_depth_m(), 7.5, 0.0001, "the rule is 7.5 m")
	var candidate := _candidate(
		"tmpl_a", "var_1", "cw_1", 10.0, 10.0,
		{"side_access": true, "turning_depth_m": 7.5, "apron_width_m": 3.0}
	)
	var pool := _pool([["tmpl_a", "", ""]])

	# A 12 m deep strip: the short sides have no room, so only the 7 m x clearance counts.
	var tight := _make_manager()
	_parcel(tight, _rect(0, 0, 17.0, 12.0), 0, "lot_a")
	var tight_plan := DistrictBuildingGrowthPolicy.plan(pool, tight.get_parcels(), _context([candidate]))
	var tight_step := _step_for(tight_plan, "lot_a")
	check_eq(tight_plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED, "a 7 m apron is refused")
	check_eq(tight_step.get("reason", &""), DistrictBuildingGrowthPolicy.REASON_TURNING_CLEARANCE, "the reason is the turning apron")
	check_true(_codes(tight_step.get("strict", {})).has("turning_clearance"), "the strict issue names the turning apron")
	check_true((tight_step.get("apron_polygon", PackedVector2Array()) as PackedVector2Array).is_empty(), "a refused lot gets no apron")

	# Candidate data cannot lower the rule: 4 m is still a 7.5 m requirement.
	var overridden := _candidate(
		"tmpl_a", "var_3", "cw_1", 10.0, 10.0,
		{"side_access": true, "turning_depth_m": 4.0, "apron_width_m": 3.0}
	)
	var normalised_override := DistrictBuildingGrowthPolicy.normalize_candidate(overridden)
	check_almost(float(normalised_override.get("turning_depth_m", 0.0)), 7.5, 0.0001, "the 7.5 m rule clamps a smaller request")
	var override_plan := DistrictBuildingGrowthPolicy.plan(pool, tight.get_parcels(), _context([overridden]))
	check_eq(override_plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED, "a 4 m request still fails the 17 m lot")
	check_eq(_step_for(override_plan, "lot_a").get("reason", &""), DistrictBuildingGrowthPolicy.REASON_TURNING_CLEARANCE, "and the reason is still the turning apron")

	# A 9.5 m shell + 7.5 m of yard in a 17 m lot: exactly the threshold. The lot
	# stays on the 1 m parcel snap, so 17 is stored as 17.
	var exact_candidate := _candidate(
		"tmpl_a", "var_2", "cw_1", 9.5, 10.0,
		{"side_access": true, "turning_depth_m": 7.5, "apron_width_m": 3.0}
	)
	var exact := _make_manager()
	_parcel(exact, _rect(0, 0, 17, 12), 0, "lot_a")
	var exact_plan := DistrictBuildingGrowthPolicy.plan(pool, exact.get_parcels(), _context([exact_candidate]))
	var exact_step := _step_for(exact_plan, "lot_a")
	check_eq(exact_plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "a 7.5 m apron is allowed")
	check_almost(float(exact_step.get("apron_depth_m", 0.0)), 7.5, 0.05, "the achieved apron depth is 7.5 m")
	var apron: Variant = exact_step.get("apron_polygon", PackedVector2Array())
	check_true(apron is PackedVector2Array and (apron as PackedVector2Array).size() == 4, "the apron is a four-point site polygon")
	var site: Variant = exact_step.get("site_polygon", PackedVector2Array())
	check_true(site is PackedVector2Array and (site as PackedVector2Array).size() >= 3, "the apron becomes the site work")
	_finish([tight, exact])


func test_hardscape_must_fit_inside_the_lot() -> void:
	_begin()
	var pad := PackedVector2Array([
		Vector2(-3, 5), Vector2(3, 5), Vector2(3, 11), Vector2(-3, 11),
	])
	var candidate := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0, {"hardscape": pad})
	var pool := _pool([["tmpl_a", "", ""]])

	# Every rotation needs 16 m on one axis (10 m shell + 6 m pad); this lot has 15 x 13.
	var shallow := _make_manager()
	_parcel(shallow, _rect(0, 0, 15, 13), 0, "lot_a")
	var shallow_plan := DistrictBuildingGrowthPolicy.plan(pool, shallow.get_parcels(), _context([candidate]))
	var shallow_step := _step_for(shallow_plan, "lot_a")
	check_eq(shallow_plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED, "a 6 m pad on a 15 x 13 m lot is refused")
	check_eq(shallow_step.get("reason", &""), DistrictBuildingGrowthPolicy.REASON_HARDSCAPE_FIT, "the reason is the hardscape")

	var deep := _make_manager()
	_parcel(deep, _rect(0, 0, 20, 20), 0, "lot_a")
	var deep_plan := DistrictBuildingGrowthPolicy.plan(pool, deep.get_parcels(), _context([candidate]))
	var deep_step := _step_for(deep_plan, "lot_a")
	check_eq(deep_plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "the same pad fits a 20 x 20 m lot")
	check_eq(String(deep_step.get("reason", &"")), "chosen", "the design is chosen")
	_finish([shallow, deep])


# --- rotation ---------------------------------------------------------------

func test_rotated_extents_fit_only_when_rotated() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 12, 26), 0, "lot_a")
	var long_shell := _candidate("tmpl_a", "var_1", "cw_1", 24.0, 8.0)
	var pool := _pool([["tmpl_a", "", ""]])

	var rotated_plan := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([long_shell]))
	var rotated_step := _step_for(rotated_plan, "lot_a")
	check_eq(rotated_plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "the long shell fits the narrow lot")
	check_almost(float(rotated_step.get("rotation_deg", 0.0)), 90.0, 0.001, "it is turned 90 degrees")

	var fixed_plan := DistrictBuildingGrowthPolicy.plan(
		pool,
		manager.get_parcels(),
		_context([long_shell], NO_SETBACK, {"rotations_deg": [0.0]})
	)
	check_eq(fixed_plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED, "with rotation disabled it does not fit")
	check_eq(_step_for(fixed_plan, "lot_a").get("reason", &""), DistrictBuildingGrowthPolicy.REASON_NO_FIT, "the reason is no fit")
	_finish([manager])


# --- determinism and variation ---------------------------------------------

func test_repeat_seeds_reproduce_an_identical_rank() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	_parcel(manager, _rect(40, 0, 30, 20), 0, "lot_b")
	var first := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0)
	var second := _candidate("tmpl_b", "var_1", "cw_1", 10.0, 10.0)
	var pool := _pool([["tmpl_a", "", ""], ["tmpl_b", "", ""]])
	var context := _context([first, second])

	var run_one := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), context)
	var run_two := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), context)
	check_eq(run_one["steps"], run_two["steps"], "the same seed reproduces every step")
	check_eq(_chosen_keys(run_one), _chosen_keys(run_two), "the same seed reproduces the chosen designs")

	var ranked_one := DistrictBuildingGrowthPolicy.rank(pool, manager.get_parcel(&"lot_a"), _normalised([first, second]), context)
	var ranked_two := DistrictBuildingGrowthPolicy.rank(pool, manager.get_parcel(&"lot_a"), _normalised([first, second]), context)
	check_eq(ranked_one[0]["key"], ranked_two[0]["key"], "rank() is repeatable")
	check_eq(ranked_one.size(), 2, "both candidates are ranked")

	var other_seed := context.duplicate()
	other_seed["seed"] = SEED + 1
	var run_three := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), other_seed)
	var run_four := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), other_seed)
	check_eq(run_three["steps"], run_four["steps"], "a different seed is equally repeatable")
	_finish([manager])


func test_nearby_designs_change_the_order() -> void:
	_begin()
	var manager := _make_manager()
	var lot_a := _parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	_parcel(manager, _rect(32, 0, 30, 20), 0, "lot_b")
	var first := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0)
	var second := _candidate("tmpl_b", "var_1", "cw_1", 10.0, 10.0)
	var pool := _pool([["tmpl_a", "", ""], ["tmpl_b", "", ""]])

	var baseline := DistrictBuildingGrowthPolicy.plan(pool, [manager.get_parcel(&"lot_b")], _context([first, second]))
	var baseline_key := str(baseline["steps"][0].get("design_key", ""))
	check_true(not baseline_key.is_empty(), "the baseline picks one of the two designs")
	var other_key := "tmpl_b:var_1:cw_1" if baseline_key.begins_with("tmpl_a") else "tmpl_a:var_1:cw_1"

	# The neighbour is a protected manual lot: it is not replanned, but its design is
	# inside the three adjacent lot steps and must penalise the same design.
	lot_a.assign_building(&"bld_manual", true)
	var nearby := _context([first, second], NO_SETBACK, {"used_designs": {"lot_a": baseline_key}})
	var flipped := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), nearby)
	check_eq(str(_step_for(flipped, "lot_b").get("design_key", "")), other_key, "the design used next door is penalised")
	var ranked := DistrictBuildingGrowthPolicy.rank(
		pool,
		manager.get_parcel(&"lot_b"),
		_normalised([first, second]),
		_context(
			[first, second],
			NO_SETBACK,
			{
				"used_designs": {"lot_a": {"key": baseline_key, "family": baseline_key.get_slice(":", 0)}},
				"all_parcels": manager.get_parcels(),
			}
		)
	)
	check_eq(str(ranked[0]["key"]), other_key, "and rank() orders it first")
	if ranked.size() == 2:
		var used_index := 1 if str(ranked[0]["key"]) != baseline_key else 0
		check_eq(int(ranked[used_index]["penalty"]), DistrictBuildingGrowthPolicy.EXACT_DESIGN_PENALTY, "the used design carries the exact penalty")
	_finish([manager])


# --- sparse and stale pools -------------------------------------------------

func test_a_singleton_candidate_still_places() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	_parcel(manager, _rect(40, 0, 30, 20), 0, "lot_b")
	_parcel(manager, _rect(80, 0, 30, 20), 0, "lot_c")
	var only := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0)
	var pool := _pool([["tmpl_a", "", ""]])
	manager.set_building_pool(pool)

	var plan := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([only]))
	check_eq(plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "one design is enough")
	check_eq(int(plan["chosen"]), 3, "it places on every vacant lot")
	check_eq(plan["fallback"], DistrictBuildingGrowthPolicy.FALLBACK_REPEAT, "a sparse pool repeats deterministically")
	check_eq(_chosen_keys(plan).size(), 3, "three chosen steps")
	for key in _chosen_keys(plan):
		check_eq(key, "tmpl_a:var_1:cw_1", "every step uses the only design")

	var via_district := DistrictBuildingGrowthPolicy.plan_for_district(
		manager, {"candidates": [only], "rules": NO_SETBACK}
	)
	check_eq(via_district["seed"], SEED, "plan_for_district reads the district seed")
	check_eq(int(via_district["chosen"]), 3, "the district convenience call plans the same lots")
	_finish([manager])


func test_stale_or_removed_ids_are_reported_never_used() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	var candidate := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0)
	var context := _context([candidate])

	var mixed := _pool([["tmpl_a", "", ""], ["tmpl_gone", "", ""], ["tmpl_a", "var_9", ""], ["tmpl_a", "var_1", "cw_9"]])
	var mixed_plan := DistrictBuildingGrowthPolicy.plan(mixed, manager.get_parcels(), context)
	check_eq(mixed_plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED, "a live pin still places")
	check_eq(_chosen_keys(mixed_plan), ["tmpl_a:var_1:cw_1"], "a stale pin never resolves to another design")
	var stale_codes := _stale_codes(mixed_plan)
	check_eq(stale_codes.size(), 3, "three stale pins are reported")
	check_true(stale_codes.has("template_missing"), "a removed template is named")
	check_true(stale_codes.has("variant_missing"), "a removed variant is named")
	check_true(stale_codes.has("colorway_missing"), "a removed colorway is named")

	var all_stale := _pool([["tmpl_gone", "", ""]])
	var idle := DistrictBuildingGrowthPolicy.plan(all_stale, manager.get_parcels(), context)
	check_eq(idle["status"], DistrictBuildingGrowthPolicy.STATUS_IDLE, "an all-stale pool is idle")
	check_eq(idle["idle_reason"], DistrictBuildingGrowthPolicy.IDLE_ALL_IDS_STALE, "the idle reason names the stale pool")
	check_eq(idle["fallback"], DistrictBuildingGrowthPolicy.FALLBACK_IDLE, "the fallback is a stable idle")
	check_eq(_chosen_keys(idle).size(), 0, "nothing is placed")
	_finish([manager])


func test_an_empty_pool_or_missing_provider_is_a_stable_idle() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	var revision := manager.get_revision()

	var empty := DistrictBuildingGrowthPolicy.plan(DistrictBuildingPool.new(), manager.get_parcels(), {})
	check_eq(empty["status"], DistrictBuildingGrowthPolicy.STATUS_IDLE, "an empty pool is idle")
	check_eq(empty["idle_reason"], DistrictBuildingGrowthPolicy.IDLE_EMPTY_POOL, "the reason is empty_pool")
	check_eq(empty["fallback"], DistrictBuildingGrowthPolicy.FALLBACK_IDLE, "the fallback is idle")
	check_false(bool(empty["ok"]), "an idle plan is not ok")
	check_eq(empty["steps"].size(), 0, "no steps are invented")

	var pool := _pool([["tmpl_a", "", ""]])
	pool.set_seed(SEED)
	var missing := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), {"seed": SEED})
	check_eq(missing["status"], DistrictBuildingGrowthPolicy.STATUS_IDLE, "a missing provider is idle")
	check_eq(missing["idle_reason"], DistrictBuildingGrowthPolicy.IDLE_PROVIDER_MISSING, "the reason is provider_missing")
	check_eq(manager.get_revision(), revision, "no idle plan mutates the district")

	# A disabled pool with no candidate source is "nothing to build", not "stale ids".
	var disabled := _pool([["tmpl_a", "", ""]])
	var disabled_id := StringName(str((disabled.get_entries()[0] as Dictionary).get("id", "")))
	disabled.set_entry_enabled(disabled_id, false)
	var none := DistrictBuildingGrowthPolicy.plan(disabled, manager.get_parcels(), {"seed": SEED, "candidates": []})
	check_eq(none["status"], DistrictBuildingGrowthPolicy.STATUS_IDLE, "no designs is idle")
	check_eq(none["idle_reason"], DistrictBuildingGrowthPolicy.IDLE_NO_CANDIDATES, "the reason is no_candidates")
	_finish([manager])


# --- protection -------------------------------------------------------------

func test_protected_and_occupied_parcels_are_untouched() -> void:
	_begin()
	var manager := _make_manager()
	var locked := _parcel(manager, _rect(0, 0, 30, 20), 0, "lot_locked")
	locked.assign_building(&"bld_manual", true)
	var protected_only := _parcel(manager, _rect(40, 0, 30, 20), 0, "lot_protected")
	protected_only.assign_building(&"bld_manual_b", true)
	protected_only.set_locked(false) # inconsistent data: the protected id must still win
	var occupied := _parcel(manager, _rect(80, 0, 30, 20), 0, "lot_occupied")
	occupied.assign_building(&"bld_auto", false)
	_parcel(manager, _rect(120, 0, 30, 20), 0, "lot_free")
	var revision := manager.get_revision()
	var candidate := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0)
	var pool := _pool([["tmpl_a", "", ""]])

	var plan := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([candidate]))
	check_eq(int(plan["chosen"]), 1, "only the free lot is chosen")
	check_eq(_chosen_keys(plan).size(), 1, "one chosen step")
	check_eq(_step_for(plan, "lot_free").get("reason", &""), DistrictBuildingGrowthPolicy.REASON_CHOSEN, "the free lot is chosen")
	check_eq(_step_for(plan, "lot_locked").get("reason", &""), DistrictBuildingGrowthPolicy.REASON_PROTECTED, "a locked lot is protected")
	check_eq(_step_for(plan, "lot_protected").get("reason", &""), DistrictBuildingGrowthPolicy.REASON_PROTECTED, "a protected building keeps the lock")
	check_eq(_step_for(plan, "lot_occupied").get("reason", &""), DistrictBuildingGrowthPolicy.REASON_OCCUPIED, "an occupied lot is skipped")
	check_eq(manager.get_revision(), revision, "the plan changed nothing")
	check_eq(manager.get_buildings_for(&"lot_locked"), [&"bld_manual"], "the manual building stays associated")
	check_true(manager.is_parcel_locked(&"lot_locked"), "the manual lock survives")
	_finish([manager])


func test_a_stale_target_is_skipped() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	_parcel(manager, _rect(40, 0, 30, 20), 0, "lot_b")
	var candidate := _candidate("tmpl_a", "var_1", "cw_1", 10.0, 10.0)
	var plan := DistrictBuildingGrowthPolicy.plan(
		_pool([["tmpl_a", "", ""]]),
		manager.get_parcels(),
		_context([candidate], NO_SETBACK, {"stale_parcel_ids": ["lot_a"]})
	)
	check_eq(_step_for(plan, "lot_a").get("reason", &""), DistrictBuildingGrowthPolicy.REASON_STALE_TARGET, "a stale target is refused")
	check_eq(_step_for(plan, "lot_b").get("reason", &""), DistrictBuildingGrowthPolicy.REASON_CHOSEN, "the other lot still places")
	check_eq(int(plan["chosen"]), 1, "one placement")
	_finish([manager])


# --- shipped resources -------------------------------------------------------


func test_a_colorway_pin_is_scoped_to_the_selected_variant() -> void:
	_begin()
	var store := _shipped("stock_corner_storefront")
	if store == null:
		_finish()
		return
	var pool := _pool([["tmpl_corner_storefront", "", "cw_store_metal"]])
	var rows: Array[Dictionary] = []
	for variant_id in ["var_store_render", "var_store_brick_custom"]:
		var candidate := DistrictBuildingGrowthPolicy.normalize_candidate({
			"template_id": "tmpl_corner_storefront",
			"variant_id": variant_id,
			"colorway_id": "cw_store_metal",
			"blueprint": store,
		})
		check_false(candidate.is_empty(), "the %s colourway row normalises" % variant_id)
		if not candidate.is_empty():
			rows.append(candidate)
	check_eq(rows.size(), 2, "both store variants carry the same colourway")
	if rows.size() == 2:
		check_eq(str(rows[0].get("selected_variant_id", "")), "var_store_render",
			"the blueprint publishes its selected variant")
		check_eq(str(rows[1].get("selected_variant_id", "")), "var_store_render",
			"and every row keeps that selection")
	var allowed := DistrictBuildingGrowthPolicy.allowed_candidates(pool, rows)
	check_eq(allowed.size(), 1, "a colourway pin allows one variant, not every variant that shares it")
	if allowed.size() == 1:
		check_eq(str(allowed[0].get("key", "")), "tmpl_corner_storefront:var_store_render:cw_store_metal",
			"the selected variant is the allowed one")

	var entry := pool.get_entries()[0]
	check_true(
		DistrictBuildingPool.entry_allows(entry, &"tmpl_corner_storefront", &"var_store_brick_custom", &"cw_store_metal"),
		"the raw id rule still sees the shared colourway"
	)
	check_false(
		DistrictBuildingPool.entry_allows_design(entry, &"tmpl_corner_storefront", &"var_store_brick_custom", &"cw_store_metal", &"var_store_render"),
		"the selected-variant rule refuses the other variant"
	)
	check_true(
		DistrictBuildingPool.entry_allows_design(entry, &"tmpl_corner_storefront", &"var_store_render", &"cw_store_metal", &"var_store_render"),
		"and allows the selected variant"
	)

	# A caller-supplied path with no blueprint: the library row still names the
	# selection, so the pin stays variant-scoped.
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 34, 28), -1, "lot_store")
	var synthetic: Array[Dictionary] = [
		_candidate("tmpl_corner_storefront", "var_store_render", "cw_store_metal", 16.0, 14.0, {"use_tag": &"commercial"}),
		_candidate("tmpl_corner_storefront", "var_store_brick_custom", "cw_store_metal", 16.0, 14.0, {"use_tag": &"commercial"}),
	]
	var library_rows := [{
		"template_id": "tmpl_corner_storefront",
		"selected": {"variant_id": "var_store_render", "colorway_id": "cw_store_brick"},
	}]
	var plan := DistrictBuildingGrowthPolicy.plan(
		pool, manager.get_parcels(), _context(synthetic, NO_SETBACK, {"library": library_rows})
	)
	check_eq(_chosen_keys(plan), ["tmpl_corner_storefront:var_store_render:cw_store_metal"],
		"the library selection governs the supplied-candidate path")

	# An unknown selection is refused, never guessed from the candidate itself.
	var blind := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context(synthetic))
	check_eq(blind["status"], DistrictBuildingGrowthPolicy.STATUS_IDLE,
		"a colourway pin with no known selected variant is idle")
	check_eq(_stale_codes(blind), ["variant_missing"], "and it names the missing selection")

	# A resolved variant blueprint stamps the *requested* variant into its record.
	# The library row is still the authority on the template's selection.
	var resolved := BlueprintLibrary.resolve_variant(store, &"var_store_brick_custom", &"cw_store_metal")
	check_true(bool(resolved.get("ok", false)), "the brick store variant resolves from a blueprint in hand")
	var brick_value: Variant = resolved.get("blueprint", null)
	if brick_value is BuildingBlueprint:
		var brick_blueprint := brick_value as BuildingBlueprint
		var leaf := DistrictBuildingGrowthPolicy.normalize_candidate({
			"template_id": "tmpl_corner_storefront",
			"variant_id": "var_store_brick_custom",
			"colorway_id": "cw_store_metal",
			"blueprint": brick_blueprint,
		})
		check_eq(str(leaf.get("selected_variant_id", "")), "var_store_brick_custom",
			"the resolved blueprint records the requested variant as its selection")
		check_eq(DistrictBuildingGrowthPolicy.allowed_candidates(pool, [leaf]).size(), 1,
			"with no library row the resolved variant is allowed by its own selection")
		var selection_rows := [{
			"template_id": "tmpl_corner_storefront",
			"selected": {"variant_id": "var_store_render"},
		}]
		var scoped := DistrictBuildingGrowthPolicy.plan(
			pool,
			manager.get_parcels(),
			_context([{
				"template_id": "tmpl_corner_storefront",
				"variant_id": "var_store_brick_custom",
				"colorway_id": "cw_store_metal",
				"blueprint": brick_blueprint,
			}], NO_SETBACK, {"library": selection_rows})
		)
		check_eq(scoped["status"], DistrictBuildingGrowthPolicy.STATUS_IDLE,
			"the library row overrides the resolved variant's own stamp")
		check_eq(_stale_codes(scoped), ["variant_missing"],
			"the selected render variant is not in the candidate set")
	_finish([manager])


func test_the_shipped_tower_uses_its_rendered_body_and_site_envelope() -> void:
	_begin()
	var tower := _shipped("stock_highstreet_tower")
	if tower == null:
		_finish()
		return
	var floor_zero := tower.compute_footprint_polygon()
	var envelope := DistrictBuildingGrowthPolicy.body_envelope(tower)
	check_true(envelope.size() >= 3, "the tower has a body envelope")
	if envelope.size() >= 3:
		var floor_bounds := ZoneGeom.bounds(floor_zero)
		var body_bounds := ZoneGeom.bounds(envelope)
		check_true(body_bounds.size.x > floor_bounds.size.x + 8.0,
			"the plaza widens the plan outline past floor zero")
		check_true(body_bounds.size.x >= 33.0, "the outline covers the 33 m rendered body")
		check_true(body_bounds.end.x >= 21.0, "the plaza corner is inside the outline")
		_assert_rendered_inside_envelope(tower, "stock_highstreet_tower")

	var sites := DistrictBuildingGrowthPolicy.site_polygons_from_blueprint(tower)
	check_eq(sites.size(), 1, "the tower carries one driveway pad")
	if sites.size() == 1:
		var site_bounds := ZoneGeom.bounds(sites[0])
		check_almost(site_bounds.position.x, 14.0, 0.25, "the driveway starts 14 m out")
		check_almost(site_bounds.end.x, 18.0, 0.25, "and is 4 m wide")
		check_almost(site_bounds.end.y, 22.0, 0.25, "and reaches 22 m along the lot")

	# The bake accepts older site buckets too: a bare item array and a one-element
	# plan array. The growth envelope must see the same pad in every form.
	var store := _shipped("stock_corner_storefront")
	if store != null:
		var features: Dictionary = store.authoring.get("features", {})
		var site_value: Variant = features.get("site", null)
		if site_value is Dictionary:
			var site_plan: Dictionary = site_value
			var items: Variant = site_plan.get("items", [])
			var bare := store.duplicate_blueprint()
			var bare_features: Dictionary = bare.authoring.get("features", {})
			bare_features["site"] = (items as Array).duplicate(true)
			check_true(DistrictBuildingGrowthPolicy.site_polygons_from_blueprint(bare).size() >= 1,
				"a bare-array site bucket still yields its pad")
			var wrapped := store.duplicate_blueprint()
			var wrapped_features: Dictionary = wrapped.authoring.get("features", {})
			wrapped_features["site"] = [site_plan.duplicate(true)]
			check_true(DistrictBuildingGrowthPolicy.site_polygons_from_blueprint(wrapped).size() >= 1,
				"a one-element plan array still yields its pad")

	for slug in ["stock_terrace_porch", "stock_corner_storefront", "stock_highstreet_tower"]:
		var blueprint := _shipped(slug)
		if blueprint == null:
			continue
		_assert_rendered_inside_envelope(blueprint, slug)
	_finish()


func test_a_lot_that_fits_only_floor_zero_refuses_the_tower() -> void:
	_begin()
	var tower := _shipped("stock_highstreet_tower")
	if tower == null:
		_finish()
		return
	var candidate := _shipped_candidate(tower)
	var pool := _pool([["tmpl_highstreet_tower", "", ""]])

	var tight := _make_manager()
	_parcel(tight, _rect(0, 0, 26, 24), -1, "lot_tower")
	var tight_plan := DistrictBuildingGrowthPolicy.plan(pool, tight.get_parcels(), _context([candidate]))
	var tight_step := _step_for(tight_plan, "lot_tower")
	check_eq(tight_plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED,
		"a 26 x 24 m lot fits only the old floor-0 slab")
	check_eq(tight_step.get("reason", &""), DistrictBuildingGrowthPolicy.REASON_NO_FIT,
		"so the tower is refused")

	# The review's lot: it fits the body and the driveway once the outline is the
	# rendered body, and no part may sit past its edge.
	var large := _make_manager()
	_parcel(large, _rect(0, 0, 40, 36), -1, "lot_tower")
	var first := DistrictBuildingGrowthPolicy.plan(pool, large.get_parcels(), _context([candidate]))
	var step := _step_for(first, "lot_tower")
	check_eq(first["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED,
		"the review's 40 x 36 m lot accepts the tower on its rendered body")
	check_eq(step.get("reason", &""), DistrictBuildingGrowthPolicy.REASON_CHOSEN, "the tower is chosen")
	_assert_step_inside(step, _rect(0, 0, 40, 36))
	var again := DistrictBuildingGrowthPolicy.plan(pool, large.get_parcels(), _context([candidate]))
	check_eq(first["steps"], again["steps"], "the same seed places the tower identically")

	# The setback reads the rendered body: 38 x 38 m leaves 32 x 32 m between the
	# 3 m lines, and the body is 33.7 m on one axis in both rotations. Without the
	# setback the same lot fits.
	var narrow := _make_manager()
	_parcel(narrow, _rect(0, 0, 38, 38), -1, "lot_tower")
	var setback_plan := DistrictBuildingGrowthPolicy.plan(
		pool,
		narrow.get_parcels(),
		_context([candidate], {"setback_m": 3.0})
	)
	check_eq(setback_plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED,
		"a 3 m setback leaves less than the rendered body")
	check_eq(_step_for(setback_plan, "lot_tower").get("reason", &""),
		DistrictBuildingGrowthPolicy.REASON_SETBACK, "and the reason is the setback")
	var open_plan := DistrictBuildingGrowthPolicy.plan(pool, narrow.get_parcels(), _context([candidate]))
	check_eq(open_plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED,
		"the same lot without a setback fits the body")
	_finish([tight, large, narrow])


func test_shipped_designs_place_on_large_lots_with_stable_steps() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 60, 50), -1, "lot_a")
	_parcel(manager, _rect(70, 0, 60, 50), -1, "lot_b")
	_parcel(manager, _rect(140, 0, 60, 50), -1, "lot_c")
	var rows: Array[Dictionary] = []
	for slug in ["stock_terrace_porch", "stock_corner_storefront", "stock_highstreet_tower"]:
		var blueprint := _shipped(slug)
		if blueprint != null:
			rows.append(_shipped_candidate(blueprint))
	check_eq(rows.size(), 3, "all three shipped designs are candidate rows")
	var pool := _pool([
		["tmpl_terrace_porch", "", ""],
		["tmpl_corner_storefront", "", ""],
		["tmpl_highstreet_tower", "", ""],
	])
	var first := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context(rows))
	check_eq(first["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED,
		"all three shipped designs fit a 60 x 50 m lot")
	check_eq(int(first["chosen"]), 3, "one design per lot")
	check_eq(_chosen_keys(first).size(), 3, "three chosen steps")
	var lots := {
		"lot_a": _rect(0, 0, 60, 50),
		"lot_b": _rect(70, 0, 60, 50),
		"lot_c": _rect(140, 0, 60, 50),
	}
	var steps: Array = first.get("steps", [])
	for raw_step in steps:
		if not (raw_step is Dictionary):
			continue
		var step: Dictionary = raw_step
		if step.get("reason", &"") != DistrictBuildingGrowthPolicy.REASON_CHOSEN:
			continue
		var lot: Variant = lots.get(str(step.get("parcel_id", "")), null)
		if lot is PackedVector2Array:
			_assert_step_inside(step, lot as PackedVector2Array)
	var reversed_rows: Array[Dictionary] = rows.duplicate()
	reversed_rows.reverse()
	var second := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context(reversed_rows))
	check_eq(first["steps"], second["steps"], "candidate input order does not change the plan")
	_finish([manager])


func test_a_commercial_lot_admits_the_shipped_mixed_use_tower() -> void:
	_begin()
	var tower := _shipped("stock_highstreet_tower")
	if tower == null:
		_finish()
		return
	check_eq(String(tower.use_tag), "mixed_use", "the shipped tower keeps its mixed_use tag")
	var candidate := _shipped_candidate(tower)
	var pool := _pool([["tmpl_highstreet_tower", "", ""]])

	# The same 40 x 36 m lot in three zones. Only the zone differs, so a refusal
	# on Industrial or Park is the zone rule, not the fit.
	var commercial := _make_manager()
	_parcel(commercial, _rect(0, 0, 40, 36), int(ZoneParcel.Zone.COMMERCIAL), "lot_tower")
	var industrial := _make_manager()
	_parcel(industrial, _rect(0, 0, 40, 36), int(ZoneParcel.Zone.INDUSTRIAL), "lot_tower")
	var park := _make_manager()
	_parcel(park, _rect(0, 0, 40, 36), int(ZoneParcel.Zone.PARK), "lot_tower")

	var commercial_plan := DistrictBuildingGrowthPolicy.plan(
		pool, commercial.get_parcels(), _context([candidate])
	)
	var commercial_step := _step_for(commercial_plan, "lot_tower")
	check_eq(commercial_plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED,
		"a fitting Commercial lot takes the mixed-use tower")
	check_eq(commercial_step.get("reason", &""), DistrictBuildingGrowthPolicy.REASON_CHOSEN,
		"the tower is chosen")
	check_eq(StringName(str(commercial_step.get("use_tag", ""))), &"mixed_use",
		"the step keeps the mixed_use tag")
	check_eq(_codes(commercial_step.get("strict", {})).size(), 0,
		"the Commercial lot raises no strict issue")

	for row in [["Industrial", industrial], ["Park", park]]:
		var label: String = str(row[0])
		var manager: ParcelManager = row[1]
		var plan := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([candidate]))
		var step := _step_for(plan, "lot_tower")
		check_eq(plan["status"], DistrictBuildingGrowthPolicy.STATUS_REFUSED,
			"a comparably fitting %s lot refuses the tower" % label)
		check_eq(step.get("reason", &""), DistrictBuildingGrowthPolicy.REASON_NO_FIT,
			"the %s refusal is a fit refusal at the step" % label)
		check_true(_codes(step.get("strict", {})).has("zone_mismatch"),
			"the %s refusal names the zone" % label)
		check_eq(int(step.get("ranked", 0)), 1, "the %s lot ranked the tower before refusing it" % label)

	# The common table: one new Commercial use, every other rule unchanged.
	check_true(commercial.zone_allows_use(int(ZoneParcel.Zone.COMMERCIAL), &"mixed_use"),
		"the common table admits mixed_use on Commercial")
	check_true(BuildingLotPolicy.zone_allows_use(int(ZoneParcel.Zone.COMMERCIAL), &"mixed_use"),
		"the lot policy reads the same table")
	check_true(commercial.zone_allows_use(int(ZoneParcel.Zone.COMMERCIAL), &"commercial"),
		"Commercial still takes a shop")
	check_true(commercial.zone_allows_use(int(ZoneParcel.Zone.COMMERCIAL), &"civic"),
		"Commercial still takes a civic building")
	check_false(commercial.zone_allows_use(int(ZoneParcel.Zone.RESIDENTIAL), &"mixed_use"),
		"Residential still refuses mixed_use")
	check_false(commercial.zone_allows_use(int(ZoneParcel.Zone.INDUSTRIAL), &"mixed_use"),
		"Industrial still refuses mixed_use")
	check_false(commercial.zone_allows_use(int(ZoneParcel.Zone.PARK), &"mixed_use"),
		"Park still refuses mixed_use")
	check_true(commercial.zone_allows_use(int(ZoneParcel.Zone.RESIDENTIAL), &"residential"),
		"Residential still takes a house")
	check_true(commercial.zone_allows_use(int(ZoneParcel.Zone.INDUSTRIAL), &"industrial"),
		"Industrial still takes an industrial shell")
	check_true(commercial.zone_allows_use(int(ZoneParcel.Zone.PARK), &"park"),
		"Park still takes a park")
	check_false(commercial.zone_allows_use(int(ZoneParcel.Zone.PARK), &"commercial"),
		"Park still refuses a shop")
	check_true(commercial.zone_allows_use(-1, &"mixed_use"), "unzoned ground still allows the tower")
	_finish([commercial, industrial, park])


func test_legacy_candidates_still_place_unchanged() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 30, 20), 0, "lot_a")
	var pool := _pool([["tmpl_legacy", "", ""]])
	var legacy := _candidate("tmpl_legacy", "var_1", "cw_1", 10.0, 10.0)
	var plan := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([legacy]))
	var step := _step_for(plan, "lot_a")
	check_eq(plan["status"], DistrictBuildingGrowthPolicy.STATUS_PLANNED,
		"a footprint-only candidate still places")
	var shells: Variant = step.get("shell_polygons", [])
	check_true(shells is Array and (shells as Array).size() == 1, "one shell polygon")
	if shells is Array and (shells as Array).size() == 1:
		var shell: PackedVector2Array = (shells as Array)[0]
		var bounds := ZoneGeom.bounds(shell)
		check_almost(bounds.size.x, 10.0, RECT_TOLERANCE, "the supplied 10 m footprint is unchanged")
		check_almost(bounds.size.y, 10.0, RECT_TOLERANCE, "and its depth is unchanged")
	var again := DistrictBuildingGrowthPolicy.plan(pool, manager.get_parcels(), _context([legacy]))
	check_eq(plan["steps"], again["steps"], "a legacy plan is deterministic")
	_finish([manager])


# --- helpers ----------------------------------------------------------------


func _shipped(slug: String) -> BuildingBlueprint:
	var path := SHIPPED_TEMPLATE_DIR + "/" + slug + ".tres"
	var loaded := ResourceLoader.load(path, "BuildingBlueprint", ResourceLoader.CACHE_MODE_IGNORE)
	check_true(loaded is BuildingBlueprint, "%s loads from its explicit path" % slug)
	if not (loaded is BuildingBlueprint):
		return null
	return loaded as BuildingBlueprint


func _shipped_candidate(blueprint: BuildingBlueprint) -> Dictionary:
	var record := TemplateSchema.read(blueprint)
	var selected_value: Variant = record.get("selected", {})
	var selected: Dictionary = selected_value if selected_value is Dictionary else {}
	return {
		"template_id": StringName(str(record.get("template_id", ""))),
		"variant_id": StringName(str(selected.get("variant_id", ""))),
		"colorway_id": StringName(str(selected.get("colorway_id", ""))),
		"blueprint": blueprint,
	}


## Every rendered body vertex in plan space: every assembled group except the
## detached site. This is the bake's own geometry, so it proves the envelope
## covers it point by point, not just as an AABB.
func _rendered_body_points(blueprint: BuildingBlueprint) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var result := ExteriorAssembly.assemble(ExteriorAssembly.snapshot_from_blueprint(blueprint))
	var groups_value: Variant = result.get("groups", {})
	if not (groups_value is Dictionary):
		return out
	var groups: Dictionary = groups_value
	var origin_value: Variant = groups.get("origin", Vector2.ZERO)
	var origin: Vector2 = origin_value if origin_value is Vector2 else Vector2.ZERO
	var items: Variant = groups.get("items", [])
	if not (items is Array):
		return out
	for raw in items as Array:
		if not (raw is Dictionary):
			continue
		var group: Dictionary = raw
		if StringName(str(group.get("id", ""))) == ExteriorAssembly.GROUP_SITE:
			continue
		var mesh_value: Variant = group.get("mesh", null)
		if not (mesh_value is ArrayMesh):
			continue
		var mesh: ArrayMesh = mesh_value
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				out.append(origin + Vector2(vertex.x, vertex.z))
	return out


func _assert_rendered_inside_envelope(blueprint: BuildingBlueprint, slug: String = "") -> void:
	var envelope := DistrictBuildingGrowthPolicy.body_envelope(blueprint)
	var points := _rendered_body_points(blueprint)
	var outside := 0
	for point in points:
		if not _point_in_polygon_tolerant(point, envelope, RECT_TOLERANCE):
			outside += 1
	var label := slug if not slug.is_empty() else str(blueprint.id)
	check_true(points.size() > 0 and outside == 0,
		"%s: every rendered body vertex sits inside the plan envelope (%d vertices, %d outside)"
			% [label, points.size(), outside])


func _point_in_polygon_tolerant(point: Vector2, polygon: PackedVector2Array, tolerance: float) -> bool:
	if polygon.size() < 3:
		return false
	if Geom2D.point_in_polygon(point, polygon):
		return true
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		if point.distance_to(closest) <= tolerance:
			return true
	return false


func _assert_step_inside(step: Dictionary, lot: PackedVector2Array) -> void:
	var box := ZoneGeom.bounds(lot)
	var shells: Variant = step.get("shell_polygons", [])
	if shells is Array:
		for raw in shells as Array:
			if raw is PackedVector2Array:
				for point in raw as PackedVector2Array:
					check_true(_point_in_box(point, box), "the body stays inside the lot")
	var sites: Variant = step.get("site_polygons", [])
	if sites is Array:
		for raw in sites as Array:
			if raw is PackedVector2Array:
				for point in raw as PackedVector2Array:
					check_true(_point_in_box(point, box), "the site work stays inside the lot")


func _point_in_box(point: Vector2, box: Rect2) -> bool:
	return (
		point.x >= box.position.x - RECT_TOLERANCE and point.x <= box.end.x + RECT_TOLERANCE
		and point.y >= box.position.y - RECT_TOLERANCE and point.y <= box.end.y + RECT_TOLERANCE
	)


func _blueprint(width: float, depth: float) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = Ids.next(&"bp")
	blueprint.name = "BC5.3 test shell"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func _normalised(rows: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in rows:
		if raw is Dictionary:
			var candidate := DistrictBuildingGrowthPolicy.normalize_candidate(raw as Dictionary)
			if not candidate.is_empty():
				out.append(candidate)
	return out
