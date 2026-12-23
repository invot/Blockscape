extends "res://tests/TestCase.gd"
## BM4.4: the info card giving way, the drag readout and pending price, and
## setting cards in a narrow drawer.

const FitCard := preload("res://ui/flyout/fit_card.gd")
const Readout := preload("res://ui/build_mode/bm3_3_h/gesture_readout.gd")


class Thing:
	extends RefCounted

	func get_inspect_rows() -> Array:
		return [{"label": "Use", "value": "Home"}]


class Session:
	extends RefCounted
	signal changed
	signal message_posted(text: String)


func test_info_card_gives_way_and_comes_back() -> void:
	var card := InspectorCard.new()
	var thing := Thing.new()
	check_true(card.show_target(thing), "shows")
	card.set_suppressed(true)
	check_false(card.visible, "hidden while crowded")
	check_eq(card.get_target(), thing as Object, "keeps its target")
	card.show_target(thing)
	check_false(card.visible, "the next pick stays hidden")
	card.set_suppressed(false)
	check_true(card.visible, "comes back")
	card.free()


class Group:
	extends RefCounted
	var members: Array[Object] = []

	func get_group() -> Array[Object]:
		return members


func test_info_card_gives_way_to_a_group_and_to_shift() -> void:
	var shared: Object = ServiceLocator.get_service(&"interaction")
	var group := Group.new()
	ServiceLocator.register(&"interaction", group)
	var hud := (load("res://ui/HUDRoot.gd") as GDScript).new() as Control
	var card := InspectorCard.new()
	hud.set("_inspector", card)
	card.show_target(Thing.new())
	hud.call("sync_card_room")
	check_true(card.visible, "one pick keeps the card")
	group.members = [Thing.new(), Thing.new()]
	hud.call("sync_card_room")
	check_false(card.visible, "a group hides it")
	group.members = []
	hud.call("sync_card_room")
	check_true(card.visible, "an emptied group brings it back")
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.pressed = true
	hud.call("_track_shift", shift)
	check_false(card.visible, "Shift hides it")
	var motion := InputEventMouseMotion.new()
	hud.call("_track_shift", motion)
	check_true(card.visible, "a later event without Shift brings it back")
	card.free()
	hud.free()
	if shared != null:
		ServiceLocator.register(&"interaction", shared)
	else:
		ServiceLocator.unregister(&"interaction", group)


func test_readout_sits_away_from_the_middle() -> void:
	var room := Vector2(1000, 600)
	var box := Vector2(200, 80)
	var low_right := Readout.spot(Vector2(600, 400), box, room)
	check_true(low_right.x > 600.0 and low_right.y > 400.0, "right of and under a low right pointer")
	var top_left := Readout.spot(Vector2(400, 200), box, room)
	check_true(top_left.x + box.x < 400.0 and top_left.y + box.y < 200.0, "left of and over a high left one")
	var corner := Readout.spot(Vector2(10, 10), box, room)
	check_true(Rect2(Vector2.ZERO, room).encloses(Rect2(corner, box)), "stays on screen")
	check_false(Rect2(corner, box).has_point(Vector2(10, 10)), "and off the pointer")
	var taken := Rect2(620, 420, 200, 30)
	check_false(Rect2(Readout.spot(Vector2(600, 400), box, room, taken), box).intersects(taken), "clear of the refusal")


func test_pending_price_follows_a_held_drag() -> void:
	var hud := BlockBuilderHud.new()
	hud._cost = Label.new()
	hud._cost_caption = Label.new()
	var money := VBoxContainer.new()
	money.add_child(hud._cost)
	money.add_child(hud._cost_caption)
	hud._state = {"cost_cents": 500000, "applied_state": &"new",
		"site_status": {"charge_cents": 700000}}
	hud._show_cost()
	var resting := hud._cost.text
	check_eq(resting, HudFormat.format_money_whole(700000), "the lot quote at rest")
	hud._gesture = {"held": true, "cost_cents": 600000, "cost_delta_cents": 100000}
	hud._show_cost()
	check_eq(hud._cost.text, "about " + HudFormat.format_money_whole(800000), "quote plus the drag")
	hud._gesture = {}
	hud._show_cost()
	check_eq(hud._cost.text, resting, "cancelling restores it")
	money.free()
	hud.free()


func test_a_card_too_wide_for_the_band_keeps_its_control() -> void:
	var card := FitCard.new()
	get_tree_root().add_child(card)
	var check := CheckButton.new()
	card.setup("Pan speed", "How fast the camera pans across the whole district and back", check)
	var wide := card.get_combined_minimum_size().x
	card.set_narrow(true, 182.0)
	var narrow := card.get_combined_minimum_size()
	check_true(card.is_narrow() and narrow.x < wide, "narrower: %s from %s" % [narrow.x, wide])
	check_lt(narrow.y, float(Tokens.CONTENT_BAND_H) + 1.0, "still fits the band's height")
	check_eq(card.get_control(), check as Control, "same control")
	check_eq(card.tooltip_text, "How fast the camera pans across the whole district and back", "description in the tooltip")
	card.set_narrow(false)
	check_eq(card.get_combined_minimum_size().x, wide, "widens again")
	card.free()


func _row(tree: Array, category: StringName, id: StringName) -> Dictionary:
	for entry: Dictionary in tree:
		if entry["id"] == category:
			for row: Dictionary in entry["items"]:
				if row.get("id", &"") == id:
					return row
	return {}


func test_nature_settings_change_what_is_drawn_and_nothing_else() -> void:
	var shared := ServiceLocator.get_service(&"environment") as EnvironmentService
	var own := EnvironmentService.new()
	own.settings_path = session_dir("bm4_4") + "_settings.cfg"
	DirAccess.make_dir_recursive_absolute(own.settings_path.get_base_dir())
	ServiceLocator.register(&"environment", own)
	var tree := FlyoutContent.settings_tree({"music": {}, "display": {}, "prefs": {}})
	check_eq(int(_row(tree, &"graphics", &"graphics_plant_detail").get("current", -1)),
		BuilderNatureSettings.QUALITIES.find(EnvironmentService.DEFAULT_QUALITY), "the default level")
	check_eq(_row(tree, &"graphics", &"access_reduced_motion").get("current"), false, "full motion by default")
	var speed := GameClock.speed_index
	check_true(FlyoutContent.apply_setting_control(&"graphics_plant_detail", 0), "quality applies")
	check_true(FlyoutContent.apply_setting_control(&"access_reduced_motion", true), "reduced motion applies")
	check_eq(own.get_quality(), &"low", "service has low")
	check_true(own.is_reduced_motion(), "service damps the plants")
	check_eq(GameClock.speed_index, speed, "the game is not paused")
	check_false(FlyoutContent.apply_setting_control(&"graphics_plant_detail", 7), "no such level")
	tree = FlyoutContent.settings_tree({"music": {}, "display": {}, "prefs": {}})
	check_eq(int(_row(tree, &"graphics", &"graphics_plant_detail").get("current", -1)), 0, "the card reads it back")
	ServiceLocator.register(&"environment", shared)
	own.free()
