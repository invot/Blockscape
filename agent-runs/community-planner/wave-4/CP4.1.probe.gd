extends SceneTree
## CP4.1 windowed evidence probe (lives under agent-runs, not in the product tree).
##
## Boots the normal `scenes/Main.tscn`, switches to Community mode, arms the real
## `CommunityPlannerTool` through `EventBus.action_requested`, loads a closed plan into
## the real session, funds the real treasury, and then presses the HUD's **Commit**
## button and the real confirmation button. It records the world, the treasury and every
## committed id, presses `CommandStack.undo()`, checks the exact restore, presses
## `CommandStack.redo()` and checks that every id came back.
##
##   "$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
##       -s res://agent-runs/community-planner/wave-4/CP4.1.probe.gd
##
## Everything is duck-typed: a `-s` main-loop script compiles before autoload globals
## exist, so autoloads are fetched by name from `/root` and project classes are never
## named. Prints `CP41P:` lines; exit 0 only when every observable holds.

const WAVE_DIR := "res://agent-runs/community-planner/wave-4/"
const SHOT_CONFIRM := WAVE_DIR + "CP4.1.commit-confirm.png"
const SHOT_BUILT := WAVE_DIR + "CP4.1.committed.png"
const START_BALANCE := 20_000_000

var _root: Control = null
var _frames := 0
var _failures: Array[String] = []
var _state: Node = null
var _economy: Node = null
var _stack: Node = null
var _bus: Node = null
var _locator: Node = null
var _road: Node = null
var _session: Object = null
var _host: Object = null
var _hud: Object = null
var _registry: Object = null
var _parcels: Object = null
var _toast: String = ""
var _quote_cents := 0
var _community_id: StringName = &""
var _nodes_after: Array[String] = []
var _segments_after: Array[String] = []
var _parcels_after: Array[String] = []
var _litter: Array[Node] = []


func _initialize() -> void:
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		_note("Main.tscn did not load")
		quit(1)
		return
	_root = packed.instantiate() as Control
	if _root == null:
		_note("Main.tscn did not instantiate a Control")
		quit(1)
		return
	root.add_child(_root)
	_state = root.get_node_or_null("GameState")
	_economy = root.get_node_or_null("EconomyManager")
	_stack = root.get_node_or_null("CommandStack")
	_bus = root.get_node_or_null("EventBus")
	_locator = root.get_node_or_null("ServiceLocator")
	_road = root.get_node_or_null("RoadService")
	if _bus != null:
		_bus.connect("toast", _on_toast)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frames += 1
	match _frames:
		4:
			_arm()
		8:
			_load_plan()
		12:
			_snapshot()
		15:
			_press_commit()
		17:
			_confirm()
		19:
			_verify_built()
		21:
			_undo()
		23:
			_redo()
		25:
			_finish()


func _arm() -> void:
	_state.call("set_mode", 0)
	_session = _locator.call("get_service", &"community_planner")
	_host = _locator.call("get_service", &"community_planner_hud")
	_registry = _locator.call("get_service", &"communities")
	_parcels = _locator.call("get_service", &"parcels")
	_expect(_session != null, "the live &\"community_planner\" session exists on normal Main")
	_expect(_host != null, "the live &\"community_planner_hud\" host exists on normal Main")
	_expect(_registry != null and _parcels != null, "the registry and the parcel manager exist")
	_economy.call("reset", START_BALANCE)
	_bus.emit_signal("action_requested", &"tool:community_planner", null)
	_expect(bool(_session.call("is_active")), "the planner armed in Community mode")
	_hud = _host.call("get_hud")
	_expect(_hud != null, "the HUD host built the real planner HUD")


## A clean grid plan on the real generator: 180 x 120 m, 60 m blocks, 20 m lots.
## The parameters divide exactly, so every block tiles edge to edge and the gates see
## real StreetSynth / LotTiler / QuoteEstimator output rather than a fixture.
## The scenario plan: 160 x 120 m, 40 m blocks, 20 m lots, perimeter street on. Swept
## against live gate output in this checkout (five candidates, logged in
## CP4.1.followup.report.md): this is the one whose blocks tile completely, so the only
## remaining findings are the advisory lot remnants the generator always produces.
const PLAN_W := 160.0
const PLAN_H := 120.0
const BLOCK_M := 40.0
const LOT_W := 20.0
const LOT_D := 20.0


func _load_plan() -> void:
	var snapshot := _plan_snapshot()
	_expect(bool(_session.call("load_plan", snapshot)), "the probe plan loads into the real session")
	_session.call("evaluate_preview_now")


func _plan_snapshot() -> Dictionary:
	var half_x := PLAN_W * 0.5
	var half_z := PLAN_H * 0.5
	var snapshot := {
		"name": "CP41 Probe",
		"edges": [
			{"start": Vector2(-half_x, -half_z), "end": Vector2(half_x, -half_z), "curve_t": 0.5, "bulge_h": 0.0},
			{"start": Vector2(half_x, -half_z), "end": Vector2(half_x, half_z), "curve_t": 0.5, "bulge_h": 0.0},
			{"start": Vector2(half_x, half_z), "end": Vector2(-half_x, half_z), "curve_t": 0.5, "bulge_h": 0.0},
			{"start": Vector2(-half_x, half_z), "end": Vector2(-half_x, -half_z), "curve_t": 0.5, "bulge_h": 0.0},
		],
		"entries": [
			{
				"id": "entry_0", "edge_index": 0, "t_along_edge": 0.5, "mode": 0,
				"external_kind": "segment", "external_id": "seg_probe_0",
			},
			{
				"id": "entry_1", "edge_index": 2, "t_along_edge": 0.5, "mode": 0,
				"external_kind": "segment", "external_id": "seg_probe_1",
			},
		],
		"params": {
			"pattern": "grid",
			"seed": 1,
			"grid_angle_deg": 0.0,
			"block_length_m": BLOCK_M,
			"lot_width_m": LOT_W,
			"lot_depth_m": LOT_D,
			"curviness": 0.0,
			"perimeter_street": true,
			"rear_alleys": false,
		},
		"zones": [],
		"overrides": [],
		"manual_counter": 0,
		"is_committed": false,
		"is_draft": false,
	}
	return snapshot


func _snapshot() -> void:
	_host.call("refresh")
	var view: Variant = _session.call("get_planner_snapshot")
	_expect(view is Dictionary, "the session publishes a snapshot")
	if not (view is Dictionary):
		return
	var data: Dictionary = view
	var issues: Array = data.get("issues", [])
	var blocking: Array[String] = []
	for raw in issues:
		if raw is Dictionary and str((raw as Dictionary).get("severity", "")) == "blocking":
			blocking.append("%s (%s)" % [
				str((raw as Dictionary).get("code", "")),
				str((raw as Dictionary).get("reason", "")),
			])
	_note("can_commit=%s issues=%d blocking=%s counts=%s" % [
		str(data.get("can_commit", false)), issues.size(), str(blocking), str(data.get("counts", {})),
	])
	_expect(bool(data.get("can_commit", false)), "the live gates clear the plan for commit")
	_expect(blocking.is_empty(), "no blocking gate on the fixture plan")
	var commit_button: Variant = _hud.call("get_commit_button")
	_expect(commit_button != null, "the HUD exposes its Commit button")
	if commit_button != null:
		_expect(not bool(commit_button.get("disabled")), "the Commit button is enabled")
		(commit_button as Button).emit_signal("pressed")


func _press_commit() -> void:
	var view: Dictionary = _session.call("get_planner_snapshot")
	var confirm: Dictionary = view.get("commit_confirm", {})
	_expect(not confirm.is_empty(), "pressing Commit opens the confirmation")
	_quote_cents = int(confirm.get("total_cents", 0))
	_note("confirm total=%d balance_after=%d revision=%d" % [
		_quote_cents,
		int(confirm.get("balance_after_cents", 0)),
		int(confirm.get("quote_revision", -1)),
	])
	_expect(_quote_cents > 0, "the confirmation carries an int-cent quote")
	_expect(bool(_hud.call("is_modal_open")), "the HUD's commit modal is open")
	# CP4.4 asks the player to acknowledge every advisory before the modal commits;
	# the probe ticks the real checkboxes rather than bypassing them.
	var advisory_count := int(_hud.call("get_advisory_checkbox_count"))
	_note("modal advisories to acknowledge: %d" % advisory_count)
	_expect(advisory_count > 0, "the modal lists the plan's advisories")
	_expect(
		not bool(_hud.call("is_modal_confirm_enabled")),
		"the modal's Commit button is disabled until the advisories are acknowledged"
	)
	for index in advisory_count:
		var box: Variant = _hud.call("get_advisory_checkbox", index)
		if box is CheckBox:
			(box as CheckBox).button_pressed = true
	_expect(
		bool(_hud.call("is_modal_confirm_enabled")),
		"the modal's Commit button enables once every advisory is acknowledged"
	)
	_capture(SHOT_CONFIRM, "commit-confirm")


func _confirm() -> void:
	if _quote_cents <= 0:
		return
	var button: Variant = _hud.call("get_modal_confirm_button")
	_expect(button != null, "the HUD exposes the modal's confirmation button")
	if button != null:
		(button as Button).emit_signal("pressed")


func _verify_built() -> void:
	var plans: Variant = _registry.call("get_communities")
	_expect(plans is Array and (plans as Array).size() == 1, "exactly one community is committed")
	if plans is Array and not (plans as Array).is_empty():
		_community_id = StringName(str((plans as Array)[0].get("id")))
	_expect(_community_id != &"", "the committed plan has an id")
	_expect(bool((_registry.call("get_communities") as Array)[0].call("is_closed")), "the stored plan is a closed plan")
	_expect(not bool(_session.call("is_active")), "the planner closed after the commit")
	_expect(_toast.begins_with("Community built:"), "the success toast says 'Community built: N lots' (got '%s')" % _toast)

	var balance := int(_economy.call("get_balance_cents"))
	_expect(balance == START_BALANCE - _quote_cents, "the treasury was charged exactly the quote (%d -> %d)" % [START_BALANCE, balance])
	var segments: Array = _road.call("get_segments") as Array
	var nodes: Array = _road.call("get_nodes") as Array
	_expect(segments.size() > 0, "streets were built (%d segments)" % segments.size())
	_expect(nodes.size() > 0, "road nodes were built (%d nodes)" % nodes.size())
	var lots: Array = _parcels.call("community_parcels", _community_id) as Array
	_expect(lots.size() > 0, "the community owns its lots (%d)" % lots.size())
	_expect(int(_stack.call("get_undo_count")) == 1, "the community is one undo entry")
	_segments_after = _ids(segments)
	_nodes_after = _ids(nodes)
	_parcels_after = _ids(lots)
	_note("built: %d segments %d nodes %d lots; segments=%s" % [
		segments.size(), nodes.size(), lots.size(), str(_segments_after),
	])
	_capture(SHOT_BUILT, "committed")


func _undo() -> void:
	var before := int(_economy.call("get_balance_cents"))
	var undone := bool(_stack.call("undo"))
	_expect(undone, "CommandStack.undo() reverses the community")
	_expect(int(_economy.call("get_balance_cents")) == START_BALANCE, "undo restores the treasury (%d -> %d)" % [before, int(_economy.call("get_balance_cents"))])
	_expect((_road.call("get_segments") as Array).is_empty(), "undo removes every road segment")
	_expect((_road.call("get_nodes") as Array).is_empty(), "undo removes every road node")
	_expect((_parcels.call("community_parcels", _community_id) as Array).is_empty(), "undo removes every community lot")
	_expect((_registry.call("get_communities") as Array).is_empty(), "undo removes the community from the registry")


func _redo() -> void:
	var redone := bool(_stack.call("redo"))
	_expect(redone, "CommandStack.redo() rebuilds the community")
	_expect(int(_economy.call("get_balance_cents")) == START_BALANCE - _quote_cents, "redo charges the same quote")
	_expect(_ids(_road.call("get_segments") as Array) == _segments_after, "redo reproduces the same segment ids")
	_expect(_ids(_road.call("get_nodes") as Array) == _nodes_after, "redo reproduces the same node ids")
	_expect(_ids(_parcels.call("community_parcels", _community_id) as Array) == _parcels_after, "redo reproduces the same parcel ids")
	_expect(int(_stack.call("get_undo_count")) == 1, "redo leaves one undo entry")


func _ids(rows: Array) -> Array[String]:
	var out: Array[String] = []
	for row in rows:
		if row != null and row.get("id") != null:
			out.append(str(row.get("id")))
	out.sort()
	return out


func _on_toast(severity: int, message: String) -> void:
	if severity == 0:
		_toast = message


func _capture(path: String, label: String) -> void:
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_note("%s: screenshot NOT captured (no viewport image)" % label)
		return
	var status := image.save_png(path)
	_note("%s: screenshot %s (exit %d)" % [label, path, status])


func _finish() -> void:
	if _root != null:
		_root.free()
	if _failures.is_empty():
		_note("RESULT PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("CP41P FAIL: %s" % failure)
	_note("RESULT FAIL (%d)" % _failures.size())
	quit(1)


func _expect(condition: bool, what: String) -> void:
	_note("%s %s" % ["ok  " if condition else "FAIL", what])
	if not condition:
		_failures.append(what)


func _note(text: String) -> void:
	print("CP41P: %s" % text)
