class_name PlantGrowth
extends RefCounted
## BM10.2: freshly painted plants grow in. Each plant of a rebuilt tile carries the moment at
## which it is full grown (INSTANCE_CUSTOM.x) and the shaders compare that with one clock, so
## nothing is done per plant and frame. Without custom data the moment is 0: full grown.
##
## Only sow() starts a growth. Loading, undo, redo, cancelling, demolition and a new quality
## change the paint without it, and their plants stand there at once.

const SECONDS := 0.55 ## as GROW_RATE in the vegetation shaders
## Neighbours do not start together.
const SPREAD := 0.35
## Tiles farther from the camera change at once: the plants are too small to follow.
const NEAR_M := 160.0

## Never falls back: shared materials keep the last value they were given.
static var _clock := 0.0

var _known := {} ## tile -> species -> poses, as last drawn
var _sown := {} ## tiles whose new plants shall grow
var _mixed := {} ## tiles waiting to be drawn for another reason as well
var _ripe := {} ## tile -> species -> {origin: moment}
var _materials := {} ## ShaderMaterial -> true, of the plants that grow now
var _until := 0.0


func clear() -> void:
	_known.clear()
	_sown.clear()
	_mixed.clear()
	_ripe.clear()
	finish()


## The paint of a tile changed. `waiting`: it was already to be drawn again.
func touched(key: Vector2i, waiting: bool) -> void:
	if waiting and not _sown.has(key):
		_mixed[key] = true
	_sown.erase(key)


## What was just painted there is new planting.
func sow(key: Vector2i) -> void:
	if not _mixed.has(key):
		_sown[key] = true


## The moments for the plants of a tile about to be drawn: species -> PackedFloat32Array, only
## for species of which a plant still grows. `grows`: new plants may take their time.
func moments(key: Vector2i, batches: Dictionary, grows: bool) -> Dictionary:
	var before: Dictionary = _known.get(key, {})
	var running: Dictionary = _ripe.get(key, {})
	var fresh := grows and _sown.has(key)
	var out := {}
	var kept := {}
	if fresh or not running.is_empty():
		for species: String in batches:
			var old := {}
			for pose: Transform3D in before.get(species, []) if fresh else []:
				old[pose.origin] = true
			var were: Dictionary = running.get(species, {})
			var poses: Array = batches[species]
			var times := PackedFloat32Array()
			times.resize(poses.size())
			var rows := {}
			for i in poses.size():
				var origin: Vector3 = poses[i].origin
				var at: float = were.get(origin, 0.0)
				if fresh and not old.has(origin):
					at = _clock + SECONDS + SPREAD * fposmod(origin.x * 3.71 + origin.z * 5.13, 1.0)
				if at > _clock:
					times[i] = at
					rows[origin] = at
					_until = maxf(_until, at)
			if not rows.is_empty():
				out[species] = times
				kept[species] = rows
	_known[key] = batches
	_sown.erase(key)
	_mixed.erase(key)
	_ripe.erase(key)
	if not kept.is_empty():
		_ripe[key] = kept
	elif _ripe.is_empty():
		_until = _clock # cancelled or undone while it grew
	return out


## The meshes of a growing species: their materials follow the clock until all is grown.
func follow(mesh: Mesh) -> void:
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as ShaderMaterial
		if material != null:
			_materials[material] = true
			material.set_shader_parameter(&"grow_clock", _clock)


func is_growing() -> bool:
	return _until > _clock


func advance(delta: float) -> void:
	if not is_growing():
		return
	_clock += clampf(delta, 0.0, 0.05) # a slow frame must not skip the growth
	_tell()
	if not is_growing():
		_materials.clear()
		_ripe.clear()


## Everything to full size now.
func finish() -> void:
	_clock = maxf(_clock, _until)
	_tell()
	_materials.clear()
	_ripe.clear()


func _tell() -> void:
	for material: ShaderMaterial in _materials:
		material.set_shader_parameter(&"grow_clock", _clock)


static func clock() -> float:
	return _clock
