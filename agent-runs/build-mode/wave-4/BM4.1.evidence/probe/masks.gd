extends "res://tests/test_bm4_1_t.gd"
## Mask and planting cost with 300 buildings and 36 streets.
## <godot> --headless --path . -s res://agent-runs/build-mode/wave-4/BM4.1.evidence/probe/masks_run.gd


func measure() -> void:
	_begin(false)
	for i in 18:
		_street(Vector3(-190, 0, -187 + i * 22), Vector3(190, 0, -187 + i * 22))
		_street(Vector3(-187 + i * 22, 0, -190), Vector3(-187 + i * 22, 0, 190))
	for i in 300:
		_registry.add(_house(StringName("h%d" % i), Vector3(-176 + (i % 17) * 22, 0, -176 + (i / 17) * 20)))
	var map := ProtectionMap.new(_canvas)
	var t := Time.get_ticks_usec()
	map.update()
	print("RESULT mask first build, 300 buildings 36 streets | %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	for i in 20:
		map.update()
	print("RESULT mask nothing changed | %.2f ms" % ((Time.get_ticks_usec() - t) / 20000.0))
	var total := 0
	for i in 20:
		_registry.add(_house(StringName("late%d" % i), Vector3(-170 + i * 15, 0, 180)))
		t = Time.get_ticks_usec()
		map.update()
		total += Time.get_ticks_usec() - t
	print("RESULT mask one building added | %.2f ms, %d pixels" % [total / 20000.0, map.last_pixels])
	_cover.flush(EYE)
	total = 0
	for i in 40:
		t = Time.get_ticks_usec()
		_cover.set_clearance(&"draft", [_box(4 + i * 0.2, 4, 10, 8)])
		total += Time.get_ticks_usec() - t
	print("RESULT clearance during a drag, main thread | %.2f ms per step" % (total / 40000.0))
	_cover.clear_clearance(&"draft")
	t = Time.get_ticks_usec()
	for i in 30:
		CoverPlanter.grow(_cover.site_for(Vector2i(i % 6, 0)))
	print("RESULT one tile grown, worker | %.2f ms" % ((Time.get_ticks_usec() - t) / 30000.0))
	_end()
