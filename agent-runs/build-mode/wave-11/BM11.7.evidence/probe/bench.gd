extends "ui.gd"
## A bench placed from its own tile, seen from near, then under the bulldozer.

func run() -> void:
	await begin()
	await town(1)
	await mode(GameState.Mode.BUILD)
	print("INFO props tile ", await tap("Props"))
	await frames(40)
	await picture("g_drawer")
	print("INFO bench tile ", await tap("Bench"))
	await frames(20)
	await aim(Vector2(-22, 24), 20.0, 30.0, 12.0)
	await tick(Vector2(-22, 24))
	await frames(20)
	var field: PropField = main.find_children("*", "PropField", true, false)[0]
	print("INFO placed ", field.get_props().size() if field.has_method("get_props") else -1)
	await strip(&"demolish")
	await go(Vector2(-18, 30))
	await picture("g_bench")
	await go(Vector2(-22, 24))
	await frames(10)
	await picture("g_bench_marked")
