class_name GameSettings
extends Node
## Display and audio preferences that reach the engine (P5.3 item 1).
##
## One preferences file, `user://settings.cfg`, is shared with `MusicPlayer`: this
## class owns `[display]` and `[audio]`, `MusicPlayer` owns `[music]`. Both
## load-modify-save, so neither wipes the other's section. A preferences file is not a
## save game — ADR-009's no-JSON rule is about `.res` save data, not `ConfigFile`.
##
## `apply()` is safe headless: every DisplayServer/RenderingServer call is either
## legal without a window or guarded, and the stored values are what a test asserts.
## The HUD creates one instance, so `current` is the single live object.

signal setting_applied(id: StringName, value: Variant)

const SETTINGS_PATH := "user://settings.cfg"
const SECTION_DISPLAY := "display"
const SECTION_AUDIO := "audio"
const SECTION_CONTROLS := "controls"
const SECTION_GAME := "game"
const SECTION_ACCESS := "access"

## Usability pack settings (PLAN §3.3). Keys are `section/key`.
const KEY_EDGE_PAN := &"controls/edge_pan"
const KEY_PAN_SPEED := &"controls/pan_speed"
const KEY_ZOOM_SPEED := &"controls/zoom_speed"
const KEY_INVERT_ORBIT := &"controls/invert_orbit"
const KEY_AUTOSAVE_MINUTES := &"game/autosave_minutes"
const KEY_SHOW_TIPS := &"game/show_tips"
const KEY_TIPS_SEEN := &"game/tips_seen"
const KEY_PALETTE := &"access/palette"
const FROZEN_KEYS: Array[StringName] = [
	KEY_EDGE_PAN,
	KEY_PAN_SPEED,
	KEY_ZOOM_SPEED,
	KEY_INVERT_ORBIT,
	KEY_AUTOSAVE_MINUTES,
	KEY_SHOW_TIPS,
	KEY_TIPS_SEEN,
	KEY_PALETTE,
]
const CAMERA_SPEED_OPTIONS: Array[int] = [50, 75, 100, 150, 200]
const AUTOSAVE_OPTIONS: Array[int] = [0, 2, 5, 10]
const PALETTE_OPTIONS: Array[StringName] = [&"standard", &"deuteranopia", &"protanopia", &"tritanopia"]

const DEFAULT_EDGE_PAN := true
const DEFAULT_PAN_SPEED := 100
const DEFAULT_ZOOM_SPEED := 100
const DEFAULT_INVERT_ORBIT := false
const DEFAULT_AUTOSAVE_MINUTES := 5
const DEFAULT_SHOW_TIPS := true
const DEFAULT_PALETTE := &"standard"

## Zone and overlay ramp colours (PLAN §3.3). The standard values are today's
## colours: zone colours from ui/world_read.gd ZONE_COLORS, ramp colours from
## systems/utilities/UtilityOverlay.gd COLOR_OK/COLOR_STRAINED/COLOR_OUT.
const PALETTE_STANDARD := {
	&"residential": Color("a9c6e8"),
	&"commercial": Color("e8d3a0"),
	&"civic": Color("c9d4e0"),
	&"park": Color("b7dcb9"),
	&"ramp_low": Color("3fae6b"),
	&"ramp_mid": Color("e0a32e"),
	&"ramp_high": Color("d1495b"),
}
## Okabe-Ito colour-blind-safe palette: blue/orange/pink/green zones and a
## blue -> yellow -> vermillion ramp stay distinct with red-green confusion.
const PALETTE_DEUTERANOPIA := {
	&"residential": Color("56b4e9"),
	&"commercial": Color("e69f00"),
	&"civic": Color("cc79a7"),
	&"park": Color("009e73"),
	&"ramp_low": Color("0072b2"),
	&"ramp_mid": Color("f0e442"),
	&"ramp_high": Color("d55e00"),
}
## Same safe families, re-assigned so the dark blue sits on the main zone and
## the ramp starts light: protanopia darkens reds, so lightness carries the cue.
const PALETTE_PROTANOPIA := {
	&"residential": Color("0072b2"),
	&"commercial": Color("e69f00"),
	&"civic": Color("cc79a7"),
	&"park": Color("009e73"),
	&"ramp_low": Color("56b4e9"),
	&"ramp_mid": Color("f0e442"),
	&"ramp_high": Color("d55e00"),
}
## Tritanopia confuses blue with green and yellow with pink, so this palette
## uses rose, sand, dark indigo and green, with a light -> medium -> dark ramp
## (cyan -> orange -> wine) that reads by hue and lightness.
const PALETTE_TRITANOPIA := {
	&"residential": Color("cc6677"),
	&"commercial": Color("ddcc77"),
	&"civic": Color("332288"),
	&"park": Color("117733"),
	&"ramp_low": Color("88ccee"),
	&"ramp_mid": Color("e69f00"),
	&"ramp_high": Color("882255"),
}

const UI_SCALE_MIN := 80
const UI_SCALE_MAX := 150
const UI_SCALE_OPTIONS: Array[int] = [80, 100, 125, 150]
const UI_SCALE_LABELS: Array[String] = ["80 %", "100 %", "125 %", "150 %"]

const SHADOW_OPTIONS: Array[StringName] = [&"off", &"low", &"medium", &"high"]
const SHADOW_LABELS: Array[String] = ["Off", "Low", "Medium", "High"]
## Directional shadow atlas, pixels per side (skills/07 §1: one sun, two cascades).
const SHADOW_ATLAS := {&"off": 1024, &"low": 1024, &"medium": 2048, &"high": 4096}

const AA_OPTIONS: Array[StringName] = [&"off", &"2x", &"4x", &"8x"]
const AA_LABELS: Array[String] = ["Off", "2×", "4×", "8×"]

## Far plane in metres. The camera reaches ~350 m over a 400 m block, so the far
## corner is ~630 m away: anything under 600 m cuts the district edge into sky, which
## is why 300 and 400 are not offered (audit finding: those two values clipped).
const DRAW_DISTANCE_OPTIONS: Array[int] = [600, 800, 1200, 2000]
const DRAW_DISTANCE_LABELS: Array[String] = ["600 m", "800 m", "1 200 m", "2 000 m"]

## The docked bottom bar's COMPACT minimum width (icon-only mode buttons), measured
## on the live HUD with the map legend chip visible. The full bar is 1206 px with the
## chip (FU5); the compact row saves 4 x (110 - 52) = 232 px, so ~974 px. 1040 leaves
## ~65 px for font-metric drift and still lets 150 % apply on the 1600 px design
## canvas (1600 / 1040 = 1.54), which the old 1240 capped at 129 %. The bar switches
## to the compact row itself (BottomBar.fit_to_width) when the full one does not fit.
const MIN_LOGICAL_WIDTH := 1040.0
## Never shrink below this factor, whatever a caller asks for.
const MIN_UI_FACTOR := 0.1

const DEFAULT_UI_SCALE := 100
const DEFAULT_SHADOWS := &"high"
const DEFAULT_AA := &"4x"
const DEFAULT_DRAW_DISTANCE := 600
## The countryside runs to the horizon, so the far plane never comes closer than this:
## a shorter one cuts the map off with a flat band as the camera tilts or zooms out.
const HORIZON_FAR_M := 5000.0
const DEFAULT_MASTER_VOLUME := 0.8
const DEFAULT_SFX_VOLUME := 0.8
const DEFAULT_VSYNC := true

const SFX_BUS := &"SFX"
const MASTER_BUS := &"Master"

## The live instance, or null outside the HUD.
static var current: GameSettings = null

## Root viewport MSAA before this node first applied one, so leaving the tree can
## restore it (B6). A viewport that is freed first is skipped by is_instance_valid.
var _root_viewport: Viewport = null
var _root_msaa_before: Viewport.MSAA = Viewport.MSAA_DISABLED
var _root_msaa_known := false

## Tests point this at a throwaway file so the user's preferences are untouched.
var settings_path := SETTINGS_PATH

var ui_scale := DEFAULT_UI_SCALE
var shadows: StringName = DEFAULT_SHADOWS
var antialiasing: StringName = DEFAULT_AA
var draw_distance := DEFAULT_DRAW_DISTANCE
var master_volume := DEFAULT_MASTER_VOLUME
var sfx_volume := DEFAULT_SFX_VOLUME
var vsync := DEFAULT_VSYNC

var edge_pan_enabled := DEFAULT_EDGE_PAN
var pan_speed_percent := DEFAULT_PAN_SPEED
var zoom_speed_percent := DEFAULT_ZOOM_SPEED
var invert_orbit_enabled := DEFAULT_INVERT_ORBIT
var autosave_interval_minutes := DEFAULT_AUTOSAVE_MINUTES
var tips_enabled := DEFAULT_SHOW_TIPS
var tips_seen_ids := PackedStringArray()
var color_palette: StringName = DEFAULT_PALETTE


func _enter_tree() -> void:
	if current == null or not is_instance_valid(current):
		current = self


func _ready() -> void:
	# Re-evaluate the physical size of controls when the window changes.
	var window := _window()
	if window != null and not window.size_changed.is_connected(refresh_window_scale):
		window.size_changed.connect(refresh_window_scale)


func _exit_tree() -> void:
	if current == self:
		current = null
	_restore_root_msaa()


# --- persistence ------------------------------------------------------------

## Read `[display]` + `[audio]` and apply them. A missing file is the first run, not
## an error: defaults apply and OK is returned. Garbage values fall back per key, so
## one hand-edited line cannot stop the game from starting.
func load_settings() -> Error:
	var config := ConfigFile.new()
	var error := config.load(settings_path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		push_warning("GameSettings: cannot read %s (%d); using defaults." % [settings_path, error])
	ui_scale = clampi(
		_read_int(config, SECTION_DISPLAY, "ui_scale", DEFAULT_UI_SCALE), UI_SCALE_MIN, UI_SCALE_MAX
	)
	shadows = _read_choice(config, SECTION_DISPLAY, "shadows", SHADOW_OPTIONS, DEFAULT_SHADOWS)
	antialiasing = _read_choice(
		config, SECTION_DISPLAY, "antialiasing", AA_OPTIONS, DEFAULT_AA
	)
	draw_distance = _nearest_int(
		_read_int(config, SECTION_DISPLAY, "draw_distance", DEFAULT_DRAW_DISTANCE),
		DRAW_DISTANCE_OPTIONS
	)
	vsync = _read_bool(config, SECTION_DISPLAY, "vsync", DEFAULT_VSYNC)
	master_volume = _read_unit(config, SECTION_AUDIO, "master", DEFAULT_MASTER_VOLUME)
	sfx_volume = _read_unit(config, SECTION_AUDIO, "sfx", DEFAULT_SFX_VOLUME)
	edge_pan_enabled = _read_bool(config, SECTION_CONTROLS, "edge_pan", DEFAULT_EDGE_PAN)
	pan_speed_percent = _read_choice_int(
		config, SECTION_CONTROLS, "pan_speed", CAMERA_SPEED_OPTIONS, DEFAULT_PAN_SPEED
	)
	zoom_speed_percent = _read_choice_int(
		config, SECTION_CONTROLS, "zoom_speed", CAMERA_SPEED_OPTIONS, DEFAULT_ZOOM_SPEED
	)
	invert_orbit_enabled = _read_bool(config, SECTION_CONTROLS, "invert_orbit", DEFAULT_INVERT_ORBIT)
	autosave_interval_minutes = _read_choice_int(
		config, SECTION_GAME, "autosave_minutes", AUTOSAVE_OPTIONS, DEFAULT_AUTOSAVE_MINUTES
	)
	tips_enabled = _read_bool(config, SECTION_GAME, "show_tips", DEFAULT_SHOW_TIPS)
	tips_seen_ids = _read_tips(config, SECTION_GAME, "tips_seen")
	color_palette = _read_choice(config, SECTION_ACCESS, "palette", PALETTE_OPTIONS, DEFAULT_PALETTE)
	apply()
	_push_autosave_minutes()
	_emit_frozen_settings()
	return OK if error == ERR_FILE_NOT_FOUND else error


func save_settings() -> Error:
	var config := ConfigFile.new()
	config.load(settings_path)  # keeps [music]; a missing file is fine
	config.set_value(SECTION_DISPLAY, "ui_scale", ui_scale)
	config.set_value(SECTION_DISPLAY, "shadows", String(shadows))
	config.set_value(SECTION_DISPLAY, "antialiasing", String(antialiasing))
	config.set_value(SECTION_DISPLAY, "draw_distance", draw_distance)
	config.set_value(SECTION_DISPLAY, "vsync", vsync)
	config.set_value(SECTION_AUDIO, "master", master_volume)
	config.set_value(SECTION_AUDIO, "sfx", sfx_volume)
	config.set_value(SECTION_CONTROLS, "edge_pan", edge_pan_enabled)
	config.set_value(SECTION_CONTROLS, "pan_speed", pan_speed_percent)
	config.set_value(SECTION_CONTROLS, "zoom_speed", zoom_speed_percent)
	config.set_value(SECTION_CONTROLS, "invert_orbit", invert_orbit_enabled)
	config.set_value(SECTION_GAME, "autosave_minutes", autosave_interval_minutes)
	config.set_value(SECTION_GAME, "show_tips", tips_enabled)
	config.set_value(SECTION_GAME, "tips_seen", tips_seen_ids)
	config.set_value(SECTION_ACCESS, "palette", String(color_palette))
	var error := config.save(settings_path)
	if error != OK:
		push_warning("GameSettings: cannot save %s (%d)." % [settings_path, error])
	return error


# --- usability pack keys (PLAN §3.3) ----------------------------------------


## The stored value for one PLAN §3.3 key, or null for an unknown key.
func get_value(key: StringName) -> Variant:
	match key:
		KEY_EDGE_PAN:
			return edge_pan_enabled
		KEY_PAN_SPEED:
			return pan_speed_percent
		KEY_ZOOM_SPEED:
			return zoom_speed_percent
		KEY_INVERT_ORBIT:
			return invert_orbit_enabled
		KEY_AUTOSAVE_MINUTES:
			return autosave_interval_minutes
		KEY_SHOW_TIPS:
			return tips_enabled
		KEY_TIPS_SEEN:
			return tips_seen_ids.duplicate()
		KEY_PALETTE:
			return color_palette
	return null


## Store one PLAN §3.3 key. A value outside the key's type or allowed set is
## refused without saving or emitting. An accepted value saves, pushes the
## autosave interval to SaveService, and emits EventBus.setting_changed.
func set_value(key: StringName, value: Variant) -> bool:
	match key:
		KEY_EDGE_PAN:
			if not (value is bool):
				return false
			edge_pan_enabled = value
		KEY_PAN_SPEED:
			if not (value is int) or not CAMERA_SPEED_OPTIONS.has(int(value)):
				return false
			pan_speed_percent = int(value)
		KEY_ZOOM_SPEED:
			if not (value is int) or not CAMERA_SPEED_OPTIONS.has(int(value)):
				return false
			zoom_speed_percent = int(value)
		KEY_INVERT_ORBIT:
			if not (value is bool):
				return false
			invert_orbit_enabled = value
		KEY_AUTOSAVE_MINUTES:
			if not (value is int) or not AUTOSAVE_OPTIONS.has(int(value)):
				return false
			autosave_interval_minutes = int(value)
		KEY_SHOW_TIPS:
			if not (value is bool):
				return false
			tips_enabled = value
		KEY_TIPS_SEEN:
			if not (value is PackedStringArray):
				return false
			tips_seen_ids = value
		KEY_PALETTE:
			var candidate := &""
			if value is StringName:
				candidate = value
			elif value is String:
				candidate = StringName(value)
			else:
				return false
			if not PALETTE_OPTIONS.has(candidate):
				return false
			color_palette = candidate
		_:
			return false
	save_settings()
	if key == KEY_AUTOSAVE_MINUTES:
		_push_autosave_minutes()
	EventBus.setting_changed.emit(key, get_value(key))
	return true


## Show tips again: clear the seen ids and switch tips back on.
func reset_tips() -> void:
	tips_seen_ids = PackedStringArray()
	tips_enabled = true
	save_settings()
	EventBus.setting_changed.emit(KEY_TIPS_SEEN, get_value(KEY_TIPS_SEEN))
	EventBus.setting_changed.emit(KEY_SHOW_TIPS, get_value(KEY_SHOW_TIPS))


## Zone and overlay ramp colours for a palette (PLAN §3.3). An unknown palette
## falls back to the standard colours. Keys: residential, commercial, civic,
## park, ramp_low, ramp_mid, ramp_high.
static func palette_colors(palette: StringName) -> Dictionary:
	match palette:
		&"deuteranopia":
			return PALETTE_DEUTERANOPIA.duplicate()
		&"protanopia":
			return PALETTE_PROTANOPIA.duplicate()
		&"tritanopia":
			return PALETTE_TRITANOPIA.duplicate()
	return PALETTE_STANDARD.duplicate()


func _push_autosave_minutes() -> void:
	SaveService.autosave_minutes = autosave_interval_minutes


func _emit_frozen_settings() -> void:
	for key in FROZEN_KEYS:
		EventBus.setting_changed.emit(key, get_value(key))


# --- values -----------------------------------------------------------------

## Apply the values the one ConfigSheet reports for a display/audio sheet. A chips
## field arrives as Array[StringName] (single-select, one id), a slider as float.
func apply_display_values(values: Dictionary) -> void:
	if values.has(&"ui_scale"):
		set_ui_scale(int(_first_text(values[&"ui_scale"])))
	if values.has(&"shadows"):
		set_shadows(StringName(_first_text(values[&"shadows"])))
	if values.has(&"antialiasing"):
		set_antialiasing(StringName(_first_text(values[&"antialiasing"])))
	if values.has(&"draw_distance"):
		set_draw_distance(int(_first_text(values[&"draw_distance"])))
	if values.has(&"vsync"):
		set_vsync(_first_text(values[&"vsync"]) == "on")


func apply_audio_values(values: Dictionary) -> void:
	if values.has(&"master_volume"):
		set_master_volume(float(values[&"master_volume"]))
	if values.has(&"sfx_volume"):
		set_sfx_volume(float(values[&"sfx_volume"]))


static func _first_text(value: Variant) -> String:
	if value is Array:
		var list := value as Array
		return str(list[0]) if not list.is_empty() else ""
	return str(value)


func get_ui_scale() -> int:
	return ui_scale


## What the HUD is laid out at: the chosen scale, capped so the design canvas keeps
## MIN_LOGICAL_WIDTH logical pixels (and so the window's pixel budget holds).
func get_effective_ui_scale() -> int:
	var window := _window()
	if window == null:
		return ui_scale
	return roundi(window.content_scale_factor * 100.0)


func get_shadows() -> StringName:
	return shadows


func get_antialiasing() -> StringName:
	return antialiasing


func get_draw_distance() -> int:
	return draw_distance


func get_master_volume() -> float:
	return master_volume


func get_sfx_volume() -> float:
	return sfx_volume


func get_vsync() -> bool:
	return vsync


func set_ui_scale(percent: int) -> bool:
	ui_scale = clampi(percent, UI_SCALE_MIN, UI_SCALE_MAX)
	_apply_ui_scale()
	_finish(&"ui_scale", ui_scale)
	return true


func set_shadows(value: StringName) -> bool:
	if not SHADOW_OPTIONS.has(value):
		return false
	shadows = value
	_apply_shadows()
	_finish(&"shadows", String(shadows))
	return true


func set_antialiasing(value: StringName) -> bool:
	if not AA_OPTIONS.has(value):
		return false
	antialiasing = value
	_apply_antialiasing()
	_finish(&"antialiasing", String(antialiasing))
	return true


func set_draw_distance(metres: int) -> bool:
	draw_distance = _nearest_int(metres, DRAW_DISTANCE_OPTIONS)
	_apply_draw_distance()
	_finish(&"draw_distance", draw_distance)
	return true


func set_master_volume(value: float) -> bool:
	master_volume = clampf(value, 0.0, 1.0)
	_apply_volume(MASTER_BUS, master_volume)
	_finish(&"master_volume", master_volume)
	return true


func set_sfx_volume(value: float) -> bool:
	sfx_volume = clampf(value, 0.0, 1.0)
	_apply_volume(SFX_BUS, sfx_volume)
	_finish(&"sfx_volume", sfx_volume)
	return true


func set_vsync(value: bool) -> bool:
	vsync = value
	_apply_vsync()
	_finish(&"vsync", vsync)
	return true


## Every value at once, as primitives, for the flyout and the tests.
static func state() -> Dictionary:
	var settings := current
	if settings == null or not is_instance_valid(settings):
		return {}
	return {
		"ui_scale": settings.ui_scale,
		"effective_ui_scale": settings.get_effective_ui_scale(),
		"shadows": String(settings.shadows),
		"antialiasing": String(settings.antialiasing),
		"draw_distance": settings.draw_distance,
		"master_volume": settings.master_volume,
		"sfx_volume": settings.sfx_volume,
		"vsync": settings.vsync,
	}


## Re-clamp the UI scale to the current window; also the `size_changed` handler.
func refresh_window_scale() -> void:
	_apply_ui_scale()


func is_tracking_window() -> bool:
	var window := _window()
	return window != null and window.size_changed.is_connected(refresh_window_scale)


## "150 % scale" or "150 % chosen · 129 % fits the HUD". The cap is the design
## canvas, not the window. With the bar's compact row every offered scale fits a
## 1600 px canvas; the second form is for a smaller design canvas.
static func scale_summary(chosen: int, effective: int) -> String:
	if chosen == effective:
		return "%d %% scale" % chosen
	return "%d %% chosen · %d %% fits the HUD" % [chosen, effective]


## The Graphics sheet (P5.3 item 1). Chips only: ConfigSheet has no check control,
## and an option the player can see beats a hidden boolean. The schema lives with
## the settings so the HUD only has to place a row.
static func display_schema(display: Dictionary) -> Dictionary:
	return {
		"description": "Display settings apply at once and persist in user://settings.cfg.",
		"fields": [
			{
				"id": &"ui_scale",
				"kind": &"chips",
				"label": "Interface scale (80 to 150 %)",
				"options": _chip_options(UI_SCALE_OPTIONS, UI_SCALE_LABELS),
				"value": str(int(display.get("ui_scale", DEFAULT_UI_SCALE))),
			},
			{
				"id": &"shadows",
				"kind": &"chips",
				"label": "Shadow quality",
				"options": _chip_options(SHADOW_OPTIONS, SHADOW_LABELS),
				"value": str(display.get("shadows", DEFAULT_SHADOWS)),
			},
			{
				"id": &"antialiasing",
				"kind": &"chips",
				"label": "Anti-aliasing",
				"options": _chip_options(AA_OPTIONS, AA_LABELS),
				"value": str(display.get("antialiasing", DEFAULT_AA)),
			},
			{
				"id": &"draw_distance",
				"kind": &"chips",
				"label": "Shadow distance",
				"options": _chip_options(DRAW_DISTANCE_OPTIONS, DRAW_DISTANCE_LABELS),
				"value": str(int(display.get("draw_distance", DEFAULT_DRAW_DISTANCE))),
			},
			{
				"id": &"vsync",
				"kind": &"chips",
				"label": "V-sync",
				"options": [{"id": &"on", "label": "On"}, {"id": &"off", "label": "Off"}],
				"value": "on" if bool(display.get("vsync", DEFAULT_VSYNC)) else "off",
			},
		],
	}


## The Sound sheet: a slider per bus. Music has its own card, because the player
## owns that value and applies it on restore.
static func audio_schema(display: Dictionary) -> Dictionary:
	return {
		"description": "Master and effects levels; the music level is its own card.",
		"fields": [
			{
				"id": &"master_volume",
				"kind": &"slider",
				"label": "Master volume",
				"min": 0.0,
				"max": 1.0,
				"step": 0.05,
				"value": float(display.get("master_volume", DEFAULT_MASTER_VOLUME)),
			},
			{
				"id": &"sfx_volume",
				"kind": &"slider",
				"label": "Sound effects",
				"min": 0.0,
				"max": 1.0,
				"step": 0.05,
				"value": float(display.get("sfx_volume", DEFAULT_SFX_VOLUME)),
			},
		],
	}


## ids + labels -> the ConfigSheet chip shape. ints become their decimal id so a
## chips value round-trips as text, the only shape a single-select chip emits.
static func _chip_options(ids: Array, labels: Array[String]) -> Array:
	var out: Array = []
	for i in mini(ids.size(), labels.size()):
		out.append({"id": StringName(str(ids[i])), "label": labels[i]})
	return out


func _finish(id: StringName, value: Variant) -> void:
	save_settings()
	setting_applied.emit(id, value)


# --- engine application -----------------------------------------------------

func apply() -> void:
	_apply_ui_scale()
	_apply_antialiasing()
	_apply_shadows()
	_apply_draw_distance()
	_apply_vsync()
	_apply_volume(MASTER_BUS, master_volume)
	_apply_volume(SFX_BUS, sfx_volume)


## `content_scale_factor` is the supported 2D scale knob (verified in ui/theme/
## glass_preview.gd).
func _apply_ui_scale() -> void:
	var window := _window()
	if window == null:
		return
	var factor := applied_factor_for(ui_scale)
	if DisplayServer.get_name() != "headless":
		factor = factor_for_canvas(ui_scale, window.size)
	if not is_equal_approx(window.content_scale_factor, factor):
		window.content_scale_factor = factor


## Keep a 44-unit button at least 44 screen pixels as the design canvas
## shrinks. Honour deliberate zoom-out and the existing minimum layout width.
static func factor_for_canvas(percent: int, pixels: Vector2) -> float:
	var requested := applied_factor_for(percent)
	if percent < 100 or pixels.x <= 0 or pixels.y <= 0:
		return requested
	var design := design_size()
	var minimum := maxf(design.x / pixels.x, design.y / pixels.y)
	return minf(max_ui_factor(), maxf(requested, minimum))


## The engine's design canvas (`display/window/size/viewport_width/height`). With
## `canvas_items` stretch and the default `keep` aspect the logical HUD size is this
## canvas DIVIDED by the factor: FU5 measured 1600 x 900 at 100 % on a 2400 px window
## and 1066 x 600 at 150 % on both a 1600 and a 2400 px window. The window never
## widens the layout, so a wide window cannot make 150 % fit.
static func design_size() -> Vector2:
	var width := float(ProjectSettings.get_setting("display/window/size/viewport_width", 1600))
	var height := float(ProjectSettings.get_setting("display/window/size/viewport_height", 900))
	if width <= 0.0 or height <= 0.0:
		return Vector2(1600.0, 900.0)
	return Vector2(width, height)


## The largest factor the design canvas can hold: 1600 / 1040 is 1.54, so every
## offered scale up to 150 % applies as chosen, with the bar's compact row at 150 %.
static func max_ui_factor() -> float:
	return clampf(design_size().x / MIN_LOGICAL_WIDTH, MIN_UI_FACTOR, 2.0)


## A window's pixel budget for the requested percent: what `window / MIN_LOGICAL_WIDTH`
## allows. LEGACY — the engine does not apply this. The layout width is the design
## canvas over the factor, so a narrow window cannot widen the HUD and must not lower
## the scale (on a 1024 px window it made 100, 125 and 150 % all apply 83 %). Kept
## only because tests/test_interaction.gd (lane I) pins these results; new code uses
## `applied_factor_for()`. A headless host reports a 0 px window, which means "no
## limit".
static func factor_for(percent: int, window_width: float) -> float:
	var factor := float(clampi(percent, UI_SCALE_MIN, UI_SCALE_MAX)) / 100.0
	if window_width > 0.0:
		factor = minf(factor, window_width / MIN_LOGICAL_WIDTH)
	return clampf(factor, MIN_UI_FACTOR, 2.0)


## The factor the HUD is actually laid out at: the requested percent, capped by the
## design canvas. The cap fixes the 150 % clipping (FU5 F1): the layout width is
## 1600 / factor, which must hold the bar's compact row (MIN_LOGICAL_WIDTH), and no
## window width can make the scale apply smaller than the player asked either.
## One rule, shared by the engine and the audit.
static func applied_factor_for(percent: int) -> float:
	var requested := float(clampi(percent, UI_SCALE_MIN, UI_SCALE_MAX)) / 100.0
	return clampf(minf(requested, max_ui_factor()), MIN_UI_FACTOR, 2.0)


## The player looks at the SubViewport, so MSAA matters there; the root viewport is
## set too, for anything drawn outside the world texture. The root's previous mode is
## remembered once and put back in `_exit_tree`: a HUD rebuild or a test must not
## leave the whole window at the last settings value.
func _apply_antialiasing() -> void:
	var mode := Viewport.MSAA_DISABLED
	match antialiasing:
		&"2x":
			mode = Viewport.MSAA_2X
		&"4x":
			mode = Viewport.MSAA_4X
		&"8x":
			mode = Viewport.MSAA_8X
	var refs := WorldRefs.current
	if refs != null and refs.world_viewport != null:
		refs.world_viewport.msaa_3d = mode
	if is_inside_tree():
		var viewport := get_viewport()
		if viewport != null:
			if not _root_msaa_known or viewport != _root_viewport:
				_root_viewport = viewport
				_root_msaa_before = viewport.msaa_3d
				_root_msaa_known = true
			viewport.msaa_3d = mode


## Put the root viewport back the way this node found it. Called from `_exit_tree`;
## a viewport that is already gone (whole-window teardown) is skipped.
func _restore_root_msaa() -> void:
	if _root_msaa_known and _root_viewport != null and is_instance_valid(_root_viewport):
		_root_viewport.msaa_3d = _root_msaa_before
	_root_viewport = null
	_root_msaa_known = false


func _apply_shadows() -> void:
	var atlas := int(SHADOW_ATLAS.get(shadows, 2048))
	RenderingServer.directional_shadow_atlas_set_size(atlas, false)
	var sun := _sun()
	if sun != null:
		sun.shadow_enabled = shadows != &"off"


func _apply_draw_distance() -> void:
	var refs := WorldRefs.current
	if refs != null and refs.camera != null:
		refs.camera.far = maxf(float(draw_distance), HORIZON_FAR_M)
	var sun := _sun()
	if sun != null:
		sun.directional_shadow_max_distance = clampf(float(draw_distance), 100.0, 800.0)


func _apply_vsync() -> void:
	if String(DisplayServer.get_name()) == "headless":
		return
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
	)


## Buses are created on demand: a default_bus_layout.tres would be a new shared
## resource, and the project ships with none.
static func ensure_bus(bus_name: StringName) -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index >= 0:
		return index
	index = AudioServer.bus_count
	AudioServer.add_bus(index)
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, MASTER_BUS)
	return index


static func _apply_volume(bus_name: StringName, linear: float) -> void:
	var index := ensure_bus(bus_name)
	AudioServer.set_bus_mute(index, linear <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.001)))


func _window() -> Window:
	return get_window() if is_inside_tree() else null


func _sun() -> DirectionalLight3D:
	var refs := WorldRefs.current
	if refs == null or refs.world == null:
		return null
	return refs.world.get_node_or_null(NodePath("Sun")) as DirectionalLight3D


# --- readers ----------------------------------------------------------------

func _read_int(config: ConfigFile, section: String, key: String, fallback: int) -> int:
	var stored: Variant = config.get_value(section, key, fallback)
	if stored is int:
		return int(stored)
	if stored is float:
		return roundi(float(stored))
	if stored is String and String(stored).is_valid_int():
		return int(String(stored))
	return fallback


func _read_unit(config: ConfigFile, section: String, key: String, fallback: float) -> float:
	var stored: Variant = config.get_value(section, key, fallback)
	if stored is int or stored is float:
		return clampf(float(stored), 0.0, 1.0)
	return fallback


func _read_bool(config: ConfigFile, section: String, key: String, fallback: bool) -> bool:
	var stored: Variant = config.get_value(section, key, fallback)
	if stored is bool:
		return bool(stored)
	return fallback


func _read_choice(
	config: ConfigFile, section: String, key: String, options: Array[StringName], fallback: StringName
) -> StringName:
	var stored := StringName(str(config.get_value(section, key, String(fallback))))
	return stored if options.has(stored) else fallback


func _read_choice_int(
	config: ConfigFile, section: String, key: String, options: Array[int], fallback: int
) -> int:
	var stored := _read_int(config, section, key, fallback)
	return stored if options.has(stored) else fallback


func _read_tips(config: ConfigFile, section: String, key: String) -> PackedStringArray:
	var stored: Variant = config.get_value(section, key, PackedStringArray())
	if stored is PackedStringArray:
		return stored
	if stored is Array:
		var out := PackedStringArray()
		for item in stored as Array:
			out.append(str(item))
		return out
	return PackedStringArray()


func _nearest_int(value: int, options: Array[int]) -> int:
	var best := options[0]
	for option in options:
		if absi(option - value) < absi(best - value):
			best = option
	return best
