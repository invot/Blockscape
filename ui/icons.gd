class_name Icons
extends RefCounted
## Tabler icons extracted from the design mock, one 48x48 SVG per ti-* key.
## get_icon() accepts "ti-home" or "home"; missing names fall back to circle-dot.

const ICON_DIR := "res://assets/icons/tabler/"
const FALLBACK := "ti-circle-dot"

static var _cache: Dictionary = {}


static func get_icon(name: StringName) -> Texture2D:
	var key := String(name).strip_edges()
	if key.is_empty():
		key = FALLBACK
	elif not key.begins_with("ti-"):
		key = "ti-" + key
	if _cache.has(key):
		return _cache[key] as Texture2D
	var texture := _load(key)
	if texture == null and key != FALLBACK:
		texture = _load(FALLBACK)
	_cache[key] = texture
	return texture


static func _load(key: String) -> Texture2D:
	var path := ICON_DIR + key + ".svg"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D
