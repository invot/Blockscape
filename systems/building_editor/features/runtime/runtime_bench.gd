extends SceneTree
## BC5.4 — measured district view: baked MultiMesh groups against the existing
## per-building MeshInstance3D path, same scene, same camera, same frames.
##
##   "$(bash scripts/godot.sh)" --path . -s res://systems/building_editor/features/runtime/runtime_bench.gd
##
## Not part of the headless suite: headless has no renderer, so draw calls and
## frame time are meaningless there. This entry script only starts the scene; the
## work lives in runtime_bench_main.gd, loaded after autoloads exist (a `-s` script
## is compiled before project autoloads register, so it cannot name them).


func _initialize() -> void:
	await process_frame
	var script := load("res://systems/building_editor/features/runtime/runtime_bench_main.gd")
	if script == null:
		push_error("runtime_bench: cannot load the bench scene")
		quit(1)
		return
	var bench: Object = script.new()
	if bench == null or not bench.has_method("run"):
		push_error("runtime_bench: the bench scene has no run()")
		quit(1)
		return
	var code: int = await bench.run(self)
	quit(code)
