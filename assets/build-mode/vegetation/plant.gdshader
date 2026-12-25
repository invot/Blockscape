shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
// Vertex-coloured plants: grass, clover, flowers, distant tree crowns (BM4.2).

#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"

uniform sampler2D variation_mask : filter_linear_mipmap, repeat_enable;
// How strongly the shared mask tints the plant with its surroundings.
uniform float tint_amount = 1.0;
// Light that reaches round the plant: near 0 lights blades like the turf below them,
// 0.9 with a little glow lights a far crown like the leaves it stands in for.
uniform float wrap = 0.1;
uniform float glow = 0.0;
varying vec3 tint;

// Fresh planting grows in (PlantGrowth.gd): INSTANCE_CUSTOM.x is the moment a plant is full
// grown, on the clock below. Without custom data both are 0 and nothing changes.
uniform float grow_clock = 0.0;
const float GROW_RATE = 1.0 / 0.55;

void vertex() {
	vec3 place = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	vec2 mask = textureLod(variation_mask, place.xz / 48.0, 0.0).rg;
	tint = pow(COLOR.rgb, vec3(2.2));
	// COLOR.a marks green parts; petals and seed heads keep their colour.
	float green = COLOR.a * tint_amount;
	tint *= mix(1.0, 0.78 + 0.44 * mask.r, green);
	tint = mix(tint, vec3(dot(tint, vec3(0.45, 0.6, 0.2))) * vec3(1.12, 0.94, 0.42), green * smoothstep(0.62, 0.95, mask.g) * 0.3);
	VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	VERTEX *= smoothstep(0.0, 1.0, 1.0 - max(INSTANCE_CUSTOM.x - grow_clock, 0.0) * GROW_RATE);
}

void fragment() {
	// Both sides of a blade take the light of the turf around it.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = tint;
	SPECULAR = 0.5 * smoothstep(0.3, 0.8, wrap); // sky sheen on crowns only
	ROUGHNESS = wrap; // only the light wrap reads it
}

// The engine's own wrapped light, and a share of the sun that reaches every leaf, in the
// shade too. It used to be a fixed glow, which shone at night (BM11.3). SUN is the energy of
// the daylight the plants were tuned in.
const float SUN = 1.15;

void light() {
	float wide = 1.0 + ROUGHNESS;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * ATTENUATION * max(dot(NORMAL, LIGHT) + ROUGHNESS, 0.0) / (wide * wide);
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * glow / SUN;
	}
}
