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


## Button multiplies its icon by the theme colour. White RGB lets the
## selected colour show through even for icons authored with black strokes.
static func get_mask(name: StringName) -> Texture2D:
	var key := "mask:" + String(name)
	if not _cache.has(key):
		var icon := get_icon(name)
		if icon == null or DisplayServer.get_name() == "headless":
			return icon
		var image := icon.get_image()
		if image == null:
			return icon
		image.convert(Image.FORMAT_RGBA8)
		for y in image.get_height():
			for x in image.get_width():
				image.set_pixel(x, y, Color(1, 1, 1, image.get_pixel(x, y).a))
		_cache[key] = ImageTexture.create_from_image(image)
	return _cache[key] as Texture2D


static func _load(key: String) -> Texture2D:
	var path := ICON_DIR + key + ".svg"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D
