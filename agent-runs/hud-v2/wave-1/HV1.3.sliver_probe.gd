extends SceneTree
## HV1.3 probe: lots left under the sliver floor on the cp53 fixtures.
func _initialize() -> void:
	var T := load("res://tests/test_cp53_perf.gd")
	var t: Object = T.new()
	for name in ["courts", "grid_150"]:
		var snap: Dictionary = t.call("_snapshot", name)
		var result := PlanEvaluator.evaluate(snap)
		var n := 0
		for lot in result.get("lots", []):
			if StringName(str(lot.get("kind", &""))) != &"lot":
				continue
			n += 1
			if float(lot.get("area_m2", 0)) < 200.0:
				print("SMALL %s %s w=%.1f a=%.0f s=%.1f..%.1f pinned=%s" % [name, str(lot["key"]).right(16), float(lot.get("frontage_m",0)), float(lot.get("area_m2",0)), float(lot.get("s0",-1)), float(lot.get("s1",-1)), lot.get("pinned", false)])
		print("LOTS ", name, " ", n)
	quit(0)
