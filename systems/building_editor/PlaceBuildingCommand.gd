class_name PlaceBuildingCommand
extends EditorCommand
## One placement gesture. The command owns the money: execute() deducts the
## recorded total, adds the instance (and removes anything it replaces); undo()
## removes it, restores the replaced buildings and refunds the same recorded
## amount, never a recomputed one (skills/05 §6, contract §4).
##
## Grading is applied and undone through TerrainService's facade when it provides
## the hooks; the quoted total already includes the volume BuildingSitePrep billed
## on the same lattice, and a flat site records no token.

const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
const PlatformGrade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")
var registry: BuildingRegistry = null
var instance: BuildingInstance = null
var total_cents := 0
var grading_cents := 0
var demolition_cents := 0
var replaced: Array[BuildingInstance] = []
var terrain: Node = null
## The lot this placement targets and the advisories the player acknowledged for
## it (BC5.1). Empty on the legacy path, which then behaves exactly as before.
var lot_id: StringName = &""
var acknowledged: Array[StringName] = []
var lot_gate: Dictionary = {}

var _placed := false
var _grading_token: Variant = null
var _platform_tokens: Array = [] ## the cut under decks and porches
## True when this command linked the shell to its lot; undo unlinks exactly that.
var _associated := false
var _previous_parcel_id: StringName = &""


func _init(
	p_registry: BuildingRegistry,
	p_instance: BuildingInstance,
	p_placement: Dictionary,
	p_gate: Dictionary = {}
) -> void:
	var cost: Dictionary = p_placement.get("cost", {})
	total_cents = int(cost.get("total_cents", 0))
	grading_cents = int(cost.get("grading_cents", 0))
	demolition_cents = int(cost.get("demolition_cents", 0))
	var blockers: Variant = p_placement.get("replaced", null)
	if blockers is Array:
		for blocker in blockers:
			if blocker is BuildingInstance:
				replaced.append(blocker)
	lot_gate = p_gate.duplicate(true) if p_gate is Dictionary else {}
	lot_id = StringName(str(p_placement.get("parcel_id", lot_gate.get("parcel_id", ""))))
	var acknowledgement: Variant = p_placement.get("acknowledged", lot_gate.get("acknowledged", []))
	if acknowledgement is Array:
		for code in acknowledgement as Array:
			var name := StringName(str(code))
			if name != &"" and not acknowledged.has(name):
				acknowledged.append(name)
	registry = p_registry
	instance = p_instance
	if instance != null and instance.blueprint != null:
		# The placement was priced with its decks and porches on this ground.
		var settled: Variant = p_placement.get("settled_blueprint")
		if settled is BuildingBlueprint and settled.id == instance.blueprint.id:
			instance.blueprint = settled
		else:
			instance.blueprint = PlatformSite.settled(instance.blueprint, instance.transform)
	terrain = TerrainService
	super(&"place_building", -total_cents)


func execute() -> bool:
	if _placed or registry == null or instance == null:
		return false
	if registry.has(instance.id):
		return false
	if not instance.is_valid():
		_post_notice("This design can't be placed. Fix its walls in the Studio, then try again.", 1)
		return false
	if not _lot_gate_ok():
		return false
	if not EconomyManager.can_afford(total_cents):
		EventBus.insufficient_funds.emit(total_cents, EconomyManager.get_balance_cents())
		_post_notice(not_enough_money_text(total_cents, EconomyManager.get_balance_cents()), 1)
		return false
	if not EconomyManager.deduct(total_cents, "Place %s" % instance.blueprint.name):
		return false

	_apply_grading()
	# A manual placement claims its lot before it is announced, so the association
	# and the building land together (DESIGN.md: the lot is protected).
	if not _apply_association():
		_revert_grading()
		EconomyManager.credit(total_cents, "Placement refund")
		_post_notice("This lot can't take this building. Pick another lot or change the design.", 1)
		return false
	for blocker in replaced:
		registry.remove(blocker.id)
	if not registry.add(instance):
		# Put the world and the treasury back exactly; a refused command leaves no trace.
		_release_association()
		for blocker in replaced:
			registry.restore(blocker)
		_revert_grading()
		EconomyManager.credit(total_cents, "Placement refund")
		_post_notice("This building couldn't be placed here. Try again.", 2)
		return false
	_placed = true
	return true


func undo() -> bool:
	if not _placed:
		return false
	var name := instance.blueprint.name if instance.blueprint != null else "building"
	registry.remove(instance.id)
	_release_association()
	for blocker in replaced:
		registry.restore(blocker)
	_revert_grading()
	EconomyManager.credit(total_cents, "Undo place %s" % name)
	_placed = false
	return true


func get_description() -> String:
	var name := instance.blueprint.name if instance.blueprint != null else "building"
	return "Place %s" % name


func to_dict() -> Dictionary:
	return {
		"kind": "place_building",
		"instance": instance.to_dict() if instance != null else {},
		"total_cents": total_cents,
		"grading_cents": grading_cents,
		"demolition_cents": demolition_cents,
		"parcel_id": String(lot_id),
	}


## The ordinary placement path's lot gate. The quote the player saw must still
## allow the edit, and a live re-check must not find a new blocking issue — a
## manual acknowledgement is honoured, a strict growth caller never supplies one.
## With no lot and no gate this is the pre-Wave-5 placement exactly.
func _lot_gate_ok() -> bool:
	var manager := ServiceLocator.get_service(&"parcels") as ParcelManager
	if manager != null and manager.enforce_communities and lot_id == &"":
		EventBus.toast.emit(1, "Choose a vacant lot inside a community.")
		return false
	if lot_gate.is_empty() and lot_id == &"":
		return true
	if not lot_gate.is_empty() and not bool(lot_gate.get("can_apply", false)):
		_post_notice(_gate_reason(lot_gate, "This placement has warnings. Review them, then confirm the placement."), 1)
		return false
	if lot_id == &"" or instance == null or instance.blueprint == null:
		return true
	var placer := BuildingPlacer.new(registry)
	var live := placer.gate_footprint(
		instance.blueprint,
		instance.get_footprint_world(),
		lot_id,
		acknowledged,
		{"ignore_id": instance.id, "stands_at": instance.transform}
	)
	if not bool(live.get("ok", true)):
		_post_notice(_gate_reason(live, "This lot can't take this building. Pick another lot or change the design."), 1)
		return false
	if not bool(live.get("can_apply", true)):
		_post_notice(_gate_reason(live, "This placement has warnings. Review them, then confirm the placement."), 1)
		return false
	return true


static func _gate_reason(gate: Dictionary, fallback: String) -> String:
	for key in ["blocking", "unacknowledged", "issues"]:
		var rows: Variant = gate.get(key, null)
		if rows is Array:
			for raw in rows as Array:
				if raw is Dictionary:
					var text := str((raw as Dictionary).get("reason", ""))
					if not text.is_empty():
						return player_reason(text, fallback)
	var direct := str(gate.get("reason", ""))
	return player_reason(direct, fallback)


## Link the new shell to its lot and protect it. No lot and no manager keep the
## pre-Wave-5 behaviour exactly (a service that does not exist yet is not an error).
func _apply_association() -> bool:
	_associated = false
	if instance == null or lot_id == &"":
		return true
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("assign_building"):
		return true
	_previous_parcel_id = instance.parcel_id
	if not bool(parcels.call("assign_building", lot_id, instance.id, true)):
		return false
	instance.parcel_id = lot_id
	_associated = true
	return true


func _release_association() -> void:
	if not _associated or instance == null:
		return
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("release_building"):
		parcels.call("release_building", lot_id, instance.id)
	instance.parcel_id = _previous_parcel_id
	_associated = false


func _apply_grading() -> void:
	_grading_token = null
	if terrain == null or not terrain.has_method("apply_grading") or instance == null:
		return
	_grading_token = terrain.call(
		"apply_grading",
		instance.get_footprint_world(),
		instance.get_base_y()
	)
	_platform_tokens = PlatformGrade.write(terrain, {}, PlatformGrade.record_of(instance.blueprint), instance.get_footprint_world())


func _revert_grading() -> void:
	PlatformGrade.unwrite(terrain, _platform_tokens)
	if _grading_token == null or terrain == null:
		return
	if terrain.has_method("undo_grading"):
		terrain.call("undo_grading", _grading_token)
	_grading_token = null


func _post_notice(text: String, severity: int) -> void:
	var notice := {"text": text, "severity": severity}
	if instance != null:
		notice["focus"] = instance.transform.origin
	EventBus.notice_posted.emit(notice)


## Whole-§ money for player text: never cents. Shared by the building commands and
## the live-lot session.
static func money_text(cents: int) -> String:
	var units := absi(cents) / 100
	var text := EconomyManager.format_cents(units * 100)
	if cents < 0 and units > 0:
		text = "-" + text
	return text


## The one "not enough money" sentence for every building and lot path.
static func not_enough_money_text(cost_cents: int, have_cents: int) -> String:
	return "Not enough money: this costs %s and you have %s." % [
		money_text(cost_cents), money_text(have_cents)
	]


## Turns lot-policy, quote, curb and site refusal reasons into player words: the
## cause and the next step. An unknown reason falls back to the caller's fallback so
## an internal sentence never reaches the player.
static func player_reason(text: String, fallback: String = "") -> String:
	var raw := text.strip_edges()
	if raw.is_empty():
		return fallback
	if raw.begins_with("The footprint is not a valid outline") or raw.begins_with("No building outline"):
		return "This design's outline is broken. Fix it in the Studio, then try again."
	if raw.begins_with("Shell "):
		return "This design's outline is broken. Fix it in the Studio, then try again."
	if raw.begins_with("Close the outer walls"):
		return "Close the outer walls first, then try again."
	if raw.begins_with("No blueprint selected"):
		return "Pick a design first."
	if raw.begins_with("Outside the district"):
		return "This spot is outside the district. Move it inside the map."
	if raw.begins_with("The target lot is no longer available") or raw.begins_with("The target lot has no outline"):
		return "This lot is no longer there. Pick a lot again."
	if raw.begins_with("The lot changed since") or raw.begins_with("The lot changed."):
		return "This lot changed. Pick the lot again and retry."
	if raw.begins_with("The lot or building changed") and raw.contains("Review"):
		return "The lot or building changed. Check the new price, then apply again."
	if raw.begins_with("The road changed since") or raw.begins_with("The road profile changed"):
		return "The road changed. Check the new price, then apply again."
	if raw.begins_with("The road changed.") or raw.contains("curb plan was prepared"):
		return "The road changed. Check the new price, then apply again."
	if raw.begins_with("Site too steep to build on"):
		return "The ground is too steep here. Pick a flatter spot or level the terrain."
	if raw.begins_with("Overlaps an existing building"):
		return "This overlaps another building. Move it, or remove the other building first."
	if raw.begins_with("Too close to an existing building"):
		return "This is too close to another building. Move it farther away."
	if raw.begins_with("Too close to a road") or raw.begins_with("Overlaps a road"):
		return "This building is too close to a road. Move it back from the street."
	if raw.begins_with("Overlaps a neighboring lot"):
		return "This overlaps a neighboring lot. Move it back onto your lot."
	if raw.begins_with("Buildings go inside a zoned community"):
		return "Buildings must be inside a community. Draw one in Community mode first."
	if raw.begins_with("This parcel does not allow a") or raw.begins_with("The building use does not match"):
		return "This lot's zone doesn't allow this building. Pick a lot in another zone."
	if raw.begins_with("The building is outside the redrawn lot") or raw.begins_with("The building is outside the target lot"):
		return "Part of this building is outside the lot. Move it onto the lot, or merge lots."
	if raw.begins_with("The building crosses the"):
		return "This building crosses the setback line. Move it back from the lot edge."
	if raw.begins_with("Site work leaves the lot"):
		return "The yard or driveway goes past the lot edge. Shrink it or move it inside the lot."
	if raw.begins_with("The site outline is not a valid closed shape"):
		return "The outline of the yard is not a valid closed shape. Redraw it without crossing lines."
	if raw.begins_with("The driveway outline is not a valid closed shape"):
		return "The driveway outline is not a valid closed shape. Redraw it without crossing lines."
	if raw.begins_with("The lot outline is not a valid closed shape"):
		return "This lot outline is not a valid closed shape. Redraw it without crossing lines."
	if raw.begins_with("The building is above the height limit") or raw.ends_with("height limit."):
		return "This building is taller than the lot allows. Lower it or pick another lot."
	if raw.begins_with("No road access") or raw.begins_with("No road frontage"):
		return "This lot has no road nearby. Pick a lot closer to a road."
	if raw.begins_with("The driveway cannot reach both") or raw.begins_with("The driveway does not connect") or raw.begins_with("The driveway does not reach"):
		return "The driveway doesn't reach the building and the road. Connect it, then try again."
	if raw.begins_with("The lot would be too small") or raw.begins_with("The lot would be smaller than"):
		return "This lot is too small for that building. Pick a smaller design or merge lots."
	if raw.begins_with("The garage does not face"):
		return "The garage doesn't face the street. Turn the building or pick another design."
	if raw.begins_with("The hardscape does not fit"):
		return "The yard or driveway doesn't fit inside the lot. Shrink it or make the lot bigger."
	if raw.begins_with("The driveway plan is"):
		return "The driveway couldn't be built here. Try another spot or redraw the lot."
	if raw.begins_with("The lot outline cannot be changed"):
		return "This lot outline can't be changed. Try another edit."
	if raw.begins_with("No road network is available"):
		return "There are no roads yet. Build a road first."
	if raw.begins_with("This road has no curb to cut"):
		return "This road has no curb here. Pick a street with a sidewalk."
	if raw.begins_with("This road has no sidewalk on that side"):
		return "This side of the road has no sidewalk. Pick the other side."
	if raw.begins_with("The driveway approach is parallel"):
		return "The driveway must leave the road at an angle. Turn it toward the lot."
	if raw.begins_with("The curb cut is too close to a junction"):
		return "The driveway is too close to a junction. Move it away from the corner."
	if raw.begins_with("The curb cut no longer fits") or raw.begins_with("The curb cut interval") or raw.begins_with("The curb plan interval"):
		return "The road changed and the driveway no longer fits. Redraw the driveway."
	if raw.begins_with("The driveway is narrower than"):
		return "The driveway is too narrow. Make it wider."
	if raw.begins_with("The driveway is wider than"):
		return "The driveway is too wide. Make it narrower."
	if raw.begins_with("The driveway approach is too oblique"):
		return "The driveway is at too sharp an angle. Turn it toward the lot."
	if raw.begins_with("The driveway must leave the road") or raw.begins_with("The driveway approach has no direction") or raw.begins_with("The road direction is not available"):
		return "The driveway couldn't be placed. Redraw it from the road to the lot."
	if raw.begins_with("The curb cut overlaps another driveway"):
		return "This driveway overlaps another driveway. Move it along the curb."
	if raw.begins_with("A curb plan with this id") or raw.begins_with("A curb plan with this"):
		return "A driveway already uses this spot. Try another spot."
	if raw.begins_with("Could not allocate a curb plan") or raw.begins_with("The curb plan is not a valid plan"):
		return "The driveway couldn't be created. Redraw it and try again."
	if raw.begins_with("The road for this driveway no longer exists"):
		return "This road is gone. Pick another street for the driveway."
	if raw.begins_with("The curb could not be cut"):
		return "The curb couldn't be cut. Pick another spot along the road."
	if raw.begins_with("No street data") or raw.begins_with("No usable curb") or raw.begins_with("The street snapshot has no curb") or raw.begins_with("The connection point is on the road side") or raw.begins_with("No driveway end reaches") or raw.begins_with("The curb is out of reach") or raw.begins_with("The curb apron is not usable") or raw.begins_with("The nearest curb") or raw.begins_with("The driveway end") or raw.begins_with("The apron "):
		return "The driveway doesn't reach the road cleanly. Redraw it from the building to the street."
	if raw.begins_with("The path needs") or raw.begins_with("The path could not") or raw.begins_with("The path folds"):
		return "The driveway path can't be drawn that way. Redraw it from the building to the street."
	if raw.begins_with("Not enough funds"):
		return "This costs more than you have. Pick a cheaper option or add funds."
	return fallback if not fallback.is_empty() else raw
