extends "res://tests/TestCase.gd"
## BC6.1 — creator workflows over live district lots (lane B).
##
## The suite drives the same seams the release paths use: BuildingRoot's entry
## routing, StudioSession's template endpoints, StudioLotContext's staged quote and
## the W5 placement tool. Fixtures are the real registry, lot manager, placer and
## command stack plus a fake piece of terrain that levels a pad. Nothing stubs the
## quote or the transaction under test.

const LOT_ID := &"lot_bc61"
const OTHER_LOT_ID := &"lot_bc61_b"
const CREATOR_TEMPLATE := &"tmpl_corner_storefront"
const CREATOR_BLUEPRINT := &"stock_corner_storefront"


## The CR-058 curb-plan seam as the road service hands it to placement: a priced
## object that applies and reverts its own work. The tool must pass it through the
## same W5 quote and command, not price it separately.
class FakeSitePlan extends RefCounted:
	var cents := 120_000
	var revision := 77
	var applied := 0
	var reverted := 0

	func is_stale() -> bool:
		return false

	func get_reason() -> String:
		return ""

	func get_quote() -> Dictionary:
		return {
			"items": [{"id": &"curb_cut", "label": "Curb cut", "cents": cents}],
			"total_cents": cents,
			"revision": revision,
		}

	func apply() -> bool:
		applied += 1
		return true

	func revert() -> bool:
		reverted += 1
		return true


class FakePadTerrain extends Node:
	var gradient := 0.002
	var pad_rect := Rect2()
	var pad_y := 0.0
	var leveled := false
	var applied: Array = []
	var undone: Array = []

	func get_height_at(x: float, z: float) -> float:
		if leveled and pad_rect.has_point(Vector2(x, z)):
			return pad_y
		return x * gradient

	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		applied.append({"footprint": footprint.duplicate(), "target_y": target_y})
		var token := {"rect": pad_rect, "y": pad_y, "leveled": leveled}
		pad_rect = _bounds(footprint)
		pad_y = target_y
		leveled = true
		return token

	func undo_grading(token: Variant) -> void:
		undone.append(token)
		if token is Dictionary:
			var value: Dictionary = token
			pad_rect = value.get("rect", Rect2())
			pad_y = float(value.get("y", 0.0))
			leveled = bool(value.get("leveled", false))

	static func _bounds(points: PackedVector2Array) -> Rect2:
		if points.is_empty():
			return Rect2()
		var low := points[0]
		var high := points[0]
		for point in points:
			low.x = minf(low.x, point.x)
			low.y = minf(low.y, point.y)
			high.x = maxf(high.x, point.x)
			high.y = maxf(high.y, point.y)
		return Rect2(low, high - low)


var _registry: BuildingRegistry = null
var _parcels: ParcelManager = null
var _terrain: FakePadTerrain = null
var _root: BuildingRoot = null
var _studio: BuildingStudio = null
var _registry_is_root := false
var _ids: Dictionary = {}
var _toasts: Array = []


# --- harness ----------------------------------------------------------------


## The templates test saves forks, a duplicate and a plain shell to the user
## library. Files the run creates are removed afterwards, so the suite never
## leaves designs in the player's Templates tab.
func run_all() -> Dictionary:
	var user_files_before := _user_blueprints()
	var result: Dictionary = super()
	_remove_new_user_blueprints(user_files_before)
	return result


func _begin() -> void:
	_ids = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	EconomyManager.set_balance_cents(50_000_000)
	GridManager.reset()
	_toasts.clear()
	if not EventBus.toast.is_connected(_record_toast):
		EventBus.toast.connect(_record_toast)
	if not EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.connect(_record_notice)
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_terrain = FakePadTerrain.new()
	get_tree_root().add_child(_terrain)
	_registry_is_root = false


func _end() -> void:
	if _studio != null and is_instance_valid(_studio):
		_studio.close()
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.unregister(&"buildings")
	if _studio != null and is_instance_valid(_studio):
		_dispose(_studio)
	_studio = null
	if _root != null and is_instance_valid(_root):
		_dispose(_root)
		_root = null
		if _registry_is_root:
			_registry = null
	CommandStack.clear()
	EconomyManager.set_balance_cents(50_000_000)
	if _terrain != null:
		_dispose(_terrain)
		_terrain = null
	if _parcels != null:
		_dispose(_parcels)
		_parcels = null
	if _registry != null and not _registry_is_root:
		_registry.shutdown()
		_registry.free()
	_registry = null
	_registry_is_root = false
	Ids.restore(_ids)
	if EventBus.toast.is_connected(_record_toast):
		EventBus.toast.disconnect(_record_toast)
	if EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.disconnect(_record_notice)


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _record_toast(_severity: int, message: String) -> void:
	_toasts.append(message)


func _record_notice(notice: Dictionary) -> void:
	_toasts.append(str(notice.get("text", "")))


func _toast_contains(text: String) -> bool:
	for message in _toasts:
		if String(message).contains(text):
			return true
	return false


# --- fixtures ---------------------------------------------------------------


func _rect(x: float, z: float, width: float, depth: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + depth),
		Vector2(x, z + depth),
	])


func _box(width := 10.0, depth := 8.0, roof := BuildingBlueprint.RoofType.FLAT) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"bc61_box"
	blueprint.name = "BC61 Box"
	blueprint.roof_type = roof
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func _lot(points: PackedVector2Array, lot_id: StringName = LOT_ID, zone_value := 0) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = lot_id
	parcel.zone = zone_value as ZoneParcel.Zone
	if not parcel.assign_polygon(points, 0.0):
		return null
	if not _parcels.add_parcel(parcel):
		return null
	return parcel


func _instance(blueprint: BuildingBlueprint, id: StringName, point: Vector2) -> BuildingInstance:
	var instance := BuildingInstance.new()
	instance.id = id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(point.x, 0.0, point.y))
	return instance


func _request(kind: StringName, extra: Dictionary = {}) -> Dictionary:
	var value := {
		"kind": kind,
		"registry": _registry,
		"parcels": _parcels,
		"terrain": _terrain,
		"parcel_id": LOT_ID,
		"snap": false,
	}
	for key in extra.keys():
		value[key] = extra[key]
	return value


func _commit_new(
	blueprint: BuildingBlueprint,
	lot_id: StringName = LOT_ID,
	anchor := Vector2.ZERO
) -> ApplyLotEditCommand:
	var request := _request(LiveLotQuote.KIND_NEW, {"parcel_id": lot_id})
	request["blueprint"] = blueprint
	request["anchor"] = anchor
	request["rotation"] = 0.0
	var command := ApplyLotEditCommand.prepare(request)
	if not CommandStack.commit(command):
		return null
	return command


func _build_root() -> BuildingRoot:
	# The Studio mounts in a CanvasLayer, so its live preview finds the district
	# layer through WorldRefs.current. The headless fixture has no Main scene; a
	# minimal WorldRefs with a BuildingRoot layer gives the live preview the same
	# 3D parent the game provides.
	var layer_roots := Node3D.new()
	layer_roots.name = "LayerRoots"
	get_tree_root().add_child(layer_roots)
	var display := Node3D.new()
	display.name = "BuildingRoot"
	layer_roots.add_child(display)
	var refs := WorldRefs.new()
	refs.name = "BC61WorldRefs"
	get_tree_root().add_child(refs)
	refs.layer_roots = layer_roots
	WorldRefs.current = refs

	_root = BuildingRoot.new()
	_root.name = "BC61BuildingRoot"
	get_tree_root().add_child(_root)
	# The lane owns its registry; use that one for the routing test and release the
	# standalone fixture so two registries never describe the same parcels.
	var previous := _registry
	_registry = _root.registry
	_registry_is_root = true
	previous.shutdown()
	previous.free()
	_studio = _root.open_studio() as BuildingStudio
	if _studio != null:
		_studio.close()
	return _root


func _open_context(target: Object) -> StudioLotContext:
	return StudioLotContext.open(_registry, _parcels, _terrain, target)


# --- 1. creator assets and library ------------------------------------------


func test_creator_assets_are_discoverable_without_duplicating_stock() -> void:
	_begin()
	var ids: Array[StringName] = []
	for blueprint in BlueprintLibrary.list_stock():
		ids.append(blueprint.id)
		check_true(blueprint.validate(), "%s validates" % blueprint.id)
	for wanted in [&"stock_terrace_porch", &"stock_corner_storefront", &"stock_highstreet_tower"]:
		check_true(ids.has(wanted), "%s is in the stock catalog" % wanted)
	check_true(ids.has(StockBlueprints.TERRACE_ID), "the legacy terrace is retained")
	check_true(ids.has(StockBlueprints.SHOP_ID), "the legacy shop is retained")
	var creator := BlueprintLibrary.load_blueprint(CREATOR_BLUEPRINT)
	check_true(creator != null, "the creator folder loads by id")
	var creator_files := 0
	for file in DirAccess.get_files_at(BlueprintLibrary.CREATOR_DIR):
		if file.ends_with(".tres"):
			creator_files += 1
	check_eq(creator_files, 3, "the three shipped resources are used in place")
	var templates := BlueprintLibrary.list_templates()
	var found := false
	for row in templates:
		if StringName(str(row.get("blueprint_id", &""))) == CREATOR_BLUEPRINT:
			found = true
			check_true(int(row.get("variant_count", 0)) >= 2, "the creator template has variants")
			check_true(int(row.get("colorway_count", 0)) >= 2, "and colorways")
	check_true(found, "the creator template is browsable")
	_end()


# --- 2. templates in Studio -------------------------------------------------


func test_templates_open_variants_layouts_save_and_place_exactly() -> void:
	_begin()
	var source := BlueprintLibrary.load_blueprint(CREATOR_BLUEPRINT)
	check_true(source != null, "the creator template loads")
	if source == null:
		_end()
		return
	var session := BuildingStudio.StudioSession.new(source)
	check_true(session.get_template_id() == CREATOR_TEMPLATE, "the record names its template")
	check_true(session.open_template(CREATOR_TEMPLATE), "the template opens")
	var variants := session.template_snapshot()["variants"] as Array
	check_true(variants.size() >= 2, "its elevations are published")
	var resolved := BlueprintLibrary.resolve_template(CREATOR_TEMPLATE, &"var_store_render")
	check_true(bool(resolved.get("ok", false)), "the exact variant resolves")
	check_true(session.select_variant(&"var_store_render"), "an exact elevation opens")
	check_eq(session.get_variant_id(), &"var_store_render", "the session keeps the choice")
	if resolved.get("blueprint", null) is BuildingBlueprint:
		check_eq(
			session.blueprint.facade_material_id,
			(resolved["blueprint"] as BuildingBlueprint).facade_material_id,
			"the shell follows the resolved variant"
		)
	check_true(session.set_opening_layout(&"custom"), "custom openings can be chosen")
	check_eq(session.get_opening_layout(), &"custom", "the layout is published")
	check_true(session.set_opening_layout(&"shared"), "and switched back")
	check_true(session.select_colorway(&"cw_store_metal"), "a colorway can be chosen")
	check_eq(session.get_colorway_id(), &"cw_store_metal", "the session keeps the swatch")

	var rows := session.template_snapshot()["rows"] as Array
	check_true(rows.size() >= 1, "the panel gets browse rows")
	check_true(session.save_template(), "the edited template saves")
	var saved_id := session.blueprint.id
	check_false(BlueprintLibrary.is_stock_only(saved_id), "the save forks away from the stock id")
	var reopened := BuildingStudio.StudioSession.new(null)
	check_true(reopened.open_library_blueprint(saved_id), "the saved shell reopens")
	check_eq(reopened.get_template_id(), session.get_template_id(), "with the saved template")
	check_eq(reopened.get_variant_id(), &"var_store_render", "and its exact elevation")
	check_eq(reopened.get_colorway_id(), &"cw_store_metal", "and its exact colorway")

	var emitted: Array[BuildingBlueprint] = []
	var capture := func(blueprint: BuildingBlueprint) -> void: emitted.append(blueprint)
	reopened.place_requested.connect(capture)
	check_true(reopened.save_and_place(), "Save & Place hands the shell off")
	check_eq(emitted.size(), 1, "one handoff")
	if not emitted.is_empty():
		check_eq(
			emitted[0].facade_material_id,
			reopened.blueprint.facade_material_id,
			"the handoff is the chosen variant"
		)
		check_eq(emitted[0].id, saved_id, "and the same saved design")
		var handoff_record := TemplateSchema.read(emitted[0])
		check_false(handoff_record.is_empty(), "the placed shell remembers its template")
		check_eq(
			StringName(str((handoff_record.get("selected", {}) as Dictionary).get("variant_id", &""))),
			&"var_store_render",
			"and its exact elevation"
		)
	reopened.place_requested.disconnect(capture)

	# Duplicate both levels, then open a saved shell that has no template record:
	# the Templates surface lists it, so its row must not be a dead end.
	var before_variant := reopened.get_variant_id()
	check_true(reopened.duplicate_variant("BC61 elevation"), "an elevation duplicates")
	check_ne(reopened.get_variant_id(), before_variant, "and the copy is selected")
	var before_blueprint := reopened.blueprint.id
	check_true(reopened.duplicate_blueprint("BC61 shell copy"), "the design duplicates")
	check_ne(reopened.blueprint.id, before_blueprint, "under a fresh id")
	var plain := _box()
	plain.id = &"bc61_plain"
	plain.name = "Plain shell"
	check_eq(BlueprintLibrary.save_user(plain), OK, "a non-template design saves")
	check_true(
		reopened.request_editor_action(&"open_template", {"template_id": &"bc61_plain"}),
		"a library row opens even without a template record"
	)
	check_eq(reopened.blueprint.id, &"bc61_plain", "the plain shell is the open design")
	_end()


# --- 3. entry routing --------------------------------------------------------


func test_building_root_routes_studio_tile_parcel_and_building() -> void:
	_begin()
	var parcel := _lot(_rect(-20.0, -20.0, 40.0, 40.0))
	check_true(parcel != null, "the lot exists")
	if parcel == null:
		_end()
		return
	_build_root()
	check_true(_root != null and _studio != null, "the scene and studio exist")

	# A parcel target opens the live session.
	var context := _root.open_live_lot(parcel)
	check_true(context != null, "a parcel opens a live lot")
	if context != null:
		check_true(_studio.is_live(), "the studio presents it live")
		check_eq(context.parcel_id, LOT_ID, "the context targets the parcel")
		check_true(context.session != null, "the live context has a session")
	_play_close()

	# The Build sheet's Studio tile uses the selected lot when it has no target.
	SelectionService.set_selection(parcel)
	EventBus.action_requested.emit(&"edit_live_lot", null)
	check_true(_studio.is_live(), "the Studio tile opens the selected lot")
	_play_close()
	SelectionService.clear_selection()

	# A placed building with a real lot edits in place; an off-lot shell stays Studio.
	var placed := _instance(_box(), &"bld_bc61_routed", Vector2.ZERO)
	placed.parcel_id = LOT_ID
	check_true(_registry.add(placed), "the building is registered")
	check_true(_parcels.assign_building(LOT_ID, placed.id, true), "the lot associates it")
	EventBus.action_requested.emit(&"edit_live_lot", placed)
	check_true(_studio.is_live(), "a placed building opens the live lot")
	if _studio.get_lot_context() != null:
		check_eq(_studio.get_lot_context().kind, LiveLotQuote.KIND_REVISION, "as a revision")
	var live_root := _root.get_display_root().get_node_or_null("LiveLotPreview")
	check_true(live_root != null, "the live draft layer is in the district")
	if live_root != null:
		check_true(live_root.get_node_or_null("DraftGhost") != null, "the draft ghost is drawn")
		check_true(live_root.get_node_or_null("OriginalGhost") != null, "the original shell is ghosted")
		check_true(live_root.get_node_or_null("LotOutline") != null, "the lot outline is drawn")
	_play_close()

	var off_lot := _instance(_box(), &"bld_bc61_offlot", Vector2(40.0, 40.0))
	check_true(_registry.add(off_lot), "the off-lot shell is registered")
	EventBus.action_requested.emit(&"edit_live_lot", off_lot)
	check_false(_studio.is_live(), "an off-lot shell keeps the isolated Studio")
	_play_close()
	# The Build sheet can also address a shell directly. Without a district lot the
	# only useful destination is the isolated Studio, never a refused live open.
	EventBus.action_requested.emit(&"edit_live_lot", off_lot)
	check_false(_studio.is_live(), "a lotless target does not open live")
	check_eq(_studio.get_session().blueprint.id, off_lot.blueprint.id, "the shell opens in the Studio instead")
	_play_close()
	_end()


# --- 4. empty lot: frozen draft, one apply, one undo -------------------------


func test_live_empty_lot_freezes_the_city_and_applies_once() -> void:
	_begin()
	_lot(_rect(-20.0, -20.0, 40.0, 40.0), LOT_ID, ZoneParcel.Zone.COMMERCIAL)
	var context := _open_context(_parcels.get_parcel(LOT_ID))
	check_true(context != null, "the empty lot opens")
	if context == null:
		_end()
		return
	var session := context.session
	check_true(session.open_template(CREATOR_TEMPLATE), "a template gives the empty lot a shell")
	check_true(session.select_variant(&"var_store_render"), "at an exact elevation")
	check_eq(context.kind, LiveLotQuote.KIND_NEW, "an empty lot is new construction")
	var balance := EconomyManager.get_balance_cents()
	var undo_count := CommandStack.get_undo_count()
	var parcel_state := _parcel_state()
	var first_quote := context.quote.duplicate(true)
	check_true(bool(first_quote["ok"]), "the default shell fits")
	check_true(bool(first_quote["can_apply"]), "and needs no warning")
	check_eq(int(first_quote["charge_cents"]), int(first_quote["construction_cents"]) + int(first_quote["site_cents"]), "the charge is the sum of its lines")

	# Draft edits are local: no cents, no registry entry, no lot association, no
	# global undo entry. This is the "unchanged gold/undo stack" rule.
	check_true(session.set_facade(&"render"), "a draft finish edit lands")
	check_eq(EconomyManager.get_balance_cents(), balance, "drafting spends nothing")
	check_eq(_registry.get_count(), 0, "drafting registers nothing")
	check_eq(_parcels.get_parcel(LOT_ID).get_building_ids(), parcel_state["ids"], "drafting changes no lot")
	check_eq(CommandStack.get_undo_count(), undo_count, "drafting pushes no city undo")
	check_true(context.can_apply(), "the quote follows the draft")
	check_ne(int(context.quote["revision"]), int(first_quote["revision"]), "the quote revision moved")

	var quote := context.quote.duplicate(true)
	var charge := int(quote["charge_cents"])
	check_true(context.apply_lot({"quote_revision": int(quote["revision"])}), "Apply commits the lot")
	check_eq(EconomyManager.get_balance_cents(), balance - charge, "exactly the quoted charge left")
	check_eq(_registry.get_count(), 1, "one building exists")
	check_eq(CommandStack.get_undo_count(), undo_count + 1, "one city undo entry")
	check_true(context.is_applied(), "the context reports the apply")
	var placed := _registry.get_all()[0]
	check_eq(placed.parcel_id, LOT_ID, "the shell carries its lot")
	check_true((_parcel_state()["protected"] as Array).has(placed.id), "the manual placement is protected")

	check_true(CommandStack.undo(), "one undo reverses the lot edit")
	check_eq(_registry.get_count(), 0, "the shell is gone")
	check_eq(EconomyManager.get_balance_cents(), balance, "the cents are back")
	check_false((_parcel_state()["ids"] as Array).has(placed.id), "the association is gone")
	check_false(bool(_parcel_state()["locked"]), "the lot is unlocked")
	check_true(CommandStack.redo(), "redo applies the same transaction")
	check_true(_registry.has(placed.id), "the same building id returns")
	check_eq(EconomyManager.get_balance_cents(), balance - charge, "redo charges the saved amount")
	CommandStack.undo()
	context.close()
	_end()


# --- 5. revision + boundary: one global undo --------------------------------


func test_live_revision_and_boundary_are_one_global_undo() -> void:
	_begin()
	_lot(_rect(-20.0, -20.0, 40.0, 40.0))
	var placed_command := _commit_new(_box())
	check_true(placed_command != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var old_polygon: PackedVector2Array = _parcels.get_parcel(LOT_ID).get_polygon()
	var old_revision := _parcels.get_parcel_revision(LOT_ID)
	var balance := EconomyManager.get_balance_cents()
	var context := _open_context(placed)
	check_true(context != null, "the occupied lot opens")
	if context == null:
		_end()
		return
	check_eq(context.kind, LiveLotQuote.KIND_REVISION, "an occupied lot is a revision")
	check_true(context.session.set_roof(BuildingBlueprint.RoofType.PARAPET), "the draft roof changes")
	check_true(context.set_boundary(_rect(-22.0, -22.0, 44.0, 44.0)), "the lot line is staged")
	check_false(bool(context.quote["boundary"].is_empty()), "the quote carries the boundary")
	check_true(bool(context.quote["ok"]), "the combined quote is legal")
	check_true(context.can_apply(), "and can apply")
	check_eq(_parcels.get_parcel(LOT_ID).get_polygon(), old_polygon, "staging changed no lot line")
	check_eq(_parcels.get_parcel_revision(LOT_ID), old_revision, "staging bumped no lot revision")
	check_eq(int(_registry.get_instance(placed.id).blueprint.roof_type), BuildingBlueprint.RoofType.FLAT, "staging changed no shell")
	var charge := int(context.quote["charge_cents"])
	var quote_revision := int(context.quote["revision"])
	var undo_count := CommandStack.get_undo_count()
	check_true(context.apply_lot({"quote_revision": quote_revision}), "the combined edit applies")
	check_eq(CommandStack.get_undo_count(), undo_count + 1, "one new undo entry")
	check_true(ZoneGeom.area(_parcels.get_parcel(LOT_ID).get_polygon()) > ZoneGeom.area(old_polygon), "the lot grew")
	check_eq(int(_registry.get_instance(placed.id).blueprint.roof_type), BuildingBlueprint.RoofType.PARAPET, "the shell changed")
	check_eq(EconomyManager.get_balance_cents(), balance - charge, "the quote was the debit")
	check_true(CommandStack.undo(), "one undo reverses both components")
	check_eq(_parcels.get_parcel(LOT_ID).get_polygon(), old_polygon, "the polygon is exact")
	check_eq(int(_registry.get_instance(placed.id).blueprint.roof_type), BuildingBlueprint.RoofType.FLAT, "the roof is back")
	check_eq(EconomyManager.get_balance_cents(), balance, "the cents are back")
	context.close()
	_end()


# --- 6. stale quote review ---------------------------------------------------


func test_live_stale_quote_requires_review_then_applies() -> void:
	_begin()
	_lot(_rect(-20.0, -20.0, 40.0, 40.0), LOT_ID, ZoneParcel.Zone.COMMERCIAL)
	_lot(_rect(40.0, 40.0, 20.0, 20.0), OTHER_LOT_ID)
	var context := _open_context(_parcels.get_parcel(LOT_ID))
	check_true(context != null, "the lot opens")
	if context == null:
		_end()
		return
	check_true(context.session.open_template(CREATOR_TEMPLATE), "a shell is staged")
	var staged := context.quote.duplicate(true)
	check_true(bool(staged.get("ok", false)), "the staged quote is legal")
	check_true(context.can_apply(), "and can apply")
	var shown_revision := int(staged["revision"])
	var updates := {"count": 0}
	context.editor_state_changed.connect(func() -> void: updates.count += 1)

	# Editing the neighbouring lot is allowed and must not invalidate this quote:
	# the open creator watches its own target, not the whole city.
	var other_command := _commit_new(_box(), OTHER_LOT_ID, Vector2(50.0, 50.0))
	check_true(other_command != null, "the other lot takes its own build")
	check_eq(_parcels.get_parcel(OTHER_LOT_ID).get_building_ids().size(), 1, "the other lot lists its building")
	check_eq(int(context.quote.get("revision", 0)), shown_revision, "a neighbouring lot edit keeps this quote")
	check_true(context.can_apply(), "and the proposal is still current")
	check_eq(updates.count, 0, "with no changed state published")

	# The live city changes the target lot after the player saw the price.
	updates.count = 0
	var balance := EconomyManager.get_balance_cents()
	var undo_count := CommandStack.get_undo_count()
	_parcels.touch(LOT_ID)
	check_true(updates.count > 0, "the target lot change reaches the open creator before Apply")
	check_true(bool(context.quote.get("stale", false)), "the displayed quote says it is stale")
	check_false(context.can_apply(), "Apply is off before the player presses it")
	check_eq(int(context.quote.get("revision", 0)), shown_revision, "the revision on screen is still the one the player saw")

	check_false(context.apply_lot({"quote_revision": shown_revision}), "the old displayed revision cannot apply")
	check_eq(EconomyManager.get_balance_cents(), balance, "the refusal spends nothing")
	check_eq(CommandStack.get_undo_count(), undo_count, "and pushes no undo")
	check_true(_parcels.get_parcel(LOT_ID).get_building_ids().is_empty(), "the target lot stays empty")
	check_true(_toast_contains("apply again"), "the player is asked to review")

	var fresh := context.quote.duplicate(true)
	check_false(bool(fresh.get("stale", false)), "the refused quote is re-read as fresh")
	check_true(bool(fresh.get("can_apply", false)), "and can be confirmed")
	check_true(context.can_apply(), "the editor agrees")
	check_ne(int(fresh["revision"]), shown_revision, "with a new revision")

	# The old revision stays refused after the review: only an explicit Apply on
	# the fresh quote is enough to spend the player's money.
	check_false(context.apply_lot({"quote_revision": shown_revision}), "the old revision stays refused after the refresh")
	check_eq(EconomyManager.get_balance_cents(), balance, "the second refusal spends nothing")
	check_eq(CommandStack.get_undo_count(), undo_count, "and pushes no undo")
	check_true(context.can_apply(), "the fresh quote is still waiting")
	var reviewed := context.quote.duplicate(true)
	check_eq(int(reviewed["revision"]), int(fresh["revision"]), "the refusal did not reprice the fresh quote")

	var charge := int(reviewed["charge_cents"])
	check_true(context.apply_lot({"quote_revision": int(reviewed["revision"])}), "the explicit second apply succeeds")
	check_eq(EconomyManager.get_balance_cents(), balance - charge, "it charges the reviewed price")
	check_eq(CommandStack.get_undo_count(), undo_count + 1, "one lot edit is one undo entry")
	check_eq(_parcels.get_parcel(LOT_ID).get_building_ids().size(), 1, "the target lot is built")
	check_true(CommandStack.undo(), "the edit undoes")
	check_eq(EconomyManager.get_balance_cents(), balance, "and refunds the charge")
	check_eq(CommandStack.get_undo_count(), undo_count, "leaving the other lot's entry in place")
	check_true(_parcels.get_parcel(LOT_ID).get_building_ids().is_empty(), "the target lot is empty again")
	check_eq(_parcels.get_parcel(OTHER_LOT_ID).get_building_ids().size(), 1, "the other lot keeps its building")
	context.close()
	_end()


# --- 7. advisory override ----------------------------------------------------


func test_live_advisory_ack_clears_only_the_current_quote() -> void:
	_begin()
	_lot(_rect(-20.0, -20.0, 40.0, 40.0), LOT_ID, ZoneParcel.Zone.INDUSTRIAL)
	var context := _open_context(_parcels.get_parcel(LOT_ID))
	check_true(context != null, "the zoned lot opens")
	if context == null:
		_end()
		return
	check_true(context.session.open_template(CREATOR_TEMPLATE), "a commercial shell is staged")
	check_true(bool(context.quote["ok"]), "the zone mismatch is advisory, not blocking")
	check_false(context.can_apply(), "Apply waits for the OK")
	check_true((context.quote["codes"] as Array).has(&"zone_mismatch"), "the issue names the zone")
	check_true(context.acknowledge_advisories({"quote_revision": int(context.quote["revision"])}), "the warning is acknowledged")
	check_true(context.can_apply(), "the exact quote may now apply")
	var revision := int(context.quote["revision"])
	check_true(context.apply_lot({"quote_revision": revision}), "the acknowledged edit applies")
	check_eq(_registry.get_count(), 1, "the shell is built")
	CommandStack.undo()
	context.close()
	_end()


# --- 8. move preview and cancel restoration ---------------------------------


func test_live_move_preview_and_cancel_leave_the_city_untouched() -> void:
	_begin()
	_lot(_rect(-20.0, -20.0, 40.0, 40.0))
	var placed_command := _commit_new(_box())
	check_true(placed_command != null, "the first build commits")
	var placed := _registry.get_all()[0]
	var origin := placed.transform
	var balance := EconomyManager.get_balance_cents()
	var undo_count := CommandStack.get_undo_count()
	var context := _open_context(placed)
	check_true(context != null, "the occupied lot opens")
	if context == null:
		_end()
		return
	check_true(context.move_building({"anchor": Vector2(-12.0, -12.0)}), "a move is staged")
	check_eq(context.kind, LiveLotQuote.KIND_RELOCATE, "the proposal is a relocate")
	var quote := context.quote.duplicate(true)
	check_eq(int(quote["construction_cents"]), 0, "a move never rebuys the shell")
	check_true(bool(quote["ok"]), "the destination is legal")
	check_true(is_equal_approx((quote["transform"] as Transform3D).origin.x, -12.0), "the preview shows the destination")
	check_eq(placed.transform, origin, "the registry shell has not moved")
	check_eq(EconomyManager.get_balance_cents(), balance, "the preview charges nothing")
	check_eq(CommandStack.get_undo_count(), undo_count, "the preview pushes no undo")
	context.close()
	check_eq(placed.transform, origin, "close leaves the shell where it was")
	check_eq(EconomyManager.get_balance_cents(), balance, "and the treasury whole")

	# A fresh session can commit the same move as one entry.
	context = _open_context(placed)
	check_true(context.move_building({"anchor": Vector2(-12.0, -12.0)}), "the move is staged again")
	quote = context.quote.duplicate(true)
	var charge := int(quote["charge_cents"])
	check_true(context.apply_lot({"quote_revision": int(quote["revision"])}), "the move applies")
	check_almost(placed.transform.origin.x, -12.0, 0.001, "the shell moved (x)")
	check_almost(placed.transform.origin.z, -12.0, 0.001, "the shell moved (z)")
	check_eq(EconomyManager.get_balance_cents(), balance - charge, "only destination work was charged")
	check_eq(CommandStack.get_undo_count(), undo_count + 1, "one move is one entry")
	check_true(CommandStack.undo(), "undo restores the move")
	check_eq(placed.transform, origin, "the exact transform is back")
	check_eq(EconomyManager.get_balance_cents(), balance, "and the charge is refunded")
	context.close()
	_end()


# --- 9. live presentation and restore ---------------------------------------


func test_live_presentation_frames_and_restores_camera_clock_and_view() -> void:
	# This test loads the real scene, so it never takes _begin()/_end(): the shared
	# Ids counters and the user:// blueprint folder are isolated by hand, or the next
	# test file inherits a moved `tmpl` counter and any shell this test writes.
	var ids_before := Ids.snapshot()
	var user_files_before := _user_blueprints()
	var packed := load("res://scenes/Main.tscn") as PackedScene
	check_true(packed != null, "Main.tscn loads")
	if packed == null:
		_restore_presentation_fixtures(ids_before, user_files_before)
		return
	var main := packed.instantiate() as Control
	check_true(main != null, "Main instantiates")
	if main == null:
		_restore_presentation_fixtures(ids_before, user_files_before)
		return
	get_tree_root().add_child(main)
	var refs := WorldRefs.current
	check_true(refs != null and refs.world_viewport != null, "the world viewport is live")
	var root: BuildingRoot = null
	for node in main.find_children("*", "Node3D", true, false):
		if node is BuildingRoot:
			root = node as BuildingRoot
			break
	check_true(root != null, "the building lane is installed")
	var parcels := ServiceLocator.get_service(&"parcels")
	check_true(parcels is ParcelManager, "the district lot manager is live")
	if refs == null or root == null or not (parcels is ParcelManager):
		main.free()
		_restore_presentation_fixtures(ids_before, user_files_before)
		return
	var manager := parcels as ParcelManager
	var parcel := ZoneParcel.new()
	parcel.id = &"lot_bc61_present"
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	check_true(parcel.assign_polygon(_rect(100.0, 100.0, 20.0, 20.0), 0.0), "the presentation lot is valid")
	check_true(manager.add_parcel(parcel), "the presentation lot is registered")

	var camera := refs.world_viewport.get_camera_3d()
	var before_camera := camera.transform if camera != null else Transform3D.IDENTITY
	var rts := camera as RTSCamera3D
	var before_focus := rts.get_focus() if rts != null else Vector3.ZERO
	var before_elevation := rts.get_elevation() if rts != null else 0.0
	var before_yaw := rts.get_yaw_degrees() if rts != null else 0.0
	var before_pitch := rts.get_pitch_degrees() if rts != null else 0.0
	var speed := GameClock.get_speed_index()
	var context := root.open_live_lot(parcel)
	check_true(context != null, "the live presentation opens")
	var view := root.get_studio() as BuildingStudio
	check_true(view != null and view.is_live(), "the scene presents the live lot")
	if context == null or view == null:
		main.free()
		_restore_presentation_fixtures(ids_before, user_files_before)
		return
	var backdrop := view.get_node_or_null("Backdrop") as CanvasItem
	var viewport_host := view.get_node_or_null("ViewportHost") as CanvasItem
	check_true(backdrop != null and not backdrop.visible, "the studio backdrop is hidden")
	check_true(viewport_host != null and not viewport_host.visible, "the isolated viewport is hidden")
	check_eq(GameClock.get_speed_index(), 0, "the district clock is frozen")
	check_true(root.is_district_input_blocked(), "the district takes no background input")
	if rts != null:
		# The RTS camera derives its transform every frame. Advance one frame before
		# asserting, or the test would only see the immediate set_view result.
		camera.call("_process", 0.016)
		var site := Vector3(110.0, 0.0, 110.0)
		check_true(rts.get_focus().distance_to(site) < 30.0, "the camera focus is on the site")
		check_false(is_equal_approx(rts.get_elevation(), before_elevation), "the camera height adapted")
		var screen: Vector2 = Vector2(refs.world_viewport.size) * 0.5
		var pick: Dictionary = view.call("_live_ground_hit", screen)
		check_true(bool(pick.get("hit", false)), "the framed view raycasts the district")
		if bool(pick.get("hit", false)):
			var ground: Vector3 = pick.get("position", Vector3.ZERO)
			check_true(ground.distance_to(site) < 30.0, "the pointer lands on the live lot")
	elif camera != null:
		check_false(camera.transform.is_equal_approx(before_camera), "the camera was adapted to the site")
	check_true(view.get_lot_context() == context, "the live context is bound to the scene")
	check_true(context.session.open_library_blueprint(&"stock_terrace"), "the site stages a shell")
	check_true(view.get_live_quote().size() > 0, "the live scene publishes a quote")
	if not context.can_apply():
		context.acknowledge_advisories({"quote_revision": int(context.quote.get("revision", 0))})
	check_true(context.can_apply(), "the framed site can apply")
	var quote := context.quote.duplicate(true)
	check_true(
		context.apply_lot({"quote_revision": int(quote.get("revision", 0))}),
		"Apply runs through the live scene"
	)
	# Apply closes the session and restores the borrowed camera, HUD and clock.
	check_false(view.is_open(), "Apply ends the session")
	check_true(backdrop.visible if backdrop != null else false, "the studio backdrop returns")
	check_true(viewport_host.visible if viewport_host != null else false, "the isolated viewport returns")
	check_eq(GameClock.get_speed_index(), speed, "the clock speed returns")
	if rts != null:
		camera.call("_process", 0.016)
		check_true(rts.get_focus().is_equal_approx(before_focus), "the camera focus returns exactly")
		check_almost(rts.get_elevation(), before_elevation, 0.001, "the camera height returns")
		check_almost(rts.get_yaw_degrees(), before_yaw, 0.001, "the camera yaw returns")
		check_almost(rts.get_pitch_degrees(), before_pitch, 0.001, "the camera pitch returns")
	elif camera != null:
		check_true(camera.transform.is_equal_approx(before_camera), "the camera transform returns exactly")
	check_false(root.is_district_input_blocked(), "the district takes input again")
	check_true(root.registry.get_count() >= 1, "the applied shell is in the district")

	# Cancel/close restores the same borrowed state without a transaction.
	var again := root.open_live_lot(parcel)
	check_true(again != null, "a second live session opens")
	var second := root.get_studio() as BuildingStudio
	if second != null:
		second.close()
	check_false(second.is_open() if second != null else true, "closing ends it")
	check_eq(GameClock.get_speed_index(), speed, "the clock returns on close too")
	if rts != null:
		camera.call("_process", 0.016)
		check_true(rts.get_focus().is_equal_approx(before_focus), "the close restores the camera focus")
		check_almost(rts.get_elevation(), before_elevation, 0.001, "and its height")
	check_false(root.is_district_input_blocked(), "the district input returns on close")
	main.free()
	_restore_presentation_fixtures(ids_before, user_files_before)


# --- 10. live template identity through save, load and occupied reopen --------


## A live Apply must store the exact template record it staged, not only the
## assembled shell. The district then has to keep that record through a save, a
## process reload and an occupied-lot reopen, or the player's design becomes an
## anonymous shell the next time they edit it (BC6 F7).
func test_live_apply_keeps_template_identity_through_save_and_reopen() -> void:
	_begin()
	var lot := _lot(_rect(-25.0, -25.0, 50.0, 50.0), LOT_ID, ZoneParcel.Zone.COMMERCIAL)
	check_true(lot != null, "the 50 m commercial lot exists")
	if lot == null:
		_end()
		return
	var context := _open_context(lot)
	check_true(context != null, "the lot opens")
	if context == null:
		_end()
		return
	check_true(context.session.open_template(CREATOR_TEMPLATE), "the stock storefront opens")
	check_true(context.session.select_variant(&"var_store_render"), "the exact elevation is selected")
	check_true(context.session.select_colorway(&"cw_store_brick"), "the exact colorway is selected")
	check_eq(context.session.get_template_id(), CREATOR_TEMPLATE, "the session names its template")
	var quote := context.quote.duplicate(true)
	check_true(bool(quote.get("ok", false)), "the storefront quote is legal")
	check_true(context.can_apply(), "and can apply")
	var balance := EconomyManager.get_balance_cents()
	var charge := int(quote.get("charge_cents", 0))
	check_true(context.apply_lot({"quote_revision": int(quote.get("revision", 0))}), "the storefront applies live")
	var building_id := context.building_id
	context.close()
	var placed := _registry.get_instance(building_id)
	check_true(placed != null, "the applied shell is registered")
	if placed == null:
		_end()
		return
	check_eq(EconomyManager.get_balance_cents(), balance - charge, "the live apply charged its quote")
	check_eq(placed.parcel_id, LOT_ID, "the applied shell carries its lot")
	_check_live_template_identity(placed, "after live Apply")

	var slot := session_slot("bc61_live_identity")
	check_eq(SaveService.save_slot(slot), OK, "the live city saves")
	_registry.remove(building_id)
	_parcels.release_building(LOT_ID, building_id)
	check_eq(_registry.get_count(), 0, "the city is empty before the load")
	check_eq(SaveService.load_slot(slot), OK, "the live city loads")
	var restored := _registry.get_instance(building_id)
	check_true(restored != null, "the applied shell is restored")
	if restored == null:
		_remove_slot(slot)
		_end()
		return
	check_eq(restored.parcel_id, LOT_ID, "the restored shell keeps its lot")
	check_true(
		_parcels.get_parcel(LOT_ID).get_protected_building_ids().has(building_id),
		"and its protection"
	)
	_check_live_template_identity(restored, "after save/load")

	var reopened := StudioLotContext.open(_registry, _parcels, _terrain, restored)
	check_true(reopened != null, "the occupied lot reopens live")
	if reopened != null:
		check_eq(reopened.kind, LiveLotQuote.KIND_REVISION, "as a revision")
		check_eq(reopened.session.get_template_id(), CREATOR_TEMPLATE, "the reopened session keeps the template")
		check_eq(reopened.session.get_variant_id(), &"var_store_render", "and the exact elevation")
		check_eq(reopened.session.get_colorway_id(), &"cw_store_brick", "and the exact colorway")
		check_false(reopened.session.get_template_record().is_empty(), "the reopened session reads the stored record")
		reopened.close()

	# The HUD's lot route opens the occupied parcel, which resolves its building.
	var lot_reopened := StudioLotContext.open(
		_registry, _parcels, _terrain, _parcels.get_parcel(LOT_ID)
	)
	check_true(lot_reopened != null, "the occupied parcel reopens live")
	if lot_reopened != null:
		check_eq(lot_reopened.building_id, building_id, "the parcel resolves its building")
		check_eq(lot_reopened.session.get_template_id(), CREATOR_TEMPLATE, "the parcel session keeps the template")
		check_eq(lot_reopened.session.get_variant_id(), &"var_store_render", "and the exact elevation")
		check_eq(lot_reopened.session.get_colorway_id(), &"cw_store_brick", "and the exact colorway")
		lot_reopened.close()
	_remove_slot(slot)
	_end()


# --- 11. W5 placement tool ----------------------------------------------------


func test_place_tool_quotes_commits_and_relocates_through_w5() -> void:
	_begin()
	_lot(_rect(-20.0, -20.0, 40.0, 40.0), LOT_ID, ZoneParcel.Zone.INDUSTRIAL)
	_lot(_rect(40.0, 40.0, 20.0, 20.0), OTHER_LOT_ID)
	var host := Node3D.new()
	get_tree_root().add_child(host)
	var tool := PlaceBuildingTool.new(_box(), _registry, host)
	tool.activate()
	var plan := FakeSitePlan.new()
	tool.site_plan = plan
	var balance := EconomyManager.get_balance_cents()
	var hit := {"hit": true, "position": Vector3(0.0, 0.0, 0.0)}
	tool.handle_pointer(_left_button(true), hit)
	check_false(bool(tool.placement.get("valid", false)), "the zone warning blocks the first preview")
	check_true((tool.placement["quote"]["codes"] as Array).has(&"zone_mismatch"), "the warning names the zone")
	check_true(tool.acknowledge_advisories(), "the placement warning can be accepted")
	check_true(bool(tool.placement.get("valid", false)), "the stamped OK unlocks the placement")
	var preview := tool.get_cost_preview()
	var total := int(preview["total_cents"])
	check_eq(total, int((tool.placement["cost"] as Dictionary)["total_cents"]), "the preview is one quote")
	check_eq(int(tool.placement["quote"].get("site_delta_cents", 0)), plan.cents, "the curb plan is priced in the same quote")
	tool.handle_pointer(_left_button(false), hit)
	check_eq(_registry.get_count(), 1, "a click places one shell")
	check_eq(CommandStack.get_undo_count(), 1, "through one W5 command")
	check_eq(EconomyManager.get_balance_cents(), balance - total, "the debit equals the quote")
	check_eq(plan.applied, 1, "the curb plan applied inside the transaction")
	var placed := _registry.get_all()[0]
	check_eq(placed.parcel_id, LOT_ID, "the shell joined the lot")
	check_true((_parcel_state()["ids"] as Array).has(placed.id), "the lot lists it")
	check_true(CommandStack.undo(), "the placement undoes")
	check_eq(EconomyManager.get_balance_cents(), balance, "with a full refund")
	check_eq(plan.reverted, 1, "and the curb plan reverts")
	check_true(CommandStack.redo(), "redo restores the shell for the move test")
	check_eq(plan.applied, 2, "redo re-applies the curb plan")
	tool.site_plan = null

	CommandStack.clear()
	balance = EconomyManager.get_balance_cents()
	check_true(tool.begin_relocate(placed), "the tool arms for a move")
	var destination := {"hit": true, "position": Vector3(45.0, 0.0, 45.0)}
	tool.handle_pointer(_left_button(true), destination)
	check_true(bool(tool.placement.get("valid", false)), "the destination previews")
	check_eq(StringName(str(tool.placement.get("request", {}).get("from_parcel_id", &""))), LOT_ID, "the move names the lot it leaves")
	var move_total := int(tool.get_cost_preview()["total_cents"])
	tool.handle_pointer(_left_button(false), destination)
	check_eq(CommandStack.get_undo_count(), 1, "one move is one command")
	check_almost(placed.transform.origin.x, 45.0, 0.001, "the shell moved (x)")
	check_eq(placed.parcel_id, OTHER_LOT_ID, "the shell joined the destination lot")
	check_true((_parcel_state(OTHER_LOT_ID)["ids"] as Array).has(placed.id), "the new lot lists it")
	check_false((_parcel_state(LOT_ID)["ids"] as Array).has(placed.id), "the old lot released it")
	check_eq(EconomyManager.get_balance_cents(), balance - move_total, "the move debit equals its quote")
	check_true(CommandStack.undo(), "the move undoes")
	check_almost(placed.transform.origin.x, 0.0, 0.001, "the origin is back")
	check_true((_parcel_state(LOT_ID)["ids"] as Array).has(placed.id), "the old lot is restored")
	check_false((_parcel_state(OTHER_LOT_ID)["ids"] as Array).has(placed.id), "and the destination released")
	check_eq(EconomyManager.get_balance_cents(), balance, "the move fee is refunded")
	CommandStack.clear()
	tool.free()
	_dispose(host)
	_end()


# --- helpers ----------------------------------------------------------------


func _left_button(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = Vector2(400.0, 300.0)
	return event


func _parcel_state(lot_id: StringName = LOT_ID) -> Dictionary:
	var parcel := _parcels.get_parcel(lot_id)
	if parcel == null:
		return {}
	return {
		"ids": parcel.get_building_ids(),
		"protected": parcel.get_protected_building_ids(),
		"locked": parcel.is_locked(),
		"polygon": parcel.get_polygon(),
	}


func _play_close() -> void:
	if _studio != null and is_instance_valid(_studio) and _studio.is_open():
		_studio.close()


func _check_live_template_identity(instance: BuildingInstance, label: String) -> void:
	var record := TemplateSchema.read(instance.blueprint)
	check_false(record.is_empty(), "%s: the shell keeps its template record" % label)
	check_eq(
		StringName(str(record.get("template_id", &""))),
		CREATOR_TEMPLATE,
		"%s: the exact template" % label
	)
	var selected := TemplateSchema.selected(record)
	check_eq(
		StringName(str(selected.get("variant_id", &""))),
		&"var_store_render",
		"%s: the exact elevation" % label
	)
	check_eq(
		StringName(str(selected.get("colorway_id", &""))),
		&"cw_store_brick",
		"%s: the exact colorway" % label
	)


func _user_blueprints() -> Dictionary:
	var out := {}
	var directory := DirAccess.open(BlueprintLibrary.USER_DIR)
	if directory == null:
		return out
	for file in directory.get_files():
		if file.ends_with(".tres"):
			out[file] = true
	return out


## Delete only the files this test created. A blueprint that existed before the
## scene loaded belongs to another fixture and is left alone.
func _remove_new_user_blueprints(before: Dictionary) -> void:
	var directory := DirAccess.open(BlueprintLibrary.USER_DIR)
	if directory == null:
		return
	for file in directory.get_files():
		if not file.ends_with(".tres") or before.has(file):
			continue
		DirAccess.remove_absolute(
			ProjectSettings.globalize_path(BlueprintLibrary.USER_DIR.path_join(file))
		)


func _restore_presentation_fixtures(ids_before: Dictionary, user_files_before: Dictionary) -> void:
	Ids.restore(ids_before)
	_remove_new_user_blueprints(user_files_before)


func _remove_slot(slot: StringName) -> void:
	var path := SaveSlots.path_for(slot)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
