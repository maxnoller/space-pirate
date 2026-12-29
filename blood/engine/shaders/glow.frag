#version 450
layout(location = 0) in vec3 color;
layout(location = 1) in vec2 q;
layout(location = 0) out vec4 out_color;
void main() {
	float r = length(q), f = max(1.0 - r, 0.0);
	out_color = vec4(color * (f * f * f + 0.6 * exp(-r * r * 24.0) * f), 0.0);
}
