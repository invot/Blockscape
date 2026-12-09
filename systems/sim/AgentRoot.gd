class_name AgentRoot
extends Node3D
## Lane S1 root. Main installs this scene when the file exists (contract §10); it
## owns the SimService child, which registers itself as ServiceLocator &"sim".
##
## The two later sub-roots are optional, exactly like Main's lane-root installer: a
## missing file is the normal state in Wave 4a, not an error. P4.2 ships
## tier_b/TierBRoot.tscn and P4.3 ships sentiment/SentimentRoot.tscn; this file
## never creates them, so a half-finished wave still boots.

const TIER_B_PATH := "res://systems/sim/tier_b/TierBRoot.tscn"
const SENTIMENT_PATH := "res://systems/sim/sentiment/SentimentRoot.tscn"
## Presentation order: the crowd renders the table, the sentiment layer scores it.
const OPTIONAL_ROOTS := [TIER_B_PATH, SENTIMENT_PATH]

@onready var sim: SimService = %SimService

var _installed: Dictionary = {} ## String -> Node


func _ready() -> void:
	install_optional_roots()


func get_sim() -> SimService:
	return sim


## Install every optional child that exists. Returns how many are present; called
## once from _ready() and public so a test can prove the seam.
func install_optional_roots() -> int:
	var count := 0
	for path in OPTIONAL_ROOTS:
		if install_optional_root(String(path)) != null:
			count += 1
	return count


## Instantiate one optional child, or answer null for a missing file. Idempotent:
## a second call returns the instance already installed, so a scene reload or a
## test cannot duplicate the child.
func install_optional_root(path: String) -> Node:
	var existing: Variant = _installed.get(path)
	if existing is Node and is_instance_valid(existing):
		return existing as Node
	_installed.erase(path)
	if not ResourceLoader.exists(path):
		return null
	var packed := ResourceLoader.load(path) as PackedScene
	if packed == null:
		push_warning("AgentRoot: %s is not a PackedScene; skipped." % path)
		return null
	var instance := packed.instantiate()
	if instance == null:
		push_warning("AgentRoot: %s failed to instantiate; skipped." % path)
		return null
	add_child(instance)
	_installed[path] = instance
	return instance


## The installed child for a path, or null. Public so P4.2/P4.3 and their tests can
## find each other without a hard-coded node path.
func get_optional_child(path: String) -> Node:
	var node: Variant = _installed.get(path)
	if node is Node and is_instance_valid(node):
		return node as Node
	return null


func get_installed_count() -> int:
	return _installed.size()
