class_name FlyoutDrawer
extends GlassPanel
## The single data-driven drawer (skill 07 §6). A tab is a list of rows described by
## data; the drawer knows five row kinds and no tools:
##   tile   ToolTile, optional schema opens the shared sheet, optional action reaches
##          the owning system through HUDRoot and EventBus.action_requested
##   card   SettingCard with one control or a column of action buttons
##   config ConfigRow that opens the shared sheet
##   stat   a SettingCard used as a label/value line (zone counts, areas, totals)
##   note   one quiet paragraph (empty states, "arrives with 0.2")
##   list   one compact column: optional caption, a strip of small pills
##          ("controls") and/or dense text rows ("items"), each an action id
##
## Content comes from FlyoutContent, which reads systems through WorldRead. Adding a
## tool is a data edit in ui/flyout/, never an edit here.
##
## HUD v2 (HV2.1, PROPOSAL §1, §8.3): a Sims-style column catalog inside the rect
## HUDRoot gives it. Left to right: the category column, the sub-category column (only
## when the category has subs), then the item area (search pill on top, the thumbnails
## below, scrolling sideways). The tree comes from `FlyoutContent.tree_for()` and is
## normalized by `CatalogTree`, so no level with one child and no repeated label is
## ever drawn. A disabled category's item area says why and offers its goto button.
## The legacy tab API maps onto it: a "tab" is a category, `get_active_tab_id()` the
## selected leaf (the sub when the category has subs).

signal config_requested(id: StringName, title: String, schema: Dictionary)
signal action_requested(id: StringName)
## A card control whose row carries an "id" changed: bool (check), int (options
## index) or float (slider). Rows without an id stay display-only; "current" seeds
## the control without emitting.
signal setting_changed(id: StringName, value: Variant)

## Header row (title, tabs, search) plus one content band. Small rows (tiles,
## stats, config rows) stack two to a column and list columns reflow sideways, so
## the band is two compact rows tall (user decision 2026-12-10: less white space).
const FitCard := preload("res://ui/flyout/fit_card.gd")
const HEADER_HEIGHT := Tokens.SEARCH_HEIGHT
const HEIGHT := (
	Tokens.FLYOUT_HEAD_PAD_TOP + HEADER_HEIGHT + Tokens.FLYOUT_HEAD_PAD_BOTTOM
	+ Tokens.CONTENT_BAND_H + Tokens.CONTENT_ROW_PAD_BOTTOM
)
## The bottom bar's minimap rises out of the bar into the drawer's bottom-left
## corner, so the content band starts right of it; the header row does not reach
## down that far and keeps the normal padding.
const CONTENT_INSET_LEFT := (
	Tokens.BAR_PADDING_H + Tokens.MINIMAP_SIZE + Tokens.CONTENT_ROW_PAD_H
)
## Row kinds short enough to stack two per column.
const STACKED_KINDS: Array[StringName] = [&"stat", &"config"]
const STACK_DEPTH := 2
const RISE_OFFSET := Vector2(0, 10)
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const LIST_WIDTH := 184
const LIST_ROW_HEIGHT := Tokens.HIT_SIZE
const LIST_GAP := 3
const COLUMN_GAP := 6
const PANEL_PAD := 8

## The search and hint column beside the tiles.
const UTILITY_WIDTH := 168.0

var _tabs: Array = []
var _active_index := 0
var _query := ""
var _rows: Array[Dictionary] = []
## The two-high column wrappers, hidden when the search hides both their rows.
var _stacks: Array[VBoxContainer] = []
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
var _hint: Label = null
var _next_step: Button = null
var _tab_row: HBoxContainer = null
var _tiles: ScrollRow = null
var _empty: Label = null
## Back / forward chevrons over the tile row's ends, shown only when tiles are
## hidden that way (a 150 % UI scale clips the sixth tile).
var _scroll_back: IconButton = null
var _scroll_forward: IconButton = null
## HV2.1 catalog state.
var _mode := &""
var _sub_index := 0
var _categories: CatalogColumn = null
var _subs: CatalogColumn = null
var _items_column: HBoxContainer = null
var _utility: VBoxContainer
var _pager: VBoxContainer
var _section_picker: VBoxContainer
var _category_picker: OptionButton
var _sub_picker: OptionButton
var _cta: VBoxContainer = null
var _cta_label: Label = null
var _cta_button: Button = null
var _override_host: Control = null
var _override: Control = null
var _pending_goto := &""


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.FLYOUT_RADIUS)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	EventBus.tool_options_changed.connect(_sync_lot_mode)
	if not _tabs.is_empty():
		_apply_tab()


func get_search_field() -> SearchField:
	return _search


## The tool bar positions its summary over this noninteractive hint. Both
## remain anchored to the same slot as the player cycles through the palette.
func get_tool_summary_slot() -> Control:
	return _hint if _hint.visible else null


func get_tab_count() -> int:
	return _tabs.size()


func get_active_tab_index() -> int:
	return _active_index


## The selected leaf: the sub-category when the category has subs, else the category.
func get_active_tab_id() -> StringName:
	if _tabs.is_empty():
		return &""
	var category: Dictionary = _tabs[_active_index]
	var subs: Array = category.get("subs", [])
	if not subs.is_empty():
		return StringName(str((subs[clampi(_sub_index, 0, subs.size() - 1)] as Dictionary).get("id", "")))
	return StringName(str(category.get("id", "")))


func get_active_category_id() -> StringName:
	if _tabs.is_empty():
		return &""
	return StringName(str((_tabs[_active_index] as Dictionary).get("id", "")))


## Select a category, or a sub-category (and its category), by id after a content
## refresh. False when it no longer exists, so the caller can leave the first active.
func select_tab(tab_id: StringName) -> bool:
	for i in _tabs.size():
		var tab: Dictionary = _tabs[i]
		if StringName(str(tab.get("id", ""))) == tab_id:
			_select(i, 0)
			return true
	for i in _tabs.size():
		var subs: Array = (_tabs[i] as Dictionary).get("subs", [])
		for j in subs.size():
			if StringName(str((subs[j] as Dictionary).get("id", ""))) == tab_id:
				_select(i, j)
				return true
	return false


func get_catalog_tree() -> Array:
	return _tabs.duplicate(true)


func get_category_column() -> CatalogColumn:
	return _categories


func get_sub_column() -> CatalogColumn:
	return _subs


func is_category_column_visible() -> bool:
	return _categories != null and (_categories.visible or _section_picker.visible)


func is_sub_column_visible() -> bool:
	return _subs != null and (_subs.visible or (_section_picker.visible and _sub_picker.visible))


func is_cta_visible() -> bool:
	return _cta != null and _cta.visible


func get_cta_text() -> String:
	return _cta_label.text if _cta_label != null else ""


func get_cta_button() -> Button:
	return _cta_button


## HV2.1: HUDRoot hands over the catalog rect between the two bottom blocks.
func set_panel_rect(rect: Rect2) -> void:
	size = rect.size
	custom_minimum_size = Vector2.ZERO
	set_target_position(rect.position)


## While an override is set the catalog area shows only that control (the planner's
## own columns in Wave 3). The drawer never frees it: the caller owns it.
func set_override(content: Control) -> void:
	if content == null:
		clear_override()
		return
	if _override != null and _override != content and _override.get_parent() == _override_host:
		_override_host.remove_child(_override)
	_override = content
	if _override_host != null:
		if content.get_parent() != null and content.get_parent() != _override_host:
			content.get_parent().remove_child(content)
		if content.get_parent() == null:
			_override_host.add_child(content)
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sync_override()


func clear_override() -> void:
	if _override != null and is_instance_valid(_override) and _override.get_parent() == _override_host:
		_override_host.remove_child(_override)
	_override = null
	_sync_override()


func has_override() -> bool:
	return _override != null and is_instance_valid(_override)


func _sync_override() -> void:
	if _override_host == null:
		return
	var on := has_override()
	_override_host.visible = on
	_catalog_row().visible = not on


func _catalog_row() -> Control:
	return _categories.get_parent() as Control


func _selector(parent: Control, title: String) -> OptionButton:
	var picker := OptionButton.new()
	picker.fit_to_longest_item = false
	picker.clip_text = true
	picker.tooltip_text = title
	picker.custom_minimum_size = Vector2(146, Tokens.HIT_SIZE)
	picker.get_popup().add_theme_constant_override("v_separation", 28)
	parent.add_child(picker)
	return picker


func _fit_navigation() -> void:
	if _section_picker == null or _categories == null or _subs == null:
		return
	var many := _tabs.size() > 4 or _subs.get_entry_count() > 0
	var compact := size.x > 0 and (size.x < 615 or (size.x < 900 and many))
	_section_picker.visible = compact and CatalogTree.shows_categories(_tabs)
	_categories.visible = not compact and CatalogTree.shows_categories(_tabs)
	var has_sub := _subs.get_entry_count() > 0 and _categories.is_entry_enabled(_active_index)
	_sub_picker.visible = has_sub
	_subs.visible = has_sub and not _section_picker.visible


func _sync_navigation() -> void:
	for pair in [[_categories, _category_picker], [_subs, _sub_picker]]:
		var grid := pair[0] as CatalogColumn
		var picker := pair[1] as OptionButton
		picker.clear()
		for label in grid.get_entry_labels():
			picker.add_item(label)
		picker.select(grid.get_selected_index())
	_fit_navigation()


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


func get_row_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in _rows:
		var row: Dictionary = entry.get("row", {})
		var id := str(row.get("id", ""))
		if not id.is_empty():
			out.append(StringName(id))
	return out


func is_empty_state_visible() -> bool:
	return _empty != null and _empty.visible


func get_empty_text() -> String:
	return _empty.text if _empty != null else ""


## Replace the content with a legacy tab list (`[{id, label, rows}]`): each tab is a
## category of items. Safe before _ready: the schema is applied on entry.
func set_tabs(tabs: Array) -> void:
	var tree: Array = []
	for raw in tabs:
		if not (raw is Dictionary):
			continue
		var tab: Dictionary = raw
		if tab.has("items") or tab.has("subs"):
			tree.append(tab)
			continue
		tree.append({
			"id": tab.get("id", &""), "label": tab.get("label", ""),
			"icon": tab.get("icon", &""), "items": tab.get("rows", []),
		})
	set_tree(tree)


## Replace the catalog tree (`FlyoutContent.tree_for` shape). Normalizes it again, so
## any data obeys the collapse rule. The first enabled category is selected.
func set_tree(tree: Array) -> void:
	_tabs = CatalogTree.normalize(tree, mode_label(_mode) if _mode != &"" else "")
	_active_index = 0
	for i in _tabs.size():
		if bool((_tabs[i] as Dictionary).get("enabled", true)):
			_active_index = i
			break
	_sub_index = 0
	_query = ""
	if _search != null and _search.get_line_edit() != null:
		_search.get_line_edit().text = ""
	if _categories == null:
		return
	var entries: Array = []
	for tab in _tabs:
		entries.append({
			"id": tab.get("id", &""), "label": tab.get("label", ""), "icon": tab.get("icon", &""),
			"enabled": tab.get("enabled", true), "reason": tab.get("disabled_reason", ""),
		})
	_categories.set_entries(entries)
	_categories.visible = CatalogTree.shows_categories(_tabs)
	_apply_tab()


func open_with(mode: StringName) -> void:
	if _title == null:
		return
	_title.text = mode_label(mode)
	_header_icon.texture = Icons.get_icon(mode_icon(mode))
	_mode = mode
	set_tree(FlyoutContent.tree_for_mode(mode))
	_apply_pending_goto()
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
	set_search_query("")


func get_search_text() -> String:
	return _query


## Restore a query after a content refresh, so a world signal does not wipe what
## the player is filtering for. Also used by clear_search().
func set_search_query(text: String) -> void:
	_query = text.strip_edges().to_lower()
	if _search != null and _search.get_line_edit() != null:
		_search.get_line_edit().text = text
	_apply_filter()


## Find a rendered action button by its action id (Settings > Game, tests).
func get_action_button(action_id: StringName) -> Button:
	var found := _find_action_button(self, action_id)
	return found


## The control a card row with this "id" built, or null.
func get_setting_control(setting_id: StringName) -> Control:
	return _find_setting_control(self, setting_id)


func _find_setting_control(node: Node, setting_id: StringName) -> Control:
	for child in node.get_children():
		var control := child as Control
		if control != null and control.has_meta(&"setting_id"):
			if StringName(str(control.get_meta(&"setting_id"))) == setting_id:
				return control
		var nested := _find_setting_control(child, setting_id)
		if nested != null:
			return nested
	return null


func _find_action_button(node: Node, action_id: StringName) -> Button:
	for child in node.get_children():
		var button := child as Button
		if button != null and button.has_meta(&"action_id"):
			if StringName(str(button.get_meta(&"action_id"))) == action_id:
				return button
		var nested := _find_action_button(child, action_id)
		if nested != null:
			return nested
	return null


static func mode_label(mode: StringName) -> String:
	match mode:
		&"build":
			return "Build"
		&"data":
			return "Data"
		&"settings":
			return "Settings"
		&"landscape":
			return "Terrain"
	return "Community"


static func mode_icon(mode: StringName) -> StringName:
	match mode:
		&"build":
			return &"ti-hammer"
		&"data":
			return &"ti-trending-up"
		&"settings":
			return &"ti-settings"
		&"landscape":
			return &"ti-mountain"
	return &"ti-users"


func _build() -> void:
	if _title != null:
		return
	_tabs = [] if _tabs == null else _tabs
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right"]:
		pad.add_theme_constant_override(side, PANEL_PAD)
	# The same inset as the mode column, so the category rows line up with the modes.
	for side in ["margin_top", "margin_bottom"]:
		pad.add_theme_constant_override(side, Tokens.BOTTOM_PAD)
	add_child(pad)

	var stage := Control.new()
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(stage)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", COLUMN_GAP)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(row)

	_override_host = Control.new()
	_override_host.name = "Override"
	_override_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_override_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_override_host.visible = false
	stage.add_child(_override_host)

	_categories = CatalogColumn.new()
	_categories.name = "Categories"
	row.add_child(_categories)
	_categories.entry_selected.connect(_on_category_pressed)

	_subs = CatalogColumn.new()
	_subs.name = "Subcategories"
	row.add_child(_subs)
	_subs.visible = false
	_subs.entry_selected.connect(func(index: int, _id: StringName) -> void: _select(_active_index, index))

	_section_picker = VBoxContainer.new()
	_section_picker.alignment = BoxContainer.ALIGNMENT_CENTER
	_section_picker.add_theme_constant_override("separation", Tokens.CONTENT_GAP)
	_section_picker.visible = false
	row.add_child(_section_picker)
	_category_picker = _selector(_section_picker, "Choose a category")
	_sub_picker = _selector(_section_picker, "Choose a group")
	_category_picker.item_selected.connect(_categories.press)
	_sub_picker.item_selected.connect(_subs.press)
	resized.connect(_fit_navigation)

	_items_column = HBoxContainer.new()
	_items_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_items_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items_column.add_theme_constant_override("separation", 4)
	row.add_child(_items_column)

	# Keep navigation beside the palette. The movement buttons stay in fixed
	# positions, away from the tiles they move, even on the first and last page.
	_utility = VBoxContainer.new()
	_utility.custom_minimum_size.x = UTILITY_WIDTH
	_utility.add_theme_constant_override("separation", Tokens.CONTENT_GAP)
	_items_column.add_child(_utility)
	var head_row := HBoxContainer.new()
	head_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_row.add_theme_constant_override("separation", 6)
	_utility.add_child(head_row)

	_header_icon = TextureRect.new()
	_header_icon.visible = false
	_header_material = ShaderMaterial.new()
	_header_material.shader = ICON_TINT
	_header_icon.material = _header_material
	head_row.add_child(_header_icon)
	_title = Label.new()
	_title.visible = false
	head_row.add_child(_title)
	# Kept for the legacy tab buttons some callers still look for; never shown.
	_tab_row = HBoxContainer.new()
	_tab_row.visible = false
	head_row.add_child(_tab_row)

	_search = SearchField.new()
	head_row.add_child(_search)
	_search.custom_minimum_size = Vector2(100, Tokens.HIT_SIZE)
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_search.changed.connect(_on_search_changed)

	_hint = Label.new()
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint.clip_text = true
	_hint.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.max_lines_visible = 2
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_color", Tokens.TEXT_900)

	_next_step = Button.new()
	_next_step.name = "NextStep"
	_next_step.theme_type_variation = &"PrimaryButton"
	_next_step.custom_minimum_size.y = Tokens.HIT_SIZE
	_next_step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_next_step.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_next_step.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_next_step.focus_mode = Control.FOCUS_NONE
	_next_step.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_next_step.pressed.connect(_on_next_step)
	_next_step.visible = false
	head_row.add_child(_next_step)

	var close_button := IconButton.new()
	head_row.add_child(close_button)
	close_button.custom_minimum_size = Vector2(Tokens.CLOSE_BUTTON_SIZE, Tokens.CLOSE_BUTTON_SIZE)
	close_button.setup(&"ti-x", "Close", 22.0)
	close_button.pressed.connect(close)

	var content_host := Control.new()
	content_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_host.custom_minimum_size.y = Tokens.CONTENT_BAND_H
	_items_column.add_child(content_host)
	_items_column.move_child(content_host, 0)

	_tiles = ScrollRow.new()
	content_host.add_child(_tiles)
	_tiles.custom_minimum_size.y = Tokens.CONTENT_BAND_H
	_tiles.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content_host.resized.connect(_fit_tiles)
	_pager = VBoxContainer.new()
	_pager.add_theme_constant_override("separation", Tokens.CONTENT_GAP)
	_pager.custom_minimum_size.y = Tokens.HIT_SIZE
	_items_column.add_child(_pager)
	_items_column.move_child(_pager, 1)
	_pager.visible = false
	_scroll_back = _scroll_chevron(_pager, &"ti-player-play-filled", "Previous tools", -1)
	_hint.custom_minimum_size.y = Tokens.HIT_SIZE
	_utility.add_child(_hint)
	_scroll_forward = _scroll_chevron(_pager, &"ti-player-play-filled", "More tools", 1)
	_tiles.scroll_state_changed.connect(_on_tiles_scroll_state)

	_empty = Label.new()
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_empty.add_theme_color_override("font_color", Tokens.TEXT_500)
	_empty.visible = false
	content_host.add_child(_empty)

	# A disabled category's item area: one line and one button (PROPOSAL §2).
	_cta = VBoxContainer.new()
	_cta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cta.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cta.alignment = BoxContainer.ALIGNMENT_CENTER
	_cta.add_theme_constant_override("separation", 8)
	_cta.visible = false
	content_host.add_child(_cta)
	_cta_label = Label.new()
	_cta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cta_label.max_lines_visible = 2
	_cta_label.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_cta_label.add_theme_color_override("font_color", Tokens.TEXT_900)
	_cta.add_child(_cta_label)
	_cta_button = Button.new()
	_cta_button.theme_type_variation = &"PillButton"
	_cta_button.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	_cta_button.focus_mode = Control.FOCUS_NONE
	_cta_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_cta_button.pressed.connect(_on_cta_pressed)
	_cta.add_child(_cta_button)


func get_scroll_buttons() -> Array[IconButton]:
	return [_scroll_back, _scroll_forward]


func _scroll_chevron(host: Control, icon_name: StringName, tooltip: String, direction: int) -> IconButton:
	var slot := Control.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	host.add_child(slot)
	var button := IconButton.new()
	slot.add_child(button)
	button.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	button.setup(icon_name, tooltip, 19.0)
	button.set_flip_h(direction < 0)
	button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.visible = false
	button.pressed.connect(_on_scroll_chevron.bind(direction))
	return button


func _on_scroll_chevron(direction: int) -> void:
	# A chevron moves a page of tiles, not one: three clicks for the whole row is
	# what the wheel's one-tile step would take a dozen for.
	var page := 0
	var width := 0.0
	for item: Control in _tiles.get_row().get_children():
		if not item.visible:
			continue
		width += item.get_combined_minimum_size().x
		if width > _tiles.size.x + 0.5:
			break
		width += Tokens.CONTENT_GAP
		page += 1
	page = maxi(1, page)
	_tiles.step(direction * page)


## Show complete square targets even when the catalog is only a few cells
## wide. Measure before reserving the arrows to avoid a needless second page.
func _fit_tiles() -> void:
	if _tiles == null or _pager == null:
		return
	var count := 0
	var gap := Tokens.CONTENT_GAP
	var room := _items_column.size.x - _utility.size.x - gap
	_fit_cards(room)
	var min_side := 78
	var roads := false
	for item: Control in _tiles.get_row().get_children():
		if not item.visible:
			continue
		if item is RoadThumbTile:
			roads = true
		elif not item is ToolTile:
			_utility.custom_minimum_size.x = UTILITY_WIDTH
			_tiles.offset_right = 0
			return
		count += 1
	if count == 0:
		_utility.custom_minimum_size.x = UTILITY_WIDTH
		_pager.visible = false
		return
	if room <= 0:
		return
	if roads:
		min_side = 86
	# A narrow band (150 %) with no room for three paged targets: the search column
	# gives up its spare width. Measured from the whole band, so it cannot flip back.
	var head_w := (_utility.get_child(0) as Control).get_combined_minimum_size().x
	var full := _items_column.size.x - maxf(UTILITY_WIDTH, head_w) - gap
	var three := 3 * (min_side + gap) - gap
	var tight := count > 2 and full - Tokens.HIT_SIZE - gap < three
	_utility.custom_minimum_size.x = 0.0 if tight else UTILITY_WIDTH
	room = _items_column.size.x - maxf(_utility.custom_minimum_size.x, head_w) - gap
	var paging := count * (min_side + gap) - gap > room
	# Only the full width tells us whether the last tile still needs a page.
	# Waiting for a scrollbar change can leave the arrows reserving their own space.
	_pager.visible = paging
	if paging:
		room -= Tokens.HIT_SIZE + gap
	var visible_count := clampi(floori((room + gap) / (min_side + gap)), 1, count)
	var side := clampi(floori((room + gap) / visible_count) - gap, min_side, Tokens.CONTENT_BAND_H)
	for item: Control in _tiles.get_row().get_children():
		item.custom_minimum_size = Vector2.ONE * side
	_tiles.offset_right = minf(0, visible_count * (side + gap) - gap - room) if paging else 0.0


## One or two setting cards wider than the band turn compact and stack, so none is
## cut off (CR-083). A row that already fits, would still not fit stacked, or holds
## anything else keeps its full cards.
func _fit_cards(room: float) -> void:
	var cards: Array[SettingCard] = []
	var only_cards := true
	for item: Control in _tiles.get_row().get_children():
		if not item.visible:
			continue
		if item is SettingCard and (item as SettingCard).get_control() != null:
			cards.append(item as SettingCard)
		else:
			only_cards = false
	var width := -float(Tokens.CONTENT_GAP)
	for card in cards:
		# Measure the full card: a second fit must not read the last one's result.
		if card is FitCard:
			(card as FitCard).set_narrow(false)
		card.set_compact(false)
		width += card.get_combined_minimum_size().x + Tokens.CONTENT_GAP
	var stack := only_cards and room > 0.0 and width > room and cards.size() in [1, 2]
	if stack:
		for card in cards:
			card.set_compact(true)
			stack = stack and card.get_combined_minimum_size().x <= room
	if not stack:
		for card in cards:
			card.set_compact(false)
		_narrow_cards(cards, room)
	_tiles.set_stacked(stack)
	_trim_rows(room)


## A sheet row is wider than a narrow band (150 %). It narrows to fit, and its
## summary already ends in an ellipsis.
func _trim_rows(room: float) -> void:
	# With more beside it the row shares the band with a page arrow.
	if _tiles.get_row().get_child_count() > 1:
		room -= Tokens.HIT_SIZE + Tokens.CONTENT_GAP
	# Sheet rows sit in stacked columns, so they are found through the row list.
	for entry: Dictionary in _rows:
		var item := entry["control"] as Control
		if item is ConfigRow and room > 0.0:
			item.custom_minimum_size.x = minf(ConfigRow.WIDTH, room)
			# As in _narrow_cards: a lone row needs no arrow left from the last tab.
			if _tiles.get_row().get_child_count() == 1:
				_pager.visible = false


## A card wider than the band could never be seen whole, however far the row is
## paged, so it puts its control under its title instead (150 % UI scale).
func _narrow_cards(cards: Array[SettingCard], room: float) -> void:
	if room <= 0.0:
		return
	# Several cards page with arrows, which take their share of the band.
	if cards.size() > 1:
		room -= Tokens.HIT_SIZE + Tokens.CONTENT_GAP
	for card in cards:
		var fit := card as FitCard
		if fit == null:
			continue
		fit.set_narrow(false)
		if fit.get_combined_minimum_size().x > room:
			fit.set_narrow(true, room)
	# A page arrow left over from the tab before narrows the band by its own width,
	# and the card that then overflows would keep the arrow there.
	if cards.size() == 1 and cards[0].get_combined_minimum_size().x <= room:
		_pager.visible = false


func _on_tiles_scroll_state(can_back: bool, can_forward: bool) -> void:
	_pager.visible = can_back or can_forward
	_scroll_back.visible = can_back
	_scroll_forward.visible = can_forward


func _on_category_pressed(index: int, _id: StringName) -> void:
	_select(index, 0)


func _on_next_step() -> void:
	if WorldRead.community_count() == 0:
		action_requested.emit(&"planner:new:rectangle")
	elif get_active_tab_id() == &"lots":
		goto(FlyoutContent.GOTO_HOMES)
	else:
		goto(FlyoutContent.GOTO_LOTS)


func _sync_lot_mode() -> void:
	if get_active_tab_id() != &"lots" or GridManager.lot_size == Vector2.ZERO:
		return
	var tool := ToolService.get_active_tool()
	var mode := ""
	if tool != null and tool.tool_id == &"parcel":
		for spec in ToolService.get_option_specs():
			if spec.id == &"mode":
				var index := int(spec.value)
				if index >= 0 and index < spec.options.size():
					mode = spec.options[index]
				break
	_hint.text = "Stamp a lot or draw your own outline."
	for entry in _rows:
		var tile := entry["control"] as ToolTile
		if tile == null:
			continue
		var row: Dictionary = entry["row"]
		var selected := str(row.get("action", "")) == FlyoutContent.LOT_MODE_PREFIX + mode
		tile.set_selected(selected)
		if selected:
			_hint.text = str(row.get("description", ""))
	if mode == "Stamp":
		_hint.text = "Click or drag a row\nR  Rotate   Alt  Exact"


func _on_tab_pressed(index: int) -> void:
	_select(index, 0)


func _select(category_index: int, sub_index: int) -> void:
	_active_index = clampi(category_index, 0, maxi(_tabs.size() - 1, 0))
	_sub_index = maxi(sub_index, 0)
	_apply_tab()


func _apply_tab() -> void:
	if _categories == null:
		return
	_categories.select(_active_index if not _tabs.is_empty() else -1)
	var category: Dictionary = {}
	if not _tabs.is_empty():
		category = _tabs[clampi(_active_index, 0, _tabs.size() - 1)]
	var subs: Array = category.get("subs", [])
	var enabled := bool(category.get("enabled", true))
	_subs.visible = not subs.is_empty() and enabled
	var leaf: Dictionary = category
	if not subs.is_empty():
		_sub_index = clampi(_sub_index, 0, subs.size() - 1)
		var entries: Array = []
		for sub in subs:
			entries.append({"id": sub.get("id", &""), "label": sub.get("label", "")})
		_subs.set_entries(entries)
		_subs.select(_sub_index)
		leaf = subs[_sub_index]
	else:
		_subs.set_entries([])
	_sync_navigation()
	_hint.text = ""
	var tab := get_active_tab_id()
	var sandbox := enabled and GridManager.lot_size != Vector2.ZERO
	var lot_tools := sandbox and tab == &"lots"
	_next_step.visible = sandbox and tab in [&"roads", &"street_types", &"lots"]
	_next_step.text = "Lot designs" if lot_tools else "Edit lots"
	_next_step.tooltip_text = "Choose a design for a vacant lot" if lot_tools else "Manage lots in your community"
	if _next_step.visible and WorldRead.community_count() == 0:
		_next_step.text = "New community"
		_next_step.tooltip_text = "Set the community type, streets and lot size"
	# Roads need both search and the shortcut. Give search the lower slot.
	var search_below := _next_step.visible and not lot_tools
	var search_host := _utility if search_below else _next_step.get_parent() as Container
	if _search.get_parent() != search_host:
		_search.reparent(search_host, false)
		search_host.move_child(_search, 1 if search_below else 0)
	_hint.visible = not search_below
	_search.visible = not lot_tools
	if lot_tools:
		# Flush a pending search before hiding it, or it can filter every
		# tile off the screen with no visible input left to clear it.
		_search.flush()
		clear_search()
	if enabled:
		match get_active_tab_id():
			&"shape":
				_hint.text = "Drag to sculpt the land.\nCtrl+Z  Undo"
			&"water":
				_hint.text = "Set depth, then drag to dig a pond or stream."
			&"plants":
				_hint.text = "Choose a plant, then click to place it."
			&"roads", &"street_types", &"alleys", &"paths":
				_hint.text = "Click start and end, or drag.   Esc  Cancel"
			&"residential", &"commercial", &"civic":
				_hint.text = "Pick a design, then click a lot to build."
	if not enabled:
		_rebuild_rows({})
		_show_cta(category)
		return
	_cta.visible = false
	_rebuild_rows({"rows": leaf.get("items", [])})
	_apply_filter()
	if lot_tools:
		_sync_lot_mode()


func _show_cta(category: Dictionary) -> void:
	var cta: Dictionary = category.get("cta", {})
	_tiles.visible = false
	_empty.visible = false
	_cta.visible = true
	_cta_label.text = str(cta.get("text", category.get("disabled_reason", "")))
	_cta_button.text = str(cta.get("label", ""))
	_cta_button.visible = str(cta.get("action", "")) != ""
	_cta_button.set_meta(&"action", StringName(str(cta.get("action", ""))))


func _on_cta_pressed() -> void:
	var action := StringName(str(_cta_button.get_meta(&"action", &"")))
	if action == &"":
		return
	goto(action)
	action_requested.emit(action)


## `catalog:goto:<mode>/<category>`: switch to that mode (HUDRoot reopens the drawer
## on the mode signal) and select the category once its tree is in.
func goto(action: StringName) -> void:
	var parts := FlyoutContent.goto_parts(action)
	if parts.is_empty():
		return
	var target_mode: StringName = parts["mode"]
	_pending_goto = parts["category"]
	if target_mode == _mode:
		_apply_pending_goto()
		return
	for mode_value in GameState.MODE_ORDER:
		if GameState.get_mode_name(mode_value) == target_mode:
			GameState.set_mode(mode_value)
			break
	if _mode != target_mode:
		# No HUD reopened the drawer (a bare drawer under test): do it here.
		open_with(target_mode)


func _apply_pending_goto() -> void:
	if _pending_goto == &"":
		return
	var category := _pending_goto
	_pending_goto = &""
	select_tab(category)


func _rebuild_rows(tab: Dictionary) -> void:
	# ScrollRow owns both the individual tiles and the stacked columns.
	# Its setup detaches the old page, including any tile still emitting pressed.
	_rows.clear()
	_stacks.clear()
	var items: Array[Control] = []
	var stack: VBoxContainer = null
	var stack_kind := &""
	for row in tab.get("rows", []):
		if not (row is Dictionary):
			continue
		var control := _build_row(row as Dictionary)
		if control == null:
			continue
		# Consecutive short rows of one kind share a column, two high; anything
		# taller (cards, lists, notes) takes a column of its own.
		var kind := StringName(str((row as Dictionary).get("kind", "tile")))
		if STACKED_KINDS.has(kind):
			if stack == null or stack_kind != kind or stack.get_child_count() >= STACK_DEPTH:
				stack = VBoxContainer.new()
				stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
				stack.add_theme_constant_override("separation", Tokens.CONTENT_GAP)
				stack_kind = kind
				_stacks.append(stack)
				items.append(stack)
			stack.add_child(control)
		else:
			stack = null
			items.append(control)
		_rows.append({
			"control": control,
			"text": _row_search_text(row as Dictionary),
			"row": row,
		})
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
			tile.tooltip_text = String(row.get("description", ""))
			# A tile that is already on (an active overlay) reads as pressed.
			tile.set_selected(bool(row.get("active", false)))
			if not bool(row.get("enabled", true)):
				tile.modulate = Color(1, 1, 1, 0.45)
				tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.pressed.connect(_on_tile_pressed)
			return tile
		&"road_thumb":
			var thumb := RoadThumbTile.new()
			var variant: Variant = row.get("variant", {})
			thumb.setup(variant as Dictionary if variant is Dictionary else {})
			var description := String(row.get("description", ""))
			if not description.is_empty():
				thumb.tooltip_text = description
			thumb.set_selected(bool(row.get("active", false)))
			thumb.pressed.connect(_on_thumb_pressed.bind(StringName(str(row.get("id", "")))))
			return thumb
		&"card":
			var card := FitCard.new()
			var control := _build_card_control(row)
			card.setup(
				String(row.get("title", "")), String(row.get("description", "")), control
			)
			return card
		&"config":
			var config := ConfigRow.new()
			config.setup(
				StringName(str(row.get("id", ""))),
				String(row.get("title", "")),
				String(row.get("description", "")),
				StringName(str(row.get("icon", "ti-pencil"))),
				row.get("schema", {})
			)
			config.pressed.connect(_on_config_pressed.bind(config))
			return config
		&"stat":
			var stat := SettingCard.new()
			stat.setup(String(row.get("label", "")), String(row.get("value", "")), null)
			return stat
		&"list":
			return _build_list(row)
		&"note":
			var note := Label.new()
			note.text = String(row.get("text", ""))
			note.mouse_filter = Control.MOUSE_FILTER_IGNORE
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			note.custom_minimum_size = Vector2(260, 0)
			note.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
			note.add_theme_color_override("font_color", Tokens.TEXT_500)
			return note
	return null


## A dense column: a caption, a strip of small pills, then text rows. The active
## row is the one ink pill in the column; the rest stay flat so a long list reads
## as a list, not a wall of buttons.
func _build_list(row: Dictionary) -> Control:
	var column := GridContainer.new()
	column.columns = maxi(1, ceili((row.get("items", []).size() + 1) / 2.0))
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.custom_minimum_size.x = LIST_WIDTH
	column.add_theme_constant_override("h_separation", LIST_GAP)
	column.add_theme_constant_override("v_separation", LIST_GAP)
	# The caption and the pill strip share one line, so a column holds one more row.
	var caption := String(row.get("title", ""))
	var controls: Array = row.get("controls", [])
	var strip := HBoxContainer.new()
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_theme_constant_override("separation", 4)
	if not caption.is_empty() or not controls.is_empty():
		column.add_child(strip)
	if not caption.is_empty():
		var label := Label.new()
		label.text = caption
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
		label.add_theme_color_override("font_color", Tokens.TEXT_500)
		strip.add_child(label)
	if not controls.is_empty():
		for entry in controls:
			if entry is Dictionary:
				var pill := _list_button(entry as Dictionary, false)
				if pill != null:
					strip.add_child(pill)
	for entry in row.get("items", []):
		if entry is Dictionary:
			var button := _list_button(entry as Dictionary, true)
			if button != null:
				column.add_child(button)
	return column


func _list_button(entry: Dictionary, wide: bool) -> Button:
	var action_id := StringName(str(entry.get("id", "")))
	if action_id == &"":
		return null
	var active := bool(entry.get("active", false))
	var button := Button.new()
	button.text = String(entry.get("label", String(action_id).capitalize()))
	button.focus_mode = Control.FOCUS_NONE
	button.theme_type_variation = &"PillButton"
	button.toggle_mode = true
	button.set_pressed_no_signal(active)
	button.flat = wide and not active
	button.clip_text = wide
	button.custom_minimum_size = Vector2(Tokens.HIT_SIZE, LIST_ROW_HEIGHT)
	button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	if wide:
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.x = LIST_WIDTH
		var detail_text := String(entry.get("detail", ""))
		if not detail_text.is_empty():
			var detail := Label.new()
			detail.text = detail_text
			detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
			detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			detail.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			detail.set_anchors_preset(Control.PRESET_FULL_RECT)
			detail.offset_right = -Tokens.TAB_PILL_PAD_H
			detail.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
			detail.add_theme_color_override(
				"font_color", Tokens.PEARL_0 if active else Tokens.TEXT_500
			)
			button.add_child(detail)
	button.set_meta(&"action_id", action_id)
	# Toggle mode only paints the active row; the data decides what stays pressed.
	button.toggled.connect(func(_on: bool) -> void: button.set_pressed_no_signal(active))
	button.pressed.connect(_on_action_pressed.bind(action_id))
	return button


func _build_card_control(row: Dictionary) -> Control:
	var actions: Array = row.get("actions", [])
	if actions.is_empty():
		return _build_control(row)
	var buttons := _build_actions(actions)
	if not row.has("control"):
		return buttons
	# A switch with its own button beside it.
	var both := HBoxContainer.new()
	both.mouse_filter = Control.MOUSE_FILTER_IGNORE
	both.add_theme_constant_override("separation", 8)
	both.add_child(_build_control(row))
	both.add_child(buttons)
	return both


## A card may carry one control (check/options/slider) or a single row of action
## buttons. Settings > Game uses the latter for Save/Load/Quit.
func _build_actions(actions: Array) -> Control:
	var grid := GridContainer.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# One row of buttons: the drawer grows wide, not tall.
	grid.columns = maxi(actions.size(), 1)
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for action in actions:
		if not (action is Dictionary):
			continue
		var entry: Dictionary = action
		var action_id := StringName(str(entry.get("id", "")))
		if action_id == &"":
			continue
		var button := Button.new()
		button.text = String(entry.get("label", String(action_id).capitalize()))
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
		button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
		if bool(entry.get("primary", false)):
			button.theme_type_variation = &"PrimaryButton"
		else:
			button.theme_type_variation = &"PillButton"
		button.set_meta(&"action_id", action_id)
		button.pressed.connect(_on_action_pressed.bind(action_id))
		grid.add_child(button)
	return grid


func _build_control(row: Dictionary) -> Control:
	var id := StringName(str(row.get("id", "")))
	var has_value := row.has("current")
	match String(row.get("control", "check")):
		"options":
			var option := OptionButton.new()
			option.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
			for item in row.get("options", []):
				option.add_item(String(item))
			if has_value:
				option.select(int(row["current"]))
			if id != &"":
				option.set_meta(&"setting_id", id)
				option.item_selected.connect(_on_setting_changed.bind(id))
			return option
		"slider":
			var slider := HSlider.new()
			slider.min_value = float(row.get("min", 0.0))
			slider.max_value = float(row.get("max", 1.0))
			slider.step = float(row.get("step", 0.05))
			slider.custom_minimum_size = Vector2(120, Tokens.HIT_SIZE)
			slider.focus_mode = Control.FOCUS_NONE
			if has_value:
				slider.set_value_no_signal(float(row["current"]))
			if id != &"":
				slider.set_meta(&"setting_id", id)
				slider.value_changed.connect(_on_setting_changed.bind(id))
			return slider
	var check := CheckButton.new()
	check.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	if has_value:
		check.set_pressed_no_signal(bool(row["current"]))
	if id != &"":
		check.set_meta(&"setting_id", id)
		check.toggled.connect(_on_setting_changed.bind(id))
	return check


func _row_search_text(row: Dictionary) -> String:
	var item_text := ""
	for entry in row.get("items", []):
		if entry is Dictionary:
			item_text += " " + String((entry as Dictionary).get("label", ""))
	return "%s %s %s %s %s%s" % [
		String(row.get("label", "")),
		String(row.get("title", "")),
		String(row.get("description", "")),
		String(row.get("text", "")),
		String(row.get("value", "")),
		item_text,
	]


func _on_search_changed(text: String) -> void:
	_query = text.strip_edges().to_lower()
	_tiles.reset_scroll()
	_apply_filter()


func _apply_filter() -> void:
	if _empty == null:
		return
	if _cta != null and _cta.visible:
		return
	var visible_count := 0
	for entry in _rows:
		var control := entry["control"] as Control
		var matches := _query.is_empty() or String(entry["text"]).to_lower().contains(_query)
		control.visible = matches
		if matches:
			visible_count += 1
	for stack in _stacks:
		var shown := false
		for child in stack.get_children():
			shown = shown or (child as Control).visible
		stack.visible = shown
	var empty := visible_count == 0
	_empty.visible = empty
	_tiles.visible = not empty
	_fit_tiles()
	if empty:
		_empty.text = (
			"Nothing here yet" if _rows.is_empty() else "No tools match “%s”" % _query
		)


func _on_tile_pressed(id: StringName) -> void:
	for entry in _rows:
		var tile := entry["control"] as ToolTile
		if tile != null:
			tile.set_selected(tile.id == id)
	for entry in _rows:
		var row: Dictionary = entry.get("row", {})
		if StringName(str(row.get("id", ""))) != id:
			continue
		var schema: Dictionary = row.get("schema", {})
		if not schema.is_empty():
			config_requested.emit(id, String(row.get("label", "")), schema)
			return
		var action := StringName(str(row.get("action", "")))
		if action != &"":
			action_requested.emit(action)
		return


## A road thumbnail: it becomes the one selected cell and sends its action.
func _on_thumb_pressed(_tile_id: StringName, row_id: StringName) -> void:
	for entry in _rows:
		var thumb := entry["control"] as RoadThumbTile
		if thumb != null:
			var row: Dictionary = entry.get("row", {})
			thumb.set_selected(StringName(str(row.get("id", ""))) == row_id)
	for entry in _rows:
		var row: Dictionary = entry.get("row", {})
		if StringName(str(row.get("id", ""))) == row_id:
			var action := StringName(str(row.get("action", "")))
			if action != &"":
				action_requested.emit(action)
			return


func _on_config_pressed(row: ConfigRow) -> void:
	config_requested.emit(row.row_id, row.title_text, row.get_schema())


func _on_action_pressed(action_id: StringName) -> void:
	action_requested.emit(action_id)


func _on_setting_changed(value: Variant, id: StringName) -> void:
	setting_changed.emit(id, value)
