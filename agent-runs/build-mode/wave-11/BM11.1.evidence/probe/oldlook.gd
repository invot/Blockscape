extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Pictures of older saves (copies): oldlook.gd <tag> <folder> <file,file>. Compare with the same run in S/w10.


func run() -> void:
	await start_sandbox(false)
	var rig: RTSCamera3D = main.get_node("%RTSCamera3D")
	for file in arg(3).split(","):
		check(SaveService.load_from(arg(2).path_join(file + ".res")) == OK, "%s opens" % file)
		await frames(90)
		var all := lane.registry.get_all()
		if all.is_empty():
			continue
		var middle := Vector3.ZERO
		for home in all:
			middle += home.transform.origin / all.size()
		var near := all[0].transform.origin
		for home in all:
			if home.transform.origin.distance_to(middle) < near.distance_to(middle):
				near = home.transform.origin
		for view: Array in [["far", 40.0, 130.0], ["near", 32.0, 34.0]]:
			rig.set_view(near, 25.0, view[1], view[2])
			await frames(60)
			await shot("old_%s_%s_%s" % [file, view[0], arg(1)])
