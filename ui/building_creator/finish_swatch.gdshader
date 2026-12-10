shader_type canvas_item;
render_mode unshaded;

// Procedural thumbnail of one wall finish for a Building Creator catalog tile.
// The catalog row supplies a colour, a pattern and the pattern's module size in
// metres; this draws that finish at one fixed real-world scale (`extent_m` across
// the swatch), so a brick course reads smaller than a concrete panel exactly as
// it will on the wall. Pattern indices match FinishSwatch.PATTERNS.

uniform int pattern = 0;
uniform vec4 field_color : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform vec4 trim_color : source_color = vec4(0.92, 0.92, 0.9, 1.0);
uniform float scale_m = 1.0;
uniform float metallic = 0.0;
uniform float roughness = 0.8;
uniform float extent_m = 1.0;
uniform vec2 rect_px = vec2(76.0, 36.0);
uniform float radius_px = 7.0;
uniform vec4 border_color : source_color = vec4(0.04, 0.13, 0.25, 0.16);

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// 1.0 inside a joint of half-width `half_w` around both edges of a cell of
// `size`; `local` runs 0..size across the cell.
float joint_mask(float local, float size, float half_w, float aa) {
	float d = min(local, size - local);
	return 1.0 - smoothstep(half_w - aa, half_w + aa, d);
}

void fragment() {
	float px_m = extent_m / max(rect_px.x, 1.0);
	float aa = px_m * 0.5;
	// Wall coordinates in metres, y up, centred so a module edge sits mid-swatch.
	vec2 p = vec2((UV.x - 0.5) * extent_m, (0.5 - UV.y) * extent_m * rect_px.y / max(rect_px.x, 1.0));
	float s = max(scale_m, 0.02);
	vec3 field = field_color.rgb;
	vec3 trim = trim_color.rgb;
	vec3 mortar = mix(trim, vec3(0.62), 0.25);
	vec3 col = field;

	if (pattern == 1) {
		// Fine troweled stucco: soft two-octave mottling.
		float n = mix(vnoise(p * 7.0), vnoise(p * 23.0), 0.45);
		col = field * (0.93 + 0.09 * n);
	} else if (pattern == 2) {
		// Coarse dashed render: heavier mottling and dark grit.
		col = field * (0.88 + 0.14 * vnoise(p * 16.0));
		float grit = step(0.82, hash(floor(p / max(px_m * 1.5, 0.0001))));
		col *= 1.0 - 0.08 * grit;
	} else if (pattern == 3) {
		// Lap siding: horizontal boards, a shadow line under each lap.
		float fy = fract(p.y / s);
		col = field * mix(0.72, 1.0, smoothstep(0.0, 0.16, fy)) * (0.95 + 0.07 * fy);
	} else if (pattern == 4) {
		// Board and batten: a raised batten over every board joint.
		float lx = mod(p.x, s);
		float batten = 1.0 - smoothstep(0.03 - aa, 0.03 + aa, min(lx, s - lx));
		float shadow = smoothstep(0.03, 0.034, lx) * (1.0 - smoothstep(0.034, 0.05, lx));
		col = field * (0.96 + 0.08 * vnoise(p * vec2(40.0, 3.0)));
		col *= 1.0 + 0.07 * batten;
		col *= 1.0 - 0.15 * shadow;
	} else if (pattern == 5) {
		// Running-bond brick: half-brick offset every other course.
		float course = s / 3.0;
		float row = floor(p.y / course);
		float bx = p.x + mod(row, 2.0) * 0.5 * s;
		float mw = max(0.005, px_m * 0.55);
		float j = max(joint_mask(mod(bx, s), s, mw, aa), joint_mask(mod(p.y, course), course, mw, aa));
		float tone = 0.84 + 0.26 * hash(vec2(floor(bx / s), row));
		col = mix(field * tone * (0.94 + 0.1 * vnoise(p * 60.0)), mortar, j);
	} else if (pattern == 6) {
		// Stack-bond concrete block: aligned joints, gritty face.
		float bh = s * 0.5;
		float mw = max(0.005, px_m * 0.55);
		float j = max(joint_mask(mod(p.x, s), s, mw, aa), joint_mask(mod(p.y, bh), bh, mw, aa));
		float tone = 0.95 + 0.1 * hash(floor(vec2(p.x / s, p.y / bh)));
		float grit = step(0.86, hash(floor(p / max(px_m * 1.5, 0.0001))));
		col = field * tone * (0.97 + 0.06 * vnoise(p * 40.0)) * (1.0 - 0.06 * grit);
		col = mix(col, mortar, j);
	} else if (pattern == 7) {
		// Vertical timber planks: per-plank tone, grain along the board.
		float cell = floor(p.x / s);
		float j = joint_mask(mod(p.x, s), s, max(0.003, px_m * 0.5), aa);
		float tone = 0.88 + 0.2 * hash(vec2(cell, 7.0));
		float g = vnoise(vec2(p.x * 55.0, p.y * 2.2 + cell * 3.1));
		col = mix(field * tone * (0.9 + 0.18 * g), field * 0.55, j);
	} else if (pattern == 8) {
		// Precast concrete panels: dark joints and tie holes near each corner.
		float lx = mod(p.x, s);
		float ly = mod(p.y, s);
		float j = max(joint_mask(lx, s, max(0.008, px_m * 0.6), aa), joint_mask(ly, s, max(0.008, px_m * 0.6), aa));
		col = field * (0.92 + 0.1 * vnoise(p * 5.0) + 0.04 * vnoise(p * 30.0));
		float inset = min(0.2, s * 0.2);
		vec2 c = vec2(min(lx, s - lx), min(ly, s - ly));
		float hole = 1.0 - smoothstep(0.018 - aa, 0.018 + aa, length(c - vec2(inset)));
		col = mix(col, field * 0.6, hole);
		col = mix(col, field * 0.62, j);
	} else if (pattern == 9) {
		// Corrugated metal: vertical ribs with a bright crest.
		float profile = sin(p.x / s * 6.2831853);
		col = field * (0.78 + 0.22 * (0.5 + 0.5 * profile));
		col += vec3(pow(max(profile, 0.0), 6.0) * 0.25);
	} else if (pattern == 10) {
		// Unitised curtain wall: reflective glass between trim-coloured mullions.
		float mw = 0.025;
		float lx = mod(p.x, s);
		float ly = mod(p.y, s);
		float j = max(joint_mask(lx, s, mw, aa), joint_mask(ly, s, mw, aa));
		float shx = smoothstep(mw, mw + 0.003, lx) * (1.0 - smoothstep(mw + 0.003, mw + 0.02, lx));
		float shy = smoothstep(mw, mw + 0.003, ly) * (1.0 - smoothstep(mw + 0.003, mw + 0.02, ly));
		col = mix(field * mix(1.12, 0.82, UV.y), trim, j);
		col *= 1.0 - 0.25 * max(shx, shy);
	} else {
		// Flat, or a pattern this swatch does not know.
		col = field * (0.97 + 0.04 * vnoise(p * 10.0));
	}

	// Sheen: glossy and metallic finishes catch a diagonal highlight.
	float band = exp(-pow((UV.x * 0.8 + (1.0 - UV.y) * 0.45 - 0.62) / 0.16, 2.0));
	float gloss = pow(1.0 - clamp(roughness, 0.0, 1.0), 2.0);
	col += mix(vec3(1.0), field, metallic) * band * (gloss * 0.28 + metallic * 0.1);
	col *= mix(1.04, 0.93, UV.y);

	// Rounded corners and a 1 px inner border, in control pixels.
	vec2 half_size = rect_px * 0.5;
	vec2 q = abs(UV * rect_px - half_size) - (half_size - vec2(radius_px));
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius_px;
	float alpha = clamp(0.5 - d, 0.0, 1.0);
	col = mix(col, border_color.rgb, clamp(d + 1.5, 0.0, 1.0) * border_color.a);

	COLOR = vec4(clamp(col, 0.0, 1.0), alpha * COLOR.a);
}
