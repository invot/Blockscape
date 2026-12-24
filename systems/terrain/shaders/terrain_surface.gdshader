shader_type spatial;
// Terrain surface (skills/02-terrain.md §6). The four "textures" are procedural
// value noise until assets/textures arrives: same world-space tiling, same splat
// weights (vertex COLOR, with the grass/pavement pair mirrored to UV2), same
// slope weighting and the same matte roughness the SSAO and shadows need.
render_mode cull_back, depth_draw_opaque, specular_schlick_ggx;

#include "res://systems/terrain/shaders/ground_tint.gdshaderinc"
#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"

uniform vec3 pavement_color : source_color = vec3(0.451, 0.451, 0.427);
uniform vec3 dirt_color : source_color = vec3(0.376, 0.302, 0.216);
uniform vec3 rock_color : source_color = vec3(0.424, 0.412, 0.392);
uniform vec3 topsoil_color : source_color = vec3(0.235, 0.173, 0.118);
uniform vec3 subsoil_color : source_color = vec3(0.482, 0.373, 0.255);
uniform vec3 bedrock_color : source_color = vec3(0.333, 0.322, 0.306);
uniform float rock_slope = 0.78;
uniform float dirt_slope = 0.94;
uniform sampler2D cover_map : filter_linear, repeat_disable;
uniform float map_width = 400.0;
uniform vec3 brush = vec3(0.0);
// How much a gust lightens the grass: near, as in ground_cover.gdshader and the builder's
// lawn, and more from high up, where no blade is left to show it. BM10.2; it was 0.06 at any
// height, so gust_afar = 0.0 is the look before.
uniform float gust_near = 0.06;
uniform float gust_afar = 0.10;
// The mean of wind_gust(): what is added from high up comes and goes around it, so that the
// land as a whole is no brighter than it was.
const float GUST_MEAN = 0.41;

// Paths of earth and gravel are part of the ground (BM5.2). Textures and edge numbers come
// from lane A's path_finishes.gd; TerrainCanvas hands them over.
uniform sampler2D path_edge : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D earth_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D earth_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// Repeats per metre: edge noise, earth, gravel.
uniform vec3 path_scale = vec3(0.5, 0.5, 0.67);
// How far the edge wanders, how far it fades inwards and outwards, metres.
uniform vec3 earth_edge = vec3(0.30, 0.16, 0.20);
uniform vec3 gravel_edge = vec3(0.36, 0.20, 0.14);
// PathRelief.EDGE_REACH.
const float EDGE_REACH = 0.5;

varying vec3 world_position;
// 1 on the district rim walls and seam skirts (horizontal vertex normals), 0 on
// the ground. Surface normals cannot get there: their y is 2 x quad spacing.
varying float wall;
// Height of the ground directly above a wall fragment (TerrainMeshBuilder UV.y).
varying float wall_top;
// Metres inside the edge of an earth (x) and a gravel (y) path plus EDGE_REACH; z is 1 where
// the edge is cut clean. All zero away from paths, and on chunks without any.
varying vec3 path;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wall = abs(NORMAL.y) < 0.01 ? 1.0 : 0.0;
	wall_top = UV.y;
	path = CUSTOM0.xyz;
}

// 0..1: how much of this spot a path covers. `lumps` 0..1 moves the edge.
float path_cover(float reach, vec3 edge, float lumps, float clean) {
	float inside = reach - EDGE_REACH;
	float ragged = smoothstep(-edge.z, edge.y, inside + (lumps - 0.5) * edge.x);
	return mix(ragged, smoothstep(-0.03, 0.03, inside + (lumps - 0.5) * 0.04), clean);
}

// Cut face of the slab: a grass lip, a dark topsoil band that follows the ground
// line, wavy sandy strata below and bedrock toward the flat base.
vec3 wall_albedo(vec3 p, float top) {
	float wobble = ground_fbm(vec3(p.x + p.z, p.y * 0.2, 0.0) * 0.35) - 0.5;
	float depth = top - p.y;
	float strata_y = p.y + wobble * 1.4;
	float bands = ground_fbm(vec3(0.0, strata_y * 1.6, (p.x + p.z) * 0.02));
	vec3 earth = subsoil_color * (0.78 + 0.42 * bands);
	float rock = smoothstep(-5.0, -8.5, strata_y);
	vec3 deep = bedrock_color * (0.80 + 0.35 * ground_fbm(p * 0.6));
	vec3 col = mix(earth, deep, rock);
	float soil = 1.0 - smoothstep(0.7, 1.3, depth + wobble * 0.6);
	col = mix(col, topsoil_color * (0.85 + 0.3 * ground_fbm(p * 1.3)), soil);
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

	float broad = ground_fbm(world_position * 0.09);
	float fine = ground_fbm(world_position * 0.55);
	float close = 1.0 - smoothstep(0.10, 0.65, length(fwidth(world_position)));
	float grain = (ground_noise(world_position * 4.5) - 0.5) * close;
	vec3 grass = meadow_tint_from(world_position, broad, fine) * (1.0 + 0.19 * grain);
	// From district height the painted plants are smaller than a pixel. Their colour stays:
	// blossoms over a flower meadow, shade under trees. Alpha packs mix * 32 + density.
	ivec2 texel = ivec2(clamp(round((world_position.xz / map_width + 0.5) * (vec2(textureSize(cover_map, 0)) - 1.0)), vec2(0.0), vec2(textureSize(cover_map, 0)) - 1.0));
	int code = int(texelFetch(cover_map, texel, 0).a * 255.0 + 0.5);
	float planted = float(code % 32) / 31.0;
	float afar = smoothstep(90.0, 230.0, length(VERTEX));
	if (code / 32 == 4 || code / 32 == 6) {
		float blossom = smoothstep(0.52, 0.72, ground_noise(world_position * vec3(0.9, 0.0, 0.9)));
		vec3 petals = mix(vec3(0.72, 0.42, 0.06), vec3(0.56, 0.12, 0.08), step(0.5, ground_noise(world_position * vec3(0.35, 0.0, 0.35) + 5.0)));
		grass = mix(grass, petals, 0.42 * planted * afar * blossom);
	} else if (code / 32 == 1 || code / 32 == 2) {
		grass *= 1.0 - 0.22 * planted * afar;
	}
	// A gust brushes the grass lighter. This is what carries the wind to district height.
	float gust = wind_sheen(world_position.xz);
	float calm = GUST_MEAN * wind_flow.z * wind_flow.w;
	grass *= 1.0 + gust_near * gust + gust_afar * smoothstep(30.0, 150.0, length(VERTEX)) * (gust - calm);
	vec3 pavement = pavement_color * (0.90 + 0.18 * broad);
	vec3 dirt = dirt_color * (0.82 + 0.34 * ground_fbm(world_position * 0.35));
	vec3 rock = rock_color * (0.80 + 0.40 * ground_fbm(world_position * 0.5));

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
	float earth_cover = 0.0;
	float gravel_cover = 0.0;
	vec3 path_bump = vec3(0.5, 0.5, 1.0);
	if (path.x + path.y > 0.0) {
		vec2 at = world_position.xz;
		vec2 dx = dFdx(at);
		vec2 dy = dFdy(at);
		vec2 lumps = textureGrad(path_edge, at * path_scale.x, dx * path_scale.x, dy * path_scale.x).rg;
		vec3 earth = textureGrad(earth_albedo, at * path_scale.y, dx * path_scale.y, dy * path_scale.y).rgb;
		vec3 stones = textureGrad(gravel_albedo, at * path_scale.z, dx * path_scale.z, dy * path_scale.z).rgb;
		// The line itself wanders a little too. Everything stays within EDGE_REACH.
		float wander = (ground_noise(vec3(at * 0.7, 9.0)) - 0.5) * 0.16;
		float soft = 1.0 - path.z;
		earth_cover = path_cover(max(path.x + wander * soft, 0.0), earth_edge, lumps.x, path.z);
		gravel_cover = path_cover(max(path.y + wander, 0.0), gravel_edge, lumps.x, 0.0);
		// Trodden, thinner grass beside worn earth.
		float trodden = smoothstep(0.08, 0.5, path.x) * soft;
		base = mix(base, mix(base * vec3(1.12, 0.94, 0.72), earth, 0.25), 0.75 * trodden);
		// Toward the edge the finer grains let go first, so no line shows where a path ends.
		earth_cover = smoothstep(0.0, 0.75, earth_cover - (1.0 - earth_cover) * lumps.y * 0.7);
		gravel_cover = smoothstep(0.0, 0.6, gravel_cover - (1.0 - gravel_cover) * lumps.y * 0.9);
		// Feet pack the middle: smoother and a little lighter than the crumbly side.
		earth *= mix(0.86, 1.08, smoothstep(0.0, 0.45, path.x - EDGE_REACH)) * (0.92 + 0.16 * broad);
		base = mix(base, earth, earth_cover);
		base = mix(base, stones * (0.92 + 0.16 * broad), gravel_cover);
		path_bump = mix(path_bump, textureGrad(earth_normal, at * path_scale.y, dx * path_scale.y, dy * path_scale.y).rgb, earth_cover);
		path_bump = mix(path_bump, textureGrad(gravel_normal, at * path_scale.z, dx * path_scale.z, dy * path_scale.z).rgb, gravel_cover);
	}
	// Broken, tilted beds of stone and small fissures across the exposed faces.
	float bed = world_position.y + dot(world_position.xz, vec2(0.06, -0.085)) + broad * 2.1 + fine * 0.7;
	float seam_distance = abs(fract(bed * 0.7 + grain * 0.08) - 0.5);
	float crevice = (1.0 - smoothstep(0.0, 0.085, seam_distance)) * close;
	float strata = ground_noise(vec3(world_position.xz * 0.42, bed * 2.35));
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
	if (earth_cover + gravel_cover > 0.0 && wall < 0.5) {
		NORMAL_MAP = path_bump;
	}
	ROUGHNESS = 0.9;
	SPECULAR = 0.12;
}
