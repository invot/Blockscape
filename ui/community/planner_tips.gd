class_name PlannerTips
extends GlassPanel
## The planner's first-run guidance (CP5.4): a dismissible three-tip sequence driven
## entirely by the session snapshot — draw an area, accept an entry, pick a pattern.
##
## It is a presentation-only panel: it emits `dismissed` and nothing else, never
## captures input beyond its one button, and never blocks the world. The whole panel
## is MOUSE_FILTER_IGNORE, so a drag over it still reaches the map; only the Skip
## button stops a click.
##
## Advancement is snapshot state, not a timer and not a "Next" button: a tip retires
## when its step reports `done`, when its explicit snapshot flag appears
## (`area_closed`, `entry_accepted`, `pattern_chosen`), when a count proves the work
## happened (`counts.area_m2`, `counts.street_m`), or when the player has moved past
## that step. Dismissal is remembered for the session in a static store, so closing
## and reopening the planner inside one app run does not replay the tips. There is no
## settings store for HUD preferences yet (reported as a gap), so no cross-session save.

signal dismissed()

const MAX_WIDTH := 320.0
const FADE_SECONDS := 0.18
const SESSION_KEY := "community_planner"

## The three onboarding beats, in play order (DESIGN.md §3: Area, Access, Streets).
const TIPS: Array[Dictionary] = [
	{
		"id": &"draw_area",
		"title": "Draw an area",
		"body": "Click points on the map to outline the community, then click the first point to close it.",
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

## Dismissal is per session, not per HUD instance: the planner host rebuilds its HUD
## on every bind, so an instance flag would replay the tips on a close/reopen.
static var _session_dismissed: Dictionary = {}

var _snapshot: Dictionary = {}
var _index := 0
var _dismissed := false
var _session_key := SESSION_KEY
var _reduced_motion := false
var _built := false
var _fade: Tween = null
var _rendered_index := -1

var _title: Label = null
var _counter: Label = null
var _body: Label = null
var _skip: Button = null


func _ready() -> void:
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_corner_radius(Tokens.R_MD)
	_reduced_motion = _prefers_reduced_motion()
	_ensure_built()


# --- state ------------------------------------------------------------------

## Recompute which tip is current from the snapshot, then render it. A tip advances
## in the same call that observes its condition, so the HUD never waits a frame.
func apply_snapshot(snapshot: Dictionary) -> void:
	_snapshot = snapshot.duplicate(true)
	_ensure_built()
	_dismissed = _dismissed or is_dismissed_for_session(_session_key)
	var done := completion(_snapshot)
	while _index < TIPS.size() and done[_index]:
		_index += 1
	if _dismissed or not bool(_snapshot.get("active", true)) or _index >= TIPS.size():
		visible = false
		return
	visible = true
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


## Drop the remembered dismissal for this app session (a new game, or a test).
static func reset_session_memory() -> void:
	_session_dismissed.clear()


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


func dismiss() -> void:
	if _dismissed:
		return
	_dismissed = true
	remember_dismissed(_session_key)
	visible = false
	dismissed.emit()


func reset() -> void:
	_dismissed = false
	_index = 0
	_rendered_index = -1
	visible = false


# --- reduced motion ---------------------------------------------------------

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


## Read-only project setting (never written here). Absent means "full motion".
static func _prefers_reduced_motion() -> bool:
	return bool(ProjectSettings.get_setting("blockscape/accessibility/reduced_motion", false))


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


func get_skip_button() -> Button:
	_ensure_built()
	return _skip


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
	var width := clampf(viewport.x - at.x - 12.0, 200.0, MAX_WIDTH)
	size = Vector2(width, get_combined_minimum_size().y)
	position = Vector2(roundf(at.x), roundf(at.y))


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

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(row)
	_skip = Button.new()
	_skip.name = "TipsSkip"
	_skip.text = "Skip tips"
	_skip.theme_type_variation = &"PillButton"
	_skip.focus_mode = Control.FOCUS_ALL
	_skip.mouse_filter = Control.MOUSE_FILTER_STOP
	_skip.tooltip_text = "Hide the planner tips for this session"
	_skip.pressed.connect(dismiss)
	row.add_child(_skip)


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
	_body.text = str(tip.get("body", ""))
	_counter.text = "%d of %d" % [_index + 1, TIPS.size()]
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
