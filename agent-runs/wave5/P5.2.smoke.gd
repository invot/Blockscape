extends SceneTree
## P5.2 windowed smoke harness (not part of the game, not a lane file).
## Loads Main.tscn with its real HUD and lane roots, drives the reference block for
## three game-months through EconomyService, mounts the report card on the HUD and
## saves one frame, so the card can be read rather than assumed.
##
## This script compiles before autoloads are registered (skills/08 §2), so it names
## no project class and no autoload: everything is fetched from /root by name and
## called dynamically. Anything it loads at runtime compiles with autoloads live.

func _initialize() -> void:
	await process_frame
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		printerr("smoke: Main.tscn did not load")
		quit(1)
		return
	var main := packed.instantiate() as Control
	root.add_child(main)
	await process_frame

	var locator := root.get_node_or_null("ServiceLocator")
	var economy := root.get_node_or_null("EconomyManager")
	if locator == null or economy == null:
		printerr("smoke: core autoloads missing")
		quit(1)
		return
	var service: Object = locator.call("get_service", &"economy")
	if service == null:
		printerr("smoke: no &\"economy\" service — EconomyRoot did not register")
		quit(1)
		return

	economy.call("reset", 25_000_000)
	service.call("set_reference_snapshot", _reference_block())
	service.call("reset_state")
	for i in 2160:
		var t := i + 1
		service.call(
			"accrue_hour", t % 24, 1 + (t % 720) / 24, 1 + (t / 720) % 12, 1 + t / 8640
		)
	var report: Dictionary = service.call("get_last_report")
	print("SMOKE %s revenue=%d expense=%d net=%d closing=%d hours=%d" % [
		String(report.get("label", "?")),
		int(report.get("revenue_cents", 0)),
		int(report.get("expense_cents", 0)),
		int(report.get("net_cents", 0)),
		int(report.get("closing_balance_cents", 0)),
		int(report.get("hours", 0)),
	])

	var card_scene := load("res://ui/economy/MonthlyReportCard.tscn") as PackedScene
	if card_scene == null:
		printerr("smoke: report card scene did not load")
		quit(1)
		return
	var card := card_scene.instantiate() as Control
	var hud := main.get_node("%HUD") as CanvasLayer
	hud.add_child(card)
	card.call("show_report", report)
	card.visible = true
	card.position = Vector2(48, 96)
	print("SMOKE card title=%s net=%s rows=%d/%d size=%s" % [
		String(card.call("get_title_text")),
		String(card.call("get_net_text")),
		int(card.call("get_revenue_row_count")),
		int(card.call("get_expense_row_count")),
		str(card.size),
	])

	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://shots/P5.2_report_card.png")
	print("SMOKE image %s %s" % [path, str(image.get_size())])
	image.save_png(path)

	# The soft fail: a negative treasury for 30 days, then the card that offers loans.
	economy.call("set_balance_cents", -250_000)
	for day in 30:
		service.call("close_day")
	var insolvent: Dictionary = service.call("get_current_report")
	card.call("show_report", insolvent)
	card.visible = true
	print("SMOKE insolvent=%s deficit_days=%d loans=%d" % [
		str(insolvent.get("insolvent", false)),
		int(insolvent.get("deficit_days", 0)),
		int(card.call("get_loan_button_count")),
	])
	await process_frame
	await RenderingServer.frame_post_draw
	var image2 := root.get_texture().get_image()
	var path2 := ProjectSettings.globalize_path("res://shots/P5.2_insolvent.png")
	image2.save_png(path2)
	quit(0)


## The balance-pass block, spelled out here so this file links no project class:
## 60 lots, 200 buildings (120 homes / 60 shops / 20 civic), 1 km of road.
func _reference_block() -> Dictionary:
	var buildings: Array = []
	for i in 120:
		buildings.append({"zone": 0, "area_m2": 120.0, "storeys": 2, "land_value": 50.0})
	for i in 60:
		buildings.append({"zone": 1, "area_m2": 200.0, "storeys": 2, "land_value": 50.0})
	for i in 20:
		buildings.append({"zone": 2, "area_m2": 150.0, "storeys": 1, "land_value": 50.0})
	return {"parcels": 60, "buildings": buildings, "road_m": 1000.0, "utility_nodes": 180}
