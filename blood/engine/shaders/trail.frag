#version 450
layout(location = 0) in vec3 color;
layout(location = 1) in float x;
layout(location = 0) out vec4 out_color;
void main() { out_color = vec4(color * exp(-x * x * 5.0) * (1.0 - x * x), 0.0); }
