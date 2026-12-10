class_name DetailsCatalog
extends RefCounted
## The Exterior Details catalog and its representative kit presets (BC3.3).
##
## Ten stable descriptors cover DESIGN.md's exterior details: porch, deck,
## balcony, loggia, rail, column, stair, ramp, awning and bridge. Each row is a
## DetailDescriptor Resource, built once per session, so the Studio can render it
## as data and the solver can read typed defaults.
##
## The rows are already in the shape CreatorCatalog.normalize() accepts:
## `catalog_entries()` can be handed straight to the `details` tab of the session
## snapshot without the HUD knowing this module exists.

const DESCRIPTOR_IDS: Array[StringName] = [
	&"porch",
	&"deck",
	&"balcony",
	&"loggia",
	&"rail",
	&"column",
	&"stair",
	&"ramp",
	&"awning",
	&"bridge",
]

const FAMILY_PLATFORM := &"platform"
const FAMILY_CANTILEVER := &"cantilever"
const FAMILY_RUN := &"run"
const FAMILY_SUPPORT := &"support"
const FAMILY_CONNECTION := &"connection"
const FAMILY_SHADE := &"shade"
const FAMILY_SPAN := &"span"

static var _descriptors: Array[DetailDescriptor] = []
static var _kits: Array[Dictionary] = []


# --- public ------------------------------------------------------------------


static func descriptors() -> Array[DetailDescriptor]:
	if _descriptors.is_empty():
		_build()
	return _descriptors


static func descriptor(descriptor_id: StringName) -> DetailDescriptor:
	for row in descriptors():
		if row != null and row.id == descriptor_id:
			return row
	return null


## Rows for the Studio's `details` tab. Order is the player's reading order.
static func catalog_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in descriptors():
		if row != null:
			out.append(row.to_row())
	return out


static func kits() -> Array[Dictionary]:
	if _kits.is_empty():
		_build()
	var out: Array[Dictionary] = []
	for raw in _kits:
		out.append((raw as Dictionary).duplicate(true))
	return out


static func kit(kit_id: StringName) -> Dictionary:
	for raw in kits():
		var row: Dictionary = raw
		if StringName(str(row.get("id", ""))) == kit_id:
			return row
	return {}


static func material_slots(descriptor_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var row := descriptor(descriptor_id)
	if row == null:
		return out
	for raw in row.material_slots:
		out.append((raw as Dictionary).duplicate(true))
	return out


## A placement with the descriptor's default size, controls and material slots.
## Returns null for an unknown type, so a caller can refuse cleanly.
static func make_placement(
	descriptor_id: StringName,
	story_id: StringName,
	anchor_kind: StringName,
	point: Vector2,
	source_id: StringName = &""
) -> DetailPlacement:
	var row := descriptor(descriptor_id)
	if row == null:
		return null
	var anchor := anchor_kind if row.has_anchor(anchor_kind) else row.default_anchor
	var placement := DetailPlacement.create(descriptor_id, story_id, anchor, point, source_id)
	placement.width = float(row.default_of(&"width", row.max_width * 0.5))
	placement.depth = float(row.default_of(&"depth", row.max_depth * 0.5))
	placement.elevation_offset = float(row.default_of(&"elevation_offset", 0.0))
	placement.params = row.default_params()
	for raw in row.material_slots:
		var slot: Dictionary = raw
		placement.slots[str(slot.get("id", ""))] = String(slot.get("material", "trim"))
	return placement


## Copy a preset onto an existing placement. The kit never changes the anchor
## point or the story: a preset is a configuration, not a location.
static func apply_kit(placement: DetailPlacement, kit_id: StringName) -> bool:
	if placement == null:
		return false
	var row := kit(kit_id)
	if row.is_empty():
		return false
	if StringName(str(row.get("descriptor_id", ""))) != placement.descriptor_id:
		return false
	placement.width = float(row.get("width", placement.width))
	placement.depth = float(row.get("depth", placement.depth))
	placement.elevation_offset = float(row.get("elevation_offset", placement.elevation_offset))
	var params: Variant = row.get("params", {})
	if params is Dictionary:
		for key in (params as Dictionary).keys():
			placement.params[str(key)] = (params as Dictionary)[key]
	var slots: Variant = row.get("slots", {})
	if slots is Dictionary:
		for key in (slots as Dictionary).keys():
			placement.slots[str(key)] = (slots as Dictionary)[key]
	return true


# --- construction ------------------------------------------------------------


static func _build() -> void:
	_descriptors = []
	_descriptors.append(_porch())
	_descriptors.append(_deck())
	_descriptors.append(_balcony())
	_descriptors.append(_loggia())
	_descriptors.append(_rail())
	_descriptors.append(_column())
	_descriptors.append(_stair())
	_descriptors.append(_ramp())
	_descriptors.append(_awning())
	_descriptors.append(_bridge())
	_kits = _build_kits()


static func _porch() -> DetailDescriptor:
	return _descriptor({
		"id": "porch",
		"label": "Porch",
		"family": FAMILY_PLATFORM,
		"icon": "ti-home-2",
		"hint": "A raised platform with posts, rails and steps at a slab edge.",
		"anchors": ["slab", "terrain", "wall"],
		"anchor": "slab",
		"controls": _concat([
			_slider("width", "Width", "m", 0.9, 9.0, 0.05, 3.0),
			_slider("depth", "Depth", "m", 0.9, 3.6, 0.05, 1.8),
			_slider("elevation_offset", "Floor height", "m", -0.6, 1.6, 0.2, 0.2),
			_select("columns", "Posts", ["none", "corners", "evenly"], "corners"),
			_slider("column_height", "Post height", "m", 2.2, 4.0, 0.1, 2.7),
			_slider("column_spacing", "Post spacing", "m", 1.2, 4.0, 0.1, 2.4),
			_toggle("skirt", "Foundation skirt", true),
			_select("connection", "Access", ["auto", "stair", "ramp", "none"], "auto"),
			_slider("connection_width", "Access width", "m", 0.9, 2.4, 0.05, 1.2),
			_select("rail_sides", "Rails", ["none", "outer", "outer_and_sides"], "outer_and_sides"),
		], _rail_controls()),
		"slots": [
			_slot("deck", "Deck boards", "timber"),
			_slot("skirt", "Skirt", "concrete"),
			_slot("columns", "Posts", "render"),
			_slot("rail", "Rails", "trim"),
			_slot("infill", "Rail infill", "glass"),
		],
		"min_width": 0.9,
		"max_width": 9.0,
		"min_depth": 0.9,
		"max_depth": 3.6,
		"connection": true,
	})


static func _deck() -> DetailDescriptor:
	return _descriptor({
		"id": "deck",
		"label": "Deck",
		"family": FAMILY_PLATFORM,
		"icon": "ti-grid-dots",
		"hint": "A free-standing platform on posts, anchored to the terrain or a slab.",
		"anchors": ["terrain", "slab"],
		"anchor": "terrain",
		"controls": _concat([
			_slider("width", "Width", "m", 1.8, 12.0, 0.05, 4.8),
			_slider("depth", "Depth", "m", 1.8, 6.0, 0.05, 3.2),
			_slider("elevation_offset", "Floor height", "m", -0.4, 1.2, 0.2, 0.2),
			_toggle("support_posts", "Support posts", true),
			_toggle("skirt", "Foundation skirt", true),
			_select("connection", "Access", ["auto", "stair", "ramp", "none"], "auto"),
			_slider("connection_width", "Access width", "m", 0.9, 2.4, 0.05, 1.2),
			_select("rail_sides", "Rails", ["none", "outer", "outer_and_sides"], "outer_and_sides"),
		], _rail_controls()),
		"slots": [
			_slot("deck", "Deck boards", "timber"),
			_slot("skirt", "Skirt", "concrete"),
			_slot("columns", "Posts", "timber"),
			_slot("rail", "Rails", "trim"),
			_slot("infill", "Rail infill", "glass"),
		],
		"min_width": 1.8,
		"max_width": 12.0,
		"min_depth": 1.8,
		"max_depth": 6.0,
		"connection": true,
	})


static func _balcony() -> DetailDescriptor:
	return _descriptor({
		"id": "balcony",
		"label": "Balcony",
		"family": FAMILY_CANTILEVER,
		"icon": "ti-building",
		"hint": "A projecting balcony on a wall face, with brackets or posts.",
		"anchors": ["wall", "slab"],
		"anchor": "wall",
		"controls": _concat([
			_slider("width", "Width", "m", 0.9, 6.0, 0.05, 2.4),
			_slider("depth", "Projection", "m", 0.5, 3.0, 0.05, 1.2),
			_slider("elevation_offset", "Floor height", "m", 0.0, 1.0, 0.2, 0.0),
			_toggle("brackets", "Brackets", true),
			_select("support_columns", "Posts", ["auto", "always", "none"], "auto"),
			_select("rail_sides", "Rails", ["outer", "outer_and_sides", "none"], "outer_and_sides"),
			_toggle("parapet", "Solid parapet", false),
		], _rail_controls()),
		"slots": [
			_slot("deck", "Balcony slab", "concrete"),
			_slot("brackets", "Brackets", "trim"),
			_slot("columns", "Posts", "render"),
			_slot("rail", "Rails", "trim"),
			_slot("infill", "Rail infill", "glass"),
		],
		"min_width": 0.9,
		"max_width": 6.0,
		"min_depth": 0.5,
		"max_depth": 3.0,
		"max_span": 2.6,
	})


static func _loggia() -> DetailDescriptor:
	return _descriptor({
		"id": "loggia",
		"label": "Loggia",
		"family": FAMILY_CANTILEVER,
		"icon": "ti-building-community",
		"hint": "A covered gallery on a wall face, carried on a row of columns.",
		"anchors": ["wall", "slab"],
		"anchor": "wall",
		"controls": _concat([
			_slider("width", "Width", "m", 1.8, 8.0, 0.05, 3.6),
			_slider("depth", "Depth", "m", 1.2, 3.2, 0.05, 2.0),
			_slider("elevation_offset", "Floor height", "m", 0.0, 1.0, 0.2, 0.0),
			_slider("column_spacing", "Column spacing", "m", 1.6, 4.0, 0.1, 2.4),
			_select("rail_sides", "Rails", ["outer", "outer_and_sides", "none"], "outer_and_sides"),
			_toggle("parapet", "Solid parapet", false),
		], _rail_controls()),
		"slots": [
			_slot("deck", "Gallery floor", "concrete"),
			_slot("columns", "Columns", "render"),
			_slot("rail", "Rails", "trim"),
			_slot("infill", "Rail infill", "glass"),
		],
		"min_width": 1.8,
		"max_width": 8.0,
		"min_depth": 1.2,
		"max_depth": 3.2,
		"max_span": 3.2,
	})


static func _rail() -> DetailDescriptor:
	return _descriptor({
		"id": "rail",
		"label": "Rail",
		"family": FAMILY_RUN,
		"icon": "ti-arrows-horizontal",
		"hint": "A railing run along a slab edge; it shortens to fit the edge.",
		"anchors": ["slab", "terrain", "wall"],
		"anchor": "slab",
		"controls": _concat([
			_slider("width", "Run length", "m", 0.4, 20.0, 0.05, 3.0),
			_slider("elevation_offset", "Base height", "m", -0.2, 0.6, 0.2, 0.0),
		], _rail_controls()),
		"slots": [
			_slot("rail", "Rails", "trim"),
			_slot("infill", "Rail infill", "glass"),
		],
		"min_width": 0.4,
		"max_width": 20.0,
		"min_depth": 0.05,
		"max_depth": 0.1,
	})


static func _column() -> DetailDescriptor:
	return _descriptor({
		"id": "column",
		"label": "Column",
		"family": FAMILY_SUPPORT,
		"icon": "ti-square",
		"hint": "A free-standing post on a slab or the terrain, with base and capital.",
		"anchors": ["slab", "terrain"],
		"anchor": "slab",
		"controls": [
			_slider("width", "Diameter", "m", 0.15, 0.8, 0.01, 0.28),
			_slider("elevation_offset", "Base height", "m", -0.2, 0.6, 0.2, 0.0),
			_slider("height", "Height", "m", 1.4, 6.0, 0.1, 2.7),
			_select("profile", "Profile", ["round", "square"], "round"),
			_slider("base_height", "Base plinth", "m", 0.0, 0.4, 0.02, 0.12),
			_toggle("capital", "Capital", true),
		],
		"slots": [
			_slot("column", "Shaft", "render"),
			_slot("base", "Base", "concrete"),
			_slot("capital", "Capital", "trim"),
		],
		"min_width": 0.15,
		"max_width": 0.8,
		"min_depth": 0.05,
		"max_depth": 0.1,
	})


static func _stair() -> DetailDescriptor:
	return _descriptor({
		"id": "stair",
		"label": "Exterior stair",
		"family": FAMILY_CONNECTION,
		"icon": "ti-trending-up",
		"hint": "A straight flight down from a slab edge to the ground.",
		"anchors": ["slab", "terrain", "wall"],
		"anchor": "slab",
		"controls": [
			_slider("width", "Width", "m", 0.8, 2.4, 0.05, 1.2),
			_slider("elevation_offset", "Top height", "m", -0.2, 1.6, 0.2, 0.0),
			_slider("max_riser", "Max riser", "m", 0.15, 0.22, 0.01, 0.18),
			_slider("tread", "Tread", "m", 0.25, 0.35, 0.01, 0.28),
			_slider("landing", "Bottom landing", "m", 0.0, 2.0, 0.1, 0.9),
			_toggle("railings", "Handrails", true),
		],
		"slots": [
			_slot("treads", "Treads", "concrete"),
			_slot("rail", "Handrails", "trim"),
			_slot("infill", "Rail infill", "glass"),
		],
		"min_width": 0.8,
		"max_width": 2.4,
		"min_depth": 0.05,
		"max_depth": 0.1,
		"connection": true,
	})


static func _ramp() -> DetailDescriptor:
	return _descriptor({
		"id": "ramp",
		"label": "Ramp",
		"family": FAMILY_CONNECTION,
		"icon": "ti-corner-down-right",
		"hint": "An accessible ramp from a slab edge to the ground.",
		"anchors": ["slab", "terrain", "wall"],
		"anchor": "slab",
		"controls": [
			_slider("width", "Width", "m", 0.9, 3.0, 0.05, 1.2),
			_slider("elevation_offset", "Top height", "m", -0.2, 1.6, 0.2, 0.0),
			_select("slope", "Slope", ["1:12", "1:10", "1:8"], "1:12"),
			_slider("landing", "Bottom landing", "m", 0.0, 3.0, 0.1, 1.5),
			_slider("kerb", "Kerb", "m", 0.0, 0.2, 0.01, 0.12),
			_toggle("railings", "Handrails", true),
		],
		"slots": [
			_slot("surface", "Ramp surface", "concrete"),
			_slot("kerb", "Kerbs", "concrete"),
			_slot("rail", "Handrails", "trim"),
			_slot("infill", "Rail infill", "glass"),
		],
		"min_width": 0.9,
		"max_width": 3.0,
		"min_depth": 0.05,
		"max_depth": 0.1,
	})


static func _awning() -> DetailDescriptor:
	return _descriptor({
		"id": "awning",
		"label": "Awning",
		"family": FAMILY_SHADE,
		"icon": "ti-building-store",
		"hint": "A wall-mounted canopy with a valance and optional posts.",
		"anchors": ["wall", "slab"],
		"anchor": "wall",
		"controls": [
			_slider("width", "Width", "m", 1.0, 12.0, 0.05, 4.0),
			_slider("depth", "Projection", "m", 0.6, 3.0, 0.05, 1.8),
			_slider("elevation_offset", "Mount offset", "m", 0.0, 0.6, 0.2, 0.0),
			_slider("mount_height", "Mount height", "m", 1.8, 4.0, 0.1, 2.6),
			_slider("drop", "Outer drop", "m", 0.1, 1.2, 0.05, 0.35),
			_slider("valance", "Valance", "m", 0.0, 0.5, 0.05, 0.25),
			_toggle("posts", "Support posts", false),
		],
		"slots": [
			_slot("canopy", "Canopy", "roof"),
			_slot("frame", "Frame", "trim"),
			_slot("valance", "Valance", "render"),
		],
		"min_width": 1.0,
		"max_width": 12.0,
		"min_depth": 0.6,
		"max_depth": 3.0,
	})


static func _bridge() -> DetailDescriptor:
	return _descriptor({
		"id": "bridge",
		"label": "Skybridge",
		"family": FAMILY_SPAN,
		"icon": "ti-arrows-join",
		"hint": "An open or enclosed bridge between two wall or slab anchors.",
		"anchors": ["wall", "slab"],
		"anchor": "wall",
		"controls": _concat([
			_slider("width", "Deck width", "m", 1.2, 4.0, 0.05, 2.4),
			_slider("elevation_offset", "Deck height", "m", 0.0, 1.0, 0.2, 0.0),
			_slider("clearance", "Clearance below", "m", 2.0, 6.0, 0.1, 2.4),
			_toggle("enclosed", "Enclosed", false),
			_toggle("truss", "Truss", true),
		], _rail_controls()),
		"slots": [
			_slot("deck", "Deck", "concrete"),
			_slot("truss", "Truss", "trim"),
			_slot("rail", "Rails", "trim"),
			_slot("infill", "Glazing", "glass"),
			_slot("roof", "Roof", "roof"),
		],
		"min_width": 1.2,
		"max_width": 4.0,
		"min_depth": 0.2,
		"max_depth": 0.4,
		"max_span": 20.0,
	})


## Representative presets. They configure a placement of their own descriptor;
## they never move it, so a kit can be swapped on a selected detail in place.
static func _build_kits() -> Array[Dictionary]:
	return _dict_array([
		{
			"id": &"kit_stoop",
			"label": "Brick stoop",
			"descriptor_id": &"porch",
			"hint": "A small raised entrance stoop with a skirt and two posts.",
			"width": 2.4,
			"depth": 1.6,
			"elevation_offset": 0.4,
			"params": {"columns": "corners", "column_height": 2.6, "skirt": true, "connection": "auto", "connection_width": 1.1},
			"slots": {"deck": "timber", "skirt": "brick", "columns": "render", "rail": "trim"},
		},
		{
			"id": &"kit_wrap_porch",
			"label": "Wrap porch",
			"descriptor_id": &"porch",
			"hint": "A long porch with an even post row and rails on three sides.",
			"width": 6.0,
			"depth": 2.0,
			"elevation_offset": 0.2,
			"params": {"columns": "evenly", "column_spacing": 2.0, "skirt": true, "rail_sides": "outer_and_sides", "rail_infill": "balusters"},
			"slots": {"deck": "timber", "columns": "render", "rail": "trim"},
		},
		{
			"id": &"kit_timber_deck",
			"label": "Timber deck",
			"descriptor_id": &"deck",
			"hint": "A free-standing deck on posts with a glass rail.",
			"width": 4.8,
			"depth": 3.2,
			"elevation_offset": 0.4,
			"params": {"support_posts": true, "skirt": false, "rail_infill": "glass", "connection": "auto"},
			"slots": {"deck": "timber", "columns": "timber", "rail": "trim", "infill": "glass"},
		},
		{
			"id": &"kit_juliet",
			"label": "Juliet balcony",
			"descriptor_id": &"balcony",
			"hint": "A shallow balcony with a full-height glass rail.",
			"width": 1.4,
			"depth": 0.6,
			"elevation_offset": 0.0,
			"params": {"brackets": true, "rail_infill": "glass", "support_columns": "none"},
			"slots": {"deck": "concrete", "rail": "trim", "infill": "glass"},
		},
		{
			"id": &"kit_cantilever",
			"label": "Cantilever balcony",
			"descriptor_id": &"balcony",
			"hint": "A deeper balcony on brackets with a baluster rail.",
			"width": 3.0,
			"depth": 1.6,
			"elevation_offset": 0.0,
			"params": {"brackets": true, "rail_infill": "balusters", "support_columns": "auto"},
			"slots": {"deck": "concrete", "brackets": "trim", "rail": "trim"},
		},
		{
			"id": &"kit_loggia",
			"label": "Columned loggia",
			"descriptor_id": &"loggia",
			"hint": "A covered gallery carried on a close column row.",
			"width": 4.2,
			"depth": 2.2,
			"elevation_offset": 0.0,
			"params": {"column_spacing": 2.1, "rail_sides": "outer_and_sides", "rail_infill": "panel"},
			"slots": {"deck": "concrete", "columns": "render", "rail": "trim", "infill": "glass"},
		},
		{
			"id": &"kit_porch_column",
			"label": "Round porch column",
			"descriptor_id": &"column",
			"hint": "A round render column with a plinth and a capital.",
			"width": 0.3,
			"depth": 0.1,
			"elevation_offset": 0.0,
			"params": {"height": 2.7, "profile": "round", "base_height": 0.12, "capital": true},
			"slots": {"column": "render", "base": "concrete", "capital": "trim"},
		},
		{
			"id": &"kit_shop_awning",
			"label": "Shop awning",
			"descriptor_id": &"awning",
			"hint": "A wide shop canopy with a deep valance.",
			"width": 4.0,
			"depth": 1.8,
			"elevation_offset": 0.0,
			"params": {"mount_height": 2.6, "drop": 0.35, "valance": 0.3, "posts": false},
			"slots": {"canopy": "roof", "frame": "trim", "valance": "render"},
		},
		{
			"id": &"kit_skybridge",
			"label": "Open skybridge",
			"descriptor_id": &"bridge",
			"hint": "An open truss bridge with glass rails.",
			"width": 2.4,
			"depth": 0.3,
			"elevation_offset": 0.0,
			"params": {"enclosed": false, "truss": true, "rail_infill": "glass", "clearance": 2.4},
			"slots": {"deck": "concrete", "truss": "trim", "rail": "trim", "infill": "glass"},
		},
		{
			"id": &"kit_breezeway",
			"label": "Enclosed breezeway",
			"descriptor_id": &"bridge",
			"hint": "A glazed breezeway with a roof and solid rails.",
			"width": 2.6,
			"depth": 0.35,
			"elevation_offset": 0.2,
			"params": {"enclosed": true, "truss": false, "rail_infill": "panel", "clearance": 2.6},
			"slots": {"deck": "concrete", "truss": "trim", "rail": "trim", "infill": "glass", "roof": "roof"},
		},
	])


static func _dict_array(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


# --- descriptor helpers ------------------------------------------------------


static func _descriptor(data: Dictionary) -> DetailDescriptor:
	var row := DetailDescriptor.new()
	row.id = StringName(str(data.get("id", "")))
	row.label = str(data.get("label", ""))
	row.family = StringName(str(data.get("family", FAMILY_PLATFORM)))
	row.icon = StringName(str(data.get("icon", "ti-home-2")))
	row.hint = str(data.get("hint", ""))
	row.tab = &"details"
	row.anchors = _name_array(data.get("anchors", []))
	row.default_anchor = StringName(str(data.get("anchor", "slab")))
	row.controls = _rows(data.get("controls", []))
	row.material_slots = _rows(data.get("slots", []))
	row.defaults = (data.get("defaults", {}) as Dictionary).duplicate(true)
	row.min_width = float(data.get("min_width", 0.6))
	row.max_width = float(data.get("max_width", 12.0))
	row.min_depth = float(data.get("min_depth", 0.3))
	row.max_depth = float(data.get("max_depth", 4.0))
	row.max_span = float(data.get("max_span", 0.0))
	row.supports_connection = bool(data.get("connection", false))
	return row


static func _name_array(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if value is Array:
		for raw in value as Array:
			var name := StringName(str(raw))
			if name != &"":
				out.append(name)
	return out


static func _rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append((raw as Dictionary).duplicate(true))
	return out


static func _concat(first: Array[Dictionary], second: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in first:
		out.append(row)
	for row in second:
		out.append(row)
	return out


static func _slider(control_id: String, label: String, unit: String, min_value: float, max_value: float, step: float, default_value: float) -> Dictionary:
	return _numeric("slider", control_id, label, unit, min_value, max_value, step, default_value)


static func _stepper(control_id: String, label: String, unit: String, min_value: float, max_value: float, step: float, default_value: float) -> Dictionary:
	return _numeric("stepper", control_id, label, unit, min_value, max_value, step, default_value)


static func _numeric(kind: String, control_id: String, label: String, unit: String, min_value: float, max_value: float, step: float, default_value: float) -> Dictionary:
	return {
		"id": control_id,
		"label": label,
		"kind": kind,
		"unit": unit,
		"min": min_value,
		"max": max_value,
		"step": step,
		"default": default_value,
		"options": PackedStringArray(),
	}


static func _toggle(control_id: String, label: String, default_value: bool) -> Dictionary:
	return {
		"id": control_id,
		"label": label,
		"kind": "toggle",
		"unit": "",
		"min": 0.0,
		"max": 1.0,
		"step": 1.0,
		"default": default_value,
		"options": PackedStringArray(),
	}


static func _select(control_id: String, label: String, options: Array, default_value: String) -> Dictionary:
	var packed := PackedStringArray()
	for option in options:
		packed.append(str(option))
	return {
		"id": control_id,
		"label": label,
		"kind": "select",
		"unit": "",
		"min": 0.0,
		"max": 0.0,
		"step": 0.0,
		"default": default_value,
		"options": packed,
	}


static func _slot(slot_id: String, label: String, material: StringName) -> Dictionary:
	return {"id": slot_id, "label": label, "material": material}


static func _rail_controls() -> Array[Dictionary]:
	return [
		_slider("rail_height", "Rail height", "m", 0.9, 1.2, 0.05, 1.05),
		_select("rail_infill", "Rail infill", ["balusters", "glass", "cable", "panel"], "balusters"),
		_stepper("post_spacing", "Post spacing", "m", 0.9, 2.4, 0.1, 1.5),
	]
