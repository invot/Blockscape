// HV1.5: the pearl backing pill behind a planner dimension label. Billboarded like the
// Label3D in front of it; the quad's own size carries the label's extent, and the UV
// rounds the corners into a pill. Unshaded so it reads the same over grass, snow and water.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform vec4 fill : source_color = vec4(0.973, 0.980, 0.992, 0.92);
uniform vec4 edge : source_color = vec4(0.04, 0.13, 0.25, 0.35);
uniform float aspect = 3.0;

void vertex() {
	// Face the camera and keep the model's scale (the quad is already sized in metres).
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	vec2 half_size = vec2(aspect * 0.5, 0.5);
	float radius = 0.5;
	vec2 q = abs(p) - half_size + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	float w = fwidth(d);
	float inside = 1.0 - smoothstep(-w, w, d);
	float rim = smoothstep(-0.06 - w, -0.06, d) * inside;
	ALBEDO = mix(fill.rgb, edge.rgb, rim * edge.a);
	ALPHA = inside * fill.a;
}
