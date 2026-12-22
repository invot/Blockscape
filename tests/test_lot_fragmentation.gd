extends "res://tests/TestCase.gd"
## A boundary sampled every metre used to read as self-crossing: the tiler cut such a block into
## hundreds of convex wedges and typed most of it as scraps.

const CORNERS := [
	[Vector2(-70, -90), Vector2(110, -80), Vector2(90, 100), Vector2(-54.956, 200), Vector2(-90, 85)],
	[Vector2(-70, -90), Vector2(200, -155.68), Vector2(90, 100), Vector2(-44.03, 138.63), Vector2(-90, 85)],
]


func test_long_block_rings_do_not_shatter_into_scraps() -> void:
	for n in CORNERS.size():
		var plan := CommunityPlan.new()
		plan.id = &"plan_fragmentation"
		var corners: Array = CORNERS[n]
		var edges: Array[CommunityEdge] = []
		for i in corners.size():
			var edge := CommunityEdge.new()
			edge.start = corners[i]
			edge.end = corners[(i + 1) % corners.size()]
			edges.append(edge)
		plan.edges = edges
		var entry := EntryNode.new()
		entry.id = &"entry"
		entry.edge_index = 2
		entry.t_along_edge = 0.5
		entry.mode = EntryNode.Mode.BIKE
		plan.entries.assign([entry])
		plan.params = PlanParams.from_dict({"pattern": "courts", "perimeter_street": true})
		var result := PlanEvaluator.evaluate(plan.to_snapshot())
		for block in result["blocks"]:
			var items: Array = (result["lots"] as Array).filter(
				func(item: Dictionary) -> bool: return item["block_key"] == block["key"])
			var commons := items.filter(
				func(item: Dictionary) -> bool: return item["kind"] == &"commons").size()
			var label := "outline %d %s" % [n, block["key"]]
			check_true(commons <= 30, "%s keeps its open land in few pieces (%d)" % [label, commons])
			check_true(bool(LotTiler.check_coverage(block, items)["ok"]), "%s is covered" % label)
