extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM1.4: `make` leaves an unfinished edit in a saved district and quits; `load`
## is a second process that restores it. `scale` shows the toolbar at 150 %.

const SLOT := &"bm14-restart"


func run() -> void:
	match arg(1):
		"make":
			await start_sandbox(false)
			EconomyManager.set_balance_cents(90_000_000)
			await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
			lane.open_builder(build_on(lots()[0], cottage()))
			await frames(20)
			lane.get_builder().close()
			check(SaveService.save_slot(SLOT) == OK, "district saved")
			lane.open_builder(lane.registry.get_all()[0])
			await frames(20)
			lane.get_builder().session.set_mass(1, {"floors": 4})
			await frames(90)
			print("INFO left draft %s" % lane.get_builder().session.get_snapshot().get("draft_state"))
		"load":
			LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", SLOT)
			await start_main()
			await frames(30)
			lane.open_builder(lane.registry.get_all()[0])
			await frames(40)
			var session := lane.get_builder().session
			var hud := BlockBuilderHud.find_registered()
			session.select_mass(1)
			await frames(10)
			check(int(session.selected_mass().get("floors", 0)) == 4, "the draft is back after a restart")
			check(hud._recovery.visible, "and the toolbar says so: %s" % (hud._recovery.get_node("Text") as Label).text)
			await shot("restart_recovered")
		"esc":
			await start_sandbox(true)
			var hud := get_tree().root.find_children("*", "HUDRoot", true, false)[0] as HUDRoot
			hud._on_increment_requested()
			await frames(3)
			await key(KEY_ESCAPE)
			check(not hud.get_increment_popover().is_open(), "Esc closes the open grid popover")
			check(not hud.get_modal_host().is_open(), "and does not also open the game menu")
			await key(KEY_ESCAPE)
			check(hud.get_modal_host().is_open(), "the next Esc reaches the game menu")
		"scale":
			await start_sandbox(true)
			for settings in get_tree().root.find_children("*", "GameSettings", true, false):
				settings.set_ui_scale(150)
			lane.open_builder()
			await frames(30)
			var session := lane.get_builder().session
			session.select_mass(int(session.plan.masses[0]["id"]))
			await frames(15)
			var hud := BlockBuilderHud.find_registered()
			var view := get_tree().root.get_visible_rect().size
			print("INFO canvas %s" % view)
			var panels: Array[Control] = [hud._top_panel, hud._tool_panel, hud._inspector, hud._status_panel]
			for i in panels.size():
				check(Rect2(Vector2.ZERO, view).grow(0.5).encloses(panels[i].get_global_rect()), "inside %d %s" % [i, panels[i].get_global_rect()])
				for j in range(i + 1, panels.size()):
					check(not panels[i].get_global_rect().intersects(panels[j].get_global_rect()), "overlap %d %d %s %s" % [i, j, panels[i].get_global_rect(), panels[j].get_global_rect()])
			await shot("scale_150")
