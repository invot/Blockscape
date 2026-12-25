extends "drags.gd"
## hud.gd: what the HUD's own refresh after a step is made of. Reads only; a finding for lane H.


func run() -> void:
	percent = 100
	await start_sandbox(true)
	quiet_window()
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	await open_home(styled([[Rect2(0, 0, 12, 8), 0, 2, {}]]), lots())
	var hud: Object = builder._hud
	session.changed.disconnect(Callable(hud, "_refresh"))
	var parts := {}
	for i in 13:
		session.set_mass(1, {"floors": 2 + i % 2})
		var state: Dictionary = {}
		var began := Time.get_ticks_usec()
		state = session.get_snapshot()
		var rows := {"get_snapshot": Time.get_ticks_usec() - began}
		hud.set("_state", state)
		for name: String in ["_show_cost", "_show_info", "_show_draft", "_show_decor", "_show_garden", "_show_part", "_show_attachment", "_show_openings", "_note_selection", "_settle_lines"]:
			began = Time.get_ticks_usec()
			if name in ["_show_cost", "_show_info", "_settle_lines"]:
				hud.call(name)
			else:
				hud.call(name, state)
			rows[name] = Time.get_ticks_usec() - began
		for name: String in ["_show_style", "_show_manipulation"]:
			began = Time.get_ticks_usec()
			hud.call(name, state)
			rows["  of _show_part: " + name] = Time.get_ticks_usec() - began
		began = Time.get_ticks_usec()
		(hud.get("_picker") as Object).call("refresh", state)
		rows["  of _show_part: _picker.refresh"] = Time.get_ticks_usec() - began
		began = Time.get_ticks_usec()
		var swatches := 0
		for name: String in ["_paint_buttons", "_trim_buttons", "_accent_buttons", "_roof_color_buttons"]:
			var buttons: Dictionary = hud.get(name)
			for id: StringName in buttons:
				hud.call("_style_swatch", buttons[id], false)
				swatches += 1
		rows["  of _show_part: %d swatches" % swatches] = Time.get_ticks_usec() - began
		began = Time.get_ticks_usec()
		(hud.get("_placing") as Object).call("refresh", state)
		rows["_placing.refresh"] = Time.get_ticks_usec() - began
		began = Time.get_ticks_usec()
		hud.call("_refresh")
		rows["a second _refresh, nothing new"] = Time.get_ticks_usec() - began
		for key: String in rows:
			if not parts.has(key):
				parts[key] = [] as Array[float]
			parts[key].append(rows[key] / 1000.0)
		await drawn(20)
	for key: String in parts:
		print("RESULT hud | %-32s p50 %6.2f max %6.2f" % [key, pct(parts[key], 0.5), parts[key].max()])
