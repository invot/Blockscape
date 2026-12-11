class_name StudioSelection
extends RefCounted
## BC2.1 — plan-space picking and block handles for the Building Studio.
##
## Pure helpers: a story row in, a pick dictionary out. No nodes, no camera, so
## the same rules drive the Studio and the headless tests. Plan space is
## Vector2(x, z) in metres; NORTH is the smaller z (the "top" of a plan view),
## which is a label only, never a world direction.

enum Handle {
	NONE,
	MOVE,
	WEST,
	EAST,
	NORTH,
	SOUTH,
	NORTH_WEST,
	NORTH_EAST,
	SOUTH_EAST,
	SOUTH_WEST,
}

const KIND_NONE := &""
const KIND_HANDLE := &"handle"
const KIND_BLOCK := &"block"
const KIND_COMPONENT := &"component"

const HANDLE_RADIUS := 0.45
const COMPONENT_TOLERANCE := 0.35
const MIN_BLOCK_SIZE := 0.25


## The outward handles of a block: edges, corners and the move grip in the middle.
## `HANDLE_RADIUS` is the hit radius; the move grip is visual and hit inside only.
static func handle_points(rect: Rect2) -> Array[Dictionary]:
	var centre := rect.get_center()
	var out: Array[Dictionary] = [
		{"handle": Handle.MOVE, "point": centre},
		{"handle": Handle.WEST, "point": Vector2(rect.position.x, centre.y)},
		{"handle": Handle.EAST, "point": Vector2(rect.end.x, centre.y)},
		{"handle": Handle.NORTH, "point": Vector2(centre.x, rect.position.y)},
		{"handle": Handle.SOUTH, "point": Vector2(centre.x, rect.end.y)},
		{"handle": Handle.NORTH_WEST, "point": rect.position},
		{"handle": Handle.NORTH_EAST, "point": Vector2(rect.end.x, rect.position.y)},
		{"handle": Handle.SOUTH_EAST, "point": rect.end},
		{"handle": Handle.SOUTH_WEST, "point": Vector2(rect.position.x, rect.end.y)},
	]
	return out


## The edge or corner handle under `point`, or NONE. The move grip is excluded:
## a press inside the block is a move, a press on its border is a resize.
##
## Corners win within `radius`; otherwise the whole length of an edge is its
## grip, not only the midpoint marker, so "grab an edge to resize" works anywhere
## along it. Inside the block the band narrows to a quarter of the short side, so
## a small block still has a centre to move it by.
static func hit_handle(rect: Rect2, point: Vector2, radius: float = HANDLE_RADIUS) -> int:
	rect = rect.abs()
	var inside := rect.has_point(point)
	var reach := inner_band(rect, radius) if inside else radius
	var best := Handle.NONE
	var best_distance := reach
	for row in handle_points(rect):
		var handle := int(row["handle"])
		if not _is_corner(handle):
			continue
		var distance := point.distance_to(row["point"])
		if distance <= best_distance:
			best_distance = distance
			best = handle
	if best != Handle.NONE:
		return best
	var edges := [
		[Handle.WEST, Vector2(rect.position.x, rect.position.y), Vector2(rect.position.x, rect.end.y)],
		[Handle.EAST, Vector2(rect.end.x, rect.position.y), Vector2(rect.end.x, rect.end.y)],
		[Handle.NORTH, Vector2(rect.position.x, rect.position.y), Vector2(rect.end.x, rect.position.y)],
		[Handle.SOUTH, Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.end.y)],
	]
	best_distance = reach
	for edge in edges:
		var distance := distance_to_run(point, edge[1], edge[2])
		if distance <= best_distance:
			best_distance = distance
			best = int(edge[0])
	return best


## The resize band inside a block: `radius`, but never more than a quarter of the
## short side, so the middle of any block stays a move.
static func inner_band(rect: Rect2, radius: float = HANDLE_RADIUS) -> float:
	var short_side := minf(absf(rect.size.x), absf(rect.size.y))
	return minf(radius, short_side * 0.25)


static func _is_corner(handle: int) -> bool:
	return handle == Handle.NORTH_WEST or handle == Handle.NORTH_EAST \
		or handle == Handle.SOUTH_EAST or handle == Handle.SOUTH_WEST


## Pick on one story. Priority: the selected block's handles, then the smallest
## block that contains the point, then the nearest standalone run.
static func pick(
	story: Dictionary,
	point: Vector2,
	selected_block: StringName = &"",
	handle_radius: float = HANDLE_RADIUS
) -> Dictionary:
	var empty := empty_pick()
	if selected_block != &"":
		var selected := find_block(story, selected_block)
		if not selected.is_empty():
			var handle := hit_handle(selected["rect"], point, handle_radius)
			if handle != Handle.NONE:
				return {
					"kind": KIND_HANDLE,
					"id": selected_block,
					"handle": handle,
					"distance": point.distance_to(_handle_point(selected["rect"], handle)),
				}
	var block := block_at(story, point)
	if not block.is_empty():
		# An unselected block's own border is a resize grip too, so the first drag
		# on an edge resizes instead of moving. Only the inner band counts: a press
		# just outside a block still draws a neighbour that shares its edge.
		var rect: Rect2 = block["rect"]
		var inner := hit_handle(rect, point, handle_radius)
		if inner != Handle.NONE and rect.abs().has_point(point):
			return {
				"kind": KIND_HANDLE,
				"id": StringName(block["block_id"]),
				"handle": inner,
				"distance": point.distance_to(_handle_point(rect, inner)),
			}
		return {
			"kind": KIND_BLOCK,
			"id": StringName(block["block_id"]),
			"handle": Handle.NONE,
			"distance": 0.0,
		}
	var component := component_at(story, point)
	if not component.is_empty():
		return {
			"kind": KIND_COMPONENT,
			"id": StringName(component["component_id"]),
			"handle": Handle.NONE,
			"endpoint": component_endpoint_at(component, point, handle_radius),
			"distance": distance_to_run(point, component["a"], component["b"]),
		}
	return empty


## Which end of a standalone run is under `point`: 0 for a, 1 for b, -1 for
## neither. The nearer end wins when a short run puts both within reach.
static func component_endpoint_at(component: Dictionary, point: Vector2, radius: float = HANDLE_RADIUS) -> int:
	var a: Variant = component.get("a", null)
	var b: Variant = component.get("b", null)
	if not (a is Vector2) or not (b is Vector2):
		return -1
	var to_a := point.distance_to(a)
	var to_b := point.distance_to(b)
	if to_a > radius and to_b > radius:
		return -1
	return 0 if to_a <= to_b else 1


static func empty_pick() -> Dictionary:
	return {"kind": KIND_NONE, "id": &"", "handle": Handle.NONE, "distance": INF}


static func is_handle_pick(value: Dictionary) -> bool:
	return StringName(value.get("kind", KIND_NONE)) == KIND_HANDLE


static func is_block_pick(value: Dictionary) -> bool:
	return StringName(value.get("kind", KIND_NONE)) == KIND_BLOCK


static func is_component_pick(value: Dictionary) -> bool:
	return StringName(value.get("kind", KIND_NONE)) == KIND_COMPONENT


## Smallest containing block, so a block drawn inside another picks the inner one.
static func block_at(story: Dictionary, point: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_area := INF
	var blocks: Variant = story.get("blocks", [])
	if not (blocks is Array):
		return best
	for raw in blocks as Array:
		if not (raw is Dictionary):
			continue
		var block: Dictionary = raw
		var rect_value: Variant = block.get("rect", null)
		if not (rect_value is Rect2):
			continue
		var rect: Rect2 = rect_value
		if not rect.has_point(point):
			continue
		var area := rect.get_area()
		if area < best_area:
			best_area = area
			best = block
	return best


static func find_block(story: Dictionary, block_id: StringName) -> Dictionary:
	var blocks: Variant = story.get("blocks", [])
	if not (blocks is Array):
		return {}
	for raw in blocks as Array:
		if not (raw is Dictionary):
			continue
		var block: Dictionary = raw
		if StringName(block.get("block_id", &"")) == block_id:
			return block
	return {}


## Nearest standalone run within its own half-thickness plus the pick tolerance.
static func component_at(story: Dictionary, point: Vector2) -> Dictionary:
	var components: Variant = story.get("components", [])
	if not (components is Array):
		return {}
	var best: Dictionary = {}
	var best_distance := INF
	for raw in components as Array:
		if not (raw is Dictionary):
			continue
		var component: Dictionary = raw
		var a: Variant = component.get("a", null)
		var b: Variant = component.get("b", null)
		if not (a is Vector2) or not (b is Vector2):
			continue
		var distance := distance_to_run(point, a, b)
		var reach := COMPONENT_TOLERANCE + float(component.get("thickness", 0.2)) * 0.5
		if distance <= reach and distance < best_distance:
			best_distance = distance
			best = component
	return best


static func distance_to_run(point: Vector2, a: Vector2, b: Vector2) -> float:
	var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
	return point.distance_to(closest)


## Resize `rect` by moving one edge or corner to `point`. The opposite edges stay
## put; a crossed edge flips the rectangle and the minimum size is enforced.
static func resize_rect(
	rect: Rect2,
	handle: int,
	point: Vector2,
	min_size: float = MIN_BLOCK_SIZE
) -> Rect2:
	var x0 := rect.position.x
	var y0 := rect.position.y
	var x1 := rect.end.x
	var y1 := rect.end.y
	match handle:
		Handle.WEST:
			x0 = point.x
		Handle.EAST:
			x1 = point.x
		Handle.NORTH:
			y0 = point.y
		Handle.SOUTH:
			y1 = point.y
		Handle.NORTH_WEST:
			x0 = point.x
			y0 = point.y
		Handle.NORTH_EAST:
			x1 = point.x
			y0 = point.y
		Handle.SOUTH_EAST:
			x1 = point.x
			y1 = point.y
		Handle.SOUTH_WEST:
			x0 = point.x
			y1 = point.y
		_:
			return rect.abs()

	var low_x := minf(x0, x1)
	var high_x := maxf(x0, x1)
	var low_y := minf(y0, y1)
	var high_y := maxf(y0, y1)
	if high_x - low_x < min_size:
		if handle == Handle.WEST or handle == Handle.NORTH_WEST or handle == Handle.SOUTH_WEST:
			low_x = high_x - min_size
		else:
			high_x = low_x + min_size
	if high_y - low_y < min_size:
		if handle == Handle.NORTH or handle == Handle.NORTH_WEST or handle == Handle.NORTH_EAST:
			low_y = high_y - min_size
		else:
			high_y = low_y + min_size
	return Rect2(low_x, low_y, high_x - low_x, high_y - low_y)


## Block handles in world space for the active story plane, so the view can draw
## them above the story floor without re-deriving the rule.
static func handle_world_points(rect: Rect2, plane_y: float, lift: float = 0.06) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for row in handle_points(rect):
		var point: Vector2 = row["point"]
		out.append(Vector3(point.x, plane_y + lift, point.y))
	return out


## Human rows for the Studio context panel, from a pick and the draft.
static func describe(draft: ExteriorDraft, selection: Dictionary) -> Dictionary:
	if draft == null or selection.is_empty():
		return {}
	var kind := StringName(selection.get("kind", &""))
	var object_id := StringName(selection.get("id", &""))
	var story_id := StringName(selection.get("story_id", &""))
	var rows: Array[Dictionary] = []
	match kind:
		&"block":
			var block := draft.get_block(story_id, object_id)
			if block.is_empty():
				return {}
			var rect: Rect2 = block["rect"]
			rows.append({
				"label": "Size",
				"value": "%.2f × %.2f m" % [rect.size.x, rect.size.y],
				"tone": 0,
			})
			rows.append({
				"label": "Corner",
				"value": "%.2f, %.2f m" % [rect.position.x, rect.position.y],
				"tone": 0,
			})
			rows.append({"label": "Story", "value": _story_label(draft, story_id), "tone": 0})
			return _with_anchor_actions(draft, story_id, {
				"kind": &"block", "id": object_id, "story_id": story_id,
				"label": "Block", "rows": rows,
			})
		&"component":
			var component := draft.get_component(story_id, object_id)
			if component.is_empty():
				return {}
			var a: Vector2 = component["a"]
			var b: Vector2 = component["b"]
			rows.append({
				"label": "Length",
				"value": "%.2f m" % a.distance_to(b),
				"tone": 0,
			})
			rows.append({
				"label": "Height",
				"value": "%.2f m" % float(component["height"]),
				"tone": 0,
			})
			rows.append({
				"label": "Thickness",
				"value": "%.2f m" % float(component["thickness"]),
				"tone": 0,
			})
			rows.append({"label": "Story", "value": _story_label(draft, story_id), "tone": 0})
			return _with_anchor_actions(draft, story_id, {
				"kind": &"component",
				"id": object_id,
				"story_id": story_id,
				"label": _component_label(StringName(component["kind"])),
				"rows": rows,
			})
		&"story":
			return _with_anchor_actions(draft, story_id, {
				"kind": &"story",
				"id": object_id,
				"story_id": story_id,
				"label": _story_label(draft, story_id),
				"rows": [],
			})
	return {}


## A block, run or story selection is also the place a blocked opening surfaces:
## the assembly knows the anchor split even though the stored row still says
## `placed`. The note and its two recovery actions travel with the selection, so
## the context panel can offer them without a second data channel.
##
## `remove_anchor:<opening_id>` names its target in the action id. The HUD sends
## an action id back with the selected object, not an action-specific payload, so
## an id that carries the opening keeps a multi-opening story unambiguous.
static func _with_anchor_actions(
	draft: ExteriorDraft, story_id: StringName, selection: Dictionary
) -> Dictionary:
	var story := draft.get_story(story_id)
	if story.is_empty():
		return selection
	var evaluation := FacadeModule.evaluate(story, [], {
		"base_y": draft.get_story_elevation(story_id),
		"thickness": ExteriorDraft.WALL_THICKNESS,
	})
	var detached: Array[Dictionary] = []
	var openings: Dictionary = evaluation.get("openings", {})
	for raw in openings.get("descriptors", []) as Array:
		if not (raw is Dictionary):
			continue
		var descriptor: Dictionary = raw
		if StringName(str(descriptor.get("status", &""))) == FacadeOpenings.STATE_DETACHED:
			detached.append(descriptor.duplicate(true))
	if detached.is_empty():
		return selection
	var reason := str(detached[0].get("reason", "")).strip_edges()
	selection["anchor_blocked"] = true
	selection["anchor_reason"] = reason if not reason.is_empty() \
		else "the wall that held it moved or split"
	var actions: Array[Dictionary] = []
	actions.append({
		"id": &"reattach_anchor",
		"label": "Reattach anchor" if detached.size() == 1 else "Reattach anchors",
		"hint": "Fit every opening that still has a wall.",
	})
	for descriptor in detached:
		var opening_id := StringName(str(descriptor.get("opening_id", &"")))
		if String(opening_id).is_empty():
			continue
		var opening_label := str(descriptor.get("label", "Opening")).strip_edges()
		if opening_label.is_empty():
			opening_label = "Opening"
		actions.append({
			"id": StringName("remove_anchor:%s" % String(opening_id)),
			"label": "Remove %s" % opening_label.to_lower(),
			"hint": str(descriptor.get("reason", "Remove this opening from the story.")),
			"tone": 3,
		})
	selection["actions"] = actions
	return selection


static func _component_label(kind: StringName) -> String:
	match kind:
		&"half_wall":
			return "Half wall"
		&"fence":
			return "Fence"
		_:
			return "Full wall"


static func _story_label(draft: ExteriorDraft, story_id: StringName) -> String:
	var index := draft.get_story_index(story_id)
	if index < 0:
		return "Story"
	return "Story %d" % (index + 1)


static func _handle_point(rect: Rect2, handle: int) -> Vector2:
	for row in handle_points(rect):
		if int(row["handle"]) == handle:
			return row["point"]
	return rect.get_center()
