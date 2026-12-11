class_name TitleScreen
extends Control
## The title screen: a slowly turning view of the countryside under the live sky, and
## one menu. Sandbox and Scenario start the district; Builder opens the Building
## Studio on its own (no district HUD, no modes) where saved and template builds
## load from the Studio's Templates tab. Everything starts through LaunchOptions.

const MENU_WIDTH := 340.0
const LIST_WIDTH := 380.0
const ORBIT_SPEED := 0.035

var _viewport: SubViewport = null
var _camera: Camera3D = null
var _orbit := 0.0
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
	resized.connect(_layout)
	_layout.call_deferred()


func _process(delta: float) -> void:
	if _camera == null:
		return
	_orbit += delta * ORBIT_SPEED
	var radius := 260.0
	_camera.position = Vector3(sin(_orbit) * radius, 70.0, cos(_orbit) * radius)
	_camera.look_at(Vector3(0.0, 18.0, 0.0), Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _scenario_panel != null and _scenario_panel.visible:
		_scenario_panel.visible = false
		get_viewport().set_input_as_handled()


# --- actions ----------------------------------------------------------------

func get_button(id: StringName) -> Button:
	return _buttons.get(id) as Button


func start_sandbox() -> void:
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
	environment.ambient_light_energy = 0.75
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
	world.add_child(sun)

	WorldDressing.build_outer_ground(world, 0.0, 0.0)
	_build_skyline(world)

	_camera = Camera3D.new()
	_camera.fov = 55.0
	_camera.far = 4000.0
	world.add_child(_camera)
	_camera.current = true


## A small, seeded cluster of pearl blocks and a cross of streets: a hint of the city
## the player is about to build, not a real district.
func _build_skyline(world: Node3D) -> void:
	var road_material := StandardMaterial3D.new()
	road_material.albedo_color = Color(0.25, 0.27, 0.30)
	road_material.roughness = 0.9
	for axis in 2:
		var road := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(900.0, 16.0) if axis == 0 else Vector2(16.0, 900.0)
		road.mesh = plane
		road.position = Vector3(0.0, 0.02, 0.0)
		road.material_override = road_material
		world.add_child(road)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261210
	var palette := [Color("e9e4da"), Color("d8cfc0"), Color("c7d0d8"), Color("b9806a"), Color("f2efe8")]
	for quadrant in 4:
		var sx := 1.0 if quadrant % 2 == 0 else -1.0
		var sz := 1.0 if quadrant < 2 else -1.0
		for i in 9:
			var size := Vector3(rng.randf_range(10.0, 22.0), rng.randf_range(8.0, 46.0), rng.randf_range(10.0, 22.0))
			var x := sx * (16.0 + float(i % 3) * 28.0 + rng.randf_range(0.0, 4.0))
			var z := sz * (16.0 + float(i / 3) * 28.0 + rng.randf_range(0.0, 4.0))
			var block := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = size
			block.mesh = box
			block.position = Vector3(x + sx * size.x * 0.5, size.y * 0.5, z + sz * size.z * 0.5)
			var material := StandardMaterial3D.new()
			material.albedo_color = palette[rng.randi_range(0, palette.size() - 1)]
			material.roughness = 0.85
			block.material_override = material
			world.add_child(block)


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
	button.pressed.connect(action)
	parent.add_child(button)
	_buttons[id] = button
	return button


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
	if _scenario_panel != null:
		var list_height := clampf(view.y * 0.6, 260.0, 560.0)
		_scenario_panel.size = Vector2(LIST_WIDTH, list_height)
		_scenario_panel.position = Vector2(
			_menu.position.x + menu_size.x + 16.0, roundf((view.y - list_height) * 0.5)
		)


func _on_quit() -> void:
	get_tree().quit()
