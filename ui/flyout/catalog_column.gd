class_name CatalogColumn
extends ScrollContainer
## Two rows of categories with one selection. A disabled entry still
## selects (so the item area can say why) but reads dimmed and carries its reason as the
## tooltip. The drawer uses two (categories, sub-categories); the planner reuses it.

signal entry_selected(index: int, id: StringName)

const ROW_H := Tokens.HIT_SIZE
const ROW_GAP := Tokens.CONTENT_GAP
const WIDTH := 84
## Side margins of a row (2 each) plus room for the font's overhang.
const LABEL_MARGIN := 10
const DISABLED_ALPHA := 0.45

var _entries: Array[Dictionary] = []
var _selected := -1
var _icons_only := false
var _list: GridContainer = null
var _host: Control = null


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	custom_minimum_size = Vector2(WIDTH, 0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	_list = GridContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_list)
	_style_scrollbar()


## The theme's scrollbar thumb is too faint to read on the dark dock, and the
## Settings tree has more categories than one band holds (UX2.2 follow-up): draw
## a clear thumb at the column's right edge whenever the list overflows, with no
## arrow buttons. Columns whose entries fit never show it (SCROLL_MODE_AUTO).
func _style_scrollbar() -> void:
	var bar := get_v_scroll_bar()
	bar.custom_minimum_size.x = 6
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0)
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Tokens.TEXT_400
	grabber.set_corner_radius_all(3)
	var highlight := StyleBoxFlat.new()
	highlight.bg_color = Tokens.TEXT_500
	highlight.set_corner_radius_all(3)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Tokens.INK_700
	pressed.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("scroll_focus", track)
	bar.add_theme_stylebox_override("grabber", grabber)
	bar.add_theme_stylebox_override("grabber_highlight", highlight)
	bar.add_theme_stylebox_override("grabber_pressed", pressed)
	var image := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 1, 1, 0))
	var blank := ImageTexture.create_from_image(image)
	for icon_name in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]:
		bar.add_theme_icon_override(icon_name, blank)

## `entries`: `[{id, label, icon?, enabled?, reason?}]`. Keeps the selection by id when
## the same id is still present, else selects nothing (the owner calls `select`).
func set_entries(entries: Array) -> void:
	var keep := get_selected_id()
	_entries.clear()
	for raw in entries:
		if raw is Dictionary:
			_entries.append((raw as Dictionary).duplicate(true))
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_arrange()
	for index in _entries.size():
		var row := _make_row(index)
		_list.add_child(row)
		_compact(row)
	_selected = -1
	for index in _entries.size():
		if StringName(str(_entries[index].get("id", &""))) == keep and keep != &"":
			_selected = index
	_sync()


func get_entry_count() -> int:
	return _entries.size()


func get_entry_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in _entries:
		out.append(StringName(str(entry.get("id", &""))))
	return out


func get_entry_labels() -> Array[String]:
	var out: Array[String] = []
	for entry in _entries:
		out.append(str(entry.get("label", "")))
	return out


func get_selected_index() -> int:
	return _selected


func get_selected_id() -> StringName:
	if _selected < 0 or _selected >= _entries.size():
		return &""
	return StringName(str(_entries[_selected].get("id", &"")))


func is_entry_enabled(index: int) -> bool:
	if index < 0 or index >= _entries.size():
		return false
	return bool(_entries[index].get("enabled", true))


func get_row(index: int) -> Button:
	if index < 0 or index >= _list.get_child_count():
		return null
	return _list.get_child(index) as Button


## Select without emitting (the owner drives the item area itself).
func select(index: int) -> void:
	_selected = clampi(index, -1, _entries.size() - 1)
	_sync()


## A player click: select and emit.
func press(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	select(index)
	entry_selected.emit(index, get_selected_id())


func _make_row(index: int) -> Button:
	var entry := _entries[index]
	var row := Button.new()
	row.text = str(entry.get("label", ""))
	row.theme_type_variation = &"PillButton"
	row.toggle_mode = true
	row.focus_mode = Control.FOCUS_NONE
	row.alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	row.tooltip_text = row.text
	row.custom_minimum_size = Vector2(ROW_H, ROW_H)
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.clip_text = true
	var icon_name := StringName(str(entry.get("icon", "")))
	if icon_name != &"":
		row.icon = Icons.get_mask(icon_name)
		row.add_theme_color_override("icon_normal_color", Tokens.INK_900)
		row.add_theme_color_override("icon_hover_color", Tokens.INK_900)
		row.add_theme_color_override("icon_pressed_color", Color.WHITE)
		row.add_theme_color_override("icon_hover_pressed_color", Color.WHITE)
		row.expand_icon = true
		row.add_theme_constant_override("icon_max_width", 19)
	if not bool(entry.get("enabled", true)):
		row.modulate = Color(1, 1, 1, DISABLED_ALPHA)
		row.tooltip_text = str(entry.get("reason", ""))
	row.pressed.connect(press.bind(index))
	return row


## Keep every choice in a two-row grid. Where space is tight, categories
## with icons keep their full hit area and move the name to the tooltip.
func _arrange() -> void:
	_list.columns = maxi(1, ceili(_entries.size() * 0.5))
	_list.add_theme_constant_override("h_separation", ROW_GAP)
	_list.add_theme_constant_override("v_separation", ROW_GAP)
	_icons_only = _host != null and _host.size.x > 0 and _host.size.x < 660 and _entries.size() > 2
	for entry in _entries:
		if str(entry.get("icon", "")).is_empty():
			_icons_only = false
			break
	var width := ROW_H if _icons_only else _label_width()
	custom_minimum_size.x = width * _list.columns + ROW_GAP * (_list.columns - 1)


## Wide enough for the longest label of this column, never cut.
func _label_width() -> int:
	var width := WIDTH
	if not is_inside_tree():
		return width
	var font := get_theme_font(&"font", &"Button")
	for entry in _entries:
		var text := font.get_string_size(str(entry.get("label", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, Tokens.FS_CAPTION)
		width = maxi(width, ceili(text.x) + LABEL_MARGIN)
	return width


func _on_host_resized() -> void:
	var previous := _icons_only
	_arrange()
	if previous != _icons_only:
		_compact_all()


func _watch_host() -> void:
	var host := get_parent_control()
	if host == _host:
		return
	if _host != null and is_instance_valid(_host) and _host.resized.is_connected(_on_host_resized):
		_host.resized.disconnect(_on_host_resized)
	_host = host
	if _host != null:
		_host.resized.connect(_on_host_resized)


func _notification(what: int) -> void:
	if _list == null:
		return
	if what == NOTIFICATION_ENTER_TREE:
		_watch_host()
		_on_host_resized()
	if what == NOTIFICATION_THEME_CHANGED:
		_arrange()
		_compact_all()
	elif what == NOTIFICATION_ENTER_TREE:
		# The column enters before its rows do: restyle once they are all in.
		_compact_all.call_deferred()


func _compact_all() -> void:
	if _list == null or not is_inside_tree():
		return
	for child in _list.get_children():
		_compact(child as Button)


func _compact(row: Button) -> void:
	if row == null or not row.is_inside_tree():
		return
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		# Re-read the theme each time: a column built off-tree (the planner's) only
		# finds the PillButton look once it enters the drawer.
		row.remove_theme_stylebox_override(state)
		var base := row.get_theme_stylebox(state, &"PillButton")
		if base == null:
			continue
		var box := base.duplicate() as StyleBox
		box.content_margin_left = 2.0
		box.content_margin_right = 2.0
		box.content_margin_top = 1.0
		box.content_margin_bottom = 1.0
		row.add_theme_stylebox_override(state, box)
	row.add_theme_constant_override("v_separation", 0)
	row.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	row.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER if _icons_only else VERTICAL_ALIGNMENT_TOP
	if row.get_index() < _entries.size():
		row.text = "" if _icons_only else str(_entries[row.get_index()].get("label", ""))


func _sync() -> void:
	for index in _list.get_child_count():
		(_list.get_child(index) as Button).set_pressed_no_signal(index == _selected)
	_reveal_selected.call_deferred()


## Keep the active row in view: the Settings tree has more categories than one
## band holds, so choosing the last one (Camera, Accessibility) scrolls to it.
func _reveal_selected() -> void:
	if not is_inside_tree() or _selected < 0 or _selected >= _list.get_child_count():
		return
	var row := _list.get_child(_selected) as Control
	if row != null and row.is_visible_in_tree():
		ensure_control_visible(row)
