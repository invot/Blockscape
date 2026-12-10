class_name VitalsModule
extends HBoxContainer
## Five pip meters plus the treasury / delta / date / time status block (P1.5 item 2).
##
## The status block is real: EconomyManager owns the balance and hourly cashflow,
## GameClock owns the date and time. It polls at 10 Hz *and* reacts to
## funds_changed/hour_changed, so an external state change (a load, a scenario
## script) still lands within 100 ms even though it emitted no signal.
##
## The five meters have no core source (CR-008: GameState owns no vitals).
## VitalsFeed reads them from the metrics, parcel and utility services once a
## second, weighted by residents; set_vitals() feeds them. They start empty — an
## empty district has no reading, never a made-up one — and animate to new values
## over 220 ms, never a snap. advance() steps both without a rendered frame.
const MONTHS := [
	"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
]
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const DAYS_PER_MONTH := 30
const MONTHS_PER_YEAR := 12
## The mock labels the cash-flow delta "/mo" and GameClock months are 30 days.
const HOURS_PER_MONTH := 720
const REFRESH_HZ := 10.0
const METER_ANIMATION := 0.22
const MAX_STEPS_PER_FRAME := 4
## The civic fields recompute at 5 Hz at most and sentiment publishes slower; a
## 1 Hz read is plenty and keeps the per-parcel walk off the frame budget.
const FEED_HZ := 1.0

var _vitals: Array[Dictionary] = [
	{"label": "Happy", "icon": &"ti-mood-smile"},
	{"label": "Safety", "icon": &"ti-shield-check"},
	{"label": "School", "icon": &"ti-school"},
	{"label": "Green", "icon": &"ti-leaf"},
	{"label": "Water", "icon": &"ti-droplet"},
]
var _meters: Array[PipMeter] = []
## One row per meter; its tooltip names the meter and says its current reading.
var _rows: Array[Control] = []
var _treasury: Label = null
var _delta: Label = null
var _date: Label = null
var _time: Label = null

var _refresh_accumulator := 0.0
var _refresh_count := 0
var _meter_from: Array[float] = []
var _meter_target: Array[float] = []
var _meter_elapsed := 1.0
## Primed so the first frame reads the services instead of waiting a second.
var _feed_accumulator := 1.0 / FEED_HZ
## Off in tests that drive set_vitals() directly.
var auto_feed := true
var _feed_residents := 0
var _feed_available := false


func _ready() -> void:
	add_theme_constant_override("separation", Tokens.STATUS_GAP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_build()
	EventBus.funds_changed.connect(_on_funds_changed)
	EventBus.hour_changed.connect(_on_hour_changed)
	set_process(true)
	refresh()


func _process(delta: float) -> void:
	advance(delta)


## Both clocks in one step, for tests and for the 10 Hz poll.
func advance(delta: float) -> void:
	_advance_refresh(delta)
	_advance_feed(delta)
	advance_meters(delta)


func _advance_feed(delta: float) -> void:
	if not auto_feed:
		return
	_feed_accumulator += maxf(delta, 0.0)
	if _feed_accumulator < 1.0 / FEED_HZ:
		return
	_feed_accumulator = 0.0
	apply_reading(VitalsFeed.compute())


## Show one VitalsFeed reading: animate the meters to its values when they moved
## and say the reading (or that nobody lives here yet) in every tooltip.
func apply_reading(reading: Dictionary) -> void:
	_feed_residents = int(reading.get("residents", 0))
	_feed_available = bool(reading.get("available", false))
	var values: Array = reading.get("values", [])
	var changed := false
	for i in _meters.size():
		var target := _meters[i].value if _meter_target.size() <= i else _meter_target[i]
		var next := clampf(float(values[i]) if i < values.size() else 0.0, 0.0, 1.0)
		if absf(next - target) > 0.001:
			changed = true
	if changed:
		set_vitals(values)
	_update_tooltips(values)


func get_tooltip_texts() -> Array[String]:
	var out: Array[String] = []
	for row in _rows:
		out.append(row.tooltip_text)
	return out


func _update_tooltips(values: Array) -> void:
	for i in _rows.size():
		var label := String(_vitals[i]["label"])
		if not _feed_available:
			_rows[i].tooltip_text = "%s · no data yet" % label
		elif _feed_residents <= 0:
			_rows[i].tooltip_text = "%s · no residents yet" % label
		else:
			var value := float(values[i]) if i < values.size() else 0.0
			_rows[i].tooltip_text = "%s · %d%%" % [label, roundi(value * 100.0)]


func _advance_refresh(delta: float) -> void:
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
	_treasury.text = HudFormat.format_money(EconomyManager.get_balance_cents())
	# The only cashflow core owns is hourly; project it across a 30-day month to
	# match the mock's /mo label. P5.2 replaces this with the real monthly rollup.
	var monthly := EconomyManager.get_hourly_cashflow_cents() * HOURS_PER_MONTH
	_delta.text = HudFormat.format_delta(monthly)
	_delta.add_theme_color_override("font_color", _flow_color(monthly))
	_date.text = format_date(GameClock.get_month(), GameClock.get_day(), GameClock.get_year())
	_time.text = format_time(
		GameClock.get_hour(),
		GameClock.get_minute(),
		day_number(GameClock.get_day(), GameClock.get_month(), GameClock.get_year())
	)


## Animate the five meters to these values over 220 ms (P1.5 item 2).
func set_vitals(values: Array) -> void:
	if _meters.is_empty():
		return
	_meter_from.clear()
	_meter_target.clear()
	for i in _meters.size():
		var current := _meters[i].value
		var target := current
		if i < values.size():
			target = clampf(float(values[i]), 0.0, 1.0)
		_meter_from.append(current)
		_meter_target.append(target)
	_meter_elapsed = 0.0


func advance_meters(delta: float) -> void:
	if _meter_target.is_empty() or _meter_elapsed >= 1.0:
		return
	_meter_elapsed = minf(1.0, _meter_elapsed + maxf(delta, 0.0) / METER_ANIMATION)
	var eased := 1.0 - pow(1.0 - _meter_elapsed, 3.0)
	for i in mini(_meters.size(), _meter_target.size()):
		_meters[i].value = lerpf(_meter_from[i], _meter_target[i], eased)


func is_animating() -> bool:
	return _meter_elapsed < 1.0


func get_targets() -> Array[float]:
	return _meter_target.duplicate()


func get_refresh_count() -> int:
	return _refresh_count


func get_meters() -> Array[PipMeter]:
	return _meters


func get_treasury_text() -> String:
	return _treasury.text if _treasury != null else ""


func get_delta_text() -> String:
	return _delta.text if _delta != null else ""


func get_date_text() -> String:
	return _date.text if _date != null else ""


func get_time_text() -> String:
	return _time.text if _time != null else ""


func format_date(month: int, day: int, year: int) -> String:
	var month_name: String = MONTHS[clampi(month - 1, 0, MONTHS.size() - 1)]
	return "%s %d, Year %d" % [month_name, day, year]


func format_time(hour: int, minute: int, day: int) -> String:
	return "Day %d · %02d:%02d" % [day, hour, minute]


## Absolute day of the district, so the signal path and the 10 Hz poll agree:
## GameClock is 12 x 30-day years, and "Day 64" must mean the same thing in both.
static func day_number(day: int, month: int, year: int) -> int:
	var days_per_year := DAYS_PER_MONTH * MONTHS_PER_YEAR
	return maxi(1, (year - 1) * days_per_year + (month - 1) * DAYS_PER_MONTH + day)


func _build() -> void:
	if not _meters.is_empty():
		return

	# Two columns of meters (3 + 2) fit the bar's 52 px row; five stacked rows
	# needed the old 76 px module.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 3)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(grid)

	# Fill column-major so the reading order stays Happy, Safety, School | Green, Water.
	var rows := ceili(_vitals.size() / 2.0)
	var cells: Array[Control] = []
	cells.resize(rows * 2)
	for i in _vitals.size():
		var spec: Dictionary = _vitals[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.tooltip_text = "%s · no data yet" % String(spec["label"])
		_rows.append(row)
		row.add_child(_make_icon(spec["icon"]))

		# The icon names the meter; the row's tooltip spells it out, which keeps the
		# bar narrow enough for the smallest logical width GameSettings allows.
		var meter := PipMeter.new()
		meter.value = 0.0
		meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(meter)
		_meters.append(meter)
		cells[(i % rows) * 2 + int(i / rows)] = row
	for cell in cells:
		if cell == null:
			cell = Control.new()
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(cell)

	var divider := ColorRect.new()
	divider.color = Tokens.LINE
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(Tokens.STATUS_BORDER, 36)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(divider)

	# Treasury on top, date and time on one line beneath it.
	var status := VBoxContainer.new()
	status.add_theme_constant_override("separation", 0)
	status.mouse_filter = Control.MOUSE_FILTER_PASS
	status.tooltip_text = "Treasury"
	status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(status)

	var money_row := HBoxContainer.new()
	money_row.add_theme_constant_override("separation", 8)
	money_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(money_row)

	_treasury = Label.new()
	_treasury.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_treasury.theme_type_variation = &"NumericStrong"
	money_row.add_child(_treasury)

	_delta = Label.new()
	_delta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_delta.theme_type_variation = &"NumericLabel"
	_delta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	money_row.add_child(_delta)

	var clock_row := HBoxContainer.new()
	clock_row.add_theme_constant_override("separation", 8)
	clock_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(clock_row)

	_date = Label.new()
	_date.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_date.text = "Jan 1, Year 1"
	_date.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_date.add_theme_color_override("font_color", Tokens.TEXT_900)
	_date.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	clock_row.add_child(_date)

	_time = Label.new()
	_time.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_time.text = "Day 1 · 00:00"
	_time.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_time.add_theme_color_override("font_color", Tokens.TEXT_500)
	_time.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	clock_row.add_child(_time)


func _make_icon(icon_name: StringName) -> TextureRect:
	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = Icons.get_icon(icon_name)
	# EXPAND_IGNORE_SIZE keeps the 48 px SVG from becoming a 48 px row height.
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(14, 14)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var material := ShaderMaterial.new()
	material.shader = ICON_TINT
	material.set_shader_parameter("tint", Tokens.INK_700)
	icon.material = material
	return icon


func _flow_color(flow_cents: int) -> Color:
	if flow_cents > 0:
		return Tokens.GREEN_500
	if flow_cents < 0:
		return Tokens.RED_500
	return Tokens.TEXT_500


func _on_funds_changed(_balance_cents: int, _delta_cents: int) -> void:
	refresh()


func _on_hour_changed(hour: int, day: int, month: int, year: int) -> void:
	if _date == null:
		return
	_date.text = format_date(month, day, year)
	_time.text = format_time(hour, GameClock.get_minute(), day_number(day, month, year))
