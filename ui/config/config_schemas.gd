class_name ConfigSchemas
extends RefCounted
## The one schema source for the one modal (skill 07 §5-6).
##
## A schema is plain data:
##   {"id": StringName, "title": String, "description": String,
##    "fields": [{"id", "kind" &"chips"|&"slider"|&"range", "label", ...}]}
## Tools, inspector actions and policy cards all hand one of these to the same
## ConfigSheet, so a new feature is a schema entry and never a new modal.
##
## Values are 0.1 placeholders where the owning lane has no system yet (Finances,
## HOA rules); P5.2/P4.x replace the values, not the sheet.

## The road-profile chips come from the live library through WorldRead's catalogue
## ([{"id", "label"}]: the built-ins first, then user-authored profiles). ui/ keeps
## no id list of its own, so a renamed or custom profile shows the library's real
## display_name with no second table to drift (CR-013 asks RoadService for the list).
##
## A selected profile missing from the catalogue is prepended rather than dropped, so
## a used profile always has a chip. With no catalogue at all the sheet has no profile
## chips, because there is genuinely nothing to choose from; `for_id` passes whatever
## catalogue its caller has, and none when it has no library.
static func road_profile(profile: StringName = &"", catalog: Array = []) -> Dictionary:
	var ids: Array[StringName] = []
	var labels: Dictionary = {}
	for entry in catalog:
		var id := StringName(str((entry as Dictionary).get("id", "")))
		var label := String((entry as Dictionary).get("label", "")).strip_edges()
		if id == &"" or ids.has(id):
			continue
		ids.append(id)
		if not label.is_empty():
			labels[id] = label
	if profile != &"" and not ids.has(profile):
		ids.push_front(profile)
	var options: Array = []
	for id in ids:
		options.append({"id": id, "label": str(labels.get(id, _title_case(id)))})
	var selected: StringName = profile if ids.has(profile) else (ids[0] if not ids.is_empty() else &"")
	var fields: Array = []
	if not options.is_empty():
		fields.append(_chips(&"profile", "Profile", options, false, [selected]))
	fields.append(_slider(&"lane_width", "Lane width", 2.5, 4.0, 0.25, 3.0, "m"))
	fields.append(_range(&"parking", "Parking band", 0.0, 6.0, 0.5, 2.0, 4.0, "m"))
	return _sheet(&"road_profile", "Road profile", "Lanes, parking and median", fields)


## type_ids comes from BuildingRegistry.get_types(); the stock four are only a
## fallback for an empty district, never a second source of truth.
static func buildings(type_ids: Array = []) -> Dictionary:
	var options: Array = []
	for type_id in type_ids:
		var id := StringName(str(type_id))
		if id == &"" or _has_option(options, id):
			continue
		options.append({"id": id, "label": _title_case(id), "icon": _building_icon(id)})
	if options.is_empty():
		options = [
			{"id": &"house", "label": "House", "icon": &"ti-home"},
			{"id": &"duplex", "label": "Duplex", "icon": &"ti-home-2"},
			{"id": &"apartment", "label": "Apartment", "icon": &"ti-building"},
			{"id": &"shop", "label": "Shop", "icon": &"ti-building-store"},
		]
	return _sheet(&"buildings", "Buildings", "Footprints, floors and style", [
		_chips(&"kind", "Building type", options, false, [StringName(str(options[0]["id"]))]),
		_slider(&"floors", "Floors", 1.0, 12.0, 1.0, 2.0, ""),
		_range(&"footprint", "Footprint depth", 6.0, 24.0, 1.0, 10.0, 18.0, "m"),
	])


static func lot_tools() -> Dictionary:
	return _sheet(&"lots", "Lot rules", "Subdivide, merge and rezone parcels", [
		_chips(
			&"lot_action",
			"Action",
			[
				{"id": &"subdivide", "label": "Subdivide", "icon": &"ti-crop"},
				{"id": &"merge", "label": "Merge", "icon": &"ti-arrows-join"},
				{"id": &"split", "label": "Split", "icon": &"ti-arrows-split"},
				{"id": &"rezone", "label": "Rezone", "icon": &"ti-map-pin"},
			],
			false,
			[&"subdivide"]
		),
		_slider(&"lot_size", "Target lot size", 120.0, 1200.0, 20.0, 320.0, "m²"),
		_range(&"frontage", "Frontage band", 6.0, 40.0, 1.0, 12.0, 24.0, "m"),
	])


static func detailing() -> Dictionary:
	return _sheet(&"detailing", "Detailing", "Street furniture and planting", [
		_chips(
			&"props",
			"Props",
			[
				{"id": &"bench", "label": "Bench", "icon": &"ti-armchair"},
				{"id": &"bin", "label": "Bin", "icon": &"ti-trash"},
				{"id": &"lamp", "label": "Streetlamp", "icon": &"ti-bulb"},
				{"id": &"tree", "label": "Tree", "icon": &"ti-tree"},
			],
			true,
			[&"bench", &"tree"]
		),
		_slider(&"density", "Density", 0.0, 1.0, 0.05, 0.4, ""),
		_range(&"spacing", "Spacing band", 4.0, 40.0, 1.0, 8.0, 20.0, "m"),
	])


static func terrain() -> Dictionary:
	return _sheet(&"terrain", "Terraform", "Sculpt, smooth and flatten the ground", [
		_chips(
			&"brush",
			"Brush",
			[
				{"id": &"sculpt", "label": "Sculpt", "icon": &"ti-mountain"},
				{"id": &"smooth", "label": "Smooth", "icon": &"ti-wave-sine"},
				{"id": &"flatten", "label": "Flatten", "icon": &"ti-square-rounded"},
			],
			false,
			[&"sculpt"]
		),
		_slider(&"radius", "Brush radius", 2.0, 40.0, 1.0, 12.0, "m"),
		_range(&"strength", "Strength band", 0.0, 1.0, 0.05, 0.2, 0.6, ""),
	])


static func finances() -> Dictionary:
	return _sheet(&"finances", "Finances", "Budget, taxes and grants (0.1 stubs)", [
		_chips(
			&"posture",
			"Budget posture",
			[
				{"id": &"balanced", "label": "Balanced"},
				{"id": &"lean", "label": "Lean"},
				{"id": &"growth", "label": "Growth"},
			],
			false,
			[&"balanced"]
		),
		_slider(&"tax_rate", "Property tax", 0.0, 20.0, 1.0, 8.0, "%"),
		_range(&"grant", "Monthly grant band", 0.0, 50000.0, 1000.0, 5000.0, 15000.0, "§"),
	])


static func local_laws() -> Dictionary:
	return _sheet(&"local_laws", "Local laws", "Noise, setbacks and permits (0.1 stubs)", [
		_chips(
			&"rules",
			"Rules",
			[
				{"id": &"curfew", "label": "Noise curfew"},
				{"id": &"setbacks", "label": "Setbacks", "icon": &"ti-resize"},
				{"id": &"permits", "label": "Permits", "icon": &"ti-device-floppy"},
				{"id": &"trees", "label": "Tree cover", "icon": &"ti-trees"},
			],
			true,
			[&"setbacks"]
		),
		_slider(&"setback", "Front setback", 0.0, 10.0, 0.5, 3.0, "m"),
		_range(&"quiet_hours", "Quiet hours", 18.0, 24.0, 0.5, 22.0, 24.0, "h"),
	])


static func hoa_rules() -> Dictionary:
	return _sheet(&"hoa_rules", "HOA rules", "Shared standards for the block (0.1 stubs)", [
		_chips(
			&"covenants",
			"Covenants",
			[
				{"id": &"lawn", "label": "Lawn height"},
				{"id": &"fence", "label": "Fence height"},
				{"id": &"lights", "label": "Holiday lights"},
			],
			true,
			[&"lawn"]
		),
		_slider(&"lawn_height", "Lawn height", 5.0, 30.0, 1.0, 12.0, "cm"),
		_range(&"fence_height", "Fence height", 0.5, 3.0, 0.1, 1.2, 1.8, "m"),
	])


## Fallback for a card or tool with no bespoke schema. It carries all four control
## kinds on purpose: every entry point can open the full sheet.
static func generic(title: String = "Options") -> Dictionary:
	return _sheet(&"generic", title, "Adjust this feature", [
		_chips(
			&"mode",
			"Mode",
			[
				{"id": &"standard", "label": "Standard"},
				{"id": &"custom", "label": "Custom"},
			],
			false,
			[&"standard"]
		),
		_chips(
			&"tags",
			"Tags",
			[
				{"id": &"quiet", "label": "Quiet"},
				{"id": &"dense", "label": "Dense"},
			],
			true,
			[]
		),
		_slider(&"amount", "Amount", 0.0, 10.0, 1.0, 5.0, ""),
		_range(&"band", "Band", 0.0, 10.0, 0.5, 3.0, 7.0, ""),
	])


## `catalog` is the live road-profile catalogue (WorldRead) for the one branch that
## needs it; every other branch is pure data.
static func for_id(id: StringName, title: String = "", catalog: Array = []) -> Dictionary:
	match id:
		&"road_profile":
			return road_profile(&"", catalog)
		&"buildings":
			return buildings()
		&"lots":
			return lot_tools()
		&"detailing":
			return detailing()
		&"terrain":
			return terrain()
		&"finances":
			return finances()
		&"local_laws":
			return local_laws()
		&"hoa_rules":
			return hoa_rules()
	return generic(title if not title.is_empty() else String(id).capitalize())


# --- field builders ---------------------------------------------------------

static func _sheet(id: StringName, title: String, description: String, fields: Array) -> Dictionary:
	return {"id": id, "title": title, "description": description, "fields": fields}


static func _has_option(options: Array, id: StringName) -> bool:
	for option in options:
		if StringName(str((option as Dictionary).get("id", ""))) == id:
			return true
	return false


static func _building_icon(id: StringName) -> StringName:
	var key := String(id).to_lower()
	if key.contains("shop") or key.contains("store"):
		return &"ti-building-store"
	if key.contains("house") or key.contains("duplex") or key.contains("cottage"):
		return &"ti-home"
	return &"ti-building"


static func _title_case(id: StringName) -> String:
	var words := String(id).replace("_", " ").strip_edges().split(" ", false)
	var out: Array[String] = []
	for word in words:
		out.append(word.substr(0, 1).to_upper() + word.substr(1))
	return " ".join(out)


static func _chips(
	id: StringName,
	label: String,
	options: Array,
	multi: bool,
	value: Array
) -> Dictionary:
	return {
		"id": id,
		"kind": &"chips",
		"label": label,
		"options": options,
		"multi": multi,
		"value": value,
	}


static func _slider(
	id: StringName,
	label: String,
	minimum: float,
	maximum: float,
	step: float,
	value: float,
	unit: String
) -> Dictionary:
	return {
		"id": id,
		"kind": &"slider",
		"label": label,
		"min": minimum,
		"max": maximum,
		"step": step,
		"value": value,
		"unit": unit,
	}


static func _range(
	id: StringName,
	label: String,
	minimum: float,
	maximum: float,
	step: float,
	lo: float,
	hi: float,
	unit: String
) -> Dictionary:
	return {
		"id": id,
		"kind": &"range",
		"label": label,
		"min": minimum,
		"max": maximum,
		"step": step,
		"lo": lo,
		"hi": hi,
		"unit": unit,
	}
