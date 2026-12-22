shader_type spatial;
render_mode cull_disabled;
// The countryside past the district fence: grass with large, soft colour patches and
// a slightly darker field pattern, so the playable map reads as part of a wider land.
// Far from the district it fades into the sky's horizon haze (sky_clouds.gdshader).

uniform vec3 grass_a : source_color = vec3(0.36, 0.50, 0.25);
uniform vec3 grass_b : source_color = vec3(0.44, 0.55, 0.28);
uniform vec3 field : source_color = vec3(0.52, 0.54, 0.32);
uniform vec3 haze_color : source_color = vec3(0.56, 0.68, 0.76);
// Distances from the district centre where the haze starts and where it is total.
uniform float haze_start = 500.0;
uniform float haze_end = 3300.0;

varying vec3 world_pos;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float broad = noise(p * 0.006) * 0.65 + noise(p * 0.02) * 0.35;
	vec3 color = mix(grass_a, grass_b, broad);
	// Patchwork fields: a coarse cell grid, some cells tinted like crops.
	vec2 cell = floor(p / 90.0);
	float pick = hash(cell);
	if (pick > 0.72) {
		color = mix(color, field, 0.25 + 0.15 * noise(p * 0.05));
	}
	color *= 0.92 + 0.12 * noise(p * 0.35);
	ALBEDO = color;
	ROUGHNESS = 0.97;
	SPECULAR = 0.2;
	float haze = smoothstep(haze_start, haze_end, length(p));
	FOG = vec4(haze_color, haze);
}
