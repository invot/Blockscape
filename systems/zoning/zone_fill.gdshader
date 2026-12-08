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
	ALPHA = zone_alpha * mix(1.0, 1.0 - hatch_strength, stripe);
}
