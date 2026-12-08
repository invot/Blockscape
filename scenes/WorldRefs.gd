class_name WorldRefs
extends Node
## Single access point for the world tree (contract §10).
##
## Lanes ask WorldRefs.current instead of walking Main/ViewportHost/WorldViewport/...,
## which would break on every rename. The static is cleared in _exit_tree() so a scene
## reload (tests do this constantly) can never read a dangling viewport.

static var current: WorldRefs

@onready var world_viewport: SubViewport = %WorldViewport
@onready var world: Node3D = %World
@onready var camera: Camera3D = %RTSCamera3D
@onready var layer_roots: Node3D = %LayerRoots
@onready var terrain_canvas: Node3D = %TerrainCanvas
@onready var blur_chain: Node = %BlurChain


func _ready() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


## Named child of LayerRoots; null when that lane has not shown up yet.
## Every caller must tolerate null — Wave 1 lanes arrive one at a time.
func get_layer_root(key: StringName) -> Node3D:
	if layer_roots == null:
		return null
	return layer_roots.get_node_or_null(NodePath(String(key))) as Node3D
