class_name DetailDescriptor
extends Resource
## One Exterior Details catalog entry (BC3.3).
##
## A descriptor is pure data: a stable id, a player label, the anchors it accepts,
## typed controls with units/ranges/defaults, and named material slots. The catalog
## renders it, the solver reads it, and nothing here touches the scene tree.
##
## Control rows use the same vocabulary as the Studio's generic option rendering:
##   {id, label, kind, unit, min, max, step, default, options}
## `kind` is "slider", "stepper", "toggle" or "select". A select's value is one of
## `options`; a numeric control's default is inside [min, max].
##
## A material slot row is {id, label, material}: `material` names a palette entry
## (BuildingMaterials.IDS) and `id` is the slot a colourway remaps.

@export var id: StringName = &""
@export var label := ""
## "platform", "cantilever", "run", "support", "connection", "shade" or "span".
@export var family: StringName = &"platform"
@export var icon: StringName = &"ti-home-2"
@export var hint := ""
@export var tab: StringName = &"details"
@export var anchors: Array[StringName] = []
@export var default_anchor: StringName = &"slab"
@export var controls: Array[Dictionary] = []
@export var material_slots: Array[Dictionary] = []
## Extra defaults that are not controls (e.g. `elevation_offset`).
@export var defaults: Dictionary = {}
@export var min_width := 0.6
@export var max_width := 12.0
@export var min_depth := 0.3
@export var max_depth := 4.0
## Longest supported projection or span in metres. 0 means "this type does not span".
## The solver reports a blocking issue above it; the handle still shows the geometry.
@export var max_span := 0.0
## True when the type can carry an exterior stair or ramp.
@export var supports_connection := false


func has_anchor(anchor_kind: StringName) -> bool:
	return anchors.has(anchor_kind)


func control(control_id: StringName) -> Dictionary:
	for raw in controls:
		var row: Dictionary = raw
		if StringName(str(row.get("id", ""))) == control_id:
			return row.duplicate(true)
	return {}


## A control's default (or the descriptor override), with a fallback for a type
## that has no such control.
func default_of(control_id: StringName, fallback: Variant = null) -> Variant:
	if defaults.has(String(control_id)):
		return defaults[String(control_id)]
	var row := control(control_id)
	if row.is_empty():
		return fallback
	return row.get("default", fallback)


## Every control default plus the extra defaults, keyed by String so the value
## survives a JSON export unchanged. Placement fields (width, depth,
## elevation_offset) are not params; they are their own columns.
func default_params() -> Dictionary:
	var out: Dictionary = {}
	for raw in controls:
		var row: Dictionary = raw
		var key := str(row.get("id", ""))
		if key.is_empty() or key == "width" or key == "depth" or key == "elevation_offset":
			continue
		out[key] = row.get("default")
	for key in defaults.keys():
		var name := str(key)
		if name == "width" or name == "depth" or name == "elevation_offset":
			continue
		out[name] = defaults[key]
	return out


func clamp_width(value: float) -> float:
	return clampf(value, min_width, max_width)


func clamp_depth(value: float) -> float:
	return clampf(value, min_depth, max_depth)


## The row the Studio catalog renders. Keys match the tolerant CreatorCatalog
## normalizer, plus the typed data the context panel needs.
func to_row() -> Dictionary:
	return {
		"id": id,
		"label": label,
		"icon": icon,
		"hint": hint,
		"tab": tab,
		"family": family,
		"available": true,
		"anchors": anchors.duplicate(),
		"default_anchor": default_anchor,
		"controls": controls.duplicate(true),
		"material_slots": material_slots.duplicate(true),
		"defaults": defaults.duplicate(true),
		"preview": {
			"width": clamp_width(float(default_of(&"width", 3.0))),
			"depth": clamp_depth(float(default_of(&"depth", 1.5))),
			"max_span": max_span,
		},
	}


## A descriptor that fails this is a bug in the catalog, not player input.
func is_valid() -> bool:
	if String(id).is_empty() or label.strip_edges().is_empty():
		return false
	if family == &"" or anchors.is_empty():
		return false
	if not anchors.has(default_anchor):
		return false
	if min_width > max_width or min_depth > max_depth:
		return false
	var seen: Dictionary = {}
	for raw in controls:
		if not (raw is Dictionary):
			return false
		var row: Dictionary = raw
		var control_id := str(row.get("id", ""))
		var kind := str(row.get("kind", ""))
		if control_id.is_empty() or seen.has(control_id):
			return false
		seen[control_id] = true
		if kind != "slider" and kind != "stepper" and kind != "toggle" and kind != "select":
			return false
		if kind == "select":
			var options: PackedStringArray = row.get("options", PackedStringArray())
			if options.is_empty() or not options.has(str(row.get("default", ""))):
				return false
			continue
		if kind == "toggle":
			continue
		var min_value := float(row.get("min", 0.0))
		var max_value := float(row.get("max", 0.0))
		var step := float(row.get("step", 0.0))
		var default_value := float(row.get("default", 0.0))
		if min_value >= max_value or step <= 0.0:
			return false
		if default_value < min_value - 0.000001 or default_value > max_value + 0.000001:
			return false
	var slots_seen: Dictionary = {}
	for raw in material_slots:
		if not (raw is Dictionary):
			return false
		var row: Dictionary = raw
		var slot_id := str(row.get("id", ""))
		if slot_id.is_empty() or slots_seen.has(slot_id):
			return false
		slots_seen[slot_id] = true
		if not BuildingMaterials.IDS.has(StringName(str(row.get("material", "")))):
			return false
	return true
