shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Asphalt and all the paint on it, in one opaque pass: no paint geometry lies over the road, so
// nothing flickers and nothing is drawn twice. UV2.x is the normalised lateral position across
// the cross-section, UV2.y the arc length in metres (RoadMeshBuilder writes both).
//
// Solid lines are the lateral intervals of RoadProfile.get_marking_bands(), dashes stand on
// RoadProfile.get_divider_offsets(). Where UV.x < -0.5 the strip beside a parking lane carries
// complete bays: UV.y is the distance along their row and a short mark stands between two bays.
//
// The surface grain is sampled in world XZ, not UV: segments and junction slabs then
// read the same texel at the same place, so there is no seam where a road meets its
// apron. Crosswalks are per instance (RoadRoot sets them on a segment that ends at a
// junction): a zebra band between cross_*_from_m and cross_*_to_m of arc length.

uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float asphalt_tile_m = 4.0;
uniform vec3 asphalt_color : source_color = vec3(0.66, 0.645, 0.62);
uniform float normal_depth = 0.32;
// Worn paint of dashes and crosswalks, and the fuller paint of solid lines and bay marks.
uniform vec3 line_color : source_color = vec3(0.820, 0.820, 0.790);
uniform vec3 solid_color : source_color = vec3(0.860, 0.860, 0.820);
uniform float road_width = 12.0;
// Lateral metres. Zero width leaves junctions and shared alleys unmarked.
uniform vec2 travel_edges;
uniform vec2 asphalt_edges;
uniform float lane_width_m = 0.0;
uniform int back_lanes = 0;
uniform float dash_period_m = 6.0;
uniform float dash_fill = 0.55;
uniform float line_half_m = 0.07;
uniform int divider_count = 0;
uniform float divider_m[8];
uniform int solid_count = 0;
uniform vec2 solid_m[6];
uniform float bay_length_m = 6.2;
uniform float bay_mark_m = 0.95;
uniform float zebra_period_m = 1.0;
uniform float zebra_fill = 0.5;
uniform float zebra_edge_m = 0.35;
// Bare road between the apron edge and the first stripe (the band's junction-side end).
uniform float zebra_gap_m = 0.6;
// Added lanes (CR-212). `lane_edits` is 1 only on a lane-edited segment's material;
// CUSTOM0 is then (widen_right, widen_left, added_right, added_left) in metres at
// each mesh vertex. `zebra_width` keeps crossings at the street's own width.
uniform int lane_edits = 0;
uniform float zebra_width = 0.0;
uniform int edge_solid_left = -1;
uniform int edge_solid_right = -1;

instance uniform float cross_start_from_m = -1.0;
instance uniform float cross_start_to_m = -1.0;
instance uniform float cross_end_from_m = -1.0;
instance uniform float cross_end_to_m = -1.0;

varying vec3 v_world;
varying float v_up;
varying vec4 v_lane;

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

// How much of a pixel `size` metres wide around `at` a stripe covers. A thin line far away gets
// fainter instead of breaking up.
float covered(float at, float from_m, float to_m, float size) {
	return clamp((min(to_m, at + size * 0.5) - max(from_m, at - size * 0.5)) / size, 0.0, 1.0);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_up = abs(NORMAL.y);
	v_lane = CUSTOM0;
	// World-aligned tangent frame for the XZ-projected normal map (same as Godot's
	// triplanar top face). Curb risers fall back to their geometric normal.
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, -1.0);
}

void fragment() {
	float lateral = (UV2.x - 0.5) * road_width;
	float along = UV2.y;
	float widen_r = 0.0;
	float widen_l = 0.0;
	float lane_r = 0.0;
	float lane_l = 0.0;
	if (lane_edits != 0) {
		widen_r = v_lane.x;
		widen_l = v_lane.y;
		lane_r = v_lane.z;
		lane_l = v_lane.w;
	}
	float edge_lo = asphalt_edges.x - widen_l;
	float edge_hi = asphalt_edges.y + widen_r;

	vec2 tex_uv = v_world.xz / asphalt_tile_m;
	if (v_up < 0.5) {
		tex_uv = vec2(v_world.x + v_world.z, v_world.y) / asphalt_tile_m;
	}
	vec3 grain = texture(asphalt_albedo, tex_uv).rgb;
	// Soften the high-contrast aggregate but retain the broader patches.
	grain = mix(grain, texture(asphalt_albedo, tex_uv, 2.0).rgb, 0.56);
	// Large soft blotches so a long straight never shows the 4 m repeat.
	float blotch = value_noise(v_world.xz * 0.07) * 0.6 + value_noise(v_world.xz * 0.23) * 0.4;
	vec3 base = grain * asphalt_color * (0.88 + 0.22 * blotch);
	float footprint = max(fwidth(lateral), 0.001);
	float footprint_along = max(fwidth(UV.y), 0.001);
	if (lane_width_m > 0.0 && v_up > 0.5) {
		float left = lateral - travel_edges.x;
		float right = travel_edges.y - lateral;
		float inset = min(left, right);
		if (lane_edits != 0) {
			inset = min(lateral - (travel_edges.x - lane_l), (travel_edges.y + lane_r) - lateral);
		}
		float travel = smoothstep(-footprint, footprint, inset);
		// Twin wheel paths make the width of each lane legible without
		// introducing a painted centreline on residential streets.
		float across = left < float(back_lanes) * lane_width_m ? left : right;
		float track = abs(mod(across, lane_width_m) - lane_width_m * 0.5);
		float wear = 1.0 - smoothstep(0.04, 0.54, abs(track - 0.75));
		if (lane_edits != 0) {
			// The added strip grows outward from the existing travel edge; its own
			// wheel paths sit in the lane, while the existing lanes keep theirs.
			if (lane_r > 0.05) {
				float in_r = step(travel_edges.y - 0.01, lateral) * step(lateral, travel_edges.y + lane_r + 0.01);
				float across_r = (travel_edges.y + lane_r) - lateral;
				float track_r = abs(mod(across_r, lane_width_m) - lane_width_m * 0.5);
				float wear_r = 1.0 - smoothstep(0.04, 0.54, abs(track_r - 0.75));
				wear = mix(wear, max(wear, wear_r), in_r);
			}
			if (lane_l > 0.05) {
				float in_l = step(travel_edges.x - lane_l - 0.01, lateral) * step(lateral, travel_edges.x + 0.01);
				float across_l = lateral - (travel_edges.x - lane_l);
				float track_l = abs(mod(across_l, lane_width_m) - lane_width_m * 0.5);
				float wear_l = 1.0 - smoothstep(0.04, 0.54, abs(track_l - 0.75));
				wear = mix(wear, max(wear, wear_l), in_l);
			}
		}
		float curb = min(lateral - edge_lo, edge_hi - lateral);
		float gutter = 1.0 - smoothstep(0.10, 0.44, curb);
		base *= mix(vec3(0.69, 0.72, 0.76), vec3(1.12 - wear * 0.19), travel);
		base *= 1.0 - 0.26 * gutter;
	}

	float paint = 0.0;
	for (int i = 0; i < 8; i++) {
		if (i >= divider_count) {
			break;
		}
		float coverage = covered(lateral, divider_m[i] - line_half_m, divider_m[i] + line_half_m, footprint);
		paint = max(paint, coverage * step(fract(along / dash_period_m), dash_fill));
	}
	float solid = 0.0;
	for (int i = 0; i < 6; i++) {
		if (i >= solid_count) {
			break;
		}
		if (lane_edits != 0 && ((i == edge_solid_right && lane_r > 0.02) || (i == edge_solid_left && lane_l > 0.02))) {
			continue;
		}
		solid = max(solid, covered(lateral, solid_m[i].x, solid_m[i].y, footprint));
	}
	if (lane_edits != 0) {
		// A broken divider between the old lane and the added one, and the solid edge
		// line that follows the moved kerb.
		float dash = step(fract(along / dash_period_m), dash_fill);
		if (lane_r > 0.35) {
			paint = max(paint, covered(lateral, travel_edges.y - 0.06, travel_edges.y + 0.06, footprint) * dash);
		}
		if (lane_l > 0.35) {
			paint = max(paint, covered(lateral, travel_edges.x - 0.06, travel_edges.x + 0.06, footprint) * dash);
		}
		if (lane_r > 0.02) {
			solid = max(solid, covered(lateral, edge_hi - 0.22, edge_hi - 0.10, footprint));
		}
		if (lane_l > 0.02) {
			solid = max(solid, covered(lateral, edge_lo + 0.10, edge_lo + 0.22, footprint));
		}
	}
	if (UV.x < -0.5) {
		float beside = max(travel_edges.x - lateral, lateral - travel_edges.y);
		float row = mod(UV.y + bay_length_m * 0.5, bay_length_m) - bay_length_m * 0.5;
		solid = max(solid, covered(row, -0.06, 0.06, footprint_along) * covered(beside, 0.0, bay_mark_m, footprint));
	}

	// A band is junction-side at its `from` end for a segment's start and at its `to` end for its end.
	float in_start = in_band(along, cross_start_from_m, cross_start_to_m);
	float in_end = in_band(along, cross_end_from_m, cross_end_to_m);
	float cross = max(
		in_start * step(cross_start_from_m + zebra_gap_m, along),
		in_end * step(along, cross_end_to_m - zebra_gap_m)
	);
	if (max(in_start, in_end) > 0.0) {
		// Inside the band the lines and dashes stop, whether or not this texel is striped.
		paint = 0.0;
		solid = 0.0;
	}
	if (cross > 0.0) {
		float half_w = (zebra_width > 0.0 ? zebra_width : road_width) * 0.5 - zebra_edge_m;
		float inside = step(abs(lateral), half_w);
		float stripe = step(fract((lateral + half_w) / zebra_period_m), zebra_fill);
		// A crosswalk replaces the lane dashes it crosses.
		paint = inside * stripe;
	}
	solid *= step(0.5, v_up);
	// Worn paint: let the grain show through a little.
	float wear = 0.82 + 0.18 * hash21(floor(v_world.xz * 9.0));
	paint *= wear;

	ALBEDO = mix(mix(base, line_color, paint), solid_color, solid);
	float cover = max(paint, solid);
	ROUGHNESS = mix(0.92, 0.62, cover);
	SPECULAR = 0.35;
	NORMAL_MAP = texture(asphalt_normal, tex_uv).rgb;
	NORMAL_MAP_DEPTH = normal_depth * v_up * (1.0 - paint * 0.7) * (1.0 - solid);
}
