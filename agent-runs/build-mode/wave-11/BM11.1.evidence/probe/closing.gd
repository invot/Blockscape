extends "play.gd"
## Closing the window with unsaved work: the game asks; Cancel keeps it, "Don't save" ends it. The run must
## end WITHOUT "RESULT finished", with "INFO leaves" and exit 0.

var last := false


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		print("INFO leaves, as asked: %s" % last)


func run() -> void:
	await begin()
	await town(2)
	check(SaveService.is_dirty(), "there is unsaved work")
	for answer: String in ["Cancel", "Don't save"]:
		get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
		await frames(20)
		await picture("close_asks")
		last = answer != "Cancel"
		check(await press_button(answer), "it asks: %s" % answer)
		await frames(40)
	check(false, "the game still runs")
