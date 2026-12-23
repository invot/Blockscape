class_name PathSurfaces
extends RefCounted
## The seven path surfaces, once for every lane (CR-099): what a surface is called, how far
## it stands above or below the ground, how its edge falls away, who draws it, which one
## wins at a crossing and what a square metre costs.
##
## All of it is constant data. A path stores only the surface id and the edge id; a saved
## district without them, or with an id this build does not know, is a plain old path.
##
## Heights are walking heights in metres from the grade: the drawn ground without any path. Lifts that only stop
## surfaces from flickering are the renderer's own business and are never added here.

const LEGACY := &"" ## a path from before Wave 5: looks and stands as it always did

const DIRT := &"dirt"
const GRAVEL := &"gravel"
const STEPPING_STONES := &"stepping"
const FLAGSTONE := &"flagstone"
const BRICK := &"brick"
const CONCRETE := &"concrete"
const BOARDWALK := &"boardwalk"

## Menu order: from the loosest to the most built.
const IDS: Array[StringName] = [
	DIRT, GRAVEL, STEPPING_STONES, FLAGSTONE, BRICK, CONCRETE, BOARDWALK,
]

const EDGE_SOFT := &"soft"     ## grass grows into it
const EDGE_CLEAN := &"clean"   ## cut straight
const EDGE_BORDER := &"border" ## a row of its own stones or boards along the side

const DRAWN_BY_TERRAIN := &"terrain" ## lane T: part of the ground itself
const DRAWN_BY_ROADS := &"roads"     ## lane R: a mesh of its own on the ground

## An old path is a raised slab, higher than anything here: nothing new is laid over it.
const LEGACY_RANK := 100

const WIDTH_MIN_M := 0.6
const WIDTH_MAX_M := 6.0

## offset_m: walking height at the centre. feather_m: how far beyond the path's own half
## width the surface runs out. rank: the higher one covers the lower at a crossing.
## level: flat from side to side, whatever the ground does. edges: the first is the default.
const ROWS := {
	DIRT: {
		"label": "Dirt", "offset_m": -0.045, "feather_m": 0.35, "rank": 10, "level": false,
		"drawn_by": DRAWN_BY_TERRAIN, "cents_per_m2": 40, "width_m": 1.2,
		"edges": [EDGE_SOFT, EDGE_CLEAN],
	},
	GRAVEL: {
		"label": "Gravel", "offset_m": 0.012, "feather_m": 0.45, "rank": 20, "level": false,
		"drawn_by": DRAWN_BY_TERRAIN, "cents_per_m2": 90, "width_m": 1.4,
		"edges": [EDGE_SOFT],
	},
	STEPPING_STONES: {
		"label": "Stepping stones", "offset_m": 0.03, "feather_m": 0.0, "rank": 30, "level": false,
		"drawn_by": DRAWN_BY_ROADS, "cents_per_m2": 160, "width_m": 0.8,
		"edges": [EDGE_SOFT],
	},
	FLAGSTONE: {
		"label": "Flagstone", "offset_m": 0.035, "feather_m": 0.0, "rank": 40, "level": false,
		"drawn_by": DRAWN_BY_ROADS, "cents_per_m2": 420, "width_m": 1.6,
		"edges": [EDGE_SOFT, EDGE_CLEAN],
	},
	BRICK: {
		"label": "Brick", "offset_m": 0.04, "feather_m": 0.0, "rank": 50, "level": false,
		"drawn_by": DRAWN_BY_ROADS, "cents_per_m2": 460, "width_m": 1.6,
		"edges": [EDGE_BORDER, EDGE_CLEAN],
	},
	CONCRETE: {
		"label": "Concrete", "offset_m": 0.06, "feather_m": 0.0, "rank": 60, "level": false,
		"drawn_by": DRAWN_BY_ROADS, "cents_per_m2": 380, "width_m": 1.8,
		"edges": [EDGE_CLEAN, EDGE_BORDER],
	},
	BOARDWALK: {
		"label": "Boardwalk", "offset_m": 0.22, "feather_m": 0.0, "rank": 70, "level": true,
		"drawn_by": DRAWN_BY_ROADS, "cents_per_m2": 520, "width_m": 1.8,
		"edges": [EDGE_CLEAN, EDGE_BORDER],
	},
}


static func has(surface: StringName) -> bool:
	return ROWS.has(surface)


## The row of a surface, read-only; {} for a legacy or unknown one.
static func row(surface: StringName) -> Dictionary:
	return ROWS.get(surface, {})


static func label(surface: StringName) -> String:
	return str(row(surface).get("label", "Path"))


static func rank(surface: StringName) -> int:
	return int(row(surface).get("rank", LEGACY_RANK))


static func is_drawn_by_terrain(surface: StringName) -> bool:
	return row(surface).get("drawn_by", &"") == DRAWN_BY_TERRAIN


## A stored edge id, or the surface's default when it has no such edge.
static func edge_or_default(surface: StringName, edge: StringName) -> StringName:
	var edges: Array = row(surface).get("edges", [])
	if edges.is_empty() or edges.has(edge):
		return edge
	return edges[0]


## Integer cents for `area_m2` of surface, rounded once. 0 for a legacy path, which keeps
## the price of its road profile.
static func cost_cents(surface: StringName, area_m2: float) -> int:
	return roundi(maxf(area_m2, 0.0) * float(row(surface).get("cents_per_m2", 0)))


## How much of the centre height is left `lateral_m` from the centreline: 1 in the middle,
## 0 where the surface has run out. Loose surfaces fall away smoothly, built ones end at
## their side. Multiply it with the offset of the path at that point.
static func cross_weight(surface: StringName, lateral_m: float, half_width_m: float) -> float:
	var side := absf(lateral_m)
	var reach := half_width_m + float(row(surface).get("feather_m", 0.0))
	if half_width_m <= 0.0 or side >= reach:
		return 1.0 if side <= half_width_m and half_width_m > 0.0 else 0.0
	if not is_drawn_by_terrain(surface):
		return 1.0
	# The worn or raked middle keeps its height for half of the half width.
	return 1.0 - smoothstep(half_width_m * 0.5, reach, side)


## Does path `a` cover path `b` where they cross? The higher rank wins; between equals the
## older path, by its number, so the answer never depends on the order of a list.
static func covers(
	surface_a: StringName, path_a: StringName, surface_b: StringName, path_b: StringName
) -> bool:
	var by_rank := rank(surface_a) - rank(surface_b)
	if by_rank != 0:
		return by_rank > 0
	var a := String(path_a)
	var b := String(path_b)
	# Base36 counters without leading zeros: the shorter one is the smaller number.
	if a.length() != b.length():
		return a.length() < b.length()
	return a < b
