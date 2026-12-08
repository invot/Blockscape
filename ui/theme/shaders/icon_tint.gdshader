shader_type canvas_item;
render_mode unshaded;

// Tabler paths are authored black, so CanvasItem.modulate cannot lighten them.
// This keeps the alpha mask and replaces the colour, enabling white selected icons.
uniform vec4 tint : source_color = vec4(0.11, 0.26, 0.44, 1.0);

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	COLOR = vec4(tint.rgb, tex.a * tint.a);
}
