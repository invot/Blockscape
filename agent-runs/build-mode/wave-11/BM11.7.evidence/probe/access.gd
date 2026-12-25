extends "ui.gd"
## Access points as a player meets them: a new plan drawn by mouse, and a built community reopened.

var session: CommunityPlannerSession

func named(text: String) -> bool:
	for node in get_tree().root.find_children("*", "BaseButton", true, false):
		var b := node as BaseButton
		if b.is_visible_in_tree() and not b.disabled and (words(b) == text or (b is Button and (b as Button).text.strip_edges() == text)):
			await click(b.get_global_rect().get_center())
			await frames(15)
			return true
	print("INFO no button '%s'" % text)
	return false

func entries() -> Array:
	return session.get_plan_snapshot().get("entries", [])

func spot(row: Dictionary) -> Vector2:
	return ArcEdgeMath.param_to_point(session.get_plan_snapshot()["edges"], int(row["edge_index"]), float(row["t_along_edge"]))

func step(id: StringName) -> void:
	for node in get_tree().root.find_children("*", "BaseButton", true, false):
		if (node as Control).is_visible_in_tree() and words(node).to_lower().begins_with(String(id)):
			await click((node as Control).get_global_rect().get_center())
			await frames(15)
			break
	print("INFO step ", session.get_step())

func card(tag_name: String) -> void:
	for c in get_tree().root.find_children("SelectionCard", "", true, false):
		print("INFO card at %s visible %s title '%s' delete %s" % [tag_name, (c as Control).is_visible_in_tree(), c.get_title_text(), c.get_action_button(&"delete") != null])

func look(name: String) -> void:
	print("INFO %s entries %s selection %s hover %s undo %d" % [name, entries().map(func(e: Dictionary) -> String: return str(e["id"])), session.get_planner_snapshot()["selection"], session.get_hover().get("cursor_hint", ""), session.undo_depth()])
	card(name)
	await picture(name)

func run() -> void:
	await begin()
	session = ServiceLocator.get_service(&"community_planner")
	await mode(GameState.Mode.COMMUNITY)
	if tiles().is_empty(): # the click closed the open drawer
		await mode(GameState.Mode.COMMUNITY)
	await tap("Rectangle")
	await picture("a_setup")
	await named("Draw rectangle")
	await aim(Vector2(0, 110), 20.0, 55.0, 190.0)
	await go(Vector2(-70, 60), false, 4)
	press(Vector2(-70, 60), true)
	await go(Vector2(70, 172), true)
	press(Vector2(70, 172), false)
	await frames(30)
	print("INFO closed ", session.is_boundary_closed(), " step ", session.get_step())
	await step(&"access")
	await frames(20)
	print("INFO suggestions ", session.get_planner_snapshot()["access_suggestions"])
	await go(Vector2(10, 110))
	await look("a_step")
	await go(Vector2(-60, 80))
	await look("a_hover_inside")
	if entries().is_empty():
		await named("Accept all")
	await frames(30)
	await tick(Vector2(-70, 110))
	await frames(30)
	await look("a_two")
	var row: Dictionary = entries().back()
	await go(spot(row))
	await look("a_over_entry")
	await tick(spot(row))
	await look("a_selected")
	await key(KEY_DELETE)
	await frames(20)
	await look("a_after_del")
	await key(KEY_Z, true)
	await frames(20)
	await look("a_undone")
	# Without any access point the planner suggests one by the road.
	for row_left: Dictionary in entries():
		await tick(spot(row_left))
		for b in get_tree().root.find_children("CardAction_delete", "Button", true, false):
			if (b as Control).is_visible_in_tree():
				await click((b as Control).get_global_rect().get_center())
				break
		await frames(20)
	print("INFO after the card's Delete: ", entries().size(), " left, suggestions ", session.get_planner_snapshot()["access_suggestions"].size())
	await go(Vector2(40, 100))
	await look("a_suggested")
	for ghost: Dictionary in session.get_planner_snapshot()["access_suggestions"]:
		await go(ghost["point"])
		await look("a_suggested_hover")
		await tick(ghost["point"])
		await look("a_suggested_taken")
		break
	for other: StringName in [&"area", &"streets", &"lots", &"gaps", &"zones"]:
		await step(other)
		await go(Vector2(-20, 95))
		await frames(10)
		await look("a_hover_" + String(other))
		var overlay: Object = get_tree().root.find_children("*", "PlanOverlay", true, false)[0]
		print("INFO dashed guides on %s: %d" % [other, overlay.call("get_guides").size()])
	await reopened()


## Build it, look away, and open it again from its card's own action.
func reopened() -> void:
	await step(&"review")
	print("INFO commit ", session.request_planner_action(&"commit", {}), " ", session.get_last_commit_refusal())
	session.request_planner_action(&"confirm_commit", session.get_commit_confirm())
	await frames(60)
	var book: CommunityRegistry = ServiceLocator.get_service(&"communities")
	print("INFO communities ", book.count())
	if book.count() == 0:
		return
	EventBus.action_requested.emit(StringName("edit_community:%s" % book.get_communities()[0].id), null)
	await frames(30)
	await step(&"access")
	await go(Vector2(0, 100))
	await look("a_built_step")
	await tick(Vector2(-70, 110))
	await tick(Vector2(-70, 110))
	await look("a_built_selected")
	await key(KEY_DELETE)
	await frames(20)
	await look("a_built_deleted")
	await key(KEY_Z, true)
	await frames(20)
	await look("a_built_undone")
	await tick(spot(entries()[0]))
	await look("a_built_first_selected")
	await key(KEY_DELETE)
	await frames(20)
	await look("a_built_first_deleted")
