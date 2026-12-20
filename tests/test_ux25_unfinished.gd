extends "res://tests/TestCase.gd"
## UX2.5 — hide the unfinished controls and make the overlays colour-blind safe
## (PLAN §2, F13 and the overlay half of F19).

const BANNED := ["coming", "not connected", "not available yet"]
const VIEWPORT := Vector2(1280, 720)
const POOL_EMPTY := "No saved designs yet. Make one in the Studio."


class FakeInspectable:
	extends RefCounted
	var kind := &"building"
	var title := "Corner shop"
	var rows: Array = []
	var actions: Array = []

	func get_inspect_kind() -> StringName:
		return kind

	func get_inspect_title() -> String:
		return title

	func get_inspect_rows() -> Array:
		return rows

	func get_inspect_actions() -> Array:
		return actions


class FakeProvider:
	extends RefCounted
	var group: StringName
	var label: String
	var texture: Texture2D

	func _init(group_id: StringName, label_text: String, heatmap: Texture2D = null) -> void:
		group = group_id
		label = label_text
		texture = heatmap

	func get_overlay_group() -> StringName:
		return group

	func get_overlay_label() -> String:
		return label

	func get_heatmap() -> Texture2D:
		return texture


func _make_texture() -> Texture2D:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.6, 0.9, 1.0))
	return ImageTexture.create_from_image(image)


func _register_fake(id: StringName, group: StringName, label: String, heatmap: Texture2D = null) -> void:
	OverlayService.register_provider(id, FakeProvider.new(group, label, heatmap))


func _clear_overlays() -> void:
	for id in OverlayCatalog.picker_ids():
		OverlayService.set_overlay(id, false)
		OverlayService.unregister_provider(id)


func _collect_banned(text: String, found: Array[String]) -> void:
	var lower := text.to_lower()
	for word in BANNED:
		if lower.contains(word):
			found.append("%s: %s" % [word, text])


func _scan_control_texts(node: Node, found: Array[String]) -> void:
	if node is Control:
		var control := node as Control
		_collect_banned(control.tooltip_text, found)
		if control is Label:
			_collect_banned((control as Label).text, found)
		elif control is Button:
			_collect_banned((control as Button).text, found)
		elif control is RichTextLabel:
			_collect_banned((control as RichTextLabel).text, found)
	for child in node.get_children():
		_scan_control_texts(child, found)


# --- 1. no unfinished copy in player controls ---------------------------------

func test_no_control_contains_unfinished_copy() -> void:
	_clear_overlays()
	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise", _make_texture())
	_register_fake(&"pollution", OverlayCatalog.GROUP_INFO, "Pollution", _make_texture())
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var found: Array[String] = []

	var card := InspectorCard.new()
	root.add_child(card)
	var target := FakeInspectable.new()
	target.rows = [
		{"label": "Zone", "value": "Residential", "tone": 0},
		{"label": "Value", "value": "Good", "tone": 1},
	]
	target.actions = [{"id": &"relocate", "label": "Relocate"}]
	card.show_target(target)
	_scan_control_texts(card, found)
	card.free()

	var picker := OverlayPicker.new()
	root.add_child(picker)
	picker.refresh()
	_scan_control_texts(picker, found)
	picker.free()

	var bar := UtilityBar.new()
	root.add_child(bar)
	bar.refresh_overlay_buttons()
	_scan_control_texts(bar, found)
	bar.free()

	var rows := CreatorCatalog.normalize([
		{"id": &"block", "label": "Block", "icon": &"ti-cube", "hint": "Draw a rectangle"},
	])
	check_eq(rows.size(), 1, "one available catalog row normalizes")
	var tile := CreatorToolTile.new()
	root.add_child(tile)
	tile.setup(rows[0])
	_scan_control_texts(tile, found)
	tile.free()
	for tab in CreatorCatalog.TAB_IDS:
		_collect_banned(CreatorCatalog.tab_label(tab), found)
		_collect_banned(CreatorCatalog.tab_hint(tab), found)
		_collect_banned(CreatorCatalog.empty_title(tab), found)
		_collect_banned(CreatorCatalog.empty_body(tab), found)
	check_true(found.is_empty(), "no control has unfinished copy: %s" % ", ".join(found))

	_clear_overlays()


func test_creator_hides_disconnected_rows_and_pool_has_plain_empty_state() -> void:
	var rows := CreatorCatalog.normalize([
		{"id": &"fence", "label": "Fence", "available": false},
		{"id": &"wall", "label": "Wall", "available": true},
	])
	check_eq(rows.size(), 1, "an unavailable row is hidden")
	if rows.size() == 1:
		check_eq(StringName(str(rows[0].get("id", &""))), &"wall", "the connected row stays")
	var catalog := {
		&"finishes": [{"id": &"masonry_brick", "label": "Brick", "available": false}],
	}
	check_eq(CreatorCatalog.entries_for(catalog, &"finishes").size(), 0, "entries_for hides disconnected rows")

	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var panel := BuildingPoolPanel.new()
	root.add_child(panel)
	panel.set_snapshot_provider(func() -> Array: return [])
	panel.open_panel(null, Callable())
	check_eq(panel.get_library_note_text(), POOL_EMPTY, "the pool shows the plain empty state")
	panel.free()


# --- 2. an overlay without a provider is absent -------------------------------

func test_overlay_without_provider_is_absent_and_appears_with_provider() -> void:
	_clear_overlays()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var picker := OverlayPicker.new()
	root.add_child(picker)
	var bar := UtilityBar.new()
	root.add_child(bar)
	bar.refresh_overlay_buttons()

	check_eq(picker.get_chip_count(), 0, "the picker has no chip without providers")
	check_eq(picker.get_chip(&"noise"), null, "Noise is absent")
	check_eq(picker.get_chip(&"pollution"), null, "Pollution is absent")
	check_true(bar.get_overlay_buttons().is_empty(), "the bar shows no overlay toggle")
	check_eq(bar.get_overlay_button(&"noise"), null, "Noise has no bar button")

	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise", _make_texture())
	picker.refresh()
	bar.refresh_overlay_buttons()
	check_true(picker.get_chip(&"noise") != null, "a provider adds the picker chip")
	check_true(bar.get_overlay_button(&"noise") != null, "a provider adds the bar button")

	# Pollution registers from MetricsRoot today, so its entry appears like the rest.
	_register_fake(&"pollution", OverlayCatalog.GROUP_INFO, "Pollution", _make_texture())
	picker.poll(OverlayCatalog.POLL_SECONDS)
	check_true(picker.get_chip(&"pollution") != null, "Pollution appears where its provider registers")

	OverlayService.unregister_provider(&"noise")
	picker.refresh()
	bar.refresh_overlay_buttons()
	check_eq(picker.get_chip(&"noise"), null, "losing a provider removes its chip")
	check_eq(bar.get_overlay_button(&"noise"), null, "losing a provider removes its bar button")

	_clear_overlays()
	bar.free()
	picker.free()


# --- 3. legend colours follow the active palette ------------------------------

func test_legend_colours_change_with_each_palette() -> void:
	_clear_overlays()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise", _make_texture())
	OverlayService.set_overlay(&"noise", true)
	var legend := OverlayLegendChip.new()
	root.add_child(legend)
	legend.sync()
	check_true(legend.visible, "the active overlay shows the legend")
	check_true(legend.get_ramp_bar() != null, "the legend carries a ramp bar")

	var signatures: Array[String] = []
	for palette in GameSettings.PALETTE_OPTIONS:
		EventBus.setting_changed.emit(&"access/palette", palette)
		var expected := GameSettings.palette_colors(palette)
		var colors := legend.get_ramp_colors()
		check_eq(colors.size(), 3, "%s has three ramp stops" % String(palette))
		if colors.size() == 3:
			check_eq(colors[0], expected.get(&"ramp_low"), "%s ramp low" % String(palette))
			check_eq(colors[1], expected.get(&"ramp_mid"), "%s ramp mid" % String(palette))
			check_eq(colors[2], expected.get(&"ramp_high"), "%s ramp high" % String(palette))
		check_eq(legend.get_palette(), palette, "%s is the legend's palette" % String(palette))
		check_eq(legend.get_dot_color(), expected.get(&"ramp_mid"), "%s tints the legend dot" % String(palette))
		var bar := legend.get_ramp_bar()
		if bar != null:
			for index in 3:
				check_eq(bar.get_segment_color(index), colors[index], "%s segment %d" % [String(palette), index])
		# Readable without colour: plain end labels and a pattern per end.
		check_eq(legend.get_ramp_low_text(), "Low", "%s keeps the Low label" % String(palette))
		check_eq(legend.get_ramp_high_text(), "High", "%s keeps the High label" % String(palette))
		var patterns := legend.get_ramp_patterns()
		check_true(patterns.has(&"hatch") and patterns.has(&"dots"), "%s marks both ramp ends with a pattern" % String(palette))
		signatures.append(str(colors))
	var distinct: Dictionary = {}
	for signature in signatures:
		distinct[signature] = true
	check_eq(distinct.size(), GameSettings.PALETTE_OPTIONS.size(), "each palette gives a different ramp")

	EventBus.setting_changed.emit(&"access/palette", GameSettings.DEFAULT_PALETTE)
	_clear_overlays()
	legend.free()


# --- 4. a tone 2 row renders with warning style and an icon --------------------

func test_tone_two_row_has_warning_colour_and_icon() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	var target := FakeInspectable.new()
	target.rows = [
		{"label": "Power", "value": "Not connected", "tone": 2},
		{"label": "Storeys", "value": "2", "tone": 0},
	]
	check_true(card.show_target(target), "the target shows")
	check_eq(card.get_row_tone_color(0), Tokens.GOLD_500, "tone 2 uses the warning colour")
	var icon := card.get_row_icon(0)
	check_true(icon != null, "tone 2 renders an icon")
	if icon != null:
		check_true(icon.visible, "the warning icon is visible")
		check_true(icon.texture != null, "the warning icon has a texture")
		check_eq(icon.modulate, Tokens.GOLD_500, "the icon carries the warning colour")
	check_eq(card.get_row_icon(1), null, "a neutral row has no warning icon")
	card.free()
