extends "res://tests/TestCase.gd"
## A real pair of strokes must stay local until exactly one transaction publishes them.

var _events := 0
var _charges := 0
var _commits := 0


func _network_changed() -> void:
	_events += 1


func _funds_changed(_balance: int, _delta: int) -> void:
	_charges += 1


func _committed(_command: EditorCommand) -> void:
	_commits += 1


func _drag(tool: RoadTool, z: float, interrupt := false) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	var a := {"hit": true, "position": Vector3(-48, 0, z), "normal": Vector3.UP}
	var b := {"hit": true, "position": Vector3(48, 0, z), "normal": Vector3.UP}
	tool.handle_pointer(button, a)
	tool.handle_pointer(InputEventMouseMotion.new(), b)
	if interrupt:
		ToolService.cancel()
	button.pressed = false
	tool.handle_pointer(button, b)


func test_staging_exit_and_atomic_history() -> void:
	var network := RoadNetwork.new()
	var old := RoadService.get_network()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var time := GameClock.save_state()
	var tool := RoadTool.new()
	var other := ToolBase.new()
	other.tool_id = &"probe"
	CommandStack.clear()
	RoadService.set_network(network)
	tool.setup(network, null)
	tool.use_profile(tool.library.get_profile(&"street"))
	GameClock.reset(3)
	const BUDGET := 100000000
	EconomyManager.reset(BUDGET)
	var before := network.capture_state()
	ToolService.activate_tool(tool)
	GameClock.toggle_pause()
	GameClock.advance(1.0)
	check_true(GameClock.is_paused(), "hold through speed shortcut")
	check_eq(GameClock.get_tick(), 0, "no simulation")
	check_eq(GameClock.save_state()["speed_index"], 3, "save actual district speed")
	_drag(tool, 0, true)
	check_false(ToolService.road_plan_snapshot().get("dirty", true), "interrupted release")
	_drag(tool, 0)
	check_false(ToolService.activate_tool(other), "defer switch")
	check_true(ToolService.road_plan_snapshot().get("exit_pending", false), "ask first")
	check_true(ToolService.road_plan_intent(&"keep"), "resume")
	check_true(ToolService.get_active_tool() == tool, "same owner")
	ToolService.activate_tool(other)
	check_true(ToolService.road_plan_intent(&"discard"), "drop and switch")
	check_true(ToolService.get_active_tool() == other, "switch once")
	check_eq(GameClock.get_speed_index(), 3, "resume previous speed")
	check_eq(network.capture_state(), before, "discard no trace")
	check_eq(Ids.snapshot(), ids, "discard no IDs")
	GameClock.set_speed(0)
	ToolService.activate_tool(tool)
	_drag(tool, 0)
	network.add_node(Vector3(150, 0, 150))
	var external := network.capture_state()
	check_false(ToolService.road_plan_intent(&"apply"), "reject stale")
	check_eq(network.capture_state(), external, "external node intact")
	ToolService.road_plan_intent(&"discard")
	network.clear()
	ToolService.activate_tool(tool)
	_drag(tool, 0)
	var first := int(ToolService.road_plan_snapshot().get("cost_cents", 0))
	_drag(tool, 48)
	check_true(CommandStack.undo(), "one local undo")
	check_eq(ToolService.road_plan_snapshot().get("cost_cents"), first, "first quote")
	check_true(CommandStack.redo(), "one local redo")
	var price := int(ToolService.road_plan_snapshot().get("cost_cents", 0))
	check_true(price > first and first > 0, "both quoted")
	check_eq(CommandStack.get_undo_count(), 0, "district stack untouched")
	EconomyManager.set_balance_cents(price - 1)
	check_false(ToolService.road_plan_intent(&"apply"), "fresh funds")
	check_eq(network.capture_state(), before, "no partial graph")
	EconomyManager.set_balance_cents(BUDGET)
	EventBus.road_network_changed.connect(_network_changed)
	EventBus.funds_changed.connect(_funds_changed)
	EventBus.command_committed.connect(_committed)
	check_true(ToolService.road_plan_intent(&"apply"), "publish both")
	check_eq([_events, _charges, _commits], [1, 1, 1], "single publication")
	check_eq(network.get_segment_count(), 2, "both streets")
	check_eq(EconomyManager.get_balance_cents(), BUDGET - price, "charge quote")
	check_true(GameClock.is_paused(), "original pause")
	var after := network.capture_state()
	check_true(CommandStack.undo(), "one district undo")
	check_eq(network.capture_state(), before, "exact undo")
	check_eq(EconomyManager.get_balance_cents(), BUDGET, "exact refund")
	check_true(CommandStack.redo(), "district redo")
	check_eq(network.capture_state(), after, "stable ids")
	check_eq([_events, _charges, _commits], [3, 3, 1], "one per direction")
	EventBus.road_network_changed.disconnect(_network_changed)
	EventBus.funds_changed.disconnect(_funds_changed)
	EventBus.command_committed.disconnect(_committed)
	var game := SaveGame.new()
	game.sections = {&"roads": RoadService.save_state()}
	var path := "user://applied_%d.res" % OS.get_process_id()
	check_eq(ResourceSaver.save(game, path), OK, "save")
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	network.clear()
	check_eq(RoadService.load_state(loaded.get_section(&"roads")), OK, "reload")
	check_eq(network.capture_state(), after, "round trip")
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	CommandStack.clear()
	RoadService.set_network(old)
	tool.free()
	other.free()
	network.free()
	Ids.restore(ids)
	EconomyManager.load_state(funds)
	GameClock.load_state(time)


class SilentPart extends EditorCommand:
	var ran := false
	var staged := false
	var announced := false

	func execute() -> bool:
		Ids.next(&"proposal")
		ran = true
		staged = true
		return true

	func undo() -> bool:
		staged = false
		return true

	func publish_applied() -> void:
		announced = true


class RefusedPlan extends ToolBase:
	var part := SilentPart.new()

	func begin_road_plan() -> void:
		pass

	func road_plan_snapshot() -> Dictionary:
		return {"dirty": true, "cost_cents": 100, "reason": ""}

	func road_plan_command() -> EditorCommand:
		var stages: Array[Callable] = [
			func(_parts: Array[EditorCommand]) -> EditorCommand: return part,
			func(_parts: Array[EditorCommand]) -> EditorCommand: return null,
		]
		return PropertyTransaction.create("Road with dependent lot", {"charge_cents": 100}, Callable(), stages)


func test_late_participant_refusal_keeps_the_draft() -> void:
	var plan := RefusedPlan.new()
	var ids := Ids.snapshot()
	var balance := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(1000)
	var depth := CommandStack.get_undo_count()
	ToolService.activate_tool(plan)
	check_false(ToolService.road_plan_intent(&"apply"), "late refusal")
	check_true(ToolService.road_plan_active(), "still editable")
	check_true(plan.part.ran, "first part executed")
	check_false(plan.part.staged, "first part reversed")
	check_false(plan.part.announced, "never published")
	check_eq(Ids.snapshot(), ids, "counters reversed")
	check_eq(EconomyManager.get_balance_cents(), 1000, "no money moved")
	check_eq(CommandStack.get_undo_count(), depth, "no new entry")
	check_eq(SaveService.apply_save(SaveGame.new()), ERR_BUSY, "load waits for dirty decision")
	check_true(ToolService.road_plan_snapshot().get("exit_pending", false), "load offers decision")
	ToolService.road_plan_intent(&"discard")
	EconomyManager.set_balance_cents(balance)
	plan.free()


func test_owner_removal_releases_clock_and_overlay() -> void:
	var plan := RefusedPlan.new()
	var speed := GameClock.get_speed_index()
	OverlayService.register_provider(&"rb2_prior", self)
	OverlayService.set_overlay(&"rb2_prior", true)
	(GameClock.get_tree().root as Window).add_child(plan)
	ToolService.activate_tool(plan)
	check_false(OverlayService.is_active(&"rb2_prior"), "suspended")
	plan.free()
	check_false(ToolService.road_plan_active(), "owner gone")
	check_true(OverlayService.is_active(&"rb2_prior"), "restored")
	check_eq(GameClock.get_speed_index(), speed, "clock released")
	OverlayService.unregister_provider(&"rb2_prior")
