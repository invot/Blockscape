class_name TerrainConfig
extends Resource
## Terrain sizing, limits and pricing. One source of truth: the brush preview and the
## command charge read the same constants (skills/02-terrain.md §1, §4).
##
## data layer: no imports, no tree access. Heights are metres, money is int cents.

const DISTRICT_SIZE := 400.0
const MIN_HEIGHT := -8.0
const MAX_HEIGHT := 80.0
const WATER_LEVEL := 0.0

## Shipping sizes are 257/513/1025 heightmap pixels with 128/256/512 mesh quads
## (skills/02 §1); tests may use smaller sizes. The mesh grid must divide evenly by
## the chunk count or the last chunk would be short — validated() enforces both.

## Earthworks pricing (skills/02 §4): $12 per moved m³, $45 per demolished m².
const GRADING_RATE_CENTS_PER_M3 := 1200
const DEMOLITION_CENTS_PER_M2 := 4500

## Per-frame dirty-chunk rebuild budget (skills/02 §2, §7).
const FLUSH_CHUNKS_PER_FRAME := 4
## Raise/lower rate at strength 1.0, metres per second.
const BRUSH_MAX_RATE := 6.0
const BRUSH_FALLOFF_ENTRIES := 64
const MIN_BRUSH_RADIUS := 2.0
const MAX_BRUSH_RADIUS := 40.0
const DEFAULT_WATER_DEPTH := 1.5

@export var district_size := DISTRICT_SIZE
@export var resolution: int = 513
@export var mesh_grid: int = 256
@export var chunk_count: int = 8
@export var min_height: float = MIN_HEIGHT
@export var max_height: float = MAX_HEIGHT
@export var water_level: float = WATER_LEVEL


## A copy that satisfies every invariant this class exposes. Callers never have to
## guard against a hand-edited resource with a mesh grid of 250 over 8 chunks.
func validated() -> TerrainConfig:
	var out := duplicate() as TerrainConfig
	out.resolution = maxi(8, out.resolution)
	out.chunk_count = clampi(out.chunk_count, 1, 32)
	out.mesh_grid = maxi(out.chunk_count, out.mesh_grid)
	out.mesh_grid -= out.mesh_grid % out.chunk_count
	if out.max_height <= out.min_height:
		out.max_height = out.min_height + 1.0
	out.water_level = clampf(out.water_level, out.min_height, out.max_height)
	return out


## Metres between heightmap pixels: 400 m over 512 cells at the default 513² map.
func get_pixel_spacing() -> float:
	return district_size / float(maxi(1, resolution - 1))


## Metres per mesh quad: 400 m over 256 quads at the default settings.
func get_quad_spacing() -> float:
	return district_size / float(maxi(1, mesh_grid))


func get_chunk_quads() -> int:
	return maxi(1, mesh_grid / maxi(1, chunk_count))


## 50 m at the default 8 × 8 chunks.
func get_chunk_size() -> float:
	return float(get_chunk_quads()) * get_quad_spacing()
