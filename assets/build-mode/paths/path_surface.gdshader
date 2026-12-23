shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Walkable path surfaces (BM5.3). Colour and grain come from district XZ, so crossings and
// split pieces match. UV = (signed lateral m, arc length m), UV2.x = half width m.
// A loose surface (out_m > 0) has a ragged edge cut by the shared edge mask: no border
// geometry and no rectangle, the grain simply thins out into the grass.

#include "res://systems/terrain/shaders/ground_tint.gdshaderinc"

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_mask : filter_linear_mipmap, repeat_enable;
uniform float tile_m = 2.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform float ragged_m = 0.0;
uniform float inner_m = 0.0;
uniform float out_m = 0.0;
// Brightness of the worn middle and the share of lawn colour in the outermost grain.
uniform float centre_light = 1.0;
uniform float edge_dark = 1.0;
uniform float grass_blend = 0.0;
// Sawn joints across a slab, every joint_period_m of arc length. 0 = none.
uniform float joint_period_m = 0.0;
uniform float roughness_value = 0.95;
uniform float normal_depth = 0.6;

varying vec3 v_world;
varying float v_up;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_up = step(0.5, NORMAL.y);
	if (v_up > 0.5) {
		TANGENT = normalize(cross(NORMAL, vec3(0.0, 0.0, 1.0)));
		BINORMAL = normalize(cross(NORMAL, TANGENT));
	}
}

void fragment() {
	vec2 uv = v_up > 0.5 ? v_world.xz / tile_m : vec2(v_world.x + v_world.z, v_world.y) / tile_m;
	vec3 base = texture(albedo_map, uv).rgb * tint;
	// Broad patches so the tile never shows as a repeat on a long path.
	float blotch = ground_noise(vec3(v_world.x * 0.55, 0.0, v_world.z * 0.55)) * 0.65
		+ ground_noise(vec3(v_world.x * 1.7, 3.0, v_world.z * 1.7)) * 0.35;
	base *= 0.86 + 0.28 * blotch;
	float half_width = max(UV2.x, 0.05);
	float side = abs(UV.x) / half_width;
	float shade = 0.55 * v_up + 0.45;
	if (out_m > 0.0) {
		vec2 mask = texture(edge_mask, v_world.xz * 0.5).rg;
		float inside = half_width - abs(UV.x) + (mask.r - 0.5) * ragged_m;
		float cover = smoothstep(-out_m, inner_m, inside);
		if (cover < mask.g * 0.9 + 0.05) {
			discard;
		}
		float worn = 1.0 - smoothstep(0.15, 0.7, side + (blotch - 0.5) * 0.3);
		base *= mix(edge_dark, centre_light, worn);
		base = mix(base, meadow_tint(v_world), grass_blend * (1.0 - smoothstep(0.35, 1.0, cover)));
	}
	if (joint_period_m > 0.0 && v_up > 0.5) {
		float to_joint = abs(fract(UV.y / joint_period_m + 0.5) - 0.5) * joint_period_m;
		float width = max(fwidth(UV.y), 0.001);
		base *= 1.0 - 0.34 * clamp((0.008 - to_joint) / width + 0.5, 0.0, 1.0);
	}
	ALBEDO = base * shade;
	ROUGHNESS = roughness_value;
	SPECULAR = 0.3;
	NORMAL_MAP = texture(normal_map, uv).rgb;
	NORMAL_MAP_DEPTH = normal_depth * v_up;
}
