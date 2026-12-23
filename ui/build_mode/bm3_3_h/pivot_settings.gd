class_name BuilderPivotSettings
extends RefCounted
## The two camera pivot switches as Settings cards (BM3.3). The catalog builder
## preloads nothing, so it reaches BM1.4's preference file through this name.

const Pivots := preload("res://ui/build_mode/bm1_4_h/pivot_preferences.gd")
## Drawer control id -> preference key.
const KEYS := {
	&"camera_zoom_pivot": Pivots.ZOOM_TO_CURSOR,
	&"camera_orbit_pivot": Pivots.ORBIT_CURSOR,
}


static func read(control_id: StringName) -> bool:
	return Pivots.read(KEYS[control_id])


## False for anything but a check value on one of the two switches.
static func apply(control_id: StringName, raw: Variant) -> bool:
	return raw is bool and KEYS.has(control_id) and Pivots.write(KEYS[control_id], raw) == OK
