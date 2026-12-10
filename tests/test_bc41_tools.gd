extends "res://tests/TestCase.gd"
## BC4.1 — every exterior tool wired into the Studio dispatch.
##
## The suite drives BuildingStudio.StudioSession, the object the HUD binds and the
## view drives: selecting a tool from each of the six feature tabs, making one
## model change from each, refusing an invalid anchor and an oversized opening
## without a mutation, and reversing a floor-stack edit with one undo.
##
## Acceptance covered here: six tabs switch in one session with the story and the
## selection intact; Templates stays visible with an empty live catalog until
## BC6.1; each family writes one undo entry; an invalid press and an oversized
## opening are clean refusals; a linked stack moves together and undoes in one
## step; the CR-053 settings shape and the massing view are published.

var _ids_baseline: Dictionary = {}


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	return result


# --- fixtures ----------------------------------------------------------------


func _new_session(source: BuildingBlueprint = null) -> BuildingStudio.StudioSession:
	Ids.restore(_ids_baseline)
	return BuildingStudio.StudioSession.new(source)


func _draw_block(session: BuildingStudio.StudioSession, a: Vector2, b: Vector2) -> bool:
	session.tool.set_tool(&"block")
	if not session.tool.begin(a, {}):
		return false
	session.tool.update(b)
	return session.tool.end()


func _story(session: BuildingStudio.StudioSession) -> Dictionary:
	return session.draft.get_story(session.active_story_id())


## The stored rows of one feature bucket on the active story.
func _bucket(session: BuildingStudio.StudioSession, bucket: StringName) -> Array:
	return _story_bucket(session, session.active_story_id(), bucket)


## The stored rows of one bucket on a named story.
func _story_bucket(
	session: BuildingStudio.StudioSession, story_id: StringName, bucket: StringName
) -> Array:
	var story: Dictionary = session.draft.get_story(story_id)
	var features: Variant = story.get("features", {})
	if not (features is Dictionary):
		return []
	var rows: Variant = (features as Dictionary).get(String(bucket), [])
	return rows if rows is Array else []


func _heights(session: BuildingStudio.StudioSession) -> Array:
	var out: Array = []
	for row in session.draft.get_stories():
		out.append(float((row as Dictionary)["height"]))
	return out


func _linked_count(session: BuildingStudio.StudioSession) -> int:
	var count := 0
	for row in session.get_editor_snapshot()["stories"] as Array:
		if bool((row as Dictionary).get("linked", false)):
			count += 1
	return count


## The first detail descriptor that accepts a wall anchor on this story.
func _place_first_detail(session: BuildingStudio.StudioSession) -> StringName:
	for raw in ExteriorDetails.catalog_entries():
		var row: Dictionary = raw
		var detail_id := StringName(str(row.get("id", &"")))
		if String(detail_id).is_empty() or not session.select_tool(detail_id):
			continue
		if not session.begin_gesture(Vector2(3.0, 0.0), {}):
			continue
		if session.end_gesture():
			return detail_id
		session.cancel_gesture()
	return &""


## The first finish that paints the wall field slot.
func _wall_field_finish() -> StringName:
	for raw in FacadeCatalog.finishes():
		var row: Dictionary = raw
		var finish_id := StringName(str(row.get("id", &"")))
		if String(finish_id).is_empty():
			continue
		if FacadeCatalog.has_finish_slot(finish_id, &"wall_field"):
			return finish_id
	return &""


# --- helpers -----------------------------------------------------------------


## True when a `selection.actions` list carries this id.
func _has_action(actions: Array, action_id: StringName) -> bool:
	for raw in actions:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("id", &""))) == action_id:
			return true
	return false


## The first action id that starts with `prefix`, or &"". The remove action
## carries its opening id after the colon.
func _action_starting(actions: Array, prefix: String) -> StringName:
	for raw in actions:
		if not (raw is Dictionary):
			continue
		var action_id := str((raw as Dictionary).get("id", ""))
		if action_id.begins_with(prefix):
			return StringName(action_id)
	return &""


# --- tabs and context --------------------------------------------------------


func test_six_feature_tabs_switch_without_losing_story_or_selection() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(12, 8)), "the shell block is drawn")
	var story_id := session.active_story_id()
	var block_id := StringName(session.draft.get_blocks(story_id)[0]["block_id"])
	session.draft.select_object(&"block", block_id, story_id)

	var catalog := StudioFeatureTools.catalog()
	var tabs: Array[StringName] = [
		&"structure", &"roofs", &"openings", &"finishes", &"details", &"site",
	]
	for tab in tabs:
		var rows: Array = catalog[tab]
		check_true(rows.size() > 0, "the %s tab publishes Wave 3 rows" % tab)
		var tool_id := StringName(str((rows[0] as Dictionary).get("id", &"")))
		check_true(session.select_tool(tool_id), "%s selects from the %s tab" % [tool_id, tab])
		check_eq(StudioFeatureTools.tab_for_tool(tool_id), tab, "%s belongs to %s" % [tool_id, tab])
		check_eq(session.draft.get_tab_id(), tab, "%s switches to the %s tab" % [tool_id, tab])
		check_eq(session.active_story_id(), story_id, "the story survives the %s tab" % tab)
		check_eq(session.selected_object_id(), block_id, "the selection survives the %s tab" % tab)
		check_eq(StringName(session.draft.get_tool_id()), tool_id, "the draft records %s" % tool_id)
		check_eq(session.tool_owner(), &"feature", "%s is a feature tool" % tool_id)
		check_false(session.is_gesture_active(), "switching to %s leaves no stroke" % tab)

	# The structure tools still belong to the structure tool.
	check_true(session.select_tool(StudioStructureTool.TOOL_BLOCK), "Block selects again")
	check_eq(session.tool_owner(), &"structure", "Block is a structure tool")
	check_eq(session.draft.get_tool_id(), StudioStructureTool.TOOL_BLOCK, "the draft records Block")

	# Templates stays a visible tab with an honest empty catalog until BC6.1.
	check_true(session.request_editor_action(&"select_tab", {"tab_id": &"templates"}), "Templates selects")
	check_eq(session.draft.get_tab_id(), &"templates", "the Templates tab is visible")
	check_eq((catalog[&"templates"] as Array).size(), 0, "Templates publishes no live rows yet")
	check_false(session.request_editor_action(&"select_tab", {"tab_id": &"missing"}), "an unknown tab is refused")

	var snapshot := session.get_editor_snapshot()
	var feature_catalog: Dictionary = snapshot["feature_catalog"]
	check_true(feature_catalog.has(&"templates"), "the snapshot publishes the Templates tab")
	# The snapshot's `catalog` is the combined HUD catalog. The static BC2.1
	# `catalog()` keeps its pinned five-row shape for older callers.
	var structure_rows := CreatorCatalog.entries_for(snapshot["catalog"], &"structure")
	check_eq(structure_rows.size(), 5 + (feature_catalog[&"structure"] as Array).size(),
		"the snapshot merges the Wave 3 structure rows after the five BC2.1 rows")
	check_eq(structure_rows[0]["id"], &"block", "the BC2.1 Block row stays first")
	check_eq(CreatorCatalog.entries_for(snapshot["catalog"], &"roofs").size(),
		(feature_catalog[&"roofs"] as Array).size(), "the snapshot fills the Roofs tab")
	check_eq((BuildingStudio.StudioSession.catalog()[&"roofs"] as Array).size(), 0,
		"the static BC2.1 catalog keeps its empty roofs tab")


func test_one_model_change_from_each_tab_records_one_undo_entry() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(12, 8)), "the shell block is drawn")
	check_true(session.set_lot(&"lot_200x250"), "a lot big enough for site items is selected")

	# Structure: a curved wall.
	check_true(session.select_tool(MassingCatalog.TOOL_ARC), "the arc tool selects")
	var entries := session.history.get_undo_count()
	check_true(session.begin_gesture(Vector2(14, 0), {}), "the arc gesture opens")
	session.update_gesture(Vector2(20, 0))
	check_true(session.end_gesture(), "the arc commits")
	check_eq(session.history.get_undo_count(), entries + 1, "one curve is one undo entry")
	check_eq((session.features.plan()[MassingPlan.BUCKET_CURVES] as Array).size(), 1, "the curve is in the plan")
	check_eq(_bucket(session, &"curves").size(), 0, "a curve is plan data, not a story bucket")

	# Roofs: a flat piece over the block.
	check_true(session.select_tool(RoofProfileCatalog.PROFILE_FLAT), "the flat profile selects")
	entries = session.history.get_undo_count()
	check_true(session.begin_gesture(Vector2(0, 0), {}), "the roof gesture opens")
	session.update_gesture(Vector2(12, 8))
	check_true(session.end_gesture(), "the roof commits")
	check_eq(session.history.get_undo_count(), entries + 1, "one roof is one undo entry")
	check_eq(_bucket(session, &"roofs").size(), 1, "the roof row is stored")
	check_eq(str((_bucket(session, &"roofs")[0] as Dictionary).get("profile", "")), "flat", "the profile is stored")

	# Openings: the first catalog kind on the south wall.
	var opening_id := StringName(str((FacadeCatalog.kinds()[0] as Dictionary)["id"]))
	check_true(session.select_tool(opening_id), "the opening tool selects")
	entries = session.history.get_undo_count()
	check_true(session.begin_gesture(Vector2(6, 0), {}), "the opening gesture opens on the wall face")
	check_true(session.end_gesture(), "the opening commits")
	check_eq(session.history.get_undo_count(), entries + 1, "one opening is one undo entry")
	check_eq(_bucket(session, &"openings").size(), 1, "the opening row is stored")

	# Finishes: a paint row on the wall field slot.
	var finish_id := _wall_field_finish()
	check_false(String(finish_id).is_empty(), "the catalog publishes a wall field finish")
	if not String(finish_id).is_empty():
		check_true(session.select_tool(finish_id), "the finish selects")
		entries = session.history.get_undo_count()
		check_true(session.begin_gesture(Vector2(6, 0), {}), "the paint gesture opens")
		check_true(session.end_gesture(), "the paint commits")
		check_eq(session.history.get_undo_count(), entries + 1, "one paint is one undo entry")
		check_eq(_bucket(session, &"finishes").size(), 1, "the paint row is stored")

	# Exterior details: the first descriptor the wall accepts.
	entries = session.history.get_undo_count()
	var placed_detail := _place_first_detail(session)
	check_false(String(placed_detail).is_empty(), "a detail commits on the wall")
	if not String(placed_detail).is_empty():
		check_eq(session.history.get_undo_count(), entries + 1, "one detail is one undo entry")
		check_eq(_bucket(session, &"details").size(), 1, "the detail row is stored")

	# Site: a driveway away from the shell.
	var site_row: Dictionary = SiteCatalog.catalog_rows()[0]
	check_true(session.select_tool(StringName(str(site_row["id"]))), "the first site kind selects")
	entries = session.history.get_undo_count()
	check_true(session.begin_gesture(Vector2(20, 20), {}), "the site gesture opens")
	session.update_gesture(Vector2(26, 26))
	check_true(session.end_gesture(), "the site item commits")
	check_eq(session.history.get_undo_count(), entries + 1, "one site item is one undo entry")
	check_eq((session.draft.get_draft_features().get(&"site", []) as Array).size(), 1, "the site item is stored")

	# Every change is reversible, one step at a time.
	var total := session.history.get_undo_count()
	check_true(total >= 5, "every family wrote at least one entry")
	check_true(session.history.undo(), "the site item undoes")
	check_eq((session.draft.get_draft_features().get(&"site", []) as Array).size(), 0, "the undo removes it")
	check_eq(session.history.get_undo_count(), total - 1, "one undo removes one edit")


# --- refusals ----------------------------------------------------------------


func test_an_invalid_anchor_and_an_oversized_opening_are_refused_cleanly() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(12, 8)), "the shell block is drawn")
	var opening_id := StringName(str((FacadeCatalog.kinds()[0] as Dictionary)["id"]))
	check_true(session.select_tool(opening_id), "the opening tool selects")
	var entries := session.history.get_undo_count()

	# A press with no wall face under it is refused before any mutation.
	check_false(session.begin_gesture(Vector2(40, 40), {}), "a press away from a wall is refused")
	check_true(session.features.get_refusal().contains("wall"), "the refusal names the wall face")
	check_false(session.is_gesture_active(), "the refused press leaves no stroke")
	check_eq(_bucket(session, &"openings").size(), 0, "no opening is stored")
	check_eq(session.history.get_undo_count(), entries, "the refusal records nothing")

	# A real face: the first opening fits, and a second one over it is refused.
	check_true(session.begin_gesture(Vector2(6, 0), {}), "the gesture opens on the wall face")
	check_true(session.end_gesture(), "the first opening commits")
	check_eq(_bucket(session, &"openings").size(), 1, "the first opening is stored")
	entries = session.history.get_undo_count()
	check_true(session.begin_gesture(Vector2(6, 0), {}), "a second gesture opens on the same face")
	check_false(session.end_gesture(), "an overlapping opening is refused on release")
	check_true(session.features.get_refusal().length() > 0, "the refusal carries a reason")
	check_eq(_bucket(session, &"openings").size(), 1, "the refused opening is not stored")
	check_eq(session.history.get_undo_count(), entries, "the refused opening records nothing")
	check_false(session.is_gesture_active(), "the refused release closes the stroke")

	# A control with no active feature tool cannot be set by a stray intent.
	check_false(session.request_editor_action(&"set_property", {"property": &"pitch", "value": 20.0}), "a roof control is refused on an opening tool")
	check_false(session.request_editor_action(&"feature_action", {"op": &"not_an_op"}), "an unknown feature action is refused")


# --- stacks ------------------------------------------------------------------


func test_a_floor_stack_edit_reverses_in_one_undo() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "the ground story has a block")
	check_true(session.duplicate_story(), "a second story is added")
	check_true(session.duplicate_story(), "a third story is added")
	check_eq(session.draft.get_story_count(), 3, "three stories are open")

	var bottom := StringName(session.draft.get_stories()[0]["story_id"])
	var entries := session.history.get_undo_count()
	if _linked_count(session) < 3:
		check_true(session.request_editor_action(&"feature_action", {
			"op": &"link_stack", "story_id": bottom, "count": 3,
		}), "three stories link")
		check_eq(session.history.get_undo_count(), entries + 1, "the link is one undo entry")
		check_eq(_linked_count(session), 3, "three rows report the stack")
		entries = session.history.get_undo_count()

	var before := _heights(session)
	check_true(session.set_story_height(4.0), "the linked height changes once")
	check_eq(session.history.get_undo_count(), entries + 1, "the stack height is one undo entry")
	var changed := 0
	for row in session.draft.get_stories():
		if is_equal_approx(float((row as Dictionary)["height"]), 4.0):
			changed += 1
	check_eq(changed, 3, "the whole stack moved together")

	check_true(session.history.undo(), "the stack height undoes")
	check_eq(_heights(session), before, "one undo restores every height")
	check_true(session.history.undo(), "the link undoes")
	check_eq(_linked_count(session), 0, "the stack is unlinked again")

	# A pad and its access are single intents too; an orphaned access is refused.
	check_true(session.select_tool(MassingCatalog.TOOL_PLATFORM), "the split-level tool selects")
	var pads := session.history.get_undo_count()
	check_true(session.begin_gesture(Vector2(10, 0), {}), "the pad gesture opens")
	session.update_gesture(Vector2(16, 6))
	check_true(session.end_gesture(), "the pad commits")
	check_eq(session.history.get_undo_count(), pads + 1, "one pad is one undo entry")
	var pads_in_plan := (session.features.plan()[MassingPlan.BUCKET_PLATFORMS] as Array).size()
	check_eq(pads_in_plan, 1, "the pad is in the plan")
	check_true(session.history.undo(), "the pad undoes")
	check_eq((session.features.plan()[MassingPlan.BUCKET_PLATFORMS] as Array).size(), 0, "the pad is gone")
	check_eq(session.history.get_undo_count(), pads, "one undo removes the pad")


# --- context and settings ----------------------------------------------------


func test_a_refused_roof_profile_offers_alternatives_in_context() -> void:
	# A concave outline with one slanted edge: a splitting profile refuses it and
	# names the profiles that keep the outline exact.
	var slanted := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 4),
		Vector2(6, 5), Vector2(6, 7), Vector2(0, 7),
	])
	var alternatives: Array = []
	for profile in [
		RoofProfileCatalog.PROFILE_HIP, RoofProfileCatalog.PROFILE_GABLE,
		RoofProfileCatalog.PROFILE_DUTCH, RoofProfileCatalog.PROFILE_MANSARD,
		RoofProfileCatalog.PROFILE_GAMBREL,
	]:
		var planned := RoofPiecePlanner.plan({
			"profile": profile,
			"outline": slanted,
			"base_y": 3.0,
			"handles": RoofProfileCatalog.default_handles(profile),
			"slots": {},
		})
		if bool(planned.get("ok", true)):
			continue
		for raw in planned.get("issues", []) as Array:
			var issue: Dictionary = raw
			if StringName(str(issue.get("severity", &""))) != &"blocking":
				continue
			if not (issue.get("alternatives", []) as Array).is_empty():
				alternatives = issue["alternatives"]
				break
		if not alternatives.is_empty():
			break
	check_true(alternatives.size() > 0, "a slanted concave outline is refused with alternatives")
	if alternatives.is_empty():
		return

	var row := StudioFeatureTools.roof_context_row({
		"severity": &"blocking",
		"reason": "A slanted outline needs a rectilinear footprint.",
		"alternatives": alternatives,
	})
	check_eq(row["label"], "Roof profile", "the row is the roof profile row")
	check_eq(StringName(str(row["action"])), StudioFeatureTools.OP_SET_ROOF_PROFILE, "the row offers the profile action")
	check_true(str(row["value"]).contains("Try"), "the row text names the alternatives")
	check_eq(StringName(str((row["payload"] as Dictionary).get("profile", &""))), StringName(str(alternatives[0])), "the action carries the first alternative")

	# A session with no detached opening shows no recovery row and refuses the pass.
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "the shell block is drawn")
	var labels: Array[String] = []
	for raw in session.feature_context_rows():
		labels.append(str((raw as Dictionary).get("label", "")))
	check_false(labels.has("Anchors"), "a healthy story shows no anchor row")
	check_false(session.request_editor_action(&"feature_action", {"op": &"recover_anchors"}), "the recovery pass refuses a healthy story")
	check_false(session.features.get_refusal().is_empty(), "the refusal carries the reason")


func test_the_snapshot_catalog_merges_every_usable_descriptor() -> void:
	var session := _new_session()
	var snapshot := session.get_editor_snapshot()
	var catalog: Dictionary = snapshot["catalog"]
	var feature: Dictionary = snapshot["feature_catalog"]
	for raw_tab in feature.keys():
		var tab_id := StringName(str(raw_tab))
		var merged := CreatorCatalog.entries_for(catalog, tab_id)
		var expected: Array[Dictionary] = CreatorCatalog.normalize(feature[raw_tab])
		var base := 5 if tab_id == &"structure" else 0
		check_eq(merged.size(), expected.size() + base,
			"%s carries the base rows plus every feature row" % tab_id)
		for row in expected:
			var found := 0
			for merged_row in merged:
				if StringName(str(merged_row.get("id", &""))) == StringName(str(row.get("id", &""))):
					found += 1
			check_eq(found, 1, "%s appears once in the %s tab" % [row.get("id", &""), tab_id])
	check_true(CreatorCatalog.has_any_entries(catalog), "the HUD sees a populated catalog")
	check_eq((BuildingStudio.StudioSession.catalog()[&"openings"] as Array).size(), 0,
		"the static BC2.1 catalog keeps its honest empty tabs")


func test_a_swatch_and_scope_stamp_the_row_they_paint() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(12, 8)), "the shell block is drawn")
	var first := _wall_field_finish()
	check_false(String(first).is_empty(), "the catalog publishes a wall field finish")
	var second := &""
	for raw in FacadeCatalog.finishes():
		var row: Dictionary = raw
		var finish_id := StringName(str(row.get("id", &"")))
		if finish_id != first and FacadeCatalog.has_finish_slot(finish_id, &"wall_field"):
			second = finish_id
			break
	check_false(String(second).is_empty(), "a second wall field finish exists")
	if String(second).is_empty():
		return

	# A swatch click is the HUD's `set_property finish`; it must arm the finish
	# and land in the active tool's control values, not be refused.
	check_true(session.request_editor_action(&"set_property", {
		"property": &"finish", "value": second,
	}), "the swatch intent is accepted")
	check_eq(StringName(session.draft.get_tool_id()), second, "the swatch arms its finish")
	check_eq(session.draft.get_tab_id(), &"finishes", "the swatch selects the Finishes tab")
	check_eq(StringName(str((session.features.get_control_values()).get(&"finish", &""))),
		second, "the chosen finish is the tool's control value")
	check_true(session.request_editor_action(&"set_property", {
		"property": &"paint_scope", "value": &"perimeter",
	}), "the scope chip intent is accepted")
	check_eq(StringName(str(session.features.get_control_values().get(&"paint_scope", &""))),
		&"perimeter", "the scope chip is the tool's scope value")

	var entries := session.history.get_undo_count()
	check_true(session.begin_gesture(Vector2(6, 0), {}), "the paint gesture opens on the wall face")
	check_true(session.end_gesture(), "the paint commits")
	check_eq(session.history.get_undo_count(), entries + 1, "one paint is one undo entry")
	var rows := _bucket(session, &"finishes")
	check_eq(rows.size(), 1, "one paint row is stored")
	if not rows.is_empty():
		var row: Dictionary = rows[0]
		check_eq(str(row.get("finish_id", "")), String(second), "the stamp is the chosen swatch")
		check_eq(str(row.get("scope", "")), "perimeter", "the stamp is the chosen scope")
	check_true(session.history.undo(), "the paint undoes")
	check_eq(_bucket(session, &"finishes").size(), 0, "one undo removes the stamp")

	# A swatch change after the scope chip must keep the chosen scope, or the
	# highlighted chip and the actual stamp disagree.
	check_true(session.request_editor_action(&"set_property", {
		"property": &"finish", "value": first,
	}), "a second swatch is accepted")
	check_eq(StringName(str(session.features.get_control_values().get(&"finish", &""))),
		first, "the second swatch is armed")
	check_eq(StringName(str(session.features.get_control_values().get(&"paint_scope", &""))),
		&"perimeter", "the second swatch keeps the chosen scope")
	entries = session.history.get_undo_count()
	check_true(session.begin_gesture(Vector2(6, 0), {}), "the second paint gesture opens")
	check_true(session.end_gesture(), "the second paint commits")
	check_eq(session.history.get_undo_count(), entries + 1, "the second paint is one undo entry")
	rows = _bucket(session, &"finishes")
	check_eq(rows.size(), 1, "the second paint stores one row")
	if not rows.is_empty():
		var row: Dictionary = rows[0]
		check_eq(str(row.get("finish_id", "")), String(first), "the second stamp uses its swatch")
		check_eq(str(row.get("scope", "")), "perimeter", "the second stamp keeps its scope")


func test_a_split_wall_reports_its_detached_opening_and_both_actions() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(12, 4)), "the shell block is drawn")
	var opening_id := StringName(str((FacadeCatalog.kinds()[0] as Dictionary)["id"]))
	check_true(session.select_tool(opening_id), "the opening tool selects")
	check_true(session.begin_gesture(Vector2(6, 0), {}), "the opening gesture opens on the wall")
	check_true(session.end_gesture(), "the opening commits")
	check_eq(_bucket(session, &"openings").size(), 1, "the opening row is stored")

	# The BC3.2 detached fixture: a block crossing the wall splits the anchor.
	var story_id := session.active_story_id()
	var crossing := session.draft.add_block(story_id, Rect2(4, -1, 4, 2))
	check_false(String(crossing).is_empty(), "the crossing block is added")
	session.draft.select_object(&"block", crossing, story_id)
	var detached := session.features.detached_openings()
	check_eq(detached.size(), 1, "the evaluated assembly reports the split anchor")
	if detached.is_empty():
		return

	var snapshot := session.get_editor_snapshot()
	var selection: Dictionary = snapshot["selection"]
	check_true(bool(selection.get("anchor_blocked", false)), "the selection is flagged as blocked")
	check_false(str(selection.get("anchor_reason", "")).strip_edges().is_empty(),
		"the blocked anchor carries its reason")
	var actions: Array = selection.get("actions", [])
	check_true(_has_action(actions, &"reattach_anchor"), "the selection offers a reattach")
	var remove_id := _action_starting(actions, "remove_anchor:")
	check_false(String(remove_id).is_empty(), "the selection offers a remove for its opening")

	# The feature context reports the same evaluated opening and both intents.
	var context: Array[Dictionary] = session.feature_context_rows()
	var labels: Array[String] = []
	var context_actions: Array[StringName] = []
	for raw in context:
		var row: Dictionary = raw
		labels.append(str(row.get("label", "")))
		if row.has("action"):
			context_actions.append(StringName(str(row["action"])))
	check_true(labels.has("Anchors"), "the context names the anchor problem")
	check_true(context_actions.has(StudioFeatureTools.OP_RECOVER_ANCHORS),
		"the context offers the recovery pass")
	check_true(context_actions.has(StudioFeatureTools.OP_REMOVE_OPENING),
		"the context offers a remove for the opening")

	# Reattach is one undo entry even when the split anchor cannot be refitted.
	var entries := session.history.get_undo_count()
	check_true(session.request_editor_action(&"selection_action", {
		"action_id": &"reattach_anchor", "target_kind": &"block", "target_id": crossing,
	}), "the selection action reattaches")
	check_eq(session.history.get_undo_count(), entries + 1, "the reattach pass is one undo entry")
	check_true(session.history.undo(), "the reattach pass undoes")

	# Remove is the other outcome DESIGN.md promises; it is one undo entry and
	# takes the opening id from the action, not from the selected block.
	entries = session.history.get_undo_count()
	check_true(session.request_editor_action(&"selection_action", {
		"action_id": remove_id, "target_kind": &"block", "target_id": crossing,
		"story_id": story_id,
	}), "the selection action removes the opening")
	check_eq(_bucket(session, &"openings").size(), 0, "the opening is gone")
	check_eq(session.history.get_undo_count(), entries + 1, "one remove is one undo entry")
	check_true(session.history.undo(), "the remove undoes")
	check_eq(_bucket(session, &"openings").size(), 1, "undo restores the opening")

	check_true(session.request_editor_action(&"feature_action", {
		"op": StudioFeatureTools.OP_REMOVE_OPENING,
		"opening_id": StringName(str(detached[0].get("opening_id", &""))),
	}), "the feature action removes an opening too")


## A recovery action belongs to the story named by the selection. The active
## story and the cached gesture story can differ (story switch, reopened draft),
## and a stale cache must never read one story and write another.
func test_recovery_actions_target_the_selected_story_not_the_active_one() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(12, 4)), "the first story has a block")
	var opening_id := StringName(str((FacadeCatalog.kinds()[0] as Dictionary)["id"]))
	check_true(session.select_tool(opening_id), "the opening tool selects")
	check_true(session.begin_gesture(Vector2(6, 0), {}), "the opening gesture opens on the first story")
	check_true(session.end_gesture(), "the opening commits on the first story")
	var first := session.active_story_id()
	var crossing := session.draft.add_block(first, Rect2(4, -1, 4, 2))
	check_false(String(crossing).is_empty(), "the crossing block splits the anchor")
	var detached := session.features.detached_openings()
	check_eq(detached.size(), 1, "the first story has one detached opening")
	if detached.is_empty():
		return
	var remove_id := StringName("remove_anchor:%s" % str(detached[0].get("opening_id", &"")))

	# A second story becomes active; the gesture cache still names the first.
	check_true(session.add_floor(), "a second story is added")
	var second := session.active_story_id()
	check_true(second != first, "the second story is active")
	check_eq(_story_bucket(session, first, &"openings").size(), 1,
		"the first story still holds its opening")
	check_eq(_story_bucket(session, second, &"openings").size(), 0,
		"the second story has no opening")

	var entries := session.history.get_undo_count()
	check_true(session.request_editor_action(&"selection_action", {
		"action_id": remove_id, "target_kind": &"block", "target_id": crossing,
		"story_id": first,
	}), "the action removes the selected story's opening while another is active")
	check_eq(session.active_story_id(), second, "the removal leaves the active story alone")
	check_eq(_story_bucket(session, first, &"openings").size(), 0,
		"the first story's opening is gone")
	check_eq(_story_bucket(session, second, &"openings").size(), 0,
		"the second story is untouched")
	check_eq(session.history.get_undo_count(), entries + 1, "one removal is one undo entry")
	check_true(session.history.undo(), "the removal undoes")
	check_eq(_story_bucket(session, first, &"openings").size(), 1,
		"undo restores the first story's opening")


func test_the_strip_state_reports_blocked_and_warning_instead_of_ready() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(12, 8)), "the shell block is drawn")
	var snapshot := session.get_editor_snapshot()
	var state: Dictionary = snapshot["tool_state"]
	check_eq(StringName(str(state.get("status", &""))), &"ready", "a closed structure tool is ready")

	# D4: a detail tool on a story with no wall face is blocked before a press.
	var detail_id := StringName(str((ExteriorDetails.catalog_entries()[0] as Dictionary)["id"]))
	var bare := _new_session()
	check_true(bare.select_tool(detail_id), "the first detail tool selects")
	var bare_snapshot := bare.get_editor_snapshot()
	var bare_state: Dictionary = bare_snapshot["tool_state"]
	check_eq(StringName(str(bare_state.get("status", &""))), &"blocked",
		"a detail tool with no wall face is blocked")
	check_true(str(bare_state.get("reason", "")).contains("wall"), "the state names the missing face")
	check_false(str(bare_snapshot["tool_hint"]).is_empty(), "the snapshot publishes a dynamic hint")

	# A refused press is blocked, never the default "Ready".
	var shell := _new_session()
	check_true(_draw_block(shell, Vector2(0, 0), Vector2(12, 4)), "the shell block is drawn")
	check_true(shell.select_tool(detail_id), "the detail tool selects on a shell")
	check_false(shell.begin_gesture(Vector2(40, 40), {}), "a press away from a wall is refused")
	snapshot = shell.get_editor_snapshot()
	state = snapshot["tool_state"]
	check_eq(StringName(str(state.get("status", &""))), &"blocked",
		"the refused feature tool reports blocked")
	check_eq(str(state.get("reason", "")), shell.features.get_refusal(),
		"the state line is the refusal reason")

	# A blocking issue in the draft is a warning, never the default "Ready".
	var warning := _new_session()
	check_true(_draw_block(warning, Vector2(0, 0), Vector2(6, 4)), "the warning shell block is drawn")
	check_true(warning.add_floor(), "a second, empty story is added")
	var warning_state: Dictionary = warning.get_editor_snapshot()["tool_state"]
	check_eq(StringName(str(warning_state.get("status", &""))), &"warning",
		"a blocking issue is a warning, not Ready")
	check_false(str(warning_state.get("reason", "")).is_empty(), "the warning names the issue")


func test_the_district_camera_does_not_pan_behind_an_open_studio() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var previous_state := GameState.play_state
	GameState.play_state = GameState.PlayState.PLAYING
	var sub := SubViewport.new()
	sub.size = Vector2i(640, 360)
	root.add_child(sub)
	var camera := RTSCamera3D.new()
	camera.edge_pan_enabled = false
	sub.add_child(camera)
	camera.set_view(Vector3.ZERO, 0.0, 60.0, 100.0)
	var before := camera.get_focus()

	# The Studio covers the district and BuildingRoot disables the world
	# viewport's input. WASD must not pan the camera behind it.
	sub.gui_disable_input = true
	Input.action_press(&"camera_pan_forward")
	for frame in 14:
		camera._process(0.1)
	Input.action_release(&"camera_pan_forward")
	check_true(camera.get_focus().is_equal_approx(before),
		"the district camera ignores WASD while the Studio blocks its viewport")

	# Clearing the flag on close restores the district key map with no camera
	# state saved by the Studio.
	sub.gui_disable_input = false
	Input.action_press(&"camera_pan_forward")
	for frame in 14:
		camera._process(0.1)
	Input.action_release(&"camera_pan_forward")
	check_true(not camera.get_focus().is_equal_approx(before),
		"clearing the block restores panning for the district")
	camera.free()
	sub.free()
	GameState.play_state = previous_state


func test_the_whole_legacy_column_joins_the_fallback_chrome() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var packed := load("res://systems/building_editor/BuildingStudio.tscn") as PackedScene
	check_true(packed != null, "the Studio scene loads")
	if packed == null:
		return
	var studio := packed.instantiate() as BuildingStudio
	check_true(studio != null, "the Studio instantiates")
	if studio == null:
		return
	root.add_child(studio)
	var panel := studio.get_node_or_null("Panel") as Control
	check_true(panel != null, "the legacy settings column exists")
	if panel != null:
		check_true(panel.visible, "the fallback column is visible while no HUD is bound")
		studio._set_chrome_visible(false)
		check_false(panel.visible, "the bound-HUD path hides the whole legacy column")
		studio._set_chrome_visible(true)
		check_true(panel.visible, "the legacy entry path restores the whole column")
	studio.free()


func test_the_settings_shape_and_massing_view_are_published() -> void:
	var session := _new_session()
	var snapshot := session.get_editor_snapshot()
	var settings: Dictionary = snapshot["settings"]
	var required := [
		"roof", "roof_type", "facade", "wall_thickness", "lot_id", "use_tag",
		"snap_step", "level_step", "units", "money_unit", "tabs", "facades",
		"roof_profiles", "lots", "snap_steps", "controls", "feature_catalog",
	]
	for key in required:
		check_true(settings.has(key), "settings publishes %s" % key)
	check_eq((settings["tabs"] as Array).size(), ExteriorDraft.TAB_IDS.size(), "every tab is published")
	check_eq(String(settings["money_unit"]), "cents", "money is integer cents")
	check_eq(String(settings["units"]), "m", "dimensions are metres")
	check_almost(float(settings["level_step"]), StudioFeatureTools.LEVEL_STEP, 0.0001, "the split-level step is 0.2 m")
	check_eq((settings["snap_steps"] as Array).size(), StudioStructureTool.SNAP_STEPS.size(), "the snap steps are published")
	check_eq((settings["roof_profiles"] as Array).size(), RoofProfileCatalog.PROFILE_IDS.size(), "every roof profile is published")
	check_eq(StringName(str(settings["facade"])), session.facade, "the settings facade is the session facade")
	check_eq((settings["feature_catalog"] as Dictionary).size(), 7, "the feature catalog carries seven tabs")

	var massing: Dictionary = snapshot["massing"]
	for key in ["stacks", "levels", "platforms", "access", "quantities", "massing_cents"]:
		check_true(massing.has(key), "the massing view publishes %s" % key)
	check_eq((massing["levels"] as Array).size(), 1, "one level is published for a blank story")
	check_eq(int(massing["massing_cents"]), 0, "a blank massing costs nothing")
	check_false(bool(snapshot["legacy_locked"]), "the legacy keys are untouched")
	check_true((snapshot["stories"] as Array)[0].has("stack_size"), "a story row reports its stack size")
	check_eq(session.request_editor_action(&"feature_action", {
		"op": &"set_story_height", "height": 3.5,
	}), true, "a story height goes through the feature action")
	check_almost(session.active_story_height(), 3.5, 0.0001, "the story height is applied")
