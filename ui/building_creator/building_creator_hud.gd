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
## Docked chrome (user decision 2026-12-10): the Studio uses the district HUD's
## layout. A chip in the top-left corner, a utility bar in the top-right corner,
## the context panel down the right edge and the catalog drawer full width along
## the bottom, all flush with the screen edges and rounded only toward the world.
const TOP_BAR_HEIGHT := 48.0
const SIDE_WIDTH := 320.0
## Main's compact cap: the drawer never grows past 300 px, and a tab with more
## rows scrolls inside it instead of covering the camera canvas.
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
## Catalog collapse glyphs. Both tabler names exist in assets/icons/tabler.
const COLLAPSE_ICON := &"ti-arrows-join"
const EXPAND_ICON := &"ti-arrows-split"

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
var _top_right: GlassPanel = null
var _side_panel: GlassPanel = null
## The context column scrolls inside the panel; the primary actions stay pinned
## below it. A 20-story draft with dozens of issues must not push its buttons off screen.
var _side_scroll: ScrollContainer = null
var _side_content: VBoxContainer = null
var _side_footer: VBoxContainer = null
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
var _design_name: LineEdit
var _last_design_title := ""
var _save_button: Button = null
var _primary_button: Button = null
## BC6.3 — the live-lot price block and the Templates tab surface.
var _live_block: CreatorLiveLotBlock = null
var _templates_panel: CreatorTemplatesPanel = null
var _templates_scroll: ScrollContainer = null
## True after a refused Apply: the next Apply carries an explicit confirmation of
## the changed quote (DESIGN.md "require another confirmation when the price or
## issues change"). A fresh session clears it.
var _quote_review_required := false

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
## Item-family filter per tab (BC4.5). An empty id is "All".
var _family_caption: Label = null
var _family_row: HFlowContainer = null
var _family_buttons: Dictionary = {}
var _family_filters: Dictionary = {}
var _family_signature := "<unset>"
## The active tool's hint, invalid state, swatches, paint scopes and controls.
var _tool_panel: CreatorPanelControls = null
var _catalog_collapse: IconButton = null
var _catalog_collapsed := false
## Per-selection action buttons (BC4.5), under the context rows.
var _context_actions: HFlowContainer = null
var _story_link_note: Label = null
## Chosen swatch per tab, and the paint scope. HUD preferences, not draft state.
var _chosen_swatches: Dictionary = {}
var _paint_scope: StringName = &"face"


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

## The design-space size a physical viewport shows. The project stretches a
## 1600 x 900 canvas onto the window; laying out in raw window pixels made the
## HUD cover 80 % of a 1280 x 720 window and 120 % of a 1920 x 1080 one.
static func logical_size(visible: Vector2, canvas_scale: Vector2) -> Vector2:
	if visible.x <= 0.0 or visible.y <= 0.0:
		return visible
	if canvas_scale.x <= 0.0001 or canvas_scale.y <= 0.0001:
		return visible
	return visible / canvas_scale


func _logical_viewport() -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return get_viewport_rect().size
	# The visible rect is already in canvas units under `canvas_items` stretch, so
	# the physical window size is the value the transform maps from.
	var physical := Vector2(get_window().size) if get_window() != null else get_viewport_rect().size
	return logical_size(physical, viewport.get_final_transform().get_scale())


## Explicit layout for a design-space size, public so the laptop and desktop
## sizes are testable without a window. Panels dock to the edges and leave the
## middle of the screen for the camera canvas.
func layout_for_size(viewport: Vector2) -> void:
	_ensure_built()
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	_last_viewport = viewport
	_brand_caption.visible = viewport.x >= 980.0
	_status_label.visible = viewport.x >= 1140.0 and not _status_text.is_empty()

	# Corner chips, flush with the top edge like the district chip and utility bar.
	var right_width := _top_right.get_combined_minimum_size().x
	var left_width := minf(
		_top_bar.get_combined_minimum_size().x, maxf(viewport.x - right_width - 8.0, 160.0)
	)
	_top_bar.position = Vector2.ZERO
	_top_bar.size = Vector2(left_width, TOP_BAR_HEIGHT)
	_top_right.position = Vector2(viewport.x - right_width, 0.0)
	_top_right.size = Vector2(right_width, TOP_BAR_HEIGHT)

	# The catalog drawer spans the bottom edge, like the district flyout.
	var catalog_width := viewport.x
	var tile_width := _tile_width()
	var columns := int(floor((catalog_width - 32.0 + TILE_GAP) / (tile_width + TILE_GAP)))
	_tool_grid.columns = clampi(columns, 3, 14)
	var catalog_height := minf(
		catalog_fit_height(catalog_width), maxf(viewport.y - TOP_BAR_HEIGHT - 160.0, 180.0)
	)
	_catalog_panel.position = Vector2(0.0, viewport.y - catalog_height)
	_catalog_panel.size = Vector2(catalog_width, catalog_height)

	# The context panel runs down the right edge between the utility bar and the drawer.
	var side_width := clampf(viewport.x * 0.24, 260.0, SIDE_WIDTH)
	if viewport.x < 760.0:
		side_width = maxf(viewport.x * 0.34, 220.0)
	var side_top := TOP_BAR_HEIGHT + EDGE * 0.5
	_side_panel.position = Vector2(viewport.x - side_width, side_top)
	_side_panel.size = Vector2(
		side_width, maxf(_catalog_panel.position.y - side_top - EDGE * 0.5, 160.0)
	)
	_apply_dock_corners()


## Square where a panel meets a screen edge, rounded where it faces the world.
func _apply_dock_corners() -> void:
	var r := Tokens.DOCK_RADIUS
	_top_bar.set_corner_radii(0, 0, r, 0)
	_top_right.set_corner_radii(0, 0, 0, r)
	_side_panel.set_corner_radii(r, 0, 0, r)
	_catalog_panel.set_corner_radii(0, 0, 0, 0)


## The grid's cell width: the swatch card when the tab shows finishes, else the
## compact pill.
func _tile_width() -> float:
	return float(Tokens.TOOL_TILE_W) if _tab_has_swatches() else CreatorToolTile.COMPACT_W


func _tile_height() -> float:
	return float(Tokens.TOOL_TILE_H) if _tab_has_swatches() else CreatorToolTile.COMPACT_H


func _tab_has_swatches() -> bool:
	for id in _tool_tiles:
		var tile := _tool_tiles[id] as CreatorToolTile
		if tile != null and tile.has_swatch():
			return true
	return false


## The catalog's height for its content at `width`, capped at CATALOG_HEIGHT. A
## tab with more rows grows up to the cap and scrolls past it.
func catalog_fit_height(width: float) -> float:
	_ensure_built()
	var inner := maxf(width - 32.0, 1.0)
	var height := 24.0 # margin, top and bottom
	# Header: the title, the tab pills and the collapse button share one line.
	var tabs_width := maxf(inner - 96.0 - 16.0 - 26.0 - 24.0, 120.0)
	height += maxf(maxf(_catalog_title.get_combined_minimum_size().y, 26.0), _flow_height(_tab_row, tabs_width)) + 8.0
	if _catalog_collapsed:
		height += 1.0 + 8.0 # rule
		height = maxf(height, _catalog_panel.get_combined_minimum_size().y)
		return clampf(height, 72.0, CATALOG_HEIGHT)
	height += _text_height(_tab_hint, inner) + 8.0
	if _family_row.visible:
		height += _flow_height(_family_row, inner) + 8.0
	height += 1.0 + 8.0 # rule
	if _tool_panel.visible:
		height += _tool_panel.get_preferred_height(inner) + 8.0
	if _templates_panel != null and _templates_panel.visible:
		# The Templates surface has a caption and a row for each choice (browse,
		# elevation, openings, colorway, save). It scrolls inside the drawer, so the
		# drawer keeps main's compact cap instead of growing over the camera.
		height += 200.0
		return clampf(height, 180.0, CATALOG_HEIGHT)
	elif _empty_center.visible:
		height += maxf(_empty_center.get_combined_minimum_size().y, 96.0)
	else:
		var count := maxi(_tool_tiles.size(), 1)
		var rows := ceili(float(count) / float(maxi(_tool_grid.columns, 1)))
		height += float(rows) * _tile_height() + float(rows - 1) * TILE_GAP + 10.0
	# Never below what the panel itself needs, or Godot grows it past the bottom edge.
	height = maxf(height, _catalog_panel.get_combined_minimum_size().y)
	return clampf(height, 150.0, CATALOG_HEIGHT)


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


func get_panel_controls() -> CreatorPanelControls:
	_ensure_built()
	return _tool_panel


func get_live_block() -> CreatorLiveLotBlock:
	_ensure_built()
	return _live_block


func get_templates_panel() -> CreatorTemplatesPanel:
	_ensure_built()
	return _templates_panel


## Called by the host after a refused intent. A refused Apply means the session
## revalidated and something moved; the next Apply names that confirmation.
func note_refused_action(action: StringName) -> void:
	if action != &"apply_lot":
		return
	_quote_review_required = true
	_sync_live_block()
	_sync_actions()


## A fresh session starts with no pending confirmation, so a refusal in the last
## session cannot color the next one.
func reset_live_review() -> void:
	_quote_review_required = false


func get_family_button(family: StringName) -> Button:
	return _family_buttons.get(family) as Button


func get_family_caption_label() -> Label:
	return _family_caption


func get_family_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for family in _family_buttons.keys():
		out.append(StringName(family))
	return out


func get_context_action_button(id: StringName) -> Button:
	if _context_actions == null:
		return null
	return _context_actions.get_node_or_null("Action_%s" % str(id)) as Button


func get_context_action_texts() -> Array[String]:
	var out: Array[String] = []
	if _context_actions == null:
		return out
	for child in _context_actions.get_children():
		var button := child as Button
		if button != null:
			out.append(button.text)
	return out


func get_context_rows_text() -> Array[String]:
	var out: Array[String] = []
	if _context_rows == null:
		return out
	for child in _context_rows.get_children():
		var row := child as HBoxContainer
		if row == null:
			continue
		var parts: Array[String] = []
		for cell in row.get_children():
			var label := cell as Label
			if label != null:
				parts.append(label.text)
		out.append("=".join(parts))
	return out


func get_context_note_texts() -> Array[String]:
	var out: Array[String] = []
	if _context_rows == null:
		return out
	for child in _context_rows.get_children():
		var label := child as Label
		if label != null:
			out.append(label.text)
	return out


func get_story_link_note() -> Label:
	return _story_link_note


func get_catalog_collapse_button() -> IconButton:
	_ensure_built()
	return _catalog_collapse


## A visible camera control (frame, top, oblique), so the shortcuts are optional.
func get_view_button(id: StringName) -> IconButton:
	return _view_buttons.get(id) as IconButton


func get_catalog_height() -> float:
	_ensure_built()
	return _catalog_panel.size.y


## The design-space size of the last layout. The windowed probe prints it to
## prove the host divides the canvas scale instead of using physical pixels.
func get_last_viewport() -> Vector2:
	return _last_viewport


func get_side_panel() -> Control:
	_ensure_built()
	return _side_panel


func get_side_scroll() -> ScrollContainer:
	_ensure_built()
	return _side_scroll


func get_side_footer() -> Control:
	_ensure_built()
	return _side_footer


func get_side_panel_height() -> float:
	_ensure_built()
	return _side_panel.size.y if _side_panel != null else 0.0


func get_side_min_height() -> float:
	_ensure_built()
	return _side_panel.get_combined_minimum_size().y if _side_panel != null else 0.0


func get_side_content_height() -> float:
	_ensure_built()
	return _side_content.get_combined_minimum_size().y if _side_content != null else 0.0


func get_side_scroll_height() -> float:
	_ensure_built()
	return _side_scroll.size.y if _side_scroll != null else 0.0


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
	_sync_tools()
	_sync_stories()
	_sync_cost()
	_sync_actions()
	_sync_status()
	if is_inside_tree():
		layout_for_size(get_viewport_rect().size)


func _build_top_bar() -> void:
	_top_bar = _make_panel("CreatorTopBar")
	var margin := _margin(14, 6)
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
	_brand_caption.custom_minimum_size.x = 150.0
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

	# The rest is the top-right utility bar, docked into the other corner.
	_top_right = _make_panel("CreatorUtilityBar")
	var right_margin := _margin(14, 6)
	_top_right.add_child(right_margin)
	row = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	right_margin.add_child(row)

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
	var root := VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	_side_scroll = ScrollContainer.new()
	_side_scroll.name = "CreatorSideScroll"
	_side_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_side_scroll.follow_focus = true
	_side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_scroll.custom_minimum_size.y = 80.0
	root.add_child(_side_scroll)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_scroll.add_child(column)
	_side_content = column

	_design_name = LineEdit.new()
	_design_name.name = "DesignName"
	_design_name.placeholder_text = "Lot design name"
	_design_name.tooltip_text = "Name shown under the lot thumbnail"
	_design_name.max_length = 60
	_design_name.custom_minimum_size.y = 44
	_design_name.select_all_on_focus = true
	column.add_child(_design_name)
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
	_context_actions = HFlowContainer.new()
	_context_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_context_actions.add_theme_constant_override("h_separation", 6)
	_context_actions.add_theme_constant_override("v_separation", 4)
	_context_actions.visible = false
	column.add_child(_context_actions)
	_issues_box = VBoxContainer.new()
	_issues_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_issues_box.add_theme_constant_override("separation", 3)
	column.add_child(_issues_box)

	# BC6.3: the live-lot block lives with the selection it prices. In Studio it
	# hides itself, so the same shell serves both sessions.
	column.add_child(_hrule())
	_live_block = CreatorLiveLotBlock.new()
	_live_block.name = "CreatorLiveBlock"
	_live_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_live_block.intent_requested.connect(_on_live_intent)
	column.add_child(_live_block)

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
	_story_link_note = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, TEXT_SMALL, 280.0)
	_story_link_note.visible = false
	column.add_child(_story_link_note)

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

	_side_footer = VBoxContainer.new()
	_side_footer.name = "CreatorSideFooter"
	_side_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side_footer.add_theme_constant_override("separation", 6)
	root.add_child(_side_footer)
	_ack_button = _wide_button("Acknowledge advisories", &"PillButton", _on_ack_pressed)
	_ack_button.tooltip_text = "Accept the advisory warnings for the current quote"
	_ack_button.visible = false
	_side_footer.add_child(_ack_button)
	_save_button = _wide_button("Save as template", &"PillButton", _on_save_pressed)
	_save_button.tooltip_text = "Save this design to the library and stay in the session"
	_side_footer.add_child(_save_button)
	_primary_button = _wide_button("Save template", &"PrimaryButton", _on_primary_pressed)
	_side_footer.add_child(_primary_button)


func _build_catalog_panel() -> void:
	_catalog_panel = _make_panel("CreatorCatalogPanel")
	# Main's 16 / 12 padding, so the compact cap and the chrome match the Studio
	# HUD the player already knows.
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
	# The district drawer's header: the title, then the tab pills on the same line.
	head.add_child(_tinted_icon(&"ti-building-cottage", 16.0, Tokens.INK_700))
	_catalog_title = _label("Structure", &"DisplayLabel", Tokens.FS_LABEL, Tokens.TEXT_900)
	_catalog_title.custom_minimum_size.x = 96.0
	head.add_child(_catalog_title)

	_tab_row = HFlowContainer.new()
	_tab_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tab_row.add_theme_constant_override("h_separation", 4)
	_tab_row.add_theme_constant_override("v_separation", 4)
	_tab_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tab_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_tab_row)
	_build_tabs()

	_catalog_collapse = _icon_button(
		head, EXPAND_ICON, "Collapse the catalog", _on_catalog_collapse_pressed
	)
	_catalog_collapse.custom_minimum_size = Vector2(26.0, 26.0)

	_tab_hint = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, TEXT_SMALL, 720.0)
	column.add_child(_tab_hint)

	# The family label sits inside the chip row: a caption line above it cost 17 px
	# of a 300 px catalog and pushed the tile grid off a 720 px laptop. The label
	# is created fresh on each rebuild, because a queued-free node cannot be reused.
	_family_row = HFlowContainer.new()
	_family_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_family_row.add_theme_constant_override("h_separation", 6)
	_family_row.add_theme_constant_override("v_separation", 4)
	_family_row.visible = false
	column.add_child(_family_row)

	column.add_child(_hrule())

	_tool_panel = CreatorPanelControls.new()
	_tool_panel.name = "CreatorToolPanel"
	_tool_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tool_panel.property_changed.connect(_on_property_changed)
	column.add_child(_tool_panel)

	# BC6.3: the Templates tab browses the library in the catalog's own space. It
	# only replaces the tile grid when the session publishes a `templates` block,
	# so an older session keeps its catalog rows untouched. The surface scrolls in
	# the drawer's remaining height: a full browse list must not lift the compact
	# cap or push the drawer over the camera at 720 px.
	_templates_scroll = ScrollContainer.new()
	_templates_scroll.name = "CreatorTemplatesScroll"
	_templates_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_templates_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_templates_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_templates_scroll.follow_focus = true
	_templates_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_templates_scroll.custom_minimum_size.y = 120.0
	_templates_scroll.visible = false
	column.add_child(_templates_scroll)
	_templates_panel = CreatorTemplatesPanel.new()
	_templates_panel.name = "CreatorTemplatesPanel"
	_templates_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_templates_panel.intent_requested.connect(_on_templates_intent)
	_templates_panel.pool_requested.connect(_on_pool_requested)
	_templates_panel.visible = false
	_templates_scroll.add_child(_templates_panel)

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
	_sync_family_filter()
	_sync_tool_state()
	_sync_paint()
	_sync_templates()
	_sync_tools()
	_sync_tool_panel()
	_sync_stories()
	_sync_story_link_note()
	_sync_context()
	_sync_live_block()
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
	var hint := CreatorCatalog.tab_hint(_active_tab)
	if _active_tab == &"templates" and not _templates_data().is_empty():
		# The Templates tab arms no tool, so the generic "pick a tool" hint would
		# point at another tab's work.
		hint = "Choose a design, then its elevation, openings and colorway."
	_tab_hint.text = hint
	_empty_icon.texture = Icons.get_icon(CreatorCatalog.tab_icon(_active_tab))


func _sync_tool_state() -> void:
	if _tool_label == null:
		return
	var tool_id := StringName(str(_snapshot.get("tool_id", &"")))
	if tool_id == &"":
		_tool_label.text = "No tool"
		return
	var catalog := _hud_catalog()
	var found := _entry_for_armed_tool(catalog, tool_id)
	var label := ""
	if not found.is_empty():
		label = str((found.get("row", {}) as Dictionary).get("label", ""))
	if label.is_empty():
		# An early, catalog-less session may keep the humanised id; a full catalog
		# is honest about a tool that no tab owns.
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
	if _paint_rule != null:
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


## The snapshot catalog plus BC4.1's `feature_catalog`. Rows already in `catalog`
## win by id; the feature rows fill every missing tab and the Structure delta, so
## a BC2.1 session and the wired BC4.1 session both render. The snapshot is not
## mutated, and `feature_catalog` is only a fallback: when BC4.1 moves all rows
## into `catalog`, this merge returns the same view.
func _hud_catalog() -> Dictionary:
	var out: Dictionary = {}
	var base: Variant = _snapshot.get("catalog", {})
	var extra: Variant = _snapshot.get("feature_catalog", {})
	for tab_id in CreatorCatalog.TAB_IDS:
		var rows := CreatorCatalog.entries_for(base, tab_id)
		var seen: Dictionary = {}
		for row in rows:
			seen[StringName(str(row.get("id", &"")))] = true
		for row in CreatorCatalog.entries_for(extra, tab_id):
			var tool_id := StringName(str(row.get("id", &"")))
			if tool_id == &"" or seen.has(tool_id):
				continue
			seen[tool_id] = true
			rows.append(row)
		out[tab_id] = rows
	return out


## True when the session publishes which side owns the tool. BC4.1 does; a
## legacy catalog-only session does not, and keeps BC1.4's honest per-tab readout
## (a tool that tab does not own reads as "No tool").
func _declares_tool_owner() -> bool:
	return _snapshot.has("tool_owner") or _snapshot.has("feature_catalog")


## The armed tool's descriptor and owning tab. With published ownership the
## lookup crosses tabs, so a tab switch keeps the name and the strip; without
## it, only the active tab can claim a tool.
func _entry_for_armed_tool(catalog: Dictionary, tool_id: StringName) -> Dictionary:
	if _declares_tool_owner():
		return CreatorCatalog.entry_with_tab(catalog, tool_id)
	var row := CreatorCatalog.entry_for(catalog, _active_tab, tool_id)
	return {"tab": _active_tab, "row": row} if not row.is_empty() else {}


## The tab that owns the armed tool. A tab switch keeps the tool, so the strip
## and the title must read that tab's descriptor, not the visible tab's.
func _armed_tab() -> StringName:
	var tool_id := StringName(str(_snapshot.get("tool_id", &"")))
	var found := _entry_for_armed_tool(_hud_catalog(), tool_id)
	return StringName(str(found.get("tab", _active_tab))) if not found.is_empty() else _active_tab


## BC6.3: the Templates tab browses the library when the session publishes a
## `templates` block. Rows keep the BC4.3 shape; a session without the block is
## untouched and keeps its catalog tiles.
func _sync_templates() -> void:
	if _templates_panel == null:
		return
	var data := _templates_data()
	var show := not data.is_empty() and _active_tab == &"templates" and not _catalog_collapsed
	if show:
		_templates_panel.apply(data)
	_templates_panel.visible = show
	if _templates_scroll != null:
		_templates_scroll.visible = show


## True while the Templates surface owns the catalog space. The tool strip hides
## then: its "pick a tool" hint would describe the wrong tab.
func _templates_showing() -> bool:
	return _templates_panel != null and _templates_panel.visible


func _templates_data() -> Dictionary:
	var raw: Variant = _snapshot.get("templates", null)
	var data: Dictionary = {}
	if raw is Array:
		data = {"rows": raw}
	elif raw is Dictionary:
		data = (raw as Dictionary).duplicate(true)
	if data.is_empty():
		return {}
	if not (data.get("rows", null) is Array):
		return {}
	if not data.has("can_save"):
		data["can_save"] = bool(_snapshot.get("can_save", true))
	if not data.has("dirty"):
		data["dirty"] = bool(_snapshot.get("dirty", false))
	return data


func _sync_tools() -> void:
	if _tool_grid == null:
		return
	var all_entries := CreatorCatalog.entries_for(_hud_catalog(), _active_tab)
	var entries := CreatorCatalog.filter_family(all_entries, _active_family())
	# A paint pick recolours the finish previews; the catalog rows stay natural, so
	# the tool strip's finish chips keep the material's own colours.
	var paint: Variant = _paint_preview()
	var tile_entries: Array[Dictionary] = []
	for entry in entries:
		var shown := entry
		if paint is Color:
			var material := CreatorPalette.painted_swatch(entry.get("swatch", {}), paint as Color)
			if not material.is_empty():
				shown = entry.duplicate(true)
				shown["swatch"] = material
		tile_entries.append(shown)
	var signature := _tool_signature_for(tile_entries)
	# Visibility is cheap and must follow the Templates surface even when the tile
	# signature did not change (leaving the tab, or a session dropping `templates`).
	var empty := entries.is_empty()
	var templates := _templates_showing()
	_tool_scroll.visible = not empty and not _catalog_collapsed and not templates
	_empty_center.visible = empty and not _catalog_collapsed and not templates
	if signature == _tool_signature:
		_sync_tool_selection()
		return
	_tool_signature = signature

	var keep_focus := _focused_tool_id()
	for child in _tool_grid.get_children():
		_tool_grid.remove_child(child)
		child.queue_free()
	_tool_tiles.clear()
	for entry in tile_entries:
		var tile := CreatorToolTile.new()
		tile.name = "Tool_%s" % str(entry.get("id", &""))
		_tool_grid.add_child(tile)
		tile.setup(entry)
		tile.pressed.connect(_on_tool_pressed)
		var tool_id := StringName(str(entry.get("id", &"")))
		_tool_tiles[tool_id] = tile

	if empty:
		_empty_title.text = CreatorCatalog.empty_title(_active_tab)
		_empty_body.text = CreatorCatalog.empty_body(_active_tab)
		if _active_family() != &"" and not all_entries.is_empty():
			_empty_title.text = "No %s items on this tab" % CreatorCatalog.humanize(_active_family()).to_lower()
			_empty_body.text = "Clear the family filter to see every item."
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
	for child in _context_actions.get_children():
		_context_actions.remove_child(child)
		child.queue_free()
	_context_actions.visible = false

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
			CreatorCatalog.format_quantity(
				row.get("value", row.get("text", "")), str(row.get("unit", ""))
			),
			tone
		)

	# A broken anchor names its reason in words, then offers its own actions.
	if bool(selection.get("anchor_blocked", false)):
		var anchor_reason := str(selection.get("anchor_reason", "")).strip_edges()
		if anchor_reason.is_empty():
			anchor_reason = "the wall that held it moved or split"
		_context_rows.add_child(
			_wrapped_label(
				"Blocked anchor: %s" % anchor_reason,
				&"NumericLabel",
				Tokens.FS_TINY,
				BAD_TEXT,
				280.0
			)
		)

	for raw in _as_array(selection.get("actions", [])):
		if not (raw is Dictionary):
			continue
		var action: Dictionary = raw
		var action_id := StringName(str(action.get("id", &"")))
		if action_id == &"":
			continue
		var button := _context_action_button(
			action_id,
			str(action.get("label", CreatorCatalog.humanize(action_id))),
			str(action.get("hint", "")),
			int(action.get("tone", 0)),
			bool(action.get("enabled", true))
		)
		button.pressed.connect(_on_selection_action.bind(action_id))
		_context_actions.add_child(button)

	# BC4.1's feature context rows: the stack summary, split levels, detached
	# openings and roof alternatives. A row may carry an action and payload;
	# the button sends `feature_action` with that op, so a recovery or a roof
	# alternative is reachable without a shortcut list.
	for raw in _as_array(_snapshot.get("feature_context", [])):
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var label := str(row.get("label", "")).strip_edges()
		var value := str(row.get("value", "")).strip_edges()
		if label.is_empty() and value.is_empty():
			continue
		var tone := int(row.get("tone", 0))
		if value.length() > 56:
			_context_rows.add_child(
				_wrapped_label(
					"%s — %s" % [label, value] if not label.is_empty() else value,
					&"NumericLabel",
					Tokens.FS_TINY,
					_tone_color(tone),
					280.0
				)
			)
		else:
			_add_context_row(label, value, tone)
		var op := StringName(str(row.get("action", &"")))
		if op == &"":
			continue
		var raw_payload: Variant = row.get("payload", {})
		var payload: Dictionary = raw_payload if raw_payload is Dictionary else {}
		var feature_hint := value
		if not label.is_empty() and not value.is_empty():
			feature_hint = "%s — %s" % [label, value]
		var feature_button := _context_action_button(
			op, _feature_action_text(op, payload), feature_hint, tone, true
		)
		feature_button.pressed.connect(_on_feature_action.bind(op, payload))
		_context_actions.add_child(feature_button)
	_context_actions.visible = _context_actions.get_child_count() > 0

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


# --- BC4.5: families, tool strip, selection actions, collapse -----------------

func _active_family() -> StringName:
	return StringName(str(_family_filters.get(_active_tab, &"")))


## Rebuild the family chips when the tab or its rows change. Selecting a chip
## filters the tile grid only; it never sends intent, so a tab switch cannot
## change the draft.
func _sync_family_filter() -> void:
	if _family_row == null:
		return
	var entries := CreatorCatalog.entries_for(_hud_catalog(), _active_tab)
	var families := CreatorCatalog.families(entries)
	var parts: Array[String] = [String(_active_tab)]
	for family in families:
		parts.append(String(family))
	var signature := "|".join(parts)
	if signature == _family_signature:
		_sync_family_selection()
		return
	_family_signature = signature
	if not families.has(_active_family()):
		_family_filters[_active_tab] = &""
	for child in _family_row.get_children():
		_family_row.remove_child(child)
		child.queue_free()
	_family_buttons.clear()
	var show := not families.is_empty() and not _catalog_collapsed
	_family_row.visible = show
	if not show:
		_family_caption = null
		return
	_family_caption = _label("FAMILY", &"TrackedLabel", Tokens.FS_MICRO, TEXT_SMALL)
	_family_row.add_child(_family_caption)
	_add_family_button(&"", "All items")
	for family in families:
		_add_family_button(family, CreatorCatalog.humanize(family))
	_sync_family_selection()


func _add_family_button(family: StringName, label_text: String) -> void:
	var button := Button.new()
	button.name = "Family_%s" % ("all" if family == &"" else str(family))
	button.text = label_text
	button.toggle_mode = true
	button.theme_type_variation = &"PillButton"
	button.custom_minimum_size.y = 24.0
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	button.tooltip_text = (
		"Show every item" if family == &"" else "Show the %s items" % label_text.to_lower()
	)
	button.pressed.connect(_on_family_pressed.bind(family))
	_family_row.add_child(button)
	_family_buttons[family] = button


func _sync_family_selection() -> void:
	var active := _active_family()
	for family in _family_buttons:
		var button := _family_buttons[family] as Button
		if button != null:
			button.set_pressed_no_signal(StringName(family) == active)


## The strip under the tabs. The active row may belong to another tab, because a
## tab switch keeps the tool; its hint and controls travel with it.
## True when a catalog row carries a material swatch. `normalize()` stores the
## parsed material, so the strip asks the catalog rather than the raw hex.
func _row_has_swatch(row: Dictionary) -> bool:
	return CreatorCatalog.has_swatch(row)


## Rows for the tool strip. Its finish chips read a hex string; the catalog stores
## the parsed material, so hand the strip the raw hex it expects.
func _panel_entries(entries: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in entries:
		var copy := row.duplicate(true)
		copy["swatch"] = str(row.get("swatch_hex", ""))
		out.append(copy)
	return out


func _sync_tool_panel() -> void:
	if _tool_panel == null:
		return
	var catalog := _hud_catalog()
	var tool_id := StringName(str(_snapshot.get("tool_id", &"")))
	var found := _entry_for_armed_tool(catalog, tool_id)
	var owner_tab := _armed_tab()
	var entries := CreatorCatalog.entries_for(catalog, owner_tab)
	var tool: Dictionary = found.get("row", {}) if not found.is_empty() else {}
	if not tool.is_empty():
		# BC4.1's feature_controls is the same descriptor with the session's live
		# value, so the strip shows what the next gesture will use, not a default.
		var live := _live_controls(tool_id)
		if not live.is_empty():
			tool = tool.duplicate(true)
			tool["controls"] = live
			# The session owns the finish and the paint scope: arming another
			# finish tile changes both. Reading the published values keeps the
			# ring, caption and chip in step with the next gesture.
			var live_finish := _control_value(live, &"finish")
			if not live_finish.is_empty():
				_chosen_swatches[owner_tab] = StringName(live_finish)
			var live_scope := _control_value(live, &"paint_scope")
			if not live_scope.is_empty():
				_paint_scope = StringName(live_scope)
		var override := str(_snapshot.get("tool_hint", "")).strip_edges()
		if not override.is_empty():
			tool["hint"] = override
	if owner_tab == &"finishes" and not _chosen_swatches.has(owner_tab):
		# The armed finish is the chosen one; only fall back to the first swatch
		# when the session has no finish armed yet.
		var chosen := &""
		for row in entries:
			if StringName(str(row.get("id", &""))) == tool_id and _row_has_swatch(row):
				chosen = tool_id
				break
		if chosen == &"":
			for row in entries:
				if _row_has_swatch(row):
					chosen = StringName(str(row.get("id", &"")))
					break
		_chosen_swatches[owner_tab] = chosen
	_tool_panel.visible = not _catalog_collapsed and not _templates_showing()
	_tool_panel.apply(tool, _panel_entries(entries), owner_tab, _tool_state(), get_chosen_finish(owner_tab), _paint_scope)
	# The strip's height changed with the tab (a swatch row appears on Finishes).
	# _sync_tools laid the catalog out before this ran, so re-fit once here or the
	# tile grid is squeezed by the new rows.
	if _last_viewport != Vector2.ZERO:
		layout_for_size(_last_viewport)


## BC4.1's control definitions for the active feature tool, with the session's
## current value. Empty for a structure tool or a session that does not publish
## them; the catalog row's own defaults are then used.
func _live_controls(tool_id: StringName) -> Array:
	if tool_id == &"" or tool_id != StringName(str(_snapshot.get("tool_id", &""))):
		return []
	var raw: Variant = _snapshot.get("feature_controls", [])
	if not (raw is Array):
		return []
	var out: Array = []
	for row in raw as Array:
		if row is Dictionary:
			out.append(row)
	return out


## A control's current value, or its default when a producer publishes only one.
## Empty when the control is absent or has no value yet.
func _control_value(controls: Array, control_id: StringName) -> String:
	for raw in controls:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row.get("id", &""))) != control_id:
			continue
		var value: Variant = row.get("value", row.get("default", ""))
		return str(value) if value != null else ""
	return ""


## The snapshot's invalid-state line. A bare `invalid_reason` / `blocked_reason`
## is read as blocked, so an early session needs no shape change to warn.
func _tool_state() -> Dictionary:
	var raw: Variant = _snapshot.get("tool_state", null)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		return (raw as Dictionary).duplicate(true)
	var reason := str(_snapshot.get("invalid_reason", _snapshot.get("blocked_reason", ""))).strip_edges()
	if not reason.is_empty():
		return {"status": &"blocked", "reason": reason}
	# No published state: never claim "Ready" while the draft carries blockers.
	# The tool may still draw, so this is a warning, not a refusal.
	var tool_id := StringName(str(_snapshot.get("tool_id", &"")))
	if tool_id != &"":
		var blocking := 0
		for issue in _issues():
			if StringName(str((issue as Dictionary).get("severity", &""))) == &"blocking":
				blocking += 1
		if blocking > 0:
			return {
				"status": &"warning",
				"reason": "%d blocking %s in this draft; check the context panel" % [
					blocking, "issue" if blocking == 1 else "issues"
				],
			}
	return {}


func _sync_story_link_note() -> void:
	if _story_link_note == null:
		return
	var stories := _parse_stories(_snapshot.get("stories", []))
	var active_id := _selected_story_id
	if active_id == &"":
		active_id = StringName(str(_snapshot.get("story_id", &"")))
	var linked := 0
	var active_linked := false
	for story in stories:
		if not bool(story.get("linked", false)):
			continue
		linked += 1
		if StringName(str(story.get("id", &""))) == active_id:
			active_linked = true
	if linked == 0:
		_story_link_note.text = ""
		_story_link_note.visible = false
		return
	_story_link_note.visible = true
	if active_linked:
		_story_link_note.text = "Linked story — one edit moves the linked stories together."
	elif linked == 1:
		_story_link_note.text = "1 linked story moves with its stack when edited."
	else:
		_story_link_note.text = "%d linked stories move together when one is edited." % linked


## Collapse the catalog to its tabs. The session, the active tab and the chosen
## swatch are untouched; only the tile grid and the tool strip hide.
func set_catalog_collapsed(value: bool) -> void:
	_catalog_collapsed = value
	_apply_catalog_collapsed()
	if _last_viewport != Vector2.ZERO:
		layout_for_size(_last_viewport)


func is_catalog_collapsed() -> bool:
	return _catalog_collapsed


func _apply_catalog_collapsed() -> void:
	if _tool_scroll == null:
		return
	var empty := _tool_tiles.is_empty()
	var templates := _templates_panel != null and _templates_panel.visible
	_tool_scroll.visible = not _catalog_collapsed and not empty and not templates
	_empty_center.visible = not _catalog_collapsed and empty and not templates
	if _templates_scroll != null:
		_templates_scroll.visible = not _catalog_collapsed and templates
	if _tool_panel != null:
		_tool_panel.visible = not _catalog_collapsed and not _templates_showing()
	if _catalog_collapse != null:
		_catalog_collapse.setup(
			COLLAPSE_ICON if _catalog_collapsed else EXPAND_ICON,
			"Expand the catalog" if _catalog_collapsed else "Collapse the catalog",
			16.0
		)
	_family_signature = "<unset>"
	if _family_row != null:
		_sync_family_filter()


func _on_family_pressed(family: StringName) -> void:
	_family_filters[_active_tab] = family
	_sync_family_selection()
	_sync_tools()
	_sync_tool_panel()
	if _last_viewport != Vector2.ZERO:
		layout_for_size(_last_viewport)


func _on_catalog_collapse_pressed() -> void:
	set_catalog_collapsed(not _catalog_collapsed)


func _on_property_changed(property: StringName, value: Variant) -> void:
	if property == &"finish":
		_chosen_swatches[_armed_tab()] = StringName(str(value))
	elif property == &"paint_scope":
		_paint_scope = StringName(str(value))
	intent.emit(&"set_property", {"property": property, "value": value})


## A per-selection button. The action id is what the owner dispatches; the target
## identifies the exact object so a stale action cannot hit a newer selection.
func _on_selection_action(action_id: StringName) -> void:
	var selection := _selection()
	intent.emit(&"selection_action", {
		"action_id": action_id,
		"target_kind": StringName(str(selection.get("kind", &""))),
		"target_id": StringName(str(selection.get("id", &""))),
		"story_id": StringName(str(selection.get("story_id", &""))),
	})


## A feature context action: one named dispatcher op plus its payload. The HUD
## never knows what the op means; BC4.1 validates it and records one undo entry.
func _on_feature_action(op: StringName, payload: Dictionary) -> void:
	var out := payload.duplicate(true)
	out["op"] = op
	intent.emit(&"feature_action", out)


## A feature action button names its target when the payload carries one, so two
## detached openings read as two different buttons, not two "Remove opening"s.
func _feature_action_text(op: StringName, payload: Dictionary) -> String:
	var text := CreatorCatalog.humanize(op)
	for key in [&"opening_id", &"profile", &"story_id", &"object_id", &"template_id"]:
		var target := str(payload.get(key, "")).strip_edges()
		if target.is_empty():
			continue
		return "%s: %s" % [text, CreatorCatalog.humanize(StringName(target))]
	return text


func _context_action_button(
	action_id: StringName, text: String, hint: String, tone: int, enabled: bool
) -> Button:
	var button := Button.new()
	button.name = "Action_%s" % str(action_id)
	button.text = text
	button.tooltip_text = hint if not hint.is_empty() else text
	button.theme_type_variation = &"PillButton"
	button.custom_minimum_size.y = 28.0
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	if tone == 3:
		button.add_theme_color_override("font_color", BAD_TEXT)
	button.disabled = not enabled
	return button


func get_chosen_finish(tab_id: StringName = &"") -> StringName:
	var key := tab_id if tab_id != &"" else _active_tab
	return StringName(str(_chosen_swatches.get(key, &"")))


func get_paint_scope() -> StringName:
	return _paint_scope


## BC6.3: the live-lot price block. Studio estimate, the charge Apply takes, the
## line items, the status in words and the edit/move/boundary controls.
func _sync_live_block() -> void:
	if _live_block == null:
		return
	if _mode_id() != LIVE_MODE:
		_live_block.apply({})
		return
	_live_block.apply(_live_block_data())


func _live_block_data() -> Dictionary:
	var quote := _quote()
	var estimated := _estimated_cents()
	if quote.get("estimated_cents", null) is int or quote.get("estimated_cents", null) is float:
		estimated = int(quote.get("estimated_cents"))
	var charge := estimated
	if quote.get("charge_cents", null) is int or quote.get("charge_cents", null) is float:
		charge = int(quote.get("charge_cents"))
	elif quote.get("total_cents", null) is int or quote.get("total_cents", null) is float:
		charge = int(quote.get("total_cents"))
	var retained := 0
	if quote.get("retained_cents", null) is int or quote.get("retained_cents", null) is float:
		retained = int(quote.get("retained_cents"))
	var target := _live_target()
	var status := _quote_status(quote)
	return {
		"mode_label": "Live lot",
		"target_label": str(target.get("label", "This lot")),
		"target_meta": str(target.get("meta", "")),
		"estimated_cents": estimated,
		"charge_cents": charge,
		"retained_cents": retained,
		"items": _quote_issue_list(quote, "items"),
		"price_note": _price_note(quote, estimated, charge),
		"status": status.get("status", &"ready"),
		"status_text": status.get("text", ""),
		"actions": _snapshot.get("lot_actions", null),
		# BC6.1 publishes the pointer modes it arms on the lot view. The block names
		# them so a pressed control never looks like a no-op.
		"move_mode": bool(_snapshot.get("move_mode", false)),
		"boundary_mode": bool(_snapshot.get("boundary_mode", false)),
		"boundary_staged": bool(_snapshot.get("boundary_staged", false)),
		"moving": bool(_snapshot.get("moving", false)),
	}


## The selected parcel or building as one label plus one size line. A session may
## publish `live_target`; otherwise the snapshot's `lot` preset and the selection
## carry the same facts.
func _live_target() -> Dictionary:
	var out := {"label": "This lot", "meta": ""}
	var raw: Variant = _snapshot.get("live_target", null)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		var row: Dictionary = raw
		var label := str(row.get("label", row.get("name", ""))).strip_edges()
		if not label.is_empty():
			out["label"] = label
		var meta := str(row.get("meta", row.get("summary", ""))).strip_edges()
		if meta.is_empty():
			meta = _lot_size_text(row)
		out["meta"] = meta
		return out
	var selection := _selection()
	var selection_label := str(selection.get("label", selection.get("title", ""))).strip_edges()
	if not selection_label.is_empty():
		out["label"] = selection_label
	var lot: Variant = _snapshot.get("lot", null)
	if lot is Dictionary:
		out["meta"] = _lot_size_text(lot)
	return out


func _lot_size_text(lot: Dictionary) -> String:
	var bounds: Variant = lot.get("bounds", null)
	if bounds is Rect2:
		var rect := bounds as Rect2
		if rect.size.x > 0.0 and rect.size.y > 0.0:
			return "%.0f × %.0f m lot" % [rect.size.x, rect.size.y]
	var width: Variant = lot.get("width", lot.get("size_x", 0.0))
	var depth: Variant = lot.get("depth", lot.get("size_z", 0.0))
	if (width is int or width is float) and (depth is int or depth is float):
		if float(width) > 0.0 and float(depth) > 0.0:
			return "%.0f × %.0f m lot" % [float(width), float(depth)]
	var area: Variant = lot.get("area_m2", 0.0)
	if (area is int or area is float) and float(area) > 0.0:
		return "%s m² lot" % HudFormat.format_grouped(roundi(float(area)))
	return ""


## The one sentence under the two prices. It says why the charge differs from the
## Studio value, so a new player never has to infer the economy rules.
func _price_note(quote: Dictionary, estimate: int, charge: int) -> String:
	if quote.is_empty():
		return "The session has not quoted this lot yet."
	if bool(quote.get("is_noop", false)):
		return "Nothing changed yet, so nothing is charged."
	var kind := StringName(str(quote.get("kind", &"")))
	if charge <= 0 and estimate > 0:
		return "No charge: a same-price swap keeps the construction value."
	if kind == &"revision":
		return "You pay the positive difference plus any new site work; trimming pays no refund."
	if kind == &"relocate":
		return "Moving the shell charges the destination site work only."
	return "Construction plus site work; site work covers grading and demolition."


## BC5.1 publishes `site_stale` with its own `site_reason`; older quotes use
## `reason`. One helper so the status line and the button agree.
func _stale_reason(quote: Dictionary) -> String:
	var reason := str(quote.get("reason", "")).strip_edges()
	if reason.is_empty() and bool(quote.get("site_stale", false)):
		reason = str(quote.get("site_reason", "")).strip_edges()
	if reason.is_empty():
		reason = "the lot changed since this quote"
	return reason


## Blocking and overridable issues are different states, and the block says which.
func _quote_status(quote: Dictionary) -> Dictionary:
	if quote.is_empty():
		return {"status": &"noop", "text": "Waiting for the session's quote."}
	var blocking := _quote_issue_list(quote, "blocking")
	if not blocking.is_empty():
		var reason := _first_issue_reason(blocking)
		var more := blocking.size() - 1
		return {
			"status": &"blocking",
			"text": "Blocked: %s%s" % [reason, " (+%d more)" % more if more > 0 else ""],
		}
	if bool(quote.get("stale", false)) or bool(quote.get("site_stale", false)):
		var stale_reason := _stale_reason(quote)
		return {"status": &"stale", "text": "Quote is stale: %s" % stale_reason}
	if quote.has("affordable") and not bool(quote.get("affordable")):
		return {"status": &"unaffordable", "text": "The treasury cannot cover this charge."}
	if bool(quote.get("is_noop", false)):
		return {"status": &"noop", "text": "Nothing has changed yet."}
	if _quote_review_required:
		return {
			"status": &"review",
			"text": "The quote changed. Check the new price, then apply again.",
		}
	var warnings := _quote_unacknowledged(quote)
	if warnings > 0:
		return {
			"status": &"advisory",
			"text": "%d %s %s your OK before Apply." % [
				warnings,
				"warning" if warnings == 1 else "warnings",
				"needs" if warnings == 1 else "need",
			],
		}
	if not bool(quote.get("can_apply", true)):
		var reason := str(quote.get("reason", "")).strip_edges()
		return {
			"status": &"review",
			"text": reason if not reason.is_empty() else "Review the quote before you apply.",
		}
	return {"status": &"ready", "text": "Ready to apply."}


func _sync_cost() -> void:
	if _cost_label == null:
		return
	var cents := _estimated_cents()
	_cost_label.text = HudFormat.format_money(cents)
	var quote := _quote()
	var live := _mode_id() == LIVE_MODE
	# In live mode the price block owns the charge: the footer quote is the Studio
	# placement quote and must not read as a second, competing price.
	_quote_box.visible = not live and not quote.is_empty()
	if not _quote_box.visible:
		return
	_quote_caption.text = "SITE-ADJUSTED QUOTE"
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
	var title := str(_snapshot.get("design_title", ""))
	if title != _last_design_title:
		_design_name.text = title
		_last_design_title = title
	_save_button.visible = live
	_primary_button.text = "Apply to district" if live else "Save template"
	_primary_button.tooltip_text = (
		"Apply this draft as one city change" if live else "Save this lot design to My designs"
	)
	if live:
		var gate := _apply_gate(quote)
		_primary_button.disabled = not bool(gate.get("enabled", false))
		_primary_button.text = str(gate.get("text", "Apply to district"))
		_primary_button.tooltip_text = str(gate.get("tooltip", _primary_button.tooltip_text))
	else:
		_primary_button.disabled = false

	# The warning count comes from the quote when it publishes one; a session that
	# only raises issues in `issues` still gets the accept control.
	var warnings := _quote_unacknowledged(quote)
	_ack_button.visible = live and (warnings > 0 or _has_advisory) and not quote.is_empty()
	_ack_button.text = (
		"Accept warnings (%d)" % warnings if warnings > 0 else "Accept warnings"
	)
	_ack_button.tooltip_text = "Accept the advisory warnings for this exact quote, then Apply"

	_undo_button.disabled = not _can_undo()
	_redo_button.disabled = not _can_redo()
	_undo_button.refresh_tint()
	_redo_button.refresh_tint()


## What the primary action may do right now. Blocking issues and a stale quote
## disable Apply; overridable warnings gate it behind the accept control; a quote
## that changed after a refusal becomes one explicit confirmation press.
func _apply_gate(quote: Dictionary) -> Dictionary:
	var text := "Apply to district"
	var tooltip := "Apply this draft as one city change"
	if quote.is_empty():
		var pending := _can_apply_flag()
		return {
			"enabled": pending,
			"text": text,
			"tooltip": tooltip if pending else "The session has not quoted this lot yet",
		}
	var blocking := _quote_issue_list(quote, "blocking")
	if not blocking.is_empty():
		var blocked_reason := _first_issue_reason(blocking)
		var more := blocking.size() - 1
		return {
			"enabled": false,
			"text": "Blocked",
			"tooltip": "Fix the blocking issues first: %s%s" % [
				blocked_reason,
				" (+%d more)" % more if more > 0 else "",
			],
		}
	# The specific states come before the generic can_apply refusal: "accept the
	# warnings" is the next step, not "apply is unavailable".
	if bool(quote.get("stale", false)) or bool(quote.get("site_stale", false)):
		var stale_reason := _stale_reason(quote)
		# A target revision the session can re-read is refreshed by the same Apply
		# press; the host then asks the existing "Confirm new price" question. A
		# site plan that cannot refresh stays a hard block.
		if bool(quote.get("reviewable", false)) and not bool(quote.get("site_stale", false)):
			return {
				"enabled": true,
				"text": "Review the quote",
				"tooltip": "The quote is stale: %s Press to refresh it, then confirm the new price." % stale_reason,
			}
		return {
			"enabled": false,
			"text": "Review the quote",
			"tooltip": "The quote is stale: %s" % stale_reason,
		}
	if quote.has("affordable") and not bool(quote.get("affordable")):
		var short_reason := str(quote.get("reason", "")).strip_edges()
		if short_reason.is_empty():
			short_reason = "The treasury cannot cover this charge."
		return {"enabled": false, "text": "Not enough funds", "tooltip": short_reason}
	if bool(quote.get("is_noop", false)):
		return {
			"enabled": false,
			"text": "Nothing to apply",
			"tooltip": "This edit changes nothing yet.",
		}
	if _quote_unacknowledged(quote) > 0:
		return {
			"enabled": false,
			"text": "Accept warnings first",
			"tooltip": "Accept the advisory warnings for this quote first.",
		}
	if not bool(quote.get("can_apply", _can_apply_flag())):
		var reason := str(quote.get("reason", "")).strip_edges()
		if reason.is_empty():
			reason = "the session has not cleared this draft"
		return {
			"enabled": false,
			"text": text,
			"tooltip": "Apply is not available: %s" % reason,
		}
	if _quote_review_required:
		return {
			"enabled": true,
			"text": "Confirm new price",
			"tooltip": "The quote changed since your last Apply. Confirm to apply at the new price.",
		}
	return {"enabled": true, "text": text, "tooltip": tooltip}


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
	button.custom_minimum_size.y = 44.0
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
	intent.emit(&"save_template", {"title": _design_name.text, "copy": _mode_id() == LIVE_MODE})


func _on_ack_pressed() -> void:
	intent.emit(&"acknowledge_advisories", {"quote_revision": _quote_revision()})


func _on_primary_pressed() -> void:
	if _mode_id() == LIVE_MODE:
		var payload := {"quote_revision": _quote_revision()}
		if _quote_review_required:
			# The explicit second confirmation DESIGN.md requires when the price or
			# the issue set changed under the player.
			payload["confirm_quote_change"] = true
		intent.emit(&"apply_lot", payload)
	else:
		_on_save_pressed()


func _on_live_intent(action: StringName, payload: Dictionary) -> void:
	intent.emit(action, payload)


func _on_templates_intent(action: StringName, payload: Dictionary) -> void:
	intent.emit(action, payload)


## The Community pool is district state, not draft state. The button mounts the
## self-registering host and hands it the session's own library rows, so the pool
## is reachable in the real game without a separate library service. The
## `building_pool` action remains the way any other lane opens the same card.
func _on_pool_requested() -> void:
	var pool_host := BuildingPoolHost.ensure()
	if pool_host == null:
		push_warning("BC6.3: no node to mount the building pool under.")
		return
	var raw: Variant = _templates_data().get("rows", [])
	if raw is Array and not (raw as Array).is_empty():
		pool_host.get_panel().set_template_rows(raw as Array)
	pool_host.open_pool()


func _on_close_pressed() -> void:
	intent.emit(&"request_close", {})


func _on_viewport_resized() -> void:
	if not is_inside_tree():
		return
	layout_for_size(_logical_viewport())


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


## An issue list on the quote. Missing or malformed reads as empty, never as a
## false "no issues" that enables a broken Apply.
func _quote_issue_list(quote: Dictionary, key: String) -> Array:
	var raw: Variant = quote.get(key, null)
	if raw is Array:
		return raw as Array
	return []


func _quote_unacknowledged(quote: Dictionary) -> int:
	var raw: Variant = quote.get("unacknowledged", null)
	if raw is int or raw is float:
		return maxi(int(raw), 0)
	if raw is Array:
		var count := 0
		for entry in raw as Array:
			if entry is Dictionary:
				count += 1
		return count
	return 0


func _first_issue_reason(issues: Array) -> String:
	for entry in issues:
		if not (entry is Dictionary):
			continue
		var reason := str((entry as Dictionary).get("reason", "")).strip_edges()
		if not reason.is_empty():
			return reason
	return "check the issues list"


func _can_apply_flag() -> bool:
	return bool(_snapshot.get("can_apply", false))


func _selection() -> Dictionary:
	var raw: Variant = _snapshot.get("selection", null)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


## Both issue channels, deduped. BC4.1 publishes feature blockers under
## `feature_issues`; the BC2.1 `issues` list keeps the draft's own rows.
func _issues() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for source in [_snapshot.get("issues", []), _snapshot.get("feature_issues", [])]:
		if not (source is Array):
			continue
		for item in source as Array:
			if not (item is Dictionary):
				continue
			var row: Dictionary = item
			# The reason alone merges two different targets that share a message.
			# Include the published code/target when a producer names them.
			var key := "%s|%s|%s|%s" % [
				str(row.get("severity", &"advisory")),
				str(row.get("reason", "")),
				str(row.get("code", &"")),
				str(row.get("target", row.get("story_id", ""))),
			]
			if seen.has(key):
				continue
			seen[key] = true
			out.append(row)
	return out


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
	var parts: Array[String] = ["%s|%s" % [String(_active_tab), String(_active_family())]]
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
