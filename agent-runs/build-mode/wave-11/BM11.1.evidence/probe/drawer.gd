extends "load.gd"
## What one house changes in the open Build drawer, and what each part of looking and rebuilding costs.


func run() -> void:
	await start_sandbox(true)
	check(SaveService.load_slot(&"many") == OK, "loaded")
	await _settled()
	GameState.set_mode(GameState.Mode.BUILD)
	await drawn(30)
	var hud: HUDRoot = main.find_children("*", "HUDRoot", true, false)[0]
	var drawer := hud.get_flyout()
	print("INFO open tab ", drawer.get_active_tab_id())
	var was := drawer.get_catalog_tree()
	check(build_on(lots()[0], house(400)) != null, "a house more")
	var now := FlyoutContent.tree_for_mode(&"build")
	_differs(was, now, "tree")
	await drawn(20)
	var inputs := {"road_profiles": WorldRead.road_profiles, "road_catalog": WorldRead.road_profile_catalog, "road_picker": WorldRead.road_picker_variants,
		"auto_fill": WorldRead.auto_fill, "overviews": CommunityOverview.rows, "types": WorldRead.building_types, "designs": FlyoutContent._saved_designs,
		"parcels": WorldRead.parcels, "zones": func() -> Variant: return WorldRead.zone_groupings(WorldRead.parcels()), "overlays": FlyoutContent.overlay_states,
		"prefs": func() -> Variant: return FlyoutContent.settings_values(), "display": GameSettings.state, "paths": BuilderPathChoices.context,
		"copy": drawer.get_catalog_tree}
	for name: String in inputs:
		var clock := Time.get_ticks_usec()
		(inputs[name] as Callable).call()
		print("RESULT input | %s %.1f ms" % [name, (Time.get_ticks_usec() - clock) / 1000.0])
	var parts := {"facts": [], "tree": [], "rebuild": [], "open_with": [], "select_tab": []}
	for i in 9:
		for part: String in parts:
			var clock := Time.get_ticks_usec()
			match part:
				"facts": [WorldRead.community_count(), BuilderPathChoices.path_count()]
				"tree": FlyoutContent.tree_for_mode(&"build")
				"rebuild": hud._refresh_flyout()
				"open_with": drawer.open_with(&"build")
				"select_tab": drawer.select_tab(drawer.get_active_tab_id())
			(parts[part] as Array).append((Time.get_ticks_usec() - clock) / 1000.0)
			await drawn(3)
	for part: String in parts:
		var times: Array[float] = []
		times.assign(parts[part])
		print("RESULT drawer | %s p50 %.1f ms" % [part, pct(times, 0.5)])


func _differs(a: Variant, b: Variant, where: String) -> void:
	if a is Array and b is Array and a.size() == b.size():
		for i in a.size():
			_differs(a[i], b[i], "%s/%s" % [where, str((a[i] as Dictionary).get("id", i)) if a[i] is Dictionary else str(i)])
	elif a is Dictionary and b is Dictionary and a.keys() == b.keys():
		for k: Variant in a:
			_differs(a[k], b[k], "%s.%s" % [where, k])
	elif a != b:
		print("RESULT differs | %s: %s -> %s" % [where, str(a).left(80), str(b).left(80)])
