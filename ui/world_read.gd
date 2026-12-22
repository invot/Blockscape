class_name WorldRead
extends RefCounted
## Read-only, duck-typed adapter for the HUD (skill 07 §6, contract §1).
##
## The HUD may read systems through services and facades but never import them, and
## Wave 1 lanes land one at a time: a missing method is "no data yet", not an error.
## Every getter here therefore answers with an empty value instead of pushing an
## error, and every property read is checked against get_property_list() so an
## unknown member never logs a warning.
##
## Kept in one place so the flyout and the minimap cannot drift into two different
## guesses about what a ParcelManager or a RoadSegment looks like.

## ZoneParcel.Zone is an int enum (data/ZoneParcel.gd). ui/ may not import the enum,
## so this array mirrors its order once; a new enum value lands here with a test
## that selects a real ZoneParcel.
const ZONE_IDS := [&"residential", &"commercial", &"civic", &"industrial", &"park"]

## The zone colours used by the minimap and the community groupings.
const ZONE_COLORS := {
	&"residential": Color("a9c6e8"),
	&"commercial": Color("e8d3a0"),
	&"industrial": Color("c3b4dd"),
	&"mixed": Color("b8d8cf"),
	&"park": Color("b7dcb9"),
	&"green": Color("b7dcb9"),
	&"civic": Color("c9d4e0"),
	&"utility": Color("d8c8b8"),
}

## How far up from the road network a profile library is looked for. RoadRoot owns
## both and holds the network as a direct child, so one parent is the real answer;
## the spare steps survive a container between them, and stop an unrelated node chain
## from being walked to the scene root.
const LIBRARY_WALK_DEPTH := 4


# --- services ---------------------------------------------------------------

static func parcels() -> Array:
	var manager: Object = ServiceLocator.get_service(&"parcels")
	if manager == null:
		return []
	var value: Variant = read_member(manager, ["get_parcels"])
	if value is Array:
		return value as Array
	if value is Dictionary:
		return (value as Dictionary).values()
	return []


static func parcel_count() -> int:
	var manager: Object = ServiceLocator.get_service(&"parcels")
	if manager == null:
		return 0
	for method in ["get_parcel_count", "get_count"]:
		if manager.has_method(method):
			var value: Variant = manager.call(method)
			if value is int or value is float:
				return maxi(0, int(value))
	return parcels().size()


static func buildings() -> Object:
	return ServiceLocator.get_service(&"buildings")


## Blueprint ids of the placed buildings (BuildingRegistry.get_types()), so the
## Build flyout reflects what the district actually contains.
static func building_types() -> Array[StringName]:
	var registry: Object = buildings()
	var out: Array[StringName] = []
	if registry == null:
		return out
	var value: Variant = read_member(registry, ["get_catalog_types", "get_types", "get_building_types"])
	if not (value is Array):
		return out
	for item in value as Array:
		var type_id := StringName(str(item))
		if type_id != &"" and not out.has(type_id):
			out.append(type_id)
	return out


## The Landscape > Roads picker rows, or [] without a road lane.
static func road_picker_variants() -> Array:
	var value: Variant = read_member(RoadService, ["get_picker_variants"])
	return value as Array if value is Array else []


## The cross-section id the road tool will lay next, while it is the active tool.
static func road_picked_variant() -> StringName:
	var tool := ToolService.get_active_tool()
	if tool == null or tool.tool_id != &"road":
		return &""
	var draft: Variant = read_property(tool, ["draft"])
	if draft is Object and is_instance_valid(draft):
		return StringName(str((draft as Object).get("profile_id")))
	return &""


## Which lot types fill themselves: {off: zone ids, locked: a scenario decides}.
static func auto_fill() -> Dictionary:
	var manager: Object = ServiceLocator.get_service(&"parcels")
	if manager == null or not manager.has_method("get_auto_fill_off_zones"):
		return {"off": [], "locked": false}
	return {
		"off": manager.call("get_auto_fill_off_zones"),
		"locked": bool(manager.call("is_auto_fill_locked")),
	}


## Zoned communities in the district (areas where lots and buildings may go).
static func community_count() -> int:
	var manager: Object = ServiceLocator.get_service(&"parcels")
	if manager == null or not manager.has_method("get_community_count"):
		return 0
	return maxi(0, int(manager.call("get_community_count")))


static func building_count() -> int:
	var registry: Object = buildings()
	if registry == null:
		return 0
	for method in ["get_instance_count", "get_building_count", "get_count"]:
		if registry.has_method(method):
			var value: Variant = registry.call(method)
			if value is int or value is float:
				return maxi(0, int(value))
	for method in ["get_instances", "get_all", "get_buildings"]:
		if registry.has_method(method):
			var value: Variant = registry.call(method)
			if value is Array:
				return (value as Array).size()
			if value is Dictionary:
				return (value as Dictionary).size()
	var property: Variant = read_property(registry, ["instance_count", "count"])
	if property is int or property is float:
		return maxi(0, int(property))
	return 0


static func road_segments() -> Array:
	if not is_instance_valid(RoadService):
		return []
	var value: Variant = read_member(RoadService, ["get_segments"])
	if value is Array:
		return value as Array
	return []


## [{"id": StringName, "label": String, "segments": int}] sorted by id, so the
## flyout is stable across runs and a test can compare it without sorting again.
static func road_profiles() -> Array[Dictionary]:
	return group_road_profiles(road_segments())


## Every profile the road tool can offer, as [{"id": StringName, "label": String}]:
## the built-ins in library order, then anything under user://profiles/. The label is
## the profile's own display_name, so the HUD keeps no second copy of the stock ids or
## their names. Empty when no road root exists — there is no profile without a library.
##
## CR-013 proposes `RoadService.get_profiles()`; it is asked first, so the ancestor
## walk below becomes dead the day that method lands and no HUD call site changes.
static func road_profile_catalog() -> Array[Dictionary]:
	var direct: Variant = read_member(RoadService, ["get_profiles"])
	if direct is Array:
		return profile_catalog_from(direct)
	return profile_catalog_from(road_profile_library())


## The live RoadProfileLibrary, or null. The facade does not expose it yet, so this
## falls back to the library member of the road lane root that owns the network
## (RoadRoot.library, one parent up from %RoadNetwork). Nothing is imported: the
## library is accepted because it answers get_profiles().
static func road_profile_library() -> Object:
	var direct := _as_profile_library(read_member(RoadService, ["get_profile_library"]))
	if direct != null:
		return direct
	return _profile_library_near(read_member(RoadService, ["get_network"]))


## Walk `source` and its ancestors for a profile library member, depth-bounded so an
## unrelated node chain is never searched to the scene root.
static func _profile_library_near(source: Variant) -> Object:
	var node: Variant = source
	for _depth in LIBRARY_WALK_DEPTH:
		if typeof(node) != TYPE_OBJECT or not is_instance_valid(node):
			break
		var library := _as_profile_library(read_property(node, ["library"]))
		if library != null:
			return library
		node = read_member(node, ["get_parent"])
	return null


## A profile list or a library object -> [{"id", "label"}], duplicates dropped. Public
## so a test can drive it with real RoadProfile data; it reads only the shapes
## RoadProfileLibrary and RoadProfile actually have.
static func profile_catalog_from(source: Variant) -> Array[Dictionary]:
	var profiles: Variant = source if source is Array else read_member(source, ["get_profiles"])
	if not (profiles is Array):
		return []
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for entry in profiles as Array:
		var raw: Variant = read_member(entry, ["profile_id", "get_profile_id"])
		if raw == null:
			continue
		var id := StringName(str(raw).strip_edges())
		if id == &"" or seen.has(id):
			continue
		seen[id] = true
		var label: Variant = read_member(entry, ["display_name", "get_display_name"])
		out.append({"id": id, "label": str(label).strip_edges() if label != null else ""})
	return out


## The grouping is public so a test can drive it with RoadSegment-shaped data
## without registering a road network on the autoload.
static func group_road_profiles(segments: Array) -> Array[Dictionary]:
	var counts: Dictionary = {}
	var labels: Dictionary = {}
	for segment in segments:
		var profile := _profile_id(segment)
		if profile == &"":
			continue
		counts[profile] = int(counts.get(profile, 0)) + 1
		if not labels.has(profile):
			labels[profile] = _profile_label(segment)
	var keys: Array[String] = []
	for key in counts.keys():
		keys.append(String(key))
	keys.sort()
	var out: Array[Dictionary] = []
	for key in keys:
		var id := StringName(key)
		out.append({"id": id, "label": str(labels.get(id, "")), "segments": int(counts[key])})
	return out


## RoadSegment.profile is a RoadProfile Resource; drill to its profile_id rather
## than stringifying the Resource (which would group every segment under "<…>"").
static func _profile_id(segment: Variant) -> StringName:
	var value: Variant = read_member(
		segment, ["get_profile_id", "profile_id", "profile", "get_profile"]
	)
	if value is Object and is_instance_valid(value):
		value = read_member(value, ["profile_id", "get_profile_id", "id"])
	if value == null:
		return &""
	if value is StringName:
		return value as StringName
	var text := str(value).strip_edges()
	return StringName(text) if not text.is_empty() else &""


static func _profile_label(segment: Variant) -> String:
	var profile: Variant = read_member(segment, ["profile", "get_profile"])
	var label: Variant = read_member(profile, ["display_name", "get_display_name"])
	return str(label).strip_edges() if label != null else ""


## Only an object that can list profiles counts as a library, so an unrelated node's
## `library` member is skipped instead of being mistaken for one.
static func _as_profile_library(value: Variant) -> Object:
	if value is Object and is_instance_valid(value) and (value as Object).has_method("get_profiles"):
		return value as Object
	return null


# --- parcels ----------------------------------------------------------------

static func parcel_polygon(parcel: Variant) -> PackedVector2Array:
	var value: Variant = read_member(
		parcel, ["get_polygon", "get_outline", "get_points", "polygon", "outline", "points"]
	)
	var polygon := to_polyline(value)
	if polygon.size() >= 3:
		return polygon
	var rect_value: Variant = read_member(parcel, ["get_rect", "rect"])
	if rect_value is Rect2:
		var rect := rect_value as Rect2
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			return PackedVector2Array()
		return PackedVector2Array([
			rect.position,
			Vector2(rect.end.x, rect.position.y),
			rect.end,
			Vector2(rect.position.x, rect.end.y),
		])
	return PackedVector2Array()


static func parcel_zone(parcel: Variant) -> StringName:
	var value: Variant = read_member(parcel, ["get_zone_id", "get_zone", "zone_id", "zone"])
	if value == null:
		return &"unzoned"
	if value is int or value is float:
		return zone_id_for_index(int(value))
	var text := str(value).strip_edges()
	if text.is_valid_int():
		return zone_id_for_index(text.to_int())
	return StringName(text) if not text.is_empty() else &"unzoned"


static func zone_id_for_index(index: int) -> StringName:
	if index < 0 or index >= ZONE_IDS.size():
		return &"unzoned"
	return ZONE_IDS[index] as StringName


## The stable id an inspectable parcel already carries. SelectionService compares
## object identity, but the minimap compares ids: a save/reload rebuilds the object.
static func parcel_id(parcel: Variant) -> StringName:
	var value: Variant = read_member(parcel, ["id", "get_id"])
	if value == null:
		return &""
	return StringName(str(value).strip_edges())


## The live inspectable at a plan point, or null. Smallest-area match wins so an
## overlapping drawing cannot shadow the lot the pointer is really over; null is the
## normal answer over open ground (the minimap then hovers nothing).
static func parcel_at(point: Vector2, parcel_list: Array = []) -> Object:
	var list: Array = parcel_list if not parcel_list.is_empty() else parcels()
	var best: Object = null
	var best_area := INF
	for parcel in list:
		if not (parcel is Object) or not is_instance_valid(parcel as Object):
			continue
		var polygon := parcel_polygon(parcel)
		if polygon.size() < 3:
			continue
		if not _polygon_bounds(polygon).has_point(point):
			continue
		if not Geometry2D.is_point_in_polygon(point, polygon):
			continue
		var area := absf(Geom2D.signed_area(polygon))
		if area < best_area:
			best_area = area
			best = parcel as Object
	return best


static func _polygon_bounds(polygon: PackedVector2Array) -> Rect2:
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	return bounds


static func parcel_area(parcel: Variant) -> float:
	var polygon := parcel_polygon(parcel)
	if polygon.size() >= 3:
		return absf(Geom2D.signed_area(polygon))
	var value: Variant = read_member(parcel, ["get_area", "area_m2", "area"])
	if value is int or value is float:
		return maxf(0.0, float(value))
	return 0.0


## [{"id": StringName, "count": int, "area_m2": float}] sorted by zone id.
static func zone_groupings(parcel_list: Array) -> Array[Dictionary]:
	var groups: Dictionary = {}
	for parcel in parcel_list:
		var zone := parcel_zone(parcel)
		if not groups.has(zone):
			groups[zone] = {"id": zone, "count": 0, "area_m2": 0.0}
		var entry: Dictionary = groups[zone]
		entry["count"] = int(entry["count"]) + 1
		entry["area_m2"] = float(entry["area_m2"]) + parcel_area(parcel)
	var keys: Array[String] = []
	for key in groups.keys():
		keys.append(String(key))
	keys.sort()
	var out: Array[Dictionary] = []
	for key in keys:
		out.append(groups[StringName(key)])
	return out


static func zone_color(zone: StringName) -> Color:
	var key := String(zone).to_lower()
	for prefix in ZONE_COLORS:
		if key.contains(String(prefix)):
			return ZONE_COLORS[prefix] as Color
	return Tokens.PEARL_300


# --- road geometry ----------------------------------------------------------

## Segment centreline in plan coordinates: a polyline when the segment has one,
## otherwise the a -> b chord the frozen facade already exposes.
static func segment_polyline(segment: Variant) -> PackedVector2Array:
	var value: Variant = read_member(
		segment,
		["get_plan_polyline", "get_polyline", "get_points", "polyline", "points", "control_points"]
	)
	var polygon := to_polyline(value)
	if polygon.size() >= 2:
		return polygon
	var a := to_point(read_member(segment, ["a", "get_a", "start", "from"]))
	var b := to_point(read_member(segment, ["b", "get_b", "end", "to"]))
	if a != Vector2.INF and b != Vector2.INF:
		return PackedVector2Array([a, b])
	return PackedVector2Array()


static func to_polyline(value: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if value is PackedVector2Array:
		return (value as PackedVector2Array).duplicate()
	if value is PackedVector3Array:
		for point in value as PackedVector3Array:
			out.append(Vector2(point.x, point.z))
		return out
	if value is Array:
		for point in value:
			var plan := to_point(point)
			if plan == Vector2.INF:
				return PackedVector2Array()
			out.append(plan)
		return out
	return out


static func to_point(value: Variant) -> Vector2:
	if value is Vector2:
		return value as Vector2
	if value is Vector3:
		var point := value as Vector3
		return Vector2(point.x, point.z)
	return Vector2.INF


# --- duck typing ------------------------------------------------------------

## Methods first (a getter is more reliable than a property), then a *checked*
## property read. Never calls Object.get() for a name that is not in
## get_property_list(), which keeps a missing field quiet.
static func read_member(source: Variant, names: Array) -> Variant:
	if source == null:
		return null
	if source is Object and not is_instance_valid(source):
		return null
	if source is Dictionary:
		for name in names:
			var key := StringName(str(name))
			if (source as Dictionary).has(key):
				return (source as Dictionary)[key]
			if (source as Dictionary).has(str(name)):
				return (source as Dictionary)[str(name)]
		return null
	if not (source is Object):
		return null
	var object := source as Object
	for name in names:
		var method := str(name)
		if object.has_method(method):
			return object.call(method)
	return read_property(object, names)


static func read_property(source: Variant, names: Array) -> Variant:
	if not (source is Object) or not is_instance_valid(source):
		return null
	var object := source as Object
	var wanted: Dictionary = {}
	for name in names:
		wanted[str(name)] = true
	for entry in object.get_property_list():
		var property := str(entry.get("name", ""))
		if wanted.has(property):
			return object.get(property)
	return null
