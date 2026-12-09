class_name CrowdMeshBuilder
extends RefCounted
## Placeholder crowd art for Tier B (P4.2). Every mesh and every texture here is
## generated in code, so this lane never writes into `assets/` (skills/09 §6:
## greybox first, art arrives in P5.3).
##
## One mesh per (variant x LOD). LOD0/LOD1 are a CapsuleMesh body plus a BoxMesh
## head; LOD2 is a hand-built quad whose origin is the feet, so the billboard
## shader can turn it toward the camera without moving the agent.
##
## Animation is the skills/06 §6 recipe: a 4-frame atlas shifted per instance by
## INSTANCE_CUSTOM.x. The body atlas bobs a shading band (reads as a stride); the
## billboard atlas holds four person silhouettes with the legs out of phase.

const BODY_SHADER_PATH := "res://systems/sim/tier_b/crowd_body.gdshader"
const BILLBOARD_SHADER_PATH := "res://systems/sim/tier_b/crowd_billboard.gdshader"

const VARIANT_COUNT := 4
const FRAME_COUNT := 4

## Body proportions in metres, before the per-variant scale.
const BODY_HEIGHT_M := 1.30
const BODY_RADIUS_M := 0.26
const HEAD_SIZE_M := 0.32
const HEIGHT_SCALE: Array[float] = [1.0, 0.94, 1.06, 0.98]
const GIRTH_SCALE: Array[float] = [1.0, 1.08, 0.92, 1.04]

const BILLBOARD_WIDTH_M := 1.15
const BILLBOARD_HEIGHT_M := 1.72
const ATLAS_FRAME_PX := 16
const SILHOUETTE_FRAME_W := 32
const SILHOUETTE_FRAME_H := 48

const SHIRT_TINTS: Array[Color] = [
	Color(0.94, 0.94, 0.96, 1.0),
	Color(0.42, 0.58, 0.82, 1.0),
	Color(0.86, 0.52, 0.36, 1.0),
	Color(0.52, 0.72, 0.52, 1.0),
]

static var _leg_atlas: ImageTexture = null
static var _silhouette_atlas: ImageTexture = null
static var _materials: Dictionary = {} ## int (lod_page) -> ShaderMaterial


## The mesh for one (variant, LOD) pair. LOD2 is the billboard quad, which is the
## same for every variant: the shirt colour is the instance colour, not a material.
static func build_mesh(variant: int, lod: int) -> Mesh:
	var shaded_variant := clampi(variant, 0, VARIANT_COUNT - 1)
	if lod >= 2:
		return _build_billboard_mesh()
	return _build_body_mesh(shaded_variant, lod)


## Shirt colour for one agent: the variant palette, nudged by the agent's seed so
## a crowd never looks like four uniforms.
static func shirt_color(variant: int, seed_value: int) -> Color:
	var base := SHIRT_TINTS[clampi(variant, 0, SHIRT_TINTS.size() - 1)]
	var jitter := float(posmod(seed_value, 21) - 10) / 100.0
	return Color(
		clampf(base.r + jitter, 0.0, 1.0),
		clampf(base.g + jitter, 0.0, 1.0),
		clampf(base.b + jitter * 0.6, 0.0, 1.0),
		1.0
	)


# --- meshes -----------------------------------------------------------------

static func _build_body_mesh(variant: int, lod: int) -> ArrayMesh:
	var height := BODY_HEIGHT_M * HEIGHT_SCALE[variant]
	var radius := BODY_RADIUS_M * GIRTH_SCALE[variant]
	var body := CapsuleMesh.new()
	body.radius = radius
	body.height = maxf(height, radius * 2.05)
	body.radial_segments = 12 if lod == 0 else 6
	body.rings = 4 if lod == 0 else 2

	var head := BoxMesh.new()
	var head_size := HEAD_SIZE_M * HEIGHT_SCALE[variant]
	head.size = Vector3(head_size, head_size * 1.05, head_size)

	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	builder.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, body.height * 0.5, 0.0)))
	builder.append_from(
		head, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, body.height + head_size * 0.5, 0.0))
	)
	var merged := builder.commit()
	return _with_white_vertex_colors(merged, _body_material())


## Camera-facing quad with its origin at the feet, so the instance origin is the
## same for every LOD (the billboard shader turns the quad, not the node).
static func _build_billboard_mesh() -> ArrayMesh:
	var half_width := BILLBOARD_WIDTH_M * 0.5
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white := Color(1.0, 1.0, 1.0, 1.0)
	var corners: Array[Vector3] = [
		Vector3(-half_width, 0.0, 0.0),
		Vector3(half_width, 0.0, 0.0),
		Vector3(half_width, BILLBOARD_HEIGHT_M, 0.0),
		Vector3(-half_width, BILLBOARD_HEIGHT_M, 0.0),
	]
	# v = 0 is the top of the atlas image, and the quad grows upward from y = 0.
	var uvs: Array[Vector2] = [
		Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0),
	]
	var order: Array[int] = [0, 1, 2, 0, 2, 3]
	for index in order:
		builder.set_color(white)
		builder.set_normal(Vector3(0.0, 0.0, 1.0))
		builder.set_uv(uvs[index])
		builder.add_vertex(corners[index])
	var mesh := builder.commit()
	mesh.surface_set_material(0, _billboard_material())
	return mesh


## The MultiMesh colour path needs a COLOR attribute on the mesh; primitives carry
## none, and a shader reading COLOR from a missing attribute is undefined.
static func _with_white_vertex_colors(mesh: ArrayMesh, material: Material) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() == 0:
		return mesh
	var arrays := mesh.surface_get_arrays(0)
	var vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
	if vertices is PackedVector3Array:
		var colors := PackedColorArray()
		colors.resize((vertices as PackedVector3Array).size())
		colors.fill(Color(1.0, 1.0, 1.0, 1.0))
		arrays[Mesh.ARRAY_COLOR] = colors
	var rebuilt := ArrayMesh.new()
	rebuilt.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	rebuilt.surface_set_material(0, material)
	return rebuilt


# --- materials --------------------------------------------------------------

## One material per page, shared by all four variants: the shirt colour is the
## MultiMesh instance colour (O2, P4.2.check.md §5), so a per-variant material
## would differ only by its cache key.
static func _body_material() -> ShaderMaterial:
	var key := 0
	var cached: Variant = _materials.get(key)
	if cached is ShaderMaterial:
		return cached as ShaderMaterial
	var material := ShaderMaterial.new()
	material.shader = load(BODY_SHADER_PATH) as Shader
	material.set_shader_parameter("walk_atlas", leg_atlas())
	material.set_shader_parameter("frame_count", FRAME_COUNT)
	_materials[key] = material
	return material


static func _billboard_material() -> ShaderMaterial:
	var key := 100
	var cached: Variant = _materials.get(key)
	if cached is ShaderMaterial:
		return cached as ShaderMaterial
	var material := ShaderMaterial.new()
	material.shader = load(BILLBOARD_SHADER_PATH) as Shader
	material.set_shader_parameter("walk_atlas", silhouette_atlas())
	material.set_shader_parameter("frame_count", FRAME_COUNT)
	_materials[key] = material
	return material


# --- atlases ----------------------------------------------------------------

## Body atlas: four 16 x 16 frames of a shading band that bobs by row, which the
## body shader samples with a per-instance column offset.
static func leg_atlas() -> ImageTexture:
	if _leg_atlas != null:
		return _leg_atlas
	var bands: Array[int] = [6, 8, 6, 4]
	var image := Image.create(ATLAS_FRAME_PX * FRAME_COUNT, ATLAS_FRAME_PX, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 1.0, 1.0, 1.0))
	for frame in FRAME_COUNT:
		var top: int = bands[frame]
		for row in 5:
			var y := top + row
			if y < 0 or y >= ATLAS_FRAME_PX:
				continue
			var shade := 0.58 - float(abs(row - 2)) * 0.05
			for x in ATLAS_FRAME_PX:
				image.set_pixel(frame * ATLAS_FRAME_PX + x, y, Color(shade, shade, shade + 0.02, 1.0))
	var texture := ImageTexture.create_from_image(image)
	_leg_atlas = texture
	return texture


## Billboard atlas: four silhouettes, legs out of phase, transparent elsewhere.
## Mipmaps keep a 2 px figure at 250 m from shimmering.
static func silhouette_atlas() -> ImageTexture:
	if _silhouette_atlas != null:
		return _silhouette_atlas
	var width := SILHOUETTE_FRAME_W * FRAME_COUNT
	var height := SILHOUETTE_FRAME_H
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var body_color := Color(0.96, 0.96, 0.96, 1.0)
	var back_leg_color := Color(0.70, 0.70, 0.72, 1.0)
	var leg_offsets: Array[int] = [2, 0, -2, 0]
	for frame in FRAME_COUNT:
		var origin_x := frame * SILHOUETTE_FRAME_W
		_fill_disc(image, origin_x + 16, 9, 5.0, body_color)
		_fill_rect(image, origin_x + 10, 15, 12, 16, body_color)
		_fill_rect(image, origin_x + 7, 16, 3, 11, body_color)
		_fill_rect(image, origin_x + 22, 16, 3, 11, body_color)
		_fill_rect(image, origin_x + 12 + leg_offsets[frame], 30, 4, 17, back_leg_color)
		_fill_rect(image, origin_x + 17 - leg_offsets[frame], 30, 4, 17, body_color)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_silhouette_atlas = texture
	return texture


static func _fill_rect(image: Image, x0: int, y0: int, w: int, h: int, color: Color) -> void:
	for y in range(y0, y0 + h):
		if y < 0 or y >= image.get_height():
			continue
		for x in range(x0, x0 + w):
			if x < 0 or x >= image.get_width():
				continue
			image.set_pixel(x, y, color)


static func _fill_disc(image: Image, cx: int, cy: int, radius: float, color: Color) -> void:
	var limit := int(ceil(radius))
	for dy in range(-limit, limit + 1):
		for dx in range(-limit, limit + 1):
			if float(dx * dx + dy * dy) > radius * radius:
				continue
			var x := cx + dx
			var y := cy + dy
			if x < 0 or x >= image.get_width() or y < 0 or y >= image.get_height():
				continue
			image.set_pixel(x, y, color)
