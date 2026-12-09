shader_type spatial;
// Placement-ghost tint, lane I's own copy (skills/11 §6). Valid #3d72c4, invalid
// #d1495b, alpha 0.42, with a fresnel rim so the silhouette reads against sky,
// asphalt and greybox ground alike.
//
// Unshaded: a ghost is a UI hint, not a lit surface, so time of day never changes
// how it reads. Depth test on (the default), depth write off: it never occludes the
// city and never draws through a wall.
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

uniform bool valid = true;
uniform vec4 valid_color : source_color = vec4(0.239, 0.447, 0.769, 0.42);
uniform vec4 invalid_color : source_color = vec4(0.820, 0.286, 0.357, 0.42);
uniform float rim_power = 2.5;
// 0.5, not the 1.4 a shaded fill wants: an unshaded shader adds EMISSION straight to
// ALBEDO, so 1.4 x the tint clipped to a white edge instead of a rim. NOT SEEN on
// screen yet — tune it on the first windowed run.
uniform float rim_strength = 0.5;

void fragment() {
	vec3 tint = valid ? valid_color.rgb : invalid_color.rgb;
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	ALBEDO = tint;
	ALPHA = valid ? valid_color.a : invalid_color.a;
	EMISSION = tint * rim * rim_strength;
}
