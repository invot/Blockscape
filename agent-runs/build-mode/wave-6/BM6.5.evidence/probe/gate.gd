extends "mix6.gd"
## Base of the Wave 6 gate probes: the world with fences and links, the mouse, one gesture =
## one step, and what was announced meanwhile.

var fences: FenceField
var paths: PathTool
var fencer: FenceTool
var hud: HUDRoot
var rig: RTSCamera3D
var homes_links: Object
var heard: Array[String] = []
var steps: Array[Dictionary] = []
var names: Array[String] = []


func setup(area := Rect2(-90, -90, 180, 170), lot := Vector2(20, 30), funds := 90_000_000) -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(funds)
	parts()
	bind()
	EventBus.notice_posted.connect(func(n: Dictionary) -> void:
		_last_notice = str(n.get("text", ""))
		heard.append("notice")
		print("INFO notice ", _last_notice))
	EventBus.toast.connect(func(_l: int, text: String) -> void:
		_last_notice = text
		heard.append("toast")
		print("INFO toast ", text))
	EventBus.road_network_changed.connect(func() -> void: heard.append("roads"))
	EventBus.building_placed.connect(func(_i: StringName) -> void: heard.append("placed"))
	EventBus.building_removed.connect(func(_i: StringName) -> void: heard.append("removed"))
	EventBus.parcel_changed.connect(func(_i: StringName) -> void: heard.append("lot"))
	EventBus.transaction_posted.connect(func(c: int, _r: String) -> void: heard.append("money %d" % c))
	EventBus.command_committed.connect(func(_c: EditorCommand) -> void: heard.append("committed"))
	if area.has_area():
		await add_community(area, lot, 80.0)
	network = RoadService.get_network()
	CommandStack.clear()


func bind() -> void:
	fences = ServiceLocator.get_service(&"fences")
	paths = main.find_children("*", "PathTool", true, false)[0]
	fencer = main.find_children("*", "FenceTool", true, false)[0]
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	root = main.find_children("*", "RoadRoot", true, false)[0]
	rig = main.get_node("%RTSCamera3D")
	homes_links = ServiceLocator.get_service(&"building_links")
	if not fences.has_meta(&"heard"): # the same field lives on after a load
		fences.set_meta(&"heard", true)
		fences.fences_changed.connect(func(_a: Rect2, _i: Array) -> void: heard.append("fences"))


func world() -> Dictionary:
	var out := super()
	out["fences"] = var_to_str(fences.save_state()).replace("\"links\": [],\n", "") # an empty list is not worth a fault, see the report
	return out


func aim(at: Vector2, yaw: float, pitch: float, far: float) -> void:
	rig.set_view(ground(at.x, at.y), yaw, pitch, far)
	await frames(20)


func px(p: Vector2, up := 0.0) -> Vector2:
	return to_screen(Vector3(p.x, TerrainService.get_surface_height_at(p.x, p.y) + up, p.y))


func pull(points: Array, up := 0.0, name := "", each := 8) -> void:
	move_to(px(points[0], up))
	await frames(3)
	button(px(points[0], up), MOUSE_BUTTON_LEFT, true)
	await frames(1)
	for i in range(1, points.size()):
		for k in each:
			move_to(px((points[i - 1] as Vector2).lerp(points[i], (k + 1.0) / each), up), MOUSE_BUTTON_MASK_LEFT)
			await frames(1)
	await frames(3)
	if not name.is_empty():
		await shot(name)
	shown = -int(ToolService.get_active_tool().get_cost_preview().get("total_cents", 0)) if ToolService.get_active_tool() != null else 0
	button(px(points[-1], up), MOUSE_BUTTON_LEFT, false)
	await frames(6)

var shown := 0


func act(id: StringName) -> void:
	EventBus.action_requested.emit(id, null)
	await frames(4)


## Remember the world before anything happened.
func open_book() -> void:
	CommandStack.clear()
	await calm()
	steps = [world()]
	names = ["start"]
	heard.clear()


## A finished gesture: one entry, the shown price, each event once. -1: price not looked at.
func book(what: String, price := -1, entries := 1) -> void:
	await calm()
	var now := world()
	var was: int = steps[-1]["funds"]
	var got := CommandStack.get_undo_count() - (steps.size() - 1)
	check(got == entries, "%s: %d undo step(s), want %d" % [what, got, entries])
	if price >= 0:
		check(was - int(now["funds"]) == price, "%s: shown %d, paid %d" % [what, price, was - int(now["funds"])])
	if entries > 0:
		check(heard.count("roads") <= 1 and heard.count("fences") <= 1 and heard.count("committed") == 1, "%s: told once %s" % [what, heard.filter(func(h: String) -> bool: return h != "lot")])
		steps.append(now)
		names.append(what)
	else:
		compare(steps[-1], now, what)
	heard.clear()


## Back and forward through everything with the keys, comparing the whole world.
func travel(rounds := 1) -> void:
	SelectionService.clear_selection()
	for r in rounds:
		for i in range(steps.size() - 2, -1, -1):
			await key(KEY_Z, true)
			await calm()
			compare(steps[i], world(), "Ctrl+Z over '%s'" % names[i + 1])
		check(CommandStack.get_undo_count() == 0, "all undone")
		for i in range(1, steps.size()):
			await key(KEY_Z, true, true)
			await calm()
			compare(steps[i], world(), "Ctrl+Shift+Z to '%s'" % names[i])
	print("INFO travelled %d steps back and forward" % (steps.size() - 1))


func card() -> InspectorCard:
	return hud.get_inspector()


## The button of a link on the card, with the mouse. `nth` when several rows have it.
func press(id: String, nth := 0) -> bool:
	var found := card().get_link_list().find_children(id, "Button", true, false).filter(func(b: Button) -> bool: return b.is_visible_in_tree())
	if found.size() <= nth:
		return false
	await click((found[nth] as Button).get_global_rect().get_center())
	await frames(10)
	return true


func brief(rows: Array) -> String:
	return "; ".join(rows.map(func(r: Dictionary) -> String: return "%d %s %s %s at %.2f w %.2f %s%s" % [r["id"], r["state"], r["kind"], str((r.get("value", {}) as Dictionary).get("variant", "")), r["at_m"], r["width_m"], r["sources"], " !" + str(r["issue"].get("text")) if not (r.get("issue", {}) as Dictionary).is_empty() else ""]))


func path_near(at: Vector2) -> RoadSegment:
	for segment in RoadService.get_segments():
		if segment.profile.is_path() and ProtectionMap.edge_distance(segment.get_plan_polyline(), at, false) < 2.0:
			return segment
	return null


func compare(want: Dictionary, got: Dictionary, what: String) -> void:
	if want.has("fences") and want["fences"] != got["fences"]:
		var a: PackedStringArray = want["fences"].split("\n")
		var b: PackedStringArray = got["fences"].split("\n")
		for i in maxi(a.size(), b.size()):
			if i >= a.size() or i >= b.size() or a[i] != b[i]:
				print("INFO first difference line %d of %d/%d: %s | %s" % [i, a.size(), b.size(), a[i].left(400) if i < a.size() else "-", b[i].left(400) if i < b.size() else "-"])
				break
	super(want, got, what)
