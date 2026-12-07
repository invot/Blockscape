extends Node
## Session-level state: HUD mode, scenario identity, district metadata, play state.
## Contract: skills/01-architecture-contracts.md §2, docs/04 ADR-012.

enum Mode { COMMUNITY, BUILD, DATA, SETTINGS }
enum PlayState { PLAYING, PAUSED, MODAL }

var mode: int = Mode.COMMUNITY
var play_state: int = PlayState.PLAYING
var scenario_id: StringName = &"sandbox"
var district_name: String = "Blockscape"
var founded_year: int = 2026
var population: int = 0


func set_mode(new_mode: int) -> void:
	var clamped := clampi(new_mode, Mode.COMMUNITY, Mode.SETTINGS)
	if clamped == mode:
		return
	mode = clamped
	EventBus.ui_mode_changed.emit(get_mode_name())


func cycle_mode() -> void:
	set_mode((mode + 1) % (Mode.SETTINGS + 1))


func get_mode_name(for_mode: int = -1) -> StringName:
	match (mode if for_mode < 0 else for_mode):
		Mode.COMMUNITY:
			return &"community"
		Mode.BUILD:
			return &"build"
		Mode.DATA:
			return &"data"
		Mode.SETTINGS:
			return &"settings"
	return &"community"


func set_population(value: int) -> void:
	population = maxi(0, value)


func set_district_name(value: String) -> void:
	district_name = value


func set_scenario(id: StringName) -> void:
	scenario_id = id
