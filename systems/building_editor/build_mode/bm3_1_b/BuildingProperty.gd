class_name BuildingProperty
extends RefCounted
## One lot with a main building and its garage, shed or studio: one quote, one command
## and one way to demolish it (CR-094, BM3.5 interface 3). A lot with a single building
## goes through LiveLotQuote and ApplyLotEditCommand exactly as before.
##
## A request is today's lot request, or {"parts": [request, ...]} with the main building
## first. A part may add:
##   primary_id  the standing main building a new accessory belongs to. A new part
##               behind the first one belongs to the first by itself.
##   label       the word in reasons, "garage" or "shed"
##   remove      true: demolish `building_id`
## Shared keys (registry, parcels, terrain, rules, roads, road_service, parcel_id,
## acknowledged, acknowledged_revision, expected_parcel_revision) may stand beside "parts".
## Moving a main building takes its accessories along, named or not.
##
## The quote has LiveLotQuote's keys, summed over the parts, and `parts`: one row
## {id, primary_id, label, remove, blueprint, transform, footprint, charge_cents, quote}
## per part, for a ghost that draws them all.

const PlatformGrade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")
const PlatformGroundBack := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGroundBack.gd")
const SHARED: Array[String] = [
	"registry", "parcels", "terrain", "rules", "roads", "road_service", "parcel_id",
]
const SUMS: Array[String] = [
	"construction_cents", "site_cents", "grading_cents", "demolition_cents",
	"site_delta_cents", "charge_cents", "total_cents", "estimated_cents", "retained_cents",
]
const CODE_OCCUPIED := &"occupied"
const TEXT_OCCUPIED := "Select this lot and choose Edit, or use a vacant lot."
const TEXT_GONE := "A building on this lot is no longer there."
const TEXT_STAYS := "The %s stays on its own lot. Move the main building to take it along."
const TEXT_NOTHING := "Nothing changed. Edit the building or the lot first."

static var _yards: Dictionary = {} ## design signature -> open ground inside it, plan space


static func quote(request: Dictionary) -> Dictionary:
	var parts := parts_of(request)
	if _is_single(parts):
		var alone := LiveLotQuote.compute(_single(request, parts))
		var only: Array[Dictionary] = [_summary(parts[0], alone, &"", "")]
		alone["parts"] = only
		return alone
	return _quote_all(request, parts)


static func command(request: Dictionary) -> EditorCommand:
	var parts := parts_of(request)
	if _is_single(parts):
		return ApplyLotEditCommand.prepare(_single(request, parts))
	var approved := _quote_all(request, parts)
	# The quotes the player accepted, all measured on untouched ground. Every part is
	# built from these, so a garage does not climb onto the pad its house just levelled.
	var state := {"parts": approved["parts"]}
	var requote := func() -> Dictionary:
		var fresh := _quote_all(request, parts)
		state["parts"] = fresh["parts"]
		if bool(fresh["is_noop"]):
			fresh["can_apply"] = false
			fresh["reason"] = TEXT_NOTHING
		return fresh
	var stages: Array[Callable] = []
	for index in _build_order(parts):
		if index < (approved["parts"] as Array).size() \
				and bool((approved["parts"][index]["quote"] as Dictionary).get("is_noop", false)):
			continue
		stages.append(_stage.bind(parts, index, state))
		var gone := _registry(parts[index]).get_instance(_building(parts[index])) if bool(parts[index].get("remove", false)) else null
		if gone != null and not PlatformGrade.record_of(gone.blueprint).is_empty():
			stages.append(_ground_stage.bind(gone))
	return PropertyTransaction.create(_title(parts), approved, requote, stages)


## The buildings of the parts that leave their place.
static func _moving(parts: Array[Dictionary]) -> Array[StringName]:
	var out: Array[StringName] = []
	for part in parts:
		if bool(part.get("remove", false)) or LiveLotQuote.kind_of(part) == LiveLotQuote.KIND_RELOCATE:
			out.append(_building(part))
	return out


## Everything that goes when `instance` goes: a main building takes its garage and shed
## along in one undo step, an accessory goes alone.
static func demolish(registry: BuildingRegistry, instance: BuildingInstance) -> EditorCommand:
	if registry == null or instance == null:
		return DemolishBuildingCommand.new(registry, instance)
	var going: Array[BuildingInstance] = []
	if instance.primary_id == &"":
		going.append_array(registry.get_accessories(instance.id))
	going.append(instance)
	var stages: Array[Callable] = []
	for member in going:
		stages.append(_demolish_stage.bind(registry, member))
		if not PlatformGrade.record_of(member.blueprint).is_empty():
			stages.append(_ground_stage.bind(member))
	if stages.size() == 1:
		return DemolishBuildingCommand.new(registry, instance)
	var name := instance.blueprint.name if instance.blueprint != null else "building"
	return PropertyTransaction.create("Bulldoze %s" % name, {}, Callable(), stages)


## The request that copies a whole property: `request` builds the new main building
## (kind new, with anchor and rotation), `source` is the one it copies. Its accessories
## follow at the same distance and angle, each with a new id.
static func copy_request(request: Dictionary, source: BuildingInstance) -> Dictionary:
	var registry := _registry(request)
	if registry == null or source == null or source.primary_id != &"":
		return request
	var accessories := registry.get_accessories(source.id)
	if accessories.is_empty():
		return request
	var main := request.duplicate()
	var anchor: Vector2 = main.get("anchor", Vector2.ZERO)
	var rotation := float(main.get("rotation", 0.0))
	if bool(main.get("snap", true)):
		anchor = GridManager.snap_position(anchor)
		rotation = GridManager.snap_angle(rotation)
	main.merge({"anchor": anchor, "rotation": rotation, "snap": false}, true)
	var delta := Transform3D(Basis(Vector3.UP, rotation), Vector3(anchor.x, 0.0, anchor.y)) \
		* source.transform.affine_inverse()
	var parts: Array[Dictionary] = [main]
	for member in accessories:
		var at := delta * member.transform
		var part := {
			"kind": LiveLotQuote.KIND_NEW, "blueprint": member.blueprint, "snap": false,
			"anchor": Vector2(at.origin.x, at.origin.z), "rotation": at.basis.get_euler().y,
			"label": label_of(member.blueprint),
		}
		for key in SHARED:
			if main.has(key):
				part[key] = main[key]
		parts.append(part)
	var out := {"parts": parts}
	for key in ["acknowledged", "acknowledged_revision", "expected_parcel_revision"]:
		if main.has(key):
			out[key] = main[key]
			main.erase(key)
	return out


## What to call a detached building in a sentence, read from its name.
static func label_of(blueprint: BuildingBlueprint) -> String:
	if blueprint != null:
		for word: String in ["garage", "shed", "studio", "barn", "workshop", "greenhouse"]:
			if blueprint.name.containsn(word):
				return word
	return "outbuilding"


## The request as parts, main building first, with the shared keys filled in and the
## accessories a moving main building takes along.
static func parts_of(request: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var named: Dictionary = {}
	var listed: Variant = request.get("parts", null)
	for raw: Variant in (listed as Array if listed is Array else [request]):
		if not raw is Dictionary:
			continue
		var part: Dictionary = (raw as Dictionary).duplicate()
		if listed is Array:
			for key in SHARED:
				if request.has(key) and not part.has(key):
					part[key] = request[key]
		out.append(part)
		named[_building(part)] = true
	var registry := _registry(request if not listed is Array or out.is_empty() else out[0])
	if registry == null:
		return out
	for part: Dictionary in out.duplicate():
		if bool(part.get("remove", false)) or LiveLotQuote.kind_of(part) != LiveLotQuote.KIND_RELOCATE:
			continue
		var main := registry.get_instance(_building(part))
		if main == null or not part.get("transform") is Transform3D:
			continue
		if not part.has("from_parcel_id"):
			part["from_parcel_id"] = main.parcel_id
		var delta: Transform3D = (part["transform"] as Transform3D) * main.transform.affine_inverse()
		for member in registry.get_accessories(main.id):
			if named.has(member.id):
				continue
			named[member.id] = true
			var along := part.duplicate()
			# A design given for the house is not the garage's.
			for key in ["blueprint", "boundary", "site_plan", "driveway", "expected_building_revision", "label"]:
				along.erase(key)
			along.merge({
				"building_id": member.id, "transform": delta * member.transform,
				"from_parcel_id": member.parcel_id, "kind": LiveLotQuote.KIND_RELOCATE,
			}, true)
			out.append(along)
	return out


## The streets around an outline as the placer reads them. Null means "no snapshot": a
## district without roads is not warned about access.
static func _roads_near(service: Object, outline: PackedVector2Array) -> Variant:
	if not is_instance_valid(service) or not service.has_method("query_edges_in_rect"):
		return null
	var area := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		area = area.expand(point)
	var edges: Variant = service.call("query_edges_in_rect", area.grow(BuildingPlacer.ROAD_QUERY_MARGIN))
	if not edges is Array:
		return null
	if (edges as Array).is_empty() and service.has_method("get_segments"):
		var all: Variant = service.call("get_segments")
		if all is Array and (all as Array).is_empty():
			return null
	return edges


# --- one quote for all parts ---------------------------------------------------


static func _quote_all(request: Dictionary, parts: Array[Dictionary]) -> Dictionary:
	var out := LiveLotQuote.blank()
	var rows_out: Array[Dictionary] = []
	out["parts"] = rows_out
	if parts.is_empty():
		return _refuse(out, LiveLotQuote.REASON_NO_BLUEPRINT, "No blueprint selected.")
	var registry := _registry(parts[0])
	var parcels: Object = parts[0].get("parcels", null)
	if parcels == null:
		parcels = ServiceLocator.get_service(&"parcels")
	if registry == null:
		return _refuse(out, LiveLotQuote.REASON_NO_BUILDING, TEXT_GONE)

	var family := _family(registry, parts)
	var issues: Array[Dictionary] = []
	var structures: Array[Dictionary] = []
	var removing: Array[StringName] = []
	var ignored: Array[StringName] = []
	var replaced: Array[BuildingInstance] = []
	var grounds: Array[PackedVector2Array] = []
	var items: Dictionary = {}
	var stamps := PackedStringArray(["property_issue_v1"])
	var prices := PackedStringArray()
	var stale := false
	var boundary_ok := true
	var noop := true
	var listed: Dictionary = {}

	for index in parts.size():
		var part := parts[index]
		var id := _building(part)
		var standing := registry.get_instance(id) if id != &"" else null
		if bool(part.get("remove", false)):
			if standing == null:
				return _refuse(out, LiveLotQuote.REASON_NO_BUILDING, TEXT_GONE)
			removing.append(id)
			listed[id] = true
			noop = false
			stamps.append("remove %s %d" % [id, standing.revision])
			rows_out.append(_summary(part, {}, standing.primary_id, _label(part, standing.blueprint)))
			continue
		var asked := part.duplicate()
		asked["property_part"] = true
		asked["property_ids"] = family
		# What moves along or is taken away is no neighbour whose ground has to stay.
		asked["property_moving"] = _moving(parts)
		var one := LiveLotQuote.compute(asked)
		if not bool(one["ok"]) and (one["blocking"] as Array).is_empty():
			return _refuse(out, one["reason_id"], one["reason"])
		var row_id := id if id != &"" else StringName("new_%d" % index)
		listed[row_id] = true
		var primary := standing.primary_id if standing != null else StringName(str(part.get("primary_id", "")))
		if standing == null and primary == &"" and index > 0:
			primary = structures[0]["id"] if not structures.is_empty() else &""
		var design: BuildingBlueprint = part.get("blueprint") if part.get("blueprint") is BuildingBlueprint \
			else (standing.blueprint if standing != null else null)
		var label := _label(part, design)
		if standing != null and primary != &"" and one["kind"] == LiveLotQuote.KIND_RELOCATE \
				and StringName(str(part.get("parcel_id", standing.parcel_id))) != standing.parcel_id \
				and not _moves(parts, primary):
			issues.append(_issue(PropertyLotRules.CODE_OTHER_LOT, TEXT_STAYS % label, row_id))
		var row := _structure(row_id, primary, design, one["transform"], one["footprint"], label)
		row["parcel_id"] = StringName(str(part.get("parcel_id", standing.parcel_id if standing != null else &"")))
		if int(part.get("expected_building_revision", -1)) >= 0:
			row["expected_revision"] = int(part["expected_building_revision"])
		structures.append(row)
		grounds.append_array(BuildingPlacer.world_site_polygons(design, one["transform"]))
		for issue: Dictionary in one["issues"]:
			issue["structure"] = row_id
			issues.append(issue)
		for key in SUMS:
			out[key] = int(out[key]) + int(one[key])
		for item: Dictionary in one["items"]:
			var name := "%s|%s" % [item["id"], item["label"]]
			if items.has(name):
				items[name]["cents"] = int(items[name]["cents"]) + int(item["cents"])
			else:
				items[name] = item.duplicate()
		for blocker: BuildingInstance in one["replaced"]:
			if not replaced.has(blocker):
				replaced.append(blocker)
				ignored.append(blocker.id)
		stamps.append(str(one["issue_revision"]))
		prices.append(str(one["revision"]))
		stale = stale or bool(one["stale"])
		noop = noop and bool(one["is_noop"])
		var boundary: Dictionary = one["boundary"]
		if not boundary.is_empty():
			boundary_ok = boundary_ok and bool(boundary.get("ok", true)) and bool(boundary.get("can_apply", true))
			out["boundary"] = boundary
		rows_out.append(_summary(part, one, primary, label))

	var lead := _first_kept(parts, rows_out)
	if not lead.is_empty():
		for key in ["kind", "building_id", "blueprint_id", "building_revision", "parcel_revision",
				"lot_revision", "footprint", "transform", "target_y", "site", "parcel_id", "site_stale",
				"site_code", "site_reason"]:
			out[key] = lead[key]
	var lot_id := StringName(str(out["parcel_id"]))
	if lot_id == &"":
		lot_id = _lot_of(parts, registry, parcels, structures)
		out["parcel_id"] = lot_id
	for id in family:
		var member := registry.get_instance(id)
		if member == null or listed.has(id) or member.blueprint == null:
			continue
		var row := _structure(id, member.primary_id, member.blueprint, member.transform,
			member.get_footprint_world(), label_of(member.blueprint))
		row["parcel_id"] = member.parcel_id
		structures.append(row)
		grounds.append_array(BuildingPlacer.world_site_polygons(member.blueprint, member.transform))
		stamps.append("%s %d" % [id, member.revision])
	var ordered: Array[Dictionary] = []
	for accessory: bool in [false, true]:
		for row in structures:
			if (row["primary_id"] != &"") == accessory:
				ordered.append(row)
	var policy := _fit(request, parts[0], parcels, registry, lot_id, ordered, removing, ignored, grounds, family)
	out["policy"] = policy
	for issue in LiveLotQuote.authored_site_issues(policy.get("issues", [])):
		issues.append(issue)
	_settle(out, request, issues, stamps, prices, items, stale, boundary_ok, noop)
	out["replaced"] = replaced
	return out


## BM3.4 judges everything the lot will hold after Apply, once.
static func _fit(
	request: Dictionary, first: Dictionary, parcels: Object, registry: BuildingRegistry, lot_id: StringName,
	structures: Array[Dictionary], removing: Array[StringName], ignored: Array[StringName],
	grounds: Array[PackedVector2Array], family: Array[StringName]
) -> Dictionary:
	if parcels == null or not parcels.has_method("evaluate_property"):
		return {}
	var refusal: Array[Dictionary] = []
	if parcels is ParcelManager and (parcels as ParcelManager).enforce_communities:
		var lots := parcels as ParcelManager
		var lot := lots.get_parcel(lot_id)
		if lot == null:
			refusal.append(_issue(BuildingLotPolicy.CODE_STALE_TARGET, "Choose a vacant lot inside a community.", lot_id))
		elif not lots.accepts_site(lot):
			refusal.append(_issue(&"community", "The lot must be inside one community.", lot_id))
		else:
			# A lot that holds somebody else is not a vacant lot. A lot that holds this
			# property and one building more has changed, and the policy says so.
			var own := false
			var foreign := false
			for id in lot.building_ids:
				own = own or family.has(id)
				foreign = foreign or (registry.has(id) and not family.has(id) and not ignored.has(id))
			if foreign and not own:
				refusal.append(_issue(CODE_OCCUPIED, TEXT_OCCUPIED, lot_id))
	if not refusal.is_empty():
		return {"ok": false, "can_apply": false, "issues": refusal}
	var asked := {
		PropertyLotRules.KEY_REMOVING: removing + ignored,
		BuildingLotPolicy.KEY_IGNORE_IDS: ignored,
	}
	var site := BuildingPlacer.combined_site_polygon(grounds)
	if site.size() >= 3:
		asked[PropertyLotRules.KEY_SITE_POLYGON] = site
	for key in ["rules", "roads", "driveway"]:
		if first.has(key):
			asked[key] = first[key]
	if first.get("road_service") is Object and not asked.has("roads") and not structures.is_empty():
		var roads: Variant = _roads_near(first["road_service"], structures[0]["polygons"][0])
		if roads != null:
			asked["roads"] = roads
	var expected := int(request.get("expected_parcel_revision", first.get("expected_parcel_revision", -1)))
	if expected >= 0:
		asked[BuildingLotPolicy.KEY_EXPECTED_REVISION] = expected
	return parcels.call("evaluate_property", lot_id, structures, asked)


## Fill in the verdict the way LiveLotQuote.compute() does for one building.
static func _settle(
	out: Dictionary, request: Dictionary, issues: Array[Dictionary], stamps: PackedStringArray,
	prices: PackedStringArray, items: Dictionary, stale: bool, boundary_ok: bool, noop: bool
) -> void:
	var blocking: Array[Dictionary] = []
	var advisory: Array[Dictionary] = []
	var codes: Array[StringName] = []
	for issue in issues:
		var code := StringName(str(issue.get("code", "")))
		codes.append(code)
		stamps.append("%s|%s|%s|%s" % [code, issue.get("severity"), issue.get("target"), issue.get("structure", &"")])
		if code == BuildingLotPolicy.CODE_STALE_TARGET:
			stale = true
		if StringName(str(issue.get("severity", ""))) == LiveLotQuote.SEVERITY_BLOCKING:
			blocking.append(issue)
		else:
			advisory.append(issue)
	var issue_revision := "\n".join(stamps).hash()
	var source := request if request.has("acknowledged") or not request.get("parts") is Array \
		or (request["parts"] as Array).is_empty() else request["parts"][0] as Dictionary
	var effective: Array[StringName] = []
	if int(source.get("acknowledged_revision", -1)) == issue_revision:
		effective = LiveLotQuote.string_name_array(source.get("acknowledged", []))
	var unacknowledged: Array[Dictionary] = []
	for issue in advisory:
		if not effective.has(issue["code"]):
			unacknowledged.append(issue)
	var charge := int(out["charge_cents"])
	var accepted := PackedStringArray()
	for code in effective:
		accepted.append(String(code))
	accepted.sort()
	var rows: Array[Dictionary] = []
	rows.assign(items.values())
	var site_stale := bool(out["site_stale"])
	out["items"] = rows
	out["issues"] = issues
	out["codes"] = codes
	out["blocking"] = blocking
	out["advisory"] = advisory
	out["unacknowledged"] = unacknowledged
	out["acknowledged"] = effective
	out["ok"] = blocking.is_empty()
	out["can_apply"] = blocking.is_empty() and unacknowledged.is_empty() and boundary_ok and not stale
	out["stale"] = stale
	out["is_noop"] = noop and not stale
	out["affordable"] = EconomyManager.can_afford(charge)
	out["issue_revision"] = issue_revision
	out["revision"] = ("property_quote_v1\n%d\n%d\n%s\n%s" % [
		issue_revision, charge, "\n".join(prices), "\n".join(accepted)]).hash()
	if not blocking.is_empty():
		out["reason_id"] = blocking[0]["code"]
		out["reason"] = str(blocking[0].get("reason", ""))
	elif not unacknowledged.is_empty():
		out["reason_id"] = unacknowledged[0]["code"]
		out["reason"] = str(unacknowledged[0].get("reason", ""))
	elif not boundary_ok:
		out["reason_id"] = LiveLotQuote.REASON_BOUNDARY
		out["reason"] = LiveLotQuote.first_reason(
			(out["boundary"] as Dictionary).get("issues", []), "The lot outline cannot be changed.")
	elif stale:
		out["reason_id"] = LiveLotQuote.CODE_SITE_STALE if site_stale else BuildingLotPolicy.CODE_STALE_TARGET
		out["reason"] = "The road changed since this curb plan was prepared. Review the quote and apply again." \
			if site_stale else "The lot or building changed. Review the quote and apply again."


# --- parts ---------------------------------------------------------------------


static func _is_single(parts: Array[Dictionary]) -> bool:
	if parts.size() != 1:
		return false
	var part := parts[0]
	if bool(part.get("remove", false)) or not str(part.get("primary_id", "")).is_empty():
		return false
	var registry := _registry(part)
	return registry == null or registry.get_property(_building(part)).size() < 2


## The request for a lone building, exactly as the caller wrote it when it could.
static func _single(request: Dictionary, parts: Array[Dictionary]) -> Dictionary:
	if not request.has("parts"):
		return request
	var part := parts[0]
	for key in ["acknowledged", "acknowledged_revision", "expected_parcel_revision"]:
		if request.has(key):
			part[key] = request[key]
	return part


## Main building first, what is demolished last, a demolished main building at the end.
static func _build_order(parts: Array[Dictionary]) -> Array[int]:
	var keep: Array[int] = []
	var gone: Array[int] = []
	var last: Array[int] = []
	for index in parts.size():
		if not bool(parts[index].get("remove", false)):
			keep.append(index)
			continue
		var registry := _registry(parts[index])
		var standing := registry.get_instance(_building(parts[index])) if registry != null else null
		if standing != null and standing.primary_id == &"":
			last.append(index)
		else:
			gone.append(index)
	return keep + gone + last


static func _stage(done: Array[EditorCommand], parts: Array[Dictionary], index: int, state: Dictionary) -> EditorCommand:
	var part := parts[index]
	var registry := _registry(part)
	if bool(part.get("remove", false)):
		return DemolishBuildingCommand.new(registry, registry.get_instance(_building(part)))
	var request := part.duplicate()
	request["staged_quote"] = state["parts"][index]["quote"]
	if LiveLotQuote.kind_of(part) == LiveLotQuote.KIND_NEW and index > 0 \
			and str(part.get("primary_id", "")).is_empty():
		var main := _building(parts[0])
		if main == &"" and not done.is_empty() and done[0] is ApplyLotEditCommand:
			main = (done[0] as ApplyLotEditCommand).get_building_id()
		if main == &"":
			return null
		request["primary_id"] = main
	return ApplyLotEditCommand.prepare(request)


static func _demolish_stage(
	_done: Array[EditorCommand], registry: BuildingRegistry, instance: BuildingInstance
) -> EditorCommand:
	return DemolishBuildingCommand.new(registry, instance)


## The lawn that lay where its porch or deck was.
static func _ground_stage(_done: Array[EditorCommand], instance: BuildingInstance) -> EditorCommand:
	return PlatformGroundBack.after(instance)


static func _title(parts: Array[Dictionary]) -> String:
	for part in parts:
		if bool(part.get("remove", false)):
			continue
		match LiveLotQuote.kind_of(part):
			LiveLotQuote.KIND_NEW:
				return "Build on lot"
			LiveLotQuote.KIND_RELOCATE:
				return "Relocate building"
		return "Revise building on lot"
	return "Bulldoze building"


## Every building that already belongs to the property the parts are about.
static func _family(registry: BuildingRegistry, parts: Array[Dictionary]) -> Array[StringName]:
	var out: Array[StringName] = []
	for part in parts:
		for id: StringName in [_building(part), StringName(str(part.get("primary_id", "")))]:
			for member in registry.get_property(id):
				if not out.has(member.id):
					out.append(member.id)
	return out


static func _moves(parts: Array[Dictionary], id: StringName) -> bool:
	for part in parts:
		if _building(part) == id and LiveLotQuote.kind_of(part) == LiveLotQuote.KIND_RELOCATE:
			return true
	return false


static func _first_kept(parts: Array[Dictionary], rows: Array[Dictionary]) -> Dictionary:
	for index in parts.size():
		if not bool(parts[index].get("remove", false)):
			return rows[index]["quote"]
	return {}


static func _lot_of(
	parts: Array[Dictionary], registry: BuildingRegistry, parcels: Object, structures: Array[Dictionary]
) -> StringName:
	for part in parts:
		var named := StringName(str(part.get("parcel_id", "")))
		if named != &"":
			return named
		var standing := registry.get_instance(_building(part))
		if standing != null and standing.parcel_id != &"":
			return standing.parcel_id
	if parcels != null and parcels.has_method("parcel_at") and not structures.is_empty():
		var outline: PackedVector2Array = structures[0]["polygons"][0]
		var found: Variant = parcels.call("parcel_at", ZoneGeom.bounds(outline).get_center())
		if found is ZoneParcel:
			return (found as ZoneParcel).id
	return &""


static func _summary(part: Dictionary, one: Dictionary, primary: StringName, label: String) -> Dictionary:
	return {
		"id": _building(part),
		"primary_id": primary,
		"label": label,
		"remove": bool(part.get("remove", false)),
		"blueprint": part.get("blueprint", null),
		"transform": one.get("transform", Transform3D.IDENTITY),
		"footprint": one.get("footprint", PackedVector2Array()),
		"charge_cents": int(one.get("charge_cents", 0)),
		"quote": one,
	}


# --- a building as BM3.4 reads it ------------------------------------------------


static func _structure(
	id: StringName, primary: StringName, blueprint: BuildingBlueprint, at: Transform3D,
	outline: PackedVector2Array, label: String
) -> Dictionary:
	var polygons: Array[PackedVector2Array] = [outline]
	var row := {"id": id, "primary_id": primary, "polygons": polygons, "label": label}
	if blueprint == null:
		return row
	row["use_tag"] = blueprint.use_tag
	row["height_m"] = blueprint.total_height()
	var centre := blueprint.footprint_centroid()
	var holes: Array[PackedVector2Array] = []
	for yard in _yards_of(blueprint):
		var hole := PackedVector2Array()
		for point in yard:
			var turned := at.basis * Vector3(point.x - centre.x, 0.0, point.y - centre.y)
			hole.append(Vector2(at.origin.x + turned.x, at.origin.z + turned.z))
		holes.append(hole)
	if not holes.is_empty():
		row["holes"] = holes
	var garage := LotAccessOrientation.garage_info(blueprint)
	if bool(garage["has_garage"]):
		var dir: Vector2 = garage["dir"]
		var facing := at.basis * Vector3(dir.x, 0.0, dir.y)
		row["garage_dir"] = Vector2(facing.x, facing.z)
	return row


## Open ground a block design encloses, as plan rectangles that do not overlap. Ground
## under an upper floor is not open.
static func _yards_of(blueprint: BuildingBlueprint) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if blueprint.blocks.is_empty():
		return out
	var key := blueprint.get_signature()
	if _yards.has(key):
		return _yards[key]
	var plan := BlockPlan.from_dict(blueprint.blocks)
	if plan != null:
		var built := plan.columns()
		var area := Rect2i()
		for column: Vector2i in built:
			area = Rect2i(column, Vector2i.ONE) if area.size == Vector2i.ZERO else area.expand(column).expand(column + Vector2i.ONE)
		area = area.grow(1)
		var outside := {area.position: true}
		var open: Array[Vector2i] = [area.position]
		while not open.is_empty():
			var at: Vector2i = open.pop_back()
			for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var next := at + step
				if area.has_point(next) and not outside.has(next) and not built.has(next):
					outside[next] = true
					open.append(next)
		for x in range(area.position.x, area.end.x):
			for z in range(area.position.y, area.end.y):
				if not built.has(Vector2i(x, z)) and not outside.has(Vector2i(x, z)):
					out.append(ZoneGeom.rect_polygon(plan.rect_of(x, z)))
	if _yards.size() > 64:
		_yards.clear()
	_yards[key] = out
	return out


static func _label(part: Dictionary, blueprint: BuildingBlueprint) -> String:
	var text := str(part.get("label", ""))
	return text if not text.is_empty() else label_of(blueprint)


static func _issue(code: StringName, reason: String, target: StringName) -> Dictionary:
	return {
		"code": code, "severity": LiveLotQuote.SEVERITY_BLOCKING, "reason": reason,
		"target": target, "structure": target,
	}


static func _refuse(out: Dictionary, reason_id: StringName, reason: String) -> Dictionary:
	var issue := _issue(reason_id, reason, &"")
	var issues: Array[Dictionary] = [issue]
	out["ok"] = false
	out["can_apply"] = false
	out["reason_id"] = reason_id
	out["reason"] = reason
	out["issues"] = issues
	out["blocking"] = issues
	return out


static func _building(part: Dictionary) -> StringName:
	return StringName(str(part.get("building_id", "")))


static func _registry(request: Dictionary) -> BuildingRegistry:
	var value: Variant = request.get("registry", null)
	if value is BuildingRegistry:
		return value
	return ServiceLocator.get_service(&"buildings") as BuildingRegistry
