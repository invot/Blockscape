extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM4.4: every Settings card must stay inside the drawer's item band.
## Args: UI scale in percent.

var percent := 100


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	var drawer: FlyoutDrawer = get_tree().root.find_children("*", "FlyoutDrawer", true, false)[0]
	drawer.open_with(&"settings")
	await frames(30)
	for id: StringName in [&"game", &"graphics", &"sound", &"difficulty", &"camera", &"accessibility"]:
		drawer.select_tab(id)
		await frames(30)
		var band := drawer._tiles.get_global_rect()
		var cut: Array[String] = []
		var total := 0
		for item: Control in drawer._tiles.get_row().get_children():
			if not item is SettingCard or not item.visible:
				continue
			total += 1
			var card := item as SettingCard
			# A card that a page arrow reaches is fine; one wider or taller than
			# the band can never be seen whole.
			var rect := card.get_global_rect()
			if rect.size.x > band.size.x + 1.0 or rect.size.y > band.size.y + 1.0:
				cut.append("%s %s compact=%s narrow=%s min %s host %s" % [card.get_title_text(), rect.size, card.is_compact(), card.call("is_narrow"), card.get_combined_minimum_size(), drawer._items_column.size.x - drawer._utility.size.x])
		check(cut.is_empty(), "%s at %d%%: %d cards, band %s, too big: %s" % [id, percent, total, band.size, cut])
		for entry: Dictionary in drawer._rows:
			if entry["control"] is ConfigRow:
				var row := entry["control"] as ConfigRow
				check(row.size.x <= band.size.x + 1.0, "%s row %s wide in %s (custom %s)" % [id, row.size.x, band.size.x, row.custom_minimum_size.x])
		await shot("drawer_%s_%d" % [id, percent])
