shader_type spatial;
// Roof courses that follow the slope on every face, mapped in metres from object
// space: u runs level along the roof, v runs down it. No mesh UVs needed.

uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tiles_per_metre = 0.6;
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
	vec2 uv = vec2(dot(object_position, level), dot(object_position, down)) * tiles_per_metre;
	ALBEDO = tint.rgb * texture(albedo_map, uv).rgb;
	NORMAL_MAP = texture(normal_map, uv).rgb;
	NORMAL_MAP_DEPTH = 0.8;
	TANGENT = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(level, 0.0)).xyz);
	BINORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(down, 0.0)).xyz);
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
}
