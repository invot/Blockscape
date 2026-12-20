class_name StartChecklist
extends GlassPanel
## Usability wave 3 (UX3.1, F5): the getting-started checklist for a new sandbox.
##
## A small pearl-glass card docked at the left edge under the view panel. It lists
## five steps; each one ticks from world state (never from clicks alone):
##   1. Plan a community   -> a zoned community exists (WorldRead.community_count)
##   2. Draw lots          -> a parcel exists (WorldRead.parcel_count); in a
##                            free-build sandbox this also counts lots placed from
##                            Build because the parcel count is the one truth
##   3. Place a building   -> a building exists (WorldRead.building_count)
##   4. Connect water and power -> any building's lot reports power and water served
##                            through ServiceLocator &"utilities" (duck-typed)
##   5. Press play         -> the clock runs and the district has people
##                            (GameState.population or the sim agent count)
##
## Every step carries one **Show me** button. It emits `show_me_requested(step_id)`;
## HUDRoot switches mode, opens the catalog column through FlyoutContent's goto
## action and requests the right tool where one exists. The fifth step starts the
## clock.
##
## Visibility: sandbox only, `game/show_tips` true, `start:done` absent from
## `game/tips_seen`, and not hidden for this session with the x button. These rules
## hold for the finished state too: the card enters the finished state, shows the
## finished sentence and adds `start:done` only while they allow it to show, and
## the x button hides it for the rest of the session even during the six-second
## pause. "Hide for good" adds `start:done` at once. Settings > Accessibility >
## Show tips again clears the seen ids and brings the card back.
##
## Progress reads only core autoloads, WorldRead and ServiceLocator: ui/ never
## imports systems/. With no live GameSettings (bare unit tests) the same tip state
## lives in a static fallback that reset_session_memory() clears.

signal show_me_requested(step_id: StringName)

const CARD_WIDTH := 300.0
## Green dark enough to read on the glass over a bright district.
const TICK_DONE := Color("1f7246")
const TEXT_WIDTH := 160.0
const PADDING_H := 14
const PADDING_V := 6
const STEP_IDS: Array[StringName] = [
	&"plan_community",
	&"draw_lots",
	&"place_building",
	&"connect_utilities",
	&"press_play",
]
const STEP_PLAN := &"plan_community"
const STEP_LOTS := &"draw_lots"
const STEP_BUILDING := &"place_building"
const STEP_UTILITIES := &"connect_utilities"
const STEP_PRESS_PLAY := &"press_play"
const START_DONE := "start:done"
const FINISHED_TEXT := "You're set. Explore the other tools any time."
const FADE_DELAY_SECONDS := 6.0
const FADE_SECONDS := 0.4
const POLL_SECONDS := 0.25
const CLOSE_TOOLTIP := "Hide this list for now"
const HIDE_FOR_GOOD_TOOLTIP := "Do not show this list on new sandboxes"

## `goto` is a FlyoutContent goto action (`catalog:goto:<mode>/<category>`); where
## a GOTO_* constant exists it is used directly. `tool` is the action id the
## owning lane answers on EventBus.action_requested, or empty when none exists.
const STEPS: Array[Dictionary] = [
	{
		"id": &"plan_community",
		"title": "Plan a community",
		"detail": "Community > Plan",
		"tip": "Open Community > Plan and draw an area",
		"goto": FlyoutContent.GOTO_PLAN,
		"tool": &"tool:community_planner",
	},
	{
		"id": &"draw_lots",
		"title": "Draw lots",
		"detail": "Community > Lots",
		"tip": "Open Community > Lots and draw a lot",
		"goto": FlyoutContent.GOTO_LOTS,
		"tool": &"tool:parcel",
	},
	{
		"id": &"place_building",
		"title": "Place a building",
		"detail": "Build > Buildings",
		"tip": "Open Build > Buildings and pick a building",
		"goto": FlyoutContent.GOTO_HOMES,
		"tool": &"tool:place_building:stock_cottage",
	},
	{
		"id": &"connect_utilities",
		"title": "Connect water and power",
		"detail": "Click the building, then Connect",
		"tip": "Open Community > Services and add water and power",
		"goto": FlyoutContent.GOTO_SERVICES,
		"tool": &"tool:utility",
	},
	{
		"id": &"press_play",
		"title": "Press play",
		"detail": "Space · watch people move in",
		"tip": "Start the clock",
		"goto": &"",
		"tool": &"",
	},
]

## Session memory: the x button hides the card until the process ends. Kept static
## like PlannerTips so a HUD rebuilt within one session keeps the dismissal.
static var _session_hidden := false
## Fallback state when no live GameSettings node exists (bare unit tests).
static var _fallback_seen: PackedStringArray = PackedStringArray()
static var _fallback_show_tips := true

var _built := false
var _step_done: Dictionary = {}
var _done_announced := false
var _finished := false
var _fading := false
var _fade_remaining := 0.0
var _fade_alpha := 1.0
var _hidden_after_fade := false
var _poll_elapsed := 0.0
var _tips_enabled_last := true

var _status_label: Label = null
var _steps_box: VBoxContainer = null
var _close_button: Button = null
var _hide_for_good_button: Button = null
var _tick_labels: Dictionary = {}
var _title_labels: Dictionary = {}
var _detail_labels: Dictionary = {}
var _buttons: Dictionary = {}


func _ready() -> void:
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_tips_enabled_last = show_tips_enabled()
	_ensure_built()
	_connect_world_signals()
	if not EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.connect(_on_setting_changed)
	visible = false
	refresh()


func _exit_tree() -> void:
	if EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.disconnect(_on_setting_changed)
	_disconnect_world_signals()


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if _finished:
		advance_time(delta)
		return
	if not visible:
		return
	_poll_elapsed += delta
	if _poll_elapsed >= POLL_SECONDS:
		_poll_elapsed = 0.0
		refresh()


# --- public surface ---------------------------------------------------------

## The STEPS row for an id, or {} for an unknown id.
static func step_for(step_id: StringName) -> Dictionary:
	for step in STEPS:
		if StringName(str(step["id"])) == step_id:
			return step
	return {}


## Recompute the five steps from world state and update the card. Safe to call at
## any time; also runs on world signals and a short visible poll.
func refresh() -> void:
	_ensure_built()
	_evaluate_steps()
	var all_done := _all_done()
	if all_done and not _done_announced and should_show():
		_done_announced = true
		_finished = true
		_fading = false
		_fade_remaining = FADE_DELAY_SECONDS
		_fade_alpha = 1.0
		_hidden_after_fade = false
		modulate.a = 1.0
		_mark_seen(START_DONE)
	_update_ui()
	_update_visibility()


## The five step ids in display order.
func get_step_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(STEP_IDS)
	return out


## One bool per step, in display order.
func get_step_done() -> Array[bool]:
	var out: Array[bool] = []
	for id in STEP_IDS:
		out.append(bool(_step_done.get(id, false)))
	return out


func is_step_done(step_id: StringName) -> bool:
	return bool(_step_done.get(step_id, false))


## Display rows for tests and callers: [{id, title, detail, done}].
func get_step_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for step in STEPS:
		var id: StringName = step["id"]
		out.append({
			"id": id,
			"title": str(step["title"]),
			"detail": str(step["detail"]),
			"done": bool(_step_done.get(id, false)),
		})
	return out


func get_show_me_button(step_id: StringName) -> Button:
	_ensure_built()
	return _buttons.get(step_id) as Button


func get_close_button() -> Button:
	_ensure_built()
	return _close_button


func get_hide_for_good_button() -> Button:
	_ensure_built()
	return _hide_for_good_button


func hide_for_good_button_text() -> String:
	_ensure_built()
	return _hide_for_good_button.text if _hide_for_good_button != null else ""


func get_status_label() -> Label:
	_ensure_built()
	return _status_label


func is_finish_shown() -> bool:
	return _finished and not _hidden_after_fade and _finish_allowed()


func is_finished_fading() -> bool:
	return _fading


func is_finished_hidden() -> bool:
	return _hidden_after_fade


## The finished sentence ("You're set...") while it is on screen, else "".
func get_finish_text() -> String:
	if is_finish_shown():
		return FINISHED_TEXT
	return ""


func is_session_hidden() -> bool:
	return _session_hidden


## True while the card should be on screen for a sandbox with the current tips.
func should_show() -> bool:
	if _session_hidden:
		return false
	if not is_sandbox():
		return false
	if not show_tips_enabled():
		return false
	if tips_seen().has(START_DONE):
		return false
	return true


## Sandbox district: the scenario id is "sandbox" and no non-sandbox scenario is
## active on the optional scenario service.
func is_sandbox() -> bool:
	if GameState.scenario_id != &"sandbox":
		return false
	var scenarios: Object = ServiceLocator.get_service(&"scenarios")
	if scenarios != null and scenarios.has_method("get_active_def"):
		var def: Variant = scenarios.call("get_active_def")
		if def != null:
			if scenarios.has_method("is_sandbox") and not bool(scenarios.call("is_sandbox")):
				return false
			var def_id: Variant = WorldRead.read_member(def, ["id"])
			if def_id != null:
				var text := StringName(str(def_id))
				if text != &"" and text != &"sandbox":
					return false
	return true


## The x button: hide the card for the rest of this session, including during the
## six-second finished pause. A world signal or poll afterwards must not bring it
## back.
func hide_for_session() -> void:
	_session_hidden = true
	_finished = false
	_fading = false
	_fade_remaining = 0.0
	_fade_alpha = 1.0
	_hidden_after_fade = false
	modulate.a = 1.0
	visible = false
	_update_ui()


## "Hide for good": add `start:done` and hide the card on every new sandbox.
func hide_for_good() -> void:
	_session_hidden = true
	_finished = false
	_fading = false
	_fade_remaining = 0.0
	modulate.a = 1.0
	visible = false
	_mark_seen(START_DONE)


## Step the six-second finished pause and its fade without waiting on frames.
func advance_time(delta: float) -> void:
	if delta <= 0.0 or _hidden_after_fade:
		return
	if not _finished:
		return
	var remaining := delta
	if _fade_remaining > 0.0:
		if remaining < _fade_remaining:
			_fade_remaining -= remaining
			return
		remaining -= _fade_remaining
		_fade_remaining = 0.0
		_fading = true
		_fade_alpha = 1.0
	if _fading:
		_fade_alpha = maxf(0.0, _fade_alpha - remaining / FADE_SECONDS)
		modulate.a = _fade_alpha
		if _fade_alpha <= 0.0:
			_fading = false
			_hidden_after_fade = true
			visible = false
			modulate.a = 1.0


# --- tips state -------------------------------------------------------------

static func _settings() -> GameSettings:
	var current := GameSettings.current
	if current != null and is_instance_valid(current):
		return current
	return null


static func show_tips_enabled() -> bool:
	var settings := _settings()
	if settings != null:
		return bool(settings.get_value(GameSettings.KEY_SHOW_TIPS))
	return _fallback_show_tips


static func tips_seen() -> PackedStringArray:
	var settings := _settings()
	if settings != null:
		var stored: Variant = settings.get_value(GameSettings.KEY_TIPS_SEEN)
		if stored is PackedStringArray:
			return (stored as PackedStringArray).duplicate()
		return PackedStringArray()
	return _fallback_seen.duplicate()


static func _mark_seen(tip_id: String) -> void:
	if tip_id.is_empty():
		return
	var seen := tips_seen()
	if seen.has(tip_id):
		return
	seen.append(tip_id)
	var settings := _settings()
	if settings != null:
		settings.set_value(GameSettings.KEY_TIPS_SEEN, seen)
	else:
		_fallback_seen = seen


## Drop the remembered session state and the static fallback used when no live
## GameSettings exists (a new game, or a test).
static func reset_session_memory() -> void:
	_session_hidden = false
	_fallback_seen = PackedStringArray()
	_fallback_show_tips = true


func _on_setting_changed(key: StringName, value: Variant) -> void:
	# Compare with the live settings: a second GameSettings instance (the HUD's own
	# node loading user://settings.cfg) also emits on the shared bus. A foreign
	# show_tips=true or empty seen list must not replay the card.
	if key == GameSettings.KEY_TIPS_SEEN and value is PackedStringArray and (value as PackedStringArray).is_empty() and tips_seen().is_empty():
		_reset_for_new_tips()
	elif key == GameSettings.KEY_SHOW_TIPS and bool(value) and show_tips_enabled() and not _tips_enabled_last:
		_reset_for_new_tips()
	else:
		refresh()
	if key == GameSettings.KEY_SHOW_TIPS:
		_tips_enabled_last = show_tips_enabled()


## Settings > Accessibility > Show tips again clears the seen ids and turns tips
## back on. The card replays from world state at once, even if it already finished.
func _reset_for_new_tips() -> void:
	_tips_enabled_last = show_tips_enabled()
	_session_hidden = false
	_done_announced = false
	_finished = false
	_fading = false
	_fade_remaining = 0.0
	_fade_alpha = 1.0
	_hidden_after_fade = false
	_poll_elapsed = 0.0
	modulate.a = 1.0
	refresh()


# --- world state ------------------------------------------------------------

func _connect_world_signals() -> void:
	if not EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.connect(_on_parcel_changed)
	if not EventBus.parcel_removed.is_connected(_on_parcel_removed):
		EventBus.parcel_removed.connect(_on_parcel_removed)
	if not EventBus.building_placed.is_connected(_on_building_placed):
		EventBus.building_placed.connect(_on_building_placed)
	if not EventBus.building_removed.is_connected(_on_building_removed):
		EventBus.building_removed.connect(_on_building_removed)
	if not EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.connect(_on_hour_changed)
	if not EventBus.speed_changed.is_connected(_on_speed_changed):
		EventBus.speed_changed.connect(_on_speed_changed)


func _disconnect_world_signals() -> void:
	if EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.disconnect(_on_parcel_changed)
	if EventBus.parcel_removed.is_connected(_on_parcel_removed):
		EventBus.parcel_removed.disconnect(_on_parcel_removed)
	if EventBus.building_placed.is_connected(_on_building_placed):
		EventBus.building_placed.disconnect(_on_building_placed)
	if EventBus.building_removed.is_connected(_on_building_removed):
		EventBus.building_removed.disconnect(_on_building_removed)
	if EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.disconnect(_on_hour_changed)
	if EventBus.speed_changed.is_connected(_on_speed_changed):
		EventBus.speed_changed.disconnect(_on_speed_changed)


func _on_parcel_changed(_id: StringName) -> void:
	refresh()


func _on_parcel_removed(_id: StringName) -> void:
	refresh()


func _on_building_placed(_id: StringName) -> void:
	refresh()


func _on_building_removed(_id: StringName) -> void:
	refresh()


func _on_hour_changed(_hour: int, _day: int, _month: int, _year: int) -> void:
	refresh()


func _on_speed_changed(_speed_index: int, _paused: bool) -> void:
	refresh()


func _evaluate_steps() -> void:
	_step_done = {
		STEP_PLAN: WorldRead.community_count() > 0,
		STEP_LOTS: WorldRead.parcel_count() > 0,
		STEP_BUILDING: WorldRead.building_count() > 0,
		STEP_UTILITIES: _utilities_done(),
		STEP_PRESS_PLAY: GameClock.get_speed_index() > 0 and _population() > 0,
	}


func _all_done() -> bool:
	for id in STEP_IDS:
		if not _requires_step(id):
			continue
		if not bool(_step_done.get(id, false)):
			return false
	return true


## Free building starts with ScenarioHud's short street / lot / home guide.
## Leave community planning optional and introduce utilities after a first home.
func _requires_step(id: StringName) -> bool:
	return GridManager.lot_size == Vector2.ZERO or id in [STEP_BUILDING, STEP_UTILITIES, STEP_PRESS_PLAY]


## People in the district: the saved/displayed population plus the live sim agents
## when the sim service is present.
func _population() -> int:
	var population := GameState.population
	var sim: Object = ServiceLocator.get_service(&"sim")
	if sim != null and sim.has_method("get_agent_count"):
		population = maxi(population, int(sim.call("get_agent_count")))
	return population


## Any placed building whose lot is served with power and water.
func _utilities_done() -> bool:
	var utilities: Object = ServiceLocator.get_service(&"utilities")
	if utilities == null or not utilities.has_method("get_parcel_status"):
		return false
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry == null:
		return false
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	for raw in _building_instances(registry):
		if not (raw is Object) or not is_instance_valid(raw as Object):
			continue
		var lot_id := _lot_id_for_building(raw, parcels)
		if lot_id == &"":
			continue
		var status: Variant = utilities.call("get_parcel_status", lot_id)
		if not (status is Dictionary):
			continue
		var map: Dictionary = status as Dictionary
		if bool(map.get(&"power", false)) and bool(map.get(&"water", false)):
			return true
	return false


## Labels of the utility sources the district still has none of, in the order to place them.
## A lot can only be connected to a source, so these come before any Connect button works.
func missing_sources() -> Array[String]:
	var out: Array[String] = []
	var utilities: Object = ServiceLocator.get_service(&"utilities")
	if utilities == null or not utilities.has_method("get_capacity"):
		return out
	for kind in UtilityConfig.SOURCE_KINDS:
		if float(utilities.call("get_capacity", UtilityConfig.source_service(kind))) <= 0.0:
			out.append(UtilityConfig.source_label(kind))
	return out


## The first building on a lot that still lacks power or water, or null.
func first_unserved_building() -> Object:
	var utilities: Object = ServiceLocator.get_service(&"utilities")
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if utilities == null or registry == null or not utilities.has_method("get_parcel_status"):
		return null
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	for raw in _building_instances(registry):
		if not (raw is Object) or not is_instance_valid(raw as Object):
			continue
		var lot_id := _lot_id_for_building(raw, parcels)
		if lot_id == &"":
			continue
		var status: Variant = utilities.call("get_parcel_status", lot_id)
		if status is Dictionary and not (bool((status as Dictionary).get(&"power", false))
				and bool((status as Dictionary).get(&"water", false))):
			return raw
	return null


func _utilities_detail() -> String:
	var missing := missing_sources()
	if missing.is_empty():
		return str(step_for(STEP_UTILITIES)["detail"])
	return "First place near your lots: %s" % ", ".join(PackedStringArray(missing)).to_lower()


func _building_instances(registry: Object) -> Array:
	for method in ["get_all", "get_instances", "get_buildings", "get_all_buildings"]:
		if registry.has_method(method):
			var value: Variant = registry.call(method)
			if value is Array:
				return value as Array
			if value is Dictionary:
				return (value as Dictionary).values()
	return []


func _lot_id_for_building(instance: Variant, parcels: Object) -> StringName:
	var raw: Variant = WorldRead.read_member(instance, ["parcel_id", "get_parcel_id"])
	var lot_id := StringName(str(raw)) if raw != null else &""
	if lot_id == &"" and parcels != null and parcels.has_method("get_parcels_for_building"):
		var building_id: Variant = WorldRead.read_member(instance, ["id", "get_id"])
		var lots: Variant = parcels.call("get_parcels_for_building", building_id)
		if lots is Array and not (lots as Array).is_empty():
			var first: Variant = (lots as Array)[0]
			lot_id = StringName(str(WorldRead.read_member(first, ["id", "get_id"])))
	if lot_id == &"" and parcels != null and parcels.has_method("parcel_at"):
		var transform: Variant = WorldRead.read_property(instance, ["transform"])
		if transform is Transform3D:
			var origin := (transform as Transform3D).origin
			var found: Variant = parcels.call("parcel_at", Vector2(origin.x, origin.z))
			if found != null:
				lot_id = StringName(str(WorldRead.read_member(found, ["id", "get_id"])))
	return lot_id


# --- visibility -------------------------------------------------------------

## True while the finished card is still allowed on screen: a sandbox, tips on,
## and not hidden for this session. `start:done` is not checked here because
## entering the finished state writes it.
func _finish_allowed() -> bool:
	if _session_hidden:
		return false
	if not is_sandbox():
		return false
	if not show_tips_enabled():
		return false
	return true


func _update_visibility() -> void:
	if _hidden_after_fade:
		visible = false
		return
	if _finished:
		if not _finish_allowed():
			visible = false
			return
		visible = true
		modulate.a = _fade_alpha if _fading else 1.0
		return
	var show := should_show() and (GridManager.lot_size == Vector2.ZERO or is_step_done(STEP_BUILDING))
	visible = show
	if show:
		modulate.a = 1.0


# --- widget -----------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	set_corner_radii(0, Tokens.R_MD, Tokens.R_MD, 0)
	custom_minimum_size = Vector2(CARD_WIDTH, 0.0)
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", PADDING_H)
	margin.add_theme_constant_override("margin_right", PADDING_H)
	margin.add_theme_constant_override("margin_top", PADDING_V)
	margin.add_theme_constant_override("margin_bottom", PADDING_V)
	add_child(margin)
	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 6)
	column.add_child(header)
	var title := Label.new()
	title.name = "Title"
	title.text = "Start here"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	title.add_theme_color_override("font_color", Tokens.INK_900)
	header.add_child(title)
	_close_button = Button.new()
	_close_button.name = "Close"
	_close_button.text = "×"
	_close_button.tooltip_text = CLOSE_TOOLTIP
	_close_button.flat = true
	_close_button.focus_mode = Control.FOCUS_NONE
	_close_button.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	_close_button.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_close_button.add_theme_color_override("font_color", Tokens.TEXT_500)
	_close_button.pressed.connect(hide_for_session)
	header.add_child(_close_button)

	_status_label = Label.new()
	_status_label.name = "Finished"
	_status_label.text = FINISHED_TEXT
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size.x = CARD_WIDTH - PADDING_H * 2.0
	_status_label.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_status_label.add_theme_color_override("font_color", Tokens.INK_900)
	_status_label.visible = false
	column.add_child(_status_label)

	_steps_box = VBoxContainer.new()
	_steps_box.name = "Steps"
	_steps_box.add_theme_constant_override("separation", 4)
	column.add_child(_steps_box)
	for step in STEPS:
		_build_step_row(step)

	_hide_for_good_button = Button.new()
	_hide_for_good_button.custom_minimum_size.y = Tokens.HIT_SIZE
	_hide_for_good_button.name = "HideForGood"
	_hide_for_good_button.text = "Hide for good"
	_hide_for_good_button.tooltip_text = HIDE_FOR_GOOD_TOOLTIP
	_hide_for_good_button.flat = true
	_hide_for_good_button.focus_mode = Control.FOCUS_NONE
	_hide_for_good_button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	_hide_for_good_button.add_theme_color_override("font_color", Tokens.INK_700)
	_hide_for_good_button.pressed.connect(hide_for_good)
	header.add_child(_hide_for_good_button)
	header.move_child(_hide_for_good_button, _close_button.get_index())


func _build_step_row(step: Dictionary) -> void:
	var id: StringName = step["id"]
	var row := HBoxContainer.new()
	row.name = "Step_" + String(id)
	row.add_theme_constant_override("separation", 8)
	row.custom_minimum_size = Vector2(0, 30)
	_steps_box.add_child(row)

	var tick := Label.new()
	tick.text = "○"
	tick.custom_minimum_size = Vector2(14, 0)
	tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tick.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	tick.add_theme_color_override("font_color", Tokens.INK_700)
	row.add_child(tick)
	_tick_labels[id] = tick

	var text_column := VBoxContainer.new()
	text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_column.add_theme_constant_override("separation", -2)
	row.add_child(text_column)
	var title := Label.new()
	title.text = str(step["title"])
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size.x = TEXT_WIDTH
	title.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	title.add_theme_color_override("font_color", Tokens.TEXT_900)
	text_column.add_child(title)
	_title_labels[id] = title
	var detail := Label.new()
	detail.text = str(step["detail"])
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size.x = TEXT_WIDTH
	detail.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	detail.add_theme_color_override("font_color", Tokens.INK_700)
	text_column.add_child(detail)
	_detail_labels[id] = detail

	var button := Button.new()
	button.name = "ShowMe_" + String(id)
	button.text = "Show me"
	button.tooltip_text = str(step.get("tip", "Show me"))
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.custom_minimum_size = Vector2(78, Tokens.HIT_SIZE)
	button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	button.pressed.connect(_on_show_me_pressed.bind(id))
	row.add_child(button)
	_buttons[id] = button


func _on_show_me_pressed(step_id: StringName) -> void:
	show_me_requested.emit(step_id)


func _update_ui() -> void:
	if not _built:
		return
	_status_label.visible = is_finish_shown()
	for step in STEPS:
		var id: StringName = step["id"]
		var done := bool(_step_done.get(id, false))
		var tick := _tick_labels.get(id) as Label
		if tick != null:
			tick.get_parent().visible = _requires_step(id) and (GridManager.lot_size == Vector2.ZERO or not done)
			tick.text = "✓" if done else "○"
			tick.add_theme_color_override("font_color", TICK_DONE if done else Tokens.INK_700)
		var title := _title_labels.get(id) as Label
		if title != null:
			title.add_theme_color_override("font_color", Tokens.INK_700 if done else Tokens.TEXT_900)
		var detail := _detail_labels.get(id) as Label
		if detail != null:
			detail.add_theme_color_override("font_color", Tokens.INK_700)
			# A finished step has nothing left to show. Transparent, so the row keeps its shape.
			var button := _buttons.get(id) as Button
			if button != null:
				button.disabled = done
				button.modulate.a = 0.0 if done else 1.0
				button.mouse_filter = Control.MOUSE_FILTER_IGNORE if done else Control.MOUSE_FILTER_STOP
			if id == STEP_UTILITIES:
				detail.text = str(step["detail"]) if done else _utilities_detail()
