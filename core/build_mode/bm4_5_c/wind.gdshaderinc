// Shared wind (CR-098). Include it, then bind the material once:
//   ServiceLocator.get_service(&"environment").bind(material)
// An unbound material keeps the defaults below and stands still.
// EnvironmentService.gust_at() is the CPU copy of wind_gust(); change both together.

// Written by EnvironmentService. Never set these by hand.
uniform vec4 wind_phase = vec4(0.0);             // gust 1, gust 2, sway, flutter; radians, wrapped
uniform vec4 wind_flow = vec4(0.93, 0.37, 0.0, 0.0); // direction x and z, strength, motion
uniform vec2 wind_detail = vec2(0.0, 90.0);      // leaf flutter, distance where motion ends

// Yours, per material.
uniform int wind_beat : hint_range(1, 4) = 2;    // sway speed: 1 trees, 2 shrubs and tall grass, 3 short grass

// 0 to 1. The same pattern everywhere in the world, moving downwind.
float wind_gust(vec2 plan) {
	float along = dot(plan, wind_flow.xy);
	float across = dot(plan, vec2(-wind_flow.y, wind_flow.x));
	float a = 0.5 + 0.5 * sin(along * 0.1366 + 1.7 * sin(across * 0.043) - wind_phase.x);
	float b = 0.5 + 0.5 * sin(along * 0.3307 + 1.3 * sin(across * 0.091 + 2.0) - wind_phase.y);
	return a * (0.65 + 0.35 * b);
}

// Extra brightness of a grass surface under a gust, 0 to 1. Multiply by a few percent.
// It is what makes a gust readable from district height.
float wind_sheen(vec2 plan) {
	return wind_gust(plan) * wind_flow.z * wind_flow.w;
}

// In vertex():
//   VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
// weights (CUSTOM0): metres of stem lean, branch sway and leaf flutter in a full gust at
// strength 1, for the unscaled plant, then a phase 0 to 1. Weight 0 never moves, so roots stay put.
vec3 wind_vertex(vec3 vertex, mat4 model, vec4 weights, vec3 eye) {
	vec3 root = model[3].xyz;
	float near = 1.0 - smoothstep(0.7 * wind_detail.y, wind_detail.y, distance(root, eye));
	float motion = wind_flow.w * near;
	float gust = wind_gust(root.xz);
	float own = 6.2832 * fract(sin(dot(root.xz, vec2(12.99, 78.23))) * 437.58);
	float turn = 6.2832 * weights.w;

	// The steady lean takes over what the motion gives up, so calming never straightens a plant.
	float still = 0.3 + 0.35 * (1.0 - motion);
	float sway = sin(float(wind_beat) * wind_phase.z + own);
	float stem = still + motion * (0.7 * gust + 0.16 * (0.4 + gust) * sway);
	float branch = motion * (0.35 + 0.65 * gust) * sin(float(wind_beat) * wind_phase.z + own + turn);
	float leaf = motion * wind_detail.x * (0.3 + 0.7 * gust)
			* sin(wind_phase.w + turn + own + dot(vertex, vec3(5.1, 3.7, 4.3)));

	vec3 downwind = vec3(wind_flow.x, 0.0, wind_flow.y);
	vec3 bend = downwind * (weights.x * stem * wind_flow.z);
	bend.y -= 0.5 * dot(bend, bend) / max(vertex.y, 0.05); // a bent stem keeps its length
	bend += vec3(downwind.z, 0.35, -downwind.x) * (weights.y * branch * wind_flow.z);
	bend += vec3(0.6, 0.5, -0.6) * (weights.z * leaf * wind_flow.z);

	// World direction to mesh space. The movement scales with the plant.
	mat3 turned = mat3(normalize(model[0].xyz), normalize(model[1].xyz), normalize(model[2].xyz));
	return vertex + transpose(turned) * bend;
}
