class_name CitizenCard
extends PanelContainer
## The citizen surface (P4.3 item 5, lane S3). The layout lives in
## `ui/CitizenCard.tscn` — the one file under `ui/` this lane owns — and the
## behaviour lives here, because a card that reads the sentiment layer must not
## drag a `systems/` import into the HUD lane (`tests/test_architecture.gd` lists
## that scene as the sanctioned exception).
##
## It renders the inspectable contract (contract §7) for kind `&"citizen"`, takes
## the name and the top-2 opinion chips from the sentiment service by stable id,
## and offers the follow-cam action. No service, no name and no causes are all
## normal states: the card still lays out, with a neutral line instead of chips.

const FOLLOW_ACTION := &"follow"
const SENTIMENT_KEY := &"sentiment"
const NEUTRAL_NOTE := "No strong opinion yet"
const CITIZEN_KIND := &"citizen"
## Placement is the same contract InspectorCard gives the HUD (skills/07 §3):
## a float card near its anchor, clamped fully inside the screen.
const MIN_WIDTH := 260.0
const SCREEN_MARGIN := 16.0
const ANCHOR_OFFSET := Vector2(18, 18)
## Copies of the pearl palette (skills/07 §1). The card script lives in systems/,
## so it must not import ui/theme/tokens.gd; the scene carries the real skin.
const TEXT_STRONG := Color("0f2947")
const TEXT_SOFT := Color("5b7290")
const TONE_COLORS := [
	Color("0f2947"),
	Color("2f9e63"),
	Color("c79a3d"),
	Color("d1495b"),
]
const CHIP_BG_BAD := Color("f7dfe2")
const CHIP_FG_BAD := Color("8c2433")
const CHIP_BG_GOOD := Color("dff2e7")
const CHIP_FG_GOOD := Color("1f6b45")
const CHIP_BG_NEUTRAL := Color("eef3f9")

var _target: Object = null

@onready var _title: Label = %Title
@onready var _badge: Label = %KindBadge
@onready var _rows_box: VBoxContainer = %RowsBox
@onready var _chips_box: HFlowContainer = %ChipsBox
@onready var _note: Label = %OpinionNote
@onready var _follow: Button = %FollowButton


func _ready() -> void:
	if _rows_box == null:
		return
	_follow.pressed.connect(_on_follow_pressed)
	hide_card()


# --- public surface ---------------------------------------------------------

## Render one inspectable. False (and hidden) for anything that is not a citizen,
## so a caller can keep the generic inspector for every other kind.
func show_target(target: Object) -> bool:
	if not is_citizen(target) or _title == null:
		hide_card()
		return false
	_target = target

	var agent_id := _agent_id_of(target)
	var service := _sentiment()
	var display_name := ""
	if service != null and agent_id != &"" and service.has_method("get_citizen_name"):
		display_name = String(service.call("get_citizen_name", agent_id))
	if display_name.is_empty() and target.has_method("get_inspect_title"):
		display_name = String(target.call("get_inspect_title"))
	if display_name.is_empty():
		display_name = "Citizen"
	_title.text = display_name
	_badge.text = String(CITIZEN_KIND).to_upper()

	_rebuild_rows(_rows_of(target))
	_rebuild_chips(service, agent_id)
	visible = true
	_refresh_minimum_size()
	return true


func hide_card() -> void:
	_target = null
	visible = false


## Place the card near a screen anchor and clamp it inside the viewport. Vector2.INF
## centres it, which is the honest fallback when the world has no camera anchor.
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


func get_target() -> Object:
	return _target


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_badge_text() -> String:
	return _badge.text if _badge != null else ""


func get_row_count() -> int:
	return _rows_box.get_child_count() if _rows_box != null else 0


## The row's label ("Age"). `get_row_value()` is the number or name beside it.
func get_row_text(index: int) -> String:
	if _rows_box == null or index < 0 or index >= _rows_box.get_child_count():
		return ""
	var line := _rows_box.get_child(index)
	for child in line.get_children():
		var label := child as Label
		if label != null:
			return label.text
	return ""


## The row's value ("Adult", "Parcel #0", "24 / 100"). The value label is added
## last, so reading the last Label tells a rendered value from a dropped one
## (P4.3 check A4). Empty when the row or its value is missing.
func get_row_value(index: int) -> String:
	if _rows_box == null or index < 0 or index >= _rows_box.get_child_count():
		return ""
	var line := _rows_box.get_child(index)
	var value := ""
	for child in line.get_children():
		var label := child as Label
		if label != null:
			value = label.text
	return value


func get_chip_count() -> int:
	return _chips_box.get_child_count() if _chips_box != null else 0


func get_chip_texts() -> PackedStringArray:
	var out := PackedStringArray()
	if _chips_box == null:
		return out
	for child in _chips_box.get_children():
		for nested in child.get_children():
			var label := nested as Label
			if label != null:
				out.append(label.text)
				break
	return out


func is_opinion_note_visible() -> bool:
	return _note != null and _note.visible and _note.text != ""


func get_follow_button() -> Button:
	return _follow


## Contract §7 validation: the target must be an inspectable citizen.
static func is_citizen(target: Object) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if not target.has_method("get_inspect_rows") or not target.has_method("get_inspect_kind"):
		return false
	return StringName(str(target.call("get_inspect_kind"))) == CITIZEN_KIND


# --- rendering --------------------------------------------------------------

func _rebuild_rows(rows: Array) -> void:
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var tone := clampi(int(row.get("tone", 0)), 0, 3)
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override("separation", 8)
		_rows_box.add_child(line)

		var bar := ColorRect.new()
		bar.color = TONE_COLORS[tone]
		bar.custom_minimum_size = Vector2(3, 14)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(bar)

		var label := Label.new()
		label.text = String(row.get("label", ""))
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_color_override("font_color", TEXT_SOFT)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(label)

		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(spacer)

		var value := Label.new()
		value.text = String(row.get("value", ""))
		value.add_theme_font_size_override("font_size", 12)
		value.add_theme_color_override("font_color", TONE_COLORS[tone])
		value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(value)
	_rows_box.visible = _rows_box.get_child_count() > 0


func _rebuild_chips(service: Object, agent_id: StringName) -> void:
	for child in _chips_box.get_children():
		_chips_box.remove_child(child)
		child.queue_free()
	var causes: Array = []
	if service != null and agent_id != &"" and service.has_method("get_causes_for_agent"):
		var raw: Variant = service.call("get_causes_for_agent", agent_id)
		if raw is Array:
			causes = raw
	for raw in causes:
		if raw is Dictionary:
			_chips_box.add_child(_make_chip(raw as Dictionary))
	var empty := _chips_box.get_child_count() == 0
	_chips_box.visible = not empty
	_note.visible = empty
	_note.text = NEUTRAL_NOTE


func _make_chip(cause: Dictionary) -> Control:
	var delta := int(cause.get("delta", 0))
	var label := String(cause.get("label", str(cause.get("cause", ""))))
	var tone := int(cause.get("tone", 0))

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(999)
	style.set_content_margin_all(6.0)
	style.content_margin_left = 9.0
	style.content_margin_right = 9.0
	match tone:
		SentimentScorer.TONE_BAD:
			style.bg_color = CHIP_BG_BAD
		SentimentScorer.TONE_GOOD:
			style.bg_color = CHIP_BG_GOOD
		_:
			style.bg_color = CHIP_BG_NEUTRAL
	panel.add_theme_stylebox_override("panel", style)

	var text := Label.new()
	# A signed delta reads as praise or as a complaint without a legend.
	text.text = "%s %s%d" % [label, "+" if delta > 0 else "", delta]
	text.add_theme_font_size_override("font_size", 11)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	match tone:
		SentimentScorer.TONE_BAD:
			text.add_theme_color_override("font_color", CHIP_FG_BAD)
		SentimentScorer.TONE_GOOD:
			text.add_theme_color_override("font_color", CHIP_FG_GOOD)
		_:
			text.add_theme_color_override("font_color", TEXT_STRONG)
	panel.add_child(text)
	return panel


func _refresh_minimum_size() -> void:
	if _rows_box != null:
		_rows_box.update_minimum_size()
	if _chips_box != null:
		_chips_box.update_minimum_size()
	update_minimum_size()
	reset_size()


func _on_follow_pressed() -> void:
	if _target == null or not is_instance_valid(_target):
		return
	EventBus.action_requested.emit(FOLLOW_ACTION, _target)


# --- duck typing ------------------------------------------------------------

func _rows_of(target: Object) -> Array:
	if not target.has_method("get_inspect_rows"):
		return []
	var raw: Variant = target.call("get_inspect_rows")
	return raw if raw is Array else []


func _agent_id_of(target: Object) -> StringName:
	if target.has_method("get_agent_id"):
		return StringName(str(target.call("get_agent_id")))
	return &""


func _sentiment() -> Object:
	return ServiceLocator.get_service(SENTIMENT_KEY)
