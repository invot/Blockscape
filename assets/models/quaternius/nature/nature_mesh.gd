class_name NatureMesh
extends RefCounted
## Plants by the names the district has always used. Plants come from the shared
## library (real metres, wind weights, lighter trunks); the rocks from the pack.

const ROOT := "res://assets/models/quaternius/nature/"
const Library := preload("res://assets/build-mode/vegetation/plant_library.gd")
const MODELS := {
	"oak": "commontree_1", "maple": "commontree_2", "copper": "commontree_3",
	"blossom": "commontree_5", "fir": "pine_2", "pine": "pine_4",
	"hedge": "bush_common", "rose": "bush_common_flowers",
	"daisy": "flower_3_group", "lupine": "flower_4_group", "fern": "fern_1",
	"grass": "grass_common_short", "boulder": "rock_medium_2", "granite": "rock_medium_1",
}
## Shade and tip of each canopy. The library has them baked in.
const TINTS := {
	"oak": ["254627", "679540"], "maple": ["34542b", "99b950"],
	"copper": ["71371d", "d98233"], "blossom": ["8d4551", "f5bbc1"],
	"fir": ["143e35", "4c8460"], "pine": ["1e4032", "6f9353"],
	"hedge": ["244522", "759338"], "rose": ["355b26", "88a545"],
	"grass": ["344a21", "b9c759"], "fern": ["1e422c", "6ba23e"],
}
## Library plants already have their size; only the rocks still need one.
const SCALE := {"boulder": 0.7}
static var _rocks: Dictionary = {}


static func mesh(species: String) -> ArrayMesh:
	if Library.has(StringName(species)):
		return Library.mesh(StringName(species))
	if _rocks.has(species):
		return _rocks[species]
	var model := (load(ROOT + MODELS[species] + ".gltf") as PackedScene).instantiate()
	var body := model as MeshInstance3D
	if body == null:
		body = model.find_child("*", true, false) as MeshInstance3D
	var result := body.mesh as ArrayMesh
	model.free()
	if species == "boulder":
		(result.surface_get_material(0) as StandardMaterial3D).albedo_color = Color("dba270")
	_rocks[species] = result
	return result
