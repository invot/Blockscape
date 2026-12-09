class_name CrowdProjection
extends RefCounted
## Tier B slot table (P4.2): binds a Tier A agent index to one rendered instance
## and carries the visual walk state. Nothing here writes back — AgentTable stays
## the truth (skills/06 §1, §6).
##
## Index stability: a slot is reused from a free list, so 5 000 bind/unbind pairs
## never grow the table past the peak the camera ever needed.
##
## Motion: a Tier A step advances three game minutes, i.e. 243 m. The visual agent
## must not chase that jump, or the crowd would flick past at 486 m/s. It walks at
## its own 1.35 m/s toward a goal at most LEAD_DISTANCE_M ahead of it in the plan's
## direction, so the direction is the statistical tier's and the pace is human
## (skills/06 §4). A real sidewalk polyline replaces this in Wave 5.

const NO_AGENT := -1
const NO_SLOT := -1
const ARRIVE_EPSILON_M := 0.02
## Longest look-ahead a visible walker uses toward its Tier A plan position.
const LEAD_DISTANCE_M := 40.0
## One full four-frame cycle per this many metres walked (skills/06 §6).
const CYCLE_METERS := 1.4
const WALK_FRAMES := 4

var capacity: int = 0
## Bound agents. Tombstoned slots are free, not active.
var active_count: int = 0
## Highest slot ever handed out; the only number that could leak.
var high_water: int = 0

# --- per slot ---------------------------------------------------------------
var agent_index: PackedInt32Array = PackedInt32Array()
var variant: PackedByteArray = PackedByteArray()
var lod: PackedByteArray = PackedByteArray()
var instance_index: PackedInt32Array = PackedInt32Array()
var position: PackedVector2Array = PackedVector2Array()
var previous: PackedVector2Array = PackedVector2Array()
var target: PackedVector2Array = PackedVector2Array()
var ground_y: PackedFloat32Array = PackedFloat32Array()
var yaw: PackedFloat32Array = PackedFloat32Array()
var walk_speed: PackedFloat32Array = PackedFloat32Array()
var moved: PackedFloat32Array = PackedFloat32Array()
var walked: PackedFloat32Array = PackedFloat32Array()
## Shirt tint written to the MultiMesh instance colour on bind.
var tint: PackedColorArray = PackedColorArray()

## Agent index -> slot, or NO_SLOT. Sized by ensure_agent_space(), never by the
## slot capacity: a 6 000-agent table has 1 200 visible slots.
var _agent_slot: PackedInt32Array = PackedInt32Array()
var _free: PackedInt32Array = PackedInt32Array()
var _last_dt: float = 0.05


## Allocate a fresh slot layout. Destructive: every bound agent loses its slot.
func setup(new_capacity: int) -> void:
	capacity = maxi(new_capacity, 1)
	active_count = 0
	high_water = 0
	_free.clear()
	# Every agent loses its slot. Without this a second setup() keeps handing out
	# mappings into the previous layout: bind() sees an existing slot, does not
	# count it, and two agents end up moving one instance (P4.2.check.md B2).
	_agent_slot.clear()
	agent_index.resize(capacity)
	agent_index.fill(NO_AGENT)
	variant.resize(capacity)
	variant.fill(0)
	lod.resize(capacity)
	lod.fill(0)
	instance_index.resize(capacity)
	instance_index.fill(NO_SLOT)
	position.resize(capacity)
	position.fill(Vector2.ZERO)
	previous.resize(capacity)
	previous.fill(Vector2.ZERO)
	target.resize(capacity)
	target.fill(Vector2.ZERO)
	ground_y.resize(capacity)
	ground_y.fill(0.0)
	yaw.resize(capacity)
	yaw.fill(0.0)
	walk_speed.resize(capacity)
	walk_speed.fill(0.0)
	moved.resize(capacity)
	moved.fill(0.0)
	walked.resize(capacity)
	walked.fill(0.0)
	tint.resize(capacity)
	tint.fill(Color.WHITE)


## Make room for an agent index space of `agent_capacity`. Cheap when already big
## enough; the table's capacity only changes on configure().
func ensure_agent_space(agent_capacity: int) -> void:
	if agent_capacity <= _agent_slot.size():
		return
	var previous_size := _agent_slot.size()
	_agent_slot.resize(maxi(agent_capacity, 1))
	for index in range(previous_size, _agent_slot.size()):
		_agent_slot[index] = NO_SLOT


# --- binding ----------------------------------------------------------------

## Bind a Tier A agent to a slot, or return the slot it already owns. -1 when the
## projection is full. `seat` is the plan position the walker starts from.
func bind(
	agent: int, seat: Vector2, variant_value: int, speed_mps: float,
	tint_value: Color = Color.WHITE
) -> int:
	if agent < 0:
		return NO_SLOT
	ensure_agent_space(agent + 1)
	var existing := _agent_slot[agent]
	if existing != NO_SLOT:
		return existing
	var slot := _take_slot()
	if slot < 0:
		return NO_SLOT
	agent_index[slot] = agent
	variant[slot] = clampi(variant_value, 0, 255)
	lod[slot] = 0
	instance_index[slot] = NO_SLOT
	position[slot] = seat
	previous[slot] = seat
	target[slot] = seat
	ground_y[slot] = 0.0
	yaw[slot] = 0.0
	walk_speed[slot] = maxf(speed_mps, 0.0)
	moved[slot] = 0.0
	walked[slot] = 0.0
	tint[slot] = tint_value
	_agent_slot[agent] = slot
	active_count += 1
	return slot


func unbind(agent: int) -> bool:
	if agent < 0 or agent >= _agent_slot.size():
		return false
	var slot := _agent_slot[agent]
	if slot == NO_SLOT:
		return false
	return release_slot(slot)


## Release one slot by index, whatever agent it holds. The agent -> slot map is
## cleared only when it still points here, so a caller that sweeps by slot (a
## tombstoned Tier A row, or an index Tier A handed to a new citizen) can never
## orphan a mapping. P4.2.check.md B1.
func release_slot(slot: int) -> bool:
	if not is_slot_live(slot):
		return false
	var agent := agent_index[slot]
	if agent >= 0 and agent < _agent_slot.size() and _agent_slot[agent] == slot:
		_agent_slot[agent] = NO_SLOT
	agent_index[slot] = NO_AGENT
	instance_index[slot] = NO_SLOT
	position[slot] = Vector2.ZERO
	previous[slot] = Vector2.ZERO
	target[slot] = Vector2.ZERO
	moved[slot] = 0.0
	walked[slot] = 0.0
	_free.append(slot)
	active_count = maxi(active_count - 1, 0)
	return true


## The slot an agent owns, or NO_SLOT. O(1): the agent index is the array index.
func slot_of(agent: int) -> int:
	if agent < 0 or agent >= _agent_slot.size():
		return NO_SLOT
	return _agent_slot[agent]


func is_slot_live(slot: int) -> bool:
	return slot >= 0 and slot < capacity and agent_index[slot] != NO_AGENT


func _take_slot() -> int:
	if not _free.is_empty():
		var reused := _free[_free.size() - 1]
		_free.remove_at(_free.size() - 1)
		return reused
	if high_water >= capacity:
		return NO_SLOT
	var fresh := high_water
	high_water += 1
	return fresh


func get_free_count() -> int:
	return _free.size() + maxi(capacity - high_water, 0)


# --- motion -----------------------------------------------------------------

## Advance every bound walker by `dt` seconds of real time. `previous` is kept for
## the frame interpolation, so a standing agent still interpolates to itself.
## Returns how many walkers actually moved.
func advance(dt: float) -> int:
	_last_dt = maxf(dt, 0.0001)
	var moving := 0
	for slot in high_water:
		if agent_index[slot] == NO_AGENT:
			continue
		previous[slot] = position[slot]
		var plan := target[slot]
		var delta := plan - position[slot]
		var distance := delta.length()
		var goal := plan
		if distance > LEAD_DISTANCE_M:
			goal = position[slot] + delta / distance * LEAD_DISTANCE_M
		var toward := goal - position[slot]
		var step_length := toward.length()
		if step_length <= ARRIVE_EPSILON_M:
			moved[slot] = 0.0
			continue
		var step := minf(walk_speed[slot] * _last_dt, step_length)
		if step <= 0.0:
			moved[slot] = 0.0
			continue
		var direction := toward / step_length
		position[slot] += direction * step
		yaw[slot] = atan2(-direction.x, -direction.y)
		moved[slot] = step
		walked[slot] += step
		moving += 1
	return moving


## Metres per second actually covered in the last advance, not the nominal speed.
func velocity(slot: int) -> float:
	if not is_slot_live(slot):
		return 0.0
	return moved[slot] / _last_dt


## Walk-cycle frame 0..3, advanced by distance walked (skills/06 §6). The shader
## turns this into an atlas column, so no per-instance AnimationPlayer exists.
func frame_of(slot: int) -> int:
	if not is_slot_live(slot):
		return 0
	var frames_per_cycle := float(WALK_FRAMES)
	return int(walked[slot] / CYCLE_METERS * frames_per_cycle) % WALK_FRAMES
