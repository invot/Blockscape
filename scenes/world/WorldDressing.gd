class_name WorldDressing
extends RefCounted
## Scenery that is not part of the playable district: the animated sky (clouds, sun,
## mountains) and the countryside that fades into the horizon past the fence. Main and the title
## screen both call apply(); nothing here takes input or saves.

const SKY_SHADER := preload("res://scenes/world/sky_clouds.gdshader")
const GROUND_SHADER := preload("res://scenes/world/outer_ground.gdshader")
## The countryside ring runs from just inside the fence to this distance.
const OUTER_HALF := 3600.0
const RING_NAME := "OuterGround"
const BANK_NAME := "Bank"
## At a waterfront the countryside lies lower than the district. The bank between them ends
## before the first trees, which stand 6 m out.
const BANK_WIDTH := 6.0
const BANK_STEP := 5.0
## The colour the far land, the mountain feet and the sky below the horizon share.
const HAZE_COLOR := Color(0.56, 0.68, 0.76)
## The haze is total this far out, inside the ring's own edge.
const HAZE_END := OUTER_HALF - 300.0


## Give `environment` the animated sky and a light distance fog that melts the far
## ground into the horizon. Ambient light keeps its configured colour source.
static func apply_sky(environment: Environment) -> void:
	if environment == null:
		return
	var material := ShaderMaterial.new()
	material.shader = SKY_SHADER
	material.set_shader_parameter("haze_color", HAZE_COLOR)
	var sky := Sky.new()
	sky.sky_material = material
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky = sky
	environment.background_mode = Environment.BG_SKY
	environment.fog_enabled = true
	environment.fog_light_color = HAZE_COLOR
	environment.fog_density = 0.00007
	environment.fog_sky_affect = 0.0
	environment.fog_aerial_perspective = 0.04


## A flat ring of countryside around the district: inner edge `inner_half` (the
## district half-size), outer edge OUTER_HALF. It sits a few centimetres under y=0
## so the district terrain always wins where they meet.
static func build_outer_ground(parent: Node3D, inner_half: float, depth: float = -0.06) -> MeshInstance3D:
	if parent == null:
		return null
	var existing := parent.get_node_or_null(RING_NAME) as MeshInstance3D
	if existing != null:
		return existing
	var mesh := ArrayMesh.new()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var inner := inner_half
	var outer := OUTER_HALF
	var ring := [
		[Vector2(-outer, -outer), Vector2(outer, -outer), Vector2(-inner, -inner), Vector2(inner, -inner)],
		[Vector2(outer, -outer), Vector2(outer, outer), Vector2(inner, -inner), Vector2(inner, inner)],
		[Vector2(outer, outer), Vector2(-outer, outer), Vector2(inner, inner), Vector2(-inner, inner)],
		[Vector2(-outer, outer), Vector2(-outer, -outer), Vector2(-inner, inner), Vector2(-inner, -inner)],
	]
	for quad in ring:
		var base := vertices.size()
		for corner in quad:
			var point: Vector2 = corner
			vertices.append(Vector3(point.x, depth, point.y))
			normals.append(Vector3.UP)
		# outer a, outer b, inner a, inner b: two triangles facing up (clockwise from above).
		# Wound the other way the land draws as back faces, lit from below: a dark hard edge
		# at the fence.
		indices.append_array(PackedInt32Array([base, base + 1, base + 2, base + 1, base + 3, base + 2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = GROUND_SHADER
	material.set_shader_parameter("haze_color", HAZE_COLOR)
	# The district itself stays clear; the fade begins a little way past its fence.
	material.set_shader_parameter("haze_start", maxf(inner_half + 200.0, 500.0))
	material.set_shader_parameter("haze_end", HAZE_END)
	var instance := MeshInstance3D.new()
	instance.name = RING_NAME
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


## A grassy slope from the edge of the district down to a lower ring, on the three land sides.
## `height_at` is asked for the ground along the edge, so the bank runs out at the shore.
static func build_bank(ring: MeshInstance3D, half: float, depth: float, height_at: Callable) -> void:
	if ring == null:
		return
	var old := ring.get_node_or_null(BANK_NAME)
	if old != null:
		ring.remove_child(old)
		old.queue_free()
	if depth > -0.5:
		return
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := ceili(half * 2.0 / BANK_STEP)
	# From the south-east corner north, west and south again: [edge point, way out].
	var line: Array[Array] = []
	for side: Array in [[Vector2(half, half), Vector2(half, -half), Vector2.RIGHT],
			[Vector2(half, -half), Vector2(-half, -half), Vector2.UP],
			[Vector2(-half, -half), Vector2(-half, half), Vector2.LEFT]]:
		for i in steps + 1:
			line.append([(side[0] as Vector2).lerp(side[1], float(i) / steps), side[2]])
	for i in line.size():
		var edge: Vector2 = line[i][0]
		var out: Vector2 = line[i][1]
		var top := maxf(depth, float(height_at.call(edge.x, edge.y)) - 0.02)
		var normal := Vector3(out.x * (top - depth), BANK_WIDTH, out.y * (top - depth)).normalized()
		var foot := edge + out * BANK_WIDTH
		tool.set_normal(normal)
		tool.add_vertex(Vector3(edge.x, top, edge.y))
		tool.set_normal(normal)
		tool.add_vertex(Vector3(foot.x, depth, foot.y))
		if i > 0:
			var a := (i - 1) * 2
			for index: int in [a, a + 2, a + 1, a + 1, a + 2, a + 3]:
				tool.add_index(index)
	var bank := MeshInstance3D.new()
	bank.name = BANK_NAME
	bank.mesh = tool.commit()
	bank.material_override = ring.material_override
	bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.add_child(bank)


## Give the countryside the district's own grass, so the land carries on past the fence.
## A colour the terrain leaves at its shader default (the meadow) is read from the shader.
static func match_grass(ring: MeshInstance3D, terrain: ShaderMaterial) -> void:
	if ring == null or terrain == null or terrain.shader == null:
		return
	var material := ring.material_override as ShaderMaterial
	if material == null:
		return
	for pair: Array in [["grass_a", &"grass_color"], ["grass_b", &"dry_grass_color"]]:
		var color: Variant = terrain.get_shader_parameter(pair[1])
		if color == null:
			color = RenderingServer.shader_get_parameter_default(terrain.shader.get_rid(), pair[1])
		if color != null:
			material.set_shader_parameter(pair[0], color)
