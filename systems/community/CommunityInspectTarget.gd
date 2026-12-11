class_name CommunityInspectTarget
extends RefCounted
## CP5.1 - a committed community as an inspectable (skills/01 §7).
##
## Duck-typed, exactly like `ZoneParcel` and `RoadInspectTarget`: the HUD renders the
## rows and routes the action ids back to `EventBus.action_requested`, so no `ui/` file
## imports a planner script. Rows: lots, built lots, area, streets. Actions: Edit and
## Delete, which `CommunityRoot` answers (`edit_community` / `delete_community`, with the
## target object carrying the community id).
##
## `from_parcel()` is the "select a community lot, expose its community" path: a
## community lot names its `community_id`, and the registry resolves the plan. The HUD
## hook that swaps a parcel selection for this target is lane H's (flagged in the CP5.1
## report), because `ui/**` is outside lane P's grant.

const KIND := &"community"
const EDIT_ACTION := &"edit_community"
const DELETE_ACTION := &"delete_community"

var plan: CommunityPlan = null
var _registry: CommunityRegistry = null


static func for_plan(source: CommunityPlan, registry: CommunityRegistry = null) -> CommunityInspectTarget:
	if source == null or source.id == &"":
		return null
	var target := CommunityInspectTarget.new()
	target.plan = source
	target._registry = registry
	return target


static func for_community(id: StringName, registry: CommunityRegistry = null) -> CommunityInspectTarget:
	var book := _resolve_registry(registry)
	if book == null:
		return null
	return for_plan(book.get_community(id), book)


## The community a community-owned lot belongs to, or null for an ordinary lot.
static func from_parcel(parcel: ZoneParcel, registry: CommunityRegistry = null) -> CommunityInspectTarget:
	if parcel == null or parcel.community_id == &"":
		return null
	return for_community(parcel.community_id, registry)


func get_community_id() -> StringName:
	return plan.id if plan != null else &""


func get_plan() -> CommunityPlan:
	return plan


# --- inspectable contract §7 ------------------------------------------------

func get_inspect_kind() -> StringName:
	return KIND


func get_inspect_title() -> String:
	if plan == null:
		return "Community"
	if not plan.name.is_empty():
		return plan.name
	return "Community %s" % String(plan.id)


func get_inspect_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var lots := _lots()
	var built := _built_count(lots)
	rows.append({"label": "Lots", "value": str(lots.size()), "tone": 0})
	rows.append({"label": "Built", "value": str(built), "tone": 1 if built > 0 else 0})
	rows.append({"label": "Area", "value": _area_text(), "tone": 0})
	rows.append({"label": "Streets", "value": str(_street_count()), "tone": 0})
	return rows


func get_inspect_actions() -> Array[Dictionary]:
	return [
		{"id": EDIT_ACTION, "label": "Edit"},
		{"id": DELETE_ACTION, "label": "Delete"},
	]


## The HUD anchors the card on this. The plan's own boundary centroid, on the ground.
func get_centroid() -> Vector3:
	var polygon := WorldSnapshot.plan_polygon(plan)
	if polygon.size() < 3:
		return Vector3.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	var centre := sum / float(polygon.size())
	return Vector3(centre.x, TerrainService.get_height_at(centre.x, centre.y), centre.y)


# --- numbers ----------------------------------------------------------------

func _lots() -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	if plan == null:
		return out
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("community_parcels"):
		var rows: Variant = parcels.call("community_parcels", plan.id)
		if rows is Array:
			for raw in rows as Array:
				if raw is ZoneParcel:
					out.append(raw as ZoneParcel)
	if not out.is_empty():
		return out
	# No live manager (a test, or a headless read): the committed map is the truth.
	for key in plan.key_to_parcel_ids.keys():
		var values: Variant = plan.key_to_parcel_ids[key]
		if values is Array:
			for raw in values as Array:
				var parcel := ZoneParcel.new()
				parcel.id = StringName(str(raw))
				parcel.community_id = plan.id
				parcel.lot_key = StringName(str(key))
				out.append(parcel)
	return out


func _built_count(lots: Array[ZoneParcel]) -> int:
	var built := 0
	for parcel in lots:
		if parcel != null and not parcel.get_building_ids().is_empty():
			built += 1
	return built


func _area_text() -> String:
	var polygon := WorldSnapshot.plan_polygon(plan)
	if polygon.size() < 3:
		return "0 m²"
	var area := int(round(absf(Geom2D.signed_area(polygon))))
	return "%s m²" % _thousands(area)


func _street_count() -> int:
	if plan == null:
		return 0
	var ids := {}
	for key in plan.key_to_segment_ids.keys():
		var values: Variant = plan.key_to_segment_ids[key]
		if values is Array:
			for raw in values as Array:
				var id := StringName(str(raw))
				if id != &"":
					ids[id] = true
	return ids.size()


static func _thousands(value: int) -> String:
	var text := str(absi(value))
	var out := ""
	var count := 0
	for index in range(text.length() - 1, -1, -1):
		out = text[index] + out
		count += 1
		if count % 3 == 0 and index > 0:
			out = "," + out
	return ("-" if value < 0 else "") + out


static func _resolve_registry(registry: CommunityRegistry) -> CommunityRegistry:
	if registry != null:
		return registry
	return ServiceLocator.get_service(&"communities") as CommunityRegistry
