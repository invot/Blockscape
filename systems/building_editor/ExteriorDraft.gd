class_name ExteriorDraft
extends RefCounted
## One authored exterior shell for a Building Creator session (BC1.2).
##
## Owns value data only: a title, stories, each story's blocks and standalone
## components, and the reserved feature buckets from docs/building-creator/DESIGN.md.
## There are no nodes, no Resources and no money here; the session keeps the only
## copy and another system sees state only through capture()/restore().
##
## Plan coordinates are XZ in metres. A block is a Rect2 in plan space. A standalone
## component is one straight run of kind &"wall", &"half_wall" or &"fence". Ids are
## StringName values minted by Ids.next(); they are never rebuilt from geometry, so
## duplicate, undo and redo keep identity.
##
## Session state (active story, tab, tool, selection) is not document state: it is
## never captured and never undone. The dirty flag belongs to ExteriorDraftHistory.
##
## Persistence is deliberately absent: existing blueprint serialisation and the
## city command stack are later tasks (BC4.3, BC5.1).

signal document_changed()
signal selection_changed(selection: Dictionary)
signal session_state_changed()

const MAX_STORIES := 20
const MIN_STORY_HEIGHT := 2.0
const MAX_STORY_HEIGHT := 8.0
const DEFAULT_STORY_HEIGHT := 2.8
const MAX_BLOCKS_PER_STORY := 256
const MAX_COMPONENTS_PER_STORY := 256
const MIN_BLOCK_SIZE := 0.25
const MIN_COMPONENT_LENGTH := 0.25
const MAX_TITLE_LENGTH := 80
const MAX_ID_LENGTH := 48
const WALL_THICKNESS := 0.2
const HALF_WALL_THICKNESS := 0.15
const FENCE_THICKNESS := 0.08
const HALF_WALL_HEIGHT := 1.1
const FENCE_HEIGHT := 1.8
const MIN_COMPONENT_HEIGHT := 0.2
const MAX_COMPONENT_HEIGHT := MAX_STORY_HEIGHT
const MIN_COMPONENT_THICKNESS := 0.02
const MAX_COMPONENT_THICKNESS := 1.0

## DESIGN.md catalog tabs. "structure" owns blocks and standalone components; the
## rest are reserved buckets that later waves fill.
const TAB_IDS: Array[StringName] = [
	&"structure", &"roofs", &"openings", &"finishes", &"details", &"site", &"templates",
]
const COMPONENT_KINDS: Array[StringName] = [&"wall", &"half_wall", &"fence"]
const SESSION_MODES: Array[StringName] = [&"studio", &"live_lot"]
## Reserved per-story feature buckets (DESIGN.md: roofs, openings, finishes, details).
const STORY_FEATURE_IDS: Array[StringName] = [&"roofs", &"openings", &"finishes", &"details"]
## Reserved draft-level feature buckets (DESIGN.md: site).
const DRAFT_FEATURE_IDS: Array[StringName] = [&"site"]


## Typed restore boundary. The contents are value data only: String, StringName,
## float, Rect2, Vector2, Array and Dictionary. There is never a Resource or a Node
## in here, so a stored snapshot survives a reload and cannot alias live data.
class Snapshot extends RefCounted:
	var title: String = ""
	var stories: Array[Dictionary] = []
	var features: Dictionary = {}

	var _fingerprint := 0
	var _sealed := false

	## Deep copy, so a caller can hand out or keep a snapshot without giving away
	## the one it owns.
	func copy() -> Snapshot:
		var clone := Snapshot.new()
		clone.title = title
		clone.stories = copy_rows(stories)
		clone.features = features.duplicate(true)
		clone._fingerprint = fingerprint()
		clone._sealed = true
		return clone

	## Value equality on the sealed fingerprint. Dictionary key order is not part
	## of the value; array order is. Treat a snapshot as immutable after capture:
	## a caller that edits one must not reuse its fingerprint.
	func matches(other: Snapshot) -> bool:
		if other == null:
			return false
		return fingerprint() == other.fingerprint()

	## One hash of the whole value tree, computed once per snapshot. Comparison,
	## the dirty flag and the gesture no-op test all use it, so an edit never
	## serialises the document twice.
	func fingerprint() -> int:
		if not _sealed:
			_fingerprint = hash(var_to_bytes(canonical_value({
				"title": title,
				"stories": stories,
				"features": features,
			})))
			_sealed = true
		return _fingerprint

	func copy_rows(rows: Array[Dictionary]) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for row in rows:
			out.append(row.duplicate(true))
		return out

	## Order-free form: a key's insertion position is not part of the value.
	func canonical_value(value: Variant) -> Variant:
		if value is Dictionary:
			var source: Dictionary = value
			var keys: Array = source.keys()
			keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
			var out := {}
			for key in keys:
				out[key] = canonical_value(source[key])
			return out
		if value is Array:
			var rows: Array = []
			for row in value as Array:
				rows.append(canonical_value(row))
			return rows
		return value


var _title := "Untitled exterior"
var _stories: Array[Dictionary] = []
var _features: Dictionary = {}
var _active_story_id: StringName = &""
var _tab_id: StringName = &"structure"
var _tool_id: StringName = &"block"
var _session_mode: StringName = &"studio"
var _selection: Dictionary = {}


func _init() -> void:
	_title = "Untitled exterior"
	_features = _empty_features(DRAFT_FEATURE_IDS)
	_stories.append(_make_story())
	_active_story_id = StringName(_stories[0]["story_id"])
	_selection = {}


# --- document identity -------------------------------------------------------


func get_title() -> String:
	return _title


func set_title(value: String) -> bool:
	var trimmed := value.strip_edges()
	if trimmed.is_empty() or trimmed.length() > MAX_TITLE_LENGTH:
		return false
	if trimmed == _title:
		return true
	_title = trimmed
	document_changed.emit()
	return true


# --- stories -----------------------------------------------------------------


func get_story_count() -> int:
	return _stories.size()


func get_story_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for story in _stories:
		ids.append(StringName(story["story_id"]))
	return ids


func get_story_index(story_id: StringName) -> int:
	for index in _stories.size():
		if StringName(_stories[index]["story_id"]) == story_id:
			return index
	return -1


func has_story(story_id: StringName) -> bool:
	return get_story_index(story_id) >= 0


func get_active_story_id() -> StringName:
	return _active_story_id


## A display copy: stored fields plus index, label and cumulative elevation.
func get_story(story_id: StringName) -> Dictionary:
	var index := get_story_index(story_id)
	if index < 0:
		return {}
	return _story_view(index)


## Every story as a display copy, in bottom-to-top order.
func get_stories() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index in _stories.size():
		rows.append(_story_view(index))
	return rows


## Metres of built height below this story. Follows the current order, so a moved
## story reports its new base.
func get_story_elevation(story_id: StringName) -> float:
	var index := get_story_index(story_id)
	if index < 0:
		return 0.0
	var elevation := 0.0
	for below in index:
		elevation += float(_stories[below]["height"])
	return elevation


func get_height_total() -> float:
	var total := 0.0
	for story in _stories:
		total += float(story["height"])
	return total


## Append above `above_story_id` (or at the end for an empty id). Returns the new
## story id, or &"" at the 20-story limit or for an unknown anchor.
func add_story(above_story_id: StringName = &"") -> StringName:
	if _stories.size() >= MAX_STORIES:
		return &""
	var index := _stories.size()
	if not String(above_story_id).is_empty():
		var above := get_story_index(above_story_id)
		if above < 0:
			return &""
		index = above + 1
	var story := _make_story()
	_stories.insert(index, story)
	_active_story_id = StringName(story["story_id"])
	document_changed.emit()
	return _active_story_id


## Deep copy of one story with fresh ids for the story and every object in it.
## The feature buckets are opaque this wave, so every id field inside them is
## re-minted with the same prefix: a copy never shares an identity with its
## source. Returns &"" when the source is unknown or the draft is at 20 stories.
func duplicate_story(story_id: StringName, above: bool = true) -> StringName:
	if _stories.size() >= MAX_STORIES:
		return &""
	var source_index := get_story_index(story_id)
	if source_index < 0:
		return &""
	var source := _stories[source_index]
	var copy := _make_story()
	copy["height"] = float(source["height"])
	copy["features"] = _copy_features_reminting_ids(source["features"])
	var copy_blocks: Array = copy["blocks"]
	for raw in source["blocks"]:
		var block: Dictionary = raw
		copy_blocks.append({
			"block_id": Ids.next(&"block"),
			"rect": Rect2(block["rect"]),
		})
	var copy_components: Array = copy["components"]
	for raw in source["components"]:
		var component: Dictionary = raw
		var repeated := _make_component(
			StringName(component["kind"]),
			component["a"],
			component["b"],
			float(source["height"])
		)
		# A duplicate is an exact copy: a custom run height or thickness survives,
		# not only the kind's default.
		repeated["height"] = float(component.get("height", repeated["height"]))
		repeated["thickness"] = float(component.get("thickness", repeated["thickness"]))
		copy_components.append(repeated)
	var index := source_index + (1 if above else 0)
	_stories.insert(index, copy)
	_active_story_id = StringName(copy["story_id"])
	document_changed.emit()
	return _active_story_id


## Remove a story. The last story always stays. A selection on the removed story
## or one of its objects is cleared.
func remove_story(story_id: StringName) -> bool:
	if _stories.size() <= 1:
		return false
	var index := get_story_index(story_id)
	if index < 0:
		return false
	_stories.remove_at(index)
	var selection_cleared := _selection_targets_story(story_id)
	if _active_story_id == story_id:
		var fallback: Dictionary = _stories[clampi(index, 0, _stories.size() - 1)]
		_active_story_id = StringName(fallback["story_id"])
	if selection_cleared:
		_selection = {}
	document_changed.emit()
	if selection_cleared:
		selection_changed.emit(get_selection())
	return true


## Reorder without changing any id. The target index is clamped.
func move_story(story_id: StringName, to_index: int) -> bool:
	var index := get_story_index(story_id)
	if index < 0:
		return false
	var target := clampi(to_index, 0, _stories.size() - 1)
	if target == index:
		return true
	var story := _stories[index]
	_stories.remove_at(index)
	_stories.insert(target, story)
	document_changed.emit()
	return true


## Clamp into [MIN_STORY_HEIGHT, MAX_STORY_HEIGHT]. Full standalone walls follow
## the story height; half walls and fences keep their authored height.
func set_story_height(story_id: StringName, height: float) -> bool:
	var index := get_story_index(story_id)
	if index < 0 or not is_finite(height):
		return false
	var clamped := clampf(height, MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
	var story := _stories[index]
	if is_equal_approx(float(story["height"]), clamped):
		return true
	story["height"] = clamped
	var components: Array = story["components"]
	for raw in components:
		var component: Dictionary = raw
		if StringName(component["kind"]) == &"wall":
			component["height"] = clamped
	document_changed.emit()
	return true


# --- selection and session state --------------------------------------------


func get_selection() -> Dictionary:
	return _selection.duplicate(true)


func clear_selection() -> bool:
	if _selection.is_empty():
		return false
	_selection = {}
	selection_changed.emit(get_selection())
	return true


func select_story(story_id: StringName) -> bool:
	if not has_story(story_id):
		return false
	if _active_story_id == story_id:
		return true
	_active_story_id = story_id
	session_state_changed.emit()
	return true


## Select a story, block or component. The story defaults to the active one.
func select_object(kind: StringName, object_id: StringName, story_id: StringName = &"") -> bool:
	if String(object_id).is_empty():
		return false
	var resolved_story := story_id if not String(story_id).is_empty() else _active_story_id
	match kind:
		&"story":
			if not has_story(object_id):
				return false
			resolved_story = object_id
		&"block":
			if not _has_block(resolved_story, object_id):
				return false
		&"component":
			if not _has_component(resolved_story, object_id):
				return false
		_:
			return false
	var next := {"kind": kind, "id": object_id, "story_id": resolved_story}
	if next == _selection:
		return true
	_selection = next
	selection_changed.emit(get_selection())
	return true


func get_session_mode() -> StringName:
	return _session_mode


func set_session_mode(mode: StringName) -> bool:
	if not SESSION_MODES.has(mode):
		return false
	if _session_mode == mode:
		return true
	_session_mode = mode
	session_state_changed.emit()
	return true


func get_tab_id() -> StringName:
	return _tab_id


func select_tab(tab_id: StringName) -> bool:
	if not TAB_IDS.has(tab_id):
		return false
	if _tab_id == tab_id:
		return true
	_tab_id = tab_id
	session_state_changed.emit()
	return true


func get_tool_id() -> StringName:
	return _tool_id


## Tool ids belong to the catalog (BC2.1 onward), so any non-empty id is accepted.
func select_tool(tool_id: StringName) -> bool:
	if String(tool_id).is_empty() or String(tool_id).length() > MAX_ID_LENGTH:
		return false
	if _tool_id == tool_id:
		return true
	_tool_id = tool_id
	session_state_changed.emit()
	return true


## The HUD view from DESIGN.md, without history flags: ExteriorDraftHistory
## .get_editor_snapshot() adds can_undo, can_redo and dirty, and that is the view
## the session exposes. A draft alone cannot know the history.
func get_editor_snapshot() -> Dictionary:
	return {
		"session_mode": _session_mode,
		"tab_id": _tab_id,
		"tool_id": _tool_id,
		"story_id": _active_story_id,
		"stories": get_stories(),
		"selection": get_selection(),
		"catalog": [],
		"issues": [],
		"estimated_cents": 0,
		"apply_quote": {},
		"can_apply": false,
		"title": _title,
		"story_count": _stories.size(),
	}


# --- blocks ------------------------------------------------------------------


func get_blocks(story_id: StringName) -> Array[Dictionary]:
	var story := _story_ref(story_id)
	if story.is_empty():
		return []
	var out: Array[Dictionary] = []
	for raw in story["blocks"]:
		out.append((raw as Dictionary).duplicate(true))
	return out


func get_block(story_id: StringName, block_id: StringName) -> Dictionary:
	var story := _story_ref(story_id)
	if story.is_empty():
		return {}
	for raw in story["blocks"]:
		var block: Dictionary = raw
		if StringName(block["block_id"]) == block_id:
			return block.duplicate(true)
	return {}


## Add a plan rectangle. Corners are stored as given (the input controller snaps);
## a negative size is normalised. Returns the new id, or &"" when refused.
func add_block(story_id: StringName, rect: Rect2) -> StringName:
	var story := _story_ref(story_id)
	if story.is_empty():
		return &""
	var blocks: Array = story["blocks"]
	if blocks.size() >= MAX_BLOCKS_PER_STORY:
		return &""
	var normalized := rect.abs()
	if not _is_valid_block_rect(normalized):
		return &""
	var block := {"block_id": Ids.next(&"block"), "rect": normalized}
	blocks.append(block)
	document_changed.emit()
	return StringName(block["block_id"])


func set_block_rect(story_id: StringName, block_id: StringName, rect: Rect2) -> bool:
	var story := _story_ref(story_id)
	if story.is_empty():
		return false
	var blocks: Array = story["blocks"]
	for raw in blocks:
		var block: Dictionary = raw
		if StringName(block["block_id"]) != block_id:
			continue
		var normalized := rect.abs()
		if not _is_valid_block_rect(normalized):
			return false
		if block["rect"] == normalized:
			return true
		block["rect"] = normalized
		document_changed.emit()
		return true
	return false


func remove_block(story_id: StringName, block_id: StringName) -> bool:
	var story := _story_ref(story_id)
	if story.is_empty():
		return false
	var blocks: Array = story["blocks"]
	for index in blocks.size():
		var block: Dictionary = blocks[index]
		if StringName(block["block_id"]) != block_id:
			continue
		blocks.remove_at(index)
		var selection_cleared := _selection_targets(&"block", block_id, story_id)
		if selection_cleared:
			_selection = {}
		document_changed.emit()
		if selection_cleared:
			selection_changed.emit(get_selection())
		return true
	return false


# --- standalone components ---------------------------------------------------


func get_components(story_id: StringName) -> Array[Dictionary]:
	var story := _story_ref(story_id)
	if story.is_empty():
		return []
	var out: Array[Dictionary] = []
	for raw in story["components"]:
		out.append((raw as Dictionary).duplicate(true))
	return out


func get_component(story_id: StringName, component_id: StringName) -> Dictionary:
	var story := _story_ref(story_id)
	if story.is_empty():
		return {}
	for raw in story["components"]:
		var component: Dictionary = raw
		if StringName(component["component_id"]) == component_id:
			return component.duplicate(true)
	return {}


## Add one straight run. A full wall takes the story height; a half wall and a
## fence take their fixed height. Returns the new id, or &"" when refused.
func add_component(story_id: StringName, kind: StringName, a: Vector2, b: Vector2) -> StringName:
	var story := _story_ref(story_id)
	if story.is_empty():
		return &""
	if not COMPONENT_KINDS.has(kind):
		return &""
	if not _is_valid_run(a, b):
		return &""
	var components: Array = story["components"]
	if components.size() >= MAX_COMPONENTS_PER_STORY:
		return &""
	var component := _make_component(kind, a, b, float(story["height"]))
	components.append(component)
	document_changed.emit()
	return StringName(component["component_id"])


func set_component_endpoints(story_id: StringName, component_id: StringName, a: Vector2, b: Vector2) -> bool:
	var story := _story_ref(story_id)
	if story.is_empty():
		return false
	if not _is_valid_run(a, b):
		return false
	var components: Array = story["components"]
	for raw in components:
		var component: Dictionary = raw
		if StringName(component["component_id"]) != component_id:
			continue
		if component["a"] == a and component["b"] == b:
			return true
		component["a"] = a
		component["b"] = b
		document_changed.emit()
		return true
	return false


func remove_component(story_id: StringName, component_id: StringName) -> bool:
	var story := _story_ref(story_id)
	if story.is_empty():
		return false
	var components: Array = story["components"]
	for index in components.size():
		var component: Dictionary = components[index]
		if StringName(component["component_id"]) != component_id:
			continue
		components.remove_at(index)
		var selection_cleared := _selection_targets(&"component", component_id, story_id)
		if selection_cleared:
			_selection = {}
		document_changed.emit()
		if selection_cleared:
			selection_changed.emit(get_selection())
		return true
	return false


# --- reserved feature buckets ------------------------------------------------


## The reserved per-story buckets, deep-copied. Later waves fill them; this one
## only defines and preserves their shape.
func get_story_features(story_id: StringName) -> Dictionary:
	var story := _story_ref(story_id)
	if story.is_empty():
		return {}
	return (story["features"] as Dictionary).duplicate(true)


func get_draft_features() -> Dictionary:
	return _features.duplicate(true)


# --- intents -----------------------------------------------------------------


## One named edit with a value payload. A refused intent changes nothing, so a
## caller can treat false as "clean refusal". Session intents never dirty the
## document; ExteriorDraftHistory decides which intents are undoable.
func apply_intent(action: StringName, payload: Dictionary = {}) -> bool:
	match action:
		&"select_tab":
			return select_tab(StringName(payload.get("tab_id", &"")))
		&"select_tool":
			return select_tool(StringName(payload.get("tool_id", &"")))
		&"select_story":
			return select_story(StringName(payload.get("story_id", &"")))
		&"select_object":
			return select_object(
				StringName(payload.get("kind", &"")),
				StringName(payload.get("id", &"")),
				StringName(payload.get("story_id", _active_story_id))
			)
		&"add_story":
			var above := StringName(payload.get("above", &""))
			if not String(above).is_empty() and not has_story(above):
				return false
			return not String(add_story(above)).is_empty()
		&"duplicate_story":
			return not String(duplicate_story(
				StringName(payload.get("story_id", _active_story_id)),
				bool(payload.get("above", true))
			)).is_empty()
		&"remove_story":
			return remove_story(StringName(payload.get("story_id", _active_story_id)))
		&"move_story":
			if not payload.has("index") or not (payload["index"] is int):
				return false
			var target_index := int(payload["index"])
			if target_index < 0:
				return false
			return move_story(StringName(payload.get("story_id", _active_story_id)), target_index)
		&"add_block":
			var rect_value: Variant = payload.get("rect")
			if not (rect_value is Rect2):
				return false
			return not String(add_block(
				StringName(payload.get("story_id", _active_story_id)),
				rect_value
			)).is_empty()
		&"remove_block":
			return remove_block(
				StringName(payload.get("story_id", _active_story_id)),
				StringName(payload.get("object_id", &""))
			)
		&"add_component":
			var a_value: Variant = payload.get("a")
			var b_value: Variant = payload.get("b")
			if not (a_value is Vector2) or not (b_value is Vector2):
				return false
			return not String(add_component(
				StringName(payload.get("story_id", _active_story_id)),
				StringName(payload.get("kind", &"")),
				a_value,
				b_value
			)).is_empty()
		&"remove_component":
			return remove_component(
				StringName(payload.get("story_id", _active_story_id)),
				StringName(payload.get("object_id", &""))
			)
		&"set_property":
			return _apply_set_property(payload)
		_:
			return false


func _apply_set_property(payload: Dictionary) -> bool:
	var property := StringName(payload.get("property", &""))
	var story_id := StringName(payload.get("story_id", _active_story_id))
	var object_id := StringName(payload.get("object_id", &""))
	var value: Variant = payload.get("value")
	match property:
		&"title":
			if not (value is String):
				return false
			return set_title(value)
		&"story_height":
			var height := _as_number(value)
			if is_nan(height):
				return false
			return set_story_height(story_id, height)
		&"block_rect":
			if not (value is Rect2):
				return false
			return set_block_rect(story_id, object_id, value)
		&"component_endpoints":
			if not (value is Dictionary):
				return false
			var endpoints: Dictionary = value
			var a_value: Variant = endpoints.get("a")
			var b_value: Variant = endpoints.get("b")
			if not (a_value is Vector2) or not (b_value is Vector2):
				return false
			return set_component_endpoints(story_id, object_id, a_value, b_value)
		_:
			return false


# --- snapshot / restore ------------------------------------------------------


func capture() -> Snapshot:
	var snapshot := Snapshot.new()
	snapshot.title = _title
	snapshot.stories = snapshot.copy_rows(_stories)
	snapshot.features = _features.duplicate(true)
	snapshot.fingerprint()
	return snapshot


## Replace the document with a stored snapshot. A malformed snapshot is refused
## whole; the draft never half-restores. The snapshot is deep-copied in, so later
## edits cannot mutate the stored history entry. Session state is reconciled,
## never overwritten.
func restore(snapshot: Snapshot) -> bool:
	if snapshot == null or not _validate_snapshot(snapshot):
		return false
	# set_title() stores a trimmed value, so a restore must trim too. Otherwise a
	# padded stored title makes the next set_title() look like a real edit.
	_title = snapshot.title.strip_edges()
	_stories = snapshot.copy_rows(snapshot.stories)
	_features = _normalize_buckets(snapshot.features, DRAFT_FEATURE_IDS)
	for story in _stories:
		story["features"] = _normalize_buckets(story["features"], STORY_FEATURE_IDS)
	_observe_restored_ids()
	if not has_story(_active_story_id):
		_active_story_id = StringName(_stories[0]["story_id"])
	var selection_cleared := false
	if not _selection.is_empty() and not _selection_is_valid():
		_selection = {}
		selection_cleared = true
	if selection_cleared:
		selection_changed.emit(get_selection())
	document_changed.emit()
	return true


# --- internals ---------------------------------------------------------------


func _make_story() -> Dictionary:
	var blocks: Array[Dictionary] = []
	var components: Array[Dictionary] = []
	return {
		"story_id": Ids.next(&"story"),
		"height": DEFAULT_STORY_HEIGHT,
		"blocks": blocks,
		"components": components,
		"features": _empty_features(STORY_FEATURE_IDS),
	}


func _make_component(kind: StringName, a: Vector2, b: Vector2, story_height: float) -> Dictionary:
	var height := story_height
	var thickness := WALL_THICKNESS
	match kind:
		&"half_wall":
			height = minf(HALF_WALL_HEIGHT, story_height)
			thickness = HALF_WALL_THICKNESS
		&"fence":
			height = minf(FENCE_HEIGHT, story_height)
			thickness = FENCE_THICKNESS
	return {
		"component_id": Ids.next(&"comp"),
		"kind": kind,
		"a": a,
		"b": b,
		"height": height,
		"thickness": thickness,
	}


func _empty_features(ids: Array[StringName]) -> Dictionary:
	var features := {}
	for bucket in ids:
		features[String(bucket)] = []
	return features


## Deep copy of a feature bucket tree that mints a fresh id for every id field,
## keeping the source id's prefix ("roof_5" -> Ids.next(&"roof")). A duplicated
## story must not share an object identity with its source (DESIGN.md: stable
## identities for roof pieces, openings and anchored objects).
func _copy_features_reminting_ids(value: Variant) -> Variant:
	if value is Dictionary:
		var source: Dictionary = value
		var out := {}
		for key in source.keys():
			var row: Variant = source[key]
			if _is_feature_id_key(key) and (row is String or row is StringName):
				out[key] = _remint_feature_id(row)
			else:
				out[key] = _copy_features_reminting_ids(row)
		return out
	if value is Array:
		var rows: Array = []
		for row in value as Array:
			rows.append(_copy_features_reminting_ids(row))
		return rows
	return value


func _is_feature_id_key(key: Variant) -> bool:
	var name := String(key)
	return name == "id" or name.ends_with("_id")


func _remint_feature_id(value: Variant) -> StringName:
	var text := String(value)
	var prefix := text.get_slice("_", 0)
	if prefix.is_empty() or prefix == text:
		return Ids.next(&"feature")
	return Ids.next(StringName(prefix))


## Keep known buckets and add a missing one with its empty value. A snapshot from
## a newer wave keeps its extra buckets; an older one gets the reserved shape.
func _normalize_buckets(source: Variant, ids: Array[StringName]) -> Dictionary:
	var out: Dictionary = (source as Dictionary).duplicate(true) if source is Dictionary else {}
	for bucket in ids:
		var key := String(bucket)
		if not out.has(key):
			out[key] = []
	return out


func _story_ref(story_id: StringName) -> Dictionary:
	var index := get_story_index(story_id)
	if index < 0:
		return {}
	return _stories[index]


func _story_view(index: int) -> Dictionary:
	var story := _stories[index]
	var blocks: Array[Dictionary] = []
	for raw in story["blocks"]:
		blocks.append((raw as Dictionary).duplicate(true))
	var components: Array[Dictionary] = []
	for raw in story["components"]:
		components.append((raw as Dictionary).duplicate(true))
	var story_id := StringName(story["story_id"])
	return {
		"story_id": story_id,
		"index": index,
		"label": "Story %d" % (index + 1),
		"height": float(story["height"]),
		"elevation": get_story_elevation(story_id),
		"blocks": blocks,
		"components": components,
		"features": (story["features"] as Dictionary).duplicate(true),
	}


## A restored snapshot can come from another process or a reset counter table.
## Bump the global counters past every restored id, so a new object can never
## collide with a restored one (core/ids.gd).
func _observe_restored_ids() -> void:
	for story in _stories:
		Ids.observe(StringName(story["story_id"]))
		for raw in story["blocks"]:
			Ids.observe(StringName((raw as Dictionary)["block_id"]))
		for raw in story["components"]:
			Ids.observe(StringName((raw as Dictionary)["component_id"]))
		_observe_feature_ids(story["features"])
	_observe_feature_ids(_features)


## A restored feature piece must also move its prefix's counter. Otherwise a
## duplicate after a counter reset mints the restored id again.
func _observe_feature_ids(value: Variant) -> void:
	if value is Dictionary:
		var source: Dictionary = value
		for key in source.keys():
			var row: Variant = source[key]
			if _is_feature_id_key(key) and (row is String or row is StringName):
				Ids.observe(StringName(row))
			else:
				_observe_feature_ids(row)
	elif value is Array:
		for row in value as Array:
			_observe_feature_ids(row)


func _has_block(story_id: StringName, block_id: StringName) -> bool:
	for block in get_blocks(story_id):
		if StringName(block["block_id"]) == block_id:
			return true
	return false


func _has_component(story_id: StringName, component_id: StringName) -> bool:
	for component in get_components(story_id):
		if StringName(component["component_id"]) == component_id:
			return true
	return false


func _selection_is_valid() -> bool:
	if _selection.is_empty():
		return false
	var kind := StringName(_selection.get("kind", &""))
	var object_id := StringName(_selection.get("id", &""))
	var story_id := StringName(_selection.get("story_id", &""))
	match kind:
		&"story":
			return has_story(object_id)
		&"block":
			return _has_block(story_id, object_id)
		&"component":
			return _has_component(story_id, object_id)
		_:
			return false


func _selection_targets_story(story_id: StringName) -> bool:
	if _selection.is_empty():
		return false
	return StringName(_selection.get("story_id", &"")) == story_id


func _selection_targets(kind: StringName, object_id: StringName, story_id: StringName) -> bool:
	if _selection.is_empty():
		return false
	return (
		StringName(_selection.get("kind", &"")) == kind
		and StringName(_selection.get("id", &"")) == object_id
		and StringName(_selection.get("story_id", &"")) == story_id
	)


func _validate_snapshot(snapshot: Snapshot) -> bool:
	# The stored title is the trimmed one (restore stores strip_edges()), so the
	# stored limit applies to the trimmed value too.
	var trimmed_title := snapshot.title.strip_edges()
	if trimmed_title.is_empty() or trimmed_title.length() > MAX_TITLE_LENGTH:
		return false
	if snapshot.stories.is_empty() or snapshot.stories.size() > MAX_STORIES:
		return false
	var seen_stories: Dictionary = {}
	for raw_story in snapshot.stories:
		var story: Dictionary = raw_story
		var story_id := StringName(story.get("story_id", &""))
		if String(story_id).is_empty() or seen_stories.has(story_id):
			return false
		seen_stories[story_id] = true

		var height := _as_number(story.get("height", NAN))
		if is_nan(height) or height < MIN_STORY_HEIGHT - 0.0001 or height > MAX_STORY_HEIGHT + 0.0001:
			return false

		var blocks: Variant = story.get("blocks", [])
		if not (blocks is Array) or (blocks as Array).size() > MAX_BLOCKS_PER_STORY:
			return false
		var seen_objects: Dictionary = {}
		for raw_block in blocks:
			if not (raw_block is Dictionary):
				return false
			var block: Dictionary = raw_block
			var block_id := StringName(block.get("block_id", &""))
			if String(block_id).is_empty() or seen_objects.has(block_id):
				return false
			seen_objects[block_id] = true
			var rect: Variant = block.get("rect")
			if not (rect is Rect2) or not _is_valid_block_rect(rect):
				return false

		var components: Variant = story.get("components", [])
		if not (components is Array) or (components as Array).size() > MAX_COMPONENTS_PER_STORY:
			return false
		for raw_component in components:
			if not (raw_component is Dictionary):
				return false
			var component: Dictionary = raw_component
			var component_id := StringName(component.get("component_id", &""))
			if String(component_id).is_empty() or seen_objects.has(component_id):
				return false
			seen_objects[component_id] = true
			if not COMPONENT_KINDS.has(StringName(component.get("kind", &""))):
				return false
			var a: Variant = component.get("a")
			var b: Variant = component.get("b")
			if not (a is Vector2) or not (b is Vector2):
				return false
			if not _is_valid_run(a, b):
				return false
			var component_height := _as_number(component.get("height", NAN))
			if is_nan(component_height) or component_height < MIN_COMPONENT_HEIGHT - 0.0001 or component_height > MAX_COMPONENT_HEIGHT + 0.0001:
				return false
			var thickness := _as_number(component.get("thickness", NAN))
			if is_nan(thickness) or thickness < MIN_COMPONENT_THICKNESS - 0.0001 or thickness > MAX_COMPONENT_THICKNESS + 0.0001:
				return false

		if not (story.get("features", null) is Dictionary):
			return false

	return snapshot.features is Dictionary


func _is_valid_block_rect(rect: Rect2) -> bool:
	if not rect.is_finite():
		return false
	return rect.size.x >= MIN_BLOCK_SIZE - 0.0001 and rect.size.y >= MIN_BLOCK_SIZE - 0.0001


func _is_valid_run(a: Vector2, b: Vector2) -> bool:
	if not (a.is_finite() and b.is_finite()):
		return false
	return a.distance_to(b) >= MIN_COMPONENT_LENGTH - 0.0001


func _as_number(value: Variant) -> float:
	if value is float:
		return float(value)
	if value is int:
		return float(value)
	return NAN
