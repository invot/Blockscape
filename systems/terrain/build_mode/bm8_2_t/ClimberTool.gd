class_name ClimberTool
extends ToolBase
## Climbing plants on the fences and garden walls of the district (BM8.2). Plants on a
## building are edited in the builder; a click on one opens it.
##
##   Plant    click a fence: the root goes to its foot, the settings are those shown.
##   Change   click a plant, then change its settings.
##   Prune    drag over a plant. Regrow brings pruned places back. Remove takes it away.

enum { PLANT, CHANGE, PRUNE, REGROW, REMOVE }

const TOOL_ID := &"climber"
const MODES: Array[String] = ["Plant", "Change", "Prune", "Regrow", "Remove"]
const PICK := "climber_pick:"
const PROP_PICK := "prop_pick:"
const ACTIONS := {&"climber_plant": PLANT, &"climber_change": CHANGE, &"climber_prune": PRUNE,
	&"climber_regrow": REGROW, &"climber_remove": REMOVE}
const LOOKS: Array[StringName] = [&"coverage", &"maturity", &"density"]
const LABELS := {&"coverage": "Coverage", &"maturity": "Maturity", &"density": "Density"}
const NO_FENCE := "Click a fence or a garden wall."
const NO_PLANT := "Click a climbing plant on a fence."
## A slider that rests this long is one step.
const SETTLE_S := 0.45
const Library := preload("res://assets/build-mode/climbers/climber_library.gd")

var store: ClimberStore = null
var view: ClimberView = null
var mode := PLANT
var species := &"ivy"
var look := {}
var radius := 0.35

var _held := {} ## the plant being pruned: the row as it would be
var _chosen: StringName = &""
var _wish := {} ## the chosen plant with changes that are not stored yet
var _rest := 0.0
var _ghost_key := ""


func _init() -> void:
	tool_id = TOOL_ID
	display_name = "Climbers"
	icon_name = &"ti-tree"
	set_process(false)


func setup(p_store: ClimberStore, p_view: ClimberView) -> void:
	store = p_store
	view = p_view


func _enter_tree() -> void:
	if not EventBus.action_requested.is_connected(_on_action):
		EventBus.action_requested.connect(_on_action)


func _exit_tree() -> void:
	if EventBus.action_requested.is_connected(_on_action):
		EventBus.action_requested.disconnect(_on_action)


func _on_action(action: StringName, _target: Object) -> void:
	var text := String(action).trim_prefix(PROP_PICK)
	if text.begins_with(PICK) and Library.has(StringName(text.trim_prefix(PICK))):
		set_option(&"mode", PLANT)
		set_option(&"species", StringName(text.trim_prefix(PICK)))
	elif ACTIONS.has(StringName(text)):
		set_option(&"mode", ACTIONS[StringName(text)])
	else:
		return
	if not ToolService.activate_tool(self) or ToolService.get_active_tool() == self:
		EventBus.tool_options_changed.emit()


# --- ToolBase ------------------------------------------------------------------------


func activate() -> void:
	_drop()


func deactivate() -> void:
	_settle()
	_drop()


func cancel() -> void:
	_wish = {}
	set_process(false)
	if _chosen != &"":
		view.preview(_chosen, {})
	_drop()


func is_armed() -> bool:
	return not _held.is_empty()


func get_option_specs() -> Array[ToolOption]:
	var out: Array[ToolOption] = [_option(&"mode", "Mode", ToolOption.Kind.SELECT, MODES[mode], PackedStringArray(MODES))]
	if mode in [PRUNE, REGROW]:
		var size := _option(&"radius", "Brush size", ToolOption.Kind.SLIDER, radius)
		size.min_value = 0.15
		size.max_value = 1.5
		size.step = 0.05
		size.unit = "m"
		out.append(size)
		return out
	if mode == REMOVE or (mode == CHANGE and _chosen == &""):
		return out
	var kinds := Library.ids()
	out.append(_option(&"species", "Plant", ToolOption.Kind.SELECT, _label(_shown_species()),
		PackedStringArray(kinds.map(func(id: StringName) -> String: return _label(id)))))
	var colours := Library.colours(_shown_species())
	if colours.size() > 1:
		var picked: String = colours[0]["label"]
		for row: Dictionary in colours:
			if str(row["id"]) == str(_value(&"bloom")):
				picked = row["label"]
		out.append(_option(&"bloom", "Colour", ToolOption.Kind.SELECT, picked,
			PackedStringArray(colours.map(func(row: Dictionary) -> String: return row["label"]))))
	for key in LOOKS:
		var rule: Dictionary = ClimberRules.SETTINGS[String(key)]
		var slider := _option(key, LABELS[key], ToolOption.Kind.SLIDER, _value(key))
		slider.min_value = rule["min"]
		slider.max_value = rule["max"]
		slider.step = rule["step"]
		out.append(slider)
	return out


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"mode":
			var next := clampi(int(value), 0, MODES.size() - 1) if value is int or value is float else maxi(MODES.find(str(value)), 0)
			if next != mode:
				_settle()
				_drop()
				mode = next
		&"radius":
			radius = clampf(float(value), 0.15, 1.5)
		&"species":
			var next := StringName(str(value))
			for known: StringName in Library.ids():
				if _label(known) == str(value):
					next = known
			if Library.has(next):
				_set_look({"species": String(next)})
		&"bloom":
			var next := str(value)
			for row: Dictionary in Library.colours(_shown_species()):
				if row["label"] == next:
					next = str(row["id"])
			_set_look({"bloom": next})
		_:
			if id in LOOKS:
				_set_look({String(id): value})


func get_cost_preview() -> Dictionary:
	var out := {"items": [], "total_cents": 0, "affordable": true, "valid": true, "reason": ""}
	if mode == PLANT:
		out["items"] = [{"label": _label(species), "cents": -ClimberRules.ROOT_CENTS}]
		out["total_cents"] = -ClimberRules.ROOT_CENTS
		out["affordable"] = EconomyManager.can_afford(ClimberRules.ROOT_CENTS)
	else:
		out["items"] = [{"label": NO_PLANT if mode != CHANGE or _chosen == &"" else "Changes cost nothing", "cents": 0}]
	return out


# --- settings ------------------------------------------------------------------------


func _shown_species() -> StringName:
	return StringName(str(_chosen_row()["species"])) if mode == CHANGE and _chosen != &"" else species


func _chosen_row() -> Dictionary:
	return _wish if not _wish.is_empty() else store.get_plant(_chosen)


func _value(key: StringName) -> Variant:
	var row := _chosen_row() if mode == CHANGE and _chosen != &"" else {"look": look}
	return ClimberRules.value_of(row, String(key))


func _set_look(values: Dictionary) -> void:
	if mode == CHANGE and _chosen != &"" and store.has_plant(_chosen):
		var next := ClimberRules.with_values(_chosen_row(), values)
		if next == _chosen_row():
			return
		_wish = next
		_rest = 0.0
		view.preview(_chosen, _wish)
		set_process(true)
		return
	var row := ClimberRules.with_values({"species": String(species), "look": look}, values)
	species = StringName(str(row["species"]))
	look = row["look"]
	_ghost_key = ""


func _process(delta: float) -> void:
	_rest += delta
	if _rest >= SETTLE_S:
		_settle()


## Store what the sliders were set to: one step for one rest.
func _settle() -> void:
	set_process(false)
	if _wish.is_empty():
		return
	var row := _wish
	_wish = {}
	if not store.has_plant(_chosen) or not _run(store.change(row, "Change climber")):
		view.preview(_chosen, {})


# --- pointer -------------------------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	var pointer := event as InputEventMouse
	var button := event as InputEventMouseButton
	if pointer == null or not is_instance_valid(store) or not is_instance_valid(view) or (button != null and button.button_index != MOUSE_BUTTON_LEFT):
		return false
	if button != null and not button.pressed:
		if _held.is_empty():
			return false
		var row := _held
		_held = {}
		if _run(store.change(row, "Prune climber" if mode == PRUNE else "Regrow climber")):
			_report(&"prune" if mode == PRUNE else &"plant", ground_hit, 0.3)
		else:
			view.preview(StringName(str(row["id"])), {})
		return true
	var on := _under(ground_hit)
	if button == null:
		if not _held.is_empty():
			_brush(on)
			return true
		if mode == PLANT:
			_show_ghost(on)
		return false
	_settle()
	if on.is_empty():
		_missed(ground_hit)
		return true
	match mode:
		PLANT:
			_plant(on)
		CHANGE:
			var found := _plant_at(on)
			_chosen = found.get("id", &"")
			if _chosen == &"":
				_say(NO_PLANT)
			EventBus.tool_options_changed.emit()
		REMOVE:
			var found := _plant_at(on)
			if found.is_empty():
				_say(NO_PLANT)
			else:
				if _run(store.remove(found["id"])):
					_report(&"remove", {"position": _spot(on, (on["uv"] as Vector2).y)}, 0.4)
		_:
			var found := _plant_at(on)
			if found.is_empty():
				_say(NO_PLANT)
			else:
				_held = store.get_plant(found["id"])
				_brush(on)
	return true


func _brush(on: Dictionary) -> void:
	if on.is_empty():
		return
	var id := StringName(str(_held["id"]))
	var found := view.plant_at(view.bed_of(id), on["key"], on["uv"], 0.0, id)
	if found.is_empty():
		return
	var next := ClimberRules.pruned(_held, found["at"], radius) if mode == PRUNE else ClimberRules.regrown(_held, found["at"], radius)
	if next != _held:
		_held = next
		view.preview(id, _held)


func _plant(on: Dictionary) -> void:
	var reason := _refusal(on["surface"])
	if not reason.is_empty():
		_say(reason)
		return
	_clear_ghost()
	if _run(store.plant(String(species), ClimberRules.host_on(on["surface"], (on["uv"] as Vector2).x), look)):
		var root: Vector3 = _spot(on, 0.0)
		_report(&"plant", {"position": root}, 0.4)


func _refusal(surface: Dictionary) -> String:
	if bool(Library.info(species)["needs_support"]) and bool(surface["cling"]):
		return "%s can't hold on to a bare wall. Plant it on an open fence, or choose English ivy." % _label(species)
	return ""


func _missed(ground_hit: Dictionary) -> void:
	var buildings := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var at: Vector3 = ground_hit.get("position", Vector3.INF)
	var home := buildings.query_at(Vector2(at.x, at.z)) if buildings != null and at.is_finite() else null
	if home != null and mode == PLANT:
		EventBus.action_requested.emit(&"edit_shell", home)
		return
	_say(NO_FENCE if mode == PLANT else NO_PLANT)


## The fence surface under the pointer: {key, surface, uv} or {}. Seen from straight above a
## fence is a hair line, so the nearest one counts there.
func _under(ground_hit: Dictionary) -> Dictionary:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var at: Vector3 = ground_hit.get("position", Vector3.INF)
	if not at.is_finite():
		return {}
	var from := at + Vector3.UP * 50.0
	var run := Vector3.DOWN
	if camera != null and ground_hit.get("screen") is Vector2:
		from = camera.project_ray_origin(ground_hit["screen"])
		run = camera.project_ray_normal(ground_hit["screen"])
	# The ray passes over a fence of up to 3 m before it reaches the ground.
	var reach := 3.0 / maxf(-run.y, 0.1) * Vector2(run.x, run.z).length() + 1.0
	var flat := Vector2(at.x, at.z)
	var surfaces := store.surfaces_near(Rect2(flat, Vector2.ZERO).expand(flat - Vector2(run.x, run.z).normalized() * reach).grow(1.0))
	var hit := ClimberRules.hit(surfaces, from, run)
	if not hit.is_empty():
		return hit
	var best := {}
	var nearest := 0.5
	for surface in surfaces:
		for panel: Dictionary in ClimberRules.panels_of(surface):
			var frame: Transform3D = panel["frame"]
			var rect: Rect2 = panel["rect"]
			if run.dot(frame.basis.z) > 0.0:
				continue
			var along := Vector2(frame.basis.x.x, frame.basis.x.z)
			var u := clampf((flat - Vector2(frame.origin.x, frame.origin.z)).dot(along) / along.length_squared(), rect.position.x, rect.end.x)
			var foot := frame * Vector3(u, 0.0, 0.0)
			var away := Vector2(foot.x, foot.z).distance_to(flat)
			if away < nearest - 0.0001:
				nearest = away
				best = {"key": surface["key"], "surface": surface, "uv": Vector2(u, rect.size.y * 0.5)}
	return best


func _plant_at(on: Dictionary) -> Dictionary:
	for row in store.get_plants():
		var bed := view.bed_of(StringName(str(row["id"])))
		if bed != null:
			var found := view.plant_at(bed, on["key"], on["uv"])
			if not found.is_empty():
				return {"id": StringName(str(found["id"])), "at": found["at"]}
	return {}


# --- the plant that a click would set ----------------------------------------------------


func _show_ghost(on: Dictionary) -> void:
	if on.is_empty() or not _refusal(on["surface"]).is_empty():
		_clear_ghost()
		return
	var u := snappedf((on["uv"] as Vector2).x, 0.1)
	var key := "%s %.1f" % [on["key"], u]
	if key == _ghost_key:
		return
	_ghost_key = key
	var bed := view.get_node_or_null(^"Ghost") as Node3D
	if bed == null:
		bed = Node3D.new()
		bed.name = "Ghost"
		view.add_child(bed)
	view.dress(bed, [ClimberRules.make("ghost", String(species), ClimberRules.host_on(on["surface"], u), 1, look)], [on["surface"]])


func _clear_ghost() -> void:
	_ghost_key = ""
	var bed := view.get_node_or_null(^"Ghost") if is_instance_valid(view) else null
	if bed != null:
		view.remove_child(bed)
		bed.queue_free()


func _drop() -> void:
	if not _held.is_empty():
		view.preview(StringName(str(_held["id"])), {})
	_held = {}
	_chosen = &""
	_clear_ghost()


## The place on a surface, that far above its foot.
static func _spot(on: Dictionary, up: float) -> Vector3:
	var surface: Dictionary = on["surface"]
	return (surface["origin"] as Vector3) + (surface["along"] as Vector3) * (on["uv"] as Vector2).x + (surface["up"] as Vector3) * up


## For dust and sound (BM10.5.interface.md, 4).
func _report(verb: StringName, hit: Dictionary, strength: float) -> void:
	var at: Vector3 = hit.get("position", Vector3.INF)
	if at.is_finite():
		GroundEvents.post(verb, &"accepted", &"climber", at, strength, &"terrain", {"reach_m": 0.25})


func _run(command: ClimberCommand) -> bool:
	return command != null and CommandStack.commit(command)


func _say(text: String) -> void:
	EventBus.notice_posted.emit({"text": text, "severity": 1})


static func _label(id: StringName) -> String:
	return str(Library.info(id).get("label", id))


static func _option(id: StringName, label: String, kind: ToolOption.Kind, value: Variant, options := PackedStringArray()) -> ToolOption:
	var out := ToolOption.new()
	out.id = id
	out.label = label
	out.kind = kind
	out.value = value
	out.options = options
	return out
