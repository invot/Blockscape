shader_type canvas_item;
render_mode blend_mix;

uniform sampler2D blur_tex : filter_linear, repeat_disable;
uniform vec2 rect_size = vec2(320.0, 96.0);
// Per-corner radii in px: x top-left, y top-right, z bottom-right, w bottom-left.
uniform vec4 corner_radii = vec4(22.0);
uniform vec4 pearl_top    : source_color = vec4(1.000, 1.000, 1.000, 0.94);
uniform vec4 pearl_bottom : source_color = vec4(0.925, 0.949, 0.976, 0.90);
uniform float blur_mix = 0.85;
uniform float blur_amount : hint_range(0.0, 1.0) = 1.0;   // 0 = flat fallback
uniform float sheen_strength = 0.7;
uniform float sheen_height = 2.0;
uniform float sheen_inset = 0.06;
uniform vec4 tint : source_color = vec4(1.0);

// p is centred, y down (UV space). Picks the radius of the quadrant p is in.
float sd_round_box(vec2 p, vec2 b, vec4 radii) {
	float r = p.x > 0.0
		? (p.y > 0.0 ? radii.z : radii.y)
		: (p.y > 0.0 ? radii.w : radii.x);
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 px = UV * rect_size;
	float d = sd_round_box(px - rect_size * 0.5, rect_size * 0.5, corner_radii);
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

	// Specular shine along the top edge, as if lit from above: a crisp white
	// highlight sheen_height px tall, plus a soft glow that falls off downward.
	// Both are brightest mid-panel and fade out well before the rounded corners.
	float span = clamp((UV.x - sheen_inset) / (1.0 - 2.0 * sheen_inset), 0.0, 1.0);
	float across = pow(sin(span * 3.14159265), 1.6);
	vec3 shine = vec3(1.0, 0.995, 0.985);
	// Glow first so the highlight line sits crisply on top of it.
	float glow_px = clamp(rect_size.y * 0.22, 6.0, 18.0);
	float glow = exp(-max(px.y - sheen_height, 0.0) / glow_px);
	col = mix(col, shine, glow * across * sheen_strength * 0.85);
	// A hairline of shade right under the highlight gives it a bevelled edge to sit on.
	float under = smoothstep(sheen_height - 0.5, sheen_height + 0.5, px.y)
		* (1.0 - smoothstep(sheen_height + 0.5, sheen_height + 1.5, px.y));
	col *= 1.0 - under * across * sheen_strength * 0.06;
	float line = 1.0 - smoothstep(sheen_height - 0.5, sheen_height + 0.5, px.y);
	col = mix(col, shine, clamp(line * across * sheen_strength * 1.4, 0.0, 1.0));

	COLOR = vec4(col, mix(pearl_top.a, pearl_bottom.a, UV.y) * mask);
}
