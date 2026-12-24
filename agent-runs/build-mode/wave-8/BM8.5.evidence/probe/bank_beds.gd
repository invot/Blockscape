extends "res://agent-runs/build-mode/wave-8/BM8.1.evidence/probe/bank.gd"
## D8 again with planted beds beside the bank: is the lawn behind the stone edge still the lawn's colour?


func leave() -> void:
	await super()
	var bank: Array = home().blueprint.blocks.get("attachment_ground", {}).get("bank", [])
	if bank.is_empty():
		return
	var at := home().transform * Transform3D(Basis.IDENTITY, -Vector3(home().blueprint.footprint_centroid().x, 0, home().blueprint.footprint_centroid().y))
	var mid := Vector3.ZERO
	for row: Array in bank:
		mid += at * Vector3(row[0] + 0.78, 0, row[1] + 0.78) / bank.size()
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	await frames(5)
	ToolService.set_option(&"mode", "Mixed planting")
	await far_look(mid, atan2(-lots()[2].frontage_dir.x, lots()[2].frontage_dir.y) + 0.6, 12.0, 14.0)
	var side := lots()[2].frontage_dir.orthogonal()
	for k in 3:
		for i in 3:
			var p := Vector2(mid.x, mid.z) + side * (5.0 + i * 1.5)
			await click(to_screen(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y)))
			await frames(6)
	ToolService.deactivate()
	await frames(40)
	print("INFO beds painted beside the bank")
