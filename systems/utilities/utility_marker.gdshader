shader_type spatial;
// UX1.5 world marker: one camera-facing badge per building whose lot lacks a
// utility service. The MultiMesh instance transform supplies the position; the
// rotation is replaced with the camera basis so the quad always faces the view.
// Unshaded and depth-write-free: the icon reads at any zoom without lighting.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D icon_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(0.82, 0.29, 0.36, 1.0);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]
	);
	// Keep the warning readable without covering the roof when inspecting a yard.
	float depth = (PROJECTION_MATRIX * MODELVIEW_MATRIX[3]).w;
	float metres_per_pixel = 2.0 * max(depth, 0.0) / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
	VERTEX.xy = clamp(VERTEX.xy, vec2(-13.0 * metres_per_pixel), vec2(13.0 * metres_per_pixel));
}

void fragment() {
	vec2 p = UV - 0.5;
	float disc = 1.0 - smoothstep(0.42, 0.48, length(p));
	float glyph = texture(icon_texture, UV).a;
	ALBEDO = mix(tint.rgb, vec3(1.0), glyph);
	ALPHA = disc;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
