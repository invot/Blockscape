class_name ScenarioRoot
extends Node3D
## Lane C/S root. Main installs this scene when the file exists (contract §10,
## CR-040); ScenarioService registers itself as ServiceLocator &"scenarios" and as the
## save provider from its own _ready().
##
## Two command-line forms let a human load content without the HUD picker (the HUD
## mount is CR-044):
##   --scenario=quiet_residential_haven   start that scenario on boot
##   --demo-scenario                      start Quiet Residential Haven and zone the
##                                        two park lots the first objective asks for
## Neither runs by default: an empty district is still the default boot.
##
## No print() outside the demo flag; the demo flag is a deliberate smoke mode, like
## UtilityRoot's --demo-utilities.

const SCENARIO_FLAG := "--scenario="
const DEMO_FLAG := "--demo-scenario"
const DEMO_SCENARIO := &"quiet_residential_haven"

@onready var service: ScenarioService = %ScenarioService


func _ready() -> void:
	var demo := OS.get_cmdline_user_args().has(DEMO_FLAG)
	if not _start_from_cli() and demo:
		service.start_scenario(DEMO_SCENARIO)
	if demo:
		_run_demo()


func _start_from_cli() -> bool:
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with(SCENARIO_FLAG):
			continue
		var scenario_id := StringName(argument.trim_prefix(SCENARIO_FLAG))
		if scenario_id != &"":
			return service.start_scenario(scenario_id)
	return false


## Place the park lots through the parcel registry, the same call the zoning tool
## makes, then print the objective state. Runs one frame later so the parcel and
## metrics services have entered the tree.
func _run_demo() -> void:
	await get_tree().process_frame
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null:
		push_warning("ScenarioRoot: --demo-scenario needs the zoning lane.")
		return
	_add_park(parcels, &"parcel_demo_park_1", Rect2(-170.0, -30.0, 40.0, 30.0))
	_add_park(parcels, &"parcel_demo_park_2", Rect2(-120.0, -30.0, 30.0, 30.0))
	service.evaluate_now()
	for row in service.get_objective_rows():
		print(
			"[scenario demo] %s: %.0f%%%s"
			% [
				str(row.get("label", "")),
				float(row.get("progress", 0.0)) * 100.0,
				" (done)" if bool(row.get("completed", false)) else "",
			]
		)


func _add_park(parcels: Object, parcel_id: StringName, rect: Rect2) -> void:
	var parcel := ZoneParcel.new()
	parcel.id = parcel_id
	parcel.zone = ZoneParcel.Zone.PARK
	parcel.density = 0
	var polygon := PackedVector2Array([
		rect.position,
		rect.position + Vector2(rect.size.x, 0.0),
		rect.position + rect.size,
		rect.position + Vector2(0.0, rect.size.y),
	])
	if not parcel.assign_polygon(polygon, 0.0):
		push_warning("ScenarioRoot: the demo park outline was refused.")
		return
	if not bool(parcels.call("add_parcel", parcel)):
		push_warning("ScenarioRoot: the demo park lot was refused.")
