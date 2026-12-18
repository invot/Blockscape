class_name ThemeBuilder
extends RefCounted
## Builds the pearl-glass Theme in code (ADR-013). One variable font per family;
## weights come from FontVariation. A missing font is a warning, never a crash.

const FREDOKA_PATH := "res://assets/fonts/Fredoka-Variable.ttf"
const INTER_PATH := "res://assets/fonts/Inter-Variable.ttf"

static var _warned: Dictionary = {}


static func build() -> Theme:
	var display := _font(FREDOKA_PATH, 500)
	var display_semibold := _font(FREDOKA_PATH, 600)
	var body := _font(INTER_PATH, 500)
	var body_semibold := _font(INTER_PATH, 600)

	var theme := Theme.new()
	theme.default_font = display
	theme.default_font_size = Tokens.FS_BODY

	theme.set_font("font", "Label", display)
	theme.set_font_size("font_size", "Label", Tokens.FS_BODY)
	theme.set_color("font_color", "Label", Tokens.TEXT_900)

	# Type variations keep the display face for headings and Inter for numerals.
	theme.set_type_variation("DisplayLabel", "Label")
	theme.set_font("font", "DisplayLabel", display_semibold)
	theme.set_font_size("font_size", "DisplayLabel", Tokens.FS_TITLE)
	theme.set_color("font_color", "DisplayLabel", Tokens.TEXT_900)
	theme.set_type_variation("NumericLabel", "Label")
	theme.set_font("font", "NumericLabel", body)
	theme.set_font_size("font_size", "NumericLabel", Tokens.FS_CAPTION)
	theme.set_color("font_color", "NumericLabel", Tokens.TEXT_900)
	theme.set_type_variation("NumericStrong", "Label")
	theme.set_font("font", "NumericStrong", body_semibold)
	theme.set_font_size("font_size", "NumericStrong", Tokens.FS_HEAD)
	theme.set_color("font_color", "NumericStrong", Tokens.TEXT_900)
	theme.set_type_variation("TrackedLabel", "Label")
	theme.set_font("font", "TrackedLabel", _tracked(display_semibold))
	theme.set_font_size("font_size", "TrackedLabel", Tokens.FS_MICRO)
	theme.set_color("font_color", "TrackedLabel", Tokens.TEXT_500)

	theme.set_font("normal_font", "RichTextLabel", body)
	theme.set_font_size("normal_font_size", "RichTextLabel", Tokens.FS_CAPTION)
	theme.set_color("default_color", "RichTextLabel", Tokens.TEXT_900)

	var panel := _box(_alpha(Tokens.PEARL_100, 0.96), Tokens.R_LG, Tokens.LINE, 1, Tokens.SHADOW_FLOAT_B, 14, Vector2(0, 4))
	theme.set_stylebox("panel", "PanelContainer", panel)
	theme.set_stylebox("panel", "Panel", panel)

	var card := _box(Tokens.PEARL_0, Tokens.R_MD, Tokens.LINE, 1, Tokens.SHADOW_FLOAT_B, 14, Vector2(0, 4))
	card.content_margin_left = Tokens.SETTING_CARD_PAD_H
	card.content_margin_right = Tokens.SETTING_CARD_PAD_H
	card.content_margin_top = Tokens.SETTING_CARD_PAD_V
	card.content_margin_bottom = Tokens.SETTING_CARD_PAD_V
	theme.set_type_variation("CardPanel", "PanelContainer")
	theme.set_stylebox("panel", "CardPanel", card)

	var normal := _box(Tokens.PEARL_50, Tokens.R_SM, Tokens.LINE, 1)
	var hover := _box(Tokens.PEARL_0, Tokens.R_SM, Tokens.LINE, 1)
	var pressed := _box(Tokens.BLUE_100, Tokens.R_SM, Tokens.LINE, 1)
	var focus := _box(Color(1, 1, 1, 0), Tokens.R_SM, Tokens.BLUE_500, 2)
	var disabled := _box(_alpha(Tokens.PEARL_100, 0.7), Tokens.R_SM, Tokens.LINE, 1)
	for button_style in [normal, hover, pressed, focus, disabled]:
		button_style.content_margin_left = 10
		button_style.content_margin_right = 10
		button_style.content_margin_top = 3
		button_style.content_margin_bottom = 3
	theme.set_stylebox("normal", "Button", normal)
	theme.set_stylebox("hover", "Button", hover)
	theme.set_stylebox("pressed", "Button", pressed)
	theme.set_stylebox("focus", "Button", focus)
	theme.set_stylebox("disabled", "Button", disabled)
	theme.set_font("font", "Button", display_semibold)
	theme.set_font_size("font_size", "Button", Tokens.FS_BODY)
	theme.set_color("font_color", "Button", Tokens.TEXT_900)
	theme.set_color("font_hover_color", "Button", Tokens.INK_900)
	theme.set_color("font_pressed_color", "Button", Tokens.INK_900)
	theme.set_color("font_disabled_color", "Button", Tokens.TEXT_400)

	var pill := _box(Tokens.PEARL_100, Tokens.R_SM, Tokens.LINE, 1)
	var pill_hover := _box(Tokens.PEARL_0, Tokens.R_SM, Tokens.LINE, 1)
	var pill_pressed := _box(Tokens.INK_900, Tokens.R_SM, Tokens.LINE, 1)
	var pill_focus := _box(Color(1, 1, 1, 0), Tokens.R_SM, Tokens.BLUE_500, 2)
	for pill_style in [pill, pill_hover, pill_pressed, pill_focus]:
		pill_style.content_margin_left = Tokens.TAB_PILL_PAD_H
		pill_style.content_margin_right = Tokens.TAB_PILL_PAD_H
		pill_style.content_margin_top = Tokens.TAB_PILL_PAD_V
		pill_style.content_margin_bottom = Tokens.TAB_PILL_PAD_V
	theme.set_type_variation("PillButton", "Button")
	theme.set_stylebox("normal", "PillButton", pill)
	theme.set_stylebox("hover", "PillButton", pill_hover)
	theme.set_stylebox("pressed", "PillButton", pill_pressed)
	theme.set_stylebox("focus", "PillButton", pill_focus)
	theme.set_font("font", "PillButton", display)
	theme.set_font_size("font_size", "PillButton", Tokens.FS_CAPTION)
	theme.set_color("font_color", "PillButton", Tokens.TEXT_900)
	theme.set_color("font_hover_color", "PillButton", Tokens.TEXT_900)
	theme.set_color("font_pressed_color", "PillButton", Tokens.PEARL_0)

	# The one filled action style: modal primaries and other single obvious actions.
	var primary := _box(Tokens.INK_900, Tokens.R_SM)
	var primary_hover := _box(Tokens.INK_800, Tokens.R_SM)
	var primary_pressed := _box(Tokens.INK_700, Tokens.R_SM)
	var primary_focus := _box(Tokens.INK_900, Tokens.R_SM, Tokens.BLUE_500, 2)
	for primary_style in [primary, primary_hover, primary_pressed, primary_focus]:
		primary_style.content_margin_left = Tokens.TAB_PILL_PAD_H
		primary_style.content_margin_right = Tokens.TAB_PILL_PAD_H
		primary_style.content_margin_top = Tokens.TAB_PILL_PAD_V
		primary_style.content_margin_bottom = Tokens.TAB_PILL_PAD_V
	theme.set_type_variation("PrimaryButton", "Button")
	theme.set_stylebox("normal", "PrimaryButton", primary)
	theme.set_stylebox("hover", "PrimaryButton", primary_hover)
	theme.set_stylebox("pressed", "PrimaryButton", primary_pressed)
	theme.set_stylebox("focus", "PrimaryButton", primary_focus)
	theme.set_font("font", "PrimaryButton", display_semibold)
	theme.set_font_size("font_size", "PrimaryButton", Tokens.FS_CAPTION)
	theme.set_color("font_color", "PrimaryButton", Tokens.PEARL_0)
	theme.set_color("font_hover_color", "PrimaryButton", Tokens.PEARL_0)
	theme.set_color("font_pressed_color", "PrimaryButton", Tokens.PEARL_0)

	var mode_normal := _box(Color(1, 1, 1, 0), Tokens.R_SM)
	var mode_hover := _box(_alpha(Tokens.PEARL_0, 0.55), Tokens.R_SM, Tokens.LINE, 1)
	var mode_active := _box(
		Tokens.INK_900, Tokens.R_SM, Color(1, 1, 1, 0), 0, Tokens.SHADOW_FLOAT_B, 14, Vector2(0, 4)
	)
	var mode_focus := _box(Color(1, 1, 1, 0), Tokens.R_SM, Tokens.BLUE_500, 2)
	for mode_style in [mode_normal, mode_hover, mode_active, mode_focus]:
		mode_style.content_margin_left = 0
		mode_style.content_margin_right = 0
		mode_style.content_margin_top = 0
		mode_style.content_margin_bottom = 0
	theme.set_type_variation("ModeButton", "Button")
	theme.set_stylebox("normal", "ModeButton", mode_normal)
	theme.set_stylebox("hover", "ModeButton", mode_hover)
	theme.set_stylebox("pressed", "ModeButton", mode_active)
	theme.set_stylebox("focus", "ModeButton", mode_focus)
	theme.set_font("font", "ModeButton", display_semibold)
	theme.set_font_size("font_size", "ModeButton", Tokens.FS_LABEL)
	theme.set_color("font_color", "ModeButton", Tokens.TEXT_900)
	theme.set_color("font_hover_color", "ModeButton", Tokens.INK_900)
	theme.set_color("font_pressed_color", "ModeButton", Tokens.PEARL_0)

	# Combined hover + press must retain the same geometry and contrast.
	for variant in ["Button", "PillButton", "PrimaryButton", "ModeButton"]:
		theme.set_stylebox("hover_pressed", variant, theme.get_stylebox("pressed", variant))
		theme.set_color("font_hover_pressed_color", variant, theme.get_color("font_pressed_color", variant))

	var input := _box(Tokens.PEARL_0, Tokens.R_SM, Tokens.LINE, 1)
	input.content_margin_left = 34
	input.content_margin_right = 14
	input.content_margin_top = 3
	input.content_margin_bottom = 3
	var input_focus := _box(Tokens.PEARL_0, Tokens.R_SM, Tokens.BLUE_500, 2)
	input_focus.content_margin_left = 34
	input_focus.content_margin_right = 14
	input_focus.content_margin_top = 3
	input_focus.content_margin_bottom = 3
	theme.set_stylebox("normal", "LineEdit", input)
	theme.set_stylebox("focus", "LineEdit", input_focus)
	theme.set_font("font", "LineEdit", body)
	theme.set_font_size("font_size", "LineEdit", Tokens.FS_CAPTION)
	theme.set_color("font_color", "LineEdit", Tokens.TEXT_900)
	theme.set_color("font_placeholder_color", "LineEdit", Tokens.TEXT_400)
	theme.set_color("caret_color", "LineEdit", Tokens.BLUE_500)
	theme.set_color("selection_color", "LineEdit", Tokens.BLUE_100)

	# OptionButton and CheckButton inherit Button's padding; the slider grabber
	# stays default. Compact rows depend on these staying short.
	theme.set_font("font", "CheckButton", display)
	theme.set_font_size("font_size", "CheckButton", Tokens.FS_CAPTION)

	var tooltip := _box(Tokens.INK_900, Tokens.R_SM, Color(1, 1, 1, 0), 0)
	tooltip.content_margin_left = 10
	tooltip.content_margin_right = 10
	tooltip.content_margin_top = 4
	tooltip.content_margin_bottom = 4
	theme.set_stylebox("panel", "TooltipPanel", tooltip)
	theme.set_font("font", "TooltipLabel", body_semibold)
	theme.set_font_size("font_size", "TooltipLabel", Tokens.FS_MICRO)
	theme.set_color("font_color", "TooltipLabel", Tokens.PEARL_0)

	return theme


## Uppercase captions use the mock's tracking; FontVariation.spacing_glyph is an int,
## so 1 approximates the mock's 1.4 px without faking it with spaces.
static func _tracked(base: Font) -> Font:
	var variation := FontVariation.new()
	variation.base_font = base
	variation.spacing_glyph = 1
	return variation


static func _font(path: String, weight: int) -> Font:
	# ResourceLoader.exists() follows the .import remap, so the check also works in an
	# exported build where the source .ttf is not packed and FileAccess cannot see it.
	if not ResourceLoader.exists(path):
		_warn_once(path, "missing")
		return ThemeDB.fallback_font
	var base := load(path) as FontFile
	if base == null:
		_warn_once(path, "unreadable")
		return ThemeDB.fallback_font
	var variation := FontVariation.new()
	variation.base_font = base
	var text_server := TextServerManager.get_primary_interface()
	if text_server != null:
		variation.variation_opentype = {text_server.name_to_tag("wght"): float(weight)}
	return variation


static func _box(
	bg: Color,
	radius: int,
	border: Color = Color(0, 0, 0, 0),
	border_width: int = 0,
	shadow: Color = Color(0, 0, 0, 0),
	shadow_size: int = 0,
	shadow_offset: Vector2 = Vector2.ZERO
) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	box.border_color = border
	box.set_border_width_all(border_width)
	box.shadow_color = shadow
	box.shadow_size = shadow_size
	box.shadow_offset = shadow_offset
	box.set_content_margin_all(0)
	return box


static func _alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, alpha)


static func _warn_once(path: String, reason: String) -> void:
	if _warned.has(path):
		return
	_warned[path] = true
	push_warning("ThemeBuilder: %s font %s; using ThemeDB.fallback_font." % [reason, path])
