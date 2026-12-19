class_name LaunchOptions
extends RefCounted
## What the title screen asked Main to start. A static hand-off, because a scene
## change frees every node: the title sets it, Main reads it once in _ready.
##
## NONE is the state every test and probe sees (they instantiate Main directly), so
## Main behaves exactly as it did before the title screen existed.

enum Kind { NONE, SANDBOX, SCENARIO, BUILDER, LOAD }

const TITLE_SCENE := "res://scenes/TitleScreen.tscn"
const MAIN_SCENE := "res://scenes/Main.tscn"
## CLI flags that mean "start the district directly" (drivers, demos, CI probes).
const DIRECT_FLAGS: Array[String] = ["--scenario=", "--demo", "--no-title"]

static var kind: int = Kind.NONE
static var scenario_id: StringName = &""
## The slot the title screen's Continue/Load… asked for (empty = default path).
static var load_slot: StringName = &""
## True for the whole Main session that was opened as the stand-alone builder. The
## HUD hides the district modes and closing the Studio returns to the title.
static var sandbox_settings := {}
static var builder_session := false


static func request(launch_kind: int, id: StringName = &"", slot: StringName = &"") -> void:
	kind = launch_kind
	scenario_id = id
	load_slot = slot if launch_kind == Kind.LOAD else &""
	builder_session = launch_kind == Kind.BUILDER


## Read and clear the pending request. builder_session stays set for the session.
static func take() -> Dictionary:
	var out := {"kind": kind, "scenario_id": scenario_id, "slot": load_slot}
	kind = Kind.NONE
	scenario_id = &""
	load_slot = &""
	return out


static func reset() -> void:
	kind = Kind.NONE
	scenario_id = &""
	load_slot = &""
	sandbox_settings.clear()
	builder_session = false


## True when a CLI flag asks for the district without the title screen.
static func has_direct_flag() -> bool:
	for argument in OS.get_cmdline_user_args():
		for flag in DIRECT_FLAGS:
			if argument.begins_with(flag):
				return true
	return false


## Leave the district (or the builder) for the title screen.
static func go_to_title(tree: SceneTree) -> void:
	if tree == null:
		return
	reset()
	GameState.play_state = GameState.PlayState.PLAYING
	tree.change_scene_to_file.call_deferred(TITLE_SCENE)


## Start Main with a request. Called by the title screen.
static func start(
	tree: SceneTree, launch_kind: int, id: StringName = &"", slot: StringName = &""
) -> void:
	if tree == null:
		return
	request(launch_kind, id, slot)
	tree.change_scene_to_file.call_deferred(MAIN_SCENE)
