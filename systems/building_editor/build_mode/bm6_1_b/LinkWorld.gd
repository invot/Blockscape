extends RefCounted
## Build mode BM6.1: what the city says around one building, and what its rows become with
## it. Reads only. Used by the open builder (SessionLinks) and by path edits
## (BuildingLinkService), so both get the same answer.

const Links := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinks.gd")
const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
## Free ground round a tree or a bench.
const DECOR_REACH := 0.4


## Plan metres to the world for a building that stands at `transform` with `pivot` on it.
static func place(transform: Transform3D, pivot: Vector2) -> Transform3D:
	return transform * Transform3D(Basis.IDENTITY, Vector3(-pivot.x, 0.0, -pivot.y))


static func area_of(plan: BlockPlan, at: Transform3D) -> Rect2:
	var bounds := plan.bounds()
	for shape in plan.platforms():
		if int(shape["level"]) == 0:
			for outline: PackedVector2Array in shape.get("outlines", []):
				bounds = bounds.expand(outline[0]).expand(outline[2])
	var out := Rect2()
	for i in 4:
		var corner := Vector2(bounds.position.x if i % 2 == 0 else bounds.end.x, bounds.position.y if i < 2 else bounds.end.y)
		var there := at * Vector3(corner.x, 0.0, corner.y)
		out = Rect2(Vector2(there.x, there.z), Vector2.ZERO) if i == 0 else out.expand(Vector2(there.x, there.z))
	return out.grow(Links.REACH + 0.3)


## The path ends round a building. `change` as in BM6.5's interface, section 3.
static func ends_near(area: Rect2, change: Dictionary = {}) -> Array:
	var paths: Object = ServiceLocator.get_service(&"path_surfaces")
	if paths == null or not paths.has_method(&"get_path_ends"):
		return []
	var asked := change.duplicate()
	asked["area"] = area
	return (paths.call(&"get_path_ends", asked) as Array).filter(func(end: Dictionary) -> bool:
		return area.has_point(Vector2(end["point"].x, end["point"].z)))


static func beside(area: Rect2, floor_y: float, skip: Array) -> Array:
	var out: Array = []
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if registry == null:
		return out
	for other in registry.query_aabb(area):
		if other.id in skip or other.blueprint == null:
			continue
		out.append({"source": LinkRules.source(&"building", other.id), "outline": other.get_footprint_world(),
			"height_m": other.get_base_y() + other.blueprint.total_height() - floor_y})
	return out


static func is_paved(point: Vector2, reach: float = DECOR_REACH) -> bool:
	var canvas := TerrainService.get_canvas()
	if canvas == null:
		return false
	canvas.protection.update()
	return canvas.protection.is_paved(point, reach)


## The plan's decor that would stand on paving: [[id, x, z]].
static func paved_decor(plan: BlockPlan, at: Transform3D) -> Array:
	var out: Array = []
	for item in plan.decor:
		var there := at * Vector3(float(item["x"]), 0.0, float(item["z"]))
		if is_paved(Vector2(there.x, there.z)):
			out.append([String(item["id"]), float(item["x"]), float(item["z"])])
	return out


## The building as it is after a move to `instance.transform`: automatic doors whose path is
## not here go, and so does what stood for its old neighbours. The player's own stay, and
## paths found here only make suggestions. Posts and steps of a porch reach the new ground.
## The same blueprint when nothing changes.
static func moved(instance: BuildingInstance, around: Dictionary = {}) -> BuildingBlueprint:
	return PlatformSite.settled(_moved(instance), instance.transform, around)


static func _moved(instance: BuildingInstance) -> BuildingBlueprint:
	var blueprint := instance.blueprint
	if BlueprintLibrary.shell_kind(blueprint) != &"blocks" or not blueprint.blocks.has("links"):
		return blueprint
	var plan := BlockPlan.from_blueprint(blueprint)
	if plan == null or plan.links.is_empty():
		return blueprint
	plan.name = blueprint.name
	plan.to_masses()
	var at := place(instance.transform, blueprint.footprint_centroid())
	# The paths end at the walls as they stand now.
	var paths: Object = ServiceLocator.get_service(&"path_surfaces")
	if paths != null and paths.has_method(&"follow_buildings"):
		paths.call(&"follow_buildings")
	var known: Array = []
	for row: Variant in plan.links:
		if LinkRules.is_usable(row):
			known.append_array(row["sources"])
	var area := area_of(plan, at)
	var ends := ends_near(area)
	var leave := ends.map(func(end: Dictionary) -> String: return str(end["source"])).filter(
		func(source: String) -> bool: return not source in known)
	var rows: Array = Links.resolve(plan, at, ends, leave)["rows"]
	var bare := plan.duplicate_plan()
	bare.set_links(rows.filter(func(row: Variant) -> bool: return Links.is_door(row)))
	var closed := Links.wanted_closed(bare, at, beside(area, at.origin.y, [instance.id])).map(Links.print_of)
	var out: Array = []
	for row: Variant in rows:
		if LinkRules.is_usable(row) and str(row.get("kind", "")) == Links.CLOSED and not Links.print_of(row) in closed:
			continue
		if LinkRules.is_usable(row) and str(row.get("kind", "")) == Links.CLEAR:
			var stored: Variant = (row.get("value", {}) as Dictionary).get("hide", [])
			var hide: Array = (stored as Array if stored is Array else []).filter(func(item: Variant) -> bool:
				if not (item is Array and item.size() >= 3):
					return false
				var there := at * Vector3(float(item[1]), 0.0, float(item[2]))
				return is_paved(Vector2(there.x, there.z)))
			if hide.is_empty():
				continue
			row = (row as Dictionary).duplicate(true)
			row["value"]["hide"] = hide
		out.append(row)
	if out == plan.links:
		return blueprint
	plan.set_links(out)
	var made := plan.compile(blueprint.id)
	return made if made != null and made.validate() else blueprint


## Put `blueprint` on a building right after registry.move(), when its record may still
## name the lot it left.
static func rebuild(registry: BuildingRegistry, instance: BuildingInstance, blueprint: BuildingBlueprint) -> bool:
	if is_same(instance.blueprint, blueprint):
		return true
	var held := instance.parcel_id
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	var lot := lots.parcel_at(Vector2(instance.transform.origin.x, instance.transform.origin.z)) if lots != null else null
	if lot != null:
		instance.parcel_id = lot.id
	var done := registry.replace_blueprint(instance.id, blueprint, instance.transform)
	instance.parcel_id = held
	return done


## What a view and the HUD need of the door rows and suggestions of one building.
## `done` is what BuildingLinks.resolve() returned.
static func view_rows(plan: BlockPlan, at: Transform3D, done: Dictionary, target: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var changes: Dictionary = {}
	for change: Dictionary in done.get("changes", []):
		changes[int(change["id"])] = change
	var rows: Array = (done.get("rows", []) as Array).filter(func(row: Variant) -> bool: return Links.is_door(row))
	for row: Dictionary in rows:
		var change: Dictionary = changes.get(int(row["id"]), {})
		var shown := _view(plan, at, row, target)
		shown["change"] = StringName(change.get("change", LinkRules.KEPT))
		for issue: Dictionary in done.get("issues", []):
			if int(issue["link_id"]) == int(row["id"]):
				shown["issue"] = with_place(issue, shown)
		out.append(shown)
	for id: int in changes:
		if changes[id]["change"] == LinkRules.REMOVED and Links.is_door(changes[id]["was"]):
			var shown := _view(plan, at, changes[id]["was"], target)
			shown["change"] = LinkRules.REMOVED
			shown["text"] = "The door goes with the path."
			out.append(shown)
	for row: Dictionary in done.get("offers", []):
		var shown := _view(plan, at, row, target)
		shown["change"] = LinkRules.KEPT
		out.append(shown)
	return out


static func with_place(issue: Dictionary, shown: Dictionary) -> Dictionary:
	var out := issue.duplicate()
	out["target"] = shown["target"]
	out["focus"] = shown["position"]
	return out


static func _view(plan: BlockPlan, at: Transform3D, row: Dictionary, target: StringName) -> Dictionary:
	var out := row.duplicate(true)
	out["target"] = target
	out["target_kind"] = &"building"
	out["variants"] = Links.variants(plan, row) if str(row["state"]) != LinkRules.LOCKED else [] as Array[Dictionary]
	out["issue"] = {}
	out["text"] = _text(plan, row)
	var key := Links.bay_of(plan, row)
	var spot := Vector3.ZERO
	var facing := Vector2.DOWN
	out["height_m"] = 2.15
	if key.y >= 0:
		var cell := Vector3i(key.x, key.y, key.z)
		var rect := plan.rect_of(key.x, key.z)
		var frame := plan.frame_at(cell, key.w)
		var along := float(frame["x"] if key.w % 2 == 0 else frame["z"]) + Links.along(plan, row)
		var wall: float = [rect.position.y, rect.end.x, rect.end.y, rect.position.x][key.w]
		spot = Vector3(along, 0.0, wall) if key.w % 2 == 0 else Vector3(wall, 0.0, along)
		facing = Vector2(BlockPlan.DIRS[key.w])
		out["height_m"] = float(plan.opening_at(cell, key.w, &"door").get("height", 2.15))
	out["position"] = at * spot
	var turned := at.basis * Vector3(-facing.x, 0.0, -facing.y)
	out["tangent"] = Vector2(turned.x, turned.z).normalized()
	return out


static func _text(plan: BlockPlan, row: Dictionary) -> String:
	var kind: String = {"double": "double doors", "arch": "arched doors"}.get(str(row.get("kind", "")), "a door")
	match str(row["state"]):
		LinkRules.OFFER:
			var key := Links.bay_of(plan, row)
			if key.y >= 0 and plan.faces.has(key):
				return "Your own part is here. %s would take its place." % kind.capitalize().replace("A Door", "A door").replace(" Doors", " doors")
			return "A path ends here. Put %s there?" % kind
		LinkRules.OFF:
			return "No door here, though a path leads to this wall."
		LinkRules.LOCKED:
			return "Locked. Paths leave this door alone."
		LinkRules.CUSTOM:
			return "Your own choice. Paths leave it alone."
	return "Follows the path."
