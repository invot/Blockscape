shader_type spatial;
// An outline on the ground that is equally wide on the screen at every zoom. VERTEX is the
// middle of the line, NORMAL the way to the side this corner belongs to.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform vec4 tint : source_color = vec4(1.0, 0.16, 0.12, 1.0);
uniform float width_px = 5.0;
uniform float pull_m = 1.0;

void vertex() {
	vec3 seen = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float metres = 2.0 * max(-seen.z, 0.1) / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	seen += (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz * metres * width_px * 0.5;
	float far = max(length(seen), 0.01);
	VERTEX = seen * (1.0 - min((pull_m + far * 0.003) / far, 0.5));
}

void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
