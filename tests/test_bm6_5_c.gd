extends "res://tests/TestCase.gd"
## BM6.5: a path with its doors and gates is one edit. Rows follow their path, a player's
## own choice survives, and a failure at the last gate leaves no trace.

const PATH_CENTS := 40_000
const DOOR_CENTS := 9_000
const GATE_CENTS := 2_500

var _heard: Array[String] = []
var _ids: Dictionary = {}
var _world: World = null
var _house: Links = null
var _fence: Links = null


## The city of these tests: paths by id, and rows per house and fence.
class World extends RefCounted:
	var paths: Dictionary = {}
	var rows: Dictionary = {&"house_1": [], &"fence_1": []}

	func state() -> String:
		return var_to_str([paths, rows])


## Lays or moves one path. Works like RoadCommand: charges by itself unless it is a part.
class PathEdit extends EditorCommand:
	var property_part := false
	var world: World = null
	var id: StringName = &""
	var at := 0.0
	var plan := {}
	var before: Variant = null
	var done := false

	func _init(p_world: World, p_at: float, p_id: StringName = &"") -> void:
		super(&"road_place", -PATH_CENTS)
		world = p_world
		at = p_at
		id = p_id

	func get_link_change() -> Dictionary:
		var name := LinkRules.PENDING if id.is_empty() else LinkRules.source(&"path", id)
		return {"area": Rect2(-50, -50, 100, 100), "pending": not done, "source": name, "at": at}

	func execute() -> bool:
		if id.is_empty():
			id = Ids.next(&"path")
		before = world.paths.get(id)
		world.paths[id] = at
		done = true
		if not property_part:
			EconomyManager.deduct(PATH_CENTS, "path")
			EventBus.road_network_changed.emit()
		return true

	func undo() -> bool:
		if before == null:
			world.paths.erase(id)
		else:
			world.paths[id] = before
		done = false
		if not property_part:
			EconomyManager.credit(PATH_CENTS, "path")
			EventBus.road_network_changed.emit()
		return true

	func publish_applied() -> void:
		EventBus.road_network_changed.emit()

	func publish_reverted() -> void:
		EventBus.road_network_changed.emit()


class RowsEdit extends EditorCommand:
	var property_part := false
	var world: World = null
	var target: StringName = &""
	var before: Array = []
	var after: Array = []
	var fail := false
	var commit_inside := false

	func execute() -> bool:
		if commit_inside:
			CommandStack.commit(RowsEdit.new())
		if fail:
			EventBus.notice_posted.emit({"text": "The gate doesn't fit.", "severity": 1})
			return false
		world.rows[target] = after.duplicate(true)
		return true

	func undo() -> bool:
		world.rows[target] = before.duplicate(true)
		return true

	func publish_applied() -> void:
		EventBus.building_placed.emit(target)

	func publish_reverted() -> void:
		EventBus.building_removed.emit(target)


## A provider in the shape of interface section 4.
class Links extends RefCounted:
	var world: World = null
	var target: StringName = &""
	var cents := 0
	var essential := false
	var fail := false
	var commit_inside := false
	var drift_cents := 0
	var blocking := false
	var stages := 0

	func _wanted(change: Dictionary) -> Array:
		var out: Array = []
		var spots := {}
		for id: StringName in world.paths:
			spots[LinkRules.source(&"path", id)] = world.paths[id]
		if bool(change.get("pending", false)):
			spots[change["source"]] = change["at"]
		for name: String in spots:
			out.append({"kind": "gate" if essential else "door", "sources": [name], "track": "front",
				"at_m": spots[name], "width_m": 1.6, "value": {"variant": &"plain"}, "essential": essential})
		return out

	func preview_links(change: Dictionary) -> Dictionary:
		var found := LinkRules.resolve(world.rows[target], _wanted(change))
		var rows: Array = []
		for item: Dictionary in found["changes"]:
			var row: Dictionary = (item["row"] if not item["row"].is_empty() else item["was"]).duplicate(true)
			row["change"] = item["change"]
			row["target"] = target
			rows.append(row)
		var issues: Array = []
		if blocking:
			issues.append({"severity": LinkRules.BLOCKING, "text": "The path ends inside the house.",
				"remedy": "End it at a wall.", "focus": Vector3(1, 0, 2)})
		return {"rows": rows, "charge_cents": cents if found["changed"] else 0, "issues": issues}

	func stage_links(change: Dictionary) -> Array[EditorCommand]:
		stages += 1
		var found := LinkRules.resolve(world.rows[target], _wanted(change))
		if not found["changed"]:
			return []
		var part := RowsEdit.new(&"links_%s" % target, -(cents + drift_cents))
		part.world = world
		part.target = target
		part.before = world.rows[target]
		part.after = found["rows"]
		part.fail = fail
		part.commit_inside = commit_inside
		return [part]


# --- harness --------------------------------------------------------------------


func _begin() -> void:
	_ids = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	_world = World.new()
	_house = _links(&"house_1", DOOR_CENTS, false)
	_fence = _links(&"fence_1", GATE_CENTS, true)
	ServiceLocator.register(&"building_links", _house)
	ServiceLocator.register(&"fence_links", _fence)
	_heard.clear()
	EventBus.road_network_changed.connect(_on_roads)
	EventBus.building_placed.connect(_on_placed)
	EventBus.building_removed.connect(_on_removed)
	EventBus.transaction_posted.connect(_on_money)
	EventBus.command_committed.connect(_on_committed)
	EventBus.notice_posted.connect(_on_notice)


func _end() -> void:
	EventBus.road_network_changed.disconnect(_on_roads)
	EventBus.building_placed.disconnect(_on_placed)
	EventBus.building_removed.disconnect(_on_removed)
	EventBus.transaction_posted.disconnect(_on_money)
	EventBus.command_committed.disconnect(_on_committed)
	EventBus.notice_posted.disconnect(_on_notice)
	ServiceLocator.unregister(&"building_links")
	ServiceLocator.unregister(&"fence_links")
	CommandStack.clear()
	EconomyManager.reset()
	Ids.restore(_ids)
	_house = null
	_fence = null
	_world = null


func _links(target: StringName, cents: int, essential: bool) -> Links:
	var out := Links.new()
	out.world = _world
	out.target = target
	out.cents = cents
	out.essential = essential
	return out


func _on_roads() -> void:
	_heard.append("roads")


func _on_placed(id: StringName) -> void:
	_heard.append("placed " + id)


func _on_removed(id: StringName) -> void:
	_heard.append("removed " + id)


func _on_money(cents: int, _reason: String) -> void:
	_heard.append("money %d" % cents)


func _on_committed(_cmd: EditorCommand) -> void:
	_heard.append("committed")


func _on_notice(notice: Dictionary) -> void:
	_heard.append("notice " + str(notice["text"]))


func _want(at: float, sources: Array = ["path:a"], essential := false, width := 1.6, track := "front") -> Dictionary:
	return {"kind": "gate" if essential else "door", "sources": sources, "track": track, "at_m": at,
		"width_m": width, "value": {"variant": "plain"}, "essential": essential}


# --- one edit -------------------------------------------------------------------


func test_path_door_and_gate_are_one_step_and_one_charge() -> void:
	_begin()
	var start := _world.state()
	var money := EconomyManager.get_balance_cents()
	var command := LinkedEdit.wrap(PathEdit.new(_world, 3.0))
	check_true(command is LinkedEdit, "command is LinkedEdit")
	check_true(CommandStack.commit(command), "CommandStack.commit(command)")
	var total := PATH_CENTS + DOOR_CENTS + GATE_CENTS
	check_eq(EconomyManager.get_balance_cents(), money - total, "EconomyManager.get_balance_cents()")
	check_eq(CommandStack.get_undo_count(), 1, "CommandStack.get_undo_count()")
	check_eq(_heard, ["money %d" % -total, "roads", "placed house_1", "placed fence_1", "committed"], "_heard")
	check_eq(_world.rows[&"house_1"][0]["sources"], ["path:" + String(_world.paths.keys()[0])], "_world.rows[&house_1][0][sources]")
	var after := _world.state()

	_heard.clear()
	check_true(CommandStack.undo(), "CommandStack.undo()")
	check_eq(_world.state(), start, "_world.state()")
	check_eq(EconomyManager.get_balance_cents(), money, "EconomyManager.get_balance_cents()")
	check_eq(_heard, ["money %d" % total, "removed fence_1", "removed house_1", "roads"], "_heard")
	_heard.clear()
	check_true(CommandStack.redo(), "CommandStack.redo()")
	check_eq(_world.state(), after, "redo gives the same ids and rows")
	check_eq(_heard, ["money %d" % -total, "roads", "placed house_1", "placed fence_1"], "_heard")
	_end()


func test_late_gate_failure_leaves_no_trace() -> void:
	_begin()
	CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0)))
	var start := _world.state()
	var money := EconomyManager.get_balance_cents()
	var ids := Ids.snapshot()
	_heard.clear()
	_fence.fail = true
	var command := LinkedEdit.wrap(PathEdit.new(_world, 9.0))
	check_false(CommandStack.commit(command), "CommandStack.commit(command)")
	check_eq(_house.stages, 2, "the door had been staged before the gate failed")
	check_eq(_world.state(), start, "_world.state()")
	check_eq(EconomyManager.get_balance_cents(), money, "EconomyManager.get_balance_cents()")
	check_eq(Ids.snapshot(), ids, "Ids.snapshot()")
	check_eq(CommandStack.get_undo_count(), 1, "CommandStack.get_undo_count()")
	check_false(CommandStack.can_redo(), "CommandStack.can_redo()")
	check_false(CommandStack.is_group_open(), "CommandStack.is_group_open()")
	check_false(CommandStack.is_executing, "CommandStack.is_executing")
	check_eq(_heard, ["notice The gate doesn't fit."], "_heard")
	check_false(command.execute(), "its ids are free again, so it can't run a second time")
	# The next stroke works as if nothing had happened.
	_fence.fail = false
	check_true(CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 9.0))), "CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 9.0)))")
	check_eq(CommandStack.get_undo_count(), 2, "CommandStack.get_undo_count()")
	_end()


func test_failure_inside_an_open_group_closes_empty() -> void:
	_begin()
	var start := _world.state()
	var money := EconomyManager.get_balance_cents()
	CommandStack.begin_group(&"bulldoze")
	check_true(CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0))), "CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0)))")
	_fence.fail = true
	check_false(CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 9.0))), "CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 9.0)))")
	CommandStack.end_group()
	check_false(CommandStack.is_group_open(), "CommandStack.is_group_open()")
	check_eq(CommandStack.get_undo_count(), 0, "CommandStack.get_undo_count()")
	check_eq(_world.state(), start, "_world.state()")
	check_eq(EconomyManager.get_balance_cents(), money, "EconomyManager.get_balance_cents()")
	_end()


func test_a_plain_path_stays_a_plain_command() -> void:
	_begin()
	ServiceLocator.unregister(&"building_links")
	ServiceLocator.unregister(&"fence_links")
	var path := PathEdit.new(_world, 3.0)
	check_true(LinkedEdit.wrap(path) == path, "LinkedEdit.wrap(path) == path")
	check_true(LinkedEdit.wrap(null) == null, "LinkedEdit.wrap(null) == null")
	check_true(CommandStack.commit(path), "CommandStack.commit(path)")
	check_eq(_heard, ["money %d" % -PATH_CENTS, "roads", "committed"], "_heard")
	_end()


func test_blocking_issue_money_and_price_refuse_before_or_without_a_trace() -> void:
	_begin()
	var start := _world.state()
	_house.blocking = true
	check_false(CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0))), "CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0)))")
	check_eq(_heard, ["notice The path ends inside the house. End it at a wall."], "_heard")
	_house.blocking = false
	_heard.clear()
	_house.drift_cents = 1
	check_false(CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0))), "CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0)))")
	check_eq(_heard, ["notice " + LinkedEdit.TEXT_CHANGED], "a price nobody saw is never charged")
	_house.drift_cents = 0
	# Enough for the path, not for the path with its door and gate.
	EconomyManager.deduct(EconomyManager.get_balance_cents() - PATH_CENTS - DOOR_CENTS, "test")
	_heard.clear()
	check_false(CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0))), "CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0)))")
	check_eq(_heard.size(), 1, "_heard.size()")
	check_true(_heard[0].begins_with("notice Not enough money"), "_heard[0].begins_with(notice Not enough money)")
	check_eq(_world.state(), start, "_world.state()")
	check_eq(CommandStack.get_undo_count(), 0, "CommandStack.get_undo_count()")
	_end()


# --- no commit from inside ------------------------------------------------------


func test_commits_from_a_part_or_a_listener_are_refused() -> void:
	_begin()
	_house.commit_inside = true
	check_true(CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0))), "CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 3.0)))")
	check_eq(CommandStack.get_undo_count(), 1, "the nested commit was refused")
	var tries: Array[bool] = []
	var nested := func(_cmd: EditorCommand) -> void:
		tries.append(CommandStack.commit(PathEdit.new(_world, 20.0)))
		tries.append(CommandStack.undo())
		tries.append(CommandStack.redo())
	_house.commit_inside = false
	EventBus.command_committed.connect(nested)
	check_true(CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 9.0))), "CommandStack.commit(LinkedEdit.wrap(PathEdit.new(_world, 9.0)))")
	EventBus.command_committed.disconnect(nested)
	check_eq(tries, [false, false, false] as Array[bool], "tries")
	check_eq(CommandStack.get_undo_count(), 2, "CommandStack.get_undo_count()")
	check_true(CommandStack.undo(), "the stack works again afterwards")
	_end()


# --- rows -----------------------------------------------------------------------


func test_resolving_twice_changes_nothing() -> void:
	var wanted := [_want(3.0), _want(8.0, ["path:b"])]
	var first := LinkRules.resolve([], wanted)
	check_eq(first["rows"].size(), 2, "first[rows].size()")
	wanted.reverse()
	var second := LinkRules.resolve(first["rows"], wanted)
	check_false(second["changed"], "second[changed]")
	check_eq(second["rows"], first["rows"], "second[rows]")


func test_auto_link_follows_and_goes_with_its_path() -> void:
	var rows: Array = LinkRules.resolve([], [_want(3.0)])["rows"]
	var moved := LinkRules.resolve(rows, [_want(6.0, ["path:a"], false, 2.4)])
	check_eq(moved["rows"].size(), 1, "moved[rows].size()")
	check_eq(moved["rows"][0]["id"], rows[0]["id"], "moved[rows][0][id]")
	check_eq(moved["rows"][0]["at_m"], 6.0, "moved[rows][0][at_m]")
	check_eq(moved["rows"][0]["width_m"], 2.4, "moved[rows][0][width_m]")
	check_eq(moved["changes"][0]["change"], LinkRules.MOVED, "moved[changes][0][change]")
	var other_wall := LinkRules.resolve(moved["rows"], [_want(1.0, ["path:a"], false, 1.6, "back")])
	check_eq(other_wall["rows"][0]["id"], rows[0]["id"], "the same link on another wall")
	check_true((LinkRules.resolve(rows, [])["rows"] as Array).is_empty(), "(LinkRules.resolve(rows, [])[rows] as Array).is_empty()")
	check_eq(rows[0]["at_m"], 3.0, "the input is never modified")


func test_two_crossings_of_one_path_keep_their_rows() -> void:
	var rows: Array = LinkRules.resolve([], [_want(2.0, ["path:a"], true), _want(10.0, ["path:a"], true)])["rows"]
	var second := int(rows[1]["id"])
	var out := LinkRules.resolve(rows, [_want(9.0, ["path:a"], true)])
	check_eq(out["rows"].size(), 1, "out[rows].size()")
	check_eq(int(out["rows"][0]["id"]), second, "the nearest one stays, not the first one")


func test_custom_and_locked_links_stay_put() -> void:
	for verb: StringName in [LinkRules.CUSTOMIZE, LinkRules.LOCK]:
		var rows: Array = LinkRules.resolve([], [_want(3.0)])["rows"]
		var acted := LinkRules.act(rows, 1, verb, {"color": 4})
		check_true(acted["ok"], "acted[ok]")
		var mine: Dictionary = acted["rows"][0]
		# Wider path: the link stays as it is and says so.
		var wide := LinkRules.resolve(acted["rows"], [_want(3.2, ["path:a"], false, 3.0)])
		check_false(wide["changed"], "wide[changed]")
		check_eq(wide["issues"].size(), 1, "wide[issues].size()")
		check_eq(wide["issues"][0]["severity"], LinkRules.ADVISORY, "wide[issues][0][severity]")
		# The path leaves: no second door unasked, and the same answer every time.
		var left := LinkRules.resolve(acted["rows"], [_want(9.0)])
		check_eq(left["rows"], [mine], "left[rows]")
		check_eq(left["offers"].size(), 1, "left[offers].size()")
		check_eq(LinkRules.resolve(left["rows"], [_want(9.0)])["offers"].size(), 1, "LinkRules.resolve(left[rows], [_want(9.0)])[offers].size()")
		var accepted := LinkRules.act(left["rows"], -1, LinkRules.ACCEPT, left["offers"][0])
		check_eq(accepted["rows"].size(), 2, "accepted[rows].size()")
		var again := LinkRules.resolve(accepted["rows"], [_want(9.0)])
		check_false(again["changed"], "again[changed]")
		check_true(again["offers"].is_empty(), "again[offers].is_empty()")
		# The path is erased: the link stays without a source.
		var gone := LinkRules.resolve(acted["rows"], [])
		check_eq(gone["rows"][0]["sources"], [], "gone[rows][0][sources]")
		check_eq(gone["rows"][0]["value"], mine["value"], "gone[rows][0][value]")
		check_eq(gone["changes"][0]["change"], LinkRules.RELEASED, "gone[changes][0][change]")


func test_a_path_never_runs_into_a_closed_fence() -> void:
	var rows: Array = LinkRules.resolve([], [_want(3.0, ["path:a"], true)])["rows"]
	rows = LinkRules.act(rows, 1, LinkRules.LOCK)["rows"]
	var moved := LinkRules.resolve(rows, [_want(9.0, ["path:a"], true)])
	check_eq(moved["rows"].size(), 2, "the locked gate stays and the path gets a new one")
	check_true(moved["offers"].is_empty(), "moved[offers].is_empty()")
	check_false(LinkRules.resolve(moved["rows"], [_want(9.0, ["path:a"], true)])["changed"], "LinkRules.resolve(moved[rows], [_want(9.0, [path:a], true)])[changed]")


func test_locked_refuses_every_change_until_unlocked() -> void:
	var rows: Array = LinkRules.resolve([], [_want(3.0)])["rows"]
	var locked: Array = LinkRules.act(rows, 1, LinkRules.LOCK)["rows"]
	for verb: StringName in [LinkRules.CUSTOMIZE, LinkRules.VARIANT, LinkRules.DISABLE, LinkRules.RESTORE]:
		var out := LinkRules.act(locked, 1, verb, {})
		check_false(out["ok"], "out[ok]")
		check_eq(out["reason"], "This entrance is locked. Unlock it to change it.", "out[reason]")
		check_eq(out["rows"], locked, "out[rows]")
	check_eq(LinkRules.act(locked, 1, LinkRules.UNLOCK)["rows"], rows, "LinkRules.act(locked, 1, LinkRules.UNLOCK)[rows]")
	check_eq(LinkRules.verbs_for(locked[0]), [LinkRules.UNLOCK] as Array[StringName], "LinkRules.verbs_for(locked[0])")


func test_off_silences_its_own_path_only() -> void:
	var rows: Array = LinkRules.resolve([], [_want(2.0, ["path:a"], true), _want(10.0, ["path:a"], true)])["rows"]
	rows = LinkRules.act(rows, 1, LinkRules.DISABLE)["rows"]
	var both := [_want(2.5, ["path:a"], true), _want(10.0, ["path:a"], true)]
	var out := LinkRules.resolve(rows, both)
	check_eq(out["rows"].size(), 2, "out[rows].size()")
	check_eq(out["rows"][0]["state"], LinkRules.OFF, "out[rows][0][state]")
	check_eq(out["rows"][0]["at_m"], 2.5, "out[rows][0][at_m]")
	# Only the second crossing is left: it keeps its gate, and the row that is off goes.
	var one := LinkRules.resolve(out["rows"], [both[1]])
	check_eq(one["rows"].size(), 1, "one[rows].size()")
	check_eq(one["rows"][0]["state"], LinkRules.AUTO, "one[rows][0][state]")
	# A second path beside the silenced one gets its gate.
	var shared := LinkRules.resolve(out["rows"], [_want(2.5, ["path:a", "path:b"], true), both[1]])
	check_eq(shared["rows"].size(), 3, "shared[rows].size()")
	check_eq(shared["rows"][2]["sources"], ["path:b"], "shared[rows][2][sources]")
	check_false(LinkRules.resolve(shared["rows"], [_want(2.5, ["path:a", "path:b"], true), both[1]])["changed"], "LinkRules.resolve(shared[rows], [_want(2.5, [path:a, path:b], true), both[1]])[changed]")
	var back := LinkRules.resolve(LinkRules.act(out["rows"], 1, LinkRules.RESTORE)["rows"], both)
	check_eq(back["rows"][0]["state"], LinkRules.AUTO, "back[rows][0][state]")


func test_two_paths_share_one_gate() -> void:
	var merged := LinkRules.merge_wanted([_want(4.0, ["path:b"], true), _want(3.0, ["path:a"], true)], 0.3)
	check_eq(merged.size(), 1, "merged.size()")
	check_eq(merged[0]["sources"], ["path:a", "path:b"], "merged[0][sources]")
	check_eq(merged[0]["at_m"], 3.5, "merged[0][at_m]")
	check_eq(merged[0]["width_m"], 2.6, "merged[0][width_m]")
	var rows: Array = LinkRules.resolve([], merged)["rows"]
	var one := LinkRules.resolve(rows, [_want(4.0, ["path:b"], true)])
	check_eq(one["rows"].size(), 1, "one[rows].size()")
	check_eq(one["rows"][0]["sources"], ["path:b"], "one[rows][0][sources]")
	check_eq(LinkRules.merge_wanted([_want(4.0), _want(8.0, ["path:b"])], 0.3).size(), 2, "LinkRules.merge_wanted([_want(4.0), _want(8.0, [path:b])], 0.3).size()")


func test_the_players_own_part_is_only_offered_something() -> void:
	var want := _want(3.0)
	want["blocked"] = true
	var out := LinkRules.resolve([], [want])
	check_true(out["rows"].is_empty(), "out[rows].is_empty()")
	check_false(out["changed"], "out[changed]")
	check_eq(out["offers"].size(), 1, "out[offers].size()")
	var rows: Array = LinkRules.act([], -1, LinkRules.ACCEPT, out["offers"][0])["rows"]
	check_eq(rows[0]["state"], LinkRules.CUSTOM, "rows[0][state]")
	check_false(LinkRules.resolve(rows, [want])["changed"], "the accepted one stays")


func test_rows_survive_a_save_and_a_design_forgets_its_paths() -> void:
	var rows: Array = LinkRules.resolve([], [_want(3.0), _want(8.0, ["path:b"])])["rows"]
	rows = LinkRules.act(rows, 2, LinkRules.CUSTOMIZE, {"color": 4, "width_m": 2.0})["rows"]
	rows.append({"kind": "from a newer game"})
	var house := BuildingBlueprint.new()
	house.id = &"bm65"
	house.name = "House"
	house.blocks = {"version": 1, "links": rows}
	var loaded: Array = house.duplicate(true).blocks["links"]
	check_eq(loaded, rows, "loaded")
	var parsed: Array = str_to_var(var_to_str(rows))
	var again := LinkRules.resolve(parsed, [_want(3.0), _want(8.0, ["path:b"])])
	check_false(again["changed"], "again[changed]")
	check_eq(again["rows"][1]["value"]["color"], 4, "again[rows][1][value][color]")
	check_eq(again["rows"][-1], {"kind": "from a newer game"}, "kept as it is")
	var design := LinkRules.strip(rows)
	check_eq(design.size(), 2, "design.size()")
	check_eq(design[0]["state"], LinkRules.CUSTOM, "design[0][state]")
	check_eq(design[0]["sources"], [], "design[0][sources]")


func test_damaged_rows_are_left_alone() -> void:
	var good := {"id": 1, "kind": "door", "state": LinkRules.AUTO, "sources": ["path:a"], "track": "front", "at_m": 3.0, "width_m": 1.6, "value": {"off_m": 1.0}}
	check_true(LinkRules.is_usable(good), "a sound row")
	for change: Dictionary in [{"id": 0}, {"id": "1"}, {"at_m": null}, {"at_m": NAN}, {"width_m": INF}, {"sources": 4}, {"sources": ["path:a", 7]},
			{"state": "gone"}, {"value": []}, {"value": {"off_m": "x"}}, {"value": {"rise_m": {}}}]:
		var bad := good.duplicate(true)
		bad.merge(change, true)
		check_false(LinkRules.is_usable(bad), "damaged: %s" % change)
	var rows: Array = [null, 7, "x", [], {"id": "1"}, good]
	var result := LinkRules.resolve(rows, [_want(3.0)])
	check_true((result["rows"] as Array).all(func(row: Variant) -> bool: return row is Dictionary), "only rows come back")
	check_eq((result["rows"] as Array).size(), 2, "the sound one and the unknown one")


# --- the real services ------------------------------------------------------------


## The fences' own service with one more part that fails, after everything else stands.
class LateFailure extends RefCounted:
	var real: FenceField = null
	var reached := [false]

	func preview_links(change: Dictionary) -> Dictionary:
		return real.preview_links(change)

	func stage_links(change: Dictionary) -> Array[EditorCommand]:
		var out := real.stage_links(change)
		var last := Fails.new()
		last.reached = reached
		out.append(last)
		return out


class Fails extends EditorCommand:
	var property_part := false
	var reached: Array = []

	func execute() -> bool:
		reached[0] = true
		return false


func test_real_path_house_and_fence_through_a_whole_life() -> void:
	var old := {"network": RoadService.get_network(), "canvas": TerrainService.get_canvas(), "district": GridManager.district_settings(), "services": {}}
	var ids := Ids.snapshot()
	for key: StringName in [&"path_surfaces", &"buildings", &"parcels", &"communities", &"building_links", &"fence_links", &"fences"]:
		old["services"][key] = ServiceLocator.get_service(key)
		if old["services"][key] != null:
			ServiceLocator.unregister(key, old["services"][key])
	GridManager.configure_district({})
	CommandStack.clear()
	EconomyManager.reset()
	var canvas := TerrainCanvas.new()
	canvas.auto_flush = false
	canvas.configure(null, false)
	TerrainService.register_canvas(canvas)
	var network := RoadNetwork.new()
	RoadService.set_network(network)
	var ribbons := PathRibbons.new()
	ribbons.setup(network)
	ServiceLocator.register(&"path_surfaces", ribbons)
	EventBus.road_network_changed.connect(ribbons.refresh)
	var registry := BuildingRegistry.new()
	registry.setup(null)
	ServiceLocator.register(&"buildings", registry)
	var homes: RefCounted = load("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinkService.gd").new(registry)
	ServiceLocator.register(&"building_links", homes)
	var fences := FenceField.new()
	get_tree_root().add_child(fences)
	fences.setup()

	var plan := BlockPlan.new()
	var mass := BlockMass.make(Rect2(0, 0, 9.6, 7.2), 0, 2)
	mass["id"] = 1
	plan.masses.append(mass)
	plan.massed = true
	plan.rebuild_cells()
	var home := BuildingInstance.new()
	home.id = &"bld_bm65"
	home.blueprint = plan.compile(&"bp_bm65")
	home.blueprint_id = home.blueprint.id
	home.transform = Transform3D.IDENTITY
	check_true(registry.add(home), "a house stands")
	var front := -INF
	for point in home.get_footprint_world():
		front = maxf(front, point.y)
	var state := func() -> String:
		return var_to_str([network.capture_state(), registry.get_instance(home.id).blueprint.blocks, fences.save_state(), EconomyManager.get_balance_cents(), Ids.snapshot()])
	var lay := func(width: float) -> EditorCommand:
		var drawn := PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(1.0, front + 6.0), Vector2(1.0, front + 0.05)]),
			"surface": PathSurfaces.BRICK, "width": width, "curved": false})
		return LinkedEdit.wrap(RoadCommand.new(network, drawn))

	check_true(CommandStack.commit(fences.build_fence(&"picket", 1.0, PackedVector2Array([Vector2(-5, front + 3), Vector2(6, front + 3)]))), "a fence")
	var fence: StringName = fences.get_fences()[0]["id"]
	var bare: String = state.call()

	# The last part fails when path, door and gate already stand.
	var late := LateFailure.new()
	late.real = fences
	ServiceLocator.unregister(&"fence_links", fences)
	ServiceLocator.register(&"fence_links", late)
	check_false(CommandStack.commit(lay.call(1.4)), "refused at the very end")
	check_true(late.reached[0], "the last part was reached")
	check_eq(state.call(), bare, "nothing is left, money and ids included")
	ServiceLocator.unregister(&"fence_links", late)
	ServiceLocator.register(&"fence_links", fences)

	var command: EditorCommand = lay.call(1.4)
	check_true(command is LinkedEdit, "the path has links")
	var cents := EconomyManager.get_balance_cents()
	check_true(CommandStack.commit(command), "path, door and gate")
	check_eq(EconomyManager.get_balance_cents(), cents + command.cost_cents, "one charge")
	check_eq(homes.get_links(home.id).size(), 1, "one door")
	check_eq(fences.get_links(fence).size(), 1, "one gate")
	check_eq(CommandStack.get_undo_count(), 2, "one step")
	var linked: String = state.call()
	CommandStack.undo()
	check_eq(homes.get_links(home.id).size() + fences.get_links(fence).size(), 0, "both went with the path")
	CommandStack.redo()
	check_eq(state.call(), linked, "redo is exact")

	# A locked door and an arch the player chose come through a save and outlive the path.
	check_true(homes.link_action(home.id, 1, LinkRules.LOCK), "lock the door")
	check_true(fences.link_action(fence, 1, LinkRules.VARIANT, "arch"), "an arch in the fence")
	var kept := var_to_str(fences.save_state())
	check_eq(fences.load_state(bytes_to_var(var_to_bytes(fences.save_state()))), OK, "fences load")
	check_eq(var_to_str(fences.save_state()), kept, "with the arch")
	var again := BlockPlan.from_dict(bytes_to_var(var_to_bytes(registry.get_instance(home.id).blueprint.blocks)))
	check_eq(again.compile(&"bp_bm65").blocks, registry.get_instance(home.id).blueprint.blocks, "the house keeps its locked door")
	var before: String = state.call()
	check_true(CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(network, network.get_segments()[0].id))), "erase the path")
	check_eq(str(homes.get_links(home.id)[0]["state"]), "locked", "the locked door stays")
	check_eq(homes.get_links(home.id)[0]["sources"], [], "without a path")
	check_eq(str(fences.get_links(fence)[0]["state"]), "custom", "and the arch")
	CommandStack.undo()
	check_eq(state.call(), before, "back exactly")

	CommandStack.clear()
	fences.free()
	ServiceLocator.unregister(&"building_links", homes)
	ServiceLocator.unregister(&"buildings", registry)
	registry.shutdown()
	registry.free()
	EventBus.road_network_changed.disconnect(ribbons.refresh)
	ServiceLocator.unregister(&"path_surfaces", ribbons)
	ribbons.close()
	TerrainService.unregister_canvas(canvas)
	canvas.free()
	if is_instance_valid(old["canvas"]):
		TerrainService.register_canvas(old["canvas"])
	RoadService.set_network(old["network"] if is_instance_valid(old["network"]) else null)
	network.free()
	for key: StringName in old["services"]:
		if is_instance_valid(old["services"][key]):
			ServiceLocator.register(key, old["services"][key])
	GridManager.configure_district(old["district"])
	EconomyManager.reset()
	Ids.restore(ids)
