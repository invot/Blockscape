class_name BottomBar
extends GlassPanel
## The left block of the bottom panel (HUD v2 §1, §8.2), docked bottom-left: the
## 140 px minimap and, right of it, the four modes as a vertical column. The panel
## is one height (Tokens.BOTTOM_PANEL_H); its square corners touch the screen edges
## and the top-right corner faces the world.
##
## The catalog area (the drawer) and the status block (StatusPanel, bottom-right)
## are separate panels, so with the drawer closed the space between them is world.

const HEIGHT := Tokens.BOTTOM_PANEL_H
const PADDING := Tokens.BOTTOM_PAD

var _mini_map: MiniMapModule = null
var _modes: ModeSwitcherModule = null


func _ready() -> void:
	super._ready()
	set_corner_radii(0, Tokens.DOCK_RADIUS, 0, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = HEIGHT
	_build()


func get_mini_map() -> MiniMapModule:
	return _mini_map


func get_mode_switcher() -> ModeSwitcherModule:
	return _modes


## The block's width: padding, map, gap, mode column, padding.
func get_block_width() -> float:
	return get_combined_minimum_size().x


## Keep enough room for the catalog and meters when UI scaling leaves
## fewer than 960 logical pixels. Compact modes still expose their labels.
func get_full_minimum_width() -> float:
	return 960.0


func fit_to_width(width: float) -> bool:
	var compact := width + 0.5 < get_full_minimum_width()
	if _modes != null and compact != _modes.is_compact():
		_modes.set_compact(compact)
		update_minimum_size()
	return compact


func is_compact() -> bool:
	return _modes != null and _modes.is_compact()


func _build() -> void:
	if _mini_map != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The glass panel's own stylebox already pads 4 px top and bottom; the margin
	# keeps the 140 px map inside the one panel height.
	var vertical := maxi(int((HEIGHT - Tokens.MAP_SIZE) / 2) - 4, 0)
	margin.add_theme_constant_override("margin_left", PADDING)
	margin.add_theme_constant_override("margin_right", PADDING)
	margin.add_theme_constant_override("margin_top", vertical)
	margin.add_theme_constant_override("margin_bottom", vertical)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", Tokens.BAR_GAP)
	margin.add_child(row)

	_mini_map = MiniMapModule.new()
	row.add_child(_mini_map)

	_modes = ModeSwitcherModule.new()
	row.add_child(_modes)
