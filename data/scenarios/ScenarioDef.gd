class_name ScenarioDef
extends Resource
## A whole scenario: identity, seed, terrain preset, starting layouts, budget mode,
## agent budget and objective list. Authored as JSON under data/scenarios/ and parsed
## strictly by from_dict(), so a half-valid content file is refused, never half-applied
## (ADR-009: JSON is content, every int is cast and range-checked).
##
## Starting layouts are plain data rows, not live objects:
##   roads:     {id, profile, points: [[x, z], ...]}      2..n plan points
##   parcels:   {id, zone, density, polygon: [[x, z], ...]}
##   buildings: {id, use_tag, center: [x, z], size: [w, d], storeys}
## ScenarioService turns them into RoadNetwork/ParcelManager/BuildingRegistry rows.
##
## constraints is authored data the service exposes and the HUD can show. Enforced:
## `no_industrial` (checked when a scenario starts) and `no_auto_fill`, a list of zone
## names whose empty lots never fill themselves. The player cannot change either.

enum BudgetMode { FIXED, INFINITE }

const BUDGET_MODE_NAMES := {"fixed": BudgetMode.FIXED, "infinite": BudgetMode.INFINITE}
const SANDBOX_ID := &"sandbox"
const MAX_BALANCE_CENTS := 9_000_000_000_000_000

@export var id: StringName = &""
@export var name: String = ""
@export var brief: String = ""
## A stub is defined and loadable but not tuned: no objectives, no promise of play.
@export var stub: bool = false
@export var seed: int = 0
## Wave 8: challenge content version and optional traffic-challenge fixture.
@export var content_version: int = 1
@export var challenge: Dictionary = {}
@export var terrain_preset: StringName = &"flat"
@export var budget_mode: BudgetMode = BudgetMode.FIXED
@export var starting_balance_cents: int = 0
@export var target_agents: Dictionary = {"visible": 200, "statistical": 800}
@export var constraints: Dictionary = {}
@export var roads: Array = []
@export var parcels: Array = []
@export var buildings: Array = []
@export var objectives: Array[ScenarioObjective] = []


static func from_dict(data: Dictionary) -> ScenarioDef:
	if data.is_empty():
		return null
	var def := ScenarioDef.new()
	def.id = StringName(str(data.get("id", "")))
	def.name = str(data.get("name", ""))
	def.brief = str(data.get("brief", ""))
	def.stub = bool(data.get("stub", false))
	def.seed = int(data.get("seed", 0))
	def.content_version = maxi(1, int(data.get("content_version", 1)))
	var challenge_value: Variant = data.get("challenge", {})
	if challenge_value is Dictionary:
		def.challenge = (challenge_value as Dictionary).duplicate(true)

	var terrain: Variant = data.get("terrain", {})
	if terrain is Dictionary:
		def.terrain_preset = StringName(str((terrain as Dictionary).get("preset", "flat")))

	var budget: Variant = data.get("budget", {})
	if budget is Dictionary:
		var mode_name := str((budget as Dictionary).get("mode", "fixed")).to_lower()
		def.budget_mode = int(BUDGET_MODE_NAMES.get(mode_name, BudgetMode.FIXED)) as BudgetMode
		def.starting_balance_cents = clampi(
			int((budget as Dictionary).get("starting_cents", 0)), 0, MAX_BALANCE_CENTS
		)

	var agents: Variant = data.get("target_agents", {})
	if agents is Dictionary:
		def.target_agents = {
			"visible": maxi(0, int((agents as Dictionary).get("visible", 200))),
			"statistical": maxi(0, int((agents as Dictionary).get("statistical", 800))),
		}

	var constraint_value: Variant = data.get("constraints", {})
	if constraint_value is Dictionary:
		def.constraints = (constraint_value as Dictionary).duplicate(true)

	var layouts: Variant = data.get("starting_layouts", {})
	if layouts is Dictionary:
		var layout_row: Dictionary = layouts
		for key in ["roads", "parcels", "buildings"]:
			if not layout_row.has(key):
				continue
			if not (layout_row[key] is Array):
				push_warning(
					"ScenarioDef '%s': starting_layouts.%s is not an array; refused."
					% [def.id, key]
				)
				return null
		def.roads = (layout_row.get("roads", []) as Array).duplicate(true)
		def.parcels = (layout_row.get("parcels", []) as Array).duplicate(true)
		def.buildings = (layout_row.get("buildings", []) as Array).duplicate(true)
	elif data.has("starting_layouts"):
		push_warning("ScenarioDef '%s': starting_layouts is not an object; refused." % def.id)
		return null

	var objective_rows: Variant = data.get("objectives", [])
	if objective_rows is Array:
		for raw in objective_rows as Array:
			if not (raw is Dictionary):
				push_warning("ScenarioDef '%s': an objective is not an object; refused." % def.id)
				return null
			var objective := ScenarioObjective.from_dict(raw as Dictionary)
			if objective == null:
				return null
			def.objectives.append(objective)

	if not def.validate():
		push_warning("ScenarioDef '%s' is invalid; refused." % def.id)
		return null
	return def


## The sandbox is code-made, not content: no objectives, a chosen terrain preset and
## a chosen funds mode. `starting_balance_cents` is supplied by the service so the
## economy default lives in one place.
static func make_sandbox(
	infinite_funds: bool = false,
	generated_terrain: bool = true,
	starting_balance_cents: int = 0
) -> ScenarioDef:
	var def := ScenarioDef.new()
	def.id = SANDBOX_ID
	def.name = "Sandbox"
	def.brief = "Free build: no objectives, your choice of terrain and funds."
	def.stub = false
	def.seed = 7
	def.terrain_preset = &"rolling" if generated_terrain else &"flat"
	def.budget_mode = BudgetMode.INFINITE if infinite_funds else BudgetMode.FIXED
	def.starting_balance_cents = clampi(starting_balance_cents, 0, MAX_BALANCE_CENTS)
	def.target_agents = {"visible": 200, "statistical": 800}
	return def


## Refuse a definition that would be half-applied at start. Every layout row must
## carry the fields the apply path reads; a row it would silently skip is a content bug.
func validate() -> bool:
	var reason := invalid_reason()
	if reason.is_empty():
		return true
	push_warning("ScenarioDef '%s' is invalid: %s" % [id, reason])
	return false


## The first structural problem, or "" when the whole definition is usable.
func invalid_reason() -> String:
	if id == &"":
		return "empty id"
	if name.strip_edges().is_empty():
		return "empty name"
	if brief.strip_edges().is_empty():
		return "empty brief"
	if terrain_preset == &"":
		return "empty terrain preset"
	if starting_balance_cents < 0 or starting_balance_cents > MAX_BALANCE_CENTS:
		return "starting balance is out of range"
	if int(target_agents.get("visible", -1)) < 0 or int(target_agents.get("statistical", -1)) < 0:
		return "negative agent target"
	var no_fill: Variant = constraints.get("no_auto_fill", [])
	if not (no_fill is Array):
		return "no_auto_fill must be an array of zone names"
	for zone_name in no_fill as Array:
		if ScenarioObjective.zone_from_name(str(zone_name)) < 0:
			return "no_auto_fill names an unknown zone '%s'" % str(zone_name)
	var seen: Dictionary = {}
	for objective in objectives:
		if objective == null:
			return "a null objective"
		if not objective.validate():
			return "objective '%s' is invalid" % objective.id
		if seen.has(objective.id):
			return "duplicate objective id '%s'" % objective.id
		# Only an earlier one: that rules out cycles, which nothing could complete.
		if objective.after_id != &"" and not seen.has(objective.after_id):
			return "objective '%s' waits on '%s', which is not listed before it" % [
				objective.id, objective.after_id]
		seen[objective.id] = true
	for index in roads.size():
		var road_error := _road_row_error(roads[index])
		if not road_error.is_empty():
			return "road row %d: %s" % [index, road_error]
	for index in parcels.size():
		var parcel_error := _parcel_row_error(parcels[index])
		if not parcel_error.is_empty():
			return "parcel row %d: %s" % [index, parcel_error]
	for index in buildings.size():
		var building_error := _building_row_error(buildings[index])
		if not building_error.is_empty():
			return "building row %d: %s" % [index, building_error]
	return ""


## The row contract ScenarioService applies: {id, profile, points: [[x, z], ...]}.
## A road needs at least two plan points; everything else is optional.
static func _road_row_error(row: Variant) -> String:
	if not (row is Dictionary):
		return "not an object"
	var data: Dictionary = row
	var points: Variant = data.get("points")
	if not (points is Array):
		return "points must be an array of [x, z] rows"
	var point_rows: Array = points
	if point_rows.size() < 2:
		return "points needs at least two [x, z] rows"
	for index in point_rows.size():
		if not _is_point_row(point_rows[index]):
			return "point %d is not a finite [x, z] pair" % index
	if data.has("profile") and not (data["profile"] is String):
		return "profile must be a string"
	if data.has("id") and not (data["id"] is String):
		return "id must be a string"
	return ""


## The row contract ScenarioService applies: {id, zone, density, polygon: [[x, z], ...]}.
## A lot needs a closed outline of at least three points; zone defaults to residential,
## but a zone named in the file must be one that exists.
static func _parcel_row_error(row: Variant) -> String:
	if not (row is Dictionary):
		return "not an object"
	var data: Dictionary = row
	var polygon: Variant = data.get("polygon")
	if not (polygon is Array):
		return "polygon must be an array of [x, z] rows"
	var point_rows: Array = polygon
	if point_rows.size() < 3:
		return "polygon needs at least three [x, z] rows"
	for index in point_rows.size():
		if not _is_point_row(point_rows[index]):
			return "point %d is not a finite [x, z] pair" % index
	if data.has("zone"):
		if not (data["zone"] is String):
			return "zone must be a string"
		if ScenarioObjective.zone_from_name(str(data["zone"])) < 0:
			return "zone '%s' is not a known zone" % str(data["zone"])
	if data.has("density") and not _is_whole_number(data["density"], 0.0, 2.0):
		return "density must be a whole number from 0 to 2"
	if data.has("id") and not (data["id"] is String):
		return "id must be a string"
	return ""


## The row contract ScenarioService applies: {id, use_tag, center: [x, z], size: [w, d],
## storeys}. The centre is required; the service has no other way to place the shell.
static func _building_row_error(row: Variant) -> String:
	if not (row is Dictionary):
		return "not an object"
	var data: Dictionary = row
	if not _is_point_row(data.get("center")):
		return "center is not a finite [x, z] pair"
	if data.has("size"):
		var size: Variant = data["size"]
		if not _is_point_row(size):
			return "size is not a finite [w, d] pair"
		var size_row: Array = size
		if float(size_row[0]) <= 0.0 or float(size_row[1]) <= 0.0:
			return "size must be positive"
	if data.has("storeys") and not _is_whole_number(data["storeys"], 1.0, 8.0):
		return "storeys must be a whole number from 1 to 8"
	if data.has("use_tag") and not (data["use_tag"] is String):
		return "use_tag must be a string"
	if data.has("id") and not (data["id"] is String):
		return "id must be a string"
	return ""


## JSON numbers arrive as floats, so an authored 2 is 2.0 here; a code-built row may
## hold an int. Both are the same number.
static func _is_whole_number(value: Variant, low: float, high: float) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and number == floor(number) and number >= low and number <= high


static func _is_point_row(value: Variant) -> bool:
	if not (value is Array):
		return false
	var row: Array = value
	if row.size() < 2:
		return false
	for axis in 2:
		var number: Variant = row[axis]
		if not (number is int or number is float):
			return false
		if not is_finite(float(number)):
			return false
	return true


## True when the scenario has tuned, completable content. A stub loads but makes no
## promise: zero objectives cannot complete.
func is_playable() -> bool:
	return not stub and not objectives.is_empty()


func get_objective(objective_id: StringName) -> ScenarioObjective:
	for objective in objectives:
		if objective.id == objective_id:
			return objective
	return null


func to_dict() -> Dictionary:
	var road_rows: Array = []
	for row in roads:
		road_rows.append((row as Dictionary).duplicate(true))
	var parcel_rows: Array = []
	for row in parcels:
		parcel_rows.append((row as Dictionary).duplicate(true))
	var building_rows: Array = []
	for row in buildings:
		building_rows.append((row as Dictionary).duplicate(true))
	var objective_rows: Array = []
	for objective in objectives:
		objective_rows.append(objective.to_dict())
	return {
		"id": String(id),
		"name": name,
		"brief": brief,
		"stub": stub,
		"seed": seed,
		"content_version": content_version,
		"challenge": challenge.duplicate(true),
		"terrain": {"preset": String(terrain_preset)},
		"budget": {
			"mode": "infinite" if budget_mode == BudgetMode.INFINITE else "fixed",
			"starting_cents": starting_balance_cents,
		},
		"target_agents": target_agents.duplicate(true),
		"constraints": constraints.duplicate(true),
		"starting_layouts": {
			"roads": road_rows,
			"parcels": parcel_rows,
			"buildings": building_rows,
		},
		"objectives": objective_rows,
	}
