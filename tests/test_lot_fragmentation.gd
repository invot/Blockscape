extends "res://tests/TestCase.gd"
## A boundary sampled every metre used to read as self-crossing: the tiler cut such a block into
## hundreds of convex wedges and typed most of it as scraps.

const CORNERS := [
	[Vector2(-70, -90), Vector2(110, -80), Vector2(90, 100), Vector2(-54.956, 200), Vector2(-90, 85)],
	[Vector2(-70, -90), Vector2(200, -155.68), Vector2(90, 100), Vector2(-44.03, 138.63), Vector2(-90, 85)],
]


func test_long_block_rings_do_not_shatter_into_scraps() -> void:
	for n in CORNERS.size():
		var result := _evaluate(CORNERS[n])
		for block in result["blocks"]:
			var items: Array = (result["lots"] as Array).filter(
				func(item: Dictionary) -> bool: return item["block_key"] == block["key"])
			var commons := items.filter(
				func(item: Dictionary) -> bool: return item["kind"] == &"commons").size()
			var label := "outline %d %s" % [n, block["key"]]
			check_true(commons <= 30, "%s keeps its open land in few pieces (%d)" % [label, commons])
			check_true(bool(LotTiler.check_coverage(block, items)["ok"]), "%s is covered" % label)
			var keys := {}
			for item: Dictionary in items:
				keys[item["key"]] = true
				check_true(Geom2D.is_simple(item["polygon"]), "%s is a simple ring" % item["key"])
			check_eq(keys.size(), items.size(), "%s gives every item its own key" % label)


## The second outline leaves the strip outside the perimeter street wrapped right round it.
func test_land_round_a_perimeter_street_carries_lots() -> void:
	var result := _evaluate(CORNERS[1])
	var outer := {}
	for block in result["blocks"]:
		if outer.is_empty() or Geom2D.signed_area(block["polygon"]) > Geom2D.signed_area(outer["polygon"]):
			outer = block
	check_true((outer["holes"] as Array).is_empty(), "the ring of land is opened to its street")
	var lots := 0
	for item: Dictionary in result["lots"]:
		if item["block_key"] != outer["key"]:
			continue
		check_true(Geom2D.is_simple(item["polygon"]), "%s is a simple ring" % item["key"])
		if item["kind"] == &"lot":
			lots += 1
			check_true(item["frontage_edge"] != &"", "%s fronts a street" % item["key"])
	check_true(lots >= 30, "the land outside the street is laid out in lots (%d)" % lots)


func _evaluate(corners: Array) -> Dictionary:
	var plan := CommunityPlan.new()
	plan.id = &"plan_fragmentation"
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
	return PlanEvaluator.evaluate(plan.to_snapshot())
