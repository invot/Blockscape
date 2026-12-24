extends "res://ui/build_mode/bm8_4_h/side_card.gd"
## The Decor card (BM9.3): a searchable browser of the small items, the player's
## favourites and recent ones, and what this building has: how many automatic
## details, in which set, and each one of them.

signal pictures_wanted

const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
const MenuFit := preload("res://ui/build_mode/bm8_4_h/menu_fit.gd")
const DetailCard := preload("res://ui/build_mode/bm9_3_h/detail_card.gd")
const FinishPicker := preload("res://ui/build_mode/bm9_3_h/finish_picker.gd")

const TABS := [[&"items", "Items"], [&"building", "This building"]]
const FAMILY_NAMES := {
	&"pot": "Pots", &"planter": "Planters", &"shutter": "Shutters", &"light": "Lights", &"mailbox": "Mailboxes",
	&"number": "House numbers", &"seating": "Seating", &"table": "Tables", &"menu": "Menu boards",
	&"display": "Shop displays", &"sign": "Signs", &"canopy": "Canopies", &"vent": "Vents", &"service": "Service",
}
## Below this a detail needs the player's eye: it has a row in the list even among many.
const STATUS_WORDS := {"moved": "moved to fit", "lost": "no room", "dormant": "waiting for its place",
	"missing": "item not available"}
const TILE := Vector2(126, 90)
const PICTURE_WIDTH := 64

var tab := &"items"
var tab_buttons: Dictionary = {}
var tab_pages: Dictionary = {}
var search: LineEdit = null
var groups: VBoxContainer = null
var tiles: Dictionary = {} ## group:item id -> tile button
var stars: Dictionary = {} ## group:item id -> star button
var empty_line: Label = null
var hint: Label = null
var add_button: Button = null
var automatic: CheckButton = null
var density: HSlider = null
var density_reading: Label = null
var set_menu: OptionButton = null
var counts: Label = null
var restore_all: Button = null
var list: VBoxContainer = null

var _armed := ""
var _shelf_signature := ""
var _list_signature := ""
var _set_signature := ""
var _prices: Dictionary = {} ## item id -> cents, from the session


static func offered(state: Dictionary) -> bool:
	return state.has("detail_rules") and not bool(state.get("templates_open", false))


func build() -> void:
	name = "DecorCard"
	build_frame()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	head.add_child(row)
	for spec: Array in TABS:
		var id: StringName = spec[0]
		var button := _small(row, spec[1], "", func() -> void: show_tab(id))
		button.name = "tab_" + String(id)
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_buttons[id] = button
		tab_pages[id] = _column(pages)
	search = LineEdit.new()
	search.name = "Search"
	search.placeholder_text = "Search items"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_text: String) -> void:
		_shelf_signature = ""
		_rebuild_items()
		scroll.scroll_vertical = 0)
	search.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_cancel"):
			search.clear()
			search.text_changed.emit("")
			search.release_focus()
			search.accept_event())
	head.add_child(search)
	groups = _column(tab_pages[&"items"])
	empty_line = _note(tab_pages[&"items"], "")
	_build_building(tab_pages[&"building"])
	hint = _note(foot, "Click a wall, porch or the ground. Esc leaves.")
	add_button = _small(foot, "Place it for me", "On the chosen wall, or beside the front door",
		func() -> void: send(&"add_detail", {"item": _armed}))
	add_button.name = "add_for_me"
	show_tab(tab)


func _build_building(page: VBoxContainer) -> void:
	automatic = CheckButton.new()
	automatic.name = "Automatic"
	automatic.text = "Automatic details"
	automatic.focus_mode = Control.FOCUS_NONE
	automatic.tooltip_text = "Let the game furnish this building. What you set yourself stays."
	automatic.toggled.connect(func(on: bool) -> void:
		send(&"set_detail_rules", {"on": on}))
	page.add_child(automatic)
	density_reading = _overline(page, "HOW MANY")
	density = HSlider.new()
	density.name = "Density"
	density.min_value = 0.05
	density.max_value = 1.0
	density.step = 0.05
	density.focus_mode = Control.FOCUS_NONE
	density.value_changed.connect(func(value: float) -> void:
		send(&"set_detail_rules", {"key": "density", "value": value}))
	density.drag_started.connect(func() -> void: send(&"begin_stroke"))
	density.drag_ended.connect(func(_changed: bool) -> void: send(&"end_stroke"))
	page.add_child(density)
	set_menu = OptionButton.new()
	set_menu.name = "Set"
	set_menu.theme_type_variation = &"PillButton"
	set_menu.focus_mode = Control.FOCUS_NONE
	set_menu.tooltip_text = "Which kind of things the game picks from"
	set_menu.item_selected.connect(func(index: int) -> void:
		send(&"set_detail_rules", {"key": "set", "value": set_menu.get_item_metadata(index)}))
	page.add_child(set_menu)
	MenuFit.attach(set_menu)
	counts = _note(page, "")
	restore_all = _small(page, "Restore automatic",
		"Bring back what you removed or changed. Locked and detached ones stay.",
		func() -> void: send(&"restore_detail", {"scope": &"building"}))
	restore_all.name = "restore_all"
	list = _column(page)


func show_tab(id: StringName) -> void:
	tab = id
	for key: StringName in tab_pages:
		(tab_buttons[key] as Button).set_pressed_no_signal(key == id)
		(tab_pages[key] as Control).visible = key == id
	search.visible = id == &"items"
	scroll.scroll_vertical = 0
	fit_later()


func refresh(state: Dictionary) -> void:
	_armed = str(state.get("detail_tool", "")) if state.get("tool", &"") == &"detail" else ""
	hint.text = "%sClick a wall, porch or the ground. Esc leaves." % _price_words(_armed)
	hint.visible = not _armed.is_empty()
	add_button.visible = not _armed.is_empty()
	for row: Dictionary in state.get("detail_items", []):
		_prices[str(row["id"])] = int(row.get("cents", 0))
	_rebuild_items()
	for key: String in tiles:
		(tiles[key] as Button).set_pressed_no_signal(key.get_slice(":", 1) == _armed)
	_show_building(state)
	fit_later()


## The items that answer a search: by name, kind or set.
static func matching_ids(text: String) -> Array[StringName]:
	var wanted := text.strip_edges().to_lower()
	var out: Array[StringName] = []
	for id: StringName in Decor.ids():
		if wanted.is_empty():
			out.append(id)
			continue
		var info := Decor.info(id)
		var words := "%s %s" % [info.get("label", ""), FAMILY_NAMES.get(info.get("family"), "")]
		for collection: Variant in info.get("collections", []):
			words += " " + str(Decor.collection(collection).get("label", "")) + " " + str(collection)
		if words.to_lower().contains(wanted):
			out.append(id)
	return out


func _price_words(id: String) -> String:
	var cents := int(_prices.get(id, 0))
	return "%s each. " % HudFormat.format_money_whole(cents) if cents > 0 else ""


func arm(id: StringName) -> void:
	if String(id) == _armed:
		send(&"set_tool", {"value": &"select"})
	else:
		if FinishPicker.may_record():
			FinishShelf.note_recent(FinishShelf.ITEM, id)
		send(&"set_detail_tool", {"item": id})


func _rebuild_items() -> void:
	var favourites := FinishShelf.known(FinishShelf.favourites(FinishShelf.ITEM), Decor.has)
	var recent := FinishShelf.known(FinishShelf.recent(FinishShelf.ITEM), Decor.has).slice(0, 4)
	var signature := str([search.text, favourites, recent])
	if signature == _shelf_signature:
		return
	_shelf_signature = signature
	clear(groups)
	tiles.clear()
	stars.clear()
	var found := matching_ids(search.text)
	if search.text.strip_edges().is_empty():
		_group("fav", "Favourites", favourites)
		_group("recent", "Recent", recent)
	var by_family: Dictionary = {}
	for id in found:
		var family: StringName = Decor.info(id).get("family", &"")
		if not by_family.has(family):
			by_family[family] = []
		(by_family[family] as Array).append(id)
	for family: StringName in FAMILY_NAMES:
		if by_family.has(family):
			_group("all", FAMILY_NAMES[family], by_family[family])
	empty_line.visible = found.is_empty()
	empty_line.text = "No items match “%s”." % search.text.strip_edges()
	pictures_wanted.emit()


func _group(group: String, title: String, ids: Array) -> void:
	if ids.is_empty():
		return
	_overline(groups, title.to_upper())
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	groups.add_child(grid)
	for id: StringName in ids:
		_tile(grid, group, id)


func _tile(grid: GridContainer, group: String, id: StringName) -> void:
	var info := Decor.info(id)
	var key := "%s:%s" % [group, id]
	var tile: Button = make_button.call(str(info.get("label", id)), "%sThen click where it goes" % _price_words(String(id)),
		func() -> void: arm(id), "")
	tile.name = "%s_%s" % [group, id]
	tile.toggle_mode = true
	tile.set_pressed_no_signal(String(id) == _armed)
	tile.custom_minimum_size = TILE
	tile.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	tile.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tile.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tile.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	tile.add_theme_constant_override("icon_max_width", PICTURE_WIDTH)
	tile.icon = Icons.get_icon(&"ti-home")
	tile.set_meta("item", id)
	grid.add_child(tile)
	var star := Button.new()
	star.flat = true
	star.focus_mode = Control.FOCUS_NONE
	star.toggle_mode = true
	var liked := FinishShelf.is_favourite(FinishShelf.ITEM, id)
	star.set_pressed_no_signal(liked)
	star.text = "★" if liked else "☆"
	star.tooltip_text = "Take it off your favourites" if liked else "Keep it in your favourites"
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		star.add_theme_color_override(state, Tokens.GOLD_500 if liked else Tokens.TEXT_500)
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		star.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	star.toggled.connect(func(on: bool) -> void:
		FinishShelf.set_favourite(FinishShelf.ITEM, id, on)
		_shelf_signature = ""
		_rebuild_items.call_deferred())
	tile.add_child(star)
	star.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 2)
	star.name = "star"
	tiles[key] = tile
	stars[key] = star


func _show_building(state: Dictionary) -> void:
	var rules: Dictionary = state.get("detail_rules", {})
	var on := bool(rules.get("on", false))
	automatic.set_pressed_no_signal(on)
	density.visible = on
	density_reading.visible = on
	set_menu.visible = on
	var amount := float(rules.get("density", 0.5))
	density.set_value_no_signal(amount)
	density_reading.text = "HOW MANY  %d%%" % roundi(amount * 100.0)
	var sets: Array = rules.get("sets", [])
	var signature := str([sets, rules.get("automatic")])
	if signature != _set_signature:
		_set_signature = signature
		set_menu.clear()
		var by_use := str(rules.get("automatic", ""))
		for row: Dictionary in sets:
			if str(row["id"]) == by_use:
				by_use = str(row.get("label", by_use))
		set_menu.add_item("Set by use (%s)" % by_use.capitalize() if not by_use.is_empty() else "Set by use")
		set_menu.set_item_metadata(0, "")
		for row: Dictionary in sets:
			set_menu.add_item("%s set" % row.get("label", row["id"]))
			set_menu.set_item_metadata(set_menu.item_count - 1, str(row["id"]))
	for i in set_menu.item_count:
		if str(set_menu.get_item_metadata(i)) == str(rules.get("set", "")):
			set_menu.select(i)
	var tally: Dictionary = rules.get("counts", {})
	var parts: Array[String] = []
	for spec: Array in [["auto", "automatic"], ["custom", "your choice"], ["locked", "locked"],
			["off", "removed"], ["detached", "detached"], ["placed", "added"]]:
		if int(tally.get(spec[0], 0)) > 0:
			parts.append("%d %s" % [int(tally[spec[0]]), spec[1]])
	counts.text = " · ".join(parts)
	counts.visible = not parts.is_empty()
	restore_all.visible = int(tally.get("custom", 0)) + int(tally.get("off", 0)) > 0
	_show_list(state.get("details", []))


## Every detail under the place it stands at, the ones the player touched first,
## so a removed one can be found.
func _show_list(rows: Array) -> void:
	var signature := str(rows)
	if signature == _list_signature:
		return
	_list_signature = signature
	clear(list)
	var places: Dictionary = {"Yours": []}
	for row: Dictionary in rows:
		var place := "Yours" if str(row.get("state", "auto")) != "auto" else str(row.get("host_label", ""))
		if not places.has(place):
			places[place] = []
		(places[place] as Array).append(row)
	for place: String in places:
		var held: Array = places[place]
		if held.is_empty():
			continue
		_overline(list, place.to_upper())
		var flow := _flow(list)
		var met: Dictionary = {}
		for row: Dictionary in held:
			var label := str(row.get("label", ""))
			met[label] = int(met.get(label, 0)) + 1
			_list_row(flow, row, place == "Yours", int(met[label]))


func _list_row(parent: Control, row: Dictionary, mine: bool, nth: int) -> void:
	var id: Variant = row.get("id")
	var state := str(row.get("state", "auto"))
	var words: Array[String] = [str(row.get("label", "")) + (" %d" % nth if nth > 1 else "")]
	if mine:
		words.append(str(row.get("host_label", "")))
		words.append(str(DetailCard.STATE_WORDS.get(state, state.capitalize())))
	words.append(str(STATUS_WORDS.get(str(row.get("status", "ok")), "")))
	var text := " · ".join(words.filter(func(w: String) -> bool: return not w.is_empty()))
	var button: Button
	if state == "off":
		button = _small(parent, "Restore: " + text, "Bring it back",
			func() -> void: send(&"restore_detail", {"id": id}))
	else:
		button = _small(parent, text, "Select it", func() -> void: send(&"select_detail", {"value": id}))
	button.name = "detail_%s" % str(id).validate_node_name()
	if mine:
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size.x = WIDTH - 10.0
