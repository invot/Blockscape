extends "res://tests/TestCase.gd"
## UX1.3 notices (F9): one card for EventBus.toast and EventBus.notice_posted,
## lifetimes by severity with sticky override, hover pause, the three-card cap, the
## 1 s duplicate merge, close/Undo/Show me controls, and the 30-notice history.
## Everything is driven headless through advance_time() and the card's hover hook.

const TEST_TAG := "ux13"


class DummyCommand extends EditorCommand:
	var value := 0

	func _init(label: StringName = &"ux13_probe") -> void:
		super(label, 0)

	func execute() -> bool:
		value += 1
		return true

	func undo() -> bool:
		value -= 1
		return true


class FakeCamera extends Camera3D:
	var frames: Array[Vector3] = []
	var radii: Array[float] = []

	func frame_position(point: Vector3, radius: float = 20.0) -> void:
		frames.append(point)
		radii.append(radius)


# --- one card for both sources ----------------------------------------------


func test_a_toast_and_a_notice_both_render() -> void:
	var stack := _make_stack()
	EventBus.toast.emit(0, "Saved from the toast signal")
	EventBus.notice_posted.emit({"text": "Saved from a notice", "severity": 1})
	check_eq(stack.get_toast_count(), 2, "both sources reach the stack")
	check_eq(
		stack.get_messages(),
		["Saved from the toast signal", "Saved from a notice"],
		"the messages render in order"
	)
	var cards := stack.get_cards()
	if cards.size() == 2:
		check_eq(cards[0].severity, 0, "toast severity becomes the notice severity")
		check_eq(cards[0].get_tone_color(), Tokens.BLUE_500, "toast info tone")
		check_eq(cards[1].severity, 1, "notice severity reaches the card")
		check_eq(cards[1].get_tone_color(), Tokens.GOLD_500, "notice warning tone")
		check_true(cards[0].get_close_button() != null, "every card carries a close ×")
		check_true(cards[1].get_close_button() != null, "the second card carries a close ×")
	check_true(stack.get_log().get_count() == 2, "both notices enter the history")
	_free_stack(stack)


func test_close_dismisses_the_card_and_keeps_the_history() -> void:
	var stack := _make_stack()
	var card := stack.push_toast(0, "Dismiss me")
	check_true(stack.get_messages() == ["Dismiss me"], "the card renders before the click")
	card.get_close_button().pressed.emit()
	check_eq(stack.get_toast_count(), 0, "the × closes the card")
	check_eq(stack.get_log().get_count(), 1, "the notice stays in history")
	_free_stack(stack)


# --- lifetimes --------------------------------------------------------------


func test_lifetimes_by_severity_and_sticky() -> void:
	check_almost(ToastCard.lifetime_for(0), 5.0, 0.001, "info lifetime is 5 s")
	check_almost(ToastCard.lifetime_for(1), 8.0, 0.001, "warning lifetime is 8 s")
	check_almost(ToastCard.lifetime_for(2), 8.0, 0.001, "a non-sticky error uses the finite fallback")
	var stack := _make_stack()

	stack.push_toast(0, "info")
	stack.advance_time(4.9)
	check_eq(stack.get_toast_count(), 1, "info stays before 5 s")
	stack.advance_time(0.2)
	check_eq(stack.get_toast_count(), 0, "info expires at 5 s")

	stack.push_toast(1, "warning")
	stack.advance_time(7.9)
	check_eq(stack.get_toast_count(), 1, "warning stays before 8 s")
	stack.advance_time(0.2)
	check_eq(stack.get_toast_count(), 0, "warning expires at 8 s")

	stack.push_toast(2, "error")
	var error_card := stack.get_cards()[0]
	check_true(error_card.is_sticky(), "an error is sticky by default")
	stack.advance_time(600.0)
	check_eq(stack.get_messages(), ["error"], "the error stays until dismissed")
	error_card.get_close_button().pressed.emit()
	check_eq(stack.get_toast_count(), 0, "dismissing closes the sticky error")

	stack.push_notice({"text": "pinned info", "severity": 0, "sticky": true})
	check_true(stack.get_cards()[0].is_sticky(), "notice.sticky = true overrides info")
	stack.advance_time(600.0)
	check_eq(stack.get_messages(), ["pinned info"], "sticky keeps an info card open")
	stack.clear()

	stack.push_notice({"text": "finite error", "severity": 2, "sticky": false})
	check_false(stack.get_cards()[0].is_sticky(), "notice.sticky = false overrides an error")
	stack.advance_time(7.9)
	check_eq(stack.get_toast_count(), 1, "a non-sticky error stays before 8 s")
	stack.advance_time(0.2)
	check_eq(stack.get_toast_count(), 0, "a non-sticky error expires at 8 s")
	_free_stack(stack)


# --- hover pause ------------------------------------------------------------


func test_hover_pauses_the_timer_and_leaving_resumes_the_remaining_time() -> void:
	var stack := _make_stack()
	stack.push_toast(0, "hover me")
	var card := stack.get_cards()[0]
	stack.advance_time(2.0)
	check_almost(card.get_remaining(), 3.0, 0.01, "two seconds of the five are used")
	card.set_hovered(true)
	check_true(card.is_hovered(), "the test hook marks the card hovered")
	stack.advance_time(10.0)
	check_eq(stack.get_toast_count(), 1, "a hovered card never expires")
	check_almost(card.get_remaining(), 3.0, 0.01, "the remaining time is frozen while hovered")
	card.set_hovered(false)
	stack.advance_time(2.9)
	check_eq(stack.get_toast_count(), 1, "leaving resumes the remaining 3 s")
	stack.advance_time(0.2)
	check_eq(stack.get_toast_count(), 0, "the card expires after the remaining time")

	# The real mouse_entered signal takes the same hook.
	stack.push_toast(0, "pointer hover")
	var second := stack.get_cards()[0]
	second.mouse_entered.emit()
	check_true(second.is_hovered(), "mouse_entered pauses the card")
	second.set_hovered(false)
	_free_stack(stack)


# --- cap and merge ----------------------------------------------------------


func test_fourth_card_pushes_out_the_oldest_non_sticky_card() -> void:
	var stack := _make_stack()
	stack.push_toast(0, "a")
	stack.push_toast(2, "b")
	stack.push_toast(0, "c")
	check_eq(stack.get_messages(), ["a", "b", "c"], "three cards fit")
	stack.push_toast(0, "d")
	check_eq(stack.get_toast_count(), 3, "the stack never shows more than three")
	check_eq(stack.get_messages(), ["b", "c", "d"], "the oldest non-sticky card leaves first")
	stack.push_toast(0, "e")
	check_eq(stack.get_messages(), ["b", "d", "e"], "sticky cards are never pushed out")

	stack.clear()
	stack.push_toast(2, "x")
	stack.push_toast(2, "y")
	stack.push_toast(2, "z")
	var dropped := stack.push_toast(0, "w")
	check_eq(stack.get_toast_count(), 3, "three sticky cards keep the cap")
	check_true(dropped == null, "a notice with no non-sticky victim is not stacked")
	check_eq(stack.get_log().get_entries()[0]["text"], "w", "it still reaches the history")
	_free_stack(stack)


func test_duplicates_merge_with_a_count_within_one_second() -> void:
	var stack := _make_stack()
	stack.push_toast(0, "Saved")
	stack.advance_time(0.5)
	var merged := stack.push_toast(0, "Saved")
	check_eq(stack.get_toast_count(), 1, "identical text within 1 s merges into one card")
	check_true(merged != null, "the merged card is returned")
	if merged != null:
		check_eq(merged.get_count(), 2, "the count is two")
		check_eq(merged.get_count_text(), "×2", "the count renders as ×2")
		check_true(merged.get_count_label().visible, "the count label is shown")
		check_eq(merged.get_count_label().text, "×2", "the label reads ×2")
	check_true(stack.get_log().get_count() == 2, "the history keeps every notice")

	stack.advance_time(1.1)
	stack.push_toast(0, "Saved")
	check_eq(stack.get_toast_count(), 2, "identical text after 1 s stacks as a new card")
	var cards := stack.get_cards()
	if cards.size() == 2:
		check_eq(cards[1].get_count(), 1, "the new card starts at one")
	_free_stack(stack)


# --- Undo -------------------------------------------------------------------


func test_undo_calls_command_stack_and_hides_when_can_undo_is_false() -> void:
	CommandStack.clear()
	var stack := _make_stack()
	var blocked := stack.push_notice({"text": "Nothing to undo", "undo": true})
	check_true(blocked != null, "the notice renders")
	if blocked != null:
		check_false(blocked.get_undo_button().visible, "Undo hides when can_undo() is false")
		check_false(blocked.get_undo_button().get_parent().visible, "the empty action row hides too")

	var command := DummyCommand.new()
	check_true(CommandStack.commit(command), "a real command commits")
	check_true(blocked.get_undo_button().visible, "Undo appears when the stack can undo")
	var card := stack.push_notice({"text": "Removed a building", "undo": true})
	check_true(card != null, "the undo notice renders")
	if card != null:
		check_true(card.get_undo_button().visible, "Undo shows with an undoable command")
		card.get_undo_button().pressed.emit()
		check_eq(command.value, 0, "pressing Undo calls CommandStack.undo()")
		check_false(CommandStack.can_undo(), "the stack is empty again")
		check_eq(stack.get_toast_count(), 1, "the card closes after Undo")
		check_eq(stack.get_messages(), ["Nothing to undo"], "the other card stays")

	# A notice without notice.undo never shows the button, even with history.
	CommandStack.commit(DummyCommand.new())
	var plain := stack.push_notice({"text": "Plain info"})
	check_false(plain.get_undo_button().visible, "Undo needs notice.undo = true")
	CommandStack.clear()
	_free_stack(stack)
	CommandStack.clear()


# --- Show me ----------------------------------------------------------------


func test_show_me_calls_frame_position_on_a_fake_camera() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var camera := FakeCamera.new()
	root.add_child(camera)
	camera.current = true
	var stack := _make_stack()
	var focus := Vector3(12.0, 3.0, -8.0)
	stack.push_notice({"text": "Look here", "focus": focus})
	var card := stack.get_cards()[0]
	check_true(card.get_show_me_button().visible, "Show me appears for a Vector3 focus")
	card.get_show_me_button().pressed.emit()
	check_eq(camera.frames.size(), 1, "Show me calls the active camera once")
	if camera.frames.size() == 1:
		check_eq(camera.frames[0], focus, "the focus point is passed through")
		check_almost(camera.radii[0], 30.0, 0.0001, "the radius is 30 m")

	var plain := stack.push_notice({"text": "No place"})
	check_false(plain.get_show_me_button().visible, "Show me hides without a Vector3 focus")
	check_false(plain.get_show_me_button().get_parent().visible, "the empty action row hides")

	# Show me also works from the history panel.
	stack.toggle_history()
	var log := stack.get_log()
	check_true(log.is_open(), "the history panel opens")
	var show := log.get_show_me_button(1)
	check_true(show != null, "the history row with a focus offers Show me")
	if show != null:
		show.pressed.emit()
		check_eq(camera.frames.size(), 2, "Show me works from history")
		if camera.frames.size() == 2:
			check_eq(camera.frames[1], focus, "the history row keeps its focus point")
	check_true(log.get_show_me_button(0) == null, "a history row without focus has no Show me")
	check_false(log.has_undo_buttons(), "history rows offer no Undo")
	_free_stack(stack)
	camera.current = false
	camera.free()


# --- history ----------------------------------------------------------------


func test_history_keeps_30_and_orders_newest_first() -> void:
	var stack := _make_stack()
	var log := stack.get_log()
	check_false(stack.get_history_button().visible, "the history button hides before any notice")
	for index in 35:
		stack.push_toast(0, "notice %d" % index)
	check_true(stack.get_history_button().visible, "the button shows after the first notice")
	check_eq(log.get_parent(), stack, "the history panel lives inside ToastStack's subtree")
	check_eq(stack.get_toast_count(), 3, "the card cap stays at three")
	check_eq(stack.get_messages(), ["notice 32", "notice 33", "notice 34"], "newest cards stay")
	check_eq(log.get_count(), 30, "the history keeps the last 30 notices")
	var entries := log.get_entries()
	check_eq(entries.size(), 30, "thirty rows are stored")
	if entries.size() == 30:
		check_eq(entries[0]["text"], "notice 34", "the newest notice is first")
		check_eq(entries[29]["text"], "notice 5", "the oldest kept notice is last")
		for index in entries.size():
			var entry: Dictionary = entries[index]
			var time_text := str(entry.get("time", ""))
			check_true(time_text.length() == 5 and time_text.contains(":"), "row %d carries a time" % index)
			check_true(int(entry.get("severity", -1)) == 0, "row %d keeps its severity" % index)

	# The panel opens from the button, stays inside the stack and docks to the right.
	check_true(stack.toggle_history(), "the history button opens the panel")
	check_true(log.visible and log.is_open(), "the panel is visible")
	check_almost(log.position.x + log.size.x, stack.size.x, 0.5, "the panel shares the stack's right edge")
	check_true(log.size.x > 0.0 and log.size.y > 0.0, "the panel has a real size")
	check_true(stack.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the stack root never blocks the world")
	check_true(log.mouse_filter == Control.MOUSE_FILTER_STOP, "the panel stops only its own rect")
	check_false(stack.toggle_history(), "the button toggles the panel closed")
	check_false(log.visible, "the closed panel is hidden")
	_free_stack(stack)


func test_toasts_clear_a_visible_planner_review_card() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var review := Control.new()
	review.name = "PlannerReviewCard"
	review.position = Vector2(100.0, 300.0)
	review.size = Vector2(300.0, 120.0)
	root.add_child(review)
	var stack := _make_stack()
	stack.position = Vector2(100.0, 500.0)
	var anchor_bottom := 500.0
	stack.resized.connect(func() -> void: stack.position.y = anchor_bottom - stack.size.y)
	var card := stack.push_toast(0, "Above the review card")
	if card != null:
		check_true(
			card.get_global_rect().end.y <= review.get_global_rect().position.y - 7.5,
			"the notice clears the visible review card"
		)
	check_almost(stack.position.y + stack.size.y, anchor_bottom, 0.5, "the anchor bottom stays put")
	stack.toggle_history()
	check_true(stack.get_log().visible, "history opens above the review card")
	if stack.get_log().visible:
		check_true(
			stack.get_log().get_global_rect().end.y <= review.get_global_rect().position.y - 7.5,
			"the history panel clears the visible review card"
		)
	var lifted_height := stack.size.y
	review.visible = false
	stack.fit()
	check_true(stack.size.y < lifted_height - 50.0, "hiding the review card releases the reserved space")
	stack.free()
	review.free()


func test_controls_use_pearl_glass_buttons_and_minimum_hit_size() -> void:
	CommandStack.clear()
	check_true(CommandStack.commit(DummyCommand.new()), "a command exists for Undo")
	var stack := _make_stack()
	var card := stack.push_notice({"text": "Buttons", "undo": true, "focus": Vector3.ONE})
	if card == null:
		_free_stack(stack)
		CommandStack.clear()
		return
	var undo := card.get_undo_button()
	var show := card.get_show_me_button()
	var close := card.get_close_button()
	check_eq(undo.theme_type_variation, &"PillButton", "Undo uses the pearl-glass PillButton style")
	check_eq(show.theme_type_variation, &"PillButton", "Show me uses the pearl-glass PillButton style")
	check_true(undo.custom_minimum_size.y >= ToastCard.MIN_HIT, "Undo meets the minimum hit height")
	check_true(show.custom_minimum_size.y >= ToastCard.MIN_HIT, "Show me meets the minimum hit height")
	check_true(close.custom_minimum_size.x >= ToastCard.MIN_HIT, "the close × meets the minimum hit width")
	check_true(close.custom_minimum_size.y >= ToastCard.MIN_HIT, "the close × meets the minimum hit height")
	check_true(ToastCard.MIN_HIT == float(Tokens.TOP_BUTTON), "the minimum hit size is the HUD top-button size")
	check_true(stack.get_history_button().custom_minimum_size.x >= ToastCard.MIN_HIT, "history button meets the minimum hit size")
	check_true(stack.get_history_button().custom_minimum_size.y >= ToastCard.MIN_HIT, "history button hit height")
	_free_stack(stack)
	CommandStack.clear()


# --- Warning card layout and severity icon ---------------------------------


func test_wrapped_warning_keeps_top_controls_clear_of_rounded_corners() -> void:
	var stack := _make_stack()
	var card := stack.push_notice({
		"text": "The road changed while this road was being placed. Try again.",
		"severity": 1,
		"focus": Vector3.ZERO,
	})
	card.merge_repeat()
	var corners := card.get_corner_radii()
	check_true(
		corners.x <= minf(ToastCard.MARGIN_LEFT, ToastCard.MARGIN_V),
		"warning icon clears the top-left curve"
	)
	check_true(
		corners.y <= minf(ToastCard.MARGIN_RIGHT, ToastCard.MARGIN_V),
		"dismiss button clears the top-right curve"
	)
	check_true(card.get_combined_minimum_size().x <= Tokens.TOAST_WIDTH, "the enlarged icon fits the column")
	_free_stack(stack)


func test_warning_icon_differs_from_info_and_error() -> void:
	var info_icon: StringName = ToastCard.TONE_ICONS[0]
	var warning_icon: StringName = ToastCard.TONE_ICONS[1]
	var error_icon: StringName = ToastCard.TONE_ICONS[2]
	check_eq(ToastCard.TONE_ICONS.size(), 3, "TONE_ICONS keeps three entries")
	check_eq(info_icon, &"ti-info-circle", "info keeps the info circle glyph")
	check_eq(error_icon, &"ti-x", "error keeps the × glyph")
	check_true(
		info_icon != warning_icon and warning_icon != error_icon and info_icon != error_icon,
		"info, warning and error use three different icon names"
	)
	var warning_path := Icons.ICON_DIR + String(warning_icon) + ".svg"
	check_true(ResourceLoader.exists(warning_path), "the warning glyph is a real icon file")
	var info_tex := Icons.get_icon(info_icon)
	var warning_tex := Icons.get_icon(warning_icon)
	var error_tex := Icons.get_icon(error_icon)
	var missing_tex := Icons.get_icon(&"ti-not-a-real-icon")
	check_true(warning_tex != null, "the warning icon loads")
	check_true(warning_tex != info_tex, "the warning texture is not the info texture")
	check_true(warning_tex != error_tex, "the warning texture is not the error texture")
	check_true(missing_tex != null, "the missing-icon fallback loads")
	check_true(warning_tex != missing_tex, "the warning texture is not the missing-icon fallback")

	# Rendered cards use the per-severity glyph.
	var stack := _make_stack()
	var info_card := stack.push_toast(0, "Info card")
	var warning_card := stack.push_toast(1, "Warning card")
	var error_card := stack.push_toast(2, "Error card")
	check_true(info_card != null and warning_card != null and error_card != null, "three cards render")
	if info_card != null and warning_card != null and error_card != null:
		check_eq(info_card.get_icon_rect().texture, info_tex, "an info card renders the info icon")
		check_eq(warning_card.get_icon_rect().texture, warning_tex, "a warning card renders the warning icon")
		var icon := warning_card.get_icon_rect()
		var backing := icon.get_node_or_null("WarningBacking") as Panel
		check_true(backing != null and backing.visible, "the warning icon has a visible backing")
		if backing != null:
			var bg := (backing.get_theme_stylebox("panel") as StyleBoxFlat).bg_color
			var ink: Color = (icon.material as ShaderMaterial).get_shader_parameter("tint")
			var contrast := (bg.srgb_to_linear().get_luminance() + 0.05) / (ink.srgb_to_linear().get_luminance() + 0.05)
			check_true(bg.a == 1.0 and contrast >= 4.5, "the warning stays legible over terrain")
		check_eq(error_card.get_icon_rect().texture, error_tex, "an error card renders the error icon")
		check_true(
			warning_card.get_icon_rect().texture != info_card.get_icon_rect().texture,
			"the warning card's rendered texture differs from the info card"
		)

	# History rows read the same TONE_ICONS table and render the same distinct glyphs.
	stack.toggle_history()
	var log := stack.get_log()
	var warning_row_icon := log.get_row_icon(1)
	var info_row_icon := log.get_row_icon(2)
	check_true(warning_row_icon != null and info_row_icon != null, "history rows carry icons")
	if warning_row_icon != null and info_row_icon != null:
		check_eq(warning_row_icon.texture, warning_tex, "a warning history row renders the warning icon")
		check_eq(info_row_icon.texture, info_tex, "an info history row renders the info icon")
		check_true(
			warning_row_icon.texture != info_row_icon.texture,
			"the warning row's rendered texture differs from the info row"
		)
		check_true(warning_row_icon.texture != missing_tex, "the warning row is not the fallback glyph")
	_free_stack(stack)


# --- UX1.3 fix: history has no Undo, and the walker proves it ----------------


func test_history_has_no_rendered_undo_and_the_walker_finds_a_real_one() -> void:
	CommandStack.clear()
	CommandStack.commit(DummyCommand.new())
	var stack := _make_stack()
	stack.push_notice({"text": "Undoable change", "undo": true})
	stack.push_notice({"text": "Look at the park", "focus": Vector3(5.0, 0.0, 5.0)})
	stack.push_notice({"text": "Both actions", "undo": true, "focus": Vector3(9.0, 0.0, -3.0)})
	stack.toggle_history()
	var log := stack.get_log()
	check_true(log.is_open(), "the history panel is open")
	var buttons := _collect_buttons(log)
	check_true(buttons.size() >= 1, "history rows render buttons (Show me)")
	var offers_undo := false
	for button in buttons:
		if button.text.strip_edges().to_lower() == "undo" or String(button.name).to_lower() == "undo":
			offers_undo = true
	check_false(offers_undo, "no rendered history button offers Undo")
	check_false(log.has_undo_buttons(), "has_undo_buttons walks the rows and finds none")

	# Positive control: the walker sees a fake Undo button by text and by name.
	var rows := log.get_rows_container()
	check_true(rows != null, "the rows container is available")
	if rows != null:
		var by_text := Button.new()
		by_text.name = "FakeAction"
		by_text.text = "Undo"
		rows.add_child(by_text)
		check_true(log.has_undo_buttons(), "the walker finds an Undo button by its text")
		rows.remove_child(by_text)
		by_text.free()
		check_false(log.has_undo_buttons(), "removing the fake Undo makes the walker false again")
		var by_name := Button.new()
		by_name.name = "Undo"
		by_name.text = "Close"
		rows.add_child(by_name)
		check_true(log.has_undo_buttons(), "the walker finds an Undo button by its name")
		rows.remove_child(by_name)
		by_name.free()
	check_false(log.has_undo_buttons(), "history rows still have no Undo")

	# An unbuilt panel returns false safely without crashing.
	var bare := NoticeLog.new()
	check_false(bare.has_undo_buttons(), "an unbuilt history reports no Undo safely")
	bare.free()
	_free_stack(stack)
	CommandStack.clear()


# --- UX1.3 fix: stack fits between top strip and bottom panel ----------------


func test_stack_fits_below_top_strip_and_on_screen_at_1280x720() -> void:
	# The bar is 32 px shorter than it was, so take that off to still need the cap.
	var viewport_size := Vector2(1280.0, 688.0)
	var bottom_panel_top := viewport_size.y - float(BottomBar.HEIGHT)
	var uncapped_log := NoticeLog.CHROME_H + NoticeLog.MAX_LIST_H

	# Case A: history open with 30 entries and 3 action-row cards (Undo / Show me).
	var hud := _make_hud(viewport_size)
	if hud == null:
		return
	var stack := _seed_full_stack(hud)
	stack.toggle_history()
	hud.layout_for_size(viewport_size)
	var log := stack.get_log()
	var money_rect := hud.get_money_panel().get_global_rect()
	var stack_rect := stack.get_global_rect()
	check_eq(stack.get_toast_count(), 3, "three action-row cards are visible")
	check_eq(log.get_count(), 30, "thirty notices sit in the history")
	check_true(log.is_open() and log.visible, "the history panel is open")
	check_true(stack_rect.position.y >= money_rect.end.y - 0.01, "the stack starts below the MoneyPanel")
	check_false(stack_rect.intersects(money_rect), "the stack does not intersect the MoneyPanel")
	check_true(stack_rect.position.y >= 0.0, "the stack top stays on screen")
	check_true(stack_rect.end.y <= bottom_panel_top + 0.5, "the stack stays above the bottom panel")
	check_true(log.size.y < uncapped_log - 1.0, "the tall history panel is capped at 1280x720")
	var scroll := log.get_scroll()
	check_true(scroll != null, "the history keeps its ScrollContainer")
	if scroll != null:
		check_true(scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED, "history scrolling stays enabled")
		var rows := log.get_rows_container()
		check_true(rows != null, "the history rows container exists")
		if rows != null:
			check_true(
				rows.get_combined_minimum_size().y > scroll.custom_minimum_size.y,
				"all 30 rows stay reachable above the visible list"
			)
	check_true(log.get_row_icon(29) != null, "the oldest history row is still built")
	hud.free()

	# Case B: history open with 6+ entries and 3 action-row cards.
	hud = _make_hud(viewport_size)
	if hud == null:
		return
	stack = hud.get_toast_stack()
	CommandStack.clear()
	for index in 3:
		stack.push_notice({"text": "Earlier notice %d" % index, "severity": 0})
	CommandStack.commit(DummyCommand.new())
	stack.push_notice({"text": "Building removed", "severity": 0, "undo": true})
	stack.push_notice({"text": "Look at the park", "severity": 0, "focus": Vector3(10.0, 0.0, 5.0)})
	stack.push_notice({"text": "Check the plan", "severity": 1, "undo": true, "focus": Vector3(20.0, 0.0, -5.0)})
	stack.toggle_history()
	hud.layout_for_size(viewport_size)
	money_rect = hud.get_money_panel().get_global_rect()
	stack_rect = stack.get_global_rect()
	check_true(stack.get_log().get_count() >= 6, "six or more notices sit in the history")
	check_eq(stack.get_toast_count(), 3, "three cards are visible")
	check_true(stack_rect.position.y >= money_rect.end.y - 0.01, "six-row stack starts below the MoneyPanel")
	check_false(stack_rect.intersects(money_rect), "six-row stack does not intersect the MoneyPanel")
	check_true(stack_rect.position.y >= 0.0, "six-row stack top stays on screen")
	check_true(stack_rect.end.y <= bottom_panel_top + 0.5, "six-row stack stays above the bottom panel")
	hud.free()
	CommandStack.clear()


func test_stack_layout_stays_clear_at_large_sizes() -> void:
	for viewport_size: Vector2 in [Vector2(1920.0, 1080.0), Vector2(2560.0, 1440.0)]:
		var bottom_panel_top := viewport_size.y - float(BottomBar.HEIGHT)
		var root := get_tree_root()
		var review := Control.new()
		review.name = "PlannerReviewCard"
		review.position = Vector2(viewport_size.x - 308.0, bottom_panel_top - 200.0)
		review.size = Vector2(300.0, 120.0)
		if root != null:
			root.add_child(review)
		var hud := _make_hud(viewport_size)
		if hud == null:
			return
		var stack := _seed_full_stack(hud)
		stack.toggle_history()
		hud.layout_for_size(viewport_size)
		var log := stack.get_log()
		var money_rect := hud.get_money_panel().get_global_rect()
		var stack_rect := stack.get_global_rect()
		var review_rect := review.get_global_rect()
		check_eq(log.get_count(), 30, "thirty entries at %s" % viewport_size)
		check_true(stack_rect.position.y >= money_rect.end.y - 0.01, "stack clears the MoneyPanel at %s" % viewport_size)
		check_false(stack_rect.intersects(money_rect), "no MoneyPanel intersection at %s" % viewport_size)
		check_true(stack_rect.position.y >= 0.0, "stack top stays on screen at %s" % viewport_size)
		check_true(stack_rect.end.y <= bottom_panel_top + 0.5, "stack clears the bottom panel at %s" % viewport_size)
		check_almost(log.size.y, log.desired_height(), 0.5, "the history panel is not shrunk at %s" % viewport_size)
		check_true(
			log.size.y >= NoticeLog.CHROME_H + NoticeLog.MAX_LIST_H - 0.5,
			"the full 30-row history panel fits at %s" % viewport_size
		)
		var content_bottom := stack_rect.position.y + log.size.y + ToastStack.BLOCK_GAP + stack.get_column().size.y
		var button := stack.get_history_button()
		if button != null and button.visible:
			content_bottom += ToastStack.BLOCK_GAP + button.size.y
		check_true(
			content_bottom <= review_rect.position.y - ToastStack.AVOID_GAP + 0.5,
			"the stack clears a visible PlannerReviewCard at %s" % viewport_size
		)
		check_true(review_rect.end.y <= bottom_panel_top + 0.5, "the review card sits above the bottom panel")
		hud.free()
		if is_instance_valid(review):
			review.free()
		CommandStack.clear()


# --- UX1.3 fix: wrapped cards survive the first layout pass -----------------


func test_wrapped_multi_line_notices_stay_visible_at_1280x720() -> void:
	var viewport_size := Vector2(1280.0, 720.0)
	var bottom_panel_top := viewport_size.y - float(BottomBar.HEIGHT)
	var industrial := "This scenario doesn't allow industrial lots. Remove the industrial lots to meet the scenario rules."
	var gone := "That building is no longer there. Pick another building."
	var hud := _make_hud(viewport_size)
	if hud == null:
		return
	var stack := hud.get_toast_stack()
	var card := stack.push_notice({"text": industrial, "severity": 1})
	var money_rect := hud.get_money_panel().get_global_rect()
	check_true(card != null, "the wrapped scenario notice renders a card")
	check_eq(stack.get_toast_count(), 1, "the wrapped notice is not evicted before layout")
	check_eq(stack.get_messages(), [industrial], "the wrapped text stays in the stack")
	if card != null:
		check_false(card.is_layout_settled(), "the card was not laid out when the stack fitted")
		check_true(card.visible and card.is_visible_in_tree(), "the wrapped notice card is visible")
		check_true(
			card.get_combined_minimum_size().y > 500.0,
			"before layout the raw wrapped label reports a huge height"
		)
		check_true(
			card.measured_height() > 0.0 and card.measured_height() < 200.0,
			"the measured height for the capped width stays small"
		)
		check_true(
			stack.get_column().size.y >= card.measured_height() - 0.5,
			"the stack reserves the measured wrapped card height"
		)
	var stack_rect := stack.get_global_rect()
	check_true(stack_rect.position.y >= money_rect.end.y - 0.01, "the wrapped stack stays below the MoneyPanel")
	check_true(stack_rect.position.y >= 0.0, "the wrapped stack top stays on screen")
	check_true(stack_rect.end.y <= bottom_panel_top + 0.5, "the wrapped stack stays above the bottom panel")

	var focus := stack.push_notice({"text": gone, "severity": 1, "focus": Vector3(20.0, 0.0, 20.0)})
	check_true(focus != null, "the wrapped relocate notice renders a card")
	check_eq(stack.get_toast_count(), 2, "both wrapped notices stay on screen")
	check_eq(stack.get_messages(), [industrial, gone], "both wrapped texts stay in the stack")
	if focus != null:
		check_true(focus.visible and focus.is_visible_in_tree(), "the wrapped relocate card is visible")
		check_true(focus.get_show_me_button().visible, "the wrapped relocate card keeps its Show me action")
		check_true(
			focus.get_combined_minimum_size().y > 500.0,
			"the second wrapped label also reports a huge height before layout"
		)
	stack_rect = stack.get_global_rect()
	check_true(stack_rect.position.y >= money_rect.end.y - 0.01, "the two wrapped cards stay below the MoneyPanel")
	check_true(stack_rect.position.y >= 0.0, "the two wrapped cards stay on screen")
	check_true(stack_rect.end.y <= bottom_panel_top + 0.5, "the two wrapped cards stay above the bottom panel")
	hud.free()


# --- helpers ----------------------------------------------------------------


func _make_hud(viewport: Vector2) -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return null
	CommandStack.clear()
	GameState.play_state = GameState.PlayState.PLAYING
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	if packed == null:
		check_true(false, "HUDRoot.tscn loads")
		return null
	var hud := packed.instantiate() as HUDRoot
	if hud == null:
		check_true(false, "HUDRoot.tscn has the HUDRoot script")
		return null
	root.add_child(hud)
	hud.layout_for_size(viewport)
	return hud


## 27 older history entries, then three visible cards with action rows.
func _seed_full_stack(hud: HUDRoot) -> ToastStack:
	var stack := hud.get_toast_stack()
	CommandStack.clear()
	for index in 27:
		stack.push_notice({"text": "Earlier notice %d" % index, "severity": 0})
	stack.clear()
	CommandStack.commit(DummyCommand.new())
	stack.push_notice({"text": "Building removed", "severity": 0, "undo": true})
	stack.push_notice({"text": "Look at the park", "severity": 0, "focus": Vector3(10.0, 0.0, 5.0)})
	stack.push_notice({"text": "Check the plan", "severity": 1, "undo": true, "focus": Vector3(20.0, 0.0, -5.0)})
	return stack


func _collect_buttons(node: Node) -> Array[Button]:
	var found: Array[Button] = []
	for child in node.get_children():
		if child is Button:
			found.append(child as Button)
		found.append_array(_collect_buttons(child))
	return found


func _make_stack() -> ToastStack:
	var stack := ToastStack.new()
	stack.size = Vector2(float(Tokens.TOAST_WIDTH), 0.0)
	var root := get_tree_root()
	if root != null:
		root.add_child(stack)
	return stack


func _free_stack(stack: ToastStack) -> void:
	if stack != null and is_instance_valid(stack):
		stack.free()
