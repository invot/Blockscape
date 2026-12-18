class_name WaterPlane
extends MeshInstance3D
## One 400 × 400 quad at the water level (skills/02-terrain.md §5).
##
## Vertex ripples live in the shader, so the 4k-vertex mesh is uploaded once and
## never touched on the CPU. The shader sinks it 15 cm below the nominal level:
## terrain that sits exactly at 0 m must not z-fight with the water surface.
##
## Water is decoration — no collision body, no shape. Selection raycasts go through
## TerrainService and hit the submerged bed.
##
## Renders on layer 4 (bit 1 << 3) so the minimap camera and the glass blur can skip
## it while the main camera still sees it.

const WATER_SHADER := preload("res://systems/terrain/shaders/water.gdshader")
const SIZE := TerrainConfig.DISTRICT_SIZE
const SUBDIVISIONS := 64
const RENDER_LAYER := 4

@export var water_level: float = TerrainConfig.WATER_LEVEL


func _ready() -> void:
	GridManager.district_changed.connect(_build)
	_build()
	position.y = water_level
	layers = 1 << (RENDER_LAYER - 1)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build() -> void:
	var plane := PlaneMesh.new()
	var extension := 800.0 if GridManager.border == "water" else 0.0
	plane.size = GridManager.get_bounds().size + Vector2(0, extension)
	position.z = extension * 0.5
	plane.subdivide_width = SUBDIVISIONS
	plane.subdivide_depth = SUBDIVISIONS
	var material := ShaderMaterial.new()
	material.shader = WATER_SHADER
	material_override = material
	mesh = plane
