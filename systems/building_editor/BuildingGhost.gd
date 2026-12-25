class_name BuildingGhost
extends Node3D
## Placement preview: the shell mesh with the shared tint shader plus a footprint
## outline 0.06 m above the pad. Valid = #3d72c4, invalid = #d1495b, alpha 0.42,
## fresnel rim (skills/05 §6). P2.1's GhostPreview reuses the same shader.

const SHADER_PATH := "res://systems/building_editor/ghost_preview.gdshader"
const VALID_COLOR := Color(0.239, 0.447, 0.769)
const INVALID_COLOR := Color(0.820, 0.286, 0.357)
## A wide, bright rim: the old 1.4 / 2.5 pair left a single lighter pixel at the
## default camera distance (FU5 F7). rim_alpha makes the edge read by opacity too.
const RIM_POWER := 1.35
const RIM_STRENGTH := 2.8
const RIM_ALPHA := 0.55

var _body: MeshInstance3D = null
var _site_source: ArrayMesh
var _site: MeshInstance3D
var _outline: MeshInstance3D = null
var _body_material: ShaderMaterial = null
var _outline_material: StandardMaterial3D = null
var _blueprint: BuildingBlueprint = null
var _registry: BuildingRegistry = null


func setup(
	parent: Node3D,
	blueprint: BuildingBlueprint,
	registry: BuildingRegistry = null
) -> void:
	if parent != null and get_parent() == null:
		parent.add_child(self)
	if _body != null:
		_registry = registry
		set_blueprint(blueprint)
		return
	_registry = registry
	_body = MeshInstance3D.new()
	_body.name = "Body"
	# A translucent preview must not throw a hard shadow onto the city.
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_body)
	_body_material = ShaderMaterial.new()
	var shader := load(SHADER_PATH) as Shader
	if shader != null:
		_body_material.shader = shader
		_body_material.set_shader_parameter("rim_power", RIM_POWER)
		_body_material.set_shader_parameter("rim_strength", RIM_STRENGTH)
		_body_material.set_shader_parameter("rim_alpha", RIM_ALPHA)
	_body.material_override = _body_material

	_outline = MeshInstance3D.new()
	_outline.name = "Footprint"
	_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_outline)
	_outline_material = StandardMaterial3D.new()
	_outline_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_outline_material.albedo_color = VALID_COLOR
	_outline_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# The footprint sits 0.06 m above the pad, so the translucent shell hid it at a
	# grazing 28° view. Draw it over the shell (and the city) instead of under it.
	_outline_material.no_depth_test = true
	_outline_material.render_priority = 10
	_outline.material_override = _outline_material

	set_blueprint(blueprint)


func set_blueprint(blueprint: BuildingBlueprint) -> void:
	_blueprint = blueprint
	if _body != null:
		if blueprint == null:
			_body.mesh = null
		elif _registry != null and is_instance_valid(_registry):
			_body.mesh = _registry.get_mesh_for(blueprint)
		else:
			_body.mesh = BuildingShellBuilder.build_mesh(blueprint)
	_site_source = ExteriorAssembly.site_mesh_for(blueprint)
	if _site_source != null:
		# Keep glyphs legible outside the shell tint only on authored sites.
		if _site == null:
			_site = MeshInstance3D.new()
			_site.name = "Site"
			_site.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_site)
		_site.mesh = _site_source
	elif _site != null:
		_site.free()
		_site = null
	if _outline != null:
		_outline.mesh = BuildingShellBuilder.build_footprint_lines(blueprint) if blueprint != null else null
	visible = blueprint != null


func update(placement: Dictionary) -> void:
	if _blueprint == null or _body == null:
		return
	var valid := bool(placement.get("valid", false))
	visible = true
	if _body_material != null:
		_body_material.set_shader_parameter("valid", valid)
	if _outline_material != null:
		_outline_material.albedo_color = VALID_COLOR if valid else INVALID_COLOR
	var xform: Transform3D = placement.get("transform", Transform3D.IDENTITY)
	transform = xform
	if _site_source != null:
		_site.mesh = SitePreview.at_grade(_site_source, xform)


func clear() -> void:
	visible = false
