extends "res://agent-runs/build-mode/wave-8/BM8.5.evidence/probe/plants.gd"
## The same climbers on the same walls without and with details: how many leaves are left?
## Roots at every free place of the front, a side and the back; every style; details at 0.5 and 1.

const FAMILIES: Array[StringName] = [&"cottage", &"suburban", &"craftsman", &"victorian", &"brick", &"contemporary", &"urban", &"commercial", &"industrial", &"civic"]




func run() -> void:
	percent = 100
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var free := lots()
	var sums := {}
	for f in FAMILIES.size():
		var got := {}
		for share: float in [0.0, 0.5, 1.0]:
			var plan := styled([[Rect2(0, 0, 11, 8), 0, 2, {}]], FAMILIES[f])
			plan.seed_value = 40 + f
			if share > 0.0:
				plan.set_detail_rules(DetailRules.rules(share))
			for n in 17:
				var face := 0 if n < 10 else 1
				plan.climbers.append(ClimberRules.make(90 + n, ["ivy", "wisteria", "rose"][n % 3], ClimberRules.wall_host(1, face, 11.0 if face == 0 else 8.0, 0.75 + (n if face == 0 else n - 10)), 5 + f))
			plan.rebuild_cells()
			var house := build_on(free[f * 3 + int(share * 2.0)], plan)
			if house == null:
				continue
			await frames(10)
			await grown()
			var node: Node3D = lane.registry._planted.get(house.id, {}).get("node")
			var rows := {}
			for one: Node in nodes(node) if is_instance_valid(node) else []:
				rows[one.plant["id"] if one.plant.has("id") else one.name] = facts(one)[0]
			got[share] = rows
		var line := ""
		for id: Variant in got.get(0.0, {}):
			var all: Array = [0.0, 0.5, 1.0].map(func(s: float) -> int: return got.get(s, {}).get(id, -1))
			line += "  %s: %s" % [id, all]
			for i in 3:
				sums[i] = sums.get(i, 0) + maxi(all[i], 0)
			if all[0] > 5 and all[1] <= 5:
				sums["bare at 50 %"] = sums.get("bare at 50 %", 0) + 1
			if all[0] > 5 and all[2] <= 5:
				sums["bare at 100 %"] = sums.get("bare at 100 %", 0) + 1
			if all[0] > 5:
				sums["plants with leaves before"] = sums.get("plants with leaves before", 0) + 1
		print("INFO %s%s" % [FAMILIES[f], line])
	print("RESULT leaves %s" % sums)
