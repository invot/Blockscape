class_name PresetLibrary
extends RefCounted
## CP4.5 - the five original Blockscape starter presets (DESIGN.md §2 knob, §11 `presets`).
##
## One click gives the player a complete, good-looking starting plan. A preset is
## authored data (`data/community/presets/*.tres`, a `PlanParams` Resource each) plus the
## few facts a Resource cannot carry: its label, its copy, whether it owns the seed and
## its zone templates. This file owns those facts and the two seams:
##
##   `list()  -> Array[Dictionary]`   {id, label, description, thumbnail}
##   `apply(id, params, boundary) -> Dictionary`
##        {ok, id, params, keys, changed_keys, zones, zone_polygons, notes, reason}
##
## `apply()` returns a NEW parameter Dictionary in the `PlanParams.to_dict()` shape. It
## writes only `OWNED_KEYS`, so the caller's seed, profiles and setbacks survive a preset
## click; the seed is kept unless the preset sets one. Zone templates come back as
## validated `set_zone` records (DESIGN §6.6, §14.4) scaled into the caller's boundary,
## and a template that does not fit is skipped with a note instead of being squashed.
##
## `thumbnail` is built once per process by running the real pipeline on one canonical
## 160 x 120 m boundary (`PlanEvaluator.evaluate`, i.e. StreetSynth -> BlockExtractor ->
## AlleyCarver -> LotTiler). It is pure data (polylines plus the block rings the coverage
## check needs), deterministic for the same preset, and cached: `clear_cache()` exists
## only so a test can prove the rebuild is byte-identical.
##
## Every preset is an original Blockscape design. No name, shape or dimension is copied
## from another product's preset set.

const PRESET_DIR := "res://data/community/presets"
## The one fixture every thumbnail is generated on (DESIGN §7 preview budget scale).
const CANONICAL_WIDTH_M := 160.0
const CANONICAL_HEIGHT_M := 120.0
## A zone smaller than this is not a zone, it is a carving artefact.
const MIN_ZONE_AREA_M2 := 400.0
## A template keeps this share of its mapped area after clipping, or it is skipped: a
## commercial band cropped to a sliver would lie about the preset.
const ZONE_KEEP_RATIO := 0.6
const SET_ZONE_KIND := &"set_zone"

## The plan parameters every preset owns and writes. Deliberately narrow: a preset is a
## layout opinion, not a reset of the player's profiles, setbacks or seed.
const OWNED_KEYS: Array[StringName] = [
	&"pattern",
	&"block_length_m",
	&"lot_width_m",
	&"lot_depth_m",
	&"curviness",
	&"rear_alleys",
	&"garage",
	&"greenway",
]

## id -> thumbnail Dictionary. One entry per preset per process; the canonical fixture
## never changes, so the cache cannot go stale.
static var _thumbnails: Dictionary = {}


# --- catalog ----------------------------------------------------------------


## The five presets, in HUD order. `keys` is what `apply()` writes; `zone_templates`
## holds normalised polygons (0..1 in the boundary's bounding box) with the zone's
## category and parameter overrides.
static func catalog() -> Array[Dictionary]:
	var park := PackedVector2Array([
		Vector2(0.40, 0.38), Vector2(0.60, 0.38), Vector2(0.60, 0.62), Vector2(0.40, 0.62),
	])
	var high_street := PackedVector2Array([
		Vector2(0.05, 0.04), Vector2(0.95, 0.04), Vector2(0.95, 0.20), Vector2(0.05, 0.20),
	])
	return [
		_row(
			&"garden_suburb",
			"Garden Suburb",
			"Curving streets, 18 m frontages and a greenway spine. No rear alleys.",
			"garden_suburb.tres",
			true,
			4,
			[]
		),
		_row(
			&"alley_grid",
			"Alley Grid",
			"Straight grid, 12 m lots, a rear alley behind every block and rear-loaded garages.",
			"alley_grid.tres",
			false,
			0,
			[]
		),
		_row(
			&"courts",
			"Courts",
			"Branching courts with wide pie lots and side-turn garages on the corners.",
			"courts.tres",
			false,
			0,
			[]
		),
		_row(
			&"town_centre",
			"Town Centre",
			"Mixed core with a commercial high street and a central park at its heart.",
			"town_centre.tres",
			false,
			0,
			[
				{
					"key": &"town_centre_park",
					"category": CustomZonePlan.Category.PARK,
					"polygon": park,
					"params": {
						&"trail_density": &"moderate",
						&"perimeter_sidewalk": true,
						&"canopy_pct": 0.5,
					},
				},
				{
					"key": &"town_centre_commercial",
					"category": CustomZonePlan.Category.COMMERCIAL,
					"polygon": high_street,
					"params": {
						&"typology": &"strip",
						&"anchor": &"center",
						&"parking": &"court",
					},
				},
			]
		),
		_row(
			&"row_streets",
			"Row Streets",
			"Short grid blocks with 9.1 m row-house lots, rear alleys and rear garages.",
			"row_streets.tres",
			false,
			0,
			[]
		),
	]


## The HUD row: `{id, label, description, thumbnail}` (DESIGN §11). The thumbnail is
## generated on first call and cached; five presets cost five canonical evaluations
## once, not once per HUD refresh.
static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in catalog():
		var id := StringName(row["id"])
		out.append({
			"id": id,
			"label": String(row["label"]),
			"description": String(row["description"]),
			"thumbnail": thumbnail(id),
		})
	return out


## Thin aliases: the CP4.1 session loads this file by path and looks for `presets`,
## `get_presets` or `list_presets` (it cannot see `list()`'s name at compile time).
## Same rows, same cache, no extra generation.
static func presets() -> Array[Dictionary]:
	return list()


static func get_presets() -> Array[Dictionary]:
	return list()


static func list_presets() -> Array[Dictionary]:
	return list()


static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for row in catalog():
		out.append(StringName(row["id"]))
	return out


## The authored `PlanParams` for an id, or null when the id or its file is unknown.
## An independent copy: a caller may edit it without corrupting the catalogue or any later
## `apply()`. (`_load_params()` keeps the shared ResourceLoader instance private.)
static func get_preset(id: StringName) -> PlanParams:
	var row := _row_for(id)
	if row.is_empty():
		return null
	var preset := _load_params(row)
	return preset.duplicate_own() if preset != null else null


## The preset's catalog row, or `{}`. A consumer that needs the label without building
## the thumbnail uses this.
static func describe(id: StringName) -> Dictionary:
	var row := _row_for(id)
	if row.is_empty():
		return {}
	return {
		"id": StringName(row["id"]),
		"label": String(row["label"]),
		"description": String(row["description"]),
		"sets_seed": bool(row.get("sets_seed", false)),
		"seed": int(row.get("seed", 0)),
		"keys": (row.get("keys", []) as Array).duplicate(),
	}


# --- apply ------------------------------------------------------------------


## Merge one preset into `params` and return the new block.
##
## `boundary` is optional and additive to the seam in the prompt: the zone templates
## only need it, so the two-argument form still applies the parameters. An empty or
## unusable boundary skips the zones with a note rather than failing the preset.
##
## `existing_zone_keys` is the additive safety valve (CP4.5 review-fix): a template
## whose key is already in the plan is skipped with a note, so re-applying a preset or
## applying it over an authored zone of the same key never replaces the player's
## drawing. Pure: it mutates no Resource and reads no plan.
##
## Result keys: `ok`, `id`, `params` (PlanParams shape), `keys` (the preset's owned
## keys), `changed_keys` (those that actually differ from the caller's), `zones`
## (`set_zone` records ready for `apply_edit`), `zone_polygons`
## (`{key, category, zone, polygon}` for the preview), `notes`, `reason`.
static func apply(
	id: StringName,
	params: Dictionary,
	boundary: PackedVector2Array = PackedVector2Array(),
	existing_zone_keys: Array[StringName] = []
) -> Dictionary:
	var given := PlanParams.from_dict(params)
	var row := _row_for(id)
	if row.is_empty():
		return _result(false, id, given.to_dict(), [], [], [], ["unknown preset '%s'" % id], "unknown preset")
	var preset := _load_params(row)
	if preset == null:
		var missing := "preset file '%s' is missing or is not a PlanParams Resource" % String(row["file"])
		return _result(false, id, given.to_dict(), [], [], [], [missing], missing)

	var source := preset.to_dict()
	var merged := given.to_dict()
	var owned: Array[StringName] = []
	for key in OWNED_KEYS:
		merged[String(key)] = source[String(key)]
		owned.append(key)
	# The seed is the player's, unless the preset is a fixed composition (Garden
	# Suburb): a curving layout that reseeds on every click is not a starter preset.
	if bool(row.get("sets_seed", false)):
		merged["seed"] = int(row.get("seed", source["seed"]))
	else:
		merged["seed"] = given.seed
	var resolved := PlanParams.from_dict(merged).to_dict()

	var changed: Array[StringName] = []
	for key in owned:
		if resolved[String(key)] != given.to_dict()[String(key)]:
			changed.append(key)

	var scaled := _scaled_zones(row, boundary, existing_zone_keys)
	return _result(
		true,
		id,
		resolved,
		owned,
		changed,
		scaled["zones"],
		scaled["notes"],
		"",
		scaled["polygons"]
	)


## Additive preset application on an OPEN plan: the seam a session should use instead of
## replacing the plan (CP4.5 review-fix). It writes only `plan.params` (the preset's owned
## keys, seed policy honoured) and appends preset zones whose keys are not already present.
## It never touches `plan.edges`, `plan.entries`, `plan.overrides`, `plan.manual_counter`,
## `plan.key_to_segment_ids`, `plan.key_to_node_ids`, `plan.key_to_parcel_ids`, `plan.name`,
## `plan.id` or the committed/draft flags, so authored zones, manual pins and the saved
## key-to-id maps survive a preset click exactly as they were.
##
## `boundary` defaults to the plan's own boundary polygon; a plan without a closed
## boundary skips the zone templates with a note (the parameters still apply).
##
## Result keys: `ok`, `id`, `params` (the plan's new dict), `changed_keys`, `zones_added`,
## `notes`, `reason`.
static func apply_to_plan(
	plan: CommunityPlan,
	id: StringName,
	boundary: PackedVector2Array = PackedVector2Array()
) -> Dictionary:
	if plan == null:
		return {
			"ok": false, "id": id, "params": {}, "changed_keys": [], "zones_added": [],
			"notes": [], "reason": "no plan to apply the preset to",
		}
	plan.sanitise()
	var ring := boundary
	if ring.size() < 3:
		ring = ArcEdgeMath.boundary_polygon(_plan_edge_rows(plan))
	var existing: Array[StringName] = []
	for zone in plan.zones:
		if zone != null:
			existing.append(zone.key)
	var applied := apply(id, plan.params.to_dict(), ring, existing)
	if not bool(applied["ok"]):
		return {
			"ok": false, "id": id, "params": plan.params.to_dict(), "changed_keys": [],
			"zones_added": [], "notes": applied["notes"], "reason": applied["reason"],
		}
	plan.params = PlanParams.from_dict(applied["params"])
	var added: Array[Dictionary] = []
	for raw in applied["zones"] as Array:
		var record: Dictionary = raw
		var zone := CustomZonePlan.new()
		zone.key = StringName(record["key"])
		zone.category = int(record["category"])
		for edge_row in record["edges"] as Array:
			zone.edges.append(CommunityEdge.from_dict(edge_row))
		zone.params = PlanParams.copy_plain(record["params"])
		plan.zones.append(zone)
		added.append(record)
	return {
		"ok": true,
		"id": id,
		"params": plan.params.to_dict(),
		"changed_keys": applied["changed_keys"],
		"zones_added": added,
		"notes": applied["notes"],
		"reason": "",
	}


# --- thumbnail --------------------------------------------------------------


## The canonical fixture every preset is drawn on: a 160 x 120 m rectangle centred on
## the district origin, CCW in (x, z).
static func canonical_boundary() -> PackedVector2Array:
	var half := Vector2(CANONICAL_WIDTH_M, CANONICAL_HEIGHT_M) * 0.5
	return Geom2D.to_ccw(PackedVector2Array([
		Vector2(-half.x, -half.y),
		Vector2(half.x, -half.y),
		Vector2(half.x, half.y),
		Vector2(-half.x, half.y),
	]))


## The two road entries the thumbnail fixture uses, so every preset is compared on the
## same access and the same collector (DESIGN §6.2: two entries run an MST collector).
static func canonical_entries() -> Array[Dictionary]:
	return [
		{"id": &"e1", "mode": &"road", "pos": Vector2(-40.0, -60.0), "inward": Vector2(0.0, 1.0)},
		{"id": &"e2", "mode": &"road", "pos": Vector2(40.0, 60.0), "inward": Vector2(0.0, -1.0)},
	]


## A whole `CommunityPlan` snapshot (`CommunityPlan.to_snapshot()` shape) for the preset on
## the canonical fixture: the other side of the CP4.1 handoff, which feeds
## `session.load_plan(snapshot)` and therefore needs boundary edges, entries, params and
## zones, not only a parameter Dictionary. `{}` for an unknown id.
##
## This is a STARTING plan: `load_plan()` replaces whatever was open, so a session that
## already holds authoured zones, overrides or manual pins must use `apply_to_plan()`
## instead (CP4.5 review-fix), which merges the preset without touching them.
static func plan_snapshot(id: StringName) -> Dictionary:
	var row := _row_for(id)
	var preset := _load_params(row) if not row.is_empty() else null
	if preset == null:
		return {}
	var boundary := canonical_boundary()
	var plan := CommunityPlan.new()
	plan.id = StringName("preset_%s" % id)
	plan.name = String(row["label"])
	for index in boundary.size():
		var edge := CommunityEdge.new()
		edge.start = boundary[index]
		edge.end = boundary[(index + 1) % boundary.size()]
		plan.edges.append(edge)
	pad_entries(plan)
	plan.params = PlanParams.from_dict(preset.to_dict())
	var applied := apply(id, plan.params.to_dict(), boundary)
	for raw in applied["zones"] as Array:
		var record: Dictionary = raw
		var zone := CustomZonePlan.new()
		zone.key = StringName(record["key"])
		zone.category = int(record["category"])
		for edge_row in record["edges"] as Array:
			zone.edges.append(CommunityEdge.from_dict(edge_row))
		zone.params = PlanParams.copy_plain(record["params"])
		plan.zones.append(zone)
	plan.sanitise()
	return plan.to_snapshot()


## The canonical access: two road entries on opposite edges (the fixture every preset and
## every thumbnail shares).
static func pad_entries(plan: CommunityPlan) -> void:
	for pair in [[&"entry_1", 0, 0.25], [&"entry_2", 2, 0.35]]:
		var entry := EntryNode.new()
		entry.id = pair[0]
		entry.edge_index = int(pair[1])
		entry.t_along_edge = float(pair[2])
		plan.entries.append(entry)


## The canonical preview snapshot for a parameter block and its zone rows:
## `{revision, name, edges, entries, params, zones, overrides}` in the plain-data shape
## `PlanEvaluator.evaluate()` and the session's preview both consume. Two road entries on
## opposite edges, so every preset is drawn with the same collector (DESIGN §6.2).
static func canonical_snapshot(params: Dictionary, zones: Array = []) -> Dictionary:
	var boundary := canonical_boundary()
	var edges: Array[Dictionary] = []
	for index in boundary.size():
		edges.append({
			"start": boundary[index],
			"end": boundary[(index + 1) % boundary.size()],
			"curve_t": 0.5,
			"bulge_h": 0.0,
		})
	return {
		"revision": 1,
		"name": "Preset thumbnail",
		"edges": edges,
		"entries": [
			{"id": "e1", "edge_index": 0, "t_along_edge": 0.25, "mode": 0},
			{"id": "e2", "edge_index": 2, "t_along_edge": 0.35, "mode": 0},
		],
		"params": params,
		"zones": zones,
		"overrides": [],
	}


## A preset's thumbnail, built once and cached. Keys: `ok`, `id`, `boundary`,
## `streets` (Array[PackedVector2Array] centrelines), `lots` (Array[PackedVector2Array]
## lot rings), `zones` (Array[PackedVector2Array]), `blocks` (`{key, polygon, holes}`
## rows, the fixture the coverage check reads) and `counts`.
##
## The cache holds the immutable built dictionary; every call returns an independent deep
## copy, so a caller that edits or clears what it got (a HUD drawing pass, a test) cannot
## corrupt the catalogue or a later `list()`.
static func thumbnail(id: StringName) -> Dictionary:
	if not _thumbnails.has(id):
		_thumbnails[id] = _build_thumbnail(id)
	var copy: Variant = PlanParams.copy_plain(_thumbnails[id])
	return copy if copy is Dictionary else {}


## Drop the cache. Only tests use this, to prove that a cold build equals a warm one.
static func clear_cache() -> void:
	_thumbnails.clear()


# --- internals: catalog -----------------------------------------------------


static func _row(
	id: StringName,
	label: String,
	description: String,
	file: String,
	sets_seed: bool,
	seed: int,
	zone_templates: Array
) -> Dictionary:
	return {
		"id": id,
		"label": label,
		"description": description,
		"file": file,
		"sets_seed": sets_seed,
		"seed": seed,
		"keys": OWNED_KEYS.duplicate(),
		"zone_templates": zone_templates,
	}


static func _row_for(id: StringName) -> Dictionary:
	for row in catalog():
		if StringName(row["id"]) == id:
			return row
	return {}


static func _load_params(row: Dictionary) -> PlanParams:
	var path := "%s/%s" % [PRESET_DIR, String(row.get("file", ""))]
	if not ResourceLoader.exists(path):
		return null
	var resource: Resource = load(path)
	if resource == null or not (resource is PlanParams):
		return null
	return resource as PlanParams


# --- internals: zones -------------------------------------------------------


## Scale every zone template into `boundary`'s bounding box, clip it to the boundary and
## keep it only when enough of the intended shape survives. A template whose key is in
## `existing_keys` is skipped and noted: the authored zone of that key wins. Returns
## `{zones: Array[Dictionary], polygons: Array[Dictionary], notes: Array[String]}`.
static func _scaled_zones(
	row: Dictionary,
	boundary: PackedVector2Array,
	existing_keys: Array[StringName] = []
) -> Dictionary:
	var records: Array[Dictionary] = []
	var polygons: Array[Dictionary] = []
	var notes: Array[String] = []
	var templates: Array = row.get("zone_templates", []) as Array
	if templates.is_empty():
		return {"zones": records, "polygons": polygons, "notes": notes}
	var ring := Geom2D.to_ccw(boundary)
	if ring.size() < 3 or not Geom2D.is_simple(ring):
		notes.append("no usable boundary: zone templates skipped.")
		return {"zones": records, "polygons": polygons, "notes": notes}
	for raw in templates:
		if not (raw is Dictionary):
			continue
		var template: Dictionary = raw
		var key := StringName(template.get("key", &""))
		if existing_keys.has(key):
			notes.append("zone '%s' already exists; the authored zone was kept." % key)
			continue
		var scaled := _scale_template(template, ring)
		var polygon: Variant = scaled.get("polygon", PackedVector2Array())
		if polygon is PackedVector2Array and (polygon as PackedVector2Array).size() < 3:
			notes.append("%s: zone '%s' does not fit this boundary (%s); skipped." % [
				String(row.get("label", row.get("id", "preset"))), key, String(scaled.get("reason", "")),
			])
			continue
		var category := int(template.get("category", CustomZonePlan.Category.RESIDENTIAL))
		var zone_polygon: PackedVector2Array = polygon
		records.append({
			"kind": SET_ZONE_KIND,
			"key": key,
			"category": category,
			"edges": _edge_rows(zone_polygon),
			"params": _zone_params(category, template),
		})
		polygons.append({
			"key": key,
			"category": category,
			"zone": CustomZonePlan.zone_value(category),
			"polygon": zone_polygon,
		})
	return {"zones": records, "polygons": polygons, "notes": notes}


## Clipped polygon plus the reason when nothing survives. The mapped ring must keep
## `ZONE_KEEP_RATIO` of its area and reach `MIN_ZONE_AREA_M2`, or the preset would lie
## about the zone it promised.
static func _scale_template(template: Dictionary, boundary: PackedVector2Array) -> Dictionary:
	var normalised: PackedVector2Array = template.get("polygon", PackedVector2Array())
	if normalised.size() < 3:
		return {"reason": "template polygon is empty"}
	var bounds := _bounds(boundary)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return {"reason": "boundary has no area"}
	var mapped := PackedVector2Array()
	for point in normalised:
		mapped.append(bounds.position + Vector2(point.x * bounds.size.x, point.y * bounds.size.y))
	mapped = Geom2D.to_ccw(mapped)
	var mapped_area := absf(Geom2D.signed_area(mapped))
	if mapped_area < MIN_ZONE_AREA_M2:
		return {"reason": "only %.0f m2 available" % mapped_area}
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in Geometry2D.intersect_polygons(boundary, mapped):
		var cleaned := FrontageLoop.clean_ring(piece)
		var area := Geom2D.signed_area(cleaned)
		if area > best_area:
			best = cleaned
			best_area = area
	if best.size() < 3:
		return {"reason": "no overlap with the boundary"}
	if best_area < MIN_ZONE_AREA_M2:
		return {"reason": "only %.0f m2 survives the boundary" % best_area}
	if best_area < ZONE_KEEP_RATIO * mapped_area:
		return {"reason": "%.0f%% of the template survives the boundary" % (100.0 * best_area / mapped_area)}
	return {"polygon": Geom2D.to_ccw(best), "reason": ""}


static func _plan_edge_rows(plan: CommunityPlan) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for edge in plan.edges:
		if edge != null:
			rows.append(edge.to_dict())
	return rows


static func _zone_params(category: int, template: Dictionary) -> Dictionary:
	var params := CustomZonePlan.default_params(category)
	var overrides: Variant = template.get("params", {})
	if overrides is Dictionary:
		for key in (overrides as Dictionary).keys():
			params[key] = PlanParams.copy_plain((overrides as Dictionary)[key])
	return PlanParams.copy_plain(params)


## Straight `CommunityEdge` rows around a closed CCW ring (DESIGN §5.1, §6.6).
static func _edge_rows(ring: PackedVector2Array) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index in ring.size():
		rows.append({
			"start": ring[index],
			"end": ring[(index + 1) % ring.size()],
			"curve_t": 0.5,
			"bulge_h": 0.0,
		})
	return rows


# --- internals: thumbnail ---------------------------------------------------


static func _build_thumbnail(id: StringName) -> Dictionary:
	var row := _row_for(id)
	var preset := _load_params(row) if not row.is_empty() else null
	if preset == null:
		return {
			"ok": false,
			"id": id,
			"boundary": PackedVector2Array(),
			"streets": [],
			"lots": [],
			"zones": [],
			"blocks": [],
			"counts": {"lots": 0, "blocks": 0, "streets": 0, "zones": 0},
		}
	var boundary := canonical_boundary()
	var params := PlanParams.from_dict(preset.to_dict()).to_dict()
	var scaled := _scaled_zones(row, boundary)
	var result := PlanEvaluator.evaluate(canonical_snapshot(params, scaled["zones"]))

	var streets: Array[PackedVector2Array] = []
	var graph: Dictionary = result.get("street_graph", {})
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() >= 2:
			streets.append(points)

	var lots: Array[PackedVector2Array] = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		var polygon: PackedVector2Array = lot.get("polygon", PackedVector2Array())
		if polygon.size() >= 3:
			lots.append(polygon)

	var block_rows: Array[Dictionary] = []
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		block_rows.append({
			"key": block.get("key", &""),
			"polygon": block.get("polygon", PackedVector2Array()),
			"holes": block.get("holes", []),
		})

	var zones: Array[PackedVector2Array] = []
	for raw in result.get("zones", []) as Array:
		var zone: Dictionary = raw
		var zone_polygon: PackedVector2Array = zone.get("polygon", PackedVector2Array())
		if zone_polygon.size() >= 3:
			zones.append(zone_polygon)

	return {
		"ok": true,
		"id": id,
		"boundary": boundary,
		"streets": streets,
		"lots": lots,
		"zones": zones,
		"blocks": block_rows,
		"counts": {
			"lots": lots.size(),
			"blocks": block_rows.size(),
			"streets": streets.size(),
			"zones": zones.size(),
		},
	}


# --- internals: helpers -----------------------------------------------------


static func _result(
	ok: bool,
	id: StringName,
	params: Dictionary,
	keys: Array[StringName],
	changed: Array[StringName],
	zones: Array,
	notes: Array[String],
	reason: String,
	polygons: Array = []
) -> Dictionary:
	return {
		"ok": ok,
		"id": id,
		"params": params,
		"keys": keys,
		"changed_keys": changed,
		"zones": zones,
		"zone_polygons": polygons if not polygons.is_empty() else [],
		"notes": notes,
		"reason": reason,
	}


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	return bounds
