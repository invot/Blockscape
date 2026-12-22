shader_type spatial;
render_mode cull_back, specular_disabled;

uniform vec3 oak : source_color = vec3(0.73, 0.46, 0.26);

void fragment() {
	// The road mesh carries longitudinal metres in UV2 for every width.
	float plank = UV2.y / 0.32;
	float n = fract(sin(floor(plank) * 15.17) * 1042.3);
	float grain = sin(63.0 * plank + 2.2 * sin(UV.x * 7.0 + n * 14.0));
	float fade = 1.0 - smoothstep(0.2, 0.95, fwidth(plank));
	float gap = smoothstep(0.415, 0.492, abs(fract(plank) - 0.5));
	ALBEDO = oak * (1.0 + fade * ((n - 0.5) * 0.25 + 0.05 * grain - gap * 0.52));
	ROUGHNESS = 0.83;
}
