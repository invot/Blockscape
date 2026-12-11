class_name VariantResolver
extends RefCounted
## BC4.3 — resolve a template variant and colorway into a placement-ready
## blueprint. The result is always an independent deep copy: editing it never
## changes the library resource, another variant, or a sibling resolve.
##
## What a variant changes: its roof, its exterior style id and facade, its slot
## assignments, its attachments, and which opening layout is active. What it does
## not change: the shared plan, the story heights and the massing, which live once
## in the template's authoring `stories`.
##
## A colorway remaps named material slots only. Paint slots rewrite `finishes`
## rows on the story; `frame` and `glass` restyle the opening units. No colorway
## adds, removes or moves a wall, a block, a story or an opening anchor, so the
## geometry signature is identical across colorways.
##
## A missing id resolves through the stored selection and then refuses with a
## stable code: an unknown variant or colorway is never silently replaced.
##
## The resolved shell is rebuilt through ExteriorAssembly.assemble(), so its
## floors, opening cuts, finish materials and feature total are what a Save &
## Place of that variant would produce, not the source shell's cached total.

const CODE_NOT_A_BLUEPRINT := &"not_a_blueprint"
const CODE_TEMPLATE_MISSING := &"template_missing"
const CODE_TEMPLATE_MALFORMED := &"template_malformed"
const CODE_VARIANT_MISSING := &"variant_missing"
const CODE_COLORWAY_MISSING := &"colorway_missing"
const CODE_RESOLVED_INVALID := &"resolved_invalid"

const ISSUE_OPENING_STORY := &"opening_story_missing"
const ISSUE_ATTACHMENT_STORY := &"attachment_story_missing"
const SEVERITY_ADVISORY := &"advisory"


## The public entry point. `variant_id` and `colorway_id` may be empty: an empty
## id takes the template's stored selection.
static func resolve(
	blueprint: BuildingBlueprint,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	if blueprint == null:
		return refusal(CODE_NOT_A_BLUEPRINT, "There is no blueprint to resolve.")
	var record := TemplateSchema.read(blueprint)
	if record.is_empty():
		return refusal(CODE_TEMPLATE_MISSING,
			"This design has no template. Save a template version with variants first.")
	var check := TemplateSchema.validate(record)
	if not bool(check["ok"]):
		return refusal(CODE_TEMPLATE_MALFORMED,
			str(check.get("reason", "This template is not valid.")))
	return resolve_record(blueprint, record, variant_id, colorway_id)


## Resolve against a record the caller already holds (for a preview that has not
## been saved yet). The record is validated like any other.
static func resolve_record(
	blueprint: BuildingBlueprint,
	record: Dictionary,
	variant_id: StringName = &"",
	colorway_id: StringName = &""
) -> Dictionary:
	if blueprint == null:
		return refusal(CODE_NOT_A_BLUEPRINT, "There is no blueprint to resolve.")
	var check := TemplateSchema.validate(record)
	if not bool(check["ok"]):
		return refusal(CODE_TEMPLATE_MALFORMED,
			str(check.get("reason", "This template is not valid.")))
	if not blueprint.has_authoring():
		return refusal(CODE_TEMPLATE_MALFORMED, "A template needs authored stories to share.")

	var selection := TemplateSchema.selected(record)
	var wanted_variant := String(variant_id)
	if wanted_variant.is_empty():
		wanted_variant = str(selection["variant_id"])
	if wanted_variant.is_empty():
		var rows := TemplateSchema.variants(record)
		if rows.is_empty():
			return refusal(CODE_VARIANT_MISSING, "This template has no variants.")
		wanted_variant = str(rows[0]["variant_id"])
	var variant := TemplateSchema.find_variant(record, StringName(wanted_variant))
	if variant.is_empty():
		return refusal(CODE_VARIANT_MISSING,
			"Variant '%s' is not in this template." % wanted_variant)

	var wanted_colorway := String(colorway_id)
	if wanted_colorway.is_empty():
		wanted_colorway = str(selection["colorway_id"])
	if not wanted_colorway.is_empty():
		if TemplateSchema.find_colorway(record, StringName(wanted_colorway)).is_empty():
			return refusal(CODE_COLORWAY_MISSING,
				"Colorway '%s' is not in this template." % wanted_colorway)

	var resolved := blueprint.duplicate_blueprint()
	if resolved == null:
		return refusal(CODE_NOT_A_BLUEPRINT, "The blueprint could not be copied.")
	var authoring: Dictionary = resolved.authoring.duplicate(true)
	if not (authoring.get("stories", null) is Array):
		return refusal(CODE_TEMPLATE_MALFORMED, "A template needs authored stories to share.")

	var issues: Array[Dictionary] = []
	if String(resolved.id).is_empty():
		return refusal(CODE_RESOLVED_INVALID, "The template design has no id yet.")
	var wanted_roof := str(variant.get("roof", ""))
	var wanted_facade := StringName(str(variant.get("facade", "")))

	_project_openings(authoring, record, StringName(wanted_variant), issues)
	_project_attachments(authoring, variant, record, issues)

	var slots := TemplateSchema.slot_map(record, StringName(wanted_variant), StringName(wanted_colorway))
	var applied := _apply_slots(authoring, slots)
	if not str(applied.get("facade", "")).is_empty():
		wanted_facade = StringName(str(applied["facade"]))

	# Rebuild through the one assembly path. A copied blueprint would carry the
	# source shell's `feature_cents`, so a variant with another roof, other
	# attachments or a custom opening set would keep the stored variant's feature
	# total (BC4.2 A2) and floors that no Save & Place of this variant produces.
	var assembled := _assemble_variant(resolved, authoring, wanted_roof, wanted_facade)
	if not bool(assembled["ok"]):
		return refusal(CODE_RESOLVED_INVALID, str(assembled["reason"]))
	var placed: BuildingBlueprint = assembled["blueprint"]
	placed.style_id = StringName(str(variant.get("style_id", "")))

	# The resolved blueprint carries the template record stamped with the variant
	# it was resolved with, so a placed building remembers its own variant even
	# after the library selection moves on.
	var stamp := record.duplicate(true)
	stamp["selected"] = {"variant_id": wanted_variant, "colorway_id": wanted_colorway}
	placed.authoring = TemplateSchema.attach(placed.authoring, stamp)
	if not placed.validate():
		return refusal(CODE_RESOLVED_INVALID, "The resolved shell is not a valid blueprint.")

	var placed_authoring: Dictionary = placed.authoring
	var story_ids: Array[StringName] = []
	var heights := PackedFloat32Array()
	for raw in placed_authoring.get("stories", []) as Array:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		var story_id := str(story.get("story_id", ""))
		story_ids.append(StringName(str(story.get("story_id", ""))))
		heights.append(float(story.get("height", 0.0)))

	var attachments: Array[Dictionary] = []
	var raw_attachments: Variant = variant.get("attachments", [])
	if raw_attachments is Array:
		for item in raw_attachments as Array:
			if item is Dictionary:
				attachments.append((item as Dictionary).duplicate(true))

	return {
		"ok": true,
		"reason_code": &"",
		"reason": "",
		"blueprint": placed,
		"template_id": StringName(str(record.get("template_id", ""))),
		"variant_id": StringName(wanted_variant),
		"colorway_id": StringName(wanted_colorway),
		"style_id": StringName(str(variant.get("style_id", ""))),
		"roof": StringName(str(variant.get("roof", ""))),
		"facade": StringName(str(placed.facade_material_id)),
		"slots": slots,
		"openings_layout": StringName(str(variant.get("layout", ""))),
		"attachments": attachments,
		"story_ids": story_ids,
		"heights": heights,
		"geometry_signature": TemplateSchema.geometry_signature(placed_authoring, wanted_roof),
		"signature": placed.get_signature(),
		"shell_cents": placed.calculate_base_cost(),
		"feature_cents": int(placed_authoring.get("feature_cents", 0)),
		"issues": issues,
		"template": stamp.duplicate(true),
	}


# --- projection --------------------------------------------------------------


## Replace every story's opening bucket with the active layout. Shared reads the
## template's rows; custom reads the variant's parked rows, deep-copied. A layout
## that names a story the shell no longer has is reported, never dropped silently.
static func _project_openings(
	authoring: Dictionary,
	record: Dictionary,
	variant_id: StringName,
	issues: Array[Dictionary]
) -> void:
	var layout_map: Variant = record.get("shared_openings", {})
	var variant := TemplateSchema.find_variant(record, variant_id)
	if StringName(str(variant.get("layout", ""))) == TemplateSchema.LAYOUT_CUSTOM:
		layout_map = variant.get("custom_openings", {})
	var known: Dictionary = {}
	for raw in authoring.get("stories", []) as Array:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		var story_id := str(story.get("story_id", ""))
		known[story_id] = true
		var features: Dictionary = {}
		if story.get("features") is Dictionary:
			features = (story["features"] as Dictionary).duplicate(true)
		features[String(FacadeOpenings.BUCKET)] = TemplateSchema.opening_rows(
			record, variant_id, StringName(story_id))
		story["features"] = features
	if not (layout_map is Dictionary):
		return
	for raw_key in (layout_map as Dictionary).keys():
		var key := str(raw_key)
		if not known.has(key):
			issues.append(_issue(ISSUE_OPENING_STORY,
				"The template has openings on story '%s', which this shell no longer has." % key,
				StringName(key)))


## Strip the template's own attachment rows from every detail bucket, then add the
## chosen variant's. Another variant's porch can never leak into this one, and a
## second resolve produces the same rows.
static func _project_attachments(
	authoring: Dictionary,
	variant: Dictionary,
	record: Dictionary,
	issues: Array[Dictionary]
) -> void:
	var owned := TemplateSchema.owned_attachment_ids(record)
	var by_story: Dictionary = {}
	var raw_attachments: Variant = variant.get("attachments", [])
	if raw_attachments is Array:
		for item in raw_attachments as Array:
			if not (item is Dictionary):
				continue
			var row: Dictionary = item
			var key := str(row.get("story_id", ""))
			if not by_story.has(key):
				by_story[key] = []
			(by_story[key] as Array).append(row.duplicate(true))
	var known: Dictionary = {}
	for raw in authoring.get("stories", []) as Array:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		var story_id := str(story.get("story_id", ""))
		known[story_id] = true
		var features: Dictionary = {}
		if story.get("features") is Dictionary:
			features = (story["features"] as Dictionary).duplicate(true)
		var kept: Array = []
		var raw_rows: Variant = features.get(String(ExteriorDetails.BUCKET_KEY), [])
		if raw_rows is Array:
			for item in raw_rows as Array:
				if not (item is Dictionary):
					continue
				var row: Dictionary = item
				if owned.has(str(row.get("placement_id", ""))):
					continue
				kept.append(row.duplicate(true))
		if by_story.has(story_id):
			for item in by_story[story_id] as Array:
				kept.append((item as Dictionary).duplicate(true))
			by_story.erase(story_id)
		features[String(ExteriorDetails.BUCKET_KEY)] = kept
		story["features"] = features
	for story_id in by_story.keys():
		issues.append(_issue(ISSUE_ATTACHMENT_STORY,
			"An attachment anchors to story '%s', which this shell no longer has." % str(story_id),
			StringName(str(story_id))))


# --- colorways ---------------------------------------------------------------


## Apply a named-slot map to the authoring value. Paint slots replace `finishes`
## rows on that slot; `frame` and `glass` restyle every opening unit. The wall
## field also drives the priced facade, so the look and the price agree.
## Keys: paints (rows written), units (opening rows restyled), facade (String).
static func _apply_slots(authoring: Dictionary, slots: Dictionary) -> Dictionary:
	var paint_values: Dictionary = {}
	for slot in TemplateSchema.PAINT_SLOTS:
		var key := String(slot)
		if slots.has(key):
			paint_values[key] = str(slots[key])
	var frame_value := str(slots.get(String(TemplateSchema.SLOT_FRAME), ""))
	var glass_value := str(slots.get(String(TemplateSchema.SLOT_GLASS), ""))
	var paints := 0
	var units := 0
	for raw in authoring.get("stories", []) as Array:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		var story_id := str(story.get("story_id", ""))
		var features: Dictionary = {}
		if story.get("features") is Dictionary:
			features = (story["features"] as Dictionary).duplicate(true)
		var opening_rows: Variant = features.get(String(FacadeOpenings.BUCKET), [])
		if opening_rows is Array:
			for item in opening_rows as Array:
				if not (item is Dictionary):
					continue
				var row: Dictionary = item
				var restyled := false
				if not frame_value.is_empty():
					row["frame"] = frame_value
					restyled = true
				if not glass_value.is_empty():
					row["glass"] = glass_value
					restyled = true
				if restyled:
					units += 1
		# A matching perimeter row is reused, so a second resolve of the same
		# slots is the same value (ids included) and not a rewrite with new ids.
		var finishes: Array = []
		var reused: Dictionary = {}
		var raw_finishes: Variant = features.get(String(FacadeFinishes.BUCKET), [])
		if raw_finishes is Array:
			for item in raw_finishes as Array:
				if not (item is Dictionary):
					continue
				var row: Dictionary = item
				var slot_key := str(row.get("slot", ""))
				if not paint_values.has(slot_key):
					finishes.append(row.duplicate(true))
					continue
				if reused.has(slot_key):
					continue
				if str(row.get("finish_id", "")) != str(paint_values[slot_key]):
					continue
				if str(row.get("scope", "")) != String(FacadeFinishes.SCOPE_PERIMETER):
					continue
				reused[slot_key] = row.duplicate(true)
		for key in paint_values.keys():
			if reused.has(key):
				finishes.append(reused[key])
			else:
				finishes.append({
					"paint_id": "paint_%s_%s" % [story_id, str(key)],
					"slot": str(key),
					"finish_id": str(paint_values[key]),
					"scope": String(FacadeFinishes.SCOPE_PERIMETER),
					"anchor": {},
					"face": String(FacadeFinishes.FACE_OUTWARD),
				})
			paints += 1
		features[String(FacadeFinishes.BUCKET)] = finishes
		story["features"] = features
	var facade := ""
	if paint_values.has(String(TemplateSchema.SLOT_WALL_FIELD)):
		var finish := FacadeCatalog.finish(StringName(str(paint_values[String(TemplateSchema.SLOT_WALL_FIELD)])))
		var base := StringName(str(finish.get("base_material", "")))
		if BuildingCosts.is_known_facade(base):
			facade = String(base)
	return {"paints": paints, "units": units, "facade": facade}


# --- assembly ----------------------------------------------------------------


## Build the variant shell through the frozen assembly entry point. The result
## carries a fresh `feature_cents` and the floors, opening cuts and finish
## materials a Save & Place of this variant would produce. Loose props ride on
## the blueprint, not on authoring, so they are handed to the draft separately:
## the assembly prices them once through the canonical shell cost.
static func _assemble_variant(
	blueprint: BuildingBlueprint,
	authoring: Dictionary,
	roof: String,
	facade: StringName
) -> Dictionary:
	var draft := ExteriorAssembly.snapshot_from_authoring(authoring)
	if (draft.get("stories", []) as Array).is_empty():
		return {"ok": false, "reason": "The template has no stories to share."}
	draft["title"] = blueprint.name
	var options: Dictionary = draft.get("options", {})
	options["id"] = String(blueprint.id)
	options["roof"] = roof.strip_edges().to_upper()
	options["facade"] = String(facade)
	options["use_tag"] = String(blueprint.use_tag)
	draft["options"] = options
	draft["props"] = blueprint.props.duplicate(true)
	var result := ExteriorAssembly.assemble(draft)
	var assembled: Variant = result.get("blueprint", null)
	if not (assembled is BuildingBlueprint):
		return {"ok": false, "reason": "The variant shell could not be assembled."}
	if bool(result.get("blocking", true)):
		var reason := ExteriorAssembly.first_blocking_reason(result)
		return {
			"ok": false,
			"reason": reason if not reason.is_empty() else "The variant shell is incomplete.",
		}
	var placed: BuildingBlueprint = assembled
	return {"ok": true, "blueprint": placed}


# --- helpers -----------------------------------------------------------------


static func _issue(code: StringName, reason: String, target: StringName) -> Dictionary:
	return {
		"code": code,
		"severity": SEVERITY_ADVISORY,
		"reason": reason,
		"target_id": target,
	}


static func refusal(code: StringName, reason: String) -> Dictionary:
	return {
		"ok": false,
		"reason_code": code,
		"reason": reason,
		"blueprint": null,
		"template_id": &"",
		"variant_id": &"",
		"colorway_id": &"",
		"style_id": &"",
		"roof": &"",
		"facade": &"",
		"slots": {},
		"openings_layout": &"",
		"attachments": [],
		"story_ids": [],
		"heights": PackedFloat32Array(),
		"geometry_signature": 0,
		"signature": 0,
		"shell_cents": 0,
		"feature_cents": 0,
		"issues": [],
		"template": {},
	}
