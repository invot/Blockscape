shader_type spatial;
// Water (skills/02-terrain.md §5): depth-faded shallow/deep tint, a foam line at
// the shore, and cheap vertex ripples so the CPU never touches the 4k-vertex mesh.
// The 15 cm sink keeps a flat 0 m shoreline from z-fighting the water plane.
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform vec4 shallow_color : source_color = vec4(0.28, 0.73, 0.69, 0.64);
uniform vec4 deep_color : source_color = vec4(0.035, 0.37, 0.46, 0.94);
varying vec2 water_plan;
uniform float depth_scale = 2.0;
uniform float foam_width = 0.35;
uniform float ripple_amplitude = 0.03;
// Sits 15 cm below the nominal level. A flat 0 m district is coplanar with the
// water otherwise, and at 150-350 m the depth buffer only resolves 1-7 cm, which
// shows through as white foam dashes.
uniform float surface_offset = 0.15;
// Fragments this close to the opaque surface are depth noise, never water.
uniform float discard_depth = 0.02;

float linear_depth(float raw_depth, mat4 inverse_projection) {
	vec4 view = inverse_projection * vec4(vec3(raw_depth), 1.0);
	return -(view.z / view.w);
}

void vertex() {
	vec3 plan = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	water_plan = plan.xz;
	float ripple = sin(plan.x * 0.55 + TIME * 1.4) * cos(plan.z * 0.47 - TIME * 1.1);
	VERTEX.y += ripple * ripple_amplitude - surface_offset;
}

void fragment() {
	float scene_z = linear_depth(texture(depth_texture, SCREEN_UV).r, INV_PROJECTION_MATRIX);
	float fragment_z = -VERTEX.z;
	float depth_m = max(scene_z - fragment_z, 0.0);
	if (depth_m < discard_depth) {
		discard;
	}
	float t = clamp(depth_m / depth_scale, 0.0, 1.0);

	ALBEDO = mix(shallow_color.rgb, deep_color.rgb, t);
	float swell = sin(water_plan.x * 0.7 + water_plan.y * 0.32 + TIME * 0.8);
	float drift = sin(water_plan.x * 2.6 + 0.5 * TIME + 3.2 * swell);
	float wave = sin(water_plan.y * 5.0 + 2.0 * swell - TIME) + sin(dot(water_plan, vec2(1.7, 6.7)) + TIME + drift);
	float detail = 1.0 - smoothstep(0.2, 0.9, length(fwidth(water_plan)));
	ALBEDO += vec3(0.06, 0.12, 0.11) * smoothstep(1.64, 2.0, wave) * detail;
	ALBEDO *= 1.0 + 0.07 * swell + 0.035 * drift * detail;
	EMISSION = vec3(0.0, 0.044, 0.047) * (1.0 + 0.25 * swell);
	float foam = 1.0 - smoothstep(0.0, foam_width, depth_m);
	ALBEDO = mix(ALBEDO, vec3(0.95), foam * 0.6);
	ALPHA = mix(shallow_color.a, deep_color.a, t);
	ROUGHNESS = mix(0.05, 0.25, t);
	SPECULAR = 0.6;
}
