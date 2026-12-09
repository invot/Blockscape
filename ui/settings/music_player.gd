class_name MusicPlayer
extends Node
## Background music. Plays one of three things, chosen in Settings:
##   SET    shuffle through every track of one energy set, no immediate repeats
##   TRACK  one chosen track, looped
##   OFF    silence
##
## HUDRoot owns the single instance and exposes it as MusicPlayer.current, so the
## flyout reads its state without a ServiceLocator key (contract §9 stays frozen).
## The choice and volume persist in user://settings.cfg (a preferences file, not a
## save game); a fresh install starts on the Steady set.

signal playback_changed

enum Mode { OFF, SET, TRACK }

const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "music"
const DEFAULT_ENERGY := MusicLibrary.STEADY
const DEFAULT_VOLUME := 0.6

## The live player, or null before HUDRoot builds one.
static var current: MusicPlayer = null

var settings_path := SETTINGS_PATH
## Tests set this false so state changes never decode an mp3.
var load_streams := true
## Restore is a read: a HUD mount must not rewrite the player's preferences before a
## test can redirect the path (P5.3 check B4, windowed). User actions still save.
var _restoring := false

var _mode := Mode.OFF
var _energy: StringName = DEFAULT_ENERGY
var _track := ""
var _volume := DEFAULT_VOLUME
var _queue := PackedStringArray()
var _rng := RandomNumberGenerator.new()
var _player: AudioStreamPlayer = null


func _init() -> void:
	_rng.randomize()
	_player = AudioStreamPlayer.new()
	_player.name = "Stream"
	add_child(_player)
	_player.finished.connect(_on_finished)
	_apply_volume()


func _enter_tree() -> void:
	if current == null or not is_instance_valid(current):
		current = self


func _exit_tree() -> void:
	if current == self:
		current = null


# --- state ------------------------------------------------------------------

func get_mode() -> Mode:
	return _mode


func get_energy() -> StringName:
	return _energy


## The title playing now, or "" when off.
func get_track() -> String:
	return _track


func get_volume() -> float:
	return _volume


func is_playing_set(energy: StringName) -> bool:
	return _mode == Mode.SET and _energy == energy


func is_playing_track(title: String) -> bool:
	return _mode != Mode.OFF and _track == title


# --- commands ---------------------------------------------------------------

## Shuffle one energy set. Starting the set already playing keeps the current song.
func play_set(energy: StringName) -> bool:
	if not MusicLibrary.is_energy(energy):
		push_warning("MusicPlayer.play_set(): unknown energy '%s'." % energy)
		return false
	if is_playing_set(energy) and not _track.is_empty():
		return true
	_mode = Mode.SET
	_energy = energy
	_queue = PackedStringArray()
	_start(_next_from_queue())
	save_settings()
	return true


## Loop one track until the player picks something else.
func play_track(title: String) -> bool:
	if not MusicLibrary.has_track(title):
		push_warning("MusicPlayer.play_track(): unknown track '%s'." % title)
		return false
	_mode = Mode.TRACK
	_energy = MusicLibrary.energy_of(title)
	_start(title)
	save_settings()
	return true


## Skip to the next song of the set (or restart the looped track).
func skip() -> void:
	match _mode:
		Mode.SET:
			_start(_next_from_queue())
		Mode.TRACK:
			_start(_track)


func stop() -> void:
	_mode = Mode.OFF
	_track = ""
	_queue = PackedStringArray()
	_player.stop()
	_player.stream = null
	save_settings()
	playback_changed.emit()


## 0..1, applied on a perceptual curve.
func set_volume(value: float) -> void:
	_volume = clampf(value, 0.0, 1.0)
	_apply_volume()
	save_settings()


# --- persistence ------------------------------------------------------------

func save_settings() -> void:
	if _restoring:
		return
	var config := ConfigFile.new()
	config.load(settings_path) # keep other sections; a missing file is fine
	config.set_value(SECTION, "mode", ["off", "set", "track"][_mode])
	config.set_value(SECTION, "energy", String(_energy))
	config.set_value(SECTION, "track", _track if _mode == Mode.TRACK else "")
	config.set_value(SECTION, "volume", _volume)
	var error := config.save(settings_path)
	if error != OK:
		push_warning("MusicPlayer: could not save %s (%d)." % [settings_path, error])


## Restore the last choice and start it. A first run starts the default set.
## Reading preferences must not write them: `play_set`/`play_track` save, and on a
## windowed HUD mount this runs before a test can point the player at a temp file.
func restore() -> void:
	_restoring = true
	var config := ConfigFile.new()
	var mode := "set"
	var energy := String(DEFAULT_ENERGY)
	var track := ""
	if config.load(settings_path) == OK:
		mode = str(config.get_value(SECTION, "mode", mode))
		energy = str(config.get_value(SECTION, "energy", energy))
		track = str(config.get_value(SECTION, "track", track))
		var stored: Variant = config.get_value(SECTION, "volume", DEFAULT_VOLUME)
		if stored is float or stored is int:
			_volume = clampf(float(stored), 0.0, 1.0)
	_apply_volume()
	match mode:
		"off":
			_mode = Mode.OFF
			if MusicLibrary.is_energy(StringName(energy)):
				_energy = StringName(energy)
			playback_changed.emit()
		"track":
			if not play_track(track):
				play_set(DEFAULT_ENERGY)
		_:
			if not play_set(StringName(energy)):
				play_set(DEFAULT_ENERGY)
	_restoring = false


# --- internals --------------------------------------------------------------

func _start(title: String) -> void:
	_track = title
	if load_streams and not title.is_empty():
		var stream := load(MusicLibrary.path_for(title)) as AudioStream
		if stream == null:
			push_warning("MusicPlayer: cannot load '%s'." % MusicLibrary.path_for(title))
		_player.stream = stream
		if stream != null:
			_player.play()
	playback_changed.emit()


## Deal the set out in a shuffled order; a reshuffle never repeats the song that
## just ended, unless the set has only one track.
func _next_from_queue() -> String:
	if _queue.is_empty():
		var deck := MusicLibrary.tracks_for(_energy)
		for i in range(deck.size() - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var held := deck[i]
			deck[i] = deck[j]
			deck[j] = held
		if deck.size() > 1 and deck[0] == _track:
			var first := deck[0]
			deck[0] = deck[deck.size() - 1]
			deck[deck.size() - 1] = first
		_queue = deck
	if _queue.is_empty():
		return ""
	var title := _queue[0]
	_queue.remove_at(0)
	return title


func _on_finished() -> void:
	skip()


func _apply_volume() -> void:
	if _player == null:
		return
	# Squared for a curve closer to perceived loudness; 0 is a true mute.
	var gain := _volume * _volume
	_player.volume_db = -80.0 if gain <= 0.0001 else linear_to_db(gain)
