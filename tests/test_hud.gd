extends "res://tests/TestCase.gd"
## P0.3 HUD foundations: formatter, tokens, theme, icons, glass fallback, blur chain,
## widget contracts, and the ui -> systems import ban.

## Length of ICONS in scripts/fetch_tabler_icons.sh; bump both together.
const ICON_COUNT := 96


func test_money_formatting() -> void:
	check_eq(HudFormat.format_money(1_316_652_200), "§ 13,166,522", "millions")
	check_eq(HudFormat.format_money(0), "§ 0", "zero")
	check_eq(HudFormat.format_money(123_400), "§ 1,234", "thousands")
	check_eq(HudFormat.format_money(1_000_000_00), "§ 1,000,000", "three groups")
	check_eq(HudFormat.format_money(-123_400), "-§ 1,234", "negative money")
	check_eq(HudFormat.format_money(5), "§ 0.05", "sub-dollar keeps its cents")
	check_eq(HudFormat.format_money(99), "§ 0.99", "cents are not silently hidden")
	check_eq(
		HudFormat.format_money(1_316_652_200),
		EconomyManager.format_cents(1_316_652_200),
		"delegates to the one core formatter (CR-001)"
	)


func test_delta_formatting() -> void:
	check_eq(HudFormat.format_delta(-28_150_000), "−281,500/mo", "negative delta uses U+2212")
	check_eq(HudFormat.format_delta(2_815_000), "+28,150/mo", "positive delta")
	check_eq(HudFormat.format_delta(0), "0/mo", "zero delta has no sign")
	check_eq(HudFormat.format_delta(-123), "−1.23/mo", "sub-dollar delta keeps cents")
	check_eq(String.chr(0x2212), "−", "the minus is the real U+2212 character")


func test_tokens_match_the_mock() -> void:
	check_eq(Tokens.INK_900.to_html(false), "0a2240", "ink 900")
	check_eq(Tokens.PEARL_100.to_html(false), "eef3f9", "pearl 100")
	check_eq(Tokens.TEXT_500.to_html(false), "5b7290", "text 500")
	check_eq(Tokens.R_LG, 22, "large radius")
	check_eq(Tokens.DOCK_RADIUS, 22, "docked inward-corner radius")
	check_eq(Tokens.R_PILL, 999, "pill radius")
	check_almost(Tokens.SHADOW_FLOAT_A.a, 0.25, 0.0001, "float shadow alpha")
	check_almost(Tokens.SHADOW_FLOAT_B.a, 0.14, 0.0001, "small shadow alpha")
	check_eq(Tokens.PIP_SIZE, 8, "pip size")
	check_eq(Tokens.TOOL_TILE_W, 92, "tile width")
	check_eq(Tokens.TOOL_TILE_H, 82, "tile height")
	check_eq(Tokens.SETTING_CARD_WIDTH, 230, "setting card width")
	check_eq(Tokens.SEARCH_HEIGHT, 26, "search height (compact header, 2026-12-10)")
	check_eq(Tokens.SHEEN_HEIGHT, 2, "sheen height matches the mock")
	check_almost(Tokens.SHEEN_ALPHA, 0.7, 0.0001, "sheen alpha matches the mock")
	check_eq(Tokens.FS_MICRO, 10, "9.5 rounds to 10")
	check_eq(Tokens.FS_HEAD, 16, "headline size")


func test_theme_builder() -> void:
	var theme := ThemeBuilder.build()
	check_true(theme != null, "theme built")
	check_eq(theme.default_font_size, Tokens.FS_BODY, "default body size")
	var label_font := theme.get_font("font", "Label")
	check_true(label_font != null, "Label font present")
	check_true(label_font is FontVariation, "Label font is a variable weight")
	if label_font is FontVariation:
		check_true((label_font as FontVariation).base_font is FontFile, "base font is a FontFile")
	check_true(FileAccess.file_exists(ThemeBuilder.FREDOKA_PATH), "Fredoka vendored")
	check_true(FileAccess.file_exists(ThemeBuilder.INTER_PATH), "Inter vendored")
	check_true(FileAccess.file_exists("res://assets/fonts/OFL.txt"), "OFL kept with the fonts")
	check_true(theme.is_type_variation("DisplayLabel", "Label"), "display variation")
	check_true(theme.is_type_variation("NumericLabel", "Label"), "numeric variation")
	check_true(theme.is_type_variation("NumericStrong", "Label"), "strong numeric variation")
	check_true(theme.is_type_variation("TrackedLabel", "Label"), "tracked variation")
	var numeric_font := theme.get_font("font", "NumericLabel") as FontVariation
	var numeric_base := numeric_font.base_font as FontFile if numeric_font != null else null
	check_true(
		numeric_base != null and numeric_base.resource_path.ends_with("Inter-Variable.ttf"),
		"numerals use Inter"
	)

	var panel := theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat
	check_true(panel != null, "PanelContainer stylebox")
	if panel != null:
		check_eq(panel.corner_radius_top_left, Tokens.R_LG, "panel radius")
		check_true(panel.shadow_size > 0, "panel shadow")
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		check_true(theme.has_stylebox(state, "Button"), "Button %s style" % state)
	for variation in ["Button", "PillButton", "PrimaryButton", "ModeButton"]:
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			var style := theme.get_stylebox(state, variation) as StyleBoxFlat
			check_eq(style.corner_radius_top_left, Tokens.R_SM, "%s %s matches the default corner radius" % [variation, state])
	check_true(theme.has_stylebox("focus", "LineEdit"), "LineEdit focus style")
	check_true(theme.has_stylebox("panel", "CardPanel"), "card style variation")
	check_true(theme.has_stylebox("normal", "PillButton"), "pill style variation")
	check_true(theme.has_stylebox("focus", "PillButton"), "pill focus style")
	check_true(theme.is_type_variation("PillButton", "Button"), "pill is a Button variation")
	check_eq(theme.get_font_size("font_size", "Button"), Tokens.FS_BODY, "Button label size")

	var fallback := ThemeBuilder._font("res://assets/fonts/does-not-exist.ttf", 500)
	check_true(fallback != null, "missing font returns a font")
	check_true(fallback.get_height(12) > 0.0, "missing font falls back to a usable face")


func test_icons_load_and_fallback() -> void:
	var folder := DirAccess.open(Icons.ICON_DIR)
	check_true(folder != null, "icon directory opens")
	var count := 0
	if folder != null:
		for file_name in folder.get_files():
			if file_name.ends_with(".svg"):
				count += 1
	check_eq(count, ICON_COUNT, "all Tabler icons extracted")

	var home := Icons.get_icon(&"ti-home")
	check_true(home != null, "home icon loads")
	if home != null:
		check_eq(home.get_size(), Vector2(48, 48), "icons import at 48 x 48")
	check_eq(Icons.get_icon(&"home"), home, "bare and prefixed names share the cache")
	var fallback := Icons.get_icon(&"ti-not-a-real-icon")
	check_true(fallback != null, "unknown icon falls back")
	check_eq(fallback, Icons.get_icon(&"ti-circle-dot"), "fallback is circle-dot")
	check_eq(Icons.get_icon(&""), fallback, "empty name falls back")
	check_true(
		FileAccess.file_exists("res://assets/icons/tabler/LICENSE"),
		"Tabler MIT license kept with the icons"
	)


## Icons come from the official Tabler package via scripts/fetch_tabler_icons.sh,
## never drawn by hand. Tabler stamps every SVG with its own icon-tabler class.
func test_icons_are_official_tabler() -> void:
	var folder := DirAccess.open(Icons.ICON_DIR)
	if folder == null:
		check_true(false, "icon directory opens")
		return
	for file_name in folder.get_files():
		if not file_name.ends_with(".svg"):
			continue
		var text := FileAccess.get_file_as_string(Icons.ICON_DIR + file_name)
		var tabler_name := file_name.trim_prefix("ti-").trim_suffix(".svg").trim_suffix("-filled")
		check_true(
			text.contains("icon-tabler-%s\"" % tabler_name),
			"%s is the official Tabler icon" % file_name
		)
		check_false(text.contains("currentColor"), "%s has currentColor rewritten for Godot" % file_name)
	# Every icon the HUD asks for must exist; a fallback circle in shipped chrome is a bug.
	for path in ["res://ui/chrome", "res://ui/widgets"]:
		var dir := DirAccess.open(path)
		if dir == null:
			continue
		for script_name in dir.get_files():
			if not script_name.ends_with(".gd"):
				continue
			var source := FileAccess.get_file_as_string(path + "/" + script_name)
			var regex := RegEx.create_from_string("&\"(ti-[a-z0-9-]+)\"")
			for match in regex.search_all(source):
				var key := match.get_string(1)
				check_true(
					FileAccess.file_exists(Icons.ICON_DIR + key + ".svg"),
					"%s uses %s, which is in the Tabler set" % [script_name, key]
				)


func test_pip_meter_draws_without_children() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var meter := PipMeter.new()
	root.add_child(meter)
	meter.value = 0.82
	check_eq(meter.filled_pips(), 7, "0.82 fills 7 of 8")
	meter.value = 0.0
	check_eq(meter.filled_pips(), 0, "zero fills none")
	meter.value = 1.0
	check_eq(meter.filled_pips(), 8, "one fills all")
	meter.value = 0.01
	check_eq(meter.filled_pips(), 1, "any fraction fills one")
	meter.value = 0.5
	check_eq(meter.filled_pips(), 4, "half fills four")
	meter.value = 1.0
	meter.segments = 10
	check_eq(meter.filled_pips(), 10, "segments are configurable")
	check_eq(meter.get_child_count(), 0, "no child nodes")
	check_eq(meter.custom_minimum_size.x, 107.0, "ten pips and nine gaps")
	meter.free()


func test_search_field_debounce() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var field := SearchField.new()
	root.add_child(field)
	var seen: Array[String] = []
	var on_changed := func(text: String) -> void: seen.append(text)
	field.changed.connect(on_changed)
	var edit := field.get_line_edit()
	check_true(edit != null, "line edit exists")
	for text in ["h", "ho", "hou", "hous", "house"]:
		edit.text = text
		edit.text_changed.emit(text)
	check_eq(seen.size(), 0, "nothing emitted inside the window")
	field.advance_debounce(0.05)
	check_eq(seen.size(), 0, "half the debounce is not enough")
	field.advance_debounce(0.08)
	check_eq(seen, ["house"], "one emission for five keystrokes")
	field.advance_debounce(0.2)
	check_eq(seen.size(), 1, "flush does not repeat")
	edit.text = "park"
	edit.text_changed.emit("park")
	field.flush()
	check_eq(seen, ["house", "park"], "flush emits immediately")
	check_eq(field.get_text(), "park", "text is readable")
	field.free()


func test_glass_fallback_and_shadow() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var panel := GlassPanel.new()
	root.add_child(panel)
	panel.size = Vector2(320, 180)
	var fill := panel.get_fill_rect()
	check_true(fill != null, "fill ColorRect exists")
	if fill != null:
		check_eq(fill.get_index(), 0, "fill sits under scene children")
	var material := panel.get_glass_material()
	check_true(material != null, "shader material exists")
	check_false(panel.is_blur_active(), "no blur texture by default")
	if material != null:
		check_eq(float(material.get_shader_parameter("blur_amount")), 0.0, "fallback switch is 0")
		check_eq(material.get_shader_parameter("rect_size"), Vector2(320, 180), "rect size pushed")
		check_eq(float(material.get_shader_parameter("sheen_height")), 2.0, "sheen height is the mock's 2 px")
		check_almost(float(material.get_shader_parameter("sheen_inset")), 0.06, 0.0001, "sheen inset pushed")
		check_almost(float(material.get_shader_parameter("sheen_strength")), 0.7, 0.0001, "sheen alpha 0.7 pushed")

	var box := panel.get_theme_stylebox("panel") as StyleBoxFlat
	check_true(box != null, "shadow stylebox")
	if box != null:
		check_eq(box.bg_color.a, 0.0, "shadow stylebox is transparent")
		check_eq(box.shadow_size, GlassPanel.SHADOW_SIZE, "shadow size 24")
		check_eq(box.shadow_offset, Vector2(0, 8), "shadow offset")
		check_eq(box.corner_radius_top_left, Tokens.R_LG, "shadow radius matches the panel")

	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.5, 0.5, 0.5, 1.0))
	var texture := ImageTexture.create_from_image(image)
	panel.set_blur_texture(texture)
	check_true(panel.is_blur_active(), "texture binds")
	if material != null:
		check_eq(float(material.get_shader_parameter("blur_amount")), 1.0, "blur switch is 1")
	panel.set_blur_texture(null)
	check_false(panel.is_blur_active(), "null returns to fallback")
	panel.free()


func test_glass_per_corner_radii() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var panel := GlassPanel.new()
	root.add_child(panel)
	panel.size = Vector2(300, 40)
	panel.set_corner_radii(0, 0, 22, 0)
	check_eq(panel.get_corner_radii(), Vector4i(0, 0, 22, 0), "radii stored")
	var box := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if box != null:
		check_eq(box.corner_radius_top_left, 0, "shadow box top-left square")
		check_eq(box.corner_radius_bottom_right, 22, "shadow box bottom-right round")
	var radii: Vector4 = panel.get_glass_material().get_shader_parameter("corner_radii")
	check_eq(radii, Vector4(0, 0, 20, 0), "shader radii clamp to half the 40 px height")
	panel.set_corner_radius(999)
	radii = panel.get_glass_material().get_shader_parameter("corner_radii")
	check_eq(radii, Vector4(20, 20, 20, 20), "uniform pill clamps every corner")
	panel.free()


func test_glass_panel_gets_the_live_blur_texture() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var packed := load("res://scenes/Main.tscn") as PackedScene
	check_true(packed != null, "Main scene loads")
	if packed == null:
		return
	var main := packed.instantiate() as Control
	root.add_child(main)
	var wrapper := main.get_node_or_null("%BlurChain")
	check_true(wrapper != null, "Main has the BlurChain slot")
	var chain: BlurChain = null
	if wrapper != null and wrapper.get_child_count() > 0:
		chain = wrapper.get_child(0) as BlurChain
	check_true(chain != null, "Main installs the real BlurChain under the slot")
	var panel := GlassPanel.new()
	main.get_node("%HUD").add_child(panel)
	if chain != null:
		chain._advance()
		chain._advance()
	check_true(panel.is_blur_active(), "live panel receives the blur texture")
	main.free()


func test_glass_preview_fallback_chip_switches_the_panel() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var packed := load("res://ui/theme/glass_preview.tscn") as PackedScene
	check_true(packed != null, "preview loads")
	if packed == null:
		return
	var preview := packed.instantiate() as GlassPreview
	root.add_child(preview)
	var panel := preview.get_node("%Glass") as GlassPanel
	var chain := preview.get_node("%BlurChain") as BlurChain
	preview._on_chips_selected([&"flat"])
	check_false(panel.is_blur_active(), "fallback chip removes the blur")
	preview._on_chips_selected([&"frost"])
	chain._advance()
	chain._advance()
	check_true(panel.is_blur_active(), "frost chip restores the blur")
	preview.free()


func test_blur_chain_quarter_resolution() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var source := SubViewport.new()
	source.size = Vector2i(640, 360)
	source.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(source)

	var packed := load("res://ui/theme/blur_chain.tscn") as PackedScene
	check_true(packed != null, "BlurChain scene loads")
	if packed == null:
		source.free()
		return
	var chain := packed.instantiate() as BlurChain
	check_true(chain != null, "chain root is a BlurChain")
	if chain == null:
		source.free()
		return
	root.add_child(chain)
	var ready_textures: Array = []
	var on_ready := func(texture: Texture2D) -> void: ready_textures.append(texture)
	chain.texture_ready.connect(on_ready)
	chain.setup(source)
	check_false(chain.is_ready(), "not ready before the first vertical pass")
	check_eq(chain.get_blur_texture(), null, "no texture before the first pass")
	check_eq(ready_textures.size(), 0, "no early texture_ready")
	chain._advance()
	chain._advance()
	check_true(chain.is_ready(), "chain reports ready after the pass")
	check_true(chain.get_blur_texture() != null, "blur texture exposed")
	check_eq(ready_textures.size(), 1, "texture_ready fires once")
	check_eq(chain.get_child_count(), 2, "two separable passes")
	for child in chain.get_children():
		check_true(child is SubViewport, "pass is a SubViewport")
		if child is SubViewport:
			check_eq((child as SubViewport).size, Vector2i(160, 90), "quarter resolution")
	chain.mark_dirty()
	chain.free()
	source.free()


func test_tool_tile_contract() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var tile := ToolTile.new()
	root.add_child(tile)
	var pressed: Array[StringName] = []
	var on_pressed := func(id: StringName) -> void: pressed.append(id)
	tile.pressed.connect(on_pressed)
	tile.setup(&"build", "Build", &"ti-hammer")
	check_eq(tile.id, &"build", "tile id")
	check_eq(tile.custom_minimum_size.y, float(Tokens.CONTENT_ROW_H), "tile is one content row tall")
	check_true(tile.custom_minimum_size.x >= float(Tokens.ROW_TILE_MIN_W), "tile is at least the row minimum wide")
	check_eq(tile.get_child_count(), 2, "icon and label children")
	var icon := tile.get_child(0) as TextureRect
	check_true(icon != null and icon.texture != null, "icon texture")
	var label := tile.get_child(1) as Label
	check_true(label != null and label.text == "Build", "label text")
	tile.activate()
	check_eq(pressed, [&"build"], "pressed emits the id")
	tile.set_selected(true)
	check_true(tile.selected, "selected state")
	if icon != null and icon.material is ShaderMaterial:
		check_eq(
			(icon.material as ShaderMaterial).get_shader_parameter("tint"),
			Tokens.PEARL_0,
			"selected icon turns white"
		)
	tile.free()


func test_setting_card_contract() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := SettingCard.new()
	root.add_child(card)
	var control := CheckButton.new()
	card.setup("Birds", "Ambient bird song", control)
	check_eq(card.get_title_text(), "Birds", "card title")
	check_eq(card.get_description_text(), "Ambient bird song", "card description")
	check_eq(card.get_control(), control, "card control")
	check_eq(card.custom_minimum_size.x, 230, "card width")
	check_eq(card.theme_type_variation, &"CardPanel", "card uses the theme variation")
	check_true(control.get_parent() != null, "control is mounted")
	card.free()


func test_chip_group_single_and_multi() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var options: Array[Dictionary] = [
		{"id": &"all", "label": "All"},
		{"id": &"zones", "label": "Zones", "icon": &"ti-home"},
		{"id": &"props", "label": "Props"},
	]
	var group := ChipGroup.new()
	root.add_child(group)
	var changes: Array = []
	var on_changed := func(selected: Array) -> void: changes.append(selected)
	group.selection_changed.connect(on_changed)
	group.setup(options, true)
	check_eq(group.get_children().size(), 3, "three chips")
	check_eq((group.get_child(0) as Button).theme_type_variation, &"PillButton", "chips use the pill variation")
	var icon_button := group.get_child(1) as Button
	if icon_button != null and icon_button.get_child_count() > 0:
		var icon_row := icon_button.get_child(0) as HBoxContainer
		if icon_row != null:
			check_true(
				icon_row.get_combined_minimum_size().x + ChipGroup.ROW_INSET * 2.0 <= icon_button.custom_minimum_size.x,
				"icon chip row fits inside its pill"
			)
	group.select(&"all")
	group.select(&"zones")
	check_eq(group.get_selected(), [&"all", &"zones"], "multi keeps both")
	(group.get_child(0) as Button).button_pressed = false
	check_eq(group.get_selected(), [&"zones"], "multi deselects")
	check_true(changes.size() >= 3, "selection changes emitted")

	var single := ChipGroup.new()
	root.add_child(single)
	single.setup(options, false)
	single.select(&"all")
	single.select(&"props")
	check_eq(single.get_selected(), [&"props"], "single replaces")
	single.free()
	group.free()


func test_widgets_resolve_the_built_theme() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var host := Control.new()
	host.theme = ThemeBuilder.build()
	root.add_child(host)

	var card := SettingCard.new()
	card.setup("Birds", "Ambient bird song", CheckButton.new())
	host.add_child(card)
	var card_style := card.get_theme_stylebox("panel") as StyleBoxFlat
	check_true(card_style != null and card_style.bg_color.a > 0.5, "card resolves CardPanel")

	var field := SearchField.new()
	host.add_child(field)
	var edit := field.get_line_edit()
	var edit_style: StyleBoxFlat = null
	if edit != null:
		edit_style = edit.get_theme_stylebox("normal") as StyleBoxFlat
	check_true(edit_style != null and edit_style.bg_color.a > 0.0, "search resolves the themed LineEdit")

	var group := ChipGroup.new()
	host.add_child(group)
	group.setup([{"id": &"alpha", "label": "Alpha", "icon": &"ti-home"}], false)
	var chip := group.get_child(0) as Button
	check_true(chip != null, "chip built under the theme")
	if chip != null:
		var pill := chip.get_theme_stylebox("normal") as StyleBoxFlat
		check_true(pill != null, "chip resolves PillButton")
		check_eq(chip.theme_type_variation, &"PillButton", "chip variation applied")
	host.free()


func test_scroll_row_contract() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var row := ScrollRow.new()
	root.add_child(row)
	var items: Array[Control] = []
	for i in 3:
		var item := Control.new()
		item.custom_minimum_size = Vector2(100, 100)
		items.append(item)
	row.setup(items)
	row.size = Vector2(200, 110)
	check_eq(row.get_row().get_child_count(), 3, "three items")
	check_eq(row.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED, "horizontal only")
	var bar := row.get_h_scroll_bar()
	check_true(bar == null or not bar.visible, "scrollbar chrome hidden")
	check_eq(row.get_snap_index(), 0, "snap starts at the first item")
	row.step(1)
	check_eq(row.get_snap_index(), 1, "wheel snaps to the next item")
	check_eq(row.get_snap_offset(1), 100 + Tokens.CONTENT_GAP, "snap offset includes the item and gap")
	row.step(-1)
	check_eq(row.get_snap_index(), 0, "snap goes back")
	check_eq(row.get_snap_offset(0), 0, "snap returns to the start")
	row.free()


func test_dual_range_never_crosses() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var range := DualRangeControl.new()
	range.min_value = 0.0
	range.max_value = 10.0
	range.step = 0.5
	root.add_child(range)
	range.set_range(2.0, 8.0)
	check_almost(range.lo, 2.0, 0.0001, "lo set")
	check_almost(range.hi, 8.0, 0.0001, "hi set")
	var changes: Array = []
	var on_changed := func(lo: float, hi: float) -> void: changes.append([lo, hi])
	range.changed.connect(on_changed)
	range.set_range(9.0, 7.0)
	check_almost(range.lo, 7.0, 0.0001, "crossed range swaps low")
	check_almost(range.hi, 9.0, 0.0001, "crossed range swaps high")
	range.set_range(-4.0, 20.0)
	check_almost(range.lo, 0.0, 0.0001, "low clamps")
	check_almost(range.hi, 10.0, 0.0001, "high clamps")
	check_true(changes.size() >= 2, "range changes emitted")
	range.set_range(5.0, 5.0)
	range.size = Vector2(180, 24)
	check_eq(range._nearest_handle(0.0), 0, "left of a collapsed knob picks lo")
	check_eq(range._nearest_handle(179.0), 1, "right of a collapsed knob picks hi")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(90.0, 12.0)
	range._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(179.0, 12.0)
	range._gui_input(motion)
	check_true(range.hi > 5.0, "pointer drag expands a collapsed range")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(179.0, 12.0)
	range._gui_input(release)
	check_almost(range.lo, 5.0, 0.0001, "collapsed range keeps its low handle")
	range.lo = 9.0
	check_almost(range.lo, 9.0, 0.0001, "direct low setter")
	range.hi = 1.0
	check_almost(range.hi, 9.0, 0.0001, "direct high setter cannot cross lo")
	range.lo = 12.0
	check_almost(range.lo, 9.0, 0.0001, "direct low setter cannot cross hi")
	check_eq(range.get_child_count(), 0, "draws with no children")
	range.free()


func test_ui_has_no_system_imports() -> void:
	var scripts: Array[String] = []
	_collect_scripts("res://ui", scripts)
	check_true(scripts.size() >= 10, "ui scan finds the layer")
	for path in scripts:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		var text := file.get_as_text()
		file.close()
		check_false(text.contains("res://systems/"), "%s imports a system" % path)


func _collect_scripts(directory_path: String, out: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		return
	for file_name in directory.get_files():
		if file_name.ends_with(".gd"):
			out.append(directory_path.path_join(file_name))
	for subdirectory in directory.get_directories():
		_collect_scripts(directory_path.path_join(subdirectory), out)
