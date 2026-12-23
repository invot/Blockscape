extends "res://tests/TestCase.gd"
## BM4.5: the shared wind, the vegetation quality and reduced motion (CR-098).

const SHADER := """shader_type spatial;
#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"
void vertex() { VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, MAIN_CAM_INV_VIEW_MATRIX[3].xyz); }
void fragment() { ALBEDO = vec3(wind_sheen(UV)); }
"""
const INCLUDE := "res://core/build_mode/bm4_5_c/wind.gdshaderinc"
const FILE := "user://test_bm4_5_c.cfg"


func _service() -> EnvironmentService:
	var service := EnvironmentService.new()
	service.settings_path = FILE
	return service


func _clean() -> void:
	if FileAccess.file_exists(FILE):
		DirAccess.remove_absolute(FILE)


func _material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


func test_service_is_there_from_the_start() -> void:
	var service := ServiceLocator.get_service(&"environment") as EnvironmentService
	check_true(service != null, "registered under &\"environment\"")
	if service != null:
		check_eq(service.process_mode, Node.PROCESS_MODE_ALWAYS, "runs while the tree is paused")


func test_gusts_travel_across_tile_borders() -> void:
	var service := _service()
	var before: Array[float] = []
	var low := 1.0
	var high := 0.0
	for i in 60:
		var value := service.gust_at(Vector2(i * 4.0 - 120.0, 31.0))
		before.append(value)
		low = minf(low, value)
		high = maxf(high, value)
	check_true(low >= 0.0 and high <= 1.0, "a gust stays within 0 and 1")
	check_true(high - low > 0.6, "there are calm places and gusts (%.2f to %.2f)" % [low, high])
	for i in 100:
		service.advance(0.05)
	var moved := service.get_direction() * EnvironmentService.GUST_SPEED * 5.0
	for i in 60:
		var at := Vector2(i * 4.0 - 120.0, 31.0)
		check_almost(service.gust_at(at + moved), before[i], 0.001, "the gust from %s arrived downwind" % at)
	# No step at the 48 m border of a planting tile.
	check_almost(service.gust_at(Vector2(47.99, 5)), service.gust_at(Vector2(48.01, 5)), 0.01, "no seam")
	service.free()


func test_the_pattern_does_not_jump_after_hours() -> void:
	var service := _service()
	service.advance(0.05)
	for i in 80000:
		service.advance(0.1)
	var before := service.gust_at(Vector2(200, -200))
	service.advance(0.01)
	check_almost(service.gust_at(Vector2(200, -200)), before, 0.03, "smooth after two hours")
	before = service.gust_at(Vector2(200, -200))
	service.advance(9.0)
	check_almost(service.visual_time, 80000 * 0.1 + 0.05 + 0.01 + 0.1, 0.01, "a stall counts as one short step")
	service.free()


func test_a_paused_district_keeps_its_wind_and_its_state() -> void:
	var service := ServiceLocator.get_service(&"environment") as EnvironmentService
	var speed: int = GameClock.speed_index
	GameClock.speed_index = 0
	var clock := [GameClock.get_hour(), GameClock.get_day(), GameClock.get_month(), GameClock.get_year()]
	var treasury := EconomyManager.get_balance_cents()
	var state := var_to_str(GameState.save_state())
	var gust := service.gust_at(Vector2(12, 40))
	for i in 20:
		GameClock.advance(0.05)
		service.advance(0.05)
	check_ne(service.gust_at(Vector2(12, 40)), gust, "the wind goes on")
	check_eq([GameClock.get_hour(), GameClock.get_day(), GameClock.get_month(), GameClock.get_year()], clock, "the clock stands")
	check_eq(EconomyManager.get_balance_cents(), treasury, "the treasury is unchanged")
	check_eq(var_to_str(GameState.save_state()), state, "the saved state is unchanged")
	GameClock.speed_index = speed


func test_materials_follow_and_are_let_go() -> void:
	var service := _service()
	var material := _material()
	var lawn := _material()
	service.bind(material)
	service.bind(material)
	service.bind(lawn)
	service.bind(null)
	check_eq(service.bound_count(), 2, "binding twice counts once")
	service.advance(0.05)
	var phase: Vector4 = material.get_shader_parameter(&"wind_phase")
	check_true(phase.length() > 0.0, "the phases reach the material")
	check_eq(lawn.get_shader_parameter(&"wind_phase"), phase, "every material shares them")
	lawn = null
	service.advance(0.05)
	check_eq(service.bound_count(), 1, "a freed material is forgotten")
	service.free()


func test_without_the_service_plants_stand_still() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	check_true(text.contains("wind_flow = vec4(0.93, 0.37, 0.0, 0.0)"), "strength and motion default to 0")
	for number: float in [EnvironmentService.GUST_K.x, EnvironmentService.GUST_K.y]:
		check_true(text.contains("along * %.4f" % number), "shader and service use the same gust length %.4f" % number)


func test_reduced_motion_calms_without_stopping() -> void:
	_clean()
	var service := _service()
	service.load_settings()
	var material := _material()
	service.bind(material)
	service.set_reduced_motion(true)
	service.advance(0.1)
	check_true(service.get_motion() < 1.0 and service.get_motion() > 0.5, "it eases")
	for i in 20:
		service.advance(0.1)
	check_almost(service.get_motion(), EnvironmentService.REDUCED_MOTION, 0.0001, "and settles")
	var flow: Vector4 = material.get_shader_parameter(&"wind_flow")
	check_almost(flow.w, EnvironmentService.REDUCED_MOTION, 0.0001, "the material is calm")
	check_eq(flow.z, 1.0, "the wind itself is as strong as before")
	service.free()
	_clean()


func test_choices_survive_a_restart_and_leave_other_settings_alone() -> void:
	_clean()
	var other := ConfigFile.new()
	other.set_value("music", "volume", 0.3)
	other.save(FILE)
	var service := _service()
	service.load_settings()
	check_eq(service.get_quality(), &"medium", "medium is the default")
	check_false(service.is_reduced_motion(), "full motion is the default")
	var told := [0]
	service.settings_changed.connect(func() -> void: told[0] += 1)
	service.set_quality(&"low")
	service.set_quality(&"low")
	service.set_quality(&"absurd")
	service.set_reduced_motion(true)
	check_eq(told[0], 2, "one signal per real change")
	service.free()
	var again := _service()
	again.load_settings()
	check_eq(again.get_quality(), &"low", "the quality is kept")
	check_true(again.is_reduced_motion(), "reduced motion is kept")
	check_almost(again.get_motion(), EnvironmentService.REDUCED_MOTION, 0.0001, "calm from the first frame")
	again.free()
	other.load(FILE)
	check_eq(other.get_value("music", "volume"), 0.3, "the music setting is untouched")
	other.set_value("nature", "quality", 7)
	other.set_value("nature", "reduced_motion", "yes")
	other.save(FILE)
	var odd := _service()
	odd.load_settings()
	check_eq(odd.get_quality(), &"medium", "an odd quality falls back")
	check_false(odd.is_reduced_motion(), "an odd switch falls back")
	odd.free()
	_clean()


func test_levels_offer_the_same_keys() -> void:
	var keys: Array = EnvironmentService.LEVELS[&"high"].keys()
	for quality: StringName in EnvironmentService.QUALITIES:
		check_eq(EnvironmentService.LEVELS[quality].keys(), keys, "%s has every key" % quality)


## A freed network must read as "no roads", never as a dead object (BM4.1's finding).
func test_a_freed_road_network_is_no_network() -> void:
	var before := RoadService.get_network()
	var gone := RoadNetwork.new()
	RoadService.set_network(gone)
	gone.free()
	var got: Variant = RoadService.get_network()
	check_eq(typeof(got), TYPE_NIL, "a freed network is given as null")
	check_false(RoadService.is_ready(), "and the service is not ready")
	check_eq(RoadService.get_segments().size(), 0, "without segments")
	RoadService.set_network(before)
