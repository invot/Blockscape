extends "res://tests/TestCase.gd"
## Background music: the catalogue, the player's state machine, persistence, the
## Settings tabs and the HUD wiring. Streams are only decoded in one test, which
## proves a real file imports and plays.

const HUD_SCENE := "res://ui/HUDRoot.tscn"
## Per-process file name: two lanes can run scripts/test.sh in this checkout at the
## same time and both write user://, so a shared settings file made the persistence
## test read the other process's state.
var TEST_SETTINGS := "user://test_music_settings_%d.cfg" % OS.get_process_id()


func _player() -> MusicPlayer:
	var player := MusicPlayer.new()
	player.load_streams = false
	player.settings_path = TEST_SETTINGS
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	return player


func _cleanup(player: MusicPlayer) -> void:
	player.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))


func test_every_file_in_music_is_catalogued_once() -> void:
	var files := PackedStringArray()
	for file_name in DirAccess.get_files_at(MusicLibrary.DIR):
		if file_name.ends_with(MusicLibrary.EXTENSION):
			files.append(file_name.trim_suffix(MusicLibrary.EXTENSION))
	check_true(files.size() > 0, "res://music has songs")
	for title in files:
		check_true(MusicLibrary.has_track(title), "%s is in a set" % title)
	for title: String in MusicLibrary.TRACKS:
		check_true(files.has(title), "%s exists on disk" % title)
		check_true(MusicLibrary.is_energy(MusicLibrary.energy_of(title)), "%s has a known energy" % title)
		check_true(MusicLibrary.length_of(title) > 0, "%s has a length" % title)
	var total := 0
	for energy in MusicLibrary.ENERGIES:
		var count := MusicLibrary.tracks_for(energy).size()
		check_true(count >= 5, "%s set has at least five tracks" % energy)
		total += count
	check_eq(total, MusicLibrary.TRACKS.size(), "the three sets partition the library")
	check_eq(MusicLibrary.ENERGIES.size(), 3, "three energy levels")
	check_eq(MusicLibrary.format_length(207), "3:27", "length format")


func test_set_mode_deals_every_track_before_repeating() -> void:
	var player := _player()
	check_true(player.play_set(MusicLibrary.CALM), "a known set starts")
	check_eq(player.get_mode(), MusicPlayer.Mode.SET, "set mode")
	var deck := MusicLibrary.tracks_for(MusicLibrary.CALM)
	var seen := {}
	seen[player.get_track()] = true
	for i in deck.size() - 1:
		player.skip()
		seen[player.get_track()] = true
		check_eq(MusicLibrary.energy_of(player.get_track()), MusicLibrary.CALM, "skip stays in the set")
	check_eq(seen.size(), deck.size(), "one full pass plays every calm track once")
	var last := player.get_track()
	player.skip()
	check_ne(player.get_track(), last, "a reshuffle never repeats the song that just ended")
	check_false(player.play_set(&"loud"), "an unknown set is refused")
	check_eq(player.get_energy(), MusicLibrary.CALM, "a refusal keeps the current set")
	_cleanup(player)


func test_track_mode_loops_one_song_and_stop_silences() -> void:
	var player := _player()
	check_true(player.play_track("Crowd Hammer"), "a known track starts")
	check_eq(player.get_mode(), MusicPlayer.Mode.TRACK, "track mode")
	check_eq(player.get_energy(), MusicLibrary.UPBEAT, "the track's set is remembered")
	player.skip()
	check_eq(player.get_track(), "Crowd Hammer", "a looped track restarts itself")
	check_true(player.is_playing_track("Crowd Hammer"), "is_playing_track")
	check_false(player.play_track("Not a song"), "an unknown track is refused")
	player.stop()
	check_eq(player.get_mode(), MusicPlayer.Mode.OFF, "stop turns music off")
	check_eq(player.get_track(), "", "nothing plays after stop")
	_cleanup(player)


func test_choice_and_volume_persist() -> void:
	var player := _player()
	player.play_track("Minima")
	player.set_volume(0.25)
	player.free()

	var restored := MusicPlayer.new()
	restored.load_streams = false
	restored.settings_path = TEST_SETTINGS
	restored.restore()
	check_eq(restored.get_mode(), MusicPlayer.Mode.TRACK, "track mode survives a restart")
	check_eq(restored.get_track(), "Minima", "the chosen track survives a restart")
	check_almost(restored.get_volume(), 0.25, 0.001, "volume survives a restart")
	restored.play_set(MusicLibrary.UPBEAT)
	restored.free()

	var again := MusicPlayer.new()
	again.load_streams = false
	again.settings_path = TEST_SETTINGS
	again.restore()
	check_true(again.is_playing_set(MusicLibrary.UPBEAT), "set mode survives a restart")
	again.stop()
	again.free()

	var silent := MusicPlayer.new()
	silent.load_streams = false
	silent.settings_path = TEST_SETTINGS
	silent.restore()
	check_eq(silent.get_mode(), MusicPlayer.Mode.OFF, "off survives a restart")
	_cleanup(silent)

	var fresh := _player()
	fresh.restore()
	check_true(fresh.is_playing_set(MusicPlayer.DEFAULT_ENERGY), "a first run starts the default set")
	_cleanup(fresh)


func test_music_tabs_list_each_set_and_track() -> void:
	var tabs := FlyoutContent.tabs_for(&"settings", {})
	check_eq(tabs.size(), 4, "Game + Calm + Steady + Upbeat")
	for i in MusicLibrary.ENERGIES.size():
		var energy: StringName = MusicLibrary.ENERGIES[i]
		var tab: Dictionary = tabs[i + 1]
		var rows: Array = tab["rows"] as Array
		var titles := MusicLibrary.tracks_for(energy)
		var columns := 1 + ceili(
			(titles.size() - (FlyoutContent.MUSIC_ROWS_PER_COLUMN - 1))
			/ float(FlyoutContent.MUSIC_ROWS_PER_COLUMN)
		)
		check_eq(rows.size(), columns + 1, "%s: song columns + credit" % energy)
		var head: Dictionary = rows[0]
		check_eq(StringName(str(head.get("kind", ""))), &"list", "%s: compact list rows" % energy)
		var controls: Array = head.get("controls", []) as Array
		check_eq(
			StringName(str((controls[0] as Dictionary).get("id", ""))),
			StringName(FlyoutContent.MUSIC_SET_PREFIX + String(energy)),
			"%s: the first control shuffles the set" % energy
		)
		var listed: Array[String] = []
		for r in range(0, rows.size() - 1):
			var items: Array = (rows[r] as Dictionary).get("items", []) as Array
			check_true(items.size() <= FlyoutContent.MUSIC_ROWS_PER_COLUMN, "%s: short columns" % energy)
			for item in items:
				var entry: Dictionary = item
				check_eq(
					StringName(str(entry.get("id", ""))),
					StringName(FlyoutContent.MUSIC_TRACK_PREFIX + String(entry.get("label", ""))),
					"%s: each song row plays that song" % energy
				)
				listed.append(String(entry.get("label", "")))
		check_eq(listed.size(), titles.size(), "%s: every song is listed once" % energy)
		check_eq(
			String((rows[rows.size() - 1] as Dictionary).get("text", "")),
			MusicLibrary.ATTRIBUTION,
			"%s: CC BY attribution is shown" % energy
		)

	var playing := FlyoutContent.tabs_for(&"settings", {
		"music": {"mode": "track", "energy": "calm", "track": "Minima", "volume": 0.4},
	})
	var game_rows: Array = playing[0]["rows"] as Array
	check_almost(float((game_rows[2] as Dictionary).get("current", 0.0)), 0.4, 0.001, "slider shows volume")
	check_true(String((game_rows[2] as Dictionary).get("description", "")).contains("Minima"), "now playing")
	var calm_rows: Array = playing[1]["rows"] as Array
	var minima_row: Dictionary = {}
	for row in calm_rows:
		for item in (row as Dictionary).get("items", []):
			if String((item as Dictionary).get("label", "")) == "Minima":
				minima_row = item
	check_true(bool(minima_row.get("active", false)), "the playing track is marked")


func test_hud_routes_music_actions_and_volume() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var hud := (load(HUD_SCENE) as PackedScene).instantiate() as HUDRoot
	root.add_child(hud)
	var music := hud.get_music_player()
	check_true(music != null, "the HUD owns a music player")
	if music == null:
		hud.free()
		return
	check_eq(MusicPlayer.current, music, "MusicPlayer.current points at the HUD's player")
	check_eq(music.get_mode(), MusicPlayer.Mode.OFF, "headless never auto-starts music")
	music.load_streams = false
	music.settings_path = TEST_SETTINGS

	var previous_mode := GameState.mode
	GameState.set_mode(GameState.Mode.SETTINGS)
	var flyout := hud.get_flyout()
	flyout.action_requested.emit(StringName(FlyoutContent.MUSIC_SET_PREFIX + "upbeat"))
	check_true(music.is_playing_set(MusicLibrary.UPBEAT), "Play set reaches the player")
	flyout.action_requested.emit(StringName(FlyoutContent.MUSIC_TRACK_PREFIX + "Decline"))
	check_true(music.is_playing_track("Decline"), "Play on a track reaches the player")
	flyout.action_requested.emit(FlyoutContent.MUSIC_STOP)
	check_eq(music.get_mode(), MusicPlayer.Mode.OFF, "Stop reaches the player")

	# HUD v2 (HV2.1): Settings > Music holds the volume and every set's tracks.
	check_true(flyout.select_tab(&"music"), "Settings has Music")
	var slider := flyout.get_setting_control(&"music_volume") as HSlider
	check_true(slider != null, "Music has a wired volume slider")
	if slider != null:
		slider.value = 0.3
		check_almost(music.get_volume(), 0.3, 0.001, "the slider sets the volume")

	check_true(
		flyout.get_action_button(StringName(FlyoutContent.MUSIC_TRACK_PREFIX + "Minima")) != null,
		"Music has a Play button per Calm track"
	)

	GameState.set_mode(previous_mode)
	hud.free()
	check_true(MusicPlayer.current == null, "freeing the HUD clears MusicPlayer.current")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))


func test_a_real_track_imports_and_plays() -> void:
	var stream := load(MusicLibrary.path_for("Take a Chance")) as AudioStream
	check_true(stream != null, "an mp3 in res://music imports as an AudioStream")
	if stream != null:
		check_almost(stream.get_length(), float(MusicLibrary.length_of("Take a Chance")), 1.5, "catalogued length matches")
	var root := get_tree_root()
	if root == null:
		return
	var player := MusicPlayer.new()
	player.settings_path = TEST_SETTINGS
	root.add_child(player)
	player.play_track("Take a Chance")
	var stream_player := player.get_node("Stream") as AudioStreamPlayer
	check_true(stream_player.stream != null, "the player loaded the stream")
	check_true(stream_player.playing, "the stream is playing")
	player.stop()
	check_false(stream_player.playing, "stop stops the stream")
	_cleanup(player)
