extends "res://agent-runs/build-mode/wave-6/BM6.5.evidence/probe/links.gd"
## Scenario E in the district: random edits of every kind (houses, moves, demolition, streets, paths,
## fences, gates, links, land, planting, climbers) until the history has been full for `more` steps, then
## all the way back, forward, saved, loaded twice, edited again and switched between modes.
## The whole world is compared after every single step. history.gd <seed> [more] [close]: close sends
## the window's close request right after a load

var store: ClimberStore
var phase := "start"
var commands: Array[EditorCommand] = []
var full := 0 ## steps after which the oldest one had to go


func run() -> void:
	dice.seed = int(arg(1, "1"))
	await setup(Rect2(-90, 20, 180, 150), Vector2(26, 34), 900_000_000)
	store = ServiceLocator.get_service(&"climbers")
	for i in 4:
		var free := lots()
		build_on(free[dice.randi() % free.size()], house_plan())
	CommandStack.clear()
	await calm()
	history = [world()]
	var done := {}
	var tries := 0
	while full < int(arg(2, "10")) and tries < 600:
		tries += 1
		var kind := (await step()).left(24)
		done[kind] = int(done.get(kind, 0)) + 1
	print("INFO %d tries, did %s" % [tries, done])
	check(CommandStack.get_undo_count() == 100, "%d steps kept, %d older ones dropped" % [CommandStack.get_undo_count(), full])
	for round in 2:
		var back := 0
		while CommandStack.undo():
			back += 1
			await match_history("back")
		check(back == 100 and not CommandStack.can_undo(), "%d steps back" % back)
		var forth := 0
		while CommandStack.redo():
			forth += 1
			await match_history("forward")
		check(forth == 100 and not CommandStack.can_redo(), "%d steps forward" % forth)
	await audit("all redone")
	var before := world()
	phase = "reload"
	for round in 2:
		check(SaveService.save_slot(&"history") == OK and SaveService.load_slot(&"history") == OK, "saved and loaded %d" % round)
		if arg(3) == "close":
			get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
		await frames(60)
		parts()
		network = RoadService.get_network()
		bind()
		store = ServiceLocator.get_service(&"climbers")
		await calm()
		compare(before, world(), "after reload %d" % round)
		check(not CommandStack.can_undo() and not CommandStack.can_redo(), "a loaded district starts without a history")
	phase = "modes"
	for i in 30:
		GameState.set_mode(GameState.MODE_ORDER[i % GameState.MODE_ORDER.size()])
		await frames(3)
	await calm()
	compare(before, world(), "after 30 mode switches")
	phase = "edits after the reload"
	history = [world()]
	commands = []
	var again := 0
	for i in 60:
		var was := CommandStack.get_undo_count()
		await step()
		again += 1 if CommandStack.get_undo_count() > was else 0
		if again >= 8:
			break
	while CommandStack.undo():
		await match_history("back after the reload")
	check(again >= 8, "edited again after the reload, %d steps, and back" % again)
	phase = "done"
	print("RESULT history seed %s: %d faults" % [arg(1, "1"), faults])


## Who ends the process: a window close request, or something in the game.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		print("INFO CLOSE REQUEST during '%s', unsaved: %s" % [phase, SaveService.is_dirty()])
	elif what == NOTIFICATION_EXIT_TREE:
		print("INFO leaves the tree during '%s'" % phase)


func world() -> Dictionary:
	var out := super()
	out["cover"] = hash(TerrainService.get_canvas().cover.get_data())
	out["climbers"] = var_to_str(store.save_state())
	return out


## With a full history the oldest step goes when a new one comes, also when a probe step commits
## and takes back: `commands` says which remembered world belongs to the bottom of the stack.
func note(what: String, count: int) -> void:
	align()
	trail.append(what)
	await calm()
	var now := CommandStack.get_undo_count()
	if now != mini(count + 1, 100):
		fault("%s: %d steps, want %d" % [what, now, mini(count + 1, 100)])
	history.resize(now)
	history.append(world())
	commands = CommandStack._undo.duplicate()


func match_history(what: String) -> void:
	align()
	await super(what)


func align() -> void:
	if not CommandStack.can_undo() or commands.find(CommandStack._undo[0]) < 1:
		return
	while commands[0] != CommandStack._undo[0]:
		commands.pop_front()
		history.pop_front()
		full += 1


func step() -> String:
	if dice.randf() < 0.75:
		return await super()
	var count := CommandStack.get_undo_count()
	var kind: String = ["brush", "climber", "climber", "prune", "uproot"][dice.randi() % 5]
	var command: EditorCommand = null
	var plants := store.get_plants()
	match kind:
		"brush":
			var a := spot()
			var mode: String = ["Woodland", "Mixed planting", "Orchard", "Clearing"][dice.randi() % 4]
			if not stroke(mode, a, a + Vector2(dice.randf_range(-25, 25), dice.randf_range(-25, 25))):
				return "brush refused"
			await note("brush " + mode, count)
			return kind
		"climber":
			var walls := store.surfaces_near(Rect2(-100, 0, 200, 190))
			if walls.is_empty():
				return "none"
			var wall: Dictionary = walls[dice.randi() % walls.size()]
			command = store.plant(["ivy", "rose", "clematis", "grape"][dice.randi() % 4], ClimberRules.host_on(wall, dice.randf_range(0.5, 6.0)))
		"prune":
			if not plants.is_empty():
				command = store.change(ClimberRules.pruned(plants[dice.randi() % plants.size()], Vector2(0.5, 0.6), 0.4), "Prune")
		"uproot":
			if not plants.is_empty():
				command = store.remove(StringName(str(plants[dice.randi() % plants.size()]["id"])))
	if command == null:
		return kind + " none"
	if not CommandStack.commit(command):
		return kind + " refused"
	await note(kind, count)
	return kind
