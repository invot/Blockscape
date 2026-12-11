extends SceneTree
## Negative control for `_check_extraction_conservation` in `tests/test_cp32_street_edit.gd`.
## The check must pass on the real result and must fail when a block is removed from it — that
## is the "dropped block land" case a reserve defined as `boundary − blocks` cannot see.


func _initialize() -> void:
	await process_frame
	var test: Object = (load("res://tests/test_cp32_street_edit.gd") as GDScript).new()
	var session = test.call("_session", test.call("_fixture_plan", 150.0, 150.0, {}))
	var result: Dictionary = session.evaluate_preview_now()
	var before := _failure_count(test)
	test.call("_check_extraction_conservation", result, "control-intact")
	print("PROBE intact new_failures=%d (expect 0)" % (_failure_count(test) - before))

	var blocks: Array = (result["blocks"] as Array).duplicate()
	var smallest := 0
	var smallest_area := INF
	for index in blocks.size():
		var area := absf(Geom2D.signed_area(LotTiler.block_polygon(blocks[index] as Dictionary)))
		if area < smallest_area:
			smallest_area = area
			smallest = index
	blocks.remove_at(smallest)
	result["blocks"] = blocks
	before = _failure_count(test)
	test.call("_check_extraction_conservation", result, "control-dropped")
	print("PROBE dropped block area=%.2f new_failures=%d (expect > 0)" % [
		smallest_area, _failure_count(test) - before,
	])
	for message in (test.get("_failures") as Array).slice(-3):
		print("PROBE failure: %s" % str(message))
	quit(0)


func _failure_count(test: Object) -> int:
	var list: Variant = test.get("_failures")
	return (list as Array).size() if list is Array else -1
