class_name PlaceBuildingTool
extends ToolBase
## The authoring tool. Pointer motion runs BuildingPlacer, a click commits one
## PlaceBuildingCommand, dragging rotates, R / comma / period step the angle.
## Everything the options bar needs comes from get_option_specs(); the UI types
## nothing (contract §6, ADR-014).

const TOOL_ID := &"place_building"
const ICON := &"ti-building"
const ROTATION_STEP_DEG := 45.0
const FINE_STEP_DEG := 15.0
const DRAG_THRESHOLD_PX := 6.0
const DRAG_DEGREES_PER_PIXEL := 0.4
const LOT_FIT := preload("res://systems/building_editor/SandboxLotFit.gd")
const FIT_LABEL := "Fit to lot"

var blueprint: BuildingBlueprint = null
var registry: BuildingRegistry = null
var world: Node3D = null
var rotation_rad := 0.0
var placement: Dictionary = {}
var ghost: BuildingGhost = null
## Set while this tool is moving an existing building (the inspector's Relocate
## action). The placer then ignores that instance's own footprint, and commit()
## runs the W5 relocate transaction instead of placing a second copy.
var relocating_id: StringName = &""
## The standing building this tool places a copy of, set by a Ctrl-drag. Its garage and
## shed are copied along; a garage dropped on its own lot joins the same house.
var copy_source: BuildingInstance = null
## BC6.1: the city placement path now prices and commits through the Wave 5
## quote. `lot_id` forces a target lot (empty means "the parcel under the
## pointer"); `site_plan` is an optional staged road plan (e.g. a curb cut) that
## is priced and applied inside the same transaction; `accepted` carries the
## advisories the player acknowledged for the current proposal.
var lot_id: StringName = &""
var site_plan: Object = null
var accepted: Array[StringName] = []
## The quote's issue revision when `accepted` was confirmed. The quote honours an
## override only while this still matches, so a moved or resized proposal asks
## again instead of inheriting an old OK.
var accepted_revision := -1
var road_service: Node = null

var _snap_enabled := true
var _fit_enabled := false
var _free_pointer := false
var _just_applied: StringName = &""
var _fit_available := false
var _fit_bounds := Rect2()
var _replace_existing := false
var _pressed := false
var _dragging := false
var _press_x := 0.0
## The angle and placement mode at the press, so a cancelled turn puts them back.
var _before_press: Dictionary = {}
var _last_hit: Dictionary = {}
var _ack_key := ""
var _shown_key := "" ## the proposal on screen
var _part_ghosts: Array[BuildingGhost] = [] ## garages and sheds that go along
## CP4.3: whether the player owns the angle. R, the fine keys, a drag, the rotation
## slider and a relocation all set it. While it is false the ghost is untouched and
## adopts each community lot's default as the pointer moves; once it is true the
## angle is the player's and nothing re-applies a default — not another lot, not the
## empty ground between two lots. Activation and deactivation never reset it, exactly
## as they never reset `rotation_rad`.
var _player_rotation := false


func _init(
	p_blueprint: BuildingBlueprint = null,
	p_registry: BuildingRegistry = null,
	p_world: Node3D = null
) -> void:
	tool_id = TOOL_ID
	display_name = "Place Building"
	icon_name = ICON
	blueprint = p_blueprint if p_blueprint != null else StockBlueprints.default_blueprint()
	_fit_available = blueprint != null and (GridManager.lot_size != Vector2.ZERO or _district_requires_lot())
	_fit_enabled = _fit_available
	registry = p_registry if p_registry != null else ServiceLocator.get_service(&"buildings")
	world = p_world


func activate() -> void:
	if world == null or not is_instance_valid(world):
		return
	if ghost == null or not is_instance_valid(ghost):
		ghost = BuildingGhost.new()
		ghost.name = "PlaceBuildingGhost"
		ghost.setup(world, blueprint, registry)


func deactivate() -> void:
	cancel()
	relocating_id = &""
	copy_source = null
	if ghost != null and is_instance_valid(ghost):
		ghost.queue_free()
	ghost = null
	for part_ghost in _part_ghosts:
		if is_instance_valid(part_ghost):
			part_ghost.queue_free()
	_part_ghosts.clear()


## Arm the tool for one move instead of a new placement: the same shell and the
## instance's current rotation, with nothing destroyed until commit(). Called by
## BuildingRoot before ToolService.activate_tool().
func begin_relocate(instance: BuildingInstance) -> bool:
	if instance == null or instance.blueprint == null:
		return false
	blueprint = instance.blueprint
	_fit_enabled = false
	_fit_available = false
	rotation_rad = instance.transform.basis.get_euler().y
	_player_rotation = true
	relocating_id = instance.id
	placement = {}
	_pressed = false
	_dragging = false
	if ghost != null and is_instance_valid(ghost):
		ghost.set_blueprint(blueprint)
	_clear_ghosts()
	return true


func is_relocating() -> bool:
	return relocating_id != &""


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	var hit := _resolve_hit(event, ground_hit)
	if event is InputEventMouse:
		# A lot of the district decides the spot itself, so there is no snap to release.
		_free_pointer = not (_district_requires_lot() and not is_relocating()) and (
			bool(hit.get("snap_free", false))
			or (_fit_available and (event as InputEventMouse).alt_pressed))
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			_just_applied = &""
			_pressed = true
			_dragging = false
			_press_x = button.position.x
			_before_press = {"rotation": rotation_rad, "player": _player_rotation,
				"fit": _fit_enabled, "snap": _snap_enabled}
			_refresh(hit)
			return true
		if _pressed:
			_pressed = false
			var was_dragging := _dragging
			_dragging = false
			_refresh(hit)
			if not was_dragging:
				commit()
			return true
		return false
	if event is InputEventMouseMotion:
		if _pressed and (is_relocating() or not _district_requires_lot()):
			var motion := event as InputEventMouseMotion
			if absf(motion.position.x - _press_x) >= DRAG_THRESHOLD_PX:
				_dragging = true
			if _dragging:
				_take_rotation()
				rotation_rad = wrapf(
					rotation_rad + deg_to_rad(motion.relative.x * DRAG_DEGREES_PER_PIXEL),
					-PI,
					PI
				)
		_refresh(hit)
		return not placement.is_empty()
	return false


## Step 1 of the placement pipeline: the caller may hand in a ground hit (P2.1);
## without one, project the pointer through the world camera and raycast the
## terrain here, so the tool is drivable on its own.
func _resolve_hit(event: InputEvent, ground_hit: Dictionary) -> Dictionary:
	if ground_hit.has("hit"):
		return ground_hit
	if not (event is InputEventMouse):
		return {"hit": false}
	var refs := WorldRefs.current
	if refs == null or refs.world_viewport == null or not is_instance_valid(refs.world_viewport):
		return {"hit": false}
	var camera := refs.world_viewport.get_camera_3d()
	if camera == null:
		return {"hit": false}
	var mouse := event as InputEventMouse
	return TerrainService.raycast_ground(
		camera.project_ray_origin(mouse.position),
		camera.project_ray_normal(mouse.position)
	)


func get_option_specs() -> Array[ToolOption]:
	if _district_requires_lot() and not is_relocating():
		return []
	var snap := ToolOption.new()
	snap.id = &"snap_mode"
	snap.label = "Snap"
	snap.kind = ToolOption.Kind.SELECT
	snap.options = PackedStringArray(["Snap to grid", "Freeform"])
	snap.value = "Snap to grid" if _snap_enabled else "Freeform"
	if _fit_available:
		snap.label = "Placement"
		snap.options.insert(0, FIT_LABEL)
		if _fit_enabled:
			snap.value = FIT_LABEL

	var rotation := ToolOption.new()
	rotation.id = &"rotation"
	rotation.label = "Rotation"
	rotation.kind = ToolOption.Kind.SLIDER
	rotation.min_value = -180.0
	rotation.max_value = 180.0
	rotation.step = 15.0
	rotation.unit = "°"
	rotation.value = rad_to_deg(rotation_rad)

	var replace := ToolOption.new()
	replace.id = &"replace_existing"
	replace.label = "Replace existing"
	replace.kind = ToolOption.Kind.TOGGLE
	replace.value = _replace_existing

	return [snap, rotation, replace]


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"snap_mode":
			_fit_enabled = _fit_available and str(value) == FIT_LABEL
			_snap_enabled = _fit_enabled or str(value) == "Snap to grid"
			if _fit_enabled:
				_player_rotation = false
		&"rotation":
			_take_rotation()
			rotation_rad = deg_to_rad(clampf(float(value), -180.0, 180.0))
		&"replace_existing":
			_replace_existing = bool(value)
		_:
			return
	if not _last_hit.is_empty():
		_refresh(_last_hit)


## The same lines the transaction will charge, straight from the live quote.
func get_cost_preview() -> Dictionary:
	var quote: Dictionary = placement.get("quote", {}) if not placement.is_empty() else {}
	var items: Array[Dictionary] = []
	for raw in quote.get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		items.append({
			"label": str(row.get("label", "Site work")),
			"cents": int(row.get("cents", 0)),
		})
	var total := int(quote.get("charge_cents", 0))
	if quote.is_empty() and blueprint != null and relocating_id == &"":
		items.append({"label": "Shell", "cents": blueprint.calculate_base_cost()})
		total = blueprint.calculate_base_cost()
	return {
		"items": items, "total_cents": total,
		"valid": placement.get("valid", true),
		"affordable": placement.get("affordable", true),
		"reason": placement.get("reason", ""),
	}


## One click commits the staged W5 transaction: a new lot build, a revision or a
## relocation, plus the optional road plan. The command re-quotes the live city
## and refuses a changed price or issue set before any mutation.
func commit() -> bool:
	if placement.is_empty() or not bool(placement.get("valid", false)):
		var reason := str(placement.get("reason", "Cannot place this building here."))
		var quote: Dictionary = placement.get("quote", {})
		if not bool(placement.get("affordable", true)):
			reason = "Not enough funds for this building."
		elif bool(quote.get("ok", false)) and not (quote.get("unacknowledged", []) as Array).is_empty():
			var warnings := PackedStringArray()
			for issue in quote["unacknowledged"]:
				warnings.append(str(issue.get("reason", "")))
			reason = " ".join(warnings) + " Press Y to accept the warnings, then click to build."
		EventBus.toast.emit(1, reason)
		return false
	if blueprint == null or registry == null:
		return false
	var request: Dictionary = placement.get("request", {})
	if request.is_empty():
		return false
	var command := BuildingProperty.command(request)
	if command == null:
		return false
	if not CommandStack.commit(command):
		# The command named its own refusal; keep the preview live so the player can
		# correct the proposal instead of losing it.
		if not _last_hit.is_empty():
			_refresh(_last_hit)
		return false
	if relocating_id != &"":
		_finish_relocate()
	elif _district_requires_lot():
		_just_applied = placement.get("parcel_id", &"")
		cancel()
	return true


func cancel() -> void:
	if _pressed and not _before_press.is_empty():
		rotation_rad = float(_before_press["rotation"])
		_player_rotation = bool(_before_press["player"])
		_fit_enabled = bool(_before_press["fit"])
		_snap_enabled = bool(_before_press["snap"])
	_before_press = {}
	placement = {}
	_pressed = false
	_dragging = false
	_clear_ghosts()


func _clear_ghosts() -> void:
	if ghost != null and is_instance_valid(ghost):
		ghost.clear()
	for part_ghost in _part_ghosts:
		if is_instance_valid(part_ghost):
			part_ghost.clear()


## The main building and everything that goes along, each where the command puts it.
func _show_ghosts() -> void:
	if ghost == null or not is_instance_valid(ghost):
		return
	_clear_ghosts()
	ghost.update(placement)
	var rows: Array = (placement.get("quote", {}) as Dictionary).get("parts", [])
	for index in range(1, rows.size()):
		var row: Dictionary = rows[index]
		var standing := registry.get_instance(row["id"]) if registry != null else null
		var design := row["blueprint"] as BuildingBlueprint
		if design == null and standing != null:
			design = standing.blueprint
		if _part_ghosts.size() < index:
			var made := BuildingGhost.new()
			made.setup(world, design, registry)
			_part_ghosts.append(made)
		_part_ghosts[index - 1].set_blueprint(design)
		_part_ghosts[index - 1].update({"valid": placement["valid"], "transform": row["transform"]})


## One move per arming: the command is pushed, then the tool leaves. A tool left
## armed with the same blueprint would place a duplicate on the next click.
func _finish_relocate() -> void:
	relocating_id = &""
	placement = {}
	ToolService.deactivate()


func is_armed() -> bool:
	return _dragging


func _take_rotation() -> void:
	_player_rotation = true
	if _fit_enabled:
		if ToolService.get_active_tool() == self:
			ToolService.set_option(&"snap_mode", "Freeform")
		else:
			_fit_enabled = false
			_snap_enabled = false


func _handle_key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo:
		return false
	if _district_requires_lot() and not is_relocating() and event.physical_keycode in [KEY_R, KEY_COMMA, KEY_PERIOD]:
		return false
	match event.physical_keycode:
		KEY_Y:
			if event.ctrl_pressed or event.meta_pressed:
				return false
			return acknowledge_advisories()
		KEY_R:
			_take_rotation()
			rotation_rad = wrapf(rotation_rad + deg_to_rad(ROTATION_STEP_DEG), -PI, PI)
			if _snap_enabled:
				rotation_rad = GridManager.snap_angle(rotation_rad)
		KEY_COMMA:
			_take_rotation()
			rotation_rad = wrapf(rotation_rad - deg_to_rad(FINE_STEP_DEG), -PI, PI)
		KEY_PERIOD:
			_take_rotation()
			rotation_rad = wrapf(rotation_rad + deg_to_rad(FINE_STEP_DEG), -PI, PI)
		KEY_ENTER, KEY_KP_ENTER:
			return commit()
		_:
			return false
	if not _last_hit.is_empty():
		_refresh(_last_hit)
	return true


func _refresh(ground_hit: Dictionary) -> void:
	_last_hit = ground_hit
	if blueprint == null or not bool(ground_hit.get("hit", false)):
		placement = {}
		_clear_ghosts()
		return
	var position: Vector3 = ground_hit.get("position", Vector3.ZERO)
	var anchor_xz := Vector2(position.x, position.z)
	var target_lot := _target_lot(anchor_xz)
	if _district_requires_lot():
		if _just_applied != &"" and _just_applied == target_lot:
			return
		_just_applied = &""
		if target_lot == &"":
			placement = {"valid": false, "reason": "Choose a vacant lot inside a community."}
			_clear_ghosts()
			return
	var fit := _fit_to_lot(anchor_xz, target_lot)
	if not fit.is_empty():
		anchor_xz = fit["anchor"]
		rotation_rad = fit["rotation"]
	else:
		var site: ZoneParcel = null
		if _district_requires_lot() and not is_relocating() and not _joins_house(target_lot):
			site = _parcel(target_lot)
		if site != null:
			anchor_xz = site.get_centroid()
		_apply_default_rotation(target_lot)
		if site != null and _has_copied_parts():
			var middle := _proposal_bounds().get_center()
			var turned := Basis(Vector3.UP, rotation_rad) * Vector3(middle.x, 0.0, middle.y)
			anchor_xz -= Vector2(turned.x, turned.z)
	var request := _quote_request(anchor_xz, target_lot, not fit.is_empty())
	# An acknowledgement applies to one proposal. A different anchor, rotation,
	# building, lot or curb plan drops it before the quote is asked to honour it.
	var key := _proposal_key(request)
	if key != _ack_key:
		accepted.clear()
		accepted_revision = -1
		_ack_key = ""
		request = _quote_request(anchor_xz, target_lot, not fit.is_empty())
	_shown_key = key
	if _has_copied_parts():
		request = BuildingProperty.copy_request(request, copy_source)
	var quote := BuildingProperty.quote(request)
	var valid := (
		bool(quote.get("ok", false))
		and bool(quote.get("can_apply", false))
		and bool(quote.get("affordable", false))
		and not bool(quote.get("stale", false))
	)
	var reason := str(quote.get("reason", ""))
	if valid:
		reason = ""
	elif not bool(quote.get("affordable", true)) and bool(quote.get("ok", false)):
		reason = "Not enough funds for this building."
	var cost := {
		"base_cents": int(quote.get("construction_cents", 0)),
		"grading_cents": int(quote.get("grading_cents", 0)),
		"demolition_cents": int(quote.get("demolition_cents", 0) + quote.get("site_delta_cents", 0)),
		"total_cents": int(quote.get("charge_cents", 0)),
	}
	var staged: Transform3D = quote.get("transform", Transform3D.IDENTITY)
	placement = {
		"lot_fitted": not fit.is_empty() and target_lot != &"",
		"valid": valid,
		"reason": reason,
		"reason_id": StringName(str(quote.get("reason_id", &""))),
		"anchor": Vector2(staged.origin.x, staged.origin.z),
		"footprint": quote.get("footprint", PackedVector2Array()),
		"transform": staged,
		"target_y": float(quote.get("target_y", 0.0)),
		"site": quote.get("site", {}),
		"replaced": quote.get("replaced", []),
		"cost": cost,
		"quote": quote,
		"request": request,
		"parcel_id": quote.get("parcel_id", target_lot),
		"acknowledged": quote.get("acknowledged", []),
		"affordable": bool(quote.get("affordable", false)),
		"orientation": _orientation(target_lot),
	}
	_show_ghosts()


## The lot the moving shell is leaving, read from its live association. W5's
## command needs it to release the old parcel and restore it on undo.
func _from_lot() -> StringName:
	if relocating_id == &"" or registry == null:
		return &""
	var instance := registry.get_instance(relocating_id)
	if instance == null:
		return &""
	if instance.parcel_id != &"":
		return instance.parcel_id
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("get_parcels_for_building"):
		var lots: Variant = parcels.call("get_parcels_for_building", relocating_id)
		if lots is Array and not (lots as Array).is_empty():
			var first: Variant = (lots as Array)[0]
			if first is ZoneParcel:
				return (first as ZoneParcel).id
	return &""


## Everything an acknowledgement is tied to. The site plan's own revision joins
## the key, so a changed curb plan cannot inherit an old OK either.
static func _proposal_key(request: Dictionary) -> String:
	var pos := Vector2.ZERO
	var value: Variant = request.get("transform", null)
	if value is Transform3D:
		pos = Vector2((value as Transform3D).origin.x, (value as Transform3D).origin.z)
	else:
		pos = request.get("anchor", Vector2.ZERO) as Vector2
	var plan_revision := 0
	var plan: Variant = request.get("site_plan", null)
	if plan is Object and is_instance_valid(plan) and (plan as Object).has_method("get_quote"):
		var plan_quote: Variant = (plan as Object).call("get_quote")
		if plan_quote is Dictionary:
			plan_revision = int((plan_quote as Dictionary).get("revision", 0))
	return "%s|%.3f,%.3f|%.4f|%s|%s|%s|%d|%d" % [
		str(request.get("kind", &"")),
		pos.x,
		pos.y,
		float(request.get("rotation", 0.0)),
		str(request.get("building_id", &"")),
		str(request.get("parcel_id", &"")),
		str(request.get("from_parcel_id", &"")),
		plan_revision,
		1 if bool(request.get("replace_existing", false)) else 0,
	]


## CP4.3: an untouched ghost adopts the community lot's default rotation. Once the
## player has turned the building (or armed a relocation, which keeps the instance's
## own angle), the angle is theirs: crossing lots or empty ground never re-defaults
## it. Ordinary lots never change the angle either.
func _apply_default_rotation(target_lot: StringName) -> void:
	if _player_rotation or relocating_id != &"" or target_lot == &"":
		return
	var parcel := _parcel(target_lot)
	if parcel == null or not parcel.is_community_lot():
		return
	var orientation := BuildingPlacer.orientation_for(blueprint, parcel)
	if bool(orientation.get("ok", false)):
		rotation_rad = float(orientation.get("rotation_y", rotation_rad))


## The advisory record the HUD can show: the oriented garage side, whether the angle
## still matches and the issues. The lot policy raises the same `garage_access`
## advisory through the quote, so the reason line already carries it.
func _orientation(target_lot: StringName) -> Dictionary:
	if target_lot == &"":
		return {}
	var parcel := _parcel(target_lot)
	if parcel == null:
		return {}
	return LotAccessOrientation.evaluate(parcel, blueprint, rotation_rad)


func _parcel(parcel_id: StringName) -> ZoneParcel:
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("get_parcel"):
		return null
	var found: Variant = parcels.call("get_parcel", parcel_id)
	return found as ZoneParcel if found is ZoneParcel else null


## The lot the pointer is over, unless a caller pinned one. An empty
## result clears the preview and cannot be used as a placement target.
func _target_lot(anchor_xz: Vector2) -> StringName:
	if lot_id != &"":
		return lot_id
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("parcel_at"):
		return &""
	var found: Variant = parcels.call("parcel_at", anchor_xz)
	if found is ZoneParcel:
		return (found as ZoneParcel).id
	return &""


func _district_requires_lot() -> bool:
	var sites := ServiceLocator.get_service(&"parcels") as ParcelManager
	return sites != null and sites.enforce_communities


func _fit_to_lot(_cursor: Vector2, target: StringName) -> Dictionary:
	if not _fit_enabled or _free_pointer or _player_rotation or is_relocating() or site_plan != null:
		return {}
	var roads := road_service if road_service != null else RoadService
	if target == &"":
		return {}
	var parcel := _parcel(target)
	if parcel == null or not parcel.building_ids.is_empty():
		return {}
	if registry != null and not registry.overlaps_polygon(parcel.get_polygon()).is_empty():
		return {}
	# The fit lines up a front door on -Z. On a planned lot a garage or another door side
	# is turned by the lot's own rule instead.
	if parcel.is_community_lot() and (
		bool(LotAccessOrientation.garage_info(blueprint)["has_garage"])
		or not LotAccessOrientation.front_local(blueprint).is_equal_approx(Vector2.UP)
	):
		return {}
	return LOT_FIT.propose(parcel, _proposal_bounds(), blueprint.use_tag == &"residential", roads)


## The ground the proposal needs around its anchor, copied garage and shed included.
func _proposal_bounds() -> Rect2:
	if _fit_bounds.has_area():
		return _fit_bounds
	_fit_bounds = LOT_FIT.design_bounds(blueprint)
	if _has_copied_parts():
		for member in registry.get_accessories(copy_source.id):
			var beside := copy_source.transform.affine_inverse() * member.transform
			var own: Rect2 = LOT_FIT.design_bounds(member.blueprint)
			for corner: Vector2 in ZoneGeom.rect_polygon(own):
				var at := beside * Vector3(corner.x, 0.0, corner.y)
				_fit_bounds = _fit_bounds.expand(Vector2(at.x, at.z))
	return _fit_bounds


func _has_copied_parts() -> bool:
	return copy_source != null and registry != null and copy_source.primary_id == &"" \
		and not registry.get_accessories(copy_source.id).is_empty()


## A copied garage that stays on its own lot belongs to the same house. Anywhere else it
## is an ordinary building.
func _joins_house(target: StringName) -> bool:
	return copy_source != null and copy_source.primary_id != &"" \
		and target != &"" and target == copy_source.parcel_id


func _quote_request(anchor_xz: Vector2, target_lot: StringName, fitted: bool = false) -> Dictionary:
	var request := {
		"kind": LiveLotQuote.KIND_RELOCATE if relocating_id != &"" else LiveLotQuote.KIND_NEW,
		"blueprint": blueprint,
		"registry": registry,
		"terrain": TerrainService,
		"parcel_id": target_lot,
		"acknowledged": accepted,
		"acknowledged_revision": accepted_revision,
		# A fitted position already follows the lot. Snapping a second time
		# would move it off the parcel axis and round the yaw to 45 degrees.
		"snap": _snap_enabled and not fitted and not _free_pointer,
	}
	if relocating_id != &"":
		# The design stays out: a garage that follows would be judged by the house's.
		request.erase("blueprint")
		request["building_id"] = relocating_id
		request["transform"] = Transform3D(
			Basis(Vector3.UP, rotation_rad), Vector3(anchor_xz.x, 0.0, anchor_xz.y)
		)
		var from_lot := _from_lot()
		if from_lot != &"":
			# The command releases the old lot only when it is named; a cross-lot move
			# would otherwise leave the shell listed on both parcels.
			request["from_parcel_id"] = from_lot
	else:
		request["anchor"] = anchor_xz
		request["rotation"] = rotation_rad
		if _replace_existing:
			request["replace_existing"] = true
		if _joins_house(target_lot):
			request["primary_id"] = copy_source.primary_id
			request["label"] = BuildingProperty.label_of(blueprint)
	if site_plan != null:
		request["site_plan"] = site_plan
	if road_service != null:
		request["road_service"] = road_service
	return request


## Acknowledge every current advisory code for the visible proposal. The stamp is
## the quote's issue revision; the W5 quote ignores the codes once the proposal or
## its issue set changes. Returns false when there is no live proposal.
func acknowledge_advisories() -> bool:
	if placement.is_empty():
		return false
	var quote: Dictionary = placement.get("quote", {})
	for raw in quote.get("unacknowledged", []) as Array:
		if not (raw is Dictionary):
			continue
		var code := StringName(str((raw as Dictionary).get("code", "")))
		if code != &"" and not accepted.has(code):
			accepted.append(code)
	accepted_revision = int(quote.get("issue_revision", -1))
	_ack_key = _shown_key
	if not _last_hit.is_empty():
		_refresh(_last_hit)
	return true
