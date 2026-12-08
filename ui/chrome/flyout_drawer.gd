class_name FlyoutDrawer
extends GlassPanel
## The single data-driven drawer (skill 07 §6): a tab is a list of ToolTile,
## SettingCard or ConfigRow entries described by data. Adding a tool is a data edit,
## never a drawer edit. No system imports live here.

signal config_requested(id: StringName, title: String)

const HEIGHT := 250
const RISE_OFFSET := Vector2(0, 10)
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")

var _tabs: Array = []
var _active_index := 0
var _query := ""
var _rows: Array[Dictionary] = []
var _open := false
var _has_layout := false
var _target_position := Vector2.ZERO
var _transitioning := false
var _transition_t := 0.0
var _transition_from := Vector2.ZERO
var _alpha_from := 1.0

var _title: Label = null
var _header_icon: TextureRect = null
var _header_material: ShaderMaterial = null
var _search: SearchField = null
var _tab_row: HBoxContainer = null
var _tiles: ScrollRow = null
var _empty: Label = null


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.FLYOUT_RADIUS)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	if not _tabs.is_empty():
		_apply_tab()


func get_search_field() -> SearchField:
	return _search


func get_tab_count() -> int:
	return _tabs.size()


func get_active_tab_index() -> int:
	return _active_index


func get_active_tab_id() -> StringName:
	if _tabs.is_empty():
		return &""
	return StringName(str((_tabs[_active_index] as Dictionary).get("id", "")))


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_visible_row_count() -> int:
	var count := 0
	for entry in _rows:
		if (entry["control"] as Control).visible:
			count += 1
	return count


func get_row_count() -> int:
	return _rows.size()


func is_empty_state_visible() -> bool:
	return _empty != null and _empty.visible


func get_empty_text() -> String:
	return _empty.text if _empty != null else ""


## Replace the tab schema. Safe before _ready: the schema is applied on entry.
func set_tabs(tabs: Array) -> void:
	_tabs = tabs.duplicate(true)
	_active_index = 0
	_query = ""
	if _search != null and _search.get_line_edit() != null:
		_search.get_line_edit().text = ""
	if _tab_row == null:
		return
	for child in _tab_row.get_children():
		child.free()
	for i in _tabs.size():
		var tab: Dictionary = _tabs[i]
		var button := Button.new()
		button.text = String(tab.get("label", "Tab %d" % (i + 1)))
		button.theme_type_variation = &"PillButton"
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_on_tab_pressed.bind(i))
		_tab_row.add_child(button)
	_apply_tab()


func open_with(mode: StringName) -> void:
	if _title == null:
		return
	_title.text = mode_label(mode)
	_header_icon.texture = Icons.get_icon(mode_icon(mode))
	set_tabs(default_tabs_for_mode(mode))
	visible = true
	var was_open := _open
	_open = true
	if _has_layout and not was_open:
		_animate_in()
	elif not _transitioning:
		# First open (no layout yet) and content swaps while already open: no
		# slide, because the drawer has no correct slot to rise from.
		modulate.a = 1.0


## 160 ms fade + 10 px rise (skill 07 §1). The logical state flips at once so
## mode switching and tests do not wait on an animation frame. Stepped by
## _process rather than a Tween so a resize mid-rise retargets every frame and
## tests can advance it without waiting on wall-clock time.
func close() -> void:
	if not _open:
		return
	_open = false
	if not is_inside_tree():
		visible = false
		return
	_start_transition()


func is_open() -> bool:
	return _open


## HUDRoot owns the slot; the drawer owns the rise around it.
func set_target_position(value: Vector2) -> void:
	_has_layout = true
	_target_position = value
	if not _transitioning:
		position = value


func get_target_position() -> Vector2:
	return _target_position


## Step the open/close animation without waiting on frames (tests).
func advance_transition(delta: float) -> void:
	if _transitioning:
		_advance(delta)


## Jump to the end of the open/close animation (scene restore).
func finish_transition() -> void:
	_transitioning = false
	_transition_t = 1.0
	position = _target_position
	modulate.a = 1.0
	visible = _open


func _process(delta: float) -> void:
	if _transitioning:
		_advance(delta)


func _animate_in() -> void:
	visible = true
	if not _transitioning:
		# Start from the mock's pose; a reopen mid-close reverses from where it is.
		position = _target_position + RISE_OFFSET
		modulate.a = 0.0
	_start_transition()


func _start_transition() -> void:
	_transitioning = true
	_transition_t = 0.0
	_transition_from = position
	_alpha_from = modulate.a


func _advance(delta: float) -> void:
	var duration := maxf(Tokens.TRANSITION_FLYOUT, 0.001)
	_transition_t = minf(1.0, _transition_t + delta / duration)
	var eased := 1.0 - pow(1.0 - _transition_t, 3.0)
	var slot := _target_position if _open else _target_position + RISE_OFFSET
	position = _transition_from.lerp(slot, eased)
	modulate.a = lerpf(_alpha_from, 1.0 if _open else 0.0, eased)
	if _transition_t >= 1.0:
		_transitioning = false
		_on_transition_finished()


func _on_transition_finished() -> void:
	position = _target_position
	modulate.a = 1.0
	visible = _open


func clear_search() -> void:
	_query = ""
	if _search != null and _search.get_line_edit() != null:
		_search.get_line_edit().text = ""
	_apply_filter()


static func mode_label(mode: StringName) -> String:
	match mode:
		&"build":
			return "Build"
		&"data":
			return "Data"
		&"settings":
			return "Settings"
	return "Community"


static func mode_icon(mode: StringName) -> StringName:
	match mode:
		&"build":
			return &"ti-hammer"
		&"data":
			return &"ti-trending-up"
		&"settings":
			return &"ti-settings"
	return &"ti-users"


## Placeholder content for P0.4. Every mode is data; no system is imported.
static func default_tabs_for_mode(mode: StringName) -> Array:
	match mode:
		&"build":
			return [
				{
					"id": &"tools",
					"label": "Tools",
					"rows": [
						{"kind": &"tile", "id": &"roads", "label": "Roads", "icon": &"ti-road"},
						{"kind": &"tile", "id": &"zones", "label": "Zones", "icon": &"ti-map-pin"},
						{
							"kind": &"tile",
							"id": &"buildings",
							"label": "Buildings",
							"icon": &"ti-building-community",
						},
						{"kind": &"tile", "id": &"props", "label": "Props", "icon": &"ti-plant-2"},
						{"kind": &"tile", "id": &"lots", "label": "Lot tools", "icon": &"ti-crop"},
						{
							"kind": &"config",
							"id": &"road_profile",
							"title": "Road profile",
							"description": "Lanes, parking and median",
							"icon": &"ti-arrows-horizontal",
						},
					],
				},
				{
					"id": &"layers",
					"label": "Layers",
					"rows": [
						{"kind": &"tile", "id": &"grid", "label": "Grid", "icon": &"ti-aliasing"},
						{
							"kind": &"tile",
							"id": &"snapping",
							"label": "Snapping",
							"icon": &"ti-target-arrow",
						},
					],
				},
			]
		&"data":
			return [
				{
					"id": &"overlays",
					"label": "Overlays",
					"rows": [
						{
							"kind": &"tile",
							"id": &"noise",
							"label": "Noise",
							"icon": &"ti-wave-sine",
							"enabled": false,
						},
						{
							"kind": &"tile",
							"id": &"traffic",
							"label": "Traffic",
							"icon": &"ti-road",
							"enabled": false,
						},
						{
							"kind": &"tile",
							"id": &"safety",
							"label": "Safety",
							"icon": &"ti-shield-check",
							"enabled": false,
						},
						{
							"kind": &"tile",
							"id": &"education",
							"label": "Education",
							"icon": &"ti-school",
							"enabled": false,
						},
						{
							"kind": &"tile",
							"id": &"land_value",
							"label": "Land value",
							"icon": &"ti-cash",
							"enabled": false,
						},
					],
				},
			]
		&"settings":
			return [
				{
					"id": &"game",
					"label": "Game",
					"rows": [
						{
							"kind": &"card",
							"title": "Graphics",
							"description": "Quality preset",
							"control": "options",
							"options": ["Low", "Balanced", "High"],
						},
						{
							"kind": &"card",
							"title": "Sound",
							"description": "Ambient audio",
							"control": "check",
						},
						{
							"kind": &"config",
							"id": &"controls",
							"title": "Controls",
							"description": "Bindings and camera speed",
							"icon": &"ti-settings",
						},
					],
				},
			]
	return [
		{
			"id": &"district",
			"label": "District",
			"rows": [
				{"kind": &"tile", "id": &"housing", "label": "Housing", "icon": &"ti-home"},
				{"kind": &"tile", "id": &"parks", "label": "Parks", "icon": &"ti-trees"},
				{"kind": &"tile", "id": &"citizens", "label": "Citizens", "icon": &"ti-users"},
				{"kind": &"tile", "id": &"terrain", "label": "Terraform", "icon": &"ti-mountain"},
				{"kind": &"tile", "id": &"policies", "label": "Policies", "icon": &"ti-gavel"},
				{
					"kind": &"config",
					"id": &"local_laws",
					"title": "Local laws",
					"description": "Noise, setbacks and permits",
					"icon": &"ti-gavel",
				},
			],
		},
	]


func _build() -> void:
	if _title != null:
		return
	_tabs = [] if _tabs == null else _tabs
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	add_child(column)

	var head := MarginContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("margin_left", Tokens.FLYOUT_HEAD_PAD_H)
	head.add_theme_constant_override("margin_right", Tokens.FLYOUT_HEAD_PAD_H)
	head.add_theme_constant_override("margin_top", Tokens.FLYOUT_HEAD_PAD_TOP)
	head.add_theme_constant_override("margin_bottom", Tokens.FLYOUT_HEAD_PAD_BOTTOM)
	column.add_child(head)

	var head_row := HBoxContainer.new()
	head_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_row.add_theme_constant_override("separation", 10)
	head.add_child(head_row)

	_header_icon = TextureRect.new()
	_header_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_header_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_header_icon.custom_minimum_size = Vector2(18, 18)
	_header_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_material = ShaderMaterial.new()
	_header_material.shader = ICON_TINT
	_header_material.set_shader_parameter("tint", Tokens.BLUE_600)
	_header_icon.material = _header_material
	head_row.add_child(_header_icon)

	_title = Label.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_font_size_override("font_size", Tokens.FS_TITLE)
	_title.add_theme_color_override("font_color", Tokens.TEXT_900)
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_row.add_child(_title)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(spacer)

	_search = SearchField.new()
	head_row.add_child(_search)
	_search.custom_minimum_size = Vector2(Tokens.SEARCH_MAX_WIDTH, Tokens.SEARCH_HEIGHT)
	_search.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_search.changed.connect(_on_search_changed)

	var close_button := IconButton.new()
	head_row.add_child(close_button)
	close_button.custom_minimum_size = Vector2(Tokens.CLOSE_BUTTON_SIZE, Tokens.CLOSE_BUTTON_SIZE)
	close_button.setup(&"ti-x", "Close", 14.0)
	close_button.pressed.connect(close)

	var tabs_margin := MarginContainer.new()
	tabs_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tabs_margin.add_theme_constant_override("margin_left", Tokens.FLYOUT_HEAD_PAD_H)
	tabs_margin.add_theme_constant_override("margin_right", Tokens.FLYOUT_HEAD_PAD_H)
	tabs_margin.add_theme_constant_override("margin_top", Tokens.TAB_ROW_PAD_TOP)
	tabs_margin.add_theme_constant_override("margin_bottom", Tokens.TAB_ROW_PAD_BOTTOM)
	column.add_child(tabs_margin)

	_tab_row = HBoxContainer.new()
	_tab_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tab_row.add_theme_constant_override("separation", Tokens.TAB_GAP)
	tabs_margin.add_child(_tab_row)

	var content_margin := MarginContainer.new()
	content_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content_margin.add_theme_constant_override("margin_left", Tokens.CONTENT_ROW_PAD_H)
	content_margin.add_theme_constant_override("margin_right", Tokens.CONTENT_ROW_PAD_H)
	content_margin.add_theme_constant_override("margin_bottom", Tokens.CONTENT_ROW_PAD_BOTTOM)
	content_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(content_margin)

	var content_host := Control.new()
	content_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_margin.add_child(content_host)

	_tiles = ScrollRow.new()
	content_host.add_child(_tiles)
	_tiles.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_empty = Label.new()
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_empty.add_theme_color_override("font_color", Tokens.TEXT_500)
	_empty.visible = false
	content_host.add_child(_empty)


func _on_tab_pressed(index: int) -> void:
	_active_index = clampi(index, 0, maxi(_tabs.size() - 1, 0))
	_apply_tab()


func _apply_tab() -> void:
	if _tab_row == null:
		return
	for i in _tab_row.get_child_count():
		(_tab_row.get_child(i) as Button).set_pressed_no_signal(i == _active_index)
	var tab: Dictionary = {}
	if not _tabs.is_empty():
		tab = _tabs[clampi(_active_index, 0, _tabs.size() - 1)]
	_rebuild_rows(tab)
	_apply_filter()


func _rebuild_rows(tab: Dictionary) -> void:
	for entry in _rows:
		(entry["control"] as Control).free()
	_rows.clear()
	var items: Array[Control] = []
	for row in tab.get("rows", []):
		var control := _build_row(row)
		if control == null:
			continue
		items.append(control)
		_rows.append({"control": control, "text": _row_search_text(row)})
	_tiles.setup(items)


func _build_row(row: Dictionary) -> Control:
	var kind := StringName(str(row.get("kind", "tile")))
	match kind:
		&"tile":
			var tile := ToolTile.new()
			tile.setup(
				StringName(str(row.get("id", ""))),
				String(row.get("label", "")),
				StringName(str(row.get("icon", "ti-square")))
			)
			if not bool(row.get("enabled", true)):
				tile.modulate = Color(1, 1, 1, 0.45)
				tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.pressed.connect(_on_tile_pressed)
			return tile
		&"card":
			var card := SettingCard.new()
			card.setup(String(row.get("title", "")), String(row.get("description", "")), _build_control(row))
			return card
		&"config":
			var config := ConfigRow.new()
			config.setup(
				StringName(str(row.get("id", ""))),
				String(row.get("title", "")),
				String(row.get("description", "")),
				StringName(str(row.get("icon", "ti-pencil")))
			)
			config.pressed.connect(_on_config_pressed.bind(config))
			return config
	return null


func _build_control(row: Dictionary) -> Control:
	match String(row.get("control", "check")):
		"options":
			var option := OptionButton.new()
			for item in row.get("options", []):
				option.add_item(String(item))
			return option
		"slider":
			var slider := HSlider.new()
			slider.min_value = float(row.get("min", 0.0))
			slider.max_value = float(row.get("max", 1.0))
			slider.step = float(row.get("step", 0.05))
			slider.custom_minimum_size.x = 120
			return slider
	return CheckButton.new()


func _row_search_text(row: Dictionary) -> String:
	return "%s %s %s" % [
		String(row.get("label", "")),
		String(row.get("title", "")),
		String(row.get("description", "")),
	]


func _on_search_changed(text: String) -> void:
	_query = text.strip_edges().to_lower()
	_apply_filter()


func _apply_filter() -> void:
	if _empty == null:
		return
	var visible_count := 0
	for entry in _rows:
		var control := entry["control"] as Control
		var matches := _query.is_empty() or String(entry["text"]).to_lower().contains(_query)
		control.visible = matches
		if matches:
			visible_count += 1
	var empty := visible_count == 0
	_empty.visible = empty
	_tiles.visible = not empty
	if empty:
		_empty.text = (
			"Nothing here yet" if _rows.is_empty() else "No tools match “%s”" % _query
		)


func _on_tile_pressed(id: StringName) -> void:
	for entry in _rows:
		var tile := entry["control"] as ToolTile
		if tile != null:
			tile.set_selected(tile.id == id)


func _on_config_pressed(row: ConfigRow) -> void:
	config_requested.emit(row.row_id, row.title_text)
