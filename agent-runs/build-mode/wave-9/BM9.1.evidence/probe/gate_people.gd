extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/people.gd"
## BM9.4's people.gd, measuring what is drawn in the city (drawn.gd). The original works the saved
## design out again without its place, so it can't see what the lot line and paths change.

const Drawn := preload("res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/drawn.gd")


func standing(house: BuildingInstance) -> Array:
	return Drawn.standing(lane, house)
