class_name ClimberStore
extends Node3D
## The climbing plants on fences and garden walls of the district (CR-103): rows, their save
## section, their hosts and their commands. Plants on a building live in its block plan.
##
## A row is never changed because its host is late, moved, replaced or gone. spot_of() works
## out where the plant stands now; whoever draws asks it again on `plants_changed`.
## Interface: agent-runs/build-mode/wave-8/BM8.5.interface.md.

## New rows, or the same rows on a support that changed. Ask again when you draw, not here:
## during a load the hosts may still be missing.
signal plants_changed(ids: Array)

const KEY := &"climbers"
const SAVE_VERSION := 1
const HOSTS := &"fences"
## Another fence takes the plant of a lost one when it passes this close to the root ...
const TAKE_OVER_M := 0.35
## ... and faces the same way.
const TAKE_OVER_DEG := 25.0
## Two roots of one side need this much room.
const APART_M := 0.25

var _rows := {} ## StringName -> row
var _kept: Array = [] ## rows this build can't read, written back as they are
var _said := {} ## id -> [status, key of the surface], as last announced
var _hosts: Object = null
var _revision := 0


func _enter_tree() -> void:
	SaveService.register_provider(KEY, self)
	ServiceLocator.register(KEY, self)


func _exit_tree() -> void:
	SaveService.unregister_provider(KEY, self)
	ServiceLocator.unregister(KEY, self)
	_listen_to(null)


# --- reads ----------------------------------------------------------------------


func get_revision() -> int:
	return _revision


func has_plant(id: StringName) -> bool:
	return _rows.has(id)


## Copies, in the order they were planted. An empty area means all.
func get_plants(area := Rect2()) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _ids():
		var host: Dictionary = _rows[id]["host"]
		if area == Rect2() or area.has_point(Vector2(host["x_m"], host["z_m"])):
			out.append((_rows[id] as Dictionary).duplicate(true))
	return out


func get_plant(id: StringName) -> Dictionary:
	return (_rows.get(id, {}) as Dictionary).duplicate(true)


## Where a plant stands now, as ClimberRules.locate(), or `pending` while its host may still come.
func spot_of(id: StringName) -> Dictionary:
	if not _rows.has(id):
		return {"status": ClimberRules.LOST, "key": "", "surface": {}, "root_m": Vector2.ZERO, "reason": ""}
	var hosts := _find_hosts()
	if hosts == null or SaveService.is_restoring():
		return {"status": ClimberRules.PENDING, "key": "", "surface": {}, "root_m": Vector2.ZERO, "reason": ""}
	var row: Dictionary = _rows[id]
	var own: Array = hosts.call(&"get_climb_surfaces", StringName(str(row["host"]["fence"])))
	if not own.is_empty():
		return ClimberRules.locate(row, own)
	var other := _in_its_place(row["host"], hosts)
	if other.is_empty():
		return ClimberRules.locate(row, [])
	var twin := row.duplicate(true)
	twin["host"] = ClimberRules.host_on(other["surface"], other["u"])
	var spot := ClimberRules.locate(twin, [other["surface"]])
	if spot["status"] == ClimberRules.OK:
		spot["status"] = ClimberRules.MOVED
		spot["reason"] = "It grows on the fence that was built in place of its own."
	return spot


## The surface a plant grows on, both sides of the fence, [] while it has none.
func surfaces_of(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var spot := spot_of(id)
	if not (spot["surface"] as Dictionary).is_empty():
		out.assign(_find_hosts().call(&"get_climb_surfaces", StringName(str(spot["surface"]["host"]["fence"]))))
	return out


func surfaces_near(area: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var hosts := _find_hosts()
	if hosts != null:
		out.assign(hosts.call(&"get_climb_surfaces_near", area))
	return out


## The plants without a place to grow: [{id, species, reason, x_m, z_m}].
func lost() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _ids():
		var spot := spot_of(id)
		if spot["status"] == ClimberRules.LOST:
			var row: Dictionary = _rows[id]
			out.append({"id": id, "species": row["species"], "reason": spot["reason"], "x_m": row["host"]["x_m"], "z_m": row["host"]["z_m"]})
	return out


# --- edits: each returns the command to commit, or null ---------------------------


func plant(species: String, host: Dictionary, look: Dictionary = {}) -> ClimberCommand:
	if species.is_empty() or str(host.get("kind", "")) != ClimberRules.FENCE or not ClimberRules.is_host(host):
		return null
	for id: StringName in _rows:
		var other: Dictionary = _rows[id]["host"]
		if ClimberRules.key_of(other) == ClimberRules.key_of(host) \
				and Vector2(other["x_m"], other["z_m"]).distance_to(Vector2(host["x_m"], host["z_m"])) < APART_M:
			_refuse("A climbing plant grows here already. Leave some room.", host)
			return null
	var id := Ids.next(&"climber")
	var row := ClimberRules.make(String(id), species, host, String(id).hash() & 0x7fffffff, look)
	var none: Array[Dictionary] = []
	return ClimberCommand.create(self, "Plant climber", none, [row], ClimberRules.ROOT_CENTS)


## The same plant with another look, pruning or place.
func change(row: Dictionary, label: String) -> ClimberCommand:
	var id := StringName(str(row.get("id", "")))
	if not _rows.has(id) or _rows[id] == row or not ClimberRules.is_usable(row):
		return null
	return ClimberCommand.create(self, label, [get_plant(id)], [row])


func remove(id: StringName) -> ClimberCommand:
	var none: Array[Dictionary] = []
	return ClimberCommand.create(self, "Remove climber", [get_plant(id)], none) if _rows.has(id) else null


# --- rows (ClimberCommand only) -----------------------------------------------------


## True while the store holds exactly `now` and nothing else under the ids of `then`.
func matches(now: Array[Dictionary], then: Array[Dictionary]) -> bool:
	var known := {}
	for row in now:
		known[str(row["id"])] = true
		if _rows.get(StringName(str(row["id"])), {}) != row:
			return false
	return then.all(func(row: Dictionary) -> bool: return known.has(str(row["id"])) or not _rows.has(StringName(str(row["id"]))))


func replace(old: Array[Dictionary], new: Array[Dictionary]) -> void:
	var ids := {}
	for row in old:
		_rows.erase(StringName(str(row["id"])))
		ids[StringName(str(row["id"]))] = true
	for row in new:
		_rows[StringName(str(row["id"]))] = row.duplicate(true)
		ids[StringName(str(row["id"]))] = true
	_tell(ids.keys())


# --- hosts ----------------------------------------------------------------------------


func _find_hosts() -> Object:
	var found: Object = ServiceLocator.get_service(HOSTS)
	if found != null and not found.has_method(&"get_climb_surfaces"):
		found = null
	_listen_to(found)
	return found


func _listen_to(next: Object) -> void:
	if is_same(next, _hosts) and (next == null or is_instance_valid(next)):
		return
	if is_instance_valid(_hosts) and _hosts.has_signal(&"supports_changed") and _hosts.is_connected(&"supports_changed", _supports_changed):
		_hosts.disconnect(&"supports_changed", _supports_changed)
	_hosts = next
	if next != null and next.has_signal(&"supports_changed"):
		next.connect(&"supports_changed", _supports_changed)


## The nearest surface that faces the same way and passes the root: {surface, u} or {}.
func _in_its_place(host: Dictionary, hosts: Object) -> Dictionary:
	var root := Vector2(host["x_m"], host["z_m"])
	var facing := Vector2.from_angle(deg_to_rad(float(host["facing_deg"])))
	var best := {}
	var nearest := TAKE_OVER_M
	for surface: Dictionary in hosts.call(&"get_climb_surfaces_near", Rect2(root, Vector2.ZERO).grow(TAKE_OVER_M)):
		for panel: Dictionary in ClimberRules.panels_of(surface):
			var frame: Transform3D = panel["frame"]
			if absf(rad_to_deg(Vector2(frame.basis.z.x, frame.basis.z.z).angle_to(facing))) > TAKE_OVER_DEG:
				continue
			var rect: Rect2 = panel["rect"]
			var along := Vector2(frame.basis.x.x, frame.basis.x.z)
			var u := clampf((root - Vector2(frame.origin.x, frame.origin.z)).dot(along) / along.length_squared(), rect.position.x, rect.end.x)
			var foot := frame * Vector3(u, 0.0, 0.0)
			var away := Vector2(foot.x, foot.z).distance_to(root)
			if away < nearest - 0.0001:
				nearest = away
				best = {"surface": surface, "u": u}
	return best


## Only the plants on these fences, and those that had no fence of their own.
func _supports_changed(fence_ids: Array) -> void:
	var named := {}
	for id: Variant in fence_ids:
		named[str(id)] = true
	var changed: Array = []
	var gone := 0
	for id: StringName in _rows:
		var was: Array = _said.get(id, [&"", ""])
		var touched: bool = named.has(str(_rows[id]["host"]["fence"])) or named.has(str(was[1]).get_slice(":", 1))
		if not touched and was[0] == ClimberRules.OK:
			continue
		var spot := spot_of(id)
		if touched or was != [spot["status"], spot["key"]]:
			changed.append(id)
			gone += int(spot["status"] == ClimberRules.LOST and was[0] in [ClimberRules.OK, ClimberRules.MOVED])
	if not changed.is_empty():
		_tell(changed)
	if gone > 0:
		EventBus.notice_posted.emit({"text": "A climbing plant lost its fence. It grows again when a fence stands there." if gone == 1
			else "%d climbing plants lost their fence. They grow again when a fence stands there." % gone, "severity": 0})


func _tell(ids: Array) -> void:
	_revision += 1
	for id: StringName in ids:
		if _rows.has(id):
			var spot := spot_of(id)
			_said[id] = [spot["status"], spot["key"]]
		else:
			_said.erase(id)
	plants_changed.emit(ids)


## The load is over: what still has no host now is lost.
func _settle() -> void:
	if not _rows.is_empty():
		_tell(_ids())


func _refuse(text: String, host: Dictionary) -> void:
	EventBus.notice_posted.emit({"text": text, "severity": 1,
		"focus": Vector3(host["x_m"], TerrainService.get_height_at(host["x_m"], host["z_m"]), host["z_m"])})


func _ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(_rows.keys())
	out.sort_custom(func(a: StringName, b: StringName) -> bool:
		var x := String(a)
		var y := String(b)
		return x.length() < y.length() if x.length() != y.length() else x < y)
	return out


# --- persistence (contract §5b) ---------------------------------------------------------


func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	var out: Array = []
	for id in _ids():
		out.append((_rows[id] as Dictionary).duplicate(true))
	out.append_array(_kept.duplicate(true))
	return {"plants": out}


func load_state(state: Dictionary) -> Error:
	var changed := {}
	for id: StringName in _rows:
		changed[id] = true
	_rows.clear()
	_kept.clear()
	_said.clear()
	var raw: Variant = state.get("plants", [])
	for row: Variant in raw if raw is Array else []:
		var id := StringName(str((row as Dictionary).get("id", ""))) if row is Dictionary else &""
		if id != &"":
			Ids.observe(id)
		if ClimberRules.is_usable(row) and row["host"]["kind"] == ClimberRules.FENCE and not _rows.has(id):
			_rows[id] = (row as Dictionary).duplicate(true)
			changed[id] = true
		else:
			_kept.append(row.duplicate(true) if row is Dictionary or row is Array else row)
	_tell(changed.keys())
	if is_inside_tree():
		_settle.call_deferred()
	return OK
