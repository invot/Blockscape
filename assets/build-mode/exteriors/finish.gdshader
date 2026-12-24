shader_type spatial;
// Exterior boards, decking, masonry and covers, mapped in metres from object space:
// u runs level along the part, v runs down it (on a floor: along X and Z). `turn` rotates
// the grain, so boards stand upright on a post or run the other way across a deck.

uniform vec4 tint : source_color = vec4(1.0);
// The part of the pattern the tint leaves alone (mortar, the cream stripe).
uniform vec4 fixed_colour : source_color = vec4(1.0);
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mask_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 tile_m = vec2(1.0);
uniform bool turn = false;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.8;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.0;

varying vec3 object_position;
varying vec3 object_normal;

void vertex() {
	object_position = VERTEX;
	object_normal = NORMAL;
}

void fragment() {
	vec3 n = normalize(object_normal);
	vec3 level = abs(n.y) > 0.999 ? vec3(1.0, 0.0, 0.0) : normalize(cross(vec3(0.0, 1.0, 0.0), n));
	vec3 down = cross(level, n);
	vec3 along = turn ? down : level;
	vec3 across = turn ? level : down;
	vec2 uv = vec2(dot(object_position, along), dot(object_position, across)) / tile_m;
	ALBEDO = mix(fixed_colour.rgb, tint.rgb, texture(mask_map, uv).r) * texture(albedo_map, uv).rgb;
	NORMAL_MAP = texture(normal_map, uv).rgb;
	NORMAL_MAP_DEPTH = 0.8;
	TANGENT = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(along, 0.0)).xyz);
	BINORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(across, 0.0)).xyz);
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
}
