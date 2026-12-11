class_name FinishSwatch
extends ColorRect
## A procedural thumbnail of one wall finish for a catalog tile (lane H).
##
## The row's `swatch` (CreatorCatalog.swatch_of) names a colour, a trim colour, a
## pattern and its module size in metres; finish_swatch.gdshader draws it on the
## GPU, so a tab of finishes costs no image baking and stays crisp at any UI
## scale. Every swatch shows the same metres of wall, so the scale of a brick
## against a panel is honest. An unknown pattern draws flat in the finish colour.

const SHADER := preload("res://ui/building_creator/finish_swatch.gdshader")

## Pattern ids from the facade catalog, in the shader's index order. Append only:
## the index is the shader's `pattern` uniform.
const PATTERNS: Array[StringName] = [
	&"flat",
	&"troweled",
	&"dashed",
	&"lap",
	&"batten",
	&"running_bond",
	&"stack_bond",
	&"planks",
	&"panel_joint",
	&"corrugation",
	&"unitised_grid",
]

## Metres of wall shown across the swatch width.
const EXTENT_M := 1.0
const RADIUS := 7.0

var _swatch: Dictionary = {}
var _material: ShaderMaterial = null


func _init() -> void:
	color = Color.WHITE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter("extent_m", EXTENT_M)
	_material.set_shader_parameter("radius_px", RADIUS)
	material = _material


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_material.set_shader_parameter("rect_px", size)


## The shader index for a catalog pattern id; unknown ids draw flat.
static func pattern_index(pattern: StringName) -> int:
	return maxi(PATTERNS.find(pattern), 0)


## `swatch` is a CreatorCatalog.swatch_of() dictionary.
func setup(swatch: Dictionary) -> void:
	_swatch = swatch.duplicate()
	var field: Color = _swatch.get("color", Color(0.8, 0.8, 0.8))
	_material.set_shader_parameter("pattern", pattern_index(StringName(str(_swatch.get("pattern", &"flat")))))
	_material.set_shader_parameter("field_color", field)
	_material.set_shader_parameter("trim_color", _swatch.get("trim", field.lightened(0.35)))
	_material.set_shader_parameter("scale_m", float(_swatch.get("scale_m", 1.0)))
	_material.set_shader_parameter("metallic", float(_swatch.get("metallic", 0.0)))
	_material.set_shader_parameter("roughness", float(_swatch.get("roughness", 0.8)))
	_material.set_shader_parameter("rect_px", size)


func get_swatch() -> Dictionary:
	return _swatch.duplicate()


## The pattern the shader is drawing right now, so a test can assert it.
func get_pattern_index() -> int:
	return int(_material.get_shader_parameter("pattern"))


func get_field_color() -> Color:
	return _material.get_shader_parameter("field_color") as Color


func get_trim_color() -> Color:
	return _material.get_shader_parameter("trim_color") as Color
