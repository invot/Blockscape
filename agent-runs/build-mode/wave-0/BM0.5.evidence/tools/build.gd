extends "C:/Users/invot/AppData/Local/Temp/claude/s/256871147027/scratchpad/p/monkey.gd"
## All systems: tools, options, terrain, zoning, roads, buildings, overlays, save/load, undo.
const TOOLS := [&"road", &"terrain_brush", &"utility", &"parcel", &"community", &"community_planner"]
func act(label: String) -> void:
	current = label
	beat = Time.get_ticks_msec()
	say(label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	await setup_game()
	top_view()
	await frames(10)
	await draw_community()
	session.request_planner_action(&"select_step", {"step": &"access"})
	await click_screen(to_screen(Vector2(-10, 181)))
	await frames(40)
	session.request_planner_action(&"select_step", {"step": &"streets"})
	session.request_planner_action(&"select_pattern", {"pattern": [&"grid", &"curving", &"courts", &"mixed"][rng.randi() % 4]})
	for w in 200:
		await frames(1)
		if not session.get_pipeline().has_pending(): break
	session.request_planner_action(&"select_step", {"step": &"review"})
	session.request_planner_action(&"commit", {})
	await frames(5)
	session.request_planner_action(&"confirm_commit", session.get_commit_confirm())
	await frames(10)
	say("committed '%s' lots=%d" % [session.get_last_commit_refusal(), ServiceLocator.get_service(&"parcels").get_count()])
	var until := Time.get_ticks_msec() + int(args[2]) * 1000
	var i := 0
	var saved := false
	while Time.get_ticks_msec() < until:
		i += 1
		if not is_instance_valid(main) or get_tree().current_scene != main:
			act("#%d reboot" % i)
			await setup_game()
		var roll := rng.randf()
		if roll < 0.13:
			var prints: Array = BlueprintLibrary.list_all()
			var bp: Object = prints[rng.randi() % prints.size()]
			act("#%d place %s" % [i, bp.get("id")])
			EventBus.action_requested.emit(StringName("tool:place_building:" + str(bp.get("id"))), null)
			await frames(3)
			for n in 4:
				var at := random_world()
				var lots: Array = ServiceLocator.get_service(&"parcels").get_parcels() if ServiceLocator.get_service(&"parcels").has_method("get_parcels") else []
				if not lots.is_empty():
					var poly: PackedVector2Array = lots[rng.randi() % lots.size()].polygon
					at = Vector2.ZERO
					for q in poly: at += q / poly.size()
				if rng.randf() < 0.3: await key(KEY_R)
				await click_screen(to_screen(at))
			say("  buildings=%d tool=%s" % [(ServiceLocator.get_service(&"building_placement").registry.get_count() if ServiceLocator.get_service(&"building_placement") else -1), ToolService.get_active_tool()])
		elif roll < 0.2:
			var tool: StringName = TOOLS[rng.randi() % TOOLS.size()]
			act("#%d tool %s" % [i, tool])
			GameState.set_mode([0, 1, 4][rng.randi() % 3] if rng.randf() < 0.3 else (4 if tool == &"terrain_brush" else 0))
			EventBus.action_requested.emit(StringName("tool:" + tool), null)
			await frames(2)
		elif roll < 0.32:
			var specs: Array = ToolService.get_option_specs()
			if not specs.is_empty():
				var spec: Object = specs[rng.randi() % specs.size()]
				var value: Variant = spec.get("default_value")
				var choices: Variant = spec.get("choices")
				if choices is Array and not choices.is_empty():
					value = choices[rng.randi() % choices.size()]
					if value is Dictionary: value = value.get("value", value.get("id", value))
				elif value is bool: value = rng.randf() < 0.5
				elif spec.get("min_value") != null: value = rng.randf_range(float(spec.min_value), float(spec.max_value))
				act("#%d option %s=%s" % [i, spec.get("id"), value])
				ToolService.set_option(spec.get("id"), value)
		elif roll < 0.62:
			var a := random_world()
			var b := a + Vector2(rng.randf_range(-90, 90), rng.randf_range(-90, 90))
			act("#%d drag %s %s -> %s" % [i, ToolService.get_active_tool().tool_id if ToolService.get_active_tool() else &"-", a, b])
			await drag_screen(to_screen(a), to_screen(b))
		elif roll < 0.76:
			var p := random_world()
			act("#%d click %s %s" % [i, ToolService.get_active_tool().tool_id if ToolService.get_active_tool() else &"-", p])
			await click_screen(to_screen(p), MOUSE_BUTTON_LEFT if rng.randf() < 0.85 else MOUSE_BUTTON_RIGHT)
		elif roll < 0.84:
			act("#%d undo/redo" % i)
			for n in rng.randi_range(1, 5):
				if rng.randf() < 0.6: CommandStack.undo()
				else: CommandStack.redo()
				await frames(1)
		elif roll < 0.88:
			var ids: Array = OverlayService._providers.keys() if "_providers" in OverlayService else []
			if not ids.is_empty():
				var id: StringName = ids[rng.randi() % ids.size()]
				act("#%d overlay %s" % [i, id])
				OverlayService.toggle_overlay(id)
		elif roll < 0.92:
			if saved and rng.randf() < 0.5:
				act("#%d load" % i)
				say("  -> %s" % error_string(SaveService.load_slot(&"fuzz_slot")))
			else:
				act("#%d save" % i)
				var e: int = SaveService.save_slot(&"fuzz_slot")
				saved = saved or e == OK
				say("  -> %s" % error_string(e))
			await frames(3)
		elif roll < 0.96:
			var c := [KEY_ESCAPE, KEY_ENTER, KEY_DELETE, KEY_R, KEY_L, KEY_P, KEY_SPACE, KEY_PERIOD]
			var k: int = c[rng.randi() % c.size()]
			act("#%d key %s" % [i, OS.get_keycode_string(k)])
			await key(k)
		else:
			var list := buttons()
			if not list.is_empty():
				var b: BaseButton = list[rng.randi() % list.size()]
				act("#%d button %s" % [i, describe(b)])
				var r := b.get_global_rect()
				await click_screen(r.position + r.size * 0.5)
		await frames(rng.randi_range(1, 4))
	say("DONE actions=%d nodes=%d orphans=%d mem=%d" % [i, Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), OS.get_static_memory_usage() / 1048576])
	done = true
	watchdog.wait_to_finish()
	get_tree().quit(0)
