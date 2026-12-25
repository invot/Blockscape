extends RefCounted
## BM10.3: build mode cue table. Preload this file; it has no class_name. It plays nothing.
## Sounds are synthesized by assets/build_mode/bm10_3_a/generate_audio.gd.

const DIR := "res://assets/audio/build-mode/"
const BUS := &"SFX"
## Most one-shot voices at once, across every cue.
const MAX_VOICES := 4
const PITCH_JITTER := 0.05

## gain_db: relative level (every file peaks at -6 dBFS). cooldown_ms: shortest gap between
## two starts of the same cue. voices: most of this cue at once. variants: file count.
const CUES := {
	&"timber": {"gain_db": -8.0, "cooldown_ms": 90, "voices": 2, "variants": 4},
	&"stone": {"gain_db": -8.0, "cooldown_ms": 100, "voices": 2, "variants": 4},
	&"brick": {"gain_db": -8.0, "cooldown_ms": 100, "voices": 2, "variants": 4},
	&"metal": {"gain_db": -11.0, "cooldown_ms": 140, "voices": 2, "variants": 4},
	&"concrete": {"gain_db": -8.0, "cooldown_ms": 110, "voices": 2, "variants": 4},
	&"glass": {"gain_db": -12.0, "cooldown_ms": 130, "voices": 2, "variants": 4},
	&"tile": {"gain_db": -10.0, "cooldown_ms": 100, "voices": 2, "variants": 4},
	&"soil": {"gain_db": -9.0, "cooldown_ms": 110, "voices": 2, "variants": 4},
	&"gravel": {"gain_db": -10.0, "cooldown_ms": 120, "voices": 2, "variants": 4},
	&"vegetation": {"gain_db": -10.0, "cooldown_ms": 150, "voices": 2, "variants": 4},
	&"paint": {"gain_db": -10.0, "cooldown_ms": 180, "voices": 1, "variants": 4},
	&"snap": {"gain_db": -14.0, "cooldown_ms": 70, "voices": 1, "variants": 3},
	&"undo": {"gain_db": -10.0, "cooldown_ms": 120, "voices": 1, "variants": 3},
	&"cancel": {"gain_db": -12.0, "cooldown_ms": 150, "voices": 1, "variants": 3},
}

## Seamless loops. Their lengths differ, so together they do not repeat audibly in step.
const AMBIENCE := {
	&"wind": -22.0,
	&"birds": -20.0,
	&"neighbourhood": -24.0,
}

## Plant and climber species ids, matched whole (PlantLibrary and ClimberLibrary).
const PLANTS: Array[StringName] = [&"lawn", &"tuft", &"clover", &"lawn_daisy", &"weed", &"grass",
	&"meadow", &"wildflower", &"daisy", &"lupine", &"fern", &"ornamental", &"hedge", &"rose",
	&"shrub", &"oak", &"maple", &"copper", &"blossom", &"fir", &"pine", &"apple", &"plum",
	&"ivy", &"clematis", &"wisteria", &"honeysuckle", &"grape"]

## First match wins: a word found in a material, finish, surface or item id.
const WORDS := [
	# Painted boards and metal are still boards and metal; a repaint posts its own cue.
	["board_painted", &"timber"], ["metal_painted", &"metal"],
	["paint", &"paint"],
	["glass", &"glass"], ["window", &"glass"],
	["gravel", &"gravel"],
	["dirt", &"soil"], ["soil", &"soil"],
	["plant", &"vegetation"], ["vegetation", &"vegetation"], ["grass", &"vegetation"],
	["flower", &"vegetation"], ["shrub", &"vegetation"], ["tree", &"vegetation"],
	["hedge", &"vegetation"], ["climb", &"vegetation"], ["pot", &"vegetation"],
	["boardwalk", &"timber"], ["timber", &"timber"], ["wood", &"timber"], ["cedar", &"timber"],
	["brick", &"brick"], ["terracotta", &"brick"],
	["porcelain", &"tile"], ["tile", &"tile"], ["slate", &"tile"], ["roof", &"tile"],
	["flagstone", &"stone"], ["stepping", &"stone"], ["stone", &"stone"], ["limestone", &"stone"],
	["paver", &"stone"],
	["concrete", &"concrete"],
	["zinc", &"metal"], ["metal", &"metal"], ["steel", &"metal"], ["iron", &"metal"],
]


static func has(cue: StringName) -> bool:
	return CUES.has(cue)


## The cue for any material-like id. A cue id returns itself; unknown ids give timber.
static func cue_for_material(id: StringName) -> StringName:
	if CUES.has(id):
		return id
	if PLANTS.has(id):
		return &"vegetation"
	var text := String(id).to_lower()
	for pair: Array in WORDS:
		if text.contains(pair[0]):
			return pair[1]
	return &"timber"


static func path_of(cue: StringName, variant: int) -> String:
	return DIR + "%s_%d.wav" % [cue, variant + 1]


static func stream(cue: StringName, variant: int) -> AudioStream:
	return load(path_of(cue, variant)) as AudioStream


static func ambience_stream(bed: StringName) -> AudioStream:
	return load(DIR + "amb_%s.ogg" % bed) as AudioStream


static func ambience_db(bed: StringName) -> float:
	return float(AMBIENCE.get(bed, -24.0))
