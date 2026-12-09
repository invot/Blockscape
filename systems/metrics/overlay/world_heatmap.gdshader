shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

// The world half of an info overlay (F3). The mesh is a terrain-following quad per
// data cell; every quad carries the UV of its own cell centre, so one texel gives one
// flat cell colour and no neighbouring cell can bleed in at a shared edge.
//
// `heatmap` is the provider's own ImageTexture — the image the legend chip shows — so
// the world and the swatch can never disagree about the ramp. Keeping the colour in
// the texture means a data refresh is a uniform swap, not a 40,000-vertex rebuild.
//
// Why the manual depth test: a road is a smooth ribbon between node heights, so on
// rolling ground its surface can stand 1.5 m above the terrain mid-span, and a
// junction slab is raised to the highest ground under its pavement. A fixed height
// either sinks the layer under the asphalt (a traffic overlay hidden by the road it
// describes) or floats it visibly. Instead the layer hugs the terrain and discards
// only where the scene is more than `depth_tolerance` metres in front of it: a road
// or a curb stays painted, a wall, a tree or an agent hides it.

uniform sampler2D heatmap : filter_nearest, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture;
// Semi-transparent: the district must stay readable through the field.
uniform float heatmap_opacity = 0.45;
// Metres of scene depth still treated as ground. 1.8 covers the 1.5 m road ribbon
// and a raised junction slab, and stays well under a building or a tree.
uniform float depth_tolerance = 1.8;

void fragment() {
	vec4 cell = texture(heatmap, UV);
	float alpha = cell.a * heatmap_opacity;
	if (alpha < 0.02) {
		discard;
	}
	// View space is -Z forward, so a surface closer to the camera has a GREATER z.
	// Discard where the scene stands more than `depth_tolerance` in front of the layer.
	vec4 scene_view = INV_PROJECTION_MATRIX
		* vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_texture, SCREEN_UV).r, 1.0);
	scene_view.xyz /= scene_view.w;
	if (scene_view.z > VERTEX.z + depth_tolerance) {
		discard;
	}
	ALBEDO = cell.rgb;
	ALPHA = alpha;
}
