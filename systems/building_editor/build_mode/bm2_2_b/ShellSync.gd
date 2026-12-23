extends RefCounted
## Build mode BM2.2: the detailed Studio changes a block design's roof, wall finish, use
## or name without touching its geometry. The building is drawn from its block plan, so
## the plan takes the same change (audit finding R4). A geometry edit in the Studio makes
## the shell a detailed one, which carries no plan at all.

const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const ROOFS: Array[StringName] = [&"flat", &"gable", &"hip", &"mansard", &"parapet"]
const FINISHES := {&"brick": "brick", &"timber": "siding", &"concrete": "stone", &"render": "paint"}


## `shell` has the new values, `before` is the design as it was opened.
static func follow(shell: BuildingBlueprint, before: BuildingBlueprint) -> void:
	var plan := BlockPlan.from_dict(shell.blocks)
	if plan == null:
		return
	var changed := plan.name != shell.name or plan.use_tag != shell.use_tag or plan.facade != shell.facade_material_id
	plan.name = shell.name
	plan.use_tag = shell.use_tag
	plan.facade = shell.facade_material_id
	if shell.roof_type != before.roof_type:
		changed = true
		_roof(plan, ROOFS[int(shell.roof_type)])
	if shell.facade_material_id != before.facade_material_id:
		_finish(plan, shell.facade_material_id)
	if changed:
		plan.rebuild_cells()
		shell.blocks = plan.to_dict()


static func _roof(plan: BlockPlan, roof: StringName) -> void:
	plan.roof = roof
	if not plan.massed:
		for cell: Vector3i in plan.cells:
			if not plan.has(cell + Vector3i.UP):
				plan.cells[cell]["r"] = &""
		return
	for mass in plan.masses:
		mass["roof"] = String(roof)
		if plan.is_styled(mass):
			Choices.set_part(plan, int(mass["id"]), "roof", String(roof), BuildDetail.CUSTOM)


## The colour stays; the surface becomes the one that was picked.
static func _finish(plan: BlockPlan, facade: StringName) -> void:
	var finish: String = FINISHES.get(facade, "paint")
	for mass in plan.masses:
		mass["material"] = finish
		if plan.is_styled(mass):
			var paint := str(mass["paint"])
			Choices.set_part(plan, int(mass["id"]), "wall", paint if finish == "paint" else "%s|%s" % [finish, paint], BuildDetail.CUSTOM)
