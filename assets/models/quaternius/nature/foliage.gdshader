shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

// Quaternius supplies cutout silhouettes. Shade the crown as a volume to avoid
// dark, flat planes when looking down through the upper canopy.
uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic;
uniform vec3 shade : source_color;
uniform vec3 tip : source_color;
uniform float height;
varying float lightness;
varying float variation;

void vertex() {
	float level = clamp(VERTEX.y / height, 0.0, 1.0);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	variation = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(1.13, 2.89))) * 148.7);
	lightness = clamp(0.6 * level + 0.16 * length(VERTEX.xz) + 0.09 * sin(dot(VERTEX, vec3(4.2, 2.1, 5.4))), 0.0, 1.0);
	NORMAL = normalize(vec3(VERTEX.x * 0.46, 1.0, VERTEX.z * 0.46) + NORMAL * 0.32);
	VERTEX.x += (0.012 + 0.004 * height) * level * sin(1.7 * TIME + dot(world.xz, vec2(0.83, 0.47)));
}

void fragment() {
	vec4 mask = texture(leaves, UV);
	ALPHA = mask.a;
	ALPHA_SCISSOR_THRESHOLD = 0.32;
	vec3 tint = mix(shade, tip, lightness);
	tint *= 0.83 + variation * 0.28 + mask.g * 0.18;
	ALBEDO = tint;
	EMISSION = tint * 0.09;
	ROUGHNESS = 0.9;
}
