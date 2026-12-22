shader_type spatial;
render_mode cull_disabled;

// The pack uses a colour atlas. Sample the exact swatch so a filtered
// neighbour cannot tint narrow stripes or darken a highlight.
uniform sampler2D palette : source_color, filter_nearest;
uniform vec3 original : source_color;
uniform vec3 accent : source_color;
uniform bool roof_bar = false;
instance uniform float lamp_power : instance_index(0) = 0.0;
instance uniform vec3 body_color : instance_index(2) = vec3(-1.0);

void fragment() {
	vec3 sample_color = texture(palette, UV).rgb;
	vec3 paint = sample_color;
	if (body_color.r >= 0.0) {
		if (distance(sample_color, original) < 0.005) {
			paint = body_color;
		} else if (distance(sample_color, accent) < 0.005) {
			paint = body_color * 0.74;
		}
	}
	ALBEDO = paint;
	METALLIC = roof_bar ? 0.0 : 0.28;
	ROUGHNESS = roof_bar ? 0.48 : 0.26;
	if (roof_bar && max(paint.r, paint.b) - paint.g > 0.6 && lamp_power > 0.0) {
		float alternating = sin(TIME * 5.0) * (paint.r > paint.b ? 1.0 : -1.0);
		EMISSION = paint * (0.55 + 2.5 * smoothstep(-0.3, 0.85, alternating));
	}
}
