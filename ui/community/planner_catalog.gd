class_name PlannerCatalog
extends HBoxContainer
## HUD v2 HV3.1 (PROPOSAL §3): the Community Planner inside the catalog columns. The
## planner HUD hands this control to `FlyoutDrawer.set_override` while a session is
## bound. Left to right:
##   steps   CatalogColumn: Area … Zones, then Review; a check on completed steps, and a
##           disabled step dimmed with the session's reason as its tooltip
##   tools   CatalogColumn: the step's tools (Area shapes, Streets patterns and Draw,
##           Lots modes, Gaps or Alleys); not drawn when the step has fewer than two
##   items   the counts line on top, then the planner's step body (moved in by the HUD)
## It owns no plan state: the HUD feeds it rows and listens to the two signals.

signal step_pressed(id: StringName)
signal tool_pressed(id: StringName)

const COLUMN_GAP := 6
const PAD := 8

var _steps: CatalogColumn = null
var _tools: CatalogColumn = null
var _items: VBoxContainer = null
var _counts: Label = null
var _body_host: VBoxContainer = null
var _steps_signature := ""
var _tools_signature := ""


func _init() -> void:
	name = "PlannerCatalog"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", COLUMN_GAP)
	_steps = CatalogColumn.new()
	_steps.name = "PlannerSteps"
	add_child(_steps)
	_steps.entry_selected.connect(func(_index: int, id: StringName) -> void: step_pressed.emit(id))
	_tools = CatalogColumn.new()
	_tools.name = "PlannerTools"
	_tools.visible = false
	add_child(_tools)
	_tools.entry_selected.connect(func(_index: int, id: StringName) -> void: tool_pressed.emit(id))
	_items = VBoxContainer.new()
	_items.name = "PlannerItems"
	_items.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_items.add_theme_constant_override("separation", 2)
	add_child(_items)
	_counts = Label.new()
	_counts.name = "PlannerCounts"
	_counts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_counts.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_counts.add_theme_color_override("font_color", Tokens.INK_800)
	_counts.clip_text = true
	_items.add_child(_counts)
	_body_host = VBoxContainer.new()
	_body_host.name = "PlannerBody"
	_body_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_items.add_child(_body_host)


## `rows`: `[{id, label, icon?, enabled?, reason?, done?}]`. A done step shows the check
## icon in place of its own.
func set_steps(rows: Array, active: StringName) -> void:
	var entries: Array = []
	var active_index := -1
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var entry := {
			"id": StringName(str(row.get("id", &""))),
			"label": str(row.get("label", "")),
			"icon": &"ti-check" if bool(row.get("done", false)) else StringName(str(row.get("icon", ""))),
			"enabled": bool(row.get("enabled", true)),
			"reason": str(row.get("reason", "")),
		}
		if entry["id"] == active:
			active_index = entries.size()
		entries.append(entry)
	var signature := _signature(entries)
	if signature != _steps_signature:
		_steps_signature = signature
		_steps.set_entries(entries)
	_steps.select(active_index)


## `rows`: `[{id, label, icon?}]`. Fewer than two tools: the column is not drawn (the
## collapse rule: a level with one child is not a level).
func set_tools(rows: Array, selected: StringName) -> void:
	var entries: Array = []
	var selected_index := -1
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var id := StringName(str(row.get("id", &"")))
		if id == selected:
			selected_index = entries.size()
		entries.append({"id": id, "label": str(row.get("label", "")), "icon": StringName(str(row.get("icon", "")))})
	var signature := _signature(entries)
	if signature != _tools_signature:
		_tools_signature = signature
		_tools.set_entries(entries)
	_tools.select(selected_index)
	_tools.visible = entries.size() >= 2


func set_counts_text(text: String) -> void:
	_counts.text = text
	_counts.visible = not text.is_empty()


func get_counts_text() -> String:
	return _counts.text


func get_step_column() -> CatalogColumn:
	return _steps


func get_tool_column() -> CatalogColumn:
	return _tools


func is_tool_column_visible() -> bool:
	return _tools.visible


## Where the HUD parks its step body while mounted.
func get_body_host() -> VBoxContainer:
	return _body_host


func _signature(rows: Array) -> String:
	var parts: Array[String] = []
	for row in rows:
		parts.append("%s|%s|%s|%s" % [
			str(row.get("id", "")), str(row.get("label", "")),
			str(row.get("enabled", true)), str(row.get("icon", "")),
		])
	return ";".join(parts)
