extends "plants.gd"
## D9 over every lot of a district: where a house with a porch opens, and whether it fits there;
## where it doesn't, whether a place further back would have.

func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	for depth: float in [2.4, 3.6]:
		var maker := BlockSession.new()
		maker.plan = styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])
		maker.selected = 1
		maker.request_action(&"add_attachment", {"preset": &"porch_covered"})
		maker.request_action(&"set_attachment", {"key": "depth_m", "value": depth})
		var made := maker.blueprint()
		var tally := {"fits": 0, "blocked": 0, "had room": 0}
		for lot in lots():
			var site := BlockLotSite.for_lot(made, lot.id, lane.registry)
			var at: Transform3D = site["transform"]
			var bent := Geometry2D.decompose_polygon_in_convex(lot.polygon).size() > 1
			var quote := _quote(made, lot, at)
			if (quote.get("blocking", []) as Array).is_empty():
				tally["fits"] += 1
				continue
			tally["blocked"] += 1
			var room := -1.0
			for i in range(1, 25):
				var back := at
				back.origin -= Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y) * i * 0.25
				if (_quote(made, lot, back).get("blocking", []) as Array).is_empty():
					room = i * 0.25
					break
			tally["had room"] += int(room > 0)
			print("INFO porch %.1f %s: concave %s, %d corners, '%s', fits %.2f m further back" % [depth, lot.id, bent, lot.polygon.size(), quote.get("reason"), room])
		print("RESULT porch %.1f m deep: %s" % [depth, tally])


func _quote(made: BuildingBlueprint, lot: ZoneParcel, at: Transform3D) -> Dictionary:
	return LiveLotQuote.compute({"kind": LiveLotQuote.KIND_NEW, "blueprint": made, "parcel_id": lot.id, "registry": lane.registry,
		"anchor": Vector2(at.origin.x, at.origin.z), "rotation": at.basis.get_euler().y, "snap": false, "terrain": TerrainService})
