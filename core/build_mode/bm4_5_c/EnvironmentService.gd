class_name EnvironmentService
extends Node
## The shared wind, the vegetation quality and the reduced-motion choice (CR-098).
## ServiceLocator owns it under &"environment", from start-up to exit.
##
## Purely visual: it runs on frame time, so a paused district still has wind, and it never
## touches the clock, a save or a planting pattern. The two choices live in settings.cfg.

## `quality` or `reduced_motion` changed.
signal settings_changed

const SERVICE_KEY := &"environment"
const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "nature"

const QUALITIES: Array[StringName] = [&"low", &"medium", &"high"]
## Wave 4 gate: high makes the slowest frames of a 300-building district longer than before.
const DEFAULT_QUALITY := &"medium"
## What a level draws. Never what is planted: authored cover stays as it is.
## cover_density: share of ground plants drawn, by each plant's own fixed rank.
## cover_range_m: where small ground cover has faded out. detail_range_m: where a full
## tree gives way to its simple one. wind_range_m: where plants stop moving.
const LEVELS := {
	&"low": {"cover_density": 0.35, "cover_range_m": 35.0, "detail_range_m": 90.0,
		"wind_range_m": 60.0, "flutter": 0.0, "cover_shadows": false},
	&"medium": {"cover_density": 0.65, "cover_range_m": 60.0, "detail_range_m": 150.0,
		"wind_range_m": 140.0, "flutter": 1.0, "cover_shadows": false},
	&"high": {"cover_density": 1.0, "cover_range_m": 90.0, "detail_range_m": 210.0,
		"wind_range_m": 260.0, "flutter": 1.0, "cover_shadows": true},
}

## Metres per second at which the whole gust pattern travels downwind.
const GUST_SPEED := 7.0
const GUST_K := Vector2(0.1366, 0.3307) ## as in wind_gust()
const SWAY_RATE := 1.15 ## radians per second
const FLUTTER_RATE := 7.5
## What is left of the movement with reduced motion on.
const REDUCED_MOTION := 0.12
const CALM_SECONDS := 0.6
## A stall must not throw the plants about.
const MAX_STEP := 0.1

## Tests point this at their own file.
var settings_path := SETTINGS_PATH
## Seconds of wind so far. For reading; the phases below are what is drawn.
var visual_time := 0.0

var _direction := Vector2(0.93, 0.37).normalized() ## with the clouds
var _strength := 1.0
var _quality: StringName = DEFAULT_QUALITY
var _reduced := false
var _motion := 1.0
var _phase := Vector4.ZERO
var _materials: Dictionary = {} ## instance id -> WeakRef


func _init() -> void:
	name = "EnvironmentService"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	load_settings()


func _process(delta: float) -> void:
	advance(delta)


## One frame of wind. Public so tests need no rendered frames.
func advance(delta: float) -> void:
	var step := clampf(delta, 0.0, MAX_STEP)
	visual_time += step
	var travel := GUST_SPEED * step
	_phase = Vector4(
		fposmod(_phase.x + GUST_K.x * travel, TAU),
		fposmod(_phase.y + GUST_K.y * travel, TAU),
		fposmod(_phase.z + SWAY_RATE * step, TAU),
		fposmod(_phase.w + FLUTTER_RATE * step, TAU)
	)
	var target := REDUCED_MOTION if _reduced else 1.0
	var easing := not is_equal_approx(_motion, target)
	if easing:
		_motion = move_toward(_motion, target, step / CALM_SECONDS)
	for id: int in _materials.keys():
		var material := (_materials[id] as WeakRef).get_ref() as ShaderMaterial
		if material == null:
			_materials.erase(id)
			continue
		material.set_shader_parameter(&"wind_phase", _phase)
		if easing:
			_write_state(material)


# --- materials ------------------------------------------------------------------


## Keep the wind uniforms of `material` up to date for as long as it lives. Bind each
## material once, a duplicate too; binding again is harmless.
func bind(material: ShaderMaterial) -> void:
	if material == null:
		return
	_materials[material.get_instance_id()] = weakref(material)
	material.set_shader_parameter(&"wind_phase", _phase)
	_write_state(material)


func bound_count() -> int:
	return _materials.size()


func _write_state(material: ShaderMaterial) -> void:
	material.set_shader_parameter(
		&"wind_flow", Vector4(_direction.x, _direction.y, _strength, _motion)
	)
	material.set_shader_parameter(
		&"wind_detail", Vector2(float(get_level()["flutter"]), float(get_level()["wind_range_m"]))
	)


func _write_all() -> void:
	for reference: WeakRef in _materials.values():
		var material := reference.get_ref() as ShaderMaterial
		if material != null:
			_write_state(material)


# --- wind -----------------------------------------------------------------------


func get_direction() -> Vector2:
	return _direction


func get_strength() -> float:
	return _strength


## A new direction turns the gust pattern at once. Meant for weather and tests.
func set_wind(direction: Vector2, strength: float) -> void:
	if direction.length_squared() > 0.0001:
		_direction = direction.normalized()
	_strength = clampf(strength, 0.0, 2.0)
	_write_all()


## The gust at a ground position (world x and z), 0 to 1. Same as wind_gust() in the shader.
func gust_at(plan: Vector2) -> float:
	var along := plan.dot(_direction)
	var across := plan.dot(Vector2(-_direction.y, _direction.x))
	var a := 0.5 + 0.5 * sin(along * GUST_K.x + 1.7 * sin(across * 0.043) - _phase.x)
	var b := 0.5 + 0.5 * sin(along * GUST_K.y + 1.3 * sin(across * 0.091 + 2.0) - _phase.y)
	return a * (0.65 + 0.35 * b)


## 1 = full movement. Eases to REDUCED_MOTION, never to a stop.
func get_motion() -> float:
	return _motion


# --- choices of the player ------------------------------------------------------


func get_quality() -> StringName:
	return _quality


## A row of LEVELS. Read-only.
func get_level() -> Dictionary:
	return LEVELS[_quality]


func set_quality(value: StringName) -> void:
	if value == _quality or not LEVELS.has(value):
		return
	_quality = value
	_changed()


func is_reduced_motion() -> bool:
	return _reduced


func set_reduced_motion(value: bool) -> void:
	if value == _reduced:
		return
	_reduced = value
	_changed()


func _changed() -> void:
	_write_all()
	save_settings()
	settings_changed.emit()


## Missing or odd values fall back one by one. Nothing eases in at start-up.
func load_settings() -> void:
	var config := ConfigFile.new()
	config.load(settings_path)
	var stored: Variant = config.get_value(SECTION, "quality", String(DEFAULT_QUALITY))
	_quality = StringName(stored) if stored is String and LEVELS.has(StringName(stored)) else DEFAULT_QUALITY
	var reduced: Variant = config.get_value(SECTION, "reduced_motion", false)
	_reduced = reduced if reduced is bool else false
	_motion = REDUCED_MOTION if _reduced else 1.0
	_write_all()
	settings_changed.emit()


func save_settings() -> Error:
	var config := ConfigFile.new()
	var error := config.load(settings_path)
	# An unreadable file holds other preferences too. Leave it alone.
	if error != OK and error != ERR_FILE_NOT_FOUND:
		return error
	config.set_value(SECTION, "quality", String(_quality))
	config.set_value(SECTION, "reduced_motion", _reduced)
	return config.save(settings_path)
