class_name VitalsModule
extends HBoxContainer
## Five pip meters plus the treasury / delta / date / time status block.
##
## GameState has no vitals fields yet (core/ is frozen to the integrator), so the
## five values are documented P0.4 stubs exposed through set_vitals(). Treasury and
## clock are real: EconomyManager and GameClock already own that state (skill 07 §6).

const STUB_VALUES := [0.82, 0.76, 0.64, 0.71, 0.90]
const MONTHS := [
	"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
]
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const DAYS_PER_MONTH := 30
## The mock labels the cash-flow delta "/mo" and GameClock months are 30 days.
const HOURS_PER_MONTH := 720

var _vitals: Array[Dictionary] = [
	{"label": "Happy", "icon": &"ti-mood-smile"},
	{"label": "Safety", "icon": &"ti-shield-check"},
	{"label": "School", "icon": &"ti-school"},
	{"label": "Green", "icon": &"ti-leaf"},
	{"label": "Water", "icon": &"ti-droplet"},
]
var _meters: Array[PipMeter] = []
var _treasury: Label = null
var _delta: Label = null
var _date: Label = null
var _time: Label = null


func _ready() -> void:
	add_theme_constant_override("separation", Tokens.STATUS_GAP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_build()
	EventBus.funds_changed.connect(_on_funds_changed)
	EventBus.hour_changed.connect(_on_hour_changed)
	refresh()


func refresh() -> void:
	if _treasury == null:
		return
	_treasury.text = HudFormat.format_money(EconomyManager.get_balance_cents())
	# P0.4 chrome: the only cashflow the core owns is hourly, so project it across
	# a 30-day month to match the mock's /mo label. P5.2 replaces this with the
	# real monthly rollup (taxes, maintenance, tariffs).
	var monthly := EconomyManager.get_hourly_cashflow_cents() * HOURS_PER_MONTH
	_delta.text = HudFormat.format_delta(monthly)
	_delta.add_theme_color_override("font_color", _flow_color(monthly))
	_date.text = format_date(GameClock.get_month(), GameClock.get_day(), GameClock.get_year())
	_time.text = format_time(GameClock.get_hour(), GameClock.get_minute(), GameClock.get_day_index() + 1)


## P0.4 stub values; P4.x replaces these with parcel rollups.
func set_vitals(values: Array) -> void:
	for i in mini(values.size(), _meters.size()):
		_meters[i].value = float(values[i])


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


func format_time(hour: int, minute: int, day_number: int) -> String:
	return "Day %d · %02d:%02d" % [day_number, hour, minute]


func _build() -> void:
	if not _meters.is_empty():
		return

	var columns := VBoxContainer.new()
	columns.add_theme_constant_override("separation", 0)
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(columns)

	for i in _vitals.size():
		var spec: Dictionary = _vitals[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		columns.add_child(row)
		row.add_child(_make_icon(spec["icon"]))

		var label := Label.new()
		label.text = String(spec["label"])
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.custom_minimum_size.x = Tokens.PIP_LABEL_WIDTH
		# Inter keeps the five rows inside the mock's 76 px module; Fredoka's
		# line height is taller than the pip row can afford.
		var numeric_font := get_theme_font("font", "NumericLabel")
		if numeric_font != null:
			label.add_theme_font_override("font", numeric_font)
		label.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
		label.add_theme_color_override("font_color", Tokens.TEXT_500)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(label)

		var meter := PipMeter.new()
		meter.value = float(STUB_VALUES[i])
		meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(meter)
		_meters.append(meter)

	var divider := ColorRect.new()
	divider.color = Tokens.LINE
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(Tokens.STATUS_BORDER, 56)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(divider)

	# 1 px rule, 14 px padding-left, 20 px gap: the mock's status module.
	var status_margin := MarginContainer.new()
	status_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_margin.add_theme_constant_override("margin_left", Tokens.STATUS_PADDING_LEFT)
	status_margin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(status_margin)

	var status := VBoxContainer.new()
	status.add_theme_constant_override("separation", 1)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_margin.add_child(status)

	var caption := Label.new()
	caption.text = "TREASURY"
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.theme_type_variation = &"TrackedLabel"
	status.add_child(caption)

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

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.custom_minimum_size = Vector2(0, 2)
	status.add_child(spacer)

	_date = Label.new()
	_date.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_date.text = "Jan 1, Year 1"
	_date.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_date.add_theme_color_override("font_color", Tokens.TEXT_900)
	status.add_child(_date)

	_time = Label.new()
	_time.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_time.text = "Day 1 · 00:00"
	_time.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_time.add_theme_color_override("font_color", Tokens.TEXT_500)
	status.add_child(_time)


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
	_time.text = format_time(hour, GameClock.get_minute(), (month - 1) * DAYS_PER_MONTH + day)
