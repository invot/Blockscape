extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Buildings without decks, porches and balconies: what they cost, and cities of an older
## build. price.gd costs <file> | make | read. The same file runs in both trees.

const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const FAMILIES: Array[StringName] = [&"cottage", &"suburban", &"craftsman", &"victorian", &"traditional_brick", &"contemporary", &"modern_urban", &"commercial", &"industrial", &"civic"]
var dice := RandomNumberGenerator.new()


func some(i: int) -> BlockPlan:
	dice.seed = 7000 + i
	var rows := [[Rect2(0, 0, dice.randi_range(12, 40) * 0.5, dice.randi_range(10, 30) * 0.5), 0, dice.randi_range(1, 6), {"roof": ["gable", "hip", "flat", "shed"][dice.randi() % 4]}]]
	if dice.randf() < 0.5:
		rows.append([Rect2(rows[0][0].size.x, 1, dice.randi_range(8, 20) * 0.5, dice.randi_range(8, 16) * 0.5), 0, dice.randi_range(1, 3), {}])
	var plan := design("P%d" % i, rows)
	if i % 4 != 0:
		Choices.set_family(plan, FAMILIES[i % 10], {"scope": &"building", "part": 1, "surface": {}})
		plan.rebuild_cells()
	return plan


func run() -> void:
	match arg(1):
		"costs":
			var out := {}
			for i in 400:
				var plan := some(i)
				var made := plan.compile(StringName("p%d" % i))
				out["p%d" % i] = [made.calculate_base_cost(), hash(var_to_str(plan.to_dict()))] if made != null else null
			for design_row: Variant in BlueprintLibrary.list_stock():
				if design_row is BuildingBlueprint:
					out["stock_" + str(design_row.id)] = [design_row.calculate_base_cost(), 0]
			FileAccess.open(arg(2), FileAccess.WRITE).store_string(JSON.stringify(out, "\n"))
			print("RESULT costs of %d" % out.size())
		"make":
			await start_sandbox(false)
			EconomyManager.set_balance_cents(2_000_000_000)
			await add_community(Rect2(-120, -60, 240, 200), Vector2(26, 34))
			for lot in lots().slice(0, 26):
				build_on(lot, some(lots().size()))
			var said := {}
			for home in lane.registry.get_all():
				said[str(home.id)] = [home.blueprint.calculate_base_cost(), home.blueprint.blocks]
			FileAccess.open("user://old.txt", FileAccess.WRITE).store_string(var_to_str({"homes": said, "funds": EconomyManager.get_balance_cents()}))
			check(SaveService.save_slot(&"old") == OK, "saved %d houses" % said.size())
		"read":
			await start_sandbox(false)
			var old: Dictionary = str_to_var(FileAccess.get_file_as_string("user://old.txt"))
			for round in 2:
				check(SaveService.load_slot(&"old") == OK, "loads, round %d" % round)
				await frames(60)
				check(EconomyManager.get_balance_cents() == old["funds"], "the same balance")
				var same := 0
				var free := 0
				for home in lane.registry.get_all():
					var was: Array = old["homes"][str(home.id)]
					same += int(home.blueprint.calculate_base_cost() == was[0] and home.blueprint.blocks == was[1])
					var again := BlockPlan.from_dict(home.blueprint.blocks).compile(home.blueprint.id)
					again.name = home.blueprint.name
					var quote := LiveLotQuote.compute({"kind": &"revision", "building_id": home.id, "blueprint": again, "registry": lane.registry, "terrain": TerrainService})
					free += int(int(quote.get("charge_cents", -1)) == 0)
					if int(quote.get("charge_cents", -1)) != 0:
						print("INFO charge ", quote.get("charge_cents"), " ", quote.get("reason"))
				check(same == old["homes"].size(), "%d of %d cost and are what they were" % [same, old["homes"].size()])
				check(free == same, "%d open and apply again for nothing" % free)
				check(SaveService.save_slot(&"old") == OK, "saved by this build")
