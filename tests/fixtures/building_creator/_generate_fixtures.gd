extends SceneTree
## One-shot generator for the BC6.4 `.tres` fixtures. Run once, then delete.
##
## This stub references no project class at parse time: a `-s` main script is
## compiled before the autoload globals exist, so the fixture module is loaded
## from inside `_initialize()` after one frame, exactly like tests/run_tests.gd.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s \
##       res://tests/fixtures/building_creator/_generate_fixtures.gd


func _initialize() -> void:
	await process_frame
	var fixtures: GDScript = load("res://tests/fixtures/building_creator/bc64_fixtures.gd")
	if fixtures == null:
		printerr("cannot load the fixture module")
		quit(1)
		return
	var report: Dictionary = fixtures.write_fixture_assets()
	print("fixtures: ", report)
	quit(0 if bool(report.get("ok", false)) else 1)
