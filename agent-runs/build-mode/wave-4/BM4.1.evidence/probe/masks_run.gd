extends SceneTree


func _initialize() -> void:
	await process_frame
	load("res://agent-runs/build-mode/wave-4/BM4.1.evidence/probe/masks.gd").new().measure()
	quit()
