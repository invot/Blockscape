extends RefCounted
## The pictures on the five fence tiles (BM6.4): each style seen from the front,
## over grass, painted with the materials the built fence wears.

const MATERIALS := "res://assets/build-mode/styles/materials/%s.tres"
const SIZE := Vector2i(152, 92) ## shown at half, as large as a house's picture
const GROUND := 80 ## the row the fence stands on
const KINDS: Array[StringName] = [&"picket", &"cedar", &"iron", &"stone", &"brick"]

static var _made: Dictionary = {}


static func texture(kind: StringName) -> Texture2D:
	if not kind in KINDS:
		return null
	if not _made.has(kind):
		_made[kind] = ImageTexture.create_from_image(image(kind))
	return _made[kind]


static func image(kind: StringName) -> Image:
	var out := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	_fill(out, Rect2i(0, 0, SIZE.x, SIZE.y), Color("cfe0ea"))
	_fill(out, Rect2i(0, GROUND - 8, SIZE.x, SIZE.y - GROUND + 8), Color("8fb36a"))
	match kind:
		&"picket":
			var white := _paint("bm_trim_white")
			for y: int in [44, 64]:
				_fill(out, Rect2i(0, y, SIZE.x, 6), white.darkened(0.18))
			for x in range(6, SIZE.x - 10, 20):
				for row in 8:
					_fill(out, Rect2i(x + 6 - row * 3 / 4, 22 + row, maxi(2, row * 3 / 2), 1), white)
				_fill(out, Rect2i(x, 30, 12, GROUND - 30), white)
				_fill(out, Rect2i(x + 10, 30, 2, GROUND - 30), white.darkened(0.25))
		&"cedar":
			var board := _paint("bm_accent_cedar")
			var frame := _paint("bm_frame_walnut")
			for x in range(0, SIZE.x, 19):
				_fill(out, Rect2i(x, 16, 17, GROUND - 16), board.darkened(0.06 * float(x % 3)))
				_fill(out, Rect2i(x + 17, 16, 2, GROUND - 16), frame.darkened(0.3))
			_fill(out, Rect2i(0, 10, SIZE.x, 8), frame)
		&"iron":
			var iron := _paint("bm_frame_black")
			for y: int in [32, 68]:
				_fill(out, Rect2i(0, y, SIZE.x, 4), iron)
			for x in range(8, SIZE.x, 17):
				_fill(out, Rect2i(x, 18, 4, GROUND - 18), iron)
				for row in 9:
					var half := 4 - absi(4 - row)
					_fill(out, Rect2i(x + 2 - half, 9 + row, maxi(2, half * 2), 1), iron)
		&"stone":
			_wall(out, "bm_found_fieldstone", "bm_trim_stone", 30, 17, 30, Color("6f675b"))
		&"brick":
			_wall(out, "bm_brick_red", "bm_trim_stone", 22, 9, 22, Color("e2d6c4"))
	return out


## Courses of blocks with joints and a cap; fieldstones are uneven.
static func _wall(out: Image, body: String, cap: String, top: int, course: int, length: int, joint: Color) -> void:
	var colour := _paint(body)
	var albedo := _albedo(body)
	var row := 0
	for y in range(top, GROUND, course):
		var x := -(length / 2) * (row % 2)
		var n := row
		while x < SIZE.x:
			var wide := length + ((n * 7) % 11 - 5 if length > 25 else 0)
			var shade := colour.darkened(0.06 * float((n * 5 + row) % 4) - 0.06)
			var block := Rect2i(x, y, wide - 2, mini(course - 2, GROUND - y))
			for py in range(block.position.y, block.end.y):
				for px in range(maxi(0, block.position.x), mini(SIZE.x, block.end.x)):
					var pixel := shade
					if albedo != null:
						var grain := albedo.get_pixel(px % albedo.get_width(), py % albedo.get_height()).get_luminance()
						pixel = shade.darkened(clampf((0.6 - grain) * 0.5, -0.0, 0.35))
					out.set_pixel(px, py, pixel)
			_fill(out, Rect2i(block.end.x, y, 2, block.size.y), joint)
			x += wide
			n += 1
		if y + course - 2 < GROUND: ## the lowest course stands on the ground, with no joint under it
			_fill(out, Rect2i(0, y + course - 2, SIZE.x, mini(2, GROUND - y - course + 2)), joint)
		row += 1
	_fill(out, Rect2i(0, top - 8, SIZE.x, 8), _paint(cap))
	_fill(out, Rect2i(0, top - 2, SIZE.x, 2), _paint(cap).darkened(0.3))


static func _fill(out: Image, area: Rect2i, colour: Color) -> void:
	var inside := area.intersection(Rect2i(Vector2i.ZERO, SIZE))
	if inside.has_area():
		out.fill_rect(inside, colour)


## The material's own colour, or the average of its texture tinted by it.
static func _paint(id: String) -> Color:
	var material := load(MATERIALS % id) as BaseMaterial3D
	if material == null:
		return Color("9a9a9a")
	var colour := material.albedo_color
	var albedo := _albedo(id)
	if albedo != null:
		var mean := albedo.duplicate() as Image
		mean.resize(1, 1, Image.INTERPOLATE_BILINEAR)
		colour *= mean.get_pixel(0, 0)
		colour.a = 1.0
	return colour


static func _albedo(id: String) -> Image:
	var material := load(MATERIALS % id) as BaseMaterial3D
	if material == null or material.albedo_texture == null:
		return null
	var picture := material.albedo_texture.get_image()
	if picture == null:
		return null
	if picture.is_compressed():
		picture.decompress()
	picture.resize(64, 64)
	return picture
