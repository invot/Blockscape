extends "res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/speed300.gd"
## BM9.1's measurement again; "both" as second argument: with an ivy on the front and a side too.


func house(i: int) -> BlockPlan:
	var plan := super(i)
	if arg(2) == "both":
		var one: Dictionary = plan.masses[0]
		for n in 2:
			plan.climbers.append(ClimberRules.make(900 + n, "ivy", ClimberRules.wall_host(int(one["id"]), n, float(one["w"] if n == 0 else one["d"]), 0.75), i))
		plan.rebuild_cells()
	return plan
