extends "res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/personal.gd"
## Objects left by opening and closing the builder; runs on a Wave 9 checkout too.


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 9, 7), 0, 2, {}]], &"cottage")).id
	for round in 4:
		var from := Performance.get_monitor(Performance.OBJECT_COUNT)
		for i in 10:
			open(lot.id)
			await frames(20)
			session.request_action(&"close")
			await frames(20)
		await frames(100)
		print("INFO ten times open and close: objects %+d, nodes %d" % [Performance.get_monitor(Performance.OBJECT_COUNT) - from, Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
