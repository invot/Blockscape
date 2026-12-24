class_name AudioHooks
extends Node
## UI, build and ambience audio (P5.3 item 3). One player per cue, because a click
## during an undo must not cut the undo; ambience is a separate looping player.
##
## Every cue hangs off a signal that already exists (contract §3), so no lane gains
## an audio dependency:
##   click    ui_mode_changed, tool_activated, overlay_toggled, action_requested
##   hover    hover_changed, only when a target is actually hovered
##   confirm  save_completed(true)
##   cancel   save_completed(false), tool_deactivated, insufficient_funds
##   place    command_committed, command_redone
##   undo     command_undone
##
## Build feedback (CR-105): PresentationService.feedback_posted sounds in the material of the
## change. It replaces the general place or undo sound of a command in the same frame.
##
## Missing or unimported files are a warning, never a crash: a trimmed build runs
## silently. Counters increment on every cue regardless of the audio device, which
## is what the headless test asserts.

const CUE_CLICK := &"click"
const CUE_HOVER := &"hover"
const CUE_CONFIRM := &"confirm"
const CUE_CANCEL := &"cancel"
const CUE_PLACE := &"place"
const CUE_UNDO := &"undo"

const CUES := {
	CUE_CLICK: "res://assets/audio/ui/ui_click.wav",
	CUE_HOVER: "res://assets/audio/ui/ui_hover.wav",
	CUE_CONFIRM: "res://assets/audio/ui/ui_confirm.wav",
	CUE_CANCEL: "res://assets/audio/ui/ui_cancel.wav",
	CUE_PLACE: "res://assets/audio/build/build_place.wav",
	CUE_UNDO: "res://assets/audio/build/build_undo.wav",
}
const AMBIENCE_PATH := "res://assets/audio/ambience/ambience_city_day.wav"
const AMBIENCE_DB := -24.0

const BuildAudio := preload("res://assets/audio/build-mode/build_audio.gd")
const CueGate := preload("res://assets/build_mode/bm10_3_a/cue_gate.gd")
const BIRDS := &"birds"
const AMBIENCE_FADE_SECONDS := 1.5
const SILENT_DB := -60.0

## False mutes playback but keeps the counters, so a test can prove the wiring
## without an audio device.
var enabled := true

var _players: Dictionary = {}
var _counts: Dictionary = {}
var _ambience: AudioStreamPlayer = null
var _warned: Dictionary = {}
var _voices: Array[AudioStreamPlayer] = []
var _gate := CueGate.new()
var _built_at := -1        ## the frame of the latest build sound
var _general: StringName = &"" ## a place or undo sound waiting for the end of this frame
var _beds: Dictionary = {} ## bed -> AudioStreamPlayer, in place of the city loop
var _birds_tween: Tween = null
var _presentation: PresentationService = null


func _ready() -> void:
	_build()
	_connect_signals()
	_build_voices()
	if String(DisplayServer.get_name()) != "headless":
		start_ambience()


func _build() -> void:
	# The SFX bus is created by GameSettings normally; create it here too so audio
	# works when the HUD never built a settings node (tests, trimmed builds).
	GameSettings.ensure_bus(GameSettings.SFX_BUS)
	for cue: StringName in CUES:
		var player := AudioStreamPlayer.new()
		player.name = "Cue_%s" % String(cue).capitalize()
		player.bus = GameSettings.SFX_BUS
		player.stream = _load_stream(String(CUES[cue]))
		add_child(player)
		_players[cue] = player
		_counts[cue] = 0
	_ambience = AudioStreamPlayer.new()
	_ambience.name = "Ambience"
	_ambience.bus = GameSettings.MASTER_BUS
	_ambience.volume_db = AMBIENCE_DB
	var stream := _load_stream(AMBIENCE_PATH)
	if stream is AudioStreamWAV:
		# A plain PCM import carries no loop; the generator makes a seam-free file.
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
	_ambience.stream = stream
	add_child(_ambience)


func _connect_signals() -> void:
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	EventBus.tool_activated.connect(_on_tool_activated)
	EventBus.tool_deactivated.connect(_on_tool_deactivated)
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	EventBus.action_requested.connect(_on_action_requested)
	EventBus.hover_changed.connect(_on_hover_changed)
	EventBus.save_completed.connect(_on_save_completed)
	EventBus.insufficient_funds.connect(_on_insufficient_funds)
	EventBus.command_committed.connect(_on_command_committed)
	EventBus.command_redone.connect(_on_command_committed)
	EventBus.command_undone.connect(_on_command_undone)


func _exit_tree() -> void:
	if _presentation != null and is_instance_valid(_presentation):
		_presentation.feedback_posted.disconnect(_on_feedback)
		_presentation.look_changed.disconnect(_on_look_changed)
	_presentation = null


func _build_voices() -> void:
	for index in BuildAudio.MAX_VOICES:
		var player := AudioStreamPlayer.new()
		player.name = "Build_%d" % index
		player.bus = BuildAudio.BUS
		add_child(player)
		_voices.append(player)
	for bed: StringName in BuildAudio.AMBIENCE:
		var stream := _load_stream(BuildAudio.DIR + "amb_%s.ogg" % bed)
		if stream == null:
			continue
		var player := AudioStreamPlayer.new()
		player.name = "Ambience_%s" % bed
		player.bus = BuildAudio.BUS
		player.stream = BuildAudio.ambience_stream(bed)
		player.volume_db = BuildAudio.ambience_db(bed)
		add_child(player)
		_beds[bed] = player
	_presentation = ServiceLocator.get_service(PresentationService.SERVICE_KEY) as PresentationService
	if _presentation != null:
		_presentation.feedback_posted.connect(_on_feedback)
		_presentation.look_changed.connect(_on_look_changed)
		if _is_dark(_presentation.get_look()) and _beds.has(BIRDS):
			(_beds[BIRDS] as AudioStreamPlayer).volume_db = SILENT_DB


# --- build feedback (CR-105) --------------------------------------------------


func _on_feedback(event: Dictionary) -> void:
	var id := BuildFeedback.cue_id(event)
	if id.is_empty():
		return
	# Even when the gate holds this one back, the change has its sound: no second one.
	_built_at = Engine.get_process_frames()
	if not enabled or not is_inside_tree():
		return
	var strength := float(event.get("strength", 0.5))
	if event.get("phase") == &"stroke":
		strength *= 0.5
	var shot: Dictionary = _gate.request(BuildAudio.cue_for_material(id), Time.get_ticks_msec(), strength)
	if shot.is_empty():
		return
	for player in _voices:
		if not player.playing:
			player.stream = shot["stream"]
			player.volume_db = shot["volume_db"]
			player.pitch_scale = shot["pitch_scale"]
			player.play()
			return


## The general sound of a command, unless its lane gives a better one in this frame.
func _play_general(cue: StringName) -> void:
	_counts[cue] = int(_counts[cue]) + 1
	if _general.is_empty():
		_settle_general.call_deferred(Engine.get_process_frames())
	_general = cue


func _settle_general(frame: int) -> void:
	var cue := _general
	_general = &""
	if _built_at != frame:
		_start(cue)


static func _is_dark(look: StringName) -> bool:
	return look == &"evening" or look == &"night"


func _on_look_changed(look: StringName) -> void:
	var birds := _beds.get(BIRDS) as AudioStreamPlayer
	if birds == null or not is_inside_tree():
		return
	if _birds_tween != null:
		_birds_tween.kill()
	_birds_tween = create_tween()
	_birds_tween.tween_property(birds, "volume_db",
		SILENT_DB if _is_dark(look) else BuildAudio.ambience_db(BIRDS), AMBIENCE_FADE_SECONDS)


# --- playback ---------------------------------------------------------------

## Play one cue and count it. Unknown cues are ignored, not an error.
func play(cue: StringName) -> void:
	if not _counts.has(cue):
		return
	_counts[cue] = int(_counts[cue]) + 1
	_start(cue)


func _start(cue: StringName) -> void:
	# A world teardown unregisters overlay providers, which emits overlay_toggled on
	# the way out. Count the cue, but never call play() on a player already leaving
	# the tree: that logs "Playback can only happen when a node is inside the scene tree".
	if not enabled or not is_inside_tree():
		return
	var player := _players.get(cue) as AudioStreamPlayer
	if player != null and player.stream != null:
		player.play()


func start_ambience() -> void:
	if not _beds.is_empty():
		for player: AudioStreamPlayer in _beds.values():
			if not player.playing:
				player.play()
		return
	if _ambience == null or _ambience.stream == null:
		return
	if not _ambience.playing:
		_ambience.play()


func stop_ambience() -> void:
	for player: AudioStreamPlayer in _beds.values():
		player.stop()
	if _ambience != null and _ambience.playing:
		_ambience.stop()


func is_ambience_playing() -> bool:
	for player: AudioStreamPlayer in _beds.values():
		if player.playing:
			return true
	return _ambience != null and _ambience.playing


# --- reads ------------------------------------------------------------------

func get_cue_count(cue: StringName) -> int:
	return int(_counts.get(cue, 0))


func get_cue_player(cue: StringName) -> AudioStreamPlayer:
	return _players.get(cue) as AudioStreamPlayer


func get_loaded_cue_count() -> int:
	var loaded := 0
	for cue: StringName in _players:
		var player := _players[cue] as AudioStreamPlayer
		if player != null and player.stream != null:
			loaded += 1
	return loaded


func get_ambience_player() -> AudioStreamPlayer:
	return _ambience


func _load_stream(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		if not _warned.has(path):
			_warned[path] = true
			push_warning("AudioHooks: %s is missing or not imported; that cue is silent." % path)
		return null
	return load(path) as AudioStream


# --- signal handlers --------------------------------------------------------

func _on_ui_mode_changed(_mode: StringName) -> void:
	play(CUE_CLICK)


func _on_tool_activated(_tool_id: StringName) -> void:
	play(CUE_CLICK)


func _on_tool_deactivated(_tool_id: StringName) -> void:
	play(CUE_CANCEL)


func _on_overlay_toggled(_overlay_id: StringName, _enabled: bool) -> void:
	play(CUE_CLICK)


func _on_action_requested(_action_id: StringName, _target: Object) -> void:
	play(CUE_CLICK)


func _on_hover_changed(target: Object) -> void:
	if target != null and is_instance_valid(target):
		play(CUE_HOVER)


func _on_save_completed(ok: bool) -> void:
	play(CUE_CONFIRM if ok else CUE_CANCEL)


func _on_insufficient_funds(_required_cents: int, _available_cents: int) -> void:
	play(CUE_CANCEL)


func _on_command_committed(_command: EditorCommand) -> void:
	_play_general(CUE_PLACE)


func _on_command_undone(_command: EditorCommand) -> void:
	_play_general(CUE_UNDO)
