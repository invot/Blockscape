class_name HandlePick
extends RefCounted
## Which grab handle the pointer means (BM3.2). A visible handle beats the face behind it.
## A handle hidden behind the model never beats a face in front of it, so a click on a
## wall cannot grab the handle of the far side.

const REACH_PX := 18.0
## The hovered handle stays hovered to here.
const KEEP_PX := 24.0
const HIDDEN_REACH_PX := 9.0
## Zoomed out, handles crowd: each one's reach shrinks to this share of the distance to
## its nearest neighbour, so the body between them can still be grabbed.
const CROWD_SHARE := 0.45
const MIN_REACH_PX := 6.0
## Handles this close on screen are the same distance from the pointer; the nearer to the
## camera wins.
const TIE_PX := 3.0


## Index into `handles`, or -1.
## A handle: `{"key": StringName, "screen": Vector2, "depth": float, "hidden": bool}`,
## `depth` being its distance from the camera. `over_face`: the pointer is on a visible
## face of the model. `held`: the key returned for the previous event.
static func pick(
	pointer: Vector2, handles: Array[Dictionary], over_face: bool, held: StringName = &""
) -> int:
	var best := -1
	var best_away := INF
	var best_hidden := true
	for index in handles.size():
		var handle := handles[index]
		var hidden := bool(handle.get("hidden", false))
		if hidden and over_face:
			continue
		var away := pointer.distance_to(handle["screen"])
		var reach := HIDDEN_REACH_PX if hidden else reach_of(index, handles)
		if not hidden and held != &"" and StringName(handle.get("key", &"")) == held:
			# Kept a little longer, with the same share of the crowd.
			reach *= KEEP_PX / REACH_PX
			if away <= reach:
				away *= REACH_PX / KEEP_PX
		if away > reach:
			continue
		var better := best < 0 or (best_hidden and not hidden)
		if not better and hidden == best_hidden:
			if absf(away - best_away) <= TIE_PX:
				better = float(handle.get("depth", 0.0)) < float(handles[best].get("depth", 0.0))
			else:
				better = away < best_away
		if better:
			best = index
			best_away = away
			best_hidden = hidden
	return best


## The reach of one visible handle among the others, in pixels.
static func reach_of(index: int, handles: Array[Dictionary]) -> float:
	var at: Vector2 = handles[index]["screen"]
	var nearest := INF
	for other in handles.size():
		if other != index and not bool(handles[other].get("hidden", false)):
			var apart := at.distance_to(handles[other]["screen"])
			if apart > TIE_PX:
				nearest = minf(nearest, apart)
	return clampf(nearest * CROWD_SHARE, MIN_REACH_PX, REACH_PX)


## True when one of `boxes` (the model's volumes, world axes) stands between the eye and `at`.
static func is_hidden(eye: Vector3, at: Vector3, boxes: Array[AABB]) -> bool:
	for box in boxes:
		# Shrunk, so a handle resting on a face is not hidden by that face.
		var solid := box.grow(-0.05)
		if solid.has_volume() and solid.intersects_segment(eye, at) != null:
			return true
	return false
