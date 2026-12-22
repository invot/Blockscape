extends SceneTree
## BM0.3 read-only probe launcher. The body is loaded late so autoloads exist.
## Headless:  "$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/build-mode/wave-0/BM0.3.evidence/probe.gd
## Windowed render counts: same command without --headless, plus `-- --render`.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var body: Node = (load("res://agent-runs/build-mode/wave-0/BM0.3.evidence/probe_body.gd") as GDScript).new()
	root.add_child(body)
	await body.run()
	quit(0)
