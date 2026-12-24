shader_type spatial;
// The lawn that stays in place behind the stone edge of a levelled deck or porch: the
// district's own grass colours at that spot, so no seam shows where it meets the ground.
// The tint that communities lie under in some modes would miss it, because that is laid on
// the levelled ground below; BankLawn.gd hands it over instead.
#include "res://systems/terrain/shaders/ground_tint.gdshaderinc"

// Linear, as the overlay's unshaded vertex colours are. Alpha 0 = no tint in this mode.
uniform vec4 zone_tint = vec4(0.0);
// White inside a community, over the whole district.
uniform sampler2D zone_map : filter_linear, repeat_disable, hint_default_black;
uniform float map_width = 400.0;
// The little pavement and earth in the ground's own mix (terrain_surface.gdshader).
uniform vec4 splat = vec4(1.0, 0.0, 0.0, 0.0);
uniform vec3 pavement_color : source_color = vec3(0.451, 0.451, 0.427);
uniform vec3 dirt_color : source_color = vec3(0.376, 0.302, 0.216);

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float close = 1.0 - smoothstep(0.10, 0.65, length(fwidth(world_position)));
	float grain = (ground_noise(world_position * 4.5) - 0.5) * close;
	float tint = zone_tint.a * texture(zone_map, world_position.xz / map_width + 0.5).r;
	float broad = ground_fbm(world_position * 0.09);
	vec3 base = meadow_tint_from(world_position, broad, ground_fbm(world_position * 0.55)) * (1.0 + 0.19 * grain);
	base = mix(base, pavement_color * (0.90 + 0.18 * broad), splat.g);
	base = mix(base, dirt_color * (0.82 + 0.34 * ground_fbm(world_position * 0.35)), splat.b * 0.5);
	ALBEDO = base * (1.0 - tint);
	EMISSION = zone_tint.rgb * tint;
	ROUGHNESS = 0.9;
	SPECULAR = 0.12 * (1.0 - tint);
}
