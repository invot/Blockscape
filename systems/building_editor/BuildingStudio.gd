class_name BuildingStudio
extends Control
## The isolated shell builder (skills/05 §7). Own SubViewport, orbit camera, a
## 20 x 20 m grid, three-point light and no city. Entering pauses the clock and
## hides the district HUD; leaving restores both.
##
## Edits happen on a private duplicate, so a discarded session cannot corrupt the
## blueprint that opened it. "Save & Place" hands that duplicate to
## PlaceBuildingTool through BuildingRoot.

signal place_requested(blueprint: BuildingBlueprint)

const FACADE_IDS: Array[StringName] = [&"brick", &"concrete", &"render", &"timber"]
const FACADE_LABELS := ["Brick", "Concrete", "Render", "Timber"]
const MIN_THICKNESS := 0.08
const MAX_THICKNESS := 0.6
const DEFAULT_NEW_FLOOR_HEIGHT := 3.0
const GRID_HALF_SIZE := 10.0
const TEXT_COLOR := Color(0.90, 0.94, 1.0)
const MUTED_COLOR := Color(0.62, 0.69, 0.78)
const SECTION_COLOR := Color(0.55, 0.72, 0.91)

@onready var model_root: Node3D = %ModelRoot
@onready var studio_camera: StudioCamera = %StudioCamera
@onready var panel_box: VBoxContainer = %PanelBox
@onready var title_label: Label = %Title
@onready var hint_label: Label = %Hint
@onready var discard_dialog: ConfirmationDialog = %DiscardDialog

var _blueprint: BuildingBlueprint = null
var _open := false
var _dirty := false
var _floor_index := 0
var _speed_before := 1
var _orbiting := false
var _cutaway := false
var _syncing := false

var _cost_value: Label = null
var _floor_value: Label = null
var _thickness_slider: HSlider = null
var _thickness_value: Label = null
var _height_slider: HSlider = null
var _height_value: Label = null
var _roof_option: OptionButton = null
var _facade_option: OptionButton = null
var _cutaway_toggle: CheckButton = null


func _ready() -> void:
	visible = false
	title_label.text = "BUILDING STUDIO"
	hint_label.text = "Drag to orbit · Wheel to zoom · Esc closes · Cutaway clips above the selected floor"
	_build_grid()
	_build_controls()
	discard_dialog.confirmed.connect(close)
	studio_camera.apply()


func open(blueprint: BuildingBlueprint = null) -> void:
	if _open:
		return
	var source := blueprint if blueprint != null else StockBlueprints.default_blueprint()
	if source == null:
		return
	_blueprint = source.duplicate_blueprint()
	_floor_index = 0
	_dirty = false
	_open = true
	_speed_before = GameClock.get_speed_index()
	GameClock.set_speed(0)
	_set_district_hud_visible(false)
	visible = true
	title_label.text = "BUILDING STUDIO · %s" % _blueprint.name
	_sync_controls()
	_refresh_model()
	_update_cost()
	_refresh_value_labels()
	_apply_cutaway()


func request_close() -> void:
	if not _open:
		return
	if _dirty:
		discard_dialog.popup_centered()
		return
	close()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	GameClock.set_speed(_speed_before)
	_set_district_hud_visible(true)
	_blueprint = null


func is_open() -> bool:
	return _open


func get_blueprint() -> BuildingBlueprint:
	return _blueprint


func get_cost_text() -> String:
	return _cost_value.text if _cost_value != null else ""


# --- panel construction -----------------------------------------------------


func _build_controls() -> void:
	panel_box.add_theme_constant_override("separation", 7)
	panel_box.add_child(_section("SHELL COST"))
	var cost_row := HBoxContainer.new()
	panel_box.add_child(cost_row)
	var caption := _label("Base", 12, MUTED_COLOR)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cost_row.add_child(caption)
	_cost_value = _label("§ 0", 14, TEXT_COLOR)
	cost_row.add_child(_cost_value)

	panel_box.add_child(_section("FLOORS"))
	var floor_row := HBoxContainer.new()
	panel_box.add_child(floor_row)
	floor_row.add_child(_button("<", _on_floor_previous))
	_floor_value = _label("Floor 1 / 1", 12, TEXT_COLOR)
	_floor_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_floor_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	floor_row.add_child(_floor_value)
	floor_row.add_child(_button(">", _on_floor_next))
	panel_box.add_child(_button("Add floor", _on_add_floor))

	panel_box.add_child(_section("WALLS"))
	var thickness := _slider_row("Thickness", MIN_THICKNESS, MAX_THICKNESS, 0.01, _on_thickness_changed)
	_thickness_slider = thickness.get("slider") as HSlider
	_thickness_value = thickness.get("value") as Label
	var height := _slider_row("Storey height", FloorData.MIN_CEILING, FloorData.MAX_CEILING, 0.05, _on_height_changed)
	_height_slider = height.get("slider") as HSlider
	_height_value = height.get("value") as Label

	panel_box.add_child(_section("ROOF"))
	_roof_option = OptionButton.new()
	for label in BuildingBlueprint.roof_labels():
		_roof_option.add_item(label)
	_roof_option.item_selected.connect(_on_roof_selected)
	panel_box.add_child(_roof_option)

	panel_box.add_child(_section("MATERIAL"))
	_facade_option = OptionButton.new()
	for label in FACADE_LABELS:
		_facade_option.add_item(label)
	_facade_option.item_selected.connect(_on_facade_selected)
	panel_box.add_child(_facade_option)

	panel_box.add_child(_section("VIEW"))
	_cutaway_toggle = CheckButton.new()
	_cutaway_toggle.text = "Cutaway (near plane)"
	_cutaway_toggle.toggled.connect(_on_cutaway_toggled)
	panel_box.add_child(_cutaway_toggle)

	panel_box.add_child(_button("Save to Library", _on_save))
	panel_box.add_child(_button("Save & Place", save_and_place))
	panel_box.add_child(_button("Close", request_close))


func _section(text: String) -> Label:
	var label := _label(text, 11, SECTION_COLOR)
	label.add_theme_constant_override("outline_size", 0)
	return label


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	return button


func _slider_row(
	caption: String,
	minimum: float,
	maximum: float,
	step: float,
	callback: Callable
) -> Dictionary:
	var box := VBoxContainer.new()
	var head := HBoxContainer.new()
	var caption_label := _label(caption, 12, MUTED_COLOR)
	caption_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(caption_label)
	var value_label := _label("", 12, TEXT_COLOR)
	head.add_child(value_label)
	box.add_child(head)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(callback)
	box.add_child(slider)
	panel_box.add_child(box)
	return {"slider": slider, "value": value_label}


func _build_grid() -> void:
	var immediate := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	immediate.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for i in range(-int(GRID_HALF_SIZE), int(GRID_HALF_SIZE) + 1):
		var color := Color(0.36, 0.42, 0.50) if i % 5 == 0 else Color(0.21, 0.24, 0.28)
		immediate.surface_set_color(color)
		immediate.surface_add_vertex(Vector3(float(i), 0.0, -GRID_HALF_SIZE))
		immediate.surface_add_vertex(Vector3(float(i), 0.0, GRID_HALF_SIZE))
		immediate.surface_set_color(color)
		immediate.surface_add_vertex(Vector3(-GRID_HALF_SIZE, 0.0, float(i)))
		immediate.surface_add_vertex(Vector3(GRID_HALF_SIZE, 0.0, float(i)))
	immediate.surface_end()
	var grid := get_node_or_null("%Grid") as MeshInstance3D
	if grid != null:
		grid.mesh = immediate


# --- editing ----------------------------------------------------------------


func _on_thickness_changed(value: float) -> void:
	if _syncing or _blueprint == null:
		return
	for floor in _blueprint.floors:
		for wall in floor.walls:
			wall.thickness = value
	_mark_dirty()


func _on_height_changed(value: float) -> void:
	if _syncing:
		return
	var floor := _selected_floor()
	if floor == null:
		return
	floor.set_ceiling_height(value)
	_mark_dirty()


func _on_roof_selected(index: int) -> void:
	if _syncing or _blueprint == null:
		return
	match index:
		1:
			_blueprint.roof_type = BuildingBlueprint.RoofType.GABLE
		2:
			_blueprint.roof_type = BuildingBlueprint.RoofType.HIP
		3:
			_blueprint.roof_type = BuildingBlueprint.RoofType.MANSARD
		4:
			_blueprint.roof_type = BuildingBlueprint.RoofType.PARAPET
		_:
			_blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	_mark_dirty()


func _on_facade_selected(index: int) -> void:
	if _syncing or _blueprint == null:
		return
	var material := FACADE_IDS[clampi(index, 0, FACADE_IDS.size() - 1)]
	_blueprint.facade_material_id = material
	for floor in _blueprint.floors:
		for wall in floor.walls:
			wall.material_id = material
	_mark_dirty()


func _on_cutaway_toggled(pressed: bool) -> void:
	_cutaway = pressed
	_apply_cutaway()


func _on_floor_previous() -> void:
	_select_floor(_floor_index - 1)


func _on_floor_next() -> void:
	_select_floor(_floor_index + 1)


func _select_floor(index: int) -> void:
	if _blueprint == null:
		return
	_floor_index = clampi(index, 0, maxi(0, _blueprint.floors.size() - 1))
	_sync_controls()
	_apply_cutaway()


func _on_add_floor() -> void:
	if _blueprint == null or _blueprint.floors.size() >= BuildingBlueprint.MAX_FLOORS:
		return
	var template := _selected_floor()
	if template == null:
		template = _blueprint.floors[0]
	var added := template.clone()
	added.floor_index = _blueprint.floors.size()
	added.ceiling_height = DEFAULT_NEW_FLOOR_HEIGHT
	for wall in added.walls:
		wall.height = DEFAULT_NEW_FLOOR_HEIGHT
	added.rebuild_slab()
	_blueprint.floors.append(added)
	_floor_index = _blueprint.floors.size() - 1
	_mark_dirty()
	_sync_controls()


func _on_save() -> void:
	if _blueprint == null:
		return
	var error := BlueprintLibrary.save_user(_blueprint)
	if error == OK:
		_dirty = false
		EventBus.toast.emit(0, "Saved %s to the library." % _blueprint.name)
	else:
		EventBus.toast.emit(2, "Could not save %s (error %d)." % [_blueprint.name, error])


## Save a copy, hand a separate duplicate to the placement tool, and leave the
## studio. Public so BuildingRoot and tests can drive the same flow as the button.
func save_and_place() -> void:
	if _blueprint == null:
		return
	_on_save()
	var handed := _blueprint.duplicate_blueprint()
	place_requested.emit(handed)
	close()


func _mark_dirty() -> void:
	_dirty = true
	_refresh_model()
	_update_cost()
	_refresh_value_labels()
	_apply_cutaway()


func _refresh_model() -> void:
	for child in model_root.get_children():
		child.free()
	if _blueprint == null:
		return
	var mesh := BuildingShellBuilder.build_mesh(_blueprint)
	var shell := MeshInstance3D.new()
	shell.name = "Shell"
	shell.mesh = mesh
	model_root.add_child(shell)


func _update_cost() -> void:
	if _blueprint == null or _cost_value == null:
		return
	_cost_value.text = EconomyManager.format_cents(_blueprint.calculate_base_cost())


func _sync_controls() -> void:
	if _blueprint == null or _floor_value == null:
		return
	_syncing = true
	_floor_index = clampi(_floor_index, 0, maxi(0, _blueprint.floors.size() - 1))
	_floor_value.text = "Floor %d / %d" % [_floor_index + 1, _blueprint.floors.size()]
	var floor := _selected_floor()
	if floor != null:
		_height_slider.value = floor.ceiling_height
	_thickness_slider.value = _current_thickness()
	_roof_option.select(_blueprint.roof_type)
	_facade_option.select(maxi(0, FACADE_IDS.find(_blueprint.facade_material_id)))
	_cutaway_toggle.set_pressed_no_signal(_cutaway)
	_syncing = false


func _refresh_value_labels() -> void:
	var floor := _selected_floor()
	if floor != null and _height_value != null:
		_height_value.text = "%.2f m" % floor.ceiling_height
	if _thickness_value != null:
		_thickness_value.text = "%.2f m" % _current_thickness()


func _apply_cutaway() -> void:
	if studio_camera == null:
		return
	var floor := _selected_floor()
	if _blueprint == null or floor == null:
		studio_camera.set_cutaway(0.0, false)
		return
	var plane := _blueprint.floor_base_y(_floor_index) + floor.ceiling_height
	studio_camera.set_cutaway(plane, _cutaway)


func _selected_floor() -> FloorData:
	if _blueprint == null or _blueprint.floors.is_empty():
		return null
	if _floor_index < 0 or _floor_index >= _blueprint.floors.size():
		return null
	return _blueprint.floors[_floor_index]


func _current_thickness() -> float:
	if _blueprint != null:
		for floor in _blueprint.floors:
			for wall in floor.walls:
				return wall.thickness
	return 0.2


func _set_district_hud_visible(value: bool) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var main := tree.current_scene
	var hud: Node = null
	if main != null:
		hud = main.get_node_or_null("%HUD")
	if hud == null:
		hud = tree.root.find_child("HUD", true, false)
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = value


# --- input ------------------------------------------------------------------


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_orbiting = button.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					studio_camera.zoom_by(0.9)
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					studio_camera.zoom_by(1.1)
		accept_event()
	elif event is InputEventMouseMotion and _orbiting:
		var motion := event as InputEventMouseMotion
		studio_camera.orbit(motion.relative.x, motion.relative.y)
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE:
			request_close()
			get_viewport().set_input_as_handled()
