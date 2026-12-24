extends "plants.gd"
## Why the ivy of a back wall is lost when the part is mirrored front to back. No window needed.

func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(40, 40))
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 6, 6), 0, 2, {}]])).id
	open(lot.id)
	await frames(30)
	for with: String in ["porch", "bare"]:
		if with == "bare":
			session.request_action(&"remove_attachment", {"id": session.plan.attachments[0]["id"]}) if not session.plan.attachments.is_empty() else null
		else:
			session.request_action(&"add_attachment", {"preset": &"porch_covered"})
		for face in 4:
			var wall := GrowthSurfaces.find(session.plan.surfaces(), "wall:1:%d" % face)
			for along: float in [0.8, 3.0, 5.2]:
				var row := ClimberRules.make(90, "ivy", ClimberRules.host_on(wall, along), 7)
				var was: Dictionary = ClimberRules.locate(row, session.plan.surfaces())
				var trial := session.plan.duplicate_plan()
				trial.climbers = [row]
				session.plan.climbers = [row]
				for sideways: bool in [true, false]:
					var ids: Array[int] = [1]
					var next := session.trial_mirror(ids, sideways)
					if next == null:
						print("INFO %s face %d sideways %s: refused" % [with, face, sideways])
						continue
					var spot: Dictionary = next.plants()[0]["spot"]
					if spot["status"] != was["status"] or spot["key"] == "":
						print("INFO %s face %d along %.1f (%s) sideways %s: %s %s '%s' host %s" % [with, face, along, was["status"], sideways, spot["status"], spot["key"], spot["reason"], next.climbers[0]["host"]])
				session.plan.climbers = []
		print("INFO %s front wall gaps %s" % [with, GrowthSurfaces.find(session.plan.surfaces(), "wall:1:0").get("clear", []).map(func(g: Dictionary) -> String: return "%s %s..%s" % [g["kind"], g["points"][0], g["points"][2]])])
	print("RESULT mirror done")
