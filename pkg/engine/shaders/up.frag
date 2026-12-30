#version 450
// Bloom, one step larger: added to the level above.
layout(set = 2, binding = 0) uniform sampler2D source;
layout(std140, set = 3, binding = 0) uniform P { vec4 p; };   // source texel, weight
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 out_color;
vec3 tap(float x, float y) { return textureLod(source, uv + vec2(x, y) * p.xy, 0.0).rgb; }
void main() {
	vec3 sum = tap(0, 0) * 4.0 + (tap(-1, 0) + tap(1, 0) + tap(0, -1) + tap(0, 1)) * 2.0 + tap(-1, -1) + tap(1, -1) + tap(-1, 1) + tap(1, 1);
	out_color = vec4(sum / 16.0 * p.z, 0.0);
}
