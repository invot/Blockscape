shader_type spatial;
// Placement ghost tint. Valid #3d72c4, invalid #d1495b, alpha 0.42, with a fresnel
// rim so the silhouette reads against sky, asphalt and greybox ground alike.
// Depth test on, depth write off: the ghost never occludes the real city.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool valid = true;
uniform vec4 valid_color : source_color = vec4(0.239, 0.447, 0.769, 0.42);
uniform vec4 invalid_color : source_color = vec4(0.820, 0.286, 0.357, 0.42);
uniform float rim_power = 2.5;
uniform float rim_strength = 1.4;

void fragment() {
	vec3 tint = valid ? valid_color.rgb : invalid_color.rgb;
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	ALBEDO = tint;
	ALPHA = valid ? valid_color.a : invalid_color.a;
	EMISSION = tint * rim * rim_strength;
	ROUGHNESS = 0.85;
	SPECULAR = 0.1;
}
