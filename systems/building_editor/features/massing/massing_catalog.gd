class_name MassingCatalog
extends RefCounted
## BC3.5 — the Structure tool descriptors the massing modules add.
##
## These rows extend the existing Structure tab (block, wall, half wall, fence)
## without changing it. They are already in CreatorCatalog.normalize()'s shape, so
## the HUD can render them as data and the Studio can merge them into the session
## catalog. `controls` is the generic ToolOption payload from skill 01 §6, with a
## unit, range, step and default for every control.
##
## The six tools are:
##   arc           — a curved wall: two anchors and a bulge handle
##   platform      — a split-level exterior pad in 0.2 m steps, with a skirt
##   access        — a stair or ramp anchor on a platform edge
##   story_height  — the height of one story, optionally through its linked stack
##   stack_link    — link consecutive stories into one editable stack
##   stack_detach  — detach one story and leave its siblings untouched
##
## Nothing here owns input, saves or money. A tool descriptor is data.

const TOOL_ARC := &"arc"
const TOOL_PLATFORM := &"platform"
const TOOL_ACCESS := &"access"
const TOOL_STORY_HEIGHT := &"story_height"
const TOOL_STACK_LINK := &"stack_link"
const TOOL_STACK_DETACH := &"stack_detach"

const TOOL_IDS: Array[StringName] = [
	TOOL_ARC, TOOL_PLATFORM, TOOL_ACCESS, TOOL_STORY_HEIGHT, TOOL_STACK_LINK, TOOL_STACK_DETACH,
]

const TAB_STRUCTURE := &"structure"

const TARGET_CURVE := &"curve"
const TARGET_PLATFORM := &"platform"
const TARGET_ACCESS := &"access"
const TARGET_STORY := &"story"
const TARGET_STACK := &"stack"


static func catalog_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for tool_id in TOOL_IDS:
		rows.append(tool_row(tool_id))
	return rows


## The whole Structure tab including the existing BC2.1 rows. The Studio merges
## the delta from `added_rows()` when it already owns the first four.
static func added_rows() -> Array[Dictionary]:
	return catalog_rows()


static func tool_row(tool_id: StringName) -> Dictionary:
	var row := _descriptor(tool_id)
	return {
		"id": tool_id,
		"label": str(row["label"]),
		"icon": row["icon"],
		"available": true,
		"hint": str(row["hint"]),
		"tab": String(TAB_STRUCTURE),
		"targets": (row["targets"] as Array).duplicate(),
		"controls": _copy_controls(row["controls"]),
		"preview": (row["preview"] as Dictionary).duplicate(true),
	}


static func has_tool(tool_id: StringName) -> bool:
	return TOOL_IDS.has(tool_id)


static func descriptor(tool_id: StringName) -> Dictionary:
	if not has_tool(tool_id):
		return {}
	return tool_row(tool_id)


static func label(tool_id: StringName) -> String:
	if not has_tool(tool_id):
		return ""
	return str(_descriptor(tool_id)["label"])


static func controls_for(tool_id: StringName) -> Array[Dictionary]:
	if not has_tool(tool_id):
		return []
	return _copy_controls((_descriptor(tool_id)["controls"] as Array))


## Every control default, as a plain value dictionary. A tool that needs no
## control (`stack_detach`) answers with an empty dictionary.
static func defaults_for(tool_id: StringName) -> Dictionary:
	var out := {}
	for raw in controls_for(tool_id):
		var control: Dictionary = raw
		out[str(control["id"])] = control.get("default", null)
	return out


## Clamp a caller's control values into the descriptor's ranges. Unknown keys are
## dropped, a missing key takes its default, a select value must be an option.
## This is the one place a UI value becomes domain data.
static func normalize_controls(tool_id: StringName, values: Dictionary = {}) -> Dictionary:
	var out := {}
	for raw in controls_for(tool_id):
		var control: Dictionary = raw
		var control_id := str(control["id"])
		var kind := str(control.get("kind", "slider"))
		var value: Variant = values.get(control_id, control.get("default", null))
		match kind:
			"select":
				var options := (control.get("options", PackedStringArray()) as PackedStringArray)
				var text := str(value)
				if not options.has(text):
					text = str(control.get("default", ""))
				out[control_id] = StringName(text) if _is_name_option(control_id) else text
			"toggle":
				out[control_id] = bool(value)
			"stepper":
				var step := maxf(float(control.get("step", 1.0)), 0.0001)
				var low := float(control.get("min", 0.0))
				var high := float(control.get("max", 1.0))
				var number := float(value) if (value is int or value is float) else float(control.get("default", 0.0))
				if not is_finite(number):
					number = float(control.get("default", 0.0))
				out[control_id] = int(roundf(clampf(number, low, high) / step) * step)
			_:
				var low := float(control.get("min", 0.0))
				var high := float(control.get("max", 1.0))
				var number := float(value) if (value is int or value is float) else float(control.get("default", 0.0))
				if not is_finite(number):
					number = float(control.get("default", 0.0))
				out[control_id] = clampf(number, low, high)
	return out


static func _descriptor(tool_id: StringName) -> Dictionary:
	match tool_id:
		TOOL_ARC:
			return {
				"label": "Arc wall",
				"icon": &"ti-arc",
				"hint": "Drag two anchors, then pull the middle handle to bow the wall.",
				"targets": [TARGET_CURVE, TARGET_STORY],
				"controls": [
					_slider("bulge", "Bulge", "ratio", -0.49, 0.49, 0.01, 0.2),
					_slider("thickness", "Thickness", "m", 0.08, 1.0, 0.01, 0.2),
					_stepper("segments", "Preview facets", "count", 4.0, 48.0, 4.0, 16.0),
				],
				"preview": {"kind": "arc", "color": "#3d72c4"},
			}
		TOOL_PLATFORM:
			return {
				"label": "Split level",
				"icon": &"ti-stairs",
				"hint": "Drag a pad on the active story, then step it in 0.2 m levels.",
				"targets": [TARGET_PLATFORM, TARGET_STORY],
				"controls": [
					_slider("offset", "Level offset", "m", -1.0, 4.0, 0.2, 0.4),
					_toggle("skirt", "Foundation skirt", true),
					_slider("skirt_thickness", "Skirt thickness", "m", 0.1, 0.4, 0.05, 0.15),
				],
				"preview": {"kind": "pad", "color": "#7f8c9a"},
			}
		TOOL_ACCESS:
			return {
				"label": "Exterior access",
				"icon": &"ti-accessible",
				"hint": "Click a platform edge to anchor a stair or a ramp at grade.",
				"targets": [TARGET_ACCESS, TARGET_PLATFORM],
				"controls": [
					_select("kind", "Connection", ["stair", "ramp"], "stair"),
					_slider("width", "Width", "m", 1.0, 3.0, 0.1, 1.2),
					_slider("max_riser", "Max riser", "m", 0.15, 0.2, 0.01, 0.18),
					_slider("tread", "Tread", "m", 0.25, 0.32, 0.01, 0.28),
				],
				"preview": {"kind": "access", "color": "#3d72c4"},
			}
		TOOL_STORY_HEIGHT:
			return {
				"label": "Story height",
				"icon": &"ti-arrows-vertical",
				"hint": "Set this story's height and, when linked, the whole stack's.",
				"targets": [TARGET_STORY, TARGET_STACK],
				"controls": [
					_slider("height", "Height", "m", 2.0, 8.0, 0.1, 3.0),
					_toggle("propagate", "Linked stories", true),
				],
				"preview": {"kind": "height", "color": "#c9a227"},
			}
		TOOL_STACK_LINK:
			return {
				"label": "Link stories",
				"icon": &"ti-stack-2",
				"hint": "Link this story and the ones above so one edit moves them together.",
				"targets": [TARGET_STORY],
				"controls": [
					_stepper("count", "Linked stories", "stories", 2.0, 20.0, 1.0, 3.0),
					_toggle("include_below", "Start one below", false),
				],
				"preview": {"kind": "chip", "color": "#3d72c4"},
			}
		TOOL_STACK_DETACH:
			return {
				"label": "Detach story",
				"icon": &"ti-unlink",
				"hint": "Take this story out of its stack. Siblings keep their heights and base.",
				"targets": [TARGET_STORY],
				"controls": [],
				"preview": {"kind": "chip", "color": "#d1495b"},
			}
		_:
			return {}


static func _copy_controls(rows: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in rows:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	return out


static func _is_name_option(control_id: String) -> bool:
	return control_id == "kind" or control_id == "mode"


static func _slider(id: String, label_text: String, unit: String, low: float, high: float, step: float, default: float) -> Dictionary:
	return {
		"id": id, "label": label_text, "kind": "slider", "unit": unit,
		"min": low, "max": high, "step": step, "default": default, "live_preview": true,
	}


static func _stepper(id: String, label_text: String, unit: String, low: float, high: float, step: float, default: float) -> Dictionary:
	return {
		"id": id, "label": label_text, "kind": "stepper", "unit": unit,
		"min": low, "max": high, "step": step, "default": default, "live_preview": true,
	}


static func _toggle(id: String, label_text: String, default: bool) -> Dictionary:
	return {
		"id": id, "label": label_text, "kind": "toggle", "unit": "",
		"min": 0.0, "max": 1.0, "step": 1.0, "default": default, "live_preview": true,
	}


static func _select(id: String, label_text: String, options: Array, default: String) -> Dictionary:
	var packed := PackedStringArray()
	for raw in options:
		packed.append(str(raw))
	return {
		"id": id, "label": label_text, "kind": "select", "unit": "choice",
		"min": 0.0, "max": float(packed.size() - 1), "step": 1.0,
		"default": default, "options": packed, "live_preview": true,
	}
