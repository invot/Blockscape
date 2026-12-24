extends Node
## Session-level state: HUD mode, scenario identity, district metadata, play state.
## Contract: skills/01-architecture-contracts.md §2, docs/04 ADR-012.

## LANDSCAPE is appended, not inserted: a saved or tested mode number keeps its
## meaning. Presentation order lives in MODE_ORDER.
enum Mode { COMMUNITY, BUILD, DATA, SETTINGS, LANDSCAPE }

## The order the bottom bar shows and Tab cycles through (HUD v2, PROPOSAL.md §8.1).
## DATA is not in it: it stays in the enum so a saved mode number keeps its meaning,
## and set_mode(DATA) — a loaded save included — lands on COMMUNITY instead.
const MODE_ORDER: Array[int] = [Mode.LANDSCAPE, Mode.BUILD, Mode.COMMUNITY, Mode.SETTINGS]
const MODE_MAX := Mode.LANDSCAPE
enum PlayState { PLAYING, PAUSED, MODAL }

var mode: int = Mode.COMMUNITY
var play_state: int = PlayState.PLAYING
var scenario_id: StringName = &"sandbox"
var district_name: String = "Blockscape"
## Which district this is, for files kept beside the save such as build drafts
## (CR-091). 32 hex characters and never empty when read. The name is not an identity:
## most districts share one. Not from Ids, whose counters restart with the game.
var district_uid: String:
	get:
		if _district_uid.is_empty():
			_district_uid = Crypto.new().generate_random_bytes(16).hex_encode()
		return _district_uid
	set(value):
		_district_uid = value if _is_district_uid(value) else ""
var _district_uid: String = ""
var founded_year: int = 2026
var population: int = 0


func set_mode(new_mode: int) -> void:
	var clamped := clampi(new_mode, Mode.COMMUNITY, MODE_MAX)
	# Data is no longer a mode (PROPOSAL.md §8.1). A stale caller, a withdrawn key or
	# a save written before HUD v2 still names it; the district opens in Community.
	if clamped == Mode.DATA:
		clamped = Mode.COMMUNITY
	if clamped == mode:
		return
	mode = clamped
	EventBus.ui_mode_changed.emit(get_mode_name())


## Tab cycles MODE_ORDER only. A mode outside the order (DATA can no longer be one)
## starts at the first entry, so the cycle always lands on a real mode.
func cycle_mode() -> void:
	var index := MODE_ORDER.find(mode)
	set_mode(MODE_ORDER[(index + 1) % MODE_ORDER.size()])


## Modes whose tools author the world (and so keep an armed tool and show the
## docked tool strip): Build (lots, buildings), Community (planning, streets, lots)
## and Landscape — the player's Terrain (ground, open-land roads, props).
static func is_authoring_mode(value: int) -> bool:
	return value == Mode.BUILD or value == Mode.COMMUNITY or value == Mode.LANDSCAPE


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
		Mode.LANDSCAPE:
			return &"landscape"
	return &"community"


func set_population(value: int) -> void:
	population = maxi(0, value)


func set_district_name(value: String) -> void:
	district_name = value


## A new run of a scenario or sandbox. It is a new district, so it gets a new id.
func set_scenario(id: StringName) -> void:
	scenario_id = id
	district_uid = ""


## False after loading a state that carried no id; SaveService then supplies one.
func has_district_uid() -> bool:
	return not _district_uid.is_empty()


func _is_district_uid(value: String) -> bool:
	return value.length() == 32 and value.is_valid_hex_number() and value == value.to_lower()


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return 1


func save_state() -> Dictionary:
	return {
		"mode": mode,
		"play_state": play_state,
		"scenario_id": String(scenario_id),
		"district_name": district_name,
		"district_uid": district_uid,
		"founded_year": founded_year,
		"population": population,
	}


func load_state(state: Dictionary) -> Error:
	var previous_mode := mode
	var loaded_mode := clampi(int(state.get("mode", Mode.COMMUNITY)), Mode.COMMUNITY, MODE_MAX)
	# An old save stored DATA; it opens in Community, the same landing as set_mode().
	if loaded_mode == Mode.DATA:
		loaded_mode = Mode.COMMUNITY
	mode = loaded_mode
	play_state = clampi(int(state.get("play_state", PlayState.PLAYING)), PlayState.PLAYING, PlayState.MODAL)
	scenario_id = StringName(str(state.get("scenario_id", "sandbox")))
	district_name = str(state.get("district_name", "Blockscape"))
	district_uid = str(state.get("district_uid", ""))
	founded_year = int(state.get("founded_year", 2026))
	population = maxi(0, int(state.get("population", 0)))
	# An open photo view belongs to the district that was here before (CR-105).
	var presentation := ServiceLocator.get_service(PresentationService.SERVICE_KEY) as PresentationService
	if presentation != null:
		presentation.district_replaced()
	# Emit only on a real change, like set_mode(). A Load pressed from Settings
	# restores the mode the save was written in, and rebuilding the flyout inside
	# the pressed card's own signal frees the card that is emitting.
	if mode != previous_mode:
		EventBus.ui_mode_changed.emit(get_mode_name())
	return OK
