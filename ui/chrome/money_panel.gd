class_name MoneyPanel
extends GlassPanel
## Docked into the top-right corner (HUD v2 §1, §8.2): the treasury in whole §, the
## monthly net with its sign and colour, a pending line for an open quote, then the
## date, the time, play/pause and the speed. Nothing here ever shows cents.
##
## EconomyManager owns the balance and the hourly cashflow, GameClock the date and
## the speed. The panel polls at 10 Hz *and* reacts to funds_changed/hour_changed, so
## a load or a scenario script that emits nothing still lands within 100 ms.
##
## Clicking the treasury asks for the monthly report (`launch:economy_report`, the
## same action the old Data > Budget tile sent); the small Budget button opens the
## finances sheet through the HUD's one config path.

signal action_requested(id: StringName)
signal config_requested(id: StringName, title: String, schema: Dictionary)

const MONTHS := [
	"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
]
const DAYS_PER_MONTH := 30
const MONTHS_PER_YEAR := 12
## The net is labelled "/mo" and GameClock months are 30 days.
const HOURS_PER_MONTH := 720
const REFRESH_HZ := 10.0
const MAX_STEPS_PER_FRAME := 4
const REPORT_ACTION := &"launch:economy_report"
const FINANCES_ID := &"finances"

var _treasury: Button = null
var _delta: Label = null
var _pending: Label = null
var _date: Label = null
var _time: Label = null
var _play_button: IconButton = null
var _speed_button: Button = null
var _budget_button: Button = null
var _pending_cents := 0
var _pending_label := ""
var _has_pending := false
var _refresh_accumulator := 0.0
var _refresh_count := 0


func _ready() -> void:
	super._ready()
	set_corner_radii(0, 0, 0, Tokens.DOCK_RADIUS)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	EventBus.funds_changed.connect(_on_funds_changed)
	EventBus.hour_changed.connect(_on_hour_changed)
	EventBus.speed_changed.connect(_on_speed_changed)
	_sync_speed()
	refresh()
	set_process(true)


func _exit_tree() -> void:
	if EventBus.funds_changed.is_connected(_on_funds_changed):
		EventBus.funds_changed.disconnect(_on_funds_changed)
	if EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.disconnect(_on_hour_changed)
	if EventBus.speed_changed.is_connected(_on_speed_changed):
		EventBus.speed_changed.disconnect(_on_speed_changed)


func _process(delta: float) -> void:
	advance(delta)


## The 10 Hz poll, stepped without frames by tests.
func advance(delta: float) -> void:
	_refresh_accumulator += maxf(delta, 0.0)
	var period := 1.0 / REFRESH_HZ
	var steps := 0
	while _refresh_accumulator >= period and steps < MAX_STEPS_PER_FRAME:
		_refresh_accumulator -= period
		refresh()
		_refresh_count += 1
		steps += 1
	if steps >= MAX_STEPS_PER_FRAME:
		_refresh_accumulator = 0.0


func refresh() -> void:
	if _treasury == null:
		return
	_treasury.text = HudFormat.format_money_whole(EconomyManager.get_balance_cents())
	# The only cashflow core owns is hourly; project it across a 30-day month.
	var monthly := EconomyManager.get_hourly_cashflow_cents() * HOURS_PER_MONTH
	_delta.text = HudFormat.format_delta_whole(monthly)
	_delta.add_theme_color_override("font_color", _flow_color(monthly))
	_date.text = format_date(GameClock.get_month(), GameClock.get_day(), GameClock.get_year())
	_time.text = format_time(
		GameClock.get_hour(),
		GameClock.get_minute(),
		day_number(GameClock.get_day(), GameClock.get_month(), GameClock.get_year())
	)


# --- pending quote ------------------------------------------------------------

## Show what an open quote would cost: "Pending −§ 12,400 · Community". A negative
## `cents` is money coming back.
func set_pending(cents: int, label: String) -> void:
	_pending_cents = cents
	_pending_label = label
	_has_pending = true
	_apply_pending()


func clear_pending() -> void:
	_has_pending = false
	_pending_cents = 0
	_pending_label = ""
	_apply_pending()


## The pending line as shown, or "" when there is none.
func get_pending_text() -> String:
	if not _has_pending:
		return ""
	var amount := HudFormat.format_money_whole(absi(_pending_cents))
	var sign := "−" if _pending_cents > 0 else "+"
	var text := "Pending %s%s" % [sign, amount]
	if not _pending_label.is_empty():
		text += " · %s" % _pending_label
	return text


func _apply_pending() -> void:
	if _pending == null:
		return
	_pending.text = get_pending_text()
	_pending.visible = _has_pending
	var affordable := _pending_cents <= EconomyManager.get_balance_cents()
	_pending.add_theme_color_override(
		"font_color", Tokens.TEXT_500 if affordable else Tokens.RED_500
	)


# --- accessors ----------------------------------------------------------------

func get_treasury_text() -> String:
	return _treasury.text if _treasury != null else ""


func get_treasury_button() -> Button:
	return _treasury


func get_delta_text() -> String:
	return _delta.text if _delta != null else ""


func get_date_text() -> String:
	return _date.text if _date != null else ""


func get_time_text() -> String:
	return _time.text if _time != null else ""


## The date and day/time labels, so a test can read their font sizes.
func get_date_label() -> Label:
	return _date


func get_time_label() -> Label:
	return _time


func get_play_button() -> IconButton:
	return _play_button


func get_speed_button() -> Button:
	return _speed_button


func get_budget_button() -> Button:
	return _budget_button


func get_refresh_count() -> int:
	return _refresh_count


func is_pending_visible() -> bool:
	return _pending != null and _pending.visible


static func format_date(month: int, day: int, year: int) -> String:
	var month_name: String = MONTHS[clampi(month - 1, 0, MONTHS.size() - 1)]
	return "%s %d, Year %d" % [month_name, day, year]


static func format_time(hour: int, minute: int, day: int) -> String:
	return "Day %d · %02d:%02d" % [day, hour, minute]


## Absolute day of the district, so the signal path and the 10 Hz poll agree.
static func day_number(day: int, month: int, year: int) -> int:
	var days_per_year := DAYS_PER_MONTH * MONTHS_PER_YEAR
	return maxi(1, (year - 1) * days_per_year + (month - 1) * DAYS_PER_MONTH + day)


# --- build --------------------------------------------------------------------

func _build() -> void:
	if _treasury != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", Tokens.TOP_PAD_H)
	margin.add_theme_constant_override("margin_right", Tokens.TOP_PAD_H)
	margin.add_theme_constant_override("margin_top", Tokens.TOP_PAD_V)
	margin.add_theme_constant_override("margin_bottom", Tokens.TOP_PAD_V)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	# Money: treasury over net, then the pending line under both when a quote is open.
	var money := VBoxContainer.new()
	money.mouse_filter = Control.MOUSE_FILTER_IGNORE
	money.add_theme_constant_override("separation", -2)
	money.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(money)

	var money_row := HBoxContainer.new()
	money_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	money_row.add_theme_constant_override("separation", 8)
	money.add_child(money_row)

	_treasury = Button.new()
	_treasury.name = "Treasury"
	_treasury.flat = true
	_treasury.focus_mode = Control.FOCUS_NONE
	_treasury.theme_type_variation = &"NumericStrong"
	_treasury.tooltip_text = "Monthly report"
	_treasury.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_treasury.add_theme_color_override("font_color", Tokens.TEXT_900)
	_treasury.add_theme_color_override("font_hover_color", Tokens.BLUE_600)
	_treasury.add_theme_font_size_override("font_size", Tokens.FS_HEAD)
	_treasury.pressed.connect(_on_treasury_pressed)
	money_row.add_child(_treasury)

	_delta = Label.new()
	_delta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_delta.theme_type_variation = &"NumericLabel"
	_delta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	money_row.add_child(_delta)

	_budget_button = Button.new()
	_budget_button.custom_minimum_size.y = Tokens.HIT_SIZE
	_budget_button.text = "Budget"
	_budget_button.focus_mode = Control.FOCUS_NONE
	_budget_button.theme_type_variation = &"PillButton"
	_budget_button.tooltip_text = "Budget, taxes and grants"
	_budget_button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	_budget_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_budget_button.pressed.connect(_on_budget_pressed)
	money_row.add_child(_budget_button)

	_pending = Label.new()
	_pending.name = "Pending"
	_pending.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pending.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	_pending.visible = false
	money.add_child(_pending)

	row.add_child(_divider())

	var clock := VBoxContainer.new()
	clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock.add_theme_constant_override("separation", -2)
	clock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(clock)

	# F17 (UX2.1): both clock lines are at least the body size and in the dark ink,
	# so the date and time are readable at 1280 x 720 with 100 % UI scale.
	_date = Label.new()
	_date.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_date.text = "Jan 1, Year 1"
	_date.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_date.add_theme_color_override("font_color", Tokens.TEXT_900)
	clock.add_child(_date)

	_time = Label.new()
	_time.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_time.text = "Day 1 · 00:00"
	_time.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_time.add_theme_color_override("font_color", Tokens.TEXT_900)
	clock.add_child(_time)

	var controls := HBoxContainer.new()
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls.add_theme_constant_override("separation", 2)
	controls.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(controls)

	_play_button = IconButton.new()
	controls.add_child(_play_button)
	_play_button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
	_play_button.setup(&"ti-square", ShortcutText.with_key("Pause", &"pause"), 13.0)
	for state in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Tokens.INK_900
		box.set_corner_radius_all(8)
		_play_button.add_theme_stylebox_override(state, box)
	_play_button.set_tint(Tokens.PEARL_0)
	_play_button.pressed.connect(_on_play_pressed)

	_speed_button = Button.new()
	_speed_button.focus_mode = Control.FOCUS_NONE
	_speed_button.tooltip_text = "Cycle speed"
	_speed_button.text = "1×"
	_speed_button.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_speed_button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
	_speed_button.pressed.connect(_on_speed_pressed)
	controls.add_child(_speed_button)


func _divider() -> ColorRect:
	var divider := ColorRect.new()
	divider.color = Tokens.LINE_STRONG
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(1, 22)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return divider


func _flow_color(flow_cents: int) -> Color:
	if flow_cents > 0:
		return Tokens.GREEN_500
	if flow_cents < 0:
		return Tokens.RED_500
	return Tokens.TEXT_500


func _on_treasury_pressed() -> void:
	action_requested.emit(REPORT_ACTION)


func _on_budget_pressed() -> void:
	config_requested.emit(FINANCES_ID, "Budget", ConfigSchemas.finances())


func _on_play_pressed() -> void:
	GameClock.toggle_pause()


func _on_speed_pressed() -> void:
	GameClock.cycle_speed()


func _on_speed_changed(_speed_index: int, _paused: bool) -> void:
	_sync_speed()


func _sync_speed() -> void:
	if _play_button == null or _speed_button == null:
		return
	var index := GameClock.get_speed_index()
	var paused := index == 0
	_speed_button.text = "%d×" % index
	_speed_button.add_theme_color_override(
		"font_color", Tokens.TEXT_400 if paused else Tokens.TEXT_900
	)
	_play_button.set_icon_name(&"ti-player-play-filled" if paused else &"ti-square")
	_play_button.tooltip_text = ShortcutText.with_key("Play" if paused else "Pause", &"pause")
	_play_button.refresh_tint()


func _on_funds_changed(_balance_cents: int, _delta_cents: int) -> void:
	refresh()
	_apply_pending()


func _on_hour_changed(hour: int, day: int, month: int, year: int) -> void:
	if _date == null:
		return
	_date.text = format_date(month, day, year)
	_time.text = format_time(hour, GameClock.get_minute(), day_number(day, month, year))
