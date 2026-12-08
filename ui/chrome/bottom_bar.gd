class_name BottomBar
extends GlassPanel
## The floating bottom bar (skill 07 §1): min(1320, vw-40) wide, 20 px off the
## bottom, 12/18 padding, 16 gap, radius 26. Height is the 76 px module plus padding.

const HEIGHT := 100
const PADDING_H := Tokens.BAR_PADDING_H
const PADDING_V := Tokens.BAR_PADDING_V

var _mini_map: MiniMapModule = null
var _modes: ModeSwitcherModule = null
var _vitals: VitalsModule = null


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_BAR)
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = HEIGHT
	_build()


func get_mini_map() -> MiniMapModule:
	return _mini_map


func get_mode_switcher() -> ModeSwitcherModule:
	return _modes


func get_vitals() -> VitalsModule:
	return _vitals


func _build() -> void:
	if _mini_map != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", PADDING_H)
	margin.add_theme_constant_override("margin_right", PADDING_H)
	margin.add_theme_constant_override("margin_top", PADDING_V)
	margin.add_theme_constant_override("margin_bottom", PADDING_V)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", Tokens.BAR_GAP)
	margin.add_child(row)

	_mini_map = MiniMapModule.new()
	row.add_child(_mini_map)
	row.add_child(_divider())

	_modes = ModeSwitcherModule.new()
	row.add_child(_modes)
	row.add_child(_divider())

	_vitals = VitalsModule.new()
	row.add_child(_vitals)


func _divider() -> ColorRect:
	var divider := ColorRect.new()
	divider.color = Tokens.LINE_STRONG
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(1, 52)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return divider
