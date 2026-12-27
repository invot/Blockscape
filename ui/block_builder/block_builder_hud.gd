class_name BlockBuilderHud
extends CanvasLayer
## The Block Builder's toolbar, shape palette, part inspector and template shelf. It knows the session
## only by shape: get_snapshot(), request_action(action, payload), list_designs(),
## signals `changed` and `message_posted`. Mounted once outside the district HUD,
## hidden while no session is bound.

const SERVICE_KEY := &"block_builder_hud"
const HUD_LAYER := 41
## Toolbar rows. A category with one child is drawn as that child, with no heading.
const TOOLS := [
	[&"select", "Select", "ti-pointer", "V", "Click a part; drag its handles"],
	[&"box", "House", "ti-square", "B", "Drag out the walls of a house"],
	[&"l", "L-shape", "ti-corner-down-right", "L", "Drag out an L-shaped wing"],
	[&"u", "U-shape", "ti-layout-bottombar", "U", "Drag out a U-shaped block"],
	[&"tower", "Tower", "ti-circle-dot", "O", "Drag out a round tower"],
	[&"cut", "Cut out", "ti-layout-bottombar", "", "Drag on a wall for a recess, on a roof for a courtyard or setback"],
	[&"window", "Window", "ti-layout-grid", "N", "Click a wall, or drag to size. Down to the floor makes a door"],
	[&"paint", "Paint", "ti-sparkles", "", "Click or drag over walls and roofs"],
	[&"erase", "Eraser", "ti-eraser", "E", "Click anything to take it away"],
	[&"garden", "Garden", "ti-tree", "G", "Climbers, trellises, trees and benches"],
]
const WINDOW_NAMES := {
	&"auto": "Mixed", &"window": "Paned", &"arch": "Arched", &"tall": "Tall",
	&"round": "Round", &"balcony": "Balconies", &"shop": "Shopfront", &"blank": "None",
}
const MATERIAL_NAMES := {
	&"paint": "Smooth render", &"siding": "Timber siding", &"brick": "Brick", &"stone": "Stone",
}
const TRIMS: Array[StringName] = [
	&"", &"paint_white", &"paint_cream", &"paint_charcoal", &"paint_brick", &"paint_blue", &"paint_sage",
]
## The one row of tools, in this order; every other control waits behind More.
const MAIN_TOOLS: Array[StringName] = [&"box", &"tower", &"window", &"paint", &"garden", &"erase"]
## BM6.4: entrances, gates and window sets of the draft.
const OpeningPanel := preload("res://ui/build_mode/bm6_4_h/opening_panel.gd")
const FACE_NAMES: Array[String] = ["Front", "Right", "Back", "Left"]
const PANEL_WIDTH := 292
const STYLE_NAMES := {
	&"cottage": "Cottage", &"townhouse": "Townhouse", &"modern": "Modern",
	&"shop": "Shopfront", &"industrial": "Works",
}
const ROOF_NAMES := {
	&"gable": "Gable", &"hip": "Hip", &"mansard": "Mansard",
	&"parapet": "Parapet", &"flat": "Flat", &"terrace": "Terrace",
}
const DECOR_NAMES := {
	&"tree": "Tree", &"bush": "Bush", &"flowers": "Flowers",
	&"lamp": "Lamp", &"bench": "Bench", &"fence": "Fence",
}
const MESSAGE_SECONDS := 3.5
const Feedback := preload("res://ui/build_mode/bm1_4_h/build_feedback.gd")
const Pivots := preload("res://ui/build_mode/bm1_4_h/pivot_preferences.gd")
const StylePanel := preload("res://ui/build_mode/bm2_4_h/style_panel.gd")
## The tools under the Structure heading.
const STRUCTURE_TOOLS: Array[StringName] = [&"box", &"l", &"u", &"tower"]
const ShapePanel := preload("res://ui/build_mode/bm3_3_h/shape_panel.gd")
const Readout := preload("res://ui/build_mode/bm3_3_h/gesture_readout.gd")
const PlacementBar := preload("res://ui/build_mode/bm3_3_h/placement_bar.gd")
const PathPalette := preload("res://ui/build_mode/bm5_4_h/path_palette.gd")
const MenuFit := preload("res://ui/build_mode/bm8_4_h/menu_fit.gd")
## BM8.4: the Garden card and the selected climbing plant.
const GardenPanel := preload("res://ui/build_mode/bm8_4_h/garden_panel.gd")
const ClimberCard := preload("res://ui/build_mode/bm8_4_h/climber_card.gd")
const GARDEN_TOOLS: Array[StringName] = [&"garden", &"climber", &"prune"]
## BM7.3: decks, porches and balconies.
const AttachEntries := preload("res://ui/build_mode/bm7_3_h/attach_entries.gd")
const AttachPanel := preload("res://ui/build_mode/bm7_3_h/attach_panel.gd")
## BM9.3: small details, their browser and the Finish tab's picker.
const DecorCard := preload("res://ui/build_mode/bm9_3_h/decor_card.gd")
const DetailCard := preload("res://ui/build_mode/bm9_3_h/detail_card.gd")
const FinishPicker := preload("res://ui/build_mode/bm9_3_h/finish_picker.gd")
const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
## BM10.4: the View panel.
const Photo := preload("res://ui/build_mode/bm10_4_h/photo_mode.gd")
const PANEL_TABS := [[&"shape", "Shape"], [&"style", "Style"], [&"roof", "Roof"], [&"exterior", "Exterior"], [&"finish", "Finish"]]
const DRAFT_STATES := {
	&"pending": [Feedback.INFO, "Saving draft"], &"kept": [Feedback.SUCCESS, "Draft saved"],
	&"memory": [Feedback.WARNING, "Draft kept until you quit"],
	&"failed": [Feedback.FAILURE, "Draft not saved"],
}
const GESTURE_NAMES := {
	&"draw": "Drawing", &"move": "Moving", &"resize": "Resizing", &"raise": "Raising",
	&"paint": "Painting", &"build": "Building", &"aim": "Aiming",
	&"pitch": "Pitching", &"overhang": "Pulling eaves", &"cut": "Cutting",
	&"attach": "Drawing", &"attach_size": "Resizing", &"attach_move": "Moving",
	&"attach_lift": "Raising", &"attach_access": "Moving the steps",
	&"climber": "Planting", &"prune": "Pruning", &"detail": "Placing", &"detail_move": "Moving",
}
## Below this height the tool rail packs tighter (1280×720 at 150 %).
const SHORT_SCREEN := 700.0
## Alpha of a panel while a held gesture passes under it, so the handle shows.
const FADED := 0.18
## Where the side panels begin, under the top bar.
const PANEL_TOP := 80.0
const PICTURE := Vector2i(192, 144)
const UNFINISHED_GROUP := "Unfinished"
const DELETE_CONFIRM := "Press again to delete"

## Design id -> Texture2D, kept for the whole run.
static var _pictures: Dictionary = {}

var _session: Object = null
var _root: Control = null
var _name_edit: LineEdit = null
var _info: Label = null ## dimensions and snapping
var _cost: Label = null
var _cost_caption: Label = null
var _scope: Label = null
var _draft: HBoxContainer = null
var _discard: Button = null
var _fine_tune: Button = null
var _hint: Label = null
var _message: HBoxContainer = null
var _site: HBoxContainer = null ## price-and-fit line while building on a lot
var _reason: HBoxContainer = null ## why the primary button is off
var _recovery: HBoxContainer = null
var _blocked: PanelContainer = null ## the refusal beside the pointer
var _blocked_line: HBoxContainer = null
var _message_time := 0.0
var _picked := "" ## what is selected, to see it change
var _top_panel: PanelContainer = null
var _tool_panel: PanelContainer = null
var _status_panel: PanelContainer = null
var _zoom_pivot: Button = null
var _orbit_pivot: Button = null
var _tabs: Dictionary = {} ## tab id -> [button, page]
var _tab: StringName = &"roof"
var _state: Dictionary = {}
var _gesture: Dictionary = {}
var _primary: Button = null
var _undo: Button = null
var _redo: Button = null
var _tool_buttons: Dictionary = {}
var _more_button: Button = null
var _more_panel: PanelContainer = null
var _wall_paints: HFlowContainer = null
var _roof_color_buttons: Dictionary = {}
var _paint_buttons: Dictionary = {}
var _trim_buttons: Dictionary = {}
var _accent_buttons: Dictionary = {}
var _decor_buttons: Dictionary = {}
var _decor_row: Control = null
## The selected part's panel and its controls.
var _inspector: PanelContainer = null
var _style: StylePanel = null
## The Wave 1 controls each tab holds; a design with a family uses choice rows instead.
var _plain_controls: Array[Control] = []
var _match_all: Button = null
var _rail_shuffle: Button = null
var _inspector_scroll: ScrollContainer = null
var _inspector_pages: VBoxContainer = null
var _fit_queued := false
var _more: Label = null ## says that the panel goes on below
var _part_title: Label = null
var _floors: Label = null
var _window_menu: OptionButton = null
var _alternate: CheckButton = null
var _style_menu: OptionButton = null
var _material_menu: OptionButton = null
var _roof_menu: OptionButton = null
var _pitch_label: Label = null
var _pitch: HSlider = null
var _gable_box: Control = null
var _gable_buttons: Array[Button] = []
var _gable_auto: Button = null
var _part: Dictionary = {}
var _shape: ShapePanel = null
var _readout: Readout = null
var _placing: PlacementBar = null
var _paths: PathPalette = null
var _paths_button: Button = null
var _storeys: HBoxContainer = null
var _copy: Button = null
var _delete: Button = null
var _cut_id := 0
## The openings live in the part panel; without one they get a card of their own.
var _openings: OpeningPanel = null
var _openings_card: PanelContainer = null
var _attach_entries: AttachEntries = null
var _attach: AttachPanel = null
var _garden: GardenPanel = null
var _climber: ClimberCard = null
var _decor_card: DecorCard = null
var _detail_card: DetailCard = null
var _picker: FinishPicker = null
var _decor_button: Button = null
## The player asked for the Decor card; it closes when another tool is taken up.
var _decor_open := false
var _shelf: PanelContainer = null
var _shelf_list: VBoxContainer = null
## [button, design id] rows still waiting for their picture.
var _unpainted: Array = []
var _studio: SubViewport = null
var _studio_model: MeshInstance3D = null
var _studio_camera: Camera3D = null
var _painting := false


static func find_registered() -> BlockBuilderHud:
	return ServiceLocator.get_service(SERVICE_KEY) as BlockBuilderHud


static func ensure(anchor: Node) -> BlockBuilderHud:
	var existing := find_registered()
	if existing != null:
		return existing
	if anchor == null:
		return null
	var hud := BlockBuilderHud.new()
	hud.name = "BlockBuilderHud"
	anchor.add_child(hud)
	return hud


func _ready() -> void:
	layer = HUD_LAYER
	visible = false
	set_process(false)
	ServiceLocator.register(SERVICE_KEY, self)


func _exit_tree() -> void:
	unbind_session()
	ServiceLocator.unregister(SERVICE_KEY, self)


func bind_session(session: Object) -> bool:
	if session == null or not session.has_method("get_snapshot") \
			or not session.has_method("request_action") or not session.has_signal("changed"):
		return false
	unbind_session()
	_session = session
	if _root == null:
		_build(session.call("get_snapshot"))
	session.connect("changed", _refresh)
	session.connect("message_posted", _on_message)
	if session.has_signal("step_made"):
		session.connect("step_made", _drop_refusal)
	_picked = ""
	_decor_open = false
	if session.has_signal("gesture_changed"):
		session.connect("gesture_changed", _on_gesture)
	_message.visible = false
	_message_time = 0.0
	_on_gesture({})
	Pivots.publish()
	_show_pivots()
	Photo.ensure(get_tree() if is_inside_tree() else null)
	visible = true
	set_process(true)
	_refresh()
	return true


func unbind_session() -> void:
	_close_view() # Before anything goes: the view puts panels and camera back.
	if _session != null and is_instance_valid(_session):
		if _session.is_connected("changed", _refresh):
			_session.disconnect("changed", _refresh)
		if _session.is_connected("message_posted", _on_message):
			_session.disconnect("message_posted", _on_message)
		if _session.has_signal("step_made") and _session.is_connected("step_made", _drop_refusal):
			_session.disconnect("step_made", _drop_refusal)
		if _session.has_signal("gesture_changed") and _session.is_connected("gesture_changed", _on_gesture):
			_session.disconnect("gesture_changed", _on_gesture)
	_session = null
	if _paths != null:
		_paths.visible = false
		_paths_button.set_pressed_no_signal(false)
	_clear_preview()
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	if _message_time > 0.0:
		_message_time -= delta
		if _message_time <= 0.0:
			_message.visible = false
			_settle_lines()


func _open_view() -> void:
	var view := Photo.ensure(get_tree() if is_inside_tree() else null)
	if view != null:
		view.open()


func _close_view() -> void:
	var view := get_tree().root.get_node_or_null(Photo.NODE_NAME) as Photo if is_inside_tree() else null
	if view != null:
		view.close()


func _on_message(text: String) -> void:
	var level: Variant = _session.get(&"message_level") if _session != null else null
	var kind: StringName = Feedback.classify(text)
	if level != null:
		kind = Feedback.FAILURE if StringName(level) == &"error" else StringName(level)
	Feedback.show_line(_message, kind, text)
	_message_time = MESSAGE_SECONDS
	_settle_lines()


## A refusal is about the try that drew it: an edit that works, an undo or a new
## selection takes it down. Good news stays for its full time.
func _drop_refusal() -> void:
	if _message_time > 0.0 and _message.get_meta("kind", &"") in [Feedback.FAILURE, Feedback.WARNING]:
		_message_time = 0.0
		_message.visible = false
		_settle_lines()


func _note_selection(state: Dictionary) -> void:
	var active: Array = (state.get("structures", []) as Array).filter(
		func(row: Dictionary) -> bool: return bool(row.get("active", false))).map(
		func(row: Dictionary) -> Variant: return row.get("key"))
	var picked := str([state.get("selected_id", (state.get("selected", {}) as Dictionary).get("id", 0)),
		state.get("selection", []), (state.get("cut", {}) as Dictionary).get("id", 0), active])
	if not _picked.is_empty() and picked != _picked:
		_drop_refusal()
	_picked = picked


## Each refusal is written once: beside the pointer while a drag shows it there,
## otherwise in the bar. A fitting lot keeps its tick only while nothing on
## screen says otherwise.
func _settle_lines() -> void:
	var said: Array[String] = []
	if _blocked.visible:
		said.append(str(_gesture.get("reason", "")))
	var fits := false
	var rows: Array[HBoxContainer] = [_site, _reason, _placing.reason, _message]
	if not (_state.get("site_status", {}) as Dictionary).is_empty() and _site.get_meta("kind", &"") == Feedback.SUCCESS:
		fits = true
		rows.pop_front()
	var contradicted := _blocked.visible
	for row in rows:
		# Without the prefix: an emptied line still reads "Blocked:".
		var text := (row.get_node("Text") as Label).text.trim_prefix(
			str(Feedback.PREFIXES.get(row.get_meta("kind", &""), ""))).strip_edges()
		var wanted := not text.is_empty()
		if row == _message:
			wanted = wanted and _message_time > 0.0
		elif row == _site:
			wanted = wanted and not (_state.get("site_status", {}) as Dictionary).is_empty()
		row.visible = wanted and not said.any(func(line: String) -> bool: return text.ends_with(line))
		if wanted:
			said.append(text)
			contradicted = contradicted or row.get_meta("kind", &"") != Feedback.SUCCESS
	if fits:
		_site.visible = not contradicted
	_placing.visible = _placing.options.visible or _placing.structures.visible or _placing.reason.visible


## A live gesture: size and snapping in the status line, a refusal beside the
## pointer, and no panel left covering what is being dragged.
func _on_gesture(gesture: Dictionary) -> void:
	_gesture = gesture
	if _root == null:
		return
	_show_info()
	_show_cost()
	var reason := str(gesture.get("reason", "")) if not bool(gesture.get("ok", true)) else ""
	_blocked.visible = not reason.is_empty()
	var at: Vector2 = gesture.get("at", Vector2.ZERO)
	if _blocked.visible:
		Feedback.show_line(_blocked_line, Feedback.FAILURE, reason)
		_blocked.reset_size()
		var room := _root.size - _blocked.size - Vector2(8, 8)
		_blocked.position = (at + Vector2(20, 20)).clamp(Vector2(8, 8), room.max(Vector2(8, 8)))
	var free := _root.size
	if _inspector.visible:
		free.x = _inspector.get_global_rect().position.x
	elif _attach.visible:
		free.x = _attach.get_global_rect().position.x
	elif _garden.visible or _climber.visible:
		free.x = (_garden if _garden.visible else _climber).get_global_rect().position.x
	elif _decor_card.visible or _detail_card.visible:
		free.x = (_decor_card if _decor_card.visible else _detail_card).get_global_rect().position.x
	_settle_lines()
	# The status panel grows upwards with its lines; the readout stays above it.
	if _status_panel.visible:
		free.y = _status_panel.get_global_rect().end.y - _status_panel.get_combined_minimum_size().y
	_readout.show_gesture(_upright(gesture), free, _blocked.get_rect() if _blocked.visible else Rect2())
	var held := bool(gesture.get("held", false))
	for panel: Control in [_top_panel, _tool_panel, _inspector, _status_panel, _openings_card, _attach, _garden, _climber,
			_decor_card, _detail_card]:
		var covering := held and panel.visible and panel.get_global_rect().has_point(at)
		panel.modulate.a = FADED if covering else 1.0


func _keep_readout_clear() -> void:
	if _readout != null and _readout.visible:
		_on_gesture(_gesture)


## The readout calls a trellis's second size its height: the one being drawn, or
## the selected one whose dots are being pulled.
func _upright(gesture: Dictionary) -> Dictionary:
	if not str(gesture.get("kind", "")).begins_with("attach"):
		return gesture
	var state: Dictionary = _state if _session == null else _session.call("get_snapshot")
	var trellis := GardenPanel.placing_trellis(state) if state.get("tool", &"") == &"attach" \
		else str((state.get("attachment", {}) as Dictionary).get("type", "")) == "trellis"
	return gesture.merged({"upright": true}) if trellis else gesture


func _show_info() -> void:
	var size: Vector2 = _state.get("size", Vector2.ZERO)
	var floors := int(_state.get("floors", 0))
	var lead := ""
	if not _gesture.is_empty() and GESTURE_NAMES.has(_gesture.get("kind", &"")):
		lead = GESTURE_NAMES[_gesture["kind"]] + " "
		size = _gesture.get("size", size)
		floors = int(_gesture.get("floors", floors))
	var parts: Array[String] = []
	# A measured gesture reads beside the pointer; here only what it is doing.
	if Readout.measures(_gesture):
		parts.append("Copying" if _gesture.get("copy", false) else lead.strip_edges())
		size = Vector2.ZERO
		floors = 0
	if size.x > 0.0 and size.y > 0.0:
		parts.append("%s%.1f × %.1f m" % [lead, size.x, size.y])
	if floors > 0:
		parts.append("%d floor%s" % [floors, "" if floors == 1 else "s"])
	var item: bool = _gesture.get("kind", &"") in [&"detail", &"detail_move"]
	if item:
		# A small item has no size to read: where it goes and what it adds.
		parts = [GESTURE_NAMES[_gesture["kind"]]]
		if not str(_gesture.get("host_label", "")).is_empty():
			parts.append(str(_gesture["host_label"]))
		if int(_gesture.get("cost_cents", 0)) > 0:
			parts.append(HudFormat.format_money_whole(int(_gesture["cost_cents"])))
	var snap := 0.0 if item else float(_gesture.get("snap_m", _state.get("snap_m", 0.0)))
	if snap > 0.0:
		parts.append("Snap %s m%s" % [String.num(snap, 2), " (Shift)" if snap < 0.5 else ", Shift for finer"])
	_info.text = "  ·  ".join(parts)


func _toggle_pivot(key: StringName) -> void:
	Pivots.write(key, not Pivots.read(key))
	_show_pivots()


func _show_pivots() -> void:
	if _zoom_pivot == null:
		return
	_zoom_pivot.text = "Zoom: %s" % ("pointer" if Pivots.read(Pivots.ZOOM_TO_CURSOR) else "centre")
	_orbit_pivot.text = "Orbit: %s" % ("pointer" if Pivots.read(Pivots.ORBIT_CURSOR) else "centre")


func _send(action: StringName, value: Variant = null) -> void:
	if _session != null:
		_session.call("request_action", action, {} if value == null else {"value": value})


# --- paths ----------------------------------------------------------------------

func _toggle_paths() -> void:
	if _paths.visible:
		_paths.visible = false
	else:
		_paths.open(Vector2(_tool_panel.get_rect().end.x + 8.0, PANEL_TOP), _root.size)
	_paths_button.set_pressed_no_signal(_paths.visible)


## A path is no part of a design (BM5.5): close the design, which keeps it as a
## draft, and arm the same tool Terrain does. A refused close arms nothing.
func _choose_path(action: StringName) -> void:
	var refusal := BuilderPathChoices.refusal(action)
	if not refusal.is_empty():
		_on_message(refusal)
		return
	_close_for_tool()
	if _session != null:
		return
	if BuilderPathChoices.send(action):
		BuilderPathChoices.say_draft_kept()


# --- construction -------------------------------------------------------------


func _build(snapshot: Dictionary) -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = ThemeBuilder.build()
	add_child(_root)
	_build_top()
	_build_tools()
	_build_bottom(snapshot)
	_build_inspector(snapshot)
	_build_shelf()
	_openings_card = PanelContainer.new()
	_openings_card.theme_type_variation = &"CardPanel"
	_openings_card.visible = false
	_root.add_child(_openings_card)
	_openings_card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_openings_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_openings_card.offset_left = -(PANEL_WIDTH + 12)
	_openings_card.offset_right = -12
	_openings_card.offset_top = PANEL_TOP
	var card_box := VBoxContainer.new()
	card_box.add_theme_constant_override("separation", 6)
	_openings_card.add_child(card_box)
	_build_attach_panel()
	_build_garden_cards()
	_build_decor_cards()
	_paths = PathPalette.new()
	_paths.chosen.connect(_choose_path)
	_root.add_child(_paths)
	_blocked = PanelContainer.new()
	_blocked.theme_type_variation = &"CardPanel"
	_blocked.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blocked.visible = false
	_root.add_child(_blocked)
	_blocked_line = Feedback.line(_blocked)
	_readout = Readout.new()
	_root.add_child(_readout)
	_root.resized.connect(_fit_rail)
	_fit_rail.call_deferred()


## The selected deck, porch or balcony takes the part panel's place.
func _build_attach_panel() -> void:
	_attach = AttachPanel.new()
	_attach.make_button = _button
	_attach.request = _request
	_attach.preview = _preview
	_attach.clear_preview = _clear_preview
	_attach.build()
	_root.add_child(_attach)
	_attach.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_attach.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_attach.offset_left = -(PANEL_WIDTH + 12)
	_attach.offset_right = -12
	_attach.offset_top = PANEL_TOP
	_root.resized.connect(_fit_attach)


func _fit_attach() -> void:
	_attach.set_meta("room", _root.size.y - PANEL_TOP - 12.0)
	_attach.fit(_root.size.y - PANEL_TOP - 12.0)


func _build_garden_cards() -> void:
	_garden = GardenPanel.new()
	_climber = ClimberCard.new()
	for card: Control in [_garden, _climber]:
		card.set("make_button", _button)
		card.set("request", _request)
		card.set("preview", _preview)
		card.set("clear_preview", _clear_preview)
		card.call("build")
		_root.add_child(card)
		card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		card.offset_left = -(PANEL_WIDTH + 12)
		card.offset_right = -12
		card.offset_top = PANEL_TOP
	_garden.mixed_planting.connect(_choose_planting)
	_root.resized.connect(_fit_garden)


func _fit_garden() -> void:
	for card: Control in [_garden, _climber]:
		card.set_meta("room", _root.size.y - PANEL_TOP - 12.0)
		card.call("fit", _root.size.y - PANEL_TOP - 12.0)


## A selected plant takes the right side; otherwise the Garden tools have it.
func _show_garden(state: Dictionary) -> void:
	var open := bool(state.get("templates_open", false))
	_climber.visible = not (state.get("climber", {}) as Dictionary).is_empty() and not open \
		and state.get("tool") != &"prune"
	_garden.visible = GardenPanel.offered(state)
	if _decor_card.visible or _detail_card.visible:
		_climber.visible = false
		_garden.visible = false
	_climber.set_meta("room", _root.size.y - PANEL_TOP - 12.0)
	_garden.set_meta("room", _root.size.y - PANEL_TOP - 12.0)
	_climber.refresh(state)
	if _garden.visible:
		_garden.refresh(state)


## Flower patches are the district's brush, not part of a design: like a path,
## close the design (kept as a draft) and arm the same tool Terrain does.
func _choose_planting() -> void:
	_close_for_tool()
	if _session != null:
		return
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	ToolService.set_option(&"mode", "Mixed planting")
	BuilderPathChoices.say_draft_kept()


func _close_for_tool() -> void:
	BuilderPathChoices.leaving_for_tool = true
	_send(&"close")
	BuilderPathChoices.leaving_for_tool = false


func _show_attachment(state: Dictionary) -> void:
	_attach_entries.refresh(state)
	var mode := AttachPanel.mode_of(state)
	_attach.visible = mode != &"" and not _inspector.visible and not GARDEN_TOOLS.has(state.get("tool", &"")) \
		and not _garden.visible and not _climber.visible and not _decor_card.visible and not _detail_card.visible \
		and not bool(state.get("templates_open", false))
	if _attach.visible:
		_attach.set_meta("room", _root.size.y - PANEL_TOP - 12.0)
		_attach.refresh(state)


func _build_decor_cards() -> void:
	_decor_card = DecorCard.new()
	_detail_card = DetailCard.new()
	for card: Control in [_decor_card, _detail_card]:
		card.set("make_button", _button)
		card.set("request", _request)
		card.set("preview", _preview)
		card.set("clear_preview", _clear_preview)
		card.call("build")
		_root.add_child(card)
		card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		card.offset_left = -(PANEL_WIDTH + 12)
		card.offset_right = -12
		card.offset_top = PANEL_TOP
	_decor_card.pictures_wanted.connect(_queue_item_pictures)
	_root.resized.connect(_fit_decor)


func _fit_decor() -> void:
	for card: Control in [_decor_card, _detail_card]:
		card.set_meta("room", _root.size.y - PANEL_TOP - 12.0)
		card.call("fit", _root.size.y - PANEL_TOP - 12.0)


## The rail's Decor button. With an item selected it goes back to the browser.
func _toggle_decor() -> void:
	var picked: bool = not (_state.get("detail", {}) as Dictionary).is_empty()
	_decor_open = picked or not _decor_open
	if _state.get("tool", &"select") != &"select":
		_send(&"set_tool", &"select")
	if picked:
		_send(&"select_detail", 0)
	_refresh()


## A selected detail takes the right side, else the browser while it is asked for
## or an item is being placed.
func _show_decor(state: Dictionary) -> void:
	var tool: StringName = state.get("tool", &"select")
	var offered := DecorCard.offered(state)
	_decor_button.visible = offered
	if not tool in [&"select", &"detail"]:
		_decor_open = false
	if tool == &"detail":
		_decor_open = true
	var room := _root.size.y - PANEL_TOP - 12.0
	_detail_card.set_meta("room", room)
	_decor_card.set_meta("room", room)
	_detail_card.refresh(state)
	# Placing keeps the browser up, though the item just placed is selected.
	if tool == &"detail":
		_detail_card.visible = false
	_decor_card.visible = offered and _decor_open and not _detail_card.visible
	if _decor_card.visible:
		_decor_card.refresh(state)


## Pictures of the items, painted like the shelf's.
func _queue_item_pictures() -> void:
	if _session == null:
		return
	for key: String in _decor_card.tiles:
		var tile: Button = _decor_card.tiles[key]
		var picture := StringName("decor:%s" % tile.get_meta("item"))
		if _pictures.has(picture):
			tile.icon = _pictures[picture]
		else:
			_unpainted.append([tile, picture])
	_paint_pictures.call_deferred()


## Every tool stays reachable on a short screen: the rail gives up its air first.
func _fit_rail() -> void:
	_tool_panel.reset_size()


func _panel(preset: Control.LayoutPreset, margin: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"CardPanel"
	_root.add_child(panel)
	panel.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, margin)
	return panel


func _button(text: String, tip: String, pressed: Callable, icon: String = "") -> Button:
	var button := Button.new()
	button.theme_type_variation = &"PillButton"
	button.text = text
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	if not icon.is_empty():
		button.icon = Icons.get_mask(StringName(icon))
		button.add_theme_constant_override("icon_max_width", 18)
		_tint_icon(button, Tokens.TEXT_900, Tokens.PEARL_0)
	if pressed.is_valid():
		button.pressed.connect(pressed)
	return button


## An icon follows the words: light on the dark fill of a selected or primary
## button, so it never turns dark on dark.
func _tint_icon(button: Button, resting: Color, chosen: Color) -> void:
	for state in ["icon_normal_color", "icon_hover_color", "icon_focus_color"]:
		button.add_theme_color_override(state, resting)
	button.add_theme_color_override("icon_pressed_color", chosen)
	button.add_theme_color_override("icon_hover_pressed_color", chosen)
	button.add_theme_color_override("icon_disabled_color", Tokens.TEXT_400)


func _build_top() -> void:
	_top_panel = _panel(Control.PRESET_TOP_WIDE, 12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_top_panel.add_child(row)

	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size.x = 160
	_name_edit.tooltip_text = "Name this building"
	_name_edit.max_length = 48
	_name_edit.text_submitted.connect(func(text: String) -> void:
		_send(&"rename", text)
		_name_edit.release_focus())
	_name_edit.focus_exited.connect(func() -> void: _send(&"rename", _name_edit.text))
	_name_edit.gui_input.connect(_on_name_input)
	row.add_child(_name_edit)

	# What is being edited, and whether the unfinished work is safe.
	var status := VBoxContainer.new()
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.add_theme_constant_override("separation", 0)
	row.add_child(status)
	_scope = Label.new()
	# A narrow screen gives it a second line rather than cutting the words off.
	_scope.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scope.custom_minimum_size.x = 120
	status.add_child(_scope)
	_draft = Feedback.line(status)
	_discard = _button("Discard draft", "Throw the unfinished work away (undoable)",
		func() -> void: _send(&"discard_draft"), "ti-eraser")
	row.add_child(_discard)

	var money := VBoxContainer.new()
	money.add_theme_constant_override("separation", 0)
	row.add_child(money)
	_cost_caption = Label.new()
	_cost_caption.theme_type_variation = &"TrackedLabel"
	_cost_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	money.add_child(_cost_caption)
	_cost = Label.new()
	_cost.theme_type_variation = &"NumericStrong"
	_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	money.add_child(_cost)

	_undo = _button("", "Undo (Ctrl+Z)", func() -> void: _send(&"undo"), "ti-arrow-back-up")
	row.add_child(_undo)
	_redo = _button("", "Redo (Ctrl+Y)", func() -> void: _send(&"redo"), "ti-arrow-forward-up")
	row.add_child(_redo)
	row.add_child(VSeparator.new())
	row.add_child(_button("Templates", "Start from a finished building (T)",
		func() -> void: _send(&"toggle_templates"), "ti-layout-grid"))
	row.add_child(_button("Save", "Keep in My designs (Ctrl+S)",
		func() -> void: _send(&"save"), "ti-device-floppy"))
	_fine_tune = _button("Fine-tune", "Open in the detailed editor",
		func() -> void: _send(&"advanced"), "ti-pencil")
	row.add_child(_fine_tune)
	var view := _button("View", "Light, camera and pictures (F9)", _open_view)
	view.name = "ViewOpener"
	row.add_child(view)
	_primary = _button("Build it", "Enter", func() -> void: _send(&"build"), "ti-hammer")
	_primary.theme_type_variation = &"PrimaryButton"
	_tint_icon(_primary, Tokens.PEARL_0, Tokens.PEARL_0)
	row.add_child(_primary)
	row.add_child(_button("", "Close (Esc)", func() -> void: _send(&"close"), "ti-x"))


## Esc in the name field drops the typing and leaves the district alone.
func _on_name_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_name_edit.text = str(_state.get("name", ""))
		_name_edit.release_focus()
		_name_edit.accept_event()


func _build_tools() -> void:
	# One flat row along the bottom.
	_tool_panel = _panel(Control.PRESET_CENTER_BOTTOM, 12)
	_tool_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_tool_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_tool_panel.add_child(row)
	_more_panel = _panel(Control.PRESET_TOP_LEFT, 12)
	_more_panel.offset_top = 80
	_more_panel.visible = false
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	_more_panel.add_child(column)
	var specs := {}
	for spec: Array in TOOLS:
		specs[spec[0]] = spec
	var order: Array = MAIN_TOOLS.duplicate()
	order.append_array(specs.keys().filter(func(id: StringName) -> bool: return not id in MAIN_TOOLS))
	for id: StringName in order:
		var spec: Array = specs[id]
		var button := _button(spec[1], spec[4] if str(spec[3]).is_empty() else "%s (%s)" % [spec[4], spec[3]],
			func() -> void:
				_decor_open = false
				_send(&"set_tool", id), spec[2])
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(92, 40)
		if id in MAIN_TOOLS:
			row.add_child(button)
		else:
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			column.add_child(button)
		_tool_buttons[id] = button
	_paths_button = _button("Path", "A path to a wall brings a door; through a fence, a gate",
		func() -> void: _toggle_paths(), "ti-vector-bezier-2")
	_paths_button.toggle_mode = true
	_paths_button.custom_minimum_size = Vector2(92, 40)
	row.add_child(_paths_button)
	row.add_child(VSeparator.new())
	_more_button = _button("More", "Shapes, style, roof colours and the camera", func() -> void:
		_more_panel.visible = not _more_panel.visible
		_refresh(), "ti-plus")
	_more_button.toggle_mode = true
	row.add_child(_more_button)
	_decor_button = _button("Decor", "Pots, lamps, chairs and other small things", _toggle_decor, "ti-sparkles")
	_decor_button.name = "DecorTool"
	_decor_button.toggle_mode = true
	_decor_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	column.add_child(_decor_button)
	column.add_child(HSeparator.new())
	for spec: Array in [
		["Shuffle", "New window mix and flower boxes (X)", &"shuffle", "ti-sparkles"],
		["Center", "Look at the whole building (Home). F frames the selected part", &"frame", "ti-focus-centered"],
		["New", "Start over with a small house (undoable)", &"new_building", "ti-plus"],
		["3D print", "Save a closed model for a slicer (P)", &"export_model", "ti-device-floppy"],
	]:
		var action: StringName = spec[2]
		var button := _button(spec[0], spec[1], func() -> void: _send(action), spec[3])
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		column.add_child(button)
		if action == &"shuffle":
			_rail_shuffle = button
	column.add_child(HSeparator.new())
	_zoom_pivot = _button("", "What the wheel zooms about",
		func() -> void: _toggle_pivot(Pivots.ZOOM_TO_CURSOR), "ti-zoom-in")
	_orbit_pivot = _button("", "What a middle drag turns about",
		func() -> void: _toggle_pivot(Pivots.ORBIT_CURSOR), "ti-rotate")
	for button: Button in [_zoom_pivot, _orbit_pivot]:
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		column.add_child(button)


func _build_bottom(snapshot: Dictionary) -> void:
	_status_panel = _panel(Control.PRESET_BOTTOM_WIDE, 12)
	_status_panel.offset_bottom = -76 # above the tool row
	_status_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# A line that arrives while the pointer rests grows the panel under the readout.
	_status_panel.resized.connect(_keep_readout_clear, CONNECT_DEFERRED)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	_status_panel.add_child(column)

	_recovery = Feedback.line(column)
	var dismiss := _button("", "Hide this notice", func() -> void: _send(&"dismiss_recovery"), "ti-x")
	_recovery.add_child(dismiss)
	_site = Feedback.line(column)
	_reason = Feedback.line(column)
	_message = Feedback.line(column)
	_placing = PlacementBar.new()
	_placing.make_button = _button
	_placing.request = _request
	column.add_child(_placing)
	_placing.build()
	_info = Label.new()
	_info.theme_type_variation = &"NumericStrong"
	column.add_child(_info)
	_hint = Label.new()
	_hint.theme_type_variation = &"NumericLabel"
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 200
	column.add_child(_hint)
	for row: HBoxContainer in [_recovery, _site, _reason, _message]:
		var text := row.get_node("Text") as Label
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.visible = false

	_wall_paints = _flow(column)
	for id: StringName in BlockPlan.PAINTS:
		var chip := _swatch(BuildingMaterials.ALBEDO.get(id, Color.WHITE), String(id).trim_prefix("paint_").capitalize(),
			func() -> void: _send(&"set_paint", id))
		_wall_paints.add_child(chip)
	_wall_paints.visible = false
	_decor_row = _flow(column)
	for id: StringName in snapshot.get("decor_items", []):
		var button := _button(DECOR_NAMES.get(id, String(id)), "R turns it", func() -> void:
			_send(&"set_decor", id))
		button.toggle_mode = true
		_decor_row.add_child(button)
		_decor_buttons[id] = button


# --- the selected part --------------------------------------------------------


## Everything about the selected part, in a panel that scrolls rather than grows.
func _build_inspector(snapshot: Dictionary) -> void:
	_inspector = PanelContainer.new()
	_inspector.theme_type_variation = &"CardPanel"
	_root.add_child(_inspector)
	_inspector.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_inspector.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_inspector.offset_left = -(PANEL_WIDTH + 12)
	_inspector.offset_right = -12
	_inspector.offset_top = PANEL_TOP
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	_inspector.add_child(outer)
	# Wrapped lines learn their height only after layout; a panel that grew past
	# the screen is measured again.
	_inspector.resized.connect(func() -> void:
		if PANEL_TOP + _inspector.size.y > _root.size.y - 12.0 and _inspector_scroll.custom_minimum_size.y > 0.0:
			_queue_fit())

	_part_title = Label.new()
	_part_title.theme_type_variation = &"DisplayLabel"
	_part_title.clip_text = true
	outer.add_child(_part_title)

	var storeys := HBoxContainer.new()
	outer.add_child(storeys)
	_storeys = storeys
	_floors = Label.new()
	_floors.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	storeys.add_child(_floors)
	storeys.add_child(_button("", "One storey fewer", func() -> void: _step_floors(-1), "ti-minus"))
	storeys.add_child(_button("", "One storey more", func() -> void: _step_floors(1), "ti-plus"))

	_style = StylePanel.new()
	_style.make_button = _button
	_style.request = _request
	_style.preview = _preview
	_style.clear_preview = _clear_preview
	_style.build_scope(outer)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 4)
	outer.add_child(tab_row)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pages)
	_inspector_scroll = scroll
	_more = Label.new()
	_more.theme_type_variation = &"TrackedLabel"
	_more.text = "▼ SCROLL FOR MORE"
	_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_more.visible = false
	outer.add_child(_more)
	scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _show_more())
	# The bar learns its page and length only when the panel is laid out.
	scroll.get_v_scroll_bar().changed.connect(_show_more)
	_inspector_pages = pages
	_openings = OpeningPanel.new()
	_openings.request = _request
	pages.add_child(_openings)
	pages.add_child(_openings.links_box)
	pages.minimum_size_changed.connect(_queue_fit)
	_root.resized.connect(_queue_fit)
	for spec: Array in PANEL_TABS:
		var id: StringName = spec[0]
		var tab := _button(spec[1], "%s of the selected part" % spec[1], func() -> void: show_tab(id))
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_row.add_child(tab)
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 6)
		pages.add_child(page)
		_tabs[id] = [tab, page]
		if id != &"style" and id != &"shape":
			_style.build_page(id, page)
	_style.build_cards(_tabs[&"style"][1])
	_picker = FinishPicker.new()
	_picker.make_button = _button
	_picker.request = _request
	_picker.preview = _preview
	_picker.clear_preview = _clear_preview
	_picker.session = func() -> Object: return _session
	_picker.build()
	(_tabs[&"finish"][1] as Control).add_child(_picker)
	_shape = ShapePanel.new()
	_shape.make_button = _button
	_shape.request = _request
	_shape.build(_tabs[&"shape"][1], _tabs[&"roof"][1])
	var column: VBoxContainer = _plain_box(&"exterior")

	_heading(column, "Windows")
	_window_menu = _menu(column, "windows", snapshot.get("windows", []), WINDOW_NAMES)
	_alternate = CheckButton.new()
	_alternate.text = "Every other bay"
	_alternate.focus_mode = Control.FOCUS_NONE
	_alternate.toggled.connect(func(on: bool) -> void: _set_part("spacing", &"alternate" if on else &"every"))
	column.add_child(_alternate)

	_heading(column, "Period")
	_style_menu = _menu(column, "style", snapshot.get("styles", []), STYLE_NAMES)

	_heading(column, "Walls")
	_material_menu = _menu(column, "material", snapshot.get("materials", []), MATERIAL_NAMES)
	_attach_entries = AttachEntries.new()
	_attach_entries.make_button = _button
	_attach_entries.request = _request
	_attach_entries.preview = _preview
	_attach_entries.clear_preview = _clear_preview
	_attach_entries.build()
	# First on the Exterior page, above windows and style choices.
	(_tabs[&"exterior"][1] as Control).add_child(_attach_entries)
	(_tabs[&"exterior"][1] as Control).move_child(_attach_entries, 0)
	column = _plain_box(&"finish")
	_heading(column, "Wall paint")
	_paint_buttons = _swatch_row(column, "paint", snapshot.get("paints", []))
	_heading(column, "Trim")
	var trims: Array = []
	for id in TRIMS:
		trims.append({"id": id, "color": _paint_color(snapshot, id)})
	_trim_buttons = _swatch_row(column, "trim", trims)
	_heading(column, "Doors and shutters")
	_accent_buttons = _swatch_row(column, "accent", snapshot.get("paints", []))

	column = _plain_box(&"roof")
	_roof_menu = _menu(column, "roof", snapshot.get("roofs", []), ROOF_NAMES)
	_pitch_label = Label.new()
	column.add_child(_pitch_label)
	_pitch = HSlider.new()
	_pitch.min_value = float(snapshot.get("pitch_min", 15.0))
	_pitch.max_value = float(snapshot.get("pitch_max", 60.0))
	_pitch.step = 1.0
	_pitch.focus_mode = Control.FOCUS_NONE
	_pitch.value_changed.connect(func(value: float) -> void: _set_part("pitch", value))
	_pitch.drag_started.connect(func() -> void: _send(&"begin_stroke"))
	_pitch.drag_ended.connect(func(_changed: bool) -> void: _send(&"end_stroke"))
	column.add_child(_pitch)
	_gable_box = VBoxContainer.new()
	column.add_child(_gable_box)
	var label := Label.new()
	label.text = "Gable ends"
	_gable_box.add_child(label)
	var faces := _flow(_gable_box)
	faces.alignment = FlowContainer.ALIGNMENT_BEGIN
	_gable_auto = _button("Auto", "Let the shape of the roof decide", func() -> void: _set_part("gables", -1))
	_gable_auto.toggle_mode = true
	faces.add_child(_gable_auto)
	for i in FACE_NAMES.size():
		var bit := i
		var button := _button(FACE_NAMES[i], "A gable on this face", func() -> void: _toggle_gable(bit))
		button.toggle_mode = true
		faces.add_child(button)
		_gable_buttons.append(button)
	var colours := _flow(column)
	colours.alignment = FlowContainer.ALIGNMENT_BEGIN
	for swatch: Dictionary in snapshot.get("roof_colors", []):
		var id: StringName = swatch["id"]
		var button := _swatch(swatch["color"], String(id).trim_prefix("roof_").capitalize() + " roof",
			func() -> void: _set_part("roof_color", id))
		colours.add_child(button)
		_roof_color_buttons[id] = button

	_style.build_actions(outer, show_tab)
	outer.add_child(HSeparator.new())
	var actions := _flow(outer)
	_copy = _button("Copy", "Another one beside it (Ctrl+D)",
		func() -> void: _send(&"duplicate_mass"), "ti-plus")
	actions.add_child(_copy)
	_delete = _button("Delete", "Remove this part (Del)",
		func() -> void: _send(&"remove_mass"), "ti-trash")
	actions.add_child(_delete)
	_match_all = _button("Match all", "Give every part this look",
		func() -> void: _send(&"apply_look_to_all"))
	actions.add_child(_match_all)
	show_tab(_tab)


func _plain_box(tab: StringName) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	(_tabs[tab][1] as Control).add_child(box)
	_plain_controls.append(box)
	return box


func _request(action: StringName, payload: Dictionary = {}) -> void:
	if action == &"choose":
		FinishPicker.remember(payload)
	if _session != null:
		_session.call("request_action", action, payload)


func _preview(action: StringName, payload: Dictionary) -> void:
	if _session != null and _session.has_method("preview_action"):
		_session.call("preview_action", action, payload)


func _clear_preview() -> void:
	if _session != null and is_instance_valid(_session) and _session.has_method("clear_preview"):
		_session.call("clear_preview")


## Style choices, or the Wave 1 controls, never both under one tab.
func _show_style(state: Dictionary) -> void:
	var offered := StylePanel.offered(state)
	var family := StylePanel.has_family(state)
	(_tabs[&"style"][0] as Button).visible = offered
	for box in _plain_controls:
		box.visible = not family
	_match_all.visible = not family
	_style.refresh(state)
	_queue_cards()
	# The panel's Shuffle acts on the scope; the rail keeps one while there is no panel.
	_rail_shuffle.visible = not (offered and _inspector.visible)
	if not offered and _tab == &"style":
		show_tab(&"roof")
	elif offered and not bool(_tabs[&"style"][1].get_meta("opened", false)):
		# A design that can be styled opens on its pictures, once per panel.
		_tabs[&"style"][1].set_meta("opened", true)
		show_tab(&"style")


## Sample houses replace the flat swatches, one a frame, once the panel shows.
func _queue_cards() -> void:
	if not _inspector.visible or not _session.has_method("family_mesh"):
		return
	for id: StringName in _style.cards:
		var card: Button = _style.cards[id]
		var key := StringName("family:%s" % id)
		if _pictures.has(key):
			card.icon = _pictures[key]
		elif not card.get_meta("queued", false):
			card.set_meta("queued", true)
			_unpainted.append([card, key])
	if not _unpainted.is_empty():
		_paint_pictures()


func _queue_fit() -> void:
	if not _fit_queued:
		_fit_queued = true
		fit_inspector.call_deferred()


## The panel is as tall as what it holds; past the screen's room, it scrolls.
func fit_inspector() -> void:
	_fit_queued = false
	if _inspector == null:
		return
	_inspector_scroll.custom_minimum_size.y = 0.0
	_more.visible = false
	var content := _inspector_pages.get_combined_minimum_size().y
	var chrome := _inspector.get_combined_minimum_size().y
	var room := maxf(0.0, _root.size.y - PANEL_TOP - 12.0 - chrome)
	# A list cut off by the screen says so.
	if content > room + 0.5:
		_more.visible = true
		chrome = _inspector.get_combined_minimum_size().y
		room = maxf(0.0, _root.size.y - PANEL_TOP - 12.0 - chrome)
	_inspector_scroll.custom_minimum_size.y = minf(content, room)
	_inspector.offset_bottom = PANEL_TOP + chrome + _inspector_scroll.custom_minimum_size.y


## The line keeps its place at the end of the list, so nothing jumps.
func _show_more() -> void:
	var bar := _inspector_scroll.get_v_scroll_bar()
	_more.modulate.a = 1.0 if bar.value + bar.page < bar.max_value - 1.0 else 0.0


func show_tab(id: StringName) -> void:
	if not _tabs.has(id):
		return
	_tab = id
	for key: StringName in _tabs:
		(_tabs[key][0] as Button).set_pressed_no_signal(key == id)
		(_tabs[key][1] as Control).visible = key == id
	_queue_fit()


func _heading(parent: Control, text: String) -> void:
	var label := Label.new()
	label.theme_type_variation = &"TrackedLabel"
	label.text = text.to_upper()
	parent.add_child(label)


func _menu(parent: Control, key: String, ids: Array, names: Dictionary) -> OptionButton:
	var menu := OptionButton.new()
	menu.theme_type_variation = &"PillButton"
	menu.focus_mode = Control.FOCUS_NONE
	for id: StringName in ids:
		menu.add_item(names.get(id, String(id)))
		menu.set_item_metadata(menu.item_count - 1, id)
	menu.item_selected.connect(func(index: int) -> void: _set_part(key, menu.get_item_metadata(index)))
	parent.add_child(menu)
	MenuFit.attach(menu)
	return menu


func _swatch_row(parent: Control, key: String, swatches: Array) -> Dictionary:
	var row := _flow(parent)
	row.alignment = FlowContainer.ALIGNMENT_BEGIN
	var buttons: Dictionary = {}
	for swatch: Dictionary in swatches:
		var id: StringName = swatch["id"]
		var tip := "Automatic" if id == &"" else String(id).trim_prefix("paint_").capitalize()
		var button := _swatch(swatch["color"], tip, func() -> void: _set_part(key, id))
		if id == &"":
			button.text = "A"
		row.add_child(button)
		buttons[id] = button
	return buttons


func _paint_color(snapshot: Dictionary, id: StringName) -> Color:
	for swatch: Dictionary in snapshot.get("paints", []):
		if swatch["id"] == id:
			return swatch["color"]
	return Color(0.9, 0.9, 0.88)


func _set_part(key: String, value: Variant) -> void:
	if _session != null and not _part.is_empty():
		_session.call("request_action", &"set_mass", {"key": key, "value": value})


func _step_floors(step: int) -> void:
	_set_part("floors", int(_part.get("floors", 1)) + step)


func _toggle_gable(face: int) -> void:
	var bits := maxi(0, int(_part.get("gables", -1)))
	bits ^= 1 << face
	_set_part("gables", bits if bits != 0 else -1)


func _show_part(state: Dictionary) -> void:
	_part = state.get("selected", {})
	_inspector.visible = not _part.is_empty() and not GARDEN_TOOLS.has(state.get("tool", &"")) \
		and not _garden.visible and not _climber.visible and not _decor_card.visible and not _detail_card.visible \
		and not bool(state.get("templates_open", false))
	_show_style(state)
	_picker.refresh(state)
	_show_manipulation(state)
	if _part.is_empty():
		return
	var tower: bool = _part.get("shape") == "tower"
	var floors := int(_part.get("floors", 1))
	var cut := ShapePanel.cut_of(state)
	var measured: Dictionary = _part if cut.is_empty() else cut
	_part_title.text = "%s  ·  %.1f × %.1f m" % [
		"Cut-out" if not cut.is_empty() else ("Tower" if tower else "Block"),
		float(measured.get("w", 0.0)), float(measured.get("d", 0.0))]
	_floors.text = "%d storey%s" % [floors, "" if floors == 1 else "s"]
	_choose(_window_menu, _part.get("windows"))
	_choose(_style_menu, _part.get("style"))
	_choose(_material_menu, _part.get("material"))
	_choose(_roof_menu, _part.get("roof"))
	_alternate.set_pressed_no_signal(_part.get("spacing") == "alternate")
	_alternate.visible = not tower
	var roof := str(_part.get("roof", ""))
	var pitched: bool = roof in ["gable", "hip", "mansard"]
	_pitch.visible = pitched and roof != "mansard"
	_pitch_label.visible = _pitch.visible
	_pitch_label.text = "Roof pitch %d°" % roundi(float(_part.get("pitch", 38.0)))
	_pitch.set_value_no_signal(float(_part.get("pitch", 38.0)))
	_gable_box.visible = not tower and roof in ["gable", "mansard"]
	var gables := int(_part.get("gables", -1))
	_gable_auto.set_pressed_no_signal(gables < 0)
	for i in _gable_buttons.size():
		_gable_buttons[i].set_pressed_no_signal(gables >= 0 and gables & (1 << i) != 0)
	for pair: Array in [[_paint_buttons, "paint"], [_trim_buttons, "trim"],
			[_accent_buttons, "accent"], [_roof_color_buttons, "roof_color"]]:
		for id: StringName in pair[0]:
			_style_swatch(pair[0][id], String(id) == str(_part.get(pair[1], "")))
	_queue_fit()


## One panel, moved to whichever card is up. In the part panel the window buttons
## and the links follow the chosen tab's own content.
func _show_openings(state: Dictionary) -> void:
	var card_box := _openings_card.get_child(0) as Control
	var home: Control = _inspector_pages if _inspector.visible else card_box
	for node: Control in [_openings, _openings.links_box]:
		if node.get_parent() != home:
			node.get_parent().remove_child(node)
			home.add_child(node)
	if home == _inspector_pages:
		home.move_child(_openings, -1)
		home.move_child(_openings.links_box, -1)
	_openings.refresh(state)
	_openings_card.visible = not _inspector.visible and not _attach.visible and (_openings.visible or _openings.links_box.visible) \
		and not GARDEN_TOOLS.has(state.get("tool", &"")) and not _garden.visible and not _climber.visible \
		and not _decor_card.visible and not _detail_card.visible and not bool(state.get("templates_open", false))
	if _openings_card.visible:
		_openings_card.reset_size()
	_queue_fit()


## The Shape page exists only for a session that can shape, and opens by itself
## the moment a cut-out is picked.
func _show_manipulation(state: Dictionary) -> void:
	var on := ShapePanel.offered(state)
	_shape.refresh(state)
	(_tabs[&"shape"][0] as Button).visible = on
	var cut := ShapePanel.cut_of(state)
	# The Shape page copies in a chosen direction, and a cut-out has its own storeys.
	_copy.visible = not on
	_storeys.visible = cut.is_empty()
	_delete.text = "Delete" if cut.is_empty() else "Fill in"
	_delete.tooltip_text = "Remove this part (Del)" if cut.is_empty() else "Build this cut-out up again (Del)"
	var id := int(cut.get("id", 0))
	if id != 0 and id != _cut_id:
		show_tab(&"shape")
	_cut_id = id
	if not on and _tab == &"shape":
		show_tab(&"roof")


func _choose(menu: OptionButton, id: Variant) -> void:
	for i in menu.item_count:
		if String(menu.get_item_metadata(i)) == str(id):
			menu.select(i)
			return


func _flow(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	parent.add_child(row)
	return row


func _swatch(color: Color, tip: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(26, 26)
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.set_meta("color", color)
	_style_swatch(button, false)
	button.pressed.connect(pressed)
	return button


func _style_swatch(button: Button, chosen: bool) -> void:
	# Four style boxes a button cost more than the whole step of a held drag (BM11.2).
	if button.has_meta("chosen") and button.get_meta("chosen") == chosen:
		return
	button.set_meta("chosen", chosen)
	var box := StyleBoxFlat.new()
	box.bg_color = button.get_meta("color")
	box.set_corner_radius_all(13)
	box.set_border_width_all(4 if chosen else 1)
	box.border_color = Tokens.INK_900 if chosen else Tokens.LINE_STRONG
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(state, box)


func _build_shelf() -> void:
	_shelf = PanelContainer.new()
	_shelf.theme_type_variation = &"CardPanel"
	_root.add_child(_shelf)
	_shelf.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shelf.offset_left = 150
	_shelf.offset_right = -150
	_shelf.offset_top = 80
	_shelf.offset_bottom = -60
	_shelf.visible = false
	var column := VBoxContainer.new()
	_shelf.add_child(column)
	var head := HBoxContainer.new()
	column.add_child(head)
	var title := Label.new()
	title.theme_type_variation = &"DisplayLabel"
	title.text = "Pick a starting point. Everything can be changed."
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("", "Close (Esc)", func() -> void: _send(&"toggle_templates"), "ti-x"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_shelf_list = VBoxContainer.new()
	_shelf_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_shelf_list)


func _fill_shelf() -> void:
	_unpainted = _unpainted.filter(func(row: Array) -> bool: return String(row[1]).begins_with("family:") or String(row[1]).begins_with("decor:"))
	for child in _shelf_list.get_children():
		_shelf_list.remove_child(child)
		child.queue_free()
	var groups: Dictionary = {}
	for design: Dictionary in _session.call("list_designs"):
		var group: String = design["group"]
		if not groups.has(group):
			groups[group] = []
		(groups[group] as Array).append(design)
	for group: String in groups:
		var heading := Label.new()
		heading.theme_type_variation = &"TrackedLabel"
		heading.text = group.to_upper()
		_shelf_list.add_child(heading)
		var grid := _flow(_shelf_list)
		grid.alignment = FlowContainer.ALIGNMENT_BEGIN
		for design: Dictionary in groups[group]:
			var id: StringName = design["id"]
			var floors: int = design["floors"]
			var button := _button("%s\n%d floor%s" % [design["name"], floors, "" if floors == 1 else "s"],
				"Open as blocks", func() -> void: _send(&"load_design", id))
			# A stand-in until the picture arrives; never tinted, or the picture would be.
			button.icon = Icons.get_icon(&"ti-building" if floors > 3 else &"ti-home")
			button.custom_minimum_size = Vector2(204, 196)
			button.clip_text = true
			button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			button.add_theme_constant_override("icon_max_width", PICTURE.x)
			if group == UNFINISHED_GROUP:
				var cell := VBoxContainer.new()
				cell.add_child(button)
				cell.add_child(_delete_button(id))
				grid.add_child(cell)
			else:
				grid.add_child(button)
			if _pictures.has(id):
				button.icon = _pictures[id]
			else:
				_unpainted.append([button, id])
	_paint_pictures()


## Unfinished work is gone for good once deleted, so it takes a second press.
func _delete_button(id: StringName) -> Button:
	var button := _button("Delete", "Delete this unfinished design", Callable(), "ti-trash")
	button.pressed.connect(func() -> void:
		if button.text == DELETE_CONFIRM:
			_send(&"discard_draft", id)
			_fill_shelf.call_deferred()
		else:
			button.text = DELETE_CONFIRM)
	button.mouse_exited.connect(func() -> void: button.text = "Delete")
	return button


# --- shelf pictures -----------------------------------------------------------


## One picture per frame, so the shelf opens at once and fills in.
func _paint_pictures() -> void:
	if _painting or DisplayServer.get_name() == "headless" or not _session.has_method("preview_mesh"):
		return
	_painting = true
	_build_picture_stage()
	while not _unpainted.is_empty() and _session != null and is_inside_tree():
		var row: Array = _unpainted.pop_front()
		if not is_instance_valid(row[0]):
			continue
		var id: StringName = row[1]
		if _pictures.has(id):
			(row[0] as Button).icon = _pictures[id]
			continue
		var item := String(id).begins_with("decor:")
		var mesh: ArrayMesh
		if item:
			mesh = Decor.mesh(StringName(String(id).trim_prefix("decor:")))
		elif String(id).begins_with("family:"):
			mesh = _session.call("family_mesh", StringName(String(id).trim_prefix("family:")))
		else:
			mesh = _session.call("preview_mesh", id)
		if mesh == null:
			continue
		_studio_model.mesh = mesh
		_studio_model.material_override = Decor.material(StringName(String(id).trim_prefix("decor:"))) if item else null
		var box := mesh.get_aabb()
		var centre := box.get_center()
		# A house shows its front from -Z, an item its own from +Z.
		var reach := box.size.length() * (1.6 if item else 1.45) + (0.15 if item else 1.0)
		var from := centre + Vector3(0.55, 0.5, 0.68 if item else -0.68).normalized() * reach
		_studio_camera.look_at_from_position(from, centre, Vector3.UP)
		_studio.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			break
		var texture := ImageTexture.create_from_image(_studio.get_texture().get_image())
		_pictures[id] = texture
		if is_instance_valid(row[0]):
			(row[0] as Button).icon = texture
	_painting = false


func _build_picture_stage() -> void:
	if _studio != null:
		return
	_studio = SubViewport.new()
	_studio.size = PICTURE
	_studio.own_world_3d = true
	_studio.transparent_bg = true
	_studio.msaa_3d = Viewport.MSAA_4X
	add_child(_studio)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0, 0, 0, 0)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.66, 0.72, 0.84)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	_studio.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.94, 0.83)
	sun.rotation_degrees = Vector3(-46.0, 148.0, 0.0)
	_studio.add_child(sun)
	_studio_model = MeshInstance3D.new()
	_studio.add_child(_studio_model)
	_studio_camera = Camera3D.new()
	_studio_camera.fov = 34.0
	_studio.add_child(_studio_camera)


# --- state --------------------------------------------------------------------


func _refresh() -> void:
	if _session == null or _root == null:
		return
	var state: Dictionary = _session.call("get_snapshot")
	_state = state
	var tool: StringName = state.get("tool", &"select")
	if not _name_edit.has_focus():
		_name_edit.text = str(state.get("name", ""))
	var site: Dictionary = state.get("site_status", {})
	_show_scope(state, site)
	_show_draft(state)
	if not site.is_empty():
		var kind: StringName = Feedback.site_kind(site.get("status", &"ok"))
		Feedback.show_line(_site, kind, str(site.get("text", "")), false)
	else:
		_site.visible = false
	_show_cost()
	var recovery: Dictionary = state.get("recovery", {})
	if recovery.get("state", &"none") != &"none":
		Feedback.show_line(_recovery,
			Feedback.WARNING if recovery["state"] == &"stale" else Feedback.SUCCESS,
			str(recovery.get("text", "")), false)
	else:
		_recovery.visible = false
	_hint.text = str(state.get("hint", ""))
	_show_info()
	_undo.disabled = not bool(state.get("can_undo", false))
	_redo.disabled = not bool(state.get("can_redo", false))
	var label := str(state.get("primary_label", "Build it"))
	_primary.visible = not label.is_empty()
	_primary.text = label
	_primary.disabled = not bool(state.get("can_build", false))
	var reason := str(state.get("build_reason", "")) if _primary.visible and _primary.disabled else ""
	_primary.tooltip_text = "Enter" if reason.is_empty() else reason
	# The lot preflight already says why when it is the site that blocks.
	Feedback.show_line(_reason, Feedback.INFO, "" if reason == str(site.get("text", "")) else reason)
	_fine_tune.visible = bool(state.get("can_fine_tune", false)) and state.get("source_kind") == &"authored"
	for id: StringName in _tool_buttons:
		(_tool_buttons[id] as Button).set_pressed_no_signal(id == tool)
	var cutter := _tool_buttons[&"cut"] as Button
	if cutter.visible != state.has("cuts"):
		cutter.visible = state.has("cuts")
		_fit_rail.call_deferred()
	_placing.refresh(state)
	for id: StringName in _decor_buttons:
		(_decor_buttons[id] as Button).set_pressed_no_signal(id == state.get("decor"))
	_decor_row.visible = tool == &"garden"
	_show_decor(state)
	_decor_button.set_pressed_no_signal(_decor_card.visible or _detail_card.visible)
	if _decor_button.button_pressed and tool == &"select":
		(_tool_buttons[&"select"] as Button).set_pressed_no_signal(false)
	_show_garden(state)
	_show_part(state)
	_show_attachment(state)
	_show_openings(state)
	_wall_paints.visible = tool == &"paint"
	_more_button.set_pressed_no_signal(_more_panel.visible)
	# Details of the selected part are there when asked for.
	if not _more_panel.visible:
		_inspector.visible = false
		_openings_card_hide()
	# The status line takes the inspector's room when nothing is selected.
	_status_panel.offset_right = -(PANEL_WIDTH + 36) if _inspector.visible or _attach.visible or _openings_card.visible \
		or _garden.visible or _climber.visible or _decor_card.visible or _detail_card.visible else -12.0
	var open := bool(state.get("templates_open", false))
	if open and not _shelf.visible:
		_fill_shelf()
	_shelf.visible = open
	_note_selection(state)
	_settle_lines()


func _openings_card_hide() -> void:
	if _openings_card != null:
		_openings_card.visible = false


## The top bar's price. A held drag changes nothing yet, so it adds the drag's
## own shell price to the last quote and says it is about that much.
func _show_cost() -> void:
	var site: Dictionary = _state.get("site_status", {})
	var applied: StringName = _state.get("applied_state", &"new")
	# What building here will actually charge, grading and all.
	var charge := int(_state.get("cost_cents", 0) if site.is_empty() else site.get("charge_cents", 0))
	# An item being placed carries its own price, not the building's.
	var dragged: bool = bool(_gesture.get("held", false)) and _gesture.has("cost_cents") \
		and _gesture.get("kind", &"") != &"detail"
	var changing := dragged and int(_gesture.get("cost_delta_cents", 0)) != 0
	var about := ""
	if changing:
		if site.is_empty():
			charge = int(_gesture["cost_cents"])
		else:
			charge = maxi(0, charge + int(_gesture.get("cost_delta_cents", 0)))
			about = "about "
	var pending: bool = changing or applied == &"changed" or (applied == &"new" and not site.is_empty())
	_cost_caption.text = "PENDING COST" if pending else ("COST" if not site.is_empty() else "VALUE")
	_cost.text = about + HudFormat.format_money_whole(charge)
	# A standing building with nothing changed has no price to show.
	(_cost.get_parent() as Control).visible = site.is_empty() or applied != &"same" or changing


func _show_scope(state: Dictionary, site: Dictionary) -> void:
	var text := "New building"
	if state.get("mode") == &"edit":
		text = "Editing a standing building"
		if state.get("applied_state") == &"changed":
			text += ", not applied"
	elif not site.is_empty():
		text = "New building on a lot"
	elif str(state.get("primary_label", "Build it")).is_empty():
		text = "Design for My designs"
	match state.get("saved_state", &""):
		&"saved":
			text += " · in My designs"
		&"changed":
			text += " · My designs is older"
	_scope.text = text


## Work that equals what stands (or what the session opened with) has nothing to
## save or discard, so neither is mentioned.
func _show_draft(state: Dictionary) -> void:
	var unfinished := not bool(state.get("at_baseline", not bool(state.get("dirty", true))))
	var spec: Array = DRAFT_STATES.get(state.get("draft_state", &"none"), [Feedback.INFO, ""])
	if not unfinished:
		spec = [Feedback.INFO, ""]
	Feedback.show_line(_draft, spec[0], spec[1])
	# Words and icon are enough here; the top bar has no room for a prefix.
	(_draft.get_node("Text") as Label).text = spec[1]
	_discard.visible = unfinished and bool(state.get("can_discard", false))
