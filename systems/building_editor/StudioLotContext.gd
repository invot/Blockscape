class_name StudioLotContext
extends RefCounted
## BC6.1 — one live-lot session for the Building Creator.
##
## A Studio draft normally edits an isolated shell. This context projects the same
## draft over a real district lot: an empty parcel starts new construction, an
## occupied parcel or a placed building starts a revision. The session surface is
## the one the creator HUD binds (`get_editor_snapshot`,
## `request_editor_action`, `editor_state_changed`), so the HUD needs no second
## path for live mode.
##
## The city stays still until Apply. Every preview is a pure `LiveLotQuote` and a
## staged `ApplyLotEditCommand`; neither writes the treasury, the registry, the
## terrain, the parcel or the command stack. Draft edits live in the session's
## local history. Apply commits the staged command once through `CommandStack`, so
## one global undo restores the shell, the pad, the lot outline, the association,
## the protection and the cents.
##
## Advisory acknowledgements follow DESIGN.md: an acknowledgement is honoured only
## while the quote's `issue_revision` still matches the stamp the player saw. A
## geometry, rule, road or issue change invalidates it and asks again.
##
## Live presentation (ghost, district camera, restore) belongs to BuildingStudio;
## this object owns only the transaction and the snapshot.

signal editor_state_changed()
signal view_requested(view: StringName)
signal close_requested()
signal applied()

const MODE := &"live_lot"
const KIND_NEW := LiveLotQuote.KIND_NEW
const KIND_REVISION := LiveLotQuote.KIND_REVISION
const KIND_RELOCATE := LiveLotQuote.KIND_RELOCATE

var registry: BuildingRegistry = null
var parcels: Object = null
var terrain: Node = null
var road_service: Node = null

var session: BuildingStudio.StudioSession = null
var parcel: ZoneParcel = null
var instance: BuildingInstance = null
var parcel_id: StringName = &""
var building_id: StringName = &""
var kind: StringName = KIND_NEW

var quote: Dictionary = {}
var command: ApplyLotEditCommand = null
var site_plan: Object = null

## Construction placement for a new shell.
var anchor := Vector2.ZERO
var rotation_rad := 0.0
var snap := false
## A staged move of an existing shell. While this is set the quote is a relocate:
## the shell is already owned, so only destination site work is charged.
var move_transform := Transform3D.IDENTITY
## A staged lot-outline change, in plan coordinates.
var boundary_polygon := PackedVector2Array()
## Pointer modes the live view drives. Move mode turns a drag over the shell into
## a relocate preview; boundary mode turns a drag into a rectangle lot outline.
## Neither writes the city; both restage the same quote.
var move_mode := false
var boundary_mode := false

var accepted: Array[StringName] = []
var acknowledged_revision := -1

var _lot_revision_base := -1
var _building_revision_base := -1
var _applied := false
var _closed := false
## True while the staged command mutates the city. The command's own parcel
## touch and replaced-shell signal must not restage or publish the quote.
var _committing := false


## Open a live session for a parcel or a placed building. Null only when the
## target is neither or the registry is missing; every other problem is a quote
## refusal the HUD can show.
static func open(
	p_registry: BuildingRegistry,
	p_parcels: Object,
	p_terrain: Node,
	target: Object,
	p_road_service: Node = null
) -> StudioLotContext:
	if p_registry == null or not is_instance_valid(p_registry):
		return null
	var context := StudioLotContext.new()
	context.registry = p_registry
	context.parcels = p_parcels
	context.terrain = p_terrain if p_terrain != null else TerrainService
	context.road_service = p_road_service
	if not context._bind_target(target):
		return null
	context._connect_session()
	context._connect_world()
	context._restage()
	return context


func _bind_target(target: Object) -> bool:
	if target is BuildingInstance:
		instance = target as BuildingInstance
		if instance == null or instance.blueprint == null:
			return false
		building_id = instance.id
		parcel = _lot_for_building(instance)
		parcel_id = parcel.id if parcel != null else instance.parcel_id
		kind = KIND_REVISION
	elif target is ZoneParcel:
		parcel = target as ZoneParcel
		if parcel == null:
			return false
		parcel_id = parcel.id
		instance = _first_building(parcel)
		if instance != null:
			building_id = instance.id
			kind = KIND_REVISION
		else:
			kind = KIND_NEW
	else:
		return false
	var source: BuildingBlueprint = null
	if instance != null and instance.blueprint != null:
		source = instance.blueprint
	session = BuildingStudio.StudioSession.new(source)
	if instance != null:
		anchor = Vector2(instance.transform.origin.x, instance.transform.origin.z)
		rotation_rad = instance.transform.basis.get_euler().y
		move_transform = instance.transform
		_building_revision_base = instance.revision
	elif parcel != null:
		anchor = parcel.get_centroid()
		rotation_rad = 0.0
	_building_revision_base = instance.revision if instance != null else -1
	_lot_revision_base = _parcel_revision()
	return true


func _connect_session() -> void:
	if session == null:
		return
	if not session.editor_state_changed.is_connected(_on_session_changed):
		session.editor_state_changed.connect(_on_session_changed)
	if not session.close_requested.is_connected(_on_session_close):
		session.close_requested.connect(_on_session_close)


## The live city is another writer. Watch the target lot and its buildings while
## the quote is open, so a change is published before the player touches Apply.
func _connect_world() -> void:
	if not EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.connect(_on_parcel_changed)
	if not EventBus.building_removed.is_connected(_on_building_removed):
		EventBus.building_removed.connect(_on_building_removed)


func _disconnect_world() -> void:
	if EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.disconnect(_on_parcel_changed)
	if EventBus.building_removed.is_connected(_on_building_removed):
		EventBus.building_removed.disconnect(_on_building_removed)


## A change to the target lot invalidates the staged quote. A change to any other
## lot is not this quote's business.
func _on_parcel_changed(changed_parcel_id: StringName) -> void:
	if _closed or _applied or _committing or changed_parcel_id != parcel_id:
		return
	quote["stale"] = true
	editor_state_changed.emit()


## A building removed from the target lot invalidates the quote. A building
## removed from another lot is not this quote's business.
func _on_building_removed(removed_building_id: StringName) -> void:
	if _closed or _applied or _committing:
		return
	if removed_building_id != building_id and (parcel == null or not parcel.has_building(removed_building_id)):
		return
	quote["stale"] = true
	editor_state_changed.emit()


func _on_session_changed() -> void:
	if _closed:
		return
	_restage()
	editor_state_changed.emit()


func _on_session_close() -> void:
	close_requested.emit()


# --- state -------------------------------------------------------------------


func is_open() -> bool:
	return not _closed and not _applied


func is_applied() -> bool:
	return _applied


func get_kind() -> StringName:
	return kind


func is_moving() -> bool:
	return kind == KIND_RELOCATE


func get_parcel_polygon() -> PackedVector2Array:
	if boundary_polygon.size() >= 3:
		return boundary_polygon.duplicate()
	if parcel != null:
		return parcel.get_polygon()
	return PackedVector2Array()


func get_target_transform() -> Transform3D:
	if kind == KIND_RELOCATE:
		return move_transform
	var value: Variant = quote.get("transform", null)
	if value is Transform3D:
		return value as Transform3D
	return Transform3D.IDENTITY


## True when Apply may run now. A missing command, a stale target, an
## unacknowledged advisory or a no-op proposal all keep it false.
func can_apply() -> bool:
	if _applied or command == null or quote.is_empty():
		return false
	if not bool(quote.get("ok", false)) or not bool(quote.get("can_apply", false)):
		return false
	if bool(quote.get("stale", false)) or bool(quote.get("is_noop", false)):
		return false
	return bool(quote.get("affordable", false))


## True when one Apply press can refresh this stale quote. A moved lot or building
## revision is re-read by `_refresh_revision_bases()`, so the review press is safe.
## A stale site/road plan, a removed target or a policy-only stale quote cannot be
## cleared that way; those stay hard blocks and keep Apply disabled.
func can_review_quote() -> bool:
	if _closed or _applied or quote.is_empty():
		return false
	if not bool(quote.get("stale", false)) or bool(quote.get("site_stale", false)):
		return false
	if _lot_revision_base >= 0 and _lot_revision_base != _parcel_revision():
		return true
	if instance != null and registry != null and registry.has(instance.id):
		var live := registry.get_instance(instance.id)
		if live != null and _building_revision_base >= 0 and _building_revision_base != live.revision:
			return true
	return false


# --- staging -----------------------------------------------------------------


func _restage() -> void:
	command = null
	quote = LiveLotQuote.blank()
	quote["kind"] = kind
	quote["parcel_id"] = parcel_id
	quote["building_id"] = building_id
	if session == null or session.blueprint == null or session.blueprint.floors.is_empty():
		quote["reason"] = "Draw a closed exterior first."
		return
	var request := _request()
	if request.is_empty():
		return
	command = ApplyLotEditCommand.prepare(request)
	if command == null:
		return
	quote = command.get_quote()


func _request() -> Dictionary:
	var blueprint := session.blueprint.duplicate_blueprint()
	if blueprint == null:
		return {}
	# The live transaction must carry the resolved template record, not a shell
	# that lost it in assembly. The duplicate keeps the stock source untouched.
	blueprint.authoring = session.template_authoring()
	var request := {
		"kind": kind,
		"blueprint": blueprint,
		"parcel_id": parcel_id,
		"registry": registry,
		"parcels": parcels,
		"terrain": terrain,
		"acknowledged": accepted,
		"acknowledged_revision": acknowledged_revision,
	}
	if kind == KIND_NEW:
		request["anchor"] = anchor
		request["rotation"] = rotation_rad
		request["snap"] = snap
	elif kind == KIND_RELOCATE:
		request["building_id"] = building_id
		request["transform"] = move_transform
	else:
		request["building_id"] = building_id
	if _lot_revision_base >= 0:
		request["expected_parcel_revision"] = _lot_revision_base
	if _building_revision_base >= 0:
		request["expected_building_revision"] = _building_revision_base
	if not boundary_polygon.is_empty():
		request["boundary"] = {
			"polygon": boundary_polygon.duplicate(),
			"kind": ParcelBoundaryEdit.KIND_SET,
			"acknowledged": accepted,
		}
	if site_plan != null:
		request["site_plan"] = site_plan
	if road_service != null:
		request["road_service"] = road_service
	return request


func _parcel_revision() -> int:
	if parcels == null or parcel_id == &"" or not parcels.has_method("get_parcel_revision"):
		return -1
	return int(parcels.call("get_parcel_revision", parcel_id))


## Re-read the live revisions after a stale refusal. The next quote is valid
## against the city the player is now looking at, but its revision differs, so the
## HUD still asks for one explicit confirmation.
func _refresh_revision_bases() -> void:
	_lot_revision_base = _parcel_revision()
	if instance != null and registry != null and registry.has(instance.id):
		var live := registry.get_instance(instance.id)
		if live != null:
			instance = live
			_building_revision_base = live.revision


func _lot_for_building(value: BuildingInstance) -> ZoneParcel:
	if parcels == null or not is_instance_valid(parcels):
		return null
	if value.parcel_id != &"" and parcels.has_method("get_parcel"):
		var direct: Variant = parcels.call("get_parcel", value.parcel_id)
		if direct is ZoneParcel:
			return direct as ZoneParcel
	if parcels.has_method("get_parcels_for_building"):
		var lots: Variant = parcels.call("get_parcels_for_building", value.id)
		if lots is Array and not (lots as Array).is_empty():
			var first: Variant = (lots as Array)[0]
			if first is ZoneParcel:
				return first as ZoneParcel
	return null


func _first_building(value: ZoneParcel) -> BuildingInstance:
	if registry == null or value == null:
		return null
	for raw in value.get_building_ids():
		var found := registry.get_instance(raw)
		if found != null and found.blueprint != null:
			var primary := registry.get_primary(found.id)
			return primary if primary != null and primary.blueprint != null else found
	return null


# --- intents -----------------------------------------------------------------


func request_editor_action(action: StringName, payload: Dictionary = {}) -> bool:
	if _closed or _applied:
		return false
	match action:
		&"apply_lot":
			return apply_lot(payload)
		&"acknowledge_advisories":
			return acknowledge_advisories(payload)
		&"request_close":
			close_requested.emit()
			return true
		&"frame_view", &"top_view", &"oblique_view":
			view_requested.emit(action)
			return true
		&"lot_action":
			return lot_action(payload)
		&"set_boundary":
			return set_boundary(payload.get("polygon", payload.get("value", null)))
		&"clear_boundary":
			return set_boundary(PackedVector2Array())
		&"move_building":
			return move_building(payload)
		&"restore_revision":
			return restore_revision()
		&"set_site_plan":
			return set_site_plan(payload.get("site_plan", payload.get("value", null)))
		&"save_and_place":
			# A live lot is applied, not handed to the city placement tool.
			return false
		&"save_template", &"open_template", &"open_library", &"select_variant", &"select_colorway", &"duplicate_variant", &"set_opening_layout", &"duplicate_blueprint":
			var accepted_action := session.request_editor_action(action, payload)
			if accepted_action:
				_restage()
				editor_state_changed.emit()
			return accepted_action
	var ok := session.request_editor_action(action, payload)
	if ok:
		editor_state_changed.emit()
	return ok


## The live block's action seam. `move` arms the relocation preview, `boundary`
## arms a rectangle drag on the lot line, and `restore` drops a staged move.
func lot_action(payload: Dictionary = {}) -> bool:
	var action := StringName(str(payload.get("action_id", payload.get("action", &""))))
	match action:
		&"move":
			if not move_mode and instance == null:
				_notify("Place a building on this lot before moving the lot.", 1)
				return false
			move_mode = not move_mode
			boundary_mode = false
			editor_state_changed.emit()
			return true
		&"boundary":
			boundary_mode = not boundary_mode
			move_mode = false
			editor_state_changed.emit()
			return true
		&"restore":
			move_mode = false
			boundary_mode = false
			return restore_revision()
		&"cancel":
			move_mode = false
			boundary_mode = false
			editor_state_changed.emit()
			return true
	return false


## Stage a new lot outline, or clear the staged outline with an empty array. The
## boundary plan is priced and validated inside the same quote as the shell edit.
func set_boundary(value: Variant) -> bool:
	var polygon := PackedVector2Array()
	move_mode = false
	if value is PackedVector2Array:
		polygon = (value as PackedVector2Array).duplicate()
	elif value is Array:
		for raw in value as Array:
			if raw is Vector2:
				polygon.append(raw as Vector2)
			elif raw is Dictionary:
				polygon.append(Vector2(
					float((raw as Dictionary).get("x", 0.0)),
					float((raw as Dictionary).get("y", 0.0))
				))
	if not polygon.is_empty():
		if polygon.size() < 3 or not Geom2D.is_simple(polygon):
			_notify("This lot outline is not a valid closed shape. Redraw it without crossing lines.", 1)
			return false
	if parcel_id == &"":
		return false
	boundary_polygon = polygon
	_restage()
	editor_state_changed.emit()
	return true


## Preview a move of the existing shell. The proposal becomes a relocate: the
## shell is already owned, so the quote charges destination site work only.
func move_building(payload: Dictionary) -> bool:
	if kind == KIND_NEW:
		var value: Variant = payload.get("anchor", null)
		if value is Vector2:
			anchor = value as Vector2
		else:
			var transform: Variant = payload.get("transform", null)
			if not (transform is Transform3D):
				return false
			anchor = Vector2((transform as Transform3D).origin.x, (transform as Transform3D).origin.z)
		if payload.has("rotation"):
			rotation_rad = float(payload.get("rotation"))
		_restage()
		editor_state_changed.emit()
		return true
	if instance == null:
		return false
	var next: Variant = payload.get("transform", null)
	if not (next is Transform3D):
		var value: Variant = payload.get("anchor", null)
		if not (value is Vector2):
			return false
		next = Transform3D(instance.transform.basis, Vector3((value as Vector2).x, 0.0, (value as Vector2).y))
	var xform: Transform3D = next
	kind = KIND_RELOCATE
	move_transform = xform
	_restage()
	editor_state_changed.emit()
	return true


func is_move_mode() -> bool:
	return move_mode


func is_boundary_mode() -> bool:
	return boundary_mode


func set_move_mode(value: bool) -> void:
	move_mode = value
	if value:
		boundary_mode = false
	editor_state_changed.emit()


func set_boundary_mode(value: bool) -> void:
	boundary_mode = value
	if value:
		move_mode = false
	editor_state_changed.emit()


## Drop a staged move and return to editing the shell in place.
func restore_revision() -> bool:
	if instance == null or kind != KIND_RELOCATE:
		return false
	kind = KIND_REVISION
	move_transform = instance.transform
	_restage()
	editor_state_changed.emit()
	return true


func set_site_plan(value: Variant) -> bool:
	if value != null and not (value is Object):
		return false
	site_plan = value as Object
	_restage()
	editor_state_changed.emit()
	return true


## Accept every currently unacknowledged advisory for this exact proposal. The
## stamp is the quote's issue revision, so changed geometry, rules or issues
## clear the override instead of carrying it forward.
func acknowledge_advisories(payload: Dictionary = {}) -> bool:
	if quote.is_empty() or _applied:
		return false
	var issue_revision := int(quote.get("issue_revision", 0))
	var sent := int(payload.get("quote_revision", issue_revision))
	var sent_issue := int(payload.get("issue_revision", sent))
	if sent != issue_revision and sent_issue != issue_revision and sent != int(quote.get("revision", 0)):
		_restage()
		editor_state_changed.emit()
		_notify("The price changed. Check the new price, then apply again.", 1)
		return false
	var rows: Variant = quote.get("unacknowledged", [])
	if rows is Array:
		for raw in rows as Array:
			if not (raw is Dictionary):
				continue
			var code := StringName(str((raw as Dictionary).get("code", "")))
			if code != &"" and not accepted.has(code):
				accepted.append(code)
	acknowledged_revision = issue_revision
	_restage()
	editor_state_changed.emit()
	return true


## Commit the staged transaction once. A changed revision must be reviewed first:
## the player sees the fresh quote and the Apply button stays off until they act
## again. The command re-checks the live city before any mutation.
func apply_lot(payload: Dictionary = {}) -> bool:
	if _applied or _committing or command == null:
		return false
	_restage()
	if command == null:
		_notify(PlaceBuildingCommand.player_reason(str(quote.get("reason", "")), "This lot change can't be applied. Change the design or the lot, then try again."), 1)
		editor_state_changed.emit()
		return false
	if bool(quote.get("stale", false)):
		# The city moved under the draft. Re-baseline, quote again and publish the
		# new price; the player must press Apply once more. The HUD turns the
		# refusal into its explicit "Confirm new price" state (DESIGN.md).
		_refresh_revision_bases()
		_restage()
		editor_state_changed.emit()
		_notify("The lot changed. Check the new price, then apply again.", 1)
		return false
	var sent := int(payload.get("quote_revision", int(quote.get("revision", 0))))
	if sent != int(quote.get("revision", 0)):
		editor_state_changed.emit()
		_notify("The price changed. Check the new price, then apply again.", 1)
		return false
	if bool(quote.get("is_noop", false)):
		_notify("Nothing changed. Edit the building or the lot first.", 1)
		return false
	if not bool(quote.get("ok", false)):
		_notify(PlaceBuildingCommand.player_reason(str(quote.get("reason", "")), "This lot change can't be done. Change the design or the lot, then try again."), 1)
		return false
	if not bool(quote.get("stale", false)) and not bool(quote.get("can_apply", false)):
		_notify(PlaceBuildingCommand.player_reason(str(quote.get("reason", "")), "This lot change has warnings. Review them, then apply again."), 1)
		return false
	if bool(quote.get("stale", false)):
		_notify("The lot or building changed. Check the new price, then apply again.", 1)
		return false
	if not bool(quote.get("affordable", false)):
		EventBus.insufficient_funds.emit(
			int(quote.get("charge_cents", 0)), EconomyManager.get_balance_cents()
		)
		_notify(PlaceBuildingCommand.not_enough_money_text(int(quote.get("charge_cents", 0)), EconomyManager.get_balance_cents()), 1)
		return false
	var staged := command
	_committing = true
	var committed := CommandStack.commit(staged)
	_committing = false
	if not committed:
		_restage()
		editor_state_changed.emit()
		return false
	building_id = staged.get_building_id()
	quote = staged.get_quote()
	_applied = true
	applied.emit()
	return true


## Leave the live session. Nothing is staged into the city, so there is nothing
## to roll back; the caller restores the camera, HUD and clock.
func close() -> void:
	if _closed:
		return
	_closed = true
	_disconnect_world()
	if session != null:
		if session.editor_state_changed.is_connected(_on_session_changed):
			session.editor_state_changed.disconnect(_on_session_changed)
		if session.close_requested.is_connected(_on_session_close):
			session.close_requested.disconnect(_on_session_close)
	command = null
	site_plan = null


# --- snapshot ----------------------------------------------------------------


func get_editor_snapshot() -> Dictionary:
	if session == null:
		return {}
	var snapshot := session.get_editor_snapshot()
	snapshot["session_mode"] = MODE
	snapshot["kind"] = kind
	snapshot["parcel"] = _parcel_snapshot()
	snapshot["issues"] = _merged_issues(snapshot.get("issues", []))
	snapshot["estimated_cents"] = int(quote.get("estimated_cents", 0))
	var published_quote := quote.duplicate(true)
	# The HUD offers the review press only for a stale quote this context can
	# refresh. A missing key reads as false, so legacy sessions keep Apply off.
	published_quote["reviewable"] = can_review_quote()
	snapshot["apply_quote"] = published_quote
	snapshot["can_apply"] = can_apply()
	snapshot["can_undo"] = session.history.can_undo()
	snapshot["can_redo"] = session.history.can_redo()
	snapshot["dirty"] = session.history.is_dirty()
	snapshot["boundary_staged"] = not boundary_polygon.is_empty()
	snapshot["moving"] = kind == KIND_RELOCATE
	snapshot["move_mode"] = move_mode
	snapshot["boundary_mode"] = boundary_mode
	snapshot["live_target"] = _live_target_snapshot()
	snapshot["template"] = session.template_snapshot()
	snapshot["templates"] = session.template_snapshot()
	return snapshot


## The HUD's live block reads one target line. A parcel names its zone and size;
## an occupied lot adds the shell it holds.
func _live_target_snapshot() -> Dictionary:
	if parcel != null:
		var occupied := " · building" if instance != null else " · empty lot"
		return {
			"label": "Lot %s" % String(parcel.id),
			"meta": "%s · %.0f m²%s" % [
				ZoneParcel.zone_name(int(parcel.zone)), parcel.get_area(), occupied,
			],
		}
	return {"label": "Placed building", "meta": String(building_id)}


func _merged_issues(session_issues: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	var sources: Array = [session_issues]
	var quote_issues: Variant = quote.get("issues", [])
	sources.append(quote_issues)
	for source in sources:
		if not (source is Array):
			continue
		for raw in source as Array:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = (raw as Dictionary).duplicate(true)
			var raw_reason := str(row.get("reason", "")).strip_edges()
			if not raw_reason.is_empty():
				row["reason"] = PlaceBuildingCommand.player_reason(raw_reason, raw_reason)
			var key := "%s|%s|%s" % [
				str(row.get("code", "")),
				str(row.get("severity", "")),
				str(row.get("reason", "")),
			]
			if seen.has(key):
				continue
			seen[key] = true
			out.append(row)
	return out


func _parcel_snapshot() -> Dictionary:
	if parcel == null:
		return {}
	return {
		"id": parcel.id,
		"zone": parcel.zone,
		"zone_name": ZoneParcel.zone_name(int(parcel.zone)),
		"area_m2": parcel.get_area(),
		"centroid": parcel.get_centroid(),
		"locked": parcel.is_locked(),
		"buildings": parcel.get_building_ids(),
		"building_id": building_id,
		"occupied": instance != null,
	}


func _focus_point() -> Vector3:
	if parcel != null:
		var center := parcel.get_centroid()
		return Vector3(center.x, TerrainService.get_height_at(center.x, center.y), center.y)
	if instance != null:
		return instance.transform.origin
	return Vector3.ZERO


func _notify(text: String, severity: int) -> void:
	var notice := {"text": text, "severity": severity}
	if parcel != null or instance != null:
		notice["focus"] = _focus_point()
	EventBus.notice_posted.emit(notice)
