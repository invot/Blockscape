extends "res://tests/TestCase.gd"
## BC5.5 — original starter templates and finish assets.
##
## Acceptance covered: the three explicit template resources load and validate,
## every variant resolves through the public template surface and renders through
## the public assembly and shell builders, style references are stable across
## resolve and a value round trip, colorways remap named slots only, shared and
## custom opening layouts differ and park their rows, a Resource round trip keeps
## the template record and the quote, the PBR finish assets are original,
## representative and catalog-valid, the credit ledger covers both new folders,
## and the three designs are recognisably different sizes with the first release
## features (porch, drive-through, stepped/linked tower with a split-level site).
##
## Fixtures are the shipped .tres files under res://assets/blueprints/creator/.
## Nothing is mocked: resolution runs through BlueprintLibrary.resolve_variant()
## and meshing through BuildingShellBuilder and ExteriorAssembly.assemble().

const TEMPLATE_DIR := "res://assets/blueprints/creator"
const MATERIAL_DIR := "res://assets/materials/building_creator"
const GROUP_COUNT := 6
const EPSILON := 0.01

const TEMPLATES: Array[Dictionary] = [
	{
		"slug": "stock_terrace_porch",
		"template_id": "tmpl_terrace_porch",
		"name": "Terrace Porch House",
		"style": "creator_terrace",
		"stories": 2,
		"variants": 2,
		"colorways": 3,
		"roof": "GABLE",
	},
	{
		"slug": "stock_corner_storefront",
		"template_id": "tmpl_corner_storefront",
		"name": "Corner Store and Drive-Through",
		"style": "creator_storefront",
		"stories": 2,
		"variants": 2,
		"colorways": 3,
		"roof": "PARAPET",
	},
	{
		"slug": "stock_highstreet_tower",
		"template_id": "tmpl_highstreet_tower",
		"name": "High Street Mixed-Use Tower",
		"style": "creator_tower",
		"stories": 20,
		"variants": 3,
		"colorways": 3,
		"roof": "PARAPET",
	},
]

var _loaded: Dictionary = {}
var _resolved_cache: Dictionary = {}
## Not a const: the process id is only known at construction time.
var _round_trip_dir: String = "user://bc55_roundtrip_%d" % OS.get_process_id()


# --- fixtures ----------------------------------------------------------------

func _row(slug: String) -> Dictionary:
	for row in TEMPLATES:
		if str(row["slug"]) == slug:
			return row
	return {}


func _blueprint(slug: String) -> BuildingBlueprint:
	if _loaded.has(slug):
		return _loaded[slug] as BuildingBlueprint
	var path := TEMPLATE_DIR + "/" + slug + ".tres"
	if not FileAccess.file_exists(path):
		return null
	var blueprint := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as BuildingBlueprint
	_loaded[slug] = blueprint
	return blueprint


func _record(slug: String) -> Dictionary:
	var blueprint := _blueprint(slug)
	if blueprint == null:
		return {}
	return TemplateSchema.read(blueprint)


func _variant_ids(record: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for variant in TemplateSchema.variants(record):
		out.append(str(variant["variant_id"]))
	return out


func _first_variant(record: Dictionary) -> Dictionary:
	var rows := TemplateSchema.variants(record)
	return rows[0] if not rows.is_empty() else {}


func _resolved(slug: String, variant_id: String, colorway_id: String = "") -> Dictionary:
	var key := "%s|%s|%s" % [slug, variant_id, colorway_id]
	if _resolved_cache.has(key):
		return _resolved_cache[key] as Dictionary
	var blueprint := _blueprint(slug)
	if blueprint == null:
		return {}
	var result := BlueprintLibrary.resolve_variant(
		blueprint, StringName(variant_id), StringName(colorway_id)
	)
	_resolved_cache[key] = result
	return result


func _triangles(mesh: Variant) -> int:
	var total := 0
	if not (mesh is ArrayMesh):
		return total
	var array_mesh := mesh as ArrayMesh
	for surface in array_mesh.get_surface_count():
		var arrays := array_mesh.surface_get_arrays(surface)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		total += indices.size() / 3
	return total


func _story_rows(blueprint: BuildingBlueprint) -> Array:
	var raw: Variant = blueprint.authoring.get("stories", [])
	return raw as Array if raw is Array else []


func _story_features(blueprint: BuildingBlueprint, story_id: String) -> Dictionary:
	for raw in _story_rows(blueprint):
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		if str(story.get("story_id", "")) == story_id:
			var features: Variant = story.get("features", {})
			return features as Dictionary if features is Dictionary else {}
	return {}


func _site_items(blueprint: BuildingBlueprint) -> Array:
	var features: Variant = blueprint.authoring.get("features", {})
	if not (features is Dictionary):
		return []
	var site: Variant = (features as Dictionary).get("site", {})
	if not (site is Dictionary):
		return []
	var items: Variant = (site as Dictionary).get("items", [])
	return items as Array if items is Array else []


## Authoring stores a block rect as [x, y, width, height]; a live value may already
## be a Rect2. Both decode the same way so the width test does not fail open.
func _rect_from(value: Variant) -> Rect2:
	if value is Rect2:
		return value
	if value is Array:
		var row: Array = value
		if row.size() >= 4:
			return Rect2(float(row[0]), float(row[1]), float(row[2]), float(row[3]))
	return Rect2()


func _authored_openings(blueprint: BuildingBlueprint, kind: String) -> int:
	var total := 0
	for raw in _story_rows(blueprint):
		if not (raw is Dictionary):
			continue
		var features: Variant = (raw as Dictionary).get("features", {})
		if not (features is Dictionary):
			continue
		for row in ((features as Dictionary).get("openings", []) as Array):
			if row is Dictionary and str((row as Dictionary).get("kind", "")) == kind:
				total += 1
	return total


func _massing(blueprint: BuildingBlueprint) -> Dictionary:
	var features: Variant = blueprint.authoring.get("features", {})
	if not (features is Dictionary):
		return {}
	var plan: Variant = (features as Dictionary).get("massing", {})
	return plan as Dictionary if plan is Dictionary else {}


func _is_power_of_two(value: int) -> bool:
	return value > 0 and (value & (value - 1)) == 0


# --- 1. explicit assets -------------------------------------------------------

func test_the_three_stock_templates_load_from_explicit_paths() -> void:
	var ids: Dictionary = {}
	for row in TEMPLATES:
		var slug := str(row["slug"])
		var path := TEMPLATE_DIR + "/" + slug + ".tres"
		check_true(FileAccess.file_exists(path), "%s exists" % path)
		var blueprint := _blueprint(slug)
		check_ne(blueprint, null, "%s loads as a BuildingBlueprint" % slug)
		if blueprint == null:
			continue
		check_true(blueprint.validate(), "%s validates" % slug)
		check_true(blueprint.has_authoring(), "%s carries authored stories" % slug)
		check_eq(String(blueprint.id), slug, "%s keeps its stock id" % slug)
		check_eq(blueprint.storeys(), int(row["stories"]), "%s storey count" % slug)
		check_eq(blueprint.get_meta("origin", ""), "blockscape_original",
			"%s declares original origin" % slug)
		check_eq(blueprint.get_meta("creator_style", ""), row["style"],
			"%s keeps its style reference on the resource" % slug)
		check_eq(String(blueprint.style_id), str(row["style"]), "%s style id" % slug)
		check_eq(String(blueprint.effective_roof_type_name()), str(row["roof"]),
			"%s effective roof" % slug)
		check_true(BuildingCosts.is_known_facade(blueprint.facade_material_id),
			"%s facade id is priced" % slug)
		check_true(blueprint.calculate_base_cost() > 0, "%s has a positive quote" % slug)

		var record := TemplateSchema.read(blueprint)
		var check := TemplateSchema.validate(record)
		check_true(bool(check["ok"]), "%s template record is valid: %s" % [slug, check["reason"]])
		check_eq(str(record.get("template_id", "")), str(row["template_id"]),
			"%s template id is stable" % slug)
		check_eq(str(record.get("name", "")), str(row["name"]), "%s template name" % slug)
		check_eq(str(record.get("style_id", "")), str(row["style"]),
			"%s template style reference" % slug)
		check_eq(TemplateSchema.variants(record).size(), int(row["variants"]),
			"%s variant count" % slug)
		check_eq(TemplateSchema.colorways(record).size(), int(row["colorways"]),
			"%s colorway count" % slug)
		check_true(str(record["template_id"]).begins_with("tmpl_"),
			"%s template id is authored, not a process counter" % slug)
		ids[str(record["template_id"])] = true
	check_eq(ids.size(), TEMPLATES.size(), "every template id is unique")


# --- 2. rendering through public assembly -------------------------------------

func test_every_variant_renders_through_public_assembly() -> void:
	for row in TEMPLATES:
		var slug := str(row["slug"])
		var record := _record(slug)
		for variant in TemplateSchema.variants(record):
			var variant_id := str(variant["variant_id"])
			var resolved := _resolved(slug, variant_id)
			var label := "%s/%s" % [slug, variant_id]
			check_true(bool(resolved.get("ok", false)),
				"%s resolves: %s" % [label, str(resolved.get("reason", ""))])
			if not bool(resolved.get("ok", false)):
				continue
			var placed := resolved["blueprint"] as BuildingBlueprint
			check_ne(placed, null, "%s returns a blueprint" % label)
			if placed == null:
				continue
			check_true(placed.validate(), "%s resolves to a valid blueprint" % label)
			check_eq(String(resolved["roof"]), str(variant["roof"]), "%s roof matches" % label)
			check_eq(String(placed.style_id), str(variant["style_id"]), "%s style matches" % label)
			check_eq(placed.storeys(), int(row["stories"]), "%s keeps the shared stories" % label)

			var shell := BuildingShellBuilder.build_mesh(placed)
			check_true(_triangles(shell) > 0, "%s shell mesh has triangles" % label)
			var bounds := shell.get_aabb()
			check_true(bounds.size.y > 2.0, "%s shell has height" % label)
			check_true(bounds.size.x > 2.0 and bounds.size.z > 2.0,
				"%s shell has a plan footprint" % label)

			var assembled := ExteriorAssembly.assemble(
				ExteriorAssembly.snapshot_from_blueprint(placed)
			)
			check_true(bool(assembled["can_save"]), "%s assembles as savable" % label)
			check_false(bool(assembled["blocking"]),
				"%s assembles without blocking issues" % label)
			check_eq(int(assembled["estimated_cents"]), placed.calculate_base_cost(),
				"%s assembly quote equals the blueprint quote" % label)
			check_eq(int(resolved["shell_cents"]), placed.calculate_base_cost(),
				"%s resolve quote equals the blueprint quote" % label)
			var groups: Dictionary = assembled["groups"]
			check_eq((groups["items"] as Array).size(), GROUP_COUNT,
				"%s publishes every assembly group" % label)
			check_true(_triangles(assembled["mesh"]) > 0, "%s assembly mesh has triangles" % label)
			check_true(_triangles(assembled["mesh"]) >= _triangles(shell),
				"%s assembly mesh covers the shell" % label)


# --- 3. style references ------------------------------------------------------

func test_style_references_are_stable_and_applied() -> void:
	var seen: Dictionary = {}
	for row in TEMPLATES:
		var slug := str(row["slug"])
		var record := _record(slug)
		var family := str(record.get("style_id", ""))
		check_false(family.is_empty(), "%s names a style family" % slug)
		for variant in TemplateSchema.variants(record):
			var style := str(variant.get("style_id", ""))
			var variant_id := str(variant["variant_id"])
			check_false(style.is_empty(), "%s/%s names a style" % [slug, variant_id])
			check_true(style.begins_with(family + "_"),
				"%s/%s style belongs to the template family" % [slug, variant_id])
			check_false(seen.has(style), "%s style is unique: %s" % [slug, style])
			seen[style] = true
			var resolved := _resolved(slug, variant_id)
			check_true(bool(resolved.get("ok", false)), "%s/%s resolves" % [slug, variant_id])
			if not bool(resolved.get("ok", false)):
				continue
			var placed := resolved["blueprint"] as BuildingBlueprint
			check_eq(String(placed.style_id), style,
				"%s/%s style reaches the placed blueprint" % [slug, variant_id])
			check_eq(str((resolved["template"] as Dictionary).get("style_id", "")), family,
				"%s/%s keeps the template style on the resolved record" % [slug, variant_id])
			# A value round trip keeps the style and the price.
			var copied := BuildingBlueprint.from_dict(placed.to_dict())
			check_ne(copied, null, "%s/%s survives a value round trip" % [slug, variant_id])
			if copied == null:
				continue
			check_eq(String(copied.style_id), style,
				"%s/%s style survives the round trip" % [slug, variant_id])
			check_eq(copied.calculate_base_cost(), placed.calculate_base_cost(),
				"%s/%s price survives the round trip" % [slug, variant_id])


# --- 4. colorways -------------------------------------------------------------

func test_colorways_remap_named_slots_only() -> void:
	for row in TEMPLATES:
		var slug := str(row["slug"])
		var record := _record(slug)
		var first := _first_variant(record)
		var variant_id := str(first["variant_id"])
		var colorways := TemplateSchema.colorways(record)
		check_true(colorways.size() >= 2, "%s has curated colorways" % slug)
		var base := _resolved(slug, variant_id, str(colorways[0]["colorway_id"]))
		check_true(bool(base.get("ok", false)), "%s base colorway resolves" % slug)
		if not bool(base.get("ok", false)):
			continue
		var base_signature := int(base["geometry_signature"])
		for colorway in colorways:
			var colorway_id := str(colorway["colorway_id"])
			var applied := _resolved(slug, variant_id, colorway_id)
			check_true(bool(applied.get("ok", false)),
				"%s/%s resolves: %s" % [slug, colorway_id, str(applied.get("reason", ""))])
			if not bool(applied.get("ok", false)):
				continue
			check_eq(int(applied["geometry_signature"]), base_signature,
				"%s/%s changes no geometry" % [slug, colorway_id])
			var placed := applied["blueprint"] as BuildingBlueprint
			check_eq(String(placed.style_id), str(first["style_id"]),
				"%s/%s keeps the variant style" % [slug, colorway_id])
			var slots: Dictionary = applied["slots"]
			var defined: Dictionary = colorway.get("slots", {})
			for key in defined.keys():
				check_eq(str(slots.get(str(key), "")), str(defined[key]),
					"%s/%s applies slot %s" % [slug, colorway_id, str(key)])
			for key in slots.keys():
				var slot_id := StringName(str(key))
				check_true(TemplateSchema.SLOT_IDS.has(slot_id),
					"%s/%s names a real slot: %s" % [slug, colorway_id, str(key)])
				var value := StringName(str(slots[key]))
				if TemplateSchema.PAINT_SLOTS.has(slot_id):
					check_true(FacadeCatalog.has_finish(value),
						"%s/%s slot %s names a finish" % [slug, colorway_id, str(key)])
				elif slot_id == TemplateSchema.SLOT_FRAME:
					check_true(FacadeCatalog.has_frame(value),
						"%s/%s frame is a profile" % [slug, colorway_id])
				elif slot_id == TemplateSchema.SLOT_GLASS:
					check_true(FacadeCatalog.has_glass(value),
						"%s/%s glass is a profile" % [slug, colorway_id])
		var missing := BlueprintLibrary.resolve_variant(
			_blueprint(slug), StringName(variant_id), &"cw_does_not_exist"
		)
		check_false(bool(missing.get("ok", true)), "%s refuses an unknown colorway" % slug)
		check_eq(String(missing.get("reason_code", "")), "colorway_missing",
			"%s names the unknown colorway" % slug)


# --- 5. shared and custom openings -------------------------------------------

func test_shared_and_custom_openings_are_examples() -> void:
	var layouts: Dictionary = {}
	for row in TEMPLATES:
		var record := _record(str(row["slug"]))
		for variant in TemplateSchema.variants(record):
			layouts[str(variant.get("layout", ""))] = true
	check_true(layouts.has("shared"), "a shared elevation example ships")
	check_true(layouts.has("custom"), "a custom elevation example ships")

	var tower := _blueprint("stock_highstreet_tower")
	var tower_record := _record("stock_highstreet_tower")
	var shared_variant := "var_tower_curtain"
	var custom := TemplateSchema.find_variant(tower_record, &"var_tower_brick_custom")
	check_eq(str(custom.get("layout", "")), "custom", "the tower custom variant is custom")
	var custom_rows: Dictionary = custom.get("custom_openings", {})
	var shared_rows: Dictionary = tower_record.get("shared_openings", {})
	check_true(custom_rows.size() < shared_rows.size(),
		"the custom layout drops the crown openings")
	check_eq(shared_rows.size(), 20, "every tower story has a shared elevation")
	var shared_resolved := _resolved("stock_highstreet_tower", shared_variant)
	var custom_resolved := _resolved("stock_highstreet_tower", str(custom["variant_id"]))
	check_true(bool(shared_resolved.get("ok", false)), "the shared tower variant resolves")
	check_true(bool(custom_resolved.get("ok", false)), "the custom tower variant resolves")
	if bool(shared_resolved.get("ok", false)) and bool(custom_resolved.get("ok", false)):
		var shared_count := (shared_resolved["blueprint"] as BuildingBlueprint).opening_count("window")
		var custom_count := (custom_resolved["blueprint"] as BuildingBlueprint).opening_count("window")
		check_true(custom_count < shared_count,
			"custom elevation has fewer windows (%d < %d)" % [custom_count, shared_count])
		check_eq(shared_count - custom_count, 12,
			"the four crown stories drop three windows each")
		var crown: Dictionary = _story_features(custom_resolved["blueprint"] as BuildingBlueprint,
			"story_17")
		check_eq(((crown.get("openings", []) as Array)).size(), 0,
			"the custom crown story is blank")
		var shared_crown: Dictionary = _story_features(
			shared_resolved["blueprint"] as BuildingBlueprint, "story_17")
		check_true(((shared_crown.get("openings", []) as Array)).size() > 0,
			"the shared crown story keeps its openings")

	# Switching shared -> custom again parks the rows: they come back unchanged.
	var parked := TemplateSchema.set_layout(tower_record, &"var_tower_brick_custom", &"shared")
	check_true(bool(parked.get("ok", false)), "the custom variant switches to shared")
	if bool(parked.get("ok", false)):
		var recombined := TemplateSchema.set_layout(
			parked["template"] as Dictionary, &"var_tower_brick_custom", &"custom"
		)
		check_true(bool(recombined.get("ok", false)), "the variant switches back to custom")
		if bool(recombined.get("ok", false)):
			var resumed := TemplateSchema.find_variant(recombined["template"] as Dictionary,
				&"var_tower_brick_custom")
			check_eq(resumed.get("custom_openings", {}), custom_rows,
				"the parked custom rows are kept exactly")

	var store := _record("stock_corner_storefront")
	var store_custom := TemplateSchema.find_variant(store, &"var_store_brick_custom")
	check_eq(str(store_custom.get("layout", "")), "custom", "the store custom variant is custom")
	var store_shared := _resolved("stock_corner_storefront", "var_store_render")
	var store_custom_resolved := _resolved("stock_corner_storefront", "var_store_brick_custom")
	if bool(store_shared.get("ok", false)) and bool(store_custom_resolved.get("ok", false)):
		check_true(
			(store_custom_resolved["blueprint"] as BuildingBlueprint).opening_count("window")
				< (store_shared["blueprint"] as BuildingBlueprint).opening_count("window"),
			"the store custom upper floor has fewer windows"
		)


# --- 6. Resource round trip ---------------------------------------------------

func test_a_resource_round_trip_keeps_the_template() -> void:
	DirAccess.make_dir_recursive_absolute(_round_trip_dir)
	for row in TEMPLATES:
		var slug := str(row["slug"])
		var blueprint := _blueprint(slug)
		if blueprint == null:
			check_true(false, "%s loads for the round trip" % slug)
			continue
		var path := _round_trip_dir + "/" + slug + ".tres"
		var error := ResourceSaver.save(blueprint, path)
		check_eq(error, OK, "%s saves through ResourceSaver" % slug)
		if error != OK:
			continue
		var reopened := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as BuildingBlueprint
		check_ne(reopened, null, "%s reopens as a BuildingBlueprint" % slug)
		if reopened == null:
			continue
		check_true(reopened.validate(), "%s reopens valid" % slug)
		check_eq(reopened.storeys(), blueprint.storeys(), "%s keeps its stories" % slug)
		check_almost(reopened.total_height(), blueprint.total_height(), EPSILON,
			"%s keeps its heights" % slug)
		check_eq(reopened.calculate_base_cost(), blueprint.calculate_base_cost(),
			"%s keeps its quote" % slug)
		check_eq(String(reopened.style_id), String(blueprint.style_id),
			"%s keeps its style" % slug)
		check_eq(reopened.get_meta("origin", ""), "blockscape_original",
			"%s keeps its origin" % slug)
		check_eq(TemplateSchema.read(reopened), TemplateSchema.read(blueprint),
			"%s keeps its template record" % slug)
		var variant_id := str(_first_variant(TemplateSchema.read(blueprint))["variant_id"])
		var before := _resolved(slug, variant_id)
		var after := BlueprintLibrary.resolve_variant(reopened, StringName(variant_id))
		check_true(bool(after.get("ok", false)), "%s still resolves after reopen" % slug)
		if bool(after.get("ok", false)) and bool(before.get("ok", false)):
			check_eq(int(after["geometry_signature"]), int(before["geometry_signature"]),
				"%s keeps its geometry signature" % slug)
			check_eq(int(after["shell_cents"]), int(before["shell_cents"]),
				"%s keeps its resolved quote" % slug)
		DirAccess.remove_absolute(path)
	if DirAccess.dir_exists_absolute(_round_trip_dir):
		DirAccess.remove_absolute(_round_trip_dir)


# --- 7. finish assets ---------------------------------------------------------

func test_pbr_finish_assets_are_representative() -> void:
	var directory := DirAccess.open(MATERIAL_DIR)
	check_ne(directory, null, "the finish asset folder opens")
	if directory == null:
		return
	var files: Array[String] = []
	for entry in directory.get_files():
		if entry.ends_with(".tres"):
			files.append(entry)
	files.sort()
	check_true(files.size() >= 5, "the folder ships representative finishes (%d)" % files.size())

	var families: Dictionary = {}
	for row in TEMPLATES:
		families[str(row["style"])] = true
	var covered: Dictionary = {}
	for file in files:
		var material := ResourceLoader.load(MATERIAL_DIR + "/" + file, "",
			ResourceLoader.CACHE_MODE_IGNORE) as StandardMaterial3D
		check_ne(material, null, "%s loads as a StandardMaterial3D" % file)
		if material == null:
			continue
		check_eq(material.get_meta("origin", ""), "blockscape_original",
			"%s is original content" % file)
		var finish := StringName(str(material.get_meta("finish_id", "")))
		check_true(FacadeCatalog.has_finish(finish),
			"%s names a catalog finish: %s" % [file, String(finish)])
		covered[String(finish)] = true
		check_true(families.has(str(material.get_meta("style_id", ""))),
			"%s references a shipped style" % file)
		check_true(TemplateSchema.SLOT_IDS.has(StringName(str(material.get_meta("slot", "")))),
			"%s names a named material slot" % file)
		if material.albedo_texture != null:
			check_true(material.normal_enabled, "%s enables its normal map" % file)
			check_ne(material.normal_texture, null, "%s has a normal map" % file)
			check_ne(material.roughness_texture, null, "%s has a roughness map" % file)
			check_true(material.uv1_scale.x > 0.0, "%s tiles at a real scale" % file)
			var image := material.albedo_texture.get_image()
			if image != null:
				check_eq(image.get_width(), image.get_height(), "%s albedo is square" % file)
				check_true(_is_power_of_two(image.get_width()), "%s albedo is power-of-two" % file)
				check_true(image.get_width() <= 512, "%s albedo stays inside the texture budget" % file)
				check_true(material.get_meta("uv_per_m", 0.0) != 0.0,
					"%s states its metres per tile" % file)
		else:
			check_true(material.albedo_color.a < 1.0 or material.roughness < 0.6,
				"%s is a flat finish (glass or painted trim)" % file)

	# Every template's selected look names at least one finish this folder covers.
	for row in TEMPLATES:
		var record := _record(str(row["slug"]))
		var named := false
		for variant in TemplateSchema.variants(record):
			for key in (variant.get("slots", {}) as Dictionary).keys():
				if covered.has(str((variant["slots"] as Dictionary)[key])):
					named = true
		for colorway in TemplateSchema.colorways(record):
			for key in (colorway.get("slots", {}) as Dictionary).keys():
				if covered.has(str((colorway["slots"] as Dictionary)[key])):
					named = true
		check_true(named, "%s has a finish asset for its look" % str(row["slug"]))


# --- 8. credits and provenance ------------------------------------------------

func test_creator_assets_are_credited_as_original() -> void:
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.md")
	check_false(credits.is_empty(), "the credit ledger is readable")
	for folder in ["assets/blueprints/creator/", "assets/materials/building_creator/"]:
		var row := ""
		for line in credits.split("\n"):
			if line.begins_with("|") and line.contains(folder):
				row = line
				break
		check_false(row.is_empty(), "%s has a credit row" % folder)
		if not row.is_empty():
			check_true(row.contains("CC0-1.0"), "%s is CC0" % folder)
			check_true(row.to_lower().contains("original"), "%s is original content" % folder)
			check_true(row.to_lower().contains("no third-party"),
				"%s states it copies no third-party art" % folder)
	for row in TEMPLATES:
		var path := TEMPLATE_DIR + "/" + str(row["slug"]) + ".tres"
		var text := FileAccess.get_file_as_string(path)
		check_false(text.contains("http"), "%s embeds no external source" % str(row["slug"]))
		check_false(text.contains("res://assets/models"), "%s references no imported model" % str(row["slug"]))


# --- 9. three sizes and first release features --------------------------------

func test_three_sizes_and_first_release_features() -> void:
	var terrace := _blueprint("stock_terrace_porch")
	var store := _blueprint("stock_corner_storefront")
	var tower := _blueprint("stock_highstreet_tower")
	if terrace == null or store == null or tower == null:
		check_true(false, "the three templates load")
		return

	# Recognisable sizes: plan area and height both step up clearly.
	check_true(terrace.footprint_area() < store.footprint_area(),
		"the house is smaller in plan than the store")
	check_true(store.footprint_area() < tower.footprint_area(),
		"the store is smaller in plan than the tower")
	check_true(terrace.total_height() < store.total_height(),
		"the house is lower than the store")
	check_true(store.total_height() < tower.total_height(),
		"the store is lower than the tower")
	check_true(tower.total_height() >= 60.0, "the tower is a tall building")
	check_true(tower.total_height() / terrace.total_height() >= 8.0,
		"the tower is many times the house height")
	check_eq(tower.storeys(), 20, "the tower carries the full 20 stories")
	var tower_mesh := BuildingShellBuilder.build_mesh(tower)
	check_true(tower_mesh.get_aabb().size.y >= 60.0, "the tower mesh is tall at play distance")
	check_eq(String(terrace.effective_roof_type_name()), "GABLE",
		"the house has a pitched silhouette")
	check_eq(String(store.effective_roof_type_name()), "PARAPET",
		"the store has a flat parapet silhouette")

	# Residential: a real porch on the ground story.
	var porch_found := false
	for raw in (_story_features(terrace, "story_ground").get("details", []) as Array):
		if raw is Dictionary and str((raw as Dictionary).get("descriptor_id", "")) == "porch":
			porch_found = true
			var size: Dictionary = (raw as Dictionary).get("size", {})
			check_true(float(size.get("width", 0.0)) >= 3.0,
				"the porch is wide enough to read")
	check_true(porch_found, "the house ships a porch")

	# Commercial: a drive-through portal and storefront glazing.
	var drive_found := false
	for raw in _site_items(store):
		if not (raw is Dictionary):
			continue
		var item: Dictionary = raw
		if str(item.get("kind", "")) != "drive_through":
			continue
		drive_found = true
		var controls: Dictionary = item.get("controls", {})
		check_true(float(controls.get("portal_height_m", 0.0)) >= 2.4,
			"the drive-through portal clears a vehicle")
		check_true((item.get("points", []) as Array).size() >= 2,
			"the drive-through has a route")
	check_true(drive_found, "the store ships a drive-through lane")
	check_true(_authored_openings(store, "storefront") >= 2, "the store has storefront glazing")

	# Tower: stepped floors, a linked stack and the split-level site pad.
	var widths: Dictionary = {}
	var stacks: Dictionary = {}
	for raw in _story_rows(tower):
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		for block_raw in (story.get("blocks", []) as Array):
			if block_raw is Dictionary:
				var rect := _rect_from((block_raw as Dictionary).get("rect", []))
				widths[snappedf(rect.size.x, 0.01)] = true
		var stack_id := str(story.get("stack_id", ""))
		if not stack_id.is_empty():
			stacks[stack_id] = int(stacks.get(stack_id, 0)) + 1
	check_true(widths.size() >= 3, "the tower steps through at least three footprints")
	var linked := false
	for stack_id in stacks.keys():
		if int(stacks[stack_id]) >= 2:
			linked = true
	check_true(linked, "the tower links a stack of middle floors")
	var massing := _massing(tower)
	check_true((massing.get("platforms", []) as Array).size() >= 1,
		"the tower ships a split-level site pad")
	check_true((massing.get("access", []) as Array).size() >= 1,
		"the split level ships a stair or ramp")
	for raw in (massing.get("platforms", []) as Array):
		if raw is Dictionary:
			check_true(int((raw as Dictionary).get("level_steps", 0)) >= 1,
				"the pad lifts off grade in 0.2 m steps")
			check_true(bool((raw as Dictionary).get("skirt", false)),
				"the pad carries a foundation skirt")
