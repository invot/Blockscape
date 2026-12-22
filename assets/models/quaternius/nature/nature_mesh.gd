class_name NatureMesh
extends RefCounted
## Each selected glTF has one mesh with a ground-level origin. Extract it once
## per species and share its materials across all district planting batches.

const ROOT := "res://assets/models/quaternius/nature/"
const FOLIAGE := preload("res://assets/models/quaternius/nature/foliage.gdshader")
const MODELS := {
	"oak": "commontree_1", "maple": "commontree_2", "copper": "commontree_3",
	"blossom": "commontree_5", "fir": "pine_2", "pine": "pine_4",
	"hedge": "bush_common", "rose": "bush_common_flowers",
	"daisy": "flower_3_group", "lupine": "flower_4_group", "fern": "fern_1",
	"grass": "grass_common_short", "boulder": "rock_medium_2", "granite": "rock_medium_1",
}
const TINTS := {
	"oak": ["254627", "679540"], "maple": ["34542b", "99b950"],
	"copper": ["71371d", "d98233"], "blossom": ["8d4551", "f5bbc1"],
	"fir": ["143e35", "4c8460"], "pine": ["1e4032", "6f9353"],
	"hedge": ["244522", "759338"], "rose": ["355b26", "88a545"],
	"grass": ["344a21", "b9c759"], "fern": ["1e422c", "6ba23e"],
}
const SCALE := {"fern": 0.23, "grass": 0.48, "daisy": 0.49, "lupine": 0.42,
	"hedge": 0.8, "rose": 0.73, "blossom": 0.74, "copper": 0.87, "boulder": 0.7}
static var _meshes: Dictionary = {}


static func mesh(species: String) -> ArrayMesh:
	if _meshes.has(species):
		return _meshes[species]
	var scene := load(ROOT + MODELS[species] + ".gltf") as PackedScene
	var model := scene.instantiate()
	var body := model as MeshInstance3D
	if body == null:
		body = model.find_child("*", true, false) as MeshInstance3D
	var result := body.mesh as ArrayMesh
	model.free()
	var height := result.get_aabb().end.y
	for i in result.get_surface_count():
		var material := result.surface_get_material(i) as StandardMaterial3D
		if material == null:
			continue
		if TINTS.has(species) and (material.resource_name.begins_with("Leaves") or species == "grass"):
			var tinted := ShaderMaterial.new()
			tinted.shader = FOLIAGE
			tinted.set_shader_parameter(&"leaves", material.albedo_texture)
			tinted.set_shader_parameter(&"height", height)
			tinted.set_shader_parameter(&"shade", Color(TINTS[species][0]))
			tinted.set_shader_parameter(&"tip", Color(TINTS[species][1]))
			result.surface_set_material(i, tinted)
		elif species == "boulder":
			material.albedo_color = Color("dba270")
	_meshes[species] = result
	return result
