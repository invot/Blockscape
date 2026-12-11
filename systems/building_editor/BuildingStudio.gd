class_name BuildingStudio
extends Control
## The Building Studio (skills/05 §7, docs/building-creator/DESIGN.md).
##
## BC2.1 wires the Studio to one exterior draft and its local history:
## `StudioSession` owns the draft, the structure tool, the assembled blueprint
## and the HUD snapshot; this Control owns the view — the SubViewport camera, the
## grid, the preview mesh, the context panel and the clock/HUD restore.
##
## Entry paths:
##   * Build → Studio (`edit_shell` with a null target) starts a blank draft.
##   * The inspector's "Edit Shell in Builder" (`edit_shell` with an instance)
##     opens an edit-copy of that shell, ids included when it has authoring data.
##
## Edits happen on the session's own draft, so a discarded session cannot corrupt
## the blueprint that opened it. Save to Library writes a versioned .tres; Save &
## Place hands a separate duplicate to PlaceBuildingTool through BuildingRoot.

signal place_requested(blueprint: BuildingBlueprint)

const FACADE_IDS: Array[StringName] = [&"brick", &"concrete", &"render", &"timber"]
const FACADE_LABELS := ["Brick", "Concrete", "Render", "Timber"]
## The slider covers every thickness a shell may carry, so a reopened 0.8 m wall
## reads as 0.8 m, not as the end stop of a shorter slider.
const MIN_THICKNESS := ExteriorAssembly.MIN_WALL_THICKNESS
const MAX_THICKNESS := ExteriorAssembly.MAX_WALL_THICKNESS
## DESIGN.md: new stories default to 2.8 m.
const DEFAULT_NEW_FLOOR_HEIGHT := ExteriorDraft.DEFAULT_STORY_HEIGHT
const GRID_HALF_SIZE := 10.0
const GRID_STEP := 1.0
## The settings card wears the creator HUD's pearl theme, so its text is ink on
## glass (the HUD's TEXT_900 / TEXT_500 / BLUE_600), not pale text on a dark slab.
const TEXT_COLOR := Color("0f2947")
const MUTED_COLOR := Color("5b7290")
const SECTION_COLOR := Color("2c5ea8")
const CARD_FONT_SIZE := 12
## Selection outline, handles and the hover outline drawn over the model.
const SELECT_COLOR := Color(0.13, 0.47, 0.86, 1.0)
const HANDLE_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const HOVER_COLOR := Color(0.55, 0.78, 1.0, 0.75)
## A handle is about this many screen pixels across at any zoom.
const HANDLE_PIXELS := 10.0
const MIN_HANDLE_RADIUS := 0.3
const MAX_HANDLE_RADIUS := 3.0
## Stories other than the active one are drawn see-through, so the story being
## edited reads first (DESIGN.md: dim other stories; isolation hides them).
const DIMMED_TRANSPARENCY := 0.6
const ROOF_NODE := "RoofMesh"
## The card's lowest bottom edge, and the room it leaves for the creator catalog.
const CARD_MIN_BOTTOM := 426.0
const CARD_BOTTOM_RESERVE := 330.0
const CONTROLS_HINT := "Left-drag draws · drag an edge to resize · drag the middle to move · Del deletes · middle-drag orbits · right-drag pans · wheel zooms · F frames · T top · O 3/4 · Esc cancels or closes"
const PREVIEW_VALID := Color(0.239, 0.447, 0.769, 0.9)
const PREVIEW_INVALID := Color(0.820, 0.286, 0.357, 0.9)
const GUIDE_COLOR := Color(0.78, 0.60, 0.24, 0.55)
const SURFACE_LINE_COLOR := Color(0.55, 0.72, 0.91, 0.9)
## The settings card is one compact label + control row per setting, so the whole
## card fits a 1366 x 768 window without scrolling.
const CARD_SEPARATION := 4
const CARD_LABEL_WIDTH := 64.0


## The Studio's session model: draft + history + tool, projected to a blueprint,
## an issue list and an integer-cent estimate. It is the object the Building
## Creator HUD binds (get_editor_snapshot / request_editor_action /
## editor_state_changed). No scene tree is needed to drive it, so the headless
## tests exercise the same path the window does.
class StudioSession extends RefCounted:
	signal editor_state_changed()
	signal place_requested(blueprint: BuildingBlueprint)
	signal close_requested()
	## A camera intent from the HUD (frame_view, top_view, oblique_view). The
	## session owns no camera; the Studio view answers it.
	signal view_requested(view: StringName)

	const DEFAULT_LOT := ExteriorAssembly.DEFAULT_LOT_ID
	const VIEW_ACTIONS: Array[StringName] = [&"frame_view", &"top_view", &"oblique_view"]

	var draft: ExteriorDraft = null
	var history: ExteriorDraftHistory = null
	var tool: StudioStructureTool = null
	## BC4.1: every Wave 3 feature tool (roofs, openings, finishes, details, site
	## and the massing tools) dispatches through this one object.
	var features: StudioFeatureTools = null
	var blueprint: BuildingBlueprint = null
	var _feature_catalog: Dictionary = {}
	var issues: Array[Dictionary] = []
	var estimated_cents := 0
	var lot_id: StringName = DEFAULT_LOT
	var roof_type: int = BuildingBlueprint.RoofType.FLAT
	var facade: StringName = ExteriorAssembly.DEFAULT_FACADE
	var wall_thickness := ExteriorAssembly.DEFAULT_WALL_THICKNESS
	var use_tag: StringName = ExteriorAssembly.DEFAULT_USE_TAG
	var source_id: StringName = &""
	## False when the opened legacy shell has an edge the draft cannot rebuild.
	## The session then keeps the real shell and refuses geometry edits.
	var legacy_exact := true
	var legacy_reason := ""
	var isolated := false
	var isolated_story_id: StringName = &""
	## The Finishes tab's paint colour (a PaintPalette id). A tool option, like the
	## snap step: it previews on the catalog swatches, is not a draft edit and has
	## no undo entry.
	var paint_color_id: StringName = FacadeModule.PAINT_NATURAL

	var _ready := false
	## A legacy shell has no authoring data to rebuild from; this pristine copy is
	## the shell while the draft geometry still matches what opened.
	var _source_shell: BuildingBlueprint = null
	var _source_geometry := 0
	## Loose legacy props (awnings, HVAC, signage) are pass-through data, not
	## Studio controls. The session keeps one independent copy of the rows it
	## opened with and hands that copy to every rebuild and save.
	var _props: Array[Dictionary] = []


	func _init(source: BuildingBlueprint = null) -> void:
		var snapshot: Dictionary = ExteriorAssembly.blank_snapshot() if source == null \
			else ExteriorAssembly.snapshot_from_blueprint(source)
		draft = ExteriorDraft.new()
		if not ExteriorAssembly.apply_snapshot(draft, snapshot):
			snapshot = ExteriorAssembly.blank_snapshot()
			draft = ExteriorDraft.new()
			ExteriorAssembly.apply_snapshot(draft, snapshot)
		var options: Dictionary = snapshot.get("options", {})
		lot_id = ExteriorAssembly.lot_id_option(options)
		roof_type = ExteriorAssembly.roof_option(options)
		facade = ExteriorAssembly.facade_option(options)
		wall_thickness = ExteriorAssembly.thickness_option(options)
		use_tag = ExteriorAssembly.use_tag_option(options)
		legacy_exact = bool(snapshot.get("legacy_exact", true))
		legacy_reason = str(snapshot.get("legacy_reason", ""))
		source_id = StringName(str(options.get("id", "")))
		if String(source_id).is_empty() or BlueprintLibrary.is_stock_only(source_id):
			# One stable id for the session, so a reprojection never renames the shell.
			# An edited stock design forks a fresh id: saving under the stock id
			# would shadow the stock entry for good.
			source_id = Ids.next(&"bp")
		# Props ride beside the authoring value. Read them from the shell, not
		# from the draft (which has no prop bucket), and copy them now so a later
		# edit of the source resource cannot change the session's rows.
		var prop_source: Variant = source.props if source != null else snapshot.get("props", [])
		_props = _copy_props(prop_source)
		history = ExteriorDraftHistory.new(draft)
		history.bind_guard(Callable(self, "_refuse_geometry"))
		history.bind_settings(
			Callable(self, "_capture_authoring_settings"),
			Callable(self, "_apply_authoring_settings")
		)
		tool = StudioStructureTool.new(history, draft)
		if StudioStructureTool.TOOL_IDS.has(draft.get_tool_id()):
			tool.set_tool(draft.get_tool_id())
		features = StudioFeatureTools.new(history, draft)
		features.bind_context(Callable(self, "_feature_context"))
		features.bind_guard(Callable(self, "_feature_lock_reason"))
		if StudioFeatureTools.owns(draft.get_tool_id()):
			features.set_tool(draft.get_tool_id())
		var result := ExteriorAssembly.assemble(value())
		issues = _issues_from(result["issues"])
		if source != null:
			# Keep the opened shell exactly (openings, finishes, price) until a
			# draft edit; the draft is its authoring mirror.
			blueprint = source.duplicate_blueprint()
			estimated_cents = blueprint.calculate_base_cost()
			if not source.has_authoring():
				# Nothing can rebuild a legacy slab that is not a rectangle, so the
				# source copy is the shell until the draft geometry itself changes.
				_source_shell = source.duplicate_blueprint()
				_source_geometry = _geometry_signature()
		else:
			blueprint = result["blueprint"]
			estimated_cents = int(result["estimated_cents"])
		draft.document_changed.connect(_on_document_changed)
		draft.selection_changed.connect(_on_selection_changed)
		history.editor_state_changed.connect(_on_history_changed)
		_ready = true


	# --- state ---------------------------------------------------------------

	func is_ready() -> bool:
		return _ready


	func active_story_id() -> StringName:
		return draft.get_active_story_id()


	func active_story_row() -> Dictionary:
		return draft.get_story(draft.get_active_story_id())


	func active_story_height() -> float:
		var story := active_story_row()
		if story.is_empty():
			return ExteriorDraft.DEFAULT_STORY_HEIGHT
		return float(story["height"])


	func story_base_y() -> float:
		return draft.get_story_elevation(draft.get_active_story_id())


	func selected_object_id() -> StringName:
		var selection := draft.get_selection()
		if StringName(selection.get("kind", &"")) == &"block":
			return StringName(selection.get("id", &""))
		return &""


	func selected_component_id() -> StringName:
		var selection := draft.get_selection()
		if StringName(selection.get("kind", &"")) == &"component":
			return StringName(selection.get("id", &""))
		return &""


	func get_tool_id() -> StringName:
		return tool.get_tool_id()


	## Who owns the pointer for the active tool: &"feature" for a Wave 3 tool,
	## &"structure" for block, wall, half wall, fence and select.
	func tool_owner() -> StringName:
		if StudioFeatureTools.owns(StringName(draft.get_tool_id())):
			return &"feature"
		return &"structure"


	## Select a tool from either catalog. A feature id also selects its tab, so the
	## catalog and the tool agree; the story and the selection never move.
	func select_tool(tool_id: StringName) -> bool:
		if StudioStructureTool.TOOL_IDS.has(tool_id):
			if not history.apply_intent(&"select_tool", {"tool_id": tool_id}):
				return false
			tool.set_tool(tool_id)
			features.clear_tool()
			editor_state_changed.emit()
			return true
		if not StudioFeatureTools.owns(tool_id):
			return false
		if not history.apply_intent(&"select_tool", {"tool_id": tool_id}):
			return false
		tool.set_tool(tool_id)
		features.set_tool(tool_id)
		var tab := StudioFeatureTools.tab_for_tool(tool_id)
		if not String(tab).is_empty() and draft.get_tab_id() != tab:
			history.apply_intent(&"select_tab", {"tab_id": tab})
		editor_state_changed.emit()
		return true


	## The gesture surface the Studio view drives. The owner decides which tool gets
	## the stroke; the view never has to know that.
	func begin_gesture(point: Vector2, pick: Dictionary) -> bool:
		if tool_owner() == &"feature":
			return features.begin(point, pick)
		return tool.begin(point, pick)


	func update_gesture(point: Vector2) -> bool:
		if features.is_dragging():
			return features.update(point)
		return tool.update(point)


	func end_gesture(point: Variant = null) -> bool:
		if features.is_dragging():
			return features.end(point)
		return tool.end(point)


	func cancel_gesture() -> bool:
		if features.is_dragging():
			return features.cancel()
		return tool.cancel()


	func is_gesture_active() -> bool:
		return features.is_dragging() or tool.is_dragging()


	func gesture_preview() -> Dictionary:
		return features.get_preview() if features.is_dragging() else tool.get_preview()


	func gesture_guides() -> Array[Dictionary]:
		return features.get_guides() if features.is_dragging() else tool.get_guides()


	## A preview with no gesture: a feature tool hovering a face.
	func hover_preview(point: Vector2) -> Dictionary:
		if tool_owner() != &"feature":
			return {}
		return features.hover(point)


	func hover_guides() -> Array[Dictionary]:
		return features.get_guides()


	func feature_context_rows() -> Array[Dictionary]:
		return features.context_rows()


	func _feature_context() -> Dictionary:
		return {
			"thickness": wall_thickness,
			"facade": facade,
			"lot": ExteriorAssembly.lot_preset(lot_id)["bounds"],
		}


	## A shell the draft cannot rebuild refuses feature edits too: a reprojection
	## would drop the bucket the edit wrote.
	func _feature_lock_reason() -> String:
		return geometry_lock_reason()


	## True when the draft reproduces the opened shell exactly. A legacy shell
	## with an edge the Studio cannot rebuild keeps its real shape and refuses
	## geometry edits until a safe projection exists.
	func can_edit_geometry() -> bool:
		return legacy_exact


	func geometry_lock_reason() -> String:
		return "" if legacy_exact else legacy_reason


	## True when the preview must come from the blueprint instead of the draft.
	func preview_uses_blueprint() -> bool:
		return _source_shell != null and not legacy_exact


	func blueprint_floor(index: int) -> FloorData:
		if blueprint == null or index < 0 or index >= blueprint.floors.size():
			return null
		return blueprint.floors[index]


	func can_save() -> bool:
		if blueprint == null or blueprint.floors.is_empty():
			return false
		for issue in issues:
			if StringName(issue.get("severity", &"")) == ExteriorAssembly.SEVERITY_BLOCKING:
				return false
		return true


	func blocking_reason() -> String:
		return ExteriorAssembly.first_blocking_reason({"issues": issues})


	# --- HUD seam ------------------------------------------------------------

	func get_editor_snapshot() -> Dictionary:
		if not _ready:
			return {}
		var snapshot := history.get_editor_snapshot()
		snapshot["session_mode"] = &"studio"
		snapshot["tool_id"] = tool.get_tool_id()
		# DESIGN.md's `catalog` is the HUD's only catalog key. It carries the
		# BC2.1 structure rows plus every usable Wave 3 descriptor, merged once at
		# this boundary. The static `catalog()` keeps its pinned five rows for
		# older callers; `feature_catalog` stays for readers that pin that shape.
		snapshot["catalog"] = session_catalog()
		snapshot["issues"] = _issues_from(issues)
		snapshot["estimated_cents"] = estimated_cents
		snapshot["apply_quote"] = {}
		snapshot["can_apply"] = false
		snapshot["stories"] = story_rows()
		snapshot["selection"] = StudioSelection.describe(draft, draft.get_selection())
		snapshot["lot"] = ExteriorAssembly.lot_preset(lot_id)
		snapshot["snap_step"] = tool.get_snap_step()
		snapshot["paint_palette"] = FacadeModule.paint_palette()
		snapshot["paint_color"] = FacadeModule.paint_selection(paint_color_id)
		snapshot["isolated"] = isolated
		snapshot["can_save"] = can_save()
		snapshot["legacy_locked"] = not legacy_exact
		snapshot["legacy_reason"] = geometry_lock_reason()
		# BC4.1 additions: the Wave 3 rows, the feature context rows, the active
		# tool's controls, the CR-053 settings shape and the massing view. None of
		# them replaces a BC2.1 key, and `catalog` keeps its pinned five rows.
		snapshot["feature_catalog"] = feature_catalog()
		snapshot["feature_context"] = features.context_rows()
		snapshot["feature_controls"] = features.get_controls()
		snapshot["feature_issues"] = features.issues()
		snapshot["settings"] = get_settings()
		snapshot["massing"] = features.massing_snapshot()
		snapshot["tool_owner"] = tool_owner()
		snapshot["tool_state"] = tool_state()
		snapshot["tool_hint"] = tool_hint()
		return snapshot


	func request_editor_action(action: StringName, payload: Dictionary = {}) -> bool:
		if not _ready:
			return false
		match action:
			&"save_template":
				return save_to_library()
			&"save_and_place":
				return save_and_place()
			&"request_close":
				close_requested.emit()
				return true
			&"apply_lot":
				return false
			&"delete_selection":
				return delete_selection()
			&"frame_view", &"top_view", &"oblique_view":
				view_requested.emit(action)
				return true
			&"select_paint_color":
				return set_paint_color(StringName(str(payload.get("color_id", &""))))
			&"select_tool":
				return select_tool(StringName(payload.get("tool_id", &"")))
			&"select_tab":
				var tab_id := StringName(payload.get("tab_id", &""))
				if not ExteriorDraft.TAB_IDS.has(tab_id):
					return false
				var switched := history.apply_intent(&"select_tab", {"tab_id": tab_id})
				if switched:
					editor_state_changed.emit()
				return switched
			&"feature_action":
				var op := StringName(str(payload.get("op", &"")))
				if not StudioFeatureTools.OP_ACTIONS.has(op):
					return false
				var acted := features.apply_operation(op, payload)
				if acted:
					editor_state_changed.emit()
				return acted
			&"selection_action":
				# BC4.5's per-selection buttons. Recovery and removal are the two
				# outcomes DESIGN.md promises for a blocked anchor.
				var selected := _selection_action(payload)
				if selected:
					editor_state_changed.emit()
				return selected
			&"set_property":
				# A finish swatch is also a tool choice: picking a swatch arms that
				# finish so the paint stamp can never disagree with the strip. Both
				# values are HUD preferences, never draft state.
				if StringName(str(payload.get("property", &""))) == &"finish":
					return _select_finish(StringName(str(payload.get("value", &""))))
				# The HUD's settings intent. A feature tool's control is tuned here
				# and never touches the draft; every other property is draft state.
				var setting := _apply_setting_intent(payload)
				if bool(setting["handled"]):
					return bool(setting["ok"])
				var control_id := StringName(str(payload.get("property", &"")))
				if features.has_control(control_id):
					if features.set_control(control_id, payload.get("value")):
						editor_state_changed.emit()
						return true
					return false
		var ok := history.apply_intent(action, payload)
		if ok:
			editor_state_changed.emit()
		elif not history.get_last_refusal().is_empty():
			EventBus.toast.emit(1, history.get_last_refusal())
		return ok


	func story_rows() -> Array[Dictionary]:
		var rows: Array[Dictionary] = []
		var stacks: Dictionary = {}
		for raw_stack in features.story_rows():
			var stack_row: Dictionary = raw_stack
			stacks[String(stack_row.get("story_id", &""))] = stack_row
		for raw in draft.get_stories():
			var story: Dictionary = raw
			var story_id := StringName(story["story_id"])
			var stack: Dictionary = stacks.get(String(story_id), {})
			rows.append({
				"id": story_id,
				"story_id": story_id,
				"label": str(story["label"]),
				"height": float(story["height"]),
				"height_m": float(story["height"]),
				"elevation": float(story["elevation"]),
				"blocks": int((story["blocks"] as Array).size()),
				"components": int((story["components"] as Array).size()),
				"linked": int(stack.get("stack_size", 1)) > 1,
				"stack_id": StringName(str(stack.get("stack_id", story_id))),
				"stack_size": int(stack.get("stack_size", 1)),
				# Isolation follows the active story, exactly as the viewport shows it.
				"isolated": isolated and story_id == draft.get_active_story_id(),
			})
		return rows


	## The catalog is data; the HUD renders it and nothing here imports a widget.
	static func catalog() -> Dictionary:
		return {
			&"structure": [
				{
					"id": &"block",
					"label": "Block",
					"icon": &"ti-square",
					"hint": "Drag a rectangle on the active story",
				},
				{
					"id": &"wall",
					"label": "Full wall",
					"icon": &"ti-wall",
					"hint": "Draw a full-height wall; a closed outline needs it",
				},
				{
					"id": &"half_wall",
					"label": "Half wall",
					"icon": &"ti-layout-bottombar",
					"hint": "Exterior detail; never closes the shell",
				},
				{
					"id": &"fence",
					"label": "Fence",
					"icon": &"ti-fence",
					"hint": "Exterior detail; never closes the shell",
				},
				{
					"id": &"select",
					"label": "Select",
					"icon": &"ti-pointer",
					"hint": "Pick, move or resize a block; move a wall or drag its ends",
				},
			],
			&"roofs": [],
			&"openings": [],
			&"finishes": finish_rows(),
			&"details": [],
			&"site": [],
			&"templates": [],
		}


	## Every facade finish, published so the catalog can show each swatch before
	## the player commits to it. The Studio has no paint tool yet (select_tool
	## accepts only the structure tools), so each row is browse-only and says so
	## instead of offering a pick that would be refused.
	static func finish_rows() -> Array[Dictionary]:
		var rows: Array[Dictionary] = []
		for raw in FacadeModule.tool_rows(FacadeModule.TAB_FINISHES):
			var row: Dictionary = raw.duplicate(true)
			row["available"] = false
			row["hint"] = "%s. Painting is not in the Studio yet." % str(row.get("hint", ""))
			rows.append(row)
		return rows


	# --- session edits -------------------------------------------------------

	func apply_pick(pick: Dictionary) -> void:
		var kind := StringName(pick.get("kind", StudioSelection.KIND_NONE))
		var object_id := StringName(pick.get("id", &""))
		if String(object_id).is_empty():
			draft.clear_selection()
			return
		if kind == StudioSelection.KIND_HANDLE or kind == StudioSelection.KIND_BLOCK:
			draft.select_object(&"block", object_id, draft.get_active_story_id())
		elif kind == StudioSelection.KIND_COMPONENT:
			draft.select_object(&"component", object_id, draft.get_active_story_id())
		else:
			draft.clear_selection()
		editor_state_changed.emit()


	func select_story_by_index(index: int) -> bool:
		var ids := draft.get_story_ids()
		if ids.is_empty():
			return false
		var target := clampi(index, 0, ids.size() - 1)
		var ok := history.apply_intent(&"select_story", {"story_id": ids[target]})
		if ok:
			editor_state_changed.emit()
		return ok


	func add_floor(height: float = BuildingStudio.DEFAULT_NEW_FLOOR_HEIGHT) -> bool:
		if not history.begin_gesture(&"add_story"):
			return false
		var added := history.apply_intent(&"add_story", {"above": draft.get_active_story_id()})
		if not added:
			history.cancel_gesture()
			editor_state_changed.emit()
			return false
		history.apply_intent(&"set_property", {
			"story_id": draft.get_active_story_id(),
			"property": "story_height",
			"value": height,
		})
		var recorded := history.end_gesture()
		editor_state_changed.emit()
		return recorded


	func duplicate_story() -> bool:
		if not history.begin_gesture(&"duplicate_story"):
			return false
		var duplicated := history.apply_intent(&"duplicate_story", {
			"story_id": draft.get_active_story_id(),
			"above": true,
		})
		if not duplicated:
			history.cancel_gesture()
			editor_state_changed.emit()
			return false
		# The copy keeps the source story's height: a duplicate is an exact copy.
		var recorded := history.end_gesture()
		editor_state_changed.emit()
		return recorded


	func remove_story() -> bool:
		var ok := history.apply_intent(&"remove_story", {"story_id": draft.get_active_story_id()})
		if ok:
			editor_state_changed.emit()
		return ok


	## Remove the selected block or standalone run as one undo entry. False with
	## nothing selected; a locked legacy shell refuses it through the guard.
	func delete_selection() -> bool:
		var selection := draft.get_selection()
		var kind := StringName(selection.get("kind", &""))
		var object_id := StringName(selection.get("id", &""))
		var story_id := StringName(selection.get("story_id", draft.get_active_story_id()))
		if String(object_id).is_empty():
			return false
		var action := &""
		match kind:
			&"block":
				action = &"remove_block"
			&"component":
				action = &"remove_component"
			_:
				return false
		var ok := history.apply_intent(action, {"story_id": story_id, "object_id": object_id})
		if ok:
			draft.clear_selection()
			editor_state_changed.emit()
		elif not history.get_last_refusal().is_empty():
			EventBus.toast.emit(1, history.get_last_refusal())
		return ok


	## A slider drag is one gesture: every value it passes through joins one undo
	## entry instead of recording one per tick. False when another gesture is open.
	func begin_slider_drag(label: StringName) -> bool:
		return history.begin_gesture(label)


	func end_slider_drag() -> bool:
		if not history.is_gesture_open():
			return false
		var recorded := history.end_gesture()
		editor_state_changed.emit()
		return recorded


	## One story or, when it is linked, its whole stack: MassingPlan answers one
	## change set, so the edit is one undo entry however many stories moved.
	func set_story_height(height: float) -> bool:
		if is_equal_approx(active_story_height(), height):
			return true
		if not features.apply_operation(&"set_story_height", {
			"story_id": draft.get_active_story_id(),
			"height": height,
			"propagate": true,
		}):
			return false
		editor_state_changed.emit()
		return true


	## Pick the Finishes paint colour; `natural` clears it. Unknown ids are refused.
	func set_paint_color(color_id: StringName) -> bool:
		if not FacadeModule.has_paint_color(color_id):
			return false
		if color_id != paint_color_id:
			paint_color_id = color_id
			editor_state_changed.emit()
		return true


	func set_snap_step(step: float) -> bool:
		var ok := tool.set_snap_step(step)
		if ok:
			editor_state_changed.emit()
		return ok


	func set_lot(value: StringName) -> bool:
		if not ExteriorAssembly.has_lot(value):
			return false
		if lot_id == value:
			return true
		var before := _capture_authoring_settings()
		lot_id = value
		_reproject()
		history.record_settings(before, &"set_lot")
		return true


	func set_roof(value: int) -> bool:
		var next := clampi(value, BuildingBlueprint.RoofType.FLAT, BuildingBlueprint.RoofType.PARAPET)
		if next == roof_type:
			return true
		var before := _capture_authoring_settings()
		roof_type = next
		_reproject()
		history.record_settings(before, &"set_roof")
		return true


	func set_facade(value: StringName) -> bool:
		if not BuildingCosts.is_known_facade(value):
			return false
		if facade == value:
			return true
		var before := _capture_authoring_settings()
		facade = value
		_reproject()
		history.record_settings(before, &"set_facade")
		return true


	func set_wall_thickness(value: float) -> bool:
		var clamped := clampf(value, ExteriorAssembly.MIN_WALL_THICKNESS, ExteriorAssembly.MAX_WALL_THICKNESS)
		if is_equal_approx(clamped, wall_thickness):
			return true
		var before := _capture_authoring_settings()
		wall_thickness = clamped
		_reproject()
		history.record_settings(before, &"set_wall_thickness")
		return true


	## The values the projected blueprint persists from session state. They are
	## not draft state, so the history reverses them through this pair.
	func _capture_authoring_settings() -> Dictionary:
		return {
			"roof": roof_type,
			"facade": String(facade),
			"thickness": wall_thickness,
			"lot_id": String(lot_id),
			"use_tag": String(use_tag),
		}


	func _apply_authoring_settings(settings: Dictionary) -> void:
		roof_type = clampi(
			int(settings.get("roof", roof_type)),
			BuildingBlueprint.RoofType.FLAT,
			BuildingBlueprint.RoofType.PARAPET
		)
		var facade_value := StringName(str(settings.get("facade", facade)))
		if BuildingCosts.is_known_facade(facade_value):
			facade = facade_value
		wall_thickness = clampf(
			float(settings.get("thickness", wall_thickness)),
			ExteriorAssembly.MIN_WALL_THICKNESS,
			ExteriorAssembly.MAX_WALL_THICKNESS
		)
		var lot_value := StringName(str(settings.get("lot_id", lot_id)))
		if ExteriorAssembly.has_lot(lot_value):
			lot_id = lot_value
		var tag := StringName(str(settings.get("use_tag", use_tag)))
		if not String(tag).is_empty():
			use_tag = tag
		_reproject()


	## {handled, ok}: handled is false for a draft property the caller must apply.
	func _apply_setting_intent(payload: Dictionary) -> Dictionary:
		var property := StringName(payload.get("property", &""))
		var value: Variant = payload.get("value", null)
		match property:
			&"roof":
				if not (value is int or value is float):
					return {"handled": true, "ok": false}
				return {"handled": true, "ok": set_roof(int(value))}
			&"facade":
				return {"handled": true, "ok": set_facade(StringName(str(value)))}
			&"wall_thickness", &"thickness":
				if not (value is int or value is float):
					return {"handled": true, "ok": false}
				return {"handled": true, "ok": set_wall_thickness(float(value))}
			&"lot", &"lot_id":
				return {"handled": true, "ok": set_lot(StringName(str(value)))}
		return {"handled": false, "ok": false}


	func set_isolated(value: bool) -> void:
		isolated = value
		# Kept for older readers; isolation always means the active story.
		isolated_story_id = draft.get_active_story_id() if value else &""
		editor_state_changed.emit()


	# --- save / place --------------------------------------------------------

	func save_to_library() -> bool:
		var saved := _commit_save("save")
		if saved == null:
			return false
		EventBus.toast.emit(0, "Saved %s to the library." % blueprint.name)
		editor_state_changed.emit()
		return true


	func save_and_place() -> bool:
		var saved := _commit_save("place this shell")
		if saved == null:
			return false
		place_requested.emit(saved.duplicate_blueprint())
		return true


	## Reproject, refuse a blocked draft and write the .tres. Null on failure, with
	## the toast already shown; `verb` fills "Cannot <verb>: <reason>".
	func _commit_save(verb: String) -> BuildingBlueprint:
		_reproject()
		if not can_save():
			EventBus.toast.emit(1, "Cannot %s: %s" % [verb, _reason_or_default()])
			editor_state_changed.emit()
			return null
		var saved := blueprint.duplicate_blueprint()
		# The session id, never an id the source shell carried in: a stock edit
		# saves as its own design (see _init).
		if not String(source_id).is_empty():
			saved.id = source_id
		var error := BlueprintLibrary.save_user(saved)
		if error != OK:
			EventBus.toast.emit(2, "Could not save %s (error %d)." % [blueprint.name, error])
			return null
		blueprint.id = saved.id
		source_id = saved.id
		history.mark_saved()
		return saved


	# --- internals -----------------------------------------------------------

	func _reason_or_default() -> String:
		var reason := blocking_reason()
		return reason if not reason.is_empty() else "the draft is not valid yet"


	func value() -> Dictionary:
		var snapshot := draft.capture()
		var stories: Array[Dictionary] = []
		for row in snapshot.stories:
			stories.append(row)
		# The assembly reads one feature dictionary. Story buckets stay
		# authoritative; the aggregate only feeds the assembly and the saved
		# authoring value, so it is rebuilt here and never stored back.
		var features_value: Dictionary = snapshot.features.duplicate(true)
		features_value["details"] = _aggregate_details()
		features_value["massing"] = MassingPlan.to_feature(features.plan())
		var out := {
			"title": snapshot.title,
			"stories": stories,
			"features": features_value,
			"options": options(),
		}
		# Props are not a Studio control, so they do not live in the draft or its
		# history. Hand an independent copy to every reprojection and save; the
		# key stays absent when the shell has none, for the old draft shape.
		if not _props.is_empty():
			out["props"] = _copy_props(_props)
		return out


	## Deep copies of loose prop rows. Only Dictionary rows can reach the
	## assembly; it validates each row again on every reprojection.
	static func _copy_props(rows: Variant) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		if not (rows is Array):
			return out
		for raw in rows as Array:
			if raw is Dictionary:
				out.append((raw as Dictionary).duplicate(true))
		return out


	## Every story's detail rows, so BC4.2 can price them from one draft key.
	func _aggregate_details() -> Array:
		var out: Array = []
		for raw in draft.get_stories():
			var story: Dictionary = raw
			var bucket: Variant = (story.get("features", {}) as Dictionary).get("details", [])
			if not (bucket is Array):
				continue
			for row in bucket as Array:
				if row is Dictionary:
					out.append((row as Dictionary).duplicate(true))
		return out


	## The one settings shape the HUD builds against (CR-053). Every value is a
	## primitive or a plain Dictionary, so a widget only formats and submits it.
	func get_settings() -> Dictionary:
		var facade_rows: Array[Dictionary] = []
		for index in BuildingStudio.FACADE_IDS.size():
			facade_rows.append({
				"id": String(BuildingStudio.FACADE_IDS[index]),
				"label": BuildingStudio.FACADE_LABELS[index],
			})
		var roof_rows: Array[Dictionary] = []
		for raw in RoofProfileCatalog.all():
			var roof: Dictionary = raw
			roof_rows.append({"id": str(roof.get("id", "")), "label": str(roof.get("label", ""))})
		var lots: Array[Dictionary] = []
		for raw in ExteriorAssembly.lot_presets():
			var lot: Dictionary = raw
			lots.append({"id": str(lot.get("id", "")), "label": str(lot.get("label", ""))})
		var tabs: Array[StringName] = []
		for tab in ExteriorDraft.TAB_IDS:
			tabs.append(tab)
		return {
			"roof": ExteriorAssembly.roof_name(roof_type),
			"roof_type": roof_type,
			"facade": String(facade),
			"wall_thickness": wall_thickness,
			"lot_id": String(lot_id),
			"use_tag": String(use_tag),
			"snap_step": tool.get_snap_step(),
			"level_step": StudioFeatureTools.LEVEL_STEP,
			"units": "m",
			"money_unit": "cents",
			"tabs": tabs,
			"facades": facade_rows,
			"roof_profiles": roof_rows,
			"lots": lots,
			"snap_steps": StudioStructureTool.SNAP_STEPS.duplicate(),
			"controls": features.get_controls(),
			"feature_catalog": feature_catalog(),
		}


	## The Wave 3 rows, built once: a catalog is static data.
	func feature_catalog() -> Dictionary:
		if _feature_catalog.is_empty():
			_feature_catalog = StudioFeatureTools.catalog()
		return _feature_catalog


	## The HUD's combined catalog: BC2.1's five Structure rows first, then every
	## Wave 3 descriptor whose id is not already present. `catalog()` keeps its
	## static BC2.1 shape for older callers; only the snapshot is merged.
	func session_catalog() -> Dictionary:
		var merged: Dictionary = {}
		var base := catalog()
		for raw_tab in base.keys():
			var tab_id := StringName(str(raw_tab))
			# Use the selectable FacadeModule rows in the active Studio.
			# The static catalog also provides browse-only finish swatches.
			if tab_id != &"finishes":
				merged[tab_id] = (base[raw_tab] as Array).duplicate(true)
		var extra := feature_catalog()
		for raw_tab in extra.keys():
			var tab_id := StringName(str(raw_tab))
			if not merged.has(tab_id):
				merged[tab_id] = []
			var rows: Array = merged[tab_id]
			var seen: Dictionary = {}
			for raw_row in rows:
				if raw_row is Dictionary:
					seen[str((raw_row as Dictionary).get("id", ""))] = true
			for raw_row in extra[raw_tab] as Array:
				if not (raw_row is Dictionary):
					continue
				var row: Dictionary = raw_row
				var row_id := str(row.get("id", ""))
				if row_id.is_empty() or seen.has(row_id):
					continue
				seen[row_id] = true
				rows.append(row.duplicate(true))
		return merged


	## The strip's state line, in words. A legacy lock or a refused press is
	## `blocked`; a draft with a blocking issue is a warning, never "Ready".
	func tool_state() -> Dictionary:
		var lock := geometry_lock_reason()
		if not lock.is_empty():
			return {"status": &"blocked", "reason": lock}
		if tool_owner() == &"feature":
			var ready := features.readiness()
			if StringName(str(ready.get("status", &""))) == &"blocked":
				return ready
			var refusal := features.get_refusal()
			if not refusal.is_empty():
				return {"status": &"blocked", "reason": refusal}
		for raw in issues:
			var issue: Dictionary = raw
			if StringName(str(issue.get("severity", &""))) == ExteriorAssembly.SEVERITY_BLOCKING:
				return {"status": &"warning", "reason": str(issue.get("reason", ""))}
		return {"status": &"ready", "reason": ""}


	## A short dynamic hint for the active tool. The catalog carries the static
	## hint; this adds only what the current draft knows.
	func tool_hint() -> String:
		var detached := features.detached_openings()
		if not detached.is_empty():
			return "%d opening%s need%s a wall. Reattach or remove %s." % [
				detached.size(), "" if detached.size() == 1 else "s",
				"s" if detached.size() == 1 else "",
				"it" if detached.size() == 1 else "them",
			]
		var state := tool_state()
		if StringName(str(state.get("status", &""))) == &"blocked":
			return str(state.get("reason", ""))
		return ""


	## A finish swatch is a tool choice as well as a control value: arming the
	## finish keeps the strip, the tile and the paint stamp on one id.
	func _select_finish(finish_id: StringName) -> bool:
		if not FacadeCatalog.has_finish(finish_id):
			return false
		if StudioFeatureTools.tab_for_tool(finish_id) != StudioFeatureTools.TAB_FINISHES:
			return false
		# A swatch change must not throw away the player's paint scope. Only the
		# finish tool owns that control, so a swatch clicked from another tab starts
		# from the catalog default, exactly like a fresh tool selection.
		var keep_scope := StudioFeatureTools.tab_for_tool(StringName(draft.get_tool_id())) \
			== StudioFeatureTools.TAB_FINISHES
		var scope: Variant = features.get_control_values().get(&"paint_scope", &"face")
		if StringName(draft.get_tool_id()) != finish_id:
			if not select_tool(finish_id):
				return false
		if not features.set_control(&"finish", finish_id):
			return false
		if keep_scope:
			features.set_control(&"paint_scope", scope)
		editor_state_changed.emit()
		return true


	## A per-selection action from BC4.5. The action id may carry its opening
	## (`remove_anchor:<id>`), because the HUD sends only the selected object.
	func _selection_action(payload: Dictionary) -> bool:
		var raw := str(payload.get("action_id", "")).strip_edges()
		if raw.is_empty():
			return false
		var parts := raw.split(":")
		var action := StringName(parts[0])
		var opening_id := StringName(parts[1]) if parts.size() > 1 else &""
		match action:
			&"reattach_anchor", &"recover_anchors":
				return features.apply_operation(StudioFeatureTools.OP_RECOVER_ANCHORS, payload)
			&"remove_anchor", &"remove_opening":
				if String(opening_id).is_empty():
					opening_id = StringName(str(payload.get("opening_id", &"")))
				if String(opening_id).is_empty() \
						and StringName(str(payload.get("target_kind", &""))) == &"opening":
					opening_id = StringName(str(payload.get("target_id", &"")))
				if String(opening_id).is_empty():
					var detached := features.detached_openings()
					if detached.size() == 1:
						opening_id = StringName(str(detached[0].get("opening_id", &"")))
				if String(opening_id).is_empty():
					EventBus.toast.emit(1, "Select one opening to remove.")
					return false
				# The selected object names the story; a stale or empty gesture cache
				# must never redirect the removal to another story.
				return features.remove_opening(
					opening_id, StringName(str(payload.get("story_id", &"")))
				)
		return false


	func story_values() -> Array[Dictionary]:
		var snapshot := draft.capture()
		var out: Array[Dictionary] = []
		for row in snapshot.stories:
			out.append(row)
		return out


	func options() -> Dictionary:
		return {
			"roof": ExteriorAssembly.roof_name(roof_type),
			"facade": String(facade),
			"lot_id": String(lot_id),
			"use_tag": String(use_tag),
			"id": String(source_id),
			"thickness": wall_thickness,
		}


	func _reproject() -> void:
		if _reproject_from_source():
			return
		var previous := blueprint
		var result := ExteriorAssembly.assemble(value())
		blueprint = result["blueprint"]
		issues = _issues_from(result["issues"])
		if previous != null:
			# A block edit keeps the windows on walls that did not move.
			if ExteriorAssembly.carry_openings(previous, blueprint) > 0:
				blueprint.rebuild_slabs()
		estimated_cents = blueprint.calculate_base_cost()
		editor_state_changed.emit()


	## Keep a legacy shell exact while its draft geometry is unchanged. The draft
	## mirrors such a shell as a bounding box, so reprojecting on a roof, facade or
	## thickness change would replace a nonrectangular footprint with that box and
	## drop every opening the rebuild does not reproduce. The first geometry edit
	## hands the shell to the draft.
	func _reproject_from_source() -> bool:
		if _source_shell == null:
			return false
		if _geometry_signature() != _source_geometry:
			return false
		var probe := ExteriorAssembly.assemble(value())
		issues = _issues_from(probe["issues"])
		if not legacy_exact:
			issues.append({
				"code": ExteriorAssembly.ISSUE_LEGACY_LOCKED,
				"severity": ExteriorAssembly.SEVERITY_ADVISORY,
				"reason": legacy_reason,
				"target_id": &"",
			})
		blueprint = _source_shell.duplicate_blueprint()
		blueprint.name = draft.get_title()
		blueprint.roof_type = roof_type
		blueprint.facade_material_id = facade
		blueprint.use_tag = use_tag
		_apply_wall_thickness(blueprint)
		estimated_cents = blueprint.calculate_base_cost()
		editor_state_changed.emit()
		return true


	func _apply_wall_thickness(target: BuildingBlueprint) -> void:
		for floor in target.floors:
			if floor == null:
				continue
			for wall in floor.walls:
				if wall != null:
					wall.thickness = wall_thickness


	## A title or a view change is not a geometry edit, so it must not rebuild.
	## The history guard: a shell the draft cannot rebuild refuses every geometry
	## intent with the reason, so a destructive edit cannot land silently.
	func _refuse_geometry(action: StringName, payload: Dictionary) -> String:
		if legacy_exact:
			return ""
		if not _is_geometry_action(action, payload):
			return ""
		return legacy_reason


	static func _is_geometry_action(action: StringName, payload: Dictionary) -> bool:
		match action:
			&"add_block", &"remove_block", &"add_component", &"remove_component":
				return true
			&"add_story", &"duplicate_story", &"remove_story", &"move_story":
				return true
			&"set_property":
				var property := StringName(payload.get("property", &""))
				return property == &"block_rect" or property == &"component_endpoints" or property == &"story_height"
		return false


	func _geometry_signature() -> int:
		return _geometry_fingerprint(draft.capture())


	static func _geometry_fingerprint(source: ExteriorDraft.Snapshot) -> int:
		var geometry := ExteriorDraft.Snapshot.new()
		geometry.title = ""
		geometry.stories = source.copy_rows(source.stories)
		geometry.features = {}
		return geometry.fingerprint()


	func _on_document_changed() -> void:
		if not _ready:
			return
		features.invalidate()
		_reproject()


	func _on_selection_changed(_selection: Dictionary) -> void:
		editor_state_changed.emit()


	func _on_history_changed() -> void:
		editor_state_changed.emit()


	static func _issues_from(value: Variant) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		if value is Array:
			for raw in value as Array:
				if raw is Dictionary:
					out.append((raw as Dictionary).duplicate(true))
		return out





# --- view state --------------------------------------------------------------

@onready var model_root: Node3D = %ModelRoot
@onready var preview_root: Node3D = %PreviewRoot
@onready var studio_viewport: SubViewport = %StudioViewport
@onready var studio_camera: StudioCamera = %StudioCamera
@onready var view: Control = %View
@onready var panel_box: VBoxContainer = %PanelBox
@onready var title_label: Label = %Title
@onready var hint_label: Label = %Hint
@onready var discard_dialog: ConfirmationDialog = %DiscardDialog

var _session: StudioSession = null
var _view_input: StudioViewInput = null
var _hud_host: BuildingCreatorHudHost = null
var _hud_owned := false
var _open := false
var _speed_before := 1
var _orbiting := false
var _cutaway := false
var _syncing := false

var _chrome: Array[Control] = []
var _cost_value: Label = null
var _floor_value: Label = null
var _thickness_slider: HSlider = null
var _thickness_value: Label = null
var _height_slider: HSlider = null
var _height_value: Label = null
var _roof_option: OptionButton = null
var _facade_option: OptionButton = null
var _lot_option: OptionButton = null
var _snap_option: OptionButton = null
var _cutaway_toggle: CheckButton = null
var _isolate_toggle: CheckButton = null
var _add_floor_button: Button = null
var _duplicate_button: Button = null
var _delete_button: Button = null
var _delete_selection_button: Button = null
var _overlay_root: Node3D = null
## The block or run under the pointer while no gesture is live.
var _hover_pick: Dictionary = {}
## The feature tool's hover preview and its guide lines, drawn like a gesture.
var _hover_preview: Dictionary = {}
var _hover_guides: Array[Dictionary] = []


func _ready() -> void:
	visible = false
	title_label.text = "BUILDING STUDIO"
	hint_label.text = CONTROLS_HINT
	_build_grid(ExteriorAssembly.lot_preset(ExteriorAssembly.DEFAULT_LOT_ID)["bounds"])
	_style_card()
	_build_controls()
	_overlay_root = Node3D.new()
	_overlay_root.name = "SelectionOverlay"
	preview_root.get_parent().add_child(_overlay_root)
	# Fallback chrome, used only when no creator HUD host can bind the session
	# (headless probes, a Studio mounted without Main). The real HUD owns the
	# top bar, catalog and context panel, so this group must not double it —
	# `Panel` is the whole legacy settings column, not only its cost and action
	# blocks, so it hides with them.
	for chrome_name in ["Title", "Hint", "Panel"]:
		var chrome := get_node_or_null(chrome_name) as Control
		if chrome != null:
			_chrome.append(chrome)
	discard_dialog.confirmed.connect(close)
	discard_dialog.canceled.connect(_on_discard_canceled)
	studio_camera.apply()
	_mount_view_input()


func _mount_view_input() -> void:
	if view == null:
		return
	_view_input = StudioViewInput.new()
	_view_input.name = "StudioViewInput"
	add_child(_view_input)
	_view_input.bind(view, studio_viewport, studio_camera)
	_view_input.set_listening(false)
	_view_input.set_active(false)
	_view_input.tool_gesture.connect(_on_tool_gesture)
	_view_input.capture_cancelled.connect(_on_capture_cancelled)
	_view_input.frame_requested.connect(_on_frame_requested)
	# Zoom and orbit change how big a handle must be in metres.
	_view_input.view_changed.connect(_refresh_overlay)
	if not view.gui_input.is_connected(_on_view_gui_input):
		view.gui_input.connect(_on_view_gui_input)


# --- lifecycle ---------------------------------------------------------------


func open(blueprint: BuildingBlueprint = null) -> void:
	if _open:
		return
	_session = StudioSession.new(blueprint)
	_session.editor_state_changed.connect(_on_session_state)
	_session.place_requested.connect(_on_session_place_requested)
	_session.close_requested.connect(request_close)
	_session.view_requested.connect(_on_view_requested)
	_session.draft.document_changed.connect(_on_document_changed)
	_open = true
	_hover_pick = {}
	_speed_before = GameClock.get_speed_index()
	GameClock.set_speed(0)
	_set_district_hud_visible(false)
	visible = true
	title_label.text = "BUILDING STUDIO · %s" % _session.blueprint.name
	_build_grid(ExteriorAssembly.lot_preset(_session.lot_id)["bounds"])
	_sync_controls()
	_refresh_model_all()
	_update_cost()
	_apply_cutaway()
	_view_input.set_active(true)
	_view_input.set_story_plane_y(_session.story_base_y())
	_position_grid()
	_bind_hud()
	_frame_lot()
	_refresh_overlay()


func request_close() -> void:
	if not _open:
		return
	if _session != null and _session.history.is_dirty():
		_view_input.set_modal_open(true)
		discard_dialog.popup_centered()
		return
	close()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	if _view_input != null:
		_view_input.set_modal_open(false)
		_view_input.set_active(false)
	_unbind_hud()
	GameClock.set_speed(_speed_before)
	_set_district_hud_visible(true)
	if _session != null:
		if _session.draft.document_changed.is_connected(_on_document_changed):
			_session.draft.document_changed.disconnect(_on_document_changed)
		_session = null
	_clear_model()


func is_open() -> bool:
	return _open


func get_blueprint() -> BuildingBlueprint:
	return _session.blueprint if _session != null else null


func get_cost_text() -> String:
	return _cost_value.text if _cost_value != null else ""


func get_session() -> StudioSession:
	return _session


func save_and_place() -> void:
	if _session != null:
		_session.save_and_place()


# --- session signals ---------------------------------------------------------


func _on_session_state() -> void:
	if not _open or _session == null:
		return
	_sync_controls()
	_update_cost()
	_view_input.set_story_plane_y(_session.story_base_y())
	_position_grid()
	_apply_cutaway()
	_refresh_isolation()
	_refresh_overlay()


func _on_document_changed() -> void:
	if not _open or _session == null:
		return
	_refresh_model_all()
	_update_cost()
	_refresh_overlay()


func _on_session_place_requested(blueprint: BuildingBlueprint) -> void:
	place_requested.emit(blueprint)
	close()


func _on_discard_canceled() -> void:
	if _view_input != null:
		_view_input.set_modal_open(false)
	_bind_hud()


func _bind_hud() -> void:
	if _session == null:
		return
	var existing := BuildingCreatorHudHost.find_registered()
	_hud_host = existing if existing != null else BuildingCreatorHudHost.ensure(_studio_host())
	_hud_owned = existing == null
	if _hud_host != null:
		var bound := _hud_host.bind_session(_session)
		_set_chrome_visible(not bound)
	else:
		_set_chrome_visible(true)


func _set_chrome_visible(shown: bool) -> void:
	for chrome in _chrome:
		if is_instance_valid(chrome):
			chrome.visible = shown


func _unbind_hud() -> void:
	if _hud_host != null and is_instance_valid(_hud_host):
		_hud_host.unbind_session()
		if _hud_owned:
			_hud_host.queue_free()
	_hud_host = null
	_hud_owned = false
	_set_chrome_visible(true)


func _studio_host() -> Node:
	var tree := get_tree()
	if tree == null:
		return self
	var main := tree.current_scene
	if main == null:
		main = tree.root
	return main


# --- input -------------------------------------------------------------------


## The pre-BC2.1 orbit path, kept callable: BC1.3's regression test drives it
## directly, and it is still the fallback when the router cannot bind (a Studio
## host without a SubViewport camera). The Studio view routes through
## StudioViewInput, so this never competes with the tool gesture.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_orbiting = button.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					studio_camera.zoom_by(0.9)
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					studio_camera.zoom_by(1.1)
		accept_event()
	elif event is InputEventMouseMotion and _orbiting:
		var motion := event as InputEventMouseMotion
		studio_camera.orbit(motion.relative.x, motion.relative.y)
		accept_event()


func _on_view_gui_input(event: InputEvent) -> void:
	if _view_input == null or not _open:
		return
	var handled := _view_input.handle_input(event)
	if event is InputEventMouseMotion and not _view_input.is_capturing():
		_update_hover(_view_input.get_pointer_hit())
	if handled:
		view.accept_event()
		get_viewport().set_input_as_handled()


## Esc cancels a live gesture before anything else sees the key. The creator HUD
## also answers Esc (with request_close) and may sit later in the tree, so this
## runs in the _input pass, ahead of every _unhandled_input listener.
func _input(event: InputEvent) -> void:
	if not _open or _view_input == null or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if _view_input.is_capturing():
		_view_input.cancel_capture(&"escape")
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if _view_input != null and _view_input.handle_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		if key.keycode == KEY_ESCAPE:
			request_close()
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_DELETE or key.keycode == KEY_BACKSPACE:
			if _session != null and not _session.is_gesture_active() and not _text_input_has_focus():
				_session.delete_selection()
				get_viewport().set_input_as_handled()


func _text_input_has_focus() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


func _on_tool_gesture(phase: int, plane_hit: Dictionary, _viewport_pos: Vector2) -> void:
	if not _open or _session == null:
		return
	var hit := bool(plane_hit.get("hit", false))
	var point := Vector2.ZERO
	if hit:
		point = plane_hit["plane"]
	match phase:
		StudioViewInput.ToolPhase.PRESS:
			if not hit:
				return
			if not _session.can_edit_geometry():
				EventBus.toast.emit(1, _session.geometry_lock_reason())
				return
			var story := _session.active_story_row()
			var radius := _handle_radius()
			_session.tool.set_handle_radius(radius)
			var pick := StudioSelection.pick(story, point, _session.selected_object_id(), radius)
			if _session.tool_owner() == &"structure":
				_session.apply_pick(pick)
			_hover_pick = {}
			_hover_preview = {}
			_hover_guides = []
			# Select edits too: it moves blocks, moves runs and drags their ends.
			# On empty ground it opens no gesture. A feature tool opens its own.
			_session.begin_gesture(point, pick)
			_refresh_preview()
			_refresh_overlay()
		StudioViewInput.ToolPhase.DRAG:
			if not hit:
				return
			if _session.update_gesture(point):
				_refresh_preview()
		StudioViewInput.ToolPhase.RELEASE:
			if not _session.is_gesture_active():
				return
			var finished := _session.end_gesture(point if hit else null)
			_refresh_preview()
			if finished:
				_refresh_model_all()
				_update_cost()
			_refresh_overlay()


func _on_capture_cancelled(_reason: StringName, tool_capture: bool) -> void:
	if _session != null and tool_capture:
		_session.cancel_gesture()
		_refresh_preview()


func _on_frame_requested() -> void:
	_frame_lot()


func _on_view_requested(view_id: StringName) -> void:
	if studio_camera == null:
		return
	match view_id:
		&"frame_view":
			_frame_lot()
		&"top_view":
			studio_camera.top_view()
		&"oblique_view":
			studio_camera.oblique_view()
	_refresh_overlay()


# --- view --------------------------------------------------------------------


func _refresh_model_all() -> void:
	_clear_model()
	if _session == null:
		return
	var stories := _session.story_values()
	var options := _session.options()
	var elevation := 0.0
	for index in stories.size():
		var story: Dictionary = stories[index]
		var instance := MeshInstance3D.new()
		instance.name = "StoryMesh%d" % (index + 1)
		if _session.preview_uses_blueprint():
			instance.mesh = ExteriorAssembly.build_blueprint_story_mesh(
				_session.blueprint, index, elevation
			)
		else:
			instance.mesh = ExteriorAssembly.build_story_mesh(
				story, elevation, options, _session.blueprint_floor(index)
			)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		model_root.add_child(instance)
		elevation += float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT))
	_add_roof_preview()
	_refresh_isolation()


## The roof choice was priced but never drawn: the Studio showed open-topped
## walls whatever the Roof row said. Draw the projected blueprint's roof over
## the top story, the same generator the placed building uses.
func _add_roof_preview() -> void:
	if _session == null or _session.blueprint == null or _session.blueprint.floors.is_empty():
		return
	var mesh := RoofGenerator.build(_session.blueprint)
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var roof := MeshInstance3D.new()
	roof.name = ROOF_NODE
	roof.mesh = mesh
	roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	model_root.add_child(roof)


func _clear_model() -> void:
	for child in model_root.get_children():
		child.free()
	for child in preview_root.get_children():
		child.free()
	if _overlay_root != null:
		for child in _overlay_root.get_children():
			child.free()


## Story visibility from three rules: isolation hides every other story, the
## cutaway hides every story above the active one (and the roof), and the rest
## of the stories are dimmed so the active one reads first.
func _refresh_isolation() -> void:
	if _session == null:
		return
	var active_index := _session.draft.get_story_index(_session.active_story_id())
	var top_index := _session.draft.get_story_count() - 1
	for index in model_root.get_child_count():
		var node := model_root.get_child(index) as MeshInstance3D
		if node == null:
			continue
		if node.name == ROOF_NODE:
			var roof_hidden := (_session.isolated or _cutaway) and active_index != top_index
			node.visible = not roof_hidden
			node.transparency = 0.0 if active_index == top_index else DIMMED_TRANSPARENCY
			continue
		var hidden := (_session.isolated and index != active_index) or (_cutaway and index > active_index)
		node.visible = not hidden
		node.transparency = 0.0 if index == active_index else DIMMED_TRANSPARENCY


func _refresh_preview() -> void:
	for child in preview_root.get_children():
		child.free()
	if _session == null:
		return
	var preview: Dictionary = {}
	var guides: Array[Dictionary] = []
	if _session.is_gesture_active():
		preview = _session.gesture_preview()
		guides = _session.gesture_guides()
	else:
		preview = _hover_preview
		guides = _hover_guides
	if preview.is_empty():
		return
	var mesh := _build_preview_mesh(
		preview,
		guides,
		_session.story_base_y(),
		_session.active_story_height()
	)
	if mesh.get_surface_count() == 0:
		return
	var instance := MeshInstance3D.new()
	instance.name = "Preview"
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	preview_root.add_child(instance)


func _build_preview_mesh(
	preview: Dictionary,
	guides: Array[Dictionary],
	base_y: float,
	height: float
) -> ImmediateMesh:
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	var valid := bool(preview.get("valid", true))
	var color := PREVIEW_VALID if valid else PREVIEW_INVALID
	var lift := 0.03
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for guide in guides:
		var from: Vector2 = guide["from"]
		var to: Vector2 = guide["to"]
		mesh.surface_set_color(GUIDE_COLOR)
		mesh.surface_add_vertex(Vector3(from.x, base_y + lift, from.y))
		mesh.surface_add_vertex(Vector3(to.x, base_y + lift, to.y))
	if preview.has("rect"):
		var rect: Rect2 = preview["rect"]
		_add_rect_lines(mesh, rect, base_y + lift, height, color)
	elif preview.has("a") and preview.has("b"):
		_add_run_lines(mesh, preview["a"], preview["b"], base_y + lift, height, color)
	mesh.surface_end()
	return mesh


func _add_rect_lines(
	mesh: ImmediateMesh,
	rect: Rect2,
	base_y: float,
	height: float,
	color: Color
) -> void:
	var corners: Array[Vector2] = [
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	]
	mesh.surface_set_color(color)
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		mesh.surface_add_vertex(Vector3(a.x, base_y, a.y))
		mesh.surface_add_vertex(Vector3(b.x, base_y, b.y))
		mesh.surface_add_vertex(Vector3(a.x, base_y + height, a.y))
		mesh.surface_add_vertex(Vector3(a.x, base_y, a.y))
	for corner in corners:
		mesh.surface_add_vertex(Vector3(corner.x, base_y, corner.y))
		mesh.surface_add_vertex(Vector3(corner.x, base_y + height, corner.y))


func _add_run_lines(
	mesh: ImmediateMesh,
	a: Vector2,
	b: Vector2,
	base_y: float,
	height: float,
	color: Color
) -> void:
	mesh.surface_set_color(color)
	mesh.surface_add_vertex(Vector3(a.x, base_y, a.y))
	mesh.surface_add_vertex(Vector3(b.x, base_y, b.y))
	mesh.surface_add_vertex(Vector3(a.x, base_y + height, a.y))
	mesh.surface_add_vertex(Vector3(a.x, base_y, a.y))
	mesh.surface_add_vertex(Vector3(b.x, base_y + height, b.y))
	mesh.surface_add_vertex(Vector3(b.x, base_y, b.y))


func _frame_lot() -> void:
	if _session == null:
		return
	var layout: Dictionary = ExteriorAssembly.lot_preset(_session.lot_id)
	var bounds: Rect2 = layout["bounds"]
	var value := _session.value()
	var plan := _draft_bounds(value["stories"])
	if plan.size.x > 0.0 and plan.size.y > 0.0:
		bounds = plan
	studio_camera.frame_rect(bounds)


## Plan bounds of every block corner and run endpoint. An empty draft returns an
## empty rect, which _frame_lot() reads as "frame the lot".
func _draft_bounds(stories: Array) -> Rect2:
	var points: Array[Vector2] = []
	for raw in stories:
		if not (raw is Dictionary):
			continue
		var story: Dictionary = raw
		for block_raw in story.get("blocks", []) as Array:
			if not (block_raw is Dictionary):
				continue
			var rect_value: Variant = (block_raw as Dictionary).get("rect", null)
			if not (rect_value is Rect2):
				continue
			var rect: Rect2 = rect_value
			points.append(rect.position)
			points.append(Vector2(rect.end.x, rect.position.y))
			points.append(rect.end)
			points.append(Vector2(rect.position.x, rect.end.y))
		for component_raw in story.get("components", []) as Array:
			if not (component_raw is Dictionary):
				continue
			var component: Dictionary = component_raw
			for key in ["a", "b"]:
				var point_value: Variant = component.get(key, null)
				if point_value is Vector2:
					points.append(point_value)
	if points.is_empty():
		return Rect2()
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.merge(Rect2(point, Vector2.ZERO))
	return bounds


## The cutaway hides the stories above the active one (see _refresh_isolation).
## It used to move the camera's near plane, which slices the model on a slant
## across the screen instead of removing the stories above; the camera's own
## near-plane cut stays off.
func _apply_cutaway() -> void:
	if studio_camera == null:
		return
	if _session == null:
		studio_camera.set_cutaway(0.0, false)
		return
	var plane := _session.story_base_y() + _session.active_story_height()
	studio_camera.set_cutaway(plane, false)
	_refresh_isolation()


## The grid is the active story's work plane: it rises with the story being
## edited, so drawing on story 3 happens on a visible plane, not in mid-air.
func _position_grid() -> void:
	var grid := get_node_or_null("%Grid") as Node3D
	if grid == null or _session == null:
		return
	grid.position.y = _session.story_base_y()


## A handle's plan-space reach for about HANDLE_PIXELS on screen at the current
## zoom, never below the 0.45 m default.
func _handle_radius() -> float:
	if studio_camera == null:
		return StudioSelection.HANDLE_RADIUS
	var view_height := maxf(studio_camera.get_view_size().y, 1.0)
	var distance := maxf(studio_camera.orbit_distance, 0.1)
	var metres_per_pixel := 2.0 * distance * tan(deg_to_rad(studio_camera.fov) * 0.5) / view_height
	return clampf(
		maxf(StudioSelection.HANDLE_RADIUS, HANDLE_PIXELS * metres_per_pixel),
		MIN_HANDLE_RADIUS, MAX_HANDLE_RADIUS
	)


func _update_hover(hit: Dictionary) -> void:
	if _session == null:
		return
	if _session.tool_owner() == &"feature":
		var feature_preview: Dictionary = {}
		var feature_guides: Array[Dictionary] = []
		if bool(hit.get("hit", false)) and not _session.is_gesture_active():
			feature_preview = _session.hover_preview(hit["plane"])
			feature_guides = _session.hover_guides()
		if feature_preview != _hover_preview:
			_hover_preview = feature_preview
			_hover_guides = feature_guides
			_refresh_preview()
		return
	var next: Dictionary = {}
	if bool(hit.get("hit", false)) and not _session.tool.is_dragging():
		var pick := StudioSelection.pick(
			_session.active_story_row(), hit["plane"], _session.selected_object_id(), _handle_radius()
		)
		if not String(pick.get("id", &"")).is_empty():
			next = {"kind": pick["kind"], "id": pick["id"]}
	if next == _hover_pick:
		return
	_hover_pick = next
	_refresh_overlay()


## The selection outline with its handles, plus the hover outline. Drawn as
## unshaded lines that ignore depth, so a handle behind a wall is still grabbable
## by sight.
func _refresh_overlay() -> void:
	if _overlay_root == null:
		return
	for child in _overlay_root.get_children():
		child.free()
	if _session == null or not _open:
		return
	var story := _session.active_story_row()
	if story.is_empty():
		return
	var base_y := _session.story_base_y() + 0.04
	var height := _session.active_story_height()
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.render_priority = 1
	var drew := false
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	var hover_id := StringName(_hover_pick.get("id", &""))
	var block_id := _session.selected_object_id()
	var component_id := _session.selected_component_id()
	if hover_id != &"" and hover_id != block_id and hover_id != component_id:
		drew = _add_object_outline(mesh, story, hover_id, base_y, height, HOVER_COLOR) or drew
	if block_id != &"" and not _session.is_gesture_active():
		var block := StudioSelection.find_block(story, block_id)
		if not block.is_empty():
			var rect: Rect2 = block["rect"]
			_add_rect_lines(mesh, rect, base_y, height, SELECT_COLOR)
			var size := _handle_radius() * 0.5
			for row in StudioSelection.handle_points(rect):
				if int(row["handle"]) == StudioSelection.Handle.MOVE:
					continue
				_add_handle_marker(mesh, row["point"], base_y, size, HANDLE_COLOR)
			drew = true
	if component_id != &"" and not _session.is_gesture_active():
		var component := _session.draft.get_component(_session.active_story_id(), component_id)
		if not component.is_empty():
			var run_height := float(component.get("height", height))
			_add_run_lines(mesh, component["a"], component["b"], base_y, run_height, SELECT_COLOR)
			var size := _handle_radius() * 0.5
			_add_handle_marker(mesh, component["a"], base_y, size, HANDLE_COLOR)
			_add_handle_marker(mesh, component["b"], base_y, size, HANDLE_COLOR)
			drew = true
	if not drew:
		# An ImmediateMesh surface needs at least one vertex.
		mesh.surface_add_vertex(Vector3.ZERO)
		mesh.surface_add_vertex(Vector3.ZERO)
	mesh.surface_end()
	if not drew:
		return
	var instance := MeshInstance3D.new()
	instance.name = "Selection"
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay_root.add_child(instance)


func _add_object_outline(
	mesh: ImmediateMesh,
	story: Dictionary,
	object_id: StringName,
	base_y: float,
	height: float,
	color: Color
) -> bool:
	var block := StudioSelection.find_block(story, object_id)
	if not block.is_empty():
		_add_rect_lines(mesh, block["rect"], base_y, height, color)
		return true
	for raw in story.get("components", []) as Array:
		var component: Dictionary = raw
		if StringName(component.get("component_id", &"")) == object_id:
			_add_run_lines(mesh, component["a"], component["b"], base_y, float(component.get("height", height)), color)
			return true
	return false


## A small square on the story plane: the visible grip of a resize handle or a
## run end.
func _add_handle_marker(mesh: ImmediateMesh, point: Vector2, base_y: float, half: float, color: Color) -> void:
	var corners: Array[Vector2] = [
		point + Vector2(-half, -half),
		point + Vector2(half, -half),
		point + Vector2(half, half),
		point + Vector2(-half, half),
	]
	mesh.surface_set_color(color)
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		mesh.surface_add_vertex(Vector3(a.x, base_y, a.y))
		mesh.surface_add_vertex(Vector3(b.x, base_y, b.y))
	mesh.surface_set_color(SELECT_COLOR)
	mesh.surface_add_vertex(Vector3(corners[0].x, base_y, corners[0].y))
	mesh.surface_add_vertex(Vector3(corners[2].x, base_y, corners[2].y))
	mesh.surface_add_vertex(Vector3(corners[1].x, base_y, corners[1].y))
	mesh.surface_add_vertex(Vector3(corners[3].x, base_y, corners[3].y))


func _build_grid(bounds: Rect2) -> void:
	var grid_half_x := maxf(GRID_HALF_SIZE, absf(bounds.size.x) * 0.5)
	var grid_half_y := maxf(GRID_HALF_SIZE, absf(bounds.size.y) * 0.5)
	var immediate := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	immediate.surface_begin(Mesh.PRIMITIVE_LINES, material)
	var count_x := int(grid_half_x / GRID_STEP)
	var count_y := int(grid_half_y / GRID_STEP)
	for i in range(-count_x, count_x + 1):
		var color := Color(0.36, 0.42, 0.50) if i % 5 == 0 else Color(0.21, 0.24, 0.28)
		immediate.surface_set_color(color)
		immediate.surface_add_vertex(Vector3(float(i) * GRID_STEP, 0.0, -grid_half_y))
		immediate.surface_add_vertex(Vector3(float(i) * GRID_STEP, 0.0, grid_half_y))
	for i in range(-count_y, count_y + 1):
		var color := Color(0.36, 0.42, 0.50) if i % 5 == 0 else Color(0.21, 0.24, 0.28)
		immediate.surface_set_color(color)
		immediate.surface_add_vertex(Vector3(-grid_half_x, 0.0, float(i) * GRID_STEP))
		immediate.surface_add_vertex(Vector3(grid_half_x, 0.0, float(i) * GRID_STEP))
	immediate.surface_end()
	var grid := get_node_or_null("%Grid") as MeshInstance3D
	if grid != null:
		grid.mesh = immediate


# --- panel -------------------------------------------------------------------


## The card wears the creator HUD's theme (pearl buttons, glass panel), so the
## Studio does not show two visual languages side by side.
func _style_card() -> void:
	var card := get_node_or_null("Panel") as Control
	if card != null:
		card.theme = ThemeBuilder.build()
	if not resized.is_connected(_layout_card):
		resized.connect(_layout_card)
	_layout_card()


## The card grows with the window down to the creator catalog's reserve, so the
## settings, view and delete rows fit a 1366 x 768 window with little scrolling.
func _layout_card() -> void:
	var card := get_node_or_null("Panel") as Control
	if card == null or not is_inside_tree():
		return
	card.offset_bottom = maxf(CARD_MIN_BOTTOM, size.y - CARD_BOTTOM_RESERVE)


func _build_controls() -> void:
	panel_box.add_theme_constant_override("separation", CARD_SEPARATION)
	var intro := _label(CONTROLS_HINT, 11, MUTED_COLOR)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size.x = 260.0
	panel_box.add_child(intro)
	# The HUD top bar repeats the estimate; this block is the fallback readout.
	var cost_block := VBoxContainer.new()
	cost_block.add_theme_constant_override("separation", CARD_SEPARATION)
	panel_box.add_child(cost_block)
	_chrome.append(cost_block)
	cost_block.add_child(_section("ESTIMATED COST"))
	var cost_row := HBoxContainer.new()
	cost_block.add_child(cost_row)
	var caption := _label("Construction", 12, MUTED_COLOR)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cost_row.add_child(caption)
	_cost_value = _label("§ 0", 14, TEXT_COLOR)
	cost_row.add_child(_cost_value)

	_lot_option = OptionButton.new()
	for row in ExteriorAssembly.lot_presets():
		_lot_option.add_item(str(row["label"]))
	_lot_option.item_selected.connect(_on_lot_selected)
	panel_box.add_child(_setting_row("Lot", _lot_option))

	var story_row := HBoxContainer.new()
	story_row.add_theme_constant_override("separation", 4)
	story_row.add_child(_caption("Story"))
	story_row.add_child(_button("<", _on_floor_previous, false))
	_floor_value = _label("1 / 1", 12, TEXT_COLOR)
	_floor_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_floor_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_floor_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	story_row.add_child(_floor_value)
	story_row.add_child(_button(">", _on_floor_next, false))
	panel_box.add_child(story_row)

	var height := _slider_row("Height", ExteriorDraft.MIN_STORY_HEIGHT, ExteriorDraft.MAX_STORY_HEIGHT, 0.05, _on_height_changed)
	_height_slider = height.get("slider") as HSlider
	_height_value = height.get("value") as Label
	_height_slider.drag_started.connect(_on_slider_drag_started.bind(&"story_height"))
	_height_slider.drag_ended.connect(_on_slider_drag_ended)

	var floor_ops := HBoxContainer.new()
	floor_ops.add_theme_constant_override("separation", 4)
	panel_box.add_child(floor_ops)
	_add_floor_button = _button("Add floor", _on_add_floor)
	_duplicate_button = _button("Duplicate", _on_duplicate_floor)
	_delete_button = _button("Delete floor", _on_delete_floor)
	_add_floor_button.tooltip_text = "Add a 2.8 m story above the active one"
	_duplicate_button.tooltip_text = "Copy the active story, its height and everything on it, above it"
	_delete_button.tooltip_text = "Delete the active story"
	floor_ops.add_child(_add_floor_button)
	floor_ops.add_child(_duplicate_button)
	floor_ops.add_child(_delete_button)

	_snap_option = OptionButton.new()
	for step in StudioStructureTool.SNAP_STEPS:
		_snap_option.add_item("%.2f m" % step)
	_snap_option.item_selected.connect(_on_snap_selected)
	panel_box.add_child(_setting_row("Snap", _snap_option))

	var thickness := _slider_row("Thickness", MIN_THICKNESS, MAX_THICKNESS, 0.01, _on_thickness_changed)
	_thickness_slider = thickness.get("slider") as HSlider
	_thickness_value = thickness.get("value") as Label
	_thickness_slider.drag_started.connect(_on_slider_drag_started.bind(&"set_wall_thickness"))
	_thickness_slider.drag_ended.connect(_on_slider_drag_ended)

	_roof_option = OptionButton.new()
	for label in BuildingBlueprint.roof_labels():
		_roof_option.add_item(label)
	_roof_option.item_selected.connect(_on_roof_selected)
	panel_box.add_child(_setting_row("Roof", _roof_option))

	_facade_option = OptionButton.new()
	for label in FACADE_LABELS:
		_facade_option.add_item(label)
	_facade_option.item_selected.connect(_on_facade_selected)
	panel_box.add_child(_setting_row("Facade", _facade_option))

	var view_row := HBoxContainer.new()
	view_row.add_theme_constant_override("separation", 4)
	panel_box.add_child(view_row)
	_cutaway_toggle = CheckButton.new()
	_cutaway_toggle.text = "Cutaway"
	_cutaway_toggle.tooltip_text = "Hide the stories above the active one"
	_cutaway_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cutaway_toggle.toggled.connect(_on_cutaway_toggled)
	view_row.add_child(_cutaway_toggle)
	_isolate_toggle = CheckButton.new()
	_isolate_toggle.text = "Isolate"
	_isolate_toggle.tooltip_text = "Isolate active story"
	_isolate_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_isolate_toggle.toggled.connect(_on_isolate_toggled)
	view_row.add_child(_isolate_toggle)

	# The camera keys, as buttons: F / T / O were invisible without them.
	var camera_row := HBoxContainer.new()
	camera_row.add_theme_constant_override("separation", 4)
	panel_box.add_child(camera_row)
	camera_row.add_child(_caption("View"))
	var frame := _button("Frame", _on_view_requested.bind(&"frame_view"))
	frame.tooltip_text = "Frame the building (F)"
	camera_row.add_child(frame)
	var top := _button("Top", _on_view_requested.bind(&"top_view"))
	top.tooltip_text = "Top view (T)"
	camera_row.add_child(top)
	var oblique := _button("3/4", _on_view_requested.bind(&"oblique_view"))
	oblique.tooltip_text = "3/4 view (O)"
	camera_row.add_child(oblique)

	_delete_selection_button = _button("Delete selected", _on_delete_selection)
	_delete_selection_button.tooltip_text = "Delete the selected block or wall (Del)"
	panel_box.add_child(_delete_selection_button)

	# The bound HUD owns these actions; the card keeps them for the fallback path.
	var actions_block := VBoxContainer.new()
	actions_block.add_theme_constant_override("separation", CARD_SEPARATION)
	panel_box.add_child(actions_block)
	_chrome.append(actions_block)
	actions_block.add_child(_button("Save to Library", _on_save))
	actions_block.add_child(_button("Save & Place", save_and_place))
	actions_block.add_child(_button("Close", request_close))


func _section(text: String) -> Label:
	var label := _label(text, 11, SECTION_COLOR)
	label.add_theme_constant_override("outline_size", 0)
	return label


## The fixed-width caption that starts a card row.
func _caption(text: String) -> Label:
	var label := _label(text, 11, SECTION_COLOR)
	label.custom_minimum_size.x = CARD_LABEL_WIDTH
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


## One setting on one row: caption on the left, the control filling the rest.
func _setting_row(caption_text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(_caption(caption_text))
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	return row


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _button(text: String, callback: Callable, expand: bool = true) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", CARD_FONT_SIZE)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_SHRINK_CENTER
	button.pressed.connect(callback)
	return button


## A slider row: caption, slider, then the value, so it costs one line.
func _slider_row(
	caption_text: String,
	minimum: float,
	maximum: float,
	step: float,
	callback: Callable
) -> Dictionary:
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(callback)
	var value_label := _label("", 11, TEXT_COLOR)
	value_label.custom_minimum_size.x = 44.0
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := _setting_row(caption_text, slider)
	row.add_child(value_label)
	panel_box.add_child(row)
	return {"slider": slider, "value": value_label}


# --- panel handlers ----------------------------------------------------------


func _on_thickness_changed(value: float) -> void:
	if _syncing or _session == null:
		return
	_session.set_wall_thickness(value)
	_refresh_value_labels()


func _on_height_changed(value: float) -> void:
	if _syncing or _session == null:
		return
	_session.set_story_height(value)


## One drag of a slider is one undo entry, however many values it passes.
func _on_slider_drag_started(label: StringName) -> void:
	if _session != null:
		_session.begin_slider_drag(label)


func _on_slider_drag_ended(_value_changed: bool) -> void:
	if _session != null:
		_session.end_slider_drag()


func _on_delete_selection() -> void:
	if _session != null:
		_session.delete_selection()


func _on_roof_selected(index: int) -> void:
	if _syncing or _session == null:
		return
	_session.set_roof(index)


func _on_facade_selected(index: int) -> void:
	if _syncing or _session == null:
		return
	_session.set_facade(FACADE_IDS[clampi(index, 0, FACADE_IDS.size() - 1)])


func _on_lot_selected(index: int) -> void:
	if _syncing or _session == null:
		return
	var presets := ExteriorAssembly.lot_presets()
	if index < 0 or index >= presets.size():
		return
	_session.set_lot(StringName(presets[index]["id"]))
	var bounds: Rect2 = presets[index]["bounds"]
	_build_grid(bounds)
	_frame_lot()


func _on_snap_selected(index: int) -> void:
	if _syncing or _session == null:
		return
	if index < 0 or index >= StudioStructureTool.SNAP_STEPS.size():
		return
	_session.set_snap_step(StudioStructureTool.SNAP_STEPS[index])


func _on_cutaway_toggled(pressed: bool) -> void:
	_cutaway = pressed
	_apply_cutaway()


func _on_isolate_toggled(pressed: bool) -> void:
	if _syncing or _session == null:
		return
	_session.set_isolated(pressed)
	_refresh_isolation()


func _on_floor_previous() -> void:
	if _session == null:
		return
	_session.select_story_by_index(_session.draft.get_story_index(_session.active_story_id()) - 1)


func _on_floor_next() -> void:
	if _session == null:
		return
	_session.select_story_by_index(_session.draft.get_story_index(_session.active_story_id()) + 1)


func _on_add_floor() -> void:
	if _session == null:
		return
	_session.add_floor(DEFAULT_NEW_FLOOR_HEIGHT)


func _on_duplicate_floor() -> void:
	if _session == null:
		return
	_session.duplicate_story()


func _on_delete_floor() -> void:
	if _session == null:
		return
	_session.remove_story()


func _on_save() -> void:
	if _session == null:
		return
	_session.save_to_library()


func _update_cost() -> void:
	if _cost_value == null:
		return
	var cents := 0
	if _session != null:
		cents = _session.estimated_cents
	if _cost_value.text == EconomyManager.format_cents(cents):
		return
	_cost_value.text = EconomyManager.format_cents(cents)


func _sync_controls() -> void:
	if _session == null or _floor_value == null:
		return
	_syncing = true
	var ids := _session.draft.get_story_ids()
	var index := _session.draft.get_story_index(_session.active_story_id())
	_floor_value.text = "%d / %d" % [index + 1, ids.size()]
	_height_slider.value = _session.active_story_height()
	_thickness_slider.value = _session.wall_thickness
	_roof_option.select(_session.roof_type)
	_facade_option.select(maxi(0, FACADE_IDS.find(_session.facade)))
	var presets := ExteriorAssembly.lot_presets()
	for i in presets.size():
		if StringName(presets[i]["id"]) == _session.lot_id:
			_lot_option.select(i)
			break
	var snap_index := StudioStructureTool.SNAP_STEPS.find(_session.tool.get_snap_step())
	_snap_option.select(maxi(0, snap_index))
	_cutaway_toggle.set_pressed_no_signal(_cutaway)
	_isolate_toggle.set_pressed_no_signal(_session.isolated)
	# A shell the draft cannot rebuild keeps its real shape: the geometry controls
	# are visibly unavailable instead of failing mute.
	var locked := not _session.can_edit_geometry()
	_height_slider.editable = not locked
	if _add_floor_button != null:
		_add_floor_button.disabled = locked
	if _duplicate_button != null:
		_duplicate_button.disabled = locked
	if _delete_button != null:
		_delete_button.disabled = locked
	if _delete_selection_button != null:
		var selection := _session.draft.get_selection()
		_delete_selection_button.disabled = locked or String(selection.get("id", "")).is_empty()
	_syncing = false
	_refresh_value_labels()


func _refresh_value_labels() -> void:
	if _session == null:
		return
	if _height_value != null:
		_height_value.text = "%.2f m" % _session.active_story_height()
	if _thickness_value != null:
		_thickness_value.text = "%.2f m" % _session.wall_thickness


func _set_district_hud_visible(value: bool) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var main := tree.current_scene
	var hud: Node = null
	if main != null:
		hud = main.get_node_or_null("%HUD")
	if hud == null:
		hud = tree.root.find_child("HUD", true, false)
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = value
