class_name CrowdRenderer
extends Node3D
## Tier B: the visible crowd (P4.2, skills/06 §6). Tier A is the truth; every
## drawn person is a projection of one live AgentTable row, bound while it is
## within VIEW_RADIUS of the camera and recycled the moment it leaves.
##
## Structure: one MultiMeshInstance3D per (variant x LOD) — 4 x 3 = 12 nodes, 12
## draw calls, no Node per citizen. Transform format 3D, `use_colors` for the
## shirt tint, `use_custom_data` for the walk frame.
##
## Instances: `instance_count` is the fixed per-bucket allocation and
## `visible_instance_count` is the active count. That split is deliberate — on
## 4.8-beta3 any assignment to `instance_count` reallocates the buffer and zeroes
## every transform (measured, see P4.2.report.md), so a renderer that resized it
## per frame would draw nothing but zero-scale instances. Unused instances are
## parked at y = -1000 in the allocation, never at zero scale, and they are also
## outside `visible_instance_count`.
##
## Distance: every distance in this file is measured on the ground plane — the
## camera's XZ position to the walker's XZ position — never the 3D eye-to-walker
## distance. `RTSCamera3D` starts at its 350 m elevation and 60° pitch, i.e. 404 m
## from its own focus point, so a true 3D 250 m radius would hide the whole crowd
## at the default zoom. The 60 / 140 / 250 m bands are visible-crowd radii
## (skills/06 §6), not a sphere around the eye; the disc is centred on the camera's
## ground point, so at maximum zoom the near half of the district is drawn.
##
## LOD: the band is decided per instance from that ground distance (60 / 140 /
## 250 m) with hysteresis, so a walker standing exactly on a boundary cannot
## flicker between buckets. `visibility_range` is set per LOD as an envelope only:
## the engine measures a MultiMeshInstance3D as one object, so an inner edge of
## 60 m would hide a whole LOD whenever its centre drifted inside 60 m. The LOD
## nodes ride the camera and their transforms are camera-local, which keeps the
## envelope from ever hiding an instance the per-instance band selected.
##
## Interpolation: `sample_now()` runs at 20 Hz (Tier B's rate) and `render_now()`
## runs in `_physics_process` with the fraction of the tick that has elapsed.

signal crowd_resampled(active_count: int)

const VARIANTS := CrowdMeshBuilder.VARIANT_COUNT
const LOD_COUNT := 3
const BUCKET_COUNT := VARIANTS * LOD_COUNT
## Outer edge of LOD0, LOD1 and the recycle radius, in metres (skills/06 §6).
const LOD_DISTANCES: Array[float] = [60.0, 140.0, 250.0]
## Dead band around each edge so a walker on a boundary cannot flicker.
const LOD_HYSTERESIS := 4.0
## The node-level visibility range is an envelope, not the LOD edge; see the
## class comment for why the inner edge cannot be used.
const VISIBILITY_STRADDLE := 32.0
const PARK_Y := -1000.0
const DEFAULT_MAX_VISIBLE := 1200
## Tier B samples at 20 Hz (skills/06 §3).
const TICK_INTERVAL := 0.05
const VIEW_RADIUS := 250.0
## Hysteresis for recycling: leaving costs 10 m more than entering.
const RELEASE_RADIUS := 260.0
## Ground height is re-sampled for one tenth of the walkers per tick: a walker at
## 1.35 m/s moves 6.75 cm per tick, so the heightmap cannot change faster than
## that, and 1 200 terrain calls per tick cost ~0.6 ms of the 2 ms budget.
const GROUND_INTERVAL_TICKS := 10
const MAX_CROWD_SPEED := 2.0
const YAW_STEPS := 64

const PARKED_LOCAL := Transform3D(Basis.IDENTITY, Vector3(0.0, PARK_Y, 0.0))

@export var max_visible: int = DEFAULT_MAX_VISIBLE
## False when a test or the preview drives sample_now()/render_now() itself.
@export var auto_update: bool = true

var _slots := CrowdProjection.new()
var _nodes: Array[MultiMeshInstance3D] = []
var _meshes: Array[MultiMesh] = []
var _bucket_slots: Array[PackedInt32Array] = []
var _rendered_slots: Array[PackedInt32Array] = []
var _moving: Array[PackedInt32Array] = []
var _shadow: Array[PackedVector3Array] = []
## Uniform scale of every transform this renderer wrote, so a test can prove the
## parked basis is a real basis and not a zero-scale instance (P4.2.check.md O7).
var _shadow_scale: Array[PackedFloat32Array] = []
var _used: PackedInt32Array = PackedInt32Array()
var _touched: PackedInt32Array = PackedInt32Array()
var _yaw_bases: Array[Basis] = []
## Agent id per slot, written on bind. A tombstoned index that Tier A hands to a
## new citizen must not keep the old slot (P4.2.check.md B1).
var _bound_id: PackedStringArray = PackedStringArray()
## 1 for a slot bound since the last render. A reused slot can land in the same
## bucket at the same index, so the bucket list alone cannot show render_now()
## that the transform under that index changed.
var _fresh: PackedByteArray = PackedByteArray()
## 1 for a slot that moved on the last sample. A walker that stops needs one
## last write so INSTANCE_CUSTOM.y reaches 0 and its stride shading fades.
var _was_moving: PackedByteArray = PackedByteArray()

var _service: Object = null
var _camera: Camera3D = null
## Where the LOD nodes and the instance transforms are measured from. Updated on
## the 20 Hz sample, never mid-frame, so a camera move cannot shift the crowd.
var _view_anchor := Vector3.ZERO
var _seconds_since_tick := TICK_INTERVAL
var _last_dt := TICK_INTERVAL
var _sample_tick := 0
var _sample_usec := 0
var _render_usec := 0
var _last_writes := 0
var _ready_for_use := false


func _ready() -> void:
	_ensure_yaw_bases()
	if auto_update and not EventBus.sim_tick.is_connected(_on_sim_tick):
		EventBus.sim_tick.connect(_on_sim_tick)
	set_physics_process(true)


func _exit_tree() -> void:
	if EventBus.sim_tick.is_connected(_on_sim_tick):
		EventBus.sim_tick.disconnect(_on_sim_tick)


## Build the 12 MultiMeshInstance3D nodes for `p_max_visible` simultaneous
## walkers. Safe to call again: the old nodes are freed first.
func setup(p_max_visible: int = DEFAULT_MAX_VISIBLE) -> void:
	_ensure_yaw_bases()
	max_visible = clampi(p_max_visible, 1, AgentTable.MAX_CAPACITY)
	_slots.setup(max_visible)
	_bound_id.resize(max_visible)
	_bound_id.fill("")
	_fresh.resize(max_visible)
	_fresh.fill(0)
	_was_moving.resize(max_visible)
	_was_moving.fill(0)
	_free_bucket_nodes()
	_build_bucket_nodes()
	_ready_for_use = true


func _ensure_yaw_bases() -> void:
	if not _yaw_bases.is_empty():
		return
	for step in YAW_STEPS:
		_yaw_bases.append(Basis(Vector3.UP, TAU * float(step) / float(YAW_STEPS)))


func set_service(service: Object) -> void:
	_service = service


func set_camera(camera: Camera3D) -> void:
	_camera = camera


# --- the 20 Hz sample -------------------------------------------------------

func _on_sim_tick(_tick: int) -> void:
	if not auto_update or not _ready_for_use:
		return
	_seconds_since_tick = 0.0
	sample_now(TICK_INTERVAL)
	render_now(0.0)


func _physics_process(delta: float) -> void:
	if not auto_update or not _ready_for_use:
		return
	if _seconds_since_tick >= TICK_INTERVAL:
		return
	_seconds_since_tick = minf(_seconds_since_tick + delta, TICK_INTERVAL)
	render_now(clampf(_seconds_since_tick / TICK_INTERVAL, 0.0, 1.0))


## Bind, move and bucket every visible agent. Returns the active count. The caller
## owns the 20 Hz cadence; the game gets it from EventBus.sim_tick.
func sample_now(delta: float = TICK_INTERVAL) -> int:
	if not _ready_for_use:
		return 0
	var started := Time.get_ticks_usec()
	_view_anchor = _view_position()
	# XZ only: the 60 / 140 / 250 m bands are ground distances (class comment).
	var view_xz := Vector2(_view_anchor.x, _view_anchor.z)
	var table := _current_table()
	if table == null:
		_release_all()
		_sample_usec = Time.get_ticks_usec() - started
		crowd_resampled.emit(0)
		return 0
	_last_dt = maxf(delta, 0.0001)
	_bind_pass(table, view_xz, _visible_budget())
	_slots.advance(delta)
	_sample_tick += 1
	_lod_pass(view_xz)
	_pack_pass()
	_sample_usec = Time.get_ticks_usec() - started
	crowd_resampled.emit(_slots.active_count)
	return _slots.active_count


## Write the interpolated transforms. `alpha` 0 = the sample before the last one,
## 1 = the newest. Only the moving walkers and the buckets whose contents changed
## are rewritten, so a standing crowd costs nothing at 60 fps.
func render_now(alpha: float = 1.0) -> void:
	if not _ready_for_use:
		return
	var started := Time.get_ticks_usec()
	_last_writes = 0
	var clamped := clampf(alpha, 0.0, 1.0)
	for bucket in BUCKET_COUNT:
		var mesh := _meshes[bucket]
		var node := _nodes[bucket]
		node.global_position = _view_anchor
		var count := _used[bucket]
		var current := _bucket_slots[bucket]
		if current != _rendered_slots[bucket]:
			for index in count:
				var slot := current[index]
				_write_instance(bucket, slot, index, clamped)
				mesh.set_instance_color(index, _slots.tint[slot])
				mesh.set_instance_custom_data(index, _custom_data(slot))
			for index in range(count, _touched[bucket]):
				mesh.set_instance_transform(index, PARKED_LOCAL)
				_shadow[bucket][index] = PARKED_LOCAL.origin
				_shadow_scale[bucket][index] = PARKED_LOCAL.basis.get_scale().x
			_touched[bucket] = count
			_rendered_slots[bucket] = current.duplicate()
			mesh.visible_instance_count = count
		else:
			for slot in _moving[bucket]:
				var index := _slots.instance_index[slot]
				if index < 0 or index >= count:
					continue
				_write_instance(bucket, slot, index, clamped)
				mesh.set_instance_custom_data(index, _custom_data(slot))
				# A reused slot can land at the same bucket index as its previous
				# occupant, and the instance colour is now the whole shirt colour.
				if slot < _fresh.size() and _fresh[slot] == 1:
					mesh.set_instance_color(index, _slots.tint[slot])
	# Every fresh slot was written by now, either by the full rewrite or by the
	# moving list that _pack_pass put it on.
	_fresh.fill(0)
	_render_usec = Time.get_ticks_usec() - started


func _park_all(bucket: int) -> void:
	var mesh := _meshes[bucket]
	mesh.instance_count = max_visible
	for index in max_visible:
		mesh.set_instance_transform(index, PARKED_LOCAL)
		_shadow[bucket][index] = PARKED_LOCAL.origin
		_shadow_scale[bucket][index] = PARKED_LOCAL.basis.get_scale().x
	_touched[bucket] = 0


# --- passes -----------------------------------------------------------------

func _bind_pass(table: AgentTable, view_xz: Vector2, budget: int) -> void:
	_slots.ensure_agent_space(table.capacity)
	_release_dead_slots(table)
	for agent in table.high_water:
		if table.alive[agent] == 0:
			continue
		var plan := Vector2(table.plan_x[agent], table.plan_z[agent])
		var slot := _slots.slot_of(agent)
		if slot != CrowdProjection.NO_SLOT:
			var visual := _slots.position[slot]
			var nearest := minf(plan.distance_to(view_xz), visual.distance_to(view_xz))
			if nearest > RELEASE_RADIUS:
				_slots.unbind(agent)
			else:
				_slots.target[slot] = plan
			continue
		if _slots.active_count >= budget:
			continue
		if plan.distance_to(view_xz) > VIEW_RADIUS:
			continue
		var variant := _variant_for(table, agent)
		var speed_mps := (
			ScheduleResolver.move_speed_mps(int(table.age_group[agent])) * _speed_jitter(agent)
		)
		var tint := CrowdMeshBuilder.shirt_color(variant, int(table.rng_state[agent]))
		var fresh := _slots.bind(agent, plan, variant, speed_mps, tint)
		if fresh != CrowdProjection.NO_SLOT:
			_slots.ground_y[fresh] = TerrainService.get_height_at(plan.x, plan.y)
			if fresh < _bound_id.size():
				_bound_id[fresh] = table.id[agent]
			if fresh < _fresh.size():
				_fresh[fresh] = 1
			if fresh < _was_moving.size():
				_was_moving[fresh] = 0

	# A scenario can lower its visible budget at runtime (ADR-007); the crowd then
	# sheds the highest slots until it fits again.
	if _slots.active_count <= budget:
		return
	for slot in range(_slots.high_water - 1, -1, -1):
		if _slots.active_count <= budget:
			break
		var doomed := _slots.agent_index[slot]
		if doomed != CrowdProjection.NO_AGENT:
			_slots.unbind(doomed)


## Tier A tombstones a row when its household leaves (SimService.remove_agent)
## and hands the freed index to the next citizen. Neither event reaches the
## projection, so the kill is swept here, by slot: without it a dead body keeps
## standing at its last goal and holds its instance forever, and a reused index
## inherits the ghost's slot (P4.2.check.md B1).
func _release_dead_slots(table: AgentTable) -> void:
	for slot in _slots.high_water:
		var agent := _slots.agent_index[slot]
		if agent == CrowdProjection.NO_AGENT:
			continue
		if not table.is_alive(agent):
			_slots.release_slot(slot)
			continue
		# The index is alive again but under a different id: Tier A reused it.
		if slot < _bound_id.size() and table.id[agent] != _bound_id[slot]:
			_slots.release_slot(slot)


func _lod_pass(view_xz: Vector2) -> void:
	for slot in _slots.high_water:
		if not _slots.is_slot_live(slot):
			continue
		var point := _slots.position[slot]
		# Ground distance, not the 3D eye-to-walker distance (class comment).
		var distance := point.distance_to(view_xz)
		var lod := int(_slots.lod[slot])
		for _stage in LOD_COUNT:
			if lod == 0 and distance > LOD_DISTANCES[0] + LOD_HYSTERESIS:
				lod = 1
			elif lod == 1 and distance < LOD_DISTANCES[0] - LOD_HYSTERESIS:
				lod = 0
			elif lod == 1 and distance > LOD_DISTANCES[1] + LOD_HYSTERESIS:
				lod = 2
			elif lod == 2 and distance < LOD_DISTANCES[1] - LOD_HYSTERESIS:
				lod = 1
			else:
				break
		_slots.lod[slot] = lod
		if _slots.moved[slot] > 0.0 and (_sample_tick + slot) % GROUND_INTERVAL_TICKS == 0:
			_slots.ground_y[slot] = TerrainService.get_height_at(point.x, point.y)


func _pack_pass() -> void:
	for bucket in BUCKET_COUNT:
		_bucket_slots[bucket].clear()
		_moving[bucket].clear()
		_used[bucket] = 0
	for slot in _slots.high_water:
		if not _slots.is_slot_live(slot):
			continue
		var bucket := int(_slots.variant[slot]) * LOD_COUNT + int(_slots.lod[slot])
		bucket = clampi(bucket, 0, BUCKET_COUNT - 1)
		var index := _used[bucket]
		_used[bucket] = index + 1
		_bucket_slots[bucket].append(slot)
		_slots.instance_index[slot] = index
		var moving := _slots.moved[slot] > 0.0
		var fresh := slot < _fresh.size() and _fresh[slot] == 1
		# A fresh slot is written even when it stands still: it may have reused an
		# index whose transform still holds the previous occupant's position. A slot
		# that just stopped is written once more so its speed reads 0.
		var settled := not moving and slot < _was_moving.size() and _was_moving[slot] == 1
		if moving or fresh or settled:
			_moving[bucket].append(slot)
		if slot < _was_moving.size():
			_was_moving[slot] = 1 if moving else 0


func _write_instance(bucket: int, slot: int, index: int, alpha: float) -> void:
	# The lerp is inline on purpose: a per-instance accessor is a script call, and
	# 1 200 of them measured 0.3 ms of the 2 ms budget (P4.2.report.md).
	var world := _slots.previous[slot].lerp(_slots.position[slot], alpha)
	var local := Vector3(
		world.x - _view_anchor.x,
		_slots.ground_y[slot] - _view_anchor.y,
		world.y - _view_anchor.z
	)
	var basis := Basis.IDENTITY
	if int(_slots.lod[slot]) < LOD_COUNT - 1:
		var step := posmod(int(roundf(_slots.yaw[slot] / TAU * float(YAW_STEPS))), YAW_STEPS)
		basis = _yaw_bases[step]
	_meshes[bucket].set_instance_transform(index, Transform3D(basis, local))
	_shadow[bucket][index] = local
	_shadow_scale[bucket][index] = basis.get_scale().x
	_last_writes += 1


## INSTANCE_CUSTOM.x = walk frame 0..3, .y = actual speed normalised, which
## crowd_body.gdshader reads as the stride strength (a standing walker is still). The columns
## are read directly on purpose: accessor calls cost ~0.9 ms per 1 200 instances
## (measured), which is half the advisory budget for nothing. `frame_of()` and
## `velocity()` stay the public definitions of the same formula for tests and UI.
func _custom_data(slot: int) -> Color:
	var frame := int(
		_slots.walked[slot] / CrowdProjection.CYCLE_METERS * float(CrowdProjection.WALK_FRAMES)
	) % CrowdProjection.WALK_FRAMES
	var speed := clampf(_slots.moved[slot] / _last_dt / MAX_CROWD_SPEED, 0.0, 1.0)
	return Color(float(frame), speed, 0.0, 0.0)


func _release_all() -> void:
	for slot in _slots.high_water:
		var agent := _slots.agent_index[slot]
		if agent != CrowdProjection.NO_AGENT:
			_slots.unbind(agent)
	_bound_id.fill("")
	_fresh.fill(0)
	_was_moving.fill(0)
	_pack_pass()


## The scenario's visible budget (ADR-007, skills/06 §1). SimService publishes it
## as get_visible_target(); a service without that accessor keeps the ceiling.
func _visible_budget() -> int:
	if _service == null or not is_instance_valid(_service):
		return max_visible
	if not _service.has_method("get_visible_target"):
		return max_visible
	return clampi(int(_service.call("get_visible_target")), 0, max_visible)


func _current_table() -> AgentTable:
	if _service == null or not is_instance_valid(_service):
		_service = ServiceLocator.get_service(&"sim")
	if _service == null or not _service.has_method("get_table"):
		return null
	var table: Variant = _service.call("get_table")
	if table is AgentTable:
		return table as AgentTable
	return null


## The camera's world position. Without a camera the district centre stands in for
## it, which keeps a headless scene test on the same code path.
func _view_position() -> Vector3:
	if _camera != null and is_instance_valid(_camera):
		return _camera.global_position
	var refs := WorldRefs.current
	if refs != null and refs.camera != null and is_instance_valid(refs.camera):
		_camera = refs.camera
		return _camera.global_position
	return Vector3.ZERO


func _variant_for(table: AgentTable, agent: int) -> int:
	return posmod(int(table.rng_state[agent]) + agent * 5, VARIANTS)


## ±10 % walk speed, stable per agent (skills/06 §4).
func _speed_jitter(agent: int) -> float:
	return 0.9 + 0.2 * float(posmod(agent * 37 + 11, 1000)) / 999.0


# --- nodes ------------------------------------------------------------------

func _free_bucket_nodes() -> void:
	for node in _nodes:
		if is_instance_valid(node):
			remove_child(node)
			node.free()
	_nodes.clear()
	_meshes.clear()
	_bucket_slots.clear()
	_rendered_slots.clear()
	_moving.clear()
	_shadow.clear()
	_shadow_scale.clear()


func _build_bucket_nodes() -> void:
	_used.resize(BUCKET_COUNT)
	_used.fill(0)
	_touched.resize(BUCKET_COUNT)
	_touched.fill(0)
	for bucket in BUCKET_COUNT:
		@warning_ignore("integer_division")
		var variant := bucket / LOD_COUNT
		var lod := bucket % LOD_COUNT
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_colors = true
		mesh.use_custom_data = true
		mesh.mesh = CrowdMeshBuilder.build_mesh(variant, lod)
		mesh.instance_count = max_visible
		mesh.visible_instance_count = 0
		var node := MultiMeshInstance3D.new()
		node.name = "Crowd_v%d_l%d" % [variant, lod]
		node.multimesh = mesh
		node.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod == 0
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		node.visibility_range_begin = 0.0
		node.visibility_range_end = LOD_DISTANCES[lod] + VISIBILITY_STRADDLE
		add_child(node)
		_nodes.append(node)
		_meshes.append(mesh)
		_bucket_slots.append(PackedInt32Array())
		_rendered_slots.append(PackedInt32Array())
		_moving.append(PackedInt32Array())
		var shadow := PackedVector3Array()
		shadow.resize(max_visible)
		shadow.fill(PARKED_LOCAL.origin)
		_shadow.append(shadow)
		var scale_shadow := PackedFloat32Array()
		scale_shadow.resize(max_visible)
		scale_shadow.fill(PARKED_LOCAL.basis.get_scale().x)
		_shadow_scale.append(scale_shadow)
		_park_all(bucket)


# --- reads ------------------------------------------------------------------

func get_active_count() -> int:
	return _slots.active_count


func get_max_visible() -> int:
	return max_visible


func get_bucket_count() -> int:
	return _nodes.size()


## Walkers drawn from this bucket. Equals `visible_instance_count`, the number of
## the fixed allocation that is actually drawn.
func get_instance_count(bucket: int) -> int:
	if bucket < 0 or bucket >= _used.size():
		return 0
	return _used[bucket]


func get_allocated_instance_count(bucket: int) -> int:
	if bucket < 0 or bucket >= _meshes.size():
		return 0
	return _meshes[bucket].instance_count


func get_bucket_node(bucket: int) -> MultiMeshInstance3D:
	if bucket < 0 or bucket >= _nodes.size():
		return null
	return _nodes[bucket]


func get_bucket_multimesh(bucket: int) -> MultiMesh:
	if bucket < 0 or bucket >= _meshes.size():
		return null
	return _meshes[bucket]


## The transform this renderer last wrote for one bucket instance, in the node's
## camera-local space. The dummy renderer used by `--headless` discards MultiMesh
## buffers, so this shadow is the only honest read in a gate test; windowed runs
## receive exactly these values.
func get_bucket_instance_origin(bucket: int, index: int) -> Vector3:
	if bucket < 0 or bucket >= _shadow.size():
		return Vector3.ZERO
	if index < 0 or index >= _shadow[bucket].size():
		return Vector3.ZERO
	return _shadow[bucket][index]


## Uniform scale of the transform this renderer last wrote for one bucket
## instance, from the same write shadow. A parked instance must read 1.0: a zero
## basis would be culled and would contradict "parked, never zero scale".
func get_bucket_instance_scale(bucket: int, index: int) -> float:
	if bucket < 0 or bucket >= _shadow_scale.size():
		return 0.0
	if index < 0 or index >= _shadow_scale[bucket].size():
		return 0.0
	return _shadow_scale[bucket][index]


func get_slot_of(agent: int) -> int:
	return _slots.slot_of(agent)


func get_bucket_of(agent: int) -> int:
	var slot := _slots.slot_of(agent)
	if slot == CrowdProjection.NO_SLOT:
		return -1
	return int(_slots.variant[slot]) * LOD_COUNT + int(_slots.lod[slot])


func get_lod_of(agent: int) -> int:
	var slot := _slots.slot_of(agent)
	if slot == CrowdProjection.NO_SLOT:
		return -1
	return int(_slots.lod[slot])


func get_instance_index_of(agent: int) -> int:
	var slot := _slots.slot_of(agent)
	if slot == CrowdProjection.NO_SLOT:
		return -1
	return _slots.instance_index[slot]


## World-space origin of the instance that currently draws `agent`, summed back
## from the camera-local transform. Vector3.ZERO when the agent is not visible.
func get_world_position_of(agent: int) -> Vector3:
	var bucket := get_bucket_of(agent)
	if bucket < 0:
		return Vector3.ZERO
	var index := get_instance_index_of(agent)
	if index < 0:
		return Vector3.ZERO
	return _nodes[bucket].global_position + _shadow[bucket][index]


func get_walk_frame_of(agent: int) -> int:
	var slot := _slots.slot_of(agent)
	if slot == CrowdProjection.NO_SLOT:
		return 0
	return _slots.frame_of(slot)


func get_walk_speed_of(agent: int) -> float:
	var slot := _slots.slot_of(agent)
	if slot == CrowdProjection.NO_SLOT:
		return 0.0
	return _slots.velocity(slot)


func get_allocated_slot_count() -> int:
	return _slots.high_water


func get_free_slot_count() -> int:
	return _slots.get_free_count()


func get_last_sample_usec() -> int:
	return _sample_usec


func get_last_render_usec() -> int:
	return _render_usec


func get_last_write_count() -> int:
	return _last_writes
