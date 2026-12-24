extends RefCounted
## Keeps a drop-down off its own button. The engine slides a list that would leave
## the screen up over the button it opened from, so the next click takes whichever
## row happens to be under the pointer. Such a list opens above the button instead.


static func attach(menu: OptionButton) -> void:
	var popup := menu.get_popup()
	popup.about_to_popup.connect(func() -> void: _place.call_deferred(menu))


static func _place(menu: Variant) -> void:
	if not is_instance_valid(menu) or not (menu as OptionButton).is_inside_tree():
		return
	var popup := (menu as OptionButton).get_popup()
	if not popup.visible:
		return
	var button := (menu as OptionButton).get_screen_transform() * Rect2(Vector2.ZERO, (menu as OptionButton).size)
	popup.position.y = int(place(button, Rect2(Vector2(popup.position), Vector2(popup.size))))


## The list's top edge: where it is if it clears the button, else above the button,
## unless there is no room there either.
static func place(button: Rect2, list: Rect2) -> float:
	if list.position.y >= button.end.y - 1.0 or list.end.y <= button.position.y + 1.0:
		return list.position.y
	var above := button.position.y - list.size.y
	return above if above >= 0.0 else list.position.y
