shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
// Cutout leaves and petals with a baked tint (BM4.2). Crown normals are baked round,
// which avoids dark, flat planes when looking down through the upper canopy.

#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"

uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic;
// 0 uses the texture as a silhouette, 1 as the colour.
uniform float painted = 0.0;
varying vec3 tint;
varying float variation;

// Fresh planting grows in (PlantGrowth.gd): INSTANCE_CUSTOM.x is the moment a plant is full
// grown, on the clock below. Without custom data both are 0 and nothing changes.
uniform float grow_clock = 0.0;
const float GROW_RATE = 1.0 / 0.55;

void vertex() {
	variation = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(1.13, 2.89))) * 148.7);
	tint = pow(COLOR.rgb, vec3(2.2));
	VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	VERTEX *= smoothstep(0.0, 1.0, 1.0 - max(INSTANCE_CUSTOM.x - grow_clock, 0.0) * GROW_RATE);
}

void fragment() {
	vec4 mask = texture(leaves, UV);
	ALPHA = mask.a;
	ALPHA_SCISSOR_THRESHOLD = 0.32;
	vec3 color = mix(tint * (0.83 + variation * 0.28 + mask.g * 0.18), mask.rgb * tint, painted);
	ALBEDO = color;
	SPECULAR = 0.5 * (1.0 - painted); // the canopy keeps its soft sky sheen
	ROUGHNESS = mix(0.9, 0.1, painted); // only the light wrap reads it
}

// The engine's own wrapped light, and a share of the sun that reaches every leaf, in the
// shade too. It used to be a fixed glow, which shone at night (BM11.3). SUN is the energy of
// the daylight the plants were tuned in.
const float SUN = 1.15;

void light() {
	float wide = 1.0 + ROUGHNESS;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * ATTENUATION * max(dot(NORMAL, LIGHT) + ROUGHNESS, 0.0) / (wide * wide);
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * 0.09 * (1.0 - painted) / SUN;
	}
}
