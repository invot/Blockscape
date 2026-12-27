extends "res://tests/TestCase.gd"
## BM11.7: what the bulldozer marks is what it takes, its kinds are one click away, a planned
## community goes only by two clicks, and an access point can be selected and deleted.

const SERVICES: Array[StringName] = [&"parcels", &"buildings", &"communities", &"community_planner", &"fences"]
const SQUARE := [Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)]

var _nodes: Array[Node] = []
var _parcels: ParcelManager
var _network: RoadNetwork
var _registry: BuildingRegistry
var _tool: DemolishTool
var _ghost: GhostPreview
var _book: CommunityRegistry
var _owners: Callable
var _deleted: Array[String] = []
var _keep_house := false
var _before := {} ## services and grid settings that other tests left


class Planner extends RefCounted:
	var plan := {}
	var applied := 0

	func get_plan_snapshot() -> Dictionary:
		return plan

	func apply_edit(record: Dictionary, _label: String) -> bool:
		plan["entries"] = (record["entries"] as Array).duplicate(true)
		applied += 1
		return true

	func preview_edit(_record: Dictionary) -> void:
		pass


# --- the marquee ------------------------------------------------------------

func test_the_marquee_marks_exactly_what_it_takes() -> void:
	_world()
	var street := _road(Vector2(-60, 0), Vector2(60, 0))
	var loose := _lot(&"lot_loose", Rect2(20, 8, 20, 30))
	var planned := _lot(&"lot_planned", Rect2(42, 8, 15, 30))
	planned.lot_key = &"block_1:1"
	var lot := _lot(&"lot_home", Rect2(-20, 8, 30, 30))
	var home := _home(&"bld_home", lot, Vector2(-5, 20))
	check_true(RemovalRules.problem(street).contains("1 building"), "alone the street has to stay")
	var before := _world_ids()
	var marked := _marquee(Rect2(-70, -20, 140, 70))
	check_eq(marked, ["building bld_home", "lot lot_home", "lot lot_loose", "road %s" % street.id],
		"the house goes, so its lot and its street go with it; the planned lot is not marked")
	_tool.demolish_in_polygon(_rect(Rect2(-70, -20, 140, 70)))
	check_eq(_gone(before), marked, "and exactly these are gone")
	check_eq(CommandStack.get_undo_count(), 1, "in one step")
	check_true(CommandStack.undo(), "which undoes")
	check_eq(_world_ids(), before, "to where it was")
	check_true(_registry.has(home.id) and loose != null, "with the house")
	_end()


func test_a_house_that_stays_keeps_its_street() -> void:
	_world()
	var street := _road(Vector2(-60, 0), Vector2(60, 0))
	var other := _road(Vector2(-60, -90), Vector2(60, -90))
	_home(&"bld_stays", _lot(&"lot_home", Rect2(-20, 8, 30, 30)), Vector2(-5, 20))
	_tool.set_option(&"what", "roads")
	var before := _world_ids()
	var area := Rect2(-70, -100, 140, 160)
	var marked := _marquee(area)
	check_eq(marked, ["road %s" % other.id], "the house is not taken, so its street is not marked")
	_tool.demolish_in_polygon(_rect(area))
	check_eq(_gone(before), marked, "and it stands")
	CommandStack.undo()
	# The owner refuses the house itself, which nobody can know before: its street still stays.
	_tool.set_option(&"what", "all")
	_keep_house = true
	_tool.demolish_in_polygon(_rect(area))
	check_true(_registry.has(&"bld_stays"), "the house was refused")
	check_true(_network.get_segment(street.id) != null, "and keeps its street")
	_end()


func test_two_streets_of_one_house() -> void:
	_world()
	_road(Vector2(-60, 0), Vector2(60, 0))
	_road(Vector2(18, -5), Vector2(18, 60))
	_home(&"bld_corner", _lot(&"lot_corner", Rect2(-20, 8, 30, 30)), Vector2(-5, 20))
	_tool.set_option(&"what", "roads")
	var before := _world_ids()
	var marked := _marquee(Rect2(-70, -20, 140, 90))
	check_eq(marked.size(), 1, "either may go, never both")
	_tool.demolish_in_polygon(_rect(Rect2(-70, -20, 140, 90)))
	check_eq(_gone(before), marked, "the marked one goes")
	_end()


func test_the_optional_road_parameter_changes_nothing_by_itself() -> void:
	_world()
	var street := _road(Vector2(-60, 0), Vector2(60, 0))
	_home(&"bld_a", _lot(&"lot_a", Rect2(-20, 8, 30, 30)), Vector2(-5, 20))
	var today := RoadClearance.removal_problem(_network, street)
	check_true(not today.is_empty(), "refused")
	check_eq(RoadClearance.removal_problem(_network, street, PackedVector2Array(), {}), today, "the same words")
	check_eq(RoadClearance.removal_problem(_network, street, PackedVector2Array(), {&"other": true}), today, "for a stranger too")
	check_eq(RoadClearance.removal_problem(_network, street, PackedVector2Array(), {&"bld_a": true}), "", "and free without the house")
	_end()


# --- one thing --------------------------------------------------------------

func test_hover_marks_or_says_why_not() -> void:
	_world()
	var street := _road(Vector2(-60, 0), Vector2(60, 0))
	var lot := _lot(&"lot_home", Rect2(-20, 8, 30, 30))
	var home := _home(&"bld_home", lot, Vector2(-5, 20))
	var loose := _lot(&"lot_loose", Rect2(20, 8, 20, 30))
	_over(Vector2(-5, 20))
	check_eq(_marks(), ["building bld_home"], "the house")
	check_eq(_ghost.get_removal().get_body_count(), 1, "as itself, not only on the ground")
	_over(Vector2(0, 0))
	check_eq(_tool.get_hovered(), street, "the street is under the pointer")
	check_eq(_marks(), [], "but is not marked")
	check_false(_ghost.is_showing(), "nothing is")
	check_true(_tool.get_pointer_note().contains("1 building"), "the reason stands beside the pointer")
	check_false(bool(_tool.get_cost_preview()["valid"]), "and in the bar")
	_over(Vector2(5, 35))
	check_eq(_tool.get_pointer_note(), RemovalRules.OCCUPIED, "an occupied lot says so")
	_over(Vector2(30, 20))
	check_eq(_marks(), ["lot lot_loose"], "a free lot is marked")
	var balance := EconomyManager.get_balance_cents()
	var shown := int(_tool.get_cost_preview()["total_cents"])
	check_true(shown > 0, "with its refund")
	_tool.demolish(loose)
	check_eq(EconomyManager.get_balance_cents() - balance, shown, "which is what is paid")
	_over(Vector2(0, -60))
	check_eq(_marks(), [], "open ground marks nothing")
	check_true(home != null, "")
	_end()


func test_leaving_and_returning_marks_again() -> void:
	_world()
	_home(&"bld_home", _lot(&"lot_home", Rect2(-20, 8, 30, 30)), Vector2(-5, 20))
	_over(Vector2(-5, 20))
	_ghost.clear() # the pointer went over a panel
	check_eq(_marks(), [], "gone over a panel")
	_over(Vector2(-5, 20))
	check_eq(_marks(), ["building bld_home"], "back on the map")
	_ghost.show_rect(Rect2(0, 0, 5, 5))
	check_eq(_marks(), [], "another tool's preview replaces the marks")
	_end()


# --- kinds ------------------------------------------------------------------

func test_the_kinds_are_buttons_from_the_start() -> void:
	_world()
	var bar := (load("res://ui/ToolOptionsBar.tscn") as PackedScene).instantiate() as ToolOptionsBar
	get_tree_root().add_child(bar)
	ToolService.activate_tool(_tool)
	check_true((bar.get_node("Panel") as Control).visible, "open as soon as the bulldozer is chosen")
	var chips := bar.get_option_control(&"what")
	check_eq(chips.get_child_count(), DemolishTool.WHATS.size(), "a button for each kind")
	check_true((chips.get_child(0) as Button).button_pressed, "Everything is marked")
	var roads := chips.get_child(DemolishTool.WHATS.find(&"roads")) as Button
	roads.button_pressed = true
	roads.pressed.emit()
	check_eq(_tool.what, &"roads", "one click chooses")
	check_false((chips.get_child(0) as Button).button_pressed, "and only that one is marked")
	ToolService.deactivate()
	bar.free()
	_end()


# --- communities ------------------------------------------------------------

func test_a_community_goes_by_two_clicks_only() -> void:
	_world()
	_community(&"community_a", "Oak Hills", Rect2(0, 0, 100, 100))
	_community(&"community_b", "Elm Rise", Rect2(-150, 0, 100, 100))
	_over(Vector2(50, 50))
	check_eq(_marks(), [], "Everything never takes a community")
	_marquee(Rect2(-10, -10, 120, 120))
	check_eq(_tool.get_removal_targets().size(), 0, "nor does a marquee")
	_tool.set_marquee_polygon(PackedVector2Array())
	_tool.set_option(&"what", "communities")
	check_eq(_tool.targets_in_polygon(_rect(Rect2(-10, -10, 120, 120))).size(), 0, "not even of this kind")
	_tool.set_option(&"gesture", 1)
	check_false(_tool.wants_marquee_rect(), "which draws no rectangle")
	_over(Vector2(50, 50))
	check_eq(_marks(), ["community community_a"], "marked before any click")
	_press(Vector2(50, 50))
	check_true(_tool.get_pointer_note().begins_with("Click again to remove Oak Hills"), "the first click asks")
	_press(Vector2(50, 50))
	_press(Vector2(50, 50), true)
	check_eq(_deleted, [] as Array[String], "a double click is one click")
	_tool._community_at -= 1000
	_over(Vector2(-100, 50))
	check_true(_tool.get_pointer_note().is_empty(), "another community disarms it")
	_over(Vector2(50, 50))
	_press(Vector2(50, 50))
	_tool.cancel()
	check_false(_tool.is_armed(), "Esc disarms it")
	_over(Vector2(50, 50))
	_press(Vector2(50, 50))
	_tool.set_option(&"what", "all")
	_tool.set_option(&"what", "communities")
	check_false(_tool.is_armed(), "another kind disarms it")
	_over(Vector2(50, 50))
	_press(Vector2(50, 50))
	_tool.deactivate()
	check_false(_tool.is_armed(), "another tool disarms it")
	_tool.set_option(&"what", "communities")
	_over(Vector2(50, 50))
	_press(Vector2(50, 50))
	_tool._community_at -= 1000
	_press(Vector2(50, 50))
	check_eq(_deleted, ["delete_community:community_a"] as Array[String], "the second click asks its owner")
	_end()


func test_a_community_with_houses_stays() -> void:
	_world()
	_community(&"community_a", "Oak Hills", Rect2(0, 0, 100, 100))
	_road(Vector2(5, 12), Vector2(95, 12))
	var lot := _lot(&"lot_home", Rect2(20, 20, 30, 30))
	_home(&"bld_home", lot, Vector2(35, 35))
	lot.community_id = &"community_a"
	_tool.set_option(&"what", "communities")
	_over(Vector2(80, 80))
	check_eq(_marks(), [], "not marked")
	check_eq(_tool.get_pointer_note(), "Oak Hills still has 1 building. Bulldoze it first.", "with the reason")
	_press(Vector2(80, 80))
	_tool._community_at -= 1000
	_press(Vector2(80, 80))
	check_false(_tool.is_armed(), "a click does not arm it")
	check_eq(_deleted, [] as Array[String], "and asks nobody")
	_end()


# --- zone areas (Zone community tool) ---------------------------------------


func _without_everywhere() -> void:
	var everywhere: StringName = _parcels.get_communities()[0]["id"]
	_parcels.remove_community(everywhere)


func test_a_zone_area_goes_under_communities_by_two_clicks() -> void:
	_world()
	_without_everywhere()
	var area_id := _parcels.add_community(_rect(Rect2(10, 10, 40, 40)), "North Field")
	var other_id := _parcels.add_community(_rect(Rect2(-90, -90, 40, 40)), "South Field")
	check_true(area_id != &"" and other_id != &"", "two zone areas")
	var before_row := _parcels.get_community(area_id)
	_over(Vector2(30, 30))
	check_eq(_tool.get_hovered(), null, "Everything never takes a zone area")
	check_eq(_marks(), [], "and marks nothing")
	_marquee(Rect2(0, 0, 60, 60))
	check_eq(_tool.get_removal_targets().size(), 0, "nor does a marquee")
	_tool.set_marquee_polygon(PackedVector2Array())
	_tool.set_option(&"what", "lots")
	_over(Vector2(30, 30))
	check_eq(_tool.get_hovered(), null, "Zoned lots looks at lots only")
	_tool.set_option(&"what", "communities")
	_over(Vector2(30, 30))
	check_eq(_marks(), ["community %s" % area_id], "the zoned area is marked as itself")
	check_true(_tool.get_pointer_note().is_empty(), "nothing refused")
	check_true(str(_tool.get_cost_preview()["items"][0]["label"]).begins_with("Bulldoze North Field"), "named in the bar")
	check_eq(int(_tool.get_cost_preview()["total_cents"]), 0, "free, like the tool")
	_press(Vector2(30, 30))
	check_true(_tool.is_armed(), "the first click asks")
	check_true(_tool.get_pointer_note().begins_with("Click again to remove North Field"), "with the area's name")
	check_eq(CommandStack.get_undo_count(), 0, "and changes nothing")
	_over(Vector2(-70, -70))
	check_eq(_marks(), ["community %s" % other_id], "the area under the pointer is marked")
	check_true(_tool.get_pointer_note().is_empty(), "but not armed")
	_over(Vector2(30, 30))
	_press(Vector2(30, 30))
	check_true(_tool.get_pointer_note().begins_with("Click again to remove North Field"), "back on the first area it asks again")
	_tool._community_at -= 1000
	_press(Vector2(30, 30))
	check_eq(_deleted, ["delete_zone_community:%s" % area_id], "the second click asks its owner")
	check_true(_parcels.get_community(area_id).is_empty(), "the area is gone")
	check_eq(_marks(), [], "and nothing is marked")
	check_eq(CommandStack.get_undo_count(), 1, "one undo entry")
	check_true(CommandStack.undo(), "undo")
	check_eq(_parcels.get_community(area_id), before_row, "the area is back exactly")
	check_eq(_parcels.get_community_index(area_id), 0, "in its place")
	check_true(CommandStack.redo(), "redo")
	check_true(_parcels.get_community(area_id).is_empty(), "takes it away again")
	var saved := _parcels.save_state()
	var names: Array = (saved.get("communities", []) as Array).map(func(row: Dictionary) -> String: return str(row.get("name", "")))
	check_eq(names, ["South Field"], "the save keeps the other area only")
	var fresh := ParcelManager.new()
	fresh.enforce_communities = true
	check_eq(fresh.load_state(saved), OK, "the save loads")
	check_true(fresh.get_community(area_id).is_empty(), "the removed area stays gone")
	check_eq(fresh.get_community(other_id).get("name", ""), "South Field", "and the other area is there")
	fresh.free()
	_end()


func test_a_zone_area_with_lots_stays() -> void:
	_world()
	_without_everywhere()
	var area_id := _parcels.add_community(_rect(Rect2(10, 10, 60, 60)), "Holding")
	var lot := _lot(&"lot_inside", Rect2(20, 20, 20, 20))
	check_eq(lot.community_id, area_id, "the lot belongs to the zone area")
	_tool.set_option(&"what", "communities")
	_over(Vector2(30, 30))
	check_eq(_marks(), [], "a zoned area with lots is not marked")
	check_eq(_tool.get_pointer_note(), "The community Holding still has lots. Remove them first, then try again.", "with the owner's reason")
	check_false(bool(_tool.get_cost_preview().get("valid", true)), "and the bar refuses too")
	_press(Vector2(30, 30))
	_tool._community_at -= 1000
	_press(Vector2(30, 30))
	check_false(_tool.is_armed(), "clicks do not arm it")
	check_eq(_deleted, [] as Array[String], "and ask nobody")
	check_false(_parcels.get_community(area_id).is_empty(), "the area stays")
	_tool.set_option(&"what", "lots")
	var balance := EconomyManager.get_balance_cents()
	check_true(_tool.demolish(lot), "the lot goes first")
	check_true(_parcels.get_parcel(&"lot_inside") == null, "the lot is gone")
	check_true(EconomyManager.get_balance_cents() > balance, "with its refund")
	_tool.set_option(&"what", "communities")
	_over(Vector2(30, 30))
	check_eq(_marks(), ["community %s" % area_id], "without the lot the area is marked")
	_press(Vector2(30, 30))
	_tool._community_at -= 1000
	_press(Vector2(30, 30))
	check_eq(_deleted, ["delete_zone_community:%s" % area_id], "and goes on the second click")
	check_true(_parcels.get_community(area_id).is_empty(), "the area is gone")
	check_true(CommandStack.undo(), "undo the area")
	check_eq(_parcels.get_community(area_id).get("name", ""), "Holding", "the area is back")
	check_true(CommandStack.undo(), "undo the lot")
	check_true(_parcels.get_parcel(&"lot_inside") != null, "and the lot too")
	_end()


func test_a_planned_community_wins_over_its_zone_row() -> void:
	_world()
	_community(&"community_a", "Oak Hills", Rect2(0, 0, 100, 100))
	check_eq(_parcels.add_community(_rect(Rect2(0, 0, 100, 100)), "Oak Hills", &"community_a"), &"community_a",
		"the planner's zoning row carries the plan id")
	var lot := _lot(&"lot_home", Rect2(20, 20, 30, 30))
	_home(&"bld_home", lot, Vector2(35, 35))
	lot.community_id = &"community_a"
	_community(&"community_b", "Elm Rise", Rect2(110, 0, 60, 60))
	_parcels.add_community(_rect(Rect2(110, 0, 60, 60)), "Elm Rise", &"community_b")
	_tool.set_option(&"what", "communities")
	_over(Vector2(80, 80))
	var over_a: Object = _tool.get_hovered()
	check_true(over_a is RemovableCommunity and not (over_a as RemovableCommunity).zoned, "the plan is picked, not its zoning row")
	check_eq(_tool.get_pointer_note(), "Oak Hills still has 1 building. Bulldoze it first.", "its own refusal, as before")
	check_eq(_marks(), [], "nothing marked")
	_over(Vector2(130, 30))
	var over_b: Object = _tool.get_hovered()
	check_true(over_b is RemovableCommunity and not (over_b as RemovableCommunity).zoned, "an empty plan is picked too")
	check_eq(_marks(), ["community community_b"], "and marked")
	_press(Vector2(130, 30))
	_tool._community_at -= 1000
	_press(Vector2(130, 30))
	check_eq(_deleted, ["delete_community:community_b"] as Array[String], "it goes through its own owner")
	check_false(_parcels.get_community(&"community_b").is_empty(), "not through the zoning command")
	_end()


func test_the_zone_tool_draws_a_zone_area_by_mouse() -> void:
	_world()
	_without_everywhere()
	var draw := CommunityTool.new()
	_add(draw)
	draw.manager = _parcels
	draw.handle_pointer(_button(true), _hit(Vector2(-20, -10)))
	draw.handle_pointer(InputEventMouseMotion.new(), _hit(Vector2(20, 30)))
	check_eq(draw.get_preview_polygon().size(), 4, "a drag shows the square before the release")
	draw.handle_pointer(_button(false), _hit(Vector2(20, 30)))
	check_eq(_parcels.get_communities().size(), 1, "the release makes the zone area")
	check_false(_parcels.community_at(Vector2(0, 10)).is_empty(), "over the drawn square")
	check_eq(CommandStack.get_undo_count(), 1, "in one step")
	check_true(CommandStack.undo(), "which undoes")
	check_eq(_parcels.get_communities().size(), 0, "and the area is gone")
	draw.deactivate()
	_end()


# --- access points ----------------------------------------------------------

func test_a_click_selects_and_changes_nothing() -> void:
	var planner := _planner()
	var module := AccessEditModule.new()
	module.activate(planner)
	check_eq(module.get_selection(), {}, "nothing selected")
	_module_button(module, Vector2(30, 0), true)
	_module_button(module, Vector2(30, 0), false)
	var chosen := module.get_selection()
	check_eq(chosen.get("key"), &"entry_1", "the access point under the click")
	check_eq(chosen.get("label"), "Road access point", "has a title for the card")
	check_eq((chosen["actions"] as Array).size(), 1, "and one action")
	check_eq((chosen["actions"] as Array)[0]["id"], &"delete", "Delete")
	check_eq(planner.applied, 0, "a click is no edit")
	var kinds: Array = (module.get_shape_view()["handles"] as Array).map(func(row: Dictionary) -> StringName: return row["kind"])
	check_eq(kinds, [&"move", &"corner"], "the selected one is drawn differently")
	check_false((module.get_hover() as Dictionary).has("pointer"), "a resting pointer asks for no guides")
	_module_button(module, Vector2(50, 50), true)
	check_eq(module.get_selection(), {}, "a click elsewhere lets go")
	module.deactivate()


func test_deleting_access_points() -> void:
	var planner := _planner()
	var module := AccessEditModule.new()
	module.activate(planner)
	check_true(module.handle_context_action(&"delete", &"entry_1"), "the card's Delete")
	check_eq((planner.plan["entries"] as Array).size(), 1, "removes it")
	_module_button(module, Vector2(70, 0), true)
	_module_button(module, Vector2(70, 0), false)
	var rows: Array = module.get_selection()["rows"]
	check_true(rows.any(func(row: Dictionary) -> bool: return row["label"] == "Last one"), "the last one says so")
	var key := InputEventKey.new()
	key.keycode = KEY_DELETE
	key.pressed = true
	check_true(module.handle_key(key), "Del")
	check_eq((planner.plan["entries"] as Array).size(), 0, "removes it")
	check_true(module.get_last_refusal().contains("at least one"), "and says that one is needed")
	module.deactivate()


func test_only_drags_get_guides() -> void:
	var line := PackedVector2Array([Vector2.ZERO, Vector2(5, 0)])
	var hover := {"kind": &"lot_line", "key": &"a", "pointer": Vector2.ONE, "position": Vector2.ONE,
		"guides": [line, {"kind": &"width_label", "text": "12 m", "position": Vector2.ONE}]}
	var rest := CommunityRoot.resting_hover(hover)
	check_false(rest.has("pointer") or rest.has("position"), "no place to align")
	check_eq((rest["guides"] as Array).size(), 1, "the width label stays, the dashed line goes")
	check_true(hover.has("pointer"), "the module's own hover is untouched")
	hover["kind"] = &"brush"
	check_eq(CommunityRoot.resting_hover(hover), hover, "a lot brush shows where the lot will be")
	var session := CommunityPlannerSession.new()
	check_false(session.is_drag_live(), "a session at rest")


# --- props ------------------------------------------------------------------

func test_every_prop_can_be_seen() -> void:
	for entry: Dictionary in PropCatalog.ENTRIES:
		var mesh := PropMeshBuilder.build(entry["id"])
		var points := 0
		for surface in mesh.get_surface_count():
			points += (mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		check_true(points > 0, "%s has a shape" % entry["id"])
		var box := mesh.get_aabb()
		check_true(box.position.y < 0.1 and box.end.y > 0.1, "%s stands on the ground, roots below" % entry["id"])


# --- fixtures ---------------------------------------------------------------

func _planner() -> Planner:
	var out := Planner.new()
	out.plan = {
		"edges": PolygonDrawController.rows(PolygonDrawController.edges_from_points(PackedVector2Array(SQUARE))),
		"entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.3, "mode": 0},
			{"id": "entry_2", "edge_index": 0, "t_along_edge": 0.7, "mode": 0}],
	}
	return out


func _module_button(module: AccessEditModule, at: Vector2, pressed: bool) -> void:
	module.handle_pointer(_button(pressed), _hit(at))


func _world() -> void:
	ToolService.deactivate()
	CommandStack.clear()
	EconomyManager.reset()
	EconomyManager.set_balance_cents(900_000_000)
	_before = {"size": GridManager.district_size, "lot": GridManager.lot_size, "roads": RoadService.get_network()}
	GridManager.district_size = 400
	GridManager.lot_size = Vector2.ZERO
	for key in SERVICES:
		_before[key] = ServiceLocator.get_service(key)
		ServiceLocator.unregister(key)
	_keep_house = false
	_deleted.clear()
	_parcels = ParcelManager.new()
	_add(_parcels)
	ServiceLocator.register(&"parcels", _parcels)
	_parcels.enforce_communities = true
	_parcels.add_community(_rect(Rect2(-190, -190, 380, 380)), "Everywhere")
	_network = RoadNetwork.new()
	_add(_network)
	RoadService.set_network(_network)
	_registry = BuildingRegistry.new()
	_add(_registry)
	_registry.setup(null)
	_book = CommunityRegistry.new()
	ServiceLocator.register(&"communities", _book)
	_ghost = GhostPreview.new()
	_add(_ghost)
	_tool = DemolishTool.new(_ghost)
	_add(_tool)
	_owners = _answer
	EventBus.action_requested.connect(_owners)


## What RoadRoot, BuildingRoot and ParcelRoot do with a removal.
func _answer(action: StringName, target: Object) -> void:
	if String(action).begins_with("delete_community:"):
		_deleted.append(String(action))
	elif String(action).begins_with("delete_zone_community:"):
		var area_id := StringName(String(action).trim_prefix("delete_zone_community:"))
		if _parcels.get_community(area_id).is_empty():
			return
		_deleted.append(String(action))
		CommandStack.commit(CommunityCommand.erase(_parcels, area_id))
	elif action != &"demolish":
		return
	elif target is BuildingInstance and _registry.has((target as BuildingInstance).id) and not _keep_house:
		CommandStack.commit(BuildingProperty.demolish(_registry, target))
	elif target is ZoneParcel:
		CommandStack.commit(ZoneCommand.erase(_parcels, [target] as Array[ZoneParcel]))
	elif target is RoadSegment and RoadClearance.removal_problem(_network, target).is_empty():
		CommandStack.commit(RemoveRoadCommand.new(_network, (target as RoadSegment).id))


func _add(node: Node) -> void:
	get_tree_root().add_child(node)
	_nodes.append(node)


func _end() -> void:
	EventBus.action_requested.disconnect(_owners)
	ToolService.deactivate()
	for node in _nodes:
		node.get_parent().remove_child(node)
		node.free()
	_nodes.clear()
	if is_instance_valid(_book):
		_book.free()
	_book = null
	for key in SERVICES:
		ServiceLocator.unregister(key)
		if is_instance_valid(_before[key]):
			ServiceLocator.register(key, _before[key])
	RoadService.set_network(_before["roads"] if is_instance_valid(_before["roads"]) else null)
	GridManager.district_size = _before["size"]
	GridManager.lot_size = _before["lot"]
	CommandStack.clear()
	EconomyManager.reset()


func _world_ids() -> Array:
	var out: Array = []
	for house in _registry.get_all():
		out.append("building %s" % house.id)
	for lot in _parcels.get_parcels():
		out.append("lot %s" % lot.id)
	for segment in _network.get_segments():
		out.append("road %s" % segment.id)
	out.sort()
	return out


func _gone(before: Array) -> Array:
	var now := _world_ids()
	return before.filter(func(id: String) -> bool: return not now.has(id))


func _marks() -> Array:
	if _ghost.get_removal() == null or not _ghost.is_showing():
		return []
	var out: Array = []
	for key in _ghost.get_removal().get_keys():
		out.append("%s %s" % [key.get_slice(" ", 0), key.get_slice(" ", 1)])
	out.sort()
	return out


func _marquee(area: Rect2) -> Array:
	_tool.set_option(&"gesture", 1)
	_tool.set_marquee_polygon(_rect(area))
	return _marks()


static func _rect(area: Rect2) -> PackedVector2Array:
	return PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])


static func _hit(at: Vector2) -> Dictionary:
	return {"hit": true, "position": Vector3(at.x, 0.0, at.y), "normal": Vector3.UP}


func _button(pressed: bool, double := false) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.double_click = double
	return event


func _over(at: Vector2) -> void:
	_tool.handle_pointer(InputEventMouseMotion.new(), _hit(at))


func _press(at: Vector2, double := false) -> void:
	_tool.handle_pointer(_button(true, double), _hit(at))
	_tool.handle_pointer(_button(false), _hit(at))


func _community(id: StringName, title: String, area: Rect2) -> void:
	var plan := CommunityPlan.new()
	plan.id = id
	plan.name = title
	var points := _rect(area)
	for index in 4:
		var edge := CommunityEdge.new()
		edge.start = points[index]
		edge.end = points[(index + 1) % 4]
		plan.edges.append(edge)
	check_true(_book.add(plan), "the community is there")


func _road(a: Vector2, b: Vector2) -> RoadSegment:
	var start := _network.add_node(Vector3(a.x, 0, a.y))
	var end := _network.add_node(Vector3(b.x, 0, b.y))
	return _network.add_segment(start.id, end.id, RoadProfile.from_dict(ScenarioService.PROFILES[&"street"].duplicate(true)))


func _lot(id: StringName, area: Rect2) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = id
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	parcel.assign_polygon(_rect(area), 0.0)
	check_true(_parcels.add_parcel(parcel), "the lot registers: %s" % id)
	return _parcels.get_parcel(id)


func _why_not(instance: BuildingInstance, lot: ZoneParcel) -> String:
	return " (valid %s, lot in a community %s, community '%s', homes there %s, inside %s, already there %s)" % [
		instance.is_valid(), _parcels.accepts_site(_parcels.get_parcel(lot.id)), lot.community_id, lot.building_ids,
		ParcelManager.contains_outline(lot.get_polygon(), instance.get_footprint_world()), _registry.has(instance.id)]


func _home(id: StringName, lot: ZoneParcel, at: Vector2) -> BuildingInstance:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = StringName("bp_%s" % id)
	blueprint.name = "Test Home"
	blueprint.use_tag = &"residential"
	var storey := FloorData.new()
	storey.rect_walls(Rect2(-5.0, -4.0, 10.0, 8.0), &"brick", 0.2)
	storey.rebuild_slab()
	blueprint.floors.append(storey)
	var instance := BuildingInstance.new()
	instance.id = id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.parcel_id = lot.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, 0.0, at.y))
	var placed := _registry.add(instance)
	check_true(placed, "the home places: %s%s" % [id, "" if placed else _why_not(instance, lot)])
	_parcels.assign_building(lot.id, id, false)
	return instance
