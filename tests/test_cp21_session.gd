extends "res://tests/TestCase.gd"
## CP2.1: the planner's runtime spine — root registration, session intents, history,
## registry and the P dispatch gate. Contract: skills/01 §9-§10, §14; skills/12;
## DESIGN.md §3, §7, §11, §12.

const SCENE_PATH := "res://scenes/Main.tscn"
const COMMUNITY_ROOT := "res://systems/community/CommunityRoot.tscn"


## A step module fake: activation and pointer counts prove the session routes only
## to the module registered for the current step.
class FakeModule extends PlanEditModule:
	var step_id: StringName = &"area"
	var activations := 0
	var deactivations := 0
	var pointers := 0

	func get_module_id() -> StringName:
		return &"fake"

	func get_step() -> StringName:
		return step_id

	func activate(context: Object) -> void:
		super.activate(context)
		activations += 1

	func deactivate() -> void:
		super.deactivate()
		deactivations += 1

	func handle_pointer(_event: InputEvent, _hit: Dictionary) -> bool:
		pointers += 1
		return true


## The injected preview pipeline. `submit` is async in CP2.2; this fake records the
## snapshots so the test can prove the three context keys ride along.
class FakePipeline extends RefCounted:
	signal result_ready(revision: int, result: Dictionary)

	var submits: Array[Dictionary] = []
	var evaluations := 0
	var latest: Dictionary = {}

	func submit(snapshot: Dictionary) -> int:
		submits.append(snapshot.duplicate(true))
		return int(snapshot.get("revision", 0))

	func evaluate_now(snapshot: Dictionary) -> Dictionary:
		evaluations += 1
		var revision := int(snapshot.get("revision", 0))
		latest = {
			"revision": revision,
			"counts": {"lots": 3, "homes": 3},
			"quote": {"items": [], "total_cents": 1234, "revision": revision},
			"issues": [],
		}
		return latest

	func get_latest() -> Dictionary:
		return latest


## A duck-typed stand-in for lane H's host (systems files may not import ui/).
class FakeHudHost extends RefCounted:
	var bound: Object = null
	var unbound := 0
	var inset := -1.0

	func bind_session(session: Object) -> bool:
		bound = session
		return true

	func unbind_session() -> void:
		unbound += 1
		bound = null

	func get_session() -> Object:
		return bound

	func get_hud() -> Object:
		return self

	func set_bottom_inset(px: float) -> void:
		inset = px


# --- live root --------------------------------------------------------------

func test_live_root_registers_its_services_and_saves() -> void:
	var main := _spawn_main()
	if main == null:
		return
	check_true(ServiceLocator.has_service(&"communities"), "&\"communities\" resolves after boot")
	check_true(ServiceLocator.has_service(&"community_planner"), "&\"community_planner\" resolves after boot")
	check_true(ServiceLocator.get_service(&"communities") is CommunityRegistry, "the service is the registry")
	check_true(SaveService.has_provider(&"communities"), "SaveService has the &\"communities\" provider")
	check_true(
		Main.LANE_ROOTS[Main.LANE_ROOTS.size() - 1] == COMMUNITY_ROOT,
		"CommunityRoot.tscn is the last reserved lane root"
	)
	var world: Node = main.get_node("%World")
	var last: Node = world.get_child(world.get_child_count() - 1)
	check_true(last is CommunityRoot, "the reserved scene lands as the last lane root")
	check_eq(str(last.name), "CommunityRoot", "the mounted node keeps its scene name")
	main.free()
	check_false(ServiceLocator.has_service(&"communities"), "freeing the root unregisters &\"communities\"")
	check_false(ServiceLocator.has_service(&"community_planner"), "freeing the root unregisters &\"community_planner\"")
	check_false(SaveService.has_provider(&"communities"), "freeing the root unregisters the save provider")


func test_outline_waits_for_explicit_layout_and_grid_is_undoable() -> void:
	var session := _make_session(_square_plan())
	var pipeline := session.get_pipeline() as FakePipeline
	var outline := PlanEvaluator.evaluate(pipeline.submits.back())
	check_true(outline.get("outline_only", false), "closing a boundary does not plan it")
	check_eq(outline["lots"], [], "no premature lots")
	check_eq(outline["street_graph"], {}, "no premature roads")
	check_true(session.apply_edit({"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]}, "Entry"), "add entry")
	check_true(session.request_planner_action(&"select_step", {"step": &"streets"}), "open street options")
	check_true(pipeline.submits.back().get("outline_only", false), "opening the menu is not a choice")
	check_true(session.request_planner_action(&"select_pattern", {"pattern": &"grid"}), "select default")
	check_false(pipeline.submits.back().get("outline_only", false), "explicit grid starts the layout")
	check_true(session.undo(), "undo choice")
	check_true(pipeline.submits.back().get("outline_only", false), "undo restores the boundary")
	check_true(session.redo(), "redo choice")
	check_false(pipeline.submits.back().get("outline_only", false), "redo restores the layout")
	session.teardown()


# --- steps ------------------------------------------------------------------

## HUD v2 (PROPOSAL.md §8.1): Area always; Access once the boundary is closed; every
## later step and Review once it is closed and at least one entry is accepted.
func test_steps_are_gated_until_the_boundary_closes_and_an_entry_is_accepted() -> void:
	var session := _make_session(_open_plan())
	var steps: Array = session.get_planner_snapshot()["steps"]
	for entry in steps:
		var id := StringName(str((entry as Dictionary)["id"]))
		check_eq(
			bool((entry as Dictionary)["enabled"]),
			id == &"area",
			"only Area is enabled before the boundary closes (%s)" % id
		)
	check_false(session.request_planner_action(&"select_step", {"step": &"streets"}), "a gated step refuses")
	check_eq(session.get_last_refusal(), "Close the area first.", "the open-boundary refusal")
	check_eq(session.get_step(), &"area", "the step did not move")

	session.load_plan(_square_plan().to_snapshot())
	steps = session.get_planner_snapshot()["steps"]
	var enabled := 0
	for entry in steps:
		var id := StringName(str((entry as Dictionary)["id"]))
		var wanted := id == &"area" or id == &"access"
		check_eq(
			bool((entry as Dictionary)["enabled"]),
			wanted,
			"a closed boundary enables Area and Access only (%s)" % id
		)
		if wanted:
			enabled += 1
	check_eq(enabled, 2, "two steps are enabled on a closed boundary")

	check_false(session.request_planner_action(&"select_step", {"step": &"streets"}), "Streets waits for an entry")
	check_eq(
		session.get_last_refusal(),
		"Pick at least one entry point first.",
		"the entry refusal text is exact"
	)
	check_false(session.request_planner_action(&"select_step", {"step": &"review"}), "Review waits too")
	check_true(session.request_planner_action(&"select_step", {"step": &"access"}), "Access opens")
	check_true(
		session.apply_edit(
			{"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]},
			"Entry"
		),
		"one entry is accepted"
	)
	var opened := 0
	for entry in session.get_planner_snapshot()["steps"]:
		if bool((entry as Dictionary)["enabled"]):
			opened += 1
	check_eq(opened, 6, "every step is enabled after one entry")

	session.clear_modules()
	var streets := FakeModule.new()
	streets.step_id = &"streets"
	session.register_module(streets)
	check_true(session.request_planner_action(&"select_step", {"step": &"streets"}), "a closed boundary with an entry opens Streets")
	check_eq(session.get_step(), &"streets", "the session moved to Streets")
	check_eq(streets.activations, 1, "the module registered for Streets was activated")
	check_true(session.request_planner_action(&"select_step", {"step": &"lots"}), "Lots is reachable")
	check_eq(streets.deactivations, 1, "leaving Streets deactivates its module")


# --- history ----------------------------------------------------------------

func test_apply_edit_records_one_entry_and_undo_redo_are_exact() -> void:
	var session := _make_session(_square_plan())
	var before := session.get_plan_snapshot()
	var record := {"kind": &"set_lot_garage", "lot_key": &"block_1/lot_2", "garage": &"rear_alley"}
	check_true(session.apply_edit(record, "Garage"), "a valid record applies")
	check_eq(session.get_plan().overrides.size(), 1, "one override was recorded")
	check_true(session.can_undo(), "the edit is undoable")
	check_eq(session.undo_depth(), 1, "apply_edit made exactly one history entry")

	var after := session.get_plan_snapshot()
	check_ne(after, before, "the applied edit changed the plan")
	check_true(session.undo(), "undo succeeds")
	check_eq(session.get_plan_snapshot(), before, "undo restores the exact snapshot")
	check_true(session.can_redo(), "the undo is redoable")
	check_true(session.redo(), "redo succeeds")
	check_eq(session.get_plan_snapshot(), after, "redo restores the exact post-edit snapshot")


func test_preview_edit_makes_no_history_and_blocks_undo() -> void:
	var session := _make_session(_square_plan())
	var pipeline := FakePipeline.new()
	session.set_pipeline(pipeline)
	var before := session.get_plan_snapshot()
	var submits := pipeline.submits.size()
	var record := {"kind": &"set_lot_garage", "lot_key": &"block_1/lot_2", "garage": &"front"}
	session.preview_edit(record)
	check_eq(session.get_plan_snapshot(), before, "preview_edit does not mutate the plan")
	check_false(session.can_undo(), "preview_edit records no history")
	check_true(session.is_gesture_open(), "the gesture is open")
	check_eq(pipeline.submits.size(), submits + 1, "preview_edit submits one snapshot")
	var submitted: Dictionary = pipeline.submits[pipeline.submits.size() - 1]
	check_true(submitted.has("profile_table"), "the submitted snapshot carries profile_table")
	check_true(submitted.has("terrain_grid"), "the submitted snapshot carries terrain_grid")
	check_true(submitted.has("world"), "the submitted snapshot carries world")
	check_true(submitted.has("preview_edit"), "the pending record rides with the snapshot")
	check_false(session.undo(), "Ctrl+Z is ignored during a live gesture")
	check_eq(session.cancel(), &"gesture", "Esc cancels the gesture first")
	check_false(session.is_gesture_open(), "the gesture is closed")

	check_true(session.apply_edit(record, "Garage"), "the completed gesture applies")
	check_eq(session.undo_depth(), 1, "one completed gesture is one history entry")


func test_unknown_or_malformed_intents_return_false() -> void:
	var session := _make_session(_square_plan())
	check_false(session.request_planner_action(&"no_such_action", {}), "an unknown action refuses")
	check_false(session.request_planner_action(&"select_step", {}), "select_step without a step refuses")
	check_false(session.request_planner_action(&"set_param", {"key": &"lot_width_m"}), "set_param without a value refuses")
	check_false(session.request_planner_action(&"set_param", {"key": &"nope", "value": 1.0}), "an unknown param refuses")
	check_false(session.request_planner_action(&"context_action", {"action": &"merge"}), "context_action without a key refuses")
	check_false(session.request_planner_action(&"set_name", {"name": 4}), "set_name with a non-string refuses")
	# CP4.1 landed: the fake pipeline returns no boundary, so the topology gate refuses
	# the commit and no confirmation is opened.
	check_false(session.request_planner_action(&"commit", {}), "a plan without a preview boundary refuses commit")
	check_true(
		not session.get_last_refusal().is_empty(),
		"the commit refusal explains the blocking gate"
	)
	check_eq(session.get_commit_confirm().size(), 0, "a refused commit opens no confirmation")


func test_escape_cascade_is_gesture_then_step_then_discard() -> void:
	var session := _make_session(_square_plan())
	# HUD v2 step gate: Streets needs one accepted entry.
	check_true(session.apply_edit({"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]}, "Entry"), "an entry is accepted")
	session.request_planner_action(&"set_param", {"key": &"curviness", "value": 0.5})
	check_true(session.request_planner_action(&"select_step", {"step": &"streets"}), "Streets opens")
	session.preview_edit({"kind": &"set_lot_garage", "lot_key": &"b/l", "garage": &"front"})
	check_eq(session.cancel(), &"gesture", "first Esc cancels the gesture")
	check_eq(session.get_step(), &"streets", "the step did not move on the first Esc")
	check_eq(session.cancel(), &"step", "second Esc leaves the step")
	check_eq(session.get_step(), &"access", "the session stepped back toward Area")
	check_eq(session.cancel(), &"step", "third Esc leaves Access")
	check_eq(session.get_step(), &"area", "the session is back on Area")
	check_eq(session.cancel(), &"discard_offered", "Esc on a dirty Area offers to discard")
	check_true(session.is_active(), "the offer does not close the planner")
	check_eq(session.cancel(), &"close", "the next Esc closes the planner")


# --- registry and drafts ----------------------------------------------------

func test_draft_id_is_allocated_once_and_survives_reload_and_reopen() -> void:
	var ids_before := Ids.snapshot()
	var root := _spawn_root()
	if root == null:
		Ids.restore(ids_before)
		return
	GameState.set_mode(GameState.Mode.COMMUNITY)
	root.arm()
	check_true(
		root.session.apply_edit({"kind": &"set_lot_garage", "lot_key": &"b/l", "garage": &"front"}, "Garage"),
		"an edit lands on the draft plan"
	)
	GameState.set_mode(GameState.Mode.BUILD)
	var drafts := root.registry.get_drafts()
	check_eq(drafts.size(), 1, "leaving Community mode keeps the draft")
	if drafts.size() != 1:
		root.free()
		Ids.restore(ids_before)
		return
	var draft_id: StringName = drafts[0].id
	check_true(String(draft_id).begins_with("draft_"), "the draft got an Ids id")
	check_eq(root.session.get_plan().id, draft_id, "the live plan carries the same id")

	var restored := CommunityRegistry.new()
	check_eq(int(restored.load_state(root.registry.save_state())), OK, "the draft reloads")
	check_eq(restored.get_drafts().size(), 1, "the reloaded draft is unique")
	check_eq(restored.get_drafts()[0].id, draft_id, "the draft id survives the reload")

	GameState.set_mode(GameState.Mode.COMMUNITY)
	root.arm()
	check_true(root.session.load_plan(restored.get_drafts()[0].to_save_dict()), "the kept draft reopens")
	check_eq(root.session.get_plan().id, draft_id, "reopen keeps the draft id")
	check_true(
		root.session.apply_edit({"kind": &"set_lot_garage", "lot_key": &"b/l", "garage": &"rear_alley"}, "Garage"),
		"the reopened draft can be edited"
	)
	check_true(root.session.keep_draft(), "the reopened draft keeps again")
	check_eq(root.registry.get_drafts().size(), 1, "a re-keep replaces, it does not duplicate")
	check_eq(root.registry.get_drafts()[0].id, draft_id, "no new id was allocated")
	check_false(root.registry.add_draft(CommunityPlan.new()), "an empty draft id is refused")
	check_ne(Ids.next(&"draft"), draft_id, "the next allocation cannot collide with the loaded draft")

	restored.free()
	root.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)
	Ids.restore(ids_before)


func test_registry_dedupes_draft_rows_on_load() -> void:
	var registry := CommunityRegistry.new()
	var first := _square_plan()
	first.id = &"draft_dup"
	first.name = "First"
	var second := _square_plan()
	second.id = &"draft_dup"
	second.name = "Second"
	var nameless := CommunityPlan.new()
	check_eq(
		int(registry.load_state({
			"version": 1,
			"plans": [],
			"drafts": [first.to_save_dict(), nameless.to_save_dict(), second.to_save_dict()],
		})),
		OK,
		"a section with duplicate and malformed rows loads"
	)
	check_eq(registry.get_drafts().size(), 1, "duplicate draft rows collapse")
	check_eq(registry.get_drafts()[0].name, "Second", "the later row wins, like a live re-keep")
	registry.free()


func test_registry_and_draft_round_trip_through_save_state() -> void:
	var registry := CommunityRegistry.new()
	var plan := _square_plan()
	plan.id = &"community_1"
	plan.name = "North"
	check_true(registry.add(plan), "a committed plan is added")
	var draft := _square_plan()
	draft.id = &"draft_1"
	check_true(registry.add_draft(draft), "a draft is kept")
	check_true(registry.get_draft(&"draft_1").is_draft, "the draft is flagged as a draft")
	check_eq(registry.community_at(Vector2(20, 20)).id, &"community_1", "community_at finds the plan")
	check_eq(registry.community_at(Vector2(200, 200)), null, "community_at misses outside the boundary")

	var state := registry.save_state()
	check_eq(int(state.get("version", 0)), 1, "the save section is version 1")
	var restored := CommunityRegistry.new()
	check_eq(int(restored.load_state(state)), OK, "the section loads")
	check_eq(restored.get_communities().size(), 1, "the committed plan survives")
	check_eq(restored.get_community(&"community_1").name, "North", "the name survives")
	check_eq(restored.get_drafts().size(), 1, "the draft survives")
	check_eq(restored.get_drafts()[0].id, &"draft_1", "the draft keeps its id")

	var loose := CommunityRegistry.new()
	check_eq(int(loose.load_state({"plans": [{}], "drafts": "not-an-array"})), OK, "a malformed section is tolerated")
	check_eq(loose.get_communities().size(), 0, "a nameless plan row is dropped")
	registry.free()
	restored.free()
	loose.free()


func test_modified_plan_is_kept_as_a_draft_when_leaving_community_mode() -> void:
	var root := _spawn_root()
	if root == null:
		return
	GameState.set_mode(GameState.Mode.COMMUNITY)
	EventBus.action_requested.emit(&"tool:community_planner", null)
	check_true(root.session.is_active(), "the planner is open")
	check_true(
		root.session.apply_edit({"kind": &"set_lot_garage", "lot_key": &"b/l", "garage": &"rear_alley"}, "Garage"),
		"an edit lands on the draft plan"
	)
	GameState.set_mode(GameState.Mode.BUILD)
	check_false(root.session.is_active(), "leaving Community mode closes the session")
	var drafts := root.registry.get_drafts()
	check_eq(drafts.size(), 1, "the modified plan is kept as a draft")
	if drafts.size() == 1:
		check_eq(drafts[0].overrides.size(), 1, "the draft keeps the edit")
		check_true(String(drafts[0].id).begins_with("draft_"), "the draft got a stable id")
	GameState.set_mode(GameState.Mode.COMMUNITY)
	root.free()


# --- tool arming and HUD ----------------------------------------------------

func test_tool_arms_by_action_and_by_p_only_in_community_mode() -> void:
	var root := _spawn_root()
	if root == null:
		return
	GameState.set_mode(GameState.Mode.COMMUNITY)
	EventBus.action_requested.emit(&"tool:community_planner", null)
	check_eq(ToolService.get_active_tool(), root.tool, "the action arms the planner tool")
	check_true(root.session.is_active(), "the action opened the session")
	ToolService.deactivate()

	GameState.set_mode(GameState.Mode.BUILD)
	EventBus.action_requested.emit(&"tool:community_planner", null)
	check_ne(ToolService.get_active_tool(), root.tool, "the action refuses outside Community mode")
	check_false(root.handle_input(_key_p()), "P in Build mode is not consumed by the planner")
	check_ne(ToolService.get_active_tool(), root.tool, "P in Build mode does not arm the planner")

	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_true(root.handle_input(_key_p()), "P in Community mode is consumed")
	check_eq(ToolService.get_active_tool(), root.tool, "P in Community mode arms the planner")
	ToolService.deactivate()
	root.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_hud_bind_tolerates_a_missing_host_and_uses_the_service_when_present() -> void:
	var root := _spawn_root()
	if root == null:
		return
	GameState.set_mode(GameState.Mode.COMMUNITY)
	root.arm()
	check_true(root.session.is_active(), "arming works with no HUD host")

	var host := FakeHudHost.new()
	ServiceLocator.register(&"community_planner_hud", host)
	root.arm()
	check_eq(host.bound, root.session, "the registered host is bound to the session")
	check_almost(host.inset, CommunityRoot.BOTTOM_BAR_INSET_PX, 0.001, "the host is docked above the district bar")
	root.session.request_close()
	check_eq(host.unbound, 1, "closing the session unbinds the HUD")
	ServiceLocator.unregister(&"community_planner_hud", host)
	ToolService.deactivate()
	root.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_root_escape_reaches_the_session_cascade() -> void:
	var root := _spawn_root()
	if root == null:
		return
	GameState.set_mode(GameState.Mode.COMMUNITY)
	root.arm()
	root.session.preview_edit({"kind": &"set_lot_garage", "lot_key": &"b/l", "garage": &"front"})
	check_true(root.session.is_gesture_open(), "the gesture is live before Esc")
	check_true(root.handle_input(_escape()), "Esc is consumed by the planner")
	check_false(root.session.is_gesture_open(), "Esc ran the session cascade")
	check_eq(ToolService.get_active_tool(), root.tool, "Esc keeps the planner tool armed")
	ToolService.deactivate()
	root.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_param_specs_have_values_the_hud_can_render() -> void:
	var session := _make_session(_square_plan())
	var snapshot := session.get_planner_snapshot()
	var params: Dictionary = snapshot["params"]
	for raw in snapshot["param_specs"] as Array:
		var spec: Dictionary = raw
		var id := StringName(str(spec.get("id", "")))
		var kind := str(spec.get("kind", ""))
		check_true(params.has(id), "params carries %s by StringName" % id)
		if kind == "slider" or kind == "stepper":
			check_true(
				spec.get("value") is float or spec.get("value") is int,
				"%s is a numeric %s (got %s)" % [id, kind, spec.get("value")]
			)
		elif kind == "toggle":
			check_true(spec.get("value") is bool, "%s is a toggle" % id)


func test_world_snapshot_publishes_every_plain_key() -> void:
	var snapshot := WorldSnapshot.build(Rect2(-10, -10, 60, 60))
	for key in [
		"bounds", "communities", "community_polygons", "community_vertices",
		"community_edges", "parcel_polygons", "parcel_ids", "road_edges",
	]:
		check_true(snapshot.has(key), "WorldSnapshot publishes %s" % key)
	check_true(snapshot["bounds"] is Rect2, "bounds is a Rect2")
	check_true(snapshot["community_vertices"] is PackedVector2Array, "vertices are plain packed data")
	var polygon := WorldSnapshot.plan_polygon(_square_plan())
	check_true(polygon.size() >= 4, "plan_polygon samples the boundary")
	check_true(Geom2D.signed_area(polygon) > 0.0, "plan_polygon is CCW in (x, z)")


func test_preview_pipeline_path_is_usable_when_cp22_lands() -> void:
	# CP2.2 runs in parallel: the session loads this path lazily on open and falls
	# back to no pipeline (an inert preview) when the file is absent. Instantiating
	# it here would start its `process_frame` driver, so this only proves the seam.
	if not ResourceLoader.exists(CommunityPlannerSession.PIPELINE_PATH):
		return
	var script := load(CommunityPlannerSession.PIPELINE_PATH) as GDScript
	check_true(script != null, "PreviewPipeline.gd loads")
	check_true(script != null and script.can_instantiate(), "PreviewPipeline.gd instantiates")
	if script == null:
		return
	var exposed: Array[String] = []
	for entry in script.get_script_method_list():
		exposed.append(str((entry as Dictionary).get("name", "")))
	for method in ["submit", "evaluate_now", "get_latest"]:
		check_true(exposed.has(method), "PreviewPipeline exposes %s" % method)


# --- pointer ----------------------------------------------------------------

func test_hud_root_mounts_and_docks_the_real_planner() -> void:
	var main := _spawn_main()
	if main == null:
		return
	var host := ServiceLocator.get_service(CommunityPlannerHudHost.SERVICE_KEY) as CommunityPlannerHudHost
	check_true(host != null, "HUDRoot mounted the planner host at boot")
	var hud_root := main.get_node("%HUD").get_node_or_null("HUDRoot") as HUDRoot
	check_true(hud_root != null, "the district HUD root is mounted")
	var community_root := _community_root_of(main)
	check_true(community_root != null, "the planner root is mounted")
	if host == null or hud_root == null or community_root == null:
		main.free()
		return
	check_false(host.is_bound(), "the host starts unbound")
	check_false(host.visible, "the host starts hidden")
	check_eq(host.layer, CommunityPlannerHudHost.HUD_LAYER, "the host stays in the district HUD band")
	community_root.session.set_pipeline(FakePipeline.new())
	GameState.set_mode(GameState.Mode.COMMUNITY)
	var drawer := hud_root.get_flyout()
	drawer.open_with(GameState.get_mode_name())
	check_true(drawer.is_open(), "the district drawer starts open")

	check_true(community_root.handle_input(_key_p()), "P opens the planner on the normal Main")
	var begin := main.find_child("DrawBoundary", true, false) as Button
	check_true(begin != null, "P requests the new community settings first")
	if begin != null:
		begin.pressed.emit()
	check_true(host.is_bound(), "HUDRoot's host feeds the real session")
	check_true(host.visible, "the planner HUD is visible")
	# HUD v2 HV3.1: the planner lives in the catalog, so the drawer stays open and shows
	# only the planner's columns (its override) instead of hiding.
	check_true(drawer.is_open() and drawer.has_override(), "the catalog shows the planner while it is open")
	check_true(hud_root.owns_history_shortcuts(), "the planner owns the history shortcuts")
	check_almost(
		host.get_hud().get_bottom_inset(), HUDRoot.BAR_HEIGHT, 0.001,
		"the planner is docked above the district bar"
	)

	community_root.session.preview_edit({"kind": &"set_lot_garage", "lot_key": &"b/l", "garage": &"front"})
	check_true(community_root.session.is_gesture_open(), "a gesture is live on the normal Main")
	# In the real shell lane I's InteractionController owns Esc; its fallback stands
	# down, so drive the path the player actually uses.
	var interaction: Object = ServiceLocator.get_service(&"interaction")
	check_true(interaction != null, "the interaction controller owns input in the real shell")
	if interaction != null:
		interaction.call("_unhandled_input", _escape_key())
	check_false(community_root.session.is_gesture_open(), "Esc through the interaction controller cancelled the gesture")

	check_true(
		community_root.session.apply_edit(
			{"kind": &"set_lot_garage", "lot_key": &"b/l", "garage": &"front"}, "Garage"
		),
		"an edit lands while the HUD is bound"
	)
	check_true(community_root.session.can_undo(), "the edit is undoable")
	hud_root._unhandled_input(_action_event(&"undo"))
	check_false(community_root.session.can_undo(), "Ctrl+Z reaches the planner history")
	check_true(community_root.session.can_redo(), "the planner redo is available")

	community_root.session.request_close()
	check_false(host.is_bound(), "closing unbinds the host")
	check_false(host.visible, "the planner HUD hides")
	check_true(drawer.is_open(), "the district drawer is restored")
	check_false(hud_root.owns_history_shortcuts(), "the district owns history again")
	main.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_escape_runs_the_cascade_through_real_scene_tree_events() -> void:
	var main := _spawn_main()
	if main == null:
		return
	var root := _community_root_of(main)
	if root == null:
		check_true(false, "the planner root is mounted")
		main.free()
		return
	root.session.set_pipeline(FakePipeline.new())
	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_true(root.handle_input(_key_p()), "P opens the planner")
	var begin := main.find_child("DrawBoundary", true, false) as Button
	check_true(begin != null, "P requests the new community settings first")
	if begin != null:
		begin.pressed.emit()
	check_true(root.session.load_plan(_square_plan().to_snapshot()), "a closed fixture plan loads")
	# HUD v2 step gate: Streets needs one accepted entry.
	check_true(
		root.session.apply_edit(
			{"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]},
			"Entry"
		),
		"an entry is accepted"
	)
	check_true(root.session.request_planner_action(&"select_step", {"step": &"streets"}), "Streets opens")

	_push_escape(main)
	check_eq(root.session.get_step(), &"access", "the real event stepped back once")
	check_true(root.session.is_active(), "the planner is still open after the step rung")
	_push_escape(main)
	check_eq(root.session.get_step(), &"area", "the real event stepped back to Area")

	check_true(
		root.session.apply_edit({"kind": &"set_name", "name": "Riverside"}, "Rename"),
		"an edit lands on Area"
	)
	_push_escape(main)
	check_true(root.session.is_active(), "the discard offer does not close the planner")
	_push_escape(main)
	check_false(root.session.is_active(), "the next real Esc closes the planner")
	check_eq(ToolService.get_active_tool(), null, "the planner tool stands down on close")
	check_eq(root.registry.get_drafts().size(), 1, "the modified plan is kept as a draft")

	main.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_hud_root_leaves_ordinary_modes_unchanged() -> void:
	var main := _spawn_main()
	if main == null:
		return
	var hud_root := main.get_node("%HUD").get_node_or_null("HUDRoot") as HUDRoot
	var host := ServiceLocator.get_service(CommunityPlannerHudHost.SERVICE_KEY) as CommunityPlannerHudHost
	if hud_root == null or host == null:
		check_true(false, "the HUD root and planner host are mounted")
		main.free()
		return
	GameState.set_mode(GameState.Mode.BUILD)
	check_false(hud_root.owns_history_shortcuts(), "no planner owns history in Build mode")
	hud_root.get_flyout().open_with(GameState.get_mode_name())
	check_true(hud_root.get_flyout().is_open(), "the Build drawer opens normally")
	check_false(host.visible, "the planner host stays hidden in Build mode")
	EventBus.action_requested.emit(&"tool:community_planner", null)
	check_false(host.is_bound(), "the planner action does not bind outside Community mode")
	main.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_inactive_session_consumes_no_pointer_events() -> void:
	var session := CommunityPlannerSession.new()
	session.setup(null, _square_plan())
	# Wave 3 ships real modules for the same steps; isolate the fake so the test proves the
	# session's routing rather than which module happened to be loaded first.
	session.clear_modules()
	var module := FakeModule.new()
	session.register_module(module)
	var motion := InputEventMouseMotion.new()
	check_false(session.handle_pointer(motion, {"hit": true}), "an inactive session consumes nothing")
	check_eq(module.pointers, 0, "no pointer reaches the module")
	session.set_active(true)
	check_true(session.handle_pointer(motion, {"hit": true}), "an active session routes to its module")
	check_eq(module.pointers, 1, "the active module saw the event")


# --- helpers ----------------------------------------------------------------

func _make_session(plan: CommunityPlan) -> CommunityPlannerSession:
	var session := CommunityPlannerSession.new()
	session.setup(null, plan)
	session.set_pipeline(FakePipeline.new())
	session.set_active(true)
	return session


func _spawn_root() -> CommunityRoot:
	if not ResourceLoader.exists(COMMUNITY_ROOT):
		check_true(false, "CommunityRoot.tscn exists")
		return null
	var packed := load(COMMUNITY_ROOT) as PackedScene
	check_true(packed != null, "CommunityRoot.tscn loads")
	if packed == null:
		return null
	var root := packed.instantiate() as CommunityRoot
	var tree_root := get_tree_root()
	if root == null or tree_root == null:
		check_true(false, "CommunityRoot instantiates in a live tree")
		return null
	tree_root.add_child(root)
	# Inject the fake before arming, so no test boots CP2.2's threaded driver.
	if root.session != null and root.session.get_pipeline() == null:
		root.session.set_pipeline(FakePipeline.new())
	return root


func _spawn_main() -> Control:
	var packed := load(SCENE_PATH) as PackedScene
	check_true(packed != null, "Main.tscn loads")
	if packed == null:
		return null
	var main := packed.instantiate() as Control
	var tree_root := get_tree_root()
	if main == null or tree_root == null:
		check_true(false, "Main.tscn instantiates in a live tree")
		return null
	tree_root.add_child(main)
	return main


func _community_root_of(main: Control) -> CommunityRoot:
	var world: Node = main.get_node("%World")
	for index in range(world.get_child_count() - 1, -1, -1):
		var child := world.get_child(index) as CommunityRoot
		if child != null:
			return child
	return null


func _action_event(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


## InteractionController only inspects real key events for the frozen action map.
## Route a real key through the live viewport, the way the engine does: `_input`,
## GUI and `_unhandled_input` all see it (InteractionController included).
func _push_escape(main: Control) -> void:
	var viewport := main.get_viewport()
	if viewport != null:
		viewport.push_input(_escape_key())


func _escape_key() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	return event


func _escape() -> InputEventAction:
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	return event


func _key_p() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_P
	event.physical_keycode = KEY_P
	event.pressed = true
	return event


## A 40 x 40 m closed boundary, CCW in (x, z).
func _square_plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	var points: Array[Vector2] = [
		Vector2(0, 0), Vector2(40, 0), Vector2(40, 40), Vector2(0, 40),
	]
	for index in points.size():
		var edge := CommunityEdge.new()
		edge.start = points[index]
		edge.end = points[(index + 1) % points.size()]
		plan.edges.append(edge)
	check_true(plan.is_closed(), "the fixture is a closed boundary")
	plan.sanitise()
	return plan


## Two edges: chainable but never enclosing an area, so the step gate stays shut.
func _open_plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	var first := CommunityEdge.new()
	first.start = Vector2(0, 0)
	first.end = Vector2(40, 0)
	var second := CommunityEdge.new()
	second.start = Vector2(40, 0)
	second.end = Vector2(40, 40)
	plan.edges.append(first)
	plan.edges.append(second)
	plan.sanitise()
	return plan
