class_name PresentationService
extends Node
## View-only light, photo views, bookmarks and build feedback (CR-105).
## ServiceLocator owns it under &"presentation", from start-up to exit.
##
## Display only: it never reads or writes the clock, the play state, money or a save.
## Whatever a view changes is put back on every way out of it.

signal look_changed(id: StringName)
## `closed`, `host_left` or `loaded`.
signal view_ended(reason: StringName)
## One row of BuildFeedback.event().
signal feedback_posted(event: Dictionary)

const SERVICE_KEY := &"presentation"
const LOOKS := LightLooks.LABELS
const FADE_SECONDS := 0.6
const MAX_STEP := 0.1 ## a stall must not skip the fade
const BOOKMARK_SLOTS := 5
const BOOKMARKS_PATH := "user://view_bookmarks.cfg"
const PICTURES := "user://screenshots"
## Frames between hiding the chrome and reading the picture: the first may be under way.
const SETTLE_FRAMES := 3

## Tests point these at their own.
var bookmarks_path := BOOKMARKS_PATH
var grab_picture := Callable() ## () -> Image; empty = the game window

var _stages: Array[LightLooks] = []
var _look: StringName = LightLooks.LIVE
var _fade := 1.0
var _night := 0.0
var _night_from := 0.0
var _hosts: Array[Dictionary] = [] ## {host, look}, the last one drives
var _view: Dictionary = {} ## the snapshot; empty = no view open
var _views := 0
var _chrome_hidden: Array = [] ## [weak node, visible]
var _chrome_shown := true
var _focus_kept: WeakRef = null
var _capturing := false
var _blur := 0.0
var _blur_point: Variant = null
var _blur_camera: WeakRef = null
var _blur_before: CameraAttributes = null


func _init() -> void:
	name = "PresentationService"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	advance(delta)


## One frame of fading and focusing. Public so tests need no rendered frames.
func advance(delta: float) -> void:
	if _fade < 1.0:
		_step_look(minf(1.0, _fade + clampf(delta, 0.0, MAX_STEP) / FADE_SECONDS))
	if _blur > 0.0:
		_focus_blur()
	set_process(_fade < 1.0 or _blur > 0.0)


# --- looks ----------------------------------------------------------------------


## A 3D world whose light follows the looks. Held weakly.
func add_stage(sun: DirectionalLight3D, environment: Environment) -> void:
	if sun == null or environment == null:
		return
	_stages = _stages.filter(func(stage: LightLooks) -> bool: return stage.is_alive())
	for stage in _stages:
		if stage.is_same(sun, environment):
			return
	var added := LightLooks.new(sun, environment)
	_stages.append(added)
	if _look != LightLooks.LIVE:
		added.aim(_look)
		added.step(1.0, _look)


## Land that fades into the horizon of a stage: a material with a `haze_color`.
func add_haze(environment: Environment, material: ShaderMaterial) -> void:
	if material == null:
		return
	for stage in _stages:
		if stage.is_alive() and stage.owns(environment):
			stage.add_haze(material)


func show_look(id: StringName, at_once: bool = false) -> bool:
	if not LOOKS.has(id):
		return false
	if id == _look:
		if at_once and _fade < 1.0:
			_step_look(1.0)
		return true
	_look = id
	_night_from = _night
	_stages = _stages.filter(func(stage: LightLooks) -> bool: return stage.is_alive())
	for stage in _stages:
		stage.aim(id)
	_step_look(1.0 if at_once or motion_seconds(1.0) <= 0.0 else 0.0)
	set_process(_fade < 1.0 or _blur > 0.0)
	look_changed.emit(id)
	return true


func get_look() -> StringName:
	return _look


func is_live() -> bool:
	return _look == LightLooks.LIVE


## 0 by day to 1 at night; follows the fade.
func get_night() -> float:
	return _night


func _step_look(share: float) -> void:
	_fade = share
	var eased := smoothstep(0.0, 1.0, share)
	_night = lerpf(_night_from, 0.0 if is_live() else float(LightLooks.ROWS[_look]["night"]), eased)
	load("res://systems/building_editor/BuildingMaterials.gd").set_night(_night)
	for stage in _stages:
		stage.step(eased, _look)


# --- hosts ----------------------------------------------------------------------


## The node that drives the camera from now on. Its methods are listed in CR-105.
func enter_host(host: Node) -> void:
	if host == null or get_host() == host:
		return
	_end(&"host_left", true)
	_hosts.append({"host": weakref(host), "look": _look})
	var gone := _on_host_gone.bind(host.get_instance_id())
	if not host.tree_exiting.is_connected(gone):
		host.tree_exiting.connect(gone, CONNECT_ONE_SHOT)


func leave_host(host: Node) -> void:
	if host != null:
		var gone := _on_host_gone.bind(host.get_instance_id())
		if host.tree_exiting.is_connected(gone):
			host.tree_exiting.disconnect(gone)
		_leave(host.get_instance_id(), true)


func get_host() -> Node:
	return (_hosts.back()["host"] as WeakRef).get_ref() as Node if not _hosts.is_empty() else null


## The scene goes away: its camera can no longer be moved, everything else still goes back.
func _on_host_gone(id: int) -> void:
	_leave(id, false)


func _leave(id: int, camera_too: bool) -> void:
	for index in range(_hosts.size() - 1, -1, -1):
		var host := (_hosts[index]["host"] as WeakRef).get_ref() as Node
		if host != null and host.get_instance_id() != id:
			continue
		var last := index == _hosts.size() - 1
		if last:
			_end(&"host_left", camera_too)
		var row: Dictionary = _hosts.pop_at(index)
		if last:
			show_look(row["look"], true)


# --- a view ---------------------------------------------------------------------


## Remember light, camera and focus, so that end_view() can put them back. `chrome`: every
## CanvasItem or CanvasLayer that must not be in a picture.
func begin_view(chrome: Array) -> bool:
	var host := get_host()
	if host == null or is_viewing():
		return false
	_views += 1
	_view = {
		"look": _look, "camera": host.call(&"view_state"), "chrome": [],
		"focus": weakref(_focus_owner()),
	}
	for node: Variant in chrome:
		if node is CanvasItem or node is CanvasLayer:
			(_view["chrome"] as Array).append(weakref(node))
	return true


func end_view() -> void:
	_end(&"closed", true)


func is_viewing() -> bool:
	return not _view.is_empty()


## GameState calls this when a save replaced the district.
func district_replaced() -> void:
	# The camera may show anything now, but not a place in the district that is gone.
	_end(&"loaded", false)
	show_look(LightLooks.LIVE, true)
	for row in _hosts:
		row["look"] = LightLooks.LIVE


func _end(reason: StringName, camera_too: bool) -> void:
	if not is_viewing():
		return
	set_chrome_visible(true)
	set_depth_of_field(0.0)
	var was := _view
	_view = {}
	var host := get_host()
	if camera_too and host != null:
		host.call(&"show_view_state", was["camera"])
	show_look(was["look"], true)
	_give_focus((was["focus"] as WeakRef).get_ref() as Control)
	view_ended.emit(reason)


func is_chrome_visible() -> bool:
	return _chrome_shown


## Hide or show all that is no part of the world. Each panel comes back as it was.
func set_chrome_visible(on: bool) -> void:
	if on == _chrome_shown or (not on and not is_viewing()):
		return
	_chrome_shown = on
	if on:
		for row: Array in _chrome_hidden:
			var node: Object = (row[0] as WeakRef).get_ref()
			if node != null:
				node.set(&"visible", row[1])
		_chrome_hidden = []
		_give_focus(_focus_kept.get_ref() as Control if _focus_kept != null else null)
		_focus_kept = null
	else:
		_focus_kept = weakref(_focus_owner())
		for reference: WeakRef in _view["chrome"]:
			var node: Object = reference.get_ref()
			if node != null:
				_chrome_hidden.append([reference, bool(node.get(&"visible"))])
				node.set(&"visible", false)
	# All of them: the district keeps its own marks while the builder drives.
	for row in _hosts:
		var host := (row["host"] as WeakRef).get_ref() as Node
		if host != null:
			host.call(&"set_view_clean", not on)


func frame(selection: bool = true) -> void:
	var host := get_host()
	if host != null:
		host.call(&"frame_view", selection)


func _focus_owner() -> Control:
	return get_viewport().gui_get_focus_owner() if is_inside_tree() else null


func _give_focus(control: Control) -> void:
	if control != null and control.is_inside_tree() and control.is_visible_in_tree() \
			and control.focus_mode != Control.FOCUS_NONE and not control.has_focus():
		control.grab_focus()


# --- depth of field -------------------------------------------------------------


## 0 = everything sharp, 1 = strongly blurred. `point`: what stays sharp; null = what the
## camera looks at, also when it moves. Only within a view.
func set_depth_of_field(amount: float, point: Variant = null) -> void:
	var host := get_host()
	var camera := host.call(&"view_camera") as Camera3D if host != null and amount > 0.0 and is_viewing() else null
	if camera == null:
		_sharpen()
		return
	_blur = clampf(amount, 0.0, 1.0)
	_blur_point = point if point is Vector3 and (point as Vector3).is_finite() else null
	var before: Camera3D = _blur_camera.get_ref() as Camera3D if _blur_camera != null else null
	if before != camera:
		if before != null:
			before.attributes = _blur_before
		_blur_camera = weakref(camera)
		_blur_before = camera.attributes
		camera.attributes = CameraAttributesPractical.new()
	_focus_blur()
	set_process(true)


func get_depth_of_field() -> float:
	return _blur


## Sharp at this pixel of the window. False over the sky.
func focus_at(screen: Vector2) -> bool:
	var host := get_host()
	var point: Variant = host.call(&"view_point_at", screen) if host != null and is_viewing() else null
	if not (point is Vector3):
		return false
	set_depth_of_field(_blur if _blur > 0.0 else 0.5, point)
	return true


func _focus_blur() -> void:
	var camera := _blur_camera.get_ref() as Camera3D if _blur_camera != null else null
	var host := get_host()
	if camera == null or host == null or not camera.is_inside_tree():
		_sharpen()
		return
	var point: Vector3 = _blur_point if _blur_point != null else host.call(&"view_focus")
	var away := maxf(0.5, camera.global_position.distance_to(point))
	var lens := camera.attributes as CameraAttributesPractical
	if lens == null:
		return
	lens.dof_blur_amount = 0.02 + 0.13 * _blur
	lens.dof_blur_far_enabled = true
	lens.dof_blur_far_distance = away * (1.35 - 0.2 * _blur)
	lens.dof_blur_far_transition = away * 0.9
	lens.dof_blur_near_enabled = true
	lens.dof_blur_near_distance = away * (0.6 + 0.2 * _blur)
	lens.dof_blur_near_transition = away * 0.4


func _sharpen() -> void:
	_blur = 0.0
	_blur_point = null
	var camera := _blur_camera.get_ref() as Camera3D if _blur_camera != null else null
	if camera != null:
		camera.attributes = _blur_before
	_blur_camera = null
	_blur_before = null


# --- pictures -------------------------------------------------------------------


## Await it. {ok, path, reason}: `path` as the system knows it, `reason` for the player.
func capture(folder: String = PICTURES) -> Dictionary:
	if not is_viewing():
		return _no_picture("Open the view first.")
	if _capturing:
		return _no_picture("The last picture is still being taken.")
	if folder.is_empty():
		folder = PICTURES
	_capturing = true
	var view := _views
	var shown := _chrome_shown
	set_chrome_visible(false)
	for frame_index in SETTLE_FRAMES:
		await get_tree().process_frame
	var image: Image = null
	# A minimised window keeps its last frame, with the interface still on it.
	var drawn := grab_picture.is_valid() or DisplayServer.window_can_draw()
	var same := is_viewing() and view == _views and not _chrome_shown
	if drawn and same:
		image = _grab()
	_capturing = false
	if is_viewing() and view == _views and shown:
		set_chrome_visible(true)
	if not same:
		return _no_picture("The view was closed before the picture was taken.")
	if image == null or image.is_empty():
		return _no_picture("The picture could not be taken. Bring the game window to the front and try again.")
	return _save_picture(image, folder)


func _grab() -> Image:
	if grab_picture.is_valid():
		return grab_picture.call() as Image
	if DisplayServer.get_name() == "headless":
		return null
	return get_tree().root.get_texture().get_image()


func _save_picture(image: Image, folder: String) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(folder)
	if not DirAccess.dir_exists_absolute(folder):
		return _no_picture("The picture could not be saved: the folder %s cannot be made." % ProjectSettings.globalize_path(folder))
	var stamp := Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
	var path := folder.path_join("blockscape_%s.png" % stamp)
	var count := 1
	while FileAccess.file_exists(path):
		count += 1
		path = folder.path_join("blockscape_%s_%d.png" % [stamp, count])
	if image.save_png(path) != OK:
		return _no_picture("The picture could not be saved in %s." % ProjectSettings.globalize_path(folder))
	return {"ok": true, "path": ProjectSettings.globalize_path(path), "reason": ""}


static func _no_picture(reason: String) -> Dictionary:
	return {"ok": false, "path": "", "reason": reason}


# --- bookmarks ------------------------------------------------------------------


## [{slot, label}] of the places set in this district, for the host that drives now.
func get_bookmarks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var config := _bookmarks()
	for slot in range(1, BOOKMARK_SLOTS + 1):
		var row := _bookmark(config, slot)
		if not row.is_empty():
			out.append({"slot": slot, "label": str(row.get("label", ""))})
	return out


func set_bookmark(slot: int, label: String = "") -> bool:
	var host := get_host()
	if host == null or slot < 1 or slot > BOOKMARK_SLOTS:
		return false
	var config := _bookmarks()
	if config == null:
		return false
	config.set_value(_bookmark_section(), str(slot), {
		"label": label if not label.is_empty() else "View %d" % slot, "place": host.call(&"view_state"),
	})
	return config.save(bookmarks_path) == OK


func go_to_bookmark(slot: int) -> bool:
	var row := _bookmark(_bookmarks(), slot)
	if row.is_empty():
		return false
	get_host().call(&"show_view_state", row["place"])
	return true


func remove_bookmark(slot: int) -> void:
	var config := _bookmarks()
	if config != null and get_host() != null and config.has_section_key(_bookmark_section(), str(slot)):
		config.erase_section_key(_bookmark_section(), str(slot))
		config.save(bookmarks_path)


## Null when the file cannot be read: it is then left alone.
func _bookmarks() -> ConfigFile:
	var config := ConfigFile.new()
	var error := config.load(bookmarks_path)
	return config if error == OK or error == ERR_FILE_NOT_FOUND else null


func _bookmark(config: ConfigFile, slot: int) -> Dictionary:
	if config == null or get_host() == null:
		return {}
	var row: Variant = config.get_value(_bookmark_section(), str(slot), {})
	return row if row is Dictionary and row.get("place") is Dictionary else {}


func _bookmark_section() -> String:
	var script := get_host().get_script() as Script
	return "%s/%s" % [GameState.district_uid, script.get_global_name() if script != null else &""]


# --- feedback -------------------------------------------------------------------


## Tell motion, dust and sound what was just accepted. Damaged rows are dropped.
func post(event: Dictionary) -> void:
	if BuildFeedback.is_sound(event):
		feedback_posted.emit(event)


## Length of a motion: `base`, or 0 with reduced motion.
func motion_seconds(base: float) -> float:
	var environment := ServiceLocator.get_service(EnvironmentService.SERVICE_KEY) as EnvironmentService
	return 0.0 if environment != null and environment.is_reduced_motion() else base
