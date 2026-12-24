extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/price.gd"
## A city and saved designs of the Wave 7 build, with porches, decks, balconies, a fence and a
## path-less garden: old.gd make (run in that tree) | read (here, same user folder).

const PRESETS: Array[StringName] = [&"porch_covered", &"deck_raised", &"balcony_plain", &"porch_open", &"deck_patio", &"deck_stepped"]


func furnished(i: int) -> BlockPlan:
	var session := BlockSession.new()
	session.plan = some(i)
	session.selected = int(session.plan.masses[0]["id"])
	for k in 1 + i % 2:
		session.request_action(&"add_attachment", {"preset": PRESETS[(i + k * 2) % PRESETS.size()]})
	return session.plan


func run() -> void:
	match arg(1):
		"make":
			await start_sandbox(false)
			EconomyManager.set_balance_cents(2_000_000_000)
			await add_community(Rect2(-120, -60, 240, 200), Vector2(26, 34))
			var n := 0
			for lot in lots().slice(0, 30):
				build_on(lot, furnished(n))
				n += 1
			var fences := ServiceLocator.get_service(&"fences")
			var g: Vector2 = lots()[-1].get_centroid()
			CommandStack.commit(fences.build_fence(&"picket", 1.4, PackedVector2Array([g - Vector2(4, 0), g + Vector2(4, 0)])))
			for i in 6:
				var session := BlockSession.new()
				session.plan = furnished(100 + i)
				session.plan.name = "Old design %d" % i
				session.design_id = StringName("old_%d" % i)
				check(BlueprintLibrary.save_user(session.blueprint()) == OK, "design %d saved" % i)
			var said := {}
			for home in lane.registry.get_all():
				said[str(home.id)] = [home.blueprint.calculate_base_cost(), home.blueprint.blocks, home.transform]
			var designs := {}
			for made: BuildingBlueprint in BlueprintLibrary.list_user():
				designs[str(made.id)] = [made.calculate_base_cost(), made.blocks]
			FileAccess.open("user://old.txt", FileAccess.WRITE).store_string(var_to_str({"homes": said, "designs": designs, "funds": EconomyManager.get_balance_cents(), "fences": fences.save_state()}))
			var with := said.values().filter(func(h: Array) -> bool: return not h[1].get("attachments", []).is_empty()).size()
			check(SaveService.save_slot(&"old") == OK, "saved %d houses, %d with attachments, %d designs" % [said.size(), with, designs.size()])
		"read":
			await start_sandbox(false)
			var old: Dictionary = str_to_var(FileAccess.get_file_as_string("user://old.txt"))
			for round in 2:
				check(SaveService.load_slot(&"old") == OK, "loads, round %d" % round)
				await frames(60)
				lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
				check(EconomyManager.get_balance_cents() == old["funds"], "the same balance")
				check(lane.registry.get_all().size() == old["homes"].size(), "%d houses" % lane.registry.get_all().size())
				var same := 0
				var free := 0
				for home in lane.registry.get_all():
					var was: Array = old["homes"][str(home.id)]
					var ok: bool = home.blueprint.calculate_base_cost() == was[0] and plain(home.blueprint.blocks) == plain(was[1]) and (home.transform as Transform3D).is_equal_approx(was[2])
					same += int(ok)
					if not ok:
						print("INFO differs ", home.id, " ", was[0], " ", home.blueprint.calculate_base_cost(), " ", _apart(plain(was[1]), plain(home.blueprint.blocks)))
					var again := BlockPlan.from_dict(home.blueprint.blocks).compile(home.blueprint.id)
					again.name = home.blueprint.name
					var then: Dictionary = plain(was[1])
					then.erase("attachment_cut") # The ground itself; written when it is applied.
					var fresh: bool = plain(again.blocks) != then
					var quote := LiveLotQuote.compute({"kind": &"revision", "building_id": home.id, "blueprint": again, "registry": lane.registry, "terrain": TerrainService})
					var cents := int(quote.get("charge_cents", -1))
					free += int(cents == 0 and not fresh)
					if cents != 0 or fresh:
						print("INFO %s opened again: charge %s %s differs %s" % [home.id, cents, quote.get("reason"), _apart(plain(was[1]), plain(again.blocks))])
				check(same == old["homes"].size(), "%d of %d cost and are what they were" % [same, old["homes"].size()])
				check(free == old["homes"].size(), "%d open and apply again for nothing, with the same design" % free)
				var good := 0
				for made: BuildingBlueprint in BlueprintLibrary.list_user():
					var was: Array = old["designs"].get(str(made.id), [0, {}])
					var again: BuildingBlueprint = BlockPlan.from_dict(made.blocks).compile(made.id)
					good += int(made.calculate_base_cost() == was[0] and plain(made.blocks) == plain(was[1]) and again.calculate_base_cost() == was[0])
				check(good == old["designs"].size() and good > 0, "%d of %d saved designs: the same, the same price" % [good, old["designs"].size()])
				var fences := ServiceLocator.get_service(&"fences")
				check(fences.get_fences().size() == 1 and (not ServiceLocator.has_service(&"climbers") or (ServiceLocator.get_service(&"climbers") as Object).call(&"get_plants").is_empty()), "the fence, and no plants")
				await shot("old_%d" % round)
				check(SaveService.save_slot(&"old") == OK, "saved by this build")


## As the notes in old.txt keep it: numbers to a thousandth of a millimetre, lists without a type.
func plain(value: Variant) -> Variant:
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[key] = plain(value[key])
		return out
	if value is Array:
		var list := []
		for one: Variant in value:
			list.append(plain(one))
		return list
	return "%.6f" % value if value is float else value


func _apart(a: Dictionary, b: Dictionary) -> Array:
	var out := []
	for key: Variant in a:
		if not b.has(key) or b[key] != a[key]:
			out.append(key)
			if a[key] is Dictionary and b.get(key) is Dictionary:
				for part: Variant in a[key]:
					var x: Variant = a[key][part]
					var y: Variant = b[key].get(part)
					if x is Array and y is Array and x.size() == y.size():
						for i in x.size():
							if x[i] != y[i]:
								out.append("%s[%d] %s, now %s" % [part, i, x[i], y[i]])
					elif x != y:
						out.append(part)
	for key: Variant in b:
		if not a.has(key):
			out.append("+" + str(key))
	return out
