// BM11.6: the round marks of road nodes. Flat on the ground, one size on screen at every zoom.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

const float REFERENCE_HEIGHT = 900.0;
varying flat vec4 face;
varying flat float radius_px;

void vertex() {
	// INSTANCE_CUSTOM.x: radius in pixels.
	// PROJECTION_MATRIX[3][3] is 1 in the road plan's top-down map: no perspective there.
	float depth = PROJECTION_MATRIX[3][3] > 0.5 ? 1.0 : max(-(MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).z, 1.0);
	float metres_per_pixel = 2.0 * depth / (abs(PROJECTION_MATRIX[1][1]) * REFERENCE_HEIGHT);
	face = COLOR;
	radius_px = INSTANCE_CUSTOM.x;
	VERTEX *= INSTANCE_CUSTOM.x * metres_per_pixel;
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float w = fwidth(d);
	float inside = 1.0 - smoothstep(1.0 - w, 1.0, d);
	float rim = smoothstep(1.0 - 2.5 / radius_px - w, 1.0 - 2.5 / radius_px, d);
	ALBEDO = mix(face.rgb, vec3(0.02, 0.05, 0.14), rim);
	ALPHA = inside * face.a;
}
