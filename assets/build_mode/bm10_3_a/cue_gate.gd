extends RefCounted
## BM10.3: decides whether a cue may start now and which variant to use. Keeps time only:
## no nodes, no playback, no simulation state. Preload this file; it has no class_name.

const BuildAudio := preload("res://assets/audio/build-mode/build_audio.gd")
## Full strength is the listed gain; strength 0 is this much quieter.
const SOFT_DB := 6.0

var _rng := RandomNumberGenerator.new()
var _last_start: Dictionary = {}
var _last_variant: Dictionary = {}
var _playing: Array[Dictionary] = []


func _init(seed_value: int = 0) -> void:
	if seed_value == 0:
		_rng.randomize()
	else:
		_rng.seed = seed_value


## {cue, variant, stream, volume_db, pitch_scale}, or {} when the cue is unknown, still
## cooling down or out of voices. A refused request changes nothing.
func request(cue: StringName, now_ms: int, strength: float = 1.0) -> Dictionary:
	if not BuildAudio.has(cue):
		return {}
	var row: Dictionary = BuildAudio.CUES[cue]
	if _last_start.has(cue) and now_ms - int(_last_start[cue]) < int(row["cooldown_ms"]):
		return {}
	_playing = _playing.filter(func(voice: Dictionary) -> bool: return int(voice["end"]) > now_ms)
	var same := 0
	for voice in _playing:
		if voice["cue"] == cue:
			same += 1
	if same >= int(row["voices"]) or _playing.size() >= BuildAudio.MAX_VOICES:
		return {}
	var count := int(row["variants"])
	var variant := _rng.randi_range(0, count - 1)
	if _last_variant.has(cue):
		# Any variant but the last one.
		variant = (int(_last_variant[cue]) + _rng.randi_range(1, count - 1)) % count
	var stream := BuildAudio.stream(cue, variant)
	if stream == null:
		return {}
	var pitch := _rng.randf_range(1.0 - BuildAudio.PITCH_JITTER, 1.0 + BuildAudio.PITCH_JITTER)
	_last_start[cue] = now_ms
	_last_variant[cue] = variant
	_playing.append({"cue": cue, "end": now_ms + int(ceilf(stream.get_length() / pitch * 1000.0))})
	return {
		"cue": cue,
		"variant": variant,
		"stream": stream,
		"volume_db": float(row["gain_db"]) - SOFT_DB * (1.0 - clampf(strength, 0.0, 1.0)),
		"pitch_scale": pitch,
	}


func active_voices(now_ms: int) -> int:
	var count := 0
	for voice in _playing:
		if int(voice["end"]) > now_ms:
			count += 1
	return count


## Forget all voices and cooldowns (leaving Build mode, restoring a preview).
func reset() -> void:
	_playing.clear()
	_last_start.clear()
	_last_variant.clear()
