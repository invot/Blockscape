extends "res://tests/TestCase.gd"
## P5.3: settings round-trip and application, the audio cue wiring, the UI-scale
## layout audit, the perf table and the export artifact.
##
## This is the only test file P5.3 may write, so the settings and audio assertions
## live here instead of test_settings.gd / test_audio.gd. The perf numbers are
## advisory (skills/08 §7): wall-clock budgets are machine-dependent, so they are
## printed and warned about, never failed.

const TEST_SETTINGS := "user://test_p53_settings.cfg"
const TEST_MUSIC_SETTINGS := "user://test_p53_music.cfg"
const REAL_SETTINGS := "user://settings.cfg"
const HUD_SCENE := "res://ui/HUDRoot.tscn"
const EXPORT_PRESETS := "res://export_presets.cfg"
const EXPORT_BINARY := "res://build/blockscape.exe"
const AUDIO_DIR := "res://assets/audio"
const AUDIO_CREDITS := "res://assets/audio/CREDITS.md"

const MIN_EXPORT_BYTES := 50 * 1024 * 1024
## The audit's own overlay id. It is not in the frozen HUD catalogue, so the test
## cannot clobber a provider another test registered, and the legend chip still
## appears (an active overlay is what makes it visible).
const AUDIT_OVERLAY := &"perf_audit"

## Checks this host cannot run (no export templates, no window) are recorded here and
## printed as a named NOT RUN line by run_all(). A skip is not an assertion and must
## never read as a pass of the check it names (P5.3 check B1).
var _skips: Array[String] = []


## A provider with a real heatmap, so the map legend chip is visible and the audit
## measures the bar width the live HUD must hold. FU5 F1: the chip costs ~110 px and
## a bare-HUD audit hid that, which is how a 1120 px constant survived a 1206 px bar.
class StubHeatmapProvider extends RefCounted:
	var texture: Texture2D = null

	func get_overlay_group() -> StringName:
		return &"info"

	## The real "Traffic" label, so the chip is the width FU5 measured (1206 px).
	func get_overlay_label() -> String:
		return "Traffic"

	func get_heatmap() -> Texture2D:
		return texture


## A minimal tool so ToolOptionsBar has a real panel to place in the layout audit.
## It is deactivated and freed at the end of that test.
class StubTool extends ToolBase:
	var applied := {}

	func get_option_specs() -> Array[ToolOption]:
		var count := ToolOption.new()
		count.id = &"count"
		count.label = "Count"
		count.kind = ToolOption.Kind.STEPPER
		count.value = 1.0
		count.min_value = 1.0
		count.max_value = 8.0
		return [count] as Array[ToolOption]

	func get_cost_preview() -> Dictionary:
		return {
			"items": [{"label": "Lot", "cents": 500}],
			"total_cents": 500,
			"affordable": true,
			"valid": true,
		}

	func set_option(id: StringName, value: Variant) -> void:
		applied[id] = value


## TestCase.run_all() plus the named skips, so the gate log and the report show what
## did not run instead of hiding it behind a green count.
func run_all() -> Dictionary:
	var result := super.run_all()
	for skip in _skips:
		print("SKIP  %s" % skip)
	return result


func _skip(check_name: String, reason: String) -> void:
	_skips.append("%s: NOT RUN — %s" % [check_name, reason])


func _fresh_settings() -> GameSettings:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	var settings := GameSettings.new()
	settings.name = "TestGameSettings"
	settings.settings_path = TEST_SETTINGS
	return settings


func _cleanup() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_MUSIC_SETTINGS))


## The player's file as text, or a marker when it does not exist. A test compares
## this before and after a HUD mount to prove the suite never wrote it (B4).
func _real_settings_state() -> String:
	if not FileAccess.file_exists(REAL_SETTINGS):
		return "<absent>"
	return FileAccess.get_file_as_string(REAL_SETTINGS)


## Point both writers under a mounted HUD at throwaway files the moment it is in the
## tree, before any control can save. GameSettings and MusicPlayer otherwise write the
## same user://settings.cfg the player owns.
func _isolate_hud_settings(hud: HUDRoot) -> void:
	var settings := hud.get_settings()
	if settings != null:
		settings.settings_path = TEST_SETTINGS
		settings.load_settings()
	var music := hud.get_music_player()
	if music != null:
		music.load_streams = false
		music.settings_path = TEST_MUSIC_SETTINGS


# --- settings ---------------------------------------------------------------

func test_settings_round_trip() -> void:
	var settings := _fresh_settings()
	check_true(settings.set_ui_scale(150), "ui_scale accepts 150")
	check_true(settings.set_shadows(&"low"), "shadows accepts low")
	check_true(settings.set_antialiasing(&"2x"), "AA accepts 2x")
	check_true(settings.set_draw_distance(800), "draw distance accepts 800")
	check_true(settings.set_master_volume(0.35), "master volume accepts 0.35")
	check_true(settings.set_sfx_volume(0.0), "SFX volume accepts a mute")
	check_true(settings.set_vsync(false), "V-sync accepts off")
	check_eq(settings.save_settings(), OK, "the file writes")
	settings.free()

	var restored := GameSettings.new()
	restored.settings_path = TEST_SETTINGS
	check_eq(restored.load_settings(), OK, "the file reads back")
	check_eq(restored.get_ui_scale(), 150, "ui_scale survives a restart")
	check_eq(String(restored.get_shadows()), "low", "shadows survive a restart")
	check_eq(String(restored.get_antialiasing()), "2x", "AA survives a restart")
	check_eq(restored.get_draw_distance(), 800, "draw distance survives a restart")
	check_almost(restored.get_master_volume(), 0.35, 0.001, "master volume survives a restart")
	check_almost(restored.get_sfx_volume(), 0.0, 0.001, "SFX volume survives a restart")
	check_false(restored.get_vsync(), "V-sync survives a restart")

	# Ranges and unknowns: clamp, do not crash.
	restored.set_ui_scale(900)
	check_eq(restored.get_ui_scale(), GameSettings.UI_SCALE_MAX, "ui_scale clamps high")
	restored.set_ui_scale(10)
	check_eq(restored.get_ui_scale(), GameSettings.UI_SCALE_MIN, "ui_scale clamps low")
	restored.set_master_volume(4.0)
	check_almost(restored.get_master_volume(), 1.0, 0.001, "volume clamps high")
	check_false(restored.set_shadows(&"ultra"), "an unknown shadow level is refused")
	check_eq(String(restored.get_shadows()), "low", "a refusal keeps the old value")
	restored.set_vsync(true)
	check_true(restored.get_vsync(), "the V-sync setter applies")
	restored.set_draw_distance(500)
	check_eq(restored.get_draw_distance(), 600, "an off-menu distance snaps to the nearest option")

	# The music player writes [music] to the same file; neither writer may wipe the
	# other's section. A load-modify-save on both sides is the contract.
	var music := ConfigFile.new()
	check_eq(music.load(TEST_SETTINGS), OK, "the settings file exists")
	music.set_value("music", "volume", 0.42)
	check_eq(music.save(TEST_SETTINGS), OK, "a music section is written")
	restored.set_ui_scale(125)
	var after := ConfigFile.new()
	check_eq(after.load(TEST_SETTINGS), OK, "the merged file reads")
	check_almost(float(after.get_value("music", "volume", 0.0)), 0.42, 0.001, "the music section survived")
	check_eq(int(after.get_value("display", "ui_scale", 0)), 125, "the display section was saved")

	# Garbage is a fallback, not a crash.
	var corrupt := ConfigFile.new()
	corrupt.set_value("display", "ui_scale", "huge")
	corrupt.set_value("display", "shadows", "ultra")
	corrupt.set_value("audio", "master", "loud")
	check_eq(corrupt.save(TEST_SETTINGS), OK, "a corrupt file writes")
	var tolerant := GameSettings.new()
	tolerant.settings_path = TEST_SETTINGS
	check_eq(tolerant.load_settings(), OK, "a corrupt file still loads")
	check_eq(tolerant.get_ui_scale(), GameSettings.DEFAULT_UI_SCALE, "a bad int falls back")
	check_eq(String(tolerant.get_shadows()), String(GameSettings.DEFAULT_SHADOWS), "a bad choice falls back")
	check_almost(tolerant.get_master_volume(), GameSettings.DEFAULT_MASTER_VOLUME, 0.001, "a bad volume falls back")

	# Leave the shared buses at their defaults for the rest of the suite.
	tolerant.set_master_volume(GameSettings.DEFAULT_MASTER_VOLUME)
	tolerant.set_sfx_volume(GameSettings.DEFAULT_SFX_VOLUME)
	tolerant.free()
	restored.free()
	_cleanup()


func test_settings_apply_reaches_the_engine() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	# A hermetic world stub, NOT Main.tscn: instancing the whole shell registers
	# every lane service in ServiceLocator and left seven test_scenarios failures
	# behind when this file ran first (bisected: full suite passes without it).
	var sub := SubViewport.new()
	sub.name = "P53WorldViewport"
	root.add_child(sub)
	var world := Node3D.new()
	world.name = "World"
	sub.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	world.add_child(sun)
	var camera := Camera3D.new()
	camera.name = "P53Camera"
	camera.far = 2000.0
	sub.add_child(camera)
	var refs := WorldRefs.new()
	refs.world_viewport = sub
	refs.world = world
	refs.camera = camera
	WorldRefs.current = refs
	# B6: a known root-viewport MSAA, so the restore-on-exit is observable.
	var root_msaa_before: Viewport.MSAA = root.msaa_3d
	root.msaa_3d = Viewport.MSAA_2X

	var settings := _fresh_settings()
	root.add_child(settings)
	# F1: the engine lays the HUD out at the 1600 px design canvas OVER the factor
	# (FU5 measured 1066 x 600 at 150 % on a 1600 and on a 2400 px window), so the
	# clamp is the canvas over the live bar minimum. A window cannot make 150 % fit,
	# and it must not lower the applied scale either: the old window / MIN rule made
	# 100, 125 and 150 % all apply 83 % on a 1024 px window.
	var design := GameSettings.design_size()
	check_almost(
		GameSettings.max_ui_factor(),
		design.x / GameSettings.MIN_LOGICAL_WIDTH,
		0.001,
		"the design canvas caps the factor"
	)
	check_almost(
		GameSettings.applied_factor_for(150), minf(1.5, GameSettings.max_ui_factor()), 0.001,
		"150 % applies as chosen within the canvas cap"
	)
	check_true(GameSettings.max_ui_factor() >= 1.5, "the compact bar lets 150 % apply on the design canvas")
	check_almost(GameSettings.applied_factor_for(80), 0.8, 0.001, "80 % is never clamped")
	check_true(
		GameSettings.applied_factor_for(150) > GameSettings.applied_factor_for(125),
		"150 % is a bigger factor than 125 %"
	)
	check_true(
		GameSettings.factor_for(150, 1024.0) < GameSettings.applied_factor_for(150),
		"the legacy window budget is not what the engine applies"
	)
	check_true(settings.is_tracking_window(), "a resize re-applies the stored scale")
	settings.set_ui_scale(150)
	var expected := GameSettings.applied_factor_for(150)
	check_almost(root.content_scale_factor, expected, 0.001, "150 % applies the live clamp")
	check_true(
		design.x / root.content_scale_factor >= GameSettings.MIN_LOGICAL_WIDTH - 0.5,
		"the applied scale keeps the HUD at the bar's minimum logical width"
	)
	check_eq(settings.get_effective_ui_scale(), roundi(expected * 100.0), "the effective scale is reported")
	check_eq(settings.get_ui_scale(), 150, "the chosen scale is still stored")
	settings.set_ui_scale(80)
	check_almost(root.content_scale_factor, 0.8, 0.001, "80 % reaches the window")

	settings.set_antialiasing(&"8x")
	check_eq(refs.world_viewport.msaa_3d, Viewport.MSAA_8X, "8x MSAA reaches the world viewport")
	check_eq(root.msaa_3d, Viewport.MSAA_8X, "8x MSAA reaches the root viewport")
	settings.set_antialiasing(&"off")
	check_eq(refs.world_viewport.msaa_3d, Viewport.MSAA_DISABLED, "off reaches the world viewport")
	settings.set_draw_distance(600)
	check_almost(refs.camera.far, 600.0, 0.5, "draw distance reaches the camera far plane")
	check_true(sun != null, "the sun exists")
	settings.set_shadows(&"off")
	check_false(sun.shadow_enabled, "shadows off reaches the sun")
	settings.set_shadows(&"high")
	check_true(sun.shadow_enabled, "shadows high reaches the sun")

	settings.set_master_volume(0.4)
	var master := AudioServer.get_bus_index(GameSettings.MASTER_BUS)
	check_true(master >= 0, "the Master bus exists")
	check_almost(
		db_to_linear(AudioServer.get_bus_volume_db(master)), 0.4, 0.01, "master volume reaches its bus"
	)
	var sfx := AudioServer.get_bus_index(GameSettings.SFX_BUS)
	check_true(sfx >= 0, "the SFX bus is created on demand")
	settings.set_sfx_volume(0.0)
	check_true(AudioServer.is_bus_mute(sfx), "a zero SFX volume mutes the bus")

	# Apply-on-load, end to end: the file the setters wrote is read by a NEW instance
	# and reaches the engine with no UI involved. File -> fields and setter -> engine
	# were tested separately above; this is the join a reordered Main could break.
	settings.set_ui_scale(150)
	settings.set_shadows(&"off")
	settings.free()
	check_eq(root.msaa_3d, Viewport.MSAA_2X, "freeing the settings restores the root MSAA")
	var reloaded := GameSettings.new()
	reloaded.settings_path = TEST_SETTINGS
	root.add_child(reloaded)
	check_eq(reloaded.load_settings(), OK, "the saved file loads into a fresh instance")
	check_almost(
		root.content_scale_factor,
		GameSettings.applied_factor_for(150),
		0.001,
		"the saved scale is applied on load"
	)
	check_false(sun.shadow_enabled, "the saved shadow choice is applied on load")
	check_almost(refs.camera.far, 600.0, 0.5, "the saved draw distance is applied on load")
	reloaded.set_master_volume(GameSettings.DEFAULT_MASTER_VOLUME)
	reloaded.set_sfx_volume(GameSettings.DEFAULT_SFX_VOLUME)
	reloaded.set_ui_scale(GameSettings.DEFAULT_UI_SCALE)
	reloaded.free()
	check_eq(root.msaa_3d, Viewport.MSAA_2X, "a second settings instance also restores the root MSAA")
	root.msaa_3d = root_msaa_before
	root.content_scale_factor = 1.0
	WorldRefs.current = null
	refs.free()
	sub.free()
	_cleanup()


## F5: `perf_probe.gd --shots` wrote `content_scale_factor` directly and every shot
## came out 100 %. A scale change moves the viewport, the engine emits `size_changed`,
## and GameSettings re-applies its STORED `ui_scale`. A direct write is therefore lost
## on the next resize; only the setting the HUD reads survives. This pins that
## mechanism; the probe now sets the setting instead of the window property.
func test_a_direct_content_scale_write_is_lost_on_a_resize() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var settings := _fresh_settings()
	root.add_child(settings)
	check_true(settings.set_ui_scale(100), "the stored scale is 100")
	check_true(settings.is_tracking_window(), "the resize handler is connected")
	# A scale write moves the logical viewport, and the engine emits this signal.
	root.content_scale_factor = 1.5
	root.size_changed.emit()
	check_almost(
		root.content_scale_factor,
		GameSettings.applied_factor_for(100),
		0.001,
		"a resize re-applies the stored 100 %, so the direct 150 % write is lost"
	)
	check_true(settings.set_ui_scale(80), "the probe-style setter stores 80")
	root.content_scale_factor = 1.5
	root.size_changed.emit()
	check_almost(root.content_scale_factor, 0.8, 0.001, "the stored 80 % survives the same resize")
	settings.set_ui_scale(GameSettings.DEFAULT_UI_SCALE)
	settings.free()
	root.content_scale_factor = 1.0
	_cleanup()


## B7: the report claimed V-sync's engine path was pinned, but it never called
## DisplayServer. A headless host has no window to set, so this skip is honest; a
## windowed suite run checks the real mode and puts the old one back.
func test_vsync_reaches_display_server() -> void:
	if String(DisplayServer.get_name()) == "headless":
		_skip("V-sync engine path", "headless has no window; run the suite windowed")
		return
	var before := DisplayServer.window_get_vsync_mode()
	var settings := _fresh_settings()
	check_true(settings.set_vsync(false), "V-sync off is accepted")
	check_eq(
		DisplayServer.window_get_vsync_mode(),
		DisplayServer.VSYNC_DISABLED,
		"V-sync off reaches DisplayServer"
	)
	check_true(settings.set_vsync(true), "V-sync on is accepted")
	check_eq(
		DisplayServer.window_get_vsync_mode(),
		DisplayServer.VSYNC_ENABLED,
		"V-sync on reaches DisplayServer"
	)
	DisplayServer.window_set_vsync_mode(before)
	settings.free()
	_cleanup()


# --- audio ------------------------------------------------------------------

func test_audio_cues_fire_on_existing_signals() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var hooks := AudioHooks.new()
	hooks.name = "TestAudioHooks"
	root.add_child(hooks)
	check_eq(hooks.get_loaded_cue_count(), AudioHooks.CUES.size(), "every cue file imports")
	for cue: StringName in AudioHooks.CUES:
		var player := hooks.get_cue_player(cue)
		check_true(player != null and player.stream != null, "%s has a stream" % cue)
		check_eq(player.bus, GameSettings.SFX_BUS, "%s plays on the SFX bus" % cue)

	EventBus.ui_mode_changed.emit(&"build")
	check_eq(hooks.get_cue_count(AudioHooks.CUE_CLICK), 1, "a mode change clicks")
	EventBus.tool_activated.emit(&"roads")
	check_eq(hooks.get_cue_count(AudioHooks.CUE_CLICK), 2, "arming a tool clicks")
	EventBus.hover_changed.emit(null)
	check_eq(hooks.get_cue_count(AudioHooks.CUE_HOVER), 0, "an empty hover is silent")
	EventBus.hover_changed.emit(hooks)
	check_eq(hooks.get_cue_count(AudioHooks.CUE_HOVER), 1, "a real hover ticks")
	var click := hooks.get_cue_player(AudioHooks.CUE_CLICK)
	check_true(click != null and click.playing, "a played cue is playing after the signal")

	EventBus.save_completed.emit(true)
	check_eq(hooks.get_cue_count(AudioHooks.CUE_CONFIRM), 1, "a save confirms")
	EventBus.save_completed.emit(false)
	check_eq(hooks.get_cue_count(AudioHooks.CUE_CANCEL), 1, "a failed save cancels")
	EventBus.tool_deactivated.emit(&"roads")
	check_eq(hooks.get_cue_count(AudioHooks.CUE_CANCEL), 2, "disarming a tool cancels")
	EventBus.insufficient_funds.emit(100, 0)
	check_eq(hooks.get_cue_count(AudioHooks.CUE_CANCEL), 3, "no funds cancels")

	var command := EditorCommand.new()
	command.command_name = &"test"
	EventBus.command_committed.emit(command)
	check_eq(hooks.get_cue_count(AudioHooks.CUE_PLACE), 1, "a commit places")
	EventBus.command_redone.emit(command)
	check_eq(hooks.get_cue_count(AudioHooks.CUE_PLACE), 2, "a redo places again")
	EventBus.command_undone.emit(command)
	check_eq(hooks.get_cue_count(AudioHooks.CUE_UNDO), 1, "an undo sounds different")

	check_true(hooks.get_ambience_player() != null, "the ambience player exists")
	check_true(hooks.get_ambience_player().stream != null, "the ambience loop imports")
	hooks.start_ambience()
	check_true(hooks.is_ambience_playing(), "the ambience loop starts")
	hooks.stop_ambience()
	check_false(hooks.is_ambience_playing(), "the ambience loop stops")

	hooks.enabled = false
	EventBus.ui_mode_changed.emit(&"data")
	check_eq(hooks.get_cue_count(AudioHooks.CUE_CLICK), 3, "a muted hook still counts the cue")
	hooks.free()


func test_every_audio_file_has_a_credit_line() -> void:
	var credits := ""
	if FileAccess.file_exists(AUDIO_CREDITS):
		credits = FileAccess.get_file_as_string(AUDIO_CREDITS)
	check_true(not credits.is_empty(), "assets/audio/CREDITS.md exists and is not empty")
	check_true(credits.contains("CC0-1.0"), "the ledger names a licence")
	var missing: Array[String] = []
	_collect_files(AUDIO_DIR, "wav", missing)
	check_true(missing.size() > 0, "the audio tree ships wav files")
	for path in missing:
		var relative := path.trim_prefix(AUDIO_DIR + "/")
		check_true(credits.contains(relative), "%s has a credit row" % relative)


## B4: a HUD mount calls MusicPlayer.restore() before a test can redirect its path. On
## a windowed run that used to rewrite user://settings.cfg through play_set(). Restore
## is a read now; only a user action saves.
func test_restore_never_writes_the_settings_file() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_MUSIC_SETTINGS))
	var music := MusicPlayer.new()
	music.name = "TestRestoreMusic"
	music.settings_path = TEST_MUSIC_SETTINGS
	music.load_streams = false
	root.add_child(music)
	music.restore()
	check_false(
		FileAccess.file_exists(TEST_MUSIC_SETTINGS),
		"restore() from a missing file does not create one"
	)
	var seed := ConfigFile.new()
	seed.set_value("music", "mode", "off")
	seed.set_value("music", "volume", 0.33)
	check_eq(seed.save(TEST_MUSIC_SETTINGS), OK, "a preferences file is seeded")
	var before := FileAccess.get_file_as_string(TEST_MUSIC_SETTINGS)
	music.restore()
	check_eq(
		FileAccess.get_file_as_string(TEST_MUSIC_SETTINGS),
		before,
		"restore() leaves an existing preferences file byte-identical"
	)
	music.play_set(MusicLibrary.STEADY)
	check_true(
		FileAccess.file_exists(TEST_MUSIC_SETTINGS),
		"a user action still saves"
	)
	check_ne(
		FileAccess.get_file_as_string(TEST_MUSIC_SETTINGS),
		before,
		"the user action changed the file"
	)
	music.free()
	_cleanup()


func test_settings_sheets_apply_on_done() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var real_before := _real_settings_state()
	var hud := (load(HUD_SCENE) as PackedScene).instantiate() as HUDRoot
	root.add_child(hud)
	_isolate_hud_settings(hud)
	var settings := hud.get_settings()
	check_true(settings != null, "the HUD owns a settings node")
	if settings == null:
		hud.free()
		return

	var rows: Array = FlyoutContent.tabs_for(&"settings", FlyoutContent.current_context())[0]["rows"]
	check_eq(rows.size(), 5, "the Game tab keeps its five rows")
	check_eq(String((rows[0] as Dictionary).get("title", "")), "Graphics", "Graphics first")
	check_eq(String((rows[2] as Dictionary).get("title", "")), "Music volume", "music third")
	var display_row: Dictionary = rows[0]
	check_eq(StringName(str(display_row.get("id", ""))), &"display_settings", "Graphics opens a sheet")

	var flyout := hud.get_flyout()
	var modal := hud.get_modal_host()
	flyout.open_with(&"settings")
	flyout.config_requested.emit(&"display_settings", "Graphics", display_row.get("schema", {}))
	check_true(modal.is_open(), "the Graphics sheet opens")
	var sheet := modal.get_config_sheet()
	check_true(sheet != null, "the sheet is mounted")
	if sheet != null:
		check_eq(sheet.get_field_count(), 5, "scale, shadows, AA, draw distance, V-sync")
		var scale_chips := sheet.get_control(&"ui_scale") as ChipGroup
		check_true(scale_chips != null, "the interface scale is a chip group")
		if scale_chips != null:
			scale_chips.select(&"150")
		var shadow_chips := sheet.get_control(&"shadows") as ChipGroup
		if shadow_chips != null:
			shadow_chips.select(&"low")
		(modal.get_action_buttons()[0] as Button).pressed.emit()
		check_eq(settings.get_ui_scale(), 150, "Done applies the interface scale")
		check_eq(String(settings.get_shadows()), "low", "Done applies the shadow quality")

	flyout.config_requested.emit(&"audio_settings", "Sound", rows[1]["schema"])
	var audio_sheet := modal.get_config_sheet()
	check_true(audio_sheet != null, "the Sound sheet opens")
	if audio_sheet != null:
		var master := audio_sheet.get_control(&"master_volume") as HSlider
		check_true(master != null, "the master volume is a slider")
		if master != null:
			master.value = 0.25
		(modal.get_action_buttons()[0] as Button).pressed.emit()
		check_almost(settings.get_master_volume(), 0.25, 0.001, "Done applies the master volume")

	# Restore the shared buses and the window scale, then prove the file kept it.
	var saved := ConfigFile.new()
	check_eq(saved.load(TEST_SETTINGS), OK, "the sheet result was saved")
	check_eq(int(saved.get_value("display", "ui_scale", 0)), 150, "the saved scale is the chosen one")
	settings.set_master_volume(GameSettings.DEFAULT_MASTER_VOLUME)
	settings.set_sfx_volume(GameSettings.DEFAULT_SFX_VOLUME)
	settings.set_ui_scale(GameSettings.DEFAULT_UI_SCALE)
	settings.set_shadows(GameSettings.DEFAULT_SHADOWS)
	hud.free()
	root.content_scale_factor = 1.0
	check_eq(_real_settings_state(), real_before, "the user's settings.cfg was not touched")
	_cleanup()


# --- UI scale audit ---------------------------------------------------------

func test_hud_layout_survives_eighty_and_one_fifty_percent() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var real_before := _real_settings_state()
	var packed := load(HUD_SCENE) as PackedScene
	if packed == null:
		check_true(false, "HUDRoot.tscn loads")
		return
	var hud := packed.instantiate() as HUDRoot
	root.add_child(hud)
	_isolate_hud_settings(hud)
	# The audit activates a tool below, and AudioHooks would play a cue on the dummy
	# driver and leak the playback at exit. A muted hook still counts the cue.
	var audio := hud.get_audio_hooks()
	if audio != null:
		audio.enabled = false
	# The HUD is anchored full rect with grow BOTH; pin it so a logical size taller
	# than the window does not shift the whole layout.
	hud.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	hud.grow_horizontal = Control.GROW_DIRECTION_END
	hud.grow_vertical = Control.GROW_DIRECTION_END

	# ToolOptionsBar is mounted by InteractionRoot at runtime, not by HUDRoot.tscn.
	# Mount it here with a stub tool so the audit measures the panel that used to sit
	# inside the flyout's tab row (P5.3 check B2).
	var tool := StubTool.new()
	tool.tool_id = &"perf_stub"
	tool.display_name = "Perf"
	root.add_child(tool)
	check_true(ToolService.activate_tool(tool), "the audit tool activates")
	var packed_bar := load("res://ui/ToolOptionsBar.tscn") as PackedScene
	check_true(packed_bar != null, "ToolOptionsBar.tscn loads")
	var tool_bar: Control = null
	if packed_bar != null:
		tool_bar = packed_bar.instantiate() as Control
		hud.add_child(tool_bar)
	# Make the map legend chip visible: the live bar is ~110 px wider with an active
	# overlay's legend (FU5: 1206 px with it, 1096 without), and that is the width a
	# chosen scale must hold. A lane root would register a real provider; the audit
	# needs only one that answers with a heatmap.
	var image := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.30, 0.66, 0.42))
	var provider := StubHeatmapProvider.new()
	provider.texture = ImageTexture.create_from_image(image)
	OverlayService.register_provider(AUDIT_OVERLAY, provider)
	OverlayService.set_overlay(AUDIT_OVERLAY, true)
	var legend := hud.get_overlay_legend()
	check_true(legend != null and legend.visible, "the overlay legend chip is visible in the audit")
	if legend != null:
		legend.update_minimum_size()
	hud.get_mini_map().update_minimum_size()
	var bar := hud.get_bottom_bar()
	bar.update_minimum_size()
	# The constant's rationale is a measurement. Print it so the gate log carries the
	# number the report quotes, and a wider bar fails a check instead of drifting.
	# MIN_LOGICAL_WIDTH holds the COMPACT row (icon-only mode buttons): the bar
	# switches to it itself when the labelled row does not fit.
	var bar_min := bar.get_compact_minimum_width()
	var bar_full := bar.get_full_minimum_width()
	print(
		"PERF  live bottom bar minimum %.0f px compact, %.0f px full, with the legend chip  MIN_LOGICAL_WIDTH %.0f" % [
			bar_min, bar_full, GameSettings.MIN_LOGICAL_WIDTH
		]
	)
	check_lt(bar_min, bar_full, "the compact row is narrower than the labelled one")
	check_true(
		bar_min <= GameSettings.MIN_LOGICAL_WIDTH + 1.0,
		"MIN_LOGICAL_WIDTH holds the live bar (%.0f <= %.0f)" % [
			bar_min, GameSettings.MIN_LOGICAL_WIDTH
		]
	)

	# The live path, not only the shared function: each offered scale is applied by
	# the HUD's own GameSettings and the layout is measured at the factor the ENGINE
	# got, so a regression in `_apply_ui_scale` (not just in the helper) fails here.
	# The engine lays the HUD out at the design canvas OVER the factor (FU5: 1600 x
	# 900 at 100 % on a 2400 px window, 1066 x 600 at 150 %), never window / factor.
	# A 150 % that clips the bar fails here; the window width does not enter.
	var design := GameSettings.design_size()
	var settings := hud.get_settings()
	check_true(settings != null, "the HUD owns a GameSettings")
	if settings != null:
		for percent: int in [GameSettings.UI_SCALE_MIN, 100, 125, GameSettings.UI_SCALE_MAX]:
			settings.set_ui_scale(percent)
			var factor: float = root.content_scale_factor
			var logical := design / factor
			var label := "%d %% (%.3f, %.0f x %.0f logical)" % [
				percent, factor, logical.x, logical.y
			]
			hud.size = logical
			hud.layout_for_size(logical)
			check_almost(
				factor,
				GameSettings.applied_factor_for(percent),
				0.001,
				"%s: GameSettings applied the shared clamp" % label
			)
			check_true(
				logical.x >= bar_min - 1.0,
				"%s: the HUD is not narrower than the live bar (%.0f of %.0f)" % [
					label, logical.x, bar_min
				]
			)
			_audit_layout(hud, bar, logical, label, tool_bar)
			check_eq(
				bar.is_compact(), bar_full > logical.x + 0.5,
				"%s: the bar is compact exactly when the labelled row does not fit" % label
			)
		check_almost(
			GameSettings.applied_factor_for(GameSettings.UI_SCALE_MAX),
			float(GameSettings.UI_SCALE_MAX) / 100.0, 0.001,
			"the largest offered scale applies as chosen, not capped"
		)

	OverlayService.set_overlay(AUDIT_OVERLAY, false)
	OverlayService.unregister_provider(AUDIT_OVERLAY)
	hud.free()
	ToolService.deactivate()
	tool.free()
	root.content_scale_factor = 1.0
	check_eq(_real_settings_state(), real_before, "the user's settings.cfg was not touched")
	_cleanup()


## The per-layout checks the scale audit runs at every offered percent: the bar spans
## the width and sits on the edge, the flyout clears it, the top chrome and the toasts
## fit, and the tool options bar docks clear of both. One helper keeps every case on
## the same checks.
func _audit_layout(
	hud: HUDRoot, bar: BottomBar, logical: Vector2, label: String, tool_bar: Control
) -> void:
	var flyout := hud.get_flyout()
	var chip := hud.get_chip()
	var utility := hud.get_utility_bar()
	flyout.finish_transition()
	check_almost(bar.size.x, logical.x, 1.0, "%s: the bar spans the width" % label)
	check_almost(bar.position.y + bar.size.y, logical.y, 1.0, "%s: the bar sits on the edge" % label)
	check_true(
		flyout.get_target_position().y + FlyoutDrawer.HEIGHT <= bar.position.y + 1.0,
		"%s: the flyout clears the bar" % label
	)
	check_true(
		chip.position.x + chip.size.x <= utility.position.x + 1.0,
		"%s: the chip and the utility bar do not overlap" % label
	)
	# Combined minimum size is what the content needs: more than the slot means
	# clipped text or a squeezed module, which is exactly the audit's failure.
	check_true(
		bar.get_combined_minimum_size().x <= bar.size.x + 1.0,
		"%s: the bottom bar content fits (needs %.0f of %.0f)" % [
			label, bar.get_combined_minimum_size().x, bar.size.x
		]
	)
	check_true(
		chip.get_combined_minimum_size().x + utility.get_combined_minimum_size().x <= logical.x + 1.0,
		"%s: the top chrome fits" % label
	)
	check_true(
		hud.get_toast_stack().size.x <= logical.x - 2.0 * 24.0 + 1.0,
		"%s: toasts fit between the edges" % label
	)
	check_true(flyout.get_position().y >= 0.0, "%s: the flyout stays on screen" % label)
	if tool_bar != null:
		tool_bar.call("_place")
		var tool_rect := _tool_bar_rect(tool_bar)
		var flyout_rect := Rect2(flyout.get_target_position(), flyout.size)
		check_true(tool_bar.visible, "%s: the tool options bar is visible" % label)
		check_true(
			tool_rect.size.x > 0.0 and tool_rect.size.y > 0.0,
			"%s: the tool options bar has a rect" % label
		)
		check_false(
			tool_rect.intersects(flyout_rect),
			"%s: the tool options bar and the flyout do not overlap (bar %s, flyout %s)" % [
				label, tool_rect, flyout_rect
			]
		)
		check_false(
			tool_rect.intersects(bar.get_global_rect()),
			"%s: the tool options bar and the bottom bar do not overlap" % label
		)
		check_true(tool_rect.position.y >= 0.0, "%s: the tool options bar stays on screen" % label)
		check_true(
			tool_rect.position.x >= 0.0 and tool_rect.end.x <= logical.x + 1.0,
			"%s: the tool options bar fits horizontally" % label
		)


# --- perf -------------------------------------------------------------------

## Advisory harness: it prints a table and warns when a budget is exceeded, but a
## slow machine must not fail the gate (skills/08 §7).
func test_perf_harness_prints_a_table() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var container := Node3D.new()
	container.name = "PerfHarness"
	root.add_child(container)

	var box := BoxMesh.new()
	var rows: Array[Dictionary] = []
	rows.append(_measure("200 MeshInstance3D", 200, func(index: int) -> void:
		var instance := MeshInstance3D.new()
		instance.mesh = box
		instance.position = Vector3(float(index % 20) * 2.0, 0.0, float(index / 20) * 2.0)
		container.add_child(instance)
	))
	for child in container.get_children():
		child.free()

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = box
	multimesh.instance_count = 200
	var multimesh_instance := MultiMeshInstance3D.new()
	multimesh_instance.multimesh = multimesh
	container.add_child(multimesh_instance)
	rows.append(_measure("200 MultiMesh transforms", 200, func(index: int) -> void:
		var transform := Transform3D(Basis(), Vector3(float(index % 20) * 2.0, 0.0, float(index / 20) * 2.0))
		multimesh.set_instance_transform(index, transform)
	))
	container.free()

	print("PERF  %-30s %10s %10s" % ["harness", "total_us", "per_item_us"])
	for row in rows:
		print("PERF  %-30s %10d %10.2f" % [
			String(row["label"]), int(row["usec"]), float(row["usec"]) / float(maxi(int(row["count"]), 1))
		])
	check_eq(rows.size(), 2, "the table has one row per measured path")
	for row in rows:
		check_true(int(row["usec"]) > 0, "%s took measurable time" % String(row["label"]))
	check_true(int(rows[0]["count"]) == 200, "the row records its item count")

	# Advisory budget from skills/00 §4: per-object scene-tree churn is the killer.
	var per_item := float(rows[0]["usec"]) / 200.0
	if per_item > 100.0:
		push_warning("PERF  MeshInstance3D creation %.1f µs/object exceeds the advisory 100 µs" % per_item)


func _measure(label: String, count: int, step: Callable) -> Dictionary:
	var started := Time.get_ticks_usec()
	for i in count:
		step.call(i)
	return {"label": label, "count": count, "usec": Time.get_ticks_usec() - started}


# --- export -----------------------------------------------------------------

func test_export_presets_cover_windows_and_linux() -> void:
	var text := ""
	if FileAccess.file_exists(EXPORT_PRESETS):
		text = FileAccess.get_file_as_string(EXPORT_PRESETS)
	check_true(not text.is_empty(), "export_presets.cfg exists")
	check_true(text.contains("platform=\"Windows Desktop\""), "a Windows Desktop preset exists")
	check_true(text.contains("platform=\"Linux\""), "a Linux preset exists")
	check_true(text.contains("build/blockscape.exe"), "the Windows preset writes build/blockscape.exe")
	check_true(text.contains("binary_format/architecture=\"x86_64\""), "the presets target x86_64")


## The artifact only exists when the pinned engine's export templates are installed.
## Without it the check is NOT RUN: a named skip, never a green assertion about the
## preset (P5.3 check B1). With it, the binary must be larger than 50 MB.
func test_export_artifact_exists_and_is_large() -> void:
	if not FileAccess.file_exists(EXPORT_BINARY):
		_skip(
			"export artifact",
			"build/blockscape.exe is absent (export templates for 4.8-beta3 are not installed; see P5.3.report.md)"
		)
		return
	var file := FileAccess.open(EXPORT_BINARY, FileAccess.READ)
	check_true(file != null, "the exported binary opens")
	if file == null:
		return
	var bytes := file.get_length()
	file.close()
	check_true(bytes > MIN_EXPORT_BYTES, "the exported binary is larger than 50 MB (got %d bytes)" % bytes)


# --- helpers ----------------------------------------------------------------

## ToolOptionsBar exposes get_bar_rect() for the overlap audit; a bar without it is
## measured through its Panel child, so the check tests a rectangle and not an API
## name. An empty rect fails the size assertion instead of skipping the check.
func _tool_bar_rect(tool_bar: Control) -> Rect2:
	if tool_bar.has_method("get_bar_rect"):
		var rect: Rect2 = tool_bar.call("get_bar_rect")
		return rect
	if tool_bar.get_child_count() > 0:
		var panel := tool_bar.get_child(0) as Control
		if panel != null:
			return panel.get_global_rect()
	return Rect2()


func _collect_files(directory_path: String, extension: String, out: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		return
	for file_name in directory.get_files():
		if file_name.ends_with("." + extension):
			out.append(directory_path.path_join(file_name))
	for subdirectory in directory.get_directories():
		_collect_files(directory_path.path_join(subdirectory), extension, out)
