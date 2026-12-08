shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Asphalt with lane markings derived from UV2, not from per-lane geometry.
// UV2.x is the normalised lateral position across the cross-section, UV2.y is the
// arc length in metres (RoadMeshBuilder writes both). divider_m[] holds the lateral
// metre offset of every same-direction lane boundary; a dash is painted where the
// fragment is within line_half_m of one and inside the alternating dash window.
//
// The surface grain is sampled in world XZ, not UV: segments and junction slabs then
// read the same texel at the same place, so there is no seam where a road meets its
// apron. Crosswalks are per instance (RoadRoot sets them on a segment that ends at a
// junction): a zebra band between cross_*_from_m and cross_*_to_m of arc length.

uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float asphalt_tile_m = 4.0;
uniform vec3 asphalt_color : source_color = vec3(0.66, 0.645, 0.62);
uniform float normal_depth = 0.6;
uniform vec3 line_color : source_color = vec3(0.820, 0.820, 0.790);
uniform float road_width = 12.0;
uniform float dash_period_m = 6.0;
uniform float dash_fill = 0.55;
uniform float line_half_m = 0.07;
uniform int divider_count = 0;
uniform float divider_m[8];
uniform float zebra_period_m = 1.0;
uniform float zebra_fill = 0.5;
uniform float zebra_edge_m = 0.35;
// Bare road between the apron edge and the first stripe (the band's junction-side end).
uniform float zebra_gap_m = 0.6;

instance uniform float cross_start_from_m = -1.0;
instance uniform float cross_start_to_m = -1.0;
instance uniform float cross_end_from_m = -1.0;
instance uniform float cross_end_to_m = -1.0;

varying vec3 v_world;
varying float v_up;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float in_band(float along, float from_m, float to_m) {
	if (from_m < 0.0 || to_m <= from_m) {
		return 0.0;
	}
	return step(from_m, along) * step(along, to_m);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_up = abs(NORMAL.y);
	// World-aligned tangent frame for the XZ-projected normal map (same as Godot's
	// triplanar top face). Curb risers fall back to their geometric normal.
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, -1.0);
}

void fragment() {
	float lateral = (UV2.x - 0.5) * road_width;
	float along = UV2.y;

	vec2 tex_uv = v_world.xz / asphalt_tile_m;
	if (v_up < 0.5) {
		tex_uv = vec2(v_world.x + v_world.z, v_world.y) / asphalt_tile_m;
	}
	vec3 grain = texture(asphalt_albedo, tex_uv).rgb;
	// Large soft blotches so a long straight never shows the 4 m repeat.
	float blotch = value_noise(v_world.xz * 0.07) * 0.6 + value_noise(v_world.xz * 0.23) * 0.4;
	vec3 base = grain * asphalt_color * (0.88 + 0.22 * blotch);

	float paint = 0.0;
	for (int i = 0; i < 8; i++) {
		if (i >= divider_count) {
			break;
		}
		if (abs(lateral - divider_m[i]) < line_half_m) {
			float phase = fract(along / dash_period_m);
			paint = max(paint, step(phase, dash_fill));
		}
	}

	// A band is junction-side at its `from` end for a segment's start and at its `to` end for its end.
	float in_start = in_band(along, cross_start_from_m, cross_start_to_m);
	float in_end = in_band(along, cross_end_from_m, cross_end_to_m);
	float cross = max(
		in_start * step(cross_start_from_m + zebra_gap_m, along),
		in_end * step(along, cross_end_to_m - zebra_gap_m)
	);
	if (max(in_start, in_end) > 0.0) {
		// Inside the band the lane dashes stop, whether or not this texel is striped.
		paint = 0.0;
	}
	if (cross > 0.0) {
		float half_w = road_width * 0.5 - zebra_edge_m;
		float inside = step(abs(lateral), half_w);
		float stripe = step(fract((lateral + half_w) / zebra_period_m), zebra_fill);
		// A crosswalk replaces the lane dashes it crosses.
		paint = inside * stripe;
	}
	// Worn paint: let the grain show through a little.
	float wear = 0.82 + 0.18 * hash21(floor(v_world.xz * 9.0));
	paint *= wear;

	ALBEDO = mix(base, line_color, paint);
	ROUGHNESS = mix(0.92, 0.62, paint);
	SPECULAR = 0.35;
	NORMAL_MAP = texture(asphalt_normal, tex_uv).rgb;
	NORMAL_MAP_DEPTH = normal_depth * v_up * (1.0 - paint * 0.7);
}
