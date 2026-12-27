class_name RemovableCommunity
extends Resource
## A whole community as the bulldozer sees it: what goes when it goes.
## Two kinds share this one row:
##   * a planned community (CommunityRegistry plan): its lots and owned streets;
##   * a zoned area from the Zone community tool (ParcelManager): the polygon alone.
## Both are chosen only under the Communities kind and go only by two clicks. A planned
## community is asked from CommunityRoot (`delete_community:<id>`); a zoned area from
## ParcelRoot (`delete_zone_community:<id>`), with the Zone community tool's own command.

const COMMUNITIES_KEY := &"communities"
const PLANNER_KEY := &"community_planner"
const DELETE_ACTION := "delete_community:%s"
const ZONE_DELETE_ACTION := "delete_zone_community:%s"

var id: StringName = &""
var title := ""
var zoned := false ## true for a zoned area of the Zone community tool, false for a plan
var polygon := PackedVector2Array()
var lots: Array[ZoneParcel] = []
var streets: Array[RoadSegment] = []


## The planned community at `xz`, or null.
static func at(xz: Vector2) -> RemovableCommunity:
	var book := ServiceLocator.get_service(COMMUNITIES_KEY) as CommunityRegistry
	var plan := book.community_at(xz) if book != null else null
	return of(plan) if plan != null else null


## A zoned area (Zone community tool) at `xz`, or null. Asked after `at()`: a planned
## community wins where both cover the point.
static func zone_at(xz: Vector2) -> RemovableCommunity:
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method(&"community_at"):
		return null
	var area: Variant = parcels.call(&"community_at", xz)
	if not area is Dictionary or (area as Dictionary).is_empty():
		return null
	return of_zone(area as Dictionary)


static func of(plan: CommunityPlan) -> RemovableCommunity:
	var out := RemovableCommunity.new()
	out.id = plan.id
	out.title = plan.name if not plan.name.is_empty() else "this community"
	out.polygon = WorldSnapshot.plan_polygon(plan)
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	if parcels != null:
		out.lots = parcels.community_parcels(plan.id)
	# Roads that were there before the community stay, as CommunityRoot decides.
	var planner: Object = ServiceLocator.get_service(PLANNER_KEY)
	var keep: Array = planner.call(&"adopted_segment_ids", plan) if planner != null else []
	for segment_id in CommunityRoadEdit.owned_segment_ids(plan, keep):
		var segment := RoadService.get_segment(segment_id)
		if segment != null:
			out.streets.append(segment)
	return out


static func of_zone(area: Dictionary) -> RemovableCommunity:
	var out := RemovableCommunity.new()
	out.zoned = true
	out.id = StringName(str(area.get("id", &"")))
	out.title = str(area.get("name", "")).strip_edges()
	if out.title.is_empty():
		out.title = "Community"
	var points: Variant = area.get("polygon", PackedVector2Array())
	if points is PackedVector2Array:
		out.polygon = points as PackedVector2Array
	return out


func is_live() -> bool:
	if zoned:
		var parcels := ServiceLocator.get_service(&"parcels")
		if parcels == null or not parcels.has_method(&"get_community"):
			return false
		var area: Variant = parcels.call(&"get_community", id)
		return area is Dictionary and not (area as Dictionary).is_empty()
	var book := ServiceLocator.get_service(COMMUNITIES_KEY) as CommunityRegistry
	return book != null and book.has_community(id)


func get_inspect_title() -> String:
	return title


func get_world_anchor() -> Vector3:
	if polygon.is_empty():
		return Vector3.ZERO
	var middle := Vector2.ZERO
	for point in polygon:
		middle += point / polygon.size()
	return Vector3(middle.x, TerrainService.get_height_at(middle.x, middle.y), middle.y)


## "Oak Hills: 22 lots and 3 streets" or "North Field: 1,600 m²".
func summary() -> String:
	if zoned:
		return "%s: %d m²" % [title, roundi(absf(Geom2D.signed_area(polygon)))]
	return "%s: %s and %s" % [title, _count(lots.size(), "lot"), _count(streets.size(), "street")]


## Why it has to stay, or "". A planned community needs its houses gone; a zoned area
## needs its lots gone (the Zone community tool's own rule).
func problem() -> String:
	if zoned:
		var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
		return CommunityCommand.delete_problem(parcels, id)
	var homes := {}
	for lot in lots:
		for home in lot.building_ids:
			homes[home] = true
	if homes.is_empty():
		return ""
	return "%s still has %s. Bulldoze %s first." % [
		title[0].to_upper() + title.substr(1), _count(homes.size(), "building"), "it" if homes.size() == 1 else "them"]


static func _count(count: int, noun: String) -> String:
	return "%d %s%s" % [count, noun, "" if count == 1 else "s"]
