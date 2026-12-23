extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM4.2: library plants beside a cottage in the real district, then the painted
## woodland. The clock is paused throughout. boot.gd -- district.gd <cottage|woodland>

const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")


func run() -> void:
	await start_sandbox()
	if arg(1) == "woodland":
		await _woodland()
	else:
		await _cottage()


func _camera() -> Camera3D:
	var camera := Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	return camera


func _cottage() -> void:
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	var home := build_on(lots()[0], cottage())
	await frames(60)
	var at: Vector3 = home.get_transform().origin if home.has_method(&"get_transform") else Vector3(lots()[0].get_centroid().x, 0, lots()[0].get_centroid().y)
	print("INFO home ", at)
	var garden := Node3D.new()
	main.get_node("%World").add_child(garden)
	var ids := Plants.ids()
	# The empty lot beside the house, seen towards the house.
	var front := at + Vector3(-15, 0, 1)
	for i in 300:
		var id: StringName = [&"lawn", &"lawn", &"lawn", &"tuft", &"clover", &"lawn_daisy", &"weed"][i % 7]
		_plant(garden, id, i, front + Vector3((i % 20 - 10) * 0.7, 0, floorf(i / 20.0) * 0.7 - 5))
	var row: Array[StringName] = [&"meadow", &"wildflower", &"ornamental", &"meadow", &"shrub", &"wildflower", &"daisy", &"hedge", &"fern", &"ornamental", &"rose", &"grass", &"lupine", &"shrub"]
	for i in 14:
		_plant(garden, row[i], i, front + Vector3(5.5 + sin(i * 3.0) * 0.4, 0, (i - 7) * 0.9))
	_plant(garden, &"apple", 0, front + Vector3(3, 0, -5.5))
	_plant(garden, &"plum", 0, front + Vector3(3.5, 0, 5))
	var camera := _camera()
	for view: Array in [["grass", Vector3(-6, 0.9, 0.5), Vector3(8, 1.7, 0)], ["builder", Vector3(-10, 9, -9), Vector3(4, 0.5, 0)], ["district", Vector3(-60, 70, -70), Vector3(0, 0, 0)]]:
		camera.look_at_from_position(front + view[1], front + view[2])
		await frames(40)
		await shot("cottage_" + view[0])
	camera.look_at_from_position(front + Vector3(-6, 0.9, 0.5), front + Vector3(8, 1.7, 0))
	for i in 3:
		await frames(70)
		await shot("gust_%d" % i)
	print("INFO clock minute ", GameClock.get(&"minute"))


func _plant(parent: Node3D, id: StringName, i: int, at: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = Plants.mesh(id, i % Plants.variants(id))
	at.y = TerrainService.get_height_at(at.x, at.z)
	node.position = at
	node.rotation.y = i * 2.4
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if Plants.info(id).shadow < 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(node)


func _woodland() -> void:
	await paint_cover(Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND)
	await frames(240)
	var camera := _camera()
	var h := TerrainService.get_height_at(0, 0)
	for view: Array in [["grass", Vector3(0, h + 1.7, 14), Vector3(0, h + 0.5, 0)], ["district", Vector3(0, 190, 230), Vector3.ZERO]]:
		camera.look_at_from_position(view[1], view[2])
		await frames(30)
		await shot("woodland_" + view[0])
	quiet_window()
	var covers := main.find_children("*", "GroundCover", true, false)
	for shown: bool in [true, false, true, false]:
		for cover in covers:
			cover.visible = shown
		camera.look_at_from_position(Vector3(0, h + 1.7, 14), Vector3(0, h + 0.5, 0))
		await time_path("woodland grass, ground cover %s" % shown, func(_t: float) -> void: pass, 120)
	for view: Array in [["grass", Vector3(0, h + 1.7, 14), Vector3(0, h + 0.5, 0)], ["district", Vector3(0, 190, 230), Vector3.ZERO]]:
		camera.look_at_from_position(view[1], view[2])
		await time_path("woodland " + view[0], func(_t: float) -> void: pass, 200)
