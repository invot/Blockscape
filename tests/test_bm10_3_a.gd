extends "res://tests/TestCase.gd"
## BM10.3: the build sound library. Levels are measured from the source files; nothing plays.

const BuildAudio := preload("res://assets/audio/build-mode/build_audio.gd")
const CueGate := preload("res://assets/build_mode/bm10_3_a/cue_gate.gd")

const REQUIRED: Array[StringName] = [&"timber", &"stone", &"brick", &"metal", &"concrete", &"glass",
	&"tile", &"soil", &"gravel", &"vegetation", &"paint", &"snap", &"undo", &"cancel"]


## 16-bit mono samples of a generated WAV (fixed 44-byte header), as -1..1.
func _samples(path: String) -> PackedFloat32Array:
	var bytes := FileAccess.get_file_as_bytes(path)
	var out := PackedFloat32Array()
	out.resize(maxi(0, (bytes.size() - 44) >> 1))
	for i in out.size():
		out[i] = bytes.decode_s16(44 + i * 2) / 32768.0
	return out


func test_every_cue_and_variant_imports_clean() -> void:
	for cue in REQUIRED:
		check_true(BuildAudio.has(cue), "%s has a cue row" % cue)
		var seen: Array[PackedFloat32Array] = []
		for variant in int(BuildAudio.CUES[cue]["variants"]):
			var path := BuildAudio.path_of(cue, variant)
			var stream := BuildAudio.stream(cue, variant)
			check_true(stream is AudioStreamWAV, "%s imports" % path)
			if stream == null:
				continue
			check_true(stream.get_length() > 0.02 and stream.get_length() < 0.6, "%s is short" % path)
			var samples := _samples(path)
			var peak := 0.0
			for v in samples:
				peak = maxf(peak, absf(v))
			check_true(peak > 0.45 and peak < 0.51, "%s peaks at -6 dBFS (%f)" % [path, peak])
			check_true(absf(samples[0]) < 0.01 and absf(samples[samples.size() - 1]) < 0.01,
				"%s starts and ends at silence" % path)
			check_false(seen.has(samples), "%s differs from the other variants" % path)
			seen.append(samples)


func test_ambience_beds_loop() -> void:
	var lengths: Array[int] = []
	for bed: StringName in [&"wind", &"birds", &"neighbourhood"]:
		var stream := BuildAudio.ambience_stream(bed) as AudioStreamOggVorbis
		check_true(stream != null, "%s imports" % bed)
		if stream == null:
			continue
		check_true(stream.loop, "%s is imported looping" % bed)
		check_true(stream.get_length() > 20.0, "%s is long enough not to repeat at once" % bed)
		check_false(lengths.has(roundi(stream.get_length())), "%s has its own length" % bed)
		lengths.append(roundi(stream.get_length()))
		check_true(BuildAudio.ambience_db(bed) <= -18.0, "%s is unobtrusive" % bed)


func test_material_ids_map_to_cues() -> void:
	var expected := {&"dirt": &"soil", &"gravel": &"gravel", &"stepping": &"stone",
		&"flagstone": &"stone", &"brick": &"brick", &"concrete": &"concrete", &"boardwalk": &"timber",
		&"paint_brick": &"paint", &"roof_slate": &"tile", &"zinc": &"metal", &"glass": &"glass",
		&"bx_iron": &"metal", &"oak": &"vegetation", &"rose": &"vegetation", &"wisteria": &"vegetation",
		&"copper": &"vegetation", &"bx_board_oak": &"timber", &"snap": &"snap", &"something_new": &"timber"}
	for id: StringName in expected:
		check_eq(BuildAudio.cue_for_material(id), expected[id], "cue for %s" % id)


func test_slow_clicks_vary_and_never_repeat_a_variant() -> void:
	var gate := CueGate.new(7)
	var last := -1
	var used := {}
	for i in 40:
		var shot := gate.request(&"timber", i * 700)
		check_false(shot.is_empty(), "slow click %d sounds" % i)
		if shot.is_empty():
			continue
		check_ne(shot["variant"], last, "click %d changes variant" % i)
		last = shot["variant"]
		used[last] = true
		check_true(absf(float(shot["pitch_scale"]) - 1.0) <= BuildAudio.PITCH_JITTER + 0.0001, "pitch jitter")
	check_eq(used.size(), 4, "all variants used")


func test_long_drag_is_thinned_by_the_cooldown() -> void:
	var gate := CueGate.new(7)
	var started := 0
	for frame in 300:  # five seconds, one request a frame
		if not gate.request(&"snap", frame * 16).is_empty():
			started += 1
	check_true(started > 20 and started <= 72, "snap is limited (%d starts)" % started)


func test_rapid_alternation_keeps_the_voice_caps_and_never_clips() -> void:
	var gate := CueGate.new(7)
	var mix := PackedFloat32Array()
	mix.resize(32000 * 7)
	var cache := {}
	var most := 0
	for step in 600:  # 6 s, every cue asked for every 10 ms
		var now := step * 10
		for cue in REQUIRED:
			var shot := gate.request(cue, now)
			if shot.is_empty():
				continue
			var path := BuildAudio.path_of(cue, shot["variant"])
			if not cache.has(path):
				cache[path] = _samples(path)
			var samples: PackedFloat32Array = cache[path]
			var gain := db_to_linear(float(shot["volume_db"]))
			var pitch: float = shot["pitch_scale"]
			var start := now * 32
			for i in int((samples.size() - 1) / pitch):
				mix[start + i] += samples[int(i * pitch)] * gain
		most = maxi(most, gate.active_voices(now))
	var peak := 0.0
	for v in mix:
		peak = maxf(peak, absf(v))
	check_eq(most, BuildAudio.MAX_VOICES, "the global cap is reached and held")
	var beds := 0.0
	for bed: StringName in BuildAudio.AMBIENCE:
		beds += 0.4 * db_to_linear(BuildAudio.ambience_db(bed))
	check_lt(peak + beds, 1.0, "worst mix with all three beds stays under full scale")


func test_refusals_and_strength() -> void:
	var gate := CueGate.new(7)
	check_true(gate.request(&"nothing", 0).is_empty(), "unknown cue")
	var full := gate.request(&"stone", 0)
	check_true(gate.request(&"stone", 50).is_empty(), "cooling down")
	var soft := gate.request(&"stone", 1000, 0.0)
	check_almost(float(soft["volume_db"]), float(full["volume_db"]) - CueGate.SOFT_DB, 0.001, "soft is quieter")
	gate.reset()
	check_eq(gate.active_voices(1000), 0, "reset clears voices")
	check_false(gate.request(&"stone", 1001).is_empty(), "reset clears cooldowns")
