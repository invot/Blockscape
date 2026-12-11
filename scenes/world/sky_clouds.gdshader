shader_type sky;
// Daytime sky: a horizon-to-zenith gradient, a sun disc with a soft halo that follows
// the scene's first DirectionalLight3D, and two layers of drifting fbm clouds
// projected onto a flat cloud deck. No day/night cycle yet; the colours are uniforms
// so one can be driven later.

uniform vec3 zenith_color : source_color = vec3(0.24, 0.47, 0.80);
uniform vec3 horizon_color : source_color = vec3(0.70, 0.82, 0.93);
uniform vec3 ground_color : source_color = vec3(0.52, 0.58, 0.55);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.82);
uniform float sun_size : hint_range(0.001, 0.1) = 0.022;
uniform float sun_halo : hint_range(0.0, 2.0) = 0.55;
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_shade : source_color = vec3(0.68, 0.73, 0.80);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.52;
uniform float cloud_scale = 0.9;
uniform vec2 wind = vec2(0.010, 0.004);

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
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 5; i++) {
		value += amplitude * noise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		amplitude *= 0.5;
	}
	return value;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;
	vec3 color;
	if (up >= 0.0) {
		float t = pow(clamp(up, 0.0, 1.0), 0.55);
		color = mix(horizon_color, zenith_color, t);
	} else {
		color = mix(horizon_color, ground_color, clamp(-up * 6.0, 0.0, 1.0));
	}

	vec3 sun_dir = normalize(LIGHT0_DIRECTION);
	float sun_dot = dot(dir, sun_dir);
	if (LIGHT0_ENABLED) {
		float disc = smoothstep(cos(sun_size * 1.15), cos(sun_size), sun_dot);
		float halo = pow(max(sun_dot, 0.0), 180.0) * sun_halo + pow(max(sun_dot, 0.0), 12.0) * 0.12;
		color += sun_color * (halo + disc * 6.0);
	}

	// Clouds only above the horizon, faded out toward it so the deck never shows a seam.
	// The radiance cubemap skips them: it is updated rarely and they move.
	if (up > 0.01 && !AT_CUBEMAP_PASS) {
		vec2 deck = dir.xz / (up + 0.08) * cloud_scale;
		vec2 drift = wind * TIME;
		float shape = fbm(deck + drift);
		float detail = fbm(deck * 2.7 - drift * 1.6);
		float density = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage + 0.32, shape * 0.78 + detail * 0.32);
		float fade = smoothstep(0.01, 0.22, up);
		float lit = clamp(0.55 + 0.6 * sun_dot, 0.0, 1.0);
		vec3 cloud = mix(cloud_shade, cloud_color, lit * (1.0 - detail * 0.35));
		color = mix(color, cloud, density * fade * 0.92);
	}
	COLOR = color;
}
