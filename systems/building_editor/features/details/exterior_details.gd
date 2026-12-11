class_name ExteriorDetails
extends RefCounted
## The public Exterior Details seam for BC3.3 (lane B).
##
## The Studio catalog reads `catalog_entries()` (rows already shaped like the
## tolerant CreatorCatalog normalizer). A session survives through
## `encode_bucket()` / `decode_bucket()`, which produce primitive-only records for
## the draft's reserved `details` bucket and for BuildingBlueprint.authoring.
## The assembly calls `assemble_bucket()` (or `evaluate()` per placement) with the
## story rows it already publishes; the result carries mesh parts, walk-surface
## anchors, issues, quantities and an integer-cent breakdown.
##
## Nothing here writes navigation, input, saves or the treasury. The only service
## read is `ServiceLocator.get_service(&"mobility") != null`, reported as
## `navigation_available` so a caller knows whether walk-surface anchors have a
## consumer today.

const BUCKET_KEY := &"details"
const MAX_PLACEMENTS := 64


# --- catalog -----------------------------------------------------------------


static func descriptors() -> Array[DetailDescriptor]:
	return DetailsCatalog.descriptors()


static func descriptor(descriptor_id: StringName) -> DetailDescriptor:
	return DetailsCatalog.descriptor(descriptor_id)


static func catalog_entries() -> Array[Dictionary]:
	return DetailsCatalog.catalog_entries()


static func kits() -> Array[Dictionary]:
	return DetailsCatalog.kits()


static func material_slots(descriptor_id: StringName) -> Array[Dictionary]:
	return DetailsCatalog.material_slots(descriptor_id)


static func make_placement(
	descriptor_id: StringName,
	story_id: StringName,
	anchor_kind: StringName,
	point: Vector2,
	source_id: StringName = &""
) -> DetailPlacement:
	return DetailsCatalog.make_placement(descriptor_id, story_id, anchor_kind, point, source_id)


static func apply_kit(placement: DetailPlacement, kit_id: StringName) -> bool:
	return DetailsCatalog.apply_kit(placement, kit_id)


# --- authoring storage -------------------------------------------------------


## Primitive-only records for the `details` bucket. Accepts placements, dictionaries
## or a mix; a malformed row is skipped, never half-written.
static func encode_bucket(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is DetailPlacement:
				out.append((raw as DetailPlacement).to_dict())
			elif raw is Dictionary:
				var placement := DetailPlacement.from_dict(raw as Dictionary)
				if placement != null:
					out.append(placement.to_dict())
			if out.size() >= MAX_PLACEMENTS:
				break
	return out


## Read a stored bucket back into placements. Also accepts `{items: [...]}` and a
## single placement dictionary, so an early or hand-edited save still opens.
static func decode_bucket(value: Variant) -> Array[DetailPlacement]:
	var out: Array[DetailPlacement] = []
	var rows: Variant = value
	if rows is Dictionary:
		var container: Dictionary = rows
		rows = container.get("items", null) if container.has("items") else [container]
	if not (rows is Array):
		return out
	for raw in rows as Array:
		if raw is DetailPlacement:
			out.append((raw as DetailPlacement).copy())
		elif raw is Dictionary:
			var placement := DetailPlacement.from_dict(raw as Dictionary)
			if placement != null:
				out.append(placement)
		if out.size() >= MAX_PLACEMENTS:
			break
	return out


# --- evaluation --------------------------------------------------------------


## Solve one placement against the assembly's values. `context` is the shape
## documented in DetailsSolver: story rows, terrain samples and an available run.
static func evaluate(placement: DetailPlacement, context: Dictionary) -> Dictionary:
	if placement == null:
		return {}
	return DetailsSolver.evaluate(placement, _with_navigation(context))


## Solve a whole stored bucket. Aggregates issues, cost lines, quantities and the
## walk surfaces a navigation consumer would want. `ok` and `usable` are true only
## when no placement is blocked; a blocked placement stays in `details` so its
## issues are visible, but adds no geometry and no cost.
static func assemble_bucket(value: Variant, context: Dictionary) -> Dictionary:
	var placements := decode_bucket(value)
	var prepared := _with_navigation(context)
	var details: Array[Dictionary] = []
	var issues: Array[Dictionary] = []
	var cost_items: Array[Dictionary] = []
	var walk_surfaces: Array[Dictionary] = []
	var quantities: Dictionary = {}
	var total_cents := 0
	var blocking := false
	for placement in placements:
		var result := DetailsSolver.evaluate(placement, prepared)
		if result.is_empty():
			continue
		details.append(result)
		total_cents += int(result.get("cost_cents", 0))
		if bool(result.get("blocking", false)):
			blocking = true
		for raw in result.get("issues", []) as Array:
			if raw is Dictionary:
				issues.append(raw as Dictionary)
		for raw in result.get("cost_items", []) as Array:
			if raw is Dictionary:
				cost_items.append(raw as Dictionary)
		for raw in result.get("walk_surfaces", []) as Array:
			if raw is Dictionary:
				walk_surfaces.append(raw as Dictionary)
		var row: Variant = result.get("quantities", {})
		if row is Dictionary:
			for key in (row as Dictionary).keys():
				var name := str(key)
				var cell: Variant = (row as Dictionary)[key]
				if cell is int or cell is float:
					quantities[name] = quantities.get(name, 0) + cell
	return {
		"ok": not blocking,
		"details": details,
		"placement_count": details.size(),
		"issues": issues,
		"blocking": blocking,
		"usable": not blocking,
		"cost_items": cost_items,
		"cost_cents": total_cents,
		"quantities": quantities,
		"walk_surfaces": walk_surfaces,
		"navigation_available": bool(prepared.get("navigation_available", false)),
	}


## Mesh for one solved detail. One ArrayMesh, one surface per palette material.
static func build_mesh(resolved: Dictionary) -> ArrayMesh:
	return DetailsMesh.build(resolved)


## Convenience for the Studio and tests: a context from the story rows the
## assembly already publishes, with flat terrain at `terrain_height`.
static func context_from_stories(stories: Array, terrain_height: float = 0.0) -> Dictionary:
	var rows: Array[Dictionary] = []
	for raw in stories:
		if raw is Dictionary:
			rows.append((raw as Dictionary).duplicate(true))
	return {
		"stories": rows,
		"terrain": {"height": terrain_height},
	}


## True when a navigation service is registered today. Read-only: this module
## never writes navigation, it only says whether the walk surfaces have a consumer.
static func navigation_available() -> bool:
	return ServiceLocator.get_service(&"mobility") != null


static func _with_navigation(context: Dictionary) -> Dictionary:
	var out := context.duplicate(true)
	if not out.has("navigation_available"):
		out["navigation_available"] = navigation_available()
	return out
