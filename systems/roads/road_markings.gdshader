shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Solid paint (centre and edge lines). UV2.y is arc length in metres, as on the
// asphalt; the paint is cut where the asphalt shader draws a crosswalk, using the
// same per-instance bands RoadRoot sets on the segment.

uniform vec3 line_color : source_color = vec3(0.860, 0.860, 0.820);

instance uniform float cross_start_from_m = -1.0;
instance uniform float cross_start_to_m = -1.0;
instance uniform float cross_end_from_m = -1.0;
instance uniform float cross_end_to_m = -1.0;

bool in_band(float along, float from_m, float to_m) {
	return from_m >= 0.0 && to_m > from_m && along >= from_m && along <= to_m;
}

void fragment() {
	float along = UV2.y;
	if (in_band(along, cross_start_from_m, cross_start_to_m) || in_band(along, cross_end_from_m, cross_end_to_m)) {
		discard;
	}
	ALBEDO = line_color;
	ROUGHNESS = 0.6;
	SPECULAR = 0.35;
}
