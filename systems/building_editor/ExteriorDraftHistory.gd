class_name ExteriorDraftHistory
extends RefCounted
## Undo/redo, gesture transactions and the dirty baseline for one ExteriorDraft
## (BC1.2). The city CommandStack is not involved: this history is local to the
## open creator session and dies with it, as DESIGN.md requires.
##
## A history entry is a pair of typed snapshots (before, after). One pointer drag
## is one gesture: begin_gesture(), any number of intents, end_gesture() records
## exactly one entry. cancel_gesture() restores the pre-gesture document and
## records nothing. An invalid intent changes nothing and records nothing.
## A new entry after undo truncates the redo branch.
##
## Dirty tracking is cached, not recomputed from a full capture on every edit:
## the drag loop must stay cheap. The flag changes only at a commit, an undo, a
## redo, a cancel, a save or a direct edit to the bound draft.
##
## is_dirty() compares the document with the state at the last mark_saved(); a
## save resets the baseline and keeps the undo stack, so an edit after a save is
## still undoable.
##
## An owner may also bind an authoring-settings snapshot (BC2.1: the Studio's
## roof, facade, wall thickness and lot). Those values are persisted through the
## projected blueprint, so they ride the same entries, the same undo/redo and the
## same dirty baseline as the draft. Unbound, the history behaves exactly as
## BC1.2: a settings snapshot is an empty Dictionary and never differs.

signal editor_state_changed()
signal history_changed(can_undo: bool, can_redo: bool)
signal dirty_changed(dirty: bool)
signal gesture_changed(is_open: bool)

const MAX_UNDO_DEPTH := 100
## Settings changes with the same label merge only while they arrive this close
## together: one slider drag is one entry, but two separate picks from the same
## dropdown a moment apart stay two undo steps.
const SETTINGS_MERGE_WINDOW_MSEC := 750
## A tool or tab switch cancels an unfinished gesture first (DESIGN.md: "Cancel
## any active gesture before switching tools").
const GESTURE_CANCEL_ACTIONS: Array[StringName] = [&"select_tab", &"select_tool"]
## DESIGN.md core HUD intents that drive this history instead of the document.
const HISTORY_ACTIONS: Array[StringName] = [&"undo", &"redo"]

var _draft: ExteriorDraft = null
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _baseline: ExteriorDraft.Snapshot = null
var _pending: ExteriorDraft.Snapshot = null
var _pending_label: StringName = &""
var _dirty := false
var _suppress_dirty := false
var _applying_history := false
var _settings_capture: Callable = Callable()
var _settings_apply: Callable = Callable()
var _baseline_settings: Dictionary = {}
var _pending_settings: Dictionary = {}
var _guard: Callable = Callable()
var _last_refusal := ""


func _init(draft: ExteriorDraft = null) -> void:
	if draft != null:
		bind(draft)


## Point this history at a draft. Any previous draft is released and its history
## is dropped: a history never restores into a different document.
func bind(draft: ExteriorDraft) -> void:
	if _draft == draft:
		return
	unbind()
	_undo.clear()
	_redo.clear()
	_dirty = false
	_draft = draft
	_pending_settings = {}
	_baseline_settings = {}
	if _draft != null:
		_baseline = _draft.capture()
		_baseline_settings = _settings_now()
		_draft.document_changed.connect(_on_draft_changed)
		_draft.selection_changed.connect(_on_selection_changed)
		_draft.session_state_changed.connect(_on_session_state_changed)
	_refresh()
	dirty_changed.emit(_dirty)


## Disconnect from the draft and drop a live gesture. The draft keeps the only
## document.
func unbind() -> void:
	var had_gesture := _pending != null
	_pending = null
	_pending_label = &""
	_pending_settings = {}
	_suppress_dirty = false
	_applying_history = false
	if _draft == null:
		if had_gesture:
			gesture_changed.emit(false)
		return
	if _draft.document_changed.is_connected(_on_draft_changed):
		_draft.document_changed.disconnect(_on_draft_changed)
	if _draft.selection_changed.is_connected(_on_selection_changed):
		_draft.selection_changed.disconnect(_on_selection_changed)
	if _draft.session_state_changed.is_connected(_on_session_state_changed):
		_draft.session_state_changed.disconnect(_on_session_state_changed)
	_draft = null
	_baseline = null
	_baseline_settings = {}
	# A bound history with unsaved work reports dirty; releasing it must announce
	# the reset, or a listener keeps its unsaved marker on.
	_set_dirty(false)
	_undo.clear()
	_redo.clear()
	if had_gesture:
		gesture_changed.emit(false)
	_refresh()


func get_draft() -> ExteriorDraft:
	return _draft


## Bind the owner's authoring settings: `capture` returns a Dictionary of
## primitive values, `restore` applies one. The values are not draft state, so
## only this history can reverse them; re-binding resets the saved baseline.
func bind_settings(capture: Callable, restore: Callable) -> void:
	_settings_capture = capture
	_settings_apply = restore
	_baseline_settings = _settings_now()
	if _draft == null:
		_set_dirty(false)
		return
	_sync_dirty_from(_draft.capture())
	_refresh()


func has_settings() -> bool:
	return _settings_capture.is_valid() and _settings_apply.is_valid()


func get_settings() -> Dictionary:
	return _settings_now()


## Optional policy: `guard.call(action, payload)` returns a refusal reason, or an
## empty String to allow. A refused intent changes nothing and records nothing,
## so a session can protect a document it cannot rebuild yet.
func bind_guard(guard: Callable) -> void:
	_guard = guard


## The reason the last intent was refused, empty when it was allowed.
func get_last_refusal() -> String:
	return _last_refusal


# --- transactions ------------------------------------------------------------


## Apply one intent atomically. False means the draft refused it and nothing
## changed. With a gesture open the change joins that gesture; otherwise a change
## to the document records one undo entry. Session-only intents (selection, tab,
## tool) never record and never dirty the draft. The DESIGN.md `undo` and `redo`
## intents route to this history.
func apply_intent(action: StringName, payload: Dictionary = {}) -> bool:
	if _draft == null:
		return false
	if action == &"undo":
		return undo()
	if action == &"redo":
		return redo()

	var refusal := _refusal_for(action, payload)
	if not refusal.is_empty():
		_last_refusal = refusal
		editor_state_changed.emit()
		return false
	_last_refusal = ""

	# An open gesture is already the transaction boundary: its snapshot restores
	# every step, so a drag does not deep-copy the draft on each pointer move.
	if _pending != null:
		if not _draft.apply_intent(action, payload):
			editor_state_changed.emit()
			return false
		if GESTURE_CANCEL_ACTIONS.has(action):
			cancel_gesture()
		return true

	var settings_before := _settings_now()
	var before := _draft.capture()
	_suppress_dirty = true
	var applied := _draft.apply_intent(action, payload)
	_suppress_dirty = false
	if not applied:
		if not before.matches(_draft.capture()):
			_applying_history = true
			_draft.restore(before)
			_applying_history = false
			_sync_dirty_from(before)
		editor_state_changed.emit()
		return false

	var after := _draft.capture()
	var settings_after := _settings_now()
	if not _record(before, after, action, settings_before, settings_after):
		editor_state_changed.emit()
	return true


## The session-facing name from DESIGN.md; BC2.1 forwards its host calls here.
func request_editor_action(action: StringName, payload: Dictionary = {}) -> bool:
	return apply_intent(action, payload)


## Open one gesture. Nested gestures are refused and change nothing.
func begin_gesture(label: StringName = &"gesture") -> bool:
	if _draft == null or _pending != null:
		return false
	_pending = _draft.capture()
	_pending_label = label if not String(label).is_empty() else &"gesture"
	_pending_settings = _settings_now()
	gesture_changed.emit(true)
	editor_state_changed.emit()
	return true


## Close the gesture. True when the document changed and one undo entry was
## recorded; false when the gesture left the document untouched.
func end_gesture() -> bool:
	if _draft == null or _pending == null:
		return false
	var before := _pending
	var label := _pending_label
	var settings_before := _pending_settings
	_pending = null
	_pending_label = &""
	_pending_settings = {}
	gesture_changed.emit(false)
	var after := _draft.capture()
	var recorded := _record(before, after, label, settings_before, _settings_now())
	if not recorded:
		_sync_dirty_from(after)
		editor_state_changed.emit()
	return recorded


## Cancel the gesture: restore the document to where the gesture started and
## record nothing. True when a gesture was open; the restore outcome does not
## change that answer, because the gesture is closed either way.
func cancel_gesture() -> bool:
	if _draft == null or _pending == null:
		return false
	var before := _pending
	var settings_before := _pending_settings
	_pending = null
	_pending_label = &""
	_pending_settings = {}
	gesture_changed.emit(false)
	_applying_history = true
	var restored := _draft.restore(before)
	if restored:
		_apply_settings(settings_before)
	_applying_history = false
	if restored:
		_sync_dirty_from(before)
	else:
		push_warning("ExteriorDraftHistory.cancel_gesture(): the pre-gesture snapshot was refused; the draft keeps its current state.")
		_sync_dirty_from(_draft.capture())
	editor_state_changed.emit()
	return true


func is_gesture_open() -> bool:
	return _pending != null


func get_gesture_label() -> StringName:
	return _pending_label


# --- undo / redo -------------------------------------------------------------


## Undo is ignored while a gesture is open: the stroke has no settled entry yet.
func undo() -> bool:
	if _draft == null or _pending != null or _undo.is_empty():
		return false
	var entry: Dictionary = _undo.pop_back()
	var before: ExteriorDraft.Snapshot = entry["before"]
	_redo.append(entry)
	_applying_history = true
	var restored := _draft.restore(before)
	if restored:
		_apply_settings(entry.get("settings_before", {}))
	_applying_history = false
	if not restored:
		_redo.pop_back()
		_undo.append(entry)
		_refresh()
		return false
	_sync_dirty_from(before)
	_refresh()
	return true


func redo() -> bool:
	if _draft == null or _pending != null or _redo.is_empty():
		return false
	var entry: Dictionary = _redo.pop_back()
	var after: ExteriorDraft.Snapshot = entry["after"]
	_undo.append(entry)
	_applying_history = true
	var restored := _draft.restore(after)
	if restored:
		_apply_settings(entry.get("settings_after", {}))
	_applying_history = false
	if not restored:
		_undo.pop_back()
		_redo.append(entry)
		_refresh()
		return false
	while _undo.size() > MAX_UNDO_DEPTH:
		_undo.pop_front()
	_sync_dirty_from(after)
	_refresh()
	return true


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func get_undo_count() -> int:
	return _undo.size()


func get_redo_count() -> int:
	return _redo.size()


# --- dirty baseline ----------------------------------------------------------


## The current document becomes the clean baseline. Undo and redo are kept, so a
## title save does not throw away the session's history.
func mark_saved() -> bool:
	if _draft == null or _pending != null:
		return false
	_baseline = _draft.capture()
	_baseline_settings = _settings_now()
	_set_dirty(false)
	_refresh()
	return true


## The cached flag. It changes at a commit, undo, redo, cancel, save, or a direct
## edit to the bound draft; callers never pay for a capture here.
func is_dirty() -> bool:
	if _draft == null or _baseline == null:
		return false
	return _dirty


# --- HUD snapshot ------------------------------------------------------------


## The draft view from DESIGN.md with this history's flags filled in.
func get_editor_snapshot() -> Dictionary:
	if _draft == null:
		return {}
	var snapshot := _draft.get_editor_snapshot()
	snapshot["can_undo"] = can_undo()
	snapshot["can_redo"] = can_redo()
	snapshot["dirty"] = is_dirty()
	return snapshot


# --- internals ---------------------------------------------------------------


func _record(
	before: ExteriorDraft.Snapshot,
	after: ExteriorDraft.Snapshot,
	label: StringName,
	settings_before: Dictionary = {},
	settings_after: Dictionary = {}
) -> bool:
	if before.matches(after) and not _settings_differ(settings_before, settings_after):
		return false
	_undo.append({
		"label": label,
		"before": before,
		"after": after,
		"settings_before": settings_before.duplicate(),
		"settings_after": settings_after.duplicate(),
	})
	if _undo.size() > MAX_UNDO_DEPTH:
		_undo.pop_front()
	_redo.clear()
	_sync_dirty_from(after)
	_refresh()
	return true


func _set_dirty(next: bool) -> void:
	if next == _dirty:
		return
	_dirty = next
	dirty_changed.emit(_dirty)


func _sync_dirty_from(snapshot: ExteriorDraft.Snapshot) -> void:
	if _baseline == null or snapshot == null:
		_set_dirty(false)
		return
	_set_dirty(not _baseline.matches(snapshot) or _settings_differ(_baseline_settings, _settings_now()))


## Emit the stack flags and one state change. Never captures the draft.
func _refresh() -> void:
	history_changed.emit(can_undo(), can_redo())
	editor_state_changed.emit()


## One authoring-settings change as its own undo entry. The caller has already
## applied the new value; `before` is the snapshot taken just before it. A
## change inside an open gesture joins that gesture instead. Successive changes
## with the same label and no draft edit between them merge, so one slider drag
## is one entry.
func record_settings(before: Dictionary, label: StringName = &"set_setting") -> bool:
	if _draft == null:
		return false
	if _pending != null:
		return true
	var after := _settings_now()
	if not _settings_differ(before, after):
		return false
	var current := _draft.capture()
	if _merge_settings(before, after, label, current):
		return true
	var recorded := _record(current, current, label, before, after)
	if recorded and not _undo.is_empty():
		_undo.back()["settings_msec"] = Time.get_ticks_msec()
	return recorded


func _merge_settings(
	before: Dictionary,
	after: Dictionary,
	label: StringName,
	draft_now: ExteriorDraft.Snapshot
) -> bool:
	if _undo.is_empty() or not _redo.is_empty():
		# An edit after undo is a new branch: it truncates redo, never merges.
		return false
	var entry: Dictionary = _undo.back()
	if StringName(entry.get("label", &"")) != label:
		return false
	var now := Time.get_ticks_msec()
	if not entry.has("settings_msec") or now - int(entry["settings_msec"]) > SETTINGS_MERGE_WINDOW_MSEC:
		return false
	if _settings_differ(entry.get("settings_after", {}), before):
		return false
	var entry_after: Variant = entry.get("after", null)
	if not (entry_after is ExteriorDraft.Snapshot) or not (entry_after as ExteriorDraft.Snapshot).matches(draft_now):
		return false
	entry["settings_after"] = after.duplicate()
	entry["settings_msec"] = now
	_sync_dirty_from(draft_now)
	_refresh()
	return true


func _refusal_for(action: StringName, payload: Dictionary) -> String:
	if not _guard.is_valid():
		return ""
	var value: Variant = _guard.call(action, payload)
	return str(value) if value is String else ""


func _settings_now() -> Dictionary:
	if not _settings_capture.is_valid():
		return {}
	var value: Variant = _settings_capture.call()
	return (value as Dictionary).duplicate() if value is Dictionary else {}


func _apply_settings(settings: Variant) -> void:
	if not _settings_apply.is_valid() or not (settings is Dictionary):
		return
	_settings_apply.call(settings)


static func _settings_differ(a: Dictionary, b: Dictionary) -> bool:
	return _settings_signature(a) != _settings_signature(b)


## Order-free hash of the settings value: key order is not part of the value.
static func _settings_signature(settings: Dictionary) -> int:
	var keys: Array = settings.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	var rows: Array = []
	for key in keys:
		rows.append([str(key), settings[key]])
	return hash(var_to_bytes(rows))


func _on_draft_changed() -> void:
	if _applying_history:
		return
	if _pending != null:
		# The gesture has no settled entry yet; it is dirty until end_gesture()
		# compares the whole document with the baseline.
		_set_dirty(true)
	elif not _suppress_dirty:
		_sync_dirty_from(_draft.capture())
	editor_state_changed.emit()


func _on_selection_changed(_selection: Dictionary) -> void:
	editor_state_changed.emit()


func _on_session_state_changed() -> void:
	editor_state_changed.emit()
