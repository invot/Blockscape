extends VBoxContainer
## On a selected trellis's card: what to plant on it, one button per species.

var make_button: Callable
var request: Callable
var buttons: Dictionary = {}
var _flow: HFlowContainer = null
var _signature := ""
## The plants there were when a button was pressed; the new one is then selected.
var _before: Array = []
var _planting := false
var _ids: Array = []


func build() -> void:
	name = "TrellisPlanting"
	visible = false
	add_theme_constant_override("separation", 4)
	var heading := Label.new()
	heading.theme_type_variation = &"TrackedLabel"
	heading.text = "PLANT ON IT"
	add_child(heading)
	_flow = HFlowContainer.new()
	_flow.add_theme_constant_override("h_separation", 4)
	_flow.add_theme_constant_override("v_separation", 4)
	add_child(_flow)


func refresh(state: Dictionary) -> void:
	_ids = (state.get("climbers", []) as Array).map(func(row: Dictionary) -> int: return int(row["id"]))
	if _planting:
		for id: int in _ids:
			if not id in _before:
				_planting = false
				_select.call_deferred(id)
	var trellis := str((state.get("attachment", {}) as Dictionary).get("type", "")) == "trellis"
	var species: Array = state.get("climber_species", [])
	visible = trellis and not species.is_empty()
	if str(species) == _signature:
		return
	_signature = str(species)
	for child in _flow.get_children():
		_flow.remove_child(child)
		child.queue_free()
	buttons.clear()
	for row: Dictionary in species:
		var id := str(row["id"])
		var button: Button = make_button.call(str(row.get("label", id.capitalize())), "Plant it here",
			func() -> void: plant(id), "")
		button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		button.name = id
		_flow.add_child(button)
		buttons[id] = button


## Adding keeps the trellis selected, so the card asks for the new plant itself.
func plant(species: String) -> void:
	_before = _ids.duplicate()
	_planting = true
	request.call(&"add_climber", {"species": species})
	_forget.call_deferred()


func _forget() -> void:
	_planting = false


func _select(id: int) -> void:
	request.call(&"select_climber", {"value": id})
