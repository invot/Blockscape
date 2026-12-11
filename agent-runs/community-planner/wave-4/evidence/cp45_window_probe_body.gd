extends Node
## CP4.5 follow-up - windowed proof at 1280x720 over the REAL Main scene, the REAL
## `CommunityPlannerHud` (frozen seam, no UI edits) and the REAL
## `CommunityPlannerSession` (no fake):
##
##   1. the session's snapshot publishes five preset rows, and the HUD's Streets step
##      renders five readable preset buttons from them (`get_visible_presets()`);
##   2. pressing each button reaches the session and loads that preset's own plan, so
##      five presses leave five different parameter/zone signatures;
##   3. the five thumbnails the snapshot carries are drawn as mini-maps in an
##      evidence-only overlay (this file, nothing in `ui/`) and captured to PNG, which
##      is the readable/distinct half of the proof.
##
## The overlay is a probe canvas, not product UI. Evidence lands in
## `agent-runs/community-planner/wave-4/evidence/`.

const OUT_DIR := "res://agent-runs/community-planner/wave-4/evidence"
const WINDOW := Vector2i(1280, 720)
const BOTTOM_BAR := 64.0
const LIBRARY_PATH := "res://systems/community/generation/PresetLibrary.gd"
const SESSION_PATH := "res://systems/community/CommunityPlannerSession.gd"
const IDS: Array[StringName] = [
	&"garden_suburb", &"alley_grid", &"courts", &"town_centre", &"row_streets",
]
const LABELS := {
	&"garden_suburb": "Garden Suburb",
	&"alley_grid": "Alley Grid",
	&"courts": "Courts",
	&"town_centre": "Town Centre",
	&"row_streets": "Row Streets",
}
const OWNED := ["pattern", "lot_width_m", "lot_depth_m", "curviness", "rear_alleys", "garage"]

var _failures: Array[String] = []
var _shots: Array[String] = []
var _main: Control = null
var _hud_root: HUDRoot = null
var _host: CommunityPlannerHudHost = null
var _hud: CommunityPlannerHud = null
var _session: Object = null
var _library: Object = null
var _overlay: Control = null


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_factor = 1.0
	DisplayServer.window_set_size(WINDOW)
	get_tree().root.size = WINDOW
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   %s" % what)
	else:
		_failures.append(what)
		print("  FAIL %s" % what)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var library_script := load(LIBRARY_PATH) as GDScript
	var session_script := load(SESSION_PATH) as GDScript
	if library_script == null or session_script == null:
		print("PROBE FAIL: preset library or session did not load")
		get_tree().quit(1)
		return
	_library = library_script.new()

	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		print("PROBE FAIL: scenes/Main.tscn did not load")
		get_tree().quit(1)
		return
	_main = packed.instantiate() as Control
	_main.name = "Main"
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_hud_root = _main.find_child("HUDRoot", true, false) as HUDRoot
	_check(_hud_root != null, "the real district HUD mounted")
	GameState.set_mode(GameState.Mode.COMMUNITY)
	await get_tree().process_frame

	_host = CommunityPlannerHudHost.ensure(_main)
	_check(_host != null, "the planner host mounts over the district")
	if _host == null:
		_report()
		return
	_hud = _host.get_hud()
	_session = session_script.new()
	_check(_session.call("request_planner_action", &"apply_preset", {"id": &"garden_suburb"}),
		"the real session opens a preset plan")
	_check(bool((_session.call("get_planner_snapshot") as Dictionary).get("active", false)),
		"the session reports itself active after a preset")
	_check(_host.bind_session(_session), "the real HUD binds to the real session")
	_hud.set_bottom_inset(BOTTOM_BAR)
	await get_tree().process_frame
	var selected: bool = _session.call("request_planner_action", &"select_step", {"step": &"streets"})
	_check(selected, "the session opens the Streets step")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_hud.get_active_step() == &"streets", "the HUD shows the Streets step")
	_check(_hud.get_visible_presets() == 5, "five preset cards reach the HUD from the session snapshot")

	var snapshot: Dictionary = _session.call("get_planner_snapshot")
	var rows: Array = snapshot.get("presets", []) as Array
	_check(rows.size() == 5, "the HUD's snapshot carries five rows")
	for raw in rows:
		var row: Dictionary = raw
		var id := StringName(str(row.get("id", &"")))
		var button := _hud.get_preset_button(id)
		_check(button != null, "the HUD built a card for %s" % id)
		if button != null:
			_check(not button.text.is_empty(), "the %s card has readable text" % id)
			var rect := button.get_global_rect()
			_check(rect.size.x > 0.0 and rect.end.y <= float(WINDOW.y),
				"the %s card fits at 720p" % id)
	await _shot("cp45_720p_preset_row.png")

	# Press each card through the real HUD -> intent -> session path.
	var signatures: Dictionary = {}
	for id in IDS:
		var button := _hud.get_preset_button(id)
		if button == null:
			continue
		button.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		var after: Dictionary = _session.call("get_planner_snapshot")
		var plan: Dictionary = _session.call("get_plan_snapshot")
		var expected: Dictionary = _library.call("apply", id,
			PlanParams.default_dict(), _library.call("canonical_boundary"))
		var params: Dictionary = after.get("params", {})
		var matches := true
		for key in OWNED:
			if str(params.get(key, "")) != str((expected["params"] as Dictionary).get(key, "")):
				matches = false
		_check(matches, "pressing %s loads its parameters through the HUD" % id)
		var signature := ""
		for key in OWNED:
			signature += "%s=%s;" % [key, str(params.get(key, ""))]
		signature += "zones=%d" % (plan.get("zones", []) as Array).size()
		_check(not signatures.has(signature), "%s leaves a distinct plan behind" % id)
		signatures[signature] = String(id)
		var label: Variant = LABELS.get(id, "")
		_check(button.text.contains(str(label)), "the %s card still reads its label" % id)
	_check(signatures.size() == IDS.size(), "five presses leave five distinct plans")

	# Thumbnails: the snapshot rows the HUD just read, drawn once in an evidence canvas.
	await _build_thumbnail_board()
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot("cp45_720p_thumbnails.png")
	_report()


## An evidence-only overlay: five mini-maps from the session snapshot's thumbnails.
## It lives in its own CanvasLayer above the planner band (layer 10) so no product
## chrome covers a card, and it draws outlines only: a plan diagram, not a photo.
func _build_thumbnail_board() -> void:
	var layer := CanvasLayer.new()
	layer.name = "CP45ThumbnailBoardLayer"
	layer.layer = 60
	get_tree().root.add_child(layer)
	_overlay = Control.new()
	_overlay.name = "CP45ThumbnailBoard"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_overlay)
	var snapshot: Dictionary = _session.call("get_planner_snapshot")
	_overlay.draw.connect(_draw_board.bind(_overlay, snapshot.get("presets", [])))
	_overlay.queue_redraw()
	await get_tree().process_frame


func _draw_board(canvas: Control, rows: Array) -> void:
	canvas.draw_rect(Rect2(Vector2.ZERO, Vector2(WINDOW)), Color(0.04, 0.05, 0.07, 0.98))
	var font := ThemeDB.fallback_font
	canvas.draw_string(font, Vector2(36.0, 40.0),
		"CP4.5 presets - thumbnails from the live planner snapshot", HORIZONTAL_ALIGNMENT_LEFT,
		-1.0, 21, Color(0.94, 0.96, 1.0))
	canvas.draw_string(font, Vector2(36.0, 62.0),
		"session.get_planner_snapshot().presets[i].thumbnail, drawn as outlines",
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, Color(0.66, 0.72, 0.82))
	var panel := Vector2(224.0, 184.0)
	var gap := 12.0
	var origin := Vector2(36.0, 82.0)
	for index in rows.size():
		var row: Dictionary = rows[index]
		var thumbnail: Dictionary = row.get("thumbnail", {})
		var rect := Rect2(origin + Vector2((panel.x + gap) * float(index), 0.0), panel)
		canvas.draw_rect(rect, Color(0.08, 0.10, 0.14, 1.0))
		canvas.draw_rect(rect, Color(0.34, 0.40, 0.50, 1.0), false, 1.0)
		var inner := Rect2(rect.position + Vector2(9.0, 30.0), rect.size - Vector2(18.0, 48.0))
		canvas.draw_rect(inner, Color(0.12, 0.15, 0.19, 1.0))
		var boundary: PackedVector2Array = thumbnail.get("boundary", PackedVector2Array())
		if boundary.size() >= 3:
			var scale := Vector2(inner.size.x / 160.0, inner.size.y / 120.0)
			var origin_map := inner.position + Vector2(inner.size.x * 0.5, inner.size.y * 0.5)
			for raw_lot in thumbnail.get("lots", []) as Array:
				var ring := _map_ring(raw_lot, origin_map, scale)
				if ring.size() >= 3:
					canvas.draw_polyline(_closed(ring), Color(0.40, 0.66, 0.52, 0.55), 1.0)
			for raw_zone in thumbnail.get("zones", []) as Array:
				var zone_ring := _map_ring(raw_zone, origin_map, scale)
				if zone_ring.size() >= 3:
					canvas.draw_polyline(_closed(zone_ring), Color(0.98, 0.72, 0.34, 1.0), 2.0)
			for raw_street in thumbnail.get("streets", []) as Array:
				var street := _map_ring(raw_street, origin_map, scale)
				if street.size() >= 2:
					canvas.draw_polyline(street, Color(0.96, 0.97, 1.0, 1.0), 2.4)
			var boundary_ring := _map_ring(boundary, origin_map, scale)
			if boundary_ring.size() >= 3:
				canvas.draw_polyline(_closed(boundary_ring), Color(0.36, 0.78, 0.92, 0.9), 1.6)
		var counts: Dictionary = thumbnail.get("counts", {})
		canvas.draw_string(font, rect.position + Vector2(10.0, 21.0), String(row.get("label", "")),
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 16, Color(0.96, 0.97, 1.0))
		canvas.draw_string(font, rect.position + Vector2(10.0, rect.size.y - 10.0),
			"%d lots . %d streets . %d zones" % [
				int(counts.get("lots", 0)), int(counts.get("streets", 0)),
				int(counts.get("zones", 0)),
			], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color(0.72, 0.78, 0.88))
	canvas.draw_string(font, Vector2(36.0, 700.0),
		"white: streets   green: lot rings   orange: zones   cyan: drawn boundary",
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color(0.62, 0.68, 0.78))


func _map_ring(raw: Variant, origin_map: Vector2, scale: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not (raw is PackedVector2Array):
		return out
	for point in raw as PackedVector2Array:
		out.append(origin_map + point * scale)
	return out


func _closed(ring: PackedVector2Array) -> PackedVector2Array:
	var out := ring.duplicate()
	if out.size() > 0:
		out.append(out[0])
	return out


func _shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var texture := get_viewport().get_texture()
	if texture == null:
		_failures.append("no viewport texture for %s" % file_name)
		return
	var image := texture.get_image()
	if image == null:
		_failures.append("no image for %s" % file_name)
		return
	var err := image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + file_name))
	if err != OK:
		_failures.append("save_png failed for %s (%d)" % [file_name, err])
	else:
		_shots.append(file_name)
		print("  shot %s" % file_name)


func _report() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
	print("PROBE shots: %s" % ", ".join(_shots))
	if _failures.is_empty():
		print("PROBE PASS cp45_presets_windowed")
		get_tree().quit(0)
		return
	for failure in _failures:
		print("PROBE FAILURE: %s" % failure)
	print("PROBE FAIL cp45_presets_windowed")
	get_tree().quit(1)
