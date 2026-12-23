extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Popping while moving, exact restoration on screen, gust, dusk, low quality.
## run.sh <scratch> motion.gd [high|low]

const SMALL := Vector2i(200, 112)

var camera: Camera3D
var cover: GroundCover


func run() -> void:
	await start_sandbox()
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	var tag := arg(1, "high")
	wind.set_quality(StringName(tag))
	cover = (main.find_children("LandscapePlants", "", true, false)[0] as LandscapePlants).cover
	var world: SubViewport = main.get_node("%WorldViewport")
	camera = Camera3D.new()
	camera.far = 2000
	world.add_child(camera)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for lot in lots().slice(0, 6):
		build_on(lot, cottage())
	await paint_cover(Rect2(-60, -80, 120, 60), TerrainBrush.Mix.WOODLAND)
	camera.make_current()
	for node in main.find_children("*", "ZoneOverlayMesh", true, false) + main.find_children("*", "CommunityOverlay", true, false) + main.find_children("HUDRoot", "", true, false):
		node.visible = false
	await frames(30)
	wind.set_process(false) # still air: every change on screen comes from the camera
	for path: Array in [["lawn eye", 1.7, 0.4, 14.0, -6.0], ["lawn builder", 12.0, 0.0, 30.0, 10.0], ["wood eye", 1.9, 1.5, 4.0, -16.0], ["district", 70.0, 0.0, 110.0, 40.0]]:
		for shown: bool in [false, true]:
			cover.visible = shown
			await _dolly("%s %s, %s" % [tag, path[0], "cover" if shown else "no cover"], path)
	cover.visible = true
	# A clearance on screen, then gone.
	_look(Vector3(0, 0, 0), 3.0, 9.0)
	await _settle()
	var untouched := _grab()
	await _settle()
	await shot("%s_undo_control" % tag)
	print("RESULT picture control, nothing done | differs by %.3f" % _difference(untouched, _grab()))
	var before := _grab()
	await shot("%s_undo_before" % tag)
	cover.set_clearance(&"probe", [PackedVector2Array([Vector2(-3, -3), Vector2(3, -3), Vector2(3, 2), Vector2(-3, 2)])])
	await _settle()
	await shot("%s_undo_during" % tag)
	print("RESULT picture during | differs by %.3f" % _difference(before, _grab()))
	cover.clear_clearance(&"probe")
	await _settle()
	await shot("%s_undo_after" % tag)
	print("RESULT picture after | differs by %.3f" % _difference(before, _grab()))
	wind.set_process(true)
	var home := lane.registry.get_all()[0].transform.origin
	camera.look_at_from_position(home + Vector3(9, 1.6, 13), home + Vector3(0, 1.2, 0))
	await _settle()
	for i in 3:
		await shot("%s_gust%d" % [tag, i])
		await get_tree().create_timer(0.7).timeout
	var sun: DirectionalLight3D = main.find_children("*", "DirectionalLight3D", true, false)[0]
	sun.rotation = Vector3(deg_to_rad(-9), sun.rotation.y, 0)
	sun.light_color = Color(1.0, 0.62, 0.36)
	sun.light_energy *= 0.6
	for node: WorldEnvironment in main.find_children("*", "WorldEnvironment", true, false):
		node.environment.ambient_light_energy *= 0.45
		node.environment.background_energy_multiplier *= 0.4
	await shot("%s_dusk_garden" % tag)
	_look(Vector3(0, 0, 0), 1.7, 14.0)
	await _settle()
	await shot("%s_dusk_lawn" % tag)
	_look(Vector3(0, 0, 40), 70.0, 90.0)
	await _settle()
	await shot("%s_dusk_district" % tag)


func _look(at: Vector3, up: float, back: float) -> void:
	var h := TerrainService.get_height_at(at.x, at.z)
	camera.look_at_from_position(Vector3(at.x, h + up, at.z + back), Vector3(at.x, h + 0.3, at.z))


func _settle() -> void:
	await frames(4)
	while cover.visible and not cover.is_settled():
		await frames(1)
	await frames(60)


func _grab() -> PackedByteArray:
	var image := get_tree().root.get_texture().get_image()
	image.resize(SMALL.x, SMALL.y, Image.INTERPOLATE_BILINEAR)
	image.convert(Image.FORMAT_L8)
	return image.get_data()


func _difference(a: PackedByteArray, b: PackedByteArray) -> float:
	var total := 0
	for i in a.size():
		total += absi(a[i] - b[i])
	return float(total) / a.size()


## About 11 cm per frame at eye level, straight ahead. A pop is a frame that changes far more than its neighbours.
func _dolly(label: String, path: Array) -> void:
	var changes: Array[float] = []
	var peaks: Array[float] = []
	var last := PackedByteArray()
	for i in 90:
		var z: float = lerpf(path[3], path[4], i / 180.0) if path[0] != "district" else lerpf(path[3], path[4], i / 90.0)
		var h := TerrainService.get_height_at(0.0, z)
		camera.look_at_from_position(Vector3(0, h + path[1], z), Vector3(0, h + path[2], z - 14.0))
		if i == 0:
			await _settle()
		await drawn(1)
		var now := _grab()
		if i > 2:
			changes.append(_difference(last, now))
			var peak := 0.0
			for by in range(0, SMALL.y - 15, 16):
				for bx in range(0, SMALL.x - 19, 20):
					var sum := 0
					for y in range(by, by + 16):
						for x in range(bx, bx + 20):
							var k := y * SMALL.x + x
							sum += absi(now[k] - last[k])
					peak = maxf(peak, sum / 320.0)
			peaks.append(peak)
		last = now
	changes.sort()
	peaks.sort()
	print("RESULT motion | %s | frame change p50 %.2f max %.2f | worst block p50 %.2f p95 %.2f max %.2f" % [label,
		changes[changes.size() / 2], changes[-1], peaks[peaks.size() / 2], peaks[int(peaks.size() * 0.95)], peaks[-1]])
