extends RefCounted
## Build mode BM6.1: the service `&"building_links"` (BM6.5 interface, section 4). Answers
## a path edit with the doors that follow it, lists the links of a standing building and
## does what the player clicks on one.
##
## Only buildings made of blocks take part. preview_links() and stage_links() share one
## calculation, so the shown price is the price.

const Links := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinks.gd")
const World := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const KEY := &"building_links"
const MAX_KEPT := 32

var registry: BuildingRegistry = null
## Returns the BlockSession open in the builder, or null.
var open_session := Callable()

var _plans: Dictionary = {} ## building id -> {"of": blueprint, "plan": BlockPlan or null}
var _prices: Dictionary = {} ## print of the doors -> cents


func _init(p_registry: BuildingRegistry = null, p_open_session: Callable = Callable()) -> void:
	registry = p_registry
	open_session = p_open_session


func preview_links(change: Dictionary) -> Dictionary:
	var out := {"rows": [], "charge_cents": 0, "issues": []}
	for work in _work(change):
		var rows := World.view_rows(work["plan"], work["at"], work["found"], work["id"])
		for row in rows:
			if row["change"] != LinkRules.KEPT or str(row["state"]) == LinkRules.OFFER:
				out["rows"].append(row)
		for issue: Dictionary in work["found"]["issues"]:
			var told := issue.duplicate()
			told["target"] = work["id"]
			for row in rows:
				if int(row["id"]) == int(issue["link_id"]):
					told = World.with_place(issue, row)
			out["issues"].append(told)
		if work["found"]["changed"]:
			out["charge_cents"] += _price(work)
	return out


func stage_links(change: Dictionary) -> Array[EditorCommand]:
	var out: Array[EditorCommand] = []
	for work in _work(change):
		if work["found"]["changed"]:
			out.append(ApplyLotEditCommand.prepare(_request(work["id"], _compile(work["id"], _with(work["plan"], work["found"]["rows"])), true)))
	return out


func get_links(target_id: StringName) -> Array[Dictionary]:
	var session := _session_of(target_id)
	if session != null:
		return session.link_rows()
	var plan := _plan_of(target_id)
	if plan == null:
		return []
	var at := _place_of(target_id)
	return World.view_rows(plan, at, _standing(plan, at), target_id)


## The player's click, one undo step. False, and a notice with the reason, when it can't be.
func link_action(target_id: StringName, link_id: int, verb: StringName, value: Variant = null) -> bool:
	var session := _session_of(target_id)
	if session != null:
		return session.request_action(&"link", {"link_id": link_id, "verb": verb, "value": value})
	var plan := _plan_of(target_id)
	if plan == null:
		return _refuse("That building is no longer there.")
	var at := _place_of(target_id)
	if verb == LinkRules.ACCEPT:
		value = null
		for row: Dictionary in _standing(plan, at)["offers"]:
			if int(row["id"]) == link_id:
				value = row
	var done := Links.act(plan, plan.links, link_id, verb, value)
	if not done["ok"]:
		return _refuse(done["reason"])
	var trial := _with(plan, done["rows"])
	if verb == LinkRules.RESTORE or verb == LinkRules.UNLOCK:
		# An automatic door goes back to where its path is now.
		var found := Links.resolve(trial, at, World.ends_near(World.area_of(plan, at)), _all_sources(plan, at))
		trial = _with(plan, found["rows"])
	var blueprint := _compile(target_id, trial)
	if blueprint == null:
		return _refuse("Nothing was changed.")
	var request := _request(target_id, blueprint, false)
	var quote := LiveLotQuote.compute(request)
	var codes: Array[StringName] = []
	# The outline stays, so what the lot was warned about before is no news.
	for issue: Dictionary in quote.get("unacknowledged", []):
		codes.append(StringName(str(issue.get("code", ""))))
	if not codes.is_empty():
		request["acknowledged"] = codes
		request["acknowledged_revision"] = int(quote.get("issue_revision", -1))
		quote = LiveLotQuote.compute(request)
	if not bool(quote.get("affordable", true)):
		return _refuse("Not enough funds for this.")
	if not bool(quote.get("ok", false)) or not (quote.get("blocking", []) as Array).is_empty():
		return _refuse(str(quote.get("reason", "This can't be changed here.")))
	return CommandStack.commit(ApplyLotEditCommand.prepare(request))


# --- internals ----------------------------------------------------------------


func _refuse(reason: String) -> bool:
	EventBus.toast.emit(1, reason)
	return false


func _session_of(id: StringName) -> BlockSession:
	var session: BlockSession = open_session.call() if open_session.is_valid() else null
	return session if session != null and session.mode == &"edit" and session.active_instance() == id else null


## The blocks of a standing building, or null when it isn't made of them.
func _plan_of(id: StringName) -> BlockPlan:
	var instance := registry.get_instance(id) if registry != null and registry.has(id) else null
	if instance == null or BlueprintLibrary.shell_kind(instance.blueprint) != &"blocks":
		return null
	if _plans.has(id) and is_same(_plans[id]["of"], instance.blueprint):
		return _plans[id]["plan"]
	var plan := BlockPlan.from_blueprint(instance.blueprint)
	if plan != null:
		plan.name = instance.blueprint.name
		plan.to_masses()
	if _plans.size() >= MAX_KEPT:
		_plans.clear()
	_plans[id] = {"of": instance.blueprint, "plan": plan}
	return plan


func _place_of(id: StringName) -> Transform3D:
	var instance := registry.get_instance(id)
	return World.place(instance.transform, instance.blueprint.footprint_centroid())


func _all_sources(plan: BlockPlan, at: Transform3D) -> Array:
	return World.ends_near(World.area_of(plan, at)).map(func(end: Dictionary) -> String: return str(end["source"]))


## The rows as they stand, with everything nobody asked for as a suggestion.
func _standing(plan: BlockPlan, at: Transform3D) -> Dictionary:
	var ends := World.ends_near(World.area_of(plan, at))
	var found := Links.resolve(plan, at, ends, ends.map(func(end: Dictionary) -> String: return str(end["source"])))
	return {"rows": plan.links, "offers": found["offers"], "issues": found["issues"], "changes": []}


## One entry a building the change touches: {id, plan, at, found}.
func _work(change: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if registry == null or not change.get("area") is Rect2:
		return out
	var mine: Array = [LinkRules.PENDING]
	for id: Variant in change.get("paths", []):
		mine.append(LinkRules.source(&"path", StringName(str(id))))
	for instance in registry.query_aabb((change["area"] as Rect2).grow(Links.REACH + 0.3)):
		var plan := _plan_of(instance.id)
		if plan == null:
			continue
		var at := _place_of(instance.id)
		var ends := World.ends_near(World.area_of(plan, at), change)
		if ends.is_empty() and plan.links.is_empty():
			continue
		var leave := ends.map(func(end: Dictionary) -> String: return str(end["source"])).filter(
			func(source: String) -> bool: return not source in mine)
		var found := Links.resolve(plan, at, ends, leave)
		found["offers"] = (found["offers"] as Array).filter(func(row: Dictionary) -> bool:
			return (row["sources"] as Array).any(func(source: String) -> bool: return source in mine))
		out.append({"id": instance.id, "plan": plan, "at": at, "found": found})
	return out


func _with(plan: BlockPlan, rows: Array) -> BlockPlan:
	var trial := plan.duplicate_plan()
	trial.name = plan.name
	trial.set_links(rows.duplicate(true))
	return trial


func _compile(id: StringName, plan: BlockPlan) -> BuildingBlueprint:
	return plan.compile(registry.get_instance(id).blueprint.id)


## What the changed building costs more. It depends on which bay gets which door and not on
## the centimetre, so the mouse can move along a wall without pricing a house every time.
func _price(work: Dictionary) -> int:
	var instance := registry.get_instance(work["id"])
	var plan := _with(work["plan"], work["found"]["rows"])
	var doors: Array = [work["id"], instance.revision, instance.blueprint.get_instance_id()]
	for row: Variant in plan.links:
		if Links.is_door(row):
			doors.append([row["kind"], row["width_m"], row["state"], Links.bay_of(plan, row)])
	var about := str(doors)
	if not _prices.has(about):
		if _prices.size() >= MAX_KEPT:
			_prices.clear()
		_prices[about] = int(LiveLotQuote.compute(_request(work["id"], _compile(work["id"], plan), true)).get("charge_cents", 0))
	return _prices[about]


func _request(id: StringName, blueprint: BuildingBlueprint, part: bool) -> Dictionary:
	var instance := registry.get_instance(id)
	var out := {"kind": LiveLotQuote.KIND_REVISION, "building_id": id, "parcel_id": instance.parcel_id, "blueprint": blueprint,
		"anchor_transform": instance.transform, "registry": registry, "terrain": TerrainService}
	if part:
		out["property_part"] = true
	return out
