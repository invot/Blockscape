class_name FacadeCatalog
extends RefCounted
## BC3.2 — the Openings and Finishes catalog: stable ids, player labels, fit
## limits, named material slots and representative PBR parameters.
##
## Pure data plus lookups. No scene tree, no draft, no money state: a unit price
## is an integer-cent value the assembly may use, and nothing here spends it.
##
## Ids are published once and never renamed: an opening row, a paint record and a
## saved authoring blob all reference them by name, so a rename is a save-format
## break (skills/01 §5b).
##
## Three opening families (DESIGN.md): residential, commercial/storefront and
## service/loading. Finishes cover stucco, siding, masonry, timber,
## concrete/metal and curtain wall. Every row publishes `controls` with a unit,
## a range and a default, so the HUD can render it without knowing a tool class.

const TAB_OPENINGS := &"openings"
const TAB_FINISHES := &"finishes"

const FAMILY_RESIDENTIAL := &"residential"
const FAMILY_COMMERCIAL := &"commercial"
const FAMILY_SERVICE := &"service"
const FAMILIES: Array[StringName] = [FAMILY_RESIDENTIAL, FAMILY_COMMERCIAL, FAMILY_SERVICE]

const SHAPE_RECT := &"rect"
const SHAPE_BAND := &"band"
const SHAPE_BAY := &"bay"
const SHAPE_MULLION_RUN := &"mullion_run"
const SHAPE_ROLLUP := &"rollup"

## Named material slots. A colorway remaps these names; it never invents geometry.
const SLOT_WALL_FIELD := &"wall_field"
const SLOT_WALL_BASE := &"wall_base"
const SLOT_TRIM := &"trim"
const SLOT_CORNICE := &"cornice"
const SLOT_FRAME := &"frame"
const SLOT_GLASS := &"glass"
const SLOT_PANEL := &"panel"
const PALETTE_SLOTS: Array[StringName] = [
	SLOT_WALL_FIELD,
	SLOT_WALL_BASE,
	SLOT_TRIM,
	SLOT_CORNICE,
	SLOT_FRAME,
	SLOT_GLASS,
	SLOT_PANEL,
]

## Slots a paint record may address on a wall face. Glass and frame belong to the
## opening, not to the wall finish.
const PAINT_SLOTS: Array[StringName] = [SLOT_WALL_FIELD, SLOT_WALL_BASE, SLOT_TRIM, SLOT_CORNICE]

## Slots that cover a band of the face, not the whole face: the band height in
## metres, used to bill a paint on that slot. The wall field is the net face and
## has no entry here.
const BAND_HEIGHTS := {
	SLOT_WALL_BASE: 0.60,
	SLOT_TRIM: 0.12,
	SLOT_CORNICE: 0.18,
}

const DEFAULT_TRIM := &"trim_flat_90"
const DEFAULT_FRAME := &"frame_timber"
const DEFAULT_GLASS := &"glass_clear"

## Geometry limits shared by every kind. A kind narrows them, never widens them.
const MIN_WIDTH := 0.4
const MAX_WIDTH := 12.0
const MIN_HEIGHT := 0.3
const MAX_HEIGHT := 6.0
const MAX_SILL := 3.2
const MIN_DEPTH := 0.02
const MAX_DEPTH := 0.4

## Cost bases come from the one price table; a kind only scales them.
const COST_BASIS_DOOR := &"door"
const COST_BASIS_WINDOW := &"window"

## One row per opening kind. Keys absent from a row take the value in
## `_kind_defaults()`, so the table stays readable and one change is one place.
const KIND_ROWS: Array[Dictionary] = [
	{
		"id": &"door",
		"family": FAMILY_RESIDENTIAL,
		"label": "Entry door",
		"icon": &"ti-door-enter",
		"hint": "A single hinged residential door with a frame and a shallow leaf",
		"width": 0.9,
		"height": 2.05,
		"sill": 0.0,
		"depth": 0.07,
		"min_width": 0.7,
		"max_width": 1.3,
		"min_height": 1.8,
		"max_height": 2.6,
		"max_sill": 0.0,
		"cost_basis": COST_BASIS_DOOR,
		"has_panel": true,
	},
	{
		"id": &"double_door",
		"family": FAMILY_RESIDENTIAL,
		"label": "Double door",
		"icon": &"ti-door",
		"hint": "Two leaves in one frame; the width splits into two equal panels",
		"width": 1.8,
		"height": 2.1,
		"sill": 0.0,
		"depth": 0.08,
		"min_width": 1.2,
		"max_width": 3.0,
		"min_height": 1.8,
		"max_height": 2.8,
		"max_sill": 0.0,
		"divisions": 2,
		"cost_basis": COST_BASIS_DOOR,
		"cost_mult": 2.0,
		"has_panel": true,
	},
	{
		"id": &"patio_door",
		"family": FAMILY_RESIDENTIAL,
		"label": "Patio door",
		"icon": &"ti-layout-sidebar-right",
		"hint": "A wide glazed sliding leaf; glass runs to the floor",
		"width": 2.4,
		"height": 2.1,
		"sill": 0.0,
		"depth": 0.06,
		"min_width": 1.2,
		"max_width": 4.0,
		"min_height": 1.8,
		"max_height": 2.8,
		"max_sill": 0.0,
		"divisions": 2,
		"frame": &"frame_aluminium",
		"cost_basis": COST_BASIS_DOOR,
		"cost_mult": 2.6,
	},
	{
		"id": &"window",
		"family": FAMILY_RESIDENTIAL,
		"label": "Window",
		"icon": &"ti-square",
		"hint": "A punched window with trim and a glass plane set back from the face",
		"width": 1.2,
		"height": 1.2,
		"sill": 1.0,
		"depth": 0.09,
		"max_height": 3.0,
	},
	{
		"id": &"bay_window",
		"family": FAMILY_RESIDENTIAL,
		"label": "Bay window",
		"icon": &"ti-layout-align-middle",
		"hint": "A three-facet bay that projects from the wall face",
		"width": 2.4,
		"height": 1.5,
		"sill": 0.8,
		"depth": 0.12,
		"min_width": 1.5,
		"shape": SHAPE_BAY,
		"bay_projection": 0.45,
		"cost_basis": COST_BASIS_WINDOW,
		"cost_mult": 5.9,
	},
	{
		"id": &"transom",
		"family": FAMILY_RESIDENTIAL,
		"label": "Transom",
		"icon": &"ti-layout-navbar",
		"hint": "A shallow glazed band above a door; usually locked",
		"width": 1.2,
		"height": 0.45,
		"sill": 2.15,
		"depth": 0.07,
		"min_height": 0.3,
		"max_height": 1.2,
		"min_sill": 1.6,
		"max_sill": 3.0,
		"shape": SHAPE_BAND,
		"frame": &"frame_aluminium",
	},
	{
		"id": &"clerestory",
		"family": FAMILY_RESIDENTIAL,
		"label": "Clerestory",
		"icon": &"ti-layout-bottombar",
		"hint": "A high horizontal light band; no trim return at the head",
		"width": 2.4,
		"height": 0.6,
		"sill": 2.6,
		"depth": 0.07,
		"min_height": 0.3,
		"max_height": 1.4,
		"min_sill": 2.0,
		"max_sill": 3.2,
		"shape": SHAPE_BAND,
		"frame": &"frame_aluminium",
		"cost_basis": COST_BASIS_WINDOW,
		"cost_mult": 1.2,
	},
	{
		"id": &"storefront",
		"family": FAMILY_COMMERCIAL,
		"label": "Storefront",
		"icon": &"ti-building-store",
		"hint": "A full-height glazed run with mullions and a shallow glass plane",
		"width": 3.6,
		"height": 2.6,
		"sill": 0.45,
		"depth": 0.1,
		"min_width": 0.9,
		"max_width": 12.0,
		"min_height": 0.6,
		"max_height": 6.0,
		"max_sill": 1.6,
		"divisions": 0,
		"shape": SHAPE_MULLION_RUN,
		"frame": &"frame_aluminium",
		"trim": &"trim_storefront",
		"cost_basis": COST_BASIS_WINDOW,
		"cost_mult": 7.5,
	},
	{
		"id": &"shop_window",
		"family": FAMILY_COMMERCIAL,
		"label": "Shop window",
		"icon": &"ti-window",
		"hint": "A display window with a deep trim reveal and a sill at counter height",
		"width": 2.4,
		"height": 1.8,
		"sill": 0.6,
		"depth": 0.12,
		"min_width": 1.0,
		"max_width": 6.0,
		"max_height": 3.0,
		"max_sill": 1.2,
		"frame": &"frame_aluminium",
		"trim": &"trim_step_120",
		"cost_basis": COST_BASIS_WINDOW,
		"cost_mult": 2.4,
	},
	{
		"id": &"commercial_entry",
		"family": FAMILY_COMMERCIAL,
		"label": "Shop entry",
		"icon": &"ti-door",
		"hint": "A tall glazed shop door with a transom and a wide frame",
		"width": 1.8,
		"height": 2.4,
		"sill": 0.0,
		"depth": 0.08,
		"min_width": 1.2,
		"max_width": 3.6,
		"min_height": 2.0,
		"max_height": 3.2,
		"max_sill": 0.0,
		"frame": &"frame_aluminium",
		"trim": &"trim_storefront",
		"cost_basis": COST_BASIS_DOOR,
		"cost_mult": 2.1,
		"has_panel": true,
	},
	{
		"id": &"loading_door",
		"family": FAMILY_SERVICE,
		"label": "Loading door",
		"icon": &"ti-truck-delivery",
		"hint": "A tall roll-up door with guide rails; the sill sits on the floor",
		"width": 3.0,
		"height": 3.2,
		"sill": 0.0,
		"depth": 0.1,
		"min_width": 2.0,
		"max_width": 6.0,
		"min_height": 2.4,
		"max_height": 5.0,
		"max_sill": 0.0,
		"shape": SHAPE_ROLLUP,
		"trim": &"trim_none",
		"frame": &"frame_steel",
		"has_panel": true,
		"cost_basis": COST_BASIS_DOOR,
		"cost_mult": 5.4,
	},
	{
		"id": &"service_window",
		"family": FAMILY_SERVICE,
		"label": "Service window",
		"icon": &"ti-server-2",
		"hint": "A small counter window for deliveries and tickets",
		"width": 1.2,
		"height": 0.9,
		"sill": 1.2,
		"depth": 0.08,
		"min_width": 0.6,
		"max_width": 2.4,
		"min_height": 0.5,
		"max_height": 1.6,
		"min_sill": 0.8,
		"max_sill": 1.6,
		"shape": SHAPE_BAND,
		"frame": &"frame_aluminium",
	},
	{
		"id": &"personnel_door",
		"family": FAMILY_SERVICE,
		"label": "Service door",
		"icon": &"ti-door-exit",
		"hint": "A plain steel service door with a narrow frame",
		"width": 1.0,
		"height": 2.1,
		"sill": 0.0,
		"depth": 0.07,
		"min_width": 0.8,
		"max_width": 1.4,
		"min_height": 1.9,
		"max_height": 2.4,
		"max_sill": 0.0,
		"frame": &"frame_steel",
		"trim": &"trim_none",
		"cost_basis": COST_BASIS_DOOR,
		"has_panel": true,
	},
]

## Glass choices with representative PBR parameters.
const GLASS_SLOTS := {
	&"glass_clear": {
		"label": "Clear glass", "albedo_hex": "#b7d3e2", "metallic": 0.0,
		"roughness": 0.06, "uv_per_m": 1.0, "opacity": 0.32, "plane_depth": 0.012,
	},
	&"glass_tinted": {
		"label": "Tinted glass", "albedo_hex": "#6f8f9f", "metallic": 0.0,
		"roughness": 0.08, "uv_per_m": 1.0, "opacity": 0.55, "plane_depth": 0.012,
	},
	&"glass_frosted": {
		"label": "Frosted glass", "albedo_hex": "#dce8ee", "metallic": 0.0,
		"roughness": 0.55, "uv_per_m": 1.0, "opacity": 0.7, "plane_depth": 0.012,
	},
	&"glass_wire": {
		"label": "Wired glass", "albedo_hex": "#aebcc4", "metallic": 0.1,
		"roughness": 0.3, "uv_per_m": 2.0, "opacity": 0.6, "plane_depth": 0.014,
	},
}

## Frame profiles. Width is the visible frame border, depth the reveal it needs.
const FRAME_SLOTS := {
	&"frame_timber": {
		"label": "Timber frame", "albedo_hex": "#8d6a45", "metallic": 0.0,
		"roughness": 0.55, "uv_per_m": 1.0, "width": 0.09, "frame_depth": 0.07,
	},
	&"frame_aluminium": {
		"label": "Aluminium frame", "albedo_hex": "#8f989f", "metallic": 0.85,
		"roughness": 0.35, "uv_per_m": 1.0, "width": 0.07, "frame_depth": 0.08,
	},
	&"frame_steel": {
		"label": "Steel frame", "albedo_hex": "#5b636b", "metallic": 0.9,
		"roughness": 0.45, "uv_per_m": 1.0, "width": 0.1, "frame_depth": 0.1,
	},
	&"frame_paint": {
		"label": "Painted frame", "albedo_hex": "#f0ede4", "metallic": 0.0,
		"roughness": 0.45, "uv_per_m": 1.0, "width": 0.08, "frame_depth": 0.07,
	},
}

## Trim profiles. `projection` is how far the trim stands off the wall face.
const TRIM_PROFILES := {
	&"trim_none": {
		"label": "No trim", "albedo_hex": "#f2efe7", "metallic": 0.0,
		"roughness": 0.5, "uv_per_m": 1.0, "width": 0.0, "projection": 0.0,
	},
	&"trim_flat_60": {
		"label": "Flat 60 mm", "albedo_hex": "#f2efe7", "metallic": 0.0,
		"roughness": 0.5, "uv_per_m": 1.0, "width": 0.06, "projection": 0.018,
	},
	&"trim_flat_90": {
		"label": "Flat 90 mm", "albedo_hex": "#efece3", "metallic": 0.0,
		"roughness": 0.5, "uv_per_m": 1.0, "width": 0.09, "projection": 0.022,
	},
	&"trim_step_120": {
		"label": "Step 120 mm", "albedo_hex": "#e9e5da", "metallic": 0.0,
		"roughness": 0.55, "uv_per_m": 1.0, "width": 0.12, "projection": 0.03,
	},
	&"trim_storefront": {
		"label": "Storefront 80 mm", "albedo_hex": "#9aa2a9", "metallic": 0.75,
		"roughness": 0.4, "uv_per_m": 1.0, "width": 0.08, "projection": 0.028,
	},
}

## Finish rows. `field` is the wall field slot; `base`, `trim` and `cornice`
## override it per slot. `paint_slot` is the slot a PaintPalette colour recolours:
## the wall field unless the row says otherwise (glass is never painted, so a
## curtain wall takes paint on its mullion frame). `base_material` is the BuildingCosts facade id, so one
## price table still prices every finish.
const FINISH_ROWS: Array[Dictionary] = [
	{
		"id": &"stucco_fine", "label": "Fine stucco", "family": &"stucco",
		"base_material": &"render", "pattern": &"troweled", "scale_m": 2.0,
		"unit_cents_per_m2": 900,
		"field": {"albedo_hex": "#e8e2d6", "metallic": 0.0, "roughness": 0.82, "uv_per_m": 1.5},
		"base": {"albedo_hex": "#cfc8ba", "roughness": 0.86},
		"trim": {"albedo_hex": "#f4f1e8"},
	},
	{
		"id": &"stucco_coarse", "label": "Coarse stucco", "family": &"stucco",
		"base_material": &"render", "pattern": &"dashed", "scale_m": 1.2,
		"unit_cents_per_m2": 1100,
		"field": {"albedo_hex": "#d9d2c4", "metallic": 0.0, "roughness": 0.92, "uv_per_m": 2.5},
		"base": {"albedo_hex": "#bdb5a6", "roughness": 0.94},
		"trim": {"albedo_hex": "#eee9dd"},
	},
	{
		"id": &"siding_lap", "label": "Lap siding", "family": &"siding",
		"base_material": &"timber", "pattern": &"lap", "scale_m": 0.22,
		"unit_cents_per_m2": 1250,
		"field": {"albedo_hex": "#cfd8dd", "metallic": 0.0, "roughness": 0.7, "uv_per_m": 1.0},
		"base": {"albedo_hex": "#b6c2c9"},
		"trim": {"albedo_hex": "#f0f3f5"},
	},
	{
		"id": &"siding_board_batten", "label": "Board and batten", "family": &"siding",
		"base_material": &"timber", "pattern": &"batten", "scale_m": 0.4,
		"unit_cents_per_m2": 1450,
		"field": {"albedo_hex": "#b9c2c7", "metallic": 0.0, "roughness": 0.72, "uv_per_m": 1.0},
		"base": {"albedo_hex": "#9ea9af"},
		"trim": {"albedo_hex": "#eef2f4"},
	},
	{
		"id": &"masonry_brick", "label": "Brick", "family": &"masonry",
		"base_material": &"brick", "pattern": &"running_bond", "scale_m": 0.225,
		"unit_cents_per_m2": 2400,
		"field": {"albedo_hex": "#b2705a", "metallic": 0.0, "roughness": 0.88, "uv_per_m": 2.0},
		"base": {"albedo_hex": "#8f5948"},
		"trim": {"albedo_hex": "#e6dccd"},
	},
	{
		"id": &"masonry_block", "label": "Concrete block", "family": &"masonry",
		"base_material": &"concrete", "pattern": &"stack_bond", "scale_m": 0.4,
		"unit_cents_per_m2": 1900,
		"field": {"albedo_hex": "#c9c6bd", "metallic": 0.0, "roughness": 0.9, "uv_per_m": 1.5},
		"base": {"albedo_hex": "#aaa79e"},
		"trim": {"albedo_hex": "#e7e4db"},
	},
	{
		"id": &"timber_board", "label": "Timber boards", "family": &"timber",
		"base_material": &"timber", "pattern": &"planks", "scale_m": 0.18,
		"unit_cents_per_m2": 1650,
		"field": {"albedo_hex": "#a9784f", "metallic": 0.0, "roughness": 0.62, "uv_per_m": 1.2},
		"base": {"albedo_hex": "#8a603c"},
		"trim": {"albedo_hex": "#d8c3a6"},
	},
	{
		"id": &"concrete_panel", "label": "Concrete panel", "family": &"concrete_metal",
		"base_material": &"concrete", "pattern": &"panel_joint", "scale_m": 1.2,
		"unit_cents_per_m2": 2100,
		"field": {"albedo_hex": "#b9bec4", "metallic": 0.05, "roughness": 0.78, "uv_per_m": 1.0},
		"base": {"albedo_hex": "#9aa0a6"},
		"trim": {"albedo_hex": "#dfe3e7"},
	},
	{
		"id": &"metal_corrugated", "label": "Corrugated metal", "family": &"concrete_metal",
		"base_material": &"concrete", "pattern": &"corrugation", "scale_m": 0.2,
		"unit_cents_per_m2": 2600,
		"field": {"albedo_hex": "#9aa3ab", "metallic": 0.7, "roughness": 0.42, "uv_per_m": 1.0},
		"base": {"albedo_hex": "#7d868e"},
		"trim": {"albedo_hex": "#c9d0d6"},
	},
	{
		"id": &"curtain_glass", "label": "Curtain wall", "family": &"curtain_wall",
		"base_material": &"concrete", "pattern": &"unitised_grid", "scale_m": 1.5,
		"paint_slot": SLOT_TRIM,
		"unit_cents_per_m2": 7400,
		"field": {"albedo_hex": "#9fc3d8", "metallic": 0.1, "roughness": 0.08, "uv_per_m": 1.0},
		"base": {"albedo_hex": "#7ea6bd"},
		"trim": {"albedo_hex": "#8f989f", "metallic": 0.8, "roughness": 0.35},
		"cornice": {"albedo_hex": "#8f989f", "metallic": 0.8, "roughness": 0.35},
	},
	{
		"id": &"curtain_glass_tinted", "label": "Tinted curtain wall", "family": &"curtain_wall",
		"base_material": &"concrete", "pattern": &"unitised_grid", "scale_m": 1.5,
		"paint_slot": SLOT_TRIM,
		"unit_cents_per_m2": 8100,
		"field": {"albedo_hex": "#6f8f9f", "metallic": 0.15, "roughness": 0.1, "uv_per_m": 1.0},
		"base": {"albedo_hex": "#58798a"},
		"trim": {"albedo_hex": "#5b636b", "metallic": 0.85, "roughness": 0.4},
		"cornice": {"albedo_hex": "#5b636b", "metallic": 0.85, "roughness": 0.4},
	},
]

## One default finish per BuildingCosts facade id, so an unpainted wall resolves
## to the same look the price table charges for.
const BASE_DEFAULTS := {
	&"render": &"stucco_fine",
	&"timber": &"timber_board",
	&"brick": &"masonry_brick",
	&"concrete": &"concrete_panel",
	&"glass": &"curtain_glass",
}


# --- opening kinds -----------------------------------------------------------


static func has_kind(kind_id: StringName) -> bool:
	for row in KIND_ROWS:
		if StringName(str(row.get("id", ""))) == kind_id:
			return true
	return false


static func is_family(family_id: StringName) -> bool:
	return FAMILIES.has(family_id)


## A complete kind row, or an empty Dictionary for an unknown id. The returned
## row is a deep copy: a caller may edit it and the catalog is unchanged.
static func kind(kind_id: StringName) -> Dictionary:
	for raw in KIND_ROWS:
		if StringName(str(raw.get("id", ""))) != kind_id:
			continue
		var row := _kind_defaults()
		for key in raw.keys():
			row[key] = raw[key]
		return _complete_kind(row)
	return {}


## The painted band height for a slot, in metres. 0 means the slot is the whole
## face, so the net face area prices it.
static func slot_band(slot: StringName) -> float:
	return float(BAND_HEIGHTS.get(slot, 0.0))


static func kinds() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in KIND_ROWS:
		var row := kind(StringName(str(raw.get("id", ""))))
		if not row.is_empty():
			out.append(row)
	return out


static func kinds_for(family_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in kinds():
		if (row["families"] as Array).has(family_id):
			out.append(row)
	return out


static func family_of(kind_id: StringName) -> StringName:
	var row := kind(kind_id)
	if row.is_empty():
		return &""
	return StringName(str(row["family"]))


## The integer-cent unit price of one opening of this kind. Integer cents always;
## the assembly adds these, and the display divides by 100 elsewhere.
static func unit_cents(kind_id: StringName) -> int:
	var row := kind(kind_id)
	if row.is_empty():
		return 0
	return int(row["unit_cents"])


static func default_size(kind_id: StringName) -> Dictionary:
	var row := kind(kind_id)
	if row.is_empty():
		return {}
	return {
		"width": float(row["width"]),
		"height": float(row["height"]),
		"sill": float(row["sill"]),
		"depth": float(row["depth"]),
	}


## Controls for the context panel: id, label, unit, range, step and default.
static func controls(kind_id: StringName) -> Array[Dictionary]:
	var row := kind(kind_id)
	if row.is_empty():
		return []
	return [
		{
			"id": &"width", "label": "Width", "unit": "m", "step": 0.05,
			"min": float(row["min_width"]), "max": float(row["max_width"]),
			"value": float(row["width"]),
		},
		{
			"id": &"height", "label": "Height", "unit": "m", "step": 0.05,
			"min": float(row["min_height"]), "max": float(row["max_height"]),
			"value": float(row["height"]),
		},
		{
			"id": &"sill", "label": "Sill", "unit": "m", "step": 0.05,
			"min": float(row["min_sill"]), "max": float(row["max_sill"]),
			"value": float(row["sill"]),
		},
		{
			"id": &"depth", "label": "Glass depth", "unit": "m", "step": 0.005,
			"min": MIN_DEPTH, "max": MAX_DEPTH, "value": float(row["depth"]),
		},
		{
			"id": &"trim", "label": "Trim", "unit": "", "step": 0.0,
			"min": 0.0, "max": 0.0, "value": String(row["trim"]),
			"options": _keys(TRIM_PROFILES),
		},
		{
			"id": &"frame", "label": "Frame", "unit": "", "step": 0.0,
			"min": 0.0, "max": 0.0, "value": String(row["frame"]),
			"options": _keys(FRAME_SLOTS),
		},
		{
			"id": &"glass", "label": "Glass", "unit": "", "step": 0.0,
			"min": 0.0, "max": 0.0, "value": String(row["glass"]),
			"options": _keys(GLASS_SLOTS),
		},
	]


## Named slot parameters for one kind: the concrete PBR numbers the assembly
## needs, already merged with the kind's chosen frame, trim and glass.
static func slot_params(kind_id: StringName) -> Dictionary:
	var row := kind(kind_id)
	if row.is_empty():
		return {}
	var frame_id := StringName(str(row["frame"]))
	var trim_id := StringName(str(row["trim"]))
	var glass_id := StringName(str(row["glass"]))
	var out := {}
	out[SLOT_GLASS] = _slot_row(GLASS_SLOTS, glass_id, "glass")
	out[SLOT_FRAME] = _slot_row(FRAME_SLOTS, frame_id, "frame")
	out[SLOT_TRIM] = _slot_row(TRIM_PROFILES, trim_id, "trim")
	if bool(row["has_panel"]):
		out[SLOT_PANEL] = {
			"label": "Door leaf", "albedo_hex": "#8d6a45", "metallic": 0.0,
			"roughness": 0.55, "uv_per_m": 1.0,
		}
	return out


# --- finishes ----------------------------------------------------------------


static func has_finish(finish_id: StringName) -> bool:
	for raw in FINISH_ROWS:
		if StringName(str(raw.get("id", ""))) == finish_id:
			return true
	return false


static func finish(finish_id: StringName) -> Dictionary:
	for raw in FINISH_ROWS:
		if StringName(str(raw.get("id", ""))) != finish_id:
			continue
		var field: Dictionary = raw.get("field", {})
		var slots := {
			String(SLOT_WALL_FIELD): _finish_slot(field, {}),
			String(SLOT_WALL_BASE): _finish_slot(field, raw.get("base", {})),
			String(SLOT_TRIM): _finish_slot(field, raw.get("trim", {})),
			String(SLOT_CORNICE): _finish_slot(field, raw.get("cornice", raw.get("trim", {}))),
		}
		return {
			"id": StringName(str(raw["id"])),
			"label": str(raw.get("label", "")),
			"family": StringName(str(raw.get("family", ""))),
			"base_material": StringName(str(raw.get("base_material", &"concrete"))),
			"pattern": StringName(str(raw.get("pattern", &"flat"))),
			"scale_m": float(raw.get("scale_m", 1.0)),
			"paint_slot": StringName(str(raw.get("paint_slot", SLOT_WALL_FIELD))),
			"unit_cents_per_m2": int(raw.get("unit_cents_per_m2", 0)),
			"slots": slots,
		}
	return {}


static func finishes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in FINISH_ROWS:
		var row := finish(StringName(str(raw.get("id", ""))))
		if not row.is_empty():
			out.append(row)
	return out


static func finishes_for(family_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in finishes():
		if StringName(str(row["family"])) == family_id:
			out.append(row)
	return out


static func has_finish_slot(finish_id: StringName, slot: StringName) -> bool:
	var row := finish(finish_id)
	if row.is_empty():
		return false
	return (row["slots"] as Dictionary).has(String(slot))


static func finish_slot(finish_id: StringName, slot: StringName) -> Dictionary:
	var row := finish(finish_id)
	if row.is_empty():
		return {}
	var slots: Dictionary = row["slots"]
	var value: Variant = slots.get(String(slot), slots.get(String(SLOT_WALL_FIELD), {}))
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}


## The default finish for a BuildingCosts facade id. Unknown ids fall back to
## concrete, which is the price table's neutral multiplier.
static func finish_for_base(base_material: StringName) -> StringName:
	var known := StringName(str(BASE_DEFAULTS.get(base_material, &"")))
	return known if has_finish(known) else &"concrete_panel"


static func is_paint_slot(slot: StringName) -> bool:
	return PAINT_SLOTS.has(slot)


static func has_trim(trim_id: StringName) -> bool:
	return TRIM_PROFILES.has(trim_id)


static func trim(trim_id: StringName) -> Dictionary:
	var row: Dictionary = TRIM_PROFILES.get(trim_id, {})
	return (row as Dictionary).duplicate(true)


static func trim_params(trim_id: StringName) -> Dictionary:
	return _slot_row(TRIM_PROFILES, trim_id, SLOT_TRIM)


static func frame_params(frame_id: StringName) -> Dictionary:
	return _slot_row(FRAME_SLOTS, frame_id, SLOT_FRAME)


static func glass_params(glass_id: StringName) -> Dictionary:
	return _slot_row(GLASS_SLOTS, glass_id, SLOT_GLASS)


static func has_frame(frame_id: StringName) -> bool:
	return FRAME_SLOTS.has(frame_id)


static func has_glass(glass_id: StringName) -> bool:
	return GLASS_SLOTS.has(glass_id)


# --- catalog rows for the HUD ------------------------------------------------


## Catalog rows for one tab, in the shape CreatorCatalog.normalize() accepts:
## id, label, icon, available, hint, plus the descriptor the HUD may show.
static func tool_rows(tab_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if tab_id == TAB_OPENINGS:
		for row in kinds():
			out.append({
				"id": StringName(str(row["id"])),
				"label": str(row["label"]),
				"icon": StringName(str(row["icon"])),
				"available": true,
				"hint": str(row["hint"]),
				"tab": tab_id,
				"family": StringName(str(row["family"])),
				"controls": controls(StringName(str(row["id"]))),
				"unit_cents": int(row["unit_cents"]),
			})
	elif tab_id == TAB_FINISHES:
		for row in finishes():
			var slots: Dictionary = row["slots"]
			var field: Dictionary = slots.get(String(SLOT_WALL_FIELD), {})
			var trim_slot: Dictionary = slots.get(String(SLOT_TRIM), field)
			out.append({
				"id": StringName(str(row["id"])),
				"label": str(row["label"]),
				"icon": &"ti-droplet",
				"available": true,
				"hint": "%s · %.2f m pattern · $%.2f/m²" % [
					str(row["family"]).replace("_", " "),
					float(row["scale_m"]),
					float(int(row["unit_cents_per_m2"])) / 100.0,
				],
				"tab": tab_id,
				"family": StringName(str(row["family"])),
				# Swatch data for the catalog thumbnail: the field colour, its pattern
				# and module size, the trim colour (mortar, joints, mullions) and the
				# sheen. The HUD draws the finish from these alone.
				"swatch": str(field.get("albedo_hex", "#cccccc")),
				"pattern": StringName(str(row["pattern"])),
				"pattern_scale_m": float(row["scale_m"]),
				"trim_swatch": str(trim_slot.get("albedo_hex", field.get("albedo_hex", "#cccccc"))),
				"metallic": float(field.get("metallic", 0.0)),
				"roughness": float(field.get("roughness", 0.7)),
				"paint_slot": StringName(str(row["paint_slot"])),
				"base_material": StringName(str(row["base_material"])),
				"slots": PALETTE_SLOTS.duplicate(),
				"unit_cents_per_m2": int(row["unit_cents_per_m2"]),
			})
	return out


## Both tabs at once, ready for the session's `catalog` snapshot key.
static func catalog() -> Dictionary:
	return {
		TAB_OPENINGS: tool_rows(TAB_OPENINGS),
		TAB_FINISHES: tool_rows(TAB_FINISHES),
	}


# --- internals ---------------------------------------------------------------


static func _kind_defaults() -> Dictionary:
	return {
		"id": &"",
		"family": FAMILY_RESIDENTIAL,
		"families": [] as Array,
		"label": "",
		"icon": &"ti-square",
		"hint": "",
		"tab": TAB_OPENINGS,
		"shape": SHAPE_RECT,
		"width": 1.2,
		"height": 1.2,
		"sill": 1.0,
		"depth": 0.09,
		"min_width": MIN_WIDTH,
		"max_width": MAX_WIDTH,
		"min_height": MIN_HEIGHT,
		"max_height": MAX_HEIGHT,
		"min_sill": 0.0,
		"max_sill": MAX_SILL,
		"head_clearance": 0.08,
		"divisions": 0,
		"bay_projection": 0.0,
		"trim": DEFAULT_TRIM,
		"frame": DEFAULT_FRAME,
		"glass": DEFAULT_GLASS,
		"has_panel": false,
		"cost_basis": COST_BASIS_WINDOW,
		"cost_mult": 1.0,
		"unit_cents": 0,
		"slots": [] as Array,
	}


static func _complete_kind(row: Dictionary) -> Dictionary:
	var family := StringName(str(row.get("family", FAMILY_RESIDENTIAL)))
	row["family"] = family
	row["families"] = [family] if (row["families"] as Array).is_empty() else row["families"]
	row["min_sill"] = clampf(float(row.get("min_sill", 0.0)), 0.0, MAX_SILL)
	row["max_sill"] = clampf(float(row.get("max_sill", MAX_SILL)), float(row["min_sill"]), MAX_SILL)
	row["width"] = clampf(float(row["width"]), float(row["min_width"]), float(row["max_width"]))
	row["height"] = clampf(float(row["height"]), float(row["min_height"]), float(row["max_height"]))
	row["sill"] = clampf(float(row["sill"]), float(row["min_sill"]), float(row["max_sill"]))
	row["depth"] = clampf(float(row["depth"]), MIN_DEPTH, MAX_DEPTH)
	if not has_trim(StringName(str(row["trim"]))):
		row["trim"] = DEFAULT_TRIM
	if not has_frame(StringName(str(row["frame"]))):
		row["frame"] = DEFAULT_FRAME
	if not has_glass(StringName(str(row["glass"]))):
		row["glass"] = DEFAULT_GLASS
	var slots: Array = [String(SLOT_GLASS), String(SLOT_FRAME)]
	if StringName(str(row["trim"])) != &"trim_none":
		slots.append(String(SLOT_TRIM))
	if bool(row["has_panel"]):
		slots.append(String(SLOT_PANEL))
	row["slots"] = slots
	var basis := StringName(str(row["cost_basis"]))
	var base := BuildingCosts.OPENING_DOOR if basis == COST_BASIS_DOOR else BuildingCosts.OPENING_WINDOW
	row["unit_cents"] = int(roundf(float(base) * float(row["cost_mult"])))
	return row


static func _finish_slot(field: Dictionary, override: Dictionary) -> Dictionary:
	var out := {
		"albedo_hex": str(field.get("albedo_hex", "#cccccc")),
		"metallic": float(field.get("metallic", 0.0)),
		"roughness": float(field.get("roughness", 0.7)),
		"uv_per_m": float(field.get("uv_per_m", 1.0)),
	}
	for key in override.keys():
		out[key] = override[key]
	return out


static func _slot_row(table: Dictionary, id: StringName, slot: StringName) -> Dictionary:
	var row: Variant = table.get(id, {})
	var out: Dictionary = (row as Dictionary).duplicate(true) if row is Dictionary else {}
	out["id"] = id
	out["slot"] = slot
	return out


static func _keys(table: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for key in table.keys():
		out.append(String(key))
	return out
