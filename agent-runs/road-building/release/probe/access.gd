extends "release_base.gd"
## Release closure: larger text (150 % interface scale) and reduced motion at the window
## size given. Road plan, prompt, Road Workshop brief and the Settings switch are checked.

func _check_scenario_layout(what: String, scenario_hud: ScenarioHud) -> int:
	var screen := Rect2(Vector2.ZERO, get_tree().root.get_visible_rect().size)
	var brief := scenario_hud.get("_brief") as Control
	if brief != null and brief.visible:
		check(screen.encloses(brief.get_global_rect()), "%s: the brief card is on screen: %s in %s" % [what, brief.get_global_rect(), screen])
	var seen := 0
	for node in scenario_hud.find_children("*", "Button", true, false):
		var b := node as Button
		if not b.is_visible_in_tree():
			continue
		seen += 1
		var area := b.get_global_rect()
		if not screen.encloses(area):
			check(false, "%s: '%s' is off the screen: %s in %s" % [what, b.text, area, screen])
		if b.get_combined_minimum_size().x > area.size.x + 0.5:
			check(false, "%s: '%s' is cut" % [what, b.text])
	check(seen >= 2, "%s: %d scenario buttons looked at" % [what, seen])
	return seen


func run() -> void:
	await begin()
	var size_text := "%dx%d" % [get_tree().root.size.x, get_tree().root.size.y]
	var settings := hud.get_settings()
	settings.set_ui_scale(150)
	await frames(30)
	check(settings.get_ui_scale() == 150 and settings.get_effective_ui_scale() == 150, "the interface scale is 150 %")
	check(is_equal_approx(get_tree().root.content_scale_factor, 1.5), "the window is laid out at 150 %%: %.2f" % get_tree().root.content_scale_factor)

	# Road plan at 150 %.
	await aim(Vector2(0, 0), 0.0, 60.0, 150.0)
	check(await open_roads(), "Roads opens at 150 %")
	check(await tap_type(), "a road type is chosen at 150 %")
	await panel("Got it")
	await frames(15)
	await go(Vector2(-31, 0), false, 6)
	await tick(Vector2(-30, 0))
	await tick(Vector2(20, 0))
	await frames(15)
	check(ToolService.road_plan_active(), "the road plan is open at 150 %")
	check_plan_layout("%s at 150 %% plan" % size_text)
	await picture("150_plan")

	# The leave question: its buttons fit and can be read at 150 %.
	var plan := plan_panel()
	await key(KEY_ESCAPE)
	await frames(12)
	if plan != null and not bool(plan.call("is_exit_prompt_open")):
		await key(KEY_ESCAPE)
		await frames(12)
	check(plan != null and bool(plan.call("is_exit_prompt_open")), "the plan asks before it leaves at 150 %")
	if plan != null:
		var screen := Rect2(Vector2.ZERO, get_tree().root.get_visible_rect().size)
		for node in plan.find_children("Prompt*", "Button", true, false):
			var b := node as Button
			if not b.is_visible_in_tree():
				continue
			var area := b.get_global_rect()
			check(screen.encloses(area), "question '%s' is on screen at 150 %%" % b.text)
			check(b.get_combined_minimum_size().x <= area.size.x + 0.5, "question '%s' is not cut at 150 %%" % b.text)
			if b.has_focus():
				var ink := b.get_theme_color("font_focus_color")
				check(ink.get_luminance() < 0.5 or b.theme_type_variation == &"PrimaryButton", "focused '%s' can be read (%s)" % [b.text, ink])
		await picture("150_question")
		var keep := plan.get("_keep_button") as Button
		if keep != null and keep.is_visible_in_tree():
			await click(keep.get_global_rect().get_center())
			await frames(15)
			check(not bool(plan.call("is_exit_prompt_open")) and ToolService.road_plan_active(), "Keep editing stays in the plan")

	# Road Workshop brief at 150 %.
	LaunchOptions.start(get_tree(), LaunchOptions.Kind.SCENARIO, &"road_workshop")
	check(await wait_scene("Main.tscn", 900), "Road Workshop starts at 150 %")
	await frames(150)
	await grab()
	await frames(20)
	check(hud.get_settings().get_ui_scale() == 150, "the new scene keeps 150 %")
	var scenario_hud := hud.get_scenario_hud() as ScenarioHud
	for i in 240:
		if scenario_hud != null and scenario_hud.is_brief_open():
			break
		await get_tree().process_frame
	check(scenario_hud != null and scenario_hud.is_brief_open(), "the brief opens at 150 %")
	if scenario_hud != null:
		check(scenario_hud.get_brief_title().contains("Road Workshop"), "the brief names Road Workshop")
		_check_scenario_layout("%s at 150 %% brief" % size_text, scenario_hud)
		var hint := scenario_hud.get_hint_button()
		if hint != null and hint.is_visible_in_tree():
			await click(hint.get_global_rect().get_center())
			await frames(15)
			check(scenario_hud.is_hint_open(), "Show hint opens the hint by pointer")
			_check_scenario_layout("%s at 150 %% brief with hint" % size_text, scenario_hud)
		await picture("150_brief")
		var start_button := scenario_hud.get_start_button()
		if start_button != null and start_button.is_visible_in_tree():
			await click(start_button.get_global_rect().get_center())
			await frames(20)
			check(not scenario_hud.is_brief_open(), "Start closes the brief at 150 %")

	# Reduced motion through the real Settings > Graphics switch.
	var drawer := hud.get_flyout()
	drawer.open_with(&"settings")
	await frames(15)
	drawer.select_tab(&"graphics")
	await frames(20)
	var still := drawer.get_setting_control(&"access_reduced_motion") as CheckButton
	check(still != null, "the Reduce motion card exists")
	var pages := 0
	while still != null and not drawer._tiles.get_global_rect().grow(1.0).encloses(still.get_global_rect()) and pages < 5:
		await click(drawer._scroll_forward.get_global_rect().get_center())
		await frames(20)
		pages += 1
	check(still != null and still.is_visible_in_tree(), "the Reduce motion switch is on screen")
	var env := ServiceLocator.get_service(&"environment") as EnvironmentService
	var clock_before := GameClock.get_speed_index()
	check(env != null and not env.is_reduced_motion(), "full motion is the default")
	if still != null and env != null:
		await click(still.get_global_rect().get_center())
		await frames(50)
		check(env.is_reduced_motion() and BuilderNatureSettings.reduced_motion(), "a pointer click turns reduced motion on")
		check(GameClock.get_speed_index() == clock_before, "the game clock is untouched")
		check(env.get_motion() <= 0.2 and env.get_motion() > 0.0, "plants keep a slight movement: %.2f" % env.get_motion())
		var cfg := ConfigFile.new()
		check(cfg.load(env.settings_path) == OK and bool(cfg.get_value(EnvironmentService.SECTION, "reduced_motion", false)), "the choice is saved in settings.cfg")
		var stage := ServiceLocator.get_service(&"presentation")
		check(stage != null and is_zero_approx(float(stage.call("motion_seconds", 0.5))), "a motion takes no time while reduced")
		await picture("150_reduced_on")
		await click(still.get_global_rect().get_center())
		await frames(50)
		check(not env.is_reduced_motion() and env.get_motion() > 0.9, "a second click restores full motion")
	drawer.close()
	await frames(10)
	check(not bool(hud.get_flyout().is_open()), "the drawer closes again")
