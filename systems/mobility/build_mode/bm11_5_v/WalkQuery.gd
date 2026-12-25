class_name WalkQuery
extends RefCounted
## Answers MobilityService.get_walk_route() with the network people are drawn on (BM11.5), so
## that what a question says and what the player sees are the same. Its own copy: the crowd's is
## busy on a worker thread, and exists only while people are drawn.

const REASONS: Dictionary = {WalkNet.OPEN: &"", WalkNet.SHUT_IN: &"start", WalkNet.SHUT_OUT: &"destination", WalkNet.NO_WAY: &"no_way"}

var _routes := WalkRoutes.new()


## Main thread. Waits for the answer.
func ask(from: Vector2, to: Vector2) -> Dictionary:
	var state := WalkNet.NO_WAY
	var walk := PackedVector2Array()
	_routes.tick()
	if _routes.is_open():
		_routes.ask(0, 0, from, to, 0.0, true)
		_routes.finish()
		for answer: Array in _routes.take(1):
			walk = answer[2]
			state = answer[3]
	_routes.forget()
	var points := PackedVector3Array()
	if walk.size() > 1:
		for spot in walk:
			var floor_y := _routes.floor_at(spot)
			points.append(Vector3(spot.x, TerrainService.get_surface_height_at(spot.x, spot.y) if is_nan(floor_y) else floor_y, spot.y))
	return {"reachable": state == WalkNet.OPEN, "blocked": REASONS[state], "points": points,
		"metres": SidewalkGraph.polyline_length(points)}
