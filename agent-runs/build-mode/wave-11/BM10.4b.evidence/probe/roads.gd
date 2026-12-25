extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM10.4b: the merged road panels against the drawer, the status cards and the builder.

var percent := 100


func run() -> void:
	percent = int(arg(1, "150"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var hud: Node = main.find_child("HUD", true, false)
	var drawer: FlyoutDrawer = main.find_child("FlyoutDrawer", true, false)
	drawer.open_with(&"landscape")
	await frames(20)
	drawer.select_tab(&"roads")
	await frames(30)
	var network := RoadService.get_network()
	var segment: RoadSegment = null
	for one in network.get_segments():
		if segment == null or one.get_length() > segment.get_length():
			segment = one
	var arms := {}
	for one in network.get_segments():
		for id: StringName in [one.start_node_id, one.end_node_id]:
			arms[id] = int(arms.get(id, 0)) + 1
	var junction: StringName = &""
	for id: StringName in arms:
		if arms[id] >= 3:
			junction = id
			break
	var tile: Control = null
	for one: Node in drawer.find_children("*", "", true, false):
		if one is RoadThumbTile and (one as Control).is_visible_in_tree():
			tile = one
			break
	check(tile != null, "a road tile")
	if tile != null:
		await click(tile.get_global_rect().get_center())
	var out := get_tree().root.get_visible_rect().size
	move_to(out * Vector2(0.62, 0.45))
	await frames(2)
	await click(out * Vector2(0.62, 0.45))
	move_to(out * Vector2(0.75, 0.45))
	await frames(30)
	await look("plan", drawer)
	print("INFO lane ", ToolService.road_lane_begin(segment.id, {"start_m": 10.0, "end_m": 60.0, "branch_m": 35.0, "side": 1, "arrival": "continue"}).keys().size())
	main.find_child("RoadLaneOverlay", true, false).refresh()
	await frames(30)
	await look("lane", drawer)
	ToolService.road_lane_intent(&"cancel")
	var lane_panel: Node = main.find_child("RoadLaneOverlay", true, false)
	lane_panel.host_id = &""
	lane_panel.refresh()
	print("INFO junction ", junction, " ", ToolService.road_junction_begin(junction).keys().size())
	main.find_child("JunctionOverlay", true, false).refresh()
	await frames(30)
	await look("junction", drawer)
	for button: Button in get_tree().root.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text in ["Lot designs", "Road Workshop", "Apply upgrade"]:
			var chain: Array = []
			var node: Node = button
			while node != get_tree().root:
				chain.append("%s#%d%s" % [node.name, node.get_index(), " layer%d" % node.layer if node is CanvasLayer else ""])
				node = node.get_parent()
			print("INFO chain %s %s" % [button.text, chain])


func look(tag: String, drawer: FlyoutDrawer) -> void:
	var panels := {}
	for name: String in ["RoadPlanHud", "RoadLaneOverlay", "JunctionOverlay"]:
		var host: Node = main.find_child(name, true, false)
		if host == null or not (host as CanvasItem).is_visible_in_tree():
			continue
		for child: Node in host.find_children("*", "PanelContainer", true, false):
			if (child as Control).is_visible_in_tree() and child.get_parent() == host or (name == "RoadPlanHud" and child == host.call("get_panel") and (child as Control).visible):
				panels[name] = (child as Control).get_global_rect()
	var view := get_tree().root.get_visible_rect()
	for name: String in panels:
		var rect: Rect2 = panels[name]
		var hit := rect.intersection(drawer.get_global_rect()).get_area() if drawer.is_open() else 0.0
		check(hit <= 1.0 and view.grow(1.0).encloses(rect), "%s %d: %s %s clear of the drawer %s and on screen %s" % [tag, percent, name, rect, drawer.get_global_rect(), view.size])
	var names := panels.keys()
	for i in names.size():
		for j in range(i + 1, names.size()):
			check((panels[names[i]] as Rect2).intersection(panels[names[j]]).get_area() <= 1.0, "%s %d: %s and %s apart" % [tag, percent, names[i], names[j]])
	print("INFO %s drawer open=%s panels %s" % [tag, drawer.is_open(), panels])
	await shot("road_%s_%d" % [tag, percent])
