extends "res://tests/TestCase.gd"
## Lane B gates for BC1.2 — the session-local exterior draft and its history.
## Every fixture is built here; no test compiles a footprint (that is BC1.1) and
## no test touches the city CommandStack or blueprint serialisation.
##
## Acceptance covered: one drag records once, canceled and invalid work records
## zero, undo then edit clears redo, a title save resets dirty and keeps undo,
## story ids survive reordering and duplication, and the 20/21 boundary.

var _ids_baseline: Dictionary = {}


## A draft whose restore always fails, to prove cancel_gesture() answers "a
## gesture was open" and not "the restore succeeded".
class FailingRestoreDraft extends ExteriorDraft:
	func restore(_snapshot: ExteriorDraft.Snapshot) -> bool:
		return false


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	return result


# --- fixtures ----------------------------------------------------------------


func _open_session() -> Dictionary:
	Ids.restore(_ids_baseline)
	var draft := ExteriorDraft.new()
	var history := ExteriorDraftHistory.new(draft)
	return {"draft": draft, "history": history}


func _drag(history: ExteriorDraftHistory, story_id: StringName, block_id: StringName, rect: Rect2) -> bool:
	return history.apply_intent(&"set_property", {
		"story_id": story_id,
		"object_id": block_id,
		"property": "block_rect",
		"value": rect,
	})


func _contains_object(value: Variant) -> bool:
	if value is Object:
		return true
	if value is Dictionary:
		for key in (value as Dictionary).keys():
			if _contains_object((value as Dictionary)[key]):
				return true
		return false
	if value is Array:
		for row in value as Array:
			if _contains_object(row):
				return true
		return false
	return false


# --- initial state -----------------------------------------------------------


func test_initial_story_and_hud_snapshot() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]

	check_eq(draft.get_story_count(), 1, "an opened draft starts with one story")
	var ids := draft.get_story_ids()
	check_eq(ids.size(), 1, "one story id is exposed")
	check_true(String(ids[0]).begins_with("story_"), "the story id keeps the story prefix")
	check_true(String(ids[0]).length() <= ExteriorDraft.MAX_ID_LENGTH, "the story id is short")
	check_eq(draft.get_active_story_id(), ids[0], "the first story is active")

	var story := draft.get_story(ids[0])
	check_almost(float(story["height"]), ExteriorDraft.DEFAULT_STORY_HEIGHT, 0.0001, "a new story is 2.8 m")
	check_eq(story["label"], "Story 1", "the view labels the story")
	check_eq((story["blocks"] as Array).size(), 0, "a new story has no blocks")
	check_eq((story["components"] as Array).size(), 0, "a new story has no standalone components")
	var features: Dictionary = story["features"]
	for bucket in ExteriorDraft.STORY_FEATURE_IDS:
		check_true(features.has(String(bucket)), "the reserved story bucket %s exists" % bucket)
	for bucket in ExteriorDraft.DRAFT_FEATURE_IDS:
		check_true(draft.get_draft_features().has(String(bucket)), "the reserved draft bucket %s exists" % bucket)

	var snapshot := history.get_editor_snapshot()
	for key in [
		"session_mode", "tab_id", "tool_id", "story_id", "stories", "selection",
		"catalog", "issues", "estimated_cents", "apply_quote", "can_apply",
		"can_undo", "can_redo", "dirty",
	]:
		check_true(snapshot.has(key), "the HUD snapshot carries %s" % key)
	check_eq(snapshot["session_mode"], &"studio", "the default mode is studio")
	check_eq(snapshot["tab_id"], &"structure", "the structure tab is open")
	check_eq(snapshot["tool_id"], &"block", "the block tool is selected")
	check_eq(snapshot["story_id"], ids[0], "the snapshot names the active story")
	check_eq(int(snapshot["estimated_cents"]), 0, "no money is quoted yet")
	check_false(snapshot["can_apply"], "an empty draft cannot apply")
	check_false(snapshot["can_undo"], "a fresh draft has no undo")
	check_false(snapshot["dirty"], "a fresh draft is clean")


# --- gestures ----------------------------------------------------------------


func test_one_drag_records_once() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]

	check_true(history.apply_intent(&"add_block", {
		"story_id": story_id, "rect": Rect2(0, 0, 6, 4),
	}), "the block is added")
	check_eq(draft.get_blocks(story_id).size(), 1, "the block exists")
	var block_id := StringName(draft.get_blocks(story_id)[0]["block_id"])
	check_true(history.mark_saved(), "the block is the saved baseline")

	var entries_before := history.get_undo_count()
	check_true(history.begin_gesture(&"drag_block"), "the drag opens a gesture")
	check_false(history.begin_gesture(&"nested"), "a nested gesture is refused")
	check_true(history.is_gesture_open(), "one gesture is open")
	for step in 6:
		var grown := Rect2(0, 0, 6.0 + 0.25 * float(step + 1), 4.0 + 0.25 * float(step + 1))
		check_true(_drag(history, story_id, block_id, grown), "drag step %d applies" % step)
	check_false(history.undo(), "undo is ignored during a gesture")
	check_false(history.mark_saved(), "save waits for the gesture")
	check_eq(history.get_undo_count(), entries_before, "the open gesture has recorded nothing yet")
	check_true(history.end_gesture(), "the drag closes as one entry")
	check_eq(history.get_undo_count(), entries_before + 1, "one drag records once")

	var dragged: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_almost(dragged.size.x, 7.5, 0.0001, "the drag reached its last step")
	check_true(history.is_dirty(), "the drag dirtied the draft")
	check_true(history.undo(), "the drag undoes")
	var restored: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(restored, Rect2(0, 0, 6, 4), "undo restores the original rect")
	check_false(history.is_dirty(), "undo returns to the saved baseline")
	check_true(history.redo(), "the drag redoes")
	var redone: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(redone, dragged, "redo restores the dragged rect")
	check_eq(StringName(draft.get_blocks(story_id)[0]["block_id"]), block_id, "the id survives undo and redo")


func test_canceled_gesture_records_zero() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 6, 4))
	check_true(history.mark_saved(), "the block is the saved baseline")

	var entries := history.get_undo_count()
	var before: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_true(history.begin_gesture(&"drag_block"), "the gesture opens")
	check_true(_drag(history, story_id, block_id, Rect2(0, 0, 9, 7)), "a valid edit lands in the gesture")
	check_true(history.is_gesture_open(), "the gesture is still open")
	check_true(history.cancel_gesture(), "the gesture cancels")
	check_false(history.is_gesture_open(), "no gesture stays open")
	var canceled: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(canceled, before, "cancel restores the document")
	check_eq(history.get_undo_count(), entries, "cancel records zero")
	check_false(history.can_redo(), "cancel leaves no redo branch")
	check_false(history.is_dirty(), "cancel leaves the saved baseline clean")


func test_cancel_gesture_reports_an_open_gesture() -> void:
	var draft := FailingRestoreDraft.new()
	var history := ExteriorDraftHistory.new(draft)
	var story_id := draft.get_story_ids()[0]
	check_false(history.cancel_gesture(), "cancel with no gesture reports false")

	check_true(history.begin_gesture(&"drag_block"), "the gesture opens")
	draft.add_block(story_id, Rect2(0, 0, 4, 4))
	check_true(history.cancel_gesture(), "cancel reports the open gesture even when the restore is refused")
	check_false(history.is_gesture_open(), "the gesture is closed")
	check_eq(history.get_undo_count(), 0, "a canceled gesture records nothing")


func test_invalid_intents_change_nothing() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	draft.add_block(story_id, Rect2(0, 0, 6, 4))
	check_true(history.mark_saved(), "the block is the saved baseline")
	var entries := history.get_undo_count()

	check_false(history.apply_intent(&"not_an_action", {}), "an unknown action is refused")
	check_false(history.apply_intent(&"select_tab", {"tab_id": &"dungeon"}), "an unknown tab is refused")
	check_false(history.apply_intent(&"set_property", {"property": "title", "value": "   "}), "a blank title is refused")
	check_false(history.apply_intent(&"set_property", {
		"story_id": story_id, "property": "story_height", "value": "tall",
	}), "a non-number height is refused")
	check_false(history.apply_intent(&"set_property", {
		"story_id": &"story_missing", "property": "story_height", "value": 3.0,
	}), "a missing story is refused")
	check_false(history.apply_intent(&"add_block", {
		"story_id": story_id, "rect": Rect2(0, 0, 0.1, 0.1),
	}), "a degenerate block is refused")
	check_false(history.apply_intent(&"add_block", {
		"story_id": story_id, "rect": Rect2(NAN, 0, 2, 2),
	}), "a non-finite block is refused")
	check_false(history.apply_intent(&"add_block", {
		"story_id": story_id, "rect": "6x4",
	}), "a malformed rect is refused")
	check_false(history.apply_intent(&"add_component", {
		"story_id": story_id, "kind": &"beam", "a": Vector2.ZERO, "b": Vector2(2, 0),
	}), "an unknown component kind is refused")
	check_false(history.apply_intent(&"add_component", {
		"story_id": story_id, "kind": &"fence", "a": Vector2.ZERO, "b": Vector2.ZERO,
	}), "a zero-length run is refused")
	check_false(history.apply_intent(&"remove_story", {"story_id": story_id}), "the last story cannot be removed")
	check_false(history.apply_intent(&"add_story", {"above": &"story_missing"}), "an unknown anchor is refused")
	check_false(history.apply_intent(&"move_story", {"story_id": story_id}), "a missing move index is refused")

	check_eq(history.get_undo_count(), entries, "no refusal recorded an entry")
	check_eq(draft.get_story_count(), 1, "no refusal changed the stories")
	check_eq(draft.get_blocks(story_id).size(), 1, "no refusal changed the blocks")
	check_false(history.is_dirty(), "no refusal dirtied the draft")


func test_tool_switch_cancels_pending_gesture() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 6, 4))
	check_true(history.mark_saved(), "the block is the saved baseline")
	var before: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	var entries := history.get_undo_count()

	check_true(history.begin_gesture(&"drag_block"), "the gesture opens")
	check_true(_drag(history, story_id, block_id, Rect2(0, 0, 8, 6)), "the drag moves the block")
	check_true(history.apply_intent(&"select_tool", {"tool_id": &"wall"}), "a tool switch is allowed mid-gesture")
	check_false(history.is_gesture_open(), "the tool switch cancels the gesture")
	var rolled_back: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(rolled_back, before, "the unfinished drag is rolled back")
	check_eq(history.get_undo_count(), entries, "the canceled gesture records nothing")
	check_eq(draft.get_tool_id(), &"wall", "the tool switch itself sticks")
	check_false(history.is_dirty(), "the canceled work is not dirty")


# --- undo / redo -------------------------------------------------------------


func test_undo_then_edit_truncates_redo() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 6, 4))
	check_true(history.mark_saved(), "the block is the saved baseline")

	check_true(_drag(history, story_id, block_id, Rect2(0, 0, 6, 5)), "the first edit records")
	check_true(_drag(history, story_id, block_id, Rect2(0, 0, 6, 6)), "the second edit records")
	check_true(history.undo(), "the second edit undoes")
	check_true(history.can_redo(), "undo leaves a redo")
	check_eq(history.get_redo_count(), 1, "one redo is ready")

	check_true(_drag(history, story_id, block_id, Rect2(0, 0, 6, 7)), "a new edit after undo records")
	check_false(history.can_redo(), "a new edit clears the redo branch")
	check_eq(history.get_redo_count(), 0, "the redo branch is truncated")
	check_true(history.undo(), "the new edit undoes")
	var state: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(state, Rect2(0, 0, 6, 5), "undo steps back to the state before the new edit")


func test_undo_redo_keeps_object_ids() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	history.apply_intent(&"add_block", {"story_id": story_id, "rect": Rect2(0, 0, 6, 4)})
	history.apply_intent(&"add_component", {
		"story_id": story_id, "kind": &"fence", "a": Vector2.ZERO, "b": Vector2(4, 0),
	})
	var block_id := StringName(draft.get_blocks(story_id)[0]["block_id"])
	var component_id := StringName(draft.get_components(story_id)[0]["component_id"])

	check_true(history.apply_intent(&"remove_block", {
		"story_id": story_id, "object_id": block_id,
	}), "the block is removed")
	check_eq(draft.get_blocks(story_id).size(), 0, "the block is gone")
	check_true(history.undo(), "the removal undoes")
	var blocks := draft.get_blocks(story_id)
	check_eq(blocks.size(), 1, "the block is back")
	check_eq(StringName(blocks[0]["block_id"]), block_id, "undo preserves the block id")
	var components := draft.get_components(story_id)
	check_eq(components.size(), 1, "the component is still there")
	check_eq(StringName(components[0]["component_id"]), component_id, "the component id is unchanged")
	check_true(history.redo(), "the removal redoes")
	check_eq(draft.get_blocks(story_id).size(), 0, "redo removes the block again")


func test_undo_and_redo_are_hud_intents() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 6, 4))
	check_true(history.mark_saved(), "the block is the saved baseline")
	check_true(_drag(history, story_id, block_id, Rect2(0, 0, 6, 6)), "the edit records")

	check_true(history.request_editor_action(&"undo", {}), "the DESIGN.md undo intent is accepted")
	var undone: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(undone, Rect2(0, 0, 6, 4), "the undo intent reverts the edit")
	check_true(history.can_redo(), "the undo intent leaves a redo")
	check_true(history.request_editor_action(&"redo", {}), "the DESIGN.md redo intent is accepted")
	var redone: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(redone, Rect2(0, 0, 6, 6), "the redo intent reapplies the edit")


func test_unbind_clears_a_pending_gesture() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	draft.add_block(story_id, Rect2(0, 0, 4, 4))
	check_true(history.apply_intent(&"set_property", {"property": "title", "value": "Skyline"}), "a title edit records")
	check_true(history.begin_gesture(&"drag"), "the gesture opens")

	history.unbind()
	check_false(history.is_gesture_open(), "unbind drops the pending gesture")
	check_false(history.is_dirty(), "an unbound history reports no document")
	check_true(history.get_editor_snapshot().is_empty(), "an unbound history has no snapshot")
	check_false(history.apply_intent(&"undo", {}), "an unbound history refuses actions")
	check_eq(history.get_draft(), null, "the draft is released")


func test_unbind_emits_dirty_changed() -> void:
	var session := _open_session()
	var history: ExteriorDraftHistory = session["history"]
	var events: Array[bool] = []
	history.dirty_changed.connect(func(dirty: bool) -> void: events.append(dirty))
	check_true(history.apply_intent(&"set_property", {
		"property": "title", "value": "Deck",
	}), "a title edit records")
	check_true(history.is_dirty(), "the edit dirties the draft")
	check_eq(events.size(), 1, "the edit emits one dirty change")
	check_eq(events[0], true, "the dirty change reports dirty")

	history.unbind()
	check_false(history.is_dirty(), "an unbound history reports clean")
	check_eq(events.size(), 2, "unbind announces the reset")
	if events.size() == 2:
		check_eq(events[1], false, "unbind emits dirty_changed(false)")


func test_undo_restores_a_removed_story_with_its_objects() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var first := draft.get_story_ids()[0]
	var second := StringName(draft.add_story(first))
	var block_id := draft.add_block(second, Rect2(0, 0, 4, 4))

	check_true(history.apply_intent(&"remove_story", {"story_id": second}), "the second story is removed")
	check_false(draft.has_story(second), "the removed story is gone")
	check_true(history.undo(), "the removal undoes")
	check_true(draft.has_story(second), "the removed story is back under its own id")
	check_eq(StringName(draft.get_blocks(second)[0]["block_id"]), block_id, "its object ids survive the round trip")
	check_eq(draft.get_story_index(second), 1, "it returns to its old position")
	check_eq(draft.get_story_count(), 2, "no extra story appeared")


# --- dirty baseline ----------------------------------------------------------


func test_title_save_resets_dirty_and_keeps_undo() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	check_false(history.is_dirty(), "a fresh draft is clean")

	check_true(history.apply_intent(&"set_property", {
		"property": "title", "value": "Harbour House",
	}), "the title is set")
	check_eq(draft.get_title(), "Harbour House", "the title changed")
	check_true(history.is_dirty(), "a new title dirties the draft")
	var entries := history.get_undo_count()
	check_eq(entries, 1, "the title edit is one undo entry")

	check_true(history.mark_saved(), "the save marks the title clean")
	check_false(history.is_dirty(), "the saved title is clean")
	check_eq(history.get_undo_count(), entries, "save keeps the undo stack")
	check_true(history.can_undo(), "save keeps undo available")

	check_true(history.undo(), "the title edit still undoes after a save")
	check_eq(draft.get_title(), "Untitled exterior", "undo returns the old title")
	check_true(history.is_dirty(), "undoing past the saved state is dirty again")
	check_true(history.redo(), "redo returns to the saved title")
	check_eq(draft.get_title(), "Harbour House", "the saved title is back")
	check_false(history.is_dirty(), "the saved state compares clean")

	check_true(history.begin_gesture(&"typing"), "a gesture opens")
	check_false(history.mark_saved(), "a save waits for the open gesture")
	check_true(history.cancel_gesture(), "the gesture cancels")
	check_false(history.is_dirty(), "the canceled gesture did not dirty the draft")


# --- stories -----------------------------------------------------------------


func test_story_ids_survive_reordering() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var first := draft.get_story_ids()[0]
	var second := StringName(draft.add_story(first))
	var third := StringName(draft.add_story(second))
	check_eq(draft.get_story_ids(), [first, second, third], "add_story inserts above its anchor")

	check_true(draft.move_story(first, 2), "a story moves")
	check_eq(draft.get_story_ids(), [second, third, first], "the order changed but the ids did not")
	check_eq(draft.get_story_index(first), 2, "the moved story reports its new index")
	check_true(draft.has_story(first), "the moved story is still the same story")

	check_true(draft.set_story_height(second, 3.0), "the second story grows")
	check_true(draft.set_story_height(third, 3.5), "the third story grows")
	check_true(draft.set_story_height(first, 2.5), "the moved story keeps its height")
	check_almost(draft.get_story_elevation(first), 6.5, 0.0001, "elevation follows the new order")
	check_almost(draft.get_height_total(), 9.0, 0.0001, "total height is unchanged by order")
	check_eq(draft.get_stories()[2]["label"], "Story 3", "labels follow the order")

	check_true(history.apply_intent(&"move_story", {"story_id": first, "index": 0}), "a move records")
	check_eq(draft.get_story_ids(), [first, second, third], "the intent reorders the stories")
	check_true(history.undo(), "the move undoes")
	check_eq(draft.get_story_ids(), [second, third, first], "undo restores the order with the same ids")


func test_duplicate_story_above_and_below() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 5, 3))
	var component_id := draft.add_component(story_id, &"fence", Vector2(0, 0), Vector2(5, 0))
	check_true(draft.set_story_height(story_id, 3.2), "the source story grows")

	var copy_above := StringName(draft.duplicate_story(story_id, true))
	check_false(String(copy_above).is_empty(), "duplicate above returns an id")
	check_ne(copy_above, story_id, "the duplicate has its own story id")
	check_eq(draft.get_story_ids()[0], story_id, "the source stays in place")
	check_eq(draft.get_story_ids()[1], copy_above, "above puts the copy after the source")

	var copy := draft.get_story(copy_above)
	check_almost(float(copy["height"]), 3.2, 0.0001, "the copy keeps the story height")
	var copy_blocks: Array = copy["blocks"]
	check_eq(copy_blocks.size(), 1, "the copy keeps its blocks")
	check_ne(StringName(copy_blocks[0]["block_id"]), block_id, "the duplicated block has a new id")
	check_eq(copy_blocks[0]["rect"], Rect2(0, 0, 5, 3), "the duplicated block keeps its geometry")
	var copy_components: Array = copy["components"]
	check_eq(copy_components.size(), 1, "the copy keeps its standalone components")
	check_ne(StringName(copy_components[0]["component_id"]), component_id, "the duplicated component has a new id")
	check_eq(copy_components[0]["kind"], &"fence", "the duplicated component keeps its kind")

	draft.set_block_rect(copy_above, StringName(copy_blocks[0]["block_id"]), Rect2(0, 0, 9, 9))
	check_eq(draft.get_blocks(story_id)[0]["rect"], Rect2(0, 0, 5, 3), "editing the copy leaves the source alone")

	var copy_below := StringName(draft.duplicate_story(story_id, false))
	check_eq(draft.get_story_ids()[0], copy_below, "below puts the copy before the source")
	check_eq(draft.get_story_count(), 3, "both duplicates are in place")
	check_ne(copy_below, copy_above, "each duplicate gets its own id")


func test_duplicate_story_remints_feature_ids() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var story_id := draft.get_story_ids()[0]
	var snapshot := draft.capture()
	var rows: Array[Dictionary] = snapshot.stories
	rows[0]["features"] = {
		"roofs": [{"id": &"roof_1", "kind": &"gable", "material": &"slate"}],
		"openings": [{"opening_id": &"opening_1", "kind": &"window", "sill": 0.9}],
		"finishes": [],
		"details": [{"id": &"detail_1", "kind": &"gutter"}],
	}
	Ids.reset()
	check_true(draft.restore(snapshot), "a story with reserved feature pieces restores")

	var copy_id := StringName(draft.duplicate_story(story_id, true))
	check_false(String(copy_id).is_empty(), "the story duplicates")
	var source_features := draft.get_story_features(story_id)
	var copy_features := draft.get_story_features(copy_id)
	var source_roof: Dictionary = (source_features["roofs"] as Array)[0]
	var copy_roof: Dictionary = (copy_features["roofs"] as Array)[0]
	check_ne(StringName(copy_roof["id"]), StringName(source_roof["id"]), "the duplicated roof gets a fresh id")
	check_eq(String(copy_roof["id"]).get_slice("_", 0), "roof", "the fresh roof id keeps its prefix")
	check_eq(copy_roof["kind"], &"gable", "the duplicated roof keeps its kind")
	var source_opening: Dictionary = (source_features["openings"] as Array)[0]
	var copy_opening: Dictionary = (copy_features["openings"] as Array)[0]
	check_ne(StringName(copy_opening["opening_id"]), StringName(source_opening["opening_id"]), "a nested opening id is re-minted")
	check_eq(StringName(source_opening["opening_id"]), &"opening_1", "the source keeps its own feature id")
	var source_detail: Dictionary = (source_features["details"] as Array)[0]
	var copy_detail: Dictionary = (copy_features["details"] as Array)[0]
	check_ne(StringName(copy_detail["id"]), StringName(source_detail["id"]), "every reserved bucket is copied")


func test_add_story_refuses_an_unknown_anchor() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var story_id := draft.get_story_ids()[0]
	var count := draft.get_story_count()
	check_eq(draft.add_story(&"story_missing"), &"", "an unknown anchor is refused directly")
	check_eq(draft.get_story_count(), count, "a refused add appends nothing")
	check_eq(draft.get_active_story_id(), story_id, "a refused add keeps the active story")

	var appended := draft.add_story()
	check_false(String(appended).is_empty(), "an empty anchor still appends")
	check_eq(draft.get_story_count(), count + 1, "the append added one story")
	check_eq(draft.get_story_ids()[count], appended, "the appended story lands last")


func test_twenty_story_limit_and_last_story() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var anchor := draft.get_story_ids()[0]
	for index in 19:
		anchor = draft.add_story(anchor)
		check_eq(draft.get_story_count(), index + 2, "story %d is added" % (index + 2))
	check_eq(draft.get_story_count(), 20, "twenty stories are allowed")
	var full_ids := draft.get_story_ids()
	check_eq(full_ids.size(), 20, "twenty ids are exposed")
	check_eq(draft.add_story(full_ids[0]), &"", "a 21st story is refused")
	check_eq(draft.duplicate_story(full_ids[0], true), &"", "duplicating at 20 is refused")
	check_eq(draft.get_story_count(), 20, "the limit holds")

	var entries := history.get_undo_count()
	check_false(history.apply_intent(&"add_story", {"above": full_ids[0]}), "the intent refuses a 21st story")
	check_eq(history.get_undo_count(), entries, "the refused add records nothing")

	var removed: Array[StringName] = []
	for index in 19:
		var victim := draft.get_story_ids()[0]
		removed.append(victim)
		check_true(draft.remove_story(victim), "removal %d succeeds" % (index + 1))
	check_eq(draft.get_story_count(), 1, "one story remains")
	check_false(draft.remove_story(draft.get_story_ids()[0]), "the last story cannot be removed")
	var survivor := draft.get_story_ids()[0]
	check_false(removed.has(survivor), "the survivor is not one of the removed ids")
	check_true(full_ids.has(survivor), "the survivor never changed id")


func test_object_caps_refuse_the_257th() -> void:
	Ids.restore(_ids_baseline)
	var draft := ExteriorDraft.new()
	var story_id := draft.get_story_ids()[0]
	var last_block: StringName = &""
	for index in ExteriorDraft.MAX_BLOCKS_PER_STORY:
		last_block = draft.add_block(story_id, Rect2(0, 0, 0.5, 0.5))
	check_false(String(last_block).is_empty(), "the 256th block is accepted")
	check_eq(draft.get_blocks(story_id).size(), ExteriorDraft.MAX_BLOCKS_PER_STORY, "the story holds the block cap")
	check_eq(draft.add_block(story_id, Rect2(0, 0, 0.5, 0.5)), &"", "the 257th block is refused")
	check_eq(draft.get_blocks(story_id).size(), ExteriorDraft.MAX_BLOCKS_PER_STORY, "the refused block is not stored")

	var overflow := draft.capture()
	var overflow_stories: Array[Dictionary] = overflow.stories
	var overflow_blocks: Array = overflow_stories[0]["blocks"]
	overflow_blocks.append({"block_id": &"block_overflow", "rect": Rect2(0, 0, 1, 1)})
	check_false(draft.restore(overflow), "a snapshot with one block too many is refused")

	var last_component: StringName = &""
	for index in ExteriorDraft.MAX_COMPONENTS_PER_STORY:
		last_component = draft.add_component(story_id, &"fence", Vector2(index, 0), Vector2(index + 1, 0))
	check_false(String(last_component).is_empty(), "the 256th component is accepted")
	check_eq(draft.get_components(story_id).size(), ExteriorDraft.MAX_COMPONENTS_PER_STORY, "the story holds the component cap")
	check_eq(draft.add_component(story_id, &"fence", Vector2(0, 0), Vector2(1, 0)), &"", "the 257th component is refused")
	check_eq(draft.get_components(story_id).size(), ExteriorDraft.MAX_COMPONENTS_PER_STORY, "the refused component is not stored")

	var overflow_components := draft.capture()
	var component_stories: Array[Dictionary] = overflow_components.stories
	var component_rows: Array = component_stories[0]["components"]
	component_rows.append({
		"component_id": &"comp_overflow", "kind": &"fence",
		"a": Vector2(0, 0), "b": Vector2(1, 0), "height": 1.8, "thickness": 0.08,
	})
	check_false(draft.restore(overflow_components), "a snapshot with one component too many is refused")

	var history := ExteriorDraftHistory.new(draft)
	var entries := history.get_undo_count()
	check_false(history.apply_intent(&"add_block", {
		"story_id": story_id, "rect": Rect2(0, 0, 0.5, 0.5),
	}), "the intent refuses the 257th block")
	check_eq(history.get_undo_count(), entries, "the refused block records nothing")


# --- snapshot boundary -------------------------------------------------------


func test_snapshot_is_value_data_only() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 6, 4))

	var story := draft.get_story(story_id)
	var block: Dictionary = story["blocks"][0]
	block["rect"] = Rect2(90, 90, 2, 2)
	var stored: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(stored, Rect2(0, 0, 6, 4), "the story view is a deep copy")

	var all := draft.get_stories()
	var all_block: Dictionary = all[0]["blocks"][0]
	all_block["rect"] = Rect2(70, 70, 2, 2)
	stored = draft.get_blocks(story_id)[0]["rect"]
	check_eq(stored, Rect2(0, 0, 6, 4), "get_stories is a deep copy")

	var snapshot := draft.capture()
	check_false(_contains_object({
		"title": snapshot.title, "stories": snapshot.stories, "features": snapshot.features,
	}), "a snapshot carries no Resource or Node")
	var copy := snapshot.copy()
	check_true(snapshot.matches(copy), "a copy matches its source")
	check_true(draft.restore(snapshot), "the snapshot restores")

	draft.set_block_rect(story_id, block_id, Rect2(0, 0, 9, 9))
	check_true(draft.restore(snapshot), "the same snapshot restores a second time")
	stored = draft.get_blocks(story_id)[0]["rect"]
	check_eq(stored, Rect2(0, 0, 6, 4), "later edits cannot mutate a stored snapshot")
	check_eq(draft.get_story_ids(), [story_id], "a restore keeps the story id")
	check_eq(StringName(draft.get_blocks(story_id)[0]["block_id"]), block_id, "a restore keeps the object id")


func test_restore_refuses_corrupt_snapshots() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	draft.add_story(draft.get_story_ids()[0])
	var good := draft.capture()
	var ids := draft.get_story_ids()

	var empty := ExteriorDraft.Snapshot.new()
	empty.title = "Corrupt"
	empty.features = draft.get_draft_features()
	check_false(draft.restore(empty), "an empty story list is refused")

	var duplicate := good.copy()
	var duplicate_stories: Array[Dictionary] = duplicate.stories
	duplicate_stories[1]["story_id"] = duplicate_stories[0]["story_id"]
	check_false(draft.restore(duplicate), "duplicate story ids are refused")

	var tall := good.copy()
	tall.stories[0]["height"] = 100.0
	check_false(draft.restore(tall), "an out-of-range height is refused")

	var tiny := good.copy()
	tiny.stories[0]["blocks"] = [{"block_id": &"block_bad", "rect": Rect2(0, 0, 0.01, 0.01)}]
	check_false(draft.restore(tiny), "a degenerate block is refused")

	var blank_title := good.copy()
	blank_title.title = "   "
	check_false(draft.restore(blank_title), "a blank title is refused")

	var nan_component := good.copy()
	nan_component.stories[0]["components"] = [{
		"component_id": &"comp_bad", "kind": &"wall", "a": Vector2.ZERO, "b": Vector2(2, 0),
		"height": NAN, "thickness": 0.2,
	}]
	check_false(draft.restore(nan_component), "a non-finite component height is refused")

	var thin_component := good.copy()
	thin_component.stories[0]["components"] = [{
		"component_id": &"comp_bad", "kind": &"wall", "a": Vector2.ZERO, "b": Vector2(2, 0),
		"height": 2.8, "thickness": -1.0,
	}]
	check_false(draft.restore(thin_component), "a negative thickness is refused")

	check_false(draft.restore(null), "a null snapshot is refused")
	check_eq(draft.get_story_ids(), ids, "the draft is unchanged after every refusal")
	check_true(draft.restore(good), "the good snapshot still restores")


# --- session state -----------------------------------------------------------


func test_selection_is_session_state() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 4, 4))
	check_true(history.mark_saved(), "the block is the saved baseline")
	var entries := history.get_undo_count()

	check_true(history.apply_intent(&"select_tab", {"tab_id": &"roofs"}), "the roof tab opens")
	check_true(history.apply_intent(&"select_tool", {"tool_id": &"roof_gable"}), "a later-wave tool id is accepted")
	check_true(history.apply_intent(&"select_story", {"story_id": story_id}), "the story selects")
	check_true(history.apply_intent(&"select_object", {
		"kind": &"block", "id": block_id, "story_id": story_id,
	}), "the block selects")
	check_eq(history.get_undo_count(), entries, "session intents never record")
	check_false(history.is_dirty(), "session intents never dirty the draft")

	var snapshot := history.get_editor_snapshot()
	check_eq(snapshot["tab_id"], &"roofs", "the tab is in the snapshot")
	check_eq(snapshot["tool_id"], &"roof_gable", "the tool is in the snapshot")
	check_eq(snapshot["story_id"], story_id, "the active story is in the snapshot")
	var selection: Dictionary = snapshot["selection"]
	check_eq(selection["kind"], &"block", "the selection kind is in the snapshot")
	check_eq(selection["id"], block_id, "the selection id is in the snapshot")
	check_eq(selection["story_id"], story_id, "the selection story is in the snapshot")

	check_true(history.apply_intent(&"select_tab", {"tab_id": &"structure"}), "the structure tab returns")
	check_eq(draft.get_selection(), selection, "a tab switch keeps the selection")
	check_eq(draft.get_active_story_id(), story_id, "a tab switch keeps the story")

	check_false(history.apply_intent(&"select_object", {
		"kind": &"block", "id": &"block_missing", "story_id": story_id,
	}), "a missing object cannot be selected")
	check_false(history.apply_intent(&"select_object", {
		"kind": &"parcel", "id": block_id,
	}), "an unknown selection kind is refused")

	check_true(history.apply_intent(&"remove_block", {
		"story_id": story_id, "object_id": block_id,
	}), "the selected block is removed")
	check_true(draft.get_selection().is_empty(), "removing the selected block clears the selection")
	check_true(history.undo(), "the removal undoes")
	check_true(draft.get_selection().is_empty(), "undo does not restore a stale selection")


# --- story height and object values -----------------------------------------


func test_story_height_clamp_and_wall_follow() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var story_id := draft.get_story_ids()[0]
	var wall := draft.add_component(story_id, &"wall", Vector2.ZERO, Vector2(4, 0))
	var fence := draft.add_component(story_id, &"fence", Vector2.ZERO, Vector2(0, 4))
	var half := draft.add_component(story_id, &"half_wall", Vector2.ZERO, Vector2(2, 2))
	check_almost(float(draft.get_component(story_id, wall)["height"]), 2.8, 0.0001, "a wall takes the story height")
	check_almost(float(draft.get_component(story_id, fence)["height"]), 1.8, 0.0001, "a fence keeps its height")
	check_almost(float(draft.get_component(story_id, half)["height"]), 1.1, 0.0001, "a half wall keeps its height")

	check_true(draft.set_story_height(story_id, 99.0), "a finite height is accepted")
	check_almost(float(draft.get_story(story_id)["height"]), 8.0, 0.0001, "the height clamps to 8 m")
	check_almost(float(draft.get_component(story_id, wall)["height"]), 8.0, 0.0001, "the full wall follows the story")
	check_almost(float(draft.get_component(story_id, fence)["height"]), 1.8, 0.0001, "the fence does not follow")

	check_true(draft.set_story_height(story_id, 1.0), "a small height is accepted and clamped")
	check_almost(float(draft.get_story(story_id)["height"]), 2.0, 0.0001, "the height clamps to 2 m")
	check_false(draft.set_story_height(story_id, NAN), "a non-finite height is refused")
	check_almost(float(draft.get_story(story_id)["height"]), 2.0, 0.0001, "a refused height changes nothing")


func test_restore_advances_id_counters() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 4, 4))
	var snapshot := draft.capture()

	Ids.reset()
	check_true(draft.restore(snapshot), "the snapshot restores after a counter reset")
	var new_block := draft.add_block(story_id, Rect2(10, 10, 2, 2))
	check_ne(new_block, block_id, "a restored block id is never minted again")
	var new_story := draft.add_story(story_id)
	check_ne(new_story, story_id, "a restored story id is never minted again")

	var ids := draft.get_story_ids()
	check_eq(ids.size(), 2, "both stories exist")
	check_ne(ids[0], ids[1], "story ids stay unique")
	var block_ids: Dictionary = {}
	for block in draft.get_blocks(story_id):
		var existing := StringName(block["block_id"])
		check_false(block_ids.has(existing), "block ids stay unique")
		block_ids[existing] = true
	check_eq(history.get_undo_count(), 0, "a restore records nothing")


func test_restore_normalizes_reserved_buckets() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var story_id := draft.get_story_ids()[0]
	var stripped := draft.capture().copy()
	stripped.features = {}
	var stripped_stories: Array[Dictionary] = stripped.stories
	stripped_stories[0]["features"] = {}

	check_true(draft.restore(stripped), "an older snapshot without buckets still restores")
	check_true(draft.get_draft_features().has("site"), "the draft site bucket is restored")
	var story_features := draft.get_story_features(story_id)
	for bucket in ExteriorDraft.STORY_FEATURE_IDS:
		check_true(story_features.has(String(bucket)), "the %s bucket is restored" % bucket)


func test_restore_trims_the_title() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	check_true(history.mark_saved(), "the opening draft is the saved baseline")

	var padded := draft.capture().copy()
	padded.title = "  Deck  "
	check_true(draft.restore(padded), "a padded title still restores")
	check_eq(draft.get_title(), "Deck", "restore trims the title")

	var entries := history.get_undo_count()
	check_true(history.apply_intent(&"set_property", {
		"property": "title", "value": "Deck",
	}), "setting the visible title is accepted")
	check_eq(history.get_undo_count(), entries, "setting the same title records nothing")
	check_eq(draft.get_title(), "Deck", "the title is unchanged")

	var max_title := "  %s  " % "T".repeat(ExteriorDraft.MAX_TITLE_LENGTH)
	var long_snapshot := draft.capture().copy()
	long_snapshot.title = max_title
	check_true(draft.restore(long_snapshot), "a padded title at the maximum length restores")
	check_eq(draft.get_title().length(), ExteriorDraft.MAX_TITLE_LENGTH, "the trimmed title is the maximum length")


func test_deep_copy_components_and_history_snapshots() -> void:
	var session := _open_session()
	var draft: ExteriorDraft = session["draft"]
	var history: ExteriorDraftHistory = session["history"]
	var story_id := draft.get_story_ids()[0]
	var block_id := draft.add_block(story_id, Rect2(0, 0, 6, 4))
	var component_id := draft.add_component(story_id, &"wall", Vector2.ZERO, Vector2(6, 0))
	check_true(history.mark_saved(), "the shell is the saved baseline")

	check_true(_drag(history, story_id, block_id, Rect2(0, 0, 8, 6)), "the block moves")
	check_true(history.undo(), "the move undoes")
	var component_view := draft.get_component(story_id, component_id)
	component_view["a"] = Vector2(50, 50)
	check_eq(draft.get_component(story_id, component_id)["a"], Vector2.ZERO, "a component view is a deep copy")

	check_true(history.redo(), "the move redoes")
	var moved: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(moved, Rect2(0, 0, 8, 6), "the redo entry kept its own snapshot")

	check_true(history.undo(), "the move undoes again")
	var hud_blocks := history.get_editor_snapshot()["stories"][0]["blocks"] as Array
	hud_blocks[0]["rect"] = Rect2(1, 1, 1, 1)
	var untouched: Rect2 = draft.get_blocks(story_id)[0]["rect"]
	check_eq(untouched, Rect2(0, 0, 6, 4), "the HUD snapshot is a deep copy")
