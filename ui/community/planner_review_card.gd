class_name PlannerReviewCard
extends GlassPanel
## HUD v2 HV3.1 / UX2.3 (PROPOSAL §3, §8.5): the planner's Review as a card docked
## on the right, above the status block. Top to bottom: the quote total and the
## balance after, the blocking issues (each one plain sentence), the advisory notes
## grouped with a count and "Show me" (no tick, no acknowledgement), the quote
## breakdown, and Commit.
## Commit is live only with no blocking issue and `can_commit` true. Advisories are
## information, never a gate. A small adapter still answers the old acknowledgement
## calls (everything is acknowledged) so no caller has to know the ticks are gone.

signal commit_pressed()
signal show_me(points: Array)

const WIDTH := 300.0
const PAD := 12
## UX2.3: the advisory heading describes notes, not a gate. It uses a Tokens text
## colour (TEXT_900) so it meets 4.5:1 contrast on pearl glass.
const NOTES_HEADING := "Notes"
const WARNING_HEADING := "Fix before commit"

var _box: VBoxContainer = null
var _total: Label = null
var _balance: Label = null
var _blocking_box: VBoxContainer = null
var _groups_box: VBoxContainer = null
var _lines_box: VBoxContainer = null
var _commit: Button = null
var _groups: Array[Dictionary] = []
var _show_buttons: Array[Button] = []
var _group_labels: Array[Label] = []
var _group_heading: Label = null
var _blocking_heading: Label = null
var _blocking := 0
var _can_commit := true
var _signature := ""


func _init() -> void:
	name = "PlannerReviewCard"
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(WIDTH, 0)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, PAD)
	add_child(margin)
	_box = VBoxContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override("separation", 6)
	margin.add_child(_box)
	_total = _label("§ 0", Tokens.FS_HEAD, Tokens.TEXT_900)
	_total.name = "ReviewTotal"
	_box.add_child(_total)
	_balance = _label("", Tokens.FS_MICRO, Tokens.INK_800)
	_balance.name = "ReviewBalance"
	_box.add_child(_balance)
	_blocking_box = _section("ReviewBlocking")
	_groups_box = _section("ReviewGroups")
	_lines_box = _section("ReviewLines")
	_commit = Button.new()
	_commit.name = "ReviewCommit"
	_commit.text = "Build community"
	_commit.custom_minimum_size.y = 44
	_commit.theme_type_variation = &"PrimaryButton"
	_commit.focus_mode = Control.FOCUS_ALL
	_commit.tooltip_text = "Build the community (Enter). One undo takes it all back"
	_commit.pressed.connect(func() -> void: commit_pressed.emit())
	_box.add_child(_commit)


## Groups advisories the way the session does (`commit_confirm.advisory_groups`), from the
## annotated issue rows a snapshot already carries: `{group, label, count, focus}`,
## largest first. The HUD cannot import the gates, so the rule is restated here.
static func group_issues(issues: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (issues is Array):
		return out
	var by_group := {}
	var order: Array[StringName] = []
	for raw in issues as Array:
		var row: Dictionary = {}
		if raw is Dictionary:
			row = raw
		elif raw is String and not (raw as String).strip_edges().is_empty():
			# An older confirm lists advisories as bare sentences: each is its own group.
			row = {"group": StringName(raw as String), "group_label": (raw as String).strip_edges()}
		else:
			continue
		if str(row.get("severity", "advisory")) != "advisory":
			continue
		var group := StringName(str(row.get("group", row.get("code", &"advisory"))))
		if not by_group.has(group):
			var label := str(row.get("group_label", "")).strip_edges()
			if label.is_empty():
				label = str(row.get("reason", "An advisory")).strip_edges()
			label = readable_label(label)
			var focus: Array[Vector2] = []
			by_group[group] = {"group": group, "label": label, "count": 0, "focus": focus}
			order.append(group)
		var entry: Dictionary = by_group[group]
		entry["count"] = int(entry["count"]) + 1
		var point: Variant = row.get("focus", null)
		if point is Vector2 and point != Vector2.ZERO:
			(entry["focus"] as Array).append(point)
	for group in order:
		out.append(by_group[group])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["count"]) != int(b["count"]):
			return int(a["count"]) > int(b["count"])
		return String(a["group"]) < String(b["group"]))
	return out


## A label that is still a code (`endpoint_off_frontage`) reads as words instead, so no
## internal name reaches the screen whatever a lane publishes.
static func readable_label(text: String) -> String:
	var trimmed := text.strip_edges()
	var code := RegEx.create_from_string("^[a-z0-9]+(_[a-z0-9]+)+$")
	if code.search(trimmed) == null:
		return trimmed
	var words := trimmed.replace("_", " ")
	return words.substr(0, 1).to_upper() + words.substr(1)


## The groups from the snapshot's `issues` when it carries advisories, else from a
## `commit_confirm.advisory_groups` fallback. The real session's `issues` is the full
## annotated list (preview + gates, `CommunityPlannerSession._issues()`), while its
## `commit_confirm.advisory_groups` is built from the gates only (`_prepare_commit`),
## so preferring the confirm list would drop the preview advisories after Commit.
static func groups_for(snapshot: Dictionary) -> Array[Dictionary]:
	if snapshot.has("issues"):
		var from_issues := group_issues(snapshot.get("issues", []))
		if not from_issues.is_empty():
			return from_issues
	var confirm: Variant = snapshot.get("commit_confirm", {})
	if confirm is Dictionary and (confirm as Dictionary).get("advisory_groups", []) is Array:
		var listed: Array = (confirm as Dictionary).get("advisory_groups", [])
		if not listed.is_empty():
			var out: Array[Dictionary] = []
			for raw in listed:
				if raw is Dictionary:
					var row := (raw as Dictionary).duplicate(true)
					row["label"] = readable_label(str(row.get("label", "")))
					out.append(row)
			return out
	return []


## "Group label ×2": the count sits beside the group name so one row covers several notes.
static func group_row_text(group: Dictionary) -> String:
	var label := str(group.get("label", "")).strip_edges()
	var count := int(group.get("count", 1))
	return label if count <= 1 else "%s ×%d" % [label, count]


func setup(snapshot: Dictionary) -> void:
	var quote: Dictionary = snapshot.get("quote", {}) if snapshot.get("quote", {}) is Dictionary else {}
	_total.text = HudFormat.format_money_whole(int(quote.get("total_cents", 0)))
	var balance: Variant = quote.get("balance_after_cents", null)
	if balance == null:
		# The real session publishes the balance after only in `commit_confirm`.
		var confirm: Variant = snapshot.get("commit_confirm", {})
		if confirm is Dictionary:
			balance = (confirm as Dictionary).get("balance_after_cents", null)
	_balance.text = "Balance after %s" % HudFormat.format_money_whole(int(balance)) if balance != null else "Nothing is charged until you build"
	_can_commit = bool(snapshot.get("can_commit", true))
	var blocking: Array[Dictionary] = []
	var issues: Variant = snapshot.get("issues", [])
	if issues is Array:
		for raw in issues as Array:
			if raw is Dictionary and str((raw as Dictionary).get("severity", "")) == "blocking":
				_add_blocking(blocking, raw as Dictionary)
	var groups := groups_for(snapshot)
	var items: Array = quote.get("items", []) if quote.get("items", []) is Array else []
	var signature := "%s|%s|%s" % [str(blocking), _groups_signature(groups), str(items)]
	if signature != _signature:
		_signature = signature
		_rebuild(blocking, groups, items)
	_sync_commit()


func get_group_count() -> int:
	return _groups.size()


## The total number of advisories the card lists, summed over its groups.
func get_advisory_count() -> int:
	var total := 0
	for group in _groups:
		total += int(group.get("count", 0))
	return total


## The visible row text of one advisory group ("Lots narrower than the zone allows ×2").
func get_group_label(index: int) -> String:
	return _group_labels[index].text if index >= 0 and index < _group_labels.size() else ""


func get_show_me_button(index: int) -> Button:
	return _show_buttons[index] if index >= 0 and index < _show_buttons.size() else null


func get_commit_button() -> Button:
	return _commit


func get_blocking_count() -> int:
	return _blocking


func get_total_text() -> String:
	return _total.text


func get_balance_text() -> String:
	return _balance.text


func get_group_heading_text() -> String:
	return _group_heading.text if _group_heading != null else ""


func get_group_heading_color() -> Color:
	return _group_heading.get_theme_color("font_color") if _group_heading != null else Tokens.TEXT_900


func get_blocking_heading_color() -> Color:
	return _blocking_heading.get_theme_color("font_color") if _blocking_heading != null else Tokens.TEXT_900


## Adapter for the removed per-group ticks: the HUD and older callers see every group
## as acknowledged. Nothing on the card waits for a tick.
func get_acknowledged_groups() -> Array[StringName]:
	var out: Array[StringName] = []
	for group in _groups:
		out.append(StringName(str(group.get("group", &""))))
	return out


func is_group_acknowledged(_group: StringName) -> bool:
	return true


func set_group_acknowledged(_group: StringName, _value: bool) -> void:
	pass


func clear_acknowledgements() -> void:
	pass


## Every visible string on the card, for the "no internal id" checks.
func get_texts() -> Array[String]:
	var out: Array[String] = []
	_collect_texts(self, out)
	return out


## The same sentence in ten places is one row with a count and one Show me for all of them.
static func _add_blocking(rows: Array[Dictionary], issue: Dictionary) -> void:
	var sentence := CommunityPlannerHud.issue_sentence(issue)
	var point: Variant = issue.get("focus", null)
	for row in rows:
		if str(row["text"]) == sentence:
			row["count"] = int(row["count"]) + 1
			if point is Vector2 and point != Vector2.ZERO:
				(row["focus"] as Array).append(point)
			return
	rows.append({"text": sentence, "count": 1, "focus": [point] if point is Vector2 and point != Vector2.ZERO else []})


func _rebuild(blocking: Array[Dictionary], groups: Array[Dictionary], items: Array) -> void:
	for box in [_blocking_box, _groups_box, _lines_box]:
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()
	_groups = groups
	_show_buttons.clear()
	_group_labels.clear()
	_group_heading = null
	_blocking_heading = null
	_blocking = blocking.size()
	_blocking_box.visible = not blocking.is_empty()
	if not blocking.is_empty():
		_blocking_heading = _caption(WARNING_HEADING, Tokens.TEXT_900)
		_blocking_box.add_child(_blocking_heading)
		for entry in blocking:
			var count := int(entry["count"])
			var focus: Array = entry["focus"]
			var line := _label(
				str(entry["text"]) if count == 1 else "%s ×%d" % [str(entry["text"]), count],
				Tokens.FS_CAPTION, Tokens.TEXT_900
			)
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.custom_minimum_size.x = WIDTH - PAD * 2.0 - (0.0 if focus.is_empty() else 86.0)
			if focus.is_empty():
				_blocking_box.add_child(line)
				continue
			var row := HBoxContainer.new()
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_theme_constant_override("separation", 6)
			row.add_child(line)
			var find := Button.new()
			find.name = "ShowBlocking"
			find.text = "Show me"
			find.theme_type_variation = &"PillButton"
			find.tooltip_text = "Frame where this happens"
			find.pressed.connect(func() -> void: show_me.emit(focus.duplicate()))
			row.add_child(find)
			_blocking_box.add_child(row)
	_groups_box.visible = not groups.is_empty()
	if not groups.is_empty():
		_group_heading = _caption(NOTES_HEADING, Tokens.TEXT_900)
		_group_heading.name = "ReviewNotesHeading"
		_groups_box.add_child(_group_heading)
	for index in groups.size():
		var group: Dictionary = groups[index]
		var row := HBoxContainer.new()
		row.name = "Group_%d" % index
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		var note := _label(group_row_text(group), Tokens.FS_CAPTION, Tokens.TEXT_900)
		note.name = "GroupLabel"
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size.x = WIDTH - PAD * 2.0 - 86.0
		note.tooltip_text = str(group.get("label", ""))
		row.add_child(note)
		var show := Button.new()
		show.name = "ShowMe"
		show.text = "Show me"
		show.theme_type_variation = &"PillButton"
		show.focus_mode = Control.FOCUS_ALL
		var focus: Array = group.get("focus", []) if group.get("focus", []) is Array else []
		show.disabled = focus.is_empty()
		show.tooltip_text = "Frame where this happens" if not focus.is_empty() else "No place to frame"
		show.pressed.connect(func() -> void: show_me.emit(focus.duplicate()))
		row.add_child(show)
		_groups_box.add_child(row)
		_group_labels.append(note)
		_show_buttons.append(show)
	_lines_box.visible = not items.is_empty()
	for raw in items:
		if not (raw is Dictionary):
			continue
		var item: Dictionary = raw
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name_label := _label(str(item.get("label", "Item")), Tokens.FS_MICRO, Tokens.INK_800)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		line.add_child(_label(HudFormat.format_money_whole(int(item.get("cents", 0))), Tokens.FS_MICRO, Tokens.INK_800))
		_lines_box.add_child(line)


func _sync_commit() -> void:
	_commit.disabled = _blocking > 0 or not _can_commit
	if _blocking > 0:
		_commit.tooltip_text = "Fix the blocking issues first"
	elif not _can_commit:
		_commit.tooltip_text = "Fix what blocks this plan first"
	else:
		_commit.tooltip_text = "Build the community (Enter). One undo takes it all back"


func _groups_signature(groups: Array[Dictionary]) -> String:
	var parts: Array[String] = []
	for group in groups:
		parts.append("%s:%d:%d" % [str(group.get("group", "")), int(group.get("count", 0)), (group.get("focus", []) as Array).size()])
	return ";".join(parts)


func _section(node_name: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = node_name
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 3)
	box.visible = false
	_box.add_child(box)
	return box


func _caption(text: String, tint: Color) -> Label:
	return _label(text, Tokens.FS_MICRO, tint)


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _collect_texts(node: Node, out: Array[String]) -> void:
	if node is Label and (node as Label).visible:
		out.append((node as Label).text)
	elif node is Button and (node as Button).visible:
		out.append((node as Button).text)
	for child in node.get_children():
		_collect_texts(child, out)
