shader_type spatial;
// Water (skills/02-terrain.md §5): depth-faded shallow/deep tint, a foam line at
// the shore, and cheap vertex ripples so the CPU never touches the 4k-vertex mesh.
// The 15 cm sink keeps a flat 0 m shoreline from z-fighting the water plane.
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform vec4 shallow_color : source_color = vec4(0.16, 0.48, 0.52, 0.55);
uniform vec4 deep_color : source_color = vec4(0.04, 0.13, 0.22, 0.92);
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
	float foam = 1.0 - smoothstep(0.0, foam_width, depth_m);
	ALBEDO = mix(ALBEDO, vec3(0.95), foam * 0.6);
	ALPHA = mix(shallow_color.a, deep_color.a, t);
	ROUGHNESS = mix(0.05, 0.25, t);
	SPECULAR = 0.6;
}
