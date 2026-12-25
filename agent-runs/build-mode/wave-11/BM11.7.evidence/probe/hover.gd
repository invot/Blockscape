extends "ui.gd"
## What appears under a resting pointer, in every mode.

func run() -> void:
	await begin()
	await town()
	var house := houses[0]
	var home := Vector2(house.transform.origin.x, house.transform.origin.z)
	print("INFO house at ", home)
	for row: Array in [["terrain", GameState.Mode.LANDSCAPE], ["build", GameState.Mode.BUILD], ["community", GameState.Mode.COMMUNITY]]:
		await mode(row[1])
		await aim(home, 25.0, 45.0, 45.0)
		await go(home)
		await picture("h_%s_house" % row[0])
		var free := lots()[0].get_centroid()
		await go(free)
		await frames(20)
		await picture("h_%s_lot" % row[0])
		var street: RoadSegment = RoadService.nearest_segment(home, 60.0)["segment_id"] as StringName if false else RoadService.get_segment(RoadService.nearest_segment(home, 60.0)["segment_id"])
		var mid := street.sample_point(street.get_length() * 0.4)
		await go(Vector2(mid.x, mid.z))
		await frames(20)
		await picture("h_%s_road" % row[0])
		await aim(Vector2(-5, 15), 25.0, 45.0, 30.0)
		await go(Vector2(-14, 20))
		await picture("h_%s_prop" % row[0])
	await aim(Vector2(0, 100), 20.0, 55.0, 220.0)
	await go(Vector2(0, 100))
	await picture("h_community_far")
