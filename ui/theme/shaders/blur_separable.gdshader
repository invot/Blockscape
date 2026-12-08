shader_type canvas_item;
render_mode unshaded;

uniform sampler2D input_tex : filter_linear, repeat_disable;
uniform vec2 direction = vec2(1.0, 0.0);
uniform vec2 texel_size = vec2(0.0025, 0.004444);

// Normalised 9-tap Gaussian, sigma = 2.0.
const float W0 = 0.02763055;
const float W1 = 0.06628225;
const float W2 = 0.12383154;
const float W3 = 0.18017382;
const float W4 = 0.20416369;

void fragment() {
	vec2 step = direction * texel_size;
	vec4 color = texture(input_tex, UV) * W4;
	color += (texture(input_tex, UV + step) + texture(input_tex, UV - step)) * W3;
	color += (texture(input_tex, UV + step * 2.0) + texture(input_tex, UV - step * 2.0)) * W2;
	color += (texture(input_tex, UV + step * 3.0) + texture(input_tex, UV - step * 3.0)) * W1;
	color += (texture(input_tex, UV + step * 4.0) + texture(input_tex, UV - step * 4.0)) * W0;
	COLOR = color;
}
