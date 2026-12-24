extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/exercise.gd"
## Shared by the BM8.5 gate probes: what is drawn of every plant, and the Garden card's buttons.


func grown() -> void:
	for i in 400:
		await frames(2)
		if not ClimberView.ensure().is_busy():
			break
	await frames(4)


func nodes(under: Node) -> Array:
	var holder := under.get_node_or_null(ClimberView.HOLDER) if under != null else null
	return holder.get_children() if holder != null else []


## [clusters, clusters or stems in an opening, digest of the leaves, root in the world] of a drawn plant.
func facts(node: Node) -> Array:
	var out := ClimberGrowth.dress(node.bones, node.plant)
	var reach: float = node.bones["kind"]["reach"]
	var inside := 0
	for hole: Variant in node.sheet["holes"]:
		var box: PackedVector2Array = hole if hole is PackedVector2Array else PackedVector2Array([hole.position, Vector2(hole.end.x, hole.position.y), hole.end, Vector2(hole.position.x, hole.end.y)])
		for part: String in ["leaves", "blooms"]:
			var rows: PackedFloat32Array = out[part]
			for i in range(0, rows.size(), 8):
				var at := Vector2(rows[i], rows[i + 1])
				inside += int(Geometry2D.is_point_in_polygon(at, box) or ProtectionMap.edge_distance(box, at, true) < rows[i + 4] * reach - 0.002)
		for stem: Dictionary in out["stems"]:
			for point: Vector3 in stem["points"]:
				inside += int(Geometry2D.is_point_in_polygon(Vector2(point.x, point.y), box))
	return [(out["leaves"] as PackedFloat32Array).size() / 8, inside, hash([out["leaves"], out["blooms"], out["tips"]])]


func draft() -> Array:
	return nodes(builder._model).map(facts)


## The plants of the standing house: what is drawn, and where in the world.
func town(id: StringName = home_id) -> Array:
	var node: Node3D = lane.registry._planted.get(id, {}).get("node")
	return [nodes(node).map(facts), node.global_transform] if is_instance_valid(node) else [[], null]


## Every plant in the city, wherever it hangs. A closed builder keeps its last model, plants
## and all, in its own hidden view; that is not counted.
func everywhere() -> int:
	var out := 0
	for holder in main.get_node("%World").find_children(ClimberView.HOLDER, "", true, false):
		if not holder.is_queued_for_deletion():
			out += holder.get_child_count()
	return out


func clean(text: String, all: Array) -> void:
	for one: Array in all:
		check(one[0] > 5 and one[1] == 0, "%s: %d clusters, %d in an opening" % [text, one[0], one[1]])


func spots() -> Array:
	return session.plan.plants().map(func(p: Dictionary) -> Array: return [p["row"]["id"], p["row"]["species"], p["spot"]["key"], p["spot"]["status"], p["spot"]["root_m"]])


func garden(tab: StringName) -> Control:
	var card: Control = hud._garden
	if not card.visible:
		key(KEY_G)
		await frames(20)
	await press(card.tab_buttons[tab], "tab %s" % tab)
	return card


## A slider set with the mouse, 0 to 1 of its length.
func slide(slider: HSlider, share: float) -> void:
	await seen(slider)
	var rect := slider.get_global_rect()
	await click(rect.position + Vector2(8.0 + (rect.size.x - 16.0) * share, rect.size.y * 0.5))
	await frames(25)


func tab_of(control: Control) -> void:
	for id: Variant in panel().tabs:
		if (panel().tabs[id][1] as Node).is_ancestor_of(control):
			await press(panel().tabs[id][0], "tab %s" % id)


func on_screen(words: Array) -> Array:
	var out := []
	for l: Label in hud.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and words.any(func(w: String) -> bool: return w in l.text):
			out.append(l.text)
	return out
