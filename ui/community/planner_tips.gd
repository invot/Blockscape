class_name PlannerTips
extends GlassPanel
## The planner's first-run guidance (CP5.4, UX2.3 F6): a dismissible three-tip
## sequence driven entirely by the session snapshot — draw an area, accept an entry,
## pick a pattern.
##
## The first tip follows the outline tool the session snapshot publishes (polygon,
## rectangle, circle, or a preset opened from the catalog). Completion and dismissal
## persist in GameSettings `game/tips_seen` (`planner:<tip_id>`) and `game/show_tips`
## is respected, so Skip survives a restart and Settings > Accessibility > Show tips
## again brings the sequence back. With no live GameSettings (bare unit tests) the
## same state lives in a static fallback that `reset_session_memory()` clears.
##
## It is a presentation-only panel: it emits `dismissed` and nothing else, never
## captures input beyond its buttons, and never blocks the world. The whole panel
## is MOUSE_FILTER_IGNORE; only real buttons stop a click.
##
## Skip asks before hiding every tip: "Hide all tips? You can turn them back on in
## Settings > Accessibility." with Hide and Keep.

signal dismissed()
## The Hide/Keep question opened, closed, or was answered (the HUD re-syncs focus).
signal skip_confirm_changed()

const MAX_WIDTH := 320.0
const FADE_SECONDS := 0.18
const SESSION_KEY := "community_planner"
const TIP_ID_PREFIX := "planner:"
const SKIP_QUESTION := "Hide all tips? You can turn them back on in Settings > Accessibility."

const BODY_POLYGON := "Click three or more corners on the map, then click the first one to finish."
const BODY_RECTANGLE := "Drag from corner to corner. Hold Ctrl for a square."
const BODY_CIRCLE := "Drag from the centre out."
const BODY_PRESET := "Drag the preset into place, then adjust its edges."

## Outline tool id -> tip text. The ids are the values `AreaEditModule`'s `area_shape`
## option publishes in `step_options`/`params`; `preset` is the catalog's preset entry.
const OUTLINE_TEXT := {
	&"polygon": BODY_POLYGON,
	&"rectangle": BODY_RECTANGLE,
	&"circle": BODY_CIRCLE,
	&"preset": BODY_PRESET,
}

## The three onboarding beats, in play order (DESIGN.md §3: Area, Access, Streets).
const TIPS: Array[Dictionary] = [
	{
		"id": &"draw_area",
		"title": "Draw an area",
		"body": BODY_POLYGON,
		"step": &"area",
	},
	{
		"id": &"accept_entry",
		"title": "Accept an entry",
		"body": "The planner suggests a road entry. Accept it, or click the perimeter to add one.",
		"step": &"access",
	},
	{
		"id": &"pick_pattern",
		"title": "Pick a pattern",
		"body": "Grid, Curving, Courts or Mixed. Vary reseeds a curving layout and the seed stays visible.",
		"step": &"streets",
	},
]

const STEP_ORDER: Array[StringName] = [
	&"area", &"access", &"streets", &"lots", &"gaps_alleys", &"zones", &"review",
]

## Session-level fallback memory for a panel with no GameSettings (bare tests).
static var _session_dismissed: Dictionary = {}
static var _fallback_seen: PackedStringArray = PackedStringArray()
static var _fallback_show_tips := true

var _snapshot: Dictionary = {}
var _index := 0
var _dismissed := false
var _session_key := SESSION_KEY
var _reduced_motion := false
var _built := false
var _fade: Tween = null
var _rendered_index := -1
var _tool_hint: StringName = &""
var _confirm_hide := false
var _last_viewport := Vector2.ZERO
var _last_at := Vector2.ZERO

var _title: Label = null
var _counter: Label = null
var _body: Label = null
var _skip: Button = null
var _confirm_box: VBoxContainer = null
var _confirm_label: Label = null
var _hide_button: Button = null
var _keep_button: Button = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_corner_radius(Tokens.R_MD)
	_reduced_motion = _prefers_reduced_motion()
	_ensure_built()
	# The Reduce motion switch in Settings, which can change while a tip is up.
	var environment := BuilderNatureSettings.service()
	if environment != null and not environment.settings_changed.is_connected(_follow_motion_switch):
		environment.settings_changed.connect(_follow_motion_switch)
	if not EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.connect(_on_setting_changed)


func _exit_tree() -> void:
	shutdown()


## Stop listening to settings now, without waiting for the node to be deleted. A host
## that is torn down while its parent is busy lives on until idle; this detaches the
## panel from EventBus at once so it can never react to a later settings load.
func shutdown() -> void:
	var environment := BuilderNatureSettings.service()
	if environment != null and environment.settings_changed.is_connected(_follow_motion_switch):
		environment.settings_changed.disconnect(_follow_motion_switch)
	if EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.disconnect(_on_setting_changed)
	visible = false


## Settings > Accessibility > Show tips again (`GameSettings.reset_tips`) clears the seen
## ids and turns tips back on. A live panel replays from the first tip at once.
func _on_setting_changed(key: StringName, value: Variant) -> void:
	if key == GameSettings.KEY_SHOW_TIPS and bool(value):
		_reset_for_new_tips()
	elif key == GameSettings.KEY_TIPS_SEEN and value is PackedStringArray and (value as PackedStringArray).is_empty():
		_reset_for_new_tips()


func _reset_for_new_tips() -> void:
	_session_dismissed.clear()
	_dismissed = false
	_index = 0
	_rendered_index = -1
	_confirm_hide = false
	_sync_confirm_ui()
	# A settings load or reset must never mark tips seen from an old snapshot: only a
	# fresh `apply_snapshot()` writes `planner:<tip_id>` into the current settings.
	if not _snapshot.is_empty():
		_apply_snapshot(_snapshot, false)


# --- game settings -----------------------------------------------------------

static func _settings() -> GameSettings:
	var current := GameSettings.current
	if current != null and is_instance_valid(current):
		return current
	return null


## `game/show_tips`: true unless the player turned every tip off.
static func show_tips_enabled() -> bool:
	var settings := _settings()
	if settings != null:
		return bool(settings.get_value(GameSettings.KEY_SHOW_TIPS))
	return _fallback_show_tips


## The persisted `planner:<tip_id>` ids.
static func tips_seen() -> PackedStringArray:
	var settings := _settings()
	if settings != null:
		var stored: Variant = settings.get_value(GameSettings.KEY_TIPS_SEEN)
		if stored is PackedStringArray:
			return (stored as PackedStringArray).duplicate()
		return PackedStringArray()
	return _fallback_seen.duplicate()


static func is_tip_seen(tip_id: StringName) -> bool:
	return tips_seen().has(TIP_ID_PREFIX + String(tip_id))


## Record one tip as seen/completed (`planner:<tip_id>`), saving through GameSettings.
static func mark_seen(tip_id: StringName) -> void:
	if tip_id == &"":
		return
	var stored_id := TIP_ID_PREFIX + String(tip_id)
	var seen := tips_seen()
	if seen.has(stored_id):
		return
	seen.append(stored_id)
	var settings := _settings()
	if settings != null:
		settings.set_value(GameSettings.KEY_TIPS_SEEN, seen)
	else:
		_fallback_seen = seen


static func set_show_tips(value: bool) -> void:
	var settings := _settings()
	if settings != null:
		settings.set_value(GameSettings.KEY_SHOW_TIPS, value)
	else:
		_fallback_show_tips = value


# --- outline tool ------------------------------------------------------------

## The outline tool id the session snapshot publishes: `step_options` / `params`
## entry `area_shape` (polygon, rectangle, circle), an explicit tool id key, or a
## preset marker. Defaults to polygon when the snapshot carries none.
static func outline_tool(snapshot: Dictionary) -> StringName:
	for key in ["tool_id", "area_tool", "area_shape", "tool"]:
		var direct := _valid_tool(snapshot.get(key, null))
		if direct != &"":
			return direct
	var options: Variant = snapshot.get("step_options", [])
	if options is Array:
		for raw in options as Array:
			if not (raw is Dictionary):
				continue
			var option: Dictionary = raw
			var id := StringName(str(option.get("id", &"")))
			if id == &"area_shape":
				var found := _valid_tool(option.get("value", null))
				if found != &"":
					return found
	var params: Variant = snapshot.get("params", {})
	if params is Dictionary:
		for key in [&"area_shape", "area_shape"]:
			if (params as Dictionary).has(key):
				var found := _valid_tool((params as Dictionary).get(key))
				if found != &"":
					return found
	for key in ["preset", "preset_id", "selected_preset"]:
		var value: Variant = snapshot.get(key, null)
		if (value is String and not (value as String).strip_edges().is_empty()) \
				or (value is StringName and not String(value).is_empty()):
			return &"preset"
	return &"polygon"


static func _valid_tool(value: Variant) -> StringName:
	if value is StringName or value is String:
		var id := StringName(str(value).to_lower())
		if OUTLINE_TEXT.has(id):
			return id
	return &""


## The first tip's sentence for one outline tool id.
static func first_tip_body(tool: StringName) -> String:
	var id := _valid_tool(tool)
	if id == &"":
		id = &"polygon"
	return str(OUTLINE_TEXT.get(id, BODY_POLYGON))


## The first tip's sentence straight from a snapshot (no preset hint).
static func snapshot_first_tip_body(snapshot: Dictionary) -> String:
	return first_tip_body(outline_tool(snapshot))


# --- state ------------------------------------------------------------------

## Recompute which tip is current from the snapshot, then render it. A tip advances
## in the same call that observes its condition, so the HUD never waits a frame.
func apply_snapshot(snapshot: Dictionary) -> void:
	_apply_snapshot(snapshot, true)


func _apply_snapshot(snapshot: Dictionary, allow_mark_seen: bool) -> void:
	_snapshot = snapshot.duplicate(true)
	_ensure_built()
	if not show_tips_enabled():
		visible = false
		return
	_dismissed = _dismissed or is_dismissed_for_session(_session_key)
	var done := completion(_snapshot)
	if allow_mark_seen:
		for index in TIPS.size():
			if done[index]:
				mark_seen(StringName(str(TIPS[index]["id"])))
	while _index < TIPS.size():
		var tip_id := StringName(str(TIPS[_index]["id"]))
		if done[_index] or is_tip_seen(tip_id):
			_index += 1
		else:
			break
	if _dismissed or not bool(_snapshot.get("active", true)) or _index >= TIPS.size():
		visible = false
		return
	visible = true
	_render()


## The first tip's text for the current snapshot, honouring a preset open hint.
func effective_first_tip_body() -> String:
	var tool := outline_tool(_snapshot)
	if tool == &"polygon" and _tool_hint == &"preset":
		tool = &"preset"
	if _tool_hint != &"" and _tool_hint != &"preset" and _valid_tool(_tool_hint) != &"":
		tool = _tool_hint
	return first_tip_body(tool)


## Remember which outline tool the planner was opened with (the catalog's preset
## entry publishes no snapshot shape until the boundary closes).
func set_tool_hint(tool: StringName) -> void:
	_tool_hint = _valid_tool(tool)
	_rendered_index = -1
	if visible:
		_render()


func clear_tool_hint() -> void:
	_tool_hint = &""
	_rendered_index = -1
	if visible:
		_render()


## True once each tip's work is observable in the snapshot.
##
## Explicit fields win, in this order: the flat flag (`area_closed`, `entry_accepted`,
## `pattern_chosen`), the accepted-entry count/list, then the step row's own `done`.
## Only a snapshot that publishes none of those (a legacy or fake shape) falls back to
## counts or step order. Generated streets with no accepted entry must never claim one,
## and a positive area count must never claim a closed boundary (CP5.4 review-fix).
static func completion(snapshot: Dictionary) -> Array[bool]:
	var counts: Dictionary = {}
	var raw_counts: Variant = snapshot.get("counts", {})
	if raw_counts is Dictionary:
		counts = raw_counts
	var active := _step_index(StringName(str(snapshot.get("step", &"area"))))
	var step_present := snapshot.has("step")

	var area: Variant = _flag(snapshot, "area_closed")
	if area == null:
		area = _step_done_flag(snapshot, &"area")
	if area == null and counts.has("area_m2"):
		area = float(counts.get("area_m2", 0.0)) > 0.0
	if area == null and step_present:
		area = active > _step_index(&"area")

	var entry: Variant = _flag(snapshot, "entry_accepted")
	if entry == null and snapshot.has("entries_accepted"):
		entry = int(snapshot.get("entries_accepted", 0)) > 0
	if entry == null and snapshot.has("entries"):
		entry = _non_empty(snapshot.get("entries"))
	if entry == null:
		entry = _step_done_flag(snapshot, &"access")
	if entry == null and counts.has("street_m"):
		entry = float(counts.get("street_m", 0.0)) > 0.0
	if entry == null and step_present:
		entry = active > _step_index(&"access")

	var pattern: Variant = _flag(snapshot, "pattern_chosen")
	if pattern == null:
		pattern = _step_done_flag(snapshot, &"streets")
	if pattern == null and step_present:
		pattern = active > _step_index(&"streets")

	return [
		bool(area) if area is bool else false,
		bool(entry) if entry is bool else false,
		bool(pattern) if pattern is bool else false,
	]


## A published boolean flag, or null when the snapshot does not carry it.
static func _flag(snapshot: Dictionary, key: String) -> Variant:
	if not snapshot.has(key):
		return null
	var value: Variant = snapshot.get(key)
	return bool(value) if value is bool else null


## The step row's `done` when that row publishes it, else null (not "false").
static func _step_done_flag(snapshot: Dictionary, id: StringName) -> Variant:
	var steps: Variant = snapshot.get("steps", [])
	if not steps is Array:
		return null
	for entry in steps as Array:
		if entry is Dictionary and StringName(str((entry as Dictionary).get("id", &""))) == id:
			var row: Dictionary = entry
			return bool(row.get("done", false)) if row.has("done") else null
	return null


static func _non_empty(value: Variant) -> bool:
	if value is Array:
		return not (value as Array).is_empty()
	if value is Dictionary:
		return not (value as Dictionary).is_empty()
	return false


static func _step_index(step: StringName) -> int:
	return STEP_ORDER.find(step)


static func is_dismissed_for_session(key: String = SESSION_KEY) -> bool:
	return bool(_session_dismissed.get(key, false))


## Drop the remembered session state and the static fallback used when no
## GameSettings is live (a new game, or a test).
static func reset_session_memory() -> void:
	_session_dismissed.clear()
	_fallback_seen = PackedStringArray()
	_fallback_show_tips = true


## Remember that the sequence was dismissed for `key` without needing a live panel.
static func remember_dismissed(key: String = SESSION_KEY) -> void:
	_session_dismissed[key] = true


func set_session_key(key: String) -> void:
	if key.is_empty():
		return
	_session_key = key
	_dismissed = is_dismissed_for_session(_session_key)
	_rendered_index = -1
	_render()


## Hide every tip and remember it: `game/show_tips` false, so it survives a restart.
## Settings > Accessibility > Show tips again (`GameSettings.reset_tips`) brings them back.
func dismiss() -> void:
	if _dismissed:
		return
	_dismissed = true
	_confirm_hide = false
	remember_dismissed(_session_key)
	set_show_tips(false)
	visible = false
	dismissed.emit()


func reset() -> void:
	if _settings() == null:
		_fallback_seen = PackedStringArray()
	_dismissed = false
	_confirm_hide = false
	_index = 0
	_rendered_index = -1
	visible = false
	_sync_confirm_ui()


# --- skip confirmation --------------------------------------------------------

## Skip asks first: hide every tip only after the player picks Hide.
func _request_hide() -> void:
	if _confirm_hide:
		return
	_confirm_hide = true
	_rendered_index = -1
	_sync_confirm_ui()
	_show_confirm_text()
	_relayout()
	skip_confirm_changed.emit()


func _confirm_hide_all() -> void:
	_confirm_hide = false
	_sync_confirm_ui()
	skip_confirm_changed.emit()
	dismiss()


## Close the Hide/Keep question without hiding any tip (Esc).
func keep_tips() -> void:
	if not _confirm_hide:
		return
	_confirm_hide = false
	_sync_confirm_ui()
	_render()
	_relayout()
	skip_confirm_changed.emit()


func is_confirm_open() -> bool:
	return _confirm_hide


func get_confirm_text() -> String:
	return _confirm_label.text if _confirm_label != null else SKIP_QUESTION


func get_skip_button() -> Button:
	_ensure_built()
	return _skip


func get_hide_button() -> Button:
	_ensure_built()
	return _hide_button


func get_keep_button() -> Button:
	_ensure_built()
	return _keep_button


func _sync_confirm_ui() -> void:
	if not _built:
		return
	_confirm_box.visible = _confirm_hide
	_skip.visible = not _confirm_hide


func _show_confirm_text() -> void:
	if _confirm_label != null:
		_confirm_label.text = SKIP_QUESTION


# --- reduced motion ---------------------------------------------------------

func _follow_motion_switch() -> void:
	set_reduced_motion(_prefers_reduced_motion())

## Reduced motion suppresses the fade; the tip appears immediately and no tween runs.
func set_reduced_motion(value: bool) -> void:
	_reduced_motion = value
	if _reduced_motion:
		_stop_fade()
		modulate.a = 1.0


func is_reduced_motion() -> bool:
	return _reduced_motion


func is_fade_running() -> bool:
	return _fade != null and _fade.is_valid() and _fade.is_running()


## The player's switch, or the read-only project setting. Neither means "full motion".
static func _prefers_reduced_motion() -> bool:
	return BuilderNatureSettings.reduced_motion() \
		or bool(ProjectSettings.get_setting("blockscape/accessibility/reduced_motion", false))


# --- accessors --------------------------------------------------------------

func get_tip_index() -> int:
	return _index


func get_tip_count() -> int:
	return TIPS.size()


func get_tip_id() -> StringName:
	if _index < 0 or _index >= TIPS.size():
		return &""
	return StringName(str(TIPS[_index]["id"]))


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_body_text() -> String:
	return _body.text if _body != null else ""


func get_progress_text() -> String:
	return _counter.text if _counter != null else ""


func is_dismissed() -> bool:
	return _dismissed


## How many of the three tips are finished, for the report and for a test.
func get_done_count() -> int:
	var done := completion(_snapshot)
	var count := 0
	for entry in done:
		if entry:
			count += 1
	return count


# --- layout -----------------------------------------------------------------

## Top-left anchored under the quote/counts stack, to the right of the step rail.
func layout_for_size(viewport: Vector2, at: Vector2) -> void:
	_ensure_built()
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	_last_viewport = viewport
	_last_at = at
	var width := clampf(viewport.x - at.x - 12.0, 200.0, MAX_WIDTH)
	size = Vector2(width, get_combined_minimum_size().y)
	position = Vector2(roundf(at.x), roundf(at.y))


func _relayout() -> void:
	if _last_viewport.x > 0.0 and _last_viewport.y > 0.0:
		layout_for_size(_last_viewport, _last_at)


# --- build ------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_corner_radius(Tokens.R_MD)
	var margin := MarginContainer.new()
	margin.name = "TipsPad"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)
	var box := VBoxContainer.new()
	box.name = "TipsBox"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 3)
	margin.add_child(box)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 6)
	_title = _label("Draw an area", &"DisplayLabel", Tokens.FS_LABEL)
	_title.name = "TipTitle"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_counter = _label("1 of 3", &"NumericLabel", Tokens.FS_MICRO)
	_counter.name = "TipProgress"
	_counter.add_theme_color_override("font_color", Tokens.INK_800)
	header.add_child(_counter)
	box.add_child(header)

	_body = _label("", &"NumericLabel", Tokens.FS_CAPTION)
	_body.name = "TipBody"
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_theme_color_override("font_color", Tokens.TEXT_900)
	_body.custom_minimum_size.x = 200.0
	box.add_child(_body)

	_confirm_box = VBoxContainer.new()
	_confirm_box.name = "TipsHideConfirm"
	_confirm_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_confirm_box.add_theme_constant_override("separation", 4)
	_confirm_box.visible = false
	box.add_child(_confirm_box)
	_confirm_label = _label(SKIP_QUESTION, &"NumericLabel", Tokens.FS_CAPTION)
	_confirm_label.name = "TipsHideQuestion"
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_label.add_theme_color_override("font_color", Tokens.TEXT_900)
	_confirm_label.custom_minimum_size.x = 200.0
	_confirm_box.add_child(_confirm_label)
	var confirm_row := HBoxContainer.new()
	confirm_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	confirm_row.alignment = BoxContainer.ALIGNMENT_END
	confirm_row.add_theme_constant_override("separation", 6)
	_confirm_box.add_child(confirm_row)
	_hide_button = _small_button("Hide", "Hide every tip. Settings > Accessibility can turn them back on.")
	_hide_button.name = "TipsHide"
	_hide_button.pressed.connect(_confirm_hide_all)
	confirm_row.add_child(_hide_button)
	_keep_button = _small_button("Keep", "Keep showing the planner tips")
	_keep_button.name = "TipsKeep"
	_keep_button.pressed.connect(keep_tips)
	confirm_row.add_child(_keep_button)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(row)
	_skip = _small_button("Skip tips", "Hide all tips (asks first)")
	_skip.name = "TipsSkip"
	_skip.pressed.connect(_request_hide)
	row.add_child(_skip)


func _small_button(text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.tooltip_text = tooltip
	return button


func _label(text: String, variation: StringName, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if variation != &"":
		label.theme_type_variation = variation
	if font_size > 0:
		label.add_theme_font_size_override("font_size", font_size)
	return label


func _render() -> void:
	if _index < 0 or _index >= TIPS.size():
		return
	var tip: Dictionary = TIPS[_index]
	_title.text = str(tip.get("title", ""))
	_body.text = effective_first_tip_body() if _index == 0 else str(tip.get("body", ""))
	_counter.text = "%d of %d" % [_index + 1, TIPS.size()]
	_sync_confirm_ui()
	if _rendered_index == _index:
		return
	_rendered_index = _index
	if _reduced_motion:
		_stop_fade()
		modulate.a = 1.0
		return
	modulate.a = 0.0
	_stop_fade()
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 1.0, FADE_SECONDS)


func _stop_fade() -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = null
