shader_type spatial;
render_mode cull_disabled;
// Decoration (BM9.2). CUSTOM0.rgb is the fixed colour (linear), or the shade of a tinted
// part. UV = (roughness, metallic), UV2 = (tint slot 0..2, glow). No textures. In a batch
// (instanced) the two tints are the instance COLOR and INSTANCE_CUSTOM, given in sRGB.

uniform vec4 tint_1 : source_color = vec4(1.0);
uniform vec4 tint_2 : source_color = vec4(1.0);
uniform bool instanced = false;

varying vec3 base;
varying flat vec3 first;
varying flat vec3 second;

vec3 to_linear(vec3 srgb) {
	vec3 c = clamp(srgb, vec3(0.0), vec3(1.0));
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	base = CUSTOM0.rgb;
	first = instanced ? to_linear(COLOR.rgb) : tint_1.rgb;
	second = instanced ? to_linear(INSTANCE_CUSTOM.rgb) : tint_2.rgb;
}

void fragment() {
	vec3 tint = UV2.x < 0.5 ? vec3(1.0) : (UV2.x < 1.5 ? first : second);
	ALBEDO = base * tint;
	ROUGHNESS = UV.x;
	METALLIC = UV.y;
	EMISSION = base * tint * UV2.y;
}
