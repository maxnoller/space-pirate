#version 450
layout(location = 0) in vec2 q;
layout(location = 1) in flat vec3 light;
layout(location = 0) out vec4 out_color;
void main() { out_color = vec4(light * max(exp(-0.5 * dot(q, q)) - 0.0111, 0.0), 0.0); }
