extends RefCounted
## The other buildings of the lot a block builder session works on: the house and its
## garage, shed or studio, each with a plan of its own (BM3.1, CR-094). The session's
## `plan` is always the active one; the rest wait here as plain records.
##
## A record: {key, frame, plan, design, selected}. The main building has key 1. `frame`
## says whose place on the lot the plan's metres count from: a new garage counts from
## the building it was added to, a standing one from itself.

const MAIN := 1
const MOST := 6
const GAP := 2.0
const SIZE := {&"garage": Vector2(6, 6), &"shed": Vector2(3, 3), &"studio": Vector2(6, 5)}
const LABELS := {&"garage": "Garage", &"shed": "Shed", &"studio": "Studio"}

var active := MAIN
var frame := MAIN ## of the active building
## Replaced, never changed: undo entries share it.
var others: Array[Dictionary] = []
## The main building's site while another one is active.
var main_site: Dictionary = {}
var instances: Dictionary = {} ## key -> id of a standing accessory
var sites: Dictionary = {}     ## key -> its site
var kinds: Dictionary = {}     ## key -> BlueprintLibrary.shell_kind() of a standing accessory
var baselines: Dictionary = {} ## key -> the plan as it stands
var next := MAIN

var _built: Dictionary = {} ## key -> [plan, blueprint]


func record(key: int) -> Dictionary:
	for row in others:
		if row["key"] == key:
			return row
	return {}


## Every building there is, main building first.
func keys() -> Array[int]:
	var out: Array[int] = [active]
	for row in others:
		out.append(row["key"])
	out.sort()
	return out


func is_alone() -> bool:
	return others.is_empty() and active == MAIN and instances.is_empty()


## Take a free key and remember where a building stands.
func add_standing(plan: Dictionary, design: int, id: StringName, site: Dictionary, kind: StringName) -> void:
	next += 1
	instances[next] = id
	sites[next] = site
	kinds[next] = kind
	baselines[next] = plan
	others = others + ([{"key": next, "frame": next, "plan": plan, "design": design, "selected": 0}] as Array[Dictionary])


func without(key: int) -> Array[Dictionary]:
	return others.filter(func(row: Dictionary) -> bool: return row["key"] != key)


## Standing accessories that are in the draft no more.
func removed() -> Array[StringName]:
	var out: Array[StringName] = []
	var left := keys()
	for key: int in instances:
		if not key in left:
			out.append(instances[key])
	return out


## A building that differs from what stands there. `plan` is its plan now.
func is_changed(key: int, plan: Dictionary) -> bool:
	return not baselines.has(key) or baselines[key] != plan


func any_changed(active_plan: Dictionary) -> bool:
	if baselines.is_empty() or is_changed(active, active_plan) or not removed().is_empty():
		return true
	return others.any(func(row: Dictionary) -> bool: return is_changed(row["key"], row["plan"]))


func settle(active_plan: Dictionary) -> void:
	baselines = {active: active_plan}
	for row in others:
		baselines[row["key"]] = row["plan"]


## Where a building stands. `site` is the active one's, `from` the frame of a new one.
func site_of(key: int, plan: BlockPlan, site: Dictionary, from: int = 0) -> Dictionary:
	if from == 0:
		from = frame if key == active else record(key).get("frame", MAIN)
	var base: Dictionary = sites.get(from, {})
	if from == MAIN:
		base = site if active == MAIN else main_site
	if base.is_empty() or key == from:
		return base
	# It shares the plan metres, not the height: the ground may slope away.
	var at: Transform3D = base["transform"]
	var middle: Vector2 = plan.bounds().get_center() - (base["pivot"] as Vector2)
	var spot := at * Vector3(middle.x, 0.0, middle.y)
	at.origin.y = TerrainService.get_height_at(spot.x, spot.z)
	return {"transform": at, "pivot": base["pivot"]}


## Plan metres to world; the identity on the separate stage.
static func placement(site: Dictionary) -> Transform3D:
	if site.is_empty():
		return Transform3D.IDENTITY
	var at: Transform3D = site["transform"]
	var pivot: Vector2 = site["pivot"]
	at.origin -= at.basis * Vector3(pivot.x, 0.0, pivot.y)
	return at


## A building compiled once per state.
func blueprint_of(key: int, id: StringName) -> BuildingBlueprint:
	var plan: Dictionary = record(key).get("plan", {})
	var held: Array = _built.get(key, [])
	if held.is_empty() or not is_same(held[0], plan) or held[1] == null or (held[1] as BuildingBlueprint).id != id:
		var loaded := BlockPlan.from_dict(plan) if not plan.is_empty() else null
		held = [plan, loaded.compile(id) if loaded != null else null]
		_built[key] = held
	return held[1]


# --- a new one ------------------------------------------------------------------


## A small building that goes with `like`: same style, a plan of its own.
static func make(like: BlockPlan, area: Rect2, title: String, shape: StringName = &"box") -> BlockPlan:
	var out := BlockPlan.new()
	out.name = title
	out.use_tag = like.use_tag
	out.seed_value = like.seed_value
	out.massed = true
	for value in ["style", "paint", "accent", "roof", "roof_color", "facade"]:
		out.set(value, like.get(value))
	var look: Dictionary = {}
	if not like.masses.is_empty():
		for key in BlockMass.LOOK_KEYS:
			if like.masses[0].has(key):
				look[key] = like.masses[0][key]
	for part in BlockMass.parts(&"box" if shape == &"tower" else shape, area):
		var mass := BlockMass.make(part, 0, 1, look)
		mass["id"] = out.next_mass_id()
		if shape == &"tower":
			mass["shape"] = "tower"
			mass["floors"] = 2
		out.masses.append(mass)
	out.rebuild_cells()
	return out


## Free ground beside the building: `boxes` are taken, `lot` is where it has to be, both
## in the active plan's metres. An empty lot means anywhere.
static func free_spot(size: Vector2, around: Rect2, boxes: Array[Rect2], lot: PackedVector2Array) -> Rect2:
	var first := Rect2(Vector2(around.end.x + GAP, around.end.y - size.y), size)
	var best := first
	var nearest := INF
	for x in range(-24, 25):
		for z in range(-24, 25):
			var at := (around.get_center() + Vector2(x, z) - size * 0.5).snapped(Vector2.ONE * 0.5)
			var rect := Rect2(at, size)
			# Beside the house first, then behind it; the front yard comes last.
			var away := rect.get_center() - first.get_center()
			var cost := away.length() + (8.0 if rect.position.y < around.position.y else 0.0)
			if cost >= nearest:
				continue
			if boxes.any(func(box: Rect2) -> bool: return box.grow(GAP - 0.01).intersects(rect)):
				continue
			if not lot.is_empty() and not ParcelManager.contains_outline(lot, Geom2D.to_ccw(ZoneGeom.rect_polygon(rect.grow(0.5)))):
				continue
			nearest = cost
			best = rect
	return best


# --- drafts -----------------------------------------------------------------------


## The buildings behind the main one, as plain data. Empty when there are none.
func to_rows(entry: Dictionary, library: Callable) -> Array:
	var out: Array = []
	var rows: Array = (entry["others"] as Array).duplicate()
	rows.append({"key": entry["key"], "frame": entry["frame"], "plan": entry["plan"], "selected": entry["selected"], "design": entry["design"]})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["key"] < b["key"])
	for row: Dictionary in rows:
		if row["key"] == MAIN:
			continue
		out.append({"key": row["key"], "frame": row["frame"], "plan": row["plan"], "selected": row["selected"],
			"instance_id": String(instances.get(row["key"], &"")), "library_id": String(library.call(row["design"]))})
	return out


## Stored rows this session can take up, with a design number from `design` each.
func from_rows(rows: Array, design: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var taken: Dictionary = {MAIN: true}
	var renamed: Dictionary = {MAIN: MAIN}
	for raw: Variant in rows:
		if not raw is Dictionary or not (raw as Dictionary).get("plan") is Dictionary or out.size() >= MOST:
			continue
		var plan := BlockPlan.from_dict(raw["plan"])
		if plan == null or plan.is_empty():
			continue
		plan.to_masses()
		var id := StringName(str(raw.get("instance_id", "")))
		var key: Variant = instances.find_key(id) if id != &"" else null
		if key == null:
			key = int(raw.get("key", 0))
			if key <= MAIN or taken.has(key) or instances.has(key):
				next += 1
				key = next
		if taken.has(key):
			continue
		taken[key] = true
		renamed[int(raw.get("key", 0))] = key
		next = maxi(next, key)
		var from := int(raw.get("frame", MAIN))
		out.append({"key": key, "frame": key if instances.has(key) else from, "plan": plan.to_dict(),
			"design": design.call(StringName(str(raw.get("library_id", "")))), "selected": int(raw.get("selected", 0))})
	for row in out:
		var from: int = renamed.get(row["frame"], MAIN)
		row["frame"] = from if from == MAIN or sites.has(from) else MAIN
	return out
