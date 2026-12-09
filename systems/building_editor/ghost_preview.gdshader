shader_type spatial;
// Placement ghost tint. Valid #3d72c4, invalid #d1495b, alpha 0.42, with a wide
// fresnel rim so the silhouette reads against sky, asphalt and greybox ground
// alike. The rim also adds opacity, not just emission: a 1-px emissive edge
// disappears at the default camera distance, a translucent glowing edge does not.
// Depth test on, depth write off: the ghost never occludes the real city.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool valid = true;
uniform vec4 valid_color : source_color = vec4(0.239, 0.447, 0.769, 0.42);
uniform vec4 invalid_color : source_color = vec4(0.820, 0.286, 0.357, 0.42);
uniform float rim_power = 1.35;
uniform float rim_strength = 2.8;
uniform float rim_alpha = 0.55;

void fragment() {
	vec3 tint = valid ? valid_color.rgb : invalid_color.rgb;
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	float base_alpha = valid ? valid_color.a : invalid_color.a;
	ALBEDO = mix(tint, tint * 1.4, rim);
	ALPHA = clamp(base_alpha + rim * rim_alpha, 0.0, 1.0);
	EMISSION = tint * rim * rim_strength;
	ROUGHNESS = 0.85;
	SPECULAR = 0.1;
}
