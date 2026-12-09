class_name Main
extends Control
## World shell startup: build the boundary, install the optional lane roots, the
## BlurChain and the HUD, then place the camera. No lane edits Main.tscn; a lane shows
## up by adding its scene to the fixed list or one of the path constants below.
##
## Late-bound services do not exist yet; Wave 1 lane roots register their own in
## _ready(). The core autoloads are addressed by name and are never ServiceLocator
## entries.

const HUD_SCENE := "res://ui/HUDRoot.tscn"
const BLUR_CHAIN_SCENE := "res://ui/theme/blur_chain.tscn"

## Fixed contract §10 list. Order is presentation order, not dependency order.
const LANE_ROOTS := [
	"res://systems/terrain/TerrainRoot.tscn",
	"res://systems/roads/RoadRoot.tscn",
	"res://systems/zoning/ParcelRoot.tscn",
	"res://systems/building_editor/BuildingRoot.tscn",
	"res://systems/interaction/InteractionRoot.tscn",
	"res://systems/sim/AgentRoot.tscn",
	# Wave 3 lane roots (integrator addition, see docs/CONTRACT-REQUESTS.md CR-026).
	"res://systems/utilities/UtilityRoot.tscn",
	"res://systems/metrics/MetricsRoot.tscn",
	"res://systems/mobility/MobilityRoot.tscn",
	# Wave 5 lane roots (integrator addition, CR-040).
	"res://systems/scenarios/ScenarioRoot.tscn",
	"res://systems/economy/EconomyRoot.tscn",
]

const WORLD_BOUNDARY_HALF := 200.0
const BOUNDARY_HEIGHT := 6.0
const BOUNDARY_POST_SPACING := 25.0

@onready var world_viewport: SubViewport = %WorldViewport
@onready var world: Node3D = %World
@onready var hud: CanvasLayer = %HUD
@onready var blur_chain: Node = %BlurChain
@onready var boundary: MeshInstance3D = %Boundary
@onready var camera: RTSCamera3D = %RTSCamera3D


func _ready() -> void:
	_build_boundary()
	_install_lane_roots()
	_install_blur_chain()
	_install_hud()
	camera.set_view(Vector3.ZERO, 0.0, 60.0, 350.0)


## A 400 m wireframe fence: two ground lines, a top ring and posts every 25 m.
## Built once into one ImmediateMesh; it never changes at runtime.
func _build_boundary() -> void:
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.13, 0.47, 0.86, 1.0)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)

	var half := WORLD_BOUNDARY_HALF
	var corners: Array[Vector3] = [
		Vector3(-half, 0.05, -half),
		Vector3(half, 0.05, -half),
		Vector3(half, 0.05, half),
		Vector3(-half, 0.05, half),
	]
	for i in 4:
		_add_line(mesh, corners[i], corners[(i + 1) % 4])
		_add_line(mesh, corners[i], corners[i] + Vector3.UP * BOUNDARY_HEIGHT)
		_add_line(
			mesh,
			corners[i] + Vector3.UP * BOUNDARY_HEIGHT,
			corners[(i + 1) % 4] + Vector3.UP * BOUNDARY_HEIGHT
		)

	var steps := int((half * 2.0) / BOUNDARY_POST_SPACING)
	for i in range(1, steps):
		var t := -half + float(i) * BOUNDARY_POST_SPACING
		_add_line(mesh, Vector3(t, 0.05, -half), Vector3(t, BOUNDARY_HEIGHT, -half))
		_add_line(mesh, Vector3(t, 0.05, half), Vector3(t, BOUNDARY_HEIGHT, half))
		_add_line(mesh, Vector3(-half, 0.05, t), Vector3(-half, BOUNDARY_HEIGHT, t))
		_add_line(mesh, Vector3(half, 0.05, t), Vector3(half, BOUNDARY_HEIGHT, t))

	mesh.surface_end()
	boundary.mesh = mesh


func _add_line(mesh: ImmediateMesh, a: Vector3, b: Vector3) -> void:
	mesh.surface_add_vertex(a)
	mesh.surface_add_vertex(b)


## Wave 1 lanes attach themselves; a missing file is the normal state, not an error.
func _install_lane_roots() -> void:
	for path in LANE_ROOTS:
		install_lane_root(String(path))


## Public so a test (or a future patch) can prove the seam without editing the
## frozen list. False means missing or invalid scene, which is not an error.
func install_lane_root(path: String) -> bool:
	return _instantiate_optional(path, world) != null


## P0.3 adds ui/theme/blur_chain.tscn; it is handed the world viewport it blurs.
func _install_blur_chain() -> void:
	var instance := _instantiate_optional(BLUR_CHAIN_SCENE, blur_chain)
	if instance == null:
		return
	if instance.has_method("setup"):
		instance.call("setup", world_viewport)
	else:
		push_warning("Main: %s has no setup(viewport); BlurChain is inert." % BLUR_CHAIN_SCENE)


## P0.4 adds ui/HUDRoot.tscn; until then this is a no-op and Main.tscn stays untouched.
func _install_hud() -> void:
	var instance := _instantiate_optional(HUD_SCENE, hud)
	if instance != null:
		instance.name = "HUDRoot"


## Every optional subsystem uses this: missing file -> null, never a broken shell.
func _instantiate_optional(path: String, parent: Node) -> Node:
	if not ResourceLoader.exists(path):
		return null
	var packed := ResourceLoader.load(path) as PackedScene
	if packed == null:
		push_warning("Main: %s is not a PackedScene; skipped." % path)
		return null
	var instance := packed.instantiate()
	if instance == null:
		push_warning("Main: %s failed to instantiate; skipped." % path)
		return null
	parent.add_child(instance)
	return instance
