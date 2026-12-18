class_name TitleScreen
extends Control
## The title screen: a slowly turning view of the countryside under the live sky, and
## one menu. Sandbox and Scenario start the district; Builder opens the Building
## Studio on its own (no district HUD, no modes) where saved and template builds
## load from the Studio's Templates tab. Everything starts through LaunchOptions.

const MENU_WIDTH := 340.0
const LIST_WIDTH := 380.0
const ORBIT_SPEED := 0.055

var _viewport: SubViewport = null
var _camera: Camera3D = null
var _district := preload("res://scenes/world/TitleDistrict.gd").new()
var _orbit := 0.0
var _setup: GlassPanel
var _choices := {}
var _free: CheckBox
var _gardens: CheckBox
var _menu: GlassPanel = null
var _scenario_panel: GlassPanel = null
var _scenario_list: VBoxContainer = null
var _buttons: Dictionary = {} ## StringName -> Button


func _enter_tree() -> void:
	theme = ThemeBuilder.build()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	GameState.play_state = GameState.PlayState.PLAYING
	_build_backdrop()
	_build_menu()
	_build_scenario_panel()
	_build_setup()
	resized.connect(_layout)
	_layout.call_deferred()


func _process(delta: float) -> void:
	if _camera == null:
		return
	_district.advance(delta)
	_orbit += delta * ORBIT_SPEED
	var radius := 74.0
	_camera.position = Vector3(sin(0.50 + 0.15 * sin(_orbit)) * radius, 32.0, cos(0.50 + 0.15 * sin(_orbit)) * radius)
	_camera.look_at(Vector3(-6.0, 3.0, -6.0), Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _setup.visible:
		_close_setup()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and _scenario_panel != null and _scenario_panel.visible:
		_scenario_panel.visible = false
		get_viewport().set_input_as_handled()


# --- actions ----------------------------------------------------------------

func get_button(id: StringName) -> Button:
	return _buttons.get(id) as Button


func start_sandbox() -> void:
	_scenario_panel.hide()
	_menu.hide()
	_setup.show()
	_layout()
	_choices["scale"].grab_focus()


func _close_setup() -> void:
	_setup.hide()
	_menu.show()
	get_button(&"sandbox").grab_focus()


func _create_district() -> void:
	LaunchOptions.sandbox_settings = {"free": _free.button_pressed, "gardens": _gardens.button_pressed}
	for key in _choices:
		var option: OptionButton = _choices[key]
		LaunchOptions.sandbox_settings[key] = option.get_selected_metadata()

	LaunchOptions.start(get_tree(), LaunchOptions.Kind.SANDBOX)


func start_scenario(id: StringName) -> void:
	LaunchOptions.start(get_tree(), LaunchOptions.Kind.SCENARIO, id)


func open_builder() -> void:
	LaunchOptions.start(get_tree(), LaunchOptions.Kind.BUILDER)


func load_game() -> void:
	LaunchOptions.start(get_tree(), LaunchOptions.Kind.LOAD)


func toggle_scenarios() -> void:
	_scenario_panel.visible = not _scenario_panel.visible
	if _scenario_panel.visible:
		_fill_scenarios()
	_layout()


# --- build ------------------------------------------------------------------

func _build_backdrop() -> void:
	var container := SubViewportContainer.new()
	container.name = "Backdrop"
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(_viewport)

	var world := Node3D.new()
	_viewport.add_child(world)
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.78, 0.84)
	environment.ambient_light_energy = 0.45
	environment.fog_enabled = true
	environment.fog_density = 0.0026
	environment.fog_light_color = Color("c2d8e0")
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.ssao_enabled = true
	WorldDressing.apply_sky(environment)
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	world.add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -35.0, 0.0)
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 210.0
	world.add_child(sun)

	WorldDressing.build_outer_ground(world, 0.0, 0.0)
	_build_skyline(world)

	_camera = Camera3D.new()
	_camera.fov = 55.0
	_camera.far = 4000.0
	world.add_child(_camera)
	_camera.current = true


## The title uses the same meshes as the build catalog. Repeated buildings,
## street trees and paving share geometry across the whole scene.
func _build_skyline(world: Node3D) -> void:
	_district.build(world)


func _build_menu() -> void:
	_menu = GlassPanel.new()
	_menu.name = "TitleMenu"
	_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_menu)
	_menu.set_corner_radius(Tokens.DOCK_RADIUS)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 26)
	_menu.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	var title := Label.new()
	title.text = "Blockscape"
	title.theme_type_variation = &"DisplayLabel"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Tokens.TEXT_900)
	column.add_child(title)
	var tagline := Label.new()
	tagline.text = "Plan a block. Shape a neighbourhood."
	tagline.theme_type_variation = &"NumericLabel"
	tagline.add_theme_color_override("font_color", Tokens.INK_800)
	column.add_child(tagline)
	var gap := Control.new()
	gap.custom_minimum_size.y = 10.0
	column.add_child(gap)

	_add_button(column, &"sandbox", "Sandbox", "Free build on an open district", start_sandbox, true)
	_add_button(column, &"scenario", "Scenario", "Play a district with goals", toggle_scenarios)
	_add_button(column, &"builder", "Builder", "Design buildings: load saved or template builds", open_builder)
	var load_button := _add_button(column, &"load", "Load game", "Continue the last saved district", load_game)
	load_button.disabled = not FileAccess.file_exists(SaveService.DEFAULT_PATH)
	_add_button(column, &"quit", "Quit", "Close Blockscape", _on_quit)


func _add_button(parent: Control, id: StringName, text: String, tip: String, action: Callable, primary := false) -> Button:
	var button := Button.new()
	button.name = "%sButton" % String(id).capitalize()
	button.text = text
	button.tooltip_text = tip
	button.custom_minimum_size = Vector2(0.0, 44.0)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if primary:
		button.theme_type_variation = &"PrimaryButton"
		button.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	button.pressed.connect(action)
	parent.add_child(button)
	_buttons[id] = button
	return button


func _build_setup() -> void:
	_setup = GlassPanel.new()
	_setup.name = "SandboxSetup"
	add_child(_setup)
	_setup.set_corner_radius(Tokens.DOCK_RADIUS)
	_setup.hide()
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	_setup.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)
	var heading := Label.new()
	heading.text = "New sandbox"
	heading.add_theme_font_size_override("font_size", 28)
	column.add_child(heading)
	_choice(column, "scale", "Map size", ["400 × 400 m", "800 × 800 m", "1,200 × 1,200 m", "1,600 × 1,600 m"], [1, 2, 3, 4])
	_choice(column, "lot", "House lots", ["Compact   ·   12 × 20 m", "Standard   ·   18 × 28 m", "Spacious   ·   26 × 36 m"], [Vector2(12, 20), Vector2(18, 28), Vector2(26, 36)], 1)
	_choice(column, "biome", "Biome", ["Meadow   ·   Flat", "Dry prairie   ·   Flat", "Highlands   ·   Rolling"], ["meadow", "prairie", "highlands"])
	_choice(column, "border", "South edge", ["Road with traffic", "Waterfront", "Open grass"], ["road", "water", "grass"])
	_gardens = CheckBox.new()
	_gardens.text = "Landscape lots automatically"
	_gardens.tooltip_text = "Add trees, flower beds and paths to lots. Turn off to plant by hand."
	_gardens.button_pressed = true
	column.add_child(_gardens)
	_free = CheckBox.new()
	_free.text = "Unlimited funds"
	_free.button_pressed = true
	column.add_child(_free)
	_add_button(column, &"create", "Create sandbox", "Start building", _create_district, true)
	_add_button(column, &"back", "Back", "Return to the title screen", _close_setup)


func _choice(column: VBoxContainer, key: String, label: String, labels: Array, values: Array, initial := 0) -> void:
	var row := HBoxContainer.new()
	column.add_child(row)
	var caption := Label.new()
	caption.text = label
	caption.custom_minimum_size.x = 104
	row.add_child(caption)
	var option := OptionButton.new()
	option.name = key.capitalize()
	for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color"]:
		option.add_theme_color_override(state, Tokens.TEXT_900)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.custom_minimum_size.y = 42
	for i in labels.size():
		option.add_item(labels[i])
		option.set_item_metadata(i, values[i])
	option.select(initial)
	row.add_child(option)
	_choices[key] = option


func _build_scenario_panel() -> void:
	_scenario_panel = GlassPanel.new()
	_scenario_panel.name = "ScenarioList"
	_scenario_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_scenario_panel.visible = false
	add_child(_scenario_panel)
	_scenario_panel.set_corner_radius(Tokens.DOCK_RADIUS)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	_scenario_panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	var heading := Label.new()
	heading.text = "Scenarios"
	heading.theme_type_variation = &"DisplayLabel"
	heading.add_theme_font_size_override("font_size", Tokens.FS_HEAD)
	heading.add_theme_color_override("font_color", Tokens.TEXT_900)
	column.add_child(heading)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 320.0
	column.add_child(scroll)
	_scenario_list = VBoxContainer.new()
	_scenario_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scenario_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_scenario_list)


func _fill_scenarios() -> void:
	for child in _scenario_list.get_children():
		child.queue_free()
	var library := ScenarioLibrary.new()
	library.load_all()
	for def in library.get_all():
		if def.id == &"sandbox":
			continue
		var button := Button.new()
		button.text = def.name if not def.name.is_empty() else String(def.id)
		button.tooltip_text = def.brief
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0.0, 40.0)
		button.pressed.connect(start_scenario.bind(def.id))
		_scenario_list.add_child(button)
		if not def.brief.is_empty():
			var brief := Label.new()
			brief.text = def.brief
			brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			brief.theme_type_variation = &"NumericLabel"
			brief.add_theme_font_size_override("font_size", Tokens.FS_TINY)
			brief.add_theme_color_override("font_color", Tokens.INK_800)
			_scenario_list.add_child(brief)
	if _scenario_list.get_child_count() == 0:
		var empty := Label.new()
		empty.text = "No scenarios are installed."
		_scenario_list.add_child(empty)


func _layout() -> void:
	var view := size
	if view.x <= 0.0 or view.y <= 0.0:
		return
	var menu_size := Vector2(MENU_WIDTH, _menu.get_combined_minimum_size().y)
	_menu.size = menu_size
	_menu.position = Vector2(maxf(48.0, view.x * 0.08), roundf((view.y - menu_size.y) * 0.5))
	if _setup != null:
		_setup.size = Vector2(416, _setup.get_combined_minimum_size().y)
		_setup.position = Vector2(_menu.position.x, roundf((view.y - _setup.size.y) * 0.5))
	if _scenario_panel != null:
		var list_height := clampf(view.y * 0.6, 260.0, 560.0)
		_scenario_panel.size = Vector2(LIST_WIDTH, list_height)
		_scenario_panel.position = Vector2(
			_menu.position.x + menu_size.x + 16.0, roundf((view.y - list_height) * 0.5)
		)


func _on_quit() -> void:
	get_tree().quit()
