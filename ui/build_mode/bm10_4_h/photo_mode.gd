class_name PhotoMode
extends CanvasLayer
## The View panel (BM10.4): light previews, saved views, framing, depth of field, a clean
## screen and pictures. Light, camera and pictures belong to the service &"presentation"
## (CR-105); this only asks it, and nothing here touches the clock, money or a save.
##
## It hangs under the tree root, last, so its keys come before the builder's.

const NODE_NAME := "PhotoMode"
const SERVICE_KEY := &"presentation"
const LAYER := 90
const MARGIN := 12.0
const BOOKMARKS := 5
const NOTICE_SECONDS := 5.0
const DRAG_PX := 6.0
const NOTICE_TOP := 96.0 ## under the top bars
const REPLAYED := &"bm10_4_replayed"
const LOOK_IDS: Array[StringName] = [&"morning", &"midday", &"golden", &"evening", &"night"]
const UNAVAILABLE := "The view controls aren't available here."
const HELD := "Finish or cancel the drag first."
const BRING_BACK := "Click or press H to bring the controls back"

## Tests give their own stand-in for the service.
var stage_override: Object = null
## Tests point pictures somewhere of their own; "" = the service's folder.
var picture_folder := ""

var _open := false
var _taking := false
var _stashed: Array = [] ## [weak layer, visible] of the interface put away for the view
var _panel: PanelContainer = null
var _status: Label = null
var _notice: CanvasLayer = null
var _notice_panel: PanelContainer = null
var _notice_label: Label = null
var _notice_left := 0.0
var _looks: Dictionary = {} ## id -> Button
var _slots: Array[Button] = []
var _depth: HSlider = null
var _calm: CheckButton = null
var _right_press: InputEventMouseButton = null
var _wired: Object = null


## The one panel of this run, made on first use.
static func ensure(tree: SceneTree) -> PhotoMode:
	if tree == null or tree.root == null:
		return null
	var found := tree.root.get_node_or_null(NODE_NAME) as PhotoMode
	if found != null and not found.is_queued_for_deletion():
		return found
	var made := PhotoMode.new()
	made.name = NODE_NAME
	tree.root.add_child.call_deferred(made)
	return made


func _init() -> void:
	layer = LAYER
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_build()
	get_viewport().size_changed.connect(_fit)
	set_process(false)


func _exit_tree() -> void:
	close()


func _process(delta: float) -> void:
	_notice_left -= delta
	if _notice_left <= 0.0:
		_notice.visible = false
		set_process(false)


func is_open() -> bool:
	return _open


func is_interface_hidden() -> bool:
	var stage: Variant = _service()
	return _open and stage != null and not stage.is_chrome_visible()


func get_message() -> String:
	if _open and not is_interface_hidden():
		return _status.text
	return _notice_label.text if _notice.visible else ""


func toggle() -> void:
	if _open:
		close()
	else:
		open()


## False, with a sentence on screen, when there is nothing to view with.
func open() -> bool:
	if _open:
		return true
	var stage: Variant = _service()
	if stage == null:
		_announce(UNAVAILABLE)
		return false
	if GameState.play_state == GameState.PlayState.MODAL:
		return false
	if _holding(stage):
		_announce(HELD)
		return false
	var others := _interface_layers()
	if not _begin(stage, others):
		_announce(UNAVAILABLE)
		return false
	# Only the panel stays: the rest of the interface waits until the view is closed.
	_stashed = []
	for other: CanvasLayer in others:
		_stashed.append([weakref(other), other.visible])
		other.visible = false
	_open = true
	visible = true
	_notice.visible = false
	_say("") # An emptied line left visible would keep its row.
	if get_parent() != null:
		get_parent().move_child(self, -1) # Keys reach the last child first.
	_show_state()
	_fit()
	return true


## Back to the live view: light, camera, focus and every panel as they were.
func close() -> void:
	if not _open:
		return
	var stage: Variant = _service()
	if stage != null and stage.is_viewing():
		stage.end_view() # view_ended tidies up.
	if _open:
		_closed()


func show_look(id: StringName) -> void:
	var stage: Variant = _service()
	if not _open or stage == null:
		return
	# The chosen look again takes it off.
	stage.show_look(&"live" if stage.get_look() == id else id)
	_show_state()


func set_interface_hidden(hidden: bool) -> void:
	var stage: Variant = _service()
	if not _open or stage == null or _taking:
		return
	# Hiding the interface would let go of a held drag, and it would be lost.
	if hidden and _holding(stage):
		_say(HELD)
		return
	stage.set_chrome_visible(not hidden)
	if hidden:
		_announce(BRING_BACK, 2.5)
	else:
		_notice.visible = false


func frame(selection: bool) -> void:
	var stage: Variant = _service()
	if _open and stage != null:
		stage.frame(selection)


func save_view(slot: int) -> void:
	var stage: Variant = _service()
	if not _open or stage == null:
		return
	_say("Saved view %d." % slot if stage.set_bookmark(slot) else "The view could not be saved.")
	_show_state()


func go_to_view(slot: int) -> void:
	var stage: Variant = _service()
	if not _open or stage == null:
		return
	_say("" if stage.go_to_bookmark(slot) else "Nothing is saved in view %d yet." % slot)


func remove_view(slot: int) -> void:
	var stage: Variant = _service()
	if not _open or stage == null:
		return
	stage.remove_bookmark(slot)
	_say("View %d removed." % slot)
	_show_state()


## Await it. With the panel closed a view is opened for the picture only.
func take_picture() -> Dictionary:
	var stage: Variant = _service()
	if stage == null or _taking:
		var why := UNAVAILABLE if stage == null else "The last picture is still being taken."
		_announce(why)
		return {"ok": false, "path": "", "reason": why}
	# A picture hides the interface, which would let go of a held drag.
	if _holding(stage):
		if _open and not is_interface_hidden():
			_say(HELD)
		else:
			_announce(HELD)
		return {"ok": false, "path": "", "reason": HELD}
	var borrowed: bool = not stage.is_viewing()
	if borrowed and not _begin(stage, _interface_layers()):
		_announce(UNAVAILABLE)
		return {"ok": false, "path": "", "reason": UNAVAILABLE}
	_taking = true
	_notice.visible = false
	var result: Dictionary = await stage.capture(picture_folder)
	_taking = false
	if borrowed and stage.is_viewing():
		stage.end_view()
	var said := "Picture saved: %s" % result.get("path", "") if result.get("ok", false) \
		else str(result.get("reason", "The picture could not be taken."))
	if _open and not is_interface_hidden():
		_say(said)
	else:
		_announce(said)
	return result


func _holding(stage: Variant) -> bool:
	var host: Object = stage.get_host() if stage.has_method(&"get_host") else null
	return host != null and host.has_method(&"has_held_gesture") and host.has_held_gesture()


# --- keys and pointer -----------------------------------------------------------


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		_key_input(event as InputEventKey)
	elif _open and event is InputEventMouseButton:
		_button_input(event as InputEventMouseButton)
	elif _open and event is InputEventMouseMotion:
		_motion_input(event as InputEventMouseMotion)


func _key_input(key: InputEventKey) -> void:
	var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	if code == KEY_F9 or code == KEY_F12:
		if key.pressed and not key.echo:
			if code == KEY_F9:
				toggle()
			else:
				take_picture()
		get_viewport().set_input_as_handled()
		return
	if not _open:
		return
	# Keyboard use of the panel stays with the interface.
	if not is_interface_hidden():
		var focused := get_viewport().gui_get_focus_owner()
		var within := focused != null and _panel.is_ancestor_of(focused)
		if code == KEY_TAB and not within:
			if key.pressed:
				(_looks[LOOK_IDS[0]] as Button).grab_focus()
			get_viewport().set_input_as_handled()
			return
		if within and code in [KEY_TAB, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_LEFT, KEY_RIGHT]:
			return
	# Every other key stops here, so nothing is edited behind the view. Camera movement
	# polls the keyboard and keeps working.
	get_viewport().set_input_as_handled()
	if not key.pressed or key.echo:
		return
	match code:
		KEY_ESCAPE:
			if is_interface_hidden():
				set_interface_hidden(false)
			else:
				close()
		KEY_H:
			set_interface_hidden(not is_interface_hidden())
		KEY_F:
			frame(true)
		KEY_HOME:
			frame(false)
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
			if key.ctrl_pressed or key.meta_pressed:
				save_view(code - KEY_1 + 1)
			else:
				go_to_view(code - KEY_1 + 1)


## The wheel and the middle button move the camera as ever. The left button and a right
## click would edit the district, so they stop here; a right drag still pans.
func _button_input(button: InputEventMouseButton) -> void:
	if button.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	if button.has_meta(REPLAYED):
		return
	var hidden := is_interface_hidden()
	if not hidden and _panel.get_global_rect().has_point(button.position):
		return
	if button.button_index == MOUSE_BUTTON_RIGHT:
		if button.pressed:
			_right_press = button.duplicate() as InputEventMouseButton
		elif _right_press == null:
			return # The end of a drag that was let through.
		else:
			_right_press = null
		get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	if not button.pressed:
		return
	if hidden:
		set_interface_hidden(false)
		return
	var stage: Variant = _service()
	if stage != null and stage.focus_at(button.position):
		_depth.set_value_no_signal(stage.get_depth_of_field())
		_say("Focused there.")


func _motion_input(motion: InputEventMouseMotion) -> void:
	if _right_press == null or motion.position.distance_to(_right_press.position) <= DRAG_PX:
		return
	var press := _right_press
	_right_press = null
	press.set_meta(REPLAYED, true)
	Input.parse_input_event.call_deferred(press)


# --- the service ----------------------------------------------------------------


func _service() -> Variant:
	var found: Object = stage_override if stage_override != null else ServiceLocator.get_service(SERVICE_KEY)
	if found != _wired:
		if _wired != null and is_instance_valid(_wired) and _wired.is_connected(&"view_ended", _on_view_ended):
			_wired.disconnect(&"view_ended", _on_view_ended)
		_wired = found
		if found != null and found.has_signal(&"view_ended"):
			found.connect(&"view_ended", _on_view_ended)
	return found


func _begin(stage: Variant, others: Array) -> bool:
	var chrome: Array = others.duplicate()
	chrome.append(self)
	return stage.begin_view(chrome)


func _on_view_ended(_reason: StringName) -> void:
	if _open:
		_closed()


func _closed() -> void:
	_open = false
	_right_press = null
	visible = false
	for row: Array in _stashed:
		var other := (row[0] as WeakRef).get_ref() as CanvasLayer
		if other != null:
			other.visible = row[1]
	_stashed = []
	if _notice != null and _notice_label.text == BRING_BACK:
		_notice.visible = false


## Every layer of interface there is: all but this panel and the builder's own stage.
func _interface_layers() -> Array:
	var out: Array = []
	if not is_inside_tree():
		return out
	for node: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if node != self and node != _notice and not _in_world(node) and not _holds_stage(node):
			out.append(node)
	return out


static func _in_world(node: Node) -> bool:
	var above := node.get_parent()
	while above != null and above.get_parent() != null:
		if above is SubViewport:
			return true
		above = above.get_parent()
	return false


static func _holds_stage(node: Node) -> bool:
	for child in node.get_children():
		if child.has_method(&"set_view_clean") or _holds_stage(child):
			return true
	return false


# --- the panel ------------------------------------------------------------------


func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.theme = ThemeBuilder.build()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	_panel = PanelContainer.new()
	_panel.name = "ViewControls"
	_panel.theme_type_variation = &"CardPanel"
	root.add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	_panel.add_child(column)

	var light := _group(_row(column), "Light")
	for id: StringName in LOOK_IDS:
		var button := _button(light, LightLooks.LABELS[id], "Preview only; press again for the live light",
			func() -> void: show_look(id))
		button.toggle_mode = true
		button.name = "Look_%s" % id
		button.toggled.connect(func(_on: bool) -> void: _ink(button))
		_looks[id] = button

	var camera := _row(column)
	var framing := _group(camera, "Frame")
	_button(framing, "Selection", "Frame the selected part (F)", func() -> void: frame(true)).name = "FrameSelection"
	_button(framing, "All", "Frame everything (Home)", func() -> void: frame(false)).name = "FrameAll"
	var saved := _group(camera, "Saved views")
	for slot in range(1, BOOKMARKS + 1):
		var button := _button(saved, str(slot), "", Callable())
		button.name = "Bookmark%d" % slot
		button.custom_minimum_size.x = 34
		button.gui_input.connect(_on_slot_input.bind(slot))
		button.pressed.connect(_on_slot_pressed.bind(slot))
		_slots.append(button)
	var blur := _group(camera, "Depth of field")
	_depth = HSlider.new()
	_depth.name = "Depth"
	_depth.max_value = 1.0
	_depth.step = 0.05
	_depth.focus_mode = Control.FOCUS_ALL
	_depth.custom_minimum_size = Vector2(110, 20)
	_depth.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_depth.tooltip_text = "0 keeps all sharp. Click the world to choose what stays sharp."
	_depth.value_changed.connect(func(amount: float) -> void:
		var stage: Variant = _service()
		if _open and stage != null:
			stage.set_depth_of_field(amount))
	blur.add_child(_depth)

	var actions := _row(column)
	_calm = CheckButton.new()
	_calm.name = "ReducedMotion"
	_calm.text = "Reduced motion"
	_calm.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_calm.toggled.connect(func(on: bool) -> void:
		BuilderNatureSettings.apply(BuilderNatureSettings.MOTION_ID, on))
	actions.add_child(_calm)
	_button(actions, "Hide interface", "Only the world on screen (H)",
		func() -> void: set_interface_hidden(true)).name = "HideInterface"
	_button(actions, "Take picture", "Saves a new picture without the interface (F12)",
		func() -> void: take_picture()).name = "TakePicture"
	var back := _button(actions, "Back to live view", "Light and camera as they were (Esc)", close)
	back.name = "BackToLive"
	_primary(back, true)

	_status = Label.new()
	_status.name = "Status"
	_status.theme_type_variation = &"NumericLabel"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.visible = false
	column.add_child(_status)
	_panel.minimum_size_changed.connect(_fit, CONNECT_DEFERRED)

	# Words that may be on screen while the interface is away; never in a picture.
	_notice = CanvasLayer.new()
	_notice.layer = LAYER + 1
	_notice.visible = false
	add_child(_notice)
	var above := Control.new()
	above.theme = root.theme
	above.mouse_filter = Control.MOUSE_FILTER_IGNORE
	above.set_anchors_preset(Control.PRESET_FULL_RECT)
	_notice.add_child(above)
	_notice_panel = PanelContainer.new()
	_notice_panel.theme_type_variation = &"CardPanel"
	_notice_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	above.add_child(_notice_panel)
	_notice_label = Label.new()
	_notice_label.name = "Notice"
	_notice_label.theme_type_variation = &"NumericLabel"
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_panel.add_child(_notice_label)


func _row(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 14)
	row.add_theme_constant_override("v_separation", 4)
	parent.add_child(row)
	return row


## A caption with its controls, which wrap together.
func _group(parent: Control, caption: String) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)
	var label := Label.new()
	label.text = caption
	label.theme_type_variation = &"NumericLabel"
	box.add_child(label)
	return box


func _button(parent: Control, text: String, tip: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.theme_type_variation = &"PillButton"
	button.text = text
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_ALL # Tab reaches it.
	button.add_theme_color_override("font_focus_color", Tokens.TEXT_900)
	if pressed.is_valid():
		button.pressed.connect(pressed)
	parent.add_child(button)
	return button


func _ink(button: Button) -> void:
	button.add_theme_color_override("font_focus_color", Tokens.PEARL_0 if button.button_pressed else Tokens.TEXT_900)


## A focused button keeps words that can be read on its own fill.
func _primary(button: Button, on: bool) -> void:
	button.theme_type_variation = &"PrimaryButton" if on else &"PillButton"
	button.add_theme_color_override("font_focus_color", Tokens.PEARL_0 if on else Tokens.TEXT_900)


func _on_slot_pressed(slot: int) -> void:
	var button := _slots[slot - 1]
	if button.get_meta(&"filled", false) and not Input.is_key_pressed(KEY_CTRL):
		go_to_view(slot)
		_show_state()
	else:
		save_view(slot)


func _on_slot_input(event: InputEvent, slot: int) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_RIGHT \
			and _slots[slot - 1].get_meta(&"filled", false):
		remove_view(slot)


func _show_state() -> void:
	var stage: Variant = _service()
	if stage == null:
		return
	for id: StringName in _looks:
		(_looks[id] as Button).set_pressed_no_signal(stage.get_look() == id)
		_ink(_looks[id])
	var filled: Array = (stage.get_bookmarks() as Array).map(
		func(row: Dictionary) -> int: return int(row.get("slot", 0)))
	for slot in range(1, BOOKMARKS + 1):
		var button := _slots[slot - 1]
		var has := filled.has(slot)
		button.set_meta(&"filled", has)
		button.text = str(slot) if has else "+%d" % slot
		_primary(button, has)
		button.tooltip_text = "Go to view %d (%d). Right-click removes it; Ctrl+%d saves over it." % [slot, slot, slot] \
			if has else "Save this camera place as view %d (Ctrl+%d)" % [slot, slot]
	_depth.set_value_no_signal(stage.get_depth_of_field())
	_calm.set_pressed_no_signal(BuilderNatureSettings.reduced_motion())


func _say(text: String) -> void:
	_status.text = text
	_status.visible = not text.is_empty()
	_fit()


## A line on its own, for when the panel is not there.
func _announce(text: String, seconds: float = NOTICE_SECONDS) -> void:
	if not is_node_ready():
		return
	_notice_label.text = text
	_notice.visible = true
	_notice_left = seconds
	set_process(true)
	var room := get_viewport().get_visible_rect().size
	_notice_label.custom_minimum_size.x = minf(440.0, room.x - MARGIN * 4.0)
	_notice_panel.reset_size()
	_place_notice.call_deferred()


func _place_notice() -> void:
	var room := get_viewport().get_visible_rect().size
	_notice_panel.reset_size()
	_notice_panel.position = Vector2((room.x - _notice_panel.size.x) * 0.5, NOTICE_TOP).round()


## Docked at the bottom, as wide as the window and only as tall as its rows.
func _fit() -> void:
	if _panel == null or not is_inside_tree():
		return
	var room := get_viewport().get_visible_rect().size
	_panel.position.x = MARGIN
	_panel.size = Vector2(room.x - MARGIN * 2.0, 0.0)
	_panel.position.y = room.y - _panel.size.y - MARGIN
	_settle.call_deferred()


## The rows wrap only once their width is set, so the height follows a frame later.
func _settle() -> void:
	if _panel == null or not is_inside_tree():
		return
	var room := get_viewport().get_visible_rect().size
	_panel.size = Vector2(room.x - MARGIN * 2.0, 0.0)
	_panel.position = Vector2(MARGIN, room.y - _panel.size.y - MARGIN)
