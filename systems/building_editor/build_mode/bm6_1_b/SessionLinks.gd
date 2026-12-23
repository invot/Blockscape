extends RefCounted
## Build mode BM6.1: the links of the building open in the Block Builder. After a step of
## the player it brings the plan's rows in line with the paths, neighbours and paving round
## its site. Opening, undo and redo only look.

const Links := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinks.gd")
const World := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")

## What BuildingLinks.resolve() said last: rows, offers, issues.
var last: Dictionary = {}
## A standing building opens as it is: what would be new at that moment stays a
## suggestion (paths) or is left alone (windows, decor).
var _leave: Array = []
var _held_closed: Array = []
var _held_decor: Array = []


func forget() -> void:
	last = {}
	_leave = []
	_held_closed = []
	_held_decor = []


## Remember what stands: call when a building of the city opens.
func open(plan: BlockPlan, at: Transform3D, skip: Array) -> void:
	forget()
	var ends := World.ends_near(World.area_of(plan, at))
	var known: Array = []
	for row: Variant in plan.links:
		if LinkRules.is_usable(row):
			known.append_array(row["sources"])
	for end: Dictionary in ends:
		if not str(end["source"]) in known:
			_leave.append(str(end["source"]))
	var stored := plan.links.filter(func(row: Variant) -> bool: return LinkRules.is_usable(row) and str(row.get("kind", "")) == Links.CLOSED).map(Links.print_of)
	for want in _closed(plan, at, skip):
		if not Links.print_of(want) in stored:
			_held_closed.append(Links.print_of(want))
	for item: Array in World.paved_decor(plan, at):
		if not plan.is_decor_hidden({"id": item[0], "x": item[1], "z": item[2]}):
			_held_decor.append(item)
	look(plan, at)


static func _closed(plan: BlockPlan, at: Transform3D, skip: Array) -> Array[Dictionary]:
	return Links.wanted_closed(plan, at, World.beside(World.area_of(plan, at), at.origin.y, skip))


## Work out offers and issues without changing the plan.
func look(plan: BlockPlan, at: Transform3D) -> void:
	var found := Links.resolve(plan, at, World.ends_near(World.area_of(plan, at)), _leave)
	last = {"rows": plan.links, "offers": found["offers"], "issues": found["issues"], "changes": []}


## Bring the rows in line. Changes `plan` in place.
func relink(plan: BlockPlan, at: Transform3D, skip: Array) -> void:
	var found := Links.resolve(plan, at, World.ends_near(World.area_of(plan, at)), _leave)
	if found["rows"] != plan.links:
		plan.set_links(found["rows"])
	var rows := plan.links.filter(func(row: Variant) -> bool:
		return not (LinkRules.is_usable(row) and str(row.get("kind", "")) in [Links.CLOSED, Links.CLEAR]))
	var fresh := LinkRules.next_id(plan.links)
	var closed: Array = plan.links.filter(func(row: Variant) -> bool: return LinkRules.is_usable(row) and str(row.get("kind", "")) == Links.CLOSED)
	var bare := plan
	if not closed.is_empty():
		bare = plan.duplicate_plan()
		bare.set_links(rows)
	for want in _closed(bare, at, skip):
		if Links.print_of(want) in _held_closed:
			continue
		var same := closed.filter(func(row: Dictionary) -> bool: return Links.print_of(row) == Links.print_of(want))
		if not same.is_empty():
			rows.append(same[0])
			continue
		var row := want.duplicate(true)
		row["id"] = fresh
		row["state"] = LinkRules.AUTO
		fresh += 1
		rows.append(row)
	var paved := World.paved_decor(plan, at).filter(func(item: Array) -> bool: return not item in _held_decor)
	if not paved.is_empty():
		var clear: Array = plan.links.filter(func(row: Variant) -> bool: return LinkRules.is_usable(row) and str(row.get("kind", "")) == Links.CLEAR)
		rows.append({"id": int(clear[0]["id"]) if not clear.is_empty() else fresh, "kind": Links.CLEAR, "sources": [Links.PAVING],
			"track": Links.YARD, "at_m": 0.0, "width_m": 0.0, "value": {"hide": paved}, "state": LinkRules.AUTO})
	rows.sort_custom(func(a: Variant, b: Variant) -> bool: return Links.number(a) < Links.number(b))
	if rows != plan.links:
		plan.set_links(rows)
	last = {"rows": plan.links, "offers": found["offers"], "issues": found["issues"], "changes": []}


func offer(id: int) -> Dictionary:
	for row: Dictionary in last.get("offers", []):
		if int(row["id"]) == id:
			return row
	return {}


func rows(plan: BlockPlan, at: Transform3D, target: StringName) -> Array[Dictionary]:
	return World.view_rows(plan, at, last, target) if not last.is_empty() else [] as Array[Dictionary]
