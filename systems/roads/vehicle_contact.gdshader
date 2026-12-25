shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

void vertex() {
	// Feather past the tyres without enlarging the vehicle's measured bounds.
	VERTEX.xz *= vec2(1.48, 1.24);
	VERTEX.y += 0.045;
}

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float edge = length(max(p - vec2(0.42, 0.52), vec2(0.0)));
	ALBEDO = vec3(0.003, 0.003, 0.005);
	ALPHA = 0.68 * (1.0 - smoothstep(0.06, 0.48, edge));
}
