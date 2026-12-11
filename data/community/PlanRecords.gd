class_name PlanRecords
extends RefCounted
## Validation table for manual-edit records (DESIGN.md §6.6).
##
## Every record is `{kind: StringName, ...payload}`. `validate(record)` returns "" for
## a usable record and a human-readable reason otherwise, so the session's
## `apply_edit()` can refuse a malformed intent with a message instead of a crash.
##
## The table is the contract the editing modules (CP2.1, Wave 3) and the pipeline's
## `StreetOverrides.apply()` share. A module that needs a new kind reports it; the
## integrator adds it here (and to DESIGN.md §6.6) in one place.
##
## Two payload spellings deserve a note:
## - `add_gap`'s gap kind is `gap_kind`, because `kind` is the record discriminator.
## - `split_lot.parts` is an Array of cut positions t in (0, 1), at least one cut.
## - `set_param.value` may be null, meaning "reset to the parameter's default".
## `set_edges`, `set_entries`, `set_zone`, `remove_zone`, `set_param` and `set_name`
## change the plan directly (§6.6 Plan group); they are validated here but are not
## stored as overrides.

const EDGE_CLASSES: Array[StringName] = [
	&"collector", &"local", &"alley", &"bike", &"walk", &"existing",
]
const GAP_KINDS: Array[StringName] = [&"green", &"walk", &"easement"]

## kind -> {field: expected Variant type}. TYPE_STRING_NAME fields also accept a
## String; numeric floats accept an int; TYPE_NIL means "any value, must be present".
const _SPECS := {
	&"move_node": {"key": TYPE_STRING_NAME, "pos": TYPE_VECTOR2},
	&"delete_edge": {"key": TYPE_STRING_NAME},
	&"add_edge": {
		"key": TYPE_STRING_NAME,
		"a": TYPE_STRING_NAME,
		"b": TYPE_STRING_NAME,
		"class": TYPE_STRING_NAME,
		"profile_id": TYPE_STRING_NAME,
		"is_curve": TYPE_BOOL,
		"bulge": TYPE_FLOAT,
	},
	&"set_edge_profile": {
		"key": TYPE_STRING_NAME, "class": TYPE_STRING_NAME, "profile_id": TYPE_STRING_NAME,
	},
	&"set_edge_curve": {"key": TYPE_STRING_NAME, "bulge": TYPE_FLOAT},
	&"pin_station": {
		"block_key": TYPE_STRING_NAME,
		"edge_key": TYPE_STRING_NAME,
		"t": TYPE_FLOAT,
		"kind_after": TYPE_STRING_NAME,
	},
	&"unpin_station": {
		"block_key": TYPE_STRING_NAME, "edge_key": TYPE_STRING_NAME, "t": TYPE_FLOAT,
	},
	&"move_station": {
		"block_key": TYPE_STRING_NAME,
		"index": TYPE_INT,
		"edge_key": TYPE_STRING_NAME,
		"t": TYPE_FLOAT,
	},
	&"place_lot": {
		"block_key": TYPE_STRING_NAME,
		"edge_key": TYPE_STRING_NAME,
		"t_center": TYPE_FLOAT,
		"width": TYPE_FLOAT,
	},
	&"freeform_lot": {"block_key": TYPE_STRING_NAME, "polygon": TYPE_PACKED_VECTOR2_ARRAY},
	&"merge_lots": {
		"block_key": TYPE_STRING_NAME, "lot_a": TYPE_STRING_NAME, "lot_b": TYPE_STRING_NAME,
	},
	&"split_lot": {
		"block_key": TYPE_STRING_NAME, "lot_key": TYPE_STRING_NAME, "parts": TYPE_ARRAY,
	},
	&"add_gap": {
		"block_key": TYPE_STRING_NAME,
		"edge_key": TYPE_STRING_NAME,
		"t0": TYPE_FLOAT,
		"t1": TYPE_FLOAT,
		"gap_kind": TYPE_STRING_NAME,
	},
	&"remove_gap": {"block_key": TYPE_STRING_NAME, "gap_key": TYPE_STRING_NAME},
	&"set_block_alley": {"block_key": TYPE_STRING_NAME, "on": TYPE_BOOL},
	&"set_lot_garage": {"lot_key": TYPE_STRING_NAME, "garage": TYPE_STRING_NAME},
	&"set_block_depth": {"block_key": TYPE_STRING_NAME, "depth_m": TYPE_FLOAT},
	&"set_edges": {"edges": TYPE_ARRAY},
	&"set_entries": {"entries": TYPE_ARRAY},
	&"set_zone": {"key": TYPE_STRING_NAME, "category": TYPE_INT},
	&"remove_zone": {"key": TYPE_STRING_NAME},
	&"set_param": {"key": TYPE_STRING_NAME, "value": TYPE_NIL},
	&"set_name": {"name": TYPE_STRING},
}


## "" when the record is usable, otherwise why it is not. Never throws.
static func validate(record: Dictionary) -> String:
	if not record.has("kind"):
		return "record has no 'kind'"
	var kind := StringName(str(record["kind"]))
	if kind == &"":
		return "'kind' must be a StringName"
	if not _SPECS.has(kind):
		return "unknown record kind '%s'" % kind
	var spec: Dictionary = _SPECS[kind]
	var type_reason := _check_types(kind, record, spec)
	if not type_reason.is_empty():
		return type_reason
	return _check_values(kind, record)


## Every kind this build understands. The session lists these in its debug view.
static func kinds() -> Array[StringName]:
	var out: Array[StringName] = []
	for key in _SPECS.keys():
		out.append(StringName(key))
	return out


static func is_known(kind: StringName) -> bool:
	return _SPECS.has(kind)


# --- internals --------------------------------------------------------------

static func _check_types(kind: StringName, record: Dictionary, spec: Dictionary) -> String:
	for field in spec.keys():
		var field_name := String(field)
		if not record.has(field) and not record.has(field_name):
			return "%s: missing '%s'" % [kind, field_name]
		var value: Variant = record[field] if record.has(field) else record[field_name]
		var want := int(spec[field])
		if want == TYPE_NIL:
			continue
		if want == TYPE_STRING_NAME:
			if not (value is String or value is StringName):
				return "%s: '%s' must be a StringName (got %s)" % [kind, field_name, type_string(typeof(value))]
			if field_name != "kind_after" and StringName(str(value)) == &"":
				return "%s: '%s' must not be empty" % [kind, field_name]
			continue
		if want == TYPE_FLOAT and (value is float or value is int):
			continue
		if want == TYPE_PACKED_VECTOR2_ARRAY and value is Array:
			continue
		if typeof(value) != want:
			return "%s: '%s' must be %s (got %s)" % [
				kind, field_name, type_string(want), type_string(typeof(value)),
			]
	return ""


static func _check_values(kind: StringName, record: Dictionary) -> String:
	match kind:
		&"move_node":
			if not _is_finite_point(record["pos"]):
				return "move_node: 'pos' must be finite"
		&"add_edge", &"set_edge_profile":
			var edge_class := StringName(str(record["class"]))
			if not EDGE_CLASSES.has(edge_class):
				return "%s: 'class' must be one of %s (got '%s')" % [kind, EDGE_CLASSES, edge_class]
			if StringName(str(record["profile_id"])) == &"":
				return "%s: 'profile_id' must not be empty" % kind
			if kind == &"add_edge":
				var bulge := float(record["bulge"])
				if not is_finite(bulge):
					return "add_edge: 'bulge' must be finite"
		&"set_edge_curve":
			if not is_finite(float(record["bulge"])):
				return "set_edge_curve: 'bulge' must be finite"
		&"pin_station", &"unpin_station", &"move_station":
			var t_reason := _check_unit(kind, record, "t")
			if not t_reason.is_empty():
				return t_reason
			if kind == &"move_station" and int(record["index"]) < 0:
				return "move_station: 'index' must be >= 0 (got %d)" % int(record["index"])
		&"place_lot":
			var centre_reason := _check_unit(kind, record, "t_center")
			if not centre_reason.is_empty():
				return centre_reason
			var width := float(record["width"])
			if not is_finite(width) or width <= 0.0:
				return "place_lot: 'width' must be > 0 (got %s)" % width
		&"freeform_lot":
			var polygon_size := _polygon_size(record["polygon"])
			if polygon_size < 3:
				return "freeform_lot: 'polygon' needs 3 or more points (got %d)" % polygon_size
		&"merge_lots":
			if StringName(str(record["lot_a"])) == StringName(str(record["lot_b"])):
				return "merge_lots: 'lot_a' and 'lot_b' must differ"
		&"split_lot":
			var parts: Array = record["parts"]
			if parts.is_empty():
				return "split_lot: 'parts' needs at least one cut"
			for part in parts:
				if not (part is float or part is int):
					return "split_lot: every cut in 'parts' must be a number"
				var cut := float(part)
				if not is_finite(cut) or cut <= 0.0 or cut >= 1.0:
					return "split_lot: cuts in 'parts' must be in (0, 1) (got %s)" % cut
		&"add_gap":
			var t0_reason := _check_unit(kind, record, "t0")
			if not t0_reason.is_empty():
				return t0_reason
			var t1_reason := _check_unit(kind, record, "t1")
			if not t1_reason.is_empty():
				return t1_reason
			if float(record["t1"]) <= float(record["t0"]):
				return "add_gap: 't1' must be greater than 't0'"
			var gap_kind := StringName(str(record["gap_kind"]))
			if not GAP_KINDS.has(gap_kind):
				return "add_gap: 'gap_kind' must be one of %s (got '%s')" % [GAP_KINDS, gap_kind]
		&"set_lot_garage":
			var garage := StringName(str(record["garage"]))
			if not PlanParams.GARAGES.has(garage):
				return "set_lot_garage: 'garage' must be one of %s (got '%s')" % [
					PlanParams.GARAGES, garage,
				]
		&"set_block_depth":
			var depth := float(record["depth_m"])
			if not is_finite(depth) or depth <= 0.0:
				return "set_block_depth: 'depth_m' must be > 0 (got %s)" % depth
		&"set_zone":
			var category := int(record["category"])
			if category < 0 or category >= CustomZonePlan.Category.size():
				return "set_zone: 'category' must be in [0, %d] (got %d)" % [
					CustomZonePlan.Category.size() - 1, category,
				]
		&"set_param":
			var param_key := StringName(str(record["key"]))
			if not PlanParams.param_keys().has(param_key):
				return "set_param: unknown plan parameter '%s'" % param_key
			if record["value"] is Object:
				return "set_param: 'value' must be plain data, not an Object"
		&"set_name":
			if str(record["name"]).is_empty():
				return "set_name: 'name' must not be empty"
	return ""


static func _check_unit(kind: StringName, record: Dictionary, field: String) -> String:
	var value := float(record[field])
	if not is_finite(value) or value < 0.0 or value > 1.0:
		return "%s: '%s' must be in [0, 1] (got %s)" % [kind, field, value]
	return ""


static func _is_finite_point(value: Variant) -> bool:
	if not value is Vector2:
		return false
	var point: Vector2 = value
	return is_finite(point.x) and is_finite(point.y)


static func _polygon_size(value: Variant) -> int:
	if value is PackedVector2Array:
		return (value as PackedVector2Array).size()
	if value is Array:
		var rows: Array = value
		for row in rows:
			if not row is Vector2:
				return 0
		return rows.size()
	return 0
