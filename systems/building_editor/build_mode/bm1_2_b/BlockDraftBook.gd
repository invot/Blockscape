class_name BlockDraftBook
extends RefCounted
## Unfinished Block Builder work: when it is written, whether it still fits the building
## or lot it was made for, and what the shelf offers back. Files belong to the
## &"build_drafts" service (CR-091); without it, or when a write fails, drafts stay in
## memory for this run. Nothing here changes the district or My designs.

const KIND := &"blocks"
## The one free design that has not been built.
const FREE := "design:new"
## Work set aside: a design replaced before it was saved, or a draft that no longer fits.
const KEPT := "design:kept-"
const GROUP := "Unfinished"

var registry: BuildingRegistry = null

var _memory: Dictionary = {} ## "scope|subject" -> {payload, base_digest}


static func scope_for(standalone: bool) -> String:
	return BuildDraftStore.SCOPE_LIBRARY if standalone else GameState.district_uid


## The building as it stands, with its garage and shed when it has any.
static func instance_digest(instance: BuildingInstance) -> String:
	var out := {"blueprint": instance.blueprint.to_dict(), "transform": instance.transform}
	var buildings := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var beside: Array = []
	if buildings != null:
		for member in buildings.get_accessories(instance.id):
			beside.append([String(member.id), member.blueprint.to_dict(), member.transform])
	if not beside.is_empty():
		out["accessories"] = beside
	return BuildDraftStore.digest(out)


## Empty when the lot is gone.
static func lot_digest(lot_id: StringName) -> String:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var lot := parcels.get_parcel(lot_id) if parcels != null else null
	if lot == null:
		return ""
	return BuildDraftStore.digest({"polygon": lot.get_polygon(), "buildings": lot.get_building_ids()})


## Say what the session is working on. The scope is held from here on, so a late write
## still lands in the district the work was done in.
func attach(session: BlockSession, scope: String, subject: String, digest: String) -> void:
	session.draft_book = self
	session.draft_scope = scope
	session.draft_subject = subject
	session.draft_digest = digest
	session.draft_state = &"none"
	session.draft_stored = false
	session.draft_payload = {}
	session.recovery = BlockSession.NO_RECOVERY


func has_draft(scope: String, subject: String) -> bool:
	return not _fetch(scope, subject).is_empty()


## Take up stored work for the session's subject. Work made for an earlier version of
## that building or lot is set aside as a free design and never applied by itself.
func recover(session: BlockSession) -> StringName:
	var found := _fetch(session.draft_scope, session.draft_subject)
	if found.is_empty():
		return &"none"
	var payload: Dictionary = found["payload"]
	var fits: bool = str(found["base_digest"]) == session.draft_digest
	if fits and session.resume(payload):
		session.draft_state = &"memory" if found.get("memory", false) else &"kept"
		return &"restored" if session.recovery["state"] == &"restored" else &"none"
	if not _set_aside(session.draft_scope, payload):
		# Never write over what could not be moved.
		session.draft_subject = KEPT + BuildDraftStore.digest(payload).left(16) + "-next"
	else:
		_discard(session.draft_scope, found["subject"])
	session.recovery = {"state": &"stale", "text": "This changed since your unfinished work. That version is under Templates, Unfinished."
		if not fits else "Unfinished work from another version of the game was kept, but can't be opened here."}
	return &"stale"


## Write the session's work if there is any the disk does not have. False when it could
## only be kept in memory although a disk was expected.
func keep(session: BlockSession) -> bool:
	if session == null or session.draft_subject.is_empty() or not (session.dirty or session.draft_stored):
		return true
	if session.mode == &"edit" and not session.dirty:
		# Undone back to the building as it stands: there is nothing unfinished to keep.
		forget(session)
		return true
	var payload := session.to_payload()
	if session.draft_stored and session.draft_state != &"failed" and payload == session.draft_payload:
		_settle(session, &"memory" if _memory.has(session.draft_scope + "|" + session.draft_subject) else &"kept")
		return true
	var state := _put(session.draft_scope, session.draft_subject, payload, session.draft_digest)
	session.draft_payload = payload
	session.draft_stored = true
	_settle(session, state)
	return state != &"failed"


## After a successful Apply or Build, or because the player said so.
func forget(session: BlockSession) -> void:
	_discard(session.draft_scope, session.draft_subject)
	session.draft_stored = false
	session.draft_payload = {}
	_settle(session, &"none")


## Another design is about to replace unsaved work: keep that work on the shelf.
func set_aside(session: BlockSession) -> bool:
	return _set_aside(session.draft_scope, session.to_payload())


## The shelf's row was opened: the work now lives in the session's own draft.
func adopted(session: BlockSession, id: StringName) -> void:
	var subject := _subject(id)
	if subject.begins_with(KEPT) and keep(session):
		_discard(session.draft_scope, subject)


func forget_row(session: BlockSession, id: StringName) -> void:
	_discard(session.draft_scope, _subject(id))


func shelf_payload(session: BlockSession, id: StringName) -> Dictionary:
	return _fetch(session.draft_scope, _subject(id)).get("payload", {})


## Work no building or lot will bring back by itself.
func shelf_rows(session: BlockSession) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var shown := session.main_plan()
	for subject in _subjects(session.draft_scope):
		if subject == session.draft_subject or subject == FREE or _is_live(subject):
			continue
		var plan := BlockSession.plan_in(_fetch(session.draft_scope, subject).get("payload", {}))
		if plan == null or (plan.to_dict() == shown and session.lot_parts.is_alone()):
			continue
		out.append({"id": StringName(BlockSession.DRAFT_PREFIX + subject), "name": plan.name,
			"group": GROUP, "floors": plan.level_count()})
	return out


## True while opening the building or the lot itself would offer the draft.
func _is_live(subject: String) -> bool:
	if subject.begins_with("instance:"):
		return registry != null and registry.has(StringName(subject.trim_prefix("instance:")))
	if subject.begins_with("lot:"):
		var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
		var lot := parcels.get_parcel(StringName(subject.trim_prefix("lot:"))) if parcels != null else null
		return lot != null and lot.get_building_ids().is_empty()
	return false


static func _subject(id: StringName) -> String:
	return String(id).trim_prefix(BlockSession.DRAFT_PREFIX)


func _settle(session: BlockSession, state: StringName) -> void:
	if session.draft_state == state:
		return
	session.draft_state = state
	session.changed.emit()


# --- storage ------------------------------------------------------------------


static func _store() -> BuildDraftStore:
	return ServiceLocator.get_service(&"build_drafts") as BuildDraftStore


## Named by its content, so the same work is never listed twice.
func _set_aside(scope: String, payload: Dictionary) -> bool:
	var content: Variant = payload.get("plan", payload)
	if payload.get("accessories") is Array and not (payload["accessories"] as Array).is_empty():
		content = [content, payload["accessories"]]
	var subject := KEPT + BuildDraftStore.digest(content).left(16)
	return _put(scope, subject, payload, "") != &"failed"


func _put(scope: String, subject: String, payload: Dictionary, digest: String) -> StringName:
	var store := _store()
	var key := scope + "|" + subject
	if store != null and store.put(KIND, subject, payload, digest, scope):
		_memory.erase(key)
		return &"kept"
	_memory[key] = {"payload": payload.duplicate(true), "base_digest": digest, "subject": subject, "memory": true}
	return &"memory" if store == null else &"failed"


## What memory holds is newer than the file: it is only there when a write failed.
func _fetch(scope: String, subject: String) -> Dictionary:
	var held: Dictionary = _memory.get(scope + "|" + subject, {})
	if not held.is_empty():
		return held.duplicate(true)
	var store := _store()
	return store.fetch(KIND, subject, scope) if store != null else {}


func _discard(scope: String, subject: String) -> void:
	_memory.erase(scope + "|" + subject)
	var store := _store()
	if store != null and not store.discard(KIND, subject, scope):
		push_warning("BlockDraftBook: the draft %s could not be deleted." % subject)


func _subjects(scope: String) -> Array[String]:
	var out: Array[String] = []
	var store := _store()
	if store != null:
		for row in store.list(scope):
			if row["kind"] == KIND:
				out.append(str(row["subject"]))
	for key: String in _memory:
		var subject := key.trim_prefix(scope + "|")
		if key.begins_with(scope + "|") and not subject in out:
			out.append(subject)
	return out
