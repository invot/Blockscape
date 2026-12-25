class_name BuilderPathChoices
extends RefCounted
## The one list of path choices (BM5.4), shown the same way by the Build drawer, the
## Terrain drawer and the block builder. Surfaces, order, names, widths and prices
## come from PathSurfaces; how they look from the materials of BM5.3; what a pick
## does from the path tool of BM5.1, reached only through EventBus and ToolService.

const Finishes := preload("res://assets/build-mode/paths/path_finishes.gd")

const PICK_PREFIX := "path_pick:"
const EDIT := &"path_edit"
const REPLACE := &"path_replace"
const ERASE := &"path_erase"
## [action, tile id, label, icon, what it does]
const MODES := [
	[EDIT, &"path:edit", "Edit points", "ti-vector-bezier-2",
		"Click a path, then drag its points or width knobs. Each change is paid and undone on its own."],
	[REPLACE, &"path:replace", "Replace", "ti-rotate",
		"Choose a surface first, then click a path to resurface all of it. You pay only what it costs more."],
	[ERASE, &"path:erase", "Erase", "ti-eraser",
		"Click to remove one piece of path. Buildings, trees and streets stay. Free, no refund, Ctrl+Z restores."],
]
const COMMIT_NOTE := "Drag or click points to draw.\nPaid when you release; Ctrl+Z undoes."
const NO_PATHS := "Draw a path first: there is none to change yet."
const NO_TOOL := "Paths are not available in this district."
const DRAFT_KEPT := "Your design is kept as a draft. The path is built and paid when you release."
const DRAFT_NOTICE := "Your design is kept as a draft."
const THUMB := 56

static var _swatches: Dictionary = {}
static var _draft_said := false
## True while the builder closes to hand over to a tool: the notice below already
## says the design is kept, so the builder's own "not applied" one stays quiet.
static var leaving_for_tool := false


static func is_path_action(action: StringName) -> bool:
	return String(action).begins_with(PICK_PREFIX) or action in [EDIT, REPLACE, ERASE]


## The surface a tile or action names, or &"" for the three modes.
static func surface_of(id: StringName) -> StringName:
	var text := String(id)
	for prefix: String in [PICK_PREFIX, "path:"]:
		if text.begins_with(prefix):
			var surface := StringName(text.trim_prefix(prefix))
			return surface if PathSurfaces.has(surface) else &""
	return &""


static func price_text(surface: StringName) -> String:
	return "%s per m²" % HudFormat.format_money(int(PathSurfaces.row(surface).get("cents_per_m2", 0)))


static func surface_tip(surface: StringName) -> String:
	return "%s · %s · %.1f m wide. Drag to draw; paid when you release, Ctrl+Z undoes, Esc drops it." % [
		PathSurfaces.label(surface), price_text(surface), float(PathSurfaces.row(surface)["width_m"])]


## Every choice: {"id", "label", "icon", "action", "description", "surface"}. `has_paths`
## false gives the three modes a "blocked" reason.
static func choices(has_paths: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for surface: StringName in PathSurfaces.IDS:
		out.append({"id": StringName("path:" + String(surface)), "label": PathSurfaces.label(surface),
			"icon": &"ti-road", "action": StringName(PICK_PREFIX + String(surface)),
			"description": surface_tip(surface), "surface": surface})
	for mode: Array in MODES:
		var row := {"id": mode[1], "label": mode[2], "icon": StringName(mode[3]),
			"action": mode[0], "description": mode[4], "surface": &""}
		if not has_paths:
			row["blocked"] = NO_PATHS
			row["description"] = NO_PATHS
		out.append(row)
	return out


## The drawer's rows. `context` is FlyoutContent's: "path_picked", "path_mode", "path_count".
static func drawer_items(context: Dictionary) -> Array:
	var picked := StringName(str(context.get("path_picked", "")))
	var mode := int(context.get("path_mode", -1))
	var rows: Array = []
	for choice in choices(int(context.get("path_count", 1)) > 0):
		var surface: StringName = choice["surface"]
		choice["kind"] = &"tile"
		choice["enabled"] = true
		choice.erase("surface")
		if mode == 0 and surface == picked and surface != &"":
			choice["active"] = true
		elif surface == &"" and mode > 0 and mode - 1 < MODES.size() and MODES[mode - 1][1] == choice["id"]:
			choice["active"] = true
		rows.append(choice)
	# After the tiles: at 150 % a sentence in front would push every surface away.
	rows.append({"kind": &"note", "text": COMMIT_NOTE})
	return rows


# --- the running district ------------------------------------------------------

static func available() -> bool:
	return ServiceLocator.get_service(&"path_surfaces") != null


static func path_count() -> int:
	var paths: Object = ServiceLocator.get_service(&"path_surfaces")
	if paths == null or not paths.has_method("get_ribbons"):
		return 0
	var ids := {}
	for row: Dictionary in paths.call("get_ribbons", GridManager.get_bounds()):
		ids[row.get("path_id", &"")] = true
	return ids.size()


## The armed path tool's surface and mode, or {} while another tool is up.
static func tool_state() -> Dictionary:
	var tool := ToolService.get_active_tool()
	if tool == null or tool.tool_id != &"path" or not tool.has_method("get_status"):
		return {}
	return tool.call("get_status")


static func context() -> Dictionary:
	var state := tool_state()
	return {
		"path_picked": state.get("surface", &""),
		"path_mode": int(state.get("mode", -1)),
		"path_count": path_count(),
		"path_tool": available(),
	}


## Why a choice cannot act now, or "".
static func refusal(action: StringName) -> String:
	if not available():
		return NO_TOOL
	if action in [EDIT, REPLACE, ERASE] and path_count() == 0:
		return NO_PATHS
	return ""


## Arms the path tool. False, with a toast saying why, when the choice cannot act.
static func send(action: StringName) -> bool:
	var reason := refusal(action)
	if not reason.is_empty():
		EventBus.toast.emit(1, reason)
		return false
	EventBus.action_requested.emit(action, null)
	return true


## The palette says it every time; the notice is for the first path only, so choosing
## several in a row does not pile it up (BM6.3).
static func say_draft_kept() -> void:
	if not _draft_said:
		_draft_said = true
		EventBus.toast.emit(0, DRAFT_NOTICE)


# --- thumbnails ----------------------------------------------------------------

## A small picture of the surface lying in grass, from the material it is drawn with.
static func swatch(surface: StringName) -> Texture2D:
	if _swatches.has(surface):
		return _swatches[surface]
	var picture := Image.create_empty(THUMB, THUMB, false, Image.FORMAT_RGBA8)
	var albedo := _albedo(surface)
	var grass := Color("8fb36a")
	for y in THUMB:
		for x in THUMB:
			var colour := grass.darkened(0.07 * float((x * 7 + y * 13) % 5) / 4.0)
			# The path runs from bottom left to top right.
			var across := float(x + y - THUMB) / 1.414
			var along := float(x - y + THUMB) / 1.414
			if _covers(surface, across, along):
				colour = _sample(albedo, x, y, surface)
				if surface == PathSurfaces.BOARDWALK and fposmod(along, 8.0) < 1.2:
					colour = colour.darkened(0.45)
				elif surface == PathSurfaces.CONCRETE and fposmod(along, 19.0) < 1.0:
					colour = colour.darkened(0.3)
				elif surface == PathSurfaces.FLAGSTONE and _joint(x, y):
					colour = Color("7c6e55")
				elif surface == PathSurfaces.BRICK and absf(across) > 11.0:
					colour = colour.darkened(0.25)
			picture.set_pixel(x, y, colour)
	var texture := ImageTexture.create_from_image(picture)
	_swatches[surface] = texture
	return texture


static func _covers(surface: StringName, across: float, along: float) -> bool:
	match surface:
		PathSurfaces.STEPPING_STONES:
			var step := fposmod(along, 21.0) - 10.5
			return Vector2(across, step * 1.2).length() < 9.5
		PathSurfaces.DIRT:
			return absf(across) < 12.0 + 2.5 * sin(along * 0.45)
		PathSurfaces.GRAVEL:
			return absf(across) < 13.0 + float(int(along * 3.0 + across) % 3)
	return absf(across) < 14.0


static func _joint(x: int, y: int) -> bool:
	var row := int(floor(y / 13.0))
	return y % 13 == 0 or (x + row * 7) % 17 == 0


static func _albedo(surface: StringName) -> Image:
	var material := Finishes.material(str(Finishes.finish(surface).get("material", "gravel")))
	var texture: Texture2D = null
	if material is ShaderMaterial:
		texture = (material as ShaderMaterial).get_shader_parameter("albedo_map") as Texture2D
	elif material is BaseMaterial3D:
		texture = (material as BaseMaterial3D).albedo_texture
	if texture == null:
		return null
	var image := texture.get_image()
	if image == null:
		return null
	if image.is_compressed():
		image.decompress()
	image.resize(THUMB * 2, THUMB * 2)
	return image


static func _sample(albedo: Image, x: int, y: int, surface: StringName) -> Color:
	var colour := Color("b9ae9c")
	if albedo != null:
		colour = albedo.get_pixel(x % albedo.get_width(), y % albedo.get_height())
		colour.a = 1.0
	return colour.darkened(0.12) if surface == PathSurfaces.DIRT else colour


## Puts the picture over a drawer tile's glyph, and greys a choice that cannot act
## yet while keeping it hoverable, so its tooltip says why.
static func dress(tile: Control, blocked: bool) -> void:
	tile.modulate = Color(1, 1, 1, 0.5) if blocked else Color.WHITE
	var surface := surface_of(StringName(str(tile.get("id"))))
	if surface == &"" or tile.has_node("Swatch"):
		return
	var glyph: TextureRect = null
	for child in tile.get_children():
		if child is TextureRect:
			glyph = child
			break
	if glyph == null:
		return
	var picture := TextureRect.new()
	picture.name = "Swatch"
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.texture = swatch(surface)
	tile.add_child(picture)
	var place := func() -> void:
		# A square above the label, larger than the glyph it replaces.
		var top := 4.0
		var side := maxf(glyph.position.y + glyph.size.y + 2.0 - top, 24.0)
		picture.position = Vector2((tile.size.x - side) * 0.5, top)
		picture.size = Vector2(side, side)
		glyph.self_modulate.a = 0.0
	tile.resized.connect(place)
	place.call_deferred()
