shader_type spatial;

uniform sampler2D page : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bed : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 finish : source_color = vec3(1.0);
uniform bool periodic = false;

void fragment() {
	vec2 uv = UV;
	if (periodic) {
		uv.x = fract(uv.x);
	}
	vec4 ink = textureGrad(page, uv, dFdx(UV), dFdy(UV));
	// Transparent corners lie inside the validated bay, never outside it.
	vec3 surface = mix(texture(bed, UV).rgb, ink.rgb, ink.a);
	float paint = smoothstep(0.09, 0.32, max(surface.r, max(surface.g, surface.b)));
	ALBEDO = surface * mix(finish, vec3(1.0), paint);
	ROUGHNESS = 0.92;
}
