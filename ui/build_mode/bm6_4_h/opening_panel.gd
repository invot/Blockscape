extends VBoxContainer
## The builder's entrances and window sets (BM6.4): what the draft's paths made,
## and what can be done with the selected wall bay. It only reads the snapshot.

const Text := preload("res://ui/build_mode/bm6_4_h/link_text.gd")
const SHOW_DISTANCE := 14.0
const LinkList := preload("res://ui/build_mode/bm6_4_h/link_list.gd")
## BM6.1's `opening.can` keys, in the order offered.
const WINDOW_ACTIONS := [
	[&"join_2", "Join 2 windows", &"join_windows", {"count": 2}],
	[&"join_3", "Join 3 windows", &"join_windows", {"count": 3}],
	[&"split", "Split windows", &"split_windows", {}],
	[&"lower", "Lower to a door", &"lower_opening", {}],
	[&"raise", "Back to a window", &"raise_opening", {}],
	[&"dormer", "Add dormer", &"add_dormer", {}],
	[&"undormer", "Remove dormer", &"remove_dormer", {}],
]
const LINKS_SHOWN := 2

## `request.call(action, payload)`.
var request: Callable
## The links sit in their own box, so the host can put them below the tab's content.
var links_box: VBoxContainer = null
var list: LinkList = null
var about: Label = null ## the window set the buttons act on
var actions: HFlowContainer = null
var _why: Label = null
var _more: Label = null
var _signature := ""


func _init() -> void:
	name = "OpeningPanel"
	add_theme_constant_override("separation", 6)
	about = _note(self)
	actions = HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 4)
	add_child(actions)
	_why = _note(self)
	links_box = VBoxContainer.new()
	links_box.name = "OpeningLinks"
	list = LinkList.new()
	list.can_show = false # Set on each refresh, once a builder drives the view.
	list.framer = show_in_builder
	list.chosen.connect(func(row: Dictionary, verb: StringName, value: Variant) -> void:
		request.call(&"link", {"link_id": int(row.get("id", 0)), "verb": verb, "value": value}))
	links_box.add_child(list)
	_more = _note(links_box)
	visible = false


func refresh(state: Dictionary) -> void:
	list.can_show = _builder_view() != null # BM10.4: "Show" in the builder.
	var opening: Dictionary = state.get("opening", {})
	_show_actions(opening.get("can", {}))
	var rows: Array = state.get("links", [])
	var picked := int(opening.get("link_id", 0))
	var shown: Array = []
	if picked != 0:
		shown = rows.filter(func(row: Dictionary) -> bool: return int(row.get("id", 0)) == picked)
	if shown.is_empty():
		var urgent := rows.filter(_needs_player)
		shown = urgent + rows.filter(func(row: Dictionary) -> bool: return not _needs_player(row))
	list.show_rows(shown.slice(0, LINKS_SHOWN))
	# The builder binds its HUD before it takes the view, so look again after.
	if not list.can_show:
		_offer_show.call_deferred(shown.slice(0, LINKS_SHOWN))
	var left := shown.size() - LINKS_SHOWN
	_more.visible = left > 0
	_more.text = "%d more: click that wall to see it" % left
	_name_window(state, opening)
	visible = actions.visible or _why.visible
	about.visible = about.visible and visible
	links_box.visible = list.visible


func _offer_show(rows: Array) -> void:
	if list.can_show or _builder_view() == null:
		return
	list.can_show = true
	list.show_rows(rows)


## "Front, floor 1: 3 windows joined": what the buttons act on. A linked opening
## is named by its own line.
func _name_window(state: Dictionary, opening: Dictionary) -> void:
	var size := int(opening.get("set", 0))
	about.visible = size > 0 and int(opening.get("link_id", 0)) == 0
	var place := str((state.get("surface", {}) as Dictionary).get("label", ""))
	var what := "%d windows joined" % size if size > 1 else "one window"
	about.text = what if place.is_empty() else "%s: %s" % [place, what]


func _needs_player(row: Dictionary) -> bool:
	return str(row.get("state", "")) == LinkRules.OFFER or not (row.get("issue", {}) as Dictionary).is_empty()


## An empty reason means on offer. Only the missing way out is worth explaining.
func _show_actions(can: Dictionary) -> void:
	var signature := str(can)
	if signature == _signature:
		return
	_signature = signature
	for child in actions.get_children():
		actions.remove_child(child)
		child.queue_free()
	var why := ""
	for spec: Array in WINDOW_ACTIONS:
		if not can.has(spec[0]):
			continue
		var reason := str(can[spec[0]])
		if not reason.is_empty() and not (spec[0] == &"lower" and reason.contains("step out")) \
				and not (spec[0] == &"dormer" and reason.contains("style")):
			continue
		var button := Button.new()
		button.name = String(spec[0])
		button.text = spec[1]
		button.theme_type_variation = &"PillButton"
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		button.disabled = not reason.is_empty()
		button.tooltip_text = reason
		if not reason.is_empty():
			why = reason
		var action: StringName = spec[2]
		var payload: Dictionary = spec[3]
		button.pressed.connect(func() -> void: request.call(action, payload.duplicate()))
		actions.add_child(button)
	actions.visible = actions.get_child_count() > 0
	_why.visible = not why.is_empty()
	_why.text = why


func _note(parent: Control) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"NumericLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = LinkList.WIDTH
	label.visible = false
	parent.add_child(label)
	return label


## Turn the builder's camera to a place, through the view it gives the presentation
## service (CR-105). False when the builder is not the one driving.
func show_in_builder(point: Vector3) -> bool:
	var host := _builder_view()
	if host == null:
		return false
	var state: Dictionary = host.call(&"view_state")
	state["target"] = point
	state["distance"] = minf(float(state["distance"]), SHOW_DISTANCE)
	host.call(&"show_view_state", state)
	return true


static func _builder_view() -> Node:
	var stage := ServiceLocator.get_service(&"presentation") as PresentationService
	var host: Node = stage.get_host() if stage != null else null
	# The district's camera is described by its elevation, the builder's by a distance.
	return host if host != null and (host.call(&"view_state") as Dictionary).has("distance") else null
