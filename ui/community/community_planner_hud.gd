class_name CommunityPlannerHud
extends Control
## The Community Planner's pearl-glass shell (DESIGN.md §11). It is a pure presenter:
## every control emits one named intent and nothing here mutates the plan, the world
## or the treasury. The session owns the snapshot; the host owns the binding.
##
## Layout: a vertical step rail on the left edge, a top-centre quote pill with an
## expandable item list, a counts row under it, a hint strip and one bottom contextual
## panel per step (generic param rows, pattern cards, issues, undo/redo, Discard and
## Commit). Containers are MOUSE_FILTER_IGNORE so a drag over empty HUD space still
## reaches the world; only real controls (buttons, sliders, options, the modal scrim)
## consume pointer input.

signal intent(action: StringName, payload: Dictionary)
## HV3.1: the plan's quote total each time it changes; HUDRoot shows it as Pending.
signal quote_changed(total_cents: int)
## HV3.1: "Show me" framed these plan-space points (centre and radius, metres).
signal focus_framed(center: Vector2, radius: float)

## HV3.1 (PROPOSAL §3): the step option that names a step's tools, in lookup order.
const TOOL_OPTION_IDS: Array[StringName] = [&"area_shape", &"mode", &"tool"]
## CR-077: `select` is the resting pointer, not a tool, so the Lots tool column keeps
## PROPOSAL §3's five tools.
const NON_TOOL_MODES: Array[StringName] = [&"select"]
const TOOL_ICONS := {
	&"polygon": &"ti-vector-bezier-2", &"rectangle": &"ti-square", &"circle": &"ti-circle-dot",
	&"brush": &"ti-pencil", &"line": &"ti-arrows-horizontal", &"merge": &"ti-arrows-join",
	&"split": &"ti-arrows-split", &"freeform": &"ti-square", &"gap": &"ti-grid-dots",
	&"alley": &"ti-road", &"draw": &"ti-pencil",
}
const STEP_ICONS := {
	&"area": &"ti-vector-bezier-2", &"access": &"ti-sign-right", &"streets": &"ti-road",
	&"lots": &"ti-layout-grid", &"gaps_alleys": &"ti-fence", &"zones": &"ti-building-community",
	&"review": &"ti-shield-check",
}
const OUTLINE_REASON := "Close the community outline first."
const ENTRY_REASON := "Pick at least one entry point first."
## The review card keeps this far from the screen's right edge and the status block.
const REVIEW_GAP := 10.0

const EDGE := 12.0
## The rail starts below the district chip and the scenario panel's secondary row
## ("Sandbox / Scenarios"), which is the top-left chrome a live district paints.
const RAIL_TOP := 96.0
const RAIL_WIDTH := 176.0
const QUOTE_TOP := 8.0
const QUOTE_MAX_WIDTH := 320.0
const COUNTS_HEIGHT := 28.0
const HINT_HEIGHT := 28.0
const CONTENT_MIN_HEIGHT := 170.0
const CONTENT_MAX_HEIGHT := 260.0
const CONTEXT_WIDTH := 184.0
## One advisory row's height (a 24 px checkbox plus the 2 px separation) and the tallest
## the inner list may grow before it scrolls: seven whole rows, so the list never ends on
## a half-clipped row.
const ADVISORY_ROW_HEIGHT := 26.0
const MAX_ADVISORY_HEIGHT := 182.0
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const TEXT_MUTED := Tokens.TEXT_500

## The intended target key spells `target_key`; the frozen BuildingLotPolicy shape
## spells it `target`. Both are read (skills/01 §13.4).
const TARGET_KEYS: Array[StringName] = [&"target_key", &"target_id", &"target"]

## CP3.5: which generic parameter belongs to which step, and which of its step's rows
## live behind the Advanced disclosure. A spec id no step names is shown on every step,
## so a later prompt can publish a new parameter without a HUD edit (DESIGN §11 is
## additive).
const STEP_PRIMARY_IDS := {
	&"area": [],
	&"access": [],
	&"streets": [&"pattern", &"seed", &"block_length_m", &"lot_width_m", &"lot_depth_m", &"curviness"],
	&"lots": [&"lot_width_m", &"lot_depth_m", &"garage"],
	&"gaps_alleys": [&"rear_alleys"],
	&"zones": [],
	&"review": [],
}
const STEP_ADVANCED_IDS := {
	&"streets": [
		&"collector_profile", &"local_profile", &"alley_profile",
		&"perimeter_street", &"grid_angle_deg", &"greenway",
	],
	&"lots": [&"setbacks_front_m", &"setbacks_side_m", &"setbacks_rear_m"],
}
## Lengths that also state the imperial measure in the value label.
const FEET_IDS: Array[StringName] = [
	&"lot_width_m", &"lot_depth_m", &"setbacks_front_m", &"setbacks_side_m",
	&"setbacks_rear_m", &"brush_width_m", &"gap_width_m",
]
## Step-owned option ids the session may not hold as PlanParams yet. They are sent as
## the documented `set_param` intent; until CR-A routes them to the active module the
## session refuses them and the HUD shows that refusal (no second entry point).
const STEP_OPTION_IDS: Array[StringName] = [
	&"access_mode", &"accept_suggestions", &"brush_width_m", &"gap_width_m",
	&"gap_kind", &"zone_category",
]
const PARAM_LABEL_OVERRIDES := {&"rear_alleys": "All blocks alleys"}

const CONTEXT_ACTIONS: Array[Dictionary] = [
	{"id": &"merge", "label": "Merge lots"},
	{"id": &"split", "label": "Split lot"},
	{"id": &"pin", "label": "Pin"},
	{"id": &"unpin", "label": "Unpin"},
	{"id": &"reset", "label": "Reset to automatic"},
	{"id": &"make_gap", "label": "Make a gap"},
	{"id": &"remove_gap", "label": "Remove gap"},
	{"id": &"toggle_alley", "label": "Toggle rear alley"},
	{"id": &"set_garage", "label": "Set garage"},
	{"id": &"delete", "label": "Delete"},
]

## Tooltips for the selection menu, with the shortcut where the design gives one.
const CONTEXT_ACTION_HINTS := {
	&"merge": "Merge the selected lots into one",
	&"split": "Split the selected lot in two",
	&"pin": "Pin this item so regeneration never moves it",
	&"unpin": "Let regeneration move this item again",
	&"reset": "Reset this item to automatic",
	&"make_gap": "Open a gap at the selection",
	&"remove_gap": "Remove this gap",
	&"toggle_alley": "Turn the rear alley on or off for this block",
	&"set_garage": "Set this lot's garage side",
	&"delete": "Delete the selected item (Del)",
}

## CP5.4: an issue chip reads as a sentence and its fix button carries the verb
## ("3 lots are too narrow." + "Merge them"). Matching is on the code and the reason,
## so a code a later gate adds still gets a sensible verb instead of a bare "Fix".
const ISSUE_VERB_RULES: Array[Dictionary] = [
	{"match": "narrow", "label": "Merge them"},
	{"match": "width", "label": "Merge them"},
	{"match": "coverage", "label": "Re-tile the block"},
	{"match": "orphan", "label": "Re-attach or drop it"},
	{"match": "access", "label": "Add an entry"},
	{"match": "entry", "label": "Add an entry"},
	{"match": "angle", "label": "Adjust the street"},
	{"match": "radius", "label": "Adjust the street"},
	{"match": "alley", "label": "Add a frontage"},
	{"match": "overlap", "label": "Move it"},
	{"match": "too thin", "label": "Widen the area"},
]
const DEFAULT_ISSUE_VERB := "Fix it"

## Steps whose module lands in a later prompt still need an honest empty state.
const EMPTY_TITLES := {
	&"area": "Area tools arrive with CP1.2",
	&"access": "Access tools arrive with CP1.3",
	&"streets": "Street controls arrive with CP1.3",
	&"lots": "Lot controls arrive with CP1.4",
	&"gaps_alleys": "Gaps and alleys arrive with CP2.4",
	&"zones": "Zones arrive with CP2.5",
	&"review": "Review is read-only until the gates land",
}
const EMPTY_BODIES := {
	&"area": "Draw the perimeter in the world. Vertices, arc handles and snapping are the boundary kernel's.",
	&"access": "Accept the suggested road entry, or click the perimeter to add a Road, Bike or Walk entry.",
	&"streets": "Pick a pattern as soon as the session publishes one. Four cards and four sliders cover most plans.",
	&"lots": "Lots tile every frontage edge to edge once the street graph exists. Manual lots and pins come next.",
	&"gaps_alleys": "Open a green gap between lots or turn on rear alleys for a block.",
	&"zones": "Carve residential, commercial, park and civic zones from the subdivision.",
	&"review": "Read the counts, issues and quote, then Commit or Discard.",
}

var _snapshot: Dictionary = {}
var _built := false
var _input_enabled := false
var _active_step: StringName = &"area"
var _step_signature := ""
var _param_signature := ""
var _pattern_signature := ""
var _quote_signature := ""
var _issue_signature := ""
var _issue_count := 0
var _context_key: StringName = &""
var _modal_kind: StringName = &""
var _pending_quote_revision := 0
var _commit_pending := false
var _status_text := ""
var _status_tone := 0
var _quote_expanded := false
var _last_viewport := Vector2.ZERO
## A container's minimum size only settles after its children are laid out, so one
## deferred pass re-docks the bottom panel once that height is known.
var _dock_queued := false
## Space the world's own bottom bar occupies. The planner runs over the live district,
## so the session owner (CP2.1) sets this to the district chrome's height; zero in a
## bare test or a district without a bottom bar.
var _bottom_inset := 0.0
## The session owner may push the rail further down when the live district's top
## chrome is taller than RAIL_TOP; never above RAIL_TOP.
var _top_inset := 0.0
var _panels: Array[Control] = []
var _param_rows: Dictionary = {}
var _pattern_cards: Dictionary = {}
var _context_buttons: Dictionary = {}

var _full_builds := 0
var _param_builds := 0
var _advanced_open := false
var _step_panel: PlannerStepPanel = null
var _advanced_button: Button = null
var _advanced_box: VBoxContainer = null
var _advanced_scroll: ScrollContainer = null
var _selection_card: PlannerSelectionCard = null

var _rail_panel: GlassPanel = null
var _rail: PlannerStepRail = null
var _quote_panel: GlassPanel = null
var _quote_box: VBoxContainer = null
var _quote_total: Label = null
var _quote_expand: IconButton = null
var _quote_balance: Label = null
var _quote_items: VBoxContainer = null
var _counts_panel: GlassPanel = null
var _counts_label: Label = null
var _hint_panel: GlassPanel = null
var _hint_label: Label = null
var _hint_icon: TextureRect = null
var _content_panel: GlassPanel = null
## CP5.4 follow-up: the body scrolls inside a bounded panel, so the real session's
## Streets step (five presets, four sliders, patterns, issues) still keeps the footer
## on screen at 720p. The header and the footer stay outside the scroll.
var _content_scroll: ScrollContainer = null
var _step_title: Label = null
var _step_note: Label = null
var _seed_label: Label = null
var _selection_button: IconButton = null
var _params_section: VBoxContainer = null
var _params_box: VBoxContainer = null
var _patterns_section: VBoxContainer = null
var _patterns_flow: HFlowContainer = null
var _vary_button: Button = null
var _issues_section: VBoxContainer = null
var _issues_box: VBoxContainer = null
var _empty_state: VBoxContainer = null
var _empty_title: Label = null
var _empty_body: Label = null
var _undo_button: IconButton = null
var _redo_button: IconButton = null
var _discard_button: Button = null
var _commit_button: Button = null
var _context_panel: GlassPanel = null
var _modal: Control = null
var _modal_card: GlassPanel = null
var _modal_title: Label = null
var _modal_notice: Label = null
var _modal_lines: VBoxContainer = null
var _modal_advisories: VBoxContainer = null
## CP4.4 review-fix: the advisory rows live in their own bounded scroll, so a long list
## (35 rows at 720p) can never push Back/Commit off the screen. The acknowledge-all
## control stays pinned above the scroll.
var _modal_advisory_scroll: ScrollContainer = null
var _modal_advisory_list: VBoxContainer = null
var _advisory_signature := ""
var _modal_cancel: Button = null
var _modal_extra: Button = null
var _modal_confirm: Button = null
var _advisory_checks: Array[CheckBox] = []
## HV3.1: the group id behind each acknowledge box, in order.
var _advisory_group_ids: Array[StringName] = []
## CP4.4 follow-up: one accessible control that acknowledges every advisory at once,
## shown only when there is more than one. The individual toggles and the hard Confirm
## gate stay exactly as they were.
var _modal_all_check: CheckBox = null
## CP4.4: the modal is re-opened in its changed state after the session refused a
## confirm because the quote moved. Cleared at the start of every commit flow.
var _commit_changed := false
var _name_section: HBoxContainer = null
var _name_edit: LineEdit = null
## The text the field was filled with, so blurring an untouched default sends nothing.
var _name_baseline := ""
var _presets_section: VBoxContainer = null
var _presets_flow: HFlowContainer = null
var _preset_buttons: Dictionary = {}
var _preset_signature := ""
## CP5.4 first-run guidance. It is its own panel child (not in `_panels`) so the
## layout and panel accessors keep their frozen meaning.
var _tips: PlannerTips = null
## HV3.1: the catalog the planner mounts into the drawer, and the right-side review card.
var _catalog: PlannerCatalog = null
var _review_card: PlannerReviewCard = null
## The MarginContainer holding the step body; it moves between the docked panel and the
## catalog's item area.
var _content_margin: MarginContainer = null
var _mounted := false
var _catalog_rect := Rect2()
var _streets_draw := false
var _last_quote_total := -1


func _enter_tree() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if theme == null:
		theme = ThemeBuilder.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_ensure_built()
	set_process_unhandled_input(_input_enabled)
	var viewport := get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_on_viewport_resized):
		viewport.size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()
	# An inert shell still shows the six design steps and their empty states; a
	# session snapshot replaces this the moment it binds.
	apply_snapshot({})


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE or _catalog == null or not is_instance_valid(_catalog):
		return
	if _catalog.get_parent() != null:
		_catalog.get_parent().remove_child(_catalog)
	_catalog.free()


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
	var raw_step: Variant = _snapshot.get("step", null)
	if raw_step != null and not String(str(raw_step)).is_empty():
		_active_step = StringName(str(raw_step))
	_sync_rail()
	_sync_quote()
	_sync_counts()
	_sync_header()
	_sync_step_panel()
	_sync_presets()
	_sync_name()
	_sync_params()
	_sync_patterns()
	_sync_issues()
	_sync_footer()
	_sync_hint()
	_sync_selection()
	_sync_empty_state()
	_sync_tips()
	_sync_catalog()
	_sync_review_card()
	_sync_focus_order()
	if _commit_pending and _has_commit_confirm() and _modal_kind == &"":
		_commit_pending = false
		_open_commit_modal()


func get_status_text() -> String:
	return _status_text


func set_status(text: String, tone: int = 0) -> void:
	_status_text = text
	_status_tone = tone
	_sync_hint()


func set_input_enabled(value: bool) -> void:
	_input_enabled = value
	set_process_unhandled_input(value)


# --- intent surface ---------------------------------------------------------

func select_step(step: StringName) -> void:
	if step == &"":
		return
	if step == _active_step:
		_sync_rail()
		return
	_active_step = step
	_ensure_built()
	_snapshot["step"] = step
	_sync_rail()
	_sync_header()
	_advanced_open = false
	_sync_step_panel()
	_sync_presets()
	_sync_name()
	_sync_params()
	_sync_patterns()
	_sync_empty_state()
	_streets_draw = false
	_sync_catalog()
	_sync_review_card()
	_sync_focus_order()
	intent.emit(&"select_step", {"step": step})


## Keyboard and Esc handling. Consumes planner shortcuts only while a session is
## bound, so a closed planner never takes Ctrl+Z from the district.
func handle_shortcut(event: InputEvent) -> bool:
	if not _input_enabled or event == null:
		return false
	# A focused text field owns every key, including Enter and the undo/redo chords,
	# so typing in a name field never rewinds or commits the district.
	if _text_field_has_focus():
		return false
	if event.is_action_pressed(&"ui_cancel"):
		if _context_panel != null and _context_panel.visible:
			close_context_menu()
			return true
		if is_modal_open():
			_close_modal()
			return true
		# Plain Esc is not the HUD's: leave it unhandled so the world routes it to the
		# session cascade (gesture -> step -> discard offer -> close). Only an open
		# context menu or modal above consumes it first. `request_close` stays the
		# public close intent (DESIGN §11); no `cancel` intent is added.
		return false
	if event.is_action_pressed(&"undo", false, true):
		if _can_undo():
			intent.emit(&"undo", {})
		return true
	if event.is_action_pressed(&"redo", false, true):
		if _can_redo():
			intent.emit(&"redo", {})
		return true
	if event.is_action_pressed(&"ui_accept"):
		if is_modal_open():
			_on_modal_confirm()
		else:
			_open_commit_flow()
		return true
	return false


# --- layout -----------------------------------------------------------------

## Explicit layout for a design-space size, public so the two acceptance sizes are
## testable without a window.
func layout_for_size(viewport: Vector2) -> void:
	_ensure_built()
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	_last_viewport = viewport
	if _mounted:
		_layout_mounted(viewport)
		return
	var rail_width := clampf(RAIL_WIDTH, 150.0, maxf(viewport.x * 0.20, 150.0))
	_rail_panel.position = Vector2(0.0, maxf(RAIL_TOP, _top_inset))
	_rail_panel.size = Vector2(rail_width, _rail_panel.get_combined_minimum_size().y)

	var quote_width := minf(QUOTE_MAX_WIDTH, maxf(viewport.x - EDGE * 2.0, 160.0))
	var quote_height := _quote_panel.get_combined_minimum_size().y
	_quote_panel.position = Vector2(roundf((viewport.x - quote_width) * 0.5), QUOTE_TOP)
	_quote_panel.size = Vector2(quote_width, quote_height)

	var counts_width := minf(viewport.x - EDGE * 2.0, maxf(_counts_panel.get_combined_minimum_size().x, 260.0))
	_counts_panel.position = Vector2(
		roundf((viewport.x - counts_width) * 0.5), QUOTE_TOP + quote_height + 6.0
	)
	_counts_panel.size = Vector2(counts_width, COUNTS_HEIGHT)

	# First-run tips sit under the quote/counts stack, to the right of the rail, so
	# they never cover the step buttons or the bottom panel.
	if _tips != null:
		_tips.layout_for_size(viewport, Vector2(
			_rail_panel.position.x + _rail_panel.size.x + EDGE,
			_counts_panel.position.y + COUNTS_HEIGHT + 8.0
		))

	# The panel must never be shorter than its own rows need, or the footer hangs
	# past the bottom edge at 1280x720; the cap yields to the minimum.
	var needed := maxf(_content_panel.get_combined_minimum_size().y, CONTENT_MIN_HEIGHT)
	var content_height := clampf(viewport.y * 0.30, needed, maxf(CONTENT_MAX_HEIGHT, needed))
	var bottom := maxf(viewport.y - _bottom_inset, 0.0)
	# A Control's size is clamped up to its combined minimum, so the dock is placed
	# from the height it actually took: a step with more rows grows upward instead of
	# hanging past the bottom edge and over the district bar.
	_content_panel.size = Vector2(viewport.x, content_height)
	var docked_height := maxf(_content_panel.size.y, content_height)
	_hint_panel.position = Vector2(0.0, bottom - docked_height - HINT_HEIGHT)
	_hint_panel.size = Vector2(viewport.x, HINT_HEIGHT)
	_content_panel.position = Vector2(0.0, bottom - docked_height)
	_content_panel.size = Vector2(viewport.x, docked_height)
	_apply_dock_corners()
	_layout_context()
	if _selection_card != null:
		_selection_card.layout_for_size(viewport, _content_panel.position.y)
	_layout_review_card(viewport, _hint_panel.position.y)
	if is_modal_open():
		_layout_modal(viewport)


## HV3.1: mounted in the catalog, only the hint strip (over the catalog's top edge), the
## tips, the selection card and the review card float; the rail, the quote card, the
## counts row and the docked panel are hidden.
func _layout_mounted(viewport: Vector2) -> void:
	var rect := _catalog_rect
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		rect = Rect2(Vector2(0.0, viewport.y - _bottom_inset), Vector2(viewport.x, _bottom_inset))
	_hint_panel.position = Vector2(rect.position.x, rect.position.y - HINT_HEIGHT)
	_hint_panel.size = Vector2(rect.size.x, HINT_HEIGHT)
	_hint_panel.set_corner_radii(Tokens.R_MD, Tokens.R_MD, 0, 0)
	if _tips != null:
		_tips.layout_for_size(viewport, Vector2(EDGE, maxf(RAIL_TOP, _top_inset)))
	_layout_context()
	if _selection_card != null:
		_selection_card.layout_for_size(viewport, _hint_panel.position.y)
	_layout_review_card(viewport, rect.position.y)
	_fit_hint_to_card()
	if is_modal_open():
		_layout_modal(viewport)


## The review card docks on the right, its bottom just above `bottom` (the status block
## when mounted), and never climbs past the top strip.
func _layout_review_card(viewport: Vector2, bottom: float) -> void:
	if _review_card == null or not _review_card.visible:
		return
	var width := minf(PlannerReviewCard.WIDTH, maxf(viewport.x - EDGE * 2.0, 200.0))
	var height := _review_card.get_combined_minimum_size().y
	var top := maxf(RAIL_TOP, _top_inset)
	_review_card.size = Vector2(width, height)
	var y := maxf(bottom - _review_card.size.y - REVIEW_GAP, top)
	_review_card.position = Vector2(viewport.x - _review_card.size.x - REVIEW_GAP, y)


## Reserve the district's own bottom bar so the planner docks above it instead of
## covering the minimap, modes and treasury with pearl glass. 0 removes the reserve.
## Push the rail below real district chrome that is taller than RAIL_TOP. The base
## top is never crossed, so the rail always clears the chip and the scenario row.
func set_top_inset(px: float) -> void:
	_top_inset = maxf(px, 0.0)
	layout_for_size(_last_viewport if _last_viewport.x > 0.0 else _logical_viewport())


func get_top_inset() -> float:
	return maxf(RAIL_TOP, _top_inset)


func set_bottom_inset(px: float) -> void:
	_bottom_inset = maxf(px, 0.0)
	layout_for_size(_last_viewport if _last_viewport.x > 0.0 else _logical_viewport())


func get_bottom_inset() -> float:
	return _bottom_inset


func get_panels() -> Array[Control]:
	_ensure_built()
	var out: Array[Control] = []
	# HV3.1: a panel the catalog replaced (hidden while mounted) is not on screen.
	for panel in _panels:
		if panel.visible:
			out.append(panel)
	return out


func get_panel_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for panel in get_panels():
		out.append(Rect2(panel.position, panel.size))
	return out


# --- accessors --------------------------------------------------------------

func get_step_rail() -> PlannerStepRail:
	_ensure_built()
	return _rail


func get_quote_total_text() -> String:
	return _quote_total.text if _quote_total != null else ""


func get_balance_after_text() -> String:
	return _quote_balance.text if _quote_balance != null else ""


func get_quote_expand_button() -> IconButton:
	return _quote_expand


func get_seed_text() -> String:
	return _seed_label.text if _seed_label != null else ""


func is_quote_expanded() -> bool:
	return _quote_expanded


func get_quote_item_count() -> int:
	return _quote_items.get_child_count() if _quote_items != null else 0


func get_counts_text() -> String:
	return _counts_label.text if _counts_label != null else ""


func get_hint_text() -> String:
	return _hint_label.text if _hint_label != null else ""


func get_param_row(id: StringName) -> PlannerParamRow:
	return _param_rows.get(id) as PlannerParamRow


func get_param_control(id: StringName) -> Control:
	var row := get_param_row(id)
	return row.get_control() if row != null else null


func get_visible_params() -> int:
	return _param_rows.size()


func get_pattern_card(id: StringName) -> PlannerPatternCard:
	return _pattern_cards.get(id) as PlannerPatternCard


func get_visible_patterns() -> int:
	return _pattern_cards.size()


func get_vary_button() -> Button:
	return _vary_button


func get_issue_row_count() -> int:
	return _issue_count


func get_issue_fix_button(code: StringName) -> Button:
	if _issues_box == null:
		return null
	for child in _issues_box.get_children():
		var button := child.get_node_or_null("Fix") as Button
		if button != null and StringName(str(button.get_meta("code", &""))) == code:
			return button
	return null


func get_undo_button() -> IconButton:
	return _undo_button


func get_redo_button() -> IconButton:
	return _redo_button


func get_commit_button() -> Button:
	return _commit_button


func get_discard_button() -> Button:
	return _discard_button


func get_context_action_button(action: StringName) -> Button:
	return _context_buttons.get(action) as Button


func is_context_menu_open() -> bool:
	return _context_panel != null and _context_panel.visible


func get_modal() -> Control:
	return _modal


func get_modal_card() -> Control:
	return _modal_card


func is_modal_open() -> bool:
	return _modal != null and _modal.visible


func get_modal_confirm_button() -> Button:
	return _modal_confirm


func get_modal_cancel_button() -> Button:
	return _modal_cancel


## CP4.4: the third modal button (Keep draft on the close flow, hidden elsewhere).
func get_modal_extra_button() -> Button:
	return _modal_extra


func get_commit_notice_text() -> String:
	return _modal_notice.text if _modal_notice != null and _modal_notice.visible else ""


func is_commit_modal_changed() -> bool:
	return _commit_changed


func get_advisory_checkbox_count() -> int:
	return _advisory_checks.size()


func get_advisory_checkbox(index: int) -> CheckBox:
	if index < 0 or index >= _advisory_checks.size():
		return null
	return _advisory_checks[index]


## Null when the modal has one advisory or none: a single row needs no second control.
func get_acknowledge_all_checkbox() -> CheckBox:
	return _modal_all_check


## The bounded inner list. Its height is capped, so the modal footer stays on screen.
func get_advisory_scroll() -> ScrollContainer:
	return _modal_advisory_scroll


## The revision the open modal will send, and the advisory set it displayed. The host
## captures both before a refusal so a same-revision hard failure is not mistaken for a
## changed quote.
func get_pending_quote_revision() -> int:
	return _pending_quote_revision


func get_commit_advisory_signature() -> String:
	return _advisory_signature


func is_modal_confirm_enabled() -> bool:
	return _modal_confirm != null and not _modal_confirm.disabled


## The modal body in display order, so a test can assert the numbers a player sees.
func get_modal_line_texts() -> Array[String]:
	var out: Array[String] = []
	if _modal_lines == null:
		return out
	for child in _modal_lines.get_children():
		var label := child as Label
		if label != null:
			out.append(label.text)
	return out


func get_name_field() -> LineEdit:
	return _name_edit


func get_visible_presets() -> int:
	return _preset_buttons.size() if _presets_section != null and _presets_section.visible else 0


func get_preset_button(id: StringName) -> Button:
	return _preset_buttons.get(id) as Button


func get_preset_card(id: StringName) -> PlannerPatternCard:
	return _preset_buttons.get(id) as PlannerPatternCard


func get_modal_title_text() -> String:
	return _modal_title.text if _modal_title != null else ""


func is_empty_state_visible() -> bool:
	return _empty_state != null and _empty_state.visible


func get_empty_title_text() -> String:
	return _empty_title.text if _empty_title != null else ""


func get_empty_body_text() -> String:
	return _empty_body.text if _empty_body != null else ""


func get_active_step() -> StringName:
	return _active_step


func get_tips() -> PlannerTips:
	_ensure_built()
	return _tips


# --- HV3.1: the planner inside the catalog -----------------------------------------

## The control HUDRoot hands to `FlyoutDrawer.set_override` while a session is bound.
func get_catalog_content() -> Control:
	_ensure_built()
	return _catalog


func get_catalog() -> PlannerCatalog:
	_ensure_built()
	return _catalog


func get_review_card() -> PlannerReviewCard:
	_ensure_built()
	return _review_card


func is_catalog_mounted() -> bool:
	return _mounted


func get_quote_total_cents() -> int:
	var quote: Variant = _snapshot.get("quote", {})
	return int((quote as Dictionary).get("total_cents", 0)) if quote is Dictionary else 0


## Move the step body into the catalog (true) or back to the docked panel (false).
## `rect` is the catalog area in this HUD's space; the hint strip sits on its top edge.
func set_catalog_mounted(value: bool, rect: Rect2 = Rect2()) -> void:
	_ensure_built()
	if rect.size.x > 0.0 and rect.size.y > 0.0:
		_catalog_rect = rect
	if value != _mounted:
		_mounted = value
		var target: Control = _catalog.get_body_host() if value else _content_panel
		if _content_margin.get_parent() != null:
			_content_margin.get_parent().remove_child(_content_margin)
		target.add_child(_content_margin)
		_content_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var pad := 0 if value else 12
		var pad_v := 0 if value else 8
		_content_margin.add_theme_constant_override("margin_left", pad)
		_content_margin.add_theme_constant_override("margin_right", pad)
		_content_margin.add_theme_constant_override("margin_top", pad_v)
		_content_margin.add_theme_constant_override("margin_bottom", pad_v)
		for panel in [_rail_panel, _quote_panel, _counts_panel, _content_panel]:
			(panel as Control).visible = not value
		# The step column already names the step, and Commit lives on the review card.
		_step_title.visible = not value
		_commit_button.visible = not value
		# The hint strip already says the step's sentence, and the review card lists the
		# issues: the catalog's short item area keeps the step's own controls.
		_step_panel.set_hint_visible(not value)
		_issues_section.visible = not value
		_content_scroll.custom_minimum_size.y = 0.0 if value else CONTENT_MIN_HEIGHT
		# The Streets patterns are the tool column; the Vary button stays.
		var pattern_scroll := _patterns_flow.get_parent() as Control
		if pattern_scroll != null:
			pattern_scroll.visible = not value
		_sync_catalog()
		_sync_review_card()
		_sync_focus_order()
	layout_for_size(_last_viewport if _last_viewport.x > 0.0 else _logical_viewport())


func set_catalog_rect(rect: Rect2) -> void:
	_catalog_rect = rect
	if _mounted:
		layout_for_size(_last_viewport if _last_viewport.x > 0.0 else _logical_viewport())


func get_catalog_rect() -> Rect2:
	return _catalog_rect


## "Show me": frame the centre of `points` (plan space) with a radius that holds them all.
func frame_focus(points: Array) -> void:
	var valid: Array[Vector2] = []
	for point in points:
		if point is Vector2:
			valid.append(point)
	if valid.is_empty():
		return
	var center := Vector2.ZERO
	for point in valid:
		center += point
	center /= float(valid.size())
	var radius := 0.0
	for point in valid:
		radius = maxf(radius, point.distance_to(center))
	radius = maxf(radius + 12.0, 20.0)
	focus_framed.emit(center, radius)
	var refs := WorldRefs.current
	if refs != null and is_instance_valid(refs) and refs.camera != null and refs.camera.has_method(&"frame_position"):
		refs.camera.call(&"frame_position", Vector3(center.x, 0.0, center.y), radius)


## Every string the planner shows: the catalog, the step body, the hint, the review card
## and an open dialog (the "no internal id" check reads this).
func get_planner_texts() -> Array[String]:
	_ensure_built()
	var out: Array[String] = []
	_collect_texts(self, out)
	if _mounted and _catalog != null:
		_collect_texts(_catalog, out)
	return out


func _collect_texts(node: Node, out: Array[String]) -> void:
	if node is CanvasItem and not (node as CanvasItem).visible:
		return
	if node is Label:
		out.append((node as Label).text)
	elif node is Button:
		out.append((node as Button).text)
		out.append((node as Button).tooltip_text)
	elif node is LineEdit:
		out.append((node as LineEdit).text)
	for child in node.get_children():
		_collect_texts(child, out)


func _build_catalog() -> void:
	_catalog = PlannerCatalog.new()
	_catalog.step_pressed.connect(_on_catalog_step)
	_catalog.tool_pressed.connect(_on_catalog_tool)


func _build_review_card() -> void:
	_review_card = PlannerReviewCard.new()
	_review_card.visible = false
	add_child(_review_card)
	_review_card.commit_pressed.connect(_open_commit_flow)
	_review_card.show_me.connect(frame_focus)
	# HV4.1: groups arrive with the snapshot after the last layout; a card that grew
	# downward from its old top ran into the status meters. Re-dock on every change.
	_review_card.minimum_size_changed.connect(_relayout_review_card)
	_review_card.visibility_changed.connect(_relayout_review_card)


func _relayout_review_card() -> void:
	if _last_viewport.x <= 0.0:
		return
	var bottom := _catalog_rect.position.y if _mounted and _catalog_rect.size.y > 0.0 else _last_viewport.y - _bottom_inset
	_layout_review_card(_last_viewport, bottom)
	if _mounted:
		_fit_hint_to_card()


## The hint strip runs along the catalog's top edge and stops short of the review card.
func _fit_hint_to_card() -> void:
	if _hint_panel == null:
		return
	var rect := _catalog_rect
	var width := rect.size.x
	if _review_card != null and _review_card.visible:
		width = minf(width, _review_card.position.x - REVIEW_GAP - rect.position.x)
	_hint_panel.size = Vector2(maxf(width, 0.0), HINT_HEIGHT)


## The steps as catalog rows: the session's steps (or the defaults), then Review. A
## disabled step carries the reason the session would give.
func step_rows() -> Array:
	var steps: Variant = _snapshot.get("steps", [])
	if not (steps is Array) or (steps as Array).is_empty():
		steps = []
		(steps as Array).assign(PlannerStepRail.DEFAULT_STEPS)
	var rows: Array = []
	var outline_closed := true
	var has_entry := true
	for raw in steps as Array:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var id := StringName(str(entry.get("id", &"")))
		var enabled := bool(entry.get("enabled", true))
		if id == &"access" and not enabled:
			outline_closed = false
		elif id != &"area" and id != &"access" and not enabled:
			has_entry = false
	for raw in steps as Array:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var id := StringName(str(entry.get("id", &"")))
		if id == &"review":
			continue
		var enabled := bool(entry.get("enabled", true))
		var done := bool(entry.get("done", false))
		if id == &"access":
			done = outline_closed and has_entry
		rows.append({
			"id": id, "label": str(entry.get("label", id)), "icon": STEP_ICONS.get(id, &""),
			"enabled": enabled, "done": done,
			"reason": "" if enabled else (OUTLINE_REASON if not outline_closed else ENTRY_REASON),
		})
	var review_enabled := outline_closed and has_entry
	rows.append({
		"id": &"review", "label": "Review", "icon": STEP_ICONS[&"review"],
		"enabled": review_enabled, "done": false,
		"reason": "" if review_enabled else (OUTLINE_REASON if not outline_closed else ENTRY_REASON),
	})
	return rows


## The active step's tools: Streets lists its patterns and Draw; every other step reads
## the step option that names its tools (`area_shape`, `mode`, `tool`).
func tool_rows() -> Array:
	var rows: Array = []
	if _active_step == &"streets":
		var patterns: Variant = _snapshot.get("patterns", [])
		if patterns is Array:
			for raw in patterns as Array:
				if raw is Dictionary:
					var id := StringName(str((raw as Dictionary).get("id", &"")))
					if id != &"":
						rows.append({"id": id, "label": str((raw as Dictionary).get("label", _tool_label(id))), "icon": &"ti-layout-grid"})
		if not rows.is_empty():
			rows.append({"id": &"draw", "label": "Draw", "icon": TOOL_ICONS[&"draw"]})
		return rows
	var option := _tool_option()
	for value in option.get("options", []):
		var id := StringName(str(value))
		if NON_TOOL_MODES.has(id):
			continue
		rows.append({"id": id, "label": _tool_label(id), "icon": TOOL_ICONS.get(id, &"")})
	return rows


func active_tool() -> StringName:
	if _active_step == &"streets":
		if _streets_draw:
			return &"draw"
		if not _snapshot.get("pattern_chosen", true):
			return &""
		var params: Dictionary = _snapshot.get("params", {}) if _snapshot.get("params", {}) is Dictionary else {}
		return StringName(str(_snapshot.get("pattern", params.get("pattern", &""))))
	return StringName(str(_tool_option().get("value", "")))


func _tool_option() -> Dictionary:
	var options: Variant = _snapshot.get("step_options", [])
	if not (options is Array):
		return {}
	for wanted in TOOL_OPTION_IDS:
		for raw in options as Array:
			if raw is Dictionary and StringName(str((raw as Dictionary).get("id", &""))) == wanted:
				var values: Variant = (raw as Dictionary).get("options", [])
				if values is Array and (values as Array).size() >= 1:
					return raw
	return {}


func _tool_label(id: StringName) -> String:
	var text := String(id).replace("_", " ")
	return text.substr(0, 1).to_upper() + text.substr(1)


func _sync_catalog() -> void:
	if _catalog == null:
		return
	_catalog.set_steps(step_rows(), _active_step)
	_catalog.set_tools(tool_rows(), active_tool())
	_catalog.set_counts_text(_counts_label.text if _counts_label.text != "No counts yet" else "")


func _sync_review_card() -> void:
	if _review_card == null:
		return
	_review_card.setup(_snapshot)
	var show := _active_step == &"review"
	if show != _review_card.visible:
		_review_card.visible = show
	if show:
		_layout_review_card(
			_last_viewport if _last_viewport.x > 0.0 else _logical_viewport(),
			(_last_viewport.y if _last_viewport.y > 0.0 else _logical_viewport().y) - _bottom_inset
				if _mounted else _hint_panel.position.y
		)


func _on_catalog_step(id: StringName) -> void:
	for row in step_rows():
		if StringName(str(row.get("id", &""))) != id:
			continue
		if not bool(row.get("enabled", true)):
			set_status(str(row.get("reason", "")), 1)
			_sync_catalog()
			return
	select_step(id)


func _on_catalog_tool(id: StringName) -> void:
	if _active_step == &"streets":
		if id == &"draw":
			_streets_draw = true
			_sync_catalog()
			return
		_streets_draw = false
		intent.emit(&"select_pattern", {"pattern": id, "id": id})
		_sync_catalog()
		return
	var option := _tool_option()
	if option.is_empty():
		return
	_on_param_changed(StringName(str(option.get("id", &""))), String(id))


## The confirm dialog lists advisory groups, never one row per advisory, and starts from
## the review card's ticks.
func _build_advisory_groups(confirm: Dictionary) -> void:
	var groups := PlannerReviewCard.groups_for({"commit_confirm": confirm, "issues": confirm.get("advisories", [])})
	_advisory_group_ids.clear()
	for group in groups:
		var id := StringName(str(group.get("group", &"")))
		var label := str(group.get("label", "")).strip_edges()
		if label.is_empty():
			continue
		var count := int(group.get("count", 1))
		var check := CheckBox.new()
		check.name = "Acknowledge_%d" % _advisory_checks.size()
		check.text = "Acknowledge: %s" % label if count <= 1 else "Acknowledge: %s ×%d" % [label, count]
		check.tooltip_text = label
		check.focus_mode = Control.FOCUS_ALL
		check.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		check.set_pressed_no_signal(_review_card != null and _review_card.is_group_acknowledged(id))
		var index := _advisory_checks.size()
		check.toggled.connect(func(pressed: bool) -> void:
			_mirror_group_tick(index, pressed)
			_on_advisory_toggled(pressed))
		_modal_advisory_list.add_child(check)
		_advisory_checks.append(check)
		_advisory_group_ids.append(id)
	_advisory_signature = _advisory_signature_of(confirm.get("advisories", []))
	var rows := _advisory_checks.size()
	_modal_advisory_scroll.visible = rows > 0
	_modal_advisory_scroll.custom_minimum_size.y = minf(float(rows) * ADVISORY_ROW_HEIGHT, MAX_ADVISORY_HEIGHT)


func _mirror_group_tick(index: int, pressed: bool) -> void:
	if _review_card != null and index >= 0 and index < _advisory_group_ids.size():
		_review_card.set_group_acknowledged(_advisory_group_ids[index], pressed)


## Reduced motion makes the tips appear instantly and leaves no tween running.
func set_reduced_motion(value: bool) -> void:
	_ensure_built()
	_tips.set_reduced_motion(value)


func is_reduced_motion() -> bool:
	_ensure_built()
	return _tips.is_reduced_motion()


## The keyboard order, top-to-bottom and left-to-right: quote pill, step rail, tips,
## then the bottom panel's reading order (header, step controls, presets, name,
## settings, patterns, issues) and the footer. Only visible, enabled controls.
func get_focus_order() -> Array[Control]:
	_ensure_built()
	var out: Array[Control] = []
	_append_focus(out, _quote_expand)
	for id in _rail.get_step_ids():
		_append_focus(out, _rail.get_step_button(id))
	if _tips != null:
		_append_focus(out, _tips.get_skip_button())
	_append_focus(out, _selection_button)
	_collect_focus(_step_panel, out)
	_collect_focus(_presets_flow, out)
	_append_focus(out, _name_edit)
	_collect_focus(_params_box, out)
	_append_focus(out, _advanced_button)
	_collect_focus(_advanced_box, out)
	_append_focus(out, _vary_button)
	_collect_focus(_patterns_flow, out)
	_collect_focus(_issues_box, out)
	_append_focus(out, _undo_button)
	_append_focus(out, _redo_button)
	_append_focus(out, _discard_button)
	_append_focus(out, _commit_button)
	if is_modal_open():
		_collect_focus(_modal_card, out)
	return out


## A sentence for the row: grouped digits, capital first letter, terminal full stop.
## HV3.1: the alley carver refuses with a code (kept as the issue's reason, which the golden
## hashes pin); the player reads a sentence (PROPOSAL §8.5: no internal name reaches a reason).
const ALLEY_REFUSAL_TEXT := {
	&"no_loop": "the block has no frontage loop",
	&"no_opposing_frontages": "the block has no two facing streets",
	&"no_alley_band": "the block is too shallow for an alley",
	&"alley_too_shallow": "the block is too shallow for an alley",
	&"no_spine": "the block's shape leaves no straight spine",
	&"split_not_clean": "the block's shape leaves no straight spine",
	&"endpoint_off_frontage": "an end of the alley would miss the street",
	&"endpoint_not_a_street": "an end of the alley would not meet a street",
	&"too_short": "the alley would be too short",
	&"alley_join_too_sharp": "the alley would meet a street too sharply",
	&"not_across_the_block": "the alley would not cross the block",
}


static func alley_refusal_sentence(code: StringName) -> String:
	return "A rear alley does not fit one block: %s." % str(ALLEY_REFUSAL_TEXT.get(code, "its shape does not allow one"))


static func issue_sentence(issue: Dictionary) -> String:
	if StringName(str(issue.get("code", &""))) == &"alley_refused":
		return alley_refusal_sentence(StringName(str(issue.get("reason", ""))))
	var reason := grouped_digits(str(issue.get("reason", issue.get("code", "Issue")))).strip_edges()
	if reason.is_empty():
		reason = "Issue"
	reason = reason.substr(0, 1).to_upper() + reason.substr(1)
	if not [".", "!", "?"].has(reason.substr(reason.length() - 1)):
		reason += "."
	return reason


## The verb on the fix button, so the chip reads "3 lots are too narrow. Merge them".
static func issue_fix_label(issue: Dictionary) -> String:
	var fix: Variant = issue.get("fix", null)
	if fix is Dictionary:
		var label := str((fix as Dictionary).get("label", "")).strip_edges()
		if not label.is_empty():
			return label
	var haystack := ("%s %s" % [str(issue.get("code", "")), str(issue.get("reason", ""))]).to_lower()
	if haystack.contains("re-tile") or haystack.contains("retile"):
		return "Re-tile the block"
	for rule in ISSUE_VERB_RULES:
		if haystack.contains(str(rule.get("match", ""))):
			return str(rule.get("label", DEFAULT_ISSUE_VERB))
	return DEFAULT_ISSUE_VERB


## Group runs of four or more digits; decimals and short counts stay untouched.
static func grouped_digits(text: String) -> String:
	var out := ""
	var index := 0
	while index < text.length():
		var character := text[index]
		if character < "0" or character > "9":
			out += character
			index += 1
			continue
		var start := index
		while index < text.length() and text[index] >= "0" and text[index] <= "9":
			index += 1
		var digits := text.substr(start, index - start)
		out += HudFormat.format_grouped(int(digits)) if digits.length() >= 4 else digits
	return out


func _append_focus(out: Array[Control], control: Control) -> void:
	if control == null or not is_instance_valid(control):
		return
	if not control.is_visible_in_tree() or control.focus_mode == Control.FOCUS_NONE:
		return
	var button := control as BaseButton
	if button != null and button.disabled:
		return
	out.append(control)


func _collect_focus(node: Node, out: Array[Control]) -> void:
	if node == null:
		return
	for child in node.get_children():
		var control := child as Control
		if control == null:
			_collect_focus(child, out)
			continue
		if not control.is_visible_in_tree():
			continue
		if control.focus_mode != Control.FOCUS_NONE:
			var button := control as BaseButton
			if button == null or not button.disabled:
				out.append(control)
		# A row container (PlannerParamRow) holds its focusable child.
		if not control is BaseButton:
			_collect_focus(control, out)


func _sync_focus_order() -> void:
	var order := get_focus_order()
	var count := order.size()
	if count == 0:
		return
	for index in count:
		var next := order[(index + 1) % count]
		var previous := order[(index - 1 + count) % count]
		order[index].focus_next = order[index].get_path_to(next)
		order[index].focus_previous = order[index].get_path_to(previous)


# --- CP3.5 step panels -------------------------------------------------------

func get_step_panel() -> PlannerStepPanel:
	_ensure_built()
	return _step_panel


func get_advanced_button() -> Button:
	return _advanced_button


func is_advanced_open() -> bool:
	return _advanced_open


func set_advanced_open(value: bool) -> void:
	_advanced_open = value
	_sync_advanced()
	if _last_viewport.x > 0.0:
		layout_for_size(_last_viewport)


## The rows the current step actually shows: a built row another step owns is hidden.
func get_visible_param_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _param_rows.keys():
		var row := _param_rows[id] as PlannerParamRow
		if row != null and row.is_visible_in_tree():
			out.append(StringName(str(id)))
	return out


func get_selection_card() -> PlannerSelectionCard:
	_ensure_built()
	return _selection_card


## Counters for the no-full-rebuild assertion (CP3.5). Each only moves when the tree
## or a panel really is rebuilt, never on a value change.
func get_full_build_count() -> int:
	return _full_builds


func get_param_rebuild_count() -> int:
	return _param_builds


func get_step_panel_build_count() -> int:
	return _step_panel.get_build_count() if _step_panel != null else 0


## Open the selection's context menu. False when the snapshot carries no selection
## key: there is nothing to act on, so no invented menu.
func open_context_menu() -> bool:
	_ensure_built()
	var selection: Dictionary = _snapshot.get("selection", {})
	var key := StringName(str(selection.get("key", &"")))
	if key == &"":
		return false
	_context_key = key
	_context_panel.visible = true
	_layout_context()
	return true


func close_context_menu() -> void:
	if _context_panel != null:
		_context_panel.visible = false


# --- build ------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_full_builds += 1
	_build_rail()
	_build_quote()
	_build_counts()
	_build_hint()
	_build_tips()
	_build_content()
	_build_context_menu()
	_build_selection_card()
	_build_modal()
	_build_catalog()
	_build_review_card()
	# IconButton's own _ready() sets FOCUS_NONE (the district chrome's behaviour), and
	# it runs when the button enters the tree. The planner's icon buttons are part of
	# the keyboard order, so their focus is restored once the tree is built.
	for button in [_quote_expand, _selection_button, _undo_button, _redo_button]:
		if button != null:
			button.focus_mode = Control.FOCUS_ALL


func _build_rail() -> void:
	_rail_panel = _make_panel("StepRailPanel")
	var box := _pad(_rail_panel, 8, 6, 8, 6)
	_rail = PlannerStepRail.new()
	_rail.name = "PlannerStepRail"
	_rail.step_selected.connect(select_step)
	box.add_child(_rail)


func _build_quote() -> void:
	_quote_panel = _make_panel("QuotePill")
	_quote_box = _pad(_quote_panel, 10, 6, 10, 6)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	_quote_total = _label("§ 0", &"NumericStrong", Tokens.FS_HEAD)
	_quote_total.name = "QuoteTotal"
	row.add_child(_quote_total)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_quote_expand = _icon_button(&"ti-arrows-split", "Show the quote items")
	_quote_expand.name = "QuoteExpand"
	_quote_expand.pressed.connect(_toggle_quote)
	row.add_child(_quote_expand)
	_quote_box.add_child(row)
	_quote_balance = _label("", &"NumericLabel", Tokens.FS_MICRO)
	_quote_balance.name = "BalanceAfter"
	_quote_balance.add_theme_color_override("font_color", Tokens.INK_800)
	_quote_box.add_child(_quote_balance)
	_quote_items = VBoxContainer.new()
	_quote_items.name = "QuoteItems"
	_quote_items.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quote_items.add_theme_constant_override("separation", 2)
	_quote_items.visible = false
	_quote_box.add_child(_quote_items)


func _build_counts() -> void:
	_counts_panel = _make_panel("CountsRow")
	var box := _pad(_counts_panel, 12, 4, 12, 4)
	_counts_label = _label("", &"NumericLabel", Tokens.FS_CAPTION)
	_counts_label.name = "Counts"
	_counts_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_counts_label)


func _build_tips() -> void:
	_tips = PlannerTips.new()
	_tips.name = "PlannerTips"
	add_child(_tips)
	_tips.dismissed.connect(_sync_focus_order)


func _build_hint() -> void:
	_hint_panel = _make_panel("HintStrip")
	var box := _pad(_hint_panel, 12, 4, 12, 4)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	_hint_icon = _icon_rect(&"ti-info-circle", TEXT_MUTED, 14.0)
	row.add_child(_hint_icon)
	_hint_label = _label("", &"NumericLabel", Tokens.FS_MICRO)
	_hint_label.name = "Hint"
	_hint_label.add_theme_color_override("font_color", Tokens.INK_800)
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_hint_label)
	box.add_child(row)


func _build_content() -> void:
	_content_panel = _make_panel("StepContentPanel")
	var box := _pad(_content_panel, 12, 8, 12, 8)
	_content_margin = box.get_parent() as MarginContainer

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 8)
	_step_title = _label("Area", &"DisplayLabel", Tokens.FS_TITLE)
	_step_title.name = "StepTitle"
	header.add_child(_step_title)
	_step_note = _label("", &"NumericLabel", Tokens.FS_MICRO)
	_step_note.add_theme_color_override("font_color", Tokens.INK_800)
	_step_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_step_note)
	_seed_label = _label("", &"NumericLabel", Tokens.FS_MICRO)
	_seed_label.add_theme_color_override("font_color", Tokens.INK_800)
	header.add_child(_seed_label)
	_selection_button = _icon_button(&"ti-pointer", "Selection actions")
	_selection_button.name = "SelectionButton"
	_selection_button.visible = false
	_selection_button.pressed.connect(_on_selection_pressed)
	header.add_child(_selection_button)
	box.add_child(header)

	_content_scroll = ScrollContainer.new()
	_content_scroll.name = "ContentScroll"
	_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_scroll.custom_minimum_size.y = CONTENT_MIN_HEIGHT
	# PASS (not STOP): the scroll needs the wheel, but the panel itself still lets a
	# world drag through everywhere else.
	_content_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(_content_scroll)
	var content := VBoxContainer.new()
	content.name = "ContentBody"
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 3)
	_content_scroll.add_child(content)

	# CP3.5: one full-width strip of step-specific controls under the header, so the
	# three generic columns keep the width they had.
	_step_panel = PlannerStepPanel.new()
	_step_panel.name = "StepPanel"
	_step_panel.intent.connect(_on_step_intent)
	content.add_child(_step_panel)

	# CP4.4: the Streets step's preset row. A snapshot without presets hides it, so
	# the panel is unchanged until CP4.5 publishes a library.
	_presets_section = VBoxContainer.new()
	_presets_section.name = "PresetsSection"
	_presets_section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_presets_section.add_theme_constant_override("separation", 3)
	_presets_section.visible = false
	var presets_caption := _label("Presets", &"TrackedLabel", Tokens.FS_MICRO)
	presets_caption.add_theme_color_override("font_color", Tokens.INK_800)
	_presets_section.add_child(presets_caption)
	_presets_flow = HFlowContainer.new()
	_presets_flow.name = "Presets"
	_presets_flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_presets_flow.add_theme_constant_override("h_separation", 6)
	_presets_flow.add_theme_constant_override("v_separation", 4)
	_presets_section.add_child(_presets_flow)
	content.add_child(_presets_section)

	# CP4.4: the community's name, editable in Review (`set_name`).
	_name_section = HBoxContainer.new()
	_name_section.name = "NameSection"
	_name_section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_section.add_theme_constant_override("separation", 8)
	_name_section.visible = false
	var name_caption := _label("Name", &"NumericLabel", Tokens.FS_CAPTION)
	name_caption.custom_minimum_size.x = 118.0
	_name_section.add_child(name_caption)
	_name_edit = LineEdit.new()
	_name_edit.name = "NameField"
	_name_edit.placeholder_text = "Community"
	_name_edit.tooltip_text = "The name this community is saved and listed under"
	_name_edit.max_length = 64
	_name_edit.custom_minimum_size.x = 240.0
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_submitted.connect(_on_name_submitted)
	_name_edit.focus_exited.connect(_on_name_focus_exited)
	_name_section.add_child(_name_edit)
	content.add_child(_name_section)

	var body := HBoxContainer.new()
	body.name = "Body"
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	content.add_child(body)

	_params_section = _section(body, "Settings", 0.9)
	_params_box = VBoxContainer.new()
	_params_box.name = "Params"
	_params_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_params_box.add_theme_constant_override("separation", 4)
	_params_section.add_child(_scroll(_params_box, 54.0))
	_advanced_button = _text_button("Advanced", &"PillButton", "Show the step's advanced settings")
	_advanced_button.name = "Advanced"
	_advanced_button.tooltip_text = "Profiles, angle, greenway and setbacks"
	_advanced_button.visible = false
	_advanced_button.pressed.connect(_toggle_advanced)
	_params_section.add_child(_advanced_button)
	_advanced_box = VBoxContainer.new()
	_advanced_box.name = "AdvancedRows"
	_advanced_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_advanced_box.add_theme_constant_override("separation", 4)
	_advanced_box.visible = false
	_advanced_scroll = _scroll(_advanced_box, 54.0)
	_advanced_scroll.visible = false
	_params_section.add_child(_advanced_scroll)

	_patterns_section = _section(body, "Pattern", 1.35)
	var vary_row := HBoxContainer.new()
	vary_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vary_row.add_theme_constant_override("separation", 6)
	var vary_spacer := Control.new()
	vary_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vary_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vary_row.add_child(vary_spacer)
	_vary_button = Button.new()
	_vary_button.name = "Vary"
	_vary_button.text = "Vary"
	_vary_button.theme_type_variation = &"PillButton"
	_vary_button.focus_mode = Control.FOCUS_ALL
	_vary_button.tooltip_text = "Reseed a curving layout (the seed stays visible)"
	_vary_button.pressed.connect(_on_vary_pressed)
	vary_row.add_child(_vary_button)
	_patterns_section.add_child(vary_row)
	_patterns_flow = HFlowContainer.new()
	_patterns_flow.name = "Patterns"
	_patterns_flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_patterns_flow.add_theme_constant_override("h_separation", 6)
	_patterns_flow.add_theme_constant_override("v_separation", 6)
	_patterns_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A card is exactly 84 px tall (CP5.4); the scroll's floor is the card, not 96,
	# so the docked panel still clears the rail and the hint strip at 1280x720.
	_patterns_section.add_child(_scroll(_patterns_flow, 84.0))

	_empty_state = VBoxContainer.new()
	_empty_state.name = "EmptyState"
	_empty_state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_state.add_theme_constant_override("separation", 4)
	var empty_top := Control.new()
	empty_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty_top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_state.add_child(empty_top)
	_empty_title = _label("", &"DisplayLabel", Tokens.FS_LABEL)
	_empty_title.name = "EmptyTitle"
	_empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_state.add_child(_empty_title)
	_empty_body = _label("", &"NumericLabel", Tokens.FS_CAPTION)
	_empty_body.name = "EmptyBody"
	_empty_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A wrapped label measures one word per line at width zero; a floor width keeps
	# the panel's minimum height sane before the first layout pass.
	_empty_body.custom_minimum_size.x = 240.0
	_empty_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_body.add_theme_color_override("font_color", Tokens.INK_800)
	_empty_state.add_child(_empty_body)
	var empty_bottom := Control.new()
	empty_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty_bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_state.add_child(empty_bottom)
	body.add_child(_empty_state)

	_issues_section = _section(body, "Issues", 1.0)
	_issues_section.name = "IssuesSection"
	_issues_box = VBoxContainer.new()
	_issues_box.name = "Issues"
	_issues_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_issues_box.add_theme_constant_override("separation", 4)
	_issues_section.add_child(_scroll(_issues_box))

	var footer := HBoxContainer.new()
	footer.name = "Footer"
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_constant_override("separation", 6)
	_undo_button = _icon_button(&"ti-arrow-back-up", "Undo (Ctrl+Z)")
	_undo_button.name = "Undo"
	_undo_button.pressed.connect(_on_undo_pressed)
	footer.add_child(_undo_button)
	_redo_button = _icon_button(&"ti-arrow-forward-up", "Redo (Ctrl+Shift+Z)")
	_redo_button.name = "Redo"
	_redo_button.pressed.connect(_on_redo_pressed)
	footer.add_child(_redo_button)
	var footer_spacer := Control.new()
	footer_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(footer_spacer)
	_discard_button = _text_button("Discard", &"", "Discard this plan (Esc)")
	_discard_button.name = "Discard"
	_discard_button.pressed.connect(_on_discard_pressed)
	footer.add_child(_discard_button)
	_commit_button = _text_button("Commit", &"PrimaryButton", "Commit the plan (Enter)")
	_commit_button.name = "Commit"
	_commit_button.pressed.connect(_on_commit_pressed)
	footer.add_child(_commit_button)
	box.add_child(footer)


func _build_context_menu() -> void:
	_context_panel = GlassPanel.new()
	_context_panel.name = "SelectionMenu"
	_context_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_context_panel.set_corner_radius(Tokens.R_MD)
	_context_panel.visible = false
	add_child(_context_panel)
	var box := _pad(_context_panel, 6, 6, 6, 6)
	var title := _label("Selection", &"TrackedLabel", Tokens.FS_MICRO)
	box.add_child(title)
	var actions := VBoxContainer.new()
	actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.add_theme_constant_override("separation", 2)
	box.add_child(actions)
	for entry in CONTEXT_ACTIONS:
		var action: StringName = entry.get("id", &"")
		var hint := str(CONTEXT_ACTION_HINTS.get(action, "Send %s" % action))
		var button := _text_button(str(entry.get("label", action)), &"PillButton", hint)
		button.name = "Context_%s" % String(action)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(_on_context_action.bind(action))
		actions.add_child(button)
		_context_buttons[action] = button


func _build_selection_card() -> void:
	_selection_card = PlannerSelectionCard.new()
	_selection_card.name = "SelectionCard"
	_selection_card.intent.connect(_on_context_action_intent)
	add_child(_selection_card)


func _build_modal() -> void:
	_modal = Control.new()
	_modal.name = "PlannerModal"
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.visible = false
	add_child(_modal)
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(0.04, 0.09, 0.15, 0.42)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(scrim)
	_modal_card = GlassPanel.new()
	_modal_card.name = "PlannerModalCard"
	_modal_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_card.set_corner_radius(Tokens.MODAL_RADIUS)
	_modal.add_child(_modal_card)
	var box := _pad(_modal_card, 16, 12, 16, 12)
	_modal_title = _label("", &"DisplayLabel", Tokens.FS_TITLE)
	_modal_title.name = "ModalTitle"
	box.add_child(_modal_title)
	# CP4.4: the changed-cost banner, hidden until a confirm is refused.
	_modal_notice = _label("", &"NumericLabel", Tokens.FS_CAPTION)
	_modal_notice.name = "ModalNotice"
	_modal_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modal_notice.custom_minimum_size.x = 360.0
	_modal_notice.add_theme_color_override("font_color", Tokens.GOLD_500)
	_modal_notice.visible = false
	box.add_child(_modal_notice)
	_modal_lines = VBoxContainer.new()
	_modal_lines.name = "ModalLines"
	_modal_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_lines.add_theme_constant_override("separation", 3)
	box.add_child(_modal_lines)
	_modal_advisories = VBoxContainer.new()
	_modal_advisories.name = "ModalAdvisories"
	_modal_advisories.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_advisories.add_theme_constant_override("separation", 2)
	box.add_child(_modal_advisories)
	_modal_advisory_scroll = ScrollContainer.new()
	_modal_advisory_scroll.name = "ModalAdvisoryScroll"
	_modal_advisory_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_modal_advisory_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_advisory_scroll.visible = false
	box.add_child(_modal_advisory_scroll)
	_modal_advisory_list = VBoxContainer.new()
	_modal_advisory_list.name = "ModalAdvisoryList"
	_modal_advisory_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_advisory_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_advisory_list.add_theme_constant_override("separation", 2)
	_modal_advisory_scroll.add_child(_modal_advisory_list)
	var actions := HBoxContainer.new()
	actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 6)
	_modal_cancel = _text_button("Keep editing", &"PillButton", "Close this dialog (Esc)")
	_modal_cancel.name = "ModalCancel"
	_modal_cancel.pressed.connect(_close_modal)
	actions.add_child(_modal_cancel)
	_modal_extra = _text_button("Keep draft", &"PillButton", "Keep this plan as a draft and close the planner")
	_modal_extra.name = "ModalExtra"
	_modal_extra.visible = false
	_modal_extra.pressed.connect(_on_modal_extra)
	actions.add_child(_modal_extra)
	_modal_confirm = _text_button("Commit", &"PrimaryButton", "Confirm (Enter)")
	_modal_confirm.name = "ModalConfirm"
	_modal_confirm.pressed.connect(_on_modal_confirm)
	actions.add_child(_modal_confirm)
	box.add_child(actions)
	# The theme does not set `font_focus_color` for PillButton, so a focused pearl pill
	# draws its label in the white default and looks blank (CP4.4 720p probe). The two
	# secondary choices therefore pin the normal ink colour for their focused state.
	for button in [_modal_cancel, _modal_extra]:
		button.add_theme_color_override("font_focus_color", Tokens.TEXT_900)


# --- panel helpers ----------------------------------------------------------

func _make_panel(node_name: String) -> GlassPanel:
	var panel := GlassPanel.new()
	panel.name = node_name
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	_panels.append(panel)
	return panel


## Panel padding: GlassPanel's content margins are zero, so one MarginContainer
## carries the inset and the caller gets a VBox for the rows.
func _pad(panel: Control, left: int, top: int, right: int, bottom: int) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", left)
	margin.add_theme_constant_override("margin_right", right)
	margin.add_theme_constant_override("margin_top", top)
	margin.add_theme_constant_override("margin_bottom", bottom)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 3)
	margin.add_child(box)
	return box


func _section(parent: HBoxContainer, caption: String, ratio: float = 1.0) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.name = caption.replace(" ", "")
	section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.size_flags_stretch_ratio = ratio
	section.add_theme_constant_override("separation", 3)
	var title := _label(caption, &"TrackedLabel", Tokens.FS_MICRO)
	# 10 px tracked captions need the darker ink on the pearl fill; TEXT_500 is a
	# hover/secondary tone and fails the small-copy floor in situ.
	title.add_theme_color_override("font_color", Tokens.INK_800)
	section.add_child(title)
	parent.add_child(section)
	return section


func _scroll(content: Control, min_height: float = 80.0) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = min_height
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	return scroll


func _label(text: String, variation: StringName = &"", font_size: int = 0) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if variation != &"":
		label.theme_type_variation = variation
	if font_size > 0:
		label.add_theme_font_size_override("font_size", font_size)
	return label


func _icon_button(icon_name: StringName, tooltip: String) -> IconButton:
	var button := IconButton.new()
	button.setup(icon_name, tooltip, 16.0)
	button.focus_mode = Control.FOCUS_ALL
	button.custom_minimum_size = Vector2(26.0, 26.0)
	return button


func _text_button(text: String, variation: StringName, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	if variation != &"":
		button.theme_type_variation = variation
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.tooltip_text = tooltip
	return button


func _icon_rect(icon_name: StringName, tint: Color, px: float) -> TextureRect:
	var rect := TextureRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.texture = Icons.get_icon(icon_name)
	rect.custom_minimum_size = Vector2(px, px)
	rect.size = Vector2(px, px)
	var material := ShaderMaterial.new()
	material.shader = ICON_TINT
	material.set_shader_parameter("tint", tint)
	rect.material = material
	return rect


# --- snapshot sync ----------------------------------------------------------

func _sync_rail() -> void:
	var steps: Variant = _snapshot.get("steps", [])
	if not steps is Array or (steps as Array).is_empty():
		steps = []
		steps.assign(PlannerStepRail.DEFAULT_STEPS)
	var signature := ""
	for entry in steps:
		if entry is Dictionary:
			signature += "%s|%s|%s|%s;" % [
				str(entry.get("id", "")),
				str(entry.get("label", "")),
				str(entry.get("enabled", true)),
				str(entry.get("done", false)),
			]
		else:
			signature += "%s;" % str(entry)
	if signature != _step_signature:
		_step_signature = signature
		_rail.setup(steps, _active_step)
	else:
		_rail.set_states(steps, _active_step)
	var known := _rail.get_step_ids()
	# Review is the commit surface: a valid step the rail does not render (CP2.1).
	if not known.is_empty() and not known.has(_active_step) and _active_step != &"review":
		_active_step = known[0]
		_rail.set_states(steps, _active_step)


func _sync_quote() -> void:
	var quote: Variant = _snapshot.get("quote", {})
	if not quote is Dictionary:
		quote = {}
	var total := int(quote.get("total_cents", 0))
	var items: Variant = quote.get("items", [])
	if not items is Array:
		items = []
	var balance: Variant = quote.get("balance_after_cents", null)
	if balance == null:
		var confirm: Dictionary = _snapshot.get("commit_confirm", {})
		balance = confirm.get("balance_after_cents", null)
	_quote_total.text = HudFormat.format_money(total)
	if balance != null:
		_quote_balance.text = "Balance after %s" % HudFormat.format_money(int(balance))
	else:
		_quote_balance.text = "Nothing is charged until Commit"
	_quote_expand.disabled = items.is_empty()
	var signature := "%d|%s" % [total, str(balance)]
	for entry in items:
		if entry is Dictionary:
			signature += "|%s:%d" % [str(entry.get("label", "")), int(entry.get("cents", 0))]
	if signature != _quote_signature:
		_quote_signature = signature
		_rebuild_quote_items(items)
	if total != _last_quote_total:
		_last_quote_total = total
		quote_changed.emit(total)


func _rebuild_quote_items(items: Array) -> void:
	for child in _quote_items.get_children():
		_quote_items.remove_child(child)
		child.free()
	if items.is_empty():
		var hint := _label("No quote lines yet", &"NumericLabel", Tokens.FS_MICRO)
		hint.add_theme_color_override("font_color", TEXT_MUTED)
		_quote_items.add_child(hint)
		return
	for entry in items:
		if not entry is Dictionary:
			continue
		var row: Dictionary = entry
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name := _label(str(row.get("label", "Item")), &"NumericLabel", Tokens.FS_MICRO)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		var cents := _label(HudFormat.format_money(int(row.get("cents", 0))), &"NumericLabel", Tokens.FS_MICRO)
		line.add_child(cents)
		_quote_items.add_child(line)


func _sync_counts() -> void:
	var counts: Variant = _snapshot.get("counts", {})
	if not counts is Dictionary:
		counts = {}
	var parts: Array[String] = []
	_append_count(parts, counts, &"lots", "lots")
	_append_count(parts, counts, &"homes", "homes")
	_append_count(parts, counts, &"gaps", "gaps")
	_append_metres(parts, counts, &"street_m", "street")
	_append_metres(parts, counts, &"alley_m", "alley")
	_append_metres(parts, counts, &"path_m", "path")
	if counts.has("area_m2"):
		parts.append("%s m²" % HudFormat.format_grouped(int(roundf(float(counts.get("area_m2", 0.0))))))
	_counts_label.text = "   ·   ".join(parts) if not parts.is_empty() else "No counts yet"


func _append_count(parts: Array[String], counts: Dictionary, key: StringName, label: String) -> void:
	if not counts.has(key):
		return
	parts.append("%s %s" % [HudFormat.format_grouped(int(counts.get(key, 0))), label])


func _append_metres(parts: Array[String], counts: Dictionary, key: StringName, label: String) -> void:
	if not counts.has(key):
		return
	parts.append("%s m %s" % [HudFormat.format_grouped(int(roundf(float(counts.get(key, 0.0))))), label])


func _sync_header() -> void:
	var label := _step_label(_active_step)
	_step_title.text = label
	var seed_value := int(_snapshot.get("seed", 0))
	_seed_label.text = "seed %d" % seed_value if _snapshot.has("seed") else ""
	var dirty := bool(_snapshot.get("dirty", false))
	var revision := bool(_snapshot.get("is_revision", false))
	var notes: Array[String] = []
	if dirty:
		notes.append("unsaved changes")
	if revision:
		notes.append("revision")
	if _snapshot.has("name"):
		notes.append(str(_snapshot.get("name")))
	_step_note.text = " · ".join(notes)


func _step_label(step: StringName) -> String:
	var steps: Array = _snapshot.get("steps", [])
	if steps.is_empty():
		steps.assign(PlannerStepRail.DEFAULT_STEPS)
	for entry in steps:
		if entry is Dictionary and StringName(str(entry.get("id", &""))) == step:
			return str(entry.get("label", step))
	return String(step).replace("_", " ").capitalize()


## The active step's rows are visible; a spec another step owns stays built (so the
## CP1.5 accessors keep working and a spec change never re-creates a row mid-drag) but
## is hidden. A spec no step names is shown everywhere: DESIGN §11 is additive.
func _sync_params() -> void:
	var specs: Variant = _snapshot.get("param_specs", [])
	if not specs is Array:
		specs = []
	var signature := "%s|" % String(_active_step)
	for spec in specs:
		if spec is Dictionary:
			signature += "%s:%s;" % [str(spec.get("id", "")), str(spec.get("kind", ""))]
	if signature != _param_signature:
		_param_signature = signature
		_param_builds += 1
		_clear_param_rows()
		for spec in specs:
			if not spec is Dictionary:
				continue
			var row_spec := _row_spec(spec)
			var id := StringName(str(row_spec.get("id", &"")))
			# Pattern and seed are presented by the cards and the header seed readout.
			if id == &"pattern" or id == &"seed":
				continue
			var row := PlannerParamRow.new()
			row.name = "Param_%s" % String(id)
			row.setup(row_spec)
			row.changed.connect(_on_param_changed)
			if _is_advanced_id(id):
				_advanced_box.add_child(row)
			else:
				_params_box.add_child(row)
				row.visible = _row_on_step(id)
			_param_rows[id] = row
	else:
		var params: Dictionary = _snapshot.get("params", {})
		for spec in specs:
			if not spec is Dictionary:
				continue
			var id := StringName(str(spec.get("id", &"")))
			var row := _param_rows.get(id) as PlannerParamRow
			if row == null:
				continue
			row.set_value(params.get(id, params.get(String(id), spec.get("value"))))
	_sync_advanced()


func _clear_param_rows() -> void:
	for box in [_params_box, _advanced_box]:
		if box == null:
			continue
		for child in box.get_children():
			box.remove_child(child)
			child.free()
	_param_rows.clear()


## A copy of the session's spec with the HUD's label and imperial suffix applied; the
## session's spec is never mutated.
func _row_spec(spec: Dictionary) -> Dictionary:
	var out: Dictionary = spec.duplicate(true)
	var id := StringName(str(out.get("id", &"")))
	if PARAM_LABEL_OVERRIDES.has(id):
		out["label"] = str(PARAM_LABEL_OVERRIDES[id])
	if FEET_IDS.has(id):
		out["show_feet"] = true
	return out


func _step_ids(step: StringName, table: Dictionary) -> Array:
	var rows: Variant = table.get(step, [])
	return rows if rows is Array else []


func _is_advanced_id(id: StringName) -> bool:
	return _step_ids(_active_step, STEP_ADVANCED_IDS).has(id)


## True for any id a step claims, so an unclaimed (newer) spec can show everywhere.
func _known_step_id(id: StringName) -> bool:
	for step in STEP_PRIMARY_IDS.keys():
		if _step_ids(StringName(str(step)), STEP_PRIMARY_IDS).has(id):
			return true
	for step in STEP_ADVANCED_IDS.keys():
		if _step_ids(StringName(str(step)), STEP_ADVANCED_IDS).has(id):
			return true
	return false


func _row_on_step(id: StringName) -> bool:
	if _step_ids(_active_step, STEP_PRIMARY_IDS).has(id):
		return true
	if _step_ids(_active_step, STEP_ADVANCED_IDS).has(id):
		return true
	return not _known_step_id(id)


func _has_advanced() -> bool:
	return not _step_ids(_active_step, STEP_ADVANCED_IDS).is_empty()


func _sync_advanced() -> void:
	if _advanced_button == null:
		return
	_advanced_button.visible = _has_advanced()
	_advanced_button.text = "Hide advanced" if _advanced_open else "Advanced"
	var shown := _advanced_open and _has_advanced()
	_advanced_box.visible = shown
	if _advanced_scroll != null:
		_advanced_scroll.visible = shown
	for child in _advanced_box.get_children():
		var row := child as PlannerParamRow
		if row != null:
			row.visible = _row_on_step(row.id)


func _toggle_advanced() -> void:
	_advanced_open = not _advanced_open
	_sync_advanced()
	if _last_viewport.x > 0.0:
		layout_for_size(_last_viewport)
	_sync_focus_order()


func _sync_step_panel() -> void:
	if _step_panel == null:
		return
	_step_panel.setup(_active_step, _snapshot)
	_queue_dock()


## CP4.4: the Street step's preset row. Nothing renders while `presets` is empty, so a
## session that has not loaded a library yet shows exactly the panel it showed before.
func _sync_presets() -> void:
	if _presets_section == null:
		return
	var raw: Variant = _snapshot.get("presets", [])
	var presets: Array = raw if raw is Array else []
	var signature := ""
	for entry in presets:
		if entry is Dictionary:
			signature += "%s|%s;" % [str(entry.get("id", "")), str(entry.get("label", ""))]
	if signature != _preset_signature:
		_preset_signature = signature
		for child in _presets_flow.get_children():
			_presets_flow.remove_child(child)
			child.free()
		_preset_buttons.clear()
		for entry in presets:
			if not entry is Dictionary:
				continue
			var row: Dictionary = entry
			var id := StringName(str(row.get("id", &"")))
			if id == &"":
				continue
					# A preset carries thumbnail polylines (DESIGN §11), so it renders as the same
			# card the pattern row uses rather than a bare text button.
			var card := PlannerPatternCard.new()
			card.name = "Preset_%s" % String(id)
			card.setup(id, str(row.get("label", id)), row.get("thumbnail", row.get("preview", [])))
			card.tooltip_text = str(row.get("description", "Apply this preset"))
			card.pattern_selected.connect(_on_preset_pressed)
			_presets_flow.add_child(card)
			# A preset without thumbnail polylines draws one label line: an 84 px card
			# for a word pushed the bottom panel past 720p (CP5.4 probe).
			var preview: Variant = row.get("thumbnail", row.get("preview", []))
			var has_preview: bool = (preview is Array and not (preview as Array).is_empty()) \
				or preview is PackedVector2Array and not (preview as PackedVector2Array).is_empty()
			card.set_compact(not has_preview)
			_preset_buttons[id] = card
	_update_presets_visible()
	_queue_dock()


func _update_presets_visible() -> void:
	if _presets_section != null:
		_presets_section.visible = _active_step == &"streets" and not _preset_buttons.is_empty()


## CP4.4: the Review step's name field. A plan without a name starts at
## CommunityOverview.next_name() ("Community 3" with two committed communities), and
## the field is never re-filled while the player is typing in it.
func _sync_name() -> void:
	if _name_section == null or _name_edit == null:
		return
	var on_review := _active_step == &"review"
	_name_section.visible = on_review
	if not on_review:
		return
	if _name_edit.has_focus():
		return
	var current := str(_snapshot.get("name", "")).strip_edges()
	if current.is_empty():
		current = CommunityOverview.next_name()
	_name_baseline = current
	if _name_edit.text != current:
		_name_edit.text = current
	_queue_dock()


func _commit_name(text: String) -> void:
	var cleaned := text.strip_edges()
	if cleaned.is_empty() or cleaned == _name_baseline:
		return
	_name_baseline = cleaned
	intent.emit(&"set_name", {"name": cleaned})


## Re-run the layout on the next idle frame. The bottom panel's height comes from its
## children's minimum size; measuring it before they sort made the dock hang past the
## screen edge and over the district bar (CP3.5 windowed probe).
func _queue_dock() -> void:
	if _dock_queued or not is_inside_tree():
		return
	_dock_queued = true
	_deferred_dock.call_deferred()


func _deferred_dock() -> void:
	_dock_queued = false
	if not is_inside_tree():
		return
	layout_for_size(_last_viewport if _last_viewport.x > 0.0 else _logical_viewport())


func _sync_patterns() -> void:
	var patterns: Variant = _snapshot.get("patterns", [])
	if not patterns is Array:
		patterns = []
	var signature := ""
	for entry in patterns:
		if entry is Dictionary:
			signature += "%s;" % str(entry.get("id", ""))
	if signature != _pattern_signature:
		_pattern_signature = signature
		for child in _patterns_flow.get_children():
			_patterns_flow.remove_child(child)
			child.free()
		_pattern_cards.clear()
		for entry in patterns:
			if not entry is Dictionary:
				continue
			var row: Dictionary = entry
			var card := PlannerPatternCard.new()
			card.name = "Pattern_%s" % str(row.get("id", ""))
			card.setup(
				StringName(str(row.get("id", &""))),
				str(row.get("label", row.get("id", ""))),
				row.get("preview", row.get("polylines", PackedVector2Array()))
			)
			card.pattern_selected.connect(_on_pattern_selected)
			_patterns_flow.add_child(card)
			_pattern_cards[StringName(str(row.get("id", &"")))] = card
	var params: Dictionary = _snapshot.get("params", {})
	var active := StringName(str(_snapshot.get("pattern", params.get("pattern", &""))))
	for id in _pattern_cards:
		var card := _pattern_cards[id] as PlannerPatternCard
		if card != null:
			card.set_pattern_active(id == active)
	# Patterns are the Streets step's own panel, not a permanent column.
	_patterns_section.visible = not _pattern_cards.is_empty() and _active_step == &"streets"


func _sync_issues() -> void:
	var issues: Variant = _snapshot.get("issues", [])
	if not issues is Array:
		issues = []
	var signature := str(issues.size())
	for entry in issues:
		if entry is Dictionary:
			signature += "|%s:%s" % [str(entry.get("code", "")), str(entry.get("reason", ""))]
	if signature == _issue_signature:
		return
	_issue_signature = signature
	for child in _issues_box.get_children():
		_issues_box.remove_child(child)
		child.free()
	_issue_count = 0
	if issues.is_empty():
		var clear := _label("No issues", &"NumericLabel", Tokens.FS_CAPTION)
		clear.add_theme_color_override("font_color", TEXT_MUTED)
		_issues_box.add_child(clear)
		return
	# CP3.5: blocking first, then advisory, each under a heading. The heading is a
	# label, never an issue row, so the row count stays the number of issues.
	var blocking: Array = []
	var advisory: Array = []
	for entry in issues:
		if not entry is Dictionary:
			continue
		if String(str((entry as Dictionary).get("severity", "advisory"))) == "blocking":
			blocking.append(entry)
		else:
			advisory.append(entry)
	if not blocking.is_empty():
		_issues_box.add_child(_issue_group_heading("Blocking", &"IssuesBlocking", Tokens.RED_500))
		for entry in blocking:
			_add_issue_row(entry)
			_issue_count += 1
	if not advisory.is_empty():
		_issues_box.add_child(_issue_group_heading("Advisory", &"IssuesAdvisory", Tokens.GOLD_500))
		for entry in advisory:
			_add_issue_row(entry)
			_issue_count += 1


func _issue_group_heading(text: String, node_name: StringName, tint: Color) -> Label:
	var label := _label(text, &"TrackedLabel", Tokens.FS_MICRO)
	label.name = String(node_name)
	label.add_theme_color_override("font_color", tint)
	return label


func _add_issue_row(issue: Dictionary) -> void:
	var blocking := String(str(issue.get("severity", &"advisory"))) == "blocking"
	var severity_icon: StringName = &"ti-x" if blocking else &"ti-info-circle"
	var severity_tint := Tokens.RED_500 if blocking else Tokens.GOLD_500
	var row := HBoxContainer.new()
	row.name = "Issue_%s" % str(issue.get("code", "issue"))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	row.add_child(_icon_rect(severity_icon, severity_tint, 14.0))
	# CP5.4: the chip is a sentence; the severity lives in the icon and the group
	# heading, so it is not repeated as a prefix on every row.
	var text := _label(
		issue_sentence(issue),
		&"NumericLabel",
		Tokens.FS_CAPTION
	)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.custom_minimum_size.x = 180.0
	text.add_theme_color_override("font_color", Tokens.TEXT_900)
	row.add_child(text)
	if issue.has("fix") and not _is_falsey(issue.get("fix")):
		var key := _issue_target(issue)
		var verb := issue_fix_label(issue)
		var fix := _text_button(verb, &"PillButton", "%s — fixes this issue only" % verb)
		fix.name = "Fix"
		fix.set_meta("code", StringName(str(issue.get("code", &""))))
		fix.pressed.connect(_on_fix_pressed.bind(StringName(str(issue.get("code", &""))), key))
		row.add_child(fix)
	_issues_box.add_child(row)


func _issue_target(issue: Dictionary) -> StringName:
	for key in TARGET_KEYS:
		if issue.has(key):
			var value := StringName(str(issue.get(key)))
			if value != &"":
				return value
	return &""


func _sync_footer() -> void:
	_undo_button.disabled = not _can_undo()
	_redo_button.disabled = not _can_redo()
	_commit_button.disabled = not bool(_snapshot.get("can_commit", false))
	_discard_button.disabled = not bool(_snapshot.get("dirty", false))


func _sync_hint() -> void:
	if not _status_text.is_empty():
		_hint_label.text = _status_text
		_hint_label.add_theme_color_override("font_color", Tokens.TEXT_900)
		var tint := Tokens.RED_500 if _status_tone >= 2 else Tokens.GOLD_500
		_set_icon_tint(_hint_icon, tint)
		return
	var hint := str(_snapshot.get("hint", ""))
	if hint.is_empty():
		hint = "Enter opens Review · Esc cancels the gesture · Ctrl+Z undo · Ctrl+Shift+Z redo"
	_hint_label.text = hint
	_hint_label.add_theme_color_override("font_color", Tokens.TEXT_900)
	_set_icon_tint(_hint_icon, TEXT_MUTED)


func _sync_selection() -> void:
	var selection: Variant = _snapshot.get("selection", {})
	if not selection is Dictionary:
		selection = {}
	var rows: Dictionary = selection
	if _selection_card != null:
		_selection_card.setup(rows)
	var key := StringName(str(rows.get("key", &"")))
	_selection_button.visible = key != &""
	_selection_button.tooltip_text = (
		"Actions for %s" % str(selection.get("label", key)) if key != &"" else "No selection"
	)
	if key == &"":
		close_context_menu()


func _sync_tips() -> void:
	if _tips == null:
		return
	_tips.apply_snapshot(_snapshot)
	if _tips.visible:
		layout_for_size(_last_viewport if _last_viewport.x > 0.0 else _logical_viewport())


func _sync_empty_state() -> void:
	var has_params := _param_rows.size() > 0
	# Pattern cards are the Streets step's own panel, not a permanent column.
	var has_patterns := _pattern_cards.size() > 0 and _active_step == &"streets"
	# A section whose rows all belong to another step is not shown at all, so a
	# Review or Access panel is not left with an empty "Settings" caption.
	var has_visible_rows := false
	for id in _param_rows.keys():
		if _row_on_step(StringName(str(id))) and not _is_advanced_id(StringName(str(id))):
			has_visible_rows = true
			break
	_params_section.visible = has_visible_rows
	_patterns_section.visible = has_patterns
	_empty_state.visible = not has_params and not has_patterns
	if not _empty_state.visible:
		return
	_empty_title.text = str(EMPTY_TITLES.get(_active_step, "Nothing to adjust yet"))
	_empty_body.text = str(EMPTY_BODIES.get(_active_step, "This step has no controls yet."))


# --- layout helpers ---------------------------------------------------------

func _apply_dock_corners() -> void:
	var r := Tokens.DOCK_RADIUS
	_rail_panel.set_corner_radii(0, r, r, 0)
	_quote_panel.set_corner_radius(Tokens.R_MD)
	_counts_panel.set_corner_radius(Tokens.R_MD)
	_hint_panel.set_corner_radii(0, 0, 0, 0)
	_content_panel.set_corner_radii(0, 0, 0, 0)


func _layout_context() -> void:
	if _context_panel == null or not _context_panel.visible:
		return
	var viewport := _last_viewport
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		viewport = _logical_viewport()
	var height := _context_panel.get_combined_minimum_size().y
	var content_top := viewport.y - CONTENT_MAX_HEIGHT - HINT_HEIGHT
	if _mounted:
		content_top = _hint_panel.position.y
	elif _content_panel != null:
		content_top = _content_panel.position.y
	var x := clampf(viewport.x - CONTEXT_WIDTH - 28.0, 0.0, maxf(viewport.x - CONTEXT_WIDTH, 0.0))
	var y := clampf(RAIL_TOP + 36.0, 0.0, maxf(content_top - height - 8.0, 0.0))
	_context_panel.position = Vector2(x, y)
	_context_panel.size = Vector2(CONTEXT_WIDTH, height)


func _layout_modal(viewport: Vector2) -> void:
	if _modal_card == null:
		return
	var card_width := minf(440.0, maxf(viewport.x - 40.0, 200.0))
	var card_height := _modal_card.get_combined_minimum_size().y
	_modal_card.size = Vector2(card_width, card_height)
	_modal_card.position = Vector2(
		roundf((viewport.x - card_width) * 0.5),
		roundf((viewport.y - card_height) * 0.5)
	)


func _logical_viewport() -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return get_viewport_rect().size
	var physical := Vector2(get_window().size) if get_window() != null else get_viewport_rect().size
	return CommunityPlannerHudHost.logical_size(physical, viewport.get_final_transform().get_scale())


func _on_viewport_resized() -> void:
	if is_inside_tree():
		layout_for_size(_logical_viewport())


# --- intents ----------------------------------------------------------------

func _toggle_quote() -> void:
	_quote_expanded = not _quote_expanded
	_quote_items.visible = _quote_expanded
	_quote_expand.tooltip_text = "Hide the quote items" if _quote_expanded else "Show the quote items"
	_quote_expand.set_icon_name(&"ti-arrows-join" if _quote_expanded else &"ti-arrows-split")
	layout_for_size(_last_viewport if _last_viewport.x > 0.0 else _logical_viewport())


func _on_param_changed(id: StringName, value: Variant) -> void:
	# The session reads `key`; `id` stays for the CP1.5 tests and older fakes.
	intent.emit(&"set_param", {"id": id, "key": id, "value": value})


func _on_step_intent(action: StringName, payload: Dictionary) -> void:
	if action == &"set_snap":
		# Grid snap is the district's own setting, not plan state.
		GridManager.set_snap_increment(float(payload.get("value", GridManager.snap_increment)))
		if _step_panel != null:
			_step_panel.setup(_active_step, _snapshot)
		return
	if action == &"set_param":
		var id := StringName(str(payload.get("id", &"")))
		if id == &"":
			return
		intent.emit(&"set_param", {"id": id, "key": id, "value": payload.get("value")})
		return
	if action == &"context_action":
		intent.emit(&"context_action", payload.duplicate(true))


func _on_context_action_intent(action: StringName, payload: Dictionary) -> void:
	if action == &"context_action":
		intent.emit(&"context_action", payload.duplicate(true))


func _text_field_has_focus() -> bool:
	if not is_inside_tree():
		return false
	var viewport := get_viewport()
	if viewport == null:
		return false
	var focus := viewport.gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


func _on_pattern_selected(id: StringName) -> void:
	if id == &"":
		return
	intent.emit(&"select_pattern", {"pattern": id})


func _on_preset_pressed(id: StringName) -> void:
	if id == &"":
		return
	# `id` is the CP1.5 spelling; `preset` is the DESIGN §11 name, sent alongside it so
	# the session reads the one it was written against.
	intent.emit(&"apply_preset", {"preset": id, "id": id})


func _on_name_submitted(text: String) -> void:
	_commit_name(text)
	_name_edit.release_focus()


func _on_name_focus_exited() -> void:
	_commit_name(_name_edit.text if _name_edit != null else "")


func _on_vary_pressed() -> void:
	intent.emit(&"vary_seed", {})


func _on_undo_pressed() -> void:
	if _can_undo():
		intent.emit(&"undo", {})


func _on_redo_pressed() -> void:
	if _can_redo():
		intent.emit(&"redo", {})


func _on_commit_pressed() -> void:
	_open_commit_flow()


func _open_commit_flow() -> void:
	_commit_changed = false
	intent.emit(&"commit", {})
	if _has_commit_confirm():
		_open_commit_modal()
	else:
		_commit_pending = true


## The session refused `confirm_commit` because the plan was re-prepared and the quote
## moved. The host refreshes first, so this modal reads the current numbers; the old
## revision and the old total are gone and the player confirms the new ones (DESIGN §8).
## Returns true only when the quote revision or the advisory set really moved. A hard
## refusal at the same revision (insufficient funds, a blocking gate) keeps the refusal
## and does not claim the cost changed; the host then states the session's reason.
func show_commit_refused(sent_revision: int = -1, sent_advisories: String = "") -> bool:
	_ensure_built()
	var confirm: Dictionary = {}
	var raw_confirm: Variant = _snapshot.get("commit_confirm", {})
	if raw_confirm is Dictionary:
		confirm = raw_confirm
	var quote: Dictionary = {}
	var raw_quote: Variant = _snapshot.get("quote", {})
	if raw_quote is Dictionary:
		quote = raw_quote
	var revision := int(confirm.get("quote_revision", quote.get("revision", 0)))
	var signature := _advisory_signature_of(confirm.get("advisories", []))
	if sent_revision >= 0 and revision == sent_revision and signature == sent_advisories:
		set_status("Commit was refused. Nothing has changed.", 2)
		return false
	_commit_changed = true
	set_status("The plan's cost changed.", 2)
	# New numbers need a fresh acknowledgement: the card's ticks do not carry over.
	if _review_card != null:
		_review_card.clear_acknowledgements()
	_open_commit_modal()
	return true


func _on_discard_pressed() -> void:
	open_close_modal()


## CP4.4: closing with unsaved work offers Keep draft / Discard / Cancel. Existing
## CP1.5 behaviour is kept: the primary button is Discard (the old confirm), and the
## new third button is the one that keeps the plan.
func open_close_modal() -> void:
	_ensure_built()
	_open_modal(
		&"close",
		"Discard this plan?",
		[
			"Keep draft saves the uncommitted plan; Resume in Community > Communities opens it again.",
			"Discard drops the uncommitted work. Nothing has been charged.",
			"Cancel stays in the planner.",
		]
	)
	_modal_confirm.text = "Discard"
	_modal_confirm.theme_type_variation = &"PillButton"
	# This modal's primary is a pearl pill too, so its focused label needs the ink colour.
	_modal_confirm.add_theme_color_override("font_focus_color", Tokens.TEXT_900)
	_modal_cancel.text = "Cancel"
	_modal_extra.text = "Keep draft"
	_modal_extra.tooltip_text = "Keep this plan as a draft and close the planner"
	_modal_extra.visible = true
	_sync_focus_order()
	_modal_extra.grab_focus()


func _on_selection_pressed() -> void:
	if not open_context_menu():
		set_status("Select something in the world first.", 1)


func _on_context_action(action: StringName) -> void:
	var key := _context_key
	close_context_menu()
	if key == &"":
		return
	intent.emit(&"context_action", {"action": action, "key": key})


func _on_fix_pressed(code: StringName, key: StringName) -> void:
	intent.emit(&"fix_issue", {"code": code, "target_key": key})


func _on_modal_confirm() -> void:
	var kind := _modal_kind
	# The gate is the button's `disabled` state (`_sync_confirm_gate()`); a real click
	# cannot reach here unacknowledged, and a programmatic emit keeps its old meaning.
	_close_modal()
	if kind == &"commit":
		intent.emit(&"confirm_commit", {"quote_revision": _pending_quote_revision})
	elif kind == &"close":
		intent.emit(&"discard", {})


## CP4.4: the close flow's middle button. It sends the one intent and lets the session
## keep the plan; the HUD does not write to the registry itself.
func _on_modal_extra() -> void:
	var kind := _modal_kind
	_close_modal()
	if kind == &"close":
		intent.emit(&"keep_draft", {})


func _open_commit_modal() -> void:
	var confirm: Dictionary = {}
	var raw_confirm: Variant = _snapshot.get("commit_confirm", {})
	if raw_confirm is Dictionary:
		confirm = raw_confirm
	var quote: Dictionary = {}
	var raw_quote: Variant = _snapshot.get("quote", {})
	if raw_quote is Dictionary:
		quote = raw_quote
	var revision := int(confirm.get("quote_revision", quote.get("revision", 0)))
	_pending_quote_revision = revision
	var lines: Array[String] = []
	var items: Variant = confirm.get("items", null)
	if not (items is Array):
		items = quote.get("items", [])
	var rows: Array = items as Array
	var total := 0
	for entry in rows:
		if not entry is Dictionary:
			continue
		var row: Dictionary = entry
		var cents := int(row.get("cents", 0))
		total += cents
		lines.append("%s   %s" % [str(row.get("label", "Item")), HudFormat.format_money(cents)])
	if rows.is_empty():
		total = int(quote.get("total_cents", 0))
	lines.append("Total   %s" % HudFormat.format_money(total))
	var balance: Variant = confirm.get("balance_after_cents", quote.get("balance_after_cents", null))
	if balance != null:
		lines.append("Balance after   %s" % HudFormat.format_money(int(balance)))
	_open_modal(&"commit", "Commit this community?", lines)
	_modal_confirm.text = "Commit"
	_modal_confirm.theme_type_variation = &"PrimaryButton"
	# A filled primary keeps the pearl label the theme gives it.
	_modal_confirm.remove_theme_color_override("font_focus_color")
	_modal_cancel.text = "Back"
	_modal_cancel.tooltip_text = "Back to the plan (Esc)"
	_build_advisory_groups(confirm)
	_build_acknowledge_all()
	if _commit_changed:
		_modal_notice.text = "The plan's cost changed"
		_modal_notice.visible = true
	_sync_confirm_gate()
	# The advisory checkboxes were added after the dialog opened, so the chain is
	# rebuilt once the whole body exists.
	_sync_focus_order()


func _build_advisories(source: Variant) -> void:
	if not (source is Array):
		return
	for entry in source as Array:
		var text := ""
		if entry is Dictionary:
			text = str((entry as Dictionary).get("reason", (entry as Dictionary).get("code", "Advisory")))
		else:
			text = str(entry)
		text = text.strip_edges()
		if text.is_empty():
			continue
		var check := CheckBox.new()
		check.name = "Acknowledge_%d" % _advisory_checks.size()
		check.text = "Acknowledge: %s" % text
		check.tooltip_text = text
		check.focus_mode = Control.FOCUS_ALL
		check.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		check.toggled.connect(_on_advisory_toggled)
		_modal_advisory_list.add_child(check)
		_advisory_checks.append(check)
	_advisory_signature = _advisory_signature_of(source)
	var rows := _advisory_checks.size()
	_modal_advisory_scroll.visible = rows > 0
	_modal_advisory_scroll.custom_minimum_size.y = minf(
		float(rows) * ADVISORY_ROW_HEIGHT,
		MAX_ADVISORY_HEIGHT
	)


func _on_advisory_toggled(_pressed: bool) -> void:
	_sync_acknowledge_all()
	_sync_confirm_gate()


## One tick for the whole list. The individual boxes keep their own state, so a player
## can untick one afterwards and the Confirm gate closes again.
func _build_acknowledge_all() -> void:
	if _advisory_checks.size() <= 1:
		return
	_modal_all_check = CheckBox.new()
	_modal_all_check.name = "AcknowledgeAll"
	_modal_all_check.text = "Acknowledge all %d groups" % _advisory_checks.size()
	_modal_all_check.tooltip_text = "Ticking this acknowledges every group below"
	_modal_all_check.focus_mode = Control.FOCUS_ALL
	_modal_all_check.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_modal_all_check.toggled.connect(_on_acknowledge_all_toggled)
	_modal_advisories.add_child(_modal_all_check)
	_modal_advisories.move_child(_modal_all_check, 0)


func _on_acknowledge_all_toggled(pressed: bool) -> void:
	for index in _advisory_checks.size():
		var check := _advisory_checks[index]
		if check != null:
			check.set_pressed_no_signal(pressed)
			_mirror_group_tick(index, pressed)
	_sync_confirm_gate()


## The single control mirrors the list: it reads as ticked only while every advisory is.
func _sync_acknowledge_all() -> void:
	if _modal_all_check == null:
		return
	_modal_all_check.set_pressed_no_signal(_all_advisories_acknowledged())


## Only the commit modal gates its Confirm on the acknowledgements; every other modal
## keeps its primary live.
func _sync_confirm_gate() -> void:
	if _modal_confirm == null:
		return
	_modal_confirm.disabled = _modal_kind == &"commit" and not _all_advisories_acknowledged()


func _all_advisories_acknowledged() -> bool:
	for check in _advisory_checks:
		if check != null and not check.button_pressed:
			return false
	return true


func _open_modal(kind: StringName, title: String, lines: Array[String]) -> void:
	_modal_kind = kind
	_modal_title.text = title
	_modal_notice.text = ""
	_modal_notice.visible = false
	_clear_advisories()
	_modal_extra.visible = false
	_modal_cancel.text = "Keep editing"
	_modal_cancel.tooltip_text = "Close this dialog (Esc)"
	_modal_confirm.disabled = false
	for child in _modal_lines.get_children():
		_modal_lines.remove_child(child)
		child.free()
	for line in lines:
		var label := _label(line, &"NumericLabel", Tokens.FS_CAPTION)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 360.0
		label.add_theme_color_override("font_color", Tokens.TEXT_900)
		_modal_lines.add_child(label)
	_modal.visible = true
	_layout_modal(_last_viewport if _last_viewport.x > 0.0 else _logical_viewport())
	# The dialog's own controls join the chain while it is open, so Tab stays inside.
	_sync_focus_order()
	_modal_confirm.grab_focus()


func _clear_advisories() -> void:
	_advisory_checks.clear()
	_advisory_group_ids.clear()
	_modal_all_check = null
	_advisory_signature = ""
	for box in [_modal_advisories, _modal_advisory_list]:
		if box == null:
			continue
		for child in box.get_children():
			box.remove_child(child)
			child.free()
	if _modal_advisory_scroll != null:
		_modal_advisory_scroll.visible = false
		_modal_advisory_scroll.custom_minimum_size.y = 0.0


## Stable text for an advisory set: code plus reason, in order. Two quotes with the same
## advisories produce the same signature, so a hard refusal is distinguishable.
func _advisory_signature_of(source: Variant) -> String:
	if not (source is Array):
		return ""
	var parts: Array[String] = []
	for entry in source as Array:
		if entry is Dictionary:
			parts.append("%s|%s" % [
				str((entry as Dictionary).get("code", "")),
				str((entry as Dictionary).get("reason", "")),
			])
		else:
			parts.append(str(entry))
	return ";".join(parts)


func _close_modal() -> void:
	_modal_kind = &""
	_commit_pending = false
	if _modal != null:
		_modal.visible = false
	_sync_focus_order()


func _has_commit_confirm() -> bool:
	var confirm: Variant = _snapshot.get("commit_confirm", null)
	return confirm is Dictionary and not (confirm as Dictionary).is_empty()


func _can_undo() -> bool:
	return bool(_snapshot.get("can_undo", false))


func _can_redo() -> bool:
	return bool(_snapshot.get("can_redo", false))


## Typed guards only: `value == false` on a Dictionary or Array raises an operator error at
## runtime, and `fix` is a descriptor Dictionary for the auto-fix issues (CP4.1 probe).
func _is_falsey(value: Variant) -> bool:
	if value == null:
		return true
	if value is bool:
		return not (value as bool)
	if value is String:
		return (value as String).is_empty()
	if value is StringName:
		return String(value).is_empty()
	if value is Array:
		return (value as Array).is_empty()
	if value is Dictionary:
		return (value as Dictionary).is_empty()
	return false


func _set_icon_tint(rect: TextureRect, tint: Color) -> void:
	if rect == null:
		return
	var material := rect.material as ShaderMaterial
	if material != null:
		material.set_shader_parameter("tint", tint)
