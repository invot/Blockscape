// The colour of ordinary grass at a place in the district (BM4.1). The ground, the plants on
// it and the builder's lawn all read it here, so roots melt into the soil without a seam.
// TerrainCanvas.biome_colors() gives the three colours.
uniform vec3 grass_color : source_color = vec3(0.345, 0.443, 0.267);
uniform vec3 dry_grass_color : source_color = vec3(0.455, 0.478, 0.282);
uniform vec3 lush_grass_color : source_color = vec3(0.243, 0.380, 0.208);

float ground_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float ground_noise(vec3 p) {
	vec3 cell = floor(p);
	vec3 local = fract(p);
	local = local * local * (3.0 - 2.0 * local);
	float n000 = ground_hash(cell + vec3(0.0, 0.0, 0.0));
	float n100 = ground_hash(cell + vec3(1.0, 0.0, 0.0));
	float n010 = ground_hash(cell + vec3(0.0, 1.0, 0.0));
	float n110 = ground_hash(cell + vec3(1.0, 1.0, 0.0));
	float n001 = ground_hash(cell + vec3(0.0, 0.0, 1.0));
	float n101 = ground_hash(cell + vec3(1.0, 0.0, 1.0));
	float n011 = ground_hash(cell + vec3(0.0, 1.0, 1.0));
	float n111 = ground_hash(cell + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, local.x), mix(n010, n110, local.x), local.y),
		mix(mix(n001, n101, local.x), mix(n011, n111, local.x), local.y),
		local.z
	);
}

// Three octaves at low base frequencies: the camera can sit 350 m up, where a
// 0.3 m feature is smaller than a pixel and aliases into a stipple.
float ground_fbm(vec3 p) {
	float total = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 3; i++) {
		total += ground_noise(p) * amplitude;
		p *= 2.03;
		amplitude *= 0.5;
	}
	return total;
}

// `broad` and `fine` are ground_fbm(p * 0.09) and ground_fbm(p * 0.55).
vec3 meadow_tint_from(vec3 p, float broad, float fine) {
	// Large patches of drier and lusher grass (~60-120 m) give the ground some
	// character at city-builder heights; the 0.09 band breaks up each patch.
	float patches = smoothstep(0.32, 0.68, ground_fbm(p * vec3(0.011, 0.0, 0.011) + vec3(7.1, 0.0, 3.3)));
	float lushness = smoothstep(0.35, 0.65, ground_fbm(p * vec3(0.023, 0.0, 0.023) + vec3(-4.2, 0.0, 9.7)));
	vec3 meadow = mix(grass_color, dry_grass_color, patches * 0.75);
	meadow = mix(meadow, lush_grass_color, lushness * (1.0 - patches) * 0.6);
	return meadow * (0.86 + 0.22 * broad + 0.23 * (fine - 0.5));
}

vec3 meadow_tint(vec3 p) {
	return meadow_tint_from(p, ground_fbm(p * 0.09), ground_fbm(p * 0.55));
}
