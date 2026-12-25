extends "../../../wave-0/BM0.1.evidence/probe/common.gd"
## BM10.4b: the seven repairs in the window, real builder and district. Args: UI scale.

var percent := 100
var builder: BlockBuilder
var session: BlockSession
var hud: BlockBuilderHud
var lot: ZoneParcel
var house: BuildingInstance
var drawer: FlyoutDrawer


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	lot = lots()[2]
	house = build_on(lot, design("Cottage", [[Rect2(0, 0, 9, 7), 0, 2, {}]]))
	check(house != null, "a house stands")
	await path_to_door()
	await open()
	await show_link()
	await drag_readout()
	await held_picture()
	await view_strip()
	await swatches()
	await paths()
	await plant_drawer()


## A brick path to the front wall, drawn with the mouse: it gives the house a link.
func path_to_door() -> void:
	var out := lot.frontage_dir
	var side := out.orthogonal()
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z)
	var face := 0.0
	for p in house.get_footprint_world():
		face = maxf(face, (p - middle).dot(-out))
	var wall := middle - out * face
	GameState.set_mode(GameState.Mode.BUILD)
	await frames(5)
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	var aim := wall - out * 4.0
	camera.set_view(Vector3(aim.x, 0, aim.y), 0.0 if out.y < 0 else 180.0, 60.0, 45.0)
	await frames(30)
	BuilderPathChoices.send(&"path_pick:brick")
	await frames(10)
	var tool := ToolService.get_active_tool()
	tool.set_option(&"shape", 1)
	tool.set_option(&"snap", false)
	var from: Vector2 = wall - out * 7.0 + side * 2.0
	var to: Vector2 = wall + side * 2.0 - out * 0.05
	var a := to_screen(Vector3(from.x, TerrainService.get_height_at(from.x, from.y), from.y))
	var b := to_screen(Vector3(to.x, TerrainService.get_height_at(to.x, to.y), to.y))
	move_to(a)
	await frames(3)
	button(a, MOUSE_BUTTON_LEFT, true)
	for i in 8:
		move_to(a.lerp(b, (i + 1) / 8.0), MOUSE_BUTTON_MASK_LEFT, (b - a) / 8.0)
		await frames(2)
	button(b, MOUSE_BUTTON_LEFT, false)
	await frames(60)
	print("INFO paths ", BuilderPathChoices.path_count())
	ToolService.deactivate()
	await frames(10)


func open() -> void:
	builder = lane.open_builder(lane.registry.get_instance(house.id), lot.id)
	await frames(90)
	session = builder.session
	hud = BlockBuilderHud.find_registered()


# 1. "Show" for a link.
func show_link() -> void:
	print("INFO links ", session.link_rows().map(func(row: Dictionary) -> String:
		return "%s %s at %s" % [row.get("id"), row.get("kind"), row.get("position")]))
	var list: Control = hud.find_child("OpeningLinks", true, false)
	var show: Button = null
	for node: Node in list.find_children("show", "Button", true, false):
		if (node as Button).is_visible_in_tree():
			show = node
			break
	check(show != null, "1: a link offers Show")
	var scroll: Node = list.get_parent()
	while scroll != null and not scroll is ScrollContainer:
		scroll = scroll.get_parent()
	if scroll != null:
		(scroll as ScrollContainer).ensure_control_visible(show if show != null else list)
	await frames(10)
	await shot("1_links_%d" % percent)
	if show == null:
		return
	var was := builder.view_state()
	await click(show.get_global_rect().get_center())
	await frames(20)
	check(builder.view_state() != was, "1: a click on Show turns the camera: %s -> %s" % [was, builder.view_state()])
	await shot("1_shown_%d" % percent)
	builder.show_view_state(was)


# 5. The readout of a drag against the status panel, pointer low on the screen.
func drag_readout() -> void:
	builder.frame_building()
	await frames(20)
	session.request_action(&"set_tool", {"value": &"box"})
	await frames(5)
	var room := get_tree().root.get_visible_rect().size
	var from := room * Vector2(0.45, 0.45)
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	var worst := 0.0
	var where := Vector2.ZERO
	var last := from
	for fy: float in [0.55, 0.62, 0.68, 0.74, 0.8, 0.86, 0.92]:
		for fx: float in [0.3, 0.5, 0.65]:
			var to := room * Vector2(fx, fy)
			move_to(to, MOUSE_BUTTON_MASK_LEFT, to - last)
			last = to
			await frames(6)
			var readout: Control = hud._readout
			if not readout.visible:
				continue
			var hit := readout.get_global_rect().intersection(hud._status_panel.get_global_rect())
			if hit.get_area() > worst:
				worst = hit.get_area()
				where = to
	check(worst <= 1.0, "5: the readout stays off the status panel (worst %.0f px2)" % worst)
	var show_at := where if worst > 1.0 else room * Vector2(0.5, 0.8)
	move_to(show_at, MOUSE_BUTTON_MASK_LEFT, show_at - last)
	await frames(10)
	print("INFO readout %s status %s" % [hud._readout.get_global_rect(), hud._status_panel.get_global_rect()])
	await shot("5_readout_%d" % percent)
	key(KEY_ESCAPE)
	button(show_at, MOUSE_BUTTON_LEFT, false)
	await frames(10)


# 2. F12 while a button is held.
func held_picture() -> void:
	session.request_action(&"set_tool", {"value": &"box"})
	await frames(5)
	var room := get_tree().root.get_visible_rect().size
	var from := room * Vector2(0.45, 0.45)
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	var to := from + Vector2(90, 50)
	move_to(to, MOUSE_BUTTON_MASK_LEFT, to - from)
	await frames(6)
	check(builder.has_held_gesture(), "2: a drag is held")
	key(KEY_F12)
	await frames(30)
	check(builder.has_held_gesture(), "2: F12 leaves the drag held")
	print("INFO said '%s'" % get_tree().root.get_node("PhotoMode").get_message())
	await shot("2_after_f12_%d" % percent)
	key(KEY_ESCAPE)
	button(to, MOUSE_BUTTON_LEFT, false)
	session.request_action(&"set_tool", {"value": &"select"})
	await frames(10)


# 3. The View panel after messages.
func view_strip() -> void:
	var view: PhotoMode = get_tree().root.get_node("PhotoMode")
	view.open()
	await frames(10)
	var panel: Control = view.find_child("ViewControls", true, false)
	await click((view.find_child("TakePicture", true, false) as Control).get_global_rect().get_center())
	await frames(40)
	await click((view.find_child("Bookmark1", true, false) as Control).get_global_rect().get_center())
	await frames(10)
	view.close()
	await frames(10)
	view.open()
	await frames(20)
	var column: Control = panel.get_child(0)
	var rows := column.get_children().filter(func(child: Node) -> bool: return child is HFlowContainer)
	var strip := panel.get_global_rect().end.y - (rows.back() as Control).get_global_rect().end.y
	for child: Control in column.get_children():
		print("INFO view row %s visible=%s %s min %s" % [child.get_class(), child.visible, child.get_global_rect(), child.get_combined_minimum_size()])
	print("INFO view panel %s min %s style %s/%s" % [panel.get_global_rect(), panel.get_combined_minimum_size(),
		panel.get_theme_stylebox("panel").get_margin(SIDE_TOP), panel.get_theme_stylebox("panel").get_margin(SIDE_BOTTOM)])
	check(strip < 16.0, "3: opened after a message, no empty strip below the rows (%.0f)" % strip)
	await shot("3_view_%d" % percent)
	view.close()
	await frames(10)


# 7. Colour swatches still move their tick when one is chosen.
func swatches() -> void:
	session.select_mass(1)
	await frames(5)
	for tab: Button in hud._inspector.find_children("*", "Button", true, false):
		if tab.text == "Finish" and tab.is_visible_in_tree():
			await click(tab.get_global_rect().get_center())
	await frames(10)
	var shown: Array = []
	for group: String in ["_paint_buttons", "_trim_buttons", "_accent_buttons", "_roof_color_buttons"]:
		for one: Button in (hud.get(group) as Dictionary).values():
			if one.is_visible_in_tree():
				shown.append(one)
	for style: Button in hud._inspector.find_children("*", "Button", true, false):
		if style.has_meta("color") and style.is_visible_in_tree() and not style in shown:
			shown.append(style)
	print("INFO swatches shown %d" % shown.size())
	if shown.size() > 2:
		await click((shown[2] as Button).get_global_rect().get_center())
		await frames(20)
	await shot("7_swatch_%d" % percent)


# 6. Several paths chosen from the builder.
func paths() -> void:
	var said: Array = []
	var listen := func(_level: int, text: String) -> void: said.append(text)
	EventBus.toast.connect(listen)
	for surface: String in ["gravel", "brick", "flagstone", "gravel"]:
		if not builder.is_open():
			await open()
		if said.is_empty():
			builder.session.select_mass(1)
			hud._step_floors(1)
			await frames(10)
		print("INFO mode %s dirty %s" % [builder.session.mode, builder.session.dirty])
		hud._choose_path(StringName("path_pick:" + surface))
		await frames(30)
		key(KEY_ESCAPE)
		await frames(10)
	EventBus.toast.disconnect(listen)
	var cards: Array = []
	for label: Label in get_tree().root.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text.contains("kept"):
			cards.append(label.text)
	print("INFO toasts said %s" % [said])
	print("INFO cards %s" % [cards])
	var about := said.filter(func(text: String) -> bool: return text.contains("kept"))
	check(about.size() <= 1, "6: the kept design is said once, not %d times" % about.size())
	check(cards.size() <= 1, "6: one notice about the kept draft, not %d" % cards.size())
	await shot("6_notices_%d" % percent)


# 4. The plant drawer.
func plant_drawer() -> void:
	if builder.is_open():
		session.request_action(&"close")
		await frames(30)
	ToolService.deactivate()
	drawer = main.find_child("FlyoutDrawer", true, false)
	drawer.open_with(&"landscape")
	await frames(20)
	drawer.select_tab(&"plants")
	await frames(30)
	var shown := 0
	var total := 0
	var clip: Control = null
	for tile: ToolTile in drawer.find_children("*", "ToolTile", true, false):
		if not tile.is_visible_in_tree() or tile.is_queued_for_deletion():
			continue
		total += 1
		if clip == null:
			var above: Node = tile.get_parent()
			while above != null and not above is ScrollContainer:
				above = above.get_parent()
			clip = above
		if clip != null and clip.get_global_rect().grow(1.0).encloses(tile.get_global_rect()):
			shown += 1
	for part: String in ["_items_column", "_utility", "_pager", "_tiles", "_section_picker", "_subs", "_categories", "_hint", "_search"]:
		var node: Variant = drawer.get(part)
		if node is Control:
			print("INFO part %s visible=%s %s min %s" % [part, node.visible, node.get_global_rect(), node.get_combined_minimum_size()])
	print("INFO drawer %s shown %d of %d, clip %s" % [drawer.get_global_rect(), shown, total, clip.get_global_rect() if clip != null else Rect2()])
	check(percent < 150 or shown > 2, "4: more than two plant tiles (%d)" % shown)
	await shot("4_plants_%d" % percent)
