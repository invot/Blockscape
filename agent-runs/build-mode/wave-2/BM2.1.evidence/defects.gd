extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## Gate defects of Wave 2. Every line must say pass. From the repo root:
##   bash agent-runs/build-mode/wave-2/BM2.1.evidence/run.sh <scratch dir> defects
var Session: GDScript
var Plan: GDScript


func run() -> void:
	Session = load("res://systems/building_editor/blocks/BlockSession.gd")
	Plan = load("res://systems/building_editor/blocks/BlockPlan.gd")
	# 1. A building keeps a way in.
	for family: StringName in Session.Styles.ids():
		var s: RefCounted = house(family)
		var bay := front_bay(s)
		s.select_surface(bay, 0)
		s.request_action(&"lock", {"scope": &"surface"})
		say(doors(s) > 0, "1a %s: locking a front window that shows '%s' keeps the door" % [family, s.get_snapshot()["surface"]["detail"]])
	var shop: RefCounted = house(&"commercial")
	shop.select_surface(front_bay(shop), 0)
	shop.request_action(&"choose", {"field": "detail", "value": &"shop", "scope": &"surface"})
	say(doors(shop) > 0, "1b choosing a shop window beside the door keeps the door")
	for less: float in [2.5, 3.0]:
		var porch: RefCounted = creator(&"stock_terrace_porch")
		porch.set_mass(1, {"w": 9.0 - less})
		say(doors(porch) > 0, "1c terrace porch %.1f m narrower keeps a door" % less)
	# 2. An imported opening's size stays with that opening.
	for id: StringName in [&"stock_terrace_porch", &"stock_corner_storefront"]:
		var s: RefCounted = creator(id)
		var box: Rect2 = s.plan.bounds()
		s.add_mass(&"box", Rect2(box.end.x, box.position.y, 4, 5))
		s.request_action(&"restore_automatic", {"scope": &"building"})
		var snap: Dictionary = s.get_snapshot()
		say(snap["can_build"], "2 %s, a wing, Restore automatic: can be built (%s)" % [id, snap["build_reason"]])
	# 3. Hand-set windows of an old design stay put when the rules change.
	for action: Array in [[&"shuffle", {"scope": &"building"}], [&"set_family", {"value": &"civic", "scope": &"part"}]]:
		var old: RefCounted = Plan.new()
		old.massed = true
		for row: Array in [[1, Rect2(0, 0, 8, 6)], [2, Rect2(0.25, 6, 5, 4)]]:
			var mass := BlockMass.make(row[1], 0, 2)
			mass["id"] = row[0]
			old.masses.append(mass)
		old.masses[0]["faces"] = {"0:1:2": "round"}
		old.rebuild_cells()
		var s: RefCounted = Session.new()
		s.load_blueprint(old.compile(&"old"))
		s.select_mass(2)
		var before := round_at(s.plan)
		s.request_action(action[0], action[1])
		say(absf(round_at(s.plan) - before) < 0.7, "3 %s: the round window stays (x %.2f, then %.2f)" % [action[0], before, round_at(s.plan)])
	# 4. A new round tower on a 20-storey building stays within the 20 storeys that a reload keeps.
	var tall: RefCounted = creator(&"stock_highstreet_tower")
	var edge: Rect2 = tall.plan.bounds()
	tall.add_mass(&"tower", Rect2(edge.end.x, edge.position.y, 4, 5))
	say(Plan.from_dict(tall.plan.to_dict()).to_dict() == tall.plan.to_dict(), "4 a tower beside 20 storeys reloads unchanged")


func say(ok: bool, what: String) -> void:
	print("CHECK %s  %s" % ["pass" if ok else "FAIL", what])


func house(family: StringName) -> RefCounted:
	var s: RefCounted = Session.new()
	s.request_action(&"set_family", {"value": family, "scope": &"building"})
	s.set_mass(1, {"w": 8.0, "d": 7.0, "floors": 2})
	return s


func creator(id: StringName) -> RefCounted:
	var s: RefCounted = Session.new()
	s.load_design(id)
	return s


func front_bay(s: RefCounted) -> Vector3i:
	var door: Vector4i = s.plan.auto_door()
	for cell: Vector3i in s.plan.cells:
		if cell.y == 0 and s.plan.shows_wall(cell, 0) and cell.x != door.x:
			return cell
	return Vector3i.ZERO


func doors(s: RefCounted) -> int:
	var count := 0
	for wall: WallSegment in s.plan.compile(&"t").floors[0].walls:
		for opening: Dictionary in wall.openings:
			count += int(opening["kind"] == "door")
	return count


func round_at(plan: RefCounted) -> float:
	for key: Vector4i in plan.faces:
		if plan.faces[key] == &"round":
			return plan.rect_of(key.x, key.z).get_center().x
	return -1.0
