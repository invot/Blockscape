class_name LiveLotQuote
extends RefCounted
## BC5.1 — the one integer-cent quote for a live-lot transaction.
##
## The district preview, the Studio cost row and ApplyLotEditCommand all call
## compute(); nothing else prices a lot edit, so the number a player sees is the
## number the command charges. The call is pure: it reads the registry, the lot
## manager, the terrain facade and the approved lot policy, and writes nothing —
## no treasury, no registry entry, no parcel, no terrain edit, no history entry.
##
## Pricing (DESIGN.md "Studio, live lots, and placement"):
##   new ....... construction + site work
##   revision .. max(0, new - old) construction + newly required site work
##   relocate .. destination site work only (the shell is already owned)
## So a material swap at an equal price carries zero construction charge, and
## trimming the design pays no refund. `estimated_cents` is the full value of the
## finished proposal; `charge_cents` is what Apply takes.
##
## Revision tokens. `issue_revision` covers the proposal and the issue set only.
## `revision` adds the price, the acknowledgements and the site delta. An
## acknowledgement is honoured only when its stamp (`acknowledged_revision`) still
## equals `issue_revision`, so changed geometry, rules or issues clear the override
## (DESIGN.md: "Each acknowledgment applies to the current proposal").
##
## Request keys (all optional unless named): kind, blueprint, anchor, rotation,
## snap, transform, building_id, parcel_id, replace_existing, acknowledged,
## acknowledged_revision, expected_parcel_revision, expected_building_revision,
## rules, roads, driveway, site_plan, boundary_plan, road_service, registry,
## parcels, terrain. A supplied `roads` array is a snapshot (an empty one means
## "no roads"), a missing one is looked up through RoadService when it can answer.
##
## BuildingProperty prices each building of a property here with two more keys:
## property_part (the fit is judged once for the whole property, so no lot policy here)
## and property_ids (its own buildings, never "in the way" and never replaced).
##
## Result keys: ok, can_apply, is_noop, stale, affordable, kind, reason, reason_id,
## codes, issues, blocking, advisory, unacknowledged, items, construction_cents,
## site_cents, grading_cents, demolition_cents, site_delta_cents, charge_cents,
## total_cents, estimated_cents, retained_cents, revision, issue_revision,
## building_id, parcel_id, blueprint_id, building_revision, parcel_revision,
## lot_revision, footprint, transform, target_y, site, replaced, boundary, policy.
## `parcel_revision` is the manager-wide counter; `lot_revision` is the target
## lot's own counter, which the gate and a stale check compare.

const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
const KIND_NEW := &"new"
const KIND_REVISION := &"revision"
const KIND_RELOCATE := &"relocate"
const KINDS: Array[StringName] = [KIND_NEW, KIND_REVISION, KIND_RELOCATE]

const ITEM_CONSTRUCTION := &"construction"
const ITEM_SITE_GRADING := &"site_grading"
const ITEM_DEMOLITION := &"demolition"
const ITEM_SITE_DELTA := &"site_delta"

const REASON_NO_BLUEPRINT := &"no_blueprint"
const REASON_NO_FOOTPRINT := &"no_footprint"
const REASON_NO_BUILDING := &"no_building"
const REASON_BLOCKING := &"blocking"
const REASON_ADVISORY := &"advisory"
const REASON_BOUNDARY := &"boundary"
const REASON_SITE_DELTA := &"site_delta"
const REASON_UNKNOWN_KIND := &"kind"
const REASON_TERRAIN := &"terrain"
const REASON_SITE_PLAN := &"site_plan"
const CODE_SITE_STALE := &"site_stale"
const CODE_SITE_REFUSED := &"site_refused"
const CODE_STEEP := &"steep"
const CODE_HARDSCAPE_FIT := &"hardscape_fit"

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"

const ROUND_TRANSFORM := 1000.0


## The quote for one staged proposal. Never mutates and never charges.
static func compute(request: Dictionary) -> Dictionary:
	var result := blank()
	var kind := kind_of(request)
	result["kind"] = kind
	if not KINDS.has(kind):
		return _fail(result, REASON_UNKNOWN_KIND, "Unknown lot action.")

	var registry := _buildings(request)
	var parcels := _parcels(request)
	var terrain := _terrain(request)
	# A canvas is not a grading facade: it reads heights but cannot write them, and
	# billing a pad it cannot level would charge for no work (BC5 review D10).
	if not terrain_ready(terrain):
		return _fail(result, REASON_TERRAIN, "This terrain cannot hold a grading edit.")
	var site_plan: Object = request.get("site_plan", null)
	var site_problem := site_plan_problem(site_plan)
	if not site_problem.is_empty():
		return _fail(result, REASON_SITE_PLAN, site_problem)
	var building_id := StringName(str(request.get("building_id", "")))
	var parcel_id := StringName(str(request.get("parcel_id", "")))
	var blueprint: BuildingBlueprint = null
	var previous: BuildingInstance = null
	var polygon := PackedVector2Array()
	var xform := Transform3D.IDENTITY
	var target_y := 0.0
	var site: Dictionary = {}
	var placer := BuildingPlacer.new(registry, terrain, _roads(request), parcels)

	if kind == KIND_NEW:
		var value: Variant = request.get("blueprint", null)
		if value is BuildingBlueprint:
			blueprint = value as BuildingBlueprint
		if blueprint == null or blueprint.floors.is_empty():
			return _fail(result, REASON_NO_BLUEPRINT, "No blueprint selected.")
		var sampled: Dictionary = placer.sample(
			blueprint,
			_vector2(request.get("anchor", Vector2.ZERO)),
			float(request.get("rotation", 0.0)),
			bool(request.get("snap", true))
		)
		if not bool(sampled.get("ok", false)):
			return _fail(result, REASON_NO_FOOTPRINT, "Close the outer walls first.")
		polygon = sampled["polygon"]
		xform = sampled["transform"]
		target_y = float(sampled.get("target_y", 0.0))
		site = sampled.get("site", {})
	else:
		if registry == null or not registry.has(building_id):
			return _fail(result, REASON_NO_BUILDING, "That building is no longer there.")
		previous = registry.get_instance(building_id)
		if previous == null or previous.blueprint == null:
			return _fail(result, REASON_NO_BUILDING, "That building is no longer there.")
		if kind == KIND_REVISION:
			# A caller that keeps unchanged walls in place (the Block Builder) names
			# the transform the new outline is centred on.
			var anchored: Variant = request.get("anchor_transform", null)
			var at: Transform3D = anchored if anchored is Transform3D else previous.transform
			var value: Variant = request.get("blueprint", null)
			if value is BuildingBlueprint:
				blueprint = value as BuildingBlueprint
			if blueprint == null or blueprint.floors.is_empty():
				return _fail(result, REASON_NO_BLUEPRINT, "No blueprint selected.")
			# The proposal is the NEW shell at the instance's own transform: a resize
			# must be gated, priced and graded on the outline it will actually occupy.
			var proposed := world_footprint(blueprint, at)
			var existing := previous.get_footprint_world()
			var same := _same_outline(proposed, existing)
			polygon = existing if same else proposed
			site = BuildingSitePrep.sample_site(terrain, polygon)
			if same:
				# A roof, finish or price edit keeps the recorded base exactly.
				xform = previous.transform
				target_y = previous.get_base_y()
			else:
				# New ground joins the pad: the level target and the billed volume agree.
				target_y = float(site.get("target_y", previous.get_base_y()))
				xform = Transform3D(at.basis, Vector3(at.origin.x, target_y, at.origin.z))
		else:
			blueprint = previous.blueprint
			var target: Variant = request.get("transform", null)
			var base: Transform3D = target if target is Transform3D else previous.transform
			polygon = world_footprint(blueprint, base)
			site = BuildingSitePrep.sample_site(terrain, polygon)
			target_y = float(site.get("target_y", base.origin.y))
			xform = Transform3D(base.basis, Vector3(base.origin.x, target_y, base.origin.z))

	if polygon.size() < 3 or not Geom2D.is_simple(polygon):
		return _fail(result, REASON_NO_FOOTPRINT, "The footprint is not a valid outline.")
	result["footprint"] = polygon
	result["transform"] = xform
	result["target_y"] = target_y
	result["site"] = site
	result["blueprint_id"] = blueprint.id
	# Decks and porches stand on the ground of the place: priced and checked as built there.
	# The ground under them is levelled with the house's own pad.
	var platform_site := {
		"terrain": terrain, "footprint": polygon, "pad_y": target_y,
		"standing": previous.blueprint if previous != null else null,
		"moved": kind != KIND_REVISION or not xform.is_equal_approx(previous.transform),
		"lot": _outline_after(request, placer, parcel_id),
		"ignore": string_name_array(request.get("property_moving", [])) + ([building_id] as Array[StringName]),
	}
	var graded := PlatformSite.graded(blueprint, xform, platform_site)
	# A move works the building out again once it stands there, from the same facts.
	result["platform_site"] = platform_site
	result["platform_cents"] = graded["cents"]
	blueprint = graded["blueprint"]
	result["settled_blueprint"] = blueprint

	var replaced: Array[BuildingInstance] = []
	var replace_existing := bool(request.get("replace_existing", kind == KIND_RELOCATE))
	if registry != null and replace_existing:
		var own := string_name_array(request.get("property_ids", []))
		for member in registry.get_property(building_id):
			own.append(member.id)
		for blocker in registry.overlaps_polygon(polygon, building_id):
			if not own.has(blocker.id):
				replaced.append(blocker)
	result["replaced"] = replaced

	# Site work is the same call the command makes: grading from the live terrain,
	# demolition of anything this proposal replaces, plus an optional caller-
	# supplied road/site delta (BC5.2 wires it later through the same seam).
	var site_costs := BuildingSitePrep.site_costs(terrain, polygon, replaced, site_plan)
	var site_stale := bool(site_costs.get("stale", false))
	var site_refusal := str(site_costs.get("refusal", ""))
	var site_ready := bool(site_costs.get("plan_ready", true))

	var new_base := blueprint.calculate_base_cost()
	var old_base := 0
	if previous != null and previous.blueprint != null:
		old_base = previous.blueprint.calculate_base_cost()
	var construction := new_base
	match kind:
		KIND_REVISION:
			construction = maxi(0, new_base - old_base)
		KIND_RELOCATE:
			construction = 0
	var grading := int(site_costs.get("grading_cents", 0)) + int(graded["cents"])
	var demolition := int(site_costs.get("demolition_cents", 0))
	var site_delta := int(site_costs.get("delta_cents", 0))
	var site_cents := grading + demolition + site_delta
	var charge := maxi(0, construction + site_cents)
	var estimated := new_base + site_cents
	var retained := maxi(0, old_base - new_base)

	var items: Array[Dictionary] = []
	if construction != 0:
		items.append({"id": ITEM_CONSTRUCTION, "label": "Construction", "cents": construction})
	if grading != 0:
		items.append({"id": ITEM_SITE_GRADING, "label": "Site grading", "cents": grading})
	if demolition != 0:
		items.append({"id": ITEM_DEMOLITION, "label": "Demolition", "cents": demolition})
	for raw in site_costs.get("delta_items", []) as Array:
		if raw is Dictionary:
			var row: Dictionary = raw
			items.append({
				"id": StringName(str(row.get("id", ITEM_SITE_DELTA))),
				"label": str(row.get("label", "Site work")),
				"cents": int(row.get("cents", 0)),
			})

	# The approved lot policy, read through the placer's one snapshot builder.
	var acknowledged := string_name_array(request.get("acknowledged", []))
	var no_codes: Array[StringName] = []
	var replace_ids: Array[StringName] = []
	for blocker in replaced:
		replace_ids.append(blocker.id)
	var gate_options := _gate_options(request, building_id, replace_ids)
	# Authored site work is part of the proposal, exactly as it is for growth: the
	# blueprint's own driveway and yard join the physical plan the lot policy sees.
	# An explicit curb apron still reaches its road through the policy's apron
	# reach; independent hardscape may not leave the lot (BC6 F5).
	var site_polygons := BuildingPlacer.world_site_polygons(blueprint, xform)
	var site_polygon := BuildingPlacer.combined_site_polygon(site_polygons)
	if site_polygon.size() >= 3:
		gate_options["site_polygon"] = site_polygon
	var gate := {}
	if not bool(request.get("property_part", false)):
		gate = placer.gate_footprint(blueprint, polygon, parcel_id, no_codes, gate_options)
	var boundary := _boundary_of(request)
	var issues := authored_site_issues(gate.get("issues", []))
	# A staged lot line is the site the edit will leave, not the live one: authored
	# hardscape must fit the final outline too (BC6 F5 review pass).
	var after_value: Variant = boundary.get("after", null)
	if after_value is PackedVector2Array and not site_polygons.is_empty():
		var after: PackedVector2Array = after_value
		if after.size() >= 3 and not BuildingPlacer.site_inside_outline(site_polygons, after):
			if not _has_issue_code(issues, CODE_HARDSCAPE_FIT):
				issues.append({
					"code": CODE_HARDSCAPE_FIT,
					"severity": SEVERITY_BLOCKING,
					"reason": "The hardscape does not fit inside the lot.",
					"target": parcel_id,
				})
	issues.append_array(PlatformSite.lot_issues(blueprint, xform, after_value if after_value is PackedVector2Array and (after_value as PackedVector2Array).size() >= 3
		else placer.lot_outline(StringName(str(gate.get("parcel_id", parcel_id))) if parcel_id == &"" else parcel_id)))
	for issue: Dictionary in graded["issues"]:
		issues.append(PlatformSite.lot_issue(issue))
	for issue in _issue_array(boundary.get("issues", [])):
		issues.append(issue)
	# The 25 % rule the ordinary placer enforces applies to a live lot too, or a
	# steep ramp is a cheaper way to build than the Build tool (BC5 review D8).
	if bool(site.get("ok", false)) and not BuildingSitePrep.slope_ok(site):
		issues.append({
			"code": CODE_STEEP,
			"severity": SEVERITY_BLOCKING,
			"reason": "Site too steep to build on.",
			"target": &"",
		})
	# A refused curb plan blocks with its own words, not a generic "stale".
	if not site_ready:
		issues.append({
			"code": CODE_SITE_REFUSED,
			"severity": SEVERITY_BLOCKING,
			"reason": site_refusal if not site_refusal.is_empty() else "The driveway doesn't fit yet. Move the house or the garage.",
			"target": &"",
		})
	elif not site_refusal.is_empty():
		issues.append({
			"code": CODE_SITE_REFUSED,
			"severity": SEVERITY_BLOCKING,
			"reason": site_refusal,
			"target": &"",
		})

	var blocking: Array[Dictionary] = []
	var advisory: Array[Dictionary] = []
	var codes: Array[StringName] = []
	for issue in issues:
		codes.append(StringName(issue.get("code", &"")))
		if StringName(issue.get("severity", SEVERITY_ADVISORY)) == SEVERITY_BLOCKING:
			blocking.append(issue)
		else:
			advisory.append(issue)

	var building_revision: int = previous.revision if previous != null else 0
	var parcel_revision: int = -1
	if parcels != null and parcels.has_method("get_revision"):
		parcel_revision = int(parcels.call("get_revision"))
	# The issue stamp follows THIS lot, so another lot's edit neither clears nor
	# invalidates an acknowledgement here (BC5 review D9).
	var lot_revision := parcel_revision
	if parcel_id != &"" and parcels != null and parcels.has_method("get_parcel_revision"):
		lot_revision = int(parcels.call("get_parcel_revision", parcel_id))
	var issue_revision := _issue_revision(
		kind, building_id, parcel_id, polygon, blueprint, building_revision,
		lot_revision, issues, boundary, site_costs
	)
	# An override is honoured only for the exact issue set the player saw.
	var effective: Array[StringName] = []
	if int(request.get("acknowledged_revision", -1)) == issue_revision:
		effective = acknowledged
	var unacknowledged: Array[Dictionary] = []
	for issue in advisory:
		if not effective.has(StringName(issue.get("code", &""))):
			unacknowledged.append(issue)

	var stale := site_stale
	if bool(gate.get("stale", false)):
		stale = true
	var expected_building := int(request.get("expected_building_revision", -1))
	if expected_building >= 0 and previous != null and previous.revision != expected_building:
		stale = true
	var ok := blocking.is_empty()
	var boundary_gate := true
	if not boundary.is_empty():
		boundary_gate = bool(boundary.get("ok", true)) and bool(boundary.get("can_apply", true))
	var can_apply := ok and unacknowledged.is_empty() and boundary_gate and not stale

	var noop := false
	if not stale and charge == 0 and replaced.is_empty() and boundary.is_empty():
		if kind == KIND_REVISION and previous != null and previous.blueprint != null:
			noop = blueprint.get_signature() == previous.blueprint.get_signature()
		elif kind == KIND_RELOCATE and previous != null:
			noop = previous.transform.is_equal_approx(xform)

	result["ok"] = ok
	result["can_apply"] = can_apply
	result["is_noop"] = noop
	result["stale"] = stale
	result["affordable"] = EconomyManager.can_afford(charge)
	result["issues"] = issues
	result["blocking"] = blocking
	result["advisory"] = advisory
	result["unacknowledged"] = unacknowledged
	result["codes"] = codes
	result["items"] = items
	result["construction_cents"] = construction
	result["site_cents"] = site_cents
	result["grading_cents"] = grading
	result["demolition_cents"] = demolition
	result["site_delta_cents"] = site_delta
	result["charge_cents"] = charge
	result["total_cents"] = charge
	result["estimated_cents"] = estimated
	result["retained_cents"] = retained
	result["issue_revision"] = issue_revision
	result["revision"] = _proposal_revision(issue_revision, effective, charge, kind, xform, site_costs)
	result["building_id"] = building_id
	result["parcel_id"] = parcel_id
	result["building_revision"] = building_revision
	result["parcel_revision"] = parcel_revision
	result["lot_revision"] = lot_revision
	result["site_stale"] = site_stale
	result["site_code"] = StringName(str(site_costs.get("refusal_code", &"")))
	result["site_reason"] = site_refusal
	result["policy"] = gate
	result["boundary"] = boundary
	result["acknowledged"] = effective
	result["reason_id"] = &""
	result["reason"] = ""
	if not blocking.is_empty():
		result["reason_id"] = StringName(blocking[0].get("code", REASON_BLOCKING))
		result["reason"] = str(blocking[0].get("reason", ""))
	elif not unacknowledged.is_empty():
		result["reason_id"] = StringName(unacknowledged[0].get("code", REASON_ADVISORY))
		result["reason"] = str(unacknowledged[0].get("reason", ""))
	elif not boundary_gate:
		result["reason_id"] = REASON_BOUNDARY
		result["reason"] = first_reason(boundary.get("issues", []), "The lot outline cannot be changed.")
	elif site_stale:
		result["reason_id"] = CODE_SITE_STALE
		result["reason"] = "The road changed since this curb plan was prepared. Review the quote and apply again."
	elif stale:
		result["reason_id"] = BuildingLotPolicy.CODE_STALE_TARGET
		result["reason"] = "The lot or building changed. Review the quote and apply again."
	return result


## The lot line as it will be: a staged one counts before the live one.
static func _outline_after(request: Dictionary, placer: BuildingPlacer, parcel_id: StringName) -> PackedVector2Array:
	var staged: Variant = _boundary_of(request).get("after", null)
	return staged if staged is PackedVector2Array and staged.size() >= 3 else placer.lot_outline(parcel_id)


## True when the request's terrain can read heights and write a grading token.
## A null terrain means a flat site and is accepted.
static func terrain_ready(terrain: Node) -> bool:
	if terrain == null:
		return true
	return terrain.has_method("apply_grading") and terrain.has_method("undo_grading")


## A site plan must implement the whole seam: a plan that only quotes cannot be
## applied, and silently skipping it commits a lot with no driveway (review D1).
static func site_plan_problem(plan: Object) -> String:
	if plan == null:
		return ""
	if not is_instance_valid(plan):
		return "The driveway plan is no longer available."
	for method in ["is_stale", "get_quote", "apply", "revert"]:
		if not plan.has_method(method):
			return "The driveway plan cannot be applied safely."
	return ""


## The kind the request asks for. An explicit `kind` wins; otherwise a named
## building with a target transform is a move, a named building is a revision and
## no building is new construction.
static func kind_of(request: Dictionary) -> StringName:
	var named := StringName(str(request.get("kind", "")))
	if not String(named).is_empty():
		return named
	if StringName(str(request.get("building_id", ""))) == &"":
		return KIND_NEW
	return KIND_RELOCATE if request.get("transform", null) is Transform3D else KIND_REVISION


## A blank quote: every key present, every amount zero. Callers read a missing
## key as empty/false, but one shape keeps the HUD generic.
static func blank() -> Dictionary:
	var none_issues: Array[Dictionary] = []
	var none_codes: Array[StringName] = []
	var none_items: Array[Dictionary] = []
	var none_buildings: Array[BuildingInstance] = []
	return {
		"ok": false,
		"can_apply": false,
		"is_noop": false,
		"stale": false,
		"affordable": false,
		"kind": &"",
		"reason": "",
		"reason_id": &"",
		"codes": none_codes,
		"issues": none_issues,
		"blocking": none_issues,
		"advisory": none_issues,
		"unacknowledged": none_issues,
		"items": none_items,
		"construction_cents": 0,
		"site_cents": 0,
		"grading_cents": 0,
		"demolition_cents": 0,
		"site_delta_cents": 0,
		"charge_cents": 0,
		"total_cents": 0,
		"estimated_cents": 0,
		"retained_cents": 0,
		"revision": 0,
		"issue_revision": 0,
		"building_id": &"",
		"parcel_id": &"",
		"blueprint_id": &"",
		"building_revision": 0,
		"parcel_revision": -1,
		"lot_revision": 0,
		"site_stale": false,
		"site_code": &"",
		"site_reason": "",
		"footprint": PackedVector2Array(),
		"transform": Transform3D.IDENTITY,
		"target_y": 0.0,
		"site": {},
		"replaced": none_buildings,
		"boundary": {},
		"policy": {},
		"acknowledged": none_codes,
	}


## Primitive polygon form for a quote/command record: [[x, z], ...].
static func flatten(points: PackedVector2Array) -> Array:
	var out: Array = []
	for point in points:
		out.append([point.x, point.y])
	return out


static func _fail(result: Dictionary, reason_id: StringName, reason: String) -> Dictionary:
	result["ok"] = false
	result["can_apply"] = false
	result["reason_id"] = reason_id
	result["reason"] = reason
	return result


static func _gate_options(
	request: Dictionary,
	building_id: StringName,
	replace_ids: Array[StringName] = []
) -> Dictionary:
	var options := {}
	for key in ["rules", "roads", "driveway", "road_service", "expected_parcel_revision"]:
		if request.has(key):
			options[key] = request.get(key)
	if building_id != &"":
		options["ignore_id"] = building_id
	if not replace_ids.is_empty():
		options["replace_ids"] = replace_ids
	return options


static func _boundary_of(request: Dictionary) -> Dictionary:
	var plan: Variant = request.get("boundary_plan", null)
	if not (plan is ParcelBoundaryEdit):
		return {}
	var value: ParcelBoundaryEdit = plan
	return {
		"ok": value.blocking.is_empty(),
		"can_apply": value.can_apply(),
		"codes": value.get_codes(),
		"issues": value.issues.duplicate(true),
		"before": value.get_before_polygon(),
		"after": value.get_after_polygon(),
		"revision": value.expected_revision,
	}


static func _issue_revision(
	kind: StringName,
	building_id: StringName,
	parcel_id: StringName,
	polygon: PackedVector2Array,
	blueprint: BuildingBlueprint,
	building_revision: int,
	parcel_revision: int,
	issues: Array[Dictionary],
	boundary: Dictionary,
	site_costs: Dictionary
) -> int:
	var parts := PackedStringArray()
	parts.append("lot_issue_v1")
	parts.append(String(kind))
	# A new building has no id until apply; the blueprint identifies the proposal.
	parts.append(String(building_id) if kind != KIND_NEW else "new")
	parts.append(String(parcel_id))
	parts.append(_polygon_key(polygon))
	parts.append(str(blueprint.get_signature()))
	parts.append(str(building_revision))
	parts.append(str(parcel_revision))
	for issue in issues:
		parts.append("%s|%s|%s" % [
			String(issue.get("code", &"")),
			String(issue.get("severity", &"")),
			String(issue.get("target", &"")),
		])
	if not boundary.is_empty():
		parts.append(_polygon_key(boundary.get("after", PackedVector2Array())))
		parts.append(str(boundary.get("revision", -1)))
	for raw in site_costs.get("delta_items", []) as Array:
		if raw is Dictionary:
			var row: Dictionary = raw
			parts.append("%s=%d" % [String(row.get("id", &"")), int(row.get("cents", 0))])
	return "\n".join(parts).hash()


static func _proposal_revision(
	issue_revision: int,
	acknowledged: Array[StringName],
	charge: int,
	kind: StringName,
	xform: Transform3D,
	site_costs: Dictionary
) -> int:
	var parts := PackedStringArray()
	parts.append("lot_quote_v1")
	parts.append(str(issue_revision))
	parts.append(str(charge))
	parts.append(String(kind))
	parts.append(_transform_key(xform))
	parts.append(str(int(site_costs.get("revision", 0))))
	var codes: Array[StringName] = []
	for code in acknowledged:
		codes.append(code)
	codes.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for code in codes:
		parts.append(String(code))
	return "\n".join(parts).hash()


## A blueprint's world footprint under one instance transform: the same rule
## BuildingInstance.get_footprint_world() applies, so a quote, the registry and the
## saved shell always describe the same outline.
static func world_footprint(blueprint: BuildingBlueprint, xform: Transform3D) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in BuildingPlacer.local_footprint(blueprint):
		var rotated := xform.basis * Vector3(point.x, 0.0, point.y)
		out.append(Vector2(xform.origin.x + rotated.x, xform.origin.z + rotated.z))
	return out


## True when two staged outlines describe the same ground (vertex for vertex).
static func _same_outline(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.is_empty() or a.size() != b.size():
		return false
	for index in a.size():
		if a[index].distance_to(b[index]) > 0.001:
			return false
	return true


static func _polygon_key(points: PackedVector2Array) -> String:
	var parts := PackedStringArray()
	for point in points:
		parts.append("%.3f,%.3f" % [point.x, point.y])
	return ";".join(parts)


static func _transform_key(xform: Transform3D) -> String:
	var values := PackedStringArray()
	for row in [xform.basis.x, xform.basis.y, xform.basis.z, xform.origin]:
		var vector: Vector3 = row
		values.append("%.3f,%.3f,%.3f" % [vector.x, vector.y, vector.z])
	return ";".join(values)


static func first_reason(value: Variant, fallback: String) -> String:
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				var text := str((raw as Dictionary).get("reason", ""))
				if not text.is_empty():
					return text
	return fallback


static func _issue_array(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (value is Array):
		return out
	for raw in value as Array:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	return out


## The lot policy treats site work that leaves the lot as an advisory, because a
## manual caller may override it. Authored hardscape is not a choice at apply
## time: the blueprint always builds it, so the live quote refuses it with the same
## words growth uses. The policy has already allowed the part that reaches its own
## road through the apron reach, so this promotion never blocks a valid curb.
static func authored_site_issues(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for issue in _issue_array(value):
		if StringName(issue.get("code", &"")) == BuildingLotPolicy.CODE_SITE_OUTSIDE_PARCEL:
			issue["code"] = CODE_HARDSCAPE_FIT
			issue["severity"] = SEVERITY_BLOCKING
			issue["reason"] = "The hardscape does not fit inside the lot."
		out.append(issue)
	return out


static func _has_issue_code(issues: Array[Dictionary], code: StringName) -> bool:
	for issue in issues:
		if StringName(issue.get("code", &"")) == code:
			return true
	return false


static func string_name_array(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if not (value is Array):
		return out
	for raw in value as Array:
		var name := StringName(str(raw))
		if name != &"" and not out.has(name):
			out.append(name)
	return out


static func _vector2(value: Variant) -> Vector2:
	return value if value is Vector2 else Vector2.ZERO


static func _buildings(request: Dictionary) -> BuildingRegistry:
	var value: Variant = request.get("registry", null)
	if value is BuildingRegistry:
		return value as BuildingRegistry
	return ServiceLocator.get_service(&"buildings")


static func _parcels(request: Dictionary) -> Object:
	var value: Variant = request.get("parcels", null)
	if value is Object and is_instance_valid(value):
		return value as Object
	return ServiceLocator.get_service(&"parcels")


static func _terrain(request: Dictionary) -> Node:
	var value: Variant = request.get("terrain", null)
	if value is Node and is_instance_valid(value):
		return value as Node
	return TerrainService


static func _roads(request: Dictionary) -> Node:
	var value: Variant = request.get("road_service", null)
	if value is Node and is_instance_valid(value):
		return value as Node
	return RoadService
