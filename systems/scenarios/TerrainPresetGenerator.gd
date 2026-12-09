class_name TerrainPresetGenerator
extends RefCounted
## Seeded heightmap presets for scenario starts. FastNoiseLite with an explicit
## seed, so the same scenario seed produces the same district on every machine and
## every run (a determinism test is the point, skills/08 §6).
##
## Row-major: row 0 is the -Z edge, column 0 the -X edge, matching
## TerrainCanvas.get_height_region()/set_height_region().
##
## The engine's TerrainCanvas also has generate_landscape(seed), but it is a
## decoration pass of its own; a scenario needs a preset it can name and test, so it
## builds the array here and writes it through the facade's canvas.

const PRESET_FLAT := &"flat"
const PRESET_ROLLING := &"rolling"
const PRESET_HILLS := &"hills"
const PRESETS := [PRESET_FLAT, PRESET_ROLLING, PRESET_HILLS]
const SAMPLE_SIZE := TerrainConfig.DISTRICT_SIZE
const WORLD_MIN := -TerrainConfig.DISTRICT_SIZE * 0.5


static func is_preset(preset: StringName) -> bool:
	return PRESETS.has(preset)


## Deterministic for (preset, noise_seed, resolution). An unknown preset is flat,
## never an error: a future content file must not crash an old build.
static func build(
	preset: StringName,
	noise_seed: int,
	resolution: int,
	min_height: float = TerrainConfig.MIN_HEIGHT,
	max_height: float = TerrainConfig.MAX_HEIGHT
) -> PackedFloat32Array:
	var cells := maxi(resolution, 2)
	var values := PackedFloat32Array()
	values.resize(cells * cells)
	if preset != PRESET_ROLLING and preset != PRESET_HILLS:
		values.fill(0.0)
		return values

	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4 if preset == PRESET_ROLLING else 6
	noise.fractal_lacunarity = 2.0
	noise.fractal_gain = 0.5
	noise.frequency = 0.008 if preset == PRESET_ROLLING else 0.012
	var amplitude := 3.0 if preset == PRESET_ROLLING else 9.0
	var base := 2.0 if preset == PRESET_ROLLING else 3.0
	var span := float(cells - 1)
	for z in cells:
		var world_z := WORLD_MIN + SAMPLE_SIZE * float(z) / span
		for x in cells:
			var world_x := WORLD_MIN + SAMPLE_SIZE * float(x) / span
			values[z * cells + x] = clampf(
				base + amplitude * noise.get_noise_2d(world_x, world_z), min_height, max_height
			)
	return values
