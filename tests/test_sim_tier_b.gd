extends "res://tests/TestCase.gd"
## Lane S2 (P4.2) — the visible citizen tier, headless.
##
## Covers the P4.2 acceptance list: parking semantics (drawn count == active
## count, the unused allocation sits at y = -1000 with a non-zero basis), an LOD
## swap that leaves the agent's world position untouched, a moving agent that
## keeps its position at interpolation alpha 0.5, no slot or bucket leak over
## 5 000 recycles, the advisory 2 ms budget for 1 200 agents, plus the structure
## the prompt names (12 MultiMeshes, 3D transforms, instance colour, custom data,
## shadows off for LOD1/2) and the walked-distance walk cycle. Removals are
## covered too: a tombstoned agent releases its slot, an index Tier A reuses
## cannot inherit the ghost's slot, and a second setup() forgets the old map.
##
## Headless limits (skills/00 §2): the dummy renderer discards MultiMesh buffers,
## so instance transforms are read from the renderer's write shadow — the exact
## values it hands the MultiMesh. Everything visual is the windowed check.

const TIER_B_SCENE := "res://systems/sim/tier_b/TierBRoot.tscn"
const ADULT := ScheduleTable.AgeGroup.ADULT
const PARK_BUDGET_USEC := 2000


# --- parking ----------------------------------------------------------------

func test_parking_semantics_match_the_active_count() -> void:
	var service := _spawn_sim(64)
	var rig := _spawn_rig(service, 24, Vector3(0.0, 30.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var agents := _add_walkers(service, 18)

	check_eq(renderer.sample_now(), 18, "eighteen walkers are bound")
	renderer.render_now(1.0)
	check_eq(renderer.get_active_count(), agents.size(), "the active count is the drawn count")

	var drawn := 0
	for bucket in renderer.get_bucket_count():
		check_eq(
			renderer.get_allocated_instance_count(bucket), 24,
			"bucket %d keeps its fixed allocation" % bucket
		)
		var used := renderer.get_instance_count(bucket)
		drawn += used
		check_eq(
			renderer.get_bucket_multimesh(bucket).visible_instance_count, used,
			"bucket %d draws exactly its active count" % bucket
		)
		for index in used:
			check_almost(
				renderer.get_bucket_instance_scale(bucket, index), 1.0, 0.001,
				"bucket %d drawn instance %d keeps a unit basis" % [bucket, index]
			)
		for index in range(used, 24):
			check_almost(
				renderer.get_bucket_instance_origin(bucket, index).y,
				CrowdRenderer.PARK_Y,
				0.01,
				"bucket %d instance %d is parked at -1000" % [bucket, index]
			)
			# O7: the parking assert must not stop at the origin. A zero basis would
			# be culled and would read as "not parked" in any real renderer.
			check_true(
				renderer.get_bucket_instance_scale(bucket, index) > 0.0,
				"bucket %d parked instance %d keeps a non-zero basis" % [bucket, index]
			)
	check_eq(drawn, 18, "the twelve buckets together draw one instance per walker")

	# A shrink must park the tail it used to draw, not leave a stale body behind.
	var camera: Camera3D = rig["camera"]
	camera.global_position = Vector3(1200.0, 30.0, 0.0)
	check_eq(renderer.sample_now(), 0, "leaving the radius releases the whole crowd")
	renderer.render_now(1.0)
	for bucket in renderer.get_bucket_count():
		check_eq(renderer.get_instance_count(bucket), 0, "bucket %d draws nothing after the shrink" % bucket)
		for index in 24:
			check_almost(
				renderer.get_bucket_instance_origin(bucket, index).y, CrowdRenderer.PARK_Y,
				0.01, "bucket %d parked instance %d after the shrink" % [bucket, index]
			)
			check_true(
				renderer.get_bucket_instance_scale(bucket, index) > 0.0,
				"bucket %d instance %d keeps a non-zero basis after the shrink" % [bucket, index]
			)

	_free_rig(rig)
	service.free()


# --- LOD --------------------------------------------------------------------

func test_lod_swap_does_not_move_the_agent() -> void:
	var service := _spawn_sim(4)
	var seat := _seat(0)
	var rig := _spawn_rig(service, 8, Vector3(seat.x, 20.0, seat.y + 20.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var camera: Camera3D = rig["camera"]
	var agents := _add_walkers(service, 1)
	var agent := agents[0]

	renderer.sample_now()
	renderer.render_now(1.0)
	check_eq(renderer.get_lod_of(agent), 0, "28 m from the camera is LOD0")
	var near_position := renderer.get_world_position_of(agent)
	check_almost(near_position.x, _seat(0).x, 0.01, "the near instance sits on its plan x")
	check_almost(near_position.z, _seat(0).y, 0.01, "the near instance sits on its plan z")

	camera.global_position = Vector3(seat.x, 40.0, seat.y + 200.0)
	renderer.sample_now()
	renderer.render_now(1.0)
	check_eq(renderer.get_lod_of(agent), 2, "204 m from the camera is the billboard LOD")
	var far_position := renderer.get_world_position_of(agent)
	check_almost(far_position.x, near_position.x, 0.001, "the LOD swap keeps world x")
	check_almost(far_position.y, near_position.y, 0.001, "the LOD swap keeps world y")
	check_almost(far_position.z, near_position.z, 0.001, "the LOD swap keeps world z")
	check_ne(renderer.get_bucket_of(agent), -1, "the agent sits in a real bucket")

	camera.global_position = Vector3(seat.x, 12.0, seat.y + 8.0)
	renderer.sample_now()
	renderer.render_now(1.0)
	check_eq(renderer.get_lod_of(agent), 0, "walking back in returns to LOD0")
	var back_position := renderer.get_world_position_of(agent)
	check_almost(back_position.x, near_position.x, 0.001, "the second swap keeps world x")
	check_almost(back_position.z, near_position.z, 0.001, "the second swap keeps world z")

	_free_rig(rig)
	service.free()


## O6 (P4.2.check.md §5): the position invariant must hold for a MOVING agent at
## the interpolation alpha the renderer uses mid-tick, in the body bucket and in
## the billboard bucket. A standing agent proves nothing about the lerp.
func test_moving_agent_holds_its_position_at_half_alpha() -> void:
	var service := _spawn_sim(4)
	var seat := _seat(0)
	var rig := _spawn_rig(service, 4, Vector3(seat.x, 20.0, seat.y + 20.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var camera: Camera3D = rig["camera"]
	var agents := _add_walkers(service, 1)
	var agent := agents[0]
	renderer.sample_now()
	renderer.render_now(1.0)
	check_eq(renderer.get_lod_of(agent), 0, "the moving walker starts in the body bucket")

	# Two ticks on a 20 m plan: the second sample's previous position is the first
	# sample's position, so alpha 0.5 is exactly the midpoint of the two reads.
	service.get_table().set_plan_position(agent, seat + Vector2(20.0, 0.0))
	renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
	renderer.render_now(1.0)
	var first := renderer.get_world_position_of(agent)
	renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
	renderer.render_now(1.0)
	var second := renderer.get_world_position_of(agent)
	check_true(second.x - first.x > 0.005, "the walker moved between the two samples")

	renderer.render_now(0.0)
	check_almost(
		renderer.get_world_position_of(agent).x, first.x, 0.001,
		"alpha 0 draws the previous sample"
	)
	renderer.render_now(0.5)
	var midpoint := renderer.get_world_position_of(agent)
	check_almost(
		midpoint.x, (first.x + second.x) * 0.5, 0.001,
		"alpha 0.5 draws the midpoint of a moving walker"
	)
	check_almost(midpoint.z, first.z, 0.001, "a straight walk keeps its z at half alpha")
	check_true(
		midpoint.x > first.x + 0.001 and midpoint.x < second.x - 0.001,
		"half alpha is neither endpoint"
	)
	renderer.render_now(1.0)
	check_almost(
		renderer.get_world_position_of(agent).x, second.x, 0.001,
		"alpha 1 draws the newest sample"
	)

	# The billboard shader replaces the rotation with the camera basis and keeps
	# MODEL_MATRIX[3], so the same invariant must hold at 200 m.
	camera.global_position = Vector3(seat.x, 40.0, seat.y + 200.0)
	renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
	check_eq(renderer.get_lod_of(agent), 2, "204 m of ground distance is the billboard bucket")
	renderer.render_now(1.0)
	first = renderer.get_world_position_of(agent)
	renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
	renderer.render_now(1.0)
	second = renderer.get_world_position_of(agent)
	renderer.render_now(0.5)
	midpoint = renderer.get_world_position_of(agent)
	check_almost(
		midpoint.x, (first.x + second.x) * 0.5, 0.001,
		"the billboard keeps the midpoint at alpha 0.5"
	)
	check_almost(midpoint.z, first.z, 0.001, "the billboard keeps z at alpha 0.5")

	_free_rig(rig)
	service.free()


func test_lod_bands_have_hysteresis() -> void:
	var service := _spawn_sim(4)
	var seat := _seat(0)
	var rig := _spawn_rig(service, 4, Vector3(seat.x, 0.0, seat.y + 58.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var camera: Camera3D = rig["camera"]
	var agents := _add_walkers(service, 1)
	var agent := agents[0]

	renderer.sample_now()
	check_eq(renderer.get_lod_of(agent), 0, "58 m is LOD0")
	camera.global_position = Vector3(seat.x, 0.0, seat.y + 62.0)
	renderer.sample_now()
	check_eq(renderer.get_lod_of(agent), 0, "62 m stays LOD0 inside the dead band")
	camera.global_position = Vector3(seat.x, 0.0, seat.y + 66.0)
	renderer.sample_now()
	check_eq(renderer.get_lod_of(agent), 1, "66 m crosses into LOD1")
	camera.global_position = Vector3(seat.x, 0.0, seat.y + 58.0)
	renderer.sample_now()
	check_eq(renderer.get_lod_of(agent), 1, "58 m stays LOD1 inside the dead band")
	camera.global_position = Vector3(seat.x, 0.0, seat.y + 54.0)
	renderer.sample_now()
	check_eq(renderer.get_lod_of(agent), 0, "54 m crosses back into LOD0")
	camera.global_position = Vector3(seat.x, 0.0, seat.y + 142.0)
	renderer.sample_now()
	check_eq(renderer.get_lod_of(agent), 1, "142 m stays LOD1 inside the second dead band")
	camera.global_position = Vector3(seat.x, 0.0, seat.y + 146.0)
	renderer.sample_now()
	check_eq(renderer.get_lod_of(agent), 2, "146 m crosses into the billboard LOD")

	_free_rig(rig)
	service.free()


# --- recycling --------------------------------------------------------------

func test_recycling_does_not_leak_over_5000_swaps() -> void:
	var service := _spawn_sim(16)
	var rig := _spawn_rig(service, 16, Vector3(0.0, 10.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var camera: Camera3D = rig["camera"]
	var agents := _add_walkers(service, 16)
	check_eq(renderer.sample_now(), 16, "the whole fixture is visible at the start")

	var inside := Vector3(0.0, 10.0, 0.0)
	var outside := Vector3(1200.0, 10.0, 0.0)
	for cycle in 5000:
		camera.global_position = inside if cycle % 2 == 0 else outside
		renderer.sample_now(0.01)
		if cycle % 100 == 0:
			renderer.render_now(1.0)

	check_true(
		renderer.get_allocated_slot_count() <= 16,
		"5 000 bind/unbind pairs never grow the slot table"
	)
	check_true(renderer.get_active_count() <= 16, "the active count respects the cap")
	check_eq(
		renderer.get_free_slot_count() + renderer.get_active_count(), 16,
		"every slot is either bound or free"
	)
	var seen: Dictionary = {}
	var duplicates := 0
	for agent in agents:
		var slot := renderer.get_slot_of(agent)
		if slot < 0:
			continue
		if seen.has(slot):
			duplicates += 1
		seen[slot] = agent
	check_eq(duplicates, 0, "no two agents share a slot after 5 000 swaps")

	camera.global_position = inside
	renderer.sample_now(0.01)
	renderer.render_now(1.0)
	var rebound := 0
	for bucket in renderer.get_bucket_count():
		rebound += renderer.get_instance_count(bucket)
	check_eq(renderer.get_active_count(), 16, "the camera coming back rebinds all sixteen")
	check_eq(rebound, renderer.get_active_count(), "the rebound crowd fills exactly its buckets")

	_free_rig(rig)
	service.free()


func test_projection_slot_table_survives_5000_cycles() -> void:
	var projection := CrowdProjection.new()
	projection.setup(8)
	var slots: Array[int] = []
	for agent in 8:
		var slot := projection.bind(agent, Vector2(agent, agent), agent % 4, 1.35)
		check_true(slot >= 0, "agent %d gets a slot" % agent)
		slots.append(slot)
	check_eq(projection.high_water, 8, "eight slots are handed out")

	for cycle in 5000:
		var agent := cycle % 8
		check_true(projection.unbind(agent), "cycle %d: agent %d is released" % [cycle, agent])
		var replacement := projection.bind(agent, Vector2.ZERO, 0, 1.35)
		check_eq(replacement, slots[agent], "cycle %d: the freed slot comes back" % cycle)
	check_eq(projection.high_water, 8, "the table never grew past its peak")
	check_eq(projection.active_count, 8, "all eight agents are bound again")
	check_eq(projection.get_free_count(), 0, "no free slot leaked away")

	var unbind_all := 0
	for agent in 8:
		if projection.unbind(agent):
			unbind_all += 1
	check_eq(unbind_all, 8, "every agent unbinds cleanly")
	check_eq(projection.active_count, 0, "an empty projection has no active agents")
	check_eq(projection.get_free_count(), 8, "all eight slots are free again")


## B2 (P4.2.check.md §5): setup() is public and documented as safe to call again
## to change max_visible. The slot table must forget the old layout, or every agent
## keeps a mapping into it: bind() returns a slot it does not own, does not count
## it, and the crowd vanishes while two agents can move one instance.
func test_second_setup_drops_the_stale_slot_map() -> void:
	var projection := CrowdProjection.new()
	projection.setup(4)
	check_true(projection.bind(7, Vector2.ONE, 1, 1.35) >= 0, "the projection binds before the second setup")
	projection.setup(4)
	check_eq(projection.slot_of(7), CrowdProjection.NO_SLOT, "setup() clears the agent -> slot map")
	check_eq(projection.active_count, 0, "setup() clears the active count")
	var fresh := projection.bind(7, Vector2.ZERO, 1, 1.35)
	check_true(fresh >= 0, "the agent binds again after the second setup")
	check_eq(projection.active_count, 1, "the fresh bind is counted once")

	var service := _spawn_sim(8)
	var rig := _spawn_rig(service, 8, Vector3(0.0, 10.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var agents := _add_walkers(service, 4)
	check_eq(renderer.sample_now(), 4, "four walkers bind before the second setup")
	renderer.setup(8)
	for agent in agents:
		check_eq(
			renderer.get_slot_of(agent), CrowdProjection.NO_SLOT,
			"agent %d has no slot after setup() again" % agent
		)
	check_eq(renderer.sample_now(), 4, "the same four walkers rebind after the second setup")
	renderer.render_now(1.0)
	var seen: Dictionary = {}
	var drawn := 0
	for agent in agents:
		var slot := renderer.get_slot_of(agent)
		check_true(slot >= 0, "agent %d owns a slot again" % agent)
		check_eq(seen.has(slot), false, "agent %d does not share slot %d" % [agent, slot])
		seen[slot] = true
	for bucket in renderer.get_bucket_count():
		drawn += renderer.get_instance_count(bucket)
	check_eq(drawn, 4, "the rebind draws one instance per walker")

	_free_rig(rig)
	service.free()


func test_leaving_the_radius_recycles_the_agent() -> void:
	var service := _spawn_sim(8)
	var rig := _spawn_rig(service, 8, Vector3(0.0, 10.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var camera: Camera3D = rig["camera"]
	_add_walkers(service, 6)
	check_eq(renderer.sample_now(), 6, "six walkers are inside the radius")

	camera.global_position = Vector3(1000.0, 10.0, 0.0)
	check_eq(renderer.sample_now(), 0, "leaving the 250 m radius releases everyone")
	check_eq(renderer.get_allocated_slot_count(), 6, "the slots are kept, not thrown away")

	camera.global_position = Vector3(0.0, 10.0, 0.0)
	check_eq(renderer.sample_now(), 6, "returning rebinds the same crowd")
	check_eq(renderer.get_allocated_slot_count(), 6, "rebinding reuses the same slots")

	_free_rig(rig)
	service.free()


## B1 (P4.2.check.md §5): Tier A tombstones a row through SimService.remove_agent().
## Tier B must release the slot on the next sample, or the body stays drawn, holds
## the instance, and a reused index inherits the ghost's last rendered position.
func test_removed_agent_releases_its_slot() -> void:
	var service := _spawn_sim(8)
	var rig := _spawn_rig(service, 8, Vector3(0.0, 10.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var agents := _add_walkers(service, 4)
	check_eq(renderer.sample_now(), 4, "four walkers bind before the removal")
	renderer.render_now(1.0)
	var ghost := agents[0]
	var ghost_slot := renderer.get_slot_of(ghost)
	check_true(ghost_slot >= 0, "the first walker owns a slot")
	var ghost_position := renderer.get_world_position_of(ghost)
	var free_before := renderer.get_free_slot_count()

	check_true(service.remove_agent(ghost), "Tier A tombstones the agent")
	check_eq(renderer.sample_now(), 3, "the dead walker is released on the next sample")
	renderer.render_now(1.0)
	check_eq(
		renderer.get_slot_of(ghost), CrowdProjection.NO_SLOT,
		"the dead agent no longer maps to a slot"
	)
	check_eq(renderer.get_free_slot_count(), free_before + 1, "its slot returns to the free list")
	var drawn := 0
	for bucket in renderer.get_bucket_count():
		drawn += renderer.get_instance_count(bucket)
	check_eq(drawn, 3, "the drawn count drops by one")
	var ghost_origin := Vector3(ghost_position.x, ghost_position.y, ghost_position.z)
	for bucket in renderer.get_bucket_count():
		var bucket_node := renderer.get_bucket_node(bucket)
		for index in renderer.get_instance_count(bucket):
			var world := bucket_node.global_position + renderer.get_bucket_instance_origin(bucket, index)
			check_true(
				world.distance_to(ghost_origin) > 1.0,
				"bucket %d instance %d does not stand on the dead agent" % [bucket, index]
			)

	# Tier A hands the tombstoned index straight back to the next citizen. That
	# citizen must get a slot at its own seat, not the ghost's last position.
	var table := service.get_table()
	var reused := table.add(0, 0, 1, ADULT, 1, 555, &"cit_reuse_probe")
	check_eq(reused, ghost, "Tier A reuses the tombstoned index")
	table.set_plan_position(reused, _seat(3))
	check_eq(renderer.sample_now(), 4, "the reused index binds a fresh body")
	renderer.render_now(1.0)
	check_true(renderer.get_slot_of(reused) >= 0, "the new citizen owns a slot")
	var reused_position := renderer.get_world_position_of(reused)
	check_almost(
		reused_position.x, _seat(3).x, 0.01,
		"the new citizen stands on its own x, not the ghost's"
	)
	check_almost(
		reused_position.z, _seat(3).y, 0.01,
		"the new citizen stands on its own z, not the ghost's"
	)

	_free_rig(rig)
	service.free()


## The same kill inside one sampling window: Tier A removes the row and hands the
## index to the next citizen before Tier B samples again. The dead branch cannot
## see that, so only the agent id can prove the slot is not the ghost's
## (P4.2.check.md B1).
func test_same_tick_reuse_releases_the_ghost_slot() -> void:
	var service := _spawn_sim(8)
	var rig := _spawn_rig(service, 8, Vector3(0.0, 10.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var agents := _add_walkers(service, 3)
	check_eq(renderer.sample_now(), 3, "three walkers bind before the swap")
	renderer.render_now(1.0)
	var ghost := agents[0]
	check_true(renderer.get_slot_of(ghost) >= 0, "the old citizen owns a slot")
	var ghost_position := renderer.get_world_position_of(ghost)

	check_true(service.remove_agent(ghost), "Tier A tombstones the agent")
	var table := service.get_table()
	var reused := table.add(0, 0, 1, ADULT, 1, 909, &"cit_same_tick")
	check_eq(reused, ghost, "the index is reused before the next sample")
	table.set_plan_position(reused, _seat(5))
	check_eq(renderer.sample_now(), 3, "the crowd keeps its three walkers")
	renderer.render_now(1.0)
	check_true(renderer.get_slot_of(reused) >= 0, "the new citizen owns a slot")
	var position := renderer.get_world_position_of(reused)
	check_almost(position.x, _seat(5).x, 0.01, "the same-tick reuse stands on its own x")
	check_almost(position.z, _seat(5).y, 0.01, "the same-tick reuse stands on its own z")
	check_true(
		position.distance_to(ghost_position) > 1.0,
		"the new citizen does not inherit the ghost's position"
	)

	_free_rig(rig)
	service.free()


func test_scenario_visible_budget_caps_the_crowd() -> void:
	var service := _spawn_sim(32)
	var rig := _spawn_rig(service, 32, Vector3(0.0, 10.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	_add_walkers(service, 10)
	check_eq(renderer.sample_now(), 10, "a wide budget binds every walker in view")

	service.configure(32, 4)
	check_eq(service.get_visible_target(), 4, "the scenario lowered the visible budget")
	check_eq(renderer.sample_now(), 4, "the crowd sheds walkers down to the scenario budget")
	renderer.render_now(1.0)
	var drawn := 0
	for bucket in renderer.get_bucket_count():
		drawn += renderer.get_instance_count(bucket)
	check_eq(drawn, 4, "the drawn instances follow the visible budget")

	service.configure(32, 10)
	check_eq(renderer.sample_now(), 10, "raising the budget rebinds the rest")

	_free_rig(rig)
	service.free()


## The metric the whole file depends on: ground distance from the camera, not the
## straight-line eye-to-walker distance. Pinned at the shipping camera's default
## elevation (RTSCamera3D: 350 m, 60 deg pitch), where a true 3D 250 m radius would
## hide every citizen on the map.
func test_crowd_is_visible_at_the_shipping_camera_elevation() -> void:
	var service := _spawn_sim(4)
	var eye := Vector3(0.0, 350.0, -202.0)
	var rig := _spawn_rig(service, 4, eye)
	var camera: Camera3D = rig["camera"]
	var renderer: CrowdRenderer = rig["renderer"]
	camera.look_at(Vector3.ZERO, Vector3.UP)
	var agents := _add_walkers(service, 1)
	var agent := agents[0]
	var seat := _seat(0)
	var ground := Vector2(seat.x - eye.x, seat.y - eye.z).length()
	var straight := eye.distance_to(Vector3(seat.x, 0.0, seat.y))
	check_almost(ground, 168.1, 1.0, "the walker is 168 m away on the ground")
	check_true(straight > 250.0, "the same walker is %.0f m away in a straight line" % straight)

	renderer.sample_now()
	check_eq(renderer.get_active_count(), 1, "the crowd is drawn at the default camera zoom")
	check_eq(renderer.get_lod_of(agent), 2, "168 m of ground distance is the billboard band")

	camera.global_position = Vector3(0.0, 350.0, 500.0)
	check_eq(renderer.sample_now(), 0, "548 m of ground distance recycles the walker")
	camera.global_position = eye
	check_eq(renderer.sample_now(), 1, "returning to the focus rebinds the walker")

	_free_rig(rig)
	service.free()


## sample_now() must re-fetch the table every tick: SimService swaps the front and
## back AgentTable on every step, and a cached table would freeze the crowd while
## every other assertion here still passed.
func test_crowd_follows_the_tier_a_buffer_swap() -> void:
	var service := _spawn_sim(8)
	var rig := _spawn_rig(service, 8, Vector3(0.0, 10.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	_add_walkers(service, 4)
	check_eq(renderer.sample_now(), 4, "four walkers bind before the step")
	var before := service.get_table()

	service.step_now(12 * 60, 30.0)
	check_true(service.get_table() != before, "a Tier A step swaps the front table")
	check_eq(renderer.sample_now(), 4, "the crowd stays bound across the swap")

	var household := service.add_household(0, 1)
	var extra := service.add_agent(household, 0, 1, ADULT, 1, 424242)
	check_true(extra >= 0, "a fifth agent is admitted after the step")
	service.get_table().set_plan_position(extra, _seat(4))
	check_eq(renderer.sample_now(), 5, "the renderer reads the new front table, not a cached one")

	_free_rig(rig)
	service.free()


# --- structure --------------------------------------------------------------

func test_bucket_structure_matches_the_contract() -> void:
	var rig := _spawn_rig(null, 8, Vector3.ZERO)
	var renderer: CrowdRenderer = rig["renderer"]
	check_eq(renderer.get_bucket_count(), 12, "4 variants x 3 LODs = 12 MultiMeshInstance3D")
	for bucket in renderer.get_bucket_count():
		var node := renderer.get_bucket_node(bucket)
		var mesh := renderer.get_bucket_multimesh(bucket)
		check_eq(mesh.transform_format, MultiMesh.TRANSFORM_3D, "bucket %d uses TRANSFORM_3D" % bucket)
		check_true(mesh.use_colors, "bucket %d tints per instance" % bucket)
		check_true(mesh.use_custom_data, "bucket %d carries INSTANCE_CUSTOM" % bucket)
		check_eq(mesh.instance_count, 8, "bucket %d allocates the visible budget" % bucket)
		check_eq(mesh.visible_instance_count, 0, "bucket %d starts with nothing drawn" % bucket)
		var lod := bucket % CrowdRenderer.LOD_COUNT
		check_eq(
			node.cast_shadow,
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod == 0
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"bucket %d shadow setting matches its LOD" % bucket
		)
		check_almost(node.visibility_range_begin, 0.0, 0.001, "bucket %d range has an open inner edge" % bucket)
		check_almost(
			node.visibility_range_end,
			CrowdRenderer.LOD_DISTANCES[lod] + CrowdRenderer.VISIBILITY_STRADDLE,
			0.001,
			"bucket %d range envelopes its LOD" % bucket
		)
		check_true(mesh.mesh != null, "bucket %d has a mesh" % bucket)
		if mesh.mesh == null or mesh.mesh.get_surface_count() == 0:
			continue
		var material := mesh.mesh.surface_get_material(0)
		check_true(material is ShaderMaterial, "bucket %d uses the crowd shader" % bucket)
		if material is ShaderMaterial:
			check_true((material as ShaderMaterial).shader != null, "bucket %d has a compiled shader" % bucket)

	check_almost(CrowdRenderer.LOD_DISTANCES[0], 60.0, 0.001, "LOD0 ends at 60 m")
	check_almost(CrowdRenderer.LOD_DISTANCES[1], 140.0, 0.001, "LOD1 ends at 140 m")
	check_almost(CrowdRenderer.LOD_DISTANCES[2], 250.0, 0.001, "the crowd stops at 250 m")
	check_true(CrowdRenderer.PARK_Y < -500.0, "parking is far below the district")

	_free_rig(rig)


func test_walk_cycle_frames_follow_the_actual_velocity() -> void:
	var service := _spawn_sim(4)
	var rig := _spawn_rig(service, 4, Vector3(0.0, 0.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	var agents := _add_walkers(service, 1)
	var agent := agents[0]

	# The first sample seats the walker on its plan position, so it stands still.
	renderer.sample_now()
	check_lt(renderer.get_walk_speed_of(agent), 0.5, "a walker starts slower than a sprint")

	# Then the statistical tier moves the plan, and the visible walker follows.
	var seat := _seat(0)
	service.get_table().set_plan_position(agent, seat + Vector2(20.0, 0.0))
	var frames: Dictionary = {}
	var speed_sum := 0.0
	for tick in 40:
		renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
		var frame := renderer.get_walk_frame_of(agent)
		check_true(frame >= 0 and frame < CrowdProjection.WALK_FRAMES, "frame %d is in range" % frame)
		frames[frame] = true
		speed_sum += renderer.get_walk_speed_of(agent)
	check_eq(frames.size(), 4, "distance walked visits all four walk-cycle frames")
	check_true(speed_sum / 40.0 > 1.0, "the walker keeps a human pace")
	check_true(speed_sum / 40.0 < 1.6, "the walker never exceeds 1.6 m/s")

	# Standing still must not advance the cycle: aim at the exact rendered position.
	renderer.render_now(1.0)
	var resting := renderer.get_world_position_of(agent)
	service.get_table().set_plan_position(agent, Vector2(resting.x, resting.z))
	for tick in 6:
		renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
	var parked_frame := renderer.get_walk_frame_of(agent)
	renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
	renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
	check_eq(renderer.get_walk_frame_of(agent), parked_frame, "a standing walker keeps its frame")

	_free_rig(rig)
	service.free()


func test_tier_b_root_installs_and_binds() -> void:
	var root := get_tree_root()
	check_true(root != null, "the SceneTree root exists")
	if root == null:
		return
	var service := _spawn_sim(8)
	var agents := _add_walkers(service, 4)
	var packed := load(TIER_B_SCENE) as PackedScene
	check_true(packed != null, "TierBRoot.tscn loads")
	if packed == null:
		service.free()
		return
	var tier_b := packed.instantiate() as TierBRoot
	check_true(tier_b != null, "the scene root is a TierBRoot")
	if tier_b == null:
		service.free()
		return
	root.add_child(tier_b)
	var crowd := tier_b.get_crowd()
	check_true(crowd != null, "TierBRoot owns a CrowdRenderer")
	if crowd != null:
		crowd.auto_update = false
		check_eq(crowd.get_bucket_count(), 12, "the root built twelve buckets")
		check_eq(crowd.get_max_visible(), CrowdRenderer.DEFAULT_MAX_VISIBLE, "the root uses the default budget")
		check_eq(crowd.sample_now(), agents.size(), "the root finds the &\"sim\" service and binds its agents")
	check_eq(tier_b.get_node_or_null(NodePath("Crowd")), crowd, "the crowd is the scene's Crowd child")
	tier_b.free()
	service.free()


func test_renderer_without_a_service_is_inert() -> void:
	var rig := _spawn_rig(null, 8, Vector3.ZERO)
	var renderer: CrowdRenderer = rig["renderer"]
	check_eq(renderer.sample_now(), 0, "no service means no crowd")
	renderer.render_now(1.0)
	for bucket in renderer.get_bucket_count():
		check_eq(renderer.get_instance_count(bucket), 0, "bucket %d draws nothing" % bucket)
	_free_rig(rig)


# --- budget (advisory, skills/08 §7) ----------------------------------------

func test_crowd_budget_for_1200_agents_is_advisory() -> void:
	var service := _spawn_sim(1200)
	var rig := _spawn_rig(service, 1200, Vector3(0.0, 60.0, 0.0))
	var renderer: CrowdRenderer = rig["renderer"]
	_add_walkers(service, 1200)
	var active := renderer.sample_now()
	check_eq(active, 1200, "all 1 200 agents fit inside the view radius")

	var sample_total := 0
	var sample_peak := 0
	for run in 5:
		renderer.sample_now(CrowdRenderer.TICK_INTERVAL)
		var usec := renderer.get_last_sample_usec()
		sample_total += usec
		sample_peak = maxi(sample_peak, usec)
	renderer.render_now(1.0)
	var render_usec := renderer.get_last_render_usec()
	var sample_average := sample_total / 5

	check_lt(float(sample_average), float(PARK_BUDGET_USEC) * 25.0, "the 20 Hz sample is not pathological")
	check_lt(float(render_usec), float(PARK_BUDGET_USEC) * 25.0, "the render pass is not pathological")
	check_true(renderer.get_last_write_count() > 0, "the render pass wrote instances")
	if sample_average > PARK_BUDGET_USEC:
		push_warning(
			"PERF tier_b sample: %d usec average, %d usec peak for 1 200 agents (budget %d usec)"
			% [sample_average, sample_peak, PARK_BUDGET_USEC]
		)
	if render_usec > PARK_BUDGET_USEC:
		push_warning(
			"PERF tier_b render: %d usec for 1 200 agents (budget %d usec)"
			% [render_usec, PARK_BUDGET_USEC]
		)

	_free_rig(rig)
	service.free()


# --- fixtures ---------------------------------------------------------------

## Four parcels around the origin, so every home and work target is a real anchor.
func _anchors() -> ParcelAnchors:
	var anchors := ParcelAnchors.new()
	anchors.add_parcel(Vector2(0.0, 0.0), 64, 60.0, 1.0)
	anchors.add_parcel(Vector2(40.0, 0.0), 64, 60.0, 1.0)
	anchors.add_parcel(Vector2(0.0, 40.0), 64, 60.0, 1.0)
	anchors.add_parcel(Vector2(-40.0, 0.0), 64, 60.0, 1.0)
	return anchors


## Compact 40 x N grid around the origin: 1 200 walkers still fit inside a 100 m
## radius, which is what the budget test needs.
func _seat(index_value: int) -> Vector2:
	var row := int(floor(float(index_value) / 40.0))
	return Vector2(float(index_value % 40) * 3.0 - 60.0, float(row) * 3.0 - 45.0)


func _spawn_sim(capacity: int) -> SimService:
	var service := SimService.new()
	service.name = "TestTierBSim"
	service.configure(capacity, capacity)
	var root := get_tree_root()
	if root != null:
		root.add_child(service)
	service.use_parcel_anchors(_anchors())
	return service


## A host Node3D with a camera and a hand-driven renderer. `service` may be null.
func _spawn_rig(service: SimService, visible: int, camera_position: Vector3) -> Dictionary:
	var root := get_tree_root()
	var host := Node3D.new()
	host.name = "TierBHost"
	if root != null:
		root.add_child(host)
	var camera := Camera3D.new()
	camera.name = "TierBCamera"
	host.add_child(camera)
	camera.global_position = camera_position
	var renderer := CrowdRenderer.new()
	renderer.name = "CrowdRenderer"
	renderer.auto_update = false
	host.add_child(renderer)
	renderer.setup(visible)
	renderer.set_service(service)
	renderer.set_camera(camera)
	return {"host": host, "camera": camera, "renderer": renderer}


func _free_rig(rig: Dictionary) -> void:
	var host: Variant = rig.get("host")
	if host is Node and is_instance_valid(host):
		(host as Node).free()


## Add `count` stationary adult walkers on the fixture seats. Returns the agent
## indices that were admitted.
func _add_walkers(service: SimService, count: int) -> Array[int]:
	var out: Array[int] = []
	if service == null:
		return out
	var saved_ids := Ids.snapshot()
	var table := service.get_table()
	for index_value in count:
		var home := index_value % 4
		var household := service.add_household(home, 1)
		var agent := service.add_agent(
			household, home, (home + 1) % 4, ADULT, 1, 1000 + index_value * 17
		)
		if agent < 0:
			continue
		table.set_plan_position(agent, _seat(index_value))
		out.append(agent)
	Ids.restore(saved_ids)
	return out
