extends "res://agent-runs/build-mode/wave-5/BM5.5.evidence/probe/mix.gd"
func run() -> void:
	await start_sandbox(false)
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	EventBus.toast.connect(func(_l: int, t: String) -> void: print("INFO toast ", t))
	print("RESULT autosave in wave 5: ", error_string(SaveService.load_slot(&"autosave")))
