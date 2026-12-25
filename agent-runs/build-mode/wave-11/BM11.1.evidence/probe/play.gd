extends "res://agent-runs/build-mode/wave-11/BM11.7.evidence/probe/bulldoze2.gd"
## Helpers of the last gate: the title, the game menu, the road plan panel, the whole saved world.


func run() -> void:
	pass


## From the title screen by its own buttons, as a player starts. Main stands afterwards.
func from_title(buttons: Array) -> void:
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")
	await frames(60)
	for text: String in buttons:
		check(await press_button(text), "title: %s" % text)
		await frames(20)
	await frames(60)
	await grab()


## Everything a probe holds of the running game, again after a scene change or a load.
func grab() -> void:
	main = get_tree().current_scene
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	parcels = ServiceLocator.get_service(&"parcels")
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	rig = main.get_node("%RTSCamera3D")
	net = RoadService.get_network()
	road = main.find_children("*", "RoadTool", true, false)[0]


func panel(text: String) -> bool:
	for one: Button in hud.find_children("*", "Button", true, false):
		if one.is_visible_in_tree() and one.text.begins_with(text) and not one.disabled:
			await click(one.get_global_rect().get_center())
			await frames(8)
			return true
	print("INFO no button ", text)
	return false


func save_by_menu() -> void:
	EventBus.action_requested.emit(&"open_game_menu", null)
	await frames(10)
	check(await press_button("Save as new"), "the menu saves")
	await frames(30)


## The newest save by Esc's menu, its list and its row.
func load_by_menu(answer := "Don't save") -> void:
	var slot := StringName(str(SaveService.list_slots()[0]["slot"]))
	for row in SaveService.list_slots():
		if not str(row["slot"]).contains("auto"):
			slot = StringName(str(row["slot"]))
			break
	EventBus.action_requested.emit(&"open_game_menu", null)
	await frames(10)
	check(await press_button("Load…"), "the menu has a list of saves")
	await frames(10)
	var list := hud.get_save_list_panel()
	check(list != null and list.get_load_button(slot) != null, "the save %s is in it" % slot)
	if list == null or list.get_load_button(slot) == null:
		return
	await click(list.get_load_button(slot).get_global_rect().get_center())
	await frames(10)
	if await press_button(answer):
		print("INFO asked about unsaved work")
	await frames(90)
	await grab()


## A load writes empty lists without their type and fills empty objectives: no difference to a player.
func compare(a: Dictionary, b: Dictionary, what: String) -> void:
	var plain := func(all: Dictionary) -> Dictionary:
		var out := {}
		for id: Variant in all:
			out[id] = str(all[id]).replace("\n", " ").replace("Array[float]([])", "[]").replace('"objectives": { "completed": {}, "days_held": {}, "last_day": 0, "progress": {}, "seen_day": false }', '"objectives": {}')
		return out
	super(plain.call(a), plain.call(b), what)
