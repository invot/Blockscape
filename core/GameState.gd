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


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return 1


func save_state() -> Dictionary:
	return {
		"mode": mode,
		"play_state": play_state,
		"scenario_id": String(scenario_id),
		"district_name": district_name,
		"founded_year": founded_year,
		"population": population,
	}


func load_state(state: Dictionary) -> Error:
	mode = clampi(int(state.get("mode", Mode.COMMUNITY)), Mode.COMMUNITY, Mode.SETTINGS)
	play_state = clampi(int(state.get("play_state", PlayState.PLAYING)), PlayState.PLAYING, PlayState.MODAL)
	scenario_id = StringName(str(state.get("scenario_id", "sandbox")))
	district_name = str(state.get("district_name", "Blockscape"))
	founded_year = int(state.get("founded_year", 2026))
	population = maxi(0, int(state.get("population", 0)))
	EventBus.ui_mode_changed.emit(get_mode_name())
	return OK
