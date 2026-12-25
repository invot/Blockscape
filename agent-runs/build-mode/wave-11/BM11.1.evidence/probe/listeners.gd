extends "load.gd"
## Who spends the time while the lots of a save are restored: every listener of the lot signals, timed for all lots.


func run() -> void:
	await start_sandbox(true)
	check(SaveService.load_slot(&"many") == OK, "loaded")
	await _settled()
	var ids := parcels.get_parcels().map(func(lot: ZoneParcel) -> StringName: return lot.id)
	for source: Array in [[EventBus, "parcel_changed"], [parcels, "parcel_added"], [EventBus, "parcel_removed"], [parcels, "parcel_removed"]]:
		for link: Dictionary in (source[0] as Object).get_signal_connection_list(source[1]):
			var target: Callable = link["callable"]
			var clock := Time.get_ticks_usec()
			for id: StringName in ids:
				target.call(id)
			var name := str((target.get_object().get_script() as Script).resource_path.get_file())
			print("RESULT %s | %s.%s %.0f ms for %d lots" % [source[1], name, target.get_method(), (Time.get_ticks_usec() - clock) / 1000.0, ids.size()])
