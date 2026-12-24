extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/real.gd"
## D5: the automatic items at each of 30 houses with garden shrubs as wide as they are drawn, and as before.


class Before extends Node:
	signal garden_changed(areas: Array[Rect2])
	var real: Node
	func get_plants(area: Rect2) -> PackedVector3Array:
		var out := PackedVector3Array()
		for plant: Vector3 in real.get_plants(area):
			out.append(Vector3(plant.x, plant.y, plant.z if plant.z <= 0.4 or is_equal_approx(plant.z, 0.6) else 0.38))
		return out


func per_house(homes: Array) -> Dictionary:
	var out := {}
	for one: Array in homes:
		var names := []
		for entry: Dictionary in lane.registry._details.get_details(one[0].id):
			if not (entry["parts"] as Array).is_empty():
				names.append(entry["item"])
		names.sort()
		out[one[0].id] = names
	return out


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var free := lots()
	var made := []
	for n in free.size():
		var spec: Array = KINDS[n % 7]
		var house := build_on(free[n], styled(spec))
		if house != null:
			made.append([house, spec])
	await frames(200)
	await settled()
	var now := per_house(made)
	var before := Before.new()
	before.real = ServiceLocator.get_service(&"lot_gardens")
	main.add_child(before)
	ServiceLocator.register(&"lot_gardens", before)
	lane.registry._details._on_gardens_changed([Rect2(-1000, -1000, 2000, 2000)] as Array[Rect2])
	await frames(200)
	await settled()
	var was := per_house(made)
	var fewer := 0
	var bare := 0
	var totals := [0, 0]
	for one: Array in made:
		var a: Array = was[one[0].id]
		var b: Array = now[one[0].id]
		totals[0] += a.size()
		totals[1] += b.size()
		bare += 1 if b.size() < 3 and a.size() >= 3 else 0
		if a != b:
			fewer += 1
			var lost := a.duplicate()
			for item in b:
				lost.erase(item)
			var fresh := b.duplicate()
			for item in a:
				fresh.erase(item)
			print("INFO %s %s: %d to %d, lost %s, new %s" % [one[1][0], one[1][5], a.size(), b.size(), lost, fresh])
	print("RESULT %d houses, %d differ, %d nearly bare now, items %s" % [made.size(), fewer, bare, totals])
