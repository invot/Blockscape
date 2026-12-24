shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
// Climbing plants (BM8.3). Vertex colour alpha says what a vertex is:
// 1 foliage (follows the season), 0.5 wood and hearts (never changes),
// 0 petals and fruit (the player's bloom colour, shaded by vertex red).

#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"

uniform vec4 bloom_colour : source_color = vec4(1.0);
uniform vec4 season_colour : source_color = vec4(1.0);
uniform float season_mix : hint_range(0.0, 1.0) = 0.0;
varying vec3 base;
varying float kind;
varying float variation;

void vertex() {
	variation = fract(sin(dot(MODEL_MATRIX[3].xz + MODEL_MATRIX[3].yy, vec2(1.13, 2.89))) * 148.7);
	base = COLOR.rgb;
	kind = COLOR.a;
	VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
}

void fragment() {
	vec3 own = pow(max(base, vec3(0.0)), vec3(2.2));
	vec3 color = own;
	float leafy = smoothstep(0.7, 0.9, kind);
	if (kind < 0.25) {
		color = bloom_colour.rgb * max(base.r, 0.0) * (0.92 + variation * 0.16);
	} else if (leafy > 0.0) {
		float light = clamp(dot(own, vec3(0.3, 0.6, 0.1)) / 0.15, 0.55, 1.2);
		color = mix(own, season_colour.rgb * light, season_mix * (0.75 + variation * 0.35));
		color *= 0.84 + variation * 0.3;
	}
	ALBEDO = color;
	EMISSION = color * 0.06;
	ROUGHNESS = 0.6;
}
