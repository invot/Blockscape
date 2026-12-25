class_name FenceField
extends Node3D
## Every fence and garden wall of the district: records, gates and drawing (BM6.3).
##
## A record keeps the line the player drew. What interrupts it, a gate a path made, a gate
## the player placed or a section the player erased, is a link row over that line
## (CR-100, LinkRules). Nothing ever rewrites the line, so dropping a row shows the original
## section again. Interface: agent-runs/build-mode/wave-6/BM6.3.interface.md.

signal fences_changed(area: Rect2, fence_ids: Array)
signal stroke_accepted(info: Dictionary)
## These fences look different now or are gone: what grows on them has to be asked again (CR-103).
signal supports_changed(fence_ids: Array)

const SAVE_KEY := &"fences"
const SERVICE_KEYS: Array[StringName] = [&"fences", &"fence_links"]
const SAVE_VERSION := 1
const TRACK := "line"
## Room beside a path, on each side.
const PATH_GAP_M := 0.15
const MIN_GATE_M := 1.0
## Two gates closer than this are one.
const MERGE_M := 0.5
## A path that crosses at less than about 25 degrees gets a plain opening.
const SLANT := 0.42
const CELL_M := 24.0
const Batches := preload("res://systems/interaction/build_mode/bm6_3_i/FenceBatches.gd")
const FencePlatforms := preload("res://systems/interaction/build_mode/bm6_3_i/FencePlatforms.gd")

var _records := {} ## StringName -> Dictionary
var _batches := Batches.new() ## what is drawn
var _areas := {} ## fence id -> Rect2 around its line
var _grid := {} ## Vector2i -> Array of the fence ids whose area reaches into that cell
var _dirty := {} ## fences to draw again
var _platforms := FencePlatforms.new() ## decks that were built over a fence
var _feet := {} ## fence id -> the ground it was drawn on
var _cuts := {} ## fence id -> which of its sections stand on a street or in a house
var _map: ProtectionMap = null ## tells where streets and houses changed
var _look := false ## something may have changed around the fences
var _sources_then := {} ## the map's sources when I was told so
var _near := {} ## fences beside a real change, to check again
var _all_near := false
var _revision := 0


func _init() -> void:
	_batches.name = "FenceBatches"
	add_child(_batches)


func setup() -> void:
	# After the plants and gardens, which bring the map of streets and houses up to date.
	process_priority = 1
	SaveService.register_provider(SAVE_KEY, self)
	for key in SERVICE_KEYS:
		ServiceLocator.register(key, self)
	if not EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.connect(_on_terrain_edited)
		EventBus.road_network_changed.connect(_surroundings_changed)
		EventBus.building_placed.connect(_surroundings_changed.unbind(1))
		EventBus.building_removed.connect(_surroundings_changed.unbind(1))
		EventBus.stack_changed.connect(_surroundings_changed.unbind(2))


func _exit_tree() -> void:
	SaveService.unregister_provider(SAVE_KEY, self)
	for key in SERVICE_KEYS:
		ServiceLocator.unregister(key, self)


# --- reads ------------------------------------------------------------------

func get_revision() -> int:
	return _revision


func has_fence(fence_id: StringName) -> bool:
	return _records.has(fence_id)


## Copies, in the order the fences were built.
func get_fences(area := Rect2()) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _ids() if area == Rect2() else _ids_near(area):
		out.append((_records[id] as Dictionary).duplicate(true))
	return out


func get_fence(fence_id: StringName) -> Dictionary:
	return (_records.get(fence_id, {}) as Dictionary).duplicate(true)


## The record itself, for reading only.
func peek(fence_id: StringName) -> Dictionary:
	return _records.get(fence_id, {})


func covers(point: Vector2, reach := 0.3) -> bool:
	for id in _ids_near(Rect2(point, Vector2.ZERO).grow(reach)):
		if float(FenceShape.nearest(_records[id]["points"], point)["distance"]) <= reach:
			return true
	return false


## The stretches of the line a-b that player fences run along, gates and openings included,
## as sorted Vector2(from, to) in metres from `a`. A fence that only crosses it has none.
func covered_spans(a: Vector2, b: Vector2, reach := 0.4) -> Array[Vector2]:
	var axis := a.direction_to(b)
	var total := a.distance_to(b)
	var found: Array[Vector2] = []
	for id in _ids_near(Rect2(a, Vector2.ZERO).expand(b).grow(reach + 0.5)):
		if not _hits_area((_areas[id] as Rect2).grow(reach), a, b):
			continue
		var points: PackedVector2Array = _records[id]["points"]
		for i in range(1, points.size()):
			var p := points[i - 1] - a
			var q := points[i] - a
			if absf((q - p).normalized().dot(axis)) < 0.9:
				continue
			var from := 0.0
			var to := 1.0
			var side := axis.cross(p)
			var drift := axis.cross(q) - side
			if absf(drift) > 0.0001:
				var enter := (-reach - side) / drift
				var leave := (reach - side) / drift
				from = maxf(from, minf(enter, leave))
				to = minf(to, maxf(enter, leave))
			elif absf(side) > reach:
				continue
			if to <= from:
				continue
			var along := [p.lerp(q, from).dot(axis), p.lerp(q, to).dot(axis)]
			var span := Vector2(clampf(along.min(), 0.0, total), clampf(along.max(), 0.0, total))
			if span.y > span.x:
				found.append(span)
	found.sort()
	var out: Array[Vector2] = []
	for span in found:
		if not out.is_empty() and span.x <= out[-1].y + 0.1:
			out[-1].y = maxf(out[-1].y, span.y)
		else:
			out.append(span)
	return out.filter(func(span: Vector2) -> bool: return span.y - span.x > 0.6)


static func form_of(link: Dictionary) -> StringName:
	return StringName(str((link.get("value", {}) as Dictionary).get("variant", "gate")))


## The openings of a record as sorted {"from_m", "to_m", "form", "id"}.
static func holes_of(record: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Variant in record.get("links", []):
		if not LinkRules.is_usable(row) or str(row["state"]) == LinkRules.OFF:
			continue
		var half := float(row["width_m"]) * 0.5
		var span := FenceShape.clip(record["points"], float(row["at_m"]) - half, float(row["at_m"]) + half)
		if span.y > span.x:
			out.append({"from_m": span.x, "to_m": span.y, "form": form_of(row), "id": int(row["id"])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["from_m"] < b["from_m"])
	return out


## The ground a fence stands on: without the paths, which lie between its gate posts.
static func ground_at(point: Vector2) -> float:
	var canvas := TerrainService.get_canvas()
	return canvas.get_grade_at(point.x, point.y) if canvas != null else TerrainService.get_height_at(point.x, point.y)


# --- climbing plants (CR-103) -------------------------------------------------

## Both sides of a fence as something to grow on, [] when there is no such fence.
func get_climb_surfaces(fence_id: StringName) -> Array[Dictionary]:
	var record := peek(fence_id)
	return FenceSupports.surfaces(record, _drawn_holes(record), _blocker(record)) if not record.is_empty() else ([] as Array[Dictionary])


## The surfaces around a place, for a pointer or a brush.
func get_climb_surfaces_near(area: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _ids_near(area):
		out.append_array(get_climb_surfaces(id))
	return out


# --- picking ----------------------------------------------------------------

## The fence nearest to a plan point, within `reach`.
func query_at(point: Vector2, reach := 0.35) -> FenceHandle:
	var best := reach
	var out: FenceHandle = null
	for id in _ids_near(Rect2(point, Vector2.ZERO).grow(reach)):
		var near := FenceShape.nearest(_records[id]["points"], point)
		if float(near["distance"]) <= best:
			best = near["distance"]
			out = _handle(id, near["at_m"])
	return out


## The fence a ray meets first, nearer than `limit`: `{"target": FenceHandle, "distance"}` or {}.
func pick_ray(origin: Vector3, direction: Vector3, limit: float) -> Dictionary:
	var best := {}
	var near := limit
	var flat := Vector2(origin.x, origin.z)
	var run := Vector2(direction.x, direction.z)
	var end := flat + run * minf(limit, 4000.0)
	for id in _ids_near(Rect2(flat, Vector2.ZERO).expand(end).grow(0.5)):
		if not _hits_area(_areas[id], flat, end):
			continue
		var record: Dictionary = _records[id]
		var points: PackedVector2Array = record["points"]
		var stops := FenceShape.posts(points)
		for i in range(1, stops.size()):
			var a := FenceShape.at(points, stops[i - 1])
			var edge := FenceShape.at(points, stops[i]) - a
			var turn := run.cross(edge)
			if absf(turn) < 0.000001:
				continue
			var distance := (a - flat).cross(edge) / turn
			var share := (a - flat).cross(run) / turn
			if distance <= 0.0 or distance >= near or share < 0.0 or share > 1.0:
				continue
			var at_m := lerpf(stops[i - 1], stops[i], share)
			var hole := _hole_at(record, at_m)
			if not hole.is_empty() and hole["form"] == &"gap":
				continue
			var tall := float(record["height_m"]) if hole.get("form", &"") != &"arch" else FenceMesh.ARCH_CLEAR_M + 0.8
			var over := origin.y + direction.y * distance - ground_at(a + edge * share)
			if over < -0.05 or over > tall + 0.1:
				continue
			near = distance
			best = {"target": _handle(id, at_m), "distance": distance}
	return best


func handles_in_polygon(polygon: PackedVector2Array) -> Array[FenceHandle]:
	var out: Array[FenceHandle] = []
	for id in _ids_near(ProtectionMap.bounds_of(polygon)):
		var points: PackedVector2Array = _records[id]["points"]
		var stops := FenceShape.posts(points)
		for i in range(1, stops.size()):
			var middle := (stops[i - 1] + stops[i]) * 0.5
			if _hole_at(_records[id], middle).is_empty() and Geom2D.point_in_polygon(FenceShape.at(points, middle), polygon):
				out.append(FenceHandle.make(self, id, middle))
	return out


func _handle(id: StringName, at_m: float) -> FenceHandle:
	return FenceHandle.make(self, id, at_m, int(_hole_at(_records[id], at_m).get("id", -1)))


static func _hole_at(record: Dictionary, at_m: float) -> Dictionary:
	for hole in holes_of(record):
		if at_m > float(hole["from_m"]) and at_m < float(hole["to_m"]):
			return hole
	return {}


## The standing section at `at_m` as Vector2(from, to).
static func section_at(record: Dictionary, at_m: float) -> Vector2:
	var spans: Array[Vector2] = []
	for hole in holes_of(record):
		spans.append(Vector2(hole["from_m"], hole["to_m"]))
	for section in FenceShape.sections(record["points"], spans):
		if at_m <= float(section["to_m"]):
			return Vector2(section["from_m"], section["to_m"])
	return FenceShape.bay_at(record["points"], at_m)


static func _hits_area(area: Rect2, from: Vector2, to: Vector2) -> bool:
	area = area.grow(0.5)
	if area.has_point(from) or area.has_point(to):
		return true
	var corners := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
	for i in 4:
		if Geometry2D.segment_intersects_segment(from, to, corners[i], corners[(i + 1) % 4]) != null:
			return true
	return false


# --- editing: each returns the command to commit, or null ---------------------

## Take out the section between two posts, or turn a gate into a plain opening. When no
## section is left the whole fence goes.
func erase_span(handle: FenceHandle) -> FenceCommand:
	var record := get_fence(handle.fence_id)
	if record.is_empty():
		return null
	var title := FenceCatalog.title(record["kind"]).to_lower()
	var links: Array = record.get("links", [])
	var hole := _hole_at(record, handle.at_m)
	if not hole.is_empty():
		if hole["form"] == &"gap":
			return null
		var done := LinkRules.act(links, int(hole["id"]), LinkRules.VARIANT, "gap")
		if not done["ok"]:
			_refuse(done["reason"], handle.position)
			return null
		record["links"] = done["rows"]
		return FenceCommand.create(self, "Remove gate", [get_fence(handle.fence_id)], [record])
	# Up to a gate beside it, not into it.
	var part := section_at(record, handle.at_m)
	links.append(_own_row(links, (part.x + part.y) * 0.5, part.y - part.x, &"gap"))
	record["links"] = links
	var spans: Array[Vector2] = []
	for item in holes_of(record):
		spans.append(Vector2(item["from_m"], item["to_m"]))
	var gates := holes_of(record).any(func(item: Dictionary) -> bool: return item["form"] != &"gap")
	if not gates and FenceShape.sections(record["points"], spans).is_empty():
		return remove_fence(handle.fence_id)
	return FenceCommand.create(self, "Remove %s section" % title, [get_fence(handle.fence_id)], [record])


func remove_fence(fence_id: StringName) -> FenceCommand:
	if not has_fence(fence_id):
		return null
	return FenceCommand.create(self, "Remove %s" % FenceCatalog.title(peek(fence_id)["kind"]).to_lower(), [get_fence(fence_id)], [])


## A gate, arch or opening of the player's own. On an existing one it changes the form.
## `form` &"" closes it again.
func place_gate(fence_id: StringName, at_m: float, form: StringName, width_m: float) -> FenceCommand:
	var record := get_fence(fence_id)
	if record.is_empty():
		return null
	var at := FenceShape.at(record["points"], at_m)
	var spot := Vector3(at.x, ground_at(at), at.y)
	var links: Array = record.get("links", [])
	var hole := _hole_at(record, at_m)
	if not hole.is_empty():
		var link := LinkRules.find(links, int(hole["id"]))
		if form == form_of(link):
			return null
		var done := LinkRules.act(links, int(hole["id"]), LinkRules.DISABLE if form == &"" else LinkRules.VARIANT, String(form))
		if not done["ok"]:
			_refuse(done["reason"], spot)
			return null
		record["links"] = done["rows"]
		return FenceCommand.create(self, "Change gate", [get_fence(fence_id)], [record])
	if form == &"":
		return null
	var total := FenceShape.length(record["points"])
	if total < width_m + FenceShape.SLIVER_M:
		_refuse("This fence is too short for a gate %.1f m wide. Choose a narrower one." % width_m, spot)
		return null
	var middle := clampf(at_m, width_m * 0.5, total - width_m * 0.5)
	for other in holes_of(record):
		if middle + width_m * 0.5 > float(other["from_m"]) and middle - width_m * 0.5 < float(other["to_m"]):
			_refuse("There is an opening right beside it. Leave some room, or choose a narrower gate.", spot)
			return null
	links.append(_own_row(links, middle, width_m, form))
	record["links"] = links
	return FenceCommand.create(self, "Place gate", [get_fence(fence_id)], [record])


## Another style or height for a whole fence. More costs the difference, less gives nothing back.
func change_fence(fence_id: StringName, kind: StringName, height_m: float) -> FenceCommand:
	var record := get_fence(fence_id)
	if record.is_empty():
		return null
	var height := FenceCatalog.clamp_height(kind, height_m)
	if record["kind"] == kind and is_equal_approx(record["height_m"], height):
		return null
	var run := FenceShape.length(record["points"])
	var charge := maxi(0, FenceCatalog.cost_cents(kind, run, height) - FenceCatalog.cost_cents(record["kind"], run, record["height_m"]))
	record["kind"] = kind
	record["height_m"] = height
	return FenceCommand.create(self, "Change fence", [get_fence(fence_id)], [record], charge)


## A new fence along `points`, with the gates its paths need.
func build_fence(kind: StringName, height_m: float, points: PackedVector2Array) -> FenceCommand:
	var height := FenceCatalog.clamp_height(kind, height_m)
	var record := {"id": Ids.next(&"fence"), "kind": kind, "height_m": height, "points": points.duplicate(), "lot_id": _lot_at(points)}
	var links: Array = LinkRules.resolve([], _wanted(record, {"area": _area_of(record).grow(1.0)}))["rows"]
	if not links.is_empty():
		record["links"] = links
	return FenceCommand.create(self, "Build %s" % FenceCatalog.title(kind).to_lower(), [], [record],
		FenceCatalog.cost_cents(kind, FenceShape.length(points), height))


## After a stroke of the player was built: what Wave 10 plays its sounds and dust from.
func announce_stroke(fence_id: StringName) -> void:
	var record := get_fence(fence_id)
	if record.is_empty():
		return
	var posts := PackedVector3Array()
	for distance in FenceShape.posts(record["points"]):
		var at := FenceShape.at(record["points"], distance)
		posts.append(Vector3(at.x, ground_at(at), at.y))
	stroke_accepted.emit({"fence_id": fence_id, "kind": record["kind"], "height_m": record["height_m"], "points": record["points"],
		"posts": posts, "material": StringName(str(FenceCatalog.row(record["kind"])["body"]))})


static func _own_row(links: Array, at_m: float, width_m: float, form: StringName) -> Dictionary:
	return {"id": LinkRules.next_id(links), "kind": "gate", "sources": [], "track": TRACK, "at_m": at_m, "width_m": width_m,
		"value": {"variant": String(form)}, "state": LinkRules.CUSTOM}


func _lot_at(points: PackedVector2Array) -> StringName:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method(&"parcel_at"):
		return &""
	var lot: Object = parcels.call(&"parcel_at", FenceShape.at(points, FenceShape.length(points) * 0.5))
	return StringName(str(lot.get(&"id"))) if lot != null else &""


func _refuse(text: String, focus: Vector3) -> void:
	EventBus.notice_posted.emit({"text": text, "severity": 1, "focus": focus})


# --- links with paths (BM6.5.interface.md, section 4) -------------------------

func preview_links(change: Dictionary) -> Dictionary:
	var out := {"rows": [], "charge_cents": 0, "issues": []}
	for id in _touched(change):
		var record: Dictionary = _records[id]
		var result := LinkRules.resolve(record.get("links", []), _wanted(record, change))
		var said := {}
		for step: Dictionary in result["changes"]:
			var row: Dictionary = step["was"] if step["change"] == LinkRules.REMOVED else step["row"]
			out["rows"].append(_view(record, row, step["change"]))
			said[int(row["id"])] = true
		for row: Dictionary in result["rows"]:
			if LinkRules.is_usable(row) and not said.has(int(row["id"])) and not (row["sources"] as Array).is_empty():
				out["rows"].append(_view(record, row, LinkRules.KEPT))
		out["issues"].append_array(_issues(record, result["rows"], result["issues"]))
	return out


func stage_links(change: Dictionary) -> Array[EditorCommand]:
	var out: Array[EditorCommand] = []
	for id in _touched(change):
		var record := get_fence(id)
		var result := LinkRules.resolve(record.get("links", []), _wanted(record, change))
		if result["changed"]:
			out.append(FenceCommand.create(self, "Fit gates", [get_fence(id)], [_with_links(record, result["rows"])]))
	return out


func get_links(target_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var record := peek(target_id)
	for row: Variant in record.get("links", []):
		if LinkRules.is_usable(row):
			out.append(_view(record, row, LinkRules.KEPT))
	return out


## The player's own click on one gate: one undo step.
func link_action(target_id: StringName, link_id: int, verb: StringName, value: Variant = null) -> bool:
	var record := get_fence(target_id)
	if record.is_empty():
		return false
	var links: Array = record.get("links", [])
	var row := LinkRules.find(links, link_id)
	var done := LinkRules.act(links, link_id, verb, value)
	if not done["ok"]:
		var at := FenceShape.at(record["points"], float(row.get("at_m", 0.0)))
		_refuse(done["reason"], Vector3(at.x, ground_at(at), at.y))
		return false
	var rows: Array = done["rows"]
	if verb == LinkRules.RESTORE:
		rows = LinkRules.resolve(rows, _wanted(record, {"area": _area_of(record).grow(1.0)}))["rows"]
	if rows == links:
		return false
	return CommandStack.commit(FenceCommand.create(self, "Change gate", [get_fence(target_id)], [_with_links(record, rows)]))


static func _with_links(record: Dictionary, rows: Array) -> Dictionary:
	if rows.is_empty():
		record.erase("links")
	else:
		record["links"] = rows
	return record


func _touched(change: Dictionary) -> Array[StringName]:
	return _ids_near((change["area"] as Rect2).grow(0.5)) if change.get("area") is Rect2 else ([] as Array[StringName])


## The openings the paths of `change` need in one fence.
func _wanted(record: Dictionary, change: Dictionary) -> Array:
	var paths: Object = ServiceLocator.get_service(&"path_surfaces")
	if paths == null or not paths.has_method(&"get_path_crossings"):
		return []
	var points: PackedVector2Array = record["points"]
	# All paths over the whole fence, not only over the changed corner of it: a path that is
	# missing here counts as gone.
	var whole := change.duplicate()
	whole["area"] = (change["area"] as Rect2).merge(_area_of(record).grow(1.0))
	var wanted: Array = []
	for contact: Dictionary in paths.call(&"get_path_crossings", whole, points):
		if contact.get("kind", &"") == &"edge":
			continue
		var from := float(contact["from_m"])
		var to := float(contact["to_m"])
		var width := maxf(to - from + PATH_GAP_M * 2.0, MIN_GATE_M)
		var form := FenceCatalog.default_form(record["kind"], width)
		var middle := (from + to) * 0.5
		if absf((contact["tangent"] as Vector2).cross(FenceShape.tangent(points, middle))) < SLANT:
			form = &"gap"
		wanted.append({"kind": "gate", "sources": [str(contact["source"])], "track": TRACK, "at_m": middle, "width_m": width,
			"value": {"variant": String(form)}, "essential": true})
	var merged: Array = LinkRules.merge_wanted(wanted, MERGE_M)
	for item: Dictionary in merged:
		if (item["sources"] as Array).size() > 1 and form_of(item) != &"gap":
			item["value"] = {"variant": String(FenceCatalog.default_form(record["kind"], item["width_m"]))}
	return merged


## A gate the player placed needs no path, and an opening is never too narrow to say so.
static func _issues(record: Dictionary, rows: Array, issues: Array) -> Array:
	var out: Array = []
	for issue: Dictionary in issues:
		var before := LinkRules.find(record.get("links", []), int(issue["link_id"]))
		var now := LinkRules.find(rows, int(issue["link_id"]))
		if not before.is_empty() and (before["sources"] as Array).is_empty() and (now.get("sources", []) as Array).is_empty():
			continue
		var at := FenceShape.at(record["points"], float((now if not now.is_empty() else before).get("at_m", 0.0)))
		var said := issue.duplicate()
		said["target"] = record["id"]
		said["focus"] = Vector3(at.x, ground_at(at), at.y)
		out.append(said)
	return out


func _view(record: Dictionary, row: Dictionary, change: StringName) -> Dictionary:
	var out := row.duplicate(true)
	var at := FenceShape.at(record["points"], float(row["at_m"]))
	out["target"] = record["id"]
	out["target_kind"] = &"fence"
	out["position"] = Vector3(at.x, ground_at(at), at.y)
	out["tangent"] = FenceShape.tangent(record["points"], float(row["at_m"]))
	out["height_m"] = float(record["height_m"])
	out["change"] = change
	out["issue"] = {}
	var variants: Array[Dictionary] = []
	for form in FenceCatalog.FORMS:
		variants.append({"id": String(form), "label": FenceCatalog.FORM_LABELS[form]})
	out["variants"] = variants
	return out


# --- changing records (FenceCommand only) ---------------------------------------

## True while the field holds exactly `now` and nothing else under the ids of `then`.
func matches(now: Array[Dictionary], then: Array[Dictionary]) -> bool:
	var known := {}
	for record in now:
		known[record["id"]] = true
		if _records.get(record["id"], {}) != record:
			return false
	return then.all(func(record: Dictionary) -> bool: return known.has(record["id"]) or not _records.has(record["id"]))


func replace(old: Array[Dictionary], new: Array[Dictionary], quiet: bool) -> void:
	for record in old:
		_forget(record["id"])
	for record in new:
		_keep(record.duplicate(true))
	if not quiet:
		announce(old, new)


func announce(old: Array[Dictionary], new: Array[Dictionary]) -> void:
	_revision += 1
	var area := Rect2()
	var ids: Array = []
	for record in old + new:
		area = _area_of(record) if ids.is_empty() else area.merge(_area_of(record))
		if not record["id"] in ids:
			ids.append(record["id"])
		_dirty[record["id"]] = true
	var selected := SelectionService.get_selected() as FenceHandle
	if selected != null and not selected.is_live():
		SelectionService.clear_selection()
	fences_changed.emit(area, ids)


func _keep(record: Dictionary) -> void:
	_forget(record["id"])
	var area := _area_of(record)
	_records[record["id"]] = record
	_areas[record["id"]] = area
	for cell in _cells(area):
		if not _grid.has(cell):
			_grid[cell] = []
		_grid[cell].append(record["id"])


func _forget(id: StringName) -> void:
	if not _records.has(id):
		return
	for cell in _cells(_areas[id]):
		_grid[cell].erase(id)
		if _grid[cell].is_empty():
			_grid.erase(cell)
	_areas.erase(id)
	_records.erase(id)


static func _cells(area: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var first := Vector2i((area.position / CELL_M).floor())
	var last := Vector2i((area.end / CELL_M).floor())
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			out.append(Vector2i(x, y))
	return out


## The fences whose area touches `area`, in the order they were built.
func _ids_near(area: Rect2) -> Array[StringName]:
	var found := {}
	var span := Vector2i((area.end / CELL_M).floor()) - Vector2i((area.position / CELL_M).floor()) + Vector2i.ONE
	if span.x * span.y > _records.size():
		for id: StringName in _areas:
			if area.intersects(_areas[id], true):
				found[id] = true
	else:
		for cell in _cells(area):
			for id: StringName in _grid.get(cell, []):
				if not found.has(id) and area.intersects(_areas[id], true):
					found[id] = true
	return _in_order(found.keys())


func _ids() -> Array[StringName]:
	return _in_order(_records.keys())


static func _in_order(ids: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(ids)
	out.sort_custom(func(a: StringName, b: StringName) -> bool:
		var x := String(a)
		var y := String(b)
		return x.length() < y.length() if x.length() != y.length() else x < y)
	return out


static func _area_of(record: Dictionary) -> Rect2:
	return FenceShape.bounds(record["points"])


# --- drawing ----------------------------------------------------------------

func _process(_delta: float) -> void:
	_find_cuts()
	if not _dirty.is_empty():
		draw_now()


## Draw everything that changed. The game does it once per frame.
func draw_now() -> void:
	_find_cuts()
	var drawn := _dirty.keys()
	for id: StringName in drawn:
		if not _records.has(id):
			_batches.drop(id)
			_cuts.erase(id)
			_feet.erase(id)
			continue
		var record: Dictionary = _records[id]
		_cuts[id] = _cuts_of(record)
		var holes := _drawn_holes(record)
		_feet[id] = _feet_of(record)
		_batches.put(id, record["kind"], record["points"][0], FenceMesh.parts(record, holes, _blocker(record)))
	_dirty.clear()
	_batches.flush()
	if not drawn.is_empty():
		supports_changed.emit(drawn)


## One fence as it is drawn now, as a mesh of its own. Built when asked.
func get_mesh(fence_id: StringName) -> Mesh:
	return _batches.mesh_of(fence_id)


## A stroke tells the square around the brush, but under most of its fences nothing moves:
## built lots keep their ground.
func _on_terrain_edited(rect: Rect2) -> void:
	for id in _ids_near(rect.grow(1.0)):
		if _feet.get(id) != _feet_of(_records[id]):
			_dirty[id] = true


## The ground under everything FenceMesh stands on it: posts, corners and the ends of openings.
func _feet_of(record: Dictionary) -> PackedFloat32Array:
	var points: PackedVector2Array = record["points"]
	var out := PackedFloat32Array()
	for distance in FenceShape.posts(points):
		out.append(ground_at(FenceShape.at(points, distance)))
	for hole in _drawn_holes(record):
		out.append(ground_at(FenceShape.at(points, float(hole["from_m"]))))
		out.append(ground_at(FenceShape.at(points, float(hole["to_m"]))))
	return out


## The openings of a record, and where a deck was built over it. For the picture and what grows
## on it only: gates, prices and the eraser go by the record.
func _drawn_holes(record: Dictionary) -> Array[Dictionary]:
	var out := holes_of(record)
	out.append_array(_platforms.holes(record["points"], float(record["height_m"])))
	return out


func _surroundings_changed() -> void:
	if _records.is_empty():
		return
	_follow_map()
	_look = true
	if _map != null:
		_sources_then = _map.get_sources()


## Hear from the map of the present terrain. Another terrain means looking everywhere.
func _follow_map() -> void:
	var canvas := TerrainService.get_canvas()
	var map: ProtectionMap = canvas.protection if canvas != null else null
	if map == _map:
		return
	if _map != null and _map.planting_changed.is_connected(_streets_or_houses_changed):
		_map.planting_changed.disconnect(_streets_or_houses_changed)
	_map = map
	_look = true
	_all_near = true
	if _map != null:
		_sources_then = _map.get_sources()
		_map.planting_changed.connect(_streets_or_houses_changed)


func _streets_or_houses_changed(areas: Array[Rect2]) -> void:
	for area in areas:
		for id in _ids_near(area):
			_near[id] = true


## A street or a house that came later interrupts a fence; the record stays as it is.
## Only the fences beside something that really changed are looked at (`_near`).
func _find_cuts() -> void:
	if _records.is_empty():
		return
	_follow_map()
	if _look:
		_look = false
		# Every update makes a new list of sources. Still the old one: nobody has compared
		# the district since the change, so I do. It costs some ms in a full district.
		if _map != null and is_same(_map.get_sources(), _sources_then):
			_map.update()
		_sources_then = {}
	_streets_or_houses_changed(_platforms.changes())
	if _all_near:
		_all_near = false
		for id: StringName in _records:
			_near[id] = true
	for id: StringName in _near:
		if _records.has(id) and _cuts.get(id, 0) != _cuts_of(_records[id]):
			_dirty[id] = true
	_near.clear()


func _cuts_of(record: Dictionary) -> int:
	var blocked := _blocker(record)
	var points: PackedVector2Array = record["points"]
	var stops := FenceShape.posts(points)
	var facts := PackedByteArray()
	for i in range(1, stops.size()):
		facts.append(int(blocked.call(FenceShape.at(points, (stops[i - 1] + stops[i]) * 0.5))))
	return hash([facts, _platforms.holes(points, float(record["height_m"]))])


## (point) -> bool: a street, a junction, a house or its low deck stands there.
func _blocker(record: Dictionary) -> Callable:
	var streets: Array[Dictionary] = []
	if _map != null:
		for row: Dictionary in _map.paving_near(_area_of(record).grow(0.5)):
			if row["kind"] != &"path":
				streets.append(row)
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	var decks := _platforms.blocks(_area_of(record), float(record["height_m"]))
	return func(point: Vector2) -> bool:
		if decks.is_valid() and decks.call(point):
			return true
		if not streets.is_empty() and ProtectionMap.on_paving(streets, point):
			return true
		return buildings != null and buildings.has_method(&"query_at") and buildings.call(&"query_at", point) != null


# --- persistence (contract §5b) -----------------------------------------------

func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	var rows: Array = []
	for id in _ids():
		var record: Dictionary = _records[id]
		var line := PackedFloat32Array()
		for point: Vector2 in record["points"]:
			line.append_array([point.x, point.y])
		var row := {"id": String(id), "kind": String(record["kind"]), "height_m": float(record["height_m"]), "line": line,
			"lot_id": String(record["lot_id"])}
		if not (record.get("links", []) as Array).is_empty():
			row["links"] = (record["links"] as Array).duplicate(true)
		rows.append(row)
	return {"fences": rows}


func load_state(state: Dictionary) -> Error:
	for id: StringName in _records:
		_dirty[id] = true
	_records.clear()
	_areas.clear()
	_grid.clear()
	_all_near = true
	var rows: Variant = state.get("fences", [])
	for raw: Variant in rows if rows is Array else []:
		if not raw is Dictionary or not (raw.get("line") is PackedFloat32Array or raw.get("line") is Array):
			continue
		var id := StringName(str(raw.get("id", "")))
		var kind := StringName(str(raw.get("kind", "")))
		var points := PackedVector2Array()
		# A line with anything but numbers has no points, and its row is skipped below.
		var is_line := Array(raw["line"]).all(func(value: Variant) -> bool: return value is int or value is float)
		for i in range(1, raw["line"].size() if is_line else 0, 2):
			points.append(Vector2(raw["line"][i - 1], raw["line"][i]))
		if id == &"" or _records.has(id) or not FenceCatalog.has(kind) or points.size() < 2 \
				or not Array(points).all(func(point: Vector2) -> bool: return point.is_finite()):
			push_warning("FenceField.load_state(): a fence could not be read; skipped.")
			continue
		var tall: Variant = raw.get("height_m")
		var height: float = float(tall) if tall is int or tall is float and is_finite(tall) else float(FenceCatalog.row(kind)["height_m"])
		var record := {"id": id, "kind": kind, "height_m": FenceCatalog.clamp_height(kind, height), "points": points,
			"lot_id": StringName(str(raw.get("lot_id", "")))}
		# "Not a number" equals nothing, not even itself: such a fence would never match again.
		var links: Array = raw["links"].duplicate(true) if raw.get("links") is Array else []
		links = links.filter(func(row: Variant) -> bool: return _is_sound(row))
		if not links.is_empty():
			record["links"] = links
		_keep(record)
		_dirty[id] = true
		Ids.observe(id)
	_surroundings_changed()
	_revision += 1
	fences_changed.emit(GridManager.get_bounds(), _records.keys())
	return OK


static func _is_sound(value: Variant) -> bool:
	if value is float:
		return is_finite(value)
	if value is Dictionary:
		return (value as Dictionary).values().all(_is_sound)
	return not value is Array or (value as Array).all(_is_sound)
