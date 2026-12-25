extends "ui.gd"
## What a resting pointer shows in the builder and with a street, a fence and a house design in hand.

func run() -> void:
	await begin()
	await town(1)
	await mode(GameState.Mode.BUILD)
	await aim(Vector2(-60, 80), 25.0, 45.0, 70.0)
	print("INFO design ", await tap("Cottage"))
	await go(lots()[8].get_centroid())
	await frames(20)
	await picture("k_design")
	await key(KEY_ESCAPE)
	for name: String in ["Fences", "Paths"]:
		print("INFO ", name, " ", await tap(name), " ", tiles().map(words))
		await picture("k_%s" % name.to_lower())
	print("INFO own ", await tap("Build your own"))
	await frames(20)
	await tap("New building")
	await frames(90)
	print("INFO tiles ", tiles().map(words))
	for at: Vector2 in [Vector2(800, 430), Vector2(720, 380), Vector2(900, 500)]:
		await point_px(at)
		await frames(20)
		await picture("k_builder_%d" % int(at.x))
	await mode(GameState.Mode.COMMUNITY)
	print("INFO streets ", await tap("Streets"), " ", tiles().map(words))
	print("INFO street ", await tap("Roads"), " ", tiles().map(words))
	print("INFO street ", await tap("Street"), await tap("Local street"))
	await go(lots()[8].get_centroid())
	await frames(20)
	await picture("k_street")
