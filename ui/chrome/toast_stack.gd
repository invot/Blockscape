class_name ToastStack
extends Control
## Right-edge toast column (HUD v2 §1): newest at the bottom, stacking upward from
## just above the bottom panel's right block. 3 max, 4 s lifetime, severity tones from EventBus.toast
## (0 info, 1 warn, 2 error — skills/01 §3).
## Time is advanced through advance_time() so the cap and expiry are testable headless.

const MAX_TOASTS := 3

var _column: VBoxContainer = null
var _cards: Array[ToastCard] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	EventBus.toast.connect(push_toast)
	# Minimal notice bridge (PLAN §3.1): UX1.3 replaces it with the full card.
	if not EventBus.notice_posted.is_connected(_on_notice_posted):
		EventBus.notice_posted.connect(_on_notice_posted)


func _on_notice_posted(notice: Dictionary) -> void:
	push_toast(int(notice.get("severity", 0)), str(notice.get("text", "")))


func _process(delta: float) -> void:
	advance_time(delta)


func push_toast(severity: int, message: String) -> void:
	if _column == null:
		return
	var card := ToastCard.new()
	var cap := float(Tokens.TOAST_WIDTH)
	if size.x > 0.0:
		cap = minf(cap, size.x)
	card.set_max_width(cap)
	card.setup(severity, message)
	card.size_flags_horizontal = Control.SIZE_SHRINK_END
	_column.add_child(card)
	_cards.append(card)
	while _cards.size() > MAX_TOASTS:
		var oldest: ToastCard = _cards.pop_front()
		oldest.free()
	fit()
	call_deferred("fit")


func advance_time(delta: float) -> void:
	for i in range(_cards.size() - 1, -1, -1):
		if _cards[i].advance_time(delta):
			_cards[i].free()
			_cards.remove_at(i)
	fit()


func clear() -> void:
	for card in _cards:
		card.free()
	_cards.clear()
	fit()


func get_toast_count() -> int:
	return _cards.size()


func get_messages() -> Array[String]:
	var messages: Array[String] = []
	for card in _cards:
		messages.append(card.get_message())
	return messages


func get_cards() -> Array[ToastCard]:
	return _cards


func get_column() -> VBoxContainer:
	return _column


func _build() -> void:
	if _column != null:
		return
	_column = VBoxContainer.new()
	_column.name = "Column"
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override("separation", 8)
	add_child(_column)
	fit()


## The stack is not a container, so it grows itself when the column changes.
## The column is deliberately unanchored: setting an anchored Control's size
## would be undone by the anchor layout on the next parent resize.
func fit() -> void:
	if _column == null:
		return
	var height := _column.get_combined_minimum_size().y
	var width := size.x
	if width > float(Tokens.TOAST_WIDTH):
		width = float(Tokens.TOAST_WIDTH)
	_column.position = Vector2.ZERO
	if _column.size != Vector2(width, height):
		_column.size = Vector2(width, height)
	if size.y != height:
		size.y = height
