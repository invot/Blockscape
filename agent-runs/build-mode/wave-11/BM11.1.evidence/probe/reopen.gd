extends "res://agent-runs/build-mode/wave-11/BM11.7.evidence/probe/access.gd"
## A built community reopened by its tile in the menu; an access point put on its edge with the mouse,
## removed with Del, back with Ctrl+Z.


func run() -> void:
	await begin()
	await add_community(Rect2(-70, 40, 140, 140), Vector2(18, 28))
	if GameState.mode != GameState.Mode.COMMUNITY or not hud.get_flyout().is_visible_in_tree():
		await mode(GameState.Mode.COMMUNITY)
	await tap("Communities")
	print("INFO tiles ", tiles().map(words))
	var book: CommunityRegistry = ServiceLocator.get_service(&"communities")
	check(book.count() == 1 and await named("Edit"), "Edit on its card in the menu")
	await frames(30)
	session = ServiceLocator.get_service(&"community_planner")
	check(session != null and session.is_active(), "the planner is open on it")
	await step(&"access")
	await aim(Vector2(0, 110), 0.0, 60.0, 230.0)
	var had := entries().size()
	await go(Vector2(-70, 110))
	await tick(Vector2(-70, 110))
	check(entries().size() == had + 1, "a click on the edge adds an access point (%d to %d)" % [had, entries().size()])
	await tick(Vector2(-70, 110))
	await look("r_selected")
	await key(KEY_DELETE)
	await frames(20)
	check(entries().size() == had, "Del removes it")
	await key(KEY_Z, true)
	await frames(20)
	check(entries().size() == had + 1, "Ctrl+Z brings it back")
