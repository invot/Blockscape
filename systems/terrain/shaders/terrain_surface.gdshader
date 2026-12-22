shader_type spatial;
// Terrain surface (skills/02-terrain.md §6). The four "textures" are procedural
// value noise until assets/textures arrives: same world-space tiling, same splat
// weights (vertex COLOR, with the grass/pavement pair mirrored to UV2), same
// slope weighting and the same matte roughness the SSAO and shadows need.
render_mode cull_back, depth_draw_opaque, specular_schlick_ggx;

uniform vec3 grass_color : source_color = vec3(0.345, 0.443, 0.267);
uniform vec3 pavement_color : source_color = vec3(0.451, 0.451, 0.427);
uniform vec3 dirt_color : source_color = vec3(0.376, 0.302, 0.216);
uniform vec3 rock_color : source_color = vec3(0.424, 0.412, 0.392);
uniform vec3 dry_grass_color : source_color = vec3(0.455, 0.478, 0.282);
uniform vec3 lush_grass_color : source_color = vec3(0.243, 0.380, 0.208);
uniform vec3 topsoil_color : source_color = vec3(0.235, 0.173, 0.118);
uniform vec3 subsoil_color : source_color = vec3(0.482, 0.373, 0.255);
uniform vec3 bedrock_color : source_color = vec3(0.333, 0.322, 0.306);
uniform float rock_slope = 0.78;
uniform float dirt_slope = 0.94;
uniform sampler2D cover_map : filter_linear, repeat_disable;
uniform float map_width = 400.0;
uniform vec3 brush = vec3(0.0);

varying vec3 world_position;
// 1 on the district rim walls and seam skirts (horizontal vertex normals), 0 on
// the ground. Surface normals cannot get there: their y is 2 x quad spacing.
varying float wall;
// Height of the ground directly above a wall fragment (TerrainMeshBuilder UV.y).
varying float wall_top;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 cell = floor(p);
	vec3 local = fract(p);
	local = local * local * (3.0 - 2.0 * local);
	float n000 = hash13(cell + vec3(0.0, 0.0, 0.0));
	float n100 = hash13(cell + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(cell + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(cell + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(cell + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(cell + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(cell + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(cell + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, local.x), mix(n010, n110, local.x), local.y),
		mix(mix(n001, n101, local.x), mix(n011, n111, local.x), local.y),
		local.z
	);
}

// Three octaves at low base frequencies: the camera can sit 350 m up, where a
// 0.3 m feature is smaller than a pixel and aliases into a stipple.
float fbm(vec3 p) {
	float total = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 3; i++) {
		total += amplitude * value_noise(p);
		p *= 2.03;
		amplitude *= 0.5;
	}
	return total;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wall = abs(NORMAL.y) < 0.01 ? 1.0 : 0.0;
	wall_top = UV.y;
}

// Cut face of the slab: a grass lip, a dark topsoil band that follows the ground
// line, wavy sandy strata below and bedrock toward the flat base.
vec3 wall_albedo(vec3 p, float top) {
	float wobble = fbm(vec3(p.x + p.z, p.y * 0.2, 0.0) * 0.35) - 0.5;
	float depth = top - p.y;
	float strata_y = p.y + wobble * 1.4;
	float bands = fbm(vec3(0.0, strata_y * 1.6, (p.x + p.z) * 0.02));
	vec3 earth = subsoil_color * (0.78 + 0.42 * bands);
	float rock = smoothstep(-5.0, -8.5, strata_y);
	vec3 deep = bedrock_color * (0.80 + 0.35 * fbm(p * 0.6));
	vec3 col = mix(earth, deep, rock);
	float soil = 1.0 - smoothstep(0.7, 1.3, depth + wobble * 0.6);
	col = mix(col, topsoil_color * (0.85 + 0.3 * fbm(p * 1.3)), soil);
	float lip = 1.0 - smoothstep(0.08, 0.22, depth + wobble * 0.15);
	col = mix(col, grass_color * 0.8, lip);
	// Ambient falloff toward the base so the slab sits on something.
	col *= mix(0.55, 1.0, smoothstep(-12.0, -2.0, p.y));
	return col;
}

void fragment() {
	vec3 normal_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float slope = clamp(normal_world.y, 0.0, 1.0);

	vec4 splat = COLOR;
	float total = max(splat.r + splat.g + splat.b + splat.a, 0.0001);
	vec4 weights = splat / total;

	float rock_mix = 1.0 - smoothstep(rock_slope - 0.18, rock_slope, slope);
	float dirt_mix = (1.0 - smoothstep(dirt_slope - 0.12, dirt_slope, slope)) * (1.0 - rock_mix);

	// Large patches of drier and lusher grass (~60-120 m) give the ground some
	// character at city-builder heights; the 0.09 band breaks up each patch.
	float patches = smoothstep(0.32, 0.68, fbm(world_position * vec3(0.011, 0.0, 0.011) + vec3(7.1, 0.0, 3.3)));
	float lushness = smoothstep(0.35, 0.65, fbm(world_position * vec3(0.023, 0.0, 0.023) + vec3(-4.2, 0.0, 9.7)));
	vec3 meadow = mix(grass_color, dry_grass_color, patches * 0.75);
	meadow = mix(meadow, lush_grass_color, lushness * (1.0 - patches) * 0.6);
	float broad = fbm(world_position * 0.09);
	float fine = fbm(world_position * 0.55);
	float close = 1.0 - smoothstep(0.10, 0.65, length(fwidth(world_position)));
	float grain = (value_noise(world_position * 4.5) - 0.5) * close;
	vec3 grass = meadow * (0.86 + 0.22 * broad + 0.23 * (fine - 0.5) + 0.19 * grain);
	vec3 pavement = pavement_color * (0.90 + 0.18 * broad);
	vec3 dirt = dirt_color * (0.82 + 0.34 * fbm(world_position * 0.35));
	vec3 rock = rock_color * (0.80 + 0.40 * fbm(world_position * 0.5));

	vec3 base = mix(grass, pavement, clamp(weights.g, 0.0, 1.0));
	base = mix(base, dirt, clamp(dirt_mix + weights.b * 0.5, 0.0, 1.0));
	base = mix(base, rock, clamp(rock_mix + weights.a * 0.4, 0.0, 1.0));

	// Map the two boundary vertices to the centres of the first and last texels.
	vec2 size = vec2(textureSize(cover_map, 0));
	vec2 uv = (world_position.xz / map_width + 0.5) * (1.0 - 1.0 / size) + 0.5 / size;
	vec3 paint = texture(cover_map, uv).rgb;
	float ripple = sin(world_position.x * 1.7 + world_position.z * 3.1 + broad * 8.0);
	vec3 sand = mix(vec3(0.58, 0.36, 0.16), vec3(0.94, 0.78, 0.48), broad + 0.04 * ripple);
	sand *= 0.74 + smoothstep(-0.2, 0.55, world_position.y) * 0.26;
	vec2 cell = abs(fract(world_position.xz * 0.8) - 0.5);
	float seam = smoothstep(0.45, 0.49, max(cell.x, cell.y));
	float fade = 1.0 - smoothstep(0.08, 0.5, length(fwidth(world_position.xz)));
	vec3 stone = vec3(0.48, 0.44, 0.38) * (0.89 + fine * 0.2 - seam * fade * 0.35);
	vec3 trail = mix(vec3(0.35, 0.20, 0.09), vec3(0.68, 0.49, 0.29), fine);
	float wet_bank = 1.0 - smoothstep(0.1, 1.6, world_position.y);
	base = mix(base, sand, min(paint.r * (1.0 + wet_bank), 1.0) * (1.0 - rock_mix * 0.55));
	base = mix(base, stone, paint.g);
	base = mix(base, trail, paint.b);
	// Broken, tilted beds of stone and small fissures across the exposed faces.
	float bed = world_position.y + dot(world_position.xz, vec2(0.06, -0.085)) + broad * 2.1 + fine * 0.7;
	float seam_distance = abs(fract(bed * 0.7 + grain * 0.08) - 0.5);
	float crevice = (1.0 - smoothstep(0.0, 0.085, seam_distance)) * close;
	float strata = value_noise(vec3(world_position.xz * 0.42, bed * 2.35));
	vec3 face = rock * (0.68 + 0.52 * strata + 0.65 * (fine - 0.5) + grain * 0.36 - crevice * 0.26);
	face *= mix(vec3(0.85,0.93,1.03), vec3(1.12,0.99,0.83), broad);
	base = mix(base, face, rock_mix * (1.0 - paint.r));

	if (wall > 0.5) {
		base = wall_albedo(world_position, wall_top);
	}

	// Submerged beds read murky: darker and slightly blue-green.
	float depth = max(-world_position.y, 0.0) * (1.0 - wall);
	base = mix(base, base * vec3(0.35, 0.46, 0.52), clamp(depth / 4.0, 0.0, 1.0));

	ALBEDO = base;
	if (brush.z > 0.0 && wall < 0.5) {
		float dist = distance(world_position.xz, brush.xy);
		float width = max(0.07, fwidth(dist));
		float rim = 1.0 - smoothstep(width * 0.5, width * 1.8, abs(dist - brush.z));
		EMISSION = vec3(0.36, 0.84, 1.0) * (rim + 0.08 * (1.0 - step(brush.z, dist)));
	}
	ROUGHNESS = 0.9;
	SPECULAR = 0.12;
}
