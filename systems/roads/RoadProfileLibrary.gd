class_name RoadProfileLibrary
extends RefCounted
## The profile list the RoadTool offers: six built-ins (street, avenue, boulevard,
## lane, walkway, bike) plus anything saved under user://profiles/ (P1.2 §5b/5c).
##
## Built-ins are constructed in code, not shipped as .tres: they are tuning constants
## with a price, and a test asserts their width sums, so code keeps them honest.

const USER_DIR := "user://profiles"
const MAX_USER_PROFILES := 24

var _profiles: Array[RoadProfile] = []


func _init(load_user: bool = true) -> void:
	_profiles = builtin_profiles()
	if load_user:
		_load_user()


static func builtin_profiles() -> Array[RoadProfile]:
	var out: Array[RoadProfile] = []
	out.append(_make(
		&"street", "Street", RoadProfile.Kind.STREET,
		1, 1, 3.4, 2.0, 2.0,
		RoadProfile.Parking.PARALLEL, RoadProfile.Parking.PARALLEL,
		RoadProfile.Median.NONE, 0.0
	))
	out.append(_make(
		&"avenue", "Avenue", RoadProfile.Kind.STREET,
		2, 2, 3.5, 3.0, 3.0,
		RoadProfile.Parking.NONE, RoadProfile.Parking.NONE,
		RoadProfile.Median.PAINTED, 0.6
	))
	out.append(_make(
		&"boulevard", "Boulevard", RoadProfile.Kind.STREET,
		3, 3, 3.6, 4.0, 4.0,
		RoadProfile.Parking.NONE, RoadProfile.Parking.NONE,
		RoadProfile.Median.PLANTED, 3.0
	))
	out.append(_make(
		&"lane", "Rural Lane", RoadProfile.Kind.STREET,
		1, 1, 3.0, 0.0, 0.0,
		RoadProfile.Parking.NONE, RoadProfile.Parking.NONE,
		RoadProfile.Median.NONE, 0.0
	))
	out.append(_make(
		&"walkway", "Pedestrian Path", RoadProfile.Kind.WALKWAY,
		0, 0, 3.4, 1.6, 1.6,
		RoadProfile.Parking.NONE, RoadProfile.Parking.NONE,
		RoadProfile.Median.NONE, 0.0
	))
	out.append(_make(
		&"bike", "Bike Path", RoadProfile.Kind.BIKE,
		0, 0, 3.4, 1.2, 1.2,
		RoadProfile.Parking.NONE, RoadProfile.Parking.NONE,
		RoadProfile.Median.NONE, 0.0
	))
	return out


func get_profiles() -> Array[RoadProfile]:
	return _profiles


func get_labels() -> PackedStringArray:
	var out := PackedStringArray()
	for profile in _profiles:
		out.append(profile.display_name)
	return out


func get_profile(profile_id: StringName) -> RoadProfile:
	for profile in _profiles:
		if profile.profile_id == profile_id:
			return profile
	return null


func get_at(index: int) -> RoadProfile:
	if index < 0 or index >= _profiles.size():
		return null
	return _profiles[index]


func index_of_id(profile_id: StringName) -> int:
	for i in _profiles.size():
		if _profiles[i].profile_id == profile_id:
			return i
	return -1


## Persist a draft as user://profiles/<id>.tres. Returns the ResourceSaver error so
## the tool can toast it. A re-save of the same user id overwrites its own file. The
## caller's resource is updated with the id and name that were written, so a tool can
## keep editing exactly what it just saved.
func save_user_profile(profile: RoadProfile) -> Error:
	if profile == null:
		return ERR_INVALID_PARAMETER
	var copy := profile.copy()
	copy.sanitise()
	copy.recompute_cost()
	var base := String(copy.profile_id).strip_edges()
	if base.is_empty():
		base = copy.display_name
	base = _slug(base)
	if base.is_empty():
		base = "custom"
	copy.profile_id = StringName(_unique_id(base))
	if int(DirAccess.make_dir_recursive_absolute(USER_DIR)) != OK and not DirAccess.dir_exists_absolute(USER_DIR):
		return ERR_CANT_CREATE
	var error := ResourceSaver.save(copy, _path_for(String(copy.profile_id)))
	if error != OK:
		return error
	profile.profile_id = copy.profile_id
	profile.display_name = copy.display_name
	for i in _profiles.size():
		if _profiles[i].profile_id == copy.profile_id:
			_profiles[i] = copy
			return OK
	_profiles.append(copy)
	return OK


## Count of user-authored profiles currently loaded; built-ins are excluded.
func user_profile_count() -> int:
	var count := 0
	for profile in _profiles:
		if FileAccess.file_exists(_path_for(String(profile.profile_id))):
			count += 1
	return count


# --- internals -------------------------------------------------------------

static func _make(
	profile_id: StringName,
	display_name: String,
	kind: RoadProfile.Kind,
	lane_fwd: int,
	lane_back: int,
	lane_width: float,
	sidewalk_l: float,
	sidewalk_r: float,
	parking_l: RoadProfile.Parking,
	parking_r: RoadProfile.Parking,
	median_type: RoadProfile.Median,
	median_width: float
) -> RoadProfile:
	var profile := RoadProfile.new()
	profile.profile_id = profile_id
	profile.display_name = display_name
	profile.kind = kind
	profile.lane_fwd = lane_fwd
	profile.lane_back = lane_back
	profile.lane_width = lane_width
	profile.sidewalk_l = sidewalk_l
	profile.sidewalk_r = sidewalk_r
	profile.parking_l = parking_l
	profile.parking_r = parking_r
	profile.median_type = median_type
	profile.median_width = median_width
	profile.sanitise()
	profile.recompute_cost()
	return profile


func _load_user() -> void:
	var directory := DirAccess.open(USER_DIR)
	if directory == null:
		return
	var loaded := 0
	for file_name in directory.get_files():
		if loaded >= MAX_USER_PROFILES:
			break
		if not file_name.ends_with(".tres"):
			continue
		var resource := ResourceLoader.load(USER_DIR.path_join(file_name))
		var profile := resource as RoadProfile
		if profile == null:
			push_warning("RoadProfileLibrary: %s is not a RoadProfile; skipped." % file_name)
			continue
		profile.sanitise()
		if get_profile(profile.profile_id) != null:
			continue
		_profiles.append(profile)
		loaded += 1


func _unique_id(base: String) -> String:
	var candidate := base
	var index := 1
	while true:
		if get_profile(StringName(candidate)) == null:
			return candidate
		if FileAccess.file_exists(_path_for(candidate)):
			return candidate
		index += 1
		candidate = "%s_%d" % [base, index]
	return candidate


func _path_for(profile_id: String) -> String:
	return "%s/%s.tres" % [USER_DIR, profile_id]


static func _slug(text: String) -> String:
	var out := ""
	for i in text.length():
		var character := text[i].to_lower()
		if (character >= "a" and character <= "z") or (character >= "0" and character <= "9"):
			out += character
		elif character == "_" or character == "-" or character == " ":
			if not out.ends_with("_") and not out.is_empty():
				out += "_"
	while out.ends_with("_"):
		out = out.substr(0, out.length() - 1)
	return out
