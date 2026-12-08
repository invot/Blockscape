class_name RezoneCommand
extends EditorCommand
## Change a lot's zone and/or density in place. Snapshot of the previous values for
## an exact undo; the charge is the fee difference, signed, so an undo refunds (or
## re-charges) exactly what execute() applied.

var manager: ParcelManager = null
var parcel_id: StringName = &""
var previous_zone: int = 0
var previous_density: int = 0
var requested_zone: int = 0
var requested_density: int = 0
var area_m2: float = 0.0


func _init(p_manager: ParcelManager = null, parcel: ZoneParcel = null, p_zone: int = 0, p_density: int = 0) -> void:
	super(&"zone_rezone", 0)
	manager = p_manager
	if parcel == null:
		return
	parcel_id = parcel.id
	area_m2 = parcel.get_area()
	previous_zone = int(parcel.zone)
	previous_density = parcel.density
	requested_zone = clampi(p_zone, 0, ZoneParcel.Zone.size() - 1)
	requested_density = clampi(p_density, 0, 2)
	var delta := ZoneCommand.quote_fee_cents(requested_zone, area_m2) - ZoneCommand.quote_fee_cents(previous_zone, area_m2)
	cost_cents = -delta


func execute() -> bool:
	if manager == null or not is_instance_valid(manager):
		return false
	var parcel := manager.get_parcel(parcel_id)
	if parcel == null:
		return false
	if previous_zone == requested_zone and previous_density == requested_density:
		EventBus.toast.emit(0, "Lot is already zoned %s." % ZoneParcel.zone_name(previous_zone))
		return false
	if not _apply_cost(cost_cents):
		EventBus.toast.emit(1, "Not enough funds to rezone this lot.")
		return false
	_apply(parcel, requested_zone, requested_density)
	return true


func undo() -> bool:
	if manager == null or not is_instance_valid(manager):
		return false
	var parcel := manager.get_parcel(parcel_id)
	if parcel == null:
		return false
	_apply(parcel, previous_zone, previous_density)
	return _apply_cost(-cost_cents)


func get_description() -> String:
	return "Rezone %.0f m² to %s" % [area_m2, ZoneParcel.zone_name(requested_zone)]


func to_dict() -> Dictionary:
	return {
		"kind": "zone_rezone",
		"id": String(parcel_id),
		"zone": requested_zone,
		"density": requested_density,
		"previous_zone": previous_zone,
		"previous_density": previous_density,
		"cost_cents": cost_cents,
	}


func _apply(parcel: ZoneParcel, zone_value: int, density_value: int) -> void:
	parcel.zone = zone_value as ZoneParcel.Zone
	parcel.density = density_value
	manager.touch(parcel.id)


func _apply_cost(cents: int) -> bool:
	if cents < 0:
		return EconomyManager.deduct(-cents, "Rezone lot")
	if cents > 0:
		return EconomyManager.credit(cents, "Rezone lot")
	return true
