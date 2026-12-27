extends "ui.gd"
## Zone community areas as a player meets them: drawn by the Zone community tool, then
## hovered, refused and removed by the Bulldoze tool under Communities, with Ctrl+Z and
## a real save and load in the window. The lot inside the area is test setup by code.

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


func marks() -> Array:
	if ghost.get_removal() == null or not ghost.is_visible():
		return []
	return Array(ghost.get_removal().get_keys())


func note() -> String:
	for node in main.find_children("*", "MarqueeOverlay", true, false):
		if node.has_method(&"get_note"):
			return str(node.call(&"get_note"))
	return tool.get_pointer_note()


func say(name: String) -> void:
	print("INFO %s: hovered %s marks %s problem '%s' note '%s'" % [name, tool.get_hovered(), marks(), tool.get_cost_preview().get("reason", ""), note()])
	await picture(name)


func run() -> void:
	await begin()
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	# The Zones category waits for a community; a planned one in the east corner opens it.
	await add_community(Rect2(40, 40, 120, 120), Vector2(18, 28))
	check(parcels.get_community_count() >= 1, "a community exists: %d" % parcels.get_community_count())
	await mode(GameState.Mode.COMMUNITY)
	if tiles().is_empty():
		await mode(GameState.Mode.COMMUNITY)
	await tap("Zones")
	check(await tap("Paint zones"), "the Paint zones tile by click")
	check(ToolService.get_active_tool() != null and ToolService.get_active_tool() is CommunityTool, "the Zone community tool is active")
	await aim(Vector2(-45, 30), 20.0, 55.0, 140.0)
	var before := parcels.get_communities().size()
	await go(Vector2(-75, 5), false, 6)
	press(Vector2(-75, 5), true)
	await go(Vector2(-25, 55), true, 8)
	press(Vector2(-25, 55), false)
	await frames(20)
	check(parcels.get_communities().size() == before + 1, "a zone area is drawn by mouse (%d to %d)" % [before, parcels.get_communities().size()])
	var area: Dictionary = parcels.get_communities().back()
	var area_id: StringName = area["id"]
	var area_name := str(area.get("name", ""))
	print("INFO area ", area_id, " ", area_name, " ", area.get("polygon"))
	var middle := Vector2(-50, 25)
	# One lot inside, so the Zone community tool's own rule can be seen at the pointer.
	var lot := ZoneParcel.new()
	lot.id = &"parcel_zone_probe"
	lot.zone = ZoneParcel.Zone.RESIDENTIAL
	lot.community_id = area_id
	lot.assign_polygon(PackedVector2Array([Vector2(-65, 20), Vector2(-45, 20), Vector2(-45, 40), Vector2(-65, 40)]), 0.0)
	check(CommandStack.commit(ZoneCommand.create(parcels, lot)), "a lot is put inside the area")
	await mode(GameState.Mode.BUILD)
	await strip(&"demolish")
	tool = ToolService.get_active_tool() as DemolishTool
	ghost = tool.ghost
	await chip("Communities")
	await go(middle)
	var expect := "The community %s still has lots. Remove them first, then try again." % area_name
	check(tool.get_hovered() is RemovableCommunity and (tool.get_hovered() as RemovableCommunity).zoned, "the zoned area is under the pointer")
	check(marks().is_empty(), "with a lot inside it is not marked")
	check(tool.get_pointer_note() == expect, "and the reason stands beside the pointer: '%s'" % tool.get_pointer_note())
	await say("z_refused")
	await tick(middle)
	check(not parcels.get_community(area_id).is_empty(), "a click removes nothing while the lot is there")
	# Take the lot out, as a player would with the Zoned lots kind or the Lots tool.
	CommandStack.commit(ZoneCommand.erase(parcels, [parcels.get_parcel(&"parcel_zone_probe")] as Array[ZoneParcel]))
	await frames(10)
	await go(Vector2(-10, 15))
	await go(middle)
	check(marks() == ["community %s" % area_id], "without the lot the area is marked in red: %s" % [marks()])
	check(tool.get_pointer_note().is_empty(), "and nothing refuses")
	await chip("Everything")
	await go(middle)
	check(marks().is_empty() and tool.get_hovered() == null, "Everything leaves the zoned area")
	await chip("Zoned lots")
	await go(middle)
	check(marks().is_empty() and tool.get_hovered() == null, "Zoned lots leaves the zoned area")
	await chip("Communities")
	await go(Vector2(-10, 15))
	await go(middle)
	check(marks() == ["community %s" % area_id], "Communities marks it again")
	await say("z_marked")
	await tick(middle)
	check(tool.is_armed(), "the first click asks")
	check(note().begins_with("Click again to remove %s" % area_name), "the note says what a second click does: '%s'" % note())
	await say("z_armed")
	await go(Vector2(-10, 15))
	check(not tool.is_armed(), "moving off disarms it")
	check(not parcels.get_community(area_id).is_empty(), "and still nothing is gone")
	await go(middle)
	await tick(middle)
	await get_tree().create_timer(0.8).timeout
	await tick(middle)
	await frames(20)
	check(parcels.get_community(area_id).is_empty(), "the second click removes the zoned area")
	await say("z_gone")
	await key(KEY_Z, true)
	await frames(30)
	check(parcels.get_community(area_id) == area, "Ctrl+Z brings the area back with the same row")
	await go(middle)
	check(marks() == ["community %s" % area_id], "and the pointer marks it again")
	await say("z_back")
	# Gone again, then a real save and load in a slot of the scratch profile.
	await frames(10)
	await tick(middle)
	await get_tree().create_timer(0.8).timeout
	await tick(middle)
	await frames(20)
	check(parcels.get_community(area_id).is_empty(), "removed again")
	var slot := SaveService.next_free_slot()
	check(SaveService.save_slot(slot) == OK, "saved in a slot: %s" % slot)
	CommandStack.undo()
	await frames(10)
	check(not parcels.get_community(area_id).is_empty(), "undo brings it back before the load")
	check(SaveService.load_slot(slot) == OK, "the slot loads")
	await frames(30)
	check(parcels.get_community(area_id).is_empty(), "the removed area stays gone after the load")
	await picture("z_loaded")
