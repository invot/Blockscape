class_name CrowdPreview
extends Node3D
## Windowed dev harness for Tier B (P4.2). Nothing installs it: Main and
## AgentRoot never reference it. Run it by hand to see the crowd without a
## scenario, a road network or a saved city:
##
##   "$(bash scripts/godot.sh)" --path . res://systems/sim/tier_b/CrowdPreview.tscn
##
## It owns a real SimService with 1 200 agents on a synthetic grid, pauses
## GameClock so the statistical tier cannot overwrite the harness plans, and
## drives Tier B itself at 20 Hz with a per-frame interpolation. That is the
## acceptance run: 1 200 walkers, a 60 fps render, the LOD bands at 60/140/250 m.

const AGENT_COUNT := 1200
const ROWS := 10
const ROW_AGENTS := AGENT_COUNT / ROWS
const ROW_GAP_M := 20.0
const COLUMN_GAP_M := 2.0
const X_LIMIT_M := 120.0
const WALK_SPEED_MPS := 1.35
const SAMPLE_HZ := 20.0
const TICK_SECONDS := 1.0 / SAMPLE_HZ

var sim: SimService = null
var crowd: CrowdRenderer = null
var camera: Camera3D = null

var _agents: PackedInt32Array = PackedInt32Array()
var _plan_x: PackedFloat32Array = PackedFloat32Array()
var _row_z: PackedFloat32Array = PackedFloat32Array()
var _direction: PackedFloat32Array = PackedFloat32Array()
var _accumulator := 0.0


func _ready() -> void:
	GameClock.set_speed(0)
	_build_world()
	_spawn_city()
	_install_crowd()


func _process(delta: float) -> void:
	if crowd == null:
		return
	_advance_plans(delta)
	_accumulator += delta
	while _accumulator >= TICK_SECONDS:
		_accumulator -= TICK_SECONDS
		crowd.sample_now(TICK_SECONDS)
	crowd.render_now(clampf(_accumulator / TICK_SECONDS, 0.0, 1.0))


# --- world ------------------------------------------------------------------

func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52.0, -38.0, 0.0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 400.0
	add_child(sun)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.52, 0.66, 0.82)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.80, 0.90)
	environment.ambient_light_energy = 0.8
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)

	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(500.0, 500.0)
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = ground_mesh
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.34, 0.38, 0.33)
	ground.material_override = ground_material
	add_child(ground)

	var road_material := StandardMaterial3D.new()
	road_material.albedo_color = Color(0.19, 0.20, 0.21)
	road_material.roughness = 0.95
	for row in ROWS:
		_add_road(road_material, Vector3(0.0, 0.02, _row_center(row)), Vector3(300.0, 0.04, 6.0))
	for column in 7:
		var x := -120.0 + float(column) * 40.0
		_add_road(road_material, Vector3(x, 0.02, 0.0), Vector3(6.0, 0.04, 260.0))

	camera = Camera3D.new()
	camera.name = "PreviewCamera"
	camera.fov = 60.0
	camera.far = 800.0
	add_child(camera)
	# A 243 m reach from the far corner still fits the 250 m recycle radius, so
	# every walker is drawn, and the near row is close enough to read the body.
	camera.global_position = Vector3(0.0, 70.0, 110.0)
	camera.look_at(Vector3(0.0, 0.0, -10.0), Vector3.UP)
	if OS.get_cmdline_user_args().has("--closeup"):
		# Look down the grid: the near row is LOD0, the far rows are billboards, and
		# the 60 m and 140 m boundaries are both in frame.
		camera.global_position = Vector3(0.0, 6.0, 100.0)
		camera.look_at(Vector3(0.0, 1.0, -60.0), Vector3.UP)
	camera.make_current()


func _add_road(material: StandardMaterial3D, position: Vector3, size: Vector3) -> void:
	var box := BoxMesh.new()
	box.size = size
	var strip := MeshInstance3D.new()
	strip.mesh = box
	strip.material_override = material
	strip.position = position
	add_child(strip)


func _row_center(row: int) -> float:
	return float(row) * ROW_GAP_M - float(ROWS - 1) * ROW_GAP_M * 0.5


# --- population -------------------------------------------------------------

func _spawn_city() -> void:
	sim = SimService.new()
	sim.name = "PreviewSim"
	sim.configure(AGENT_COUNT, AGENT_COUNT)
	add_child(sim)

	var anchors := ParcelAnchors.new()
	for row in ROWS:
		anchors.add_parcel(Vector2(0.0, _row_center(row)), 256, 60.0, 1.0)
	sim.use_parcel_anchors(anchors)

	var table := sim.get_table()
	for index in AGENT_COUNT:
		@warning_ignore("integer_division")
		var row := index / ROW_AGENTS
		var column := index % ROW_AGENTS
		var x := float(column) * COLUMN_GAP_M - float(ROW_AGENTS - 1) * COLUMN_GAP_M * 0.5
		var z := _row_center(row)
		var household := sim.add_household(row, 1 + column % 4)
		var agent := sim.add_agent(
			household, row, (row + 1) % ROWS, ScheduleTable.AgeGroup.ADULT,
			1 + column % 4, 7000 + index
		)
		if agent < 0:
			continue
		_agents.append(agent)
		_plan_x.append(x)
		_row_z.append(z)
		_direction.append(-1.0 if row % 2 == 1 else 1.0)
		table.set_plan_position(agent, Vector2(x, z))


func _install_crowd() -> void:
	var packed := load("res://systems/sim/tier_b/TierBRoot.tscn") as PackedScene
	if packed == null:
		push_error("CrowdPreview: TierBRoot.tscn failed to load.")
		return
	var tier_b := packed.instantiate()
	add_child(tier_b)
	crowd = tier_b.get_crowd() if tier_b.has_method("get_crowd") else null
	if crowd == null:
		push_error("CrowdPreview: TierBRoot has no CrowdRenderer.")
		return
	crowd.auto_update = false
	crowd.set_camera(camera)


func _advance_plans(delta: float) -> void:
	if sim == null or delta <= 0.0:
		return
	var table := sim.get_table()
	if table == null:
		return
	for index in _agents.size():
		var next := _plan_x[index] + _direction[index] * WALK_SPEED_MPS * delta
		if next > X_LIMIT_M:
			next = X_LIMIT_M
			_direction[index] = -1.0
		elif next < -X_LIMIT_M:
			next = -X_LIMIT_M
			_direction[index] = 1.0
		_plan_x[index] = next
		table.set_plan_position(_agents[index], Vector2(next, _row_z[index]))
