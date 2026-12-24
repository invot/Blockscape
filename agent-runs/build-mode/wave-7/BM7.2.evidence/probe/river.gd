extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/ground.gd"
## BM7.2: a River and a Lake dug with the real tool by pointer, all seven surfaces laid over
## their banks, seen from above and from eye level.

const SURFACES: Array[StringName] = [&"dirt", &"gravel", &"stepping", &"flagstone", &"brick", &"concrete", &"boardwalk"]

var camera: Camera3D
var shots: Array = []


func run() -> void:
	await begin("meadow")
	# High ground first (the Cliff stamp), then a River and a Lake dug down through its middle.
	# One stroke each, so the plateau has one height (about 4 m).
	for z: float in [-10.0, 40.0]:
		await _dig("Cliff", [Vector2(-20, z), Vector2(20, z)], false, 0.3, 17.0)
	await _dig("River", [Vector2(-30, -10), Vector2(30, -10)], true, -1.0, 9.0)
	await _dig("Lake", [Vector2(-12, 40), Vector2(12, 40)], true, -1.0, 9.0)
	CommandStack.clear()
	var network: RoadNetwork = RoadService.get_network()
	var water := TerrainService.get_canvas().get_water_level()
	for place: Array in [["river", -10.0], ["lake", 40.0]]:
		var middle: float = place[1]
		var x := -18.0
		for surface: StringName in SURFACES:
			# From the flat above the bank down to just short of the water.
			var toe := middle
			while toe < middle + 16.0 and TerrainService.get_height_at(x, toe) < water + 0.35:
				toe += 0.25
			var top := middle + 17.0
			# As far down as the path tool allows.
			var plan: Dictionary = {}
			var end := toe
			while end < top - 2.0:
				end += 0.4
				plan = PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(x, top), Vector2(x, end)]),
					"surface": surface, "width": 1.8, "curved": false})
				if bool(plan["ok"]):
					break
			var high := TerrainService.get_height_at(x, top)
			var low := TerrainService.get_height_at(x, end)
			var steepest := 0.0
			var z := end
			while z < top:
				steepest = maxf(steepest, absf(TerrainService.get_height_at(x, z + 0.25) - TerrainService.get_height_at(x, z)) * 4.0)
				z += 0.25
			check(bool(plan["ok"]) and CommandStack.commit(RoadCommand.new(network, plan)),
				"%s path down the %s bank, %.1f m fall, steepest %.2f m/m %s" % [surface, place[0], high - low, steepest, plan["reason"]])
			shots.append([x, toe, top])
			x += 6.0
	await frames(200)
	ToolService.deactivate()
	for node: Node in main.find_children("HUDRoot", "", true, false):
		node.visible = false
	camera = Camera3D.new()
	camera.fov = 55
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	await _view("river_above", Vector3(1, 36, 22), Vector3(0, 2, -2))
	await _view("lake_above", Vector3(1, 36, 72), Vector3(0, 2, 48))
	# Eye level (1.6 m over the ground or the water) beside stepping, flagstone, brick, concrete.
	for place: Array in [["river", 0, -10.0], ["lake", 7, 40.0]]:
		var middle: float = place[2]
		for i in [2, 3, 4, 5]:
			var one: Array = shots[place[1] + i]
			var x: float = one[0]
			# From the lawn, at the plateau's outer face.
			await _eye("%s_eye_%s" % [place[0], SURFACES[i]], Vector2(x - 3.5, one[2] + 1.0), Vector2(x, one[2] - 9.0), water)
		# The foot of the outer face, from the lawn.
		for i in [2, 3, 4, 5]:
			var one: Array = shots[place[1] + i]
			var foot: float = one[2]
			while foot > middle and TerrainService.get_height_at(one[0], foot) < 0.3:
				foot -= 0.25
			await _view("%s_foot_%s" % [place[0], SURFACES[i]], Vector3(one[0] - 2.2, 1.6, foot + 3.0), Vector3(one[0], 0.4, foot - 0.5))
		var mid: Array = shots[place[1] + 4]
		await _eye("%s_eye_across" % place[0], Vector2(mid[0] - 3.0, middle - 2.0), Vector2(mid[0] + 1.0, middle + 6.0), water)
		await _eye("%s_eye_top" % place[0], Vector2(mid[0] - 2.5, middle + 7.0), Vector2(mid[0] + 0.5, middle + 2.0), water)


func _eye(name: String, from: Vector2, at: Vector2, water: float) -> void:
	await _view(name, Vector3(from.x, maxf(TerrainService.get_height_at(from.x, from.y), water) + 1.6, from.y),
		Vector3(at.x, maxf(TerrainService.get_height_at(at.x, at.y), water) + 0.3, at.y))


func _view(name: String, from: Vector3, at: Vector3) -> void:
	camera.look_at_from_position(from, at)
	await frames(60)
	await shot(name)


## One stroke with the mouse.
func _dig(mode: String, line: Array, say: bool = true, strength: float = -1.0, radius: float = -1.0) -> void:
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	await frames(5)
	var tool: TerrainTool = main.find_children("TerrainBrushTool", "", true, false)[0]
	tool.set_option(&"mode", mode)
	if radius > 0.0:
		tool.set_option(&"radius", radius)
	if strength > 0.0:
		tool.set_option(&"strength", strength)
	var middle: Vector2 = (line[0] + line[1]) * 0.5
	await look(ground(middle.x, middle.y), 90.0)
	var before := TerrainService.get_height_at(middle.x, middle.y)
	var first := to_screen(ground(line[0].x, line[0].y))
	move_to(first)
	await frames(3)
	button(first, MOUSE_BUTTON_LEFT, true)
	var last := first
	for i in 31:
		var p: Vector2 = line[0].lerp(line[1], i / 30.0)
		var at := to_screen(ground(p.x, p.y))
		move_to(at, MOUSE_BUTTON_MASK_LEFT, at - last)
		last = at
		await frames(2)
	button(last, MOUSE_BUTTON_LEFT, false)
	await frames(20)
	var canvas := TerrainService.get_canvas()
	var steepest := 0.0
	for k in 160:
		var z := middle.y - 20.0 + k * 0.25
		steepest = maxf(steepest, absf(canvas.get_height_at(middle.x, z + 0.25) - canvas.get_height_at(middle.x, z)) * 4.0)
	var now := TerrainService.get_height_at(middle.x, middle.y)
	if say:
		check(now < before - 0.5, "%s dug by pointer: %.2f m down, steepest bank %.2f m/m, water %.2f" % [mode, before - now, steepest, canvas.get_water_level()])
