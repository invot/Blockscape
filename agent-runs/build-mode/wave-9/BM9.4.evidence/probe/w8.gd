extends "res://agent-runs/build-mode/wave-8/BM8.5.evidence/probe/old.gd"
## A Wave 8 city and designs, with trellises and climbers: w8.gd make (in an export of the tag
## build-mode-wave-9-start) | read (here, same user folder). Also what is drawn: shells and leaves.


func furnished(i: int) -> BlockPlan:
	var session := BlockSession.new()
	session.plan = super(i)
	session.selected = int(session.plan.masses[0]["id"])
	session.request_action(&"add_attachment", {"preset": &"trellis_wall"})
	session.request_action(&"add_climber", {"species": "rose" if i % 2 else "clematis"})
	return session.plan


func shell(made: BuildingBlueprint) -> int:
	var mesh := BuildingShellBuilder.build_mesh(made)
	var out := []
	for i in mesh.get_surface_count():
		out.append(hash(mesh.surface_get_arrays(i)))
	return hash(out)


func leaves(home: BuildingInstance) -> Array:
	var node: Node3D = lane.registry._planted.get(home.id, {}).get("node")
	var holder := node.get_node_or_null(ClimberView.HOLDER) if is_instance_valid(node) else null
	var out := []
	if holder != null:
		for plant in holder.get_children():
			var drawn := ClimberGrowth.dress(plant.bones, plant.plant)
			out.append([(drawn["leaves"] as PackedFloat32Array).size() / 8, hash(drawn["leaves"])])
	return out


func run() -> void:
	await super()
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	for i in 600:
		await frames(2)
		if not ClimberView.ensure().is_busy():
			break
	await frames(20)
	var said := {}
	var planted := 0
	for home: BuildingInstance in lane.registry.get_all():
		said[str(home.id)] = [shell(home.blueprint), leaves(home)]
		planted += leaves(home).size()
	for made: BuildingBlueprint in BlueprintLibrary.list_user():
		said["design " + str(made.id)] = [shell(made), []]
	if arg(1) == "make":
		FileAccess.open("user://old_drawn.txt", FileAccess.WRITE).store_string(var_to_str(said))
		print("RESULT drawn: %d shells, %d plants" % [said.size(), planted])
		return
	var was: Dictionary = str_to_var(FileAccess.get_file_as_string("user://old_drawn.txt"))
	var same := [0, 0]
	for id: String in was:
		same[0] += int(said.has(id) and said[id][0] == was[id][0])
		same[1] += int(said.has(id) and said[id][1] == was[id][1])
		if said.get(id) != was[id]:
			print("INFO drawn otherwise %s: %s, now %s" % [id, was[id], said.get(id)])
	check(same[0] == was.size(), "%d of %d shells drawn as before" % [same[0], was.size()])
	check(same[1] == was.size() and planted > 0, "%d of %d with the same leaves, %d plants" % [same[1], was.size(), planted])
	var pieces: Object = lane.registry._details
	check(pieces == null or pieces.count() == 0, "no generated details on any of them")
