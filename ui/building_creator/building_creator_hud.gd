class_name BuildingCreatorHud
extends Control
## The Building Creator's pearl-glass shell (BC1.4, lane H).
##
## The HUD renders a session snapshot and submits named intents. It holds no draft,
## prices no work and imports no system script. Each control sits on a GlassPanel
## that stops its own clicks; the full-rect root ignores the pointer, so a drag
## between panels still reaches the Studio camera behind.
##
## Snapshot fields (DESIGN.md "Studio input and HUD"): session_mode, tab_id,
## tool_id, story_id, stories, selection, catalog, issues, estimated_cents,
## apply_quote, can_apply, can_undo, can_redo, dirty. An absent field degrades to an
## honest empty value; a later wave may add fields without an edit here.
##
## Catalog rows are CreatorCatalog rows. Story rows accept a dictionary (id, label,
## height_m, linked) or a bare id.

signal intent(action: StringName, payload: Dictionary)

const EDGE := 16.0
const TOP_BAR_HEIGHT := 64.0
const SIDE_WIDTH := 320.0
const CATALOG_HEIGHT := 300.0
const MIN_CATALOG_WIDTH := 420.0
const MAX_CATALOG_WIDTH := 760.0
const TILE_GAP := 7.0
const EMPTY_BODY_WIDTH := 360.0
const LIVE_MODE := &"live_lot"
## Camera intents the session forwards to the Studio view. Each names its key.
const VIEW_ACTIONS: Array[Dictionary] = [
	{"id": &"frame_view", "icon": &"ti-focus-centered", "tooltip": "Frame the building (F)"},
	{"id": &"top_view", "icon": &"ti-layout-grid", "tooltip": "Top view (T)"},
	{"id": &"oblique_view", "icon": &"ti-cube", "tooltip": "3/4 view (O)"},
]
## Selections the Delete button can remove.
const DELETABLE_KINDS: Array[StringName] = [&"block", &"component"]

## Darkened status inks: the pure tokens drop below 4.5:1 as 11 px text.
const GOOD_TEXT := Color("1c6b43")
const WARN_TEXT := Color("8a6420")
const BAD_TEXT := Color("a82336")

## Secondary copy on the pearl glass. TEXT_500 and TEXT_400 sit under the 4.5:1
## body floor once the fill composites the scene (FU5/F6; BC1.4 review B4).
## Measured on frame 30 of the 1600 x 900 capture, where the blur chain mixes about
## half the terrain into the panel, the old grey measured 2.2:1. INK_800 is the
## existing ink that clears both bars on that glass: 12 px needs 4.5:1, and
## anti-aliased 10/11 px type loses ink and needs 5.5:1 (FU5/FX2). No token file is
## edited, and both sizes take the same ink for that reason.
const TEXT_SECONDARY := Tokens.INK_800
## The name the under-12 px call sites use; same ink for the reason above.
const TEXT_SMALL := Tokens.INK_800

var _snapshot: Dictionary = {}
var _active_tab: StringName = &"structure"
var _selected_story_id: StringName = &""
var _input_enabled := false
var _built := false
var _has_advisory := false
var _status_text := ""
var _status_tone := 0

var _top_bar: GlassPanel = null
var _side_panel: GlassPanel = null
var _catalog_panel: GlassPanel = null
var _panels: Array[Control] = []

var _brand_caption: Label = null
var _mode_chip: PanelContainer = null
var _mode_label: Label = null
var _tool_label: Label = null
var _status_label: Label = null
var _cost_label: Label = null
var _undo_button: IconButton = null
var _redo_button: IconButton = null
var _close_button: IconButton = null
## On-screen camera controls: the F / T / O keys were invisible without them.
var _view_buttons: Dictionary = {}
## The last size layout_for_size() laid out, so a tool-list change can re-fit the
## catalog height without waiting for a resize.
var _last_viewport := Vector2.ZERO
var _delete_button: Button = null

var _context_kind: Label = null
var _context_title: Label = null
var _context_rows: VBoxContainer = null
var _issues_box: VBoxContainer = null
## The Finishes tab's named paint colours; hidden on every other tab.
var _paint_picker: CreatorPaintPicker = null
var _paint_rule: ColorRect = null
var _story_count: Label = null
var _story_scroll: ScrollContainer = null
var _story_list: VBoxContainer = null
var _story_buttons: Dictionary = {}
var _story_signature := "<unset>"
## The story the player picked, kept until the session publishes it or names another.
## A debounced session still returns the old snapshot; that stale value must not
## undo the click before the intent leaves.
var _pending_story_id: StringName = &""
## The story_id of the last snapshot applied, so a real move is told from a stale one.
var _snapshot_story_id: StringName = &""
var _quote_box: VBoxContainer = null
var _quote_caption: Label = null
var _quote_label: Label = null
var _quote_meta: Label = null
var _ack_button: Button = null
var _save_button: Button = null
var _primary_button: Button = null

var _catalog_title: Label = null
var _tab_hint: Label = null
var _tab_row: HFlowContainer = null
var _tabs: Dictionary = {}
var _tool_scroll: ScrollContainer = null
var _tool_grid: GridContainer = null
var _empty_center: CenterContainer = null
var _empty_icon: TextureRect = null
var _empty_title: Label = null
var _empty_body: Label = null
var _tool_tiles: Dictionary = {}
var _tool_signature := "<unset>"


func _enter_tree() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if theme == null:
		theme = ThemeBuilder.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_ensure_built()
	# IconButton defaults to FOCUS_NONE; the creator is keyboard usable.
	_restore_focus_modes()
	set_process_unhandled_input(_input_enabled)
	var viewport := get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_on_viewport_resized):
		viewport.size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()


func _exit_tree() -> void:
	var viewport := get_viewport()
	if viewport != null and viewport.size_changed.is_connected(_on_viewport_resized):
		viewport.size_changed.disconnect(_on_viewport_resized)


func _unhandled_input(event: InputEvent) -> void:
	if not handle_shortcut(event):
		return
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


# --- snapshots --------------------------------------------------------------

func apply_snapshot(snapshot: Dictionary) -> void:
	_ensure_built()
	_snapshot = snapshot.duplicate(true)
	var raw_tab: Variant = _snapshot.get("tab_id", null)
	if raw_tab != null:
		var tab_id := StringName(str(raw_tab))
		if CreatorCatalog.has_tab(tab_id):
			_active_tab = tab_id
	_refresh()


func get_active_tab() -> StringName:
	return _active_tab


func get_estimated_text() -> String:
	return _cost_label.text if _cost_label != null else ""


func get_status_text() -> String:
	return _status_text


## Set by the host while a session is bound. A stale line is never left behind.
func set_status(text: String, tone: int = 0) -> void:
	_status_text = text
	_status_tone = tone
	_sync_status()


# --- intent surface ---------------------------------------------------------

func select_tab(id: StringName) -> void:
	if not CreatorCatalog.has_tab(id):
		return
	if id == _active_tab:
		_sync_tabs()
		return
	_active_tab = id
	_refresh()
	intent.emit(&"select_tab", {"tab_id": id})


func select_story(id: StringName) -> void:
	if id == &"":
		return
	_selected_story_id = id
	_pending_story_id = id
	_sync_story_selection()
	intent.emit(&"select_story", {"story_id": id})


## Drop an optimistic story pick and follow the snapshot again. The host calls this
## when a session refuses an intent or a new session binds, so a refused or dead
## pick is never left pressed.
func clear_pending_story() -> void:
	_pending_story_id = &""
	var raw_story: Variant = _snapshot.get("story_id", null)
	_selected_story_id = StringName(str(raw_story)) if raw_story != null else &""
	_snapshot_story_id = _selected_story_id
	_sync_story_selection()


## Keyboard and Esc handling. Consumes creator shortcuts only while a session is
## bound, so the district keeps Ctrl+Z when the creator is closed.
func handle_shortcut(event: InputEvent) -> bool:
	if not _input_enabled or event == null:
		return false
	if event.is_action_pressed(&"ui_cancel"):
		intent.emit(&"request_close", {})
		return true
	if event.is_action_pressed(&"undo", false, true):
		if _can_undo():
			intent.emit(&"undo", {})
		return true
	if event.is_action_pressed(&"redo", false, true):
		if _can_redo():
			intent.emit(&"redo", {})
		return true
	return false


func set_input_enabled(value: bool) -> void:
	_input_enabled = value
	set_process_unhandled_input(value)


# --- layout -----------------------------------------------------------------

## Explicit layout for a viewport size, public so the laptop and desktop sizes are
## testable without a window. Panels dock to the edges and leave the middle of the
## screen for the camera canvas.
func layout_for_size(viewport: Vector2) -> void:
	_ensure_built()
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	_last_viewport = viewport
	_top_bar.position = Vector2(EDGE, EDGE)
	_top_bar.size = Vector2(maxf(viewport.x - EDGE * 2.0, 200.0), TOP_BAR_HEIGHT)

	var side_width := clampf(viewport.x * 0.28, 260.0, SIDE_WIDTH)
	if viewport.x < 760.0:
		side_width = maxf(viewport.x * 0.34, 220.0)
	var catalog_width := clampf(
		viewport.x - side_width - EDGE * 3.0, MIN_CATALOG_WIDTH, MAX_CATALOG_WIDTH
	)
	catalog_width = minf(catalog_width, maxf(viewport.x - EDGE * 2.0, 200.0))
	var columns := int(floor((catalog_width - 32.0 + TILE_GAP) / (float(Tokens.TOOL_TILE_W) + TILE_GAP)))
	_tool_grid.columns = clampi(columns, 3, 8)
	var catalog_height := minf(
		catalog_fit_height(catalog_width), maxf(viewport.y - TOP_BAR_HEIGHT - EDGE * 3.0, 180.0)
	)
	_catalog_panel.position = Vector2(EDGE, viewport.y - EDGE - catalog_height)
	_catalog_panel.size = Vector2(catalog_width, catalog_height)

	_side_panel.position = Vector2(viewport.x - EDGE - side_width, EDGE + TOP_BAR_HEIGHT + EDGE)
	_side_panel.size = Vector2(
		side_width, maxf(viewport.y - (EDGE * 2.0 + TOP_BAR_HEIGHT + EDGE), 200.0)
	)

	_brand_caption.visible = viewport.x >= 980.0
	_status_label.visible = viewport.x >= 1140.0 and not _status_text.is_empty()


## The catalog's height for its content at `width`, capped at CATALOG_HEIGHT. One
## row of tools no longer reserves a 300 px panel over the camera canvas; a tab
## with more rows grows up to the cap and scrolls past it.
func catalog_fit_height(width: float) -> float:
	_ensure_built()
	var inner := maxf(width - 32.0, 1.0)
	var height := 24.0 # margin, top and bottom
	height += _catalog_title.get_combined_minimum_size().y + 8.0
	height += _text_height(_tab_hint, inner) + 8.0
	height += _flow_height(_tab_row, inner) + 8.0
	height += 1.0 + 8.0 # rule
	if _empty_center.visible:
		height += maxf(_empty_center.get_combined_minimum_size().y, 96.0)
	else:
		var count := maxi(_tool_tiles.size(), 1)
		var rows := ceili(float(count) / float(maxi(_tool_grid.columns, 1)))
		height += float(rows) * float(Tokens.TOOL_TILE_H) + float(rows - 1) * TILE_GAP + 4.0
	# Never below what the panel itself needs, or Godot grows it past the bottom edge.
	height = maxf(height, _catalog_panel.get_combined_minimum_size().y)
	return clampf(height, 180.0, CATALOG_HEIGHT)


func _text_height(label: Label, width: float) -> float:
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	if font == null or label.text.is_empty():
		return 0.0
	var line := font.get_height(font_size)
	var text_width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return line * maxf(1.0, ceilf(text_width / maxf(width, 1.0)))


## Rows an HFlowContainer wraps to at `width`, as a height.
func _flow_height(flow: HFlowContainer, width: float) -> float:
	var gap_h := float(flow.get_theme_constant("h_separation"))
	var gap_v := float(flow.get_theme_constant("v_separation"))
	var x := 0.0
	var row_height := 0.0
	var total := 0.0
	for child in flow.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		var size := control.get_combined_minimum_size()
		if x > 0.0 and x + size.x > width:
			total += row_height + gap_v
			x = 0.0
			row_height = 0.0
		x += size.x + gap_h
		row_height = maxf(row_height, size.y)
	return total + row_height


func get_panels() -> Array[Control]:
	var out: Array[Control] = []
	out.append_array(_panels)
	return out


func get_panel_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for panel in _panels:
		out.append(Rect2(panel.position, panel.size))
	return out


# --- accessors for tests and the host ---------------------------------------

func get_tab_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(CreatorCatalog.TAB_IDS)
	return out


func get_tab_button(id: StringName) -> Button:
	_ensure_built()
	return _tabs.get(id) as Button


func get_visible_tabs() -> int:
	return _tabs.size()


func get_paint_picker() -> CreatorPaintPicker:
	return _paint_picker


func get_tool_tile(id: StringName) -> CreatorToolTile:
	return _tool_tiles.get(id) as CreatorToolTile


func get_visible_tools() -> int:
	return _tool_tiles.size()


func get_story_button(id: StringName) -> Button:
	return _story_buttons.get(id) as Button


func get_story_count() -> int:
	return _story_buttons.size()


func get_cost_label() -> Label:
	_ensure_built()
	return _cost_label


func get_mode_chip() -> PanelContainer:
	_ensure_built()
	return _mode_chip


func get_mode_label() -> Label:
	_ensure_built()
	return _mode_label


func get_undo_button() -> IconButton:
	_ensure_built()
	return _undo_button


func get_redo_button() -> IconButton:
	_ensure_built()
	return _redo_button


func get_close_button() -> IconButton:
	_ensure_built()
	return _close_button


func get_action_button(id: StringName) -> Button:
	_ensure_built()
	match id:
		&"save_template":
			return _save_button
		&"save_and_place", &"apply_lot":
			return _primary_button
		&"acknowledge_advisories":
			return _ack_button
	return null


func get_tool_columns() -> int:
	_ensure_built()
	return _tool_grid.columns


func get_tool_state_text() -> String:
	_ensure_built()
	return _tool_label.text if _tool_label != null else ""


func get_context_title_text() -> String:
	_ensure_built()
	return _context_title.text if _context_title != null else ""


func get_context_row_count() -> int:
	_ensure_built()
	return _context_rows.get_child_count() if _context_rows != null else 0


func get_issue_row_count() -> int:
	_ensure_built()
	return _issues_box.get_child_count() if _issues_box != null else 0


func get_empty_title_text() -> String:
	_ensure_built()
	return _empty_title.text if _empty_title != null else ""


## The two secondary-copy labels a readability check must read: both sit on the
## glass, not on an opaque pill, so their ink is measured against the composite.
func get_empty_body_label() -> Label:
	_ensure_built()
	return _empty_body


func get_tab_hint_label() -> Label:
	_ensure_built()
	return _tab_hint


func is_empty_state_visible() -> bool:
	_ensure_built()
	return _empty_center != null and _empty_center.visible


# --- build ------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_build_top_bar()
	_build_side_panel()
	_build_catalog_panel()
	_sync_mode()
	_sync_tabs()
	_sync_catalog_header()
	_sync_tool_state()
	_sync_paint()
	_sync_tools()
	_sync_stories()
	_sync_cost()
	_sync_actions()
	_sync_status()
	if is_inside_tree():
		layout_for_size(get_viewport_rect().size)


func _build_top_bar() -> void:
	_top_bar = _make_panel("CreatorTopBar")
	var margin := _margin(16, 10)
	_top_bar.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	row.add_child(_tinted_icon(&"ti-building-cottage", 22.0, Tokens.INK_700))

	var brand := VBoxContainer.new()
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand.add_theme_constant_override("separation", 1)
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(brand)
	brand.add_child(_label("Building Creator", &"DisplayLabel", Tokens.FS_HEAD, Tokens.TEXT_900))
	_brand_caption = _label("Studio", &"NumericLabel", Tokens.FS_MICRO, TEXT_SMALL)
	_brand_caption.clip_text = true
	_brand_caption.custom_minimum_size.x = 196.0
	brand.add_child(_brand_caption)

	row.add_child(_vrule(30.0))
	var chip := _make_chip("Studio")
	_mode_chip = chip["panel"] as PanelContainer
	_mode_label = chip["label"] as Label
	_mode_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_mode_chip)
	row.add_child(_vrule(30.0))

	row.add_child(_tinted_icon(&"ti-hammer", 16.0, Tokens.INK_700))
	var tool_box := VBoxContainer.new()
	tool_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tool_box.add_theme_constant_override("separation", 1)
	tool_box.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(tool_box)
	tool_box.add_child(_label("TOOL", &"TrackedLabel", Tokens.FS_MICRO, TEXT_SMALL))
	_tool_label = _label("No tool", &"NumericStrong", Tokens.FS_CAPTION, Tokens.TEXT_900)
	tool_box.add_child(_tool_label)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_status_label = _label("", &"NumericLabel", Tokens.FS_TINY, TEXT_SMALL)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.clip_text = true
	_status_label.custom_minimum_size.x = 160.0
	row.add_child(_status_label)

	row.add_child(_vrule(30.0))
	var cost_box := VBoxContainer.new()
	cost_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_box.add_theme_constant_override("separation", 1)
	cost_box.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(cost_box)
	var cost_caption := _label("ESTIMATED", &"TrackedLabel", Tokens.FS_MICRO, TEXT_SMALL)
	cost_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cost_box.add_child(cost_caption)
	_cost_label = _label(HudFormat.format_money(0), &"NumericStrong", Tokens.FS_HEAD, Tokens.TEXT_900)
	_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cost_box.add_child(_cost_label)

	row.add_child(_vrule(30.0))
	for view in VIEW_ACTIONS:
		_view_buttons[view["id"]] = _icon_button(
			row, view["icon"], view["tooltip"], _on_view_pressed.bind(view["id"])
		)
	row.add_child(_vrule(30.0))
	# Distinct glyphs, not one "rotate" icon mirrored: undo and redo must read apart.
	_undo_button = _icon_button(row, &"ti-arrow-back-up", "Undo (Ctrl+Z)", _on_undo_pressed)
	_redo_button = _icon_button(row, &"ti-arrow-forward-up", "Redo (Ctrl+Shift+Z)", _on_redo_pressed)
	_close_button = _icon_button(row, &"ti-x", "Close the creator (Esc)", _on_close_pressed)


func _build_side_panel() -> void:
	_side_panel = _make_panel("CreatorSidePanel")
	var margin := _margin(14, 14)
	_side_panel.add_child(margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	column.add_child(_section("CONTEXT"))
	_context_kind = _label("SELECTION", &"TrackedLabel", Tokens.FS_MICRO, TEXT_SMALL)
	column.add_child(_context_kind)
	_context_title = _wrapped_label(
		"Nothing selected", &"DisplayLabel", Tokens.FS_LABEL, Tokens.TEXT_900, 280.0
	)
	column.add_child(_context_title)
	_context_rows = VBoxContainer.new()
	_context_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_context_rows.add_theme_constant_override("separation", 3)
	column.add_child(_context_rows)
	_delete_button = _wide_button("Delete selected", &"PillButton", _on_delete_pressed)
	_delete_button.tooltip_text = "Delete the selected block or wall (Del)"
	_delete_button.visible = false
	column.add_child(_delete_button)
	_issues_box = VBoxContainer.new()
	_issues_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_issues_box.add_theme_constant_override("separation", 3)
	column.add_child(_issues_box)

	column.add_child(_hrule())

	_paint_picker = CreatorPaintPicker.new()
	_paint_picker.name = "PaintPicker"
	_paint_picker.visible = false
	# The colour list takes most of the spare height while it is shown; the story
	# list keeps its minimum and a share.
	_paint_picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_paint_picker.size_flags_stretch_ratio = 3.0
	_paint_picker.color_picked.connect(_on_paint_picked)
	column.add_child(_paint_picker)
	_paint_rule = _hrule()
	_paint_rule.visible = false
	column.add_child(_paint_rule)

	var story_head := HBoxContainer.new()
	story_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	story_head.add_theme_constant_override("separation", 8)
	column.add_child(story_head)
	story_head.add_child(_section("STORIES"))
	var story_spacer := Control.new()
	story_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	story_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	story_head.add_child(story_spacer)
	_story_count = _label("0", &"NumericLabel", Tokens.FS_TINY, TEXT_SMALL)
	story_head.add_child(_story_count)

	_story_scroll = ScrollContainer.new()
	_story_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_story_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_story_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_story_scroll.follow_focus = true
	_story_scroll.custom_minimum_size.y = 96.0
	_story_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_story_scroll)
	_story_list = VBoxContainer.new()
	_story_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_story_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_story_list.add_theme_constant_override("separation", 4)
	_story_scroll.add_child(_story_list)

	column.add_child(_hrule())

	_quote_box = VBoxContainer.new()
	_quote_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quote_box.add_theme_constant_override("separation", 1)
	column.add_child(_quote_box)
	_quote_caption = _label("QUOTE", &"TrackedLabel", Tokens.FS_MICRO, TEXT_SMALL)
	_quote_box.add_child(_quote_caption)
	_quote_label = _label(HudFormat.format_money(0), &"NumericStrong", Tokens.FS_HEAD, Tokens.TEXT_900)
	_quote_box.add_child(_quote_label)
	_quote_meta = _label("", &"NumericLabel", Tokens.FS_MICRO, TEXT_SMALL)
	_quote_box.add_child(_quote_meta)

	_ack_button = _wide_button("Acknowledge advisories", &"PillButton", _on_ack_pressed)
	_ack_button.tooltip_text = "Accept the advisory warnings for the current quote"
	_ack_button.visible = false
	column.add_child(_ack_button)
	_save_button = _wide_button("Save to Library", &"PillButton", _on_save_pressed)
	_save_button.tooltip_text = "Save this design to the library and stay in the session"
	column.add_child(_save_button)
	_primary_button = _wide_button("Save & Place", &"PrimaryButton", _on_primary_pressed)
	column.add_child(_primary_button)


func _build_catalog_panel() -> void:
	_catalog_panel = _make_panel("CreatorCatalogPanel")
	var margin := _margin(16, 12)
	_catalog_panel.add_child(margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	column.add_child(head)
	head.add_child(_section("CATALOG"))
	var head_spacer := Control.new()
	head_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_spacer)
	_catalog_title = _label("Structure", &"DisplayLabel", Tokens.FS_LABEL, Tokens.TEXT_900)
	head.add_child(_catalog_title)

	_tab_hint = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, TEXT_SMALL, 720.0)
	column.add_child(_tab_hint)

	_tab_row = HFlowContainer.new()
	_tab_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tab_row.add_theme_constant_override("h_separation", 6)
	_tab_row.add_theme_constant_override("v_separation", 6)
	_tab_row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	column.add_child(_tab_row)
	_build_tabs()

	column.add_child(_hrule())

	_tool_scroll = ScrollContainer.new()
	_tool_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_tool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tool_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_tool_scroll.follow_focus = true
	_tool_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_tool_scroll)
	_tool_grid = GridContainer.new()
	_tool_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tool_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tool_grid.add_theme_constant_override("h_separation", int(TILE_GAP))
	_tool_grid.add_theme_constant_override("v_separation", int(TILE_GAP))
	_tool_grid.columns = 7
	_tool_scroll.add_child(_tool_grid)

	_empty_center = CenterContainer.new()
	_empty_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_center.visible = false
	column.add_child(_empty_center)
	_build_empty_state()


func _build_empty_state() -> void:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.custom_minimum_size.x = EMPTY_BODY_WIDTH
	_empty_center.add_child(box)

	_empty_icon = _tinted_icon(&"ti-square-rounded", 26.0, Tokens.TEXT_400)
	_empty_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(_empty_icon)
	_empty_title = _wrapped_label(
		"", &"DisplayLabel", Tokens.FS_LABEL, Tokens.TEXT_900, EMPTY_BODY_WIDTH
	)
	_empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_empty_title)
	_empty_body = _wrapped_label(
		"", &"NumericLabel", Tokens.FS_CAPTION, TEXT_SECONDARY, EMPTY_BODY_WIDTH
	)
	_empty_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_empty_body)


func _build_tabs() -> void:
	for id in CreatorCatalog.TAB_IDS:
		var button := Button.new()
		button.name = "Tab_%s" % id
		button.text = CreatorCatalog.tab_label(id)
		button.toggle_mode = true
		button.theme_type_variation = &"PillButton"
		button.focus_mode = Control.FOCUS_ALL
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.tooltip_text = "%s — %s" % [CreatorCatalog.tab_label(id), CreatorCatalog.tab_hint(id)]
		button.pressed.connect(_on_tab_pressed.bind(id))
		_tab_row.add_child(button)
		_tabs[id] = button


# --- sync -------------------------------------------------------------------

func _refresh() -> void:
	if not _built:
		return
	_sync_mode()
	_sync_tabs()
	_sync_catalog_header()
	_sync_tool_state()
	_sync_paint()
	_sync_tools()
	_sync_stories()
	_sync_context()
	_sync_cost()
	_sync_actions()
	_sync_status()


func _sync_mode() -> void:
	if _mode_label == null:
		return
	var live := _mode_id() == LIVE_MODE
	_mode_label.text = "Live lot" if live else "Studio"
	var dirty := bool(_snapshot.get("dirty", false))
	if live:
		_brand_caption.text = "Live lot · draft, not applied" if dirty else "Live lot · city unchanged"
	else:
		_brand_caption.text = "Studio · unsaved changes" if dirty else "Studio · saved"


func _sync_tabs() -> void:
	for id in _tabs:
		var button := _tabs[id] as Button
		if button == null:
			continue
		button.set_pressed_no_signal(StringName(id) == _active_tab)


func _sync_catalog_header() -> void:
	if _catalog_title == null:
		return
	_catalog_title.text = CreatorCatalog.tab_label(_active_tab)
	_tab_hint.text = CreatorCatalog.tab_hint(_active_tab)
	_empty_icon.texture = Icons.get_icon(CreatorCatalog.tab_icon(_active_tab))


func _sync_tool_state() -> void:
	if _tool_label == null:
		return
	var tool_id := StringName(str(_snapshot.get("tool_id", &"")))
	if tool_id == &"":
		_tool_label.text = "No tool"
		return
	var catalog: Variant = _snapshot.get("catalog", {})
	var label := ""
	for entry in CreatorCatalog.entries_for(catalog, _active_tab):
		if StringName(str(entry.get("id", &""))) == tool_id:
			label = str(entry.get("label", ""))
			break
	if label.is_empty():
		# The active tab owns no such tool. Only an early, catalog-less session may
		# keep the humanised id; otherwise the tab is honest about having no tool.
		label = CreatorCatalog.humanize(tool_id) if not CreatorCatalog.has_any_entries(catalog) else ""
	_tool_label.text = label if not label.is_empty() else "No tool"


## The paint section shows on the Finishes tab whenever the session publishes a
## palette. The pick itself is the snapshot's `paint_color`.
func _sync_paint() -> void:
	if _paint_picker == null:
		return
	var palette := CreatorPalette.normalize(_snapshot.get("paint_palette", null))
	var shown := _active_tab == &"finishes" and not palette.is_empty()
	_paint_picker.visible = shown
	_paint_rule.visible = shown
	if shown:
		_paint_picker.apply(palette, CreatorPalette.selection(palette, _snapshot.get("paint_color", null)))


## The paint colour the finish swatches preview, or null for natural colours.
func _paint_preview() -> Variant:
	var palette := CreatorPalette.normalize(_snapshot.get("paint_palette", null))
	if palette.is_empty():
		return null
	var pick := CreatorPalette.selection(palette, _snapshot.get("paint_color", null))
	return pick.get("color", null)


func _sync_tools() -> void:
	if _tool_grid == null:
		return
	var entries := CreatorCatalog.entries_for(_snapshot.get("catalog", {}), _active_tab)
	var paint: Variant = _paint_preview()
	if paint is Color:
		for entry in entries:
			entry["swatch"] = CreatorPalette.painted_swatch(entry.get("swatch", {}), paint as Color)
	var signature := _tool_signature_for(entries)
	if signature == _tool_signature:
		_sync_tool_selection()
		return
	_tool_signature = signature

	var keep_focus := _focused_tool_id()
	for child in _tool_grid.get_children():
		_tool_grid.remove_child(child)
		child.queue_free()
	_tool_tiles.clear()
	for entry in entries:
		var tile := CreatorToolTile.new()
		tile.name = "Tool_%s" % str(entry.get("id", &""))
		_tool_grid.add_child(tile)
		tile.setup(entry)
		tile.pressed.connect(_on_tool_pressed)
		var tool_id := StringName(str(entry.get("id", &"")))
		_tool_tiles[tool_id] = tile

	var empty := entries.is_empty()
	_tool_scroll.visible = not empty
	_empty_center.visible = empty
	if empty:
		_empty_title.text = CreatorCatalog.empty_title(_active_tab)
		_empty_body.text = CreatorCatalog.empty_body(_active_tab)
	_sync_tool_selection(keep_focus)
	# The tile count decides the catalog height.
	if _last_viewport != Vector2.ZERO:
		layout_for_size(_last_viewport)


func _sync_tool_selection(keep_focus: StringName = &"") -> void:
	if keep_focus != &"":
		var keep := _tool_tiles.get(keep_focus) as CreatorToolTile
		if keep != null and is_inside_tree():
			keep.grab_focus()
	var tool_id := StringName(str(_snapshot.get("tool_id", &"")))
	for id in _tool_tiles:
		var tile := _tool_tiles[id] as CreatorToolTile
		if tile != null:
			tile.set_selected(StringName(id) == tool_id)
	if tool_id != &"":
		var active := _tool_tiles.get(tool_id) as CreatorToolTile
		if active != null and _tool_scroll.visible:
			_tool_scroll.ensure_control_visible(active)


func _sync_stories() -> void:
	if _story_list == null:
		return
	var stories := _parse_stories(_snapshot.get("stories", []))
	var signature := _story_signature_for(stories)
	if signature != _story_signature:
		_story_signature = signature
		var keep_focus := _focused_story_id()
		for child in _story_list.get_children():
			_story_list.remove_child(child)
			child.queue_free()
		_story_buttons.clear()
		for story in stories:
			var story_id := StringName(str(story.get("id", &"")))
			var button := Button.new()
			button.name = "Story_%s" % str(story_id)
			button.text = _story_text(story)
			button.toggle_mode = true
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.theme_type_variation = &"PillButton"
			button.focus_mode = Control.FOCUS_ALL
			button.custom_minimum_size.y = 28.0
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.clip_text = true
			button.tooltip_text = "Select story %s" % str(story.get("label", "1"))
			button.pressed.connect(_on_story_pressed.bind(story_id))
			_story_list.add_child(button)
			_story_buttons[story_id] = button
		if stories.is_empty():
			var none := _label("No stories yet", &"NumericLabel", Tokens.FS_TINY, TEXT_SMALL)
			_story_list.add_child(none)
		if keep_focus != &"":
			var keep := _story_buttons.get(keep_focus) as Button
			if keep != null and is_inside_tree():
				keep.grab_focus()
	_story_count.text = str(stories.size())

	var raw_story: Variant = _snapshot.get("story_id", null)
	var snapshot_story := StringName(str(raw_story)) if raw_story != null else &""
	if _pending_story_id != &"":
		if snapshot_story == _pending_story_id:
			# The session published the pick; it is no longer optimistic.
			_pending_story_id = &""
		elif snapshot_story != _snapshot_story_id:
			# The active story really moved (undo, or another actor): follow it.
			_pending_story_id = &""
	if _pending_story_id == &"" and snapshot_story != &"":
		_selected_story_id = snapshot_story
	_snapshot_story_id = snapshot_story
	_sync_story_selection()


## Paint the pressed row without reading the snapshot: select_story() calls this
## before the session has answered.
func _sync_story_selection() -> void:
	for id in _story_buttons:
		var button := _story_buttons[id] as Button
		if button == null:
			continue
		var active := StringName(id) == _selected_story_id
		button.set_pressed_no_signal(active)
		if active and _story_scroll != null and is_inside_tree():
			_story_scroll.ensure_control_visible(button)


func _sync_context() -> void:
	if _context_title == null:
		return
	for child in _context_rows.get_children():
		_context_rows.remove_child(child)
		child.queue_free()
	for child in _issues_box.get_children():
		_issues_box.remove_child(child)
		child.queue_free()

	var selection := _selection()
	var kind := StringName(str(selection.get("kind", &"")))
	_context_kind.text = str(kind).to_upper() if kind != &"" else "SELECTION"
	if _delete_button != null:
		_delete_button.visible = DELETABLE_KINDS.has(kind)
	var title := str(selection.get("label", selection.get("title", ""))).strip_edges()
	if title.is_empty() and kind != &"":
		title = CreatorCatalog.humanize(kind)
	_context_title.text = title if not title.is_empty() else "Nothing selected"
	if title.is_empty():
		_context_rows.add_child(
			_wrapped_label(
				"Pick a block or a wall to see its properties.",
				&"NumericLabel",
				Tokens.FS_TINY,
				TEXT_SMALL,
				280.0
			)
		)

	for raw in _as_array(selection.get("rows", [])):
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var tone := int(row.get("tone", 0))
		_add_context_row(
			str(row.get("label", "")),
			str(row.get("value", "")),
			tone
		)

	var issues := _issues()
	_has_advisory = false
	if issues.is_empty():
		_issues_box.add_child(
			_label("No issues", &"NumericLabel", Tokens.FS_TINY, TEXT_SMALL)
		)
	for raw in issues:
		var issue: Dictionary = raw
		var blocking := StringName(str(issue.get("severity", "advisory"))) == &"blocking"
		if not blocking:
			_has_advisory = true
		var prefix := "Blocking: " if blocking else "Warning: "
		var reason := str(issue.get("reason", "")).strip_edges()
		if reason.is_empty():
			reason = "check the draft"
		_issues_box.add_child(
			_wrapped_label(
				prefix + reason,
				&"NumericLabel",
				Tokens.FS_TINY,
				BAD_TEXT if blocking else WARN_TEXT,
				280.0
			)
		)


func _sync_cost() -> void:
	if _cost_label == null:
		return
	var cents := _estimated_cents()
	_cost_label.text = HudFormat.format_money(cents)
	var quote := _quote()
	var live := _mode_id() == LIVE_MODE
	_quote_box.visible = live or not quote.is_empty()
	if not _quote_box.visible:
		return
	_quote_caption.text = "APPLIED CHARGE" if live else "SITE-ADJUSTED QUOTE"
	var total: Variant = quote.get("total_cents", cents)
	_quote_label.text = HudFormat.format_money(int(total) if total is int or total is float else cents)
	var revision: Variant = quote.get("revision", null)
	if revision != null:
		_quote_meta.text = "Quote revision %d" % int(revision)
	else:
		_quote_meta.text = "No quote revision"


func _sync_actions() -> void:
	if _primary_button == null:
		return
	var live := _mode_id() == LIVE_MODE
	var quote := _quote()
	_primary_button.text = "Apply to district" if live else "Save & Place"
	_primary_button.tooltip_text = (
		"Apply this draft as one city change" if live else "Place this design in the district"
	)
	var can_apply := false
	var raw: Variant = _snapshot.get("can_apply", null)
	if raw != null:
		can_apply = bool(raw)
	_primary_button.disabled = live and not can_apply
	if live and not can_apply:
		_primary_button.tooltip_text = "Apply is not available for this draft yet"

	_ack_button.visible = live and _has_advisory and not quote.is_empty()

	_undo_button.disabled = not _can_undo()
	_redo_button.disabled = not _can_redo()
	_undo_button.refresh_tint()
	_redo_button.refresh_tint()


func _sync_status() -> void:
	if _status_label == null:
		return
	_status_label.text = _status_text
	_status_label.visible = not _status_text.is_empty() and get_viewport_rect().size.x >= 1140.0
	_status_label.add_theme_color_override("font_color", _tone_color(_status_tone))


# --- small builders ---------------------------------------------------------

func _make_panel(panel_name: String) -> GlassPanel:
	var panel := GlassPanel.new()
	panel.name = panel_name
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	_panels.append(panel)
	return panel


func _make_chip(text: String) -> Dictionary:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Tokens.INK_900
	box.set_corner_radius_all(Tokens.R_SM)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", box)
	var label := _label(text, &"NumericStrong", Tokens.FS_TINY, Tokens.PEARL_0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(label)
	return {"panel": panel, "label": label}


func _label(text: String, variation: StringName, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	if variation != &"":
		label.theme_type_variation = variation
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _wrapped_label(
	text: String, variation: StringName, font_size: int, color: Color, width: float
) -> Label:
	var label := _label(text, variation, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A wrapping Label reports its height at its CURRENT width. With width 0 the
	# first minimum-size pass would count one line per character and blow the panel
	# up to thousands of pixels, so seed a real width before the container asks.
	label.size = Vector2(maxf(width, 1.0), 0.0)
	return label


func _section(text: String) -> Label:
	return _label(text, &"TrackedLabel", Tokens.FS_MICRO, TEXT_SMALL)


func _tinted_icon(icon_name: StringName, size_px: float, tint: Color) -> TextureRect:
	var rect := TextureRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.texture = Icons.get_icon(icon_name)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(size_px, size_px)
	# Tint through the one icon shader: the SVGs are black.
	var material := ShaderMaterial.new()
	material.shader = preload("res://ui/theme/shaders/icon_tint.gdshader")
	material.set_shader_parameter("tint", tint)
	rect.material = material
	return rect


func _icon_button(
	parent: Node, icon_name: StringName, tooltip: String, callback: Callable
) -> IconButton:
	var button := IconButton.new()
	parent.add_child(button)
	button.custom_minimum_size = Vector2(30, 30)
	button.setup(icon_name, tooltip, 16.0)
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(callback)
	return button


func _wide_button(text: String, variation: StringName, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = variation
	button.custom_minimum_size.y = 30.0
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	button.pressed.connect(callback)
	return button


func _margin(h: int, v: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", h)
	margin.add_theme_constant_override("margin_right", h)
	margin.add_theme_constant_override("margin_top", v)
	margin.add_theme_constant_override("margin_bottom", v)
	return margin


func _hrule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = Tokens.LINE_STRONG
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size.y = 1.0
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return rule


func _vrule(height: float) -> ColorRect:
	var rule := ColorRect.new()
	rule.color = Tokens.LINE_STRONG
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(1.0, height)
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return rule


func _add_context_row(label_text: String, value_text: String, tone: int) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	_context_rows.add_child(row)
	var caption := _label(label_text, &"NumericLabel", Tokens.FS_TINY, TEXT_SMALL)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.clip_text = true
	row.add_child(caption)
	var value := _label(value_text, &"NumericStrong", Tokens.FS_TINY, _tone_color(tone))
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)


# --- input handlers ---------------------------------------------------------

func _on_tab_pressed(id: StringName) -> void:
	select_tab(id)


func _on_tool_pressed(id: StringName) -> void:
	intent.emit(&"select_tool", {"tool_id": id})


func _on_paint_picked(color_id: StringName) -> void:
	intent.emit(&"select_paint_color", {"color_id": color_id})


func _on_story_pressed(id: StringName) -> void:
	select_story(id)


func _on_view_pressed(view_id: StringName) -> void:
	intent.emit(view_id, {})


func _on_delete_pressed() -> void:
	intent.emit(&"delete_selection", {})


func _on_undo_pressed() -> void:
	if _can_undo():
		intent.emit(&"undo", {})


func _on_redo_pressed() -> void:
	if _can_redo():
		intent.emit(&"redo", {})


func _on_save_pressed() -> void:
	intent.emit(&"save_template", {})


func _on_ack_pressed() -> void:
	intent.emit(&"acknowledge_advisories", {"quote_revision": _quote_revision()})


func _on_primary_pressed() -> void:
	if _mode_id() == LIVE_MODE:
		intent.emit(&"apply_lot", {"quote_revision": _quote_revision()})
	else:
		intent.emit(&"save_and_place", {})


func _on_close_pressed() -> void:
	intent.emit(&"request_close", {})


func _on_viewport_resized() -> void:
	if not is_inside_tree():
		return
	layout_for_size(get_viewport_rect().size)


func _restore_focus_modes() -> void:
	var buttons: Array = [_undo_button, _redo_button, _close_button]
	buttons.append_array(_view_buttons.values())
	for button in buttons:
		var icon_button := button as IconButton
		if icon_button != null:
			icon_button.focus_mode = Control.FOCUS_ALL


# --- snapshot helpers -------------------------------------------------------

func _mode_id() -> StringName:
	var raw: Variant = _snapshot.get("session_mode", &"studio")
	var text := str(raw).to_lower().strip_edges()
	if text == "live_lot" or text == "live":
		return LIVE_MODE
	return &"studio"


func _can_undo() -> bool:
	return bool(_snapshot.get("can_undo", false))


func _can_redo() -> bool:
	return bool(_snapshot.get("can_redo", false))


func _estimated_cents() -> int:
	var raw: Variant = _snapshot.get("estimated_cents", 0)
	if raw is int or raw is float:
		return int(raw)
	return 0


func _quote() -> Dictionary:
	var raw: Variant = _snapshot.get("apply_quote", null)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


func _quote_revision() -> int:
	var revision: Variant = _quote().get("revision", 0)
	if revision is int or revision is float:
		return int(revision)
	return 0


func _selection() -> Dictionary:
	var raw: Variant = _snapshot.get("selection", null)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


func _issues() -> Array:
	var raw: Variant = _snapshot.get("issues", [])
	if raw is Array:
		var out: Array = []
		for item in raw as Array:
			if item is Dictionary:
				out.append(item)
		return out
	return []


func _as_array(value: Variant) -> Array:
	if value is Array:
		return value as Array
	return []


## Story rows: {id, label, height_m, linked}. A bare id or a number is accepted so
## an early session can publish the minimum.
func _parse_stories(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var index := 0
	for raw in _as_array(value):
		var story_id := &""
		var label := ""
		var height := 0.0
		var linked := false
		if raw is Dictionary:
			var row: Dictionary = raw
			story_id = StringName(str(row.get("id", row.get("story_id", &""))).strip_edges())
			label = str(row.get("label", row.get("name", ""))).strip_edges()
			var raw_height: Variant = row.get("height_m", row.get("height", null))
			if raw_height is int or raw_height is float:
				height = float(raw_height)
			linked = bool(row.get("linked", row.get("is_linked", false)))
		elif raw is String or raw is StringName:
			story_id = StringName(str(raw).strip_edges())
		elif raw is int or raw is float:
			story_id = StringName("story_%d" % int(raw))
			label = str(int(raw))
		if story_id == &"":
			story_id = StringName("story_%d" % (index + 1))
		if label.is_empty():
			label = str(index + 1)
		out.append({"id": story_id, "label": label, "height_m": height, "linked": linked})
		index += 1
	return out


func _story_text(story: Dictionary) -> String:
	var text := str(story.get("label", "1"))
	var height := float(story.get("height_m", 0.0))
	if height > 0.0:
		text += "  ·  %.2f m" % height
	if bool(story.get("linked", false)):
		text += "  ·  linked"
	return text


func _tool_signature_for(entries: Array[Dictionary]) -> String:
	var parts: Array[String] = [String(_active_tab)]
	for entry in entries:
		parts.append(
			"%s|%s|%s|%d|%s|%s" % [
				str(entry.get("id", &"")),
				str(entry.get("label", "")),
				str(entry.get("icon", "")),
				int(bool(entry.get("available", true))),
				str(entry.get("hint", "")),
				str(entry.get("swatch", {})),
			]
		)
	return "\n".join(parts)


func _story_signature_for(stories: Array[Dictionary]) -> String:
	var parts: Array[String] = []
	for story in stories:
		parts.append(
			"%s|%s|%.3f|%d" % [
				str(story.get("id", &"")),
				str(story.get("label", "")),
				float(story.get("height_m", 0.0)),
				int(bool(story.get("linked", false))),
			]
		)
	return "\n".join(parts)


func _focused_tool_id() -> StringName:
	if not is_inside_tree():
		return &""
	var focused := get_viewport().gui_get_focus_owner() if get_viewport() != null else null
	for id in _tool_tiles:
		if _tool_tiles[id] == focused:
			return StringName(id)
	return &""


func _focused_story_id() -> StringName:
	if not is_inside_tree():
		return &""
	var focused := get_viewport().gui_get_focus_owner() if get_viewport() != null else null
	for id in _story_buttons:
		if _story_buttons[id] == focused:
			return StringName(id)
	return &""


func _tone_color(tone: int) -> Color:
	match tone:
		1:
			return GOOD_TEXT
		2:
			return WARN_TEXT
		3:
			return BAD_TEXT
	return Tokens.TEXT_900
