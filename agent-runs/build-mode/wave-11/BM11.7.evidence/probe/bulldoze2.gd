extends "ui.gd"
## The bulldozer's kinds, refusals, the marquee, night, and a whole community and back.

var tool: DemolishTool
var ghost: GhostPreview

func chip(text: String) -> void:
	for b in main.find_children("*", "ToolOptionsBar", true, false)[0].find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			await click((b as Control).get_global_rect().get_center())
			await frames(6)
			var now := main.find_children("*", "ToolOptionsBar", true, false)[0].find_children("*", "Button", true, false).filter(func(c: Button) -> bool: return c.text == text and c.is_visible_in_tree())
			check(not now.is_empty() and (now[0] as Button).button_pressed, "one click chooses %s" % text)
			return
	check(false, "a button %s is there" % text)

func marks() -> String:
	return str(Array(ghost.get_removal().get_keys()).map(func(k: String) -> String: return k.get_slice(" ", 0))) if ghost.get_removal() != null else "[]"

func say(name: String) -> void:
	var over: MarqueeOverlay = main.find_children("*", "MarqueeOverlay", true, false)[0]
	print("INFO %s: hovered %s marks %s problem '%s' note '%s'" % [name, tool.get_hovered(), marks(), tool.get_cost_preview().get("reason", ""), over.get_note()])
	await picture(name)

func world_state() -> Dictionary:
	var out := {}
	for id in SaveService.collect_save().sections:
		out[id] = var_to_str(sorted(SaveService.collect_save().sections[id]))
	out["money"] = str(EconomyManager.get_balance_cents())
	return out

## The order of a list is no difference: a house that comes back stands last in it.
func sorted(value: Variant) -> Variant:
	if value is Array and not value.is_empty() and value[0] is Dictionary and value[0].has("id"):
		var list: Array = (value as Array).duplicate()
		list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
		return list
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			if key != "revision": # counts changes, never goes back
				out[key] = sorted(value[key])
		return out
	return value


func run() -> void:
	await begin()
	var parcels: ParcelManager = ServiceLocator.get_service(&"parcels")
	var area := parcels.add_community(PackedVector2Array([Vector2(-60, -100), Vector2(60, -100), Vector2(60, -40), Vector2(-60, -40)]), "Loose")
	var loose := ZoneParcel.new()
	loose.id = &"parcel_loose"
	loose.community_id = area
	loose.assign_polygon(PackedVector2Array([Vector2(-20, -80), Vector2(5, -80), Vector2(5, -50), Vector2(-20, -50)]), 0.0)
	print("INFO loose lot ", CommandStack.commit(ZoneCommand.create(parcels, loose)))
	await town()
	await mode(GameState.Mode.BUILD)
	await strip(&"demolish")
	tool = ToolService.get_active_tool()
	ghost = tool.ghost
	await aim(Vector2(-6, 18), 25.0, 45.0, 14.0)
	await go(Vector2(-14, 20))
	await say("e_bench")
	await point_px(px(Vector2(0, 10)))
	await say("e_gate")
	await aim(Vector2(-8, -65), 25.0, 50.0, 70.0)
	await chip("Zoned lots")
	await go(Vector2(-8, -65))
	await say("e_lot_loose")
	var fee := -EconomyManager.get_balance_cents()
	var shown := int(tool.get_cost_preview()["total_cents"])
	await tick(Vector2(-8, -65))
	check(fee + EconomyManager.get_balance_cents() == shown and shown > 0, "the refund shown (%d) is the refund paid" % shown)
	await key(KEY_Z, true)
	var empty_lot := lots()[lots().size() - 1]
	await aim(empty_lot.get_centroid(), 25.0, 50.0, 70.0)
	await go(empty_lot.get_centroid())
	await say("e_lot_planned")
	await chip("Roads")
	var home := Vector2(houses[1].transform.origin.x, houses[1].transform.origin.z)
	var street: RoadSegment = RoadService.get_segment(RoadService.nearest_segment(home, 60.0)["segment_id"])
	var mid := street.sample_point(street.get_length() * 0.6)
	await aim(home, 25.0, 45.0, 60.0)
	await go(Vector2(mid.x, mid.z))
	await say("e_road_houses")
	await chip("Everything")
	await chip("Marquee")
	await aim(home, 25.0, 60.0, 90.0)
	await point_px(Vector2(520, 330))
	button(Vector2(520, 330), MOUSE_BUTTON_LEFT, true)
	for i in 14:
		var event := InputEventMouseMotion.new()
		event.position = Vector2(520, 330).lerp(Vector2(1180, 660), (i + 1) / 14.0)
		event.global_position = event.position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		get_tree().root.push_input(event, true)
		await frames(2)
	await frames(12)
	var marked := ghost.get_removal().get_keys()
	await say("e_marquee")
	var had := world_state()
	var count := CommandStack.get_undo_count()
	button(Vector2(1180, 660), MOUSE_BUTTON_LEFT, false)
	await frames(10)
	print("INFO marked %d, undo entries %d" % [marked.size(), CommandStack.get_undo_count() - count])
	await picture("e_marquee_done")
	await key(KEY_Z, true)
	await frames(10)
	compare(had, world_state(), "marquee and undo")
	await chip("Drag")
	await chip("Communities")
	var middle := Vector2(0, 110)
	await aim(middle, 20.0, 55.0, 220.0)
	await go(middle)
	await say("e_community_full")
	await tick(middle)
	for house in houses:
		tool.demolish(house)
	houses.clear()
	await go(middle + Vector2(3, 0))
	await say("e_community")
	had = world_state()
	for i in 2: # a double click
		press(at, true)
		await frames(1)
		press(at, false)
		await frames(1)
	check(parcels.get_communities().size() == 2, "a double click removes nothing")
	await frames(4)
	await say("e_community_armed")
	await go(Vector2(0, 10))
	print("INFO moved off: note '%s'" % tool.get_pointer_note())
	await go(middle)
	check(tool.get_pointer_note().is_empty(), "leaving it disarms")
	await tick(middle)
	await get_tree().create_timer(0.8).timeout
	await tick(middle)
	await frames(20)
	check(parcels.get_communities().size() == 1, "the second click removes it")
	await say("e_community_gone")
	await key(KEY_Z, true)
	await frames(30)
	compare(had, world_state(), "community and undo")
	await go(middle)
	await picture("e_community_back")
	var stage: Object = main.find_children("*", "PresentationService", true, false).front() if not main.find_children("*", "PresentationService", true, false).is_empty() else ServiceLocator.get_service(&"presentation")
	if stage != null:
		stage.call("show_look", &"night", true)
	await frames(30)
	await chip("Everything")
	await aim(Vector2(-5, 15), 25.0, 45.0, 25.0)
	await go(Vector2(2, 20))
	await say("e_night_tree")
	await go(Vector2(-12, 10))
	await say("e_night_fence")
	var second := RoadService.get_segments()[RoadService.get_segments().size() - 1]
	mid = second.sample_point(second.get_length() * 0.5)
	await aim(Vector2(mid.x, mid.z), 25.0, 45.0, 90.0)
	await go(Vector2(mid.x, mid.z))
	await say("e_night_road")

func compare(a: Dictionary, b: Dictionary, what: String) -> void:
	var differ: Array = []
	for id: Variant in a:
		if a[id] != b.get(id):
			differ.append(id)
			var i := 0
			while i < mini(a[id].length(), str(b.get(id)).length()) and a[id][i] == str(b.get(id))[i]:
				i += 1
			print("INFO %s differs at %d: %s <> %s" % [id, i, a[id].substr(maxi(i - 80, 0), 200).replace("\n", " "), str(b.get(id)).substr(maxi(i - 80, 0), 200).replace("\n", " ")])
	check(differ.is_empty(), "%s leave the saved world as it was %s" % [what, differ])
