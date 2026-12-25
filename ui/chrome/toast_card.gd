class_name ToastCard
extends GlassPanel
## One notice card (UX1.3, closes F9). Severity tones follow the frozen contract
## (skills/01 §3): 0 info, 1 warning, 2 error. A higher value clamps to error.
## Lifetime: info 5 s, warning 8 s, error sticky until dismissed; notice["sticky"]
## overrides the default. Hovering pauses the timer, and leaving resumes the
## remaining time. ToastStack drives expiry, merge and pause through advance_time()
## and set_hovered() so they are testable headless.
##
## Controls: a close × on every card, Undo when notice.undo is true and
## CommandStack.can_undo(), and Show me when notice.focus is a Vector3. Buttons use
## the pearl-glass PillButton style and meet MIN_HIT.

signal dismissed(card: ToastCard)
signal undo_requested(card: ToastCard)
signal show_me_requested(focus: Vector3)

const INFO_LIFETIME := 5.0
const WARNING_LIFETIME := 8.0
## An error is sticky by default; notice["sticky"] = false gives it the longest
## finite lifetime (8 s).
const ERROR_LIFETIME := 8.0
const LIFETIMES := [INFO_LIFETIME, WARNING_LIFETIME, ERROR_LIFETIME]
const TONE_COLORS := [Tokens.BLUE_500, Tokens.GOLD_500, Tokens.RED_500]
## Distinct silhouettes per severity (info circle, warning traffic cone, error ×) so
## severity never relies on colour alone. Every name is a real file in assets/icons/tabler/.
const TONE_ICONS := [&"ti-info-circle", &"ti-traffic-cone", &"ti-x"]
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
## The HUD's minimum button hit size: Tokens.TOP_BUTTON, the top-strip buttons.
const MIN_HIT := float(Tokens.HIT_SIZE)
const ICON_SIZE := 16.0
const WARNING_ICON_SIZE := 24.0
const WARNING_INK := Color("593600")
const CARD_RADIUS := 6
const MARGIN_LEFT := 12.0
const MARGIN_RIGHT := 12.0
const MARGIN_V := 8.0
const ROW_GAP := 8.0
const CONTENT_GAP := 4.0
## Fixed space around the message, excluding the variable-width severity icon.
const LABEL_CHROME := MARGIN_LEFT + ROW_GAP + ROW_GAP + MIN_HIT + MARGIN_RIGHT

var severity := 0
## Stack clock (seconds) of this card's last creation or merge.
var event_clock := 0.0

var _message := ""
var _max_width := float(Tokens.TOAST_WIDTH)
var _lifetime := INFO_LIFETIME
var _remaining := INFO_LIFETIME
var _sticky := false
var _hovered := false
var _count := 1
var _undo_requested := false
var _has_focus := false
var _focus := Vector3.ZERO
var _label: Label = null
var _count_label: Label = null
var _icon: TextureRect = null
var _warning_backing: Panel = null
var _icon_material: ShaderMaterial = null
var _content: VBoxContainer = null
var _actions: HBoxContainer = null
var _undo_button: Button = null
var _show_button: Button = null
var _close_button: IconButton = null
## Card height measured for the capped width; stable before the card is laid out.
var _measured_height := 0.0
## Wrapped message metrics: target label width and whether the message wraps.
var _label_width := 0.0
var _label_wraps := false


func _ready() -> void:
	super._ready()
	# Keep the curve inside the padding even when the message wraps.
	set_corner_radius(CARD_RADIUS)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	# IconButton._ready() resets its minimum size to 30; keep the card's hit size.
	if _close_button != null:
		_close_button.custom_minimum_size = Vector2(MIN_HIT, MIN_HIT)
	_apply()


## Plain severity + message, kept for callers that predate notices.
func setup(p_severity: int, message: String) -> void:
	setup_notice({"text": message, "severity": p_severity})


## Build the card from a PLAN §3.1 notice dictionary.
func setup_notice(notice: Dictionary) -> void:
	severity = clampi(int(notice.get("severity", 0)), 0, 2)
	_message = str(notice.get("text", ""))
	_sticky = bool(notice.get("sticky", severity == 2))
	_undo_requested = bool(notice.get("undo", false))
	var focus_value: Variant = notice.get("focus", null)
	_has_focus = focus_value is Vector3
	_focus = focus_value if _has_focus else Vector3.ZERO
	_lifetime = lifetime_for(severity)
	_remaining = _lifetime
	_count = 1
	_hovered = false
	_build()
	_apply()


static func lifetime_for(p_severity: int) -> float:
	return float(LIFETIMES[clampi(p_severity, 0, 2)])


## A repeated notice within the merge window bumps the count and restarts the timer.
func merge_repeat() -> void:
	_count += 1
	if not _sticky:
		_remaining = _lifetime
	_apply_count()
	_layout_label()


## Cap the whole card at `pixels` (never wider than Tokens.TOAST_WIDTH).
func set_max_width(pixels: float) -> void:
	_max_width = minf(pixels, float(Tokens.TOAST_WIDTH)) if pixels > 0.0 else float(Tokens.TOAST_WIDTH)
	if _label != null:
		_apply()


## Hover pause hook. While hovered, advance_time() leaves the remaining time alone.
func set_hovered(value: bool) -> void:
	_hovered = value


func is_hovered() -> bool:
	return _hovered


## True when the timer would expire on this tick. Hovered and sticky cards never do.
func advance_time(delta: float) -> bool:
	if _sticky or _hovered:
		return false
	_remaining -= delta
	return _remaining <= 0.0


func get_message() -> String:
	return _message


func get_remaining() -> float:
	return _remaining


func get_lifetime() -> float:
	return _lifetime


func is_sticky() -> bool:
	return _sticky


func get_count() -> int:
	return _count


func get_count_text() -> String:
	return "×%d" % _count


func wants_undo() -> bool:
	return _undo_requested


func has_focus_point() -> bool:
	return _has_focus


func get_focus() -> Vector3:
	return _focus


func get_tone_color() -> Color:
	return TONE_COLORS[severity]


func get_tone_icon() -> StringName:
	return TONE_ICONS[severity]


func get_icon_rect() -> TextureRect:
	return _icon


## True once the card has been laid out at its column width. A wrapped Label needs
## its target width before its minimum height is stable; the first container pass
## can leave it at width 1 with a huge temporary height.
func is_layout_settled() -> bool:
	if not is_inside_tree() or _label == null:
		return false
	if not _label_wraps:
		return true
	if _label.size.x < _label_width - 0.5:
		return false
	return _label.get_combined_minimum_size().y <= _measured_height + 0.5


## Height the card needs, valid before layout as well as after. Godot sizes an
## autowrapped Label at width 0 until the first layout pass, which reports a huge
## minimum height; before layout this returns the height measured for the capped
## width, so the stack never evicts a wrapped card for that temporary value.
func measured_height() -> float:
	if is_layout_settled():
		return get_combined_minimum_size().y
	return _measured_height


func get_close_button() -> IconButton:
	return _close_button


func get_undo_button() -> Button:
	return _undo_button


func get_show_me_button() -> Button:
	return _show_button


func get_count_label() -> Label:
	return _count_label


## Re-evaluate the Undo visibility against the live CommandStack.
func refresh_actions() -> void:
	if _undo_button == null:
		return
	_undo_button.visible = _undo_requested and CommandStack.can_undo()
	_show_button.visible = _has_focus
	_actions.visible = _undo_button.visible or _show_button.visible


func _build() -> void:
	if _label != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", int(MARGIN_LEFT))
	margin.add_theme_constant_override("margin_right", int(MARGIN_RIGHT))
	margin.add_theme_constant_override("margin_top", int(MARGIN_V))
	margin.add_theme_constant_override("margin_bottom", int(MARGIN_V))
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", int(ROW_GAP))
	margin.add_child(row)

	_icon = TextureRect.new()
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = ICON_TINT
	_icon.material = _icon_material
	row.add_child(_icon)

	# Keep the warning legible over both grass and roads behind the glass.
	_warning_backing = Panel.new()
	_warning_backing.name = "WarningBacking"
	_warning_backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warning_backing.show_behind_parent = true
	var backing := StyleBoxFlat.new()
	backing.bg_color = Tokens.GOLD_100
	backing.set_corner_radius_all(CARD_RADIUS)
	_warning_backing.add_theme_stylebox_override("panel", backing)
	_icon.add_child(_warning_backing)
	_warning_backing.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_content = VBoxContainer.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_content.add_theme_constant_override("separation", int(CONTENT_GAP))
	row.add_child(_content)

	var message_row := HBoxContainer.new()
	message_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	message_row.add_theme_constant_override("separation", 6)
	_content.add_child(message_row)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_label.add_theme_color_override("font_color", Tokens.TEXT_900)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	message_row.add_child(_label)

	_count_label = Label.new()
	_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_label.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_count_label.add_theme_color_override("font_color", Tokens.TEXT_500)
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_count_label.visible = false
	message_row.add_child(_count_label)

	_actions = HBoxContainer.new()
	_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions.add_theme_constant_override("separation", 6)
	_actions.visible = false
	_content.add_child(_actions)

	_undo_button = _action_button("Undo", "Undo the last change")
	_undo_button.name = "Undo"
	_undo_button.pressed.connect(_on_undo_pressed)
	_actions.add_child(_undo_button)
	_show_button = _action_button("Show me", "Frame where this happened")
	_show_button.name = "ShowMe"
	_show_button.pressed.connect(_on_show_me_pressed)
	_actions.add_child(_show_button)

	_close_button = IconButton.new()
	_close_button.name = "Close"
	_close_button.custom_minimum_size = Vector2(MIN_HIT, MIN_HIT)
	_close_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(_close_button)
	_close_button.setup(&"ti-x", "Dismiss", 14.0)
	_close_button.pressed.connect(_on_close_pressed)

	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	for button in [_undo_button, _show_button, _close_button]:
		button.mouse_entered.connect(_on_mouse_entered)
		button.mouse_exited.connect(_on_mouse_exited)


func _action_button(text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_NONE
	button.tooltip_text = tooltip
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(0.0, MIN_HIT)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return button


func _apply() -> void:
	if _label == null:
		return
	_label.text = _message
	_label.tooltip_text = _message
	_icon.texture = Icons.get_icon(TONE_ICONS[severity])
	var warning := severity == 1
	_warning_backing.visible = warning
	_icon.custom_minimum_size = Vector2.ONE * (WARNING_ICON_SIZE if warning else ICON_SIZE)
	_icon_material.set_shader_parameter("tint", WARNING_INK if warning else TONE_COLORS[severity])
	_apply_count()
	refresh_actions()
	_layout_label()


func _apply_count() -> void:
	if _count_label == null:
		return
	_count_label.text = get_count_text()
	_count_label.visible = _count > 1


func _on_close_pressed() -> void:
	dismissed.emit(self)


func _on_undo_pressed() -> void:
	undo_requested.emit(self)


func _on_show_me_pressed() -> void:
	show_me_requested.emit(_focus)


func _on_mouse_entered() -> void:
	set_hovered(true)


func _on_mouse_exited() -> void:
	# Moving from the card body onto one of its buttons fires mouse_exited on the
	# card; ask the pointer where it is on the next idle instead of guessing.
	call_deferred("_refresh_hover_from_pointer")


func _refresh_hover_from_pointer() -> void:
	if not is_inside_tree():
		return
	set_hovered(get_global_rect().has_point(get_global_mouse_position()))


## Short messages stay a compact one-line card; long ones wrap inside the cap.
func _layout_label() -> void:
	var chrome := LABEL_CHROME + _icon.custom_minimum_size.x
	var max_label := maxf(_max_width - chrome, 1.0)
	var font := _label.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	var one_line := ceilf(font.get_string_size(_message, HORIZONTAL_ALIGNMENT_LEFT, -1, Tokens.FS_CAPTION).x) + 2.0
	var count_width := 0.0
	if _count > 1:
		count_width = ceilf(font.get_string_size(get_count_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, Tokens.FS_MICRO).x) + 6.0
	var room := maxf(max_label - count_width, 1.0)
	var label_width := minf(one_line, room)
	var label_height := 0.0
	if one_line > room:
		_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_label_wraps = true
		var wrapped := font.get_multiline_string_size(
			_message, HORIZONTAL_ALIGNMENT_LEFT, label_width, Tokens.FS_CAPTION
		)
		label_height = ceilf(wrapped.y) + 4.0
	else:
		_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		_label_wraps = false
	_label_width = label_width
	_label.custom_minimum_size = Vector2(0.0, label_height)
	var width := label_width + count_width + chrome
	custom_minimum_size.x = ceilf(minf(width, _max_width))
	_measured_height = _measure_height(label_height)


## Card height from the measured parts: margins, the message row and the action
## row when it is shown.
func _measure_height(p_wrapped_label_height: float) -> float:
	if _label == null:
		return 0.0
	var message_height := p_wrapped_label_height
	if message_height <= 0.0:
		message_height = _label.get_combined_minimum_size().y
	if _count > 1 and _count_label != null and _count_label.visible:
		message_height = maxf(message_height, _count_label.get_combined_minimum_size().y)
	var content_height := message_height
	if _actions != null and _actions.visible:
		content_height += CONTENT_GAP + MIN_HIT
	var row_height := maxf(maxf(content_height, _icon.custom_minimum_size.y), MIN_HIT)
	return ceilf(row_height + float(MARGIN_V) * 2.0)
