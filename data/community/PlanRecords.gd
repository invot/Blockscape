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
		&"set_edges":
			var edge_reason := _check_edge_rows(kind, record.get("edges", []), "edges", false)
			if not edge_reason.is_empty():
				return edge_reason
			# Additive (wave 3): the same record carries the re-anchored entries, so one
			# completed gesture that shifts edge indices stays one mutation and one undo.
			if _has_field(record, "entries"):
				var entry_reason := _check_entry_rows(kind, _field(record, "entries"), "entries")
				if not entry_reason.is_empty():
					return entry_reason
				# Cross-field: an anchor must exist on the boundary carried by the same
				# record, or the whole record is refused before anything is applied.
				return _check_entry_anchors(record.get("edges", []), _field(record, "entries"))
		&"set_entries":
			return _check_entry_rows(kind, record.get("entries", []), "entries")
		&"set_zone":
			var category := int(record["category"])
			if category < 0 or category >= CustomZonePlan.Category.size():
				return "set_zone: 'category' must be in [0, %d] (got %d)" % [
					CustomZonePlan.Category.size() - 1, category,
				]
			# Additive (wave 3): a zone carries its geometry and parameters. Both keys stay
			# optional, so a key+category record from before this extension still validates.
			if _has_field(record, "edges"):
				var zone_reason := _check_edge_rows(kind, _field(record, "edges"), "edges", true)
				if not zone_reason.is_empty():
					return zone_reason
			if _has_field(record, "params") and not (_field(record, "params") is Dictionary):
				return "set_zone: 'params' must be a Dictionary"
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


## Boundary/zone edge rows: `{start: Vector2, end: Vector2, curve_t: float, bulge_h: float}`.
## `curve_t` and `bulge_h` are optional here (a caller may omit a straight default); the
## session materialises them through `CommunityEdge.from_dict()`. `require_three` is the
## closed-polygon rule a zone boundary needs.
static func _check_edge_rows(kind: StringName, value: Variant, field: String, require_three: bool) -> String:
	if not (value is Array):
		return "%s: '%s' must be an Array (got %s)" % [kind, field, type_string(typeof(value))]
	var rows: Array = value
	if require_three and rows.size() < 3:
		return "%s: '%s' needs 3 or more edges (got %d)" % [kind, field, rows.size()]
	for index in rows.size():
		var row: Variant = rows[index]
		if not (row is Dictionary):
			return "%s: '%s[%d]' must be a Dictionary" % [kind, field, index]
		var entry: Dictionary = row
		for end_key in ["start", "end"]:
			var point: Variant = entry.get(end_key)
			if not _is_finite_point(point):
				return "%s: '%s[%d].%s' must be a finite Vector2" % [kind, field, index, end_key]
		for number_key in ["curve_t", "bulge_h"]:
			if not entry.has(number_key):
				continue
			var number: Variant = entry[number_key]
			if not (number is float or number is int) or not is_finite(float(number)):
				return "%s: '%s[%d].%s' must be a finite number" % [kind, field, index, number_key]
	return ""


## Entry rows: `edge_index` is a non-negative int, `t_along_edge` is in [0, 1], and the
## identity fields stay optional so a caller may omit a default link.
static func _check_entry_rows(kind: StringName, value: Variant, field: String) -> String:
	if not (value is Array):
		return "%s: '%s' must be an Array (got %s)" % [kind, field, type_string(typeof(value))]
	var rows: Array = value
	for index in rows.size():
		var row: Variant = rows[index]
		if not (row is Dictionary):
			return "%s: '%s[%d]' must be a Dictionary" % [kind, field, index]
		var entry: Dictionary = row
		var edge_index: Variant = entry.get("edge_index")
		if not (edge_index is int or edge_index is float):
			return "%s: '%s[%d].edge_index' must be an int" % [kind, field, index]
		if int(edge_index) < 0:
			return "%s: '%s[%d].edge_index' must be >= 0" % [kind, field, index]
		var t_value: Variant = entry.get("t_along_edge")
		if not (t_value is int or t_value is float):
			return "%s: '%s[%d].t_along_edge' must be a number" % [kind, field, index]
		var t := float(t_value)
		if not is_finite(t) or t < 0.0 or t > 1.0:
			return "%s: '%s[%d].t_along_edge' must be in [0, 1] (got %s)" % [kind, field, index, t]
	return ""


## Every anchor in a combined record must exist on the boundary that record carries. An
## out-of-range `edge_index` would otherwise be silently clamped by the entry loader, so the
## record is refused whole: no mutation, no history entry.
static func _check_entry_anchors(edge_rows: Variant, entry_rows: Variant) -> String:
	if not (edge_rows is Array) or not (entry_rows is Array):
		return ""
	var edge_count := (edge_rows as Array).size()
	var rows: Array = entry_rows
	for index in rows.size():
		var entry: Dictionary = rows[index]
		var anchored := int(entry.get("edge_index", 0))
		if anchored >= edge_count:
			return "set_edges: 'entries[%d].edge_index' %d has no edge (the record has %d)" % [
				index, anchored, edge_count,
			]
	return ""


static func _has_field(record: Dictionary, field: String) -> bool:
	return record.has(field) or record.has(StringName(field))


static func _field(record: Dictionary, field: String) -> Variant:
	return record[field] if record.has(field) else record[StringName(field)]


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
