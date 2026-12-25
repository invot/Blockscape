shader_type spatial;
// The thing a click removes, drawn over itself in red. Unshaded, so night changes nothing.
// Every point moves a little towards the eye, which lifts the tint off the surface it
// copies without moving it on the screen; what stands in front still covers it.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform vec4 tint : source_color = vec4(1.0, 0.13, 0.10, 0.62);
uniform float pull_m = 0.15;
uniform sampler2D leaves : source_color, filter_linear_mipmap;
uniform bool cut_out = false;

void vertex() {
	vec3 seen = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float far = max(length(seen), 0.01);
	VERTEX = seen * (1.0 - min((pull_m + far * 0.003) / far, 0.5));
	NORMAL = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	if (cut_out && texture(leaves, UV).a < 0.32) {
		discard;
	}
	// A little form, so that a tinted house still reads as a house.
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = tint.rgb * mix(0.62, 1.05, facing);
	ALPHA = tint.a;
}
