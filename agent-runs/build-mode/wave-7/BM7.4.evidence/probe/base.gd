extends "res://agent-runs/build-mode/wave-7/BM7.3.evidence/mouse.gd"
## Shared by the BM7.4 probes: a house on a sloping lot, worked by mouse and keys.

const Family := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
var faults := 0


func check(ok: bool, what: String) -> void:
	faults += 0 if ok else 1
	super(ok, what)


## `fall` metres a metre; positive falls away behind the houses. The whole district.
func slope(fall: float, lot: ZoneParcel) -> void:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var middle := lot.get_centroid()
	var up := lot.frontage_dir.normalized() * fall
	var size := canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(size * size)
	for i in values.size():
		var at := canvas.pixel_to_world(i % size, i / size)
		values[i] = canvas.get_height_at(at.x, at.y) + 4.0 + clampf(up.dot(at - middle), -4.0, 4.0) # above the water
	canvas.set_height_region(Rect2i(0, 0, size, size), values)
	canvas.flush_all()


func styled(rows: Array, family: StringName = &"suburban") -> BlockPlan:
	var plan := design("Gate house", rows)
	Family.set_family(plan, family, {"scope": &"building", "part": 1, "surface": {}})
	plan.rebuild_cells()
	return plan


func home() -> BuildingInstance:
	return lane.registry.get_instance(home_id)


func funds() -> int:
	return EconomyManager.get_balance_cents()


## Close the builder; the city shows again.
func leave() -> void:
	if is_instance_valid(builder) and builder.visible:
		session.request_action(&"close")
		await frames(40)


func far_look(at: Vector3, turn: float, away: float, high: float) -> void:
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	camera.set_process(false)
	camera.set_physics_process(false)
	camera.global_position = at + Vector3(sin(turn) * away, high, -cos(turn) * away)
	camera.look_at(at)
	await frames(25)


func buttons_seen(where: Node) -> Array:
	var out := []
	for b: Button in where.find_children("*", "Button", true, false):
		if b.is_visible_in_tree():
			out.append("%s|%s" % [b.name if not str(b.name).begins_with("@") else "", b.text if b.text != "" else b.tooltip_text])
	return out


## Press the visible builder button with this text.
func press_text(text: String) -> bool:
	for b: Button in hud.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text == text and not b.disabled:
			await press(b, text)
			return true
	check(false, "button '%s'" % text)
	return false


## A design's attachments without what is worked out.
func rows_of(id: StringName) -> Array:
	return lane.registry.get_instance(id).blueprint.blocks.get("attachments", [])


func issues_of(id: int) -> Array:
	return session.plan.platform(id).get("issues", []).map(func(i: Dictionary) -> String: return "%s/%s: %s" % [i["code"], i["severity"], i["reason"]])
