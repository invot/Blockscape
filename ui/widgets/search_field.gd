class_name SearchField
extends Control
## Pill search input; emits changed(text) once after 120 ms of quiet.
## advance_debounce() and flush() are the headless test surface.

signal changed(text: String)

const DEBOUNCE_SECONDS := 0.12

var _edit: LineEdit = null
var _icon: TextureRect = null
var _pending := ""
var _elapsed := 0.0
var _dirty := false


func _ready() -> void:
	custom_minimum_size.y = Tokens.SEARCH_HEIGHT
	set_process(true)
	_build()


func _process(delta: float) -> void:
	advance_debounce(delta)


func advance_debounce(delta: float) -> void:
	if not _dirty:
		return
	_elapsed += delta
	if _elapsed >= DEBOUNCE_SECONDS:
		flush()


func flush() -> void:
	if not _dirty:
		return
	_dirty = false
	changed.emit(_pending)


func get_line_edit() -> LineEdit:
	return _edit


func get_text() -> String:
	return _edit.text if _edit != null else ""


func _build() -> void:
	_edit = LineEdit.new()
	_edit.placeholder_text = "Search"
	_edit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_edit.text_changed.connect(_on_text_changed)
	add_child(_edit)

	_icon = TextureRect.new()
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.texture = Icons.get_icon(&"ti-search")
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.size = Vector2(14, 14)
	_icon.position = Vector2(12, (Tokens.SEARCH_HEIGHT - 14) * 0.5)
	add_child(_icon)


func _on_text_changed(text: String) -> void:
	_pending = text
	_elapsed = 0.0
	_dirty = true
