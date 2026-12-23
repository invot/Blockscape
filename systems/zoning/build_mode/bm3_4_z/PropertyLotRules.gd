class_name PropertyLotRules
extends RefCounted
## One lot, several structures (BM3.4, CR-094): who owns whom, and whether all of it
## fits. Pure like BuildingLotPolicy, which judges each structure; this class adds
## the rules between structures. No service, no price, no state. ParcelManager
## .evaluate_property() is the live entry that supplies the snapshots.
##
## A structure row: {id, primary_id, polygons, holes, use_tag, height_m, label,
## occupied, parcel_id, garage_dir, expected_revision, revision}. A property has one
## primary (empty primary_id). It alone is occupied; accessories depend on it.
## Every issue carries `structure`: the building it is about, or &"" for the lot.

const CODE_NEEDS_OWN_LOT := &"needs_own_lot"
const CODE_MISSING_PRIMARY := &"missing_primary"
const CODE_OTHER_LOT := &"other_lot"
const CODE_OVERLAPS_OWN_BUILDING := &"overlaps_own_building"
const CODE_INVALID_PROPERTY := &"invalid_property"
const CODE_ACCESSORY_TOO_LARGE := &"accessory_too_large"
const CODE_ACCESSORY_USE := &"accessory_use"

## Request keys on top of BuildingLotPolicy's.
const KEY_SITE_POLYGON := "site_polygon"         ## facade only
const KEY_REMOVING := "removing"                 ## ids the same Apply demolishes
const KEY_LIVE_IDS := "live_ids"                 ## buildings standing on the lot now
const KEY_STRICT_CONTAINMENT := "strict_containment"

## Accessories follow the lot's own rules unless these are supplied.
const RULE_ACCESSORY_SETBACK_M := "accessory_setback_m"
const RULE_ACCESSORY_MAX_HEIGHT_M := "accessory_max_height_m"

const _BLOCKING := BuildingLotPolicy.SEVERITY_BLOCKING
const _ADVISORY := BuildingLotPolicy.SEVERITY_ADVISORY

## Judged once for the whole lot, never per structure: a garage in the back yard
## needs no street of its own.
const _LOT_CODES: Array[StringName] = [
	BuildingLotPolicy.CODE_STALE_TARGET,
	BuildingLotPolicy.CODE_NO_SITE_ACCESS,
	BuildingLotPolicy.CODE_SITE_OUTSIDE_PARCEL,
	BuildingLotPolicy.CODE_DRIVEWAY_UNREACHABLE,
]
## Ground work can break these too. Reported for the lot when no structure did.
const _SHARED_CODES: Array[StringName] = [
	BuildingLotPolicy.CODE_OVERLAPS_ROAD,
	BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING,
	BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL,
	BuildingLotPolicy.CODE_OUTSIDE_DISTRICT,
	BuildingLotPolicy.CODE_GARAGE_ACCESS,
]


static func evaluate(
	structures: Array[Dictionary],
	site_polygon: PackedVector2Array,
	parcel: ZoneParcel,
	request: Dictionary = {}
) -> Dictionary:
	var issues := check_ownership(structures)
	_check_snapshot(structures, parcel, request, issues)

	var ids: Array[StringName] = []
	for id in _names(request.get(BuildingLotPolicy.KEY_IGNORE_IDS, [])):
		ids.append(id)
	for row in structures:
		ids.append(_id(row))
	for id in _names(request.get(KEY_REMOVING, [])):
		ids.append(id)
	var shared := request.duplicate()
	shared[BuildingLotPolicy.KEY_IGNORE_IDS] = ids

	var primary := _primary_of(structures)
	var every_piece: Array[PackedVector2Array] = []
	for row in structures:
		every_piece.append_array(_pieces(row))
		_check_structure(row, parcel, shared, issues)
	for index in structures.size():
		for other in index:
			_check_overlap(structures[index], structures[other], issues)
	if not primary.is_empty():
		for row in structures:
			if _is_accessory(row):
				_check_dependence(row, primary, issues)
	if not structures.is_empty() or site_polygon.size() > 0 or parcel == null:
		_check_lot(structures, every_piece, site_polygon, parcel, shared, issues)
	elif request.has(BuildingLotPolicy.KEY_EXPECTED_REVISION) and request.has(BuildingLotPolicy.KEY_PARCEL_REVISION):
		if int(request[BuildingLotPolicy.KEY_EXPECTED_REVISION]) != int(request[BuildingLotPolicy.KEY_PARCEL_REVISION]):
			_add(issues, BuildingLotPolicy.CODE_STALE_TARGET, _BLOCKING,
				"The lot changed since this proposal was made.", parcel.id, &"parcel", &"")

	var result := _split(issues, request)
	result["target"] = parcel.id if parcel != null else &""
	result["primary_id"] = _id(primary)
	var accessories: Array[StringName] = []
	var occupied: Array[StringName] = []
	for row in structures:
		if _is_accessory(row):
			accessories.append(_id(row))
		if not _is_accessory(row) or bool(row.get("occupied", false)):
			occupied.append(_id(row))
	result["accessory_ids"] = accessories
	result["occupied_ids"] = occupied
	return result


## The ownership rule alone. Needs only `id` and `primary_id`, so the registry and a
## load check can ask without any geometry. Empty means valid.
static func check_ownership(structures: Array[Dictionary]) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	var primary := _primary_of(structures)
	var seen: Dictionary = {}
	for row in structures:
		var id := _id(row)
		if id == &"" or seen.has(id):
			_add(issues, CODE_INVALID_PROPERTY, _BLOCKING, "A building on this lot has no usable id.", id, &"building", id)
			continue
		seen[id] = true
		if not _is_accessory(row):
			if id != _id(primary):
				_add(issues, CODE_NEEDS_OWN_LOT, _BLOCKING,
					"A lot has one main building. A separate home or business needs its own lot.", id, &"building", id)
			continue
		if primary.is_empty() or StringName(str(row.get("primary_id"))) != _id(primary):
			_add(issues, CODE_MISSING_PRIMARY, _BLOCKING,
				"The %s needs a main building on this lot. Remove it too, or keep the main building." % _label(row),
				id, &"building", id)
		if bool(row.get("occupied", false)):
			_add(issues, CODE_NEEDS_OWN_LOT, _BLOCKING,
				"A lot has one main building. A separate home or business needs its own lot.", id, &"building", id)
	return issues


## What goes when `id` goes: an accessory alone, a primary with all its accessories
## (accessories first). Restore in reverse, so the primary leads building_ids again.
static func removal_group(structures: Array[Dictionary], id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var known := false
	for row in structures:
		if _id(row) == id:
			known = true
		elif _is_accessory(row) and StringName(str(row.get("primary_id"))) == id:
			out.append(_id(row))
	if not known:
		return []
	out.append(id)
	return out


# --- checks -----------------------------------------------------------------


## The proposal must describe the lot as it stands now.
static func _check_snapshot(
	structures: Array[Dictionary], parcel: ZoneParcel, request: Dictionary, issues: Array[Dictionary]
) -> void:
	var listed: Dictionary = {}
	for row in structures:
		var id := _id(row)
		listed[id] = true
		if row.has("expected_revision") and row.has("revision"):
			var live := int(row["revision"])
			if live < 0:
				_add(issues, BuildingLotPolicy.CODE_STALE_TARGET, _BLOCKING,
					"The %s is no longer there." % _name(row), id, &"building", id)
			elif live != int(row["expected_revision"]):
				_add(issues, BuildingLotPolicy.CODE_STALE_TARGET, _BLOCKING,
					"The %s changed since this proposal was made." % _name(row), id, &"building", id)
		var home := StringName(str(row.get("parcel_id", "")))
		if parcel != null and home != &"" and home != parcel.id:
			_add(issues, CODE_OTHER_LOT, _BLOCKING, "The %s belongs to another lot." % _name(row), id, &"building", id)
	for id in _names(request.get(KEY_REMOVING, [])):
		listed[id] = true
	for id in _names(request.get(KEY_LIVE_IDS, [])):
		if not listed.has(id):
			_add(issues, BuildingLotPolicy.CODE_STALE_TARGET, _BLOCKING,
				"Another building was added to this lot since this proposal was made.", id, &"building", id)


## One structure against the lot, its neighbours and the roads, through the existing
## policy, so a lone house gets exactly the answers it always got.
static func _check_structure(
	row: Dictionary, parcel: ZoneParcel, shared: Dictionary, issues: Array[Dictionary]
) -> void:
	var accessory := _is_accessory(row)
	var request := shared.duplicate()
	for key in [
		BuildingLotPolicy.KEY_DRIVEWAY, BuildingLotPolicy.KEY_EXPECTED_REVISION,
		BuildingLotPolicy.KEY_PARCEL_REVISION, BuildingLotPolicy.KEY_GARAGE_DIR,
	]:
		request.erase(key)
	request[BuildingLotPolicy.KEY_USE_TAG] = StringName(str(row.get("use_tag", "")))
	request[BuildingLotPolicy.KEY_HEIGHT_M] = float(row.get("height_m", 0.0))
	if row.get("garage_dir") is Vector2:
		request[BuildingLotPolicy.KEY_GARAGE_DIR] = row["garage_dir"]
	var supplied: Variant = shared.get(BuildingLotPolicy.KEY_RULES)
	if accessory and supplied is Dictionary:
		var rules: Dictionary = (supplied as Dictionary).duplicate()
		if rules.has(RULE_ACCESSORY_SETBACK_M):
			rules[BuildingLotPolicy.RULE_SETBACK_M] = rules[RULE_ACCESSORY_SETBACK_M]
		if rules.has(RULE_ACCESSORY_MAX_HEIGHT_M):
			rules[BuildingLotPolicy.RULE_MAX_HEIGHT_M] = rules[RULE_ACCESSORY_MAX_HEIGHT_M]
		request[BuildingLotPolicy.KEY_RULES] = rules

	var id := _id(row)
	var pieces := _pieces(row)
	var strict := bool(shared.get(KEY_STRICT_CONTAINMENT, false))
	var outside := false
	if strict and parcel != null:
		for piece in pieces:
			if piece.size() >= 3 and not ParcelManager.contains_outline(parcel.get_polygon(), piece):
				outside = true
	for issue in BuildingLotPolicy.evaluate(pieces, PackedVector2Array(), parcel, request)["issues"]:
		var code: StringName = issue["code"]
		if _LOT_CODES.has(code):
			continue
		# A dependent building has no lot but this one, so leaving it is never a
		# matter of taste.
		if code == BuildingLotPolicy.CODE_OUTSIDE_PARCEL and (accessory or strict):
			outside = true
			continue
		issue["structure"] = id
		issues.append(issue)
	if outside:
		_add(issues, BuildingLotPolicy.CODE_OUTSIDE_PARCEL, _BLOCKING,
			"The %s is outside the lot." % _name(row), parcel.id, &"parcel", id)


static func _check_overlap(row: Dictionary, other: Dictionary, issues: Array[Dictionary]) -> void:
	if not _share_ground(row, other):
		return
	# Speak about the accessory: it is the one to move.
	var moving := row if _is_accessory(row) or not _is_accessory(other) else other
	var fixed := other if moving == row else row
	var advice := "Move it apart." if _is_accessory(fixed) else "Move it apart, or join it as a wing."
	_add(issues, CODE_OVERLAPS_OWN_BUILDING, _BLOCKING,
		"The %s overlaps the %s. %s" % [_name(moving), _name(fixed), advice],
		_id(fixed), &"building", _id(moving))


static func _check_dependence(row: Dictionary, primary: Dictionary, issues: Array[Dictionary]) -> void:
	var id := _id(row)
	if _ground_area(row) > _ground_area(primary) + BuildingLotPolicy.CONTAINMENT_AREA_TOLERANCE:
		_add(issues, CODE_ACCESSORY_TOO_LARGE, _ADVISORY,
			"The %s is larger than the main building." % _label(row), id, &"building", id)
	var use := str(row.get("use_tag", ""))
	var main_use := str(primary.get("use_tag", ""))
	if not use.is_empty() and not main_use.is_empty() and use != main_use:
		_add(issues, CODE_ACCESSORY_USE, _ADVISORY,
			"The %s has a different use from the main building." % _label(row), id, &"building", id)


## Access, ground work and the lot's own revision: once, for everything together.
static func _check_lot(
	structures: Array[Dictionary],
	pieces: Array[PackedVector2Array],
	site: PackedVector2Array,
	parcel: ZoneParcel,
	request: Dictionary,
	issues: Array[Dictionary]
) -> void:
	# The policy guesses the garage side from the ground work around one building.
	# With several buildings that guess means nothing; a row's garage_dir decides.
	var guess_garage := structures.size() == 1 or request.has(BuildingLotPolicy.KEY_GARAGE_DIR)
	for issue in BuildingLotPolicy.evaluate(pieces, site, parcel, request)["issues"]:
		var code: StringName = issue["code"]
		var keep := _LOT_CODES.has(code)
		if code == BuildingLotPolicy.CODE_INVALID_GEOMETRY:
			keep = issue["target_kind"] == &"site"
		elif _SHARED_CODES.has(code):
			keep = guess_garage or code != BuildingLotPolicy.CODE_GARAGE_ACCESS
			for known in issues:
				if known["code"] == code and known["target"] == issue["target"]:
					keep = false
		if keep:
			issue["structure"] = &""
			issues.append(issue)


# --- geometry ---------------------------------------------------------------


static func _share_ground(a: Dictionary, b: Dictionary) -> bool:
	var a_holes := _polygons(a.get("holes"))
	var b_holes := _polygons(b.get("holes"))
	for first in _pieces(a):
		for second in _pieces(b):
			if not _simple(first) or not _simple(second) or not ZoneGeom.overlaps(first, second):
				continue
			for part in _common(first, second):
				if _outside_holes(part, a_holes, b_holes) > BuildingLotPolicy.OVERLAP_AREA_EPSILON:
					return true
	return false


## Area of `part` on neither building's open ground. Holes of one building never
## overlap each other; holes of two buildings may, so their overlap counts once.
static func _outside_holes(
	part: PackedVector2Array, a_holes: Array[PackedVector2Array], b_holes: Array[PackedVector2Array]
) -> float:
	var left := ZoneGeom.area(part)
	for hole in a_holes:
		for open in _common(part, hole):
			left -= ZoneGeom.area(open)
	for hole in b_holes:
		for open in _common(part, hole):
			left -= ZoneGeom.area(open)
			for other in a_holes:
				for twice in _common(open, other):
					left += ZoneGeom.area(twice)
	return left


static func _common(a: PackedVector2Array, b: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	out.assign(Geometry2D.intersect_polygons(Geom2D.to_ccw(a), Geom2D.to_ccw(b)))
	return out


static func _ground_area(row: Dictionary) -> float:
	var total := 0.0
	for piece in _pieces(row):
		total += ZoneGeom.area(piece)
	for hole in _polygons(row.get("holes")):
		total -= ZoneGeom.area(hole)
	return total


static func _simple(polygon: PackedVector2Array) -> bool:
	return polygon.size() >= 3 and Geom2D.is_simple(polygon)


# --- rows -------------------------------------------------------------------


static func _id(row: Dictionary) -> StringName:
	return StringName(str(row.get("id", "")))


static func _is_accessory(row: Dictionary) -> bool:
	return not str(row.get("primary_id", "")).is_empty()


static func _primary_of(structures: Array[Dictionary]) -> Dictionary:
	for row in structures:
		if not _is_accessory(row):
			return row
	return {}


static func _label(row: Dictionary) -> String:
	var text := str(row.get("label", ""))
	return text if not text.is_empty() else "outbuilding"


static func _name(row: Dictionary) -> String:
	return _label(row) if _is_accessory(row) else "main building"


static func _pieces(row: Dictionary) -> Array[PackedVector2Array]:
	return _polygons(row.get("polygons"))


static func _polygons(value: Variant) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if value is Array:
		for entry in value as Array:
			if entry is PackedVector2Array:
				out.append(entry)
	return out


static func _names(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if value is Array:
		for entry in value as Array:
			out.append(StringName(str(entry)))
	return out


static func _add(
	issues: Array[Dictionary], code: StringName, severity: StringName, reason: String,
	target: StringName, target_kind: StringName, structure: StringName
) -> void:
	var issue := BuildingLotPolicy.make_issue(code, severity, reason, target, target_kind)
	issue["structure"] = structure
	issues.append(issue)


## The result keys of BuildingLotPolicy.evaluate().
static func _split(issues: Array[Dictionary], request: Dictionary) -> Dictionary:
	var acknowledged := _names(request.get(BuildingLotPolicy.KEY_ACKNOWLEDGED, []))
	var blocking: Array[Dictionary] = []
	var advisory: Array[Dictionary] = []
	var unacknowledged: Array[Dictionary] = []
	var codes: Array[StringName] = []
	for issue in issues:
		codes.append(issue["code"])
		if issue["severity"] == _BLOCKING:
			blocking.append(issue)
			continue
		advisory.append(issue)
		if not acknowledged.has(issue["code"]):
			unacknowledged.append(issue)
	return {
		"ok": blocking.is_empty(),
		"can_apply": blocking.is_empty() and unacknowledged.is_empty(),
		"strict_eligible": issues.is_empty(),
		"issues": issues,
		"blocking": blocking,
		"advisory": advisory,
		"unacknowledged": unacknowledged,
		"codes": codes,
	}
