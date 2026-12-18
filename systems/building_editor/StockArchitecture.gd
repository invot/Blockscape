extends RefCounted
## Architectural trim is joined into the existing building mesh. All dimensions
## are in metres in a wall frame (+X along the run, +Z out toward the street).
## Repeated storeys use the same geometry in the district batcher.

const COLOURS := {
	&"stock_cottage": {&"timber": &"sage", &"roof": &"zinc"},
	&"stock_craftsman": {&"timber": &"navy"},
	&"stock_villa": {&"roof": &"terracotta", &"render": &"cream"},
	&"stock_market": {&"roof": &"zinc"},
	&"stock_garden_house": {&"roof": &"terracotta"},
	&"stock_station": {&"roof": &"zinc"},
	&"stock_bakery_shop": {&"timber": &"sage", &"awning": &"terracotta"},
	&"stock_brownstone": {&"render": &"limestone"},
	&"stock_marina_apartments": {&"render": &"porcelain"},
}


static func palette(id: StringName, materials: Dictionary) -> Dictionary:
	if not COLOURS.has(id):
		return materials
	var result := materials.duplicate()
	var finishes: Dictionary = COLOURS[id]
	for slot in finishes:
		if materials.has(finishes[slot]):
			result[slot] = materials[finishes[slot]]
	return result


static func _frame(wall: WallSegment, base: float, origin: Vector2) -> Transform3D:
	var along := (wall.end_pt - wall.start_pt).normalized()
	var right := Vector3(along.x, 0.0, along.y)
	var outward := right.cross(Vector3.DOWN)
	var start := wall.start_pt - origin
	return Transform3D(Basis(right, Vector3.UP, outward),
		Vector3(start.x, base, start.y) + outward * wall.thickness * 0.5)


# Supplement the authored tower openings with a curtain wall on the remaining
# solid spans. Preserve authored doors and windows, even on edited elevations.
static func tower_floor(s: MeshSurfaceSet, blueprint: BuildingBlueprint, level: int, base: float, origin: Vector2) -> void:
	if blueprint.id != &"stock_highstreet_tower":
		return
	var floor := blueprint.floors[level]
	if level == blueprint.storeys() - 1 and blueprint.roof_type == BuildingBlueprint.RoofType.PARAPET:
		_tower_plant(s, blueprint, base + floor.ceiling_height, origin)
	for wall in floor.walls:
		var frame := _frame(wall, base, origin)
		var width := wall.chord_length()
		var spans: Array[Vector2] = []
		for opening in wall.openings:
			spans.append(wall.opening_span(opening))
		spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		spans.append(Vector2(width, width))
		var x := 0.0
		for span in spans:
			var gap := span.x - x
			if gap > 1.2:
				var count := maxi(1, roundi(gap / 1.85))
				var bay := gap / count
				for i in count:
					var mid := x + (i + 0.5) * bay
					var h := wall.height - 0.92
					var tint := pane_tint(mid, width, 0)
					_panel(s, frame, mid, 0.4, bay - 0.16, h, 0.045, tint)
					_panel(s, frame, mid, 0.4 + h * 0.68, bay - 0.16, 0.07, 0.075, &"trim")
					_box(s, frame, Vector3(x + i * bay + 0.04, wall.height * 0.5, 0.055),
						Vector3(0.125, wall.height, 0.18), &"trim")
			x = maxf(span.y, x)
		_box(s, frame, Vector3(width * 0.5, wall.height - 0.18, 0.09),
			Vector3(width + 0.16, 0.25, 0.23), &"limestone" if level < 2 else &"trim")
		if level == 0:
			_box(s, frame, Vector3(width * 0.5, 3.45, 0.075),
				Vector3(width + 0.25, 0.18, 0.22), &"bronze")
		if level + 1 < blueprint.storeys() and blueprint.get_floor_slab(level + 1) != blueprint.get_floor_slab(level):
			var rail := frame.translated_local(Vector3(0, wall.height, -0.25))
			_panel(s, rail, width * 0.5, 0, width - 0.25, 0.92, 0, &"glass")
			_box(s, rail, Vector3(width * 0.5, 0.96, 0), Vector3(width - 0.25, 0.08, 0.08), &"trim")
			var posts := ceili(width / 2.0)
			for post in posts + 1:
				var x_post := 0.14 + post * (width - 0.28) / posts
				_box(s, rail, Vector3(x_post, 0.46, 0), Vector3(0.055, 0.95, 0.055), &"trim")


static func pane_tint(x: float, width: float, level: int) -> StringName:
	var shade := absi(roundi(x * 11.2 + width * 17) + level * 31) % 11
	if shade == 0 or shade == 4:
		return &"sky_glazing"
	return &"smoke_glazing" if shade == 7 else &"glazing"


static func _tower_plant(s: MeshSurfaceSet, blueprint: BuildingBlueprint, y: float, origin: Vector2) -> void:
	var slab := blueprint.get_floor_slab(blueprint.storeys() - 1)
	if slab.size() != 4:
		return
	var rect := Rect2(slab[0], Vector2.ZERO)
	for vertex in slab:
		rect = rect.expand(vertex)
	if minf(rect.size.x, rect.size.y) < 7.5:
		return
	var c := rect.get_center() - origin
	var f := Transform3D(Basis.IDENTITY, Vector3(c.x, y, c.y))
	_box(s, f, Vector3(0, 1.15, 0.95), Vector3(4.4, 2.3, 2.6), &"concrete")
	_box(s, f, Vector3(0, 2.34, 0.95), Vector3(4.65, 0.16, 2.85), &"trim")
	_box(s, f, Vector3(-1.36, 1.04, -0.37), Vector3(1, 2.06, 0.08), &"trim")
	for i in 7:
		_box(s, f, Vector3(0.65, 0.64 + i * 0.19, -0.4), Vector3(2.35, 0.105, 0.15), &"trim")
	for j in 3:
		var unit := f.translated_local(Vector3((j - 1) * 1.74, 0, -2.2))
		_box(s, unit, Vector3(0, 0.55, 0), Vector3(1.5, 1.1, 1.5), &"limestone")
		for i in 12:
			var p := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 12.0)
			var q := Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / 12.0)
			var center := unit.origin + Vector3.UP * 1.12
			s.add_triangle(center, center + p * 0.58, center + q * 0.58, Vector3.UP, &"trim")


static func details(s: MeshSurfaceSet, house: BuildingBlueprint, origin: Vector2) -> void:
	for level in house.storeys():
		var floor := house.floors[level]
		var base := house.floor_base_y(level)
		for side in floor.walls.size():
			var wall := floor.walls[side]
			var frame := _frame(wall, base, origin)
			var width := wall.chord_length()
			if level == 0 and side == 0:
				_entrance(s, frame, house.id, wall)
			if level > 0 and side % 2 == 0:
				match house.id:
					&"stock_villa", &"stock_marina_apartments":
						_balcony(s, frame, width / 2, width - 0.45, &"porcelain")
					&"stock_penthouse", &"stock_apartments", &"stock_lofts":
						for x in [width * 0.22, width * 0.78]:
							_balcony(s, frame, x, minf(3.5, width * 0.35), &"trim")
			if house.id in [&"stock_brownstone", &"stock_library", &"stock_station"]:
				for x in [0.15, width - 0.15]:
					_box(s, frame, Vector3(x, wall.height * 0.5, 0.1), Vector3(0.28, wall.height, 0.24), &"limestone")
			if house.id in [&"stock_villa", &"stock_brownstone", &"stock_cottage"] and side == 0:
				for opening in wall.openings:
					if opening["kind"] != "window":
						continue
					var center := float(opening["t"]) * width
					for sign_value in [-1.0, 1.0]:
						var x := center + float(sign_value) * (float(opening["width"]) * 0.5 + 0.19)
						_box(s, frame, Vector3(x, 1.65, 0.04), Vector3(0.24, 1.55, 0.095), &"navy")
	_rooftop(s, house, origin)


static func _entrance(s: MeshSurfaceSet, frame: Transform3D, id: StringName, wall: WallSegment) -> void:
	var width := wall.chord_length()
	if id in [&"stock_craftsman", &"stock_garden_house", &"stock_station", &"stock_library"]:
		var span := width - 0.75
		_box(s, frame, Vector3(width / 2, 0.09, 0.84), Vector3(span, 0.18, 1.7), &"limestone")
		_box(s, frame, Vector3(width / 2, 2.72, 0.9), Vector3(span + 0.38, 0.19, 1.95), &"roof")
		var count := 6 if width > 12.0 else 4
		for i in count:
			var x := 0.58 + (span - 0.41) * i / (count - 1)
			_box(s, frame, Vector3(x, 1.4, 1.5), Vector3(0.19, 2.55, 0.19), &"porcelain")
			_box(s, frame, Vector3(x, 0.44, 1.5), Vector3(0.39, 0.8, 0.39), &"brick")
			_box(s, frame, Vector3(x, 2.53, 1.5), Vector3(0.35, 0.17, 0.35), &"cream")
	if id in [&"stock_bakery_shop", &"stock_cafe", &"stock_corner_shop"]:
		# Projecting, alternating fabric panels with a hanging valance.
		var stripes := 15
		var pitch := (width - 0.45) / stripes
		for i in stripes:
			var x := 0.225 + (i + 0.5) * pitch
			var mat := &"awning" if i % 2 == 0 else &"cream"
			var shade := frame.translated_local(Vector3(x, 3.05, 0.0)).rotated_local(Vector3.RIGHT, 0.3)
			_box(s, shade, Vector3(0, 0, 0.63), Vector3(pitch, 0.055, 1.26), mat)
			_panel(s, frame, x, 2.49, pitch, 0.21, 1.21, mat)


static func _balcony(s: MeshSurfaceSet, f: Transform3D, x: float, w: float, finish: StringName) -> void:
	_box(s, f, Vector3(x, -0.045, 0.55), Vector3(w, 0.14, 1.15), finish)
	_box(s, f, Vector3(x, 0.97, 1.06), Vector3(w, 0.075, 0.075), &"trim")
	var panels := maxi(2, ceili(w / 1.25))
	for i in panels + 1:
		var px := x - w / 2 + i * w / panels
		_box(s, f, Vector3(px, 0.48, 1.06), Vector3(0.055, 0.97, 0.055), &"trim")
	_panel(s, f, x, 0.07, w, 0.86, 1.055, &"glass")
	for end in [x - w / 2, x + w / 2]:
		_box(s, f, Vector3(end, 0.97, 0.54), Vector3(0.075, 0.075, 1.12), &"trim")
		_box(s, f, Vector3(end, 0.48, 0.54), Vector3(0.025, 0.86, 1.04), &"glass")


static func _rooftop(s: MeshSurfaceSet, house: BuildingBlueprint, origin: Vector2) -> void:
	var slab := house.get_floor_slab(house.storeys() - 1)
	if slab.size() != 4:
		return
	var b := Rect2(slab[0], Vector2.ZERO)
	for point in slab:
		b = b.expand(point)
	var center := b.get_center() - origin
	var base := Transform3D(Basis.IDENTITY, Vector3(center.x, house.total_height(), center.y))
	var w := b.size.x
	var d := b.size.y
	match house.roof_type:
		BuildingBlueprint.RoofType.GABLE, BuildingBlueprint.RoofType.HIP:
			var pitch := tan(deg_to_rad(RoofGenerator.PITCH_DEG))
			if house.use_tag == &"residential":
				var x := -w * 0.27
				var z := d * 0.17
				var rise := (d * 0.5 - z) * pitch if w >= d else (w * 0.5 + x) * pitch
				if house.roof_type == BuildingBlueprint.RoofType.HIP:
					rise = minf(d * 0.5 - z, w * 0.5 + x) * pitch
				_chimney(s, base, x, z, rise + 1.12)
			if house.id in [&"stock_craftsman", &"stock_duplex", &"stock_terrace"]:
				# Dormers intersect the main pitch. Extend their sidewalls back
				# to the ridge so the junction is closed at every height.
				for x in [-w * 0.23, w * 0.23]:
					_dormer(s, base, x, -d / 2 + 0.88, 0.48, d / 2 - 0.88)
			if house.id == &"stock_station":
				_clock(s, base, d * pitch * 0.5)
		BuildingBlueprint.RoofType.MANSARD:
			for side in 2:
				var local := base.rotated_local(Vector3.UP, PI * side)
				var count := maxi(2, floori(w / 3.2))
				for i in count:
					_dormer(s, local, (i + 0.5) * w / count - w / 2, -d / 2 + 0.12, 0.3, 1.1)
		_:
			if house.id in [&"stock_brownstone", &"stock_lofts"]:
				for x in [-w * 0.38, w * 0.38]:
					_chimney(s, base, x, d * 0.32, 1.65)
			elif house.id in [&"stock_office", &"stock_office_tower", &"stock_clinic", &"stock_market"]:
				for side in [-1.0, 1.0]:
					var unit := base.translated_local(Vector3(float(side) * 1.45, 0.0, d * 0.18))
					_box(s, unit, Vector3(0, 0.62, 0), Vector3(2.1, 1.24, 1.7), &"limestone")
					_box(s, unit, Vector3(0, 1.26, 0), Vector3(1.8, 0.06, 1.4), &"trim")
					for i in 5:
						_box(s, unit, Vector3(0, 0.25 + i * 0.18, -0.86), Vector3(1.85, 0.09, 0.06), &"trim")


static func _chimney(s: MeshSurfaceSet, base: Transform3D, x: float, z: float, h: float) -> void:
	_box(s, base, Vector3(x, h * 0.5, z), Vector3(0.8, h, 0.64), &"brick")
	_box(s, base, Vector3(x, h, z), Vector3(1.0, 0.15, 0.84), &"limestone")
	for side in [-0.18, 0.18]:
		_box(s, base, Vector3(x + float(side), h + 0.18, z), Vector3(0.24, 0.33, 0.28), &"terracotta")


static func _dormer(s: MeshSurfaceSet, base: Transform3D, x: float, z: float, sill: float, depth: float) -> void:
	var f := base.translated_local(Vector3(x, sill, z))
	_box(s, f, Vector3(0, 0.66, depth * 0.5), Vector3(1.48, 1.32, depth), &"cream")
	_box(s, f, Vector3(0, 0.63, -0.02), Vector3(1.06, 0.96, 0.06), &"glazing")
	_box(s, f, Vector3(0, 0.63, -0.065), Vector3(0.07, 1.02, 0.06), &"porcelain")
	_box(s, f, Vector3(0, 0.11, -0.07), Vector3(1.26, 0.1, 0.16), &"porcelain")
	s.add_triangle(f * Vector3(-0.74, 1.32, 0), f * Vector3(0.74, 1.32, 0),
		f * Vector3(0, 1.82, 0), -f.basis.z, &"cream")
	for side in [-1.0, 1.0]:
		var pitch := f.translated_local(Vector3(0, 1.84, 0)).rotated_local(Vector3.BACK, -float(side) * 0.59)
		_box(s, pitch, Vector3(float(side) * 0.53, 0, depth * 0.5 - 0.08),
			Vector3(1.08, 0.11, depth + 0.16), &"trim")


static func _clock(s: MeshSurfaceSet, f: Transform3D, h: float) -> void:
	_box(s, f, Vector3(0, h * 0.5 + 1.15, 0), Vector3(2.7, h + 2.3, 2.7), &"brick")
	_box(s, f, Vector3(0, h + 2.34, 0), Vector3(3.1, 0.18, 3.1), &"limestone")
	for side in 4:
		var local := f.rotated_local(Vector3.UP, side * PI / 2)
		s.add_triangle(local * Vector3(-1.54, h + 2.43, 1.54), local * Vector3(1.54, h + 2.43, 1.54),
			local * Vector3(0, h + 4.4, 0), (local.basis.z + Vector3.UP * 0.78).normalized(), &"zinc")
		var face := local.translated_local(Vector3(0, h + 1.12, 1.38))
		for i in 16:
			var p := Vector3.RIGHT.rotated(Vector3.BACK, TAU * i / 16.0)
			var q := Vector3.RIGHT.rotated(Vector3.BACK, TAU * (i + 1) / 16.0)
			s.add_triangle(face.origin, face * (p * 0.88), face * (q * 0.88), local.basis.z, &"cream")
		_box(s, face, Vector3(0, 0.35, 0.04), Vector3(0.095, 0.7, 0.06), &"trim")
		_box(s, face, Vector3(0.22, 0, 0.04), Vector3(0.44, 0.095, 0.06), &"trim")


static func _panel(s: MeshSurfaceSet, f: Transform3D, x: float, y: float, w: float, h: float, z: float, mat: StringName) -> void:
	var a := f * Vector3(x - w * 0.5, y, z)
	var b := a + f.basis.x * w
	s.add_quad(a, b, b + f.basis.y * h, a + f.basis.y * h, f.basis.z, mat)


static func _box(s: MeshSurfaceSet, frame: Transform3D, center: Vector3, size: Vector3, mat: StringName) -> void:
	var half := size * 0.5
	var p := frame * center
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		var a := frame.basis[u] * half[u]
		var b := frame.basis[v] * half[v]
		for side in [-1.0, 1.0]:
			var n := frame.basis[axis] * float(side)
			var o := p + n * half[axis]
			s.add_quad(o - a - b, o + a - b, o + a + b, o - a + b, n, mat)
