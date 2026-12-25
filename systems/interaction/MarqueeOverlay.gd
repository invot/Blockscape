class_name MarqueeOverlay
extends Control
## The marquee visual (skills/11 §4): a Control overlay drawn in HUD space, not 3D.
## It follows the pointer pipeline's live drag and paints the press-to-pointer
## rectangle for a tool that asks for one (Bulldoze in Marquee mode). The world
## polygon itself is the controller's; this node only shows the screen rectangle.
##
## Beside the pointer it also says what the active tool has to say about the thing under it
## (`get_pointer_note()`), such as why the bulldozer leaves it (BM11.7).
##
## Mouse input is ignored so the overlay can never eat a click the world needs.

const NOTE_OFFSET := Vector2(18.0, 20.0)
const NOTE_WIDTH := 300.0
const NOTE_PAD := Vector2(10.0, 6.0)
const NOTE_SIZE := 13

var controller: InteractionController = null
var _note := ""
var _note_at := Vector2.INF


func _ready() -> void:
	name = "MarqueeOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func _process(_delta: float) -> void:
	var ready := controller != null and is_instance_valid(controller)
	var active := ready and controller.is_dragging_marquee()
	_note = ""
	if ready and not active:
		var tool := controller.get_active_tool()
		if tool != null and tool.has_method(&"get_pointer_note"):
			_note = str(tool.call(&"get_pointer_note"))
			_note_at = controller.get_note_anchor()
	visible = active or (not _note.is_empty() and _note_at.is_finite())
	if visible:
		queue_redraw()


func get_note() -> String:
	return _note if visible else ""


## The rectangle this overlay would paint right now, in screen pixels.
func get_draw_rect() -> Rect2:
	if controller == null or not is_instance_valid(controller):
		return Rect2()
	return controller.get_marquee_screen_rect()


func _draw() -> void:
	if not _note.is_empty() and _note_at.is_finite():
		_draw_note()
		return
	var rect := get_draw_rect()
	if rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	draw_rect(rect, Color(0.239, 0.447, 0.769, 0.14), true)
	draw_rect(rect, Color(0.239, 0.447, 0.769, 0.9), false, 1.5)


func _draw_note() -> void:
	var font := get_theme_font(&"font", &"Label")
	var words := font.get_multiline_string_size(_note, HORIZONTAL_ALIGNMENT_LEFT, NOTE_WIDTH, NOTE_SIZE)
	var box := Rect2(_note_at + NOTE_OFFSET, words + NOTE_PAD * 2.0)
	if box.end.x > size.x:
		box.position.x = _note_at.x - NOTE_OFFSET.x - box.size.x
	if box.end.y > size.y:
		box.position.y = _note_at.y - NOTE_OFFSET.y - box.size.y
	var back := StyleBoxFlat.new()
	back.bg_color = Color(1.0, 1.0, 1.0, 0.95)
	back.border_color = Color("d1495b")
	back.set_border_width_all(1)
	back.set_corner_radius_all(8)
	draw_style_box(back, box)
	draw_multiline_string(font, box.position + NOTE_PAD + Vector2(0.0, font.get_ascent(NOTE_SIZE)), _note,
		HORIZONTAL_ALIGNMENT_LEFT, NOTE_WIDTH, NOTE_SIZE, -1, Color("102b48"))
