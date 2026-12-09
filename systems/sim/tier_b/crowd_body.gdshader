shader_type spatial;
// Tier B placeholder body (P4.2). No AnimationPlayer is involved: the walk frame
// arrives in INSTANCE_CUSTOM.x and shifts the atlas column, and INSTANCE_CUSTOM.y
// scales the stride shading, so a standing walker keeps a still body.
// The shirt colour is the MultiMesh instance colour (use_colors), applied once:
// the per-variant palette is already inside it, so no second tint uniform exists
// (O2, P4.2.check.md §5). skills/06 §6 is the source for both choices.
render_mode cull_back, depth_draw_opaque, specular_disabled;

uniform sampler2D walk_atlas : source_color, filter_linear, repeat_disable;
uniform int frame_count = 4;
uniform float stride_strength = 0.85;

varying vec3 body_color;
varying float walk_frame;
varying float walk_speed;

void vertex() {
	// COLOR is the MultiMesh instance colour (the mesh carries white vertex colours).
	body_color = COLOR.rgb;
	walk_frame = INSTANCE_CUSTOM.x;
	// Normalised actual speed, written for every moving instance by the renderer.
	walk_speed = INSTANCE_CUSTOM.y;
}

void fragment() {
	float frame = clamp(floor(walk_frame + 0.5), 0.0, float(frame_count - 1));
	vec2 atlas_uv = vec2((UV.x + frame) / float(frame_count), UV.y);
	vec3 stride = texture(walk_atlas, atlas_uv).rgb;
	float stride_amount = stride_strength * clamp(walk_speed, 0.0, 1.0);
	ALBEDO = body_color * mix(vec3(1.0), stride, stride_amount);
	ROUGHNESS = 0.9;
}
