shader_type spatial;
render_mode unshaded, fog_disabled;

uniform float water_level;
uniform float interval = 1.0;
uniform bool grade_enabled;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Approximate screen-space distance from a level set. Exclude level plateaus.
float line_weight(float distance_m, float pixel_m, float radius) {
	return (1.0 - smoothstep(radius - 0.5, radius + 0.5, distance_m / max(pixel_m, 0.000001)))
		* smoothstep(0.000001, 0.00001, pixel_m);
}

void fragment() {
	float h = world.y;
	float pixel = length(vec2(dFdx(h), dFdy(h)));
	vec3 face = cross(dFdx(world), dFdy(world));
	float slope = length(face.xz) / max(abs(face.y), 0.0000001);
	float rise = h - water_level;
	float band = floor(rise * 0.5) * 0.12;
	vec3 ground = mix(vec3(0.59, 0.66, 0.51), vec3(0.30, 0.43, 0.33), clamp(band, 0.0, 1.0));
	if (grade_enabled) {
		vec3 heat = mix(vec3(0.92, 0.68, 0.27), vec3(0.79, 0.26, 0.13), smoothstep(0.07, 0.18, slope));
		ground = mix(ground, heat, 0.82 * smoothstep(0.025, 0.09, slope));
	}
	float major = interval * 5.0;
	float fine = abs(fract(h / interval + 0.5) - 0.5) * interval;
	float bold = abs(fract(h / major + 0.5) - 0.5) * major;
	float minor_ink = line_weight(fine, pixel, 0.52) * (1.0 - smoothstep(0.14, 0.28, pixel / interval));
	float ink = max(0.32 * minor_ink, 0.64 * line_weight(bold, pixel, 0.95));
	ground = mix(ground, vec3(0.075, 0.14, 0.12), ink);
	vec3 water = mix(vec3(0.20, 0.49, 0.59), vec3(0.09, 0.29, 0.43), smoothstep(0.0, 5.0, -rise));
	ALBEDO = mix(rise < 0.0 ? water : ground, vec3(0.035, 0.20, 0.29), line_weight(abs(rise), pixel, 1.2));
}
