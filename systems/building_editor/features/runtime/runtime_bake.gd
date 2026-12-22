class_name RuntimeBake
extends RefCounted
## BC5.4 — compile a resolved exterior into one runtime asset.
##
## Input is the BC4.2 seam: a BuildingBlueprint and, optionally, the
## ExteriorAssembly.assemble() result the Studio or placement just produced.
## Nothing here writes editor data: the assembly result stays the source of truth
## for the groups it resolves, and this module only reads it.
##
## What the bake does:
##   1. key  — RuntimeValueKey over the blueprint value, the selected variant and
##             the caller's material parameters. Canonical, so a reloaded equal
##             blueprint reuses the same asset even when Godot reorders keys.
##   2. split — the shell becomes one component per storey and the facade one
##             component per opening panel or open-wall run. Components with the
##             same material + geometry share a RuntimeBatch (MultiMesh).
##   3. join — the remaining components merge back into one ArrayMesh per group,
##             one indexed surface per material, exactly as the preview groups do.
##   4. keep — roofs, details, massing and site come straight from the assembly
##             groups, so a baked building cannot drift from its Studio preview.
##
## A legacy blueprint (no authoring record) takes the existing
## BuildingShellBuilder path unchanged: no batching, one group, same geometry.

const FORMAT_VERSION := 1
const MIN_BATCH := 2
const DEFAULT_DETAIL_CULL := 160.0
const DEFAULT_FAR_BEGIN := 180.0
const DEFAULT_FAR_END := 520.0
const PANEL_EPSILON := 0.001

## Taken from the resolved assembly unchanged: the preview and the bake read one mesh.
## Details are rebuilt per placement so a repeated balcony, rail or porch batches.
const RESOLVED_GROUPS: Array[StringName] = [&"roofs", &"site", &"massing"]
const DETACHED_GROUPS: Array[StringName] = [&"site"]

static var _generation := 0


# --- key ----------------------------------------------------------------------


## Cache key. Includes the whole blueprint value (feature data), the selected
## variant/colorway and the material parameters, so an edit or a variant switch
## always makes a new key and an equal reload always makes the same one.
static func key_for(blueprint: BuildingBlueprint, options: Dictionary = {}) -> String:
	if blueprint == null:
		return "v1:none"
	var identity := variant_identity(blueprint)
	var variant_id := StringName(str(options.get("variant_id", identity["variant_id"])))
	var colorway_id := StringName(str(options.get("colorway_id", identity["colorway_id"])))
	var material_value: Variant = options.get("material_params", {})
	var material_params: Variant = material_value if material_value is Dictionary else {}
	return "rt%d:%s" % [FORMAT_VERSION, RuntimeValueKey.of({
		"blueprint": blueprint.to_dict(),
		"variant_id": String(variant_id),
		"colorway_id": String(colorway_id),
		"template_id": String(identity["template_id"]),
		"material_params": material_params,
		"options": bake_options(options),
	})]


## The template identity a resolved blueprint remembers. Empty for a shell that was
## never a template; options.variant_id / options.colorway_id override it.
static func variant_identity(blueprint: BuildingBlueprint) -> Dictionary:
	var out := {"template_id": &"", "variant_id": &"", "colorway_id": &""}
	if blueprint == null:
		return out
	var authoring: Dictionary = blueprint.authoring
	var record_value: Variant = authoring.get(TemplateSchema.KEY, null)
	if not (record_value is Dictionary):
		return out
	var record: Dictionary = record_value
	out["template_id"] = StringName(str(record.get("template_id", &"")))
	var selected_value: Variant = record.get("selected", {})
	if selected_value is Dictionary:
		var selected: Dictionary = selected_value
		out["variant_id"] = StringName(str(selected.get("variant_id", &"")))
		out["colorway_id"] = StringName(str(selected.get("colorway_id", &"")))
	return out


## The options that change the compiled output. Collision mode and node names do
## not: they are presentation choices made at mount time.
static func bake_options(options: Dictionary) -> Dictionary:
	return {
		"min_batch": maxi(1, int(options.get("min_batch", MIN_BATCH))),
		"detail_cull": maxf(0.0, float(options.get("detail_cull", DEFAULT_DETAIL_CULL))),
		"far_lod": bool(options.get("far_lod", false)),
		"far_begin": maxf(1.0, float(options.get("far_begin", DEFAULT_FAR_BEGIN))),
		"far_end": maxf(2.0, float(options.get("far_end", DEFAULT_FAR_END))),
		"occlusion": str(options.get("occlusion", RuntimeOcclusion.MODE_SAFE_BANDS)),
	}


# --- build --------------------------------------------------------------------


## `key` lets a cache owner compute the canonical key once and pass it in; build()
## only hashes when no key is given.
static func build(
	blueprint: BuildingBlueprint,
	options: Dictionary = {},
	assembly: Dictionary = {},
	key: String = ""
) -> RuntimeAsset:
	_generation += 1
	var asset := RuntimeAsset.new()
	asset.generation = _generation
	asset.key = key if not key.is_empty() else key_for(blueprint, options)
	asset.options = bake_options(options)
	asset.detached_groups = DETACHED_GROUPS.duplicate()
	if blueprint == null:
		asset.mode = &"legacy_fallback"
		asset.fallback_reason = "no_blueprint"
		return asset
	asset.blueprint_id = blueprint.id
	var identity := variant_identity(blueprint)
	asset.variant_id = StringName(str(options.get("variant_id", identity["variant_id"])))
	asset.colorway_id = StringName(str(options.get("colorway_id", identity["colorway_id"])))

	if not blueprint.has_authoring():
		return _build_fallback(blueprint, asset, options, "legacy_shell")

	var resolved := assembly
	if not _is_assembly(resolved):
		resolved = _resolve(blueprint)
	if not _is_assembly(resolved):
		return _build_fallback(blueprint, asset, options, "assembly_unavailable")
	var baked: BuildingBlueprint = resolved.get("blueprint", null)
	if baked == null or baked.floors.is_empty():
		return _build_fallback(blueprint, asset, options, "assembly_empty")
	_build_authored(asset, baked, resolved, options)
	return asset


static func _is_assembly(result: Dictionary) -> bool:
	if result.is_empty():
		return false
	if not bool(result.get("compiled", false)):
		return false
	var groups_value: Variant = result.get("groups", null)
	if not (groups_value is Dictionary):
		return false
	return not ((groups_value as Dictionary).get("items", []) as Array).is_empty()


## Resolve a blueprint through the one assembly entry point. A placed authored
## blueprint always resolves; a malformed one falls back rather than guesses.
static func _resolve(blueprint: BuildingBlueprint) -> Dictionary:
	# A block building is one finished mesh; the assembly would redraw its walls.
	if not blueprint.blocks.is_empty():
		return {}
	var snapshot := ExteriorAssembly.snapshot_from_blueprint(blueprint)
	var result := ExteriorAssembly.assemble(snapshot)
	return result if _is_assembly(result) else {}


static func _build_authored(
	asset: RuntimeAsset,
	blueprint: BuildingBlueprint,
	resolved: Dictionary,
	options: Dictionary
) -> void:
	asset.mode = &"baked"
	var materials := BuildingMaterials.all()
	var groups: Dictionary = resolved.get("groups", {})
	var origin := Vector2.ZERO
	var origin_value: Variant = groups.get("origin", Vector2.ZERO)
	if origin_value is Vector2:
		origin = origin_value
	var views := ExteriorAssembly.authoring_story_views(blueprint)
	var components: Array[Dictionary] = []
	_append_shell_components(components, blueprint, views, origin, materials)
	_append_facade_components(components, blueprint, views, origin, materials)
	_append_detail_components(components, views, origin, materials)

	var min_batch := maxi(1, int(options.get("min_batch", MIN_BATCH)))
	var grouped := _group_components(components)
	var keys: Array = grouped.keys()
	keys.sort()
	var static_by_kind := {&"shell": [], &"facade": [], &"details": []}
	for geometry_key in keys:
		var bucket: Array = grouped[geometry_key]
		if bucket.size() >= min_batch:
			asset.batches.append(_make_batch(bucket))
			continue
		for raw in bucket:
			var comp: Dictionary = raw
			var kind := StringName(str(comp.get("kind", &"facade")))
			var rows: Array = static_by_kind.get(kind, [])
			rows.append(comp)
			static_by_kind[kind] = rows
	for kind in [&"shell", &"facade", &"details"]:
		var static_components: Array = static_by_kind.get(kind, [])
		if static_components.is_empty():
			continue
		var merged := _merge_components(static_components, materials)
		if merged.get_surface_count() > 0:
			asset.set_group(kind, merged)
	# The assembly's own groups keep the bake identical to the preview.
	for group_id in RESOLVED_GROUPS:
		var mesh := _group_mesh(groups, group_id)
		if mesh != null and mesh.get_surface_count() > 0:
			asset.set_group(group_id, mesh)
	asset.occlusion = RuntimeOcclusion.plan(blueprint, views, origin, options)
	refresh_stats(asset, materials)


## An authored blueprint whose assembly cannot be resolved, and every legacy shell.
## This is the existing supported path: one merged mesh, no batches, same coverage.
static func _build_fallback(
	blueprint: BuildingBlueprint,
	asset: RuntimeAsset,
	options: Dictionary,
	reason: String
) -> RuntimeAsset:
	asset.mode = &"legacy_fallback"
	asset.fallback_reason = reason
	var materials := BuildingMaterials.all()
	var mesh := BuildingShellBuilder.build_mesh(blueprint, materials)
	if mesh != null and mesh.get_surface_count() > 0:
		asset.set_group(&"shell", mesh)
	asset.occlusion = RuntimeOcclusion.plan(blueprint, [], Vector2.ZERO, options)
	refresh_stats(asset, materials)
	return asset


# --- shell components ---------------------------------------------------------


## One component per storey, built exactly as the BC4.2 shell group builds it, so
## two identical linked storeys produce one prototype mesh and N transforms.
static func _append_shell_components(
	components: Array[Dictionary],
	blueprint: BuildingBlueprint,
	views: Array[Dictionary],
	origin: Vector2,
	materials: Dictionary
) -> void:
	for index in blueprint.floors.size():
		var floor := blueprint.floors[index]
		if floor == null:
			continue
		var surfaces := MeshSurfaceSet.new()
		var holes: Array[PackedVector2Array] = []
		if index < views.size():
			holes = _copy_loops(views[index].get("courtyard_loops", []))
		ExteriorAssembly.append_slab_with_holes(
			surfaces, blueprint.get_floor_slab(index), holes, 0.0, origin
		)
		WallMeshBuilder.append_floor(floor, surfaces, 0.0, origin)
		BuildingShellBuilder.STOCK.tower_floor(surfaces, blueprint, index, 0.0, origin)
		var mesh := surfaces.commit(materials)
		if mesh.get_surface_count() == 0:
			continue
		var used := surfaces.material_ids()
		components.append({
			"kind": &"shell",
			"mesh": mesh,
			"transform": Transform3D(Basis.IDENTITY, Vector3(0.0, blueprint.floor_base_y(index), 0.0)),
			"material_ids": used,
			"geometry_key": "shell:" + RuntimeValueKey.geometry(mesh, used),
		})


# --- facade components --------------------------------------------------------


## Opening panels (glass, frames, mullions, reveals, trim) become one component
## each: the same window on another storey is the same geometry key and joins one
## batch. Open-wall runs stay per storey, because their chord differs.
static func _append_facade_components(
	components: Array[Dictionary],
	blueprint: BuildingBlueprint,
	views: Array[Dictionary],
	origin: Vector2,
	materials: Dictionary
) -> void:
	if views.is_empty():
		return
	var thickness := _blueprint_thickness(blueprint)
	var snapshot := ExteriorAssembly.snapshot_from_authoring(blueprint.authoring)
	var features_value: Variant = snapshot.get("features", {})
	var features: Dictionary = features_value if features_value is Dictionary else {}
	var massing := _resolve_massing(features, views)
	for index in views.size():
		var view: Dictionary = views[index]
		var story_id := StringName(str(view.get("story_id", &"")))
		var base := float(view.get("elevation", 0.0))
		var result := FacadeModule.evaluate(view, _extra_runs(massing, story_id), {
			"facade": String(blueprint.facade_material_id),
			"base_y": base,
			"thickness": thickness,
			"height": float(view.get("height", 3.0)),
		})
		var openings: Dictionary = result.get("openings", {})
		var descriptors: Array = openings.get("descriptors", [])
		for raw in descriptors:
			if not (raw is Dictionary):
				continue
			var descriptor: Dictionary = raw
			var run_id := StringName(str(descriptor.get("run_id", &"")))
			var base_material := _run_material(result, run_id, blueprint.facade_material_id)
			for raw_panel in descriptor.get("panels", []) as Array:
				if raw_panel is Dictionary:
					_append_panel_component(components, raw_panel as Dictionary, base_material, origin, materials)
		var wall_surfaces := MeshSurfaceSet.new()
		for raw in openings.get("runs", []) as Array:
			if not (raw is Dictionary):
				continue
			var run: Dictionary = raw
			if not bool(run.get("open_wall", false)):
				continue
			var wall := _wall_from_run(run, result, blueprint.facade_material_id, thickness)
			if wall == null:
				continue
			var wall_run_id := StringName(str(run.get("run_id", &"")))
			for raw_descriptor in descriptors:
				if not (raw_descriptor is Dictionary):
					continue
				var descriptor: Dictionary = raw_descriptor
				if StringName(str(descriptor.get("status", &""))) != &"placed":
					continue
				if StringName(str(descriptor.get("run_id", &""))) != wall_run_id:
					continue
				var opened := _opening_for_wall(wall, descriptor)
				if not opened.is_empty():
					wall.openings.append(opened)
			wall.sanitize_openings()
			var y := float(run.get("base_y", base))
			for piece in wall.tessellate(WallSegment.ARC_SEGMENTS):
				WallMeshBuilder.append_wall(piece, wall_surfaces, y, origin)
		var wall_mesh := wall_surfaces.commit(materials)
		if wall_mesh.get_surface_count() == 0:
			continue
		var used := wall_surfaces.material_ids()
		components.append({
			"kind": &"facade",
			"mesh": wall_mesh,
			"transform": Transform3D.IDENTITY,
			"material_ids": used,
			"geometry_key": "facade_wall:%d:" % index + RuntimeValueKey.geometry(wall_mesh, used),
		})


## One opening panel as a prototype plus a placement transform. Only a planar,
## perpendicular parallelogram becomes a batchable prototype; anything else (a
## skewed or trimmed panel) stays a static component with its exact geometry, so
## coverage never drops.
static func _append_panel_component(
	components: Array[Dictionary],
	panel: Dictionary,
	base_material: StringName,
	origin: Vector2,
	materials: Dictionary
) -> void:
	var raw_corners: Variant = panel.get("corners", [])
	if not (raw_corners is Array) or (raw_corners as Array).size() < 4:
		return
	var corners: Array = raw_corners
	if not (corners[0] is Vector3 and corners[1] is Vector3 and corners[2] is Vector3 and corners[3] is Vector3):
		return
	var normal_value: Variant = panel.get("normal", Vector3.UP)
	var normal: Vector3 = normal_value if normal_value is Vector3 else Vector3.UP
	if normal.length_squared() <= 0.0000000001:
		normal = Vector3.UP
	var slot := StringName(str(panel.get("slot", &"")))
	var material := BuildingMaterials.slot_material(slot, base_material)
	var o3 := Vector3(origin.x, 0.0, origin.y)
	var p0: Vector3 = corners[0] - o3
	var p1: Vector3 = corners[1] - o3
	var p2: Vector3 = corners[2] - o3
	var p3: Vector3 = corners[3] - o3
	var e1 := p1 - p0
	var e2 := p3 - p0
	var width := e1.length()
	var height := e2.length()
	if width > PANEL_EPSILON and height > PANEL_EPSILON:
		var square := (p0 + e1 + e2).distance_to(p2) <= PANEL_EPSILON
		var perpendicular := absf(e1.normalized().dot(e2.normalized())) <= PANEL_EPSILON
		if square and perpendicular:
			var axis_x := e1 / width
			var axis_z := e2 / height
			var basis := Basis(axis_x, axis_z.cross(axis_x), axis_z)
			var local_normal := basis.inverse() * normal
			if local_normal.length_squared() <= 0.0000000001:
				local_normal = Vector3.UP
			var prototype := MeshSurfaceSet.new()
			prototype.add_quad(
				Vector3.ZERO, Vector3(width, 0.0, 0.0),
				Vector3(width, 0.0, height), Vector3(0.0, 0.0, height),
				local_normal.normalized(), material
			)
			var mesh := prototype.commit(materials)
			if mesh.get_surface_count() > 0:
				components.append({
					"kind": &"facade",
					"mesh": mesh,
					"transform": Transform3D(basis, p0),
					"material_ids": [material],
					"geometry_key": "panel:" + RuntimeValueKey.geometry(mesh, [material]),
				})
				return
	# Not compatible: keep the exact quad, placed once.
	var exact := MeshSurfaceSet.new()
	exact.add_quad(p0, p1, p2, p3, normal.normalized(), material)
	var exact_mesh := exact.commit(materials)
	if exact_mesh.get_surface_count() == 0:
		return
	components.append({
		"kind": &"facade",
		"mesh": exact_mesh,
		"transform": Transform3D.IDENTITY,
		"material_ids": [material],
		"geometry_key": "panel_exact:%s" % RuntimeValueKey.geometry(exact_mesh, [material]),
	})


## One component per solved detail placement, recentred so its position is a
## transform. Twenty identical balcony or rail placements become one prototype and
## twenty transforms; a placement the solver blocked adds no geometry.
static func _append_detail_components(
	components: Array[Dictionary],
	story_views: Array[Dictionary],
	origin: Vector2,
	materials: Dictionary
) -> void:
	if story_views.is_empty():
		return
	var context := ExteriorDetails.context_from_stories(story_views, 0.0)
	for story in story_views:
		var features: Dictionary = story.get("features", {})
		var rows: Variant = features.get("details", [])
		if not (rows is Array) or (rows as Array).is_empty():
			continue
		var bucket := ExteriorDetails.assemble_bucket(rows, context)
		for raw in bucket.get("details", []) as Array:
			if not (raw is Dictionary):
				continue
			var mesh := ExteriorDetails.build_mesh(raw as Dictionary)
			if mesh == null or mesh.get_surface_count() == 0:
				continue
			_append_recentred_component(components, mesh, &"details", origin, materials)


## Move a placement's absolute mesh to its own origin and keep the offset as the
## transform. Two copies of the same rail then share one geometry key.
static func _append_recentred_component(
	components: Array[Dictionary],
	mesh: ArrayMesh,
	kind: StringName,
	origin: Vector2,
	materials: Dictionary
) -> void:
	var centre := mesh.get_aabb().get_center()
	var local := MeshSurfaceSet.new()
	_append_transformed(local, mesh, Transform3D(Basis.IDENTITY, -centre), materials)
	var local_mesh := local.commit(materials)
	if local_mesh.get_surface_count() == 0:
		return
	var used := local.material_ids()
	components.append({
		"kind": kind,
		"mesh": local_mesh,
		"transform": Transform3D(Basis.IDENTITY, centre - Vector3(origin.x, 0.0, origin.y)),
		"material_ids": used,
		"geometry_key": "%s:" % String(kind) + RuntimeValueKey.geometry(local_mesh, used),
	})


# --- assembly bridges ---------------------------------------------------------


## The same massing plan the assembly resolves, so a curve run lands on the same
## story. Public module entry points only.
static func _resolve_massing(features: Dictionary, stories: Array[Dictionary]) -> Dictionary:
	var plan: Dictionary = {}
	var stored: Variant = features.get("massing", null)
	if stored is Dictionary:
		plan = MassingPlan.from_feature(stored)
	else:
		var built := MassingPlan.from_stories(stories, features)
		var plan_value: Variant = built.get("plan", {})
		plan = plan_value if plan_value is Dictionary else {}
	return MassingPlan.evaluate(plan, {"ground_y": 0.0})


static func _extra_runs(massing: Dictionary, story_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in massing.get("curves", []) as Array:
		if not (raw is Dictionary):
			continue
		var curve: Dictionary = raw
		if StringName(str(curve.get("story_id", &""))) != story_id:
			continue
		out.append(MassingCurve.to_extra_run(curve, 0.0))
	return out


## The wall material a run's outward face resolves to. Same rule as the preview:
## the finish's base material, falling back to the shell facade.
static func _run_material(
	facade_result: Dictionary,
	run_id: StringName,
	fallback: StringName
) -> StringName:
	var finishes: Dictionary = facade_result.get("finishes", {})
	var assignments: Dictionary = finishes.get("assignments", {})
	var faces: Dictionary = assignments.get(str(run_id), {})
	var outward: Dictionary = faces.get(str(FacadeRuns.FACE_OUTWARD), {})
	var finish_id := StringName(str(outward.get("wall_field", &"")))
	if String(finish_id).is_empty():
		return BuildingMaterials.resolve(fallback, &"brick")
	var row := FacadeCatalog.finish(finish_id)
	if row.is_empty():
		return BuildingMaterials.resolve(fallback, &"brick")
	return BuildingMaterials.resolve(StringName(str(row.get("base_material", &""))), fallback)


static func _wall_from_run(
	run: Dictionary,
	facade_result: Dictionary,
	facade: StringName,
	thickness: float
) -> WallSegment:
	var start_value: Variant = run.get("start", run.get("a", null))
	var end_value: Variant = run.get("end", run.get("b", null))
	if not (start_value is Vector2) or not (end_value is Vector2):
		return null
	var wall := WallSegment.new()
	wall.start_pt = start_value
	wall.end_pt = end_value
	wall.arc_bulge = clampf(float(run.get("arc_bulge", run.get("bulge", 0.0))),
		-WallSegment.MAX_ARC_BULGE, WallSegment.MAX_ARC_BULGE)
	wall.height = clampf(float(run.get("height", 3.0)),
		WallSegment.MIN_HEIGHT, WallSegment.MAX_HEIGHT)
	wall.thickness = clampf(float(run.get("thickness", thickness)),
		WallSegment.MIN_THICKNESS, WallSegment.MAX_THICKNESS)
	var run_id := StringName(str(run.get("run_id", &"")))
	wall.material_id = _run_material(facade_result, run_id, facade)
	wall.refresh_kind()
	return wall


static func _opening_for_wall(wall: WallSegment, descriptor: Dictionary) -> Dictionary:
	var cut: Dictionary = descriptor.get("cut", {})
	if cut.is_empty():
		return {}
	var centre_value: Variant = cut.get("centre", null)
	if not (centre_value is Vector3):
		return {}
	var centre: Vector3 = centre_value
	var point := Vector2(centre.x, centre.z)
	var length := wall.chord_length()
	if length <= 0.0001:
		return {}
	var t := clampf((point - wall.start_pt).dot(wall.direction()) / length, 0.0, 1.0)
	var width := clampf(float(cut.get("width", 0.0)), 0.0, length)
	var sill := clampf(float(cut.get("sill", 0.0)), 0.0, wall.height)
	var opening_height := clampf(float(cut.get("height", 0.0)), 0.0, wall.height - sill)
	if width < WallSegment.MIN_OPENING_WIDTH or opening_height < 0.2:
		return {}
	return {
		"kind": "door" if sill <= 0.01 else "window",
		"t": t,
		"width": width,
		"height": opening_height,
		"sill": sill,
	}


static func _blueprint_thickness(blueprint: BuildingBlueprint) -> float:
	if blueprint.floors.is_empty() or blueprint.floors[0] == null:
		return ExteriorAssembly.DEFAULT_WALL_THICKNESS
	for raw in blueprint.floors[0].walls:
		if raw != null:
			return clampf((raw as WallSegment).thickness,
				ExteriorAssembly.MIN_WALL_THICKNESS, ExteriorAssembly.MAX_WALL_THICKNESS)
	return ExteriorAssembly.DEFAULT_WALL_THICKNESS


# --- component joining --------------------------------------------------------


static func _group_components(components: Array[Dictionary]) -> Dictionary:
	var out := {}
	for raw in components:
		var comp: Dictionary = raw
		var geometry_key := str(comp.get("geometry_key", ""))
		if geometry_key.is_empty():
			continue
		var bucket: Array = out.get(geometry_key, [])
		bucket.append(comp)
		out[geometry_key] = bucket
	return out


static func _make_batch(bucket: Array) -> RuntimeBatch:
	var first: Dictionary = bucket[0]
	var batch := RuntimeBatch.new()
	batch.kind = StringName(str(first.get("kind", &"")))
	batch.geometry_key = str(first.get("geometry_key", ""))
	batch.mesh = first.get("mesh", null) as ArrayMesh
	var materials_value: Variant = first.get("material_ids", [])
	if materials_value is Array:
		for material_id in materials_value as Array:
			batch.material_ids.append(StringName(str(material_id)))
	# MeshSurfaceSet.commit() writes one surface per material in sorted id order,
	# so surface i is material_ids[i] whenever the counts agree.
	if batch.mesh != null and batch.material_ids.size() == batch.mesh.get_surface_count():
		for surface in batch.mesh.get_surface_count():
			var material_id := batch.material_ids[surface]
			batch.material_triangles[material_id] = int(
				batch.material_triangles.get(material_id, 0)
			) + _surface_triangles(batch.mesh, surface)
	for raw in bucket:
		var comp: Dictionary = raw
		var transform_value: Variant = comp.get("transform", Transform3D.IDENTITY)
		if transform_value is Transform3D:
			batch.transforms.append(transform_value)
	return batch


static func _merge_components(components: Array, materials: Dictionary) -> ArrayMesh:
	var surfaces := MeshSurfaceSet.new()
	for raw in components:
		var comp: Dictionary = raw
		var mesh := comp.get("mesh", null) as ArrayMesh
		if mesh == null:
			continue
		var transform_value: Variant = comp.get("transform", Transform3D.IDENTITY)
		var transform: Transform3D = transform_value if transform_value is Transform3D else Transform3D.IDENTITY
		_append_transformed(surfaces, mesh, transform, materials)
	return surfaces.commit(materials)


## Merge one component mesh into the static set, keeping per-corner normals and
## palette material identity, the same way the assembly merges a feature mesh.
static func _append_transformed(
	surfaces: MeshSurfaceSet,
	mesh: ArrayMesh,
	transform: Transform3D,
	materials: Dictionary
) -> void:
	if mesh == null:
		return
	for surface in mesh.get_surface_count():
		var material := _material_id_for(mesh.surface_get_material(surface), materials)
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		var indices := PackedInt32Array()
		var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
		if index_value is PackedInt32Array:
			indices = index_value
		if indices.is_empty():
			indices.resize(vertices.size())
			for i in vertices.size():
				indices[i] = i
		var normals := PackedVector3Array()
		var normal_value: Variant = arrays[Mesh.ARRAY_NORMAL]
		if normal_value is PackedVector3Array:
			normals = normal_value
		var placed := PackedVector3Array()
		placed.resize(vertices.size())
		var rotated := PackedVector3Array()
		rotated.resize(vertices.size())
		for i in vertices.size():
			placed[i] = transform * vertices[i]
			var normal := normals[i] if i < normals.size() else Vector3.UP
			rotated[i] = (transform.basis * normal).normalized()
		for i in range(0, indices.size() - 2, 3):
			var ia := indices[i]
			var ib := indices[i + 1]
			var ic := indices[i + 2]
			if ia < 0 or ib < 0 or ic < 0:
				continue
			if ia >= placed.size() or ib >= placed.size() or ic >= placed.size():
				continue
			surfaces.add_triangle_normals(
				placed[ia], placed[ib], placed[ic],
				rotated[ia], rotated[ib], rotated[ic],
				material
			)


static func _group_mesh(groups: Dictionary, group_id: StringName) -> ArrayMesh:
	for raw in groups.get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row.get("id", &""))) != group_id:
			continue
		var mesh_value: Variant = row.get("mesh", null)
		return mesh_value as ArrayMesh
	return null


static func _copy_loops(value: Variant) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if value is Array:
		for raw in value as Array:
			if raw is PackedVector2Array and (raw as PackedVector2Array).size() >= 3:
				out.append(raw as PackedVector2Array)
	return out


static func _material_id_for(material: Variant, materials: Dictionary) -> StringName:
	if material is Material:
		for key in materials.keys():
			if materials[key] == material:
				return StringName(key)
	return &"concrete"


# --- stats --------------------------------------------------------------------


static func refresh_stats(asset: RuntimeAsset, materials: Dictionary) -> void:
	asset.material_triangles.clear()
	var static_total := 0
	var seen := {}
	for group_id in asset.group_order:
		var mesh := asset.get_group_mesh(group_id)
		if mesh == null:
			continue
		for surface in mesh.get_surface_count():
			var material_id := _material_id_for(mesh.surface_get_material(surface), materials)
			var triangles := _surface_triangles(mesh, surface)
			static_total += triangles
			asset.material_triangles[material_id] = int(
				asset.material_triangles.get(material_id, 0)
			) + triangles
			seen[material_id] = true
	var batched_total := 0
	for batch in asset.batches:
		var triangles := batch.triangles()
		batched_total += triangles
		if not batch.material_triangles.is_empty():
			for material_id in batch.material_triangles.keys():
				asset.material_triangles[material_id] = int(
					asset.material_triangles.get(material_id, 0)
				) + int(batch.material_triangles[material_id]) * batch.count()
				seen[material_id] = true
			continue
		var material_id := batch.primary_material()
		if String(material_id).is_empty():
			continue
		asset.material_triangles[material_id] = int(
			asset.material_triangles.get(material_id, 0)
		) + triangles
		seen[material_id] = true
	asset.static_triangle_count = static_total
	asset.batched_triangle_count = batched_total
	asset.triangle_count = static_total + batched_total
	var ids: Array[StringName] = []
	for key in seen.keys():
		ids.append(StringName(key))
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	asset.material_ids = ids


static func _surface_triangles(mesh: ArrayMesh, surface: int) -> int:
	var arrays := mesh.surface_get_arrays(surface)
	var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
	if index_value is PackedInt32Array and not (index_value as PackedInt32Array).is_empty():
		return (index_value as PackedInt32Array).size() / 3
	var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
	if vertex_value is PackedVector3Array:
		return (vertex_value as PackedVector3Array).size() / 3
	return 0
