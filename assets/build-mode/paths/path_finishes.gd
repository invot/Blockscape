extends RefCounted
## Build mode BM5.3: how the seven path surfaces LOOK: material, scale, sides, edge mask and
## what the planting does beside them. Preload this file; it has no class_name.
## Ids, offsets, cross profile, rank and price are BM5.5's PathSurfaces and only read here.
##
## All lengths are metres. `lateral` is the signed distance from the centreline and
## `half_width` half the walkable width. Scatter beyond it is cosmetic.

const DIR := "res://assets/build-mode/paths/"
const IDS: Array[StringName] = PathSurfaces.IDS
## Edge noise, tiled in district XZ: R = lumps that move the edge, G = fine grain.
const EDGE_MASK := DIR + "textures/edge_mask.png"
const EDGE_MASK_TILE_M := 2.0

## material: the walkable surface (materials/<name>.tres). tile_m: metres per texture tile.
## ragged/inner/out: the drawn edge of a loose surface (out 0 = a hard edge).
## thickness: visible side. cover: for GroundCover.set_paths (extra half width, feather, wear).
const LOOKS := {
	&"dirt": {"material": "dirt", "tile_m": 2.0, "ragged": 0.30, "inner": 0.16, "out": 0.20,
		"thickness": 0.0, "cover": {"extra": 0.0, "feather": 0.35, "wear": 1.0}},
	&"gravel": {"material": "gravel", "tile_m": 1.5, "ragged": 0.36, "inner": 0.20, "out": 0.14,
		"thickness": 0.0, "cover": {"extra": 0.02, "feather": 0.40, "wear": 1.0}},
	&"stepping": {"material": "stone", "tile_m": 1.5, "ragged": 0.0, "inner": 0.0, "out": 0.0,
		"thickness": 0.07, "cover": {"extra": -0.15, "feather": 0.30, "wear": 0.55}},
	&"flagstone": {"material": "stone", "tile_m": 1.5, "ragged": 0.22, "inner": 0.06, "out": 0.10,
		"thickness": 0.05, "cover": {"extra": 0.04, "feather": 0.20, "wear": 1.0}},
	&"brick": {"material": "brick", "tile_m": 1.6, "ragged": 0.0, "inner": 0.0, "out": 0.0,
		"thickness": 0.07, "cover": {"extra": 0.06, "feather": 0.18, "wear": 1.0}},
	&"concrete": {"material": "concrete", "tile_m": 3.0, "ragged": 0.0, "inner": 0.0, "out": 0.0,
		"thickness": 0.09, "cover": {"extra": 0.04, "feather": 0.18, "wear": 1.0}},
	&"boardwalk": {"material": "wood", "tile_m": 2.0, "ragged": 0.0, "inner": 0.0, "out": 0.0,
		"thickness": 0.045, "cover": {"extra": 0.08, "feather": 0.20, "wear": 1.0}},
}

static var _mask: Image
static var _rows: Dictionary = {}


static func has(id: StringName) -> bool:
	return LOOKS.has(id)


## The looks of `id` plus `offset`, `core` and `fringe` of its cross profile, read from
## PathSurfaces. An unknown id (newer save) draws as gravel. Read-only.
static func finish(id: StringName) -> Dictionary:
	var key := id if LOOKS.has(id) else &"gravel"
	if not _rows.has(key):
		var row: Dictionary = LOOKS[key].duplicate()
		var surface := PathSurfaces.row(key)
		row["label"] = surface["label"]
		row["offset"] = surface["offset_m"]
		# PathSurfaces.cross_weight(): full to half the half width, gone at half width + feather.
		row["fringe"] = surface["feather_m"]
		row["core"] = 0.5 if PathSurfaces.is_drawn_by_terrain(key) else 1.0
		row.make_read_only()
		_rows[key] = row
	return _rows[key]


static func material(name: String) -> Material:
	return load(DIR + "materials/%s.tres" % name) as Material


static func texture(name: String) -> Texture2D:
	return load(DIR + "textures/%s.png" % name) as Texture2D


## Widest distance from the centreline that the finish draws anything solid.
static func reach(id: StringName, half_width: float) -> float:
	var row := finish(id)
	return half_width + float(row["out"]) + float(row["ragged"]) * 0.5


## 0..1: how much of the offset the ground takes at this distance from the centreline.
static func grade_weight(id: StringName, lateral: float, half_width: float) -> float:
	return PathSurfaces.cross_weight(id if LOOKS.has(id) else &"gravel", lateral, half_width)


## Edge noise at a district position, the same texels the shader reads.
static func edge_noise(plan: Vector2) -> Vector2:
	if _mask == null:
		_mask = texture("edge_mask").get_image()
		if _mask.is_compressed():
			_mask.decompress()
	var u := fposmod(plan.x / EDGE_MASK_TILE_M, 1.0) * _mask.get_width()
	var v := fposmod(plan.y / EDGE_MASK_TILE_M, 1.0) * _mask.get_height()
	var texel := _mask.get_pixel(int(u) % _mask.get_width(), int(v) % _mask.get_height())
	return Vector2(texel.r, texel.g)


## 0..1: share of this spot covered by the surface (soft, without the fine grain).
static func coverage(id: StringName, lateral: float, half_width: float, plan: Vector2) -> float:
	var row := finish(id)
	var inside := half_width - absf(lateral)
	if float(row["out"]) <= 0.0:
		return 1.0 if inside >= 0.0 else 0.0
	inside += (edge_noise(plan).x - 0.5) * float(row["ragged"])
	return smoothstep(-float(row["out"]), float(row["inner"]), inside)
