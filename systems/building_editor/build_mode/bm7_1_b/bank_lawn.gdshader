shader_type spatial;
// The lawn that stays in place behind the stone edge of a levelled deck or porch: the
// district's own grass colours at that spot, so no seam shows where it meets the ground.
#include "res://systems/terrain/shaders/ground_tint.gdshaderinc"

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float close = 1.0 - smoothstep(0.10, 0.65, length(fwidth(world_position)));
	float grain = (ground_noise(world_position * 4.5) - 0.5) * close;
	ALBEDO = meadow_tint(world_position) * (1.0 + 0.19 * grain);
	ROUGHNESS = 0.9;
	SPECULAR = 0.12;
}
