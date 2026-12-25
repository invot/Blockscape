class_name SiteCatalog
extends RefCounted
## Site tab descriptors for the Building Creator (BC3.4).
##
## One stable descriptor per item family, with player labels, the supported
## target, typed controls (units, range, step, default) and preview metadata.
## The list is plain data: it owns no input, no save and no treasury, and the HUD
## renders it through the existing snapshot-catalog seam (DESIGN.md, catalog seam).
##
## Item values are Dictionary records, not Resources: a site plan lives inside
## BuildingBlueprint.authoring, which is primitive-only (skills/01 §5b).

const TAB_ID := &"site"
const SAVE_VERSION := 1
const MAX_ITEMS := 64

const ITEM_KINDS: Array[StringName] = [
	&"garage",
	&"driveway",
	&"drive_through",
	&"parking",
	&"loading",
	&"accessibility",
	&"sign",
	&"bollard",
	&"wheel_stop",
	&"light",
	&"curb_transition",
]

const LABELS := {
	&"garage": "Garage",
	&"driveway": "Driveway",
	&"drive_through": "Drive-through",
	&"parking": "Parking stamp",
	&"loading": "Loading apron",
	&"accessibility": "Accessibility marking",
	&"sign": "Site sign",
	&"bollard": "Bollard",
	&"wheel_stop": "Wheel stop",
	&"light": "Site light",
	&"curb_transition": "Curb transition",
}

const ICONS := {
	&"garage": &"ti-home-2",
	&"driveway": &"ti-road",
	&"drive_through": &"ti-arrows-right",
	&"parking": &"ti-parking",
	&"loading": &"ti-truck-delivery",
	&"accessibility": &"ti-accessible",
	&"sign": &"ti-sign-right",
	&"bollard": &"ti-traffic-cone",
	&"wheel_stop": &"ti-minus",
	&"light": &"ti-bulb",
	&"curb_transition": &"ti-vector-bezier-2",
}

const HINTS := {
	&"garage": "Attached or detached, one to four bays plus a service bay.",
	&"driveway": "Drag a spline from the curb to the garage apron.",
	&"drive_through": "Drag a route through the building; tight turns are refused.",
	&"parking": "Stamp a 45°, 60° or 90° parking row with its aisle.",
	&"loading": "Dock face, doors and a turning apron for deliveries.",
	&"accessibility": "Hatched access marking beside an accessible stall.",
	&"sign": "Parking, access, loading or directional sign on a post.",
	&"bollard": "Short protective post; keep it out of turning aprons.",
	&"wheel_stop": "Concrete stop at the head of a parking stall.",
	&"light": "Parking-lot light with a stated coverage radius.",
	&"curb_transition": "Flared curb cut that joins the apron to the street.",
}

const TARGETS := {
	&"garage": &"lot_ground",
	&"driveway": &"lot_ground",
	&"drive_through": &"lot_ground",
	&"parking": &"lot_ground",
	&"loading": &"lot_ground",
	&"accessibility": &"lot_ground",
	&"sign": &"lot_ground",
	&"bollard": &"lot_ground",
	&"wheel_stop": &"lot_ground",
	&"light": &"lot_ground",
	&"curb_transition": &"lot_ground",
}

## Material slots the site preview can paint. Ids exist in BuildingMaterials.
const MATERIAL_IDS: Array[StringName] = [&"concrete", &"brick", &"render", &"timber", &"trim", &"roof"]
const DEFAULT_SLOTS := {
	&"walls": &"concrete",
	&"roof": &"roof",
	&"door": &"trim",
	&"paving": &"concrete",
}
const WALL_MATERIALS: Array[String] = ["concrete", "brick", "render", "timber"]
const PAVING_MATERIALS: Array[String] = ["concrete", "trim", "render", "brick"]
const MARKING_MATERIALS: Array[String] = ["trim", "concrete", "render"]
const SIGN_KINDS: Array[String] = ["parking", "access", "loading", "ada", "direction"]
const PARKING_ANGLES: Array[String] = ["45", "60", "90"]
const GARAGE_MOUNTS: Array[String] = ["attached", "detached"]


## One tool row per family, ready for the Studio catalog. The id is the item kind.
static func catalog_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for kind in ITEM_KINDS:
		var row := descriptor(kind)
		rows.append({
			"id": kind,
			"label": str(row["label"]),
			"icon": StringName(str(row["icon"])),
			"hint": str(row["hint"]),
			"available": true,
		})
	return rows


## The snapshot's catalog dictionary: {&"site": [tool rows]}. CreatorCatalog reads
## either a StringName or a String key.
static func snapshot_catalog() -> Dictionary:
	return {TAB_ID: catalog_rows()}


static func has_kind(kind: StringName) -> bool:
	return ITEM_KINDS.has(kind)


static func descriptor(kind: StringName) -> Dictionary:
	var safe := kind if ITEM_KINDS.has(kind) else &"garage"
	var controls := controls_for(safe)
	return {
		"id": safe,
		"tab": TAB_ID,
		"label": str(LABELS.get(safe, "Site item")),
		"icon": StringName(ICONS.get(safe, &"ti-square")),
		"hint": str(HINTS.get(safe, "")),
		"available": true,
		"target": StringName(TARGETS.get(safe, &"lot_ground")),
		"targets": PackedStringArray(["draft", "live_lot"]),
		"controls": controls,
		"defaults": defaults_for(safe),
		"preview": {
			"footprint": true,
			"paving": safe in [&"driveway", &"drive_through", &"parking", &"loading", &"accessibility", &"curb_transition"],
			"collision": safe in [&"garage", &"parking", &"loading", &"accessibility"],
			"turning": safe in [&"garage", &"driveway", &"drive_through", &"loading"],
		},
		"material_slots": DEFAULT_SLOTS.duplicate(),
	}


## Defaults for one family, id -> typed value.
static func defaults_for(kind: StringName) -> Dictionary:
	var out := {}
	for control in controls_for(kind):
		out[StringName(control["id"])] = control["default"]
	return out


static func controls_for(kind: StringName) -> Array[Dictionary]:
	match kind:
		&"garage":
			return _garage_controls()
		&"driveway":
			return _driveway_controls()
		&"drive_through":
			return _drive_through_controls()
		&"parking":
			return _parking_controls()
		&"loading":
			return _loading_controls()
		&"accessibility":
			return _accessibility_controls()
		&"sign":
			return _sign_controls()
		&"bollard":
			return _bollard_controls()
		&"wheel_stop":
			return _wheel_stop_controls()
		&"light":
			return _light_controls()
		&"curb_transition":
			return _curb_transition_controls()
		_:
			return []


static func _garage_controls() -> Array[Dictionary]:
	return [
		_control(&"mount", "Mount", &"select", "attached", 0.0, 0.0, 0.0, "", GARAGE_MOUNTS),
		_control(&"bays", "Vehicle bays", &"stepper", 2, 1.0, 4.0, 1.0, ""),
		_control(&"service_bay", "Service bay", &"toggle", false),
		_control(&"bay_width_m", "Bay width", &"slider", 3.2, 2.8, 4.0, 0.05, "m"),
		_control(&"bay_depth_m", "Bay depth", &"slider", 6.2, 5.0, 8.0, 0.1, "m"),
		_control(&"door_width_m", "Vehicle door width", &"slider", 2.8, 2.2, 3.6, 0.05, "m"),
		_control(&"door_height_m", "Vehicle door height", &"slider", 2.4, 2.0, 3.0, 0.05, "m"),
		_control(&"side_load", "Side-load doors", &"toggle", false),
		_control(&"material", "Walls", &"select", "concrete", 0.0, 0.0, 0.0, "", WALL_MATERIALS),
		_control(&"apron_depth_m", "Turning apron", &"slider", 7.5, 4.0, 12.0, 0.1, "m"),
		_control(&"turning_radius_m", "Turning radius", &"slider", 6.0, 3.0, 10.0, 0.1, "m"),
	]


static func _driveway_controls() -> Array[Dictionary]:
	return [
		_control(&"width_m", "Width", &"slider", 4.0, 3.0, 6.0, 0.1, "m"),
		_control(&"material", "Paving", &"select", "concrete", 0.0, 0.0, 0.0, "", PAVING_MATERIALS),
		_control(&"curb_connection", "Connects to curb", &"toggle", true),
	]


static func _drive_through_controls() -> Array[Dictionary]:
	return [
		_control(&"width_m", "Width", &"slider", 4.5, 3.2, 6.0, 0.1, "m"),
		_control(&"min_turn_radius_m", "Minimum turn radius", &"slider", 6.0, 3.0, 12.0, 0.1, "m"),
		_control(&"height_clearance_m", "Portal clearance", &"slider", 3.2, 2.4, 5.0, 0.1, "m"),
		_control(&"portal_width_m", "Portal width", &"slider", 4.5, 3.2, 8.0, 0.1, "m"),
		_control(&"portal_height_m", "Portal height", &"slider", 3.2, 2.4, 5.0, 0.1, "m"),
		_control(&"material", "Paving", &"select", "concrete", 0.0, 0.0, 0.0, "", PAVING_MATERIALS),
	]


static func _parking_controls() -> Array[Dictionary]:
	return [
		_control(&"angle", "Parking angle", &"select", "90", 0.0, 0.0, 0.0, "°", PARKING_ANGLES),
		_control(&"hand", "Angled direction", &"select", "left", 0.0, 0.0, 0.0, "", ["left", "right"]),
		_control(&"ev", "EV stalls", &"stepper", 0, 0.0, 40.0, 1.0, ""),
		_control(&"stalls", "Stalls", &"stepper", 6, 1.0, 40.0, 1.0, ""),
		_control(&"accessible", "Accessible stalls", &"stepper", 0, 0.0, 20.0, 1.0, ""),
		_control(&"stall_width_m", "Stall width", &"slider", 2.7, 2.4, 3.2, 0.05, "m"),
		_control(&"stall_depth_m", "Stall depth", &"slider", 5.4, 4.8, 6.0, 0.1, "m"),
		_control(&"aisle_m", "Aisle", &"slider", 6.0, 4.5, 8.0, 0.1, "m"),
		_control(&"material", "Surface", &"select", "concrete", 0.0, 0.0, 0.0, "", PAVING_MATERIALS),
	]


static func _loading_controls() -> Array[Dictionary]:
	return [
		_control(&"docks", "Dock doors", &"stepper", 1, 1.0, 4.0, 1.0, ""),
		_control(&"dock_width_m", "Dock door width", &"slider", 3.5, 3.0, 5.0, 0.1, "m"),
		_control(&"apron_depth_m", "Apron depth", &"slider", 18.0, 8.0, 25.0, 0.5, "m"),
		_control(&"dock_height_m", "Dock height", &"slider", 1.2, 0.6, 1.6, 0.05, "m"),
		_control(&"material", "Apron surface", &"select", "concrete", 0.0, 0.0, 0.0, "", PAVING_MATERIALS),
	]


static func _accessibility_controls() -> Array[Dictionary]:
	return [
		_control(&"length_m", "Length", &"slider", 5.4, 4.8, 6.0, 0.1, "m"),
		_control(&"width_m", "Width", &"slider", 1.5, 1.2, 2.4, 0.1, "m"),
		_control(&"stripes", "Hatch lines", &"stepper", 6, 0.0, 12.0, 1.0, ""),
		_control(&"material", "Paint", &"select", "trim", 0.0, 0.0, 0.0, "", MARKING_MATERIALS),
	]


static func _sign_controls() -> Array[Dictionary]:
	return [
		_control(&"sign_kind", "Sign", &"select", "parking", 0.0, 0.0, 0.0, "", SIGN_KINDS),
		_control(&"height_m", "Post height", &"slider", 2.1, 1.4, 3.0, 0.1, "m"),
		_control(&"width_m", "Plate width", &"slider", 0.6, 0.4, 1.2, 0.05, "m"),
		_control(&"material", "Post", &"select", "trim", 0.0, 0.0, 0.0, "", MARKING_MATERIALS),
	]


static func _bollard_controls() -> Array[Dictionary]:
	return [
		_control(&"radius_m", "Radius", &"slider", 0.12, 0.08, 0.3, 0.01, "m"),
		_control(&"height_m", "Height", &"slider", 0.9, 0.4, 1.4, 0.05, "m"),
		_control(&"material", "Material", &"select", "trim", 0.0, 0.0, 0.0, "", MARKING_MATERIALS),
	]


static func _wheel_stop_controls() -> Array[Dictionary]:
	return [
		_control(&"length_m", "Length", &"slider", 1.8, 1.2, 2.4, 0.05, "m"),
		_control(&"depth_m", "Depth", &"slider", 0.15, 0.1, 0.3, 0.01, "m"),
		_control(&"material", "Material", &"select", "concrete", 0.0, 0.0, 0.0, "", PAVING_MATERIALS),
	]


static func _light_controls() -> Array[Dictionary]:
	return [
		_control(&"height_m", "Pole height", &"slider", 6.0, 4.0, 12.0, 0.5, "m"),
		_control(&"spread_m", "Coverage radius", &"slider", 9.0, 5.0, 15.0, 0.5, "m"),
		_control(&"material", "Pole", &"select", "trim", 0.0, 0.0, 0.0, "", MARKING_MATERIALS),
	]


static func _curb_transition_controls() -> Array[Dictionary]:
	return [
		_control(&"width_m", "Curb cut width", &"slider", 4.0, 3.0, 8.0, 0.1, "m"),
		_control(&"flare_m", "Flare", &"slider", 2.0, 0.0, 4.0, 0.1, "m"),
		_control(&"material", "Paving", &"select", "concrete", 0.0, 0.0, 0.0, "", PAVING_MATERIALS),
	]


static func _control(
	id: StringName,
	label: String,
	kind: StringName,
	default_value: Variant,
	min_value: float = 0.0,
	max_value: float = 0.0,
	step: float = 0.0,
	unit: String = "",
	options: Array = []
) -> Dictionary:
	var option_list := PackedStringArray()
	for option in options:
		option_list.append(str(option))
	return {
		"id": id,
		"label": label,
		"kind": kind,
		"default": default_value,
		"min": min_value,
		"max": max_value,
		"step": step,
		"unit": unit,
		"options": option_list,
		"live_preview": true,
	}


## A typed item value. With no id the global Ids counter mints one; a caller that
## must stay pure (a preview) supplies an id and calls normalize_item() directly.
static func make_item(
	kind: StringName,
	position: Vector2 = Vector2.ZERO,
	rotation: float = 0.0,
	overrides: Dictionary = {}
) -> Dictionary:
	if not has_kind(kind):
		return {}
	var item_id := StringName(str(overrides.get("item_id", "")))
	if String(item_id).is_empty():
		item_id = Ids.next(&"site")
	var raw_controls: Variant = overrides.get("controls", {})
	return normalize_item({
		"item_id": item_id,
		"kind": kind,
		"position": position,
		"rotation": rotation,
		"points": overrides.get("points", PackedVector2Array()),
		"controls": raw_controls if raw_controls is Dictionary else {},
	}, item_id)


## One item value with every field checked, clamped and defaulted. Unknown kinds
## return {}. `fallback_id` keeps a preview deterministic without minting an id.
static func normalize_item(raw: Variant, fallback_id: StringName = &"") -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var source: Dictionary = raw
	var kind := StringName(str(source.get("kind", "")))
	if not has_kind(kind):
		return {}
	var item_id := StringName(str(source.get("item_id", "")))
	if String(item_id).is_empty():
		item_id = fallback_id
	if String(item_id).is_empty():
		return {}
	var position := SiteGeom.as_vector2(source.get("position", Vector2.ZERO))
	var rotation_value: Variant = source.get("rotation", 0.0)
	var rotation := 0.0
	if rotation_value is float or rotation_value is int:
		rotation = float(rotation_value)
	if not is_finite(rotation):
		rotation = 0.0
	var controls: Variant = source.get("controls", {})
	var normalized := normalize_controls(kind, controls if controls is Dictionary else {})
	return {
		"item_id": item_id,
		"kind": kind,
		"position": position,
		"rotation": rotation,
		"points": SiteGeom.as_points(source.get("points", PackedVector2Array())),
		"controls": normalized,
	}


static func normalize_controls(kind: StringName, raw: Dictionary) -> Dictionary:
	var out := defaults_for(kind)
	for control in controls_for(kind):
		var control_id := StringName(control["id"])
		if not raw.has(control_id) and not raw.has(String(control_id)):
			continue
		var value: Variant = raw[control_id] if raw.has(control_id) else raw[String(control_id)]
		out[control_id] = _normalize_control(control, value)
	return out


static func _normalize_control(control: Dictionary, value: Variant) -> Variant:
	var control_kind := StringName(control["kind"])
	var default_value: Variant = control["default"]
	match control_kind:
		&"toggle":
			if value is bool:
				return value
			if value is int or value is float:
				return float(value) > 0.5
			return default_value
		&"select":
			var text := str(value)
			var options: PackedStringArray = control["options"]
			return text if options.has(text) else str(default_value)
		&"stepper":
			if not (value is int or value is float):
				return default_value
			var number := float(value)
			if not is_finite(number):
				return default_value
			var low := float(control["min"])
			var high := float(control["max"])
			return int(roundf(clampf(number, low, high)))
		&"slider":
			if not (value is int or value is float):
				return default_value
			var number := float(value)
			if not is_finite(number):
				return default_value
			var low := float(control["min"])
			var high := float(control["max"])
			var step := float(control["step"])
			var clamped := clampf(number, low, high)
			if step > 0.0:
				clamped = low + roundf((clamped - low) / step) * step
				clamped = clampf(clamped, low, high)
			return clamped
		_:
			return value


## A copy that is safe to store in a Resource or a save section: ids as Strings,
## points as [x, y] pairs, numbers as int or float.
static func item_to_dict(item: Dictionary) -> Dictionary:
	var points: PackedVector2Array = SiteGeom.as_points(item.get("points", PackedVector2Array()))
	var point_rows: Array = []
	for point in points:
		point_rows.append([point.x, point.y])
	var controls: Dictionary = item.get("controls", {})
	var control_rows := {}
	for key in controls.keys():
		control_rows[String(key)] = controls[key]
	var position := SiteGeom.as_vector2(item.get("position", Vector2.ZERO))
	return {
		"item_id": String(item.get("item_id", "")),
		"kind": String(item.get("kind", "")),
		"position": [position.x, position.y],
		"rotation": float(item.get("rotation", 0.0)),
		"points": point_rows,
		"controls": control_rows,
	}


## Decode item_to_dict(). A missing id falls back to a deterministic row id.
static func item_from_dict(value: Variant, fallback_id: StringName = &"") -> Dictionary:
	if not (value is Dictionary):
		return {}
	var source: Dictionary = value
	var position := _decode_point(source.get("position", [0.0, 0.0]))
	var controls: Dictionary = {}
	var raw_controls: Variant = source.get("controls", {})
	if raw_controls is Dictionary:
		for key in (raw_controls as Dictionary).keys():
			controls[StringName(str(key))] = (raw_controls as Dictionary)[key]
	return normalize_item({
		"item_id": str(source.get("item_id", fallback_id)),
		"kind": str(source.get("kind", "")),
		"position": position,
		"rotation": float(source.get("rotation", 0.0)),
		"points": SiteGeom.as_points(source.get("points", [])),
		"controls": controls,
	}, fallback_id)


static func _decode_point(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array:
		var rows: Array = value
		if rows.size() >= 2:
			return Vector2(float(rows[0]), float(rows[1]))
	return Vector2.ZERO
