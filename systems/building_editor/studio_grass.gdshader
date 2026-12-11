shader_type spatial;
// Building Studio lawn: procedural grass seen at building scale (one to a few
// hundred metres). Three layers, each faded out by its on-screen size so nothing
// shimmers when the camera pulls back:
//   - broad patches (tens of metres): lighter and darker turf,
//   - clumps (about a metre): tufts and the odd bare, yellowed spot,
//   - blades (centimetres): fine streaks in two crossing directions.

uniform vec3 grass_dark : source_color = vec3(0.14, 0.27, 0.10);
uniform vec3 grass_mid : source_color = vec3(0.21, 0.36, 0.15);
uniform vec3 grass_light : source_color = vec3(0.29, 0.44, 0.18);
uniform vec3 grass_dry : source_color = vec3(0.40, 0.42, 0.22);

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

float fbm(vec2 p) {
	float total = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		total += noise(p) * amplitude;
		p = p * 2.03 + vec2(17.1, 9.7);
		amplitude *= 0.5;
	}
	return total;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	// Metres covered by one pixel: drives the detail fades.
	float pixel_m = length(fwidth(p));

	// Broad turf patches.
	float broad = fbm(p * 0.035);
	vec3 color = mix(grass_mid, grass_light, smoothstep(0.30, 0.70, broad));

	// Clumps and a few dry spots, faded once a metre is only a few pixels.
	float clump_weight = 1.0 - smoothstep(0.08, 0.5, pixel_m);
	float clump = fbm(p * 0.9 + vec2(3.0, 11.0));
	color = mix(color, grass_dark, clump_weight * smoothstep(0.45, 0.80, clump) * 0.55);
	float dry = smoothstep(0.66, 0.82, fbm(p * 0.22 + vec2(40.0, 7.0)));
	color = mix(color, grass_dry, dry * 0.45);

	// Blades: stretched noise in two crossing directions reads as streaks of grass.
	float blade_weight = 1.0 - smoothstep(0.006, 0.05, pixel_m);
	vec2 r1 = vec2(p.x * 0.8 + p.y * 0.6, p.y * 0.8 - p.x * 0.6);
	vec2 r2 = vec2(p.x * 0.6 - p.y * 0.8, p.y * 0.6 + p.x * 0.8);
	float blades = noise(r1 * vec2(60.0, 9.0)) * 0.5 + noise(r2 * vec2(55.0, 8.0)) * 0.5;
	color *= mix(1.0, 0.78 + 0.42 * blades, blade_weight);

	// A mid-scale speckle keeps the lawn from looking flat between the two.
	float speckle_weight = 1.0 - smoothstep(0.03, 0.2, pixel_m);
	color *= mix(1.0, 0.90 + 0.20 * noise(p * 6.0), speckle_weight);

	ALBEDO = color;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
