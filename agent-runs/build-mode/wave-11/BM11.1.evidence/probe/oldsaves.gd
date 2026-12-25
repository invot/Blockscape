extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Opens copies of older saves and compares what the player owns with the file, then saves, opens again
## and compares once more. oldsaves.gd <folder with .res copies>. Writes only to user:// (scratch APPDATA).

const KEEP := {&"parcels": ["parcels", "communities"], &"buildings": ["instances"], &"roads": ["nodes", "segments"],
	&"economy": ["balance_cents"], &"props": ["props"], &"fences": ["fences"], &"climbers": ["plants"]}


func run() -> void:
	await start_sandbox(false)
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	var folder := arg(1)
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".res"):
			continue
		var game := ResourceLoader.load(folder.path_join(file), "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
		var code := SaveService.load_from(folder.path_join(file))
		await frames(60)
		check(code == OK, "%s opens (%d)" % [file, code])
		if code != OK:
			continue
		var now := SaveService.collect_save()
		_compare(file, game.sections, now.sections)
		check(SaveService.save_slot(&"again") == OK and SaveService.load_slot(&"again") == OK, "%s saved and opened again" % file)
		await frames(30)
		_compare(file + " again", now.sections, SaveService.collect_save().sections)


func _compare(file: String, was: Dictionary, now: Dictionary) -> void:
	var counts := []
	for id: StringName in KEEP:
		for key: String in KEEP[id]:
			var a: Variant = (was.get(id, {}) as Dictionary).get(key)
			var b: Variant = (now.get(id, {}) as Dictionary).get(key)
			if a == null:
				continue
			counts.append("%s %s" % [key, (a as Array).size() if a is Array else a])
			var what := _differs(a, b, key)
			if not what.is_empty():
				check(false, "%s: %s" % [file, what])
	print("RESULT %s | %s" % [file, ", ".join(counts)])


## The first thing the file had that is different now. New keys are not a difference.
func _differs(a: Variant, b: Variant, where: String) -> String:
	if a is Array and b is Array:
		if a.size() != b.size():
			return "%s: %d rows, now %d" % [where, a.size(), b.size()]
		for i in a.size():
			var what := _differs(a[i], b[i], "%s[%d]" % [where, i])
			if not what.is_empty():
				return what
		return ""
	if a is Dictionary and b is Dictionary:
		for key: Variant in a:
			var what := _differs(a[key], b.get(key), "%s.%s" % [where, key]) if b.has(key) else "%s.%s is gone" % [where, key]
			if not what.is_empty():
				return what
		return ""
	return "" if str(a) == str(b) else "%s: %s, now %s" % [where, str(a).left(60), str(b).left(60)]
