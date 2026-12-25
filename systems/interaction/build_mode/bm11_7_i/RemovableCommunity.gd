class_name RemovableCommunity
extends Resource
## A whole planned community as the bulldozer sees it: what goes when it goes.

const COMMUNITIES_KEY := &"communities"
const PLANNER_KEY := &"community_planner"
const DELETE_ACTION := "delete_community:%s"

var id: StringName = &""
var title := ""
var polygon := PackedVector2Array()
var lots: Array[ZoneParcel] = []
var streets: Array[RoadSegment] = []


## The planned community at `xz`, or null.
static func at(xz: Vector2) -> RemovableCommunity:
	var book := ServiceLocator.get_service(COMMUNITIES_KEY) as CommunityRegistry
	var plan := book.community_at(xz) if book != null else null
	return of(plan) if plan != null else null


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


func is_live() -> bool:
	var book := ServiceLocator.get_service(COMMUNITIES_KEY) as CommunityRegistry
	return book != null and book.has_community(id)


func get_inspect_title() -> String:
	return title


func get_world_anchor() -> Vector3:
	var middle := Vector2.ZERO
	for point in polygon:
		middle += point / polygon.size()
	return Vector3(middle.x, TerrainService.get_height_at(middle.x, middle.y), middle.y)


## "Oak Hills: 22 lots and 3 streets".
func summary() -> String:
	return "%s: %s and %s" % [title, _count(lots.size(), "lot"), _count(streets.size(), "street")]


## Why it has to stay, or "".
func problem() -> String:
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
