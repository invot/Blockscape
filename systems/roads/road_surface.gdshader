shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// All paint is composited in this opaque pass. UV2 is lateral fraction and
// arc metres. UV.x < 0 is generated only for complete, unblocked bays.
uniform sampler2D asphalt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lanes : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D parking : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dash : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D yellow : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crossing : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float road_width = 0.0;
uniform vec2 travel;
uniform vec2 median;
uniform vec2 curbs;
uniform float repeat_m = 17.0;
uniform float parking_period = 12.0;
uniform int divider_count = 0;
uniform float divider_m[8];
uniform bool painted_median = false;
uniform bool center_pair = false;

instance uniform float cross_start_from_m = -1.0;
instance uniform float cross_start_to_m = -1.0;
instance uniform float cross_end_from_m = -1.0;
instance uniform float cross_end_to_m = -1.0;

varying vec3 world;
varying float up;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL.y;
}

void fragment() {
	float lateral = (UV2.x - 0.5) * road_width;
	float along = UV2.y;
	vec3 base = texture(asphalt, world.xz / vec2(17.0, 3.4)).rgb;
	if (road_width > 0.0 && up > 0.5) {
		float x = -1.0;
		if (cross_start_from_m >= 0.0 && along >= cross_start_from_m && along <= cross_start_to_m) {
			x = (along - cross_start_from_m) / (cross_start_to_m - cross_start_from_m);
		}
		if (cross_end_from_m >= 0.0 && along >= cross_end_from_m && along <= cross_end_to_m) {
			x = (along - cross_end_from_m) / (cross_end_to_m - cross_end_from_m);
		}
		float antialias = max(fwidth(lateral), 0.001);
		if (x >= 0.0) {
			vec4 bars = texture(crossing, vec2(x, (lateral - curbs.x) / (curbs.y - curbs.x)));
			base = mix(base, bars.rgb, bars.a);
		} else if (UV.x < -0.5) {
			// Travel owns the divider. Crop the adjoining white edge on
			// the parking page and keep only its outside edge and bay lines.
			float across = UV.x + 2.0;
			across = lateral < travel.x ? across * 0.91 : 0.09 + across * 0.91;
			base = texture(parking, vec2(along / parking_period + 56.0 / 220.0, clamp(across, 0.002, 0.998))).rgb;
		} else if (lateral >= travel.x && lateral <= travel.y) {
			float y = (lateral - travel.x) / (travel.y - travel.x);
			base = texture(lanes, vec2(along / repeat_m, clamp(y, 0.002, 0.998))).rgb;
			if (painted_median && lateral >= median.x && lateral <= median.y) {
				base = texture(yellow, vec2(along / repeat_m, y)).rgb;
			}
			if (center_pair) {
				float d = abs(abs(lateral - median.x) - 0.18);
				base = mix(base, texture(yellow, vec2(along / repeat_m, y)).rgb, 1.0 - smoothstep(0.04, 0.06 + antialias, d));
			}
			for (int i = 0; i < divider_count; i++) {
				float dist = abs(lateral - divider_m[i]);
				vec4 ink = texture(dash, vec2(along / repeat_m, 0.5));
				base = mix(base, ink.rgb, ink.a * (1.0 - smoothstep(0.04, 0.07 + antialias, dist)));
			}
		}
	}
	ALBEDO = base;
	ROUGHNESS = 0.91;
	SPECULAR = 0.23;
}
