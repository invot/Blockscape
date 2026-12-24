class_name ClimberRules
extends RefCounted
## Climbing plants (CR-103): how a plant names the support it grows on, what of it is saved,
## and what the player may change. Pure functions over plain data, shared by every lane.
##
## A plant is a row that holds the player's wish. Where it stands and how far it gets is
## worked out from the supports each time and never written back, so a plant outlives a
## wall, trellis or fence that is gone for the moment. Stems, leaves and meshes are never saved.
##
## Row: {id, species, host, seed, gen, look, cuts}. Unknown keys and rows this build can't
## read are kept as they are. Interface: agent-runs/build-mode/wave-8/BM8.5.interface.md.

## Keys in BuildingBlueprint.blocks, written only when there are rows.
const KEY := "climbers"
const KEY_CENTS := "climber_cents"

const WALL := "wall"             ## a wall of a part or cut-out, {sid, face, from, at_m}
const ATTACHMENT := "attachment" ## a trellis, or with `n` a post of a porch or pergola, {sid, n?, from, at_m}
const FENCE := "fence"           ## a fence or garden wall of the district, {fence, side, from, at_m, x_m, z_m}

const OK := &"ok"
const MOVED := &"moved"     ## drawn, but not exactly where it was planted
const PENDING := &"pending" ## its host is still to be loaded: not drawn, not reported
const LOST := &"lost"       ## not drawn, not paid for, reported

const CODE_LOST := &"climber_lost"
## The rules a new plant grows by. A change that would move leaves of saved plants gets the next number.
## A row without the key is as old as they get: 1.
const GEN := 2
## One planted root. Growing, pruning and another species or colour are free.
const ROOT_CENTS := 4_500
const SNAP_M := 0.01
const MAX_CUTS := 256
## How far a root steps aside for a door or another part before the plant counts as lost.
const ASIDE_M := 2.0
const ASIDE_STEP := 0.05
## Room a root needs above the ground, to be clear of a door.
const FOOT_M := 0.1

## What the player can set. `look` holds only what was set; the rest is this default.
const SETTINGS := {
	"coverage": {"min": 0.1, "max": 1.0, "step": 0.05, "default": 0.8},
	"height_m": {"min": 0.0, "max": 20.0, "step": 0.1, "default": 0.0}, ## 0 = as high as it gets
	"spread_m": {"min": 0.0, "max": 20.0, "step": 0.1, "default": 0.0}, ## 0 = as wide as it gets
	"maturity": {"min": 0.05, "max": 1.0, "step": 0.05, "default": 1.0},
	"density": {"min": 0.1, "max": 1.0, "step": 0.05, "default": 0.8},
	"direction": {"min": -1.0, "max": 1.0, "step": 0.05, "default": 0.0}, ## -1 to the start, 0 up, 1 to the end
	"bloom": {"default": ""}, ## a colour of the species, "" = its own
}
## What a setting that was never touched means to plants of older rules, by their `gen`.
const OLDER := {1: {"coverage": 0.6, "density": 0.6}}


# --- rows ---------------------------------------------------------------------


static func make(id: Variant, species: String, host: Dictionary, plant_seed: int, look: Dictionary = {}) -> Dictionary:
	var out := {"id": id, "species": species, "host": host.duplicate(true), "seed": plant_seed, "gen": GEN, "look": {}, "cuts": []}
	return with_values(out, look)


## A row the game can work with. A damaged one is left alone and shown nowhere.
static func is_usable(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var row: Dictionary = value
	var id: Variant = row.get("id")
	var named: bool = (_is_number(id) and int(id) > 0) or ((id is String or id is StringName) and not str(id).is_empty())
	return named and not str(row.get("species", "")).is_empty() and _is_number(row.get("seed")) \
		and row.get("look", {}) is Dictionary and row.get("cuts", []) is Array and is_host(row.get("host"))


static func is_host(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var host: Dictionary = value
	for key: Variant in host:
		if str(key).ends_with("_m") and not _is_number(host[key]):
			return false
	if not _is_number(host.get("at_m")) or not str(host.get("from", BuildDetail.FROM_START)) in \
			[BuildDetail.FROM_START, BuildDetail.FROM_END, BuildDetail.FROM_CENTER]:
		return false
	match str(host.get("kind", "")):
		WALL:
			return _is_number(host.get("sid")) and _is_number(host.get("face")) and int(host["face"]) >= 0 and int(host["face"]) <= 3
		ATTACHMENT:
			return _is_number(host.get("sid")) and _is_number(host.get("n", 0))
		FENCE:
			return not str(host.get("fence", "")).is_empty() and _is_number(host.get("side", 1)) \
				and _is_number(host.get("x_m")) and _is_number(host.get("z_m")) and _is_number(host.get("facing_deg"))
	return false


static func _is_number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value))


static func _same(a: Variant, b: Variant) -> bool:
	return int(a) == int(b) if _is_number(a) and _is_number(b) else not _is_number(a) and not _is_number(b) and str(a) == str(b)


static func find(rows: Array, id: Variant) -> Dictionary:
	for row: Variant in rows:
		if is_usable(row) and _same(row["id"], id):
			return row
	return {}


## Every number in use, those of damaged rows too, so none is given out twice.
static func ids(rows: Array) -> Array[int]:
	var out: Array[int] = []
	for row: Variant in rows:
		if row is Dictionary and _is_number((row as Dictionary).get("id")):
			out.append(int(row["id"]))
	return out


## A copy of the rows in which this one replaces the row with its id, or comes last.
static func with_row(rows: Array, row: Dictionary) -> Array:
	var out := rows.duplicate(true)
	for i in out.size():
		if out[i] is Dictionary and _same((out[i] as Dictionary).get("id"), row["id"]):
			out[i] = row.duplicate(true)
			return out
	out.append(row.duplicate(true))
	return out


static func without(rows: Array, id: Variant) -> Array:
	return rows.duplicate(true).filter(func(row: Variant) -> bool:
		return not (row is Dictionary and _same((row as Dictionary).get("id"), id)))


static func value_of(row: Dictionary, key: String) -> Variant:
	var look: Dictionary = row.get("look", {})
	var older: Dictionary = OLDER.get(gen_of(row), {})
	return look.get(key, older.get(key, (SETTINGS[key] as Dictionary)["default"]))


## The rules a plant was planted with, 1 for a row that doesn't say. Settings without a
## plant (`{look}`, what a tool will plant next) follow the newest.
static func gen_of(row: Dictionary) -> int:
	if _is_number(row.get("gen")):
		return int(row["gen"])
	return 1 if row.has("species") else GEN


## A copy of the row with `species` or settings changed. Values are held to their range; what
## can't be read is ignored. Place, seed and pruning stay.
static func with_values(row: Dictionary, values: Dictionary) -> Dictionary:
	var out := row.duplicate(true)
	var look: Dictionary = out.get("look", {})
	for key: Variant in values:
		var value: Variant = values[key]
		if str(key) == "species":
			if not str(value).is_empty():
				out["species"] = str(value)
			continue
		if not SETTINGS.has(str(key)):
			continue
		var rule: Dictionary = SETTINGS[str(key)]
		if rule.has("min"):
			if _is_number(value):
				look[str(key)] = clampf(snappedf(float(value), float(rule["step"])), float(rule["min"]), float(rule["max"]))
		else:
			look[str(key)] = str(value)
	out["look"] = look
	return out


# --- hosts --------------------------------------------------------------------


static func wall_host(sid: int, face: int, length_m: float, along_m: float) -> Dictionary:
	var out := {"kind": WALL, "sid": sid, "face": face}
	out.merge(_anchor(length_m, along_m))
	return out


## `n` is the number of a post, -1 for a trellis.
static func attachment_host(sid: int, length_m: float, along_m: float, n: int = -1) -> Dictionary:
	var out := {"kind": ATTACHMENT, "sid": sid}
	if n >= 0:
		out["n"] = n
	out.merge(_anchor(length_m, along_m))
	return out


## `at` is the root in the district and `out_of` the way the plant faces: another fence that is
## drawn there takes the plant.
static func fence_host(fence_id: StringName, side: int, length_m: float, along_m: float, at: Vector2, out_of: Vector2) -> Dictionary:
	var out := {"kind": FENCE, "fence": String(fence_id), "side": -1 if side < 0 else 1}
	out.merge(_anchor(length_m, along_m))
	out["x_m"] = snappedf(at.x, SNAP_M)
	out["z_m"] = snappedf(at.y, SNAP_M)
	out["facing_deg"] = roundi(rad_to_deg(out_of.angle()))
	return out


## The host for a root on a surface, whatever kind it is. {} where nothing can root.
static func host_on(surface: Dictionary, along_m: float) -> Dictionary:
	var host: Dictionary = surface["host"]
	var length := (surface["size"] as Vector2).x
	match str(host.get("kind", "")):
		WALL:
			return wall_host(int(host["sid"]), int(host["face"]), length, along_m)
		ATTACHMENT:
			return attachment_host(int(host["sid"]), length, along_m, int(host.get("n", -1)))
		FENCE:
			var frame := frame_at(surface, Vector2(along_m, 0.0))
			return fence_host(StringName(str(host["fence"])), int(host["side"]), length, along_m,
				Vector2(frame.origin.x, frame.origin.z), Vector2(frame.basis.z.x, frame.basis.z.z))
	return {}


## The key of the surface a host names (BM8.1, section 2).
static func key_of(host: Dictionary) -> String:
	match str(host.get("kind", "")):
		WALL:
			return "wall:%d:%d" % [int(host["sid"]), int(host["face"])]
		ATTACHMENT:
			return "post:%d:%d" % [int(host["sid"]), int(host["n"])] if host.has("n") else "trellis:%d" % int(host["sid"])
		FENCE:
			return "fence:%s:%d" % [str(host["fence"]), -1 if int(host.get("side", 1)) < 0 else 1]
	return ""


static func _anchor(length_m: float, along_m: float) -> Dictionary:
	var host := AttachmentRules.attachment_host(0, 0, length_m, along_m)
	return {"from": host["from"], "at_m": host["at_m"]}


## The plants on these parts and attachments, {number: anything}.
static func hosted_by(rows: Array, sids: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for row: Variant in rows:
		if is_usable(row) and row["host"]["kind"] != FENCE and sids.has(int(row["host"]["sid"])):
			out.append(int(row["id"]))
	return out


## New rows for copied parts and attachments, `names` {old number: new number}, numbered from
## `first_id`. A copy looks like its original, pruning included.
static func copied(rows: Array, names: Dictionary, first_id: int) -> Array:
	var out: Array = []
	for id in hosted_by(rows, names):
		var row := find(rows, id).duplicate(true)
		row["id"] = first_id + out.size()
		row["host"]["sid"] = names[int(row["host"]["sid"])]
		out.append(row)
	return out


## A copy that grows the other way round, for a support that was mirrored along its length.
static func mirrored(row: Dictionary) -> Dictionary:
	var out := row.duplicate(true)
	var host: Dictionary = out["host"]
	match str(host.get("from", BuildDetail.FROM_START)):
		BuildDetail.FROM_START:
			host["from"] = BuildDetail.FROM_END
		BuildDetail.FROM_END:
			host["from"] = BuildDetail.FROM_START
		_:
			host["at_m"] = -float(host["at_m"])
	if (out.get("look", {}) as Dictionary).has("direction"):
		out["look"]["direction"] = -float(out["look"]["direction"])
	for mark: Variant in out.get("cuts", []):
		if is_mark(mark):
			mark["x"] = -float(mark["x"])
	return out


# --- surfaces -----------------------------------------------------------------
# The rows of BM8.1.interface.md, section 2: {key, kind, host, origin, along, up, out, size,
# outline, clear, supports, cling, foot, next, stamp}, never saved. A support that bends or
# folds over also has `panels`: [{rect: Rect2 (u, v), frame: Transform3D}], frame at u, v = 0.


static func panels_of(surface: Dictionary) -> Array:
	if surface.get("panels") is Array and not (surface["panels"] as Array).is_empty():
		return surface["panels"]
	return [{"rect": Rect2(Vector2.ZERO, surface["size"]),
		"frame": Transform3D(Basis(surface["along"], surface["up"], surface["out"]), surface["origin"])}]


## The point (u, v), `off` metres in front of the support.
static func at_uv(surface: Dictionary, uv: Vector2, off: float = 0.0) -> Vector3:
	return frame_at(surface, uv) * Vector3(0.0, 0.0, off)


## x along the support, y up it, z out of it, with its origin at (u, v).
static func frame_at(surface: Dictionary, uv: Vector2) -> Transform3D:
	var best := {}
	var away := INF
	for panel: Dictionary in panels_of(surface):
		var rect: Rect2 = panel["rect"]
		var gap := uv.distance_squared_to(uv.clamp(rect.position, rect.end))
		if gap < away:
			away = gap
			best = panel
	return (best["frame"] as Transform3D).translated_local(Vector3(uv.x, uv.y, 0.0))


## True where a plant may be: on the support and in no opening.
static func is_clear(surface: Dictionary, uv: Vector2) -> bool:
	if not _inside(surface, uv):
		return false
	for gap: Dictionary in surface.get("clear", []):
		if Geometry2D.is_point_in_polygon(uv, gap["points"]):
			return false
	return true


static func _inside(surface: Dictionary, uv: Vector2) -> bool:
	var outline: PackedVector2Array = surface.get("outline", PackedVector2Array())
	if outline.size() < 3:
		return Rect2(Vector2.ZERO, surface["size"]).grow(0.001).has_point(uv)
	return Geometry2D.is_point_in_polygon(uv, outline)


static func foot_v(surface: Dictionary, u: float) -> float:
	var foot: PackedVector2Array = surface.get("foot", PackedVector2Array())
	if foot.is_empty():
		return 0.0
	for i in range(1, foot.size()):
		if u <= foot[i].x:
			var run := foot[i].x - foot[i - 1].x
			return lerpf(foot[i - 1].y, foot[i].y, clampf((u - foot[i - 1].x) / run, 0.0, 1.0)) if run > 0.0 else foot[i].y
	return foot[-1].y


## The first support a ray meets from its planted side: {key, surface, uv, distance} or {}.
## For planting, and for pruning in the space the marks are in.
static func hit(surfaces: Array, origin: Vector3, direction: Vector3, limit: float = INF) -> Dictionary:
	var best := {}
	var nearest := limit
	for surface: Dictionary in surfaces:
		for panel: Dictionary in panels_of(surface):
			var frame: Transform3D = panel["frame"]
			var lean := direction.dot(frame.basis.z)
			if lean > -0.0001:
				continue
			var distance := (frame.origin - origin).dot(frame.basis.z) / lean
			if distance <= 0.0 or distance >= nearest:
				continue
			# The frame of a fence on a slope is skewed.
			var point := frame.affine_inverse() * (origin + direction * distance)
			var uv := Vector2(point.x, point.y)
			if (panel["rect"] as Rect2).grow(0.001).has_point(uv) and _inside(surface, uv):
				nearest = distance
				best = {"key": surface["key"], "surface": surface, "uv": uv, "distance": distance}
	return best


## Where a plant roots now: {status, key, surface, root_m: Vector2 (u, v), reason}. `reason`
## is what the player reads when it is lost or stands somewhere else.
static func locate(row: Dictionary, surfaces: Array) -> Dictionary:
	var host: Dictionary = row["host"]
	var surface := _surface_for(host, surfaces)
	if surface.is_empty():
		return _lost("Its %s is gone." % {WALL: "wall", ATTACHMENT: "support", FENCE: "fence"}.get(host["kind"], "support"))
	var length := (surface["size"] as Vector2).x
	var wish := BuildDetail.resolve(host, length)
	var u := _free_root(surface, clampf(wish, 0.0, length), length)
	if u < 0.0:
		return _lost("Something stands on the ground it grows from.")
	var same := absf(u - wish) < 0.006 and str(surface["key"]) == key_of(host)
	return {"status": OK if same else MOVED, "key": surface["key"], "surface": surface, "root_m": Vector2(u, foot_v(surface, u)),
		"reason": "" if same else "It moved aside, because the place it was planted is taken or gone."}


static func _lost(reason: String) -> Dictionary:
	return {"status": LOST, "key": "", "surface": {}, "root_m": Vector2.ZERO, "reason": reason}


## The surface with the host's key. For a post that is no longer there the nearest one of
## the same porch; the lower number wins a tie.
static func _surface_for(host: Dictionary, surfaces: Array) -> Dictionary:
	var wanted := key_of(host)
	var spare := {}
	var away := 1 << 30
	for surface: Dictionary in surfaces:
		if str(surface["key"]) == wanted:
			return surface
		var on: Dictionary = surface["host"]
		if host.has("n") and on.has("n") and str(on.get("kind", "")) == ATTACHMENT and int(on["sid"]) == int(host["sid"]):
			var apart := absi(int(on["n"]) - int(host["n"])) * 2 + int(int(on["n"]) > int(host["n"]))
			if apart < away:
				away = apart
				spare = surface
	return spare


## The free place nearest to `at`, within ASIDE_M, or -1. The start wins a tie.
static func _free_root(surface: Dictionary, at: float, length: float) -> float:
	if length <= 0.0:
		return -1.0
	for i in roundi(ASIDE_M / ASIDE_STEP) + 1:
		for u: float in [at - i * ASIDE_STEP, at + i * ASIDE_STEP]:
			if u >= 0.0 and u <= length and is_clear(surface, Vector2(clampf(u, 0.005, maxf(length - 0.005, 0.005)), maxf(foot_v(surface, u), 0.0) + FOOT_M)):
				return u
	return -1.0


## What ClimberGrowth.grow() takes (BM8.2, section 1).
static func plant_of(row: Dictionary, spot: Dictionary) -> Dictionary:
	var out := {"species": str(row["species"]), "seed": int(row["seed"]), "gen": gen_of(row),
		"root_m": spot["root_m"], "pruned": []}
	for key: String in SETTINGS:
		out[key] = value_of(row, key)
	for mark: Variant in row.get("cuts", []):
		if is_mark(mark):
			out["pruned"].append({"x": float(mark["x"]), "y": float(mark["y"]), "r": float(mark["r"])})
	return out


# --- pruning ------------------------------------------------------------------
# A mark says "nothing grows here": {x, y, r}, metres from the root along the support. It goes
# where the root goes, so a wall or trellis that is resized or moved keeps the shape.


static func is_mark(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	for key: String in ["x", "y", "r"]:
		if not _is_number((value as Dictionary).get(key)):
			return false
	return float(value["r"]) > 0.0


## A copy of the row pruned around `at`, metres from the root. The same row when that is
## pruned already or the plant holds all the marks it can.
static func pruned(row: Dictionary, at: Vector2, radius: float) -> Dictionary:
	var cuts: Array = row.get("cuts", [])
	if radius <= 0.0 or cuts.size() >= MAX_CUTS:
		return row
	for mark: Variant in cuts:
		if is_mark(mark) and Vector2(mark["x"], mark["y"]).distance_to(at) + radius <= float(mark["r"]) + 0.05:
			return row
	var out := row.duplicate(true)
	cuts = out.get("cuts", [])
	cuts.append({"x": snappedf(at.x, SNAP_M), "y": snappedf(at.y, SNAP_M), "r": snappedf(radius, SNAP_M)})
	out["cuts"] = cuts
	return out


## A copy in which the marks around `at` are gone and the plant grows there again.
static func regrown(row: Dictionary, at: Vector2, radius: float) -> Dictionary:
	var cuts: Array = row.get("cuts", [])
	var kept := cuts.filter(func(mark: Variant) -> bool:
		return not is_mark(mark) or Vector2(mark["x"], mark["y"]).distance_to(at) > radius)
	if kept.size() == cuts.size():
		return row
	var out := row.duplicate(true)
	out["cuts"] = kept.duplicate(true)
	return out


static func unpruned(row: Dictionary) -> Dictionary:
	var out := row.duplicate(true)
	out["cuts"] = []
	return out


# --- what the player is told, and the price -----------------------------------


static func lost_issue(row: Dictionary, label: String, reason: String) -> Dictionary:
	return {"code": CODE_LOST, "severity": AttachmentRules.ADVISORY, "target": row["id"],
		"reason": "The %s doesn't grow now. %s" % [label.to_lower(), reason], "remedy": "Move it to another place or remove it."}


## What the climbers of a building add to its price. The plan stores the sum of those that grow.
static func price_of(blocks: Dictionary) -> int:
	var cents: Variant = blocks.get(KEY_CENTS, 0)
	return maxi(0, int(cents)) if _is_number(cents) and blocks.get(KEY) is Array else 0
