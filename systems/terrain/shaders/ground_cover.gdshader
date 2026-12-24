shader_type spatial;
// Small plants on the ground (BM4.1, GroundCover.gd). One material for every species:
// COLOR.rgb is the mesh's own colour (linear), COLOR.a says how much of it gives way to the
// colour of the ground below. CUSTOM0 holds BM4.5's wind weights, in metres.
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

#include "res://systems/terrain/shaders/ground_tint.gdshaderinc"
#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"

// Everything is drawn up to x and nothing beyond y, metres.
uniform vec2 fade_range = vec2(12.0, 90.0);
// Share of the plants drawn where they are densest.
uniform float density = 1.0;
// Set while a new tile grows in, so that it never pops.
instance uniform float grown = 1.0;

varying flat vec3 ground;
// The own colour of the triangle's first corner. Interpolated colours run away on the tiny
// triangles of a distant flower, where the pixel centre lies far outside the triangle.
varying flat vec4 own;
varying flat vec2 mood; // brightness, dryness

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float away = distance(root, eye);
	// INSTANCE_CUSTOM: rank, brightness, dryness, unused. A plant is drawn while its rank is
	// below the share kept at this distance; around that point it shrinks into the ground.
	// GroundCover.kept() is the CPU copy.
	float kept = density * pow(clamp((fade_range.y - away) / (fade_range.y - fade_range.x), 0.0, 1.0), 1.6);
	float shown = smoothstep(0.0, 0.10, kept * 1.10 - INSTANCE_CUSTOM.x) * grown;
	VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, eye);
	// Those that stay grow wider as the others leave, so the lawn keeps its cover.
	VERTEX.xz *= 1.0 + 0.9 * smoothstep(0.0, 1.0, away / fade_range.y);
	VERTEX *= shown;
	own = COLOR;
	// The gust that lightens the soil lightens the blades: no edge where the cover ends.
	ground = meadow_tint(root) * (1.0 + 0.06 * wind_sheen(root.xz));
	mood = vec2(0.86 + 0.28 * INSTANCE_CUSTOM.y, INSTANCE_CUSTOM.z);
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.72));
}

void fragment() {
	// The own colour of a grass blade is a brightness: dark at the root, light at the tip.
	vec3 grass = ground * clamp(COLOR.rgb, 0.5, 1.4) * mood.x;
	grass = mix(grass, vec3(dot(grass, vec3(0.45, 0.5, 0.05))) * vec3(1.42, 1.16, 0.62), mood.y * 0.75);
	ALBEDO = mix(own.rgb * mood.x, grass, own.a);
	// Both sides of a blade face the sky.
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	SPECULAR = 0.0; // no sky in the blades
	ROUGHNESS = 0.05; // only the light wrap reads it; more would darken the blades against the soil
}
