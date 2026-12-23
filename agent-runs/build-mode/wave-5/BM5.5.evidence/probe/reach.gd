extends "res://agent-runs/build-mode/wave-5/BM5.4.evidence/probe/paths.gd"
## Can a player reach every surface at this UI scale, in Terrain, Build and the builder?


func sequence(_had: int) -> void:
	for id in PathSurfaces.IDS:
		var got := await choose(StringName("path:" + id), StringName("path_pick:" + id))
		ok(got and ToolService.get_active_tool() == tool and tool.surface == id, "%s is reached by clicks" % id)
	if place != "builder":
		hud.get_flyout().select_tab(&"paths")
		await frames(30)
	await shot("reach_%s_%d" % [place, percent])
