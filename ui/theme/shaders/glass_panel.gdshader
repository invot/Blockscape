shader_type canvas_item;
render_mode blend_mix;

uniform sampler2D blur_tex : filter_linear, repeat_disable;
uniform vec2 rect_size = vec2(320.0, 96.0);
uniform float corner_radius = 22.0;
uniform vec4 pearl_top    : source_color = vec4(1.000, 1.000, 1.000, 0.94);
uniform vec4 pearl_bottom : source_color = vec4(0.925, 0.949, 0.976, 0.90);
uniform float blur_mix = 0.85;
uniform float blur_amount : hint_range(0.0, 1.0) = 1.0;   // 0 = flat fallback
uniform float sheen_strength = 0.7;
uniform float sheen_height = 2.0;
uniform float sheen_inset = 0.06;
uniform vec4 tint : source_color = vec4(1.0);

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 px = UV * rect_size;
	float d = sd_round_box(px - rect_size * 0.5, rect_size * 0.5, corner_radius);
	float mask = 1.0 - smoothstep(-1.0, 1.0, d);
	if (mask <= 0.002) { discard; }

	vec3 pearl = mix(pearl_top.rgb, pearl_bottom.rgb, UV.y) * tint.rgb;
	vec3 backdrop = vec3(0.94);
	if (blur_amount > 0.0) {
		// SCREEN_UV is already in screen space under canvas_items; scaling it here
		// clamped the blur at 125/150 % UI scale (verified in the P0.3 captures).
		backdrop = texture(blur_tex, SCREEN_UV).rgb;
	}
	vec3 col = mix(pearl, backdrop, blur_mix * blur_amount * (1.0 - pearl_top.a * 0.45));

	// 1 px inner border, brighter than the fill
	float border = smoothstep(-1.5, -0.5, d) * (1.0 - smoothstep(-0.5, 0.5, d));
	col = mix(col, vec3(1.0), border * 0.55);

	// Pearlescent band along the top edge: pink -> blue -> violet -> pink.
	// Drawn after the border at the mock's exact 2 px height.
	float band = 1.0 - smoothstep(sheen_height - 1.0, sheen_height, px.y);
	float edge = smoothstep(sheen_inset, sheen_inset + 0.02, UV.x)
		* (1.0 - smoothstep(1.0 - sheen_inset - 0.02, 1.0 - sheen_inset, UV.x));
	vec3 sheen_pink = vec3(0.95, 0.30, 0.62);
	vec3 sheen_blue = vec3(0.22, 0.52, 0.98);
	vec3 sheen_violet = vec3(0.48, 0.28, 0.95);
	vec3 sheen = UV.x < 0.33
		? mix(sheen_pink, sheen_blue, UV.x / 0.33)
		: (UV.x < 0.66
			? mix(sheen_blue, sheen_violet, (UV.x - 0.33) / 0.33)
			: mix(sheen_violet, sheen_pink, (UV.x - 0.66) / 0.34));
	col = mix(col, sheen, band * edge * sheen_strength);

	COLOR = vec4(col, mix(pearl_top.a, pearl_bottom.a, UV.y) * mask);
}
