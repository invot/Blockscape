class_name BottomBar
extends GlassPanel
## The bottom bar, docked full-width to the bottom edge (skill 07 §3): square
## corners, 4/12 padding. Height is the 32 px module row plus padding; the minimap
## alone rises out of the top edge (MiniMapModule).
##
## When the full row is wider than the slot (a 150 % UI scale lays the HUD out
## 1066 px wide), the mode buttons drop their labels and show icons with
## tooltips. fit_to_width() decides; HUDRoot calls it before it sizes the bar.

const HEIGHT := Tokens.MODE_HEIGHT + 2 * Tokens.BAR_PADDING_V
const PADDING_H := Tokens.BAR_PADDING_H
const PADDING_V := Tokens.BAR_PADDING_V

var _mini_map: MiniMapModule = null
var _modes: ModeSwitcherModule = null
var _vitals: VitalsModule = null
## The slot width from the last fit_to_width(), so a module that grows later (the
## map legend chip appearing) can refit the row. Zero until the first fit.
var _slot_width := 0.0


func _ready() -> void:
	super._ready()
	set_corner_radius(0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = HEIGHT
	_build()


func get_mini_map() -> MiniMapModule:
	return _mini_map


func get_mode_switcher() -> ModeSwitcherModule:
	return _modes


func get_vitals() -> VitalsModule:
	return _vitals


## Choose the full or the compact row for a slot `width` px wide. True when the
## compact row is in use.
func fit_to_width(width: float) -> bool:
	_slot_width = width
	if _modes == null:
		return false
	var compact := get_full_minimum_width() > width + 0.5
	if compact != _modes.is_compact():
		_modes.set_compact(compact)
		update_minimum_size()
	return compact


func is_compact() -> bool:
	return _modes != null and _modes.is_compact()


## The bar's minimum width with labelled mode buttons, and with icon-only ones,
## whichever is showing now.
func get_full_minimum_width() -> float:
	return _minimum_with_modes(_modes.get_full_width() if _modes != null else 0.0)


func get_compact_minimum_width() -> float:
	return _minimum_with_modes(_modes.get_compact_width() if _modes != null else 0.0)


func _minimum_with_modes(modes_width: float) -> float:
	var current := get_combined_minimum_size().x
	if _modes == null:
		return current
	return current - _modes.get_combined_minimum_size().x + modes_width


func _on_module_minimum_changed() -> void:
	if _slot_width > 0.0:
		fit_to_width(_slot_width)
		size.x = maxf(_slot_width, get_combined_minimum_size().x)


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

	# The modes sit on the left of the bar, right after the minimap that rises out
	# of the corner (user decision 2026-12-10). They are slotted into the map
	# module's row after its holder, so the map keeps its corner and the map
	# controls follow the modes.
	_modes = ModeSwitcherModule.new()
	_mini_map.add_child(_modes)
	_mini_map.move_child(_modes, 1)
	var before := _divider()
	_mini_map.add_child(before)
	_mini_map.move_child(before, 1)
	var after := _divider()
	_mini_map.add_child(after)
	_mini_map.move_child(after, 3)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	row.add_child(_divider())

	_vitals = VitalsModule.new()
	row.add_child(_vitals)
	# The legend chip widens the map module when an overlay turns on.
	_mini_map.minimum_size_changed.connect(_on_module_minimum_changed, CONNECT_DEFERRED)
	_vitals.minimum_size_changed.connect(_on_module_minimum_changed, CONNECT_DEFERRED)


func _divider() -> ColorRect:
	var divider := ColorRect.new()
	divider.color = Tokens.LINE_STRONG
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(1, 22)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return divider
