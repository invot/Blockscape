extends PanelContainer
## A card on the builder's right side: a fixed head, a middle that scrolls when
## the screen is short, and a fixed foot.

const WIDTH := 260.0

## `make_button.call(text, tip, pressed, icon)` and `request.call(action, payload)`.
var make_button: Callable
var request: Callable
var preview := Callable()
var clear_preview := Callable()

var head: VBoxContainer = null
var scroll: ScrollContainer = null
var pages: VBoxContainer = null
var foot: VBoxContainer = null
var _fit_queued := false


func build_frame() -> void:
	theme_type_variation = &"CardPanel"
	visible = false
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	add_child(outer)
	head = _column(outer)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	pages = _column(scroll)
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages.custom_minimum_size.x = WIDTH
	pages.minimum_size_changed.connect(fit_later)
	foot = _column(outer)


## As tall as what it holds; past the room on screen the middle scrolls.
func fit(room: float) -> void:
	scroll.custom_minimum_size.y = 0.0
	var chrome := get_combined_minimum_size().y
	scroll.custom_minimum_size.y = clampf(pages.get_combined_minimum_size().y, 0.0, maxf(0.0, room - chrome))
	size = Vector2(size.x, 0.0)


func fit_later() -> void:
	if not _fit_queued and is_inside_tree():
		_fit_queued = true
		# A method, not a lambda: a panel freed first drops the call quietly.
		_fit_now.call_deferred()


func _fit_now() -> void:
	_fit_queued = false
	fit(float(get_meta("room", 600.0)))


func send(action: StringName, payload: Dictionary = {}) -> void:
	request.call(action, payload)


func _column(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	parent.add_child(box)
	return box


func _flow(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	parent.add_child(row)
	return row


func _small(parent: Control, text: String, tip: String, pressed: Callable, icon: String = "") -> Button:
	var button: Button = make_button.call(text, tip, pressed, icon)
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	parent.add_child(button)
	return button


func _note(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"NumericLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = WIDTH
	label.text = text
	parent.add_child(label)
	return label


func _overline(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"TrackedLabel"
	label.text = text
	parent.add_child(label)
	return label


static func clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
