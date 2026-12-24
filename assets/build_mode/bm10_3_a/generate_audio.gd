extends SceneTree
## BM10.3: synthesizes every build cue and ambience bed. Original sound, no samples, seeded.
##   "$(bash scripts/godot.sh)" --headless --path . -s res://assets/build_mode/bm10_3_a/generate_audio.gd -- <loop_dir>
## Cues are written to assets/audio/build-mode/. The three loops are written to <loop_dir>
## as WAV; encode each with: ffmpeg -i amb_x.wav -c:a libvorbis -q:a 3 amb_x.ogg

const RATE := 32000
const OUT := "res://assets/audio/build-mode/"
const PEAK := 0.501  # -6 dBFS
const LOOP_PEAK := 0.4

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for cue: String in ["timber", "stone", "brick", "metal", "concrete", "glass", "tile",
			"soil", "gravel", "vegetation", "paint", "snap", "undo", "cancel"]:
		var count := 3 if cue in ["snap", "undo", "cancel"] else 4
		for i in count:
			rng.seed = hash("%s_%d" % [cue, i])
			var samples: PackedFloat32Array = call("_" + cue, i)
			_fade(samples, 0.0005, 0.008)
			_write(OUT + "%s_%d.wav" % [cue, i + 1], samples, PEAK)
	if not args.is_empty():
		for bed: String in ["wind", "birds", "neighbourhood"]:
			rng.seed = hash(bed)
			_write(args[0].path_join("amb_%s.wav" % bed), call("_amb_" + bed), LOOP_PEAK)
	quit()


# --- building blocks ---------------------------------------------------------

func _buf(seconds: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(seconds * RATE))
	return out


func _vary(value: float, spread := 0.08) -> float:
	return value * rng.randf_range(1.0 - spread, 1.0 + spread)


## One decaying sine added at `at` seconds, gliding from hz to hz * glide.
func _mode(out: PackedFloat32Array, hz: float, amp: float, tau: float, at := 0.0, glide := 1.0, attack := 0.001) -> void:
	var start := int(at * RATE)
	var phase := 0.0
	var length := mini(int(tau * 7.0 * RATE), out.size() - start)
	for i in length:
		var t := float(i) / RATE
		phase += TAU * hz * lerpf(1.0, glide, float(i) / length) / RATE
		out[start + i] += sin(phase) * amp * exp(-t / tau) * minf(1.0, t / attack)


## RBJ biquad over white noise. kind: "low", "high" or "band".
func _noise(seconds: float, kind: String, hz: float, q: float, hz_end := -1.0) -> PackedFloat32Array:
	var out := _buf(seconds)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	var a1 := 0.0
	var a2 := 0.0
	for i in out.size():
		if i == 0 or (hz_end > 0.0 and i % 32 == 0):
			var f := hz if hz_end <= 0.0 else lerpf(hz, hz_end, float(i) / out.size())
			var w := TAU * f / RATE
			var alpha := sin(w) / (2.0 * q)
			var c := cos(w)
			var a0 := 1.0 + alpha
			match kind:
				"low":
					b0 = (1.0 - c) * 0.5 / a0
					b1 = (1.0 - c) / a0
					b2 = b0
				"high":
					b0 = (1.0 + c) * 0.5 / a0
					b1 = -(1.0 + c) / a0
					b2 = b0
				_:
					b0 = alpha / a0
					b1 = 0.0
					b2 = -alpha / a0
			a1 = -2.0 * c / a0
			a2 = (1.0 - alpha) / a0
		var x := rng.randf_range(-1.0, 1.0)
		var y := b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		out[i] = y
	return out


## Adds `src` with an attack and exponential decay, wrapping round when `wrap` (seamless loops).
func _add(out: PackedFloat32Array, src: PackedFloat32Array, amp: float, at := 0.0, attack := 0.001, tau := 1000.0, wrap := false) -> void:
	var start := int(at * RATE)
	for i in src.size():
		var index := start + i
		if index >= out.size():
			if not wrap:
				return
			index %= out.size()
		var t := float(i) / RATE
		out[index] += src[i] * amp * minf(1.0, t / attack) * exp(-t / tau)


func _fade(out: PackedFloat32Array, head: float, tail: float) -> void:
	var h := maxi(1, int(head * RATE))
	var t := maxi(1, int(tail * RATE))
	for i in h:
		out[i] *= float(i) / h
	for i in t:
		out[out.size() - 1 - i] *= float(i) / t


func _write(path: String, samples: PackedFloat32Array, peak: float) -> void:
	# Remove any DC offset first, then normalize to the target peak.
	var mean := 0.0
	for v in samples:
		mean += v
	mean /= samples.size()
	var top := 0.000001
	for v in samples:
		top = maxf(top, absf(v - mean))
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(round((samples[i] - mean) / top * peak * 32767.0)))
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer("RIFF".to_ascii_buffer())
	file.store_32(36 + data.size())
	file.store_buffer("WAVEfmt ".to_ascii_buffer())
	file.store_32(16)
	file.store_16(1)
	file.store_16(1)
	file.store_32(RATE)
	file.store_32(RATE * 2)
	file.store_16(2)
	file.store_16(16)
	file.store_buffer("data".to_ascii_buffer())
	file.store_32(data.size())
	file.store_buffer(data)
	file.close()
	print(path.get_file(), " ", samples.size() / float(RATE))


# --- cues --------------------------------------------------------------------

## Hollow wooden knock.
func _timber(i: int) -> PackedFloat32Array:
	var out := _buf(0.24)
	var base := _vary([196.0, 224.0, 178.0, 247.0][i], 0.03)
	_mode(out, base, 1.0, 0.035)
	_mode(out, base * _vary(2.57), 0.6, 0.022)
	_mode(out, base * _vary(4.9), 0.25, 0.012)
	_add(out, _noise(0.03, "band", _vary(1400.0), 1.2), 0.7, 0.0, 0.0005, 0.005)
	return out


## Hard, bright chock of one block set on another.
func _stone(i: int) -> PackedFloat32Array:
	var out := _buf(0.22)
	_add(out, _noise(0.06, "band", _vary(2300.0, 0.15), 1.6), 1.6, 0.0, 0.0005, 0.010)
	_mode(out, _vary(640.0 + 70.0 * i, 0.04), 0.55, 0.014)
	_mode(out, _vary(1710.0), 0.35, 0.009)
	_mode(out, _vary(120.0), 0.5, 0.028)
	_add(out, _noise(0.05, "high", 3000.0, 0.7), 0.25, _vary(0.028, 0.3), 0.001, 0.008)
	return out


## Duller knock followed by a short mortar scrape.
func _brick(i: int) -> PackedFloat32Array:
	var out := _buf(0.28)
	_mode(out, _vary(330.0 + 22.0 * i, 0.04), 0.8, 0.018)
	_mode(out, _vary(880.0), 0.35, 0.010)
	_add(out, _noise(0.04, "low", _vary(1800.0), 0.8), 0.7, 0.0, 0.0005, 0.008)
	_add(out, _noise(0.13, "band", _vary(1200.0, 0.2), 2.0, _vary(900.0, 0.2)), 0.8, _vary(0.045, 0.2), 0.02, 0.035)
	return out


## Short inharmonic ring.
func _metal(i: int) -> PackedFloat32Array:
	var out := _buf(0.5)
	var base := _vary([523.0, 587.0, 494.0, 622.0][i], 0.02)
	for partial: Array in [[1.0, 0.8, 0.11], [2.76, 0.6, 0.075], [5.40, 0.3, 0.045], [8.93, 0.12, 0.025]]:
		_mode(out, base * partial[0] * _vary(1.0, 0.01), partial[1], partial[2])
	_add(out, _noise(0.015, "high", 2500.0, 0.7), 0.5, 0.0, 0.0003, 0.003)
	return out


## Low heavy set-down with grit.
func _concrete(i: int) -> PackedFloat32Array:
	var out := _buf(0.3)
	_mode(out, [78.0, 98.0, 68.0, 112.0][i], 0.8, _vary(0.04, 0.3), 0.0, 0.75)
	_mode(out, _vary([205.0, 163.0, 247.0, 189.0][i]), 0.25, 0.02)
	_add(out, _noise(0.12, "low", _vary(750.0, 0.15), 0.8), 1.8, 0.0, 0.002, 0.028)
	_add(out, _noise(0.07, "band", _vary(2600.0), 1.0), 0.25, 0.012, 0.004, 0.018)
	return out


## Light clear tap.
func _glass(i: int) -> PackedFloat32Array:
	var out := _buf(0.4)
	var base := _vary([2093.0, 2349.0, 1976.0, 2637.0][i], 0.02)
	_mode(out, base, 0.8, 0.075)
	_mode(out, base * _vary(1.52, 0.02), 0.4, 0.05)
	_mode(out, base * _vary(2.34, 0.02), 0.22, 0.03)
	_add(out, _noise(0.008, "high", 5000.0, 0.7), 0.4, 0.0, 0.0002, 0.0015)
	return out


## Ceramic double clink.
func _tile(i: int) -> PackedFloat32Array:
	var out := _buf(0.22)
	var base := _vary(1180.0 + 90.0 * i, 0.03)
	var second := _vary(0.038, 0.3)
	for hit: Array in [[0.0, 1.0], [second, 0.45]]:
		_mode(out, base, 0.8 * hit[1], 0.022, hit[0])
		_mode(out, base * 2.31, 0.45 * hit[1], 0.013, hit[0])
		_add(out, _noise(0.012, "band", 3800.0, 1.5), 0.8 * hit[1], hit[0], 0.0003, 0.002)
	return out


## Soft muffled pat of earth.
func _soil(i: int) -> PackedFloat32Array:
	var out := _buf(0.26)
	_add(out, _noise(0.2, "low", _vary(380.0 + 30.0 * i, 0.1), 0.9), 2.0, 0.0, 0.006, 0.040)
	_mode(out, [72.0, 94.0, 61.0, 106.0][i], 0.45, _vary(0.03, 0.3), _vary(0.006, 0.9), 0.8, 0.004)
	for g in 6:
		_add(out, _noise(0.012, "band", _vary(1100.0, 0.4), 2.0), 0.18, rng.randf_range(0.02, 0.12), 0.001, 0.003)
	return out


## Many small stones.
func _gravel(_i: int) -> PackedFloat32Array:
	var out := _buf(0.3)
	for g in 34:
		var at := 0.2 * pow(rng.randf(), 1.6)
		_add(out, _noise(0.014, "band", rng.randf_range(1400.0, 5200.0), 3.0), rng.randf_range(0.3, 1.0) * (1.0 - at * 3.5), at, 0.0003, 0.0028)
	return out


## Leafy rustle.
func _vegetation(i: int) -> PackedFloat32Array:
	var out := _buf(0.36)
	_add(out, _noise(0.34, "band", _vary(3400.0 + 200.0 * i), 0.8), 0.35, 0.0, 0.05, 0.09)
	for g in 22:
		var at := rng.randf_range(0.0, 0.24)
		_add(out, _noise(0.03, "band", rng.randf_range(2200.0, 6500.0), 1.8), rng.randf_range(0.2, 0.7), at, 0.006, 0.008)
	return out


## One brush stroke.
func _paint(i: int) -> PackedFloat32Array:
	var seconds := _vary(0.34, 0.12)
	var from := _vary(900.0 + 120.0 * i)
	var to := from * (1.9 if i % 2 == 0 else 0.55)
	var out := _noise(seconds, "band", from, 1.3, to)
	for s in out.size():
		out[s] *= pow(maxf(0.0, sin(PI * s / out.size())), 1.5)
	return out


## Small dry click.
func _snap(i: int) -> PackedFloat32Array:
	var out := _buf(0.05)
	_mode(out, _vary([1480.0, 1568.0, 1397.0][i], 0.01), 1.0, 0.006)
	_add(out, _noise(0.008, "high", 3500.0, 0.7), 0.35, 0.0, 0.0002, 0.001)
	return out


## Two falling soft notes.
func _undo(i: int) -> PackedFloat32Array:
	var out := _buf(0.3)
	var base: float = [587.0, 554.0, 622.0][i]
	_mode(out, base, 0.8, 0.035, 0.0, 0.94, 0.006)
	_mode(out, base * 0.667, 0.9, 0.05, 0.085, 0.94, 0.006)
	_add(out, _noise(0.16, "band", 1600.0, 2.0, 600.0), 0.3, 0.0, 0.05, 0.05)
	return out


## One low soft drop.
func _cancel(i: int) -> PackedFloat32Array:
	var out := _buf(0.18)
	_mode(out, [300.0, 280.0, 320.0][i], 1.0, 0.032, 0.0, 0.55, 0.008)
	_add(out, _noise(0.08, "low", 600.0, 0.7), 0.4, 0.0, 0.01, 0.02)
	return out


# --- ambience loops ----------------------------------------------------------

## Noise of `seconds` whose end is cross-faded into its start, so it loops with no seam.
func _loop_noise(seconds: float, kind: String, hz: float, q: float) -> PackedFloat32Array:
	var over := RATE
	var raw := _noise(seconds + 1.0, kind, hz, q)
	var out := _buf(seconds)
	for i in out.size():
		out[i] = raw[i]
	for i in over:
		var w := float(i) / over
		out[i] = raw[i] * sin(w * PI * 0.5) + raw[out.size() + i] * cos(w * PI * 0.5)
	return out


## Adds a loop-length bed as it is: any envelope here would open a step at the loop point.
func _bed(out: PackedFloat32Array, bed: PackedFloat32Array, amp: float) -> void:
	for i in out.size():
		out[i] += bed[i] * amp


func _amb_wind() -> PackedFloat32Array:
	var seconds := 23.0
	var low := _loop_noise(seconds, "low", 420.0, 0.6)
	var air := _loop_noise(seconds, "band", 900.0, 0.7)
	var out := _buf(seconds)
	for i in out.size():
		var x := TAU * i / out.size()
		var swell := 0.7 + 0.2 * sin(x * 2.0 + 0.4) + 0.1 * sin(x * 5.0 + 2.1)
		var gust := 0.5 + 0.35 * sin(x * 3.0 + 1.3) + 0.15 * sin(x * 7.0)
		out[i] = low[i] * swell + air[i] * gust * 0.25
	return out


## A quiet air floor with short calls from three kinds of bird at different distances.
func _amb_birds() -> PackedFloat32Array:
	var seconds := 41.0
	var out := _buf(seconds)
	_bed(out, _loop_noise(seconds, "band", 2500.0, 0.5), 0.004)
	var at := 1.2
	while at < seconds:
		var kind := rng.randi_range(0, 2)
		var far := rng.randf_range(0.25, 1.0)
		var t := at
		match kind:
			0:  # quick rising chirps
				var hz := rng.randf_range(3100.0, 3900.0)
				for n in rng.randi_range(2, 5):
					_chirp(out, t, hz, hz * 1.3, 0.055, 0.16 * far)
					t += rng.randf_range(0.09, 0.15)
			1:  # two-note whistle
				var hz := rng.randf_range(2300.0, 2800.0)
				_chirp(out, t, hz, hz * 1.04, 0.22, 0.13 * far)
				_chirp(out, t + 0.3, hz * 0.8, hz * 0.78, 0.3, 0.13 * far)
			2:  # trill
				var hz := rng.randf_range(4200.0, 5000.0)
				for n in rng.randi_range(7, 12):
					_chirp(out, t, hz, hz * 0.86, 0.03, 0.07 * far)
					t += 0.047
		at += rng.randf_range(1.8, 5.5)
	return out


func _chirp(out: PackedFloat32Array, at: float, from: float, to: float, seconds: float, amp: float) -> void:
	var start := int(at * RATE)
	var length := int(seconds * RATE)
	var phase := 0.0
	for i in length:
		var k := float(i) / length
		phase += TAU * lerpf(from, to, k) / RATE
		var env := pow(sin(PI * k), 2.0)
		out[(start + i) % out.size()] += sin(phase) * env * amp


## Far-off street: low rumble, two cars passing streets away, a little distant hammering.
func _amb_neighbourhood() -> PackedFloat32Array:
	var seconds := 31.0
	var out := _buf(seconds)
	_bed(out, _loop_noise(seconds, "low", 180.0, 0.6), 0.55)
	for pass_at: Array in [[4.0, 6.5, 0.5], [19.5, 8.0, 0.38]]:
		var car := _noise(pass_at[1], "low", 520.0, 0.7)
		for i in car.size():
			car[i] *= pow(sin(PI * i / car.size()), 3.0)
		_add(out, car, pass_at[2], pass_at[0], 0.001, 1000.0, true)
	for group: float in [11.3, 27.4]:
		for n in 3:
			_add(out, _noise(0.08, "band", 750.0, 3.0), 0.16, group + n * 0.52, 0.001, 0.014, true)
	return out
