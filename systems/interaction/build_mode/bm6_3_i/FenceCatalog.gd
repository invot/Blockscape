class_name FenceCatalog
extends RefCounted
## The fences and garden walls of BM6.3: names, heights, prices and materials. Data only.

const STYLES := "res://assets/build-mode/styles/materials/%s.tres"
const IDS: Array[StringName] = [&"picket", &"cedar", &"iron", &"stone", &"brick"]
const FORMS: Array[StringName] = [&"gate", &"arch", &"gap"]
const FORM_LABELS := {&"gate": "Gate", &"arch": "Arch", &"gap": "Open"}

## cents_per_m: at the usual height. body, post, cap, leaf: material ids of BM2.3.
const ROWS := {
	&"picket": {"label": "Picket", "title": "Picket fence", "wall": false, "height_m": 1.0, "min_m": 0.6, "max_m": 1.6,
		"cents_per_m": 2400, "body": "bm_trim_white", "post": "bm_trim_white", "cap": "bm_trim_white", "leaf": "bm_trim_white"},
	&"cedar": {"label": "Cedar boards", "title": "Cedar fence", "wall": false, "height_m": 1.8, "min_m": 0.9, "max_m": 2.4,
		"cents_per_m": 3600, "body": "bm_accent_cedar", "post": "bm_frame_walnut", "cap": "bm_frame_walnut", "leaf": "bm_accent_cedar"},
	&"iron": {"label": "Iron railings", "title": "Iron railings", "wall": false, "height_m": 1.4, "min_m": 0.8, "max_m": 2.4,
		"cents_per_m": 5200, "body": "bm_frame_black", "post": "bm_frame_black", "cap": "bm_frame_black", "leaf": "bm_frame_black"},
	&"stone": {"label": "Stone wall", "title": "Stone wall", "wall": true, "height_m": 1.0, "min_m": 0.4, "max_m": 2.4,
		"cents_per_m": 8800, "body": "bm_found_fieldstone", "post": "bm_found_fieldstone", "cap": "bm_trim_stone", "leaf": "bm_frame_walnut"},
	&"brick": {"label": "Brick wall", "title": "Brick wall", "wall": true, "height_m": 1.4, "min_m": 0.4, "max_m": 2.4,
		"cents_per_m": 7800, "body": "bm_brick_red", "post": "bm_brick_red", "cap": "bm_trim_stone", "leaf": "bm_frame_walnut"},
}


static func has(kind: StringName) -> bool:
	return ROWS.has(kind)


static func row(kind: StringName) -> Dictionary:
	return ROWS.get(kind, ROWS[&"picket"])


static func title(kind: StringName) -> String:
	return str(row(kind)["title"])


static func is_wall(kind: StringName) -> bool:
	return bool(row(kind)["wall"])


static func labels() -> PackedStringArray:
	var out := PackedStringArray()
	for id in IDS:
		out.append(str(ROWS[id]["label"]))
	return out


static func clamp_height(kind: StringName, height_m: float) -> float:
	return clampf(snappedf(height_m, 0.05), float(row(kind)["min_m"]), float(row(kind)["max_m"]))


## Half of the price is the length alone, half grows with the height. In whole units:
## the hand that draws is not exact to the centimetre.
static func cost_cents(kind: StringName, length_m: float, height_m: float) -> int:
	var data := row(kind)
	return 100 * roundi(maxf(length_m, 0.0) * float(data["cents_per_m"]) * (0.5 + 0.5 * height_m / float(data["height_m"])) * 0.01)


## What a path makes in this fence.
static func default_form(kind: StringName, width_m: float) -> StringName:
	if width_m > 5.0:
		return &"gap"
	return &"arch" if is_wall(kind) else &"gate"


static func material(kind: StringName, slot: String) -> Material:
	var path := STYLES % str(row(kind)[slot])
	return load(path) as Material if ResourceLoader.exists(path) else null
