extends CanvasLayer
## While a path is being drawn: a tag at every door and gate a release would add,
## move or take away (BM6.4). Reads the pending plan and changes nothing.

const Text := preload("res://ui/build_mode/bm6_4_h/link_text.gd")
const Feedback := preload("res://ui/build_mode/bm1_4_h/build_feedback.gd")
const SERVICE_KEY := &"link_preview"
## Tags closer than this on screen are stacked.
const STACK_PX := 30.0

var _root: Control = null
## [{point, text, kind, node}]
var _tags: Array[Dictionary] = []
var _last: Dictionary = {}
var _shown := ""


func _init() -> void:
	name = "LinkPreview"
	layer = 5
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)


func _ready() -> void:
	_root.theme = ThemeBuilder.build()


## The path tool works the preview out once per plan, so asking is cheap.
func _process(_delta: float) -> void:
	var tool: Object = ToolService.get_active_tool()
	var links: Dictionary = {}
	if tool != null and tool.has_method(&"get_link_preview"):
		links = tool.call(&"get_link_preview")
	if not is_same(links, _last):
		_last = links
		show_links(links)
	_place()


## `links` is LinkedEdit.preview()'s answer: {rows, issues, ...}.
func show_links(links: Dictionary) -> void:
	var wanted: Array[Dictionary] = []
	var seen: Dictionary = {}
	for row: Dictionary in links.get("rows", []):
		var text := Text.preview_tag(row)
		var point: Variant = row.get("position")
		if text.is_empty() or not point is Vector3:
			continue
		var key := "%s|%s" % [text, (point as Vector3).snapped(Vector3.ONE * 0.1)]
		if not seen.has(key):
			seen[key] = true
			wanted.append({"point": point, "text": text, "kind": Feedback.INFO})
	for issue: Dictionary in links.get("issues", []):
		var point: Variant = issue.get("focus")
		if not point is Vector3:
			continue
		var blocking := StringName(issue.get("severity", &"")) == LinkRules.BLOCKING
		# The tool says a refusal in full beside the pointer; here only where.
		wanted.append({"point": point, "text": "here" if blocking else str(issue.get("text", "")),
			"kind": Feedback.FAILURE if blocking else Feedback.WARNING})
	var signature := str(wanted)
	if signature == _shown:
		return
	_shown = signature
	for tag in _tags:
		_root.remove_child(tag["node"])
		(tag["node"] as Node).queue_free()
	_tags.clear()
	for tag in wanted:
		var panel := PanelContainer.new()
		panel.theme_type_variation = &"CardPanel"
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var line := Feedback.line(panel)
		Feedback.show_line(line, tag["kind"], str(tag["text"]).strip_edges())
		(line.get_node("Text") as Label).add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		_root.add_child(panel)
		tag["node"] = panel
		_tags.append(tag)
	if not _tags.is_empty():
		set_process(true)


func get_tag_texts() -> Array[String]:
	var out: Array[String] = []
	for tag in _tags:
		out.append(((tag["node"] as Node).get_child(0).get_node("Text") as Label).text)
	return out


func _place() -> void:
	var taken: Array[Rect2] = []
	# Lowest on screen first, so a tag that has to move goes up and keeps the order.
	var order := _tags.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _screen(a["point"]).y > _screen(b["point"]).y)
	for tag: Dictionary in order:
		var panel := tag["node"] as PanelContainer
		var at := _screen(tag["point"])
		panel.visible = at != Vector2.INF
		if not panel.visible:
			continue
		var size := panel.get_combined_minimum_size()
		var rect := Rect2(at - Vector2(size.x * 0.5, size.y + 18.0), size)
		for other in taken:
			if rect.intersects(other):
				rect.position.y = other.position.y - size.y - 4.0
		taken.append(rect)
		panel.position = rect.position
		panel.size = size


## The world lives in a viewport of its own size.
func _screen(point: Vector3) -> Vector2:
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs) or refs.camera == null or refs.camera.is_position_behind(point):
		return Vector2.INF
	var at := refs.camera.unproject_position(point)
	var world := refs.world_viewport
	if world == null or world.size.x <= 0 or _root.size.x <= 0.0:
		return at
	return at * _root.size / Vector2(world.size)
