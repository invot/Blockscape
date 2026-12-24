extends RefCounted
## BM9.2: example arrangements of the collections on a flat facade. Every wish is placed
## only where it fits: inside the facade, off the walk to the door, off doors and windows,
## and clear of what is already there. Use decor_library.arrange().

## Walk kept free from the door, metres out of the wall.
const WALK := 3.0
const SIDE := 0.15
const GAP := 0.04
## Narrower than this is a small facade and gets fewer things.
const LARGE := 8.0


static func keep_clear(facade: Dictionary) -> AABB:
	var door: Rect2 = facade.get("door", Rect2())
	if door.size.x <= 0.0:
		return AABB()
	return AABB(Vector3(door.position.x - SIDE, 0.0, 0.0),
		Vector3(door.size.x + SIDE * 2.0, maxf(door.end.y, 2.1), WALK))


static func arrange(collection: StringName, facade: Dictionary, box: Callable) -> Array[Dictionary]:
	var width: float = facade.get("width", 0.0)
	var height: float = facade.get("height", 0.0)
	var door: Rect2 = facade.get("door", Rect2())
	var windows: Array = facade.get("windows", [])
	var large := width >= LARGE
	var out: Array[Dictionary] = []
	var taken: Array[AABB] = []
	var walk := keep_clear(facade)
	var mid := door.get_center().x if door.size.x > 0.0 else width * 0.5

	# Tries each position in turn and keeps the first that fits. `over` lists the openings
	# (by index, -1 = the door) the item is meant to cover.
	var put := func(slot: String, id: StringName, spots: Array, scale := Vector3.ONE, text := "") -> bool:
		for spot: Vector3 in spots:
			var local: AABB = box.call(id, scale, text)
			var there := AABB(local.position + spot, local.size)
			if there.position.x < 0.0 or there.end.x > width or there.position.y < 0.0 or there.end.y > height + 0.001 and spot.z < 0.001:
				continue
			if walk.has_volume() and there.intersects(walk):
				continue
			var blocked := false
			for other: AABB in taken:
				if there.grow(GAP * 0.5).intersects(other):
					blocked = true
					break
			# Things on or near the wall never cover an opening; a sill box hangs below its own.
			if not blocked and there.position.z < 0.3:
				var face := Rect2(there.position.x, there.position.y, there.size.x, there.size.y)
				for hole: Rect2 in windows + [door]:
					if hole.size.x > 0.0 and face.intersects(hole.grow(-0.005)):
						blocked = true
						break
			if blocked:
				continue
			taken.append(there)
			out.append({"id": id, "position": spot, "scale": scale, "text": text, "slot": StringName(slot)})
			return true
		return false

	var beside := func(half: float, y: float, z: float) -> Array:
		var spots := []
		for extra: float in [0.0, 0.35, 0.8, 1.4]:
			var off := door.size.x * 0.5 + SIDE + GAP + half + extra
			spots.append(Vector3(mid + off, y, z))
			spots.append(Vector3(mid - off, y, z))
		return spots
	var ends := func(half: float, z: float) -> Array:
		var spots := []
		for extra: float in [0.05, 0.35, 0.6, 0.9, 1.2, 1.5, 1.9]:
			spots.append(Vector3(half + extra, 0.0, z))
			spots.append(Vector3(width - half - extra, 0.0, z))
		return spots
	# Spots along the ground, out from the wall, left to right.
	var along := func(half: float, z: float) -> Array:
		var spots := []
		var x := half + 0.1
		while x <= width - half - 0.1:
			spots.append(Vector3(x, 0.0, z))
			x += 0.25
		return spots
	var high := func(half: float, y: float) -> Array:
		var spots := []
		for x: float in [width - half - 0.25, half + 0.25, width * 0.3, width * 0.7, width * 0.5]:
			spots.append(Vector3(x, y, 0.0))
		return spots

	var lamp_y := 1.9
	var number_y := 1.55
	var sills := func(slot: String, only_upper: bool) -> void:
		for i in windows.size():
			var w: Rect2 = windows[i]
			if only_upper and w.position.y < 2.0:
				continue
			put.call("%s_%d" % [slot, i], &"window_box", [Vector3(w.get_center().x, w.position.y, 0.0)],
				Vector3(clampf(w.size.x, 0.5, 2.2), 1.0, 1.0))
	var shutters := func(slot: String, id: StringName) -> void:
		for i in windows.size():
			var w: Rect2 = windows[i]
			var sx := clampf(w.size.x * 0.5 / 0.45, 0.7, 1.4)
			var sy := clampf(w.size.y / 1.2, 0.5, 2.0)
			var scale := Vector3(sx, sy, 1.0)
			put.call("%s_left_%d" % [slot, i], id, [Vector3(w.position.x - 0.45 * sx - 0.01, w.position.y, 0.0)], scale)
			put.call("%s_right_%d" % [slot, i], id, [Vector3(w.end.x + 0.01, w.position.y, 0.0)], scale)
	var over_door := func(id: StringName) -> void:
		if door.size.x > 0.0:
			var wide: float = box.call(id, Vector3.ONE, "").size.x
			var sx := clampf((door.size.x + 0.7) / wide, 0.7, 2.0)
			var half: float = box.call(id, Vector3.ONE, "").size.y * 0.5
			put.call("canopy", id, [Vector3(mid, maxf(door.end.y, 2.1) + half + 0.06, 0.0)], Vector3(sx, 1.0, 1.0))
	var fascia := func() -> void:
		var top := maxf(door.end.y, 2.1)
		for w: Rect2 in windows:
			if w.position.y < 2.0:
				top = maxf(top, w.end.y)
		var sx := clampf((width - 0.8) / 2.4, 0.6, 2.5)
		put.call("fascia", &"sign_fascia", [Vector3(width * 0.5, top + 0.3, 0.0), Vector3(mid, top + 0.3, 0.0)], Vector3(sx, 1.0, 1.0))

	match collection:
		&"cottage":
			shutters.call("shutter", &"shutter_board")
			sills.call("window_box", false)
			put.call("light", &"light_lantern", beside.call(0.11, lamp_y, 0.0))
			put.call("number", &"house_number", beside.call(0.17, number_y, 0.0), Vector3.ONE, "12")
			put.call("pot_left", &"pot_round", beside.call(0.21, 0.0, 0.25))
			put.call("pot_right", &"pot_cluster", beside.call(0.425, 0.0, 0.27))
			put.call("mailbox", &"mailbox_post", ends.call(0.14, 1.3))
			if large:
				put.call("bench", &"bench", along.call(0.7, 0.32))
				put.call("basket", &"hanging_basket", beside.call(0.21, 2.2, 0.0))
				put.call("planter", &"planter_box", ends.call(0.5, 0.2))
		&"apartment":
			over_door.call(&"canopy_glass")
			shutters.call("shutter", &"shutter_louvre")
			sills.call("window_box", true)
			put.call("light", &"light_globe", beside.call(0.11, lamp_y, 0.0))
			put.call("number", &"house_number", beside.call(0.17, number_y, 0.0), Vector3.ONE, "24")
			put.call("mail", &"mailbox_bank" if large else &"mailbox_wall", beside.call(0.5 if large else 0.19, 1.15, 0.0))
			put.call("pot_left", &"pot_tall", beside.call(0.2, 0.0, 0.25))
			put.call("bins", &"bins", ends.call(0.65, 0.68))
			put.call("planter_a", &"planter_box", along.call(0.5, 0.2))
			put.call("pipe", &"downpipe", [Vector3(width - 0.1, 0.0, 0.0), Vector3(0.1, 0.0, 0.0)],
				Vector3(1.0, clampf((height - 0.1) / 3.0, 0.4, 5.0), 1.0))
			if large:
				put.call("pot_right", &"pot_tall", beside.call(0.2, 0.0, 0.25))
				put.call("planter_b", &"planter_box", along.call(0.5, 0.2))
				put.call("vent", &"vent_wall", high.call(0.25, height - 0.35))
				put.call("cooler", &"ac_unit", high.call(0.43, 2.55))
		&"shop":
			fascia.call()
			var lit := maxf(door.end.y, 2.1) + 0.77
			put.call("light_left", &"light_gooseneck", [Vector3(width * 0.22, lit, 0.0), Vector3(width * 0.15, 2.5, 0.0)])
			put.call("light_right", &"light_gooseneck", [Vector3(width * 0.78, lit, 0.0), Vector3(width * 0.85, 2.5, 0.0)])
			put.call("blade", &"sign_blade", [Vector3(width - 0.1, 2.65, 0.0), Vector3(0.1, 2.65, 0.0)])
			put.call("stand", &"display_stand", along.call(0.6, 0.55))
			put.call("menu", &"menu_aframe", beside.call(0.3, 0.0, 1.2))
			put.call("pot_left", &"pot_tall", beside.call(0.2, 0.0, 0.25))
			if large:
				put.call("rack", &"display_rack", along.call(0.45, 0.3))
				put.call("stand_b", &"display_stand", along.call(0.6, 0.55))
				put.call("pot_right", &"pot_tall", beside.call(0.2, 0.0, 0.25))
				put.call("planter", &"planter_box", ends.call(0.5, 0.2))
		&"cafe":
			fascia.call()
			put.call("blade", &"sign_blade", [Vector3(width - 0.1, 2.65, 0.0), Vector3(0.1, 2.65, 0.0)])
			put.call("light", &"light_globe", beside.call(0.11, lamp_y, 0.0))
			put.call("menu_board", &"menu_wall", beside.call(0.275, 1.35, 0.0))
			put.call("pot_left", &"pot_tall", beside.call(0.2, 0.0, 0.25))
			var tables := 4 if large else 2
			var placed := 0
			var x := 0.95
			while x <= width - 0.95 and placed < tables:
				var id: StringName = &"table_round" if placed % 2 == 0 else &"table_square"
				var chair: StringName = &"chair_bistro" if placed % 2 == 0 else &"chair_slat"
				if put.call("table_%d" % placed, id, [Vector3(x, 0.0, 1.25)]):
					put.call("chair_%d_a" % placed, chair, [Vector3(x - 0.62, 0.0, 1.25)])
					put.call("chair_%d_b" % placed, chair, [Vector3(x + 0.62, 0.0, 1.25)])
					placed += 1
					x += 1.95
				else:
					x += 0.25
			put.call("menu_stand", &"menu_aframe", ends.call(0.3, 2.2))
			if large:
				put.call("parasol", &"parasol", along.call(0.95, 2.95))
				put.call("basket", &"hanging_basket", beside.call(0.21, 2.2, 0.0))
				put.call("planter", &"planter_box", along.call(0.5, 0.2))
		&"office":
			over_door.call(&"canopy_slab")
			put.call("plaque", &"sign_plaque", beside.call(0.3, 1.5, 0.0))
			put.call("number", &"house_number", beside.call(0.17, 2.0, 0.0), Vector3.ONE, "100")
			put.call("trough_left", &"planter_trough", beside.call(0.7, 0.0, 0.3))
			put.call("trough_right", &"planter_trough", beside.call(0.7, 0.0, 0.3))
			put.call("bollard_left", &"light_bollard", beside.call(0.09, 0.0, 1.4))
			put.call("bollard_right", &"light_bollard", beside.call(0.09, 0.0, 1.4))
			if large:
				put.call("bench", &"bench", ends.call(0.7, 0.9))
				put.call("pot_left", &"pot_tall", ends.call(0.2, 0.25))
				put.call("pot_right", &"pot_tall", ends.call(0.2, 0.25))
				put.call("cooler", &"ac_unit", high.call(0.43, height - 0.4))
		&"industrial":
			put.call("light", &"light_gooseneck", [Vector3(mid, maxf(door.end.y, 2.1) + 0.3, 0.0)])
			put.call("number", &"house_number", beside.call(0.23, 1.9, 0.0), Vector3.ONE, "7B")
			put.call("meter", &"meter_box", beside.call(0.225, 1.3, 0.0))
			put.call("pipe", &"downpipe", [Vector3(width - 0.1, 0.0, 0.0), Vector3(0.1, 0.0, 0.0)],
				Vector3(1.0, clampf((height - 0.1) / 3.0, 0.4, 5.0), 1.0))
			put.call("vent", &"vent_wall", high.call(0.25, height - 0.35))
			put.call("drum", &"drum", ends.call(0.3, 0.33))
			put.call("pallets", &"pallet_stack", ends.call(0.6, 0.45))
			if large:
				put.call("bins", &"bins", ends.call(0.65, 0.68))
				put.call("drum_b", &"drum", ends.call(0.3, 0.33))
				put.call("cooler", &"ac_unit", high.call(0.43, 2.55))
				put.call("vent_b", &"vent_wall", high.call(0.25, height - 0.35))
				put.call("bollard", &"light_bollard", beside.call(0.09, 0.0, 0.6))
	return out
