class_name SitePlan
extends RefCounted
## The public Site seam for BC3.4: plan values, preview math, propose/cancel and
## persistence.
##
## A plan is one Dictionary:
##   {version: int, title: String, origin: Vector2, rotation: float, items: Array}
## An item is {item_id: StringName, kind: StringName, position: Vector2,
##             rotation: float, points: PackedVector2Array, controls: Dictionary}.
##
## preview() is non-mutating: it normalises a private copy, builds each item twice
## (item-local and plan-transformed), returns both geometries, the world footprint,
## the curb candidate and apron, issues, quantities and an integer-cent quote.
## Nothing here touches a node, a road, terrain or the treasury.

const VERSION := 1
const MAX_ITEMS := 64
const MAX_TITLE_LENGTH := 80
const DEFAULT_TITLE := "Site plan"


# --- values ------------------------------------------------------------------


static func blank(
	origin: Vector2 = Vector2.ZERO,
	rotation: float = 0.0,
	title: String = DEFAULT_TITLE
) -> Dictionary:
	return normalize({
		"version": VERSION,
		"title": title,
		"origin": origin,
		"rotation": rotation,
		"items": [],
	})


## A deep-checked copy. Unknown keys are ignored, malformed rows are skipped and a
## missing version is treated as version 1, so an older or newer payload loads.
static func normalize(value: Variant) -> Dictionary:
	var items: Array[Dictionary] = []
	if not (value is Dictionary):
		return {
			"version": VERSION,
			"title": DEFAULT_TITLE,
			"origin": Vector2.ZERO,
			"rotation": 0.0,
			"items": items,
		}
	var source: Dictionary = value
	var title := str(source.get("title", DEFAULT_TITLE)).strip_edges()
	if title.is_empty():
		title = DEFAULT_TITLE
	if title.length() > MAX_TITLE_LENGTH:
		title = title.substr(0, MAX_TITLE_LENGTH)
	var origin := SiteGeom.as_vector2(source.get("origin", Vector2.ZERO))
	var rotation := 0.0
	var raw_rotation: Variant = source.get("rotation", 0.0)
	if raw_rotation is float or raw_rotation is int:
		rotation = float(raw_rotation)
	if not is_finite(rotation):
		rotation = 0.0
	var raw_items: Variant = source.get("items", [])
	if raw_items is Array:
		var rows: Array = raw_items
		for index in rows.size():
			if items.size() >= MAX_ITEMS:
				break
			var item := SiteCatalog.normalize_item(rows[index], StringName("site_%d" % (index + 1)))
			if not item.is_empty():
				items.append(item)
	return {
		"version": VERSION,
		"title": title,
		"origin": origin,
		"rotation": rotation,
		"items": items,
	}


## A new plan with `item` added, or with the item of the same id replaced.
static func with_item(plan: Variant, item: Variant) -> Dictionary:
	var safe := normalize(plan)
	var items: Array[Dictionary] = safe["items"]
	var fallback := StringName("site_%d" % (items.size() + 1))
	var normalized := SiteCatalog.normalize_item(item, fallback)
	if normalized.is_empty():
		return safe
	var item_id := StringName(normalized["item_id"])
	var replaced := false
	for index in items.size():
		if StringName(items[index]["item_id"]) == item_id:
			items[index] = normalized
			replaced = true
			break
	if not replaced and items.size() < MAX_ITEMS:
		items.append(normalized)
	safe["items"] = items
	return safe


static func without_item(plan: Variant, item_id: StringName) -> Dictionary:
	var safe := normalize(plan)
	var items: Array[Dictionary] = safe["items"]
	var kept: Array[Dictionary] = []
	for item in items:
		if StringName(item["item_id"]) != item_id:
			kept.append(item)
	safe["items"] = kept
	return safe


static func place(plan: Variant, origin: Vector2, rotation: float) -> Dictionary:
	var safe := normalize(plan)
	safe["origin"] = origin
	safe["rotation"] = rotation if is_finite(rotation) else 0.0
	return safe


## Rotate about the plan origin. The item-local geometry is unchanged, so the
## local preview is identical and the world footprint is the rotated one.
static func rotate(plan: Variant, delta_radians: float) -> Dictionary:
	var safe := normalize(plan)
	if is_finite(delta_radians):
		safe["rotation"] = float(safe["rotation"]) + delta_radians
	return safe


static func translate(plan: Variant, delta: Vector2) -> Dictionary:
	var safe := normalize(plan)
	safe["origin"] = SiteGeom.as_vector2(safe["origin"]) + delta
	return safe


# --- preview -----------------------------------------------------------------


static func preview(plan: Variant, context: Dictionary = {}) -> Dictionary:
	var safe := normalize(plan)
	var source_items: Array[Dictionary] = safe["items"]
	var plan_xf := SiteGeom.xform(float(safe["rotation"]), safe["origin"])
	var items_out: Array[Dictionary] = []
	var local_pads: Array[PackedVector2Array] = []
	var world_pads: Array[PackedVector2Array] = []
	for item in source_items:
		var item_value := item as Dictionary
		var item_xf := SiteGeom.xform(
			float(item_value.get("rotation", 0.0)),
			SiteGeom.as_vector2(item_value.get("position", Vector2.ZERO))
		)
		var world_xf := SiteGeom.compose(plan_xf, item_xf)
		var local_geometry := SiteLayout.build(item_value, item_xf, context)
		var world_geometry := SiteLayout.build(item_value, world_xf, context)
		var local_pad_rows: Array = local_geometry.get("pads", [])
		for raw_pad in local_pad_rows:
			if raw_pad is PackedVector2Array:
				local_pads.append(raw_pad as PackedVector2Array)
		var world_pad_rows: Array = world_geometry.get("pads", [])
		for raw_pad in world_pad_rows:
			if raw_pad is PackedVector2Array:
				world_pads.append(raw_pad as PackedVector2Array)
		items_out.append({
			"item_id": StringName(item_value["item_id"]),
			"kind": StringName(item_value["kind"]),
			"position": SiteGeom.as_vector2(item_value.get("position", Vector2.ZERO)),
			"rotation": float(item_value.get("rotation", 0.0)),
			"controls": (item_value["controls"] as Dictionary).duplicate(true),
			"local": local_geometry,
			"world": world_geometry,
			"quantities": local_geometry.get("quantities", {}),
		})

	var street_source: Variant = context.get("street", null)
	var street_supplied := context.has("street") and street_source != null
	var reach := float(context.get("curb_reach_m", SiteStreet.DEFAULT_REACH_M))
	var curb := _curb_for(items_out, street_source, street_supplied, reach)
	var apron_row: Dictionary = curb.get("apron", {})
	if bool(apron_row.get("ok", false)):
		var apron_polygon := SiteGeom.as_points(apron_row.get("polygon", []))
		if apron_polygon.size() >= 3:
			world_pads.append(apron_polygon)

	var world_footprint := SiteGeom.union(world_pads)
	var local_footprint := SiteGeom.union(local_pads)
	var footprint_bounds := _bounds_of_loops(world_footprint)
	var issues := SiteValidation.evaluate(safe, items_out, context, curb)
	var blocking := SiteValidation.has_blocking(issues)
	var cost := SiteCost.quote(items_out, curb)
	var quantities := SiteCost.aggregate_quantities(items_out, curb)
	return {
		"version": VERSION,
		"ok": not blocking,
		"plan": safe,
		"title": str(safe["title"]),
		"origin": SiteGeom.as_vector2(safe["origin"]),
		"rotation": float(safe["rotation"]),
		"items": items_out,
		"curb": curb,
		"street_supplied": street_supplied,
		"local_footprint": local_footprint,
		"footprint": world_footprint,
		"footprint_bounds": footprint_bounds,
		"footprint_area_m2": SiteGeom.total_area(world_footprint),
		"issues": issues,
		"blocking": blocking,
		"cost": cost,
		"quantities": quantities,
	}


## A pending item over an untouched base. The result keeps a private base copy and
## a private context copy; no field of `base` is mutated.
static func propose(base: Variant, item: Variant, context: Dictionary = {}) -> Dictionary:
	var base_plan := normalize(base)
	var base_items: Array[Dictionary] = base_plan["items"]
	var fallback := StringName("site_%d" % (base_items.size() + 1))
	var normalized_item := SiteCatalog.normalize_item(item, fallback)
	var plan_with := base_plan
	if not normalized_item.is_empty():
		plan_with = with_item(base_plan, normalized_item)
	var context_copy: Dictionary = context.duplicate(true)
	return {
		"base": base_plan,
		"plan": plan_with,
		"context": context_copy,
		"preview": preview(plan_with, context_copy),
		"item_id": StringName(normalized_item.get("item_id", &"")),
		"item": normalized_item,
		"cancelled": false,
	}


## Cancel is a value operation: it returns the untouched base and its preview and
## mutates neither the proposal nor its base. A caller can drop the result.
static func cancel(proposal: Dictionary) -> Dictionary:
	var base_plan := normalize(proposal.get("base", {}))
	var context: Dictionary = {}
	var raw_context: Variant = proposal.get("context", {})
	if raw_context is Dictionary:
		context = (raw_context as Dictionary).duplicate(true)
	return {
		"plan": base_plan,
		"preview": preview(base_plan, context),
		"cancelled": true,
	}


# --- curb selection ----------------------------------------------------------


static func _curb_for(
	items: Array[Dictionary],
	street_source: Variant,
	street_supplied: bool,
	reach: float
) -> Dictionary:
	var result := {
		"ok": false,
		"supplied": street_supplied,
		"reason": "No street data was supplied." if not street_supplied else "No driveway end reaches a curb.",
		"candidate": {},
		"apron": {},
		"path_item_id": &"",
		"at_start": true,
		"reach_m": reach,
	}
	# Rank each endpoint: 2 = a valid curb and a valid apron, 1 = a valid curb
	# with an unusable apron, 0 = no valid curb. A farther valid connection beats
	# a nearer endpoint that sits on the road side or beyond the reach.
	var best_rank := -1
	var best_distance := INF
	var chosen: Dictionary = {}
	var chosen_apron: Dictionary = {}
	var chosen_at_start := true
	var chosen_id := &""
	for entry in items:
		var kind := StringName(entry.get("kind", &""))
		if kind != &"driveway" and kind != &"drive_through":
			continue
		var world: Dictionary = entry["world"]
		var details: Dictionary = world.get("details", {})
		if not bool(details.get("curb_connection", false)):
			continue
		var path: Dictionary = details.get("path", {})
		var points := SiteGeom.as_points(path.get("points", []))
		if points.size() < 2:
			continue
		var width := float(path.get("width_m", 4.0))
		for at_start in [true, false]:
			var endpoint: Vector2 = points[0] if at_start else points[points.size() - 1]
			var candidate := SiteStreet.curb_candidate(street_source, endpoint, reach)
			var rank := 0
			var apron := {}
			if bool(candidate.get("ok", false)):
				rank = 1
				var approach := SiteSpline.end_tangent(points, at_start)
				apron = SiteStreet.apron(candidate, endpoint, approach, width)
				if bool(apron.get("ok", false)):
					rank = 2
			var distance := float(candidate.get("distance_m", INF))
			if rank < best_rank:
				continue
			if rank == best_rank and distance >= best_distance:
				continue
			best_rank = rank
			best_distance = distance
			chosen = candidate
			chosen_apron = apron
			chosen_at_start = at_start
			chosen_id = StringName(entry.get("item_id", &""))
	if chosen.is_empty():
		return result
	var candidate_ok := bool(chosen.get("ok", false))
	var apron_ok := bool(chosen_apron.get("ok", false))
	var reason := ""
	if not candidate_ok:
		reason = str(chosen.get("reason", "The curb is out of reach."))
	elif not apron_ok:
		reason = str(chosen_apron.get("reason", "The curb apron is not usable."))
	result["ok"] = candidate_ok and apron_ok
	result["reason"] = reason
	result["candidate"] = chosen
	result["apron"] = chosen_apron
	result["path_item_id"] = chosen_id
	result["at_start"] = chosen_at_start
	return result


# --- persistence -------------------------------------------------------------


## Primitive-only form for BuildingBlueprint.authoring or a save section.
static func to_dict(plan: Variant) -> Dictionary:
	var safe := normalize(plan)
	var items: Array = []
	var source_items: Array[Dictionary] = safe["items"]
	for item in source_items:
		items.append(SiteCatalog.item_to_dict(item))
	var origin := SiteGeom.as_vector2(safe["origin"])
	return {
		"version": VERSION,
		"title": str(safe["title"]),
		"origin": [origin.x, origin.y],
		"rotation": float(safe["rotation"]),
		"items": items,
	}


static func from_dict(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return blank()
	var source: Dictionary = value
	var items: Array[Dictionary] = []
	var raw_items: Variant = source.get("items", [])
	if raw_items is Array:
		var rows: Array = raw_items
		for index in rows.size():
			if items.size() >= MAX_ITEMS:
				break
			var item := SiteCatalog.item_from_dict(rows[index], StringName("site_%d" % (index + 1)))
			if not item.is_empty():
				items.append(item)
	var origin := _decode_vector2(source.get("origin", Vector2.ZERO))
	var rotation := float(source.get("rotation", 0.0))
	return normalize({
		"version": VERSION,
		"title": str(source.get("title", DEFAULT_TITLE)),
		"origin": origin,
		"rotation": rotation,
		"items": items,
	})


## The reserved draft bucket (`features.site`) is an Array. One plan is stored as
## its single row, so no ExteriorDraft change is needed.
static func to_feature(plan: Variant) -> Array:
	return [to_dict(plan)]


static func from_feature(value: Variant) -> Dictionary:
	if value is Dictionary:
		return from_dict(value)
	if value is Array:
		var rows: Array = value
		if not rows.is_empty() and rows[0] is Dictionary:
			return from_dict(rows[0])
	return blank()


static func fingerprint(plan: Variant) -> int:
	return hash(var_to_bytes(to_dict(plan)))


# --- helpers -----------------------------------------------------------------


static func _bounds_of_loops(loops: Array[PackedVector2Array]) -> Rect2:
	var points := PackedVector2Array()
	for loop in loops:
		points.append_array(loop)
	return SiteGeom.bounds(points)


## The serialised origin is an [x, y] pair; a live value is a Vector2.
static func _decode_vector2(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array:
		var rows: Array = value
		if rows.size() >= 2:
			return Vector2(float(rows[0]), float(rows[1]))
	return Vector2.ZERO
