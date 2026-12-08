class_name InspectorCard
extends GlassPanel
## Generic inspector (P1.5 item 4; contract §7). It knows no domain: an object is
## inspectable when it answers get_inspect_rows(), and every action id goes back out
## through EventBus.action_requested(id, target).
##
## P1.5 is the skeleton — title, kind badge, toned rows, action buttons, screen-edge
## clamping. P2.3 adds the 120 ms fade, the building/citizen extras and hover sync.

signal config_requested(action_id: StringName, title: String, schema: Dictionary)

const MIN_WIDTH := 260.0
const SCREEN_MARGIN := 16.0
const ANCHOR_OFFSET := Vector2(18, 18)
const TONE_COLORS := [Tokens.TEXT_900, Tokens.GREEN_500, Tokens.GOLD_500, Tokens.RED_500]

var _target: Object = null
var _title: Label = null
var _badge_panel: PanelContainer = null
var _badge: Label = null
var _rows_box: VBoxContainer = null
var _actions_box: HBoxContainer = null
var _tone_colors: Array[Color] = []
var _action_schemas: Dictionary = {}
var _built := false


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_MD)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_ensure_built()


# --- public surface ---------------------------------------------------------

func show_target(target: Object) -> bool:
	_ensure_built()
	if not is_inspectable(target):
		hide_card()
		return false
	_target = target

	var title := String(_read(target, "get_inspect_title", ""))
	_title.text = title if not title.is_empty() else "Selection"

	var kind := StringName(str(_read(target, "get_inspect_kind", "")))
	_badge.text = String(kind).replace("_", " ").to_upper()
	_badge_panel.visible = kind != &""

	var rows: Variant = _read(target, "get_inspect_rows", [])
	_rebuild_rows(rows if rows is Array else [])
	var actions: Variant = _read(target, "get_inspect_actions", [])
	_rebuild_actions(actions if actions is Array else [])
	visible = true
	return true


func hide_card() -> void:
	visible = false
	_target = null


func get_target() -> Object:
	return _target


func is_showing() -> bool:
	return visible and _target != null


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_badge_text() -> String:
	return _badge.text if _badge != null else ""


func get_row_count() -> int:
	return _rows_box.get_child_count() if _rows_box != null else 0


func get_row_tone_color(index: int) -> Color:
	if index < 0 or index >= _tone_colors.size():
		return Tokens.PEARL_0
	return _tone_colors[index]


## Only an action that declares a schema opens the shared sheet; a plain
## "Demolish" must reach EventBus and nothing else.
func get_action_schema(action_id: StringName) -> Dictionary:
	var value: Variant = _action_schemas.get(action_id, {})
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}


func get_action_buttons() -> Array[Button]:
	var out: Array[Button] = []
	if _actions_box == null:
		return out
	for child in _actions_box.get_children():
		var button := child as Button
		if button != null:
			out.append(button)
	return out


## Place near the selection, clamped fully inside the viewport (P1.5 item 4).
## Vector2.INF means "no anchor" (headless, or a target with no world position), in
## which case the card centres instead of guessing.
func layout_near(viewport: Vector2, anchor: Vector2 = Vector2.INF) -> void:
	if not visible or viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	var minimum := get_combined_minimum_size()
	var card_size := Vector2(maxf(minimum.x, MIN_WIDTH), maxf(minimum.y, 1.0))
	size = card_size

	var origin := anchor
	if origin == Vector2.INF or not is_finite(origin.x) or not is_finite(origin.y):
		origin = (viewport - card_size) * 0.5
	else:
		origin += ANCHOR_OFFSET

	var max_x := maxf(SCREEN_MARGIN, viewport.x - card_size.x - SCREEN_MARGIN)
	var max_y := maxf(SCREEN_MARGIN, viewport.y - card_size.y - SCREEN_MARGIN)
	position = Vector2(
		clampf(origin.x, SCREEN_MARGIN, max_x), clampf(origin.y, SCREEN_MARGIN, max_y)
	)


static func is_inspectable(target: Object) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	return target.has_method("get_inspect_rows")


## Best-effort world position for screen placement. Covers the three real shapes:
## a Node3D (props), a ZoneParcel's centroid, and a BuildingInstance Resource's
## transform. Vector3.INF means "no position": the card centres instead of guessing.
static func world_anchor_for(target: Object) -> Vector3:
	if target == null or not is_instance_valid(target):
		return Vector3.INF
	if target.has_method("get_inspect_anchor"):
		var explicit: Variant = target.call("get_inspect_anchor")
		if explicit is Vector3:
			return explicit as Vector3
	if target is Node3D:
		return (target as Node3D).global_position
	if target.has_method("get_centroid"):
		var centroid: Variant = target.call("get_centroid")
		if centroid is Vector2:
			return Vector3(centroid.x, 0.0, centroid.y)
	var transform_value: Variant = WorldRead.read_property(target, ["transform"])
	if transform_value is Transform3D:
		return (transform_value as Transform3D).origin
	return Vector3.INF


# --- rendering --------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	mouse_filter = Control.MOUSE_FILTER_STOP

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	column.add_child(head)

	_title = Label.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	_title.add_theme_color_override("font_color", Tokens.TEXT_900)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_title)

	_badge_panel = PanelContainer.new()
	_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Tokens.PEARL_100
	badge_style.set_corner_radius_all(Tokens.R_PILL)
	badge_style.set_content_margin(SIDE_LEFT, 8.0)
	badge_style.set_content_margin(SIDE_RIGHT, 8.0)
	badge_style.set_content_margin(SIDE_TOP, 2.0)
	badge_style.set_content_margin(SIDE_BOTTOM, 2.0)
	_badge_panel.add_theme_stylebox_override("panel", badge_style)
	head.add_child(_badge_panel)

	_badge = Label.new()
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.theme_type_variation = &"TrackedLabel"
	_badge.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_badge.add_theme_color_override("font_color", Tokens.TEXT_500)
	_badge_panel.add_child(_badge)

	_rows_box = VBoxContainer.new()
	_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows_box.add_theme_constant_override("separation", 4)
	column.add_child(_rows_box)

	_actions_box = HBoxContainer.new()
	_actions_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions_box.add_theme_constant_override("separation", 6)
	column.add_child(_actions_box)


func _rebuild_rows(rows: Array) -> void:
	for child in _rows_box.get_children():
		child.free()
	_tone_colors.clear()
	for row in rows:
		if not (row is Dictionary):
			continue
		var entry: Dictionary = row
		var tone := clampi(int(entry.get("tone", 0)), 0, 3)
		var tone_color: Color = TONE_COLORS[tone]
		_tone_colors.append(tone_color)

		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override("separation", 8)
		_rows_box.add_child(line)

		var bar := ColorRect.new()
		bar.color = tone_color
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.custom_minimum_size = Vector2(3, 14)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(bar)

		var label := Label.new()
		label.text = String(entry.get("label", ""))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		label.add_theme_color_override("font_color", Tokens.TEXT_500)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(label)

		var spacer := Control.new()
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(spacer)

		var value := Label.new()
		value.text = String(entry.get("value", ""))
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		value.theme_type_variation = &"NumericLabel"
		value.add_theme_color_override("font_color", tone_color)
		value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(value)


func _rebuild_actions(actions: Array) -> void:
	for child in _actions_box.get_children():
		child.free()
	_action_schemas.clear()
	for action in actions:
		if not (action is Dictionary):
			continue
		var entry: Dictionary = action
		var action_id := StringName(str(entry.get("id", "")))
		if action_id == &"":
			continue
		var schema: Variant = entry.get("schema", {})
		if schema is Dictionary and not (schema as Dictionary).is_empty():
			_action_schemas[action_id] = (schema as Dictionary).duplicate(true)
		var button := Button.new()
		button.text = String(entry.get("label", String(action_id).capitalize()))
		button.theme_type_variation = &"PillButton"
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		button.pressed.connect(_on_action_pressed.bind(action_id))
		_actions_box.add_child(button)
	_actions_box.visible = _actions_box.get_child_count() > 0


func _on_action_pressed(action_id: StringName) -> void:
	EventBus.action_requested.emit(action_id, _target)
	var schema := get_action_schema(action_id)
	if not schema.is_empty():
		config_requested.emit(action_id, get_title_text(), schema)


# --- duck typing ------------------------------------------------------------

func _read(target: Object, method: String, fallback: Variant) -> Variant:
	if target == null or not is_instance_valid(target):
		return fallback
	if not target.has_method(method):
		return fallback
	return target.call(method)
