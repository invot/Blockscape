class_name InspectorCard
extends GlassPanel
## Generic inspector (contract §7). It reads no domain data: an object is
## inspectable when it answers get_inspect_rows(), and every action id goes back
## out through EventBus.action_requested(id, target). The only domain-shaped facts
## here are the two default action sets below, which are presentation copy — the
## card never imports a system or a data class.
##
## P2.3 finishes the surface:
##   - a 120 ms fade in and out (`advance_fade()` is the headless clock);
##   - per-kind default actions: "Edit Shell in Builder" and "Relocate" for a
##     building; a citizen has no placeholder action (UX2.5 hides unfinished
##     controls instead of showing them disabled);
##   - a tone 2 warning row (UX1.5's utility status) uses the warning colour plus
##     an icon, so colour is never the only signal;
##   - zero rows collapse instead of leaving an empty band;
##   - the card is clamped fully inside the viewport and hides on an empty selection
##     (the HUD calls hide_card()).
##
## A target that already declares one of the default ids keeps its own label, so the
## card never shows two "Relocate" buttons.
##
## BC6.3 adds one entry that is not an action id: "Edit on Lot" opens the live-lot
## Studio session through the approved `edit_live_lot` action (DESIGN.md shared
## route names). It is a separate footer control on purpose: the card's action list
## is frozen by the P2.3 tests, and a parcel/building still keeps Relocate exactly
## as it was.

signal config_requested(action_id: StringName, title: String, schema: Dictionary)

## The approved live-lot entry. The owning lane listens for this on
## EventBus.action_requested and receives the whole parcel or building as target.
const EDIT_LIVE_LOT := &"edit_live_lot"
## BM6.4: the doors and gates of the selection, and the tags while a path is drawn.
const LinkList := preload("res://ui/build_mode/bm6_4_h/link_list.gd")
const LinkPreview := preload("res://ui/build_mode/bm6_4_h/link_preview.gd")
## A card lists this many; the rest are reached by clicking the gate itself.
const LINKS_SHOWN := 3
const LIVE_LOT_KINDS: Array[StringName] = [&"parcel", &"building"]

const MIN_WIDTH := 260.0
const SCREEN_MARGIN := 16.0
const ANCHOR_OFFSET := Vector2(18, 18)
const FADE_SECONDS := 0.12
const TONE_COLORS := [Tokens.TEXT_900, Tokens.GREEN_500, Tokens.GOLD_500, Tokens.RED_500]
const TONE_WARNING := 2
## The same tones as text. Gold and green mark a bar or an icon well enough, but words on the
## glass need more contrast.
const TONE_TEXT := [Tokens.TEXT_900, Color("1f7246"), Color("7a5610"), Color("b3283c")]
## Shown beside a tone 2 row so its warning does not depend on colour alone.
const WARNING_ICON := &"ti-info-circle"
const WARNING_ICON_SIZE := 12.0

## Default actions per inspect kind. Target-supplied actions win by id.
const BUILDING_EXTRAS := [
	{"id": &"edit_shell", "label": "Edit Shell in Builder"},
	{"id": &"relocate", "label": "Relocate"},
]

var _target: Object = null
var _live_lot_button: Button = null
var _title: Label = null
var _badge_panel: PanelContainer = null
var _badge: Label = null
var _rows_box: VBoxContainer = null
var _links: LinkList = null
var _links_more: Label = null
var _actions_box: HFlowContainer = null
var _tone_colors: Array[Color] = []
var _row_icons: Array[TextureRect] = []
var _action_order: Array[StringName] = []
var _action_schemas: Dictionary = {}
var _action_disabled: Dictionary = {}
var _built := false
var _fade := 1.0
var _fade_target := 1.0
var _hide_when_faded := false
var _suppressed := false


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_MD)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_ensure_built()
	# Rows that go away (a service that got connected) must not leave a gap below.
	minimum_size_changed.connect(reset_size, CONNECT_DEFERRED)
	_apply_fade()
	EventBus.stack_changed.connect(_on_stack_changed)
	if ServiceLocator.get_service(LinkPreview.SERVICE_KEY) == null:
		var preview := LinkPreview.new()
		ServiceLocator.register(LinkPreview.SERVICE_KEY, preview)
		preview.tree_exiting.connect(func() -> void: ServiceLocator.unregister(LinkPreview.SERVICE_KEY, preview))
		add_child(preview)


func _process(delta: float) -> void:
	advance_fade(delta)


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
	_rebuild_actions(actions if actions is Array else [], kind)
	_rebuild_live_lot_entry(kind)
	_show_links()
	_refresh_minimum_size()

	if not visible:
		_fade = 0.0
	visible = not _suppressed
	_hide_when_faded = false
	_fade_target = 1.0
	_apply_fade()
	set_process(true)
	return true


## Start the fade-out. `is_showing()` turns false at once, so a cleared selection
## never leaves a live target behind; the node itself stays up for the 120 ms.
func hide_card() -> void:
	_target = null
	if not visible:
		_fade = 0.0
		_hide_when_faded = false
		_apply_fade()
		set_process(false)
		return
	_fade_target = 0.0
	_hide_when_faded = true
	set_process(true)


## Steps out of the way while the player picks more things near the card (Shift
## held, or a group selected). The target is kept, so the card comes back.
func set_suppressed(value: bool) -> void:
	if value == _suppressed:
		return
	_suppressed = value
	if _target != null:
		visible = not value


func is_suppressed() -> bool:
	return _suppressed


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


func is_rows_visible() -> bool:
	return _rows_box != null and _rows_box.visible


func get_row_tone_color(index: int) -> Color:
	if index < 0 or index >= _tone_colors.size():
		return Tokens.PEARL_0
	return _tone_colors[index]


## The warning icon for a tone 2 row, or null for every other row.
func get_row_icon(index: int) -> TextureRect:
	if index < 0 or index >= _row_icons.size():
		return null
	return _row_icons[index]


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


func get_action_button(action_id: StringName) -> Button:
	var index := _index_of_action(action_id)
	var buttons := get_action_buttons()
	if index < 0 or index >= buttons.size():
		return null
	return buttons[index]


func get_action_ids() -> Array[StringName]:
	return _action_order.duplicate()


## The BC6.3 live-lot entry. Null is impossible once built; hidden for kinds that
## have no lot session (a citizen, a road, a prop).
func get_live_lot_button() -> Button:
	_ensure_built()
	return _live_lot_button


func is_live_lot_available() -> bool:
	return _live_lot_button != null and _live_lot_button.visible and _target != null


func get_link_list() -> LinkList:
	_ensure_built()
	return _links


func is_action_disabled(action_id: StringName) -> bool:
	return bool(_action_disabled.get(action_id, false))


# --- fade -------------------------------------------------------------------

## Step the 120 ms fade without waiting on frames (tests, and a paused tree).
func advance_fade(delta: float) -> void:
	if is_equal_approx(_fade, _fade_target):
		# finish_fade() also honours _hide_when_faded: a selection cleared before
		# the first fade step must not leave an invisible click shield on screen.
		finish_fade()
		return
	var step := maxf(delta, 0.0) / FADE_SECONDS
	_fade = move_toward(_fade, _fade_target, step)
	_apply_fade()
	if not is_equal_approx(_fade, _fade_target):
		return
	if is_equal_approx(_fade, 0.0) and _hide_when_faded:
		visible = false
		_hide_when_faded = false
	set_process(false)


## Land on the current target at once (tests, and a mode change that must not fade).
func finish_fade() -> void:
	_fade = _fade_target
	_apply_fade()
	if is_equal_approx(_fade, 0.0) and _hide_when_faded:
		visible = false
		_hide_when_faded = false
	# Settled means no per-frame work, whichever target this landed on.
	set_process(false)


func get_fade_alpha() -> float:
	return _fade


func is_fading() -> bool:
	return not is_equal_approx(_fade, _fade_target)


func _apply_fade() -> void:
	modulate = Color(1.0, 1.0, 1.0, _fade)


## Place near the selection, clamped fully inside the viewport.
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
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 4)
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
	_rows_box.add_theme_constant_override("separation", 1)
	column.add_child(_rows_box)

	# BC6.3: the live-lot entry sits above the frozen action list. It is one wide
	# button, so it reads as the card's primary next step without renaming or
	# reordering any action id.
	_links = LinkList.new()
	_links.chosen.connect(_on_link_chosen)
	column.add_child(_links)
	_links_more = Label.new()
	_links_more.theme_type_variation = &"NumericLabel"
	_links_more.visible = false
	column.add_child(_links_more)

	_live_lot_button = Button.new()
	_live_lot_button.name = "EditOnLot"
	_live_lot_button.text = "Build on this lot"
	_live_lot_button.tooltip_text = "Design a building on this lot; nothing is charged until you build"
	_live_lot_button.theme_type_variation = &"PillButton"
	_live_lot_button.custom_minimum_size = Vector2(0.0, 44.0)
	_live_lot_button.focus_mode = Control.FOCUS_ALL
	_live_lot_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_live_lot_button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_live_lot_button.visible = false
	_live_lot_button.pressed.connect(_on_live_lot_pressed)
	column.add_child(_live_lot_button)

	_actions_box = HFlowContainer.new()
	_actions_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions_box.add_theme_constant_override("h_separation", 6)
	_actions_box.add_theme_constant_override("v_separation", 6)
	column.add_child(_actions_box)


func _rebuild_rows(rows: Array) -> void:
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	_tone_colors.clear()
	_row_icons.clear()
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

		var icon: TextureRect = null
		if tone == TONE_WARNING:
			icon = TextureRect.new()
			icon.name = "WarningIcon"
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.texture = Icons.get_mask(WARNING_ICON)
			icon.modulate = tone_color
			icon.custom_minimum_size = Vector2(WARNING_ICON_SIZE, WARNING_ICON_SIZE)
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			icon.tooltip_text = "Warning"
			line.add_child(icon)
		_row_icons.append(icon)

		var label := Label.new()
		label.text = String(entry.get("label", ""))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		label.add_theme_color_override("font_color", Tokens.INK_700)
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
		value.add_theme_color_override("font_color", TONE_TEXT[tone])
		value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(value)

	# An empty row box must leave no band behind: a hidden child takes no separation.
	_rows_box.visible = _rows_box.get_child_count() > 0


func _rebuild_actions(actions: Array, kind: StringName) -> void:
	for child in _actions_box.get_children():
		_actions_box.remove_child(child)
		child.queue_free()
	_action_order.clear()
	_action_schemas.clear()
	_action_disabled.clear()

	var merged: Array[Dictionary] = []
	var seen: Dictionary = {}
	for action in actions:
		if not (action is Dictionary):
			continue
		var entry: Dictionary = action
		var action_id := StringName(str(entry.get("id", "")))
		if action_id == &"" or seen.has(action_id):
			continue
		seen[action_id] = true
		merged.append(entry)
	for extra in _extras_for(kind):
		var extra_id := StringName(extra.get("id", ""))
		if extra_id == &"" or seen.has(extra_id):
			continue
		seen[extra_id] = true
		merged.append(extra)

	for entry in merged:
		_add_action_button(entry)
	_actions_box.visible = _actions_box.get_child_count() > 0


func _add_action_button(entry: Dictionary) -> void:
	var action_id := StringName(str(entry.get("id", "")))
	if action_id == &"":
		return
	var schema: Variant = entry.get("schema", {})
	if schema is Dictionary and not (schema as Dictionary).is_empty():
		_action_schemas[action_id] = (schema as Dictionary).duplicate(true)

	# No node name: an action id is a StringName from another lane and could hold a
	# character Node.name rejects. `_action_order` is the id list, not the tree.
	var button := Button.new()
	button.text = String(entry.get("label", String(action_id).capitalize()))
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	if bool(entry.get("toggle", false)):
		button.toggle_mode = true
	var blocked := bool(entry.get("disabled", false))
	if blocked:
		button.disabled = true
		button.tooltip_text = String(entry.get("tooltip", ""))
		_action_disabled[action_id] = true
	button.pressed.connect(_on_action_pressed.bind(action_id))
	_actions_box.add_child(button)
	_action_order.append(action_id)


static func _extras_for(kind: StringName) -> Array:
	if kind == &"building":
		return BUILDING_EXTRAS
	return []


## The one entry a selected parcel/building gets that is not in `actions`. A
## target that already publishes `edit_live_lot` keeps its own button instead of
## a second copy, so a producer can own the entry when it wants to.
func _rebuild_live_lot_entry(kind: StringName) -> void:
	var declared := _action_order.has(EDIT_LIVE_LOT)
	# A building that already offers its shell editor needs no second way in.
	var show := LIVE_LOT_KINDS.has(kind) and not declared and not _action_order.has(&"edit_shell")
	_live_lot_button.visible = show
	if not show:
		return
	if kind == &"building":
		_live_lot_button.text = "Edit Building on Lot"
		_live_lot_button.tooltip_text = (
			"Reshape this building where it stands; the district stays unchanged until you apply"
		)
	else:
		_live_lot_button.text = "Build on this lot"
		_live_lot_button.tooltip_text = (
			"Design a building on this lot, among its neighbours; nothing is charged until you build"
		)


func _on_live_lot_pressed() -> void:
	if _target == null or not is_instance_valid(_target):
		return
	EventBus.action_requested.emit(EDIT_LIVE_LOT, _target)


func _refresh_minimum_size() -> void:
	if _rows_box != null:
		_rows_box.update_minimum_size()
	if _actions_box != null:
		_actions_box.update_minimum_size()
	update_minimum_size()
	reset_size()


func _index_of_action(action_id: StringName) -> int:
	return _action_order.find(action_id)


func _on_action_pressed(action_id: StringName) -> void:
	# A disabled action declared by a target is inert even if a caller emits the
	# button's signal directly, so no test and no code path can fake it into the bus.
	if bool(_action_disabled.get(action_id, false)):
		return
	EventBus.action_requested.emit(action_id, _target)
	var schema := get_action_schema(action_id)
	if not schema.is_empty():
		config_requested.emit(action_id, get_title_text(), schema)


# --- links (BM6.4) ----------------------------------------------------------

## The view rows of the target: a building's or lot's entrances, a fence's gates.
func _link_rows() -> Array:
	if _target == null or not is_instance_valid(_target):
		return []
	var fence: Variant = _target.get(&"fence_id")
	if fence != null and StringName(fence) != &"":
		var picked := int(_target.get(&"link_id"))
		return _links_of(&"fence_links", [StringName(fence)]).filter(
			func(row: Dictionary) -> bool: return picked < 0 or int(row.get("id", 0)) == picked)
	var kind := StringName(str(_read(_target, "get_inspect_kind", "")))
	if kind == &"building":
		return _links_of(&"building_links", [StringName(str(_target.get(&"id")))])
	if kind == &"parcel":
		var ids: Variant = _target.get(&"building_ids")
		return _links_of(&"building_links", ids if ids is Array else [])
	return []


func _links_of(key: StringName, targets: Array) -> Array:
	var service: Object = ServiceLocator.get_service(key)
	var out: Array = []
	if service == null or not service.has_method(&"get_links"):
		return out
	for id: StringName in targets:
		out.append_array(service.call(&"get_links", id))
	return out


func _show_links() -> void:
	var rows := _link_rows()
	# What needs the player comes first: suggestions and problems.
	var urgent := rows.filter(_needs_player)
	rows = urgent + rows.filter(func(row: Dictionary) -> bool: return not _needs_player(row))
	# A picked gate is already the card's title.
	var picked: Variant = _target.get(&"link_id") if is_instance_valid(_target) else null
	_links.titled = picked == null or int(picked) < 0
	_links.show_rows(rows.slice(0, LINKS_SHOWN))
	var left := rows.size() - LINKS_SHOWN
	_links_more.visible = left > 0
	_links_more.text = "%d more not listed" % left


func _needs_player(row: Dictionary) -> bool:
	return str(row.get("state", "")) == LinkRules.OFFER or not (row.get("issue", {}) as Dictionary).is_empty()


func _on_link_chosen(row: Dictionary, verb: StringName, value: Variant) -> void:
	var key := &"fence_links" if StringName(row.get("target_kind", &"")) == &"fence" else &"building_links"
	var service: Object = ServiceLocator.get_service(key)
	if service == null or not service.has_method(&"link_action"):
		return
	# The owner says why when it refuses.
	service.call(&"link_action", StringName(row.get("target", &"")), int(row.get("id", 0)), verb, value)
	refresh_links()


## Read the rows again after an edit, an undo or a redo.
func refresh_links() -> void:
	if _target == null or not is_instance_valid(_target) or not _built:
		return
	# A gate or fence that an undo took away leaves no card behind.
	if _target.has_method(&"is_live") and not bool(_target.call(&"is_live")):
		hide_card()
		return
	if _target.has_method(&"get_link"):
		var rows: Variant = _read(_target, "get_inspect_rows", [])
		_rebuild_rows(rows if rows is Array else [])
		_title.text = str(_read(_target, "get_inspect_title", _title.text))
	_show_links()
	_refresh_minimum_size()
	_keep_on_screen.call_deferred()


func _keep_on_screen() -> void:
	if not is_inside_tree():
		return
	var room := get_viewport_rect().size - size - Vector2(SCREEN_MARGIN, SCREEN_MARGIN)
	position = position.min(room.max(Vector2(SCREEN_MARGIN, SCREEN_MARGIN)))


func _on_stack_changed(_can_undo: bool, _can_redo: bool) -> void:
	if _target != null and visible:
		refresh_links.call_deferred()


# --- duck typing ------------------------------------------------------------

func _read(target: Object, method: String, fallback: Variant) -> Variant:
	if target == null or not is_instance_valid(target):
		return fallback
	if not target.has_method(method):
		return fallback
	return target.call(method)
