class_name MassingStack
extends RefCounted
## BC3.5 — per-story height, linked story stacks, insertion and detach.
##
## A massing story row is the small value the stack maths needs:
##   {story_id: StringName, height: float, stack_id: StringName}
## in bottom-to-top order. `stack_id` is the id of the stack's lowest story, so a
## stack has a stable name without minting a second kind of id. A story that is
## not linked has its own id as its stack.
##
## Every edit returns a change set:
##   {atomic: true, gesture: StringName, changes: Array[Dictionary],
##    scope: Array[StringName], issues, blocking, dirty, stories}
## `changes` is ordered and each value change carries its `previous`, so
## apply_changes() followed by revert_changes() restores the input exactly.
## `draft_intents()` maps the change set onto the frozen ExteriorDraft intents;
## the Studio dispatcher applies them inside ONE gesture, which is what keeps a
## linked stack edit atomic in history.
##
## Base elevations are always derived from the current order and heights. They are
## never stored, so insertion, deletion and detach cannot leave a stale base.
## Pure: no draft, no Studio, no command stack, no money.

const VERSION := 1
const MIN_STORY_HEIGHT := 2.0
const MAX_STORY_HEIGHT := 8.0
const DEFAULT_STORY_HEIGHT := 2.8
const MAX_STORIES := 20
const MIN_LINK := 2
const BASE_Y_TOLERANCE := 0.001

const OP_HEIGHT := &"set_story_height"
const OP_LINK := &"link_story"
const OP_DETACH := &"detach_story"
const OP_INSERT := &"insert_story"
const OP_REMOVE := &"remove_story"

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"
const ISSUE_BAD_STORY := &"story_bad_row"
const ISSUE_DUPLICATE_STORY := &"story_duplicate_id"
const ISSUE_UNKNOWN_STORY := &"story_unknown"
const ISSUE_HEIGHT_CLAMPED := &"story_height_clamped"
const ISSUE_TOO_MANY := &"story_too_many"
const ISSUE_NOT_CONTIGUOUS := &"stack_not_contiguous"
const ISSUE_MIXED_HEIGHTS := &"stack_mixed_heights"
const ISSUE_ALREADY_DETACHED := &"stack_already_detached"
const ISSUE_PULLED := &"stack_pulled_from_group"
const ISSUE_ELEVATION_STALE := &"story_elevation_stale"
const ISSUE_STACK_IN_USE := &"stack_id_in_use"


# --- normalisation -----------------------------------------------------------


## Story rows in bottom-to-top order, with a valid id, a clamped height and a
## stack. A duplicate or id-less row is skipped with one blocking issue; the rest
## of the plan still loads. Input order is the elevation order.
static func normalize_stories(value: Variant, issues: Array[Dictionary] = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (value is Array):
		return out
	var seen: Dictionary = {}
	for raw in value as Array:
		if not (raw is Dictionary):
			_add_issue(issues, ISSUE_BAD_STORY, SEVERITY_BLOCKING,
				"A story row is not a value record.", &"")
			continue
		var row: Dictionary = raw
		var story_id := StringName(str(row.get("story_id", row.get("id", ""))))
		if String(story_id).is_empty() or seen.has(story_id):
			_add_issue(issues, ISSUE_BAD_STORY if String(story_id).is_empty() else ISSUE_DUPLICATE_STORY,
				SEVERITY_BLOCKING,
				"A story needs a unique id." if String(story_id).is_empty()
					else "Two stories share the id %s." % String(story_id),
				story_id)
			continue
		seen[story_id] = true
		var requested := _number(row.get("height", DEFAULT_STORY_HEIGHT), DEFAULT_STORY_HEIGHT)
		var height := clampf(requested, MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
		if not is_equal_approx(height, requested):
			_add_issue(issues, ISSUE_HEIGHT_CLAMPED, SEVERITY_ADVISORY,
				"Story height is limited to %.1f – %.1f m; %.2f m became %.2f m."
					% [MIN_STORY_HEIGHT, MAX_STORY_HEIGHT, requested, height],
				story_id)
		var stack_id := StringName(str(row.get("stack_id", "")))
		if String(stack_id).is_empty():
			stack_id = story_id
		out.append({"story_id": story_id, "height": height, "stack_id": stack_id})
	return out


## Normalise full draft story rows (ExteriorDraft.get_stories()) and report a base
## elevation that disagrees with the current heights. The massing plan never keeps
## the stale number; the advisory tells the dispatcher to re-project it.
static func from_story_rows(rows: Array) -> Dictionary:
	var issues: Array[Dictionary] = []
	var stories := normalize_stories(rows, issues)
	var expected := 0.0
	for index in stories.size():
		var story: Dictionary = stories[index]
		if index < rows.size() and rows[index] is Dictionary:
			var source: Dictionary = rows[index]
			if source.has("elevation"):
				var stored := _number(source.get("elevation", expected), expected)
				if absf(stored - expected) > BASE_Y_TOLERANCE:
					_add_issue(issues, ISSUE_ELEVATION_STALE, SEVERITY_ADVISORY,
						"Story %d starts at %.2f m, not the stored %.2f m." % [index + 1, expected, stored],
						StringName(str(story["story_id"])))
		expected += float(story["height"])
	return {"stories": stories, "issues": issues, "blocking": _has_blocking(issues)}


static func find_index(stories: Array[Dictionary], story_id: StringName) -> int:
	for index in stories.size():
		if StringName(str(stories[index]["story_id"])) == story_id:
			return index
	return -1


static func story(stories: Array[Dictionary], story_id: StringName) -> Dictionary:
	var index := find_index(stories, story_id)
	if index < 0:
		return {}
	return (stories[index] as Dictionary).duplicate(true)


# --- derived values ----------------------------------------------------------


## Every story's base and top elevation, derived from the current order.
static func base_elevations(stories: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var y := 0.0
	for index in stories.size():
		var story: Dictionary = stories[index]
		var height := float(story.get("height", DEFAULT_STORY_HEIGHT))
		out.append({
			"story_id": StringName(str(story["story_id"])),
			"index": index,
			"height": height,
			"base_y": y,
			"top_y": y + height,
			"stack_id": StringName(str(story.get("stack_id", story["story_id"]))),
		})
		y += height
	return out


static func base_elevations_map(stories: Array[Dictionary]) -> Dictionary:
	var out := {}
	for row in base_elevations(stories):
		out[String(row["story_id"])] = float(row["base_y"])
	return out


static func story_base(stories: Array[Dictionary], story_id: StringName) -> float:
	var index := find_index(stories, story_id)
	if index < 0:
		return 0.0
	var y := 0.0
	for below in index:
		y += float(stories[below].get("height", DEFAULT_STORY_HEIGHT))
	return y


static func total_height(stories: Array[Dictionary]) -> float:
	var total := 0.0
	for row in stories:
		total += float(row.get("height", DEFAULT_STORY_HEIGHT))
	return total


## Group rows by stack, in first-appearance order. A stack is a value record, not
## a second entity: its id is its lowest story's id.
static func stacks(stories: Array[Dictionary]) -> Array[Dictionary]:
	var order: Array[StringName] = []
	var by_id: Dictionary = {}
	for index in stories.size():
		var story: Dictionary = stories[index]
		var stack_id := StringName(str(story.get("stack_id", story["story_id"])))
		if not by_id.has(stack_id):
			var empty_ids: Array[StringName] = []
			by_id[stack_id] = {
				"stack_id": stack_id,
				"story_ids": empty_ids,
				"count": 0,
				"base_index": index,
				"top_index": index,
				"base_y": 0.0,
				"top_y": 0.0,
				"height": float(story.get("height", DEFAULT_STORY_HEIGHT)),
				"uniform_height": true,
				"height_total": 0.0,
			}
			order.append(stack_id)
		var group: Dictionary = by_id[stack_id]
		var ids: Array[StringName] = group["story_ids"]
		ids.append(StringName(str(story["story_id"])))
		group["story_ids"] = ids
		group["count"] = int(group["count"]) + 1
		group["top_index"] = index
		group["height_total"] = float(group["height_total"]) + float(story.get("height", DEFAULT_STORY_HEIGHT))
		if absf(float(story.get("height", DEFAULT_STORY_HEIGHT)) - float(group["height"])) > BASE_Y_TOLERANCE:
			group["uniform_height"] = false
	var rows: Array[Dictionary] = []
	var running := 0.0
	var base_by_index: Dictionary = {}
	for index in stories.size():
		base_by_index[index] = running
		running += float(stories[index].get("height", DEFAULT_STORY_HEIGHT))
	for stack_id in order:
		var group: Dictionary = by_id[stack_id]
		group["base_y"] = float(base_by_index.get(int(group["base_index"]), 0.0))
		group["top_y"] = float(group["base_y"]) + float(group["height_total"])
		group.erase("height_total")
		rows.append(group)
	return rows


## The story ids a linked edit reaches, in elevation order. An unlinked story
## answers with itself only.
static func scope(stories: Array[Dictionary], story_id: StringName) -> Array[StringName]:
	var index := find_index(stories, story_id)
	if index < 0:
		return []
	var stack_id := StringName(str(stories[index].get("stack_id", story_id)))
	var out: Array[StringName] = []
	for row in stories:
		if StringName(str(row.get("stack_id", row["story_id"]))) == stack_id:
			out.append(StringName(str(row["story_id"])))
	return out


static func evaluate(stories: Array[Dictionary]) -> Dictionary:
	var issues: Array[Dictionary] = []
	if stories.size() > MAX_STORIES:
		_add_issue(issues, ISSUE_TOO_MANY, SEVERITY_BLOCKING,
			"A building is limited to %d stories." % MAX_STORIES, &"")
	for group in stacks(stories):
		if int(group["count"]) < MIN_LINK:
			continue
		if not bool(group["uniform_height"]):
			_add_issue(issues, ISSUE_MIXED_HEIGHTS, SEVERITY_ADVISORY,
				"The linked stack of %d stories has mixed heights; a linked edit will set them all."
					% int(group["count"]),
				StringName(str(group["stack_id"])))
	var blocking := _has_blocking(issues)
	return {
		"ok": not blocking,
		"blocking": blocking,
		"stories": stories.duplicate(true),
		"stacks": stacks(stories),
		"levels": base_elevations(stories),
		"issues": issues,
	}


# --- edits -------------------------------------------------------------------


## Set one story's height. With `propagate` and a linked stack, every story in the
## stack takes the same height in ONE change set. Out-of-range values clamp and
## say so; an unknown story is a clean blocking refusal.
static func set_height(
	stories: Array[Dictionary],
	story_id: StringName,
	height: float,
	propagate: bool = true
) -> Dictionary:
	var index := find_index(stories, story_id)
	var issues: Array[Dictionary] = []
	if index < 0:
		_add_issue(issues, ISSUE_UNKNOWN_STORY, SEVERITY_BLOCKING,
			"That story is not in the plan.", story_id)
		return _refused(stories, issues)
	if not is_finite(height):
		_add_issue(issues, ISSUE_HEIGHT_CLAMPED, SEVERITY_BLOCKING,
			"That story height is not a number.", story_id)
		return _refused(stories, issues)
	var clamped := clampf(height, MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
	if not is_equal_approx(clamped, height):
		_add_issue(issues, ISSUE_HEIGHT_CLAMPED, SEVERITY_ADVISORY,
			"Story height is limited to %.1f – %.1f m; %.2f m became %.2f m."
				% [MIN_STORY_HEIGHT, MAX_STORY_HEIGHT, height, clamped],
			story_id)
	var affected: Array[StringName] = []
	if propagate:
		affected = scope(stories, story_id)
	else:
		affected.append(story_id)
	var changes: Array[Dictionary] = []
	for affected_id in affected:
		var target := find_index(stories, affected_id)
		if target < 0:
			continue
		var previous := float(stories[target].get("height", DEFAULT_STORY_HEIGHT))
		if is_equal_approx(previous, clamped):
			continue
		changes.append({
			"op": OP_HEIGHT,
			"story_id": affected_id,
			"value": clamped,
			"previous": previous,
		})
	var after := apply_changes(stories, changes)
	return {
		"ok": true,
		"blocking": false,
		"stories": after,
		"changes": changes,
		"issues": issues,
		"scope": affected,
		"dirty": diff(stories, after),
	}


## Link a contiguous run of stories starting at `story_id`. `count` includes the
## starting story. Linking pulls members out of their previous stacks, so a
## sibling group left behind gets one advisory. Nothing moves.
static func link_range(
	stories: Array[Dictionary],
	story_id: StringName,
	count: int,
	stack_id: StringName = &""
) -> Dictionary:
	var index := find_index(stories, story_id)
	var issues: Array[Dictionary] = []
	if index < 0:
		_add_issue(issues, ISSUE_UNKNOWN_STORY, SEVERITY_BLOCKING,
			"That story is not in the plan.", story_id)
		return _refused(stories, issues)
	var wanted := maxi(count, MIN_LINK)
	if index + wanted > stories.size():
		_add_issue(issues, ISSUE_NOT_CONTIGUOUS, SEVERITY_BLOCKING,
			"Only %d stories sit above Story %d; a stack must be consecutive."
				% [stories.size() - index, index + 1], story_id)
		return _refused(stories, issues)
	var resolved_stack := stack_id
	if String(resolved_stack).is_empty():
		resolved_stack = StringName(str(stories[index]["story_id"]))
	var changes: Array[Dictionary] = []
	for offset in wanted:
		var member: Dictionary = stories[index + offset]
		var previous := StringName(str(member.get("stack_id", member["story_id"])))
		if previous == resolved_stack:
			continue
		changes.append({
			"op": OP_LINK,
			"story_id": StringName(str(member["story_id"])),
			"stack_id": resolved_stack,
			"previous_stack_id": previous,
		})
		var previous_group := _stack_members(stories, previous)
		var remaining := previous_group.size() - _count_moving(previous_group, stories, index, wanted)
		if remaining > 0:
			_add_issue(issues, ISSUE_PULLED, SEVERITY_ADVISORY,
				"%s left a stack that still has %d stories; they stay linked together."
					% [String(member["story_id"]), remaining],
				StringName(str(member["story_id"])))
	var after := apply_changes(stories, changes)
	return {
		"ok": true,
		"blocking": false,
		"stories": after,
		"changes": changes,
		"issues": issues,
		"scope": _ids(after, index, wanted),
		"dirty": diff(stories, after),
	}


## Insert a story above `above_story_id` (or at the top for an empty id). The
## caller owns id minting, because the draft mints the real story id. The new
## story joins the stack above it when that stack already has more than one
## member; otherwise it starts its own stack and does not silently link.
static func insert(
	stories: Array[Dictionary],
	above_story_id: StringName,
	new_story_id: StringName,
	height: float = DEFAULT_STORY_HEIGHT,
	link_to_above: bool = true
) -> Dictionary:
	var issues: Array[Dictionary] = []
	if stories.size() >= MAX_STORIES:
		_add_issue(issues, ISSUE_TOO_MANY, SEVERITY_BLOCKING,
			"A building is limited to %d stories." % MAX_STORIES, new_story_id)
		return _refused(stories, issues)
	if String(new_story_id).is_empty() or find_index(stories, new_story_id) >= 0:
		_add_issue(issues, ISSUE_DUPLICATE_STORY, SEVERITY_BLOCKING,
			"The new story needs an id that is not in the plan." if not String(new_story_id).is_empty()
				else "The new story needs an id.",
			new_story_id)
		return _refused(stories, issues)
	var above_index := -1
	if not String(above_story_id).is_empty():
		above_index = find_index(stories, above_story_id)
		if above_index < 0:
			_add_issue(issues, ISSUE_UNKNOWN_STORY, SEVERITY_BLOCKING,
				"That story is not in the plan.", above_story_id)
			return _refused(stories, issues)
	var insert_index := stories.size() if above_index < 0 else above_index + 1
	var clamped := clampf(height, MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
	if not is_equal_approx(clamped, height):
		_add_issue(issues, ISSUE_HEIGHT_CLAMPED, SEVERITY_ADVISORY,
			"Story height is limited to %.1f – %.1f m; %.2f m became %.2f m."
				% [MIN_STORY_HEIGHT, MAX_STORY_HEIGHT, height, clamped],
			new_story_id)
	var resolved_stack := new_story_id
	if link_to_above and above_index >= 0:
		var above_stack := StringName(str(stories[above_index].get("stack_id", above_story_id)))
		if _stack_members(stories, above_stack).size() > 1:
			resolved_stack = above_stack
	var change := {
		"op": OP_INSERT,
		"story_id": new_story_id,
		"above_story_id": above_story_id,
		"height": clamped,
		"stack_id": resolved_stack,
	}
	var after := apply_changes(stories, [change])
	return {
		"ok": true,
		"blocking": false,
		"stories": after,
		"changes": [change],
		"issues": issues,
		"scope": [new_story_id],
		"dirty": diff(stories, after),
	}


## Detach one story from its stack. Its height, index and base elevation do not
## change. When the story is the stack's anchor (its id names the group), the
## survivors are re-based on their new lowest member, so the old stack id never
## names a story outside its group. The detached story keeps its own id, or takes
## the caller's free one. A story already alone is a clean refusal with an
## advisory.
static func detach(
	stories: Array[Dictionary],
	story_id: StringName,
	new_stack_id: StringName = &""
) -> Dictionary:
	var index := find_index(stories, story_id)
	var issues: Array[Dictionary] = []
	if index < 0:
		_add_issue(issues, ISSUE_UNKNOWN_STORY, SEVERITY_BLOCKING,
			"That story is not in the plan.", story_id)
		return _refused(stories, issues)
	var previous := StringName(str(stories[index].get("stack_id", story_id)))
	var group := _stack_members(stories, previous)
	if group.size() <= 1:
		_add_issue(issues, ISSUE_ALREADY_DETACHED, SEVERITY_ADVISORY,
			"This story is already detached; it has no linked siblings.", story_id)
		var unchanged := _copy_stories(stories)
		return {
			"ok": false, "blocking": false, "stories": unchanged, "changes": [],
			"issues": issues, "scope": [story_id], "dirty": diff(unchanged, unchanged),
		}
	var resolved_stack := new_stack_id if not String(new_stack_id).is_empty() else story_id
	var changes: Array[Dictionary] = []
	if previous == story_id:
		# The story names the stack. Its departure leaves the survivors without
		# their anchor, so they take the new lowest member's id.
		var survivors: Array[Dictionary] = []
		for member in group:
			if StringName(str(member["story_id"])) != story_id:
				survivors.append(member)
		var rebased := StringName(str(survivors[0]["story_id"]))
		if resolved_stack != previous:
			if resolved_stack == rebased or _stack_id_taken(stories, resolved_stack, index):
				_add_issue(issues, ISSUE_STACK_IN_USE, SEVERITY_BLOCKING,
					"That stack already has stories; detach needs its own stack id.", story_id)
				return _refused(stories, issues)
		for member in survivors:
			if StringName(str(member.get("stack_id", ""))) == rebased:
				continue
			changes.append({
				"op": OP_LINK,
				"story_id": StringName(str(member["story_id"])),
				"stack_id": rebased,
				"previous_stack_id": previous,
			})
		if resolved_stack != previous:
			changes.append({
				"op": OP_DETACH,
				"story_id": story_id,
				"stack_id": resolved_stack,
				"previous_stack_id": previous,
			})
	else:
		if resolved_stack == previous:
			_add_issue(issues, ISSUE_STACK_IN_USE, SEVERITY_BLOCKING,
				"That is the story's current stack; detaching needs another id.", story_id)
			return _refused(stories, issues)
		if _stack_id_taken(stories, resolved_stack, index):
			_add_issue(issues, ISSUE_STACK_IN_USE, SEVERITY_BLOCKING,
				"That stack already has stories; detach needs its own stack id.", story_id)
			return _refused(stories, issues)
		changes.append({
			"op": OP_DETACH,
			"story_id": story_id,
			"stack_id": resolved_stack,
			"previous_stack_id": previous,
		})
	var after := apply_changes(stories, changes)
	return {
		"ok": true,
		"blocking": false,
		"stories": after,
		"changes": changes,
		"issues": issues,
		"scope": scope(after, story_id),
		"dirty": diff(stories, after),
	}


## Remove a story. The stack of the removed story is re-based on its first
## remaining member, so no stack keeps a name that is no longer in the plan.
static func remove(stories: Array[Dictionary], story_id: StringName) -> Dictionary:
	var index := find_index(stories, story_id)
	var issues: Array[Dictionary] = []
	if index < 0 or stories.size() <= 1:
		_add_issue(issues, ISSUE_UNKNOWN_STORY, SEVERITY_BLOCKING,
			"That story is not in the plan." if index < 0 else "The last story always stays.",
			story_id)
		return _refused(stories, issues)
	var removed: Dictionary = stories[index]
	var old_stack := StringName(str(removed.get("stack_id", story_id)))
	var change := {
		"op": OP_REMOVE,
		"story_id": story_id,
		"index": index,
		"row": removed.duplicate(true),
		"previous_stack_id": old_stack,
	}
	var changes: Array[Dictionary] = [change]
	var after := apply_changes(stories, [change])
	var remaining := _stack_members(after, old_stack)
	if not remaining.is_empty():
		var rebased := StringName(str(remaining[0]["story_id"]))
		if rebased != old_stack:
			for member in remaining:
				changes.append({
					"op": OP_LINK,
					"story_id": StringName(str(member["story_id"])),
					"stack_id": rebased,
					"previous_stack_id": old_stack,
				})
			after = apply_changes(stories, changes)
	return {
		"ok": true,
		"blocking": false,
		"stories": after,
		"changes": changes,
		"issues": issues,
		"scope": [story_id],
		"dirty": diff(stories, after),
	}


# --- dirty spans -------------------------------------------------------------


## Which stories an edit dirties, as merged index spans. A height change dirties
## the story and every story above it (their base elevation moves). A stack change
## dirties only its own story. An insert or a remove dirties everything from its
## index upward. Codes: inserted, removed, height, base, stack.
static func diff(before: Array[Dictionary], after: Array[Dictionary]) -> Dictionary:
	if after.is_empty():
		var gone: Array[Dictionary] = []
		if not before.is_empty():
			var first_id := StringName(str(before[0]["story_id"]))
			var span_codes: Array[StringName] = [&"removed"]
			gone.append({
				"from_index": 0, "to_index": 0, "first_story_id": first_id,
				"last_story_id": StringName(str(before[before.size() - 1]["story_id"])),
				"codes": span_codes,
			})
		return {"spans": gone, "count": gone.size(), "story_ids": [], "codes": [&"removed"]}
	var before_index: Dictionary = {}
	for index in before.size():
		before_index[String(before[index]["story_id"])] = index
	var after_index: Dictionary = {}
	for index in after.size():
		after_index[String(after[index]["story_id"])] = index
	var flags: Dictionary = {}
	for index in after.size():
		var story: Dictionary = after[index]
		var key := String(story["story_id"])
		if not before_index.has(key):
			_mark(flags, index, &"inserted")
			for above in range(index + 1, after.size()):
				_mark(flags, above, &"base")
			continue
		var old: Dictionary = before[int(before_index[key])]
		if absf(float(old.get("height", 0.0)) - float(story.get("height", 0.0))) > BASE_Y_TOLERANCE:
			_mark(flags, index, &"height")
			for above in range(index + 1, after.size()):
				_mark(flags, above, &"base")
		if StringName(str(old.get("stack_id", ""))) != StringName(str(story.get("stack_id", ""))):
			_mark(flags, index, &"stack")
	# A story's `linked` badge is its stack size > 1. The anchor of a group that
	# becomes solo keeps its stack id, so the row comparison above sees nothing;
	# the badge still changed and a redraw keyed on spans must refresh it.
	var before_sizes := _stack_size_by_story(before)
	var after_sizes := _stack_size_by_story(after)
	for index in after.size():
		var row: Dictionary = after[index]
		var key := String(row["story_id"])
		var was_linked := int(before_sizes.get(key, 1)) > 1
		var is_linked := int(after_sizes.get(key, 1)) > 1
		if was_linked != is_linked:
			_mark(flags, index, &"stack")
	for raw_key in before_index.keys():
		if after_index.has(raw_key):
			continue
		var at := clampi(int(before_index[raw_key]), 0, maxi(after.size() - 1, 0))
		_mark(flags, at, &"removed")
		for above in range(at + 1, after.size()):
			_mark(flags, above, &"base")
	var spans: Array[Dictionary] = []
	var story_ids: Array[StringName] = []
	var codes: Dictionary = {}
	var current: Dictionary = {}
	for index in after.size():
		if flags.has(index):
			var row_codes: Dictionary = flags[index]
			if current.is_empty():
				var empty_codes: Array[StringName] = []
				current = {"from_index": index, "to_index": index, "codes": empty_codes}
			current["to_index"] = index
			var span_codes: Array[StringName] = current["codes"]
			for code in row_codes.keys():
				if not span_codes.has(code):
					span_codes.append(code)
				codes[code] = true
			current["codes"] = span_codes
			story_ids.append(StringName(str(after[index]["story_id"])))
		elif not current.is_empty():
			spans.append(_close_span(current, after))
			current = {}
	if not current.is_empty():
		spans.append(_close_span(current, after))
	var code_list: Array[StringName] = []
	for code in codes.keys():
		code_list.append(StringName(str(code)))
	code_list.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return {
		"spans": spans,
		"count": spans.size(),
		"story_ids": story_ids,
		"codes": code_list,
	}


static func _close_span(span: Dictionary, stories: Array[Dictionary]) -> Dictionary:
	var from_index := int(span["from_index"])
	var to_index := int(span["to_index"])
	return {
		"from_index": from_index,
		"to_index": to_index,
		"first_story_id": StringName(str(stories[from_index]["story_id"])),
		"last_story_id": StringName(str(stories[to_index]["story_id"])),
		"codes": (span["codes"] as Array[StringName]).duplicate(),
	}


static func _mark(flags: Dictionary, index: int, code: StringName) -> void:
	if not flags.has(index):
		flags[index] = {}
	var row: Dictionary = flags[index]
	row[code] = true
	flags[index] = row


# --- change application ------------------------------------------------------


## Apply an ordered change set. Pure: the input array is not mutated.
static func apply_changes(stories: Array[Dictionary], changes: Array) -> Array[Dictionary]:
	var out := _copy_stories(stories)
	for raw in changes:
		if not (raw is Dictionary):
			continue
		var change: Dictionary = raw
		var op := StringName(str(change.get("op", "")))
		var story_id := StringName(str(change.get("story_id", "")))
		match op:
			OP_HEIGHT:
				var index := find_index(out, story_id)
				if index >= 0:
					out[index]["height"] = clampf(_number(change.get("value", DEFAULT_STORY_HEIGHT), DEFAULT_STORY_HEIGHT),
						MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
			OP_LINK, OP_DETACH:
				var index := find_index(out, story_id)
				if index >= 0:
					out[index]["stack_id"] = StringName(str(change.get("stack_id", story_id)))
			OP_INSERT:
				var at := out.size()
				if not String(change.get("above_story_id", "")).is_empty():
					var above := find_index(out, StringName(str(change["above_story_id"])))
					if above >= 0:
						at = above + 1
				out.insert(at, {
					"story_id": story_id,
					"height": clampf(_number(change.get("height", DEFAULT_STORY_HEIGHT), DEFAULT_STORY_HEIGHT),
						MIN_STORY_HEIGHT, MAX_STORY_HEIGHT),
					"stack_id": StringName(str(change.get("stack_id", story_id))),
				})
			OP_REMOVE:
				var index := find_index(out, story_id)
				if index >= 0:
					out.remove_at(index)
	return out


## Undo a change set exactly, newest change first. Every value change carries the
## value to restore, and an insert/remove carries the row and index it needs.
static func revert_changes(stories: Array[Dictionary], changes: Array) -> Array[Dictionary]:
	var out := _copy_stories(stories)
	var index := changes.size() - 1
	while index >= 0:
		var raw: Variant = changes[index]
		index -= 1
		if not (raw is Dictionary):
			continue
		var change: Dictionary = raw
		var op := StringName(str(change.get("op", "")))
		var story_id := StringName(str(change.get("story_id", "")))
		match op:
			OP_HEIGHT:
				var at := find_index(out, story_id)
				if at >= 0:
					out[at]["height"] = _number(change.get("previous", DEFAULT_STORY_HEIGHT), DEFAULT_STORY_HEIGHT)
			OP_LINK, OP_DETACH:
				var at := find_index(out, story_id)
				if at >= 0:
					out[at]["stack_id"] = StringName(str(change.get("previous_stack_id", story_id)))
			OP_INSERT:
				var at := find_index(out, story_id)
				if at >= 0:
					out.remove_at(at)
			OP_REMOVE:
				var row: Variant = change.get("row", null)
				if row is Dictionary:
					var at := clampi(int(change.get("index", 0)), 0, out.size())
					out.insert(at, (row as Dictionary).duplicate(true))
	return out


## The frozen ExteriorDraft intents for a change set. The dispatcher applies them
## in one begin_gesture()/end_gesture() pair, so a linked stack edit is one undo
## entry. Stack grouping is plan data, not draft data, so link/detach are silent
## here; MassingHistory keeps the plan value for those edits.
static func draft_intents(changes: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in changes:
		if not (raw is Dictionary):
			continue
		var change: Dictionary = raw
		var op := StringName(str(change.get("op", "")))
		if op == OP_HEIGHT:
			out.append({
				"action": &"set_property",
				"payload": {
					"property": "story_height",
					"story_id": StringName(str(change.get("story_id", ""))),
					"value": float(change.get("value", DEFAULT_STORY_HEIGHT)),
				},
			})
		elif op == OP_INSERT:
			out.append({
				"action": &"add_story",
				"payload": {
					"above": StringName(str(change.get("above_story_id", ""))),
					# The plan minted this id; the dispatcher checks the draft's
					# new active story against it.
					"story_id": StringName(str(change.get("story_id", ""))),
				},
			})
			out.append({
				"action": &"set_property",
				"payload": {
					"property": "story_height",
					"story_id": StringName(str(change.get("story_id", ""))),
					"value": float(change.get("height", DEFAULT_STORY_HEIGHT)),
				},
			})
		elif op == OP_REMOVE:
			out.append({
				"action": &"remove_story",
				"payload": {"story_id": StringName(str(change.get("story_id", "")))},
			})
	return out


# --- helpers -----------------------------------------------------------------


static func _refused(stories: Array[Dictionary], issues: Array[Dictionary]) -> Dictionary:
	return {
		"ok": false,
		"blocking": _has_blocking(issues),
		"stories": _copy_stories(stories),
		"changes": [],
		"issues": issues,
		"scope": [],
		"dirty": diff(stories, stories),
	}


static func _copy_stories(stories: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in stories:
		out.append((row as Dictionary).duplicate(true))
	return out


static func _stack_members(stories: Array[Dictionary], stack_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in stories:
		if StringName(str(row.get("stack_id", row["story_id"]))) == stack_id:
			out.append(row)
	return out


## A stack id is taken when a group already uses it, or when a story other than
## the one being detached owns it: a stack id must name its own lowest story.
static func _stack_id_taken(stories: Array[Dictionary], stack_id: StringName, except_index: int) -> bool:
	if not _stack_members(stories, stack_id).is_empty():
		return true
	var at := find_index(stories, stack_id)
	return at >= 0 and at != except_index


## How many stories share each story's stack, keyed by story id. Used for the
## `linked` badge, which is a stack-size question, not a stack-name question.
static func _stack_size_by_story(stories: Array[Dictionary]) -> Dictionary:
	var counts: Dictionary = {}
	for row in stories:
		var stack_key := String(row.get("stack_id", row["story_id"]))
		counts[stack_key] = int(counts.get(stack_key, 0)) + 1
	var out: Dictionary = {}
	for row in stories:
		var stack_key := String(row.get("stack_id", row["story_id"]))
		out[String(row["story_id"])] = int(counts.get(stack_key, 1))
	return out


static func _ids(stories: Array[Dictionary], from_index: int, count: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for offset in count:
		var index := from_index + offset
		if index >= 0 and index < stories.size():
			out.append(StringName(str(stories[index]["story_id"])))
	return out


static func _count_moving(group: Array[Dictionary], stories: Array[Dictionary], from_index: int, count: int) -> int:
	var moving: Dictionary = {}
	for offset in count:
		var index := from_index + offset
		if index >= 0 and index < stories.size():
			moving[String(stories[index]["story_id"])] = true
	var total := 0
	for member in group:
		if moving.has(String(member["story_id"])):
			total += 1
	return total


static func _has_blocking(issues: Array[Dictionary]) -> bool:
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			return true
	return false


static func _number(value: Variant, fallback: float) -> float:
	if value is float:
		return float(value) if is_finite(float(value)) else fallback
	if value is int:
		return float(value)
	return fallback


static func _add_issue(
	issues: Array[Dictionary],
	code: StringName,
	severity: StringName,
	reason: String,
	target_id: StringName
) -> void:
	issues.append({
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_id": target_id,
	})
