class_name MarqueeOverlay
extends Control
## The marquee visual (skills/11 §4): a Control overlay drawn in HUD space, not 3D.
## It follows the pointer pipeline's live drag and paints the press-to-pointer
## rectangle for a tool that asks for one (Bulldoze in Marquee mode). The world
## polygon itself is the controller's; this node only shows the screen rectangle.
##
## Mouse input is ignored so the overlay can never eat a click the world needs.

var controller: InteractionController = null


func _ready() -> void:
	name = "MarqueeOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func _process(_delta: float) -> void:
	var active := controller != null and is_instance_valid(controller) and controller.is_dragging_marquee()
	visible = active
	if active:
		queue_redraw()


## The rectangle this overlay would paint right now, in screen pixels.
func get_draw_rect() -> Rect2:
	if controller == null or not is_instance_valid(controller):
		return Rect2()
	return controller.get_marquee_screen_rect()


func _draw() -> void:
	var rect := get_draw_rect()
	if rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	draw_rect(rect, Color(0.239, 0.447, 0.769, 0.14), true)
	draw_rect(rect, Color(0.239, 0.447, 0.769, 0.9), false, 1.5)
