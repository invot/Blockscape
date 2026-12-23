shader_type spatial;
// Zone fill: one material for every parcel. Per-vertex COLOR carries the zone hue
// and alpha (0.16 idle, 0.42 hovered/selected). Unshaded, cull disabled, and
// depth_draw_never so a lot never occludes the road and building meshes above it.
// The diagonal hatch is 8 screen pixels (skills/04 §5). FRAGCOORD is used because
// SCREEN_PIXEL_SIZE does not exist in a spatial fragment shader on 4.8-beta3; a
// metre-space hatch was rejected because it shimmers as the RTS camera pitches.
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform float hatch_size_px = 8.0;
uniform float hatch_strength = 0.55;
// 1 lets resting lots fade out close to the ground, where the stripes veil the grass.
// Vertex alpha tells hovered, selected and draft lots (0.34 and up) from resting ones
// (0.16 and below), but not whether a lot tool is active: ZoneOverlayMesh.gd sets this
// to 0 then and to 1 otherwise. A material that never sets it draws every lot.
uniform float near_fade : hint_range(0.0, 1.0) = 0.0;
// Metres covered by one screen pixel: gone below x, complete above y.
uniform vec2 fade_metres_per_pixel = vec2(0.025, 0.1);

varying vec3 zone_rgb;
varying float zone_alpha;

void vertex() {
	zone_rgb = COLOR.rgb;
	zone_alpha = COLOR.a;
}

void fragment() {
	float pixels = FRAGCOORD.x + FRAGCOORD.y;
	float stripe = step(0.5, fract(pixels / max(hatch_size_px * 2.0, 1.0)));
	ALBEDO = zone_rgb;
	// From depth, not from derivatives: a grazing view must not bring the stripes back.
	float pixel_metres = -2.0 * VERTEX.z / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float far = smoothstep(fade_metres_per_pixel.x, fade_metres_per_pixel.y, pixel_metres);
	float marked = smoothstep(0.2, 0.3, zone_alpha);
	ALPHA = zone_alpha * mix(1.0, 1.0 - hatch_strength, stripe) * mix(1.0, max(far, marked), near_fade);
}
