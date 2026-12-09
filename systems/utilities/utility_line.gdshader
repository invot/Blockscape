shader_type spatial;
// Screen-space-constant utility ribbons. Each service line is a flat triangle strip
// whose vertices carry the sideways direction of their segment in UV2; the vertex
// shader pushes the vertex out by a fixed number of screen pixels at that depth, so
// a line stays readable at the default 350 m camera and can never shrink back to a
// hairline when the player zooms out. Marker vertices pass UV2 = 0 and keep their
// world-space size.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform float pixel_width = 6.0;

void vertex() {
	float depth = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
	float world_per_pixel = depth * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	VERTEX += vec3(UV2.x, 0.0, UV2.y) * (pixel_width * 0.5 * world_per_pixel);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
