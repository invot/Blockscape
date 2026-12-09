class_name TierBRoot
extends Node3D
## Lane S2 root (P4.2). AgentRoot installs this scene when the file exists
## (systems/sim/AgentRoot.gd), exactly like Main installs the lane roots, so this
## file adds nothing to any other lane.
##
## It owns one CrowdRenderer and points it at the &"sim" service. The service is
## absent in a headless scene test and in Wave 4a, which is not an error: the
## renderer re-queries ServiceLocator on every sample, so a late SimService is
## picked up without a signal.

@export var max_visible: int = CrowdRenderer.DEFAULT_MAX_VISIBLE

@onready var crowd: CrowdRenderer = $Crowd


func _ready() -> void:
	if crowd == null:
		push_error("TierBRoot: the Crowd child is missing; the visible tier renders nothing.")
		return
	crowd.setup(max_visible)
	crowd.set_service(ServiceLocator.get_service(&"sim"))


func get_crowd() -> CrowdRenderer:
	return crowd
