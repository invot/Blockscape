extends RefCounted
## Feedback wording and marks for the build toolbar (BM1.4). Every state carries
## an icon and words, so success, warning and failure never rely on colour alone.

const SUCCESS := &"success"
const WARNING := &"warning"
const FAILURE := &"failure"
const INFO := &"info"
const ICONS := {
	SUCCESS: &"ti-check", WARNING: &"ti-traffic-cone", FAILURE: &"ti-x", INFO: &"ti-info-circle",
}
const COLORS := {
	SUCCESS: Color("1f7a3d"), WARNING: Color("8a5200"), FAILURE: Color("b02a3d"), INFO: Color("5b7290"),
}
const PREFIXES := {SUCCESS: "Done:", WARNING: "Check:", FAILURE: "Blocked:", INFO: ""}


## The kind of a posted message that arrives without one. Anything not known to
## be good news or a question is a refusal.
static func classify(text: String) -> StringName:
	var lower := text.to_lower()
	if lower.contains("again to") or lower.begins_with("changes are not applied") \
			or lower.contains("draw a community") or lower.begins_with("apply or undo"):
		return WARNING
	for start in ["saved", "recovered", "restored", "applied", "built", "fits", "draft saved"]:
		if lower.begins_with(start):
			return SUCCESS
	return FAILURE


## Site fit status from the district preflight.
static func site_kind(status: StringName) -> StringName:
	match status:
		&"blocked":
			return FAILURE
		&"warning":
			return WARNING
	return SUCCESS


static func wording(kind: StringName, text: String) -> String:
	var prefix: String = PREFIXES.get(kind, "")
	return text if prefix.is_empty() else "%s %s" % [prefix, text]


## An icon and a label in one row.
static func line(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.custom_minimum_size = Vector2(16, 16)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var label := Label.new()
	label.name = "Text"
	row.add_child(label)
	return row


## `prefixed` false leaves a standing state (a fitting lot) without a "Done:".
static func show_line(row: HBoxContainer, kind: StringName, text: String, prefixed: bool = true) -> void:
	row.visible = not text.is_empty()
	var icon := row.get_node("Icon") as TextureRect
	var label := row.get_node("Text") as Label
	row.set_meta("kind", kind)
	icon.texture = Icons.get_mask(ICONS.get(kind, &"ti-info-circle"))
	icon.modulate = COLORS.get(kind, COLORS[INFO])
	label.text = wording(kind, text) if prefixed or kind != SUCCESS else text
	label.add_theme_color_override("font_color", COLORS.get(kind, COLORS[INFO]))
