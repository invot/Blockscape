class_name BuildFeedback
extends RefCounted
## One thing the player just did, for motion, dust and sound (CR-105). Post it through
## PresentationService.post() after the change was accepted; nothing may depend on it.

## `stroke`: part of a held stroke that changed something. `snap`: a held piece reached the
## next step. `cancelled` is silent and ends the motion of its source.
const PHASES: Array[StringName] = [&"accepted", &"undone", &"redone", &"stroke", &"snap", &"cancelled"]


## `extra` may add `source` and `area` (AABB, world), and whatever a listener understands.
static func event(verb: StringName, phase: StringName, material: StringName = &"", at: Vector3 = Vector3.ZERO,
		strength: float = 0.5, extra: Dictionary = {}) -> Dictionary:
	var out := {"verb": verb, "phase": phase, "material": material, "at": at,
		"strength": clampf(strength, 0.0, 1.0), "source": &""}
	out.merge(extra)
	if extra.has("source"):
		out["source"] = StringName(str(extra["source"]))
	return out


## What a listener may rely on: a known phase, a finite place.
static func is_sound(event_row: Dictionary) -> bool:
	var at: Variant = event_row.get("at")
	return PHASES.has(event_row.get("phase", &"")) and at is Vector3 and (at as Vector3).is_finite()


## The cue id for A's sound table, or empty for silence. Undone sounds the same for everything.
static func cue_id(event_row: Dictionary) -> StringName:
	match event_row.get("phase", &""):
		&"undone":
			return &"undo"
		&"snap":
			return &"snap"
		&"cancelled":
			return &""
	if event_row.get("verb", &"") == &"paint":
		return &"paint"
	return StringName(str(event_row.get("material", "")))
