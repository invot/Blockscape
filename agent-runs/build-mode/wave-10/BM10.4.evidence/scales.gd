extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## The district's top row at each UI scale, without and with an overlay legend.


func run() -> void:
	await start_sandbox(false)
	var hud: HUDRoot = main.get_node("%HUD").find_children("*", "HUDRoot", true, false)[0]
	for percent in [80, 100, 150]:
		for settings in get_tree().root.find_children("*", "GameSettings", true, false):
			settings.set_ui_scale(percent)
		for overlay in [false, true]:
			OverlayService.set_overlay(&"zoning", overlay)
			await frames(20)
			var view := hud.get_view_panel().get_global_rect()
			var money := hud.get_money_panel().get_global_rect()
			check(not view.intersects(money), "%d%% overlay %s: view ends %.0f, money starts %.0f" % [percent, overlay, view.end.x, money.position.x])
			await shot("scale_%d_%s" % [percent, "legend" if overlay else "plain"])
