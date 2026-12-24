shader_type sky;
// Daytime sky: a horizon-to-zenith gradient, a sun disc with a soft halo that follows
// the scene's first DirectionalLight3D, two layers of drifting fbm clouds projected
// onto a flat cloud deck, and three hazy mountain ridges standing on the horizon.
// The ridges rise out of `haze_color`, which also fills everything below the horizon and
// is what the far countryside fades into (outer_ground.gdshader), so the edge of the
// land never shows against the sky.
// No day/night cycle; the light looks of PresentationService drive the uniforms.

uniform vec3 zenith_color : source_color = vec3(0.24, 0.47, 0.80);
uniform vec3 horizon_color : source_color = vec3(0.70, 0.82, 0.93);
uniform vec3 ground_color : source_color = vec3(0.52, 0.58, 0.55);
uniform vec3 haze_color : source_color = vec3(0.56, 0.68, 0.76);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.82);
uniform float sun_size : hint_range(0.001, 0.1) = 0.022;
uniform float sun_halo : hint_range(0.0, 2.0) = 0.55;
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_shade : source_color = vec3(0.68, 0.73, 0.80);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.52;
uniform float cloud_scale = 0.9;
uniform vec2 wind = vec2(0.010, 0.004);
// Mountain colours before the haze is mixed in, farthest first.
uniform vec3 ridge_far_color : source_color = vec3(0.34, 0.45, 0.66);
uniform vec3 ridge_mid_color : source_color = vec3(0.27, 0.41, 0.55);
uniform vec3 ridge_near_color : source_color = vec3(0.22, 0.36, 0.32);
uniform vec3 snow_color : source_color = vec3(0.94, 0.96, 1.0);
// Light looks (CR-105): the colour of the light on the ridges, and how bright the stars are.
uniform vec3 land_light : source_color = vec3(1.0, 1.0, 1.0);
uniform float stars : hint_range(0.0, 1.0) = 0.0;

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

// Ridge height (as rise over run) around the compass. `around` is the unit heading,
// so the noise is seamless all the way round.
float ridge(vec2 around, float frequency, float offset) {
	vec2 p = around * frequency + offset;
	float peaks = 1.0 - abs(noise(p) * 2.0 - 1.0);
	float detail = 1.0 - abs(noise(p * 2.7 + 5.3) * 2.0 - 1.0);
	float fine = noise(p * 8.0 + 11.9);
	return peaks * peaks * 0.68 + detail * 0.24 + fine * 0.08;
}

// One mountain layer painted over `behind`: it rises out of the haze at its foot.
vec3 mountain(vec3 behind, vec3 tint, float rise, float crest, float haze) {
	float cover = 1.0 - smoothstep(crest - 0.0015, crest + 0.0015, rise);
	vec3 body = mix(haze_color, tint * land_light, smoothstep(0.0, 0.022, rise) * (1.0 - haze));
	return mix(behind, body, cover);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;
	vec3 color;
	if (up >= 0.0) {
		float t = pow(clamp(up, 0.0, 1.0), 0.55);
		color = mix(horizon_color, zenith_color, t);
	} else {
		// The land below the horizon is haze on screen; reflections still see ground.
		color = AT_CUBEMAP_PASS ? mix(horizon_color, ground_color, clamp(-up * 6.0, 0.0, 1.0)) : haze_color;
	}

	vec3 sun_dir = normalize(LIGHT0_DIRECTION);
	float sun_dot = dot(dir, sun_dir);
	if (LIGHT0_ENABLED) {
		float disc = smoothstep(cos(sun_size * 1.15), cos(sun_size), sun_dot);
		float halo = pow(max(sun_dot, 0.0), 180.0) * sun_halo + pow(max(sun_dot, 0.0), 12.0) * 0.12;
		color += sun_color * (halo + disc * 6.0);
	}

	// One star at most in a cell of the sky dome, small and of differing brightness.
	if (stars > 0.0 && up > 0.02 && !AT_CUBEMAP_PASS) {
		vec2 dome = dir.xz / (1.0 + up) * 95.0;
		vec2 cell = floor(dome);
		float pick = hash(cell + 3.7);
		if (pick > 0.86) {
			vec2 spot = 0.25 + 0.5 * vec2(hash(cell + 11.3), hash(cell + 27.9));
			float near = 1.0 - smoothstep(0.03, 0.11, distance(fract(dome), spot));
			color += vec3(0.85, 0.92, 1.0) * near * stars * (0.25 + 0.75 * hash(cell + 41.1)) * smoothstep(0.02, 0.25, up);
		}
	}

	// Clouds only above the horizon, faded out toward it so the deck never shows a seam.
	// The radiance cubemap skips them: it is updated rarely and they move.
	if (up > 0.01 && !AT_CUBEMAP_PASS) {
		vec2 deck = dir.xz / (up + 0.08) * cloud_scale;
		vec2 drift = wind * TIME;
		float shape = fbm(deck + drift);
		float detail = fbm(deck * 2.7 - drift * 1.6);
		float density = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage + 0.32, shape * 0.78 + detail * 0.32);
		float fade = smoothstep(0.008, 0.06, up);
		float lit = clamp(0.55 + 0.6 * sun_dot, 0.0, 1.0);
		vec3 cloud = mix(cloud_shade, cloud_color, lit * (1.0 - detail * 0.35));
		color = mix(color, cloud, density * fade * 0.92);
	}

	if (up > -0.006 && up < 0.2) {
		float run = max(length(dir.xz), 0.001);
		vec2 around = dir.xz / run;
		// Feet start a touch under the horizon so no gap opens between land and ridges.
		float rise = up / run + 0.006;

		float far_crest = 0.022 + 0.058 * ridge(around, 3.1, 7.0);
		color = mountain(color, ridge_far_color, rise, far_crest, 0.30);
		// Snow on the tallest far peaks, with a ragged lower line.
		float snow_line = 0.055 + 0.008 * noise(around * 46.0);
		float snow = smoothstep(snow_line, snow_line + 0.004, rise) * (1.0 - smoothstep(far_crest - 0.0015, far_crest + 0.0015, rise));
		color = mix(color, snow_color * land_light, snow * 0.75);

		float mid_crest = 0.015 + 0.034 * ridge(around, 4.7, 31.0);
		color = mountain(color, ridge_mid_color, rise, mid_crest, 0.22);

		float near_crest = 0.009 + 0.021 * ridge(around, 7.3, 63.0);
		color = mountain(color, ridge_near_color, rise, near_crest, 0.18);
	}
	COLOR = color;
}
