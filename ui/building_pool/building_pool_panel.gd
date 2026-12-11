class_name BuildingPoolPanel
extends GlassPanel
## BC6.3 — the district's Allowed Building Pool editor (lane H).
##
## The pool decides what automatic growth may build: a template-wide pin allows
## every elevation and colorway of one design, a variant pin allows one elevation,
## and a colorway pin allows one colorway of the template's selected elevation.
## This panel is the only player surface for those pins; the pool itself lives in
## the district's save (BC5.3) and is reached through `ParcelManager`, never
## through a systems import.
##
## Everything is late-bound and duck-typed:
##   * the pool owner answers `get_building_pool()` (the `&"parcels"` service);
##   * the design library, first to last: a Callable passed to `open_panel()`, the
##     mounted creator session's own `templates.rows`, a `&"building_library"` or
##     `&"blueprint_library"` service with `list_templates()`, rows handed in by the
##     opener with `set_template_rows()`, then the current read-only template
##     snapshot (`BlueprintLibrary.list_templates()`), so a fresh district shows
##     its stock designs before the Studio has ever opened. The direct snapshot
##     call is the one deliberate read-only exception to the duck-typing rule; it
##     goes away when BC7.1 registers the `&"building_library"` service.
## A missing owner or library is an honest empty state, never an error.
##
## The bound creator session is the library owner while it exists. Rows from an
## opener are a fallback for a district with no session, never a second authority.
##
## Only one visit's rows are ever shown: `open_panel()` rebinds the sources and
## `close_panel()` drops them, so a later (empty) session cannot read the previous
## session's library.
##
## Money never appears here: the pool pins designs, it does not price them.

signal closed()
## One pool mutation landed. The host and the growth policy read the same object,
## so nothing else needs a notification; this is for tests and a future status line.
signal pool_changed()

const SCOPE_TEMPLATE := &"template"
const SCOPE_VARIANT := &"variant"
const SCOPE_COLORWAY := &"colorway"
const SCOPES: Array[StringName] = [SCOPE_TEMPLATE, SCOPE_VARIANT, SCOPE_COLORWAY]
const SCOPE_LABELS: Array[String] = ["Whole template", "One elevation", "One colorway"]
const BODY_WIDTH := 380.0
const LIBRARY_SERVICE_KEYS: Array[StringName] = [&"building_library", &"blueprint_library"]
## The one service key the mounted creator host registers. Read through the
## locator so ui/ needs no import of the creator host script.
const CREATOR_HOST_KEY := &"building_creator_hud"
## Entries scroll inside this minimum height, so a full pool (20+ designs) keeps
## the card inside a 1280 x 720 screen; the other controls stay fixed.
const SCROLL_MIN_HEIGHT := 120.0

var _owner: Object = null
var _pool: Object = null
var _library_provider: Callable = Callable()
## True while the provider came from `open_panel()` (one visit). A provider set
## through `set_library_provider()` is sticky until the card closes.
var _provider_from_open := false
var _library_source := &""
var _session_rows: Array = []
var _session_rows_set := false
var _session_rows_cache: Array = []
var _session_rows_cached := false
var _snapshot_provider: Callable = Callable()
var _snapshot_cache: Array = []
var _snapshot_cached := false
var _clear_armed := false
var _rows: Array[Dictionary] = []
var _selected_template: StringName = &""
var _scope: StringName = SCOPE_TEMPLATE
var _selected_variant: StringName = &""
var _selected_colorway: StringName = &""

var _title: Label = null
var _intro: Label = null
var _scroll_host: Control = null
var _scroll: ScrollContainer = null
var _scroll_body: VBoxContainer = null
var _entries_box: VBoxContainer = null
var _empty_title: Label = null
var _empty_body: Label = null
var _empty_box: VBoxContainer = null
var _count_label: Label = null
var _status: Label = null
var _library_note: Label = null
var _template_row: HFlowContainer = null
var _scope_row: HFlowContainer = null
var _variant_row: HFlowContainer = null
var _colorway_row: HFlowContainer = null
var _include_button: Button = null
var _clear_button: Button = null
var _close_button: IconButton = null
var _entry_toggles: Dictionary = {}
var _remove_buttons: Dictionary = {}
var _template_buttons: Dictionary = {}
var _scope_buttons: Dictionary = {}
var _variant_buttons: Dictionary = {}
var _colorway_buttons: Dictionary = {}
var _entries_signature := "<unset>"
var _library_signature_value := "<unset>"
var _built := false


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_LG)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_ensure_built()
	refresh()


func _enter_tree() -> void:
	_ensure_built()


# --- public surface ---------------------------------------------------------

## Bind the owner and the optional library provider, then refresh. `parcels`
## defaults to the district's registered service; both may stay null, which the
## panel reports as an empty pool instead of failing.
func open_panel(parcels: Object = null, library: Callable = Callable()) -> void:
	_ensure_built()
	# IconButton._ready() resets its own focus mode to NONE; this panel is opened by
	# keyboard users too, so the close control takes focus again here.
	_close_button.focus_mode = Control.FOCUS_ALL
	_owner = parcels if parcels != null else ServiceLocator.get_service(&"parcels")
	# This visit defines its sources: neither an earlier opener's provider nor the
	# earlier snapshot may answer for it. A provider set through
	# set_library_provider() survives, because it was not scoped to an opener.
	if library.is_valid():
		_library_provider = library
		_provider_from_open = true
	elif _provider_from_open:
		_library_provider = Callable()
		_provider_from_open = false
	_snapshot_cached = false
	_snapshot_cache.clear()
	_session_rows_cached = false
	_session_rows_cache.clear()
	# A reopened card never shows the last action's confirmation as if it were new.
	_status.text = ""
	refresh()
	visible = true


func close_panel() -> void:
	if not visible:
		return
	visible = false
	# Nothing from this visit may leak to the next one.
	_library_provider = Callable()
	_provider_from_open = false
	_session_rows.clear()
	_session_rows_set = false
	_session_rows_cached = false
	_session_rows_cache.clear()
	_snapshot_cached = false
	_snapshot_cache.clear()
	closed.emit()


func is_open() -> bool:
	return visible


func set_library_provider(provider: Callable) -> void:
	_library_provider = provider
	_provider_from_open = false
	refresh()


## Rows handed in directly by the HUD (the session's own library) or by a test.
## They answer only while no creator session and no library service exist, and
## they are dropped on close.
func set_template_rows(rows: Array) -> void:
	_ensure_built()
	_session_rows = rows.duplicate(true)
	_session_rows_set = true
	# The opener's rows are the freshest ones this visit will see.
	_session_rows_cached = false
	_session_rows_cache.clear()
	if _built:
		refresh()


## Drop the rows a creator session handed in. The host calls this when that
## session ends, so the card can never re-list them in a later district.
func clear_template_rows() -> void:
	_session_rows.clear()
	_session_rows_set = false
	_session_rows_cached = false
	_session_rows_cache.clear()
	if _built:
		refresh()


## Replace the read-only stock snapshot source. Tests use it to prove the
## "no library at all" empty state; the game keeps `BlueprintLibrary`.
func set_snapshot_provider(provider: Callable) -> void:
	_snapshot_provider = provider
	_snapshot_cached = false
	_snapshot_cache.clear()
	if _built:
		refresh()


func refresh() -> void:
	_ensure_built()
	_disarm_clear()
	_pool = _resolve_pool()
	_rows = _parse_rows(_library_rows())
	# A selection that is no longer in the library must not disable Include
	# without saying why: take the first current design instead.
	if _selected_template == &"" or _selected_row().is_empty():
		_selected_variant = &""
		_selected_colorway = &""
		_selected_template = (
			StringName(str(_rows[0].get("template_id", &""))) if not _rows.is_empty() else &""
		)
	_refresh_library()
	_refresh_entries()
	_refresh_include()


func get_pool() -> Object:
	return _pool


func get_pool_count() -> int:
	if _pool == null or not _pool.has_method("get_entries"):
		return 0
	var entries: Variant = _pool.call("get_entries")
	return (entries as Array).size() if entries is Array else 0


func get_entry_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _entry_toggles.keys():
		out.append(StringName(id))
	return out


func get_entry_toggle(entry_id: StringName) -> CheckButton:
	_ensure_built()
	return _entry_toggles.get(entry_id) as CheckButton


func get_remove_button(entry_id: StringName) -> Button:
	_ensure_built()
	return _remove_buttons.get(entry_id) as Button


func get_template_button(template_id: StringName) -> Button:
	_ensure_built()
	return _template_buttons.get(template_id) as Button


func get_scope_button(scope: StringName) -> Button:
	_ensure_built()
	return _scope_buttons.get(scope) as Button


func get_variant_button(variant_id: StringName) -> Button:
	_ensure_built()
	return _variant_buttons.get(variant_id) as Button


func get_colorway_button(colorway_id: StringName) -> Button:
	_ensure_built()
	return _colorway_buttons.get(colorway_id) as Button


func get_include_button() -> Button:
	_ensure_built()
	return _include_button


func get_clear_button() -> Button:
	_ensure_built()
	return _clear_button


func get_close_button() -> IconButton:
	_ensure_built()
	return _close_button


## The scrolling entry list. Its height is the card's leftover space; the header,
## the include controls and the footer stay reachable (BC6.3 fix, F4).
func get_scroll_container() -> ScrollContainer:
	_ensure_built()
	return _scroll


## Height the card needs to show every row at once, before the entry list starts
## to scroll. The host sizes the card to this value, clamped to the screen.
func get_natural_height() -> float:
	_ensure_built()
	var minimum := get_combined_minimum_size().y
	# With no entries the scroll band is hidden and the empty copy sets the height.
	if not _scroll_host.visible:
		return minimum + 2.0
	var scroll_min := _scroll_host.get_combined_minimum_size().y
	var body := _scroll_body.get_combined_minimum_size().y
	return minimum - scroll_min + maxf(body, scroll_min) + 2.0


func get_empty_text() -> String:
	_ensure_built()
	var parts: Array[String] = [_empty_title.text, _empty_body.text]
	var text := " ".join(parts).strip_edges()
	return text


func get_status_text() -> String:
	_ensure_built()
	return _status.text if _status != null else ""


func get_library_note_text() -> String:
	_ensure_built()
	return _library_note.text if _library_note != null else ""


func is_library_note_visible() -> bool:
	_ensure_built()
	return _library_note != null and _library_note.visible


func get_count_text() -> String:
	_ensure_built()
	return _count_label.text if _count_label != null else ""


func get_selected_template() -> StringName:
	return _selected_template


func get_scope() -> StringName:
	return _scope


# --- resolution -------------------------------------------------------------

func _resolve_pool() -> Object:
	var owner := _owner
	if owner == null or not is_instance_valid(owner):
		owner = ServiceLocator.get_service(&"parcels")
	if owner == null or not is_instance_valid(owner):
		return null
	if not owner.has_method("get_building_pool"):
		return null
	var pool: Variant = owner.call("get_building_pool")
	return pool if pool != null else null


## The live library for this refresh. See the class comment for the order.
func _library_rows() -> Array:
	if _library_provider.is_valid():
		_library_source = &"provider"
		return _rows_of(_library_provider.call())
	var session_rows: Variant = _current_session_rows()
	if session_rows is Array:
		_library_source = &"session"
		return session_rows
	for key in LIBRARY_SERVICE_KEYS:
		var service := ServiceLocator.get_service(key)
		if service == null or not is_instance_valid(service):
			continue
		if service.has_method("list_templates"):
			_library_source = &"service"
			return _rows_of(service.call("list_templates"))
	if _session_rows_set:
		_library_source = &"opener"
		return _rows_of(_session_rows)
	_library_source = &"snapshot"
	return _snapshot_rows()


## The mounted creator session's rows, or null when no session is bound. A bound
## session with no designs answers `[]` on purpose: it is the authority for this
## visit, and the stock snapshot must not fill in for it.
func _current_session_rows() -> Variant:
	var host := ServiceLocator.get_service(CREATOR_HOST_KEY)
	if host == null or not is_instance_valid(host):
		return null
	if not host.has_method("is_bound") or not bool(host.call("is_bound")):
		return null
	# The card is modal, so the session cannot change under it: build the full
	# Studio snapshot once per visit, not once per Include press.
	if _session_rows_cached:
		return _rows_of(_session_rows_cache)
	if not host.has_method("get_session"):
		return null
	var session: Variant = host.call("get_session")
	if session == null or not is_instance_valid(session):
		return null
	if not session.has_method("get_editor_snapshot"):
		return null
	var snapshot: Variant = session.call("get_editor_snapshot")
	var rows: Array = []
	if snapshot is Dictionary:
		var block: Variant = (snapshot as Dictionary).get("templates", {})
		if block is Dictionary:
			rows = _rows_of((block as Dictionary).get("rows", []))
	_session_rows_cache = rows.duplicate(true)
	_session_rows_cached = true
	return rows


## The read-only template snapshot, read once per visit. This is what lets a new
## district show its stock designs before the Studio exists; a registered
## `&"building_library"` service (BC7.1) still answers first.
func _snapshot_rows() -> Array:
	if _snapshot_cached:
		return _rows_of(_snapshot_cache)
	_snapshot_cached = true
	var rows: Array = []
	if _snapshot_provider.is_valid():
		rows = _rows_of(_snapshot_provider.call())
	else:
		rows = BlueprintLibrary.list_templates()
	_snapshot_cache = rows.duplicate(true)
	return _rows_of(_snapshot_cache)


func _rows_of(value: Variant) -> Array:
	if value is Array:
		return (value as Array).duplicate(true)
	if value is Dictionary:
		var block: Dictionary = value
		var rows: Variant = block.get("rows", [])
		return (rows as Array).duplicate(true) if rows is Array else []
	return []


# --- sync -------------------------------------------------------------------

func _refresh_entries() -> void:
	var entries := _pool_entries()
	var signature := _entries_signature_for(entries)
	_empty_box.visible = entries.is_empty()
	# An empty list shows its explanation in the fixed column; the scroll band is
	# only there when there are rows to scroll through.
	_scroll_host.visible = not entries.is_empty()
	_scroll_host.custom_minimum_size.y = SCROLL_MIN_HEIGHT
	if signature == _entries_signature:
		_refresh_count()
		return
	_entries_signature = signature
	for child in _entries_box.get_children():
		_entries_box.remove_child(child)
		child.queue_free()
	_entry_toggles.clear()
	_remove_buttons.clear()
	for entry in entries:
		_add_entry_row(entry)
	_refresh_count()


func _refresh_count() -> void:
	var count := get_pool_count()
	_count_label.text = (
		"No designs included · growth stays idle"
		if count == 0
		else "%d %s included · growth uses them in a stable order" % [
			count,
			"design" if count == 1 else "designs",
		]
	)
	_clear_button.visible = count > 0
	_clear_button.disabled = count == 0


func _refresh_library() -> void:
	var signature := _library_signature()
	_library_note.visible = _rows.is_empty()
	# A bound session with no designs is not a missing library; say what the
	# player can do about it.
	_library_note.text = (
		"This session has no saved designs yet. Save one in the Building Studio and "
		+ "it appears here."
		if _library_source == &"session"
		else "The design library is not connected yet. Saved templates appear here "
		+ "once the Building Studio library is mounted."
	)
	if signature == _library_signature_value:
		_refresh_library_selection()
		return
	_library_signature_value = signature
	# Entry labels are built from these names, so a renamed library must rebuild
	# the rows even when the pool membership did not change.
	_entries_signature = "<unset>"
	for child in _template_row.get_children():
		_template_row.remove_child(child)
		child.queue_free()
	_template_buttons.clear()
	for row in _rows:
		var template_id := StringName(str(row.get("template_id", &"")))
		if template_id == &"":
			continue
		var button := _pill("PoolTemplate_%s" % str(template_id), _template_label(row), "Choose this design")
		button.pressed.connect(_on_template_pressed.bind(template_id))
		_template_row.add_child(button)
		_template_buttons[template_id] = button
	_refresh_library_selection()


func _refresh_library_selection() -> void:
	for id in _template_buttons:
		var button := _template_buttons[id] as Button
		if button != null:
			button.set_pressed_no_signal(StringName(id) == _selected_template)


func _refresh_include() -> void:
	var row := _selected_row()
	var has_row := not row.is_empty()
	for scope in SCOPES:
		var button := _scope_buttons.get(scope) as Button
		if button == null:
			continue
		button.set_pressed_no_signal(scope == _scope)
		button.disabled = not has_row or (scope == SCOPE_VARIANT and _variants_of(row).is_empty()) \
			or (scope == SCOPE_COLORWAY and _colorways_of(row).is_empty())
	_refresh_choice_row(_variant_row, _variant_buttons, _variants_of(row), &"variant_id", _selected_variant)
	_refresh_choice_row(_colorway_row, _colorway_buttons, _colorways_of(row), &"colorway_id", _selected_colorway)
	_include_button.disabled = _pool == null or not has_row or not _has_scope_choice(row)
	_include_button.tooltip_text = (
		"Add this design to the pool"
		if not _include_button.disabled
		else "Pick a design and the scope to include"
	)


## Same node-reuse rule as the creator panels: a row rebuild steals focus, so the
## buttons live until their ids or labels change.
func _refresh_choice_row(
	row_box: HFlowContainer,
	buttons: Dictionary,
	choices: Array[Dictionary],
	id_key: StringName,
	chosen: StringName
) -> void:
	var wanted: Array[StringName] = []
	for raw in choices:
		wanted.append(StringName(str(raw.get(id_key, &""))))
	row_box.visible = not wanted.is_empty()
	var existing: Array[StringName] = []
	for id in buttons.keys():
		existing.append(StringName(id))
	if existing != wanted:
		for child in row_box.get_children():
			row_box.remove_child(child)
			child.queue_free()
		buttons.clear()
		for raw in choices:
			var choice_id := StringName(str(raw.get(id_key, &"")))
			if choice_id == &"":
				continue
			var node_name := "PoolChoice_%s" % str(choice_id)
			var label_text := str(raw.get("name", "")).strip_edges()
			if label_text.is_empty():
				label_text = CreatorCatalog.humanize(choice_id)
			var button := _pill(node_name, label_text, "Include only %s" % label_text)
			if id_key == &"variant_id":
				button.pressed.connect(_on_variant_pressed.bind(choice_id))
			else:
				button.pressed.connect(_on_colorway_pressed.bind(choice_id))
			row_box.add_child(button)
			buttons[choice_id] = button
	for id in buttons:
		var button := buttons[id] as Button
		if button != null:
			button.set_pressed_no_signal(StringName(id) == chosen)


# --- build ------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	column.add_child(head)
	var head_icon := TextureRect.new()
	head_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_icon.texture = Icons.get_icon(&"ti-building-community")
	head_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	head_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head_icon.custom_minimum_size = Vector2(18, 18)
	head_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(head_icon)
	_title = _label("Allowed Building Pool", Tokens.FS_TITLE, Tokens.TEXT_900)
	_title.theme_type_variation = &"DisplayLabel"
	head.add_child(_title)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_close_button = IconButton.new()
	head.add_child(_close_button)
	_close_button.custom_minimum_size = Vector2(30, 30)
	_close_button.setup(&"ti-x", "Close the building pool", 14.0)
	_close_button.focus_mode = Control.FOCUS_ALL
	_close_button.pressed.connect(_on_close_pressed)

	_intro = _wrapped_label(
		"Automatic growth may only build designs included here. Manual building is "
		+ "not affected.",
		&"NumericLabel",
		Tokens.FS_TINY,
		Tokens.INK_800
	)
	column.add_child(_intro)

	# The entry list is the only part that grows without a bound. A bare Control
	# wrapper gives it a small minimum size; a ScrollContainer would report every
	# row and push the card off a 1280 x 720 screen.
	_scroll_host = Control.new()
	_scroll_host.name = "PoolScrollHost"
	_scroll_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll_host.clip_contents = true
	_scroll_host.custom_minimum_size = Vector2(0.0, SCROLL_MIN_HEIGHT)
	_scroll_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_scroll_host)

	_scroll = ScrollContainer.new()
	_scroll.name = "PoolScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.follow_focus = true
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll_host.add_child(_scroll)

	_scroll_body = VBoxContainer.new()
	_scroll_body.name = "PoolScrollBody"
	_scroll_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_body.add_theme_constant_override("separation", 8)
	_scroll.add_child(_scroll_body)

	_entries_box = VBoxContainer.new()
	_entries_box.name = "PoolEntries"
	_entries_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_entries_box.add_theme_constant_override("separation", 4)
	_scroll_body.add_child(_entries_box)

	_empty_box = VBoxContainer.new()
	_empty_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_box.add_theme_constant_override("separation", 3)
	column.add_child(_empty_box)
	_empty_title = _wrapped_label(
		"No designs are allowed yet", &"DisplayLabel", Tokens.FS_LABEL, Tokens.TEXT_900
	)
	_empty_box.add_child(_empty_title)
	_empty_body = _wrapped_label(
		"Automatic growth skips every vacant lot until you include at least one "
		+ "design below. Your treasury and the manual Build tools are unaffected.",
		&"NumericLabel",
		Tokens.FS_TINY,
		Tokens.INK_800
	)
	_empty_box.add_child(_empty_body)

	# The include controls stay outside the scroll: a long pool must not push the
	# only way to add a design off the screen.
	column.add_child(_rule())

	var include_caption := _label("INCLUDE A DESIGN", Tokens.FS_MICRO, Tokens.INK_800)
	include_caption.theme_type_variation = &"TrackedLabel"
	column.add_child(include_caption)
	_library_note = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	column.add_child(_library_note)
	_template_row = _flow()
	column.add_child(_template_row)
	_scope_row = _flow()
	column.add_child(_scope_row)
	for index in SCOPES.size():
		var scope: StringName = SCOPES[index]
		var button := _pill("PoolScope_%s" % str(scope), SCOPE_LABELS[index], "Include " + SCOPE_LABELS[index].to_lower())
		button.pressed.connect(_on_scope_pressed.bind(scope))
		_scope_row.add_child(button)
		_scope_buttons[scope] = button
	_variant_row = _flow()
	column.add_child(_variant_row)
	_colorway_row = _flow()
	column.add_child(_colorway_row)

	var include_footer := HBoxContainer.new()
	include_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	include_footer.add_theme_constant_override("separation", 8)
	column.add_child(include_footer)
	_include_button = Button.new()
	include_footer.add_child(_include_button)
	_include_button.text = "Include design"
	_include_button.theme_type_variation = &"PrimaryButton"
	_include_button.custom_minimum_size = Vector2(150.0, 30.0)
	_include_button.focus_mode = Control.FOCUS_ALL
	_include_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_include_button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_include_button.pressed.connect(_on_include_pressed)
	_status = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	include_footer.add_child(_status)

	column.add_child(_rule())

	var footer := HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_constant_override("separation", 8)
	column.add_child(footer)
	_count_label = _wrapped_label("", &"NumericLabel", Tokens.FS_TINY, Tokens.INK_800)
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(_count_label)
	_clear_button = _pill("PoolClear", "Clear pool", "Remove every design from the pool", false)
	_clear_button.pressed.connect(_on_clear_pressed)
	footer.add_child(_clear_button)


func _flow() -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 4)
	return flow


func _pill(node_name: String, text: String, tooltip: String, toggle: bool = true) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.tooltip_text = tooltip
	button.toggle_mode = toggle
	button.theme_type_variation = &"PillButton"
	button.custom_minimum_size.y = 26.0
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	return button


func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = Tokens.LINE_STRONG
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size.y = 1.0
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return rule


func _add_entry_row(entry: Dictionary) -> void:
	var entry_id := StringName(str(entry.get("id", &"")))
	if entry_id == &"":
		return
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	_entries_box.add_child(row)
	var toggle := CheckButton.new()
	toggle.name = "PoolEntry_%s" % str(entry_id)
	toggle.text = _entry_label(entry)
	toggle.button_pressed = bool(entry.get("enabled", true))
	toggle.tooltip_text = "Include this design in automatic growth"
	toggle.focus_mode = Control.FOCUS_ALL
	toggle.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle.toggled.connect(_on_entry_toggled.bind(entry_id))
	row.add_child(toggle)
	_entry_toggles[entry_id] = toggle
	var remove := IconButton.new()
	row.add_child(remove)
	remove.custom_minimum_size = Vector2(26, 26)
	remove.setup(&"ti-trash", "Remove this design from the pool", 12.0)
	remove.focus_mode = Control.FOCUS_ALL
	remove.pressed.connect(_on_remove_pressed.bind(entry_id))
	_remove_buttons[entry_id] = remove


# --- handlers ---------------------------------------------------------------

func _on_close_pressed() -> void:
	close_panel()


func _on_template_pressed(template_id: StringName) -> void:
	_selected_template = template_id
	_selected_variant = &""
	_selected_colorway = &""
	_refresh_library_selection()
	_refresh_include()


func _on_scope_pressed(scope: StringName) -> void:
	_scope = scope
	_refresh_include()


func _on_variant_pressed(variant_id: StringName) -> void:
	_selected_variant = variant_id
	_scope = SCOPE_VARIANT
	_refresh_include()


func _on_colorway_pressed(colorway_id: StringName) -> void:
	_selected_colorway = colorway_id
	_scope = SCOPE_COLORWAY
	_refresh_include()


func _on_include_pressed() -> void:
	if _pool == null:
		_status.text = "The district is not loaded yet. The pool arrives with it."
		return
	var template_id := _selected_template
	if template_id == &"":
		_status.text = "Pick a design first."
		return
	var row := _selected_row()
	# No pick yet means "the first choice": including must never silently widen
	# a variant pin into a template-wide one.
	var variant_id := _selected_variant if _scope == SCOPE_VARIANT else &""
	var colorway_id := _selected_colorway if _scope == SCOPE_COLORWAY else &""
	if _scope == SCOPE_VARIANT and variant_id == &"":
		var variants := _variants_of(row)
		variant_id = StringName(str(variants[0].get("variant_id", &""))) if not variants.is_empty() else &""
	if _scope == SCOPE_COLORWAY and colorway_id == &"":
		var colorways := _colorways_of(row)
		colorway_id = StringName(str(colorways[0].get("colorway_id", &""))) if not colorways.is_empty() else &""
	var added: Variant = _pool.call("add_entry", template_id, variant_id, colorway_id)
	if not (added is Dictionary):
		_status.text = "That design could not be included."
		return
	var result: Dictionary = added
	if bool(result.get("ok", false)):
		_status.text = "Included %s." % _scope_text(row, variant_id, colorway_id)
		_entries_signature = "<unset>"
		refresh()
		pool_changed.emit()
		return
	_status.text = str(result.get("reason", "That design is already included."))


func _on_entry_toggled(enabled: bool, entry_id: StringName) -> void:
	if _pool == null or not _pool.has_method("set_entry_enabled"):
		return
	if bool(_pool.call("set_entry_enabled", entry_id, enabled)):
		_status.text = (
			"Included again." if enabled else "Excluded. The entry stays in the pool."
		)
		_refresh_count()
		pool_changed.emit()


func _on_remove_pressed(entry_id: StringName) -> void:
	if _pool == null or not _pool.has_method("remove_entry"):
		return
	if bool(_pool.call("remove_entry", entry_id)):
		_status.text = "Removed from the pool."
		_entries_signature = "<unset>"
		refresh()
		pool_changed.emit()


## A wipe is saved district state, so it takes two presses: the first arms the
## button and says what the second will do.
func _on_clear_pressed() -> void:
	if _pool == null:
		return
	if not _clear_armed:
		_clear_armed = true
		_clear_button.text = "Clear all?"
		_status.text = "Press Clear all again to remove every design from the pool."
		return
	_clear_armed = false
	_clear_button.text = "Clear pool"
	if _pool.has_method("clear"):
		_pool.call("clear")
		_status.text = "Pool cleared. Growth stays idle until a design is included."
		_entries_signature = "<unset>"
		refresh()
		pool_changed.emit()


func _disarm_clear() -> void:
	_clear_armed = false
	if _clear_button != null:
		_clear_button.text = "Clear pool"


# --- helpers ----------------------------------------------------------------

func _pool_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _pool == null or not _pool.has_method("get_entries"):
		return out
	var entries: Variant = _pool.call("get_entries")
	if not (entries is Array):
		return out
	for raw in entries as Array:
		if raw is Dictionary:
			out.append(raw)
	return out


func _selected_row() -> Dictionary:
	for row in _rows:
		if StringName(str(row.get("template_id", &""))) == _selected_template:
			return row
	return {}


func _has_scope_choice(row: Dictionary) -> bool:
	match _scope:
		SCOPE_VARIANT:
			return _selected_variant != &"" or not _variants_of(row).is_empty()
		SCOPE_COLORWAY:
			return _selected_colorway != &"" or not _colorways_of(row).is_empty()
	return true


func _scope_text(row: Dictionary, variant_id: StringName, colorway_id: StringName) -> String:
	if colorway_id != &"":
		return "the %s colorway" % _choice_name(row, colorway_id, &"colorway_id")
	if variant_id != &"":
		return "the %s elevation" % _choice_name(row, variant_id, &"variant_id")
	return "the whole template"


func _choice_name(row: Dictionary, choice_id: StringName, id_key: StringName) -> String:
	var choices := _variants_of(row) if id_key == &"variant_id" else _colorways_of(row)
	for raw in choices:
		if StringName(str(raw.get(id_key, &""))) == choice_id:
			var name := str(raw.get("name", "")).strip_edges()
			return name if not name.is_empty() else CreatorCatalog.humanize(choice_id)
	return CreatorCatalog.humanize(choice_id)


func _entry_label(entry: Dictionary) -> String:
	var template_id := StringName(str(entry.get("template_id", &"")))
	var variant_id := StringName(str(entry.get("variant_id", &"")))
	var colorway_id := StringName(str(entry.get("colorway_id", &"")))
	var name := CreatorCatalog.humanize(template_id)
	var row := _row_for(template_id)
	if not row.is_empty():
		var label_text := str(row.get("name", "")).strip_edges()
		if not label_text.is_empty():
			name = label_text
	if colorway_id != &"":
		return "%s — %s colorway" % [name, _choice_name(row, colorway_id, &"colorway_id")]
	if variant_id != &"":
		return "%s — %s elevation" % [name, _choice_name(row, variant_id, &"variant_id")]
	return "%s — every elevation and colorway" % name


func _row_for(template_id: StringName) -> Dictionary:
	for row in _rows:
		if StringName(str(row.get("template_id", &""))) == template_id:
			return row
	return {}


func _template_label(row: Dictionary) -> String:
	var name := str(row.get("name", "")).strip_edges()
	if not name.is_empty():
		return name
	return CreatorCatalog.humanize(StringName(str(row.get("template_id", &""))))


func _variants_of(row: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = row.get("variants", [])
	if raw is Array:
		for entry in raw as Array:
			if entry is Dictionary:
				out.append(entry)
	return out


func _colorways_of(row: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = row.get("colorways", [])
	if raw is Array:
		for entry in raw as Array:
			if entry is Dictionary:
				out.append(entry)
	return out


func _parse_rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (value is Array):
		return out
	for entry in value as Array:
		if not (entry is Dictionary):
			continue
		var row: Dictionary = entry
		var template_id := StringName(str(row.get("template_id", row.get("id", &""))))
		if template_id == &"":
			continue
		var copy: Dictionary = row.duplicate(true)
		copy["template_id"] = template_id
		out.append(copy)
	return out


func _entries_signature_for(entries: Array[Dictionary]) -> String:
	var parts: Array[String] = []
	for entry in entries:
		parts.append("%s|%s|%s|%s|%d" % [
			str(entry.get("id", &"")),
			str(entry.get("template_id", &"")),
			str(entry.get("variant_id", &"")),
			str(entry.get("colorway_id", &"")),
			int(bool(entry.get("enabled", true))),
		])
	return "\n".join(parts)


func _library_signature() -> String:
	var parts: Array[String] = []
	for row in _rows:
		parts.append("%s|%s|%d|%d" % [
			str(row.get("template_id", &"")),
			_template_label(row),
			_variants_of(row).size(),
			_colorways_of(row).size(),
		])
	return "\n".join(parts)


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _wrapped_label(text: String, variation: StringName, font_size: int, color: Color) -> Label:
	var label := _label(text, font_size, color)
	if variation != &"":
		label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size = Vector2(BODY_WIDTH, 0.0)
	return label
