shader_type spatial;
// The lawn a building stands on in the builder's own stage: the district's grass colour at
// the same place in the world, its grain, and fine streaks between the 3D plants when the
// camera is close. Every layer fades out by its on-screen size, so nothing shimmers.
render_mode cull_back, depth_draw_opaque, specular_schlick_ggx;

#include "res://systems/terrain/shaders/ground_tint.gdshaderinc"
#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The plane lies a little low so floors win over it; the pattern is that of y = 0.
	world_position.y = 0.0;
}

void fragment() {
	float pixel_m = length(fwidth(world_position));
	vec3 grass = meadow_tint(world_position);
	float grain = (ground_noise(world_position * 4.5) - 0.5) * (1.0 - smoothstep(0.10, 0.65, pixel_m));
	grass *= 1.0 + 0.19 * grain;

	// Streaks in two crossing directions, only where a pixel is smaller than a blade.
	float near = 1.0 - smoothstep(0.006, 0.05, pixel_m);
	if (near > 0.0) {
		vec2 p = world_position.xz;
		vec2 r1 = vec2(p.x * 0.8 + p.y * 0.6, p.y * 0.8 - p.x * 0.6);
		vec2 r2 = vec2(p.x * 0.6 - p.y * 0.8, p.y * 0.6 + p.x * 0.8);
		float blades = ground_noise(vec3(r1 * vec2(60.0, 9.0), 0.0)) + ground_noise(vec3(r2 * vec2(55.0, 8.0), 0.0));
		grass *= mix(1.0, 0.86 + 0.14 * blades, near);
	}

	ALBEDO = grass * (1.0 + 0.06 * wind_sheen(world_position.xz));
	ROUGHNESS = 0.9;
	SPECULAR = 0.12;
}
