class_name GroundPuffs
extends Node3D
## BM10.2: a little dust, soil, gravel or leaves where something was built, planted or dug.
## Listens to PresentationService.feedback_posted and to nothing else; display only.
##
## Three particle nodes for everything. A particle is handed over once, when an event comes,
## and lives on the graphics card: no work per frame. None with reduced motion, fewer at low
## quality and with distance, none beyond FAR_M.

const MOVES := preload("res://systems/terrain/shaders/ground_puff.gdshader")
const FAR_M := 130.0
const LIMIT := 256
## Of one event, at full strength and close by.
const PER_EVENT := 36
## A held brush sends many small events.
const GAP_MS := 90

enum { DUST, CRUMBS, LEAVES }

## Word in a material id -> [colour, share of dust, of crumbs, of leaves].
const LOOKS := [
	["gravel", Color("b3aa9a"), 0.55, 0.8, 0.0],
	["sand", Color("cdbd9a"), 0.7, 0.5, 0.0],
	["dirt", Color("8f7f6b"), 0.6, 0.6, 0.0],
	["soil", Color("83745f"), 0.5, 0.8, 0.0],
	["flower", Color("83745f"), 0.12, 0.5, 0.35],
	["tree", Color("83745f"), 0.3, 0.6, 0.6],
	["shrub", Color("83745f"), 0.2, 0.5, 0.5],
	["vegetation", Color("83745f"), 0.1, 0.25, 0.9],
	["climb", Color("83745f"), 0.05, 0.3, 0.6],
	["picket", Color("92846f"), 0.35, 0.6, 0.0],
	["cedar", Color("9c8a74"), 0.35, 0.6, 0.0],
	["iron", Color("83745f"), 0.25, 0.6, 0.0],
	["boardwalk", Color("ab9a80"), 0.4, 0.4, 0.0],
	["brick", Color("a98f82"), 0.6, 0.5, 0.0],
	["glass", Color("ffffff"), 0.0, 0.0, 0.0],
	["paint", Color("ffffff"), 0.0, 0.0, 0.0],
]
const PLAIN := [&"", Color("b9b2a6"), 0.6, 0.35, 0.0]
const LEAF_TINTS := [Color("56753a"), Color("6d8a44"), Color("48662f")]
## These leave nothing in the air.
const SILENT_VERBS: Array[StringName] = [&"paint", &"window", &"door"]

## The builder's own stage has a world of its own: a second node there shows `builder` only.
var sources_only: Array[StringName] = []
var sources_never: Array[StringName] = [&"builder"]
## Particles handed over since the start, for tests.
var emitted := 0

var _nodes: Array[GPUParticles3D] = []
var _stage: Object = null
var _last_ms := {}
var _last_source: StringName = &""
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	name = "GroundPuffs"


func _ready() -> void:
	for kind in 3:
		var node := _particles(kind)
		_nodes.append(node)
		add_child(node)
	_stage = ServiceLocator.get_service(&"presentation")
	if _stage != null and _stage.has_signal(&"feedback_posted"):
		_stage.connect(&"feedback_posted", _on_feedback)


func _exit_tree() -> void:
	if is_instance_valid(_stage) and _stage.is_connected(&"feedback_posted", _on_feedback):
		_stage.disconnect(&"feedback_posted", _on_feedback)


func _on_feedback(event: Dictionary) -> void:
	var source := StringName(str(event.get("source", "")))
	if source in sources_never or (not sources_only.is_empty() and source not in sources_only):
		return
	match event.get("phase", &""):
		&"cancelled":
			if source == _last_source:
				clear()
		&"accepted", &"stroke":
			var now := Time.get_ticks_msec()
			if event["phase"] == &"stroke" and now - int(_last_ms.get(source, -GAP_MS)) < GAP_MS:
				return
			_last_ms[source] = now
			_last_source = source
			_show(event)


## Everything in the air is gone at once.
func clear() -> void:
	for node in _nodes:
		node.restart()
		node.emitting = false


## How many particles an event may have here and now.
func budget(at: Vector3, strength: float) -> int:
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	if environment != null and environment.is_reduced_motion():
		return 0
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var near := 1.0
	if camera != null:
		near = clampf(1.0 - camera.global_position.distance_to(at) / FAR_M, 0.0, 1.0)
	var share := 0.4 if environment != null and environment.get_quality() == &"low" else 1.0
	return roundi(PER_EVENT * near * share * lerpf(0.35, 1.0, clampf(strength, 0.0, 1.0)))


static func look_of(material: StringName) -> Array:
	var text := String(material).to_lower()
	for row: Array in LOOKS:
		if text.contains(row[0]):
			return row
	return PLAIN


func _show(event: Dictionary) -> void:
	if event.get("verb", &"") in SILENT_VERBS or event.get("nowhere", false):
		return
	var at: Vector3 = event["at"]
	var count := budget(at, float(event.get("strength", 0.5)))
	if count == 0:
		return
	var look := look_of(event.get("material", &""))
	var spots: PackedVector3Array = event.get("points", PackedVector3Array())
	var reach := clampf(float(event.get("reach_m", 0.35)), 0.1, 6.0)
	if spots.is_empty() and event.get("area") is AABB:
		spots = _edge_of(event["area"])
		reach = 0.2
	if spots.is_empty():
		spots = PackedVector3Array([at])
	else:
		count = mini(count * 2, 90)
	for kind in 3:
		var node := _nodes[kind]
		# The box that decides whether they are seen follows the latest event.
		node.global_position = at
		var many := roundi(count * float(look[2 + kind]))
		for i in many:
			var spot := spots[_rng.randi_range(0, spots.size() - 1)]
			var way := Vector2.from_angle(_rng.randf() * TAU)
			var off := way * reach * sqrt(_rng.randf())
			var tint: Color = look[1] if kind != LEAVES else LEAF_TINTS[_rng.randi_range(0, 2)]
			var tone := _rng.randf_range(0.82, 1.12)
			tint = Color(tint.r * tone, tint.g * tone, tint.b * tone, 1.0)
			var run := Vector3(way.x, 0.0, way.y) * _rng.randf_range(0.15, 0.7)
			run.y = [_rng.randf_range(0.15, 0.5), _rng.randf_range(0.9, 2.0), _rng.randf_range(0.6, 1.4)][kind]
			var pose := Transform3D(Basis.from_euler(Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * TAU).scaled(
				Vector3.ONE * _rng.randf_range(0.7, 1.3)), spot + Vector3(off.x, 0.06, off.y))
			node.emit_particle(pose, run, tint, Color(), GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_ROTATION_SCALE
				| GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_COLOR)
		emitted += many


## The foot of a box, all round: dust comes out where a wall meets the ground.
static func _edge_of(area: AABB) -> PackedVector3Array:
	var a := area.position
	var b := area.end
	var out := PackedVector3Array()
	for i in 6:
		var t := i / 5.0
		out.append_array([Vector3(lerpf(a.x, b.x, t), a.y, a.z), Vector3(lerpf(a.x, b.x, t), a.y, b.z),
			Vector3(a.x, a.y, lerpf(a.z, b.z, t)), Vector3(b.x, a.y, lerpf(a.z, b.z, t))])
	return out


func _particles(kind: int) -> GPUParticles3D:
	var node := GPUParticles3D.new()
	node.name = ["Dust", "Crumbs", "Leaves"][kind]
	node.amount = LIMIT
	node.lifetime = [1.1, 0.6, 1.3][kind]
	node.emitting = false
	node.local_coords = false
	node.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 30, 80))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var run := ShaderMaterial.new()
	run.shader = MOVES
	run.set_shader_parameter(&"pull", [Vector3(0.25, 0.05, 0.1), Vector3(0, -7.5, 0), Vector3(0.35, -1.6, 0.14)][kind])
	run.set_shader_parameter(&"drag", [0.9, 0.0, 1.0][kind])
	run.set_shader_parameter(&"soft", 1.0 if kind == DUST else 0.0)
	node.process_material = run
	# Lit like everything else, so that dust in a night view does not glow.
	var look := StandardMaterial3D.new()
	look.vertex_color_use_as_albedo = true
	look.vertex_color_is_srgb = true
	look.roughness = 1.0
	look.metallic_specular = 0.0
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	if kind == DUST:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * 1.0
		look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		look.billboard_keep_scale = true
		look.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
		var soft := GradientTexture2D.new()
		soft.width = 64
		soft.height = 64
		soft.fill = GradientTexture2D.FILL_RADIAL
		soft.fill_from = Vector2(0.5, 0.5)
		soft.fill_to = Vector2(0.5, 0.0)
		soft.gradient = Gradient.new()
		soft.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
		look.albedo_texture = soft
		quad.material = look
		node.draw_pass_1 = quad
	elif kind == CRUMBS:
		var grain := SphereMesh.new()
		grain.radius = 0.03
		grain.height = 0.05
		grain.radial_segments = 5
		grain.rings = 2
		grain.material = look
		node.draw_pass_1 = grain
	else:
		var leaf := PrismMesh.new()
		leaf.size = Vector3(0.05, 0.075, 0.004)
		leaf.material = look
		node.draw_pass_1 = leaf
	return node
