class_name MonthlyReportCard
extends GlassPanel
## The municipal budget surface: the "Monthly Financial Report" card.
##
## It renders one report object in the shape EconomyService publishes: a title and
## month label, a REVENUE section, an EXPENSES section, a Net total and the treasury
## before and after. Every row is label + formatted cents; the card never computes a
## total of its own, so a wrong number is visible in the report, not hidden here.
##
## While the treasury is insolvent the card adds a banner and one button per loan
## offer. The card connects to EconomyService.insolvency_started and opens itself,
## so the soft fail is a loop the player can act on, never a dead end. A button
## emits EventBus.action_requested("economy_loan_<n>"); the economy service answers
## and the card rereads the service, then centres itself again.
##
## ui/ may read services through ServiceLocator and core, never systems scripts
## (skills/01 §1): the card holds the report as a plain Dictionary and calls the
## service duck-typed.
##
## Mounting: CR-042 asks lane H to mount the scene once, in the HUD's top-level
## band below the modal shade. That is all: the card centres itself on its host's
## rect on every open (and after a loan refresh), and answers the manual
## EventBus.action_requested(&"economy_report") action.

const SERVICE_KEY := &"economy"
const TITLE := "Monthly Financial Report"
const OPEN_ACTION := &"economy_report"
const LOAN_ACTION_PREFIX := "economy_loan_"
const MIN_WIDTH := 340.0
const SCREEN_MARGIN := 24.0
const TONE_GOOD := Tokens.GREEN_500
const TONE_BAD := Tokens.RED_500
## Secondary text on the pearl glass. TEXT_500 measures about 2.3:1 on the bright
## glass FU5 sampled (162,177,158) — under the 4.5:1 body-text floor (FU5/F6). Two
## existing ink tokens replace it, chosen by type size, and no token is edited:
##   TEXT_SECONDARY  the 12 px rows (TEXT_900 next to them), about 4.5:1 there;
##   TEXT_SMALL      anything under 12 px — anti-aliased 10 px caps never reach the
##                   full ink (FU5's capture measured the header at 3.55:1 while its
##                   colour measured 4.5:1), so small type takes the darker INK_800.
const TEXT_SECONDARY := Tokens.INK_700
const TEXT_SMALL := Tokens.INK_800

var _report: Dictionary = {}
var _built := false
## The economy service the card is listening to; rebound on every open, because a
## HUD may mount the card before the lane root has registered.
var _service: Object = null
var _title: Label = null
var _subtitle: Label = null
var _revenue_box: VBoxContainer = null
var _expense_box: VBoxContainer = null
var _revenue_header: Label = null
var _expense_header: Label = null
var _net_value: Label = null
var _treasury_value: Label = null
var _banner: Label = null
var _loan_box: HBoxContainer = null
var _revenue_rows := 0
var _expense_rows := 0


func _enter_tree() -> void:
	# A card mounted outside the HUD still resolves PillButton/NumericLabel.
	theme = ThemeBuilder.build()


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_LG)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_ensure_built()
	visible = false
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)
	_bind_service()


func _exit_tree() -> void:
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	if _service != null and is_instance_valid(_service) \
			and _service.has_signal(&"insolvency_started") \
			and _service.is_connected(&"insolvency_started", _on_insolvency_started):
		_service.disconnect(&"insolvency_started", _on_insolvency_started)
	_service = null


# --- public surface ---------------------------------------------------------

func show_report(report: Dictionary) -> void:
	_ensure_built()
	_bind_service()
	_report = report.duplicate(true)
	_render()
	visible = true
	reset_size()
	# reset_size() drops the laid-out rect, so every open (a loan refresh included)
	# centres again instead of leaving the card at its old offset. A Control host
	# (the HUD) is the card's rect; a bare harness with no Control parent centres
	# in the viewport.
	layout_centred(_centre_area())


func hide_card() -> void:
	visible = false


func is_showing() -> bool:
	return visible


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_net_text() -> String:
	return _net_value.text if _net_value != null else ""


func get_treasury_text() -> String:
	return _treasury_value.text if _treasury_value != null else ""


func get_revenue_row_count() -> int:
	return _revenue_rows


func get_expense_row_count() -> int:
	return _expense_rows


func get_loan_button_count() -> int:
	return _loan_box.get_child_count() if _loan_box != null else 0


func get_report() -> Dictionary:
	return _report.duplicate(true)


## Every label the card draws as secondary text: the month subtitle, the two section
## headers and the empty-state lines. The contrast test reads the labels the card
## really rendered, not a copy of the constant (FX2/F6).
func get_secondary_labels() -> Array[Label]:
	var labels: Array[Label] = []
	if _subtitle != null:
		labels.append(_subtitle)
	if _revenue_header != null:
		labels.append(_revenue_header)
	if _expense_header != null:
		labels.append(_expense_header)
	for box in [_revenue_box, _expense_box]:
		var column := box as VBoxContainer
		if column == null:
			continue
		for child in column.get_children():
			var label := child as Label
			if label != null:
				labels.append(label)
	return labels


## The rect to centre in: the Control that hosts the card (the HUD), or the
## viewport when nothing but a Window hosts it.
func _centre_area() -> Vector2:
	var host := get_parent()
	if host is Control:
		var rect := (host as Control).size
		if rect.x > 0.0 and rect.y > 0.0:
			return rect
	return get_viewport_rect().size


## Centre the card in the given rect, fully on screen.
func layout_centred(viewport: Vector2) -> void:
	if not visible or viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	var minimum := get_combined_minimum_size()
	var card_size := Vector2(maxf(minimum.x, MIN_WIDTH), maxf(minimum.y, 1.0))
	card_size.x = minf(card_size.x, maxf(viewport.x - SCREEN_MARGIN * 2.0, MIN_WIDTH))
	card_size.y = minf(card_size.y, maxf(viewport.y - SCREEN_MARGIN * 2.0, 1.0))
	size = card_size
	position = ((viewport - card_size) * 0.5).floor()


# --- build ------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 5)
	margin.add_child(column)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 10)
	column.add_child(head)

	var titles := VBoxContainer.new()
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)

	_title = Label.new()
	_title.text = TITLE
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_font_size_override("font_size", Tokens.FS_HEAD)
	_title.add_theme_color_override("font_color", Tokens.TEXT_900)
	titles.add_child(_title)

	_subtitle = Label.new()
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_subtitle.add_theme_color_override("font_color", TEXT_SMALL)
	titles.add_child(_subtitle)

	var close := Button.new()
	close.text = "Close"
	close.theme_type_variation = &"PillButton"
	close.focus_mode = Control.FOCUS_NONE
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(hide_card)
	head.add_child(close)

	_banner = Label.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.visible = false
	_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner.custom_minimum_size = Vector2(MIN_WIDTH - 32.0, 0)
	_banner.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_banner.add_theme_color_override("font_color", TONE_BAD)
	column.add_child(_banner)

	_revenue_header = _section_header("REVENUE")
	column.add_child(_revenue_header)
	_revenue_box = _new_box()
	column.add_child(_revenue_box)

	_expense_header = _section_header("EXPENSES")
	column.add_child(_expense_header)
	_expense_box = _new_box()
	column.add_child(_expense_box)

	column.add_child(_divider())

	var net_row := HBoxContainer.new()
	net_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(net_row)
	var net_label := Label.new()
	net_label.text = "Net"
	net_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	net_label.theme_type_variation = &"TrackedLabel"
	net_row.add_child(net_label)
	net_row.add_child(_spacer())
	_net_value = Label.new()
	_net_value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_net_value.theme_type_variation = &"NumericStrong"
	net_row.add_child(_net_value)

	var treasury_row := HBoxContainer.new()
	treasury_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(treasury_row)
	var treasury_label := Label.new()
	treasury_label.text = "Treasury"
	treasury_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	treasury_label.theme_type_variation = &"TrackedLabel"
	treasury_row.add_child(treasury_label)
	treasury_row.add_child(_spacer())
	_treasury_value = Label.new()
	_treasury_value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_treasury_value.theme_type_variation = &"NumericLabel"
	treasury_row.add_child(_treasury_value)

	_loan_box = HBoxContainer.new()
	_loan_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loan_box.add_theme_constant_override("separation", 4)
	_loan_box.visible = false
	column.add_child(_loan_box)


func _section_header(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.theme_type_variation = &"TrackedLabel"
	# TrackedLabel is 10 px caps and reaches only ~80 % of its ink as rendered; one
	# step up in size and the darker small-type ink keep the header legible (F6).
	label.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	label.add_theme_color_override("font_color", TEXT_SMALL)
	return label


func _new_box() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 1)
	return box


func _divider() -> ColorRect:
	var line := ColorRect.new()
	line.color = Tokens.LINE
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.custom_minimum_size = Vector2(0, 1)
	return line


func _spacer() -> Control:
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spacer


# --- render -----------------------------------------------------------------

func _render() -> void:
	var label := String(_report.get("label", ""))
	_subtitle.text = label if not label.is_empty() else "Budget"
	if bool(_report.get("partial", false)):
		_subtitle.text = "%s · month in progress" % _subtitle.text

	_revenue_rows = _fill_rows(_revenue_box, _report.get("revenue_lines", []), "No revenue yet")
	_expense_rows = _fill_rows(_expense_box, _report.get("expense_lines", []), "No expenses yet")
	_revenue_header.text = "REVENUE · %s" % _money(int(_report.get("revenue_cents", 0)))
	_expense_header.text = "EXPENSES · %s" % _money(int(_report.get("expense_cents", 0)))

	var net := int(_report.get("net_cents", 0))
	_net_value.text = _money(net)
	_net_value.add_theme_color_override("font_color", TONE_GOOD if net >= 0 else TONE_BAD)

	var opening := int(_report.get("opening_balance_cents", 0))
	var closing := int(_report.get("closing_balance_cents", 0))
	_treasury_value.text = "%s → %s" % [_money(opening), _money(closing)]
	_treasury_value.add_theme_color_override(
		"font_color", TONE_BAD if closing < 0 else Tokens.TEXT_900
	)

	var insolvent := bool(_report.get("insolvent", false))
	var deficit_days := int(_report.get("deficit_days", 0))
	_banner.visible = insolvent
	if insolvent:
		# No "services degrade" claim: nothing consumes service_level yet (CR-043),
		# so the card states only what the player can act on.
		_banner.text = (
			"TREASURY IN DEFICIT — the treasury has been in deficit for %d days. "
			+ "Take a loan to clear it."
		) % deficit_days
	_rebuild_loans(insolvent)


func _fill_rows(box: VBoxContainer, rows: Variant, empty_text: String) -> int:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	var count := 0
	if rows is Array:
		for raw in rows:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var cents := int(row.get("cents", 0))
			box.add_child(_line_row(String(row.get("label", "")), cents, false))
			count += 1
	if count == 0:
		var empty := Label.new()
		empty.text = empty_text
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		empty.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		empty.add_theme_color_override("font_color", TEXT_SECONDARY)
		box.add_child(empty)
	return count


func _line_row(label_text: String, cents: int, emphasize: bool) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = label_text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	label.add_theme_color_override("font_color", TEXT_SECONDARY)
	line.add_child(label)
	var value := Label.new()
	value.text = _money(cents)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value.theme_type_variation = &"NumericStrong" if emphasize else &"NumericLabel"
	value.add_theme_color_override("font_color", Tokens.TEXT_900)
	line.add_child(value)
	return line


func _rebuild_loans(insolvent: bool) -> void:
	if _loan_box == null:
		return
	for child in _loan_box.get_children():
		_loan_box.remove_child(child)
		child.queue_free()
	_loan_box.visible = insolvent
	if not insolvent:
		return
	var service := ServiceLocator.get_service(SERVICE_KEY)
	if service == null or not service.has_method("get_loan_options"):
		return
	var offers: Variant = service.call("get_loan_options")
	if not (offers is Array):
		return
	for index in (offers as Array).size():
		var offer: Dictionary = (offers as Array)[index]
		var button := Button.new()
		button.text = "%s %s" % [
			String(offer.get("label", "Loan")),
			_money(int(offer.get("principal_cents", 0))),
		]
		button.theme_type_variation = &"PillButton"
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = "Repay %s" % _money(int(offer.get("repay_total_cents", 0)))
		button.pressed.connect(_on_loan_pressed.bind(index))
		_loan_box.add_child(button)


func _on_loan_pressed(index: int) -> void:
	EventBus.action_requested.emit(StringName(LOAN_ACTION_PREFIX + str(index)), null)
	_refresh_from_service.call_deferred()


func _refresh_from_service() -> void:
	var service := ServiceLocator.get_service(SERVICE_KEY)
	if service == null or not service.has_method("get_current_report"):
		return
	if visible:
		show_report(service.call("get_current_report") as Dictionary)


## Listen to the service that owns the soft fail, so the loan offer opens without
## any HUD wiring (CR-042). Safe to call more than once.
func _bind_service() -> void:
	if _service != null and is_instance_valid(_service):
		return
	_service = ServiceLocator.get_service(SERVICE_KEY)
	if _service == null:
		return
	if _service.has_signal(&"insolvency_started") \
			and not _service.is_connected(&"insolvency_started", _on_insolvency_started):
		_service.connect(&"insolvency_started", _on_insolvency_started)


func _on_insolvency_started(report: Dictionary) -> void:
	show_report(report)


func _on_action_requested(action_id: StringName, _target: Object) -> void:
	if action_id != OPEN_ACTION:
		return
	_bind_service()
	var service := ServiceLocator.get_service(SERVICE_KEY)
	if service != null and service.has_method("get_last_report"):
		show_report(service.call("get_last_report") as Dictionary)
		return
	if not _report.is_empty():
		show_report(_report)


static func _money(cents: int) -> String:
	return HudFormat.format_money(cents)
