class_name DetailPlacement
extends RefCounted
## One placed Exterior Detail: which descriptor, which anchor, the handle sizes and
## the per-type parameters (BC3.3).
##
## The placement is value data only. `to_dict()` emits primitives (String, float,
## int, bool, Array of numbers) so it can live in BuildingBlueprint.authoring /
## ExteriorDraft's reserved `details` bucket, survive a JSON export, and never hold
## a Resource or a Node.
##
## Anchors are explicit: a slab edge, a wall run, a story, or the terrain. A bridge
## carries a second anchor in `span`. Anchoring is resolved by DetailsSolver from
## these values alone, so the same placement always produces the same geometry.

const ANCHOR_SLAB := &"slab"
const ANCHOR_WALL := &"wall"
const ANCHOR_STORY := &"story"
const ANCHOR_TERRAIN := &"terrain"
const ANCHOR_KINDS: Array[StringName] = [ANCHOR_SLAB, ANCHOR_WALL, ANCHOR_STORY, ANCHOR_TERRAIN]
const MAX_ID_LENGTH := 48

var id: StringName = &""
var descriptor_id: StringName = &""
var story_id: StringName = &""
var anchor_kind: StringName = ANCHOR_SLAB
## Plan point in metres, XZ. The solver projects it onto the host edge or wall.
var anchor_point := Vector2.ZERO
## The block, wall or loop the anchor belongs to, when one is known.
var anchor_source_id: StringName = &""
## Position along the host wall, 0..1, used when the source is a wall run.
var anchor_t := 0.5
## Which face of a free-standing wall the detail grows from: +1 or -1.
var face := 1
## Handle size in metres: along the host edge, and outward from it.
var width := 0.0
var depth := 0.0
## Height above the host floor, in 0.2 m split-level steps at the control.
var elevation_offset := 0.0
## Per-type controls (rail height, tread, span clearance, ...). String keys.
var params: Dictionary = {}
## Named material slot overrides: slot id -> palette material id. String keys.
var slots: Dictionary = {}
## The second anchor of a bridge. Empty for every other type.
## {kind: String, story_id: String, point: Vector2, source_id: String, t: float, face: int}
var span: Dictionary = {}


static func create(
	descriptor_id: StringName,
	story_id: StringName,
	anchor_kind: StringName,
	point: Vector2,
	source_id: StringName = &""
) -> DetailPlacement:
	var out := DetailPlacement.new()
	out.id = Ids.next(&"detail")
	out.descriptor_id = descriptor_id
	out.story_id = story_id
	out.anchor_kind = anchor_kind if ANCHOR_KINDS.has(anchor_kind) else ANCHOR_SLAB
	out.anchor_point = point
	out.anchor_source_id = source_id
	return out


func copy() -> DetailPlacement:
	var out := DetailPlacement.new()
	out.id = id
	out.descriptor_id = descriptor_id
	out.story_id = story_id
	out.anchor_kind = anchor_kind
	out.anchor_point = anchor_point
	out.anchor_source_id = anchor_source_id
	out.anchor_t = anchor_t
	out.face = face
	out.width = width
	out.depth = depth
	out.elevation_offset = elevation_offset
	out.params = params.duplicate(true)
	out.slots = slots.duplicate(true)
	out.span = span.duplicate(true)
	return out


# --- persistence -------------------------------------------------------------


## Primitive-only record. Unknown or non-primitive values are dropped rather than
## written into authoring data that later has to round-trip through a save.
func to_dict() -> Dictionary:
	return {
		"placement_id": String(id),
		"descriptor_id": String(descriptor_id),
		"story_id": String(story_id),
		"anchor": {
			"kind": String(anchor_kind),
			"point": encode_point(anchor_point),
			"source_id": String(anchor_source_id),
			"t": anchor_t,
			"face": face,
		},
		"size": {"width": width, "depth": depth},
		"elevation_offset": elevation_offset,
		"params": encode_map(params),
		"slots": encode_map(slots),
		"span": encode_span(span),
	}


## Structural decode. A row without a descriptor id or a finite anchor point is
## refused; optional fields fall back to defaults that the descriptor fills in.
static func from_dict(value: Dictionary) -> DetailPlacement:
	if value.is_empty():
		return null
	var out := DetailPlacement.new()
	out.id = StringName(str(value.get("placement_id", "")))
	out.descriptor_id = StringName(str(value.get("descriptor_id", "")))
	if String(out.descriptor_id).is_empty():
		return null
	out.story_id = StringName(str(value.get("story_id", "")))
	var anchor: Variant = value.get("anchor", {})
	if anchor is Dictionary:
		var anchor_row: Dictionary = anchor
		out.anchor_kind = StringName(str(anchor_row.get("kind", ANCHOR_SLAB)))
		out.anchor_point = decode_point(anchor_row.get("point", []))
		out.anchor_source_id = StringName(str(anchor_row.get("source_id", "")))
		out.anchor_t = clampf(float(anchor_row.get("t", 0.5)), 0.0, 1.0)
		out.face = -1 if int(anchor_row.get("face", 1)) < 0 else 1
	if not ANCHOR_KINDS.has(out.anchor_kind):
		out.anchor_kind = ANCHOR_SLAB
	if not (is_finite(out.anchor_point.x) and is_finite(out.anchor_point.y)):
		return null
	var size_row: Variant = value.get("size", {})
	if size_row is Dictionary:
		out.width = maxf(0.0, float((size_row as Dictionary).get("width", 0.0)))
		out.depth = maxf(0.0, float((size_row as Dictionary).get("depth", 0.0)))
	out.elevation_offset = float(value.get("elevation_offset", 0.0))
	if not is_finite(out.elevation_offset):
		out.elevation_offset = 0.0
	var params_row: Variant = value.get("params", {})
	if params_row is Dictionary:
		out.params = decode_map(params_row as Dictionary)
	var slots_row: Variant = value.get("slots", {})
	if slots_row is Dictionary:
		out.slots = decode_map(slots_row as Dictionary)
	var span_row: Variant = value.get("span", {})
	if span_row is Dictionary:
		out.span = decode_span(span_row as Dictionary)
	return out


# --- primitive helpers -------------------------------------------------------


static func encode_point(value: Variant) -> Array:
	var point := decode_point(value)
	return [point.x, point.y]


static func decode_point(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array:
		var rows: Array = value
		if rows.size() == 2:
			return Vector2(float(rows[0]), float(rows[1]))
	return Vector2.ZERO


## String keys and primitive values only. A Vector2 becomes [x, z]; anything else
## that is not a plain value is dropped.
static func encode_map(source: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var keys: Array = source.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	for key in keys:
		var encoded: Variant = encode_value(source[key])
		if encoded == null:
			continue
		out[str(key)] = encoded
	return out


static func decode_map(source: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in source.keys():
		var value: Variant = source[key]
		if value is Vector2:
			out[str(key)] = encode_point(value)
		else:
			out[str(key)] = value
	return out


static func encode_value(value: Variant) -> Variant:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return value
		TYPE_STRING_NAME:
			return String(value)
		TYPE_VECTOR2:
			return encode_point(value)
		TYPE_ARRAY:
			var rows: Array = []
			for row in value as Array:
				var encoded: Variant = encode_value(row)
				if encoded != null:
					rows.append(encoded)
			return rows
		TYPE_DICTIONARY:
			return encode_map(value as Dictionary)
	return null


static func encode_span(source: Dictionary) -> Dictionary:
	if source.is_empty():
		return {}
	return {
		"kind": str(source.get("kind", ANCHOR_SLAB)),
		"story_id": str(source.get("story_id", "")),
		"point": encode_point(source.get("point", Vector2.ZERO)),
		"source_id": str(source.get("source_id", "")),
		"t": float(source.get("t", 0.5)),
		"face": int(source.get("face", 1)),
	}


static func decode_span(source: Dictionary) -> Dictionary:
	if source.is_empty():
		return {}
	var out := {
		"kind": str(source.get("kind", ANCHOR_SLAB)),
		"story_id": str(source.get("story_id", "")),
		"point": decode_point(source.get("point", [])),
		"source_id": str(source.get("source_id", "")),
		"t": clampf(float(source.get("t", 0.5)), 0.0, 1.0),
		"face": -1 if int(source.get("face", 1)) < 0 else 1,
	}
	var point: Vector2 = out["point"]
	if not (is_finite(point.x) and is_finite(point.y)):
		return {}
	return out
