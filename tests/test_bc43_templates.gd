extends "res://tests/TestCase.gd"
## BC4.3 — variant, colorway and template persistence.
##
## Acceptance covered: a template saves and reopens through the existing
## Resource library paths with no stock write; variants share plan, story ids and
## heights while a variant may change roof, facade and attachments; switching
## Shared -> Custom -> Shared parks the custom layout and back; a colorway remaps
## named material slots only and leaves the geometry signature alone; missing ids
## resolve through the stored selection or refuse with a stable code; duplicated
## variants own their rows; legacy library files stay usable; a malformed import
## is refused; and a reopened placed blueprint keeps the variant it was placed
## with.
##
## The fixtures drive the real entry points: ExteriorAssembly.assemble() builds a
## shell, BlueprintLibrary saves it, TemplateSchema transforms the record and
## VariantResolver resolves it. Nothing is mocked.

var _ids_baseline: Dictionary = {}
var _saved_ids: Array[StringName] = []
var _serial := 0


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	_serial = 0
	var result: Dictionary = super()
	for id in _saved_ids:
		BlueprintLibrary.delete_user(id)
	_saved_ids.clear()
	Ids.restore(_ids_baseline)
	return result


# --- fixtures ----------------------------------------------------------------


func _unique_id(tag: String) -> StringName:
	_serial += 1
	return StringName("bp_bc43_%s_%d_%d" % [tag, OS.get_process_id(), _serial])


func _opening_row(opening_id: String, width: float = 1.2) -> Dictionary:
	return {
		"opening_id": opening_id,
		"kind": "window",
		"family": "residential",
		"anchor": {
			"source": "block_a",
			"source_kind": "block",
			"side": 0,
			"t": 0.5,
			"face": "outward",
			"offset_m": 3.0,
			"witness": {"start": [0.0, 0.0], "end": [8.0, 0.0], "length": 8.0},
		},
		"width": width,
		"height": 1.2,
		"sill": 1.0,
		"depth": 0.09,
		"trim": "trim_flat_90",
		"frame": "frame_timber",
		"glass": "glass_clear",
		"state": "placed",
		"outcome": "kept",
		"reason": "",
		"reason_code": "",
	}


## One 8 x 6 m storey with a gable roof, assembled through the real BC2.1 path.
func _blueprint(tag: String) -> BuildingBlueprint:
	var story := {
		"story_id": "story_a",
		"height": 3.0,
		"blocks": [{"block_id": "block_a", "rect": Rect2(0.0, 0.0, 8.0, 6.0)}],
		"components": [],
		"features": {"openings": [_opening_row("open_a")]},
	}
	var draft := {
		"title": "Garden Terrace",
		"stories": [story],
		"features": {"site": []},
		"options": {
			"roof": "GABLE",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"id": String(_unique_id(tag)),
		},
	}
	return ExteriorAssembly.assemble(draft)["blueprint"] as BuildingBlueprint


## Capture the shell, then add a second variant (hip, render) and a second
## colorway (slate: block walls, timber frames).
func _template(blueprint: BuildingBlueprint) -> Dictionary:
	var captured := BlueprintLibrary.capture_template(blueprint, "Garden Terrace")
	check_true(bool(captured["ok"]), "the shell captures as a template: %s" % captured["reason"])
	if not bool(captured["ok"]):
		return {}
	var record: Dictionary = captured["template"]
	# Template ids come from the process-local counter, so two suites sharing
	# user:// at once would mint the same id and resolve each other's file. Tie
	# the handle to the process-owned blueprint id, like the .tres name itself.
	record["template_id"] = "tmpl_" + String(blueprint.id).trim_prefix("bp_")
	var added := TemplateSchema.add_variant(record, "Render hip", &"HIP", &"render",
		TemplateSchema.LAYOUT_SHARED)
	check_true(bool(added["ok"]), "a second variant is added: %s" % added["reason"])
	if not bool(added["ok"]):
		return record
	record = added["template"]
	var colorways: Array = record["colorways"]
	colorways.append({
		"colorway_id": String(Ids.next(&"cw")),
		"name": "Slate",
		"slots": {
			"wall_field": "masonry_block",
			"trim": "masonry_block",
			"frame": "frame_timber",
			"glass": "glass_clear",
		},
	})
	return record


func _stamped(blueprint: BuildingBlueprint, record: Dictionary) -> BuildingBlueprint:
	blueprint.authoring = TemplateSchema.attach(blueprint.authoring, record)
	blueprint.style_id = StringName(str(record.get("style_id", blueprint.style_id)))
	return blueprint


func _first_variant_id(record: Dictionary) -> StringName:
	var rows := TemplateSchema.variants(record)
	if rows.is_empty():
		return &""
	return StringName(str(rows[0]["variant_id"]))


func _second_variant_id(record: Dictionary) -> StringName:
	var rows := TemplateSchema.variants(record)
	if rows.size() < 2:
		return &""
	return StringName(str(rows[1]["variant_id"]))


func _id_set(record: Dictionary, key: String, id_key: String) -> Dictionary:
	var out := {}
	for raw in record.get(key, []) as Array:
		if raw is Dictionary:
			out[str((raw as Dictionary).get(id_key, ""))] = true
	return out


## The width of the first opening on a story, read back through BC3.2's reader so
## the projection is proven to be in the shape the facade module expects.
func _opening_width(blueprint: BuildingBlueprint, story_id: String) -> float:
	var rows := _opening_rows(blueprint, story_id)
	if rows.is_empty():
		return 0.0
	return float(rows[0]["width"])


func _opening_rows(blueprint: BuildingBlueprint, story_id: String) -> Array[Dictionary]:
	if blueprint == null or not blueprint.has_authoring():
		return []
	for raw in blueprint.authoring.get("stories", []) as Array:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		if str(story.get("story_id", "")) != story_id:
			continue
		return FacadeOpenings.read(story)
	return []


func _finish_count(blueprint: BuildingBlueprint, story_id: String) -> int:
	for raw in blueprint.authoring.get("stories", []) as Array:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		if str(story.get("story_id", "")) != story_id:
			continue
		return FacadeFinishes.read(story).size()
	return 0


func _attachment(placement_id: String, story_id: String) -> Dictionary:
	var placement := DetailPlacement.create(&"porch", StringName(story_id),
		DetailPlacement.ANCHOR_SLAB, Vector2(0.0, 0.0), &"block_a")
	placement.id = StringName(placement_id)
	placement.width = 3.0
	placement.depth = 1.5
	return placement.to_dict()


func _attachment_count(blueprint: BuildingBlueprint, story_id: String) -> int:
	for raw in blueprint.authoring.get("stories", []) as Array:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		if str(story.get("story_id", "")) != story_id:
			continue
		return ExteriorDetails.decode_bucket((story.get("features", {}) as Dictionary).get(
			String(ExteriorDetails.BUCKET_KEY), [])).size()
	return 0


func _keep(saved: Dictionary) -> BuildingBlueprint:
	var id := StringName(str(saved.get("blueprint_id", "")))
	if not String(id).is_empty() and not _saved_ids.has(id):
		_saved_ids.append(id)
	return BlueprintLibrary.load_blueprint(id)


func _legacy_dict() -> Dictionary:
	var data := StockBlueprints.default_blueprint().to_dict()
	data.erase("authoring")
	data["save_version"] = 1
	return data


# --- save, reopen, browse ----------------------------------------------------


func test_a_template_saves_through_the_library_and_reopens() -> void:
	var blueprint := _blueprint("save")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var saved := BlueprintLibrary.save_template(blueprint, record)
	check_true(bool(saved["ok"]), "the template saves: %s" % saved["reason"])
	if not bool(saved["ok"]):
		return
	var reloaded := _keep(saved)
	check_true(reloaded != null, "the template reads back from the library")
	if reloaded == null:
		return
	check_eq(StringName(str(saved["blueprint_id"])), blueprint.id, "the template keeps the design id")
	check_false(FileAccess.file_exists("res://assets/blueprints/%s.tres" % String(blueprint.id)),
		"no stock file is written")
	check_true(reloaded.has_authoring(), "the authoring block is still there")
	check_eq(int(reloaded.authoring.get("version", 0)), BuildingBlueprint.AUTHORING_VERSION,
		"the authoring version is intact")
	var stored := TemplateSchema.read(reloaded)
	check_true(not stored.is_empty(), "the record survives the .tres round trip")
	if stored.is_empty():
		return
	check_eq(str(stored["template_id"]), str(record["template_id"]), "the template id is stable")
	check_eq((stored["variants"] as Array).size(), 2, "both variants survive")
	check_eq((stored["colorways"] as Array).size(), 2, "both colorways survive")
	var selection := TemplateSchema.selected(stored)
	check_eq(selection["variant_id"], str((record["selected"] as Dictionary)["variant_id"]),
		"the selected variant persists")
	check_eq(selection["colorway_id"], str((record["selected"] as Dictionary)["colorway_id"]),
		"the selected colorway persists")

	var row := BlueprintLibrary.template_row(blueprint.id)
	check_eq(StringName(str(row["template_id"])), StringName(str(record["template_id"])),
		"the browse row finds the template")
	check_eq(int(row["variant_count"]), 2, "the browse row counts the variants")
	check_eq(int(row["colorway_count"]), 2, "the browse row counts the colorways")
	check_eq((row["variants"] as Array).size(), 2, "the browse row lists every variant")
	check_true(BlueprintLibrary.list_templates().size() >= 1, "the library lists the template")

	# BC6.1 can hold either handle the row publishes.
	var by_handle := BlueprintLibrary.resolve_template(StringName(str(row["template_id"])))
	check_true(bool(by_handle["ok"]), "the published template id resolves: %s" % by_handle["reason"])
	check_eq(by_handle["template_id"], StringName(str(row["template_id"])),
		"the published template id round-trips")
	check_false(BlueprintLibrary.template_row(StringName(str(row["template_id"]))).is_empty(),
		"the published template id finds the row")

	var renamed := BlueprintLibrary.rename_template(blueprint.id, "Renamed Terrace")
	check_true(bool(renamed["ok"]), "the template renames: %s" % renamed["reason"])
	check_eq(str(BlueprintLibrary.template_row(blueprint.id)["name"]), "Renamed Terrace",
		"the stored name changed")
	check_false(bool(BlueprintLibrary.rename_template(blueprint.id, "   ")["ok"]),
		"an empty name is refused")

	# A legacy shell is not a template and never gains a browse row.
	check_true(BlueprintLibrary.template_row(StockBlueprints.TERRACE_ID).is_empty(),
		"a legacy stock shell has no template row")


# --- variants share the shape ------------------------------------------------


func test_variants_share_plan_and_heights_but_change_roof_and_style() -> void:
	var blueprint := _blueprint("share")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var first := VariantResolver.resolve_record(blueprint, record, _first_variant_id(record))
	var second := VariantResolver.resolve_record(blueprint, record, _second_variant_id(record))
	check_true(bool(first["ok"]), "the first variant resolves: %s" % first["reason"])
	check_true(bool(second["ok"]), "the second variant resolves: %s" % second["reason"])
	if not bool(first["ok"]) or not bool(second["ok"]):
		return
	check_eq(first["story_ids"], second["story_ids"], "both variants share the story ids")
	check_eq(first["heights"], second["heights"], "both variants share the story heights")
	var a: BuildingBlueprint = first["blueprint"]
	var b: BuildingBlueprint = second["blueprint"]
	check_true(a != b, "each resolve is an independent blueprint")
	check_eq(a.floors.size(), b.floors.size(), "both variants have the same floor count")
	check_eq(a.get_floor_slab(0), b.get_floor_slab(0), "the slab is identical")
	check_eq(a.floors[0].walls.size(), b.floors[0].walls.size(), "the wall count is identical")
	var walls_moved := 0
	for index in a.floors[0].walls.size():
		if a.floors[0].walls[index].start_pt != b.floors[0].walls[index].start_pt:
			walls_moved += 1
		if a.floors[0].walls[index].end_pt != b.floors[0].walls[index].end_pt:
			walls_moved += 1
	check_eq(walls_moved, 0, "no variant moves a shared wall")
	check_eq(first["roof"], &"GABLE", "the first variant keeps the design roof")
	check_eq(second["roof"], &"HIP", "the second variant changes its roof")
	check_eq(a.roof_type, BuildingBlueprint.RoofType.GABLE, "the resolved roof is the variant roof")
	check_eq(b.roof_type, BuildingBlueprint.RoofType.HIP, "the second resolved roof is hip")
	check_eq(second["facade"], &"render", "the second variant changes the facade")
	check_eq(b.facade_material_id, &"render", "the resolved blueprint carries the facade")
	check_eq(second["style_id"], StringName(str(record["style_id"])),
		"a variant carries the template's stable style id")
	check_true(int(a.calculate_base_cost()) > 0, "the resolved shell still prices in cents")

	# A variant may carry its own exterior style id.
	var styled := record.duplicate(true)
	var styled_index := TemplateSchema.variant_index(styled, _second_variant_id(record))
	((styled["variants"] as Array)[styled_index] as Dictionary)["style_id"] = "style_rendered_hip"
	var styled_resolved := VariantResolver.resolve_record(blueprint, styled, _second_variant_id(record))
	check_true(bool(styled_resolved["ok"]), "a restyled variant resolves")
	check_eq(styled_resolved["style_id"], &"style_rendered_hip", "the variant style id is published")
	check_eq(styled_resolved["blueprint"].style_id, &"style_rendered_hip",
		"the style id reaches the blueprint")

	# Exterior attachments are per variant: one carries a porch, the other does not.
	var with_porch := record.duplicate(true)
	var porch_index := TemplateSchema.variant_index(with_porch, _second_variant_id(record))
	var porch_variant: Dictionary = (with_porch["variants"] as Array)[porch_index]
	(porch_variant["attachments"] as Array).append(_attachment("detail_porch_a", "story_a"))
	var porch_resolved := VariantResolver.resolve_record(blueprint, with_porch, _second_variant_id(record))
	check_true(bool(porch_resolved["ok"]), "the variant with a porch resolves")
	check_eq(_attachment_count(porch_resolved["blueprint"], "story_a"), 1, "the porch is on the variant")
	check_eq((porch_resolved["attachments"] as Array).size(), 1, "the attachment is published")
	var plain_resolved := VariantResolver.resolve_record(blueprint, with_porch, _first_variant_id(record))
	check_true(bool(plain_resolved["ok"]), "the variant without a porch resolves")
	check_eq(_attachment_count(plain_resolved["blueprint"], "story_a"), 0,
		"the other variant gets no porch")

	# Resolving never aliases the library resource.
	var before := str(blueprint.authoring)
	first["blueprint"].authoring["stories"] = []
	check_eq(str(blueprint.authoring), before, "resolving never mutates the library resource")


# --- shared and custom openings ---------------------------------------------


func test_shared_and_custom_openings_park_the_custom_layout() -> void:
	var blueprint := _blueprint("layout")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var variant_id := _first_variant_id(record)
	var custom := TemplateSchema.set_layout(record, variant_id, TemplateSchema.LAYOUT_CUSTOM)
	check_true(bool(custom["ok"]), "the variant switches to custom")
	if not bool(custom["ok"]):
		return
	var custom_record: Dictionary = custom["template"]
	var variant := TemplateSchema.find_variant(custom_record, variant_id)
	var parked_map: Dictionary = variant["custom_openings"]
	check_eq((parked_map["story_a"] as Array).size(), 1, "custom starts from a deep copy of shared")
	check_almost(float(((parked_map["story_a"] as Array)[0] as Dictionary)["width"]), 1.2, 0.0001,
		"the copied row keeps the shared width")

	# Move and resize the custom row, in place, on the record.
	var custom_index := TemplateSchema.variant_index(custom_record, variant_id)
	var variant_ref: Dictionary = (custom_record["variants"] as Array)[custom_index]
	var row_ref: Dictionary = ((variant_ref["custom_openings"] as Dictionary)["story_a"] as Array)[0]
	row_ref["width"] = 2.0
	row_ref["anchor"] = {
		"source": "block_a", "source_kind": "block", "side": 0, "t": 0.8,
		"face": "outward", "offset_m": 4.8,
		"witness": {"start": [0.0, 0.0], "end": [8.0, 0.0], "length": 8.0},
	}
	var shared_width := float(((custom_record["shared_openings"] as Dictionary)["story_a"] as Array)[0]["width"])
	check_almost(shared_width, 1.2, 0.0001, "the shared row did not move with the custom one")

	var custom_resolved := VariantResolver.resolve_record(blueprint, custom_record, variant_id)
	check_true(bool(custom_resolved["ok"]), "the custom layout resolves")
	check_eq(custom_resolved["openings_layout"], TemplateSchema.LAYOUT_CUSTOM, "the layout is custom")
	check_almost(_opening_width(custom_resolved["blueprint"], "story_a"), 2.0, 0.0001,
		"custom resolves the edited width")

	var back := TemplateSchema.set_layout(custom_record, variant_id, TemplateSchema.LAYOUT_SHARED)
	check_true(bool(back["ok"]), "the variant switches back to shared")
	if not bool(back["ok"]):
		return
	var shared_variant := TemplateSchema.find_variant(back["template"], variant_id)
	check_eq(str(shared_variant["layout"]), "shared", "the layout is shared again")
	var parked_row: Dictionary = (((shared_variant["custom_openings"] as Dictionary)["story_a"] as Array)[0] as Dictionary)
	check_almost(float(parked_row["width"]), 2.0, 0.0001, "the custom row stays parked while shared")
	var shared_resolved := VariantResolver.resolve_record(blueprint, back["template"], variant_id)
	check_true(bool(shared_resolved["ok"]), "the shared layout resolves")
	check_eq(shared_resolved["openings_layout"], TemplateSchema.LAYOUT_SHARED, "the layout is shared")
	check_almost(_opening_width(shared_resolved["blueprint"], "story_a"), 1.2, 0.0001,
		"shared resolves the template width")

	var resumed := TemplateSchema.set_layout(back["template"], variant_id, TemplateSchema.LAYOUT_CUSTOM)
	var resumed_resolved := VariantResolver.resolve_record(blueprint, resumed["template"], variant_id)
	check_true(bool(resumed_resolved["ok"]), "custom resumes after the shared visit")
	check_almost(_opening_width(resumed_resolved["blueprint"], "story_a"), 2.0, 0.0001,
		"the parked edit comes back")

	# The custom-edit seam: a whole new row list can replace the custom layout.
	var moved_row := row_ref.duplicate(true)
	moved_row["width"] = 2.6
	var moved := TemplateSchema.set_custom_openings(resumed["template"], variant_id, &"story_a", [moved_row])
	check_true(bool(moved["ok"]), "custom rows can be replaced: %s" % moved["reason"])
	if bool(moved["ok"]):
		var moved_resolved := VariantResolver.resolve_record(blueprint, moved["template"], variant_id)
		check_true(bool(moved_resolved["ok"]), "the replaced custom layout resolves")
		check_almost(_opening_width(moved_resolved["blueprint"], "story_a"), 2.6, 0.0001,
			"the replaced custom row resolves its new width")
		check_almost(float((((moved["template"]["shared_openings"] as Dictionary)["story_a"] as Array)[0] as Dictionary)["width"]),
			1.2, 0.0001, "the shared rows stay untouched by a custom edit")
		var emptied := TemplateSchema.set_custom_openings(moved["template"], variant_id, &"story_a", [])
		check_true(bool(emptied["ok"]), "a custom layout may remove every opening")
		if bool(emptied["ok"]):
			var empty_resolved := VariantResolver.resolve_record(blueprint, emptied["template"], variant_id)
			check_eq(_opening_rows(empty_resolved["blueprint"], "story_a").size(), 0,
				"removing every custom opening resolves none")
	check_false(bool(TemplateSchema.set_custom_openings(resumed["template"], &"var_missing_bc43",
		&"story_a", [])["ok"]), "a missing variant refuses a custom edit")

	check_false(bool(TemplateSchema.set_layout(record, &"var_missing_bc43",
		TemplateSchema.LAYOUT_CUSTOM)["ok"]), "a missing variant refuses a layout change")


# --- colorways ---------------------------------------------------------------


func test_a_colorway_remaps_named_slots_only() -> void:
	var blueprint := _blueprint("color")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var variant_id := _first_variant_id(record)
	var colorway_rows := TemplateSchema.colorways(record)
	check_eq(colorway_rows.size(), 2, "the template carries two colorways")
	if colorway_rows.size() < 2:
		return
	var base := VariantResolver.resolve_record(blueprint, record, variant_id,
		StringName(str(colorway_rows[0]["colorway_id"])))
	var slate := VariantResolver.resolve_record(blueprint, record, variant_id,
		StringName(str(colorway_rows[1]["colorway_id"])))
	check_true(bool(base["ok"]) and bool(slate["ok"]), "both colorways resolve")
	if not bool(base["ok"]) or not bool(slate["ok"]):
		return
	check_eq(base["geometry_signature"], slate["geometry_signature"],
		"a colorway never moves the geometry signature")
	var a: BuildingBlueprint = base["blueprint"]
	var b: BuildingBlueprint = slate["blueprint"]
	check_eq(a.get_floor_slab(0), b.get_floor_slab(0), "the slab is unchanged")
	check_eq(a.floors[0].walls.size(), b.floors[0].walls.size(), "the wall count is unchanged")
	var walls_moved := 0
	for index in a.floors[0].walls.size():
		if a.floors[0].walls[index].start_pt != b.floors[0].walls[index].start_pt:
			walls_moved += 1
		if a.floors[0].walls[index].end_pt != b.floors[0].walls[index].end_pt:
			walls_moved += 1
	check_eq(walls_moved, 0, "no colorway moves a wall")
	check_eq((base["story_ids"] as Array).size(), (slate["story_ids"] as Array).size(),
		"the story count is unchanged")

	var base_slots: Dictionary = base["slots"]
	var slate_slots: Dictionary = slate["slots"]
	check_true(base_slots.is_empty(), "the default colorway names no slot")
	check_eq(a.facade_material_id, &"brick", "the default look is the variant facade")
	check_eq(str(slate_slots.get("wall_field", "")), "masonry_block",
		"the slate colorway remaps the wall field")
	check_eq(str(slate_slots.get("trim", "")), "masonry_block",
		"the slate colorway remaps the trim band")
	check_eq(str(slate_slots.get("frame", "")), "frame_timber", "the slate colorway names the frame slot")
	check_eq(slate["facade"], &"concrete",
		"the wall-field base material drives the priced facade")
	check_eq(_finish_count(b, "story_a"), 2, "the two named paint slots are written")
	check_eq(_finish_count(a, "story_a"), 0, "the default colorway writes no paint row")
	check_eq(_opening_field(b, "story_a", "frame"), "frame_timber", "the opening unit is restyled")
	check_true(a.get_signature() != b.get_signature(), "the resolved looks differ")
	check_true(int(b.calculate_base_cost()) > 0, "a colorway keeps the shell priced")

	# Two fresh resolves of one variant and colorway are byte-identical: paint
	# ids are derived, so a signature-keyed mesh cache holds.
	var fresh := VariantResolver.resolve_record(blueprint, record, variant_id,
		StringName(str(colorway_rows[1]["colorway_id"])))
	check_eq(fresh["signature"], slate["signature"], "two fresh resolves are identical")
	check_eq(fresh["geometry_signature"], slate["geometry_signature"], "two fresh resolves share the shape")

	# The colorway creation seam is real: add one, resolve it, keep the shape.
	var added := TemplateSchema.add_colorway(record, "Sand", {"wall_base": "masonry_block"})
	check_true(bool(added["ok"]), "a colorway can be added: %s" % added["reason"])
	if bool(added["ok"]):
		check_eq((added["template"]["colorways"] as Array).size(), 3, "the colorway is appended")
		var sand := VariantResolver.resolve_record(blueprint, added["template"], variant_id,
			StringName(str(added["colorway_id"])))
		check_true(bool(sand["ok"]), "the added colorway resolves: %s" % sand["reason"])
		if bool(sand["ok"]):
			check_eq(str((sand["slots"] as Dictionary).get("wall_base", "")), "masonry_block",
				"the added colorway remaps its slot")
			check_eq(sand["geometry_signature"], slate["geometry_signature"],
				"the added colorway keeps the shape")
	check_false(bool(TemplateSchema.add_colorway(record, "Bad", {"roof": "masonry_brick"})["ok"]),
		"a colorway with an unknown slot cannot be added")

	# A colorway that names a slot the catalog does not have is refused.
	var bad := record.duplicate(true)
	((bad["colorways"] as Array)[1] as Dictionary)["slots"] = {"roof": "masonry_brick"}
	var checked := TemplateSchema.validate(bad)
	check_false(bool(checked["ok"]), "an unknown material slot is refused")
	check_eq(StringName(str(checked["reason_code"])), TemplateSchema.CODE_BAD_SLOT,
		"the refusal names the slot")
	var bad_finish := record.duplicate(true)
	((bad_finish["colorways"] as Array)[1] as Dictionary)["slots"] = {"wall_field": "not_a_finish"}
	check_eq(StringName(str(TemplateSchema.validate(bad_finish)["reason_code"])),
		TemplateSchema.CODE_BAD_FINISH, "an unknown finish is refused")

	# Re-resolving the resolved shell is stable: the paint rows are reused, not
	# rewritten with fresh ids on every pass.
	var again := VariantResolver.resolve(b, variant_id, StringName(str(colorway_rows[1]["colorway_id"])))
	check_true(bool(again["ok"]), "the resolved shell resolves again")
	check_eq(again["signature"], slate["signature"], "a second pass is a no-op")
	check_eq(again["geometry_signature"], slate["geometry_signature"], "a second pass keeps the shape")


# --- missing ids -------------------------------------------------------------


func test_missing_ids_resolve_or_refuse_clearly() -> void:
	var blueprint := _blueprint("missing")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var missing := BlueprintLibrary.resolve_template(&"bp_not_there_bc43")
	check_false(bool(missing["ok"]), "an unknown template refuses")
	check_true(missing["blueprint"] == null, "a refusal carries no blueprint")
	check_eq(StringName(str(missing["reason_code"])), TemplateLibrary.CODE_BLUEPRINT_MISSING,
		"the refusal names the missing design")

	var legacy := BlueprintLibrary.resolve_template(StockBlueprints.TERRACE_ID)
	check_false(bool(legacy["ok"]), "a legacy stock shell is not a template")
	check_eq(StringName(str(legacy["reason_code"])), VariantResolver.CODE_TEMPLATE_MISSING,
		"the refusal names the missing template")

	var pretty := _blueprint("pretty")
	var unknown := VariantResolver.resolve(pretty)
	check_false(bool(unknown["ok"]), "a shell with no template refuses")
	check_eq(StringName(str(unknown["reason_code"])), VariantResolver.CODE_TEMPLATE_MISSING,
		"the refusal names the missing template record")

	var stamped := _stamped(blueprint, record)
	var unknown_variant := VariantResolver.resolve(stamped, &"var_not_there")
	check_false(bool(unknown_variant["ok"]), "an unknown variant refuses")
	check_eq(StringName(str(unknown_variant["reason_code"])), VariantResolver.CODE_VARIANT_MISSING,
		"the refusal names the missing variant")
	var unknown_colorway := VariantResolver.resolve(stamped, _first_variant_id(record), &"cw_not_there")
	check_false(bool(unknown_colorway["ok"]), "an unknown colorway refuses")
	check_eq(StringName(str(unknown_colorway["reason_code"])), VariantResolver.CODE_COLORWAY_MISSING,
		"the refusal names the missing colorway")
	check_true(unknown_variant["reason"].length() > 0, "the refusal explains itself in words")

	var stored := VariantResolver.resolve(stamped)
	check_true(bool(stored["ok"]), "an empty id resolves through the stored selection")
	check_eq(stored["variant_id"], _first_variant_id(record), "the stored variant is chosen")
	check_eq(StringName(str(stored["colorway_id"])),
		StringName(str((record["selected"] as Dictionary)["colorway_id"])),
		"the stored colorway is chosen")
	var explicit := VariantResolver.resolve(stamped, _second_variant_id(record))
	check_eq(explicit["variant_id"], _second_variant_id(record), "an explicit variant wins over the stored one")


# --- duplicated variants -----------------------------------------------------


func test_duplicated_variants_are_independent() -> void:
	var blueprint := _blueprint("dupe")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var variant_id := _first_variant_id(record)
	var custom := TemplateSchema.set_layout(record, variant_id, TemplateSchema.LAYOUT_CUSTOM)
	if not bool(custom["ok"]):
		check_true(false, "the source variant becomes custom")
		return
	var duplicated := TemplateSchema.duplicate_variant(custom["template"], variant_id, "Twin")
	check_true(bool(duplicated["ok"]), "the variant duplicates: %s" % duplicated["reason"])
	if not bool(duplicated["ok"]):
		return
	var copy_id := StringName(str(duplicated["variant_id"]))
	check_true(copy_id != variant_id, "the copy has its own variant id")
	check_eq((duplicated["template"]["variants"] as Array).size(), 3, "the copy joins the template")

	var copy_index := TemplateSchema.variant_index(duplicated["template"], copy_id)
	var copy_variant: Dictionary = (duplicated["template"]["variants"] as Array)[copy_index]
	var copy_row: Dictionary = ((copy_variant["custom_openings"] as Dictionary)["story_a"] as Array)[0]
	var source_index := TemplateSchema.variant_index(duplicated["template"], variant_id)
	var source_variant: Dictionary = (duplicated["template"]["variants"] as Array)[source_index]
	var source_row: Dictionary = ((source_variant["custom_openings"] as Dictionary)["story_a"] as Array)[0]
	check_true(str(copy_row["opening_id"]) != str(source_row["opening_id"]),
		"the copied opening has its own id")
	check_almost(float(copy_row["width"]), float(source_row["width"]), 0.0001,
		"the copy starts from the same width")
	check_eq(str(copy_variant["name"]), "Twin", "the copy carries its new name")

	copy_row["width"] = 3.0
	var source_after := VariantResolver.resolve_record(blueprint, duplicated["template"], variant_id)
	var copy_after := VariantResolver.resolve_record(blueprint, duplicated["template"], copy_id)
	check_true(bool(source_after["ok"]) and bool(copy_after["ok"]), "both variants resolve")
	check_almost(_opening_width(copy_after["blueprint"], "story_a"), 3.0, 0.0001,
		"the copy resolves its own width")
	check_almost(_opening_width(source_after["blueprint"], "story_a"), 1.2, 0.0001,
		"the source keeps its width")
	check_eq(copy_after["geometry_signature"], source_after["geometry_signature"],
		"a resized opening keeps the shared massing")
	check_true(copy_after["signature"] != source_after["signature"],
		"the two variants are not the same value")


# --- legacy files and malformed imports --------------------------------------


func test_legacy_library_files_stay_usable() -> void:
	var legacy := BuildingBlueprint.from_dict(_legacy_dict())
	check_true(legacy != null, "a v1 shell still loads")
	if legacy == null:
		return
	check_false(legacy.has_authoring(), "it has no authoring block")
	check_true(BlueprintLibrary.list_stock().size() >= 2, "the stock library still lists")
	var capture := BlueprintLibrary.capture_template(legacy, "Legacy")
	check_false(bool(capture["ok"]), "a legacy shell cannot become a template")
	check_eq(StringName(str(capture["reason_code"])), TemplateLibrary.CODE_NO_AUTHORING,
		"the refusal names the missing authoring")

	var id := _unique_id("legacy")
	legacy.id = id
	check_eq(BlueprintLibrary.save_user(legacy), OK, "a legacy shell still saves through the library")
	var reloaded := _keep({"blueprint_id": id})
	check_true(reloaded != null, "the saved legacy shell reads back")
	if reloaded == null:
		return
	check_false(reloaded.has_authoring(), "it is still a legacy shell")
	check_true(BlueprintLibrary.template_row(id).is_empty(), "it gains no template row")
	check_true(BlueprintLibrary.list_all().size() >= 3, "it joins the library list")


func test_malformed_imports_are_refused() -> void:
	check_true(BlueprintLibrary.import_json("{not json") == null, "garbage JSON is refused")
	check_true(BlueprintLibrary.import_json("") == null, "an empty import is refused")

	var blueprint := _blueprint("import")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var stamped := _stamped(blueprint, record)
	var text := stamped.to_json()
	check_false(text.is_empty(), "a template exports JSON")
	var imported := BlueprintLibrary.import_json(text)
	check_true(imported != null, "a valid template imports")
	if imported == null:
		return
	check_true(not TemplateSchema.read(imported).is_empty(), "the record survives JSON")
	var resolved := VariantResolver.resolve(imported)
	check_true(bool(resolved["ok"]), "the imported template resolves")

	var data := stamped.to_dict()
	var authoring: Dictionary = (data["authoring"] as Dictionary).duplicate(true)
	var broken: Dictionary = (authoring["template"] as Dictionary).duplicate(true)
	broken["variants"] = "not a list"
	authoring["template"] = broken
	data["authoring"] = authoring
	var broken_import := BuildingBlueprint.from_dict(data)
	check_true(broken_import != null, "the base blueprint still loads")
	if broken_import == null:
		return
	var refused := VariantResolver.resolve(broken_import)
	check_false(bool(refused["ok"]), "a malformed template is refused")
	check_eq(StringName(str(refused["reason_code"])), VariantResolver.CODE_TEMPLATE_MALFORMED,
		"the refusal names the malformed record")
	var save_refused := BlueprintLibrary.save_template(broken_import, broken)
	check_false(bool(save_refused["ok"]), "a malformed record does not save")
	check_eq(StringName(str(save_refused["reason_code"])), TemplateSchema.CODE_BAD_VARIANT,
		"the save refusal names the malformed variant list")


# --- save copy and stock protection -----------------------------------------


func test_save_copy_never_shadows_a_stock_design() -> void:
	var stock := StockBlueprints.default_blueprint()
	check_true(stock != null, "the stock terrace exists")
	check_true(BlueprintLibrary.is_stock_only(StockBlueprints.TERRACE_ID), "the terrace is a stock design")
	var stock_cost := stock.calculate_base_cost()

	var blueprint := _blueprint("copy")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var stock_claim := blueprint.duplicate_blueprint()
	stock_claim.id = StockBlueprints.TERRACE_ID
	stock_claim.authoring = TemplateSchema.attach(stock_claim.authoring, record)
	var refused := BlueprintLibrary.save_template(stock_claim, record)
	check_false(bool(refused["ok"]), "a stock id is refused")
	check_eq(StringName(str(refused["reason_code"])), TemplateLibrary.CODE_STOCK_LOCKED,
		"the refusal names the stock lock")
	check_false(BlueprintLibrary.shadows_stock(StockBlueprints.TERRACE_ID),
		"no user file shadows the stock design")

	var copied := BlueprintLibrary.save_template_copy(blueprint, record, "Garden Terrace copy")
	check_true(bool(copied["ok"]), "a copy saves under fresh ids: %s" % copied["reason"])
	if not bool(copied["ok"]):
		return
	_keep(copied)
	check_true(copied["blueprint_id"] != StockBlueprints.TERRACE_ID, "the copy has its own blueprint id")
	check_true(StringName(str(copied["template_id"])) != StringName(str(record["template_id"])),
		"the copy has its own template id")
	check_true(BlueprintLibrary.is_stock_only(StockBlueprints.TERRACE_ID), "the stock design is still stock")
	check_false(BlueprintLibrary.shadows_stock(StockBlueprints.TERRACE_ID),
		"the stock design is not shadowed")
	var stock_after := BlueprintLibrary.load_blueprint(StockBlueprints.TERRACE_ID)
	check_true(stock_after != null, "the stock design still loads")
	if stock_after != null:
		check_eq(stock_after.calculate_base_cost(), stock_cost, "the stock price is unchanged")
	check_true(TemplateSchema.read(blueprint).is_empty(), "the in-memory design is not mutated")
	check_false(String(blueprint.id).is_empty(), "the in-memory design keeps its id")
	var copy_row := BlueprintLibrary.template_row(StringName(str(copied["blueprint_id"])))
	check_eq(int(copy_row["variant_count"]), 2, "the copy lists its variants")
	check_eq(str(copy_row["name"]), "Garden Terrace copy", "the copy carries its new name")


# --- reopened placed blueprint ----------------------------------------------


func test_a_reopened_placed_blueprint_keeps_its_variant() -> void:
	var blueprint := _blueprint("placed")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var saved := BlueprintLibrary.save_template(blueprint, record)
	check_true(bool(saved["ok"]), "the template saves: %s" % saved["reason"])
	if not bool(saved["ok"]):
		return
	var stored := _keep(saved)
	check_true(stored != null, "the template reads back")
	if stored == null:
		return

	var wanted_variant := _second_variant_id(record)
	var colorway_rows := TemplateSchema.colorways(record)
	var wanted_colorway := StringName(str(colorway_rows[1]["colorway_id"]))
	var chosen := BlueprintLibrary.select_template(blueprint.id, wanted_variant, wanted_colorway)
	check_true(bool(chosen["ok"]), "the selection saves through the library: %s" % chosen["reason"])
	var resolved := BlueprintLibrary.resolve_template(blueprint.id)
	check_true(bool(resolved["ok"]), "the stored template resolves")
	if not bool(resolved["ok"]):
		return
	check_eq(resolved["variant_id"], wanted_variant, "the stored variant resolves")
	check_eq(resolved["colorway_id"], wanted_colorway, "the stored colorway resolves")

	var placed := BuildingInstance.new()
	placed.id = Ids.next(&"bld")
	placed.blueprint = resolved["blueprint"]
	placed.blueprint_id = resolved["blueprint"].id
	placed.transform = Transform3D(Basis.IDENTITY, Vector3(3.0, 0.0, 4.0))
	var reopened := BuildingInstance.from_dict(placed.to_dict())
	check_true(reopened != null, "the placed blueprint round-trips through a save")
	if reopened == null:
		return
	check_eq(reopened.blueprint_id, placed.blueprint_id, "the instance keeps the blueprint id")
	var again := BlueprintLibrary.resolve_variant(reopened.blueprint)
	check_true(bool(again["ok"]), "the reopened placed blueprint still resolves: %s" % again["reason"])
	if not bool(again["ok"]):
		return
	check_eq(again["variant_id"], wanted_variant, "the reopened variant is the placed variant")
	check_eq(again["colorway_id"], wanted_colorway, "the reopened colorway is the placed colorway")
	check_eq(again["geometry_signature"], resolved["geometry_signature"], "the reopened shape matches")
	check_eq(again["signature"], resolved["signature"], "the reopened value matches")

	# The placed blueprint keeps its own variant even when the library selection
	# moves on: the resolved resource stamped its selection.
	var moved := BlueprintLibrary.select_template(blueprint.id, _first_variant_id(record),
		StringName(str(colorway_rows[0]["colorway_id"])))
	check_true(bool(moved["ok"]), "the library selection moves to the first variant: %s" % moved["reason"])
	var still := BlueprintLibrary.resolve_variant(reopened.blueprint)
	check_true(bool(still["ok"]), "the placed blueprint still resolves")
	check_eq(still["variant_id"], wanted_variant, "the placed blueprint keeps its own variant")
	check_eq(still["colorway_id"], wanted_colorway, "the placed blueprint keeps its own colorway")
	check_eq(still["signature"], resolved["signature"], "the placed blueprint keeps its own value")

	var stored_custom := BlueprintLibrary.set_template_opening_layout(
		blueprint.id, wanted_variant, TemplateSchema.LAYOUT_CUSTOM)
	check_true(bool(stored_custom["ok"]), "the layout saves through the resource: %s" % stored_custom["reason"])
	check_eq(str(TemplateSchema.find_variant(stored_custom["template"], wanted_variant)["layout"]),
		"custom", "the stored variant is custom")
	var after_layout := BlueprintLibrary.resolve_template(blueprint.id, wanted_variant)
	check_true(bool(after_layout["ok"]), "the template resolves after the layout change")
	check_eq(after_layout["openings_layout"], TemplateSchema.LAYOUT_CUSTOM,
		"the stored custom layout is active")
	check_almost(_opening_width(after_layout["blueprint"], "story_a"), 1.2, 0.0001,
		"a seeded custom layout keeps the shared opening")

	var stored_colorway := BlueprintLibrary.add_template_colorway(
		blueprint.id, "Stored sand", {"wall_field": "masonry_block"})
	check_true(bool(stored_colorway["ok"]),
		"a colorway saves through the resource: %s" % stored_colorway["reason"])
	if bool(stored_colorway["ok"]):
		check_eq((stored_colorway["template"]["colorways"] as Array).size(), 3,
			"the stored colorway is appended")
		var stored_sand := BlueprintLibrary.resolve_template(blueprint.id, wanted_variant,
			StringName(str(stored_colorway["colorway_id"])))
		check_true(bool(stored_sand["ok"]), "the stored colorway resolves")
		check_eq(str((stored_sand["slots"] as Dictionary).get("wall_field", "")), "masonry_block",
			"the stored colorway remaps its slot")

	var stored_rows := BlueprintLibrary.set_template_custom_openings(
		blueprint.id, wanted_variant, &"story_a", [])
	check_true(bool(stored_rows["ok"]), "custom rows save through the resource: %s" % stored_rows["reason"])
	if bool(stored_rows["ok"]):
		var cleared := BlueprintLibrary.resolve_template(blueprint.id, wanted_variant)
		check_true(bool(cleared["ok"]), "the template resolves after a custom edit")
		check_eq(_opening_rows(cleared["blueprint"], "story_a").size(), 0,
			"the stored custom edit removed the opening")


# --- restart-safe writes -----------------------------------------------------


## A fresh process starts with empty Ids counters. Loading a stored template must
## move those counters past every id the file holds, and a copy must not reuse the
## source template id or overwrite an unrelated blueprint at the next path.
func test_a_fresh_process_write_mints_new_ids() -> void:
	var blueprint := _blueprint("restart")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var saved := BlueprintLibrary.save_template(blueprint, record)
	check_true(bool(saved["ok"]), "the restart fixture saves: %s" % saved["reason"])
	if not bool(saved["ok"]):
		return
	_keep(saved)
	var baseline := Ids.snapshot()

	# A second process: every counter is at zero, the .tres is the only memory.
	Ids.restore({})
	check_true(BlueprintLibrary.list_templates().size() >= 1,
		"a browse lists the template after a restart")
	var stored := BlueprintLibrary.load_blueprint(blueprint.id)
	check_true(stored != null, "the stored template loads with empty counters")
	if stored == null:
		Ids.restore(baseline)
		return
	var stored_record := TemplateSchema.read(stored)
	var handle := StringName(str(stored_record["template_id"]))
	var before_variants := _id_set(stored_record, "variants", "variant_id")

	var added := BlueprintLibrary.add_template_variant(handle, "Restart hip", &"HIP", &"render")
	check_true(bool(added["ok"]), "a variant adds after a restart: %s" % added["reason"])
	var after_add := TemplateSchema.read(BlueprintLibrary.load_blueprint(blueprint.id))
	check_true(bool(TemplateSchema.validate(after_add)["ok"]), "the record is valid after the restart add")
	check_eq((after_add["variants"] as Array).size(), 3, "the restart add lands once")
	check_eq(_id_set(after_add, "variants", "variant_id").size(), 3, "no two variants share an id")
	check_false(before_variants.has(StringName(str(added.get("variant_id", "")))),
		"the new variant has a fresh id")

	var colorway := BlueprintLibrary.add_template_colorway(handle, "Restart slate",
		{"wall_field": "masonry_block"})
	check_true(bool(colorway["ok"]), "a colorway adds after a restart: %s" % colorway["reason"])
	var after_colorway := TemplateSchema.read(BlueprintLibrary.load_blueprint(blueprint.id))
	check_true(bool(TemplateSchema.validate(after_colorway)["ok"]),
		"the record is valid after the restart colorway")
	check_eq(_id_set(after_colorway, "colorways", "colorway_id").size(), 3,
		"no two colorways share an id")

	var first := str((TemplateSchema.variants(after_colorway)[0] as Dictionary)["variant_id"])
	var custom := BlueprintLibrary.set_template_opening_layout(handle, StringName(first),
		TemplateSchema.LAYOUT_CUSTOM)
	check_true(bool(custom["ok"]), "the restarted variant switches to custom: %s" % custom["reason"])
	var seeded := TemplateSchema.read(BlueprintLibrary.load_blueprint(blueprint.id))
	var custom_row: Dictionary = ((TemplateSchema.find_variant(seeded,
		StringName(first))["custom_openings"] as Dictionary)["story_a"] as Array)[0]
	custom_row["width"] = 2.9
	var rows := BlueprintLibrary.set_template_custom_openings(handle, StringName(first),
		&"story_a", [custom_row])
	check_true(bool(rows["ok"]), "custom rows save after a restart: %s" % rows["reason"])
	var back := BlueprintLibrary.set_template_opening_layout(handle, StringName(first),
		TemplateSchema.LAYOUT_SHARED)
	check_true(bool(back["ok"]), "the restarted variant returns to shared: %s" % back["reason"])
	var after_rows := TemplateSchema.read(BlueprintLibrary.load_blueprint(blueprint.id))
	check_true(bool(TemplateSchema.validate(after_rows)["ok"]),
		"the record is valid after the restart custom edit")
	var parked: Dictionary = ((TemplateSchema.find_variant(after_rows,
		StringName(first))["custom_openings"] as Dictionary)["story_a"] as Array)[0]
	check_almost(float(parked["width"]), 2.9, 0.0001, "the parked custom row is retained")
	check_eq(str(TemplateSchema.find_variant(after_rows, StringName(first))["layout"]), "shared",
		"the stored layout returns to shared")

	# An imported design can carry a path-shaped id with no file behind it. The
	# copy must not take that id as a second identity.
	var imported := BlueprintLibrary.import_json(BlueprintLibrary.load_blueprint(blueprint.id).to_json())
	check_true(imported != null, "the stored template exports and imports")
	if imported != null:
		imported.id = &"bp_1"
		var import_copy := BlueprintLibrary.save_template_copy(imported,
			TemplateSchema.read(imported), "Import copy")
		check_true(bool(import_copy["ok"]), "an imported template copies: %s" % import_copy["reason"])
		if bool(import_copy["ok"]):
			_keep(import_copy)
			check_true(StringName(str(import_copy["blueprint_id"])) != &"bp_1",
				"the copy never reuses the imported in-memory id")

	# An unrelated design already occupies the next blueprint path a restarted
	# copy would mint. It must survive the copy.
	var sentinel := BuildingBlueprint.new()
	sentinel.id = &"bp_1"
	sentinel.name = "Unrelated sentinel"
	sentinel.roof_type = BuildingBlueprint.RoofType.FLAT
	sentinel.facade_material_id = &"brick"
	var sentinel_floor := FloorData.new()
	sentinel_floor.floor_index = 0
	sentinel_floor.ceiling_height = 3.0
	sentinel_floor.rect_walls(Rect2(0.0, 0.0, 4.0, 4.0), &"brick", 0.2)
	sentinel_floor.rebuild_slab()
	sentinel.floors.append(sentinel_floor)
	sentinel.rebuild_slabs()
	check_eq(BlueprintLibrary.save_user(sentinel), OK, "an unrelated design at bp_1 saves")
	_saved_ids.append(&"bp_1")

	var copied := BlueprintLibrary.save_template_copy(BlueprintLibrary.load_blueprint(blueprint.id),
		TemplateSchema.read(BlueprintLibrary.load_blueprint(blueprint.id)), "Restart copy")
	check_true(bool(copied["ok"]), "a copy saves after a restart: %s" % copied["reason"])
	if bool(copied["ok"]):
		_keep(copied)
		check_true(StringName(str(copied["template_id"])) != handle, "the copy has a fresh template id")
		check_true(StringName(str(copied["blueprint_id"])) != blueprint.id,
			"the copy has a fresh blueprint id")
		check_true(StringName(str(copied["blueprint_id"])) != &"bp_1",
			"the copy avoids the occupied path")
		var copy_record := TemplateSchema.read(BlueprintLibrary.load_blueprint(
			StringName(str(copied["blueprint_id"]))))
		check_true(bool(TemplateSchema.validate(copy_record)["ok"]), "the copy record validates")
		check_true(bool(BlueprintLibrary.resolve_template(
			StringName(str(copied["template_id"])))["ok"]), "the copy resolves by its new template id")
	var sentinel_after := BlueprintLibrary.load_blueprint(&"bp_1")
	check_true(sentinel_after != null and sentinel_after.name == "Unrelated sentinel",
		"the copy never overwrites an unrelated blueprint")
	check_true(bool(BlueprintLibrary.resolve_template(handle)["ok"]), "the source template still resolves")

	# The fixture owns its conflict: it stores a template under the id a restarted
	# capture mints, then removes it before the next test runs. The id comes from a
	# counter above every live fixture, so the clash holds whatever counter the
	# suite left behind and whichever test stored what.
	# Start above every live fixture and give each process its own 4096-wide band,
	# so two suites running at once never pick the same clash id.
	var clash_counter := 4096 + OS.get_process_id() * 4096
	var clash_handle := &""
	for _attempt in 4096:
		Ids.restore({&"tmpl": clash_counter})
		var candidate := Ids.next(&"tmpl")
		var blueprint_taken := BlueprintLibrary.load_blueprint(candidate) != null
		var template_taken := bool(BlueprintLibrary.resolve_template(candidate)["ok"])
		if not blueprint_taken and not template_taken:
			clash_handle = candidate
			break
		clash_counter += 1
	if String(clash_handle).is_empty():
		check_true(false, "the clash fixture finds a free template id")
		Ids.restore(baseline)
		return
	var holder_blueprint := _blueprint("clash_holder")
	var holder_capture := BlueprintLibrary.capture_template(holder_blueprint, "Restart clash holder")
	check_true(bool(holder_capture["ok"]), "the clash fixture builds a template: %s" % holder_capture["reason"])
	if not bool(holder_capture["ok"]):
		Ids.restore(baseline)
		return
	var holder_record: Dictionary = holder_capture["template"]
	holder_record["template_id"] = String(clash_handle)
	var holder := BlueprintLibrary.save_template(holder_blueprint, holder_record)
	check_true(bool(holder["ok"]), "the clash fixture stores a template: %s" % holder["reason"])
	if not bool(holder["ok"]):
		Ids.restore(baseline)
		return
	check_eq(StringName(str(holder["template_id"])), clash_handle,
		"the clash fixture owns the id a restart mints")

	# A capture in the restarted process mints the stored id again; saving it must
	# not share the stored template's identity.
	Ids.restore({&"tmpl": clash_counter})
	var second_blueprint := _blueprint("clash")
	var second_capture := BlueprintLibrary.capture_template(second_blueprint, "Restart clash")
	check_true(bool(second_capture["ok"]), "the second capture is built: %s" % second_capture["reason"])
	var clash_file := &""
	if bool(second_capture["ok"]):
		check_eq(StringName(str(second_capture["template_id"])), clash_handle,
			"the fresh capture re-mints the stored template id")
		var clash := BlueprintLibrary.save_template(second_blueprint, second_capture["template"])
		check_true(bool(clash["ok"]), "the clashing capture saves: %s" % clash["reason"])
		if bool(clash["ok"]):
			clash_file = StringName(str(clash["blueprint_id"]))
			check_true(StringName(str(clash["template_id"])) != clash_handle,
				"the saved clash takes a free template id")
			var clash_row := BlueprintLibrary.template_row(StringName(str(clash["blueprint_id"])))
			check_eq(StringName(str(clash_row["template_id"])), StringName(str(clash["template_id"])),
				"the stored clash record matches the returned id")
			check_true(bool(BlueprintLibrary.resolve_template(
				StringName(str(clash["template_id"])))["ok"]), "the clash resolves by its new id")
	# Remove the fixture files now: a later test observes every stored template id
	# when it assembles, and these two are far above this file's normal range.
	BlueprintLibrary.delete_user(StringName(str(holder["blueprint_id"])))
	if not String(clash_file).is_empty():
		BlueprintLibrary.delete_user(clash_file)
	Ids.restore(baseline)


## The browse row publishes two handles. A write by the record's template_id must
## land on the blueprint file, not mint a second file named after the handle.
func test_a_write_by_the_published_handle_keeps_one_file() -> void:
	var blueprint := _blueprint("handle")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var first := _first_variant_id(record)
	var custom := TemplateSchema.set_layout(record, first, TemplateSchema.LAYOUT_CUSTOM)
	if not bool(custom["ok"]):
		check_true(false, "the handle fixture becomes custom")
		return
	var custom_record: Dictionary = custom["template"]
	var parked_ref: Dictionary = (((custom_record["variants"] as Array)[
		TemplateSchema.variant_index(custom_record, first)] as Dictionary)["custom_openings"] as Dictionary)
	var parked_row: Dictionary = (parked_ref["story_a"] as Array)[0]
	parked_row["width"] = 2.4
	var back := TemplateSchema.set_layout(custom_record, first, TemplateSchema.LAYOUT_SHARED)
	check_true(bool(back["ok"]), "the handle fixture returns to shared")
	if not bool(back["ok"]):
		return
	var saved := BlueprintLibrary.save_template(blueprint, back["template"])
	check_true(bool(saved["ok"]), "the handle fixture saves: %s" % saved["reason"])
	if not bool(saved["ok"]):
		return
	var handle := StringName(str(saved["template_id"]))
	var canonical := StringName(str(saved["blueprint_id"]))
	# Registered for run_all()'s cleanup: without it every run left a
	# bp_bc43_handle_* template in the player's user library.
	_keep(saved)

	var renamed := BlueprintLibrary.rename_template(handle, "Handle rename")
	check_true(bool(renamed["ok"]), "a rename by the handle works: %s" % renamed["reason"])
	check_eq(str(BlueprintLibrary.template_row(canonical)["name"]), "Handle rename",
		"the canonical file keeps the new name")
	check_false(FileAccess.file_exists(BlueprintLibrary.user_path(handle)),
		"a handle write creates no file named after the template id")

	var colorway_id := StringName(str((TemplateSchema.colorways(back["template"])[1] as Dictionary)["colorway_id"]))
	var selected := BlueprintLibrary.select_template(handle, _second_variant_id(back["template"]), colorway_id)
	check_true(bool(selected["ok"]), "a selection by the handle works: %s" % selected["reason"])
	check_eq(StringName(str(selected.get("blueprint_id", ""))), canonical,
		"the handle write returns the canonical id")
	var stored := TemplateSchema.read(BlueprintLibrary.load_blueprint(canonical))
	check_true(bool(TemplateSchema.validate(stored)["ok"]), "the stored record validates")
	check_eq(str(TemplateSchema.selected(stored)["variant_id"]), str(_second_variant_id(stored)),
		"the selection is stored")
	var variant := TemplateSchema.find_variant(stored, _first_variant_id(stored))
	var parked: Dictionary = ((variant["custom_openings"] as Dictionary)["story_a"] as Array)[0]
	check_almost(float(parked["width"]), 2.4, 0.0001, "the handle write retains the parked custom row")
	check_eq(str(variant["layout"]), "shared", "the handle write keeps the shared layout")

	var rows_with_handle := 0
	for row in BlueprintLibrary.list_templates():
		if StringName(str(row["template_id"])) == handle:
			rows_with_handle += 1
	check_eq(rows_with_handle, 1, "one browse row carries the template id")
	check_eq(StringName(str(BlueprintLibrary.template_row(handle)["blueprint_id"])), canonical,
		"the handle still resolves the canonical design")

	var added := BlueprintLibrary.add_template_variant(handle, "Handle hip", &"HIP", &"render")
	check_true(bool(added["ok"]), "a variant adds by the handle: %s" % added["reason"])
	check_eq(StringName(str(added.get("blueprint_id", ""))), canonical, "the variant add stays canonical")
	check_false(FileAccess.file_exists(BlueprintLibrary.user_path(handle)),
		"the variant add creates no second file")
	var colorway := BlueprintLibrary.add_template_colorway(handle, "Handle sand",
		{"wall_base": "masonry_block"})
	check_true(bool(colorway["ok"]), "a colorway adds by the handle: %s" % colorway["reason"])
	check_eq(_id_set(TemplateSchema.read(BlueprintLibrary.load_blueprint(canonical)),
		"variants", "variant_id").size(), 3, "the variant add landed once")


# --- placement-ready resolve -------------------------------------------------


## A resolve is what Save & Place would build: the same floors, opening cuts,
## materials and price as a fresh assembly of the same variant.
func test_a_variant_resolve_is_placement_ready() -> void:
	var blueprint := _blueprint("ready")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var first := _first_variant_id(record)
	var second := _second_variant_id(record)
	var custom := TemplateSchema.set_layout(record, second, TemplateSchema.LAYOUT_CUSTOM)
	if not bool(custom["ok"]):
		check_true(false, "the ready fixture becomes custom")
		return
	var ready: Dictionary = custom["template"]
	var variant_ref: Dictionary = ((ready["variants"] as Array)[
		TemplateSchema.variant_index(ready, second)] as Dictionary)
	var custom_row: Dictionary = ((variant_ref["custom_openings"] as Dictionary)["story_a"] as Array)[0]
	custom_row["width"] = 2.4
	(variant_ref["attachments"] as Array).append(_attachment("detail_ready", "story_a"))
	var colorway_id := StringName(str((TemplateSchema.colorways(ready)[1] as Dictionary)["colorway_id"]))

	var resolved := VariantResolver.resolve_record(blueprint, ready, second, colorway_id)
	check_true(bool(resolved["ok"]), "the ready variant resolves: %s" % resolved["reason"])
	if not bool(resolved["ok"]):
		return
	var placed: BuildingBlueprint = resolved["blueprint"]
	check_eq(int(blueprint.authoring.get("feature_cents", 0)), 0, "the source shell carries no feature total")
	check_true(int(placed.authoring.get("feature_cents", 0)) > 0, "the resolve writes a fresh feature total")
	check_eq(int(placed.calculate_base_cost()), int(resolved["shell_cents"]),
		"the published quote is the blueprint price")
	check_eq(int(resolved["feature_cents"]), int(placed.authoring.get("feature_cents", 0)),
		"the published feature total is the blueprint total")

	var stamp := TemplateSchema.read(placed)
	check_false(stamp.is_empty(), "the resolved shell keeps its template stamp")
	if not stamp.is_empty():
		var chosen := TemplateSchema.selected(stamp)
		check_eq(chosen["variant_id"], str(second), "the stamp keeps the selected variant")
		check_eq(chosen["colorway_id"], str(colorway_id), "the stamp keeps the selected colorway")

	# A fresh assembly of this resolved draft is the reference.
	var fresh := ExteriorAssembly.assemble(ExteriorAssembly.snapshot_from_blueprint(placed))
	check_false(bool(fresh["blocking"]), "the resolved shell re-assembles without a blocker")
	var fresh_bp: BuildingBlueprint = fresh["blueprint"]
	check_eq(int(fresh["estimated_cents"]), int(placed.calculate_base_cost()),
		"the price matches a fresh assembly")
	check_eq(int(fresh_bp.authoring.get("feature_cents", 0)),
		int(placed.authoring.get("feature_cents", 0)), "the feature total matches a fresh assembly")
	check_eq(fresh_bp.floors.size(), placed.floors.size(), "the floor count matches")
	var floor_mismatch := 0
	var wall_mismatch := 0
	for index in placed.floors.size():
		if str(fresh_bp.floors[index].to_dict()) != str(placed.floors[index].to_dict()):
			floor_mismatch += 1
		for wall_index in placed.floors[index].walls.size():
			if placed.floors[index].walls[wall_index].material_id != fresh_bp.floors[index].walls[wall_index].material_id:
				wall_mismatch += 1
	check_eq(floor_mismatch, 0, "every floor, wall and cut matches a fresh assembly")
	check_eq(wall_mismatch, 0, "every wall finish matches a fresh assembly")
	check_almost(_opening_width(placed, "story_a"), 2.4, 0.0001, "the custom width is the resolved cut")
	check_eq(_attachment_count(placed, "story_a"), 1, "the variant attachment is placed")
	check_eq((resolved["attachments"] as Array).size(), 1, "the attachment is published")

	# The first variant is a different shell: shared width, no porch, own price.
	var plain := VariantResolver.resolve_record(blueprint, ready, first, colorway_id)
	check_true(bool(plain["ok"]), "the plain variant resolves")
	if bool(plain["ok"]):
		check_almost(_opening_width(plain["blueprint"], "story_a"), 1.2, 0.0001,
			"the plain variant keeps the shared width")
		check_eq(_attachment_count(plain["blueprint"], "story_a"), 0,
			"the plain variant carries no porch")
		check_true(int(plain["feature_cents"]) < int(resolved["feature_cents"]),
			"the porch raises this variant's own feature total")
	var default_colorway := StringName(str((TemplateSchema.colorways(ready)[0] as Dictionary)["colorway_id"]))
	var base_ready := VariantResolver.resolve_record(blueprint, ready, second, default_colorway)
	check_true(bool(base_ready["ok"]), "the same variant resolves with the default colorway")
	if bool(base_ready["ok"]):
		check_eq(base_ready["geometry_signature"], resolved["geometry_signature"],
			"a colorway keeps the shared massing")
	check_eq(int(blueprint.authoring.get("feature_cents", 0)), 0,
		"resolving never writes the source feature total")


func test_a_duplicate_record_is_refused_before_it_is_written() -> void:
	var blueprint := _blueprint("validate")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var duplicate := record.duplicate(true)
	var variants: Array = duplicate["variants"]
	(variants[1] as Dictionary)["variant_id"] = str((variants[0] as Dictionary)["variant_id"])
	var refused := BlueprintLibrary.save_template(blueprint, duplicate)
	check_false(bool(refused["ok"]), "a record with two equal variant ids is refused")
	check_eq(StringName(str(refused["reason_code"])), TemplateSchema.CODE_BAD_VARIANT,
		"the refusal names the variant id")
	check_false(FileAccess.file_exists(BlueprintLibrary.user_path(blueprint.id)),
		"a refused record writes no file")


## A variant whose story has no closed exterior cannot be placed, so a resolve
## refuses it instead of returning a shell the placement would reject.
func test_an_incomplete_story_is_not_placement_ready() -> void:
	var draft := {
		"title": "Open shell",
		"stories": [{
			"story_id": "story_a",
			"height": 3.0,
			"blocks": [],
			"components": [{
				"component_id": "wall_a",
				"kind": "wall",
				"a": Vector2(0.0, 0.0),
				"b": Vector2(8.0, 0.0),
				"height": 3.0,
				"thickness": 0.2,
			}],
			"features": {},
		}],
		"features": {"site": []},
		"options": {"roof": "FLAT", "facade": "brick", "id": String(_unique_id("openstory"))},
	}
	var assembled := ExteriorAssembly.assemble(draft)
	check_true(bool(assembled["blocking"]), "an open story does not assemble as a placeable shell")
	var open_shell: BuildingBlueprint = assembled["blueprint"]
	var captured := BlueprintLibrary.capture_template(open_shell, "Open shell")
	check_true(bool(captured["ok"]), "the open shell still captures a template")
	if not bool(captured["ok"]):
		return
	var resolved := VariantResolver.resolve_record(open_shell, captured["template"])
	check_false(bool(resolved["ok"]), "an incomplete variant does not resolve as placement-ready")
	check_eq(StringName(str(resolved["reason_code"])), VariantResolver.CODE_RESOLVED_INVALID,
		"the refusal names the invalid shell")


# --- loose props -------------------------------------------------------------


## A legacy shell can carry loose props (awning, HVAC). A variant resolve rebuilds
## the shell from authoring, so it must keep those rows and charge them once
## through the canonical blueprint price. The source shell stays untouched, and
## the saved shell reopens at the same price.
func test_loose_props_survive_a_variant_rebuild() -> void:
	var blueprint := _blueprint("props")
	if blueprint == null:
		return
	blueprint.props.append({
		"prop_id": "awning",
		"xform": [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 3.0, 2.8, 0.8],
	})
	blueprint.props.append({
		"prop_id": "hvac",
		"xform": [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, -2.0, 3.2, 1.4],
	})
	check_true(blueprint.validate(), "the shell with an awning and an HVAC is valid")
	var record := _template(blueprint)
	if record.is_empty():
		return
	var first := _first_variant_id(record)
	var resolved := VariantResolver.resolve_record(blueprint, record, first)
	check_true(bool(resolved["ok"]), "the prop shell resolves: %s" % resolved["reason"])
	if not bool(resolved["ok"]):
		return
	var placed: BuildingBlueprint = resolved["blueprint"]
	check_eq(placed.props.size(), 2, "both loose props survive the rebuild")
	if placed.props.size() != 2:
		return
	check_eq(str(placed.props[0].get("prop_id", "")), "awning", "the awning keeps its row")
	check_eq(str(placed.props[1].get("prop_id", "")), "hvac", "the HVAC keeps its row")
	check_eq(placed.facade_material_id, &"brick", "the first variant keeps its facade")

	# The canonical price charges the props once: 38 000 + 120 000, x 1.15.
	var without_props := placed.duplicate_blueprint()
	without_props.props.clear()
	var charge := placed.calculate_base_cost() - without_props.calculate_base_cost()
	check_almost(float(charge), 181_700.0, 100.0,
		"the two props are charged once through the shell price (delta %d)" % charge)

	# The snapshot of the placed shell carries them back into the assembly, so a
	# later rebuild is the same price, not a cheaper shell.
	var fresh := ExteriorAssembly.assemble(ExteriorAssembly.snapshot_from_blueprint(placed))
	check_false(bool(fresh.get("blocking", true)), "the prop shell re-assembles")
	var fresh_bp: BuildingBlueprint = fresh["blueprint"]
	check_eq(fresh_bp.props.size(), 2, "the snapshot carries the props")
	check_eq(int(fresh.get("estimated_cents", -1)), placed.calculate_base_cost(),
		"the fresh assembly quotes the canonical price")
	check_eq(fresh_bp.calculate_base_cost(), placed.calculate_base_cost(),
		"the two canonical prices agree")
	check_eq(int(fresh_bp.authoring.get("feature_cents", -1)),
		int(placed.authoring.get("feature_cents", -2)),
		"the fresh variant features match the resolved features")

	# A malformed row or a non-list value blocks the rebuild and never lands on
	# the new shell half-loaded.
	var broken := ExteriorAssembly.snapshot_from_blueprint(placed)
	broken["props"] = [{"prop_id": "", "xform": []}]
	var refused := ExteriorAssembly.assemble(broken)
	check_true(bool(refused.get("blocking", false)), "a malformed prop row blocks the rebuild")
	var refused_bp: BuildingBlueprint = refused["blueprint"]
	check_eq(refused_bp.props.size(), 0, "the malformed row is not half-loaded")
	broken["props"] = {}
	var refused_shape := ExteriorAssembly.assemble(broken)
	check_true(bool(refused_shape.get("blocking", false)),
		"a non-list prop value blocks the rebuild")

	var stamp := TemplateSchema.read(placed)
	check_false(stamp.is_empty(), "the resolved shell keeps its template stamp")
	if not stamp.is_empty():
		check_eq(str(TemplateSchema.selected(stamp)["variant_id"]), str(first),
			"the stamp keeps the selected variant")
	check_eq(blueprint.props.size(), 2, "resolving leaves the source props in place")

	var again := VariantResolver.resolve_record(blueprint, record, first)
	check_true(bool(again["ok"]), "a second resolve works")
	if bool(again["ok"]):
		var second: BuildingBlueprint = again["blueprint"]
		check_eq(second.calculate_base_cost(), placed.calculate_base_cost(),
			"two resolves quote the same")
		check_eq(second.props.size(), 2, "the second resolve keeps both props")
		if second.props.size() == 2:
			var second_xform: Array = (second.props[0] as Dictionary)["xform"]
			second_xform[9] = 99.0
			var first_xform: Array = (placed.props[0] as Dictionary)["xform"]
			check_almost(float(first_xform[9]), 3.0, 0.0001,
				"resolved copies do not share a prop row")
		second.props.clear()
		check_eq(placed.props.size(), 2, "resolved copies do not share the prop array")

	check_eq(BlueprintLibrary.save_user(placed), OK, "the resolved shell saves")
	_saved_ids.append(placed.id)
	var loaded := BlueprintLibrary.load_blueprint(placed.id)
	check_true(loaded != null, "the resolved shell loads")
	if loaded == null:
		return
	check_eq(loaded.props.size(), 2, "the .tres keeps the props")
	check_eq(loaded.calculate_base_cost(), placed.calculate_base_cost(),
		"the .tres bills the canonical price")
	var parsed := BuildingBlueprint.from_json(loaded.to_json())
	check_true(parsed != null, "the resolved shell survives JSON")
	if parsed != null:
		check_eq(parsed.props.size(), 2, "JSON keeps the props")
		check_eq(parsed.calculate_base_cost(), placed.calculate_base_cost(),
			"JSON bills the canonical price")

	var root := get_tree_root()
	check_true(root != null, "the test tree is live")
	if root != null:
		var packed := load("res://systems/building_editor/BuildingStudio.tscn") as PackedScene
		check_true(packed != null, "the Studio scene loads")
		if packed != null:
			var studio := packed.instantiate() as BuildingStudio
			root.add_child(studio)
			studio.open(loaded)
			check_eq(studio.get_cost_text(),
				EconomyManager.format_cents(placed.calculate_base_cost()),
				"the Studio reopen quotes the resolved price")
			studio.free()


func _opening_field(blueprint: BuildingBlueprint, story_id: String, key: String) -> String:
	var rows := _opening_rows(blueprint, story_id)
	if rows.is_empty():
		return ""
	return str(rows[0].get(key, ""))
