shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Mesh local -Z points down the lane. The front and rear lenses share
// a material, with state supplied per vehicle to keep the fleet instanced.
instance uniform float lamp_power : instance_index(0) = 0.0;
instance uniform float braking : instance_index(1) = 0.0;
varying float rear;

void vertex() {
	rear = step(0.0, VERTEX.z);
}

void fragment() {
	vec3 lens = mix(vec3(1.0, 0.90, 0.69), vec3(1.0, 0.015, 0.006), rear);
	ALBEDO = lens * mix(0.54, 0.34, rear);
	EMISSION = lens * (lamp_power * mix(4.2, 1.5, rear) + braking * 5.0 * rear);
	ROUGHNESS = 0.32;
}
