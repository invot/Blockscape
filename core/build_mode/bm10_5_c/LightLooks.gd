class_name LightLooks
extends RefCounted
## The light of a preview (CR-105) and one 3D world it is shown in. Remembers the daylight
## the world had, so that `live` puts back exactly that.

const LIVE := &"live"
const LABELS := {
	&"live": "Live view", &"morning": "Morning", &"midday": "Midday",
	&"golden": "Golden hour", &"evening": "Evening", &"night": "Night",
}
## `sun`: height above the horizon and turn from the world's own daylight, in degrees.
const ROWS := {
	&"morning": {
		"sun": Vector2(24.0, 55.0), "sun_energy": 1.05, "sun_light": Color(1.0, 0.87, 0.71),
		"ambient": Color(0.68, 0.75, 0.88), "ambient_energy": 0.62, "exposure": 1.0,
		"zenith": Color(0.30, 0.52, 0.82), "horizon": Color(0.95, 0.86, 0.75), "haze": Color(0.76, 0.76, 0.75),
		"disc": Color(1.0, 0.88, 0.68), "halo": 0.7, "cloud": Color(1.0, 0.95, 0.89), "shade": Color(0.70, 0.71, 0.79),
		"land": Color(0.95, 0.92, 0.90), "stars": 0.0, "night": 0.0,
	},
	&"midday": {
		"sun": Vector2(72.0, 0.0), "sun_energy": 1.28, "sun_light": Color(1.0, 0.99, 0.96),
		"ambient": Color(0.74, 0.80, 0.86), "ambient_energy": 0.7, "exposure": 1.0,
		"zenith": Color(0.18, 0.44, 0.82), "horizon": Color(0.68, 0.83, 0.95), "haze": Color(0.58, 0.71, 0.80),
		"disc": Color(1.0, 0.98, 0.90), "halo": 0.45, "cloud": Color(1.0, 1.0, 1.0), "shade": Color(0.72, 0.77, 0.84),
		"land": Color(1.0, 1.0, 1.0), "stars": 0.0, "night": 0.0,
	},
	&"golden": {
		"sun": Vector2(15.0, -48.0), "sun_energy": 1.3, "sun_light": Color(1.0, 0.74, 0.44),
		"ambient": Color(0.70, 0.67, 0.76), "ambient_energy": 0.52, "exposure": 1.0,
		"zenith": Color(0.29, 0.43, 0.70), "horizon": Color(1.0, 0.76, 0.49), "haze": Color(0.82, 0.66, 0.52),
		"disc": Color(1.0, 0.78, 0.46), "halo": 0.9, "cloud": Color(1.0, 0.85, 0.68), "shade": Color(0.66, 0.57, 0.62),
		"land": Color(0.95, 0.80, 0.68), "stars": 0.0, "night": 0.1,
	},
	&"evening": {
		"sun": Vector2(7.0, -66.0), "sun_energy": 0.5, "sun_light": Color(1.0, 0.55, 0.38),
		"ambient": Color(0.46, 0.49, 0.70), "ambient_energy": 0.52, "exposure": 0.95,
		"zenith": Color(0.07, 0.12, 0.31), "horizon": Color(0.74, 0.46, 0.42), "haze": Color(0.44, 0.37, 0.45),
		"disc": Color(1.0, 0.52, 0.30), "halo": 0.7, "cloud": Color(0.86, 0.55, 0.50), "shade": Color(0.30, 0.28, 0.41),
		"land": Color(0.42, 0.40, 0.52), "stars": 0.25, "night": 0.6,
	},
	&"night": {
		"sun": Vector2(44.0, 40.0), "sun_energy": 0.34, "sun_light": Color(0.62, 0.74, 1.0),
		"ambient": Color(0.33, 0.42, 0.68), "ambient_energy": 0.36, "exposure": 0.85,
		"zenith": Color(0.03, 0.05, 0.12), "horizon": Color(0.09, 0.13, 0.23), "haze": Color(0.07, 0.10, 0.17),
		"disc": Color(0.30, 0.34, 0.42), "halo": 0.25, "cloud": Color(0.15, 0.18, 0.26), "shade": Color(0.06, 0.08, 0.13),
		"land": Color(0.13, 0.17, 0.26), "stars": 1.0, "night": 1.0,
	},
}

var _sun: WeakRef = null
var _environment: WeakRef = null
var _haze: Array[WeakRef] = []   ## materials with a `haze_color`, such as the land past the fence
var _live: Dictionary = {}       ## "part:property" -> value before the first look; empty = live
var _live_turn := Transform3D.IDENTITY   ## the sun's own; a quaternion there and back is not exact
var _from: Dictionary = {}
var _to: Dictionary = {}


func _init(sun: DirectionalLight3D, environment: Environment) -> void:
	_sun = weakref(sun)
	_environment = weakref(environment)


func is_alive() -> bool:
	return _sun.get_ref() != null and _environment.get_ref() != null


func is_same(sun: DirectionalLight3D, environment: Environment) -> bool:
	return _sun.get_ref() == sun and _environment.get_ref() == environment


func owns(environment: Environment) -> bool:
	return environment != null and _environment.get_ref() == environment


func add_haze(material: ShaderMaterial) -> void:
	_haze = _haze.filter(func(kept: WeakRef) -> bool: return kept.get_ref() != null and kept.get_ref() != material)
	_haze.append(weakref(material))
	# The land was built anew while a look is on.
	if not _live.is_empty():
		var key := "haze%d" % material.get_instance_id()
		_live[key] = material.get_shader_parameter(&"haze_color")
		var now: Variant = _read("fog")
		if now is Color:
			material.set_shader_parameter(&"haze_color", now)
			_from[key] = now
			_to[key] = _to.get("fog", now)


## Set off towards `look`; step(1) arrives.
func aim(look: StringName) -> void:
	if look == LIVE and _live.is_empty():
		return
	if _live.is_empty():
		if not is_alive():
			return
		_live_turn = (_sun.get_ref() as DirectionalLight3D).transform
		for key in _keys():
			_live[key] = _read(key)
	_from = {}
	for key: String in _live:
		_from[key] = _drawn(key, _read(key))
	_to = _live.duplicate() if look == LIVE else _wanted(ROWS[look])
	for key: String in _to:
		_to[key] = _drawn(key, _to[key])


func step(share: float, look: StringName) -> void:
	if _live.is_empty():
		return
	if share >= 1.0 and look == LIVE:
		for key: String in _live:
			_write(key, _live[key])
		var sun := _sun.get_ref() as DirectionalLight3D
		if sun != null:
			sun.transform = _live_turn
		_live = {}
		return
	for key: String in _to:
		var a: Variant = _from.get(key)
		var b: Variant = _to[key]
		if a == null or b == null:
			continue
		if key == "sun_turn":
			var turn := (a as Quaternion).slerp(b as Quaternion, share)
			_write(key, turn)
		else:
			_write(key, lerp(a, b, share))


func _keys() -> Array[String]:
	var out: Array[String] = ["sun_turn", "sun_energy", "sun_light", "ambient", "ambient_energy", "exposure", "fog"]
	if _procedural() != null:
		out.append_array(["sky_top", "sky_low", "sky_edge", "sky_floor"])
	elif _shader() != null:
		out.append_array(["zenith_color", "horizon_color", "haze_color", "sun_color", "sun_halo", "cloud_color", "cloud_shade", "land_light", "stars"])
	for row in _haze:
		if row.get_ref() != null:
			out.append("haze%d" % (row.get_ref() as Object).get_instance_id())
	return out


func _wanted(row: Dictionary) -> Dictionary:
	var out := {}
	var own: Vector3 = (_live["sun_turn"] as Quaternion).get_euler()
	var sun: Vector2 = row["sun"]
	for key: String in _live:
		match key:
			"sun_turn":
				out[key] = Quaternion.from_euler(Vector3(-deg_to_rad(sun.x), own.y + deg_to_rad(sun.y), 0.0))
			"sun_energy", "sun_light", "ambient", "ambient_energy", "exposure", "stars":
				out[key] = row[key]
			"zenith_color", "sky_top":
				out[key] = row["zenith"]
			"horizon_color", "sky_low":
				out[key] = row["horizon"]
			"sun_color":
				out[key] = row["disc"]
			"sun_halo":
				out[key] = row["halo"]
			"cloud_color":
				out[key] = row["cloud"]
			"cloud_shade":
				out[key] = row["shade"]
			"land_light":
				out[key] = row["land"]
			"sky_floor":
				out[key] = (row["haze"] as Color).darkened(0.4)
			_:
				out[key] = row["haze"]
	return out


func _shader() -> ShaderMaterial:
	var environment := _environment.get_ref() as Environment
	return environment.sky.sky_material as ShaderMaterial if environment != null and environment.sky != null else null


func _procedural() -> ProceduralSkyMaterial:
	var environment := _environment.get_ref() as Environment
	return environment.sky.sky_material as ProceduralSkyMaterial if environment != null and environment.sky != null else null


const SKY := {"sky_top": &"sky_top_color", "sky_low": &"sky_horizon_color", "sky_edge": &"ground_horizon_color", "sky_floor": &"ground_bottom_color"}
const SUN := {"sun_turn": &"quaternion", "sun_energy": &"light_energy", "sun_light": &"light_color"}
const AIR := {"ambient": &"ambient_light_color", "ambient_energy": &"ambient_light_energy", "exposure": &"tonemap_exposure", "fog": &"fog_light_color"}


## [object, property], or [ShaderMaterial, parameter, true].
func _place(key: String) -> Array:
	if SUN.has(key):
		return [_sun.get_ref(), SUN[key]]
	if AIR.has(key):
		return [_environment.get_ref(), AIR[key]]
	if SKY.has(key):
		return [_procedural(), SKY[key]]
	if key.begins_with("haze") and key != "haze_color":
		var material: Object = instance_from_id(int(key.trim_prefix("haze")))
		return [material as ShaderMaterial, &"haze_color", true]
	return [_shader(), StringName(key), true]


func _read(key: String) -> Variant:
	var place := _place(key)
	if place[0] == null:
		return null
	return (place[0] as ShaderMaterial).get_shader_parameter(place[1]) if place.size() == 3 else (place[0] as Object).get(place[1])


func _write(key: String, value: Variant) -> void:
	var place := _place(key)
	if place[0] == null:
		return
	if place.size() == 3:
		(place[0] as ShaderMaterial).set_shader_parameter(place[1], value)
	else:
		(place[0] as Object).set(place[1], value)


## An unset shader parameter draws its default; that is what a fade starts from.
func _drawn(key: String, value: Variant) -> Variant:
	var place := _place(key)
	if value == null and place.size() == 3 and place[0] != null and (place[0] as ShaderMaterial).shader != null:
		value = RenderingServer.shader_get_parameter_default((place[0] as ShaderMaterial).shader.get_rid(), place[1])
	if value is Vector3:
		return Color(value.x, value.y, value.z)
	return value
