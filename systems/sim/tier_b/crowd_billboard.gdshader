shader_type spatial;
// Tier B farthest LOD (P4.2): one camera-facing silhouette quad per instance.
// The quad's own vertices already run from the feet up, so the instance origin
// stays the agent's feet for every LOD — a swap can never move the agent.
// Unshaded on purpose: at 140-250 m a lit billboard is a dark smudge, and
// lighting it costs a normal matrix per instance.
//
// The shirt colour is the MultiMesh instance colour, applied once: the per-variant
// palette is already inside it, so no second tint uniform exists (O2, P4.2.check.md §5).
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform sampler2D walk_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform int frame_count = 4;

varying vec3 body_color;
varying float walk_frame;

void vertex() {
	body_color = COLOR.rgb;
	walk_frame = INSTANCE_CUSTOM.x;
	// MODEL_MATRIX carries the per-instance transform of a MultiMesh. Replacing
	// the rotation with the camera's basis keeps the instance position (column 3)
	// and turns the quad toward the viewer, which is exactly a billboard.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]
	);
}

void fragment() {
	float frame = clamp(floor(walk_frame + 0.5), 0.0, float(frame_count - 1));
	vec2 atlas_uv = vec2((UV.x + frame) / float(frame_count), UV.y);
	vec4 silhouette = texture(walk_atlas, atlas_uv);
	ALBEDO = body_color * silhouette.rgb;
	ALPHA = silhouette.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
