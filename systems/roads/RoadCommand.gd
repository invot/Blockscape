class_name RoadCommand
extends EditorCommand
## One road gesture: split every crossed segment and build the whole chain. The cost
## is applied in execute() and refunded in undo(); the stack never touches money
## (contract §4). Splitting an existing road is free — only the new centreline is
## charged.
##
## Undo is a snapshot: execute() captures the graph, applies the plan, then captures
## again. A redo re-applies the after-state, so ids and lengths are identical to the
## first run and nothing that references a road id sees it change under undo/redo.

var network: RoadNetwork = null
var plan: Dictionary = {}

var _before: Dictionary = {}
var _after: Dictionary = {}
var _built: bool = false
var _charge_cents: int = 0
## Terrain undo token for the earthworks under this road (null on flat or no terrain).
var _grading: Variant = null
## Driveways on a street this path cut in two, before and after (BM5.1).
var _curbs_before: Dictionary = {}
var _curbs_after: Dictionary = {}
## A road drawn this far above the ground is a raised one and leaves the ground alone.
const RAISED_M := 0.5


func _init(p_network: RoadNetwork = null, p_plan: Dictionary = {}) -> void:
	super._init(&"road_place", 0)
	network = p_network
	plan = p_plan
	_charge_cents = int(plan.get("charge_cents", 0))
	cost_cents = -_charge_cents


func get_charge_cents() -> int:
	return _charge_cents


func execute() -> bool:
	if network == null or not is_instance_valid(network):
		return false
	if not bool(plan.get("ok", false)):
		var refused := {
			"text": RoadTool.player_reason(str(plan.get("reason", ""))),
			"severity": 1,
		}
		if plan.has("end_position") or plan.has("start_position"):
			refused["focus"] = _plan_focus()
		EventBus.notice_posted.emit(refused)
		return false

	# Checked on redo too: growth fills lots without clearing the redo history.
	var blocked := RoadClearance.plan_problem(plan, network)
	if not blocked.is_empty():
		EventBus.notice_posted.emit({"text": blocked, "severity": 1, "focus": _plan_focus()})
		return false

	if not EconomyManager.can_afford(_charge_cents):
		var refused := {
			"text": "Not enough money: this costs %s and you have %s." % [
				_whole_money(_charge_cents),
				_whole_money(EconomyManager.get_balance_cents()),
			],
			"severity": 1,
		}
		if plan.has("end_position") or plan.has("start_position"):
			refused["focus"] = _plan_focus()
		EventBus.notice_posted.emit(refused)
		return false

	if _built:
		SiteGrading.redo(_grading)
		network.apply_state(_after)
		PathCurbs.restore(network, _curbs_after)
		_apply_cost()
		return true

	_before = network.capture_state()
	var ids := Ids.snapshot()
	_curbs_before = PathCurbs.capture(network, plan)
	# Earthworks first: the site is read while the network still lacks this road.
	_grading = SiteGrading.apply_to_terrain(_grading_site())
	if _grading != null:
		_rest_on_ground()
	if not network.apply_plan(plan):
		network.apply_state(_before)
		PathCurbs.restore(network, _curbs_before)
		SiteGrading.undo(_grading)
		Ids.restore(ids)
		push_warning("RoadCommand.execute(): apply_plan refused the plan.")
		var refused := {
			"text": "The road changed while this road was being placed. Try again.",
			"severity": 1,
		}
		if plan.has("end_position") or plan.has("start_position"):
			refused["focus"] = _plan_focus()
		EventBus.notice_posted.emit(refused)
		return false
	_after = network.capture_state()
	_curbs_after = PathCurbs.carry(network, _curbs_before, _before)
	_built = true
	_apply_cost()
	return true


func undo() -> bool:
	if network == null or not is_instance_valid(network) or _before.is_empty():
		return false
	network.apply_state(_before)
	PathCurbs.restore(network, _curbs_before)
	SiteGrading.undo(_grading)
	if _charge_cents > 0:
		EconomyManager.credit(_charge_cents, "Road refund")
	return true


func get_description() -> String:
	var profile: RoadProfile = plan.get("profile")
	var label := profile.display_name if profile != null else "Road"
	return "%s, %.1f m" % [label, float(plan.get("length_m", 0.0))]


func to_dict() -> Dictionary:
	var profile: RoadProfile = plan.get("profile")
	return {
		"kind": "road_place",
		"profile": String(profile.profile_id) if profile != null else "",
		"length_m": float(plan.get("length_m", 0.0)),
		"charge_cents": _charge_cents,
	}


func _grading_site() -> Dictionary:
	if plan.get("bridge", false):
		return {}
	var profile: RoadProfile = plan.get("profile")
	var draft: Variant = plan.get("draft", PackedVector3Array())
	if profile == null or profile.is_path() or not (draft is PackedVector3Array):
		return {}
	var points := PackedVector2Array()
	for point in draft as PackedVector3Array:
		if point.y - TerrainService.get_height_at(point.x, point.z) > RAISED_M:
			return {}
		points.append(Vector2(point.x, point.z))
	return SiteGrading.road_site(points, profile.get_total_width() * 0.5)


## The plan's heights were read before the earthworks; put the new line on the new
## ground, or a road through a cut would stay floating where the hill used to be.
func _rest_on_ground() -> void:
	var draft: PackedVector3Array = (plan["draft"] as PackedVector3Array).duplicate()
	for index in draft.size():
		draft[index].y = TerrainService.get_height_at(draft[index].x, draft[index].z)
	plan["draft"] = draft
	for key in ["start_position", "end_position"]:
		var point: Vector3 = plan.get(key, Vector3.ZERO)
		point.y = TerrainService.get_height_at(point.x, point.z)
		plan[key] = point


func _apply_cost() -> void:
	if _charge_cents <= 0:
		return
	EconomyManager.deduct(_charge_cents, "Road: %s" % get_description())


func _plan_focus() -> Vector3:
	var value: Variant = plan.get("end_position", plan.get("start_position", Vector3.ZERO))
	return value if value is Vector3 else Vector3.ZERO


static func _whole_money(cents: int) -> String:
	var units := absi(cents) / 100
	var text := EconomyManager.format_cents(units * 100)
	if cents < 0 and units > 0:
		text = "-" + text
	return text
