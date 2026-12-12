class_name StatusPanel
extends GlassPanel
## The right block of the bottom panel (HUD v2 §1, §8.2), docked bottom-right: the
## five vital meters for the whole map, icons beneath, readings in the tooltips. The
## top-left corner faces the world; the other three touch the screen edges.

var _vitals: VitalsModule = null


func _ready() -> void:
	super._ready()
	set_corner_radii(Tokens.DOCK_RADIUS, 0, 0, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = Tokens.BOTTOM_PANEL_H
	_build()


func get_vitals() -> VitalsModule:
	return _vitals


func _build() -> void:
	if _vitals != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", Tokens.STATUS_PANEL_PAD_H)
	margin.add_theme_constant_override("margin_right", Tokens.STATUS_PANEL_PAD_H)
	margin.add_theme_constant_override("margin_top", Tokens.BOTTOM_PAD)
	margin.add_theme_constant_override("margin_bottom", Tokens.BOTTOM_PAD)
	add_child(margin)
	_vitals = VitalsModule.new()
	_vitals.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	margin.add_child(_vitals)
