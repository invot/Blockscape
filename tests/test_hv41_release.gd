extends "res://tests/TestCase.gd"
## HUD v2 HV4.1 release invariants (docs/hud-v2/PROPOSAL.md §1, §8.2, §8.3).
##
## Across every mode and three contexts (an empty sandbox, one community with no lots, a
## populated district): no label repeats at two levels of the catalog, no level with one
## child is drawn, a gated category says why and offers its step, and every region docks
## without overlap at three resolutions with the catalog open.

const MODES: Array[StringName] = [&"build", &"community", &"landscape", &"settings"]
const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]

var _hud: HUDRoot = null


# --- contexts ----------------------------------------------------------------------

func _contexts() -> Dictionary:
	return {
		"empty sandbox": {"community_count": 0, "parcel_count": 0},
		"one community, no lots": {
			"community_count": 1,
			"parcel_count": 0,
			"community_overviews": [{"id": &"c1", "name": "Maple Court", "summary": "No lots yet", "is_draft": false}],
		},
		"populated district": _populated(),
	}


func _populated() -> Dictionary:
	var presets: Array = []
	for preset in PresetLibrary.catalog():
		var row: Dictionary = preset
		presets.append({"id": row.get("id", &""), "label": str(row.get("label", "")), "description": str(row.get("description", ""))})
	return {
		"community_count": 2,
		"parcel_count": 31,
		"building_types": [&"house", &"apartment", &"shop", &"school"],
		"planner_presets": presets,
		"community_overviews": [
			{"id": &"c1", "name": "Maple Court", "summary": "31 lots", "is_draft": false},
			{"id": &"c2", "name": "Elm Rise", "summary": "Draft", "is_draft": true},
		],
		"road_picker": [
			{"id": &"street", "type": "Street", "width_label": "Standard"},
			{"id": &"avenue", "type": "Avenue", "width_label": "Wide"},
			{"id": &"alley", "type": "Alley", "width_label": "Shared"},
			{"id": &"walkway", "type": "Footpath", "width_label": "Wide"},
		],
		"zones": [{"id": "residential", "count": 4, "area_m2": 2400.0}],
	}


# --- the data: every mode, every context -------------------------------------------

func test_no_label_repeats_at_any_two_levels() -> void:
	var contexts := _contexts()
	for name in contexts:
		for mode in MODES:
			var tree := FlyoutContent.tree_for(mode, contexts[name])
			var mode_label := FlyoutContent.mode_label_for(mode)
			check_true(tree.size() > 0, "%s / %s: the catalog is not empty" % [name, mode_label])
			for pair in CatalogTree.label_pairs(tree, mode_label):
				var parent := str(pair[0]).strip_edges().to_lower()
				var child := str(pair[1]).strip_edges().to_lower()
				if parent == "" or child == "":
					continue
				check_ne(child, parent, "%s / %s: '%s' does not repeat its parent" % [name, mode_label, pair[1]])
			# A label also never repeats two levels up (category label as an item label).
			for category in tree:
				var label := str(category["label"]).strip_edges().to_lower()
				for sub in category["subs"]:
					for item in sub["items"]:
						if label != "":
							check_ne(CatalogTree.item_label(item).strip_edges().to_lower(), label,
								"%s / %s: an item does not repeat its category" % [name, mode_label])


func test_no_single_child_level_in_the_data() -> void:
	var contexts := _contexts()
	for name in contexts:
		for mode in MODES:
			var tree := FlyoutContent.tree_for(mode, contexts[name])
			for category in tree:
				var subs: Array = category["subs"]
				check_ne(subs.size(), 1, "%s / %s / %s: no level with one child" % [name, mode, category["id"]])
				check_false(not subs.is_empty() and not (category["items"] as Array).is_empty(),
					"%s / %s / %s: subs or items, never both" % [name, mode, category["id"]])
				for sub in subs:
					check_true((sub["items"] as Array).size() > 0, "%s / %s / %s: no empty sub" % [name, mode, sub["id"]])


func test_gating_messages_present_when_gated() -> void:
	var contexts := _contexts()
	for name in contexts:
		for mode in MODES:
			for category in FlyoutContent.tree_for(mode, contexts[name]):
				if bool(category["enabled"]):
					continue
				var where := "%s / %s / %s" % [name, mode, category["id"]]
				check_true(str(category["disabled_reason"]).strip_edges().length() > 0, "%s: says why" % where)
				var cta: Dictionary = category["cta"]
				check_true(str(cta.get("label", "")).length() > 0, "%s: offers a step" % where)
				check_true(str(cta.get("action", "")).begins_with(FlyoutContent.GOTO_PREFIX), "%s: the step is a goto" % where)
	# The expected gates, context by context.
	var empty: Dictionary = contexts["empty sandbox"]
	for category in FlyoutContent.tree_for(&"community", empty):
		check_eq(bool(category["enabled"]), StringName(category["id"]) == &"plan", "empty: only Community > Plan is live (%s)" % category["id"])
	for category in FlyoutContent.tree_for(&"build", empty):
		check_eq(str(category["disabled_reason"]), FlyoutContent.BUILD_NEEDS_COMMUNITY, "empty: Build waits for a community")
	var one: Dictionary = contexts["one community, no lots"]
	for category in FlyoutContent.tree_for(&"community", one):
		check_true(bool(category["enabled"]), "one community: Community is open (%s)" % category["id"])
	for category in FlyoutContent.tree_for(&"build", one):
		check_eq(str(category["disabled_reason"]), FlyoutContent.BUILD_NEEDS_LOT, "one community: Build waits for a lot")
	for name in contexts:
		for mode in [&"landscape", &"settings"]:
			for category in FlyoutContent.tree_for(mode, contexts[name]):
				check_true(bool(category["enabled"]), "%s: %s is never gated (%s)" % [name, mode, category["id"]])
	for mode in MODES:
		for category in FlyoutContent.tree_for(mode, contexts["populated district"]):
			check_true(bool(category["enabled"]), "populated: %s / %s is open" % [mode, category["id"]])


# --- the drawn catalog -------------------------------------------------------------

func test_the_drawn_catalog_obeys_the_rules_in_every_mode_and_context() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	hud.layout_for_size(Vector2(1920, 1080))
	var drawer := hud.get_flyout()
	var contexts := _contexts()
	for name in contexts:
		for mode in MODES:
			drawer.open_with(mode)
			var tree := FlyoutContent.tree_for(mode, contexts[name])
			drawer.set_tree(tree)
			var title := drawer.get_title_text().strip_edges().to_lower()
			var where := "%s / %s" % [name, mode]
			check_eq(drawer.is_category_column_visible(), tree.size() > 1, "%s: the category column only with a choice" % where)
			var category_labels := drawer.get_category_column().get_entry_labels()
			for label in category_labels:
				check_ne(label.strip_edges().to_lower(), title, "%s: no category repeats the title" % where)
			for category in tree:
				var id := StringName(category["id"])
				check_true(drawer.select_tab(id), "%s: %s selects" % [where, id])
				var subs: Array = category["subs"]
				var sub_drawn := drawer.is_sub_column_visible()
				check_eq(sub_drawn, subs.size() >= 2 and bool(category["enabled"]), "%s / %s: a sub column only with a choice" % [where, id])
				if sub_drawn:
					var sub_labels := drawer.get_sub_column().get_entry_labels()
					check_ne(sub_labels.size(), 1, "%s / %s: never one drawn sub" % [where, id])
					for label in sub_labels:
						check_ne(label.strip_edges().to_lower(), str(category["label"]).strip_edges().to_lower(), "%s / %s: no sub repeats its category" % [where, id])
						check_ne(label.strip_edges().to_lower(), title, "%s / %s: no sub repeats the title" % [where, id])
				if bool(category["enabled"]):
					check_false(drawer.is_cta_visible(), "%s / %s: no gate message when open" % [where, id])
				else:
					check_true(drawer.is_cta_visible(), "%s / %s: the gate message shows" % [where, id])
					check_eq(drawer.get_cta_text(), str(category["disabled_reason"]), "%s / %s: and says why" % [where, id])
	drawer.close()
	_free_hud()


# --- regions -----------------------------------------------------------------------

func test_every_region_docks_without_overlap_at_three_sizes() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var toasts := hud.get_toast_stack()
	toasts.push_toast(0, "Saved.")
	var checklist := hud.get_start_checklist()
	for mode in MODES:
		var drawer := hud.get_flyout()
		drawer.open_with(mode)
		drawer.finish_transition()
		for viewport in SIZES:
			hud.size = viewport
			hud.layout_for_size(viewport)
			drawer.finish_transition()
			var where := "%s at %s" % [mode, viewport]
			var catalog := hud.get_catalog_rect()
			var rects := {
				"view": _rect(hud.get_view_panel()),
				"strip": _rect(hud.get_tool_strip()),
				"money": _rect(hud.get_money_panel()),
				"map and modes": _rect(hud.get_bottom_bar()),
				"status": _rect(hud.get_status_panel()),
				"catalog": catalog,
				"toasts": _rect(toasts),
				"checklist": _rect(checklist),
			}
			for key in rects:
				var rect: Rect2 = rects[key]
				check_true(rect.position.x >= -0.5 and rect.position.y >= -0.5 and rect.end.x <= viewport.x + 0.5 and rect.end.y <= viewport.y + 0.5,
					"%s: %s stays on screen" % [where, key])
			check_almost(rects["view"].position.x + rects["view"].position.y, 0.0, 0.5, "%s: view docks top-left" % where)
			check_almost(rects["money"].end.x, viewport.x, 0.5, "%s: money docks top-right" % where)
			check_almost(rects["money"].position.y, 0.0, 0.5, "%s: money docks to the top" % where)
			check_almost(rects["map and modes"].position.x, 0.0, 0.5, "%s: map docks left" % where)
			check_almost(rects["map and modes"].end.y, viewport.y, 0.5, "%s: map docks to the bottom" % where)
			check_almost(rects["status"].end.x, viewport.x, 0.5, "%s: status docks right" % where)
			check_almost(rects["status"].end.y, viewport.y, 0.5, "%s: status docks to the bottom" % where)
			check_almost(catalog.end.y, viewport.y, 0.5, "%s: the catalog docks to the bottom" % where)
			var check_rect := _rect(checklist)
			check_almost(check_rect.position.x, 0.0, 0.5, "%s: the checklist docks left" % where)
			check_true(check_rect.position.y >= rects["view"].end.y, "%s: the checklist sits under the view panel" % where)
			check_true(check_rect.end.y <= catalog.position.y + 0.5, "%s: the checklist stays above the catalog" % where)
			var drawn := _rect(drawer)
			check_true(catalog.grow(0.5).encloses(drawn), "%s: the open catalog stays inside its rect (%s in %s)" % [where, drawn, catalog])
			var names: Array = rects.keys()
			for i in names.size():
				for j in range(i + 1, names.size()):
					var a: Rect2 = rects[names[i]]
					var b: Rect2 = rects[names[j]]
					check_false(a.grow(-0.5).intersects(b.grow(-0.5)), "%s: %s and %s do not overlap" % [where, names[i], names[j]])
		drawer.close()
	_free_hud()


func _rect(control: Control) -> Rect2:
	return Rect2(control.position, control.size)


# --- release finding: the review card read gates from the previous preview ------------

class AsyncPipeline extends RefCounted:
	signal result_ready(revision: int, result: Dictionary)

	func submit(snapshot: Dictionary) -> int:
		return int(snapshot.get("revision", 0))


func _preview(entries: Array) -> Dictionary:
	return {
		"counts": {}, "quote": {"items": [], "total_cents": 0}, "issues": [], "entries": entries,
		"boundary": PackedVector2Array([Vector2(-40, -30), Vector2(40, -30), Vector2(40, 30), Vector2(-40, 30)]),
	}


func _codes(session: CommunityPlannerSession) -> Array[StringName]:
	var out: Array[StringName] = []
	for issue in session.get_planner_snapshot().get("issues", []):
		out.append(StringName(str((issue as Dictionary).get("code", ""))))
	return out


## HV4.1 walkthrough: the HUD reads the snapshot between an edit and the pipeline's
## answer, so the gates ran on the old preview and were cached under the new revision.
## The answer must clear that cache, or "needs at least one road entry" outlives the entry.
func test_an_async_preview_result_refreshes_the_commit_gates() -> void:
	var plan := CommunityPlan.new()
	plan.id = &"hv41_gates"
	var corners := [Vector2(-40, -30), Vector2(40, -30), Vector2(40, 30), Vector2(-40, 30)]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	var session := CommunityPlannerSession.new()
	session.setup(null, plan)
	var pipeline := AsyncPipeline.new()
	session.set_pipeline(pipeline)
	session.set_active(true)
	pipeline.result_ready.emit(session.revision, _preview([]))
	check_true(_codes(session).has(&"no_road_entry"), "no entry: the gate blocks")
	check_true(session.apply_edit(
		{"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]},
		"Entry"
	), "an entry is accepted")
	_codes(session)  # the HUD reads the snapshot before the pipeline answers
	pipeline.result_ready.emit(session.revision, _preview([{"id": "entry_1", "mode": "road", "linked": true}]))
	check_false(_codes(session).has(&"no_road_entry"), "the answer with the entry clears the gate")
	session.set_active(false)


# --- setup -------------------------------------------------------------------------

func _reset_core() -> void:
	_free_hud()
	CommandStack.clear()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameClock.reset(1)
	GridManager.reset()
	EconomyManager.reset()


func _make_hud() -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as HUDRoot
	root.add_child(hud)
	hud.layout_for_size(Vector2(1280, 720))
	_hud = hud
	return hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.free()
	_hud = null
