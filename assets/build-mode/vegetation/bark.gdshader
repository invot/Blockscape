shader_type spatial;
render_mode specular_schlick_ggx;
// Trunks and limbs: the Quaternius bark, moving with the crown it carries (BM4.2).

#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"

// Named like the leaf silhouette so every plant material exposes one texture.
uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

// Fresh planting grows in (PlantGrowth.gd): INSTANCE_CUSTOM.x is the moment a plant is full
// grown, on the clock below. Without custom data both are 0 and nothing changes.
uniform float grow_clock = 0.0;
const float GROW_RATE = 1.0 / 0.55;

void vertex() {
	VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	VERTEX *= smoothstep(0.0, 1.0, 1.0 - max(INSTANCE_CUSTOM.x - grow_clock, 0.0) * GROW_RATE);
}

void fragment() {
	ALBEDO = texture(leaves, UV).rgb * COLOR.rgb;
	NORMAL_MAP = texture(relief, UV).rgb;
	ROUGHNESS = 1.0;
}
