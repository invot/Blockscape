extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Wave 0's vegetation fixtures and a fast pan at the level in settings.cfg. Also runs on the old tree.
## speed.gd <bare|meadow|woodland|pan|drag>

const FIXTURES := {"bare": [Rect2(), 0], "pan": [Rect2(), 0], "meadow": [Rect2(-40, -40, 80, 80), TerrainBrush.Mix.FLOWERS],
	"woodland": [Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND]}


func run() -> void:
	var name := arg(1)
	await start_sandbox()
	var environment: Object = ServiceLocator.get_service(&"environment")
	print("INFO level ", environment.call("get_quality") if environment != null else "old tree")
	if name == "drag":
		await _drag()
		return
	var row: Array = FIXTURES[name]
	if int(row[1]) != 0:
		await paint_cover(row[0], row[1])
	await frames(60)
	quiet_window()
	var camera := Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	var h := TerrainService.get_height_at(0, 0)
	if name == "pan":
		for i in 4:
			await time_path("pan %d, 300 m in 300 frames" % i, func(t: float) -> void:
				var x := lerpf(-150.0, 150.0, t if i % 2 == 0 else 1.0 - t)
				camera.look_at_from_position(Vector3(x, 12, 20), Vector3(x + 5, 0, -10)), 300)
		await time_path("same view, at rest", func(_t: float) -> void: pass, 300)
		return
	for i in 4:
		camera.look_at_from_position(Vector3(0, h + 1.7, 14), Vector3(0, h + 0.5, 0))
		await time_path("%s eye level, reading %d" % [name, i + 1], func(_t: float) -> void: pass, 300)
	camera.look_at_from_position(Vector3(0, 190, 230), Vector3.ZERO)
	await time_path("%s district" % name, func(_t: float) -> void: pass, 300)


func _drag() -> void:
	await add_community(Rect2(-100, 40, 200, 120), Vector2(30, 36))
	quiet_window()
	for family: StringName in [&"cottage", &"victorian", &"urban"]:
		for place: String in ["lot", "stage"]:
			var builder := lane.open_builder(null, lots()[2].id if place == "lot" else &"")
			builder.session.new_building()
			builder.session.request_action(&"set_family", {"value": family, "scope": &"building"})
			builder.session.set_mass(1, {"w": 10.0, "d": 9.0, "floors": 6})
			builder.session.select_mass(1)
			await frames(40)
			await time_drag("%s 6 floors, %s" % [family, place], builder, 90)
			builder.close()
			await frames(5)
